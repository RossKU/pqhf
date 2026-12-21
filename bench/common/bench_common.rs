//! Script builder and runner shared by the benchmark's Kaspa scripts, for any field
//! (the builder of risc0/kaspa/risc0_parts.rs without its RISC Zero field). Included by the
//! SP1, leanVM, Flock and prototype scripts with `#[path = "bench_common.rs"] mod common;`.
#![allow(dead_code)]

use kaspa_consensus_core::{
    config::params::MAINNET_PARAMS,
    constants::MAX_TX_IN_SEQUENCE_NUM,
    hashing::sighash::SigHashReusedValuesUnsync,
    mass::{ComputeBudget, MassCalculator, ScriptUnits, transaction_estimated_serialized_size},
    subnets::SUBNETWORK_ID_NATIVE,
    tx::{
        ComputeCommit, MutableTransaction, Transaction, TransactionId, TransactionInput, TransactionOutpoint, TransactionOutput,
        UtxoEntry,
    },
};
use kaspa_txscript::{EngineCtx, TxScriptEngine, caches::Cache, covenants::CovenantsContext, opcodes::codes::*, pay_to_script_hash_script};

pub fn idx16(v: &[usize]) -> Vec<u8> {
    v.iter().flat_map(|i| (*i as u16).to_le_bytes()).collect()
}

/// Minimal script-number bytes (what a numeric opcode reads).
pub fn scriptnum(n: i64) -> Vec<u8> {
    if n == 0 {
        return vec![];
    }
    let mut b: Vec<u8> = n.to_le_bytes().into_iter().rev().skip_while(|&x| x == 0).collect();
    b.reverse();
    if b.last().unwrap() & 0x80 != 0 {
        b.push(0);
    }
    b
}

// ---------------------------------------------------------------- script builder

#[derive(Clone, PartialEq, Debug)]
pub struct Slot {
    pub name: Option<String>,
    pub w: usize,
}

pub struct Sb {
    pub s: Vec<u8>,
    pub st: Vec<Slot>,
    pub pay: Vec<u8>,
    pub ctr: usize,
}

impl Sb {
    /// A script that starts by defining the field: modulus `p` (little-endian) and the
    /// extension levels as OpFieldDefine takes them.
    pub fn new(p: &[u8], levels: &[u8]) -> Self {
        let mut sb = Self { s: vec![], st: vec![], pay: vec![], ctr: 0 };
        sb.data(p);
        sb.data(levels);
        sb.op(OpFieldDefine, 2, None);
        sb
    }
    pub fn raw_data(s: &mut Vec<u8>, d: &[u8]) {
        match d.len() {
            0 => s.push(OpFalse),
            n @ 1..=75 => s.push(n as u8),
            n @ 76..=255 => s.extend([OpPushData1, n as u8]),
            n @ 256..=65535 => {
                s.push(OpPushData2);
                s.extend((n as u16).to_le_bytes())
            }
            n => {
                s.push(OpPushData4);
                s.extend((n as u32).to_le_bytes())
            }
        }
        s.extend_from_slice(d);
    }
    pub fn raw_num(s: &mut Vec<u8>, n: i64) {
        match n {
            0 => s.push(OpFalse),
            1..=16 => s.push(0x50 + n as u8),
            _ => Self::raw_data(s, &scriptnum(n)),
        }
    }
    pub fn data(&mut self, d: &[u8]) {
        Self::raw_data(&mut self.s, d);
        self.st.push(Slot { name: None, w: d.len() });
    }
    pub fn num(&mut self, n: i64) {
        Self::raw_num(&mut self.s, n);
        self.st.push(Slot { name: None, w: 0 });
    }
    pub fn op(&mut self, code: u8, pops: usize, push: Option<usize>) {
        self.s.push(code);
        assert!(self.st.len() >= pops, "stack underflow at {code:#x}");
        self.st.truncate(self.st.len() - pops);
        if let Some(w) = push {
            self.st.push(Slot { name: None, w });
        }
    }
    pub fn w(&self) -> usize {
        self.st.last().unwrap().w
    }
    pub fn fresh(&mut self, p: &str) -> String {
        self.ctr += 1;
        format!("{p}#{}", self.ctr)
    }
    pub fn name(&mut self, n: &str) {
        assert!(self.st.iter().all(|s| s.name.as_deref() != Some(n)), "duplicate slot {n}");
        self.st.last_mut().unwrap().name = Some(n.to_string());
    }
    pub fn named(&mut self, p: &str) -> String {
        let n = self.fresh(p);
        self.name(&n);
        n
    }
    pub fn depth(&self, n: &str) -> usize {
        self.st.iter().rev().position(|s| s.name.as_deref() == Some(n)).unwrap_or_else(|| panic!("no slot {n}"))
    }
    pub fn pick(&mut self, n: &str) {
        let d = self.depth(n);
        let w = self.st[self.st.len() - 1 - d].w;
        match d {
            0 => self.op(OpDup, 0, Some(w)),
            1 => self.op(OpOver, 0, Some(w)),
            _ => {
                self.num(d as i64);
                self.op(OpPick, 1, Some(w));
            }
        }
    }
    pub fn take(&mut self, n: &str) {
        let d = self.depth(n);
        let idx = self.st.len() - 1 - d;
        let slot = self.st.remove(idx);
        match d {
            0 => {}
            1 => self.s.push(OpSwap),
            2 => self.s.push(OpRot),
            _ => {
                Self::raw_num(&mut self.s, d as i64);
                self.s.push(OpRoll);
            }
        }
        self.st.push(Slot { name: None, w: slot.w });
    }
    pub fn drop(&mut self, n: &str) {
        self.take(n);
        self.op(OpDrop, 1, None);
    }
    pub fn cat(&mut self) {
        let n = self.st.len();
        let w = self.st[n - 1].w + self.st[n - 2].w;
        self.op(OpCat, 2, Some(w));
    }
    pub fn substr(&mut self, from: usize, to: usize) {
        self.num(from as i64);
        self.num(to as i64);
        self.op(OpSubstr, 3, Some(to - from));
    }
    pub fn put(&mut self, bytes: &[u8]) -> usize {
        self.pay.extend_from_slice(bytes);
        self.pay.len() - bytes.len()
    }
    pub fn read_at(&mut self, at: usize, len: usize) {
        self.num(at as i64);
        self.num((at + len) as i64);
        self.op(OpTxPayloadSubstr, 2, Some(len));
    }
    pub fn read(&mut self, bytes: &[u8]) {
        let at = self.put(bytes);
        self.read_at(at, bytes.len());
    }
    pub fn f(&mut self, code: u8) {
        let n = self.st.len();
        let w = self.st[n - 1].w.max(self.st[n - 2].w);
        self.op(code, 2, Some(w));
    }
    pub fn eqv(&mut self) {
        self.op(OpEqualVerify, 2, None);
    }
    /// The bit `i` of the number in slot `n`, as 0 or 1 on the stack.
    pub fn bit(&mut self, n: &str, i: u32) {
        self.pick(n);
        if i > 0 {
            self.num(1i64 << i);
            self.op(OpDiv, 2, Some(0));
        }
        self.num(2);
        self.op(OpMod, 2, Some(0));
    }
    pub fn iff(&mut self, body: impl FnOnce(&mut Sb)) {
        self.op(OpIf, 1, None);
        let before = self.st.clone();
        body(self);
        assert_eq!(self.st, before, "branch must be stack-neutral");
        self.s.push(OpEndIf);
    }
    pub fn dot(&mut self, n: usize, m: usize) {
        let w = self.st[self.st.len() - 1].w / n.max(1);
        let wa = self.st[self.st.len() - 2].w / (n * m).max(1);
        self.num(n as i64);
        self.num(m as i64);
        self.op(OpFieldDot, 4, Some(w.max(wa) * m));
    }
    pub fn gather(&mut self, idx: &[usize], width: usize) {
        self.data(&idx16(idx));
        self.num(width as i64);
        self.op(OpGather, 3, Some(idx.len() * width));
    }
    /// init and bases are on the stack; the selector q is pushed by `q`.
    pub fn bitprod(&mut self, q: impl FnOnce(&mut Sb), lo: u32, n: usize, m: usize) {
        let wi = self.st[self.st.len() - 2].w / m;
        let wb = self.st[self.st.len() - 1].w / (n * m);
        q(self);
        self.num(lo as i64);
        self.num(n as i64);
        self.num(m as i64);
        self.op(OpFieldBitProduct, 6, Some(wi.max(wb) * m));
    }
    pub fn finish(mut self) -> (Vec<u8>, Vec<u8>) {
        while self.st.len() >= 2 {
            self.op(Op2Drop, 2, None);
        }
        if !self.st.is_empty() {
            self.op(OpDrop, 1, None);
        }
        self.s.push(OpTrue);
        (self.s, self.pay)
    }
}

// ---------------------------------------------------------------- running and measuring

pub const VALUE: u64 = 1_000_000_000;
pub const FEE: u64 = 50_000_000;

#[derive(Debug, Clone, Copy, Default)]
pub struct Meas {
    pub units: u64,
    pub compute: u64,
    pub transient: u64,
    pub script: usize,
    pub payload: usize,
}

pub fn run(redeem: &[u8], payload: &[u8]) -> Result<Meas, String> {
    let mut sig = vec![];
    Sb::raw_data(&mut sig, redeem);
    let outpoint = TransactionOutpoint::new(TransactionId::from_bytes([9; 32]), 0);
    let mut input = TransactionInput::new_with_compute_budget(outpoint, sig, MAX_TX_IN_SEQUENCE_NUM, 0);
    input.sequence = MAX_TX_IN_SEQUENCE_NUM;
    let entry = UtxoEntry::new(VALUE, pay_to_script_hash_script(redeem), 0, false, None);
    let out = TransactionOutput::new(VALUE - FEE, pay_to_script_hash_script(&[OpTrue]));
    let mut tx = Transaction::new(1, vec![input], vec![out], 0, SUBNETWORK_ID_NATIVE, 0, payload.to_vec());
    let units = {
        let populated = MutableTransaction::with_entries(tx.clone(), vec![entry.clone()]);
        let verifiable = populated.as_verifiable();
        let covenants = CovenantsContext::from_tx(&verifiable).map_err(|e| format!("{e:?}"))?;
        let cache = Cache::new(10);
        let reused = SigHashReusedValuesUnsync::new();
        let ctx = EngineCtx::new(&cache).with_reused(&reused).with_covenants_ctx(&covenants);
        let mut vm = TxScriptEngine::from_transaction_input_with_script_units_limit(
            &verifiable,
            &tx.inputs[0],
            0,
            &entry,
            ctx,
            Default::default(),
            ScriptUnits(u64::MAX),
        );
        vm.execute().map_err(|e| format!("{e:?}"))?;
        vm.used_script_units().0
    };
    let budget = ComputeBudget::checked_covering_script_units(ScriptUnits(units)).ok_or("compute budget exceeds u16")?;
    tx.inputs[0].compute_commit = ComputeCommit::ComputeBudget(budget);
    tx.finalize();
    let m = MassCalculator::new_with_consensus_params(&MAINNET_PARAMS).calc_non_contextual_masses(&tx);
    let _ = transaction_estimated_serialized_size(&tx);
    Ok(Meas { units, compute: m.compute_mass, transient: m.transient_mass, script: redeem.len(), payload: payload.len() })
}

/// Runs the script on the real data (must accept) and on tampered payloads (must reject).
pub fn accept_reject(label: &str, s: &[u8], pay: &[u8], tamper: &[usize]) -> Meas {
    let m = run(s, pay).unwrap_or_else(|e| panic!("{label}: the real data must be accepted: {e}"));
    for &at in tamper {
        let mut bad = pay.to_vec();
        bad[at] ^= 1;
        assert!(run(s, &bad).is_err(), "{label}: tampered payload byte {at} must be rejected");
    }
    m
}

impl Sb {
    pub fn swap_top(&mut self) {
        self.s.push(OpSwap);
        let n = self.st.len();
        self.st.swap(n - 1, n - 2);
    }
}

/// Units of a script body, minus the same script without it.
pub fn units_of(p: &[u8], levels: &[u8], body: &dyn Fn(&mut Sb), base: &dyn Fn(&mut Sb)) -> u64 {
    let cost = |f: &dyn Fn(&mut Sb)| {
        let mut sb = Sb::new(p, levels);
        f(&mut sb);
        let (s, pay) = sb.finish();
        run(&s, &pay).unwrap_or_else(|e| panic!("{e}")).units
    };
    cost(body) - cost(base)
}
