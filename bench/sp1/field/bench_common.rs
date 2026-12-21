//! Script builder and runner shared by the benchmark's Kaspa scripts (copied from
//! risc0/kaspa/risc0_parts.rs, made field-agnostic). Included by each system's parts
//! file with `#[path = "bench_common.rs"] mod common;`.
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

// Copy of bench/common/bench_common.rs (branch bench-sp1) with, for the field-parts
// benchmark: where stack items come from (payload ranges, script bytes), and OpFieldDot,
// OpGather and OpFieldBitProduct each replaceable by base opcodes (same code as
// bench/risc0/kaspa/risc0_parts.rs).

#[derive(Clone, Debug)]
pub enum Src {
    Pay(usize),
    Lit(Vec<u8>),
}
pub type Prov = Option<Vec<(usize, Src)>>;

pub fn prov_slice(p: &Prov, from: usize, to: usize) -> Prov {
    let p = p.as_ref()?;
    let (mut out, mut at) = (vec![], 0);
    for (len, src) in p {
        let (s, e) = (at, at + len);
        let (a, b) = (from.max(s), to.min(e));
        if a < b {
            out.push((b - a, match src {
                Src::Pay(o) => Src::Pay(o + a - s),
                Src::Lit(v) => Src::Lit(v[a - s..b - s].to_vec()),
            }));
        }
        at = e;
    }
    Some(out)
}

pub fn prov_cat(a: &Prov, b: &Prov) -> Prov {
    Some([a.as_ref()?.clone(), b.as_ref()?.clone()].concat())
}

#[derive(Clone, Debug)]
pub struct Slot {
    pub name: Option<String>,
    pub w: usize,
    pub prov: Prov,
}

impl PartialEq for Slot {
    fn eq(&self, o: &Self) -> bool {
        self.name == o.name && self.w == o.w
    }
}

thread_local! {
    static WITHOUT: std::cell::Cell<u8> = const { std::cell::Cell::new(0) };
}

/// Which of OpFieldDot (1), OpGather (2), OpFieldBitProduct (3) is done by base opcodes (0: none).
pub fn without() -> u8 {
    WITHOUT.with(|c| c.get())
}

pub fn set_without(k: u8) {
    WITHOUT.with(|c| c.set(k))
}

pub enum Acc {
    Prov(String, Prov),
    Whole(String),
    Chunks(Vec<String>, usize),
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
        self.st.push(Slot { name: None, w: d.len(), prov: Some(vec![(d.len(), Src::Lit(d.to_vec()))]) });
    }
    pub fn num(&mut self, n: i64) {
        Self::raw_num(&mut self.s, n);
        self.st.push(Slot { name: None, w: 0, prov: None });
    }
    pub fn op(&mut self, code: u8, pops: usize, push: Option<usize>) {
        self.s.push(code);
        assert!(self.st.len() >= pops, "stack underflow at {code:#x}");
        self.st.truncate(self.st.len() - pops);
        if let Some(w) = push {
            self.st.push(Slot { name: None, w, prov: None });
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
        let prov = self.st[self.st.len() - 1 - d].prov.clone();
        match d {
            0 => self.op(OpDup, 0, Some(w)),
            1 => self.op(OpOver, 0, Some(w)),
            _ => {
                self.num(d as i64);
                self.op(OpPick, 1, Some(w));
            }
        }
        self.st.last_mut().unwrap().prov = prov;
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
        self.st.push(Slot { name: None, w: slot.w, prov: slot.prov });
    }
    pub fn drop(&mut self, n: &str) {
        self.take(n);
        self.op(OpDrop, 1, None);
    }
    pub fn cat(&mut self) {
        let n = self.st.len();
        let w = self.st[n - 1].w + self.st[n - 2].w;
        let prov = prov_cat(&self.st[n - 2].prov, &self.st[n - 1].prov);
        self.op(OpCat, 2, Some(w));
        self.st.last_mut().unwrap().prov = prov;
    }
    pub fn substr(&mut self, from: usize, to: usize) {
        let prov = prov_slice(&self.st.last().unwrap().prov, from, to);
        self.num(from as i64);
        self.num(to as i64);
        self.op(OpSubstr, 3, Some(to - from));
        self.st.last_mut().unwrap().prov = prov;
    }
    pub fn put(&mut self, bytes: &[u8]) -> usize {
        self.pay.extend_from_slice(bytes);
        self.pay.len() - bytes.len()
    }
    pub fn read_at(&mut self, at: usize, len: usize) {
        self.num(at as i64);
        self.num((at + len) as i64);
        self.op(OpTxPayloadSubstr, 2, Some(len));
        self.st.last_mut().unwrap().prov = Some(vec![(len, Src::Pay(at))]);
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
        if without() == 1 {
            return self.dot_base(n, m);
        }
        let w = self.st[self.st.len() - 1].w / n.max(1);
        let wa = self.st[self.st.len() - 2].w / (n * m).max(1);
        self.num(n as i64);
        self.num(m as i64);
        self.op(OpFieldDot, 4, Some(w.max(wa) * m));
    }
    pub fn gather(&mut self, idx: &[usize], width: usize) {
        if without() == 2 {
            return self.gather_base(idx, width);
        }
        let src = self.st.last().unwrap().prov.clone();
        let prov = src.as_ref().map(|_| {
            idx.iter()
                .flat_map(|&i| match i {
                    65535 => vec![(width, Src::Lit(vec![0; width]))],
                    i => prov_slice(&src, i * width, (i + 1) * width).unwrap(),
                })
                .collect()
        });
        self.data(&idx16(idx));
        self.num(width as i64);
        self.op(OpGather, 3, Some(idx.len() * width));
        self.st.last_mut().unwrap().prov = prov;
    }
    /// init and bases are on the stack; the selector q is pushed by `q`.
    pub fn bitprod(&mut self, q: impl Fn(&mut Sb), lo: u32, n: usize, m: usize) {
        if without() == 3 {
            return self.bitprod_base(&q, lo, n, m);
        }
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

impl Sb {
    /// Names the item `d` below the top.
    pub fn name_at(&mut self, d: usize, p: &str) -> String {
        let n = self.fresh(p);
        let i = self.st.len() - 1 - d;
        self.st[i].name = Some(n.clone());
        n
    }
    /// How to read elements of `count` x `w` bytes from the named item.
    pub fn access(&mut self, name: &str, count: usize, w: usize) -> Acc {
        let prov = self.st[self.st.len() - 1 - self.depth(name)].prov.clone();
        if prov.is_some() {
            return Acc::Prov(name.to_string(), prov);
        }
        if count <= 32 {
            return Acc::Whole(name.to_string());
        }
        let per = 32usize.max(count.div_ceil(64));
        let mut out = vec![];
        self.chunk_rec(name.to_string(), count * w, per * w, &mut out);
        Acc::Chunks(out, per)
    }
    pub fn chunk_rec(&mut self, x: String, len: usize, per: usize, out: &mut Vec<String>) {
        if len <= per {
            out.push(x);
            return;
        }
        let half = (len / per).div_ceil(2) * per;
        self.pick(&x);
        self.substr(0, half);
        let l = self.named("ck");
        self.take(&x);
        self.substr(half, len);
        let r = self.named("ck");
        self.chunk_rec(l, half, per, out);
        self.chunk_rec(r, len - half, per, out);
    }
    /// Pushes element k (w bytes): read from its sources, or cut from a copy.
    pub fn push_elem(&mut self, a: &Acc, k: usize, w: usize) {
        match a {
            Acc::Prov(_, p) => {
                let segs = prov_slice(p, k * w, (k + 1) * w).unwrap();
                for (j, (len, src)) in segs.iter().enumerate() {
                    match src {
                        Src::Pay(at) => self.read_at(*at, *len),
                        Src::Lit(v) => self.data(v),
                    }
                    if j > 0 {
                        self.cat();
                    }
                }
            }
            Acc::Whole(n) => {
                self.pick(n);
                self.substr(k * w, (k + 1) * w);
            }
            Acc::Chunks(c, per) => {
                self.pick(&c[k / per]);
                self.substr((k % per) * w, (k % per + 1) * w);
            }
        }
    }
    pub fn release(&mut self, a: Acc) {
        match a {
            Acc::Prov(n, _) | Acc::Whole(n) => self.drop(&n),
            Acc::Chunks(c, _) => c.iter().for_each(|n| self.drop(n)),
        }
    }
    /// Elements lo..hi made by `f` (one item each), concatenated as a balanced tree.
    pub fn assemble(&mut self, lo: usize, hi: usize, f: &mut dyn FnMut(&mut Sb, usize)) {
        if hi - lo == 1 {
            return f(self, lo);
        }
        let mid = (lo + hi) / 2;
        self.assemble(lo, mid, f);
        self.assemble(mid, hi, f);
        self.cat();
    }
    /// OpFieldDot by single OpFieldMul and OpFieldAdd.
    pub fn dot_base(&mut self, n: usize, m: usize) {
        let wb = self.st[self.st.len() - 1].w / n;
        let wa = self.st[self.st.len() - 2].w / (n * m);
        let b = self.named("eB");
        let a = self.name_at(1, "eA");
        let ab = self.access(&b, n, wb);
        let aa = self.access(&a, n * m, wa);
        self.assemble(0, m, &mut |sb, r| {
            for i in 0..n {
                sb.push_elem(&aa, r * n + i, wa);
                sb.push_elem(&ab, i, wb);
                sb.f(OpFieldMul);
                if i > 0 {
                    sb.f(OpFieldAdd);
                }
            }
        });
        let res = self.named("eR");
        self.release(aa);
        self.release(ab);
        self.take(&res);
    }
    /// OpGather by reading each element and concatenating.
    pub fn gather_base(&mut self, idx: &[usize], width: usize) {
        let count = self.st.last().unwrap().w / width;
        let s = self.named("eS");
        let a = self.access(&s, count, width);
        self.assemble(0, idx.len(), &mut |sb, j| match idx[j] {
            65535 => sb.data(&vec![0; width]),
            i => sb.push_elem(&a, i, width),
        });
        let res = self.named("eR");
        self.release(a);
        self.take(&res);
    }
    /// OpFieldBitProduct by single OpFieldMul, one per set bit; a selector known to the
    /// script is resolved when the script is written, one pushed at run time is tested
    /// bit by bit.
    pub fn bitprod_base(&mut self, q: &dyn Fn(&mut Sb), lo: u32, n: usize, m: usize) {
        let wb = self.st[self.st.len() - 1].w / (n * m);
        let wi = self.st[self.st.len() - 2].w / m;
        let wo = wi.max(wb);
        let konst = {
            let mut t = Sb { s: vec![], st: self.st.clone(), pay: vec![], ctr: 0 };
            q(&mut t);
            match t.s.as_slice() {
                [c] if *c == OpFalse => Some(0u64),
                [c] if (0x51..=0x60).contains(c) => Some((*c - 0x50) as u64),
                [l, rest @ ..] if (*l as usize) == rest.len() && rest.len() <= 8 => {
                    Some(rest.iter().rev().fold(0u64, |a, x| (a << 8) | *x as u64))
                }
                _ => None,
            }
        };
        let b = self.named("eB");
        let i0 = self.name_at(1, "eI");
        let ab = self.access(&b, n * m, wb);
        let ai = self.access(&i0, m, wi);
        self.assemble(0, m, &mut |sb, r| {
            sb.push_elem(&ai, r, wi);
            if wi < wo {
                sb.data(&vec![0; wo - wi]);
                sb.cat();
            }
            for i in 0..n {
                let bit = lo + i as u32;
                match konst {
                    Some(v) => {
                        if (v >> bit) & 1 == 1 {
                            sb.push_elem(&ab, r * n + i, wb);
                            sb.f(OpFieldMul);
                        }
                    }
                    None => {
                        q(sb);
                        if bit > 0 {
                            sb.num(1i64 << bit);
                            sb.op(OpDiv, 2, Some(0));
                        }
                        sb.num(2);
                        sb.op(OpMod, 2, Some(0));
                        sb.iff(|sb| {
                            sb.push_elem(&ab, r * n + i, wb);
                            sb.f(OpFieldMul);
                        });
                    }
                }
            }
        });
        let res = self.named("eR");
        self.release(ai);
        self.release(ab);
        self.take(&res);
    }
}

