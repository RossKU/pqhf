//! The dominant parts of RISC Zero's STARK verifier as Kaspa scripts, written three ways:
//! with #1195's base opcodes only ("base"), with OpFieldDot, OpGather and OpFieldBitProduct
//! added ("vector"), and with OpFieldBatchInv (DEEP-ALI) and OpFieldFold (FRI folds) added
//! as well ("seven"; OpMerkleMultiVerify and OpFieldReduce have no use here). Each part runs
//! on the values that RISC Zero's own verifier read and computed for the real succinct seal
//! (bench/risc0/count writes them to r0_dump.json), must give the same values, and must
//! reject tampered data. `risc0_reprice` prices the same parts in BabyBear^6 (128 proven bits).
//!
//! Copied into rusty-kaspa's crypto/txscript/tests by bench/risc0/run.sh; run with
//!   R0_DUMP=<path to r0_dump.json> cargo test --release -p kaspa-txscript --test risc0_parts -- --nocapture
#![allow(clippy::arithmetic_side_effects, clippy::needless_range_loop, clippy::too_many_arguments, clippy::type_complexity)]


use std::collections::HashMap;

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
use risc0_core::field::{
    Elem, ExtElem, RootsOfUnity,
    baby_bear::{BabyBearElem as Fe, BabyBearExtElem as Ee},
};
use risc0_zkp::core::hash::poseidon2::{M_INT_DIAG_HZN, ROUND_CONSTANTS, poseidon2_mix};
use serde_json::Value;

const P: u32 = 15 * (1 << 27) + 1;

// ---------------------------------------------------------------- field descriptors

/// How the extension field is given to OpFieldDefine.
#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Mode {
    /// BabyBear alone (Poseidon2 works in the base field).
    Base,
    /// RISC Zero's own form: one level of degree 4, x^4 = -11. Not one of the
    /// 31-bit fast-path shapes, so the generic code and prices apply.
    Deg4,
    /// The same field as a 2x2 tower (u^2 = -11, v^2 = u; a0 + a1 X + a2 X^2 + a3 X^3
    /// maps to (a0 + a2 u) + (a1 + a3 u) v). This shape takes the 31-bit fast path.
    Tower,
    /// BabyBear^6 for 128 proven bits as one level, x^6 = 31 (31 is neither a square nor
    /// a cube, so x^6 - 31 is irreducible). Not a fast-path shape. Used for prices only.
    Deg6,
    /// The same field as a 3x2 tower (u^3 = 31, v^2 = u), a 31-bit fast-path shape.
    /// Used for prices only.
    Tower6,
}

/// Bytes of one extension element.
fn ext_w(mode: Mode) -> usize {
    match mode {
        Mode::Base => 4,
        Mode::Deg4 | Mode::Tower => 16,
        Mode::Deg6 | Mode::Tower6 => 24,
    }
}

fn e4(x: u32) -> [u8; 4] {
    x.to_le_bytes()
}

fn levels(mode: Mode) -> Vec<u8> {
    let enc = |v: &[u32]| v.iter().flat_map(|x| e4(*x)).collect::<Vec<u8>>();
    match mode {
        Mode::Base => vec![],
        Mode::Deg4 => [&[4u8][..], &enc(&[P - 11, 0, 0, 0])].concat(),
        Mode::Tower => [&[2u8][..], &enc(&[P - 11, 0]), &[2], &enc(&[0, 1, 0, 0])].concat(),
        Mode::Deg6 => [&[6u8][..], &enc(&[31, 0, 0, 0, 0, 0])].concat(),
        Mode::Tower6 => [&[3u8][..], &enc(&[31, 0, 0]), &[2], &enc(&[0, 1, 0, 0, 0, 0])].concat(),
    }
}

fn eb(x: Fe) -> [u8; 4] {
    e4(x.as_u32())
}

fn ee(mode: Mode, x: Ee) -> Vec<u8> {
    let s = x.subelems();
    let order = if mode == Mode::Tower { [0, 2, 1, 3] } else { [0, 1, 2, 3] };
    order.iter().flat_map(|i| eb(s[*i])).collect()
}

fn ev(mode: Mode, xs: &[Ee]) -> Vec<u8> {
    xs.iter().flat_map(|x| ee(mode, *x)).collect()
}

fn bv(xs: &[Fe]) -> Vec<u8> {
    xs.iter().flat_map(|x| eb(*x)).collect()
}

fn fe(x: u64) -> Fe {
    Fe::new(x as u32)
}

fn ext(v: &[Fe]) -> Ee {
    Ee::from_subelems(v.iter().copied())
}

fn idx16(v: &[usize]) -> Vec<u8> {
    v.iter().flat_map(|i| (*i as u16).to_le_bytes()).collect()
}

/// Minimal script-number bytes (what a numeric opcode reads).
fn scriptnum(n: i64) -> Vec<u8> {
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

/// Where the bytes of a stack item come from, when the builder knows (a payload range or
/// bytes pushed by the script): lets the base-opcode forms below read an element directly.
#[derive(Clone, Debug)]
enum Src {
    Pay(usize),
    Lit(Vec<u8>),
}
type Prov = Option<Vec<(usize, Src)>>;

fn prov_slice(p: &Prov, from: usize, to: usize) -> Prov {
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

fn prov_cat(a: &Prov, b: &Prov) -> Prov {
    Some([a.as_ref()?.clone(), b.as_ref()?.clone()].concat())
}

#[derive(Clone, Debug)]
struct Slot {
    name: Option<String>,
    w: usize,
    prov: Prov,
}

impl PartialEq for Slot {
    fn eq(&self, o: &Self) -> bool {
        self.name == o.name && self.w == o.w
    }
}

// Which of OpFieldDot (1), OpGather (2), OpFieldBitProduct (3) the vector forms do without,
// with base opcodes in its place (0: none).
thread_local! {
    static WITHOUT: std::cell::Cell<u8> = const { std::cell::Cell::new(0) };
}

fn without() -> u8 {
    WITHOUT.with(|c| c.get())
}

fn set_without(k: u8) {
    WITHOUT.with(|c| c.set(k))
}

/// How a base-opcode form reads elements of an operand.
enum Acc {
    /// from where its bytes come from (payload ranges, script bytes)
    Prov(String, Prov),
    /// computed: a copy, then the element cut out
    Whole(String),
    /// computed and long: split once into chunks of `per` elements
    Chunks(Vec<String>, usize),
}

struct Sb {
    s: Vec<u8>,
    st: Vec<Slot>,
    pay: Vec<u8>,
    ctr: usize,
    mode: Mode,
}

impl Sb {
    fn new(mode: Mode) -> Self {
        let mut sb = Self { s: vec![], st: vec![], pay: vec![], ctr: 0, mode };
        sb.data(&e4(P));
        sb.data(&levels(mode));
        sb.op(OpFieldDefine, 2, None);
        sb
    }
    fn raw_data(s: &mut Vec<u8>, d: &[u8]) {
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
    fn raw_num(s: &mut Vec<u8>, n: i64) {
        match n {
            0 => s.push(OpFalse),
            1..=16 => s.push(0x50 + n as u8),
            _ => Self::raw_data(s, &scriptnum(n)),
        }
    }
    fn data(&mut self, d: &[u8]) {
        Self::raw_data(&mut self.s, d);
        self.st.push(Slot { name: None, w: d.len(), prov: Some(vec![(d.len(), Src::Lit(d.to_vec()))]) });
    }
    fn num(&mut self, n: i64) {
        Self::raw_num(&mut self.s, n);
        self.st.push(Slot { name: None, w: 0, prov: None });
    }
    fn op(&mut self, code: u8, pops: usize, push: Option<usize>) {
        self.s.push(code);
        assert!(self.st.len() >= pops, "stack underflow at {code:#x}");
        self.st.truncate(self.st.len() - pops);
        if let Some(w) = push {
            self.st.push(Slot { name: None, w, prov: None });
        }
    }
    fn w(&self) -> usize {
        self.st.last().unwrap().w
    }
    fn fresh(&mut self, p: &str) -> String {
        self.ctr += 1;
        format!("{p}#{}", self.ctr)
    }
    fn name(&mut self, n: &str) {
        assert!(self.st.iter().all(|s| s.name.as_deref() != Some(n)), "duplicate slot {n}");
        self.st.last_mut().unwrap().name = Some(n.to_string());
    }
    fn named(&mut self, p: &str) -> String {
        let n = self.fresh(p);
        self.name(&n);
        n
    }
    fn depth(&self, n: &str) -> usize {
        self.st.iter().rev().position(|s| s.name.as_deref() == Some(n)).unwrap_or_else(|| panic!("no slot {n}"))
    }
    fn pick(&mut self, n: &str) {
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
    fn take(&mut self, n: &str) {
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
    fn drop(&mut self, n: &str) {
        self.take(n);
        self.op(OpDrop, 1, None);
    }
    fn cat(&mut self) {
        let n = self.st.len();
        let w = self.st[n - 1].w + self.st[n - 2].w;
        let prov = prov_cat(&self.st[n - 2].prov, &self.st[n - 1].prov);
        self.op(OpCat, 2, Some(w));
        self.st.last_mut().unwrap().prov = prov;
    }
    fn substr(&mut self, from: usize, to: usize) {
        let prov = prov_slice(&self.st.last().unwrap().prov, from, to);
        self.num(from as i64);
        self.num(to as i64);
        self.op(OpSubstr, 3, Some(to - from));
        self.st.last_mut().unwrap().prov = prov;
    }
    fn put(&mut self, bytes: &[u8]) -> usize {
        self.pay.extend_from_slice(bytes);
        self.pay.len() - bytes.len()
    }
    fn read_at(&mut self, at: usize, len: usize) {
        self.num(at as i64);
        self.num((at + len) as i64);
        self.op(OpTxPayloadSubstr, 2, Some(len));
        self.st.last_mut().unwrap().prov = Some(vec![(len, Src::Pay(at))]);
    }
    fn read(&mut self, bytes: &[u8]) {
        let at = self.put(bytes);
        self.read_at(at, bytes.len());
    }
    fn f(&mut self, code: u8) {
        let n = self.st.len();
        let w = self.st[n - 1].w.max(self.st[n - 2].w);
        self.op(code, 2, Some(w));
    }
    fn eqv(&mut self) {
        self.op(OpEqualVerify, 2, None);
    }
    /// The bit `i` of the number in slot `n`, as 0 or 1 on the stack.
    fn bit(&mut self, n: &str, i: u32) {
        self.pick(n);
        if i > 0 {
            self.num(1i64 << i);
            self.op(OpDiv, 2, Some(0));
        }
        self.num(2);
        self.op(OpMod, 2, Some(0));
    }
    fn iff(&mut self, body: impl FnOnce(&mut Sb)) {
        self.op(OpIf, 1, None);
        let before = self.st.clone();
        body(self);
        assert_eq!(self.st, before, "branch must be stack-neutral");
        self.s.push(OpEndIf);
    }
    fn dot(&mut self, n: usize, m: usize) {
        if without() == 1 {
            return self.dot_base(n, m);
        }
        let w = self.st[self.st.len() - 1].w / n.max(1);
        let wa = self.st[self.st.len() - 2].w / (n * m).max(1);
        self.num(n as i64);
        self.num(m as i64);
        self.op(OpFieldDot, 4, Some(w.max(wa) * m));
    }
    fn gather(&mut self, idx: &[usize], width: usize) {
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
    fn bitprod(&mut self, q: impl Fn(&mut Sb), lo: u32, n: usize, m: usize) {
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
    /// The n elements and the witness (the inverse of their product, on top) are on the stack.
    fn batch_inv(&mut self, n: usize) {
        let w = self.w();
        self.num(n as i64);
        self.op(OpFieldBatchInv, 3, Some(w * n));
    }
    /// values, twiddles, alpha and the expected value are on the stack; the position is pushed by `pos`.
    fn fold_op(&mut self, pos: impl FnOnce(&mut Sb)) {
        let w = self.w();
        pos(self);
        self.op(OpFieldFold, 5, Some(w));
    }
    fn finish(mut self) -> (Vec<u8>, Vec<u8>) {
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

const VALUE: u64 = 1_000_000_000;
const FEE: u64 = 50_000_000;

#[derive(Debug, Clone, Copy, Default)]
struct Meas {
    units: u64,
    compute: u64,
    transient: u64,
    script: usize,
    payload: usize,
}

fn run(redeem: &[u8], payload: &[u8]) -> Result<Meas, String> {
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
fn accept_reject(label: &str, s: &[u8], pay: &[u8], tamper: &[usize]) -> Meas {
    let m = run(s, pay).unwrap_or_else(|e| panic!("{label}: the real data must be accepted: {e}"));
    for &at in tamper {
        let mut bad = pay.to_vec();
        bad[at] ^= 1;
        assert!(run(s, &bad).is_err(), "{label}: tampered payload byte {at} must be rejected");
    }
    m
}

// ---------------------------------------------------------------- the real data

struct Dump {
    j: Value,
}

impl Dump {
    fn load() -> Self {
        let path = std::env::var("R0_DUMP").expect("set R0_DUMP to bench/risc0/results/r0_dump.json");
        Self { j: serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap() }
    }
    fn u(&self, k: &str) -> Vec<u64> {
        nums(&self.j[k])
    }
    fn ext(&self, k: &str) -> Vec<Ee> {
        exts(&self.j[k])
    }
}

fn nums(v: &Value) -> Vec<u64> {
    v.as_array().unwrap().iter().map(|x| x.as_u64().unwrap()).collect()
}

fn fes(v: &Value) -> Vec<Fe> {
    nums(v).into_iter().map(fe).collect()
}

fn exts(v: &Value) -> Vec<Ee> {
    nums(v).chunks(4).map(|c| ext(&c.iter().map(|x| fe(*x)).collect::<Vec<_>>())).collect()
}

// ---------------------------------------------------------------- Poseidon2 (BabyBear, width 24)

const CELLS: usize = 24;

fn m4(x: [Fe; 4]) -> [Fe; 4] {
    let two = Fe::new(2);
    let four = Fe::new(4);
    let t0 = x[0] + x[1];
    let t1 = x[2] + x[3];
    let t2 = two * x[1] + t1;
    let t3 = two * x[3] + t0;
    let t4 = four * t1 + t3;
    let t5 = four * t0 + t2;
    [t3 + t5, t5, t2 + t4, t4]
}

fn m_ext(c: &[Fe]) -> Vec<Fe> {
    let outs: Vec<[Fe; 4]> = (0..6).map(|i| m4([c[4 * i], c[4 * i + 1], c[4 * i + 2], c[4 * i + 3]])).collect();
    let sums: Vec<Fe> = (0..4).map(|j| outs.iter().fold(Fe::ZERO, |a, o| a + o[j])).collect();
    (0..CELLS).map(|i| outs[i / 4][i % 4] + sums[i % 4]).collect()
}

fn m_int(c: &[Fe]) -> Vec<Fe> {
    let sum = c.iter().fold(Fe::ZERO, |a, x| a + *x);
    (0..CELLS).map(|i| sum + M_INT_DIAG_HZN[i] * c[i]).collect()
}

fn pow7(x: Fe) -> Fe {
    let x2 = x * x;
    let x4 = x2 * x2;
    x4 * x2 * x
}

fn rc(round: usize, i: usize) -> Fe {
    ROUND_CONSTANTS[round * CELLS + i]
}

fn perm_native(s: &[Fe]) -> Vec<Fe> {
    let mut c = m_ext(s);
    for r in 0..29 {
        if !(4..25).contains(&r) {
            c = (0..CELLS).map(|i| pow7(c[i] + rc(r, i))).collect();
            c = m_ext(&c);
        } else {
            c[0] = pow7(c[0] + rc(r, 0));
            c = m_int(&c);
        }
    }
    c
}

fn matrix(f: impl Fn(&[Fe]) -> Vec<Fe>) -> Vec<Vec<Fe>> {
    let cols: Vec<Vec<Fe>> = (0..CELLS)
        .map(|j| {
            let mut e = vec![Fe::ZERO; CELLS];
            e[j] = Fe::ONE;
            f(&e)
        })
        .collect();
    (0..CELLS).map(|i| (0..CELLS).map(|j| cols[j][i]).collect()).collect()
}

struct P2Consts {
    /// [M_ext | rc] row-major, 24 x 25, for T0..T3 (rc of rounds 0..3), the plain M_ext,
    /// and T26..T28 (rc of rounds 26..28).
    aug: Vec<(String, Vec<u8>)>,
    /// Partial rounds, linearised: c_j = rows[j] . [S0, 1, s_0 .. s_{j-1}].
    rows: Vec<Vec<Fe>>,
    /// The state after the partial rounds plus the round constants of round 25: 24 x 46.
    last: Vec<Vec<Fe>>,
}

fn p2_consts() -> P2Consts {
    let mext = matrix(m_ext);
    let mint = matrix(m_int);
    let aug_of = |r: Option<usize>| -> Vec<u8> {
        let mut out = vec![];
        for i in 0..CELLS {
            out.extend(bv(&mext[i]));
            out.extend(eb(r.map_or(Fe::ZERO, |r| rc(r, i))));
        }
        out
    };
    let mut aug = vec![];
    for r in 0..4 {
        aug.push((format!("MA{r}"), aug_of(Some(r))));
    }
    aug.push(("MAZ".to_string(), aug_of(None)));
    for r in 26..29 {
        aug.push((format!("MA{r}"), aug_of(Some(r))));
    }
    let w = CELLS + 1 + 21;
    let mut l: Vec<Vec<Fe>> = (0..CELLS).map(|i| (0..w).map(|k| if k == i { Fe::ONE } else { Fe::ZERO }).collect()).collect();
    let mut rows = vec![];
    for j in 0..21 {
        let mut row = l[0].clone();
        row[CELLS] += rc(4 + j, 0);
        rows.push(row[..CELLS + 1 + j].to_vec());
        l[0] = (0..w).map(|k| if k == CELLS + 1 + j { Fe::ONE } else { Fe::ZERO }).collect();
        l = (0..CELLS).map(|i| (0..w).map(|k| (0..CELLS).fold(Fe::ZERO, |a, t| a + mint[i][t] * l[t][k])).collect()).collect();
    }
    for i in 0..CELLS {
        l[i][CELLS] += rc(25, i);
    }
    P2Consts { aug, rows, last: l }
}

/// The forms of a Poseidon2 permutation: the base form, the vector form, and the vector
/// form with one of the three opcodes taken away (each replaced by base opcodes).
#[derive(Clone, Copy, PartialEq, Debug)]
enum P2Form {
    Base,
    NoDot,
    Vector,
    NoBitProduct,
    NoGather,
    /// The vector form's script around the permutations with each permutation left out (the
    /// state passed on unchanged, the root compared and dropped): what a Merkle opening costs
    /// in script besides a native Poseidon2 opcode. Measures units only; accepts anything.
    NativeStub,
}

impl P2Form {
    fn vector(self) -> bool {
        matches!(self, P2Form::Vector | P2Form::NoBitProduct | P2Form::NoGather | P2Form::NativeStub)
    }
}

/// x^7 for each of the 24 elements of the vector on top.
fn sbox_vec(sb: &mut Sb, form: P2Form) {
    match form {
        P2Form::NoBitProduct => {
            let x = split(sb, 24);
            for (i, n) in x.iter().enumerate() {
                sb.pick(n);
                sb.op(OpDup, 0, Some(4));
                sb.op(OpDup, 0, Some(4));
                sb.f(OpFieldMul);
                sb.op(OpDup, 0, Some(4));
                sb.op(OpDup, 0, Some(4));
                sb.f(OpFieldMul);
                sb.f(OpFieldMul);
                sb.f(OpFieldMul);
                if i > 0 {
                    sb.cat();
                }
            }
            let v = sb.named("s7");
            for n in &x {
                sb.drop(n);
            }
            sb.take(&v);
        }
        _ => {
            sb.op(OpDup, 0, Some(96));
            sb.op(OpDup, 0, Some(96));
            sb.bitprod(|sb| sb.num(1), 0, 1, 24); // x^2
            sb.op(OpDup, 0, Some(96));
            sb.op(OpDup, 0, Some(96));
            sb.bitprod(|sb| sb.num(1), 0, 1, 24); // x^4
            if form == P2Form::NoGather {
                sb.bitprod(|sb| sb.num(1), 0, 1, 24); // x^6
                sb.bitprod(|sb| sb.num(1), 0, 1, 24); // x^7
            } else {
                sb.cat();
                let idx: Vec<usize> = (0..24).flat_map(|i| [i, 24 + i]).collect();
                sb.gather(&idx, 4); // (x^2, x^4) side by side
                sb.bitprod(|sb| sb.num(3), 0, 2, 24); // x * x^2 * x^4
            }
        }
    }
}

/// The vector form of one permutation of the state on top of the stack (96 bytes).
fn p2_vector(sb: &mut Sb, form: P2Form) {
    let sbox = |sb: &mut Sb| sbox_vec(sb, form);
    fn affine(sb: &mut Sb, m: &str) {
        let s = sb.named("S");
        sb.pick(m);
        sb.take(&s);
        sb.data(&eb(Fe::ONE));
        sb.cat();
        sb.dot(25, 24);
    }
    affine(sb, "MA0");
    for r in 1..4 {
        sbox(sb);
        affine(sb, &format!("MA{r}"));
    }
    sbox(sb);
    affine(sb, "MAZ");
    sb.data(&eb(Fe::ONE));
    sb.cat();
    let v = sb.named("v");
    for j in 0..21 {
        sb.pick(&format!("PR{j}"));
        sb.pick(&v); // S0, 1, s_0 .. s_{j-1}: 25 + j elements
        sb.dot(25 + j, 1);
        // c^7 with four multiplications
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul); // c, c^2
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul); // c, c^2, c^4
        sb.f(OpFieldMul); // c, c^6
        sb.f(OpFieldMul); // c^7
        sb.take(&v);
        sb.swap_top();
        sb.cat();
        sb.name(&v);
    }
    sb.pick("PLAST");
    sb.take(&v);
    sb.dot(46, 24);
    for r in 26..29 {
        sbox(sb);
        affine(sb, &format!("MA{r}"));
    }
    sbox(sb);
    affine(sb, "MAZ");
}

// ---------------------------------------------------------------- the three opcodes in base opcodes

impl Sb {
    /// Names the item `d` below the top.
    fn name_at(&mut self, d: usize, p: &str) -> String {
        let n = self.fresh(p);
        let i = self.st.len() - 1 - d;
        self.st[i].name = Some(n.clone());
        n
    }
    /// How to read elements of `count` x `w` bytes from the named item.
    fn access(&mut self, name: &str, count: usize, w: usize) -> Acc {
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
    fn chunk_rec(&mut self, x: String, len: usize, per: usize, out: &mut Vec<String>) {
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
    fn push_elem(&mut self, a: &Acc, k: usize, w: usize) {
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
    fn release(&mut self, a: Acc) {
        match a {
            Acc::Prov(n, _) | Acc::Whole(n) => self.drop(&n),
            Acc::Chunks(c, _) => c.iter().for_each(|n| self.drop(n)),
        }
    }
    /// Elements lo..hi made by `f` (one item each), concatenated as a balanced tree.
    fn assemble(&mut self, lo: usize, hi: usize, f: &mut dyn FnMut(&mut Sb, usize)) {
        if hi - lo == 1 {
            return f(self, lo);
        }
        let mid = (lo + hi) / 2;
        self.assemble(lo, mid, f);
        self.assemble(mid, hi, f);
        self.cat();
    }
    /// OpFieldDot by single OpFieldMul and OpFieldAdd.
    fn dot_base(&mut self, n: usize, m: usize) {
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
    fn gather_base(&mut self, idx: &[usize], width: usize) {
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
    fn bitprod_base(&mut self, q: &dyn Fn(&mut Sb), lo: u32, n: usize, m: usize) {
        let wb = self.st[self.st.len() - 1].w / (n * m);
        let wi = self.st[self.st.len() - 2].w / m;
        let wo = wi.max(wb);
        let konst = {
            let mut t = Sb { s: vec![], st: self.st.clone(), pay: vec![], ctr: 0, mode: self.mode };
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

impl Sb {
    fn swap_top(&mut self) {
        self.s.push(OpSwap);
        let n = self.st.len();
        self.st.swap(n - 1, n - 2);
    }
}

fn p2_vector_consts(sb: &mut Sb, c: &P2Consts) {
    for (n, m) in &c.aug {
        sb.data(m);
        sb.name(n);
    }
    for (j, r) in c.rows.iter().enumerate() {
        sb.data(&bv(r));
        sb.name(&format!("PR{j}"));
    }
    sb.data(&c.last.iter().flat_map(|r| bv(r)).collect::<Vec<u8>>());
    sb.name("PLAST");
}

/// The base form of one permutation: the state is 24 named slots; returns the new names.
fn p2_base(sb: &mut Sb, x: Vec<String>, form: P2Form) -> Vec<String> {
    fn add(sb: &mut Sb, a: &str, b: &str) -> String {
        sb.pick(a);
        sb.pick(b);
        sb.f(OpFieldAdd);
        sb.named("t")
    }
    fn mulc(sb: &mut Sb, a: &str, c: Fe) -> String {
        sb.pick(a);
        sb.data(&eb(c));
        sb.f(OpFieldMul);
        sb.named("t")
    }
    fn addc(sb: &mut Sb, a: &str, c: Fe) -> String {
        sb.pick(a);
        sb.data(&eb(c));
        sb.f(OpFieldAdd);
        sb.named("t")
    }
    fn pow7(sb: &mut Sb, a: &str) -> String {
        sb.pick(a);
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul);
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul);
        sb.f(OpFieldMul);
        sb.f(OpFieldMul);
        sb.named("t")
    }
    fn drop_all(sb: &mut Sb, v: &[String]) {
        for n in v {
            sb.drop(n);
        }
    }
    fn mext(sb: &mut Sb, x: Vec<String>) -> Vec<String> {
        let mut outs = vec![];
        for c in 0..6 {
            let [x0, x1, x2, x3] = [&x[4 * c], &x[4 * c + 1], &x[4 * c + 2], &x[4 * c + 3]];
            let t0 = add(sb, x0, x1);
            let t1 = add(sb, x2, x3);
            let a = mulc(sb, x1, Fe::new(2));
            let t2 = add(sb, &a, &t1);
            let b = mulc(sb, x3, Fe::new(2));
            let t3 = add(sb, &b, &t0);
            let c4 = mulc(sb, &t1, Fe::new(4));
            let t4 = add(sb, &c4, &t3);
            let d = mulc(sb, &t0, Fe::new(4));
            let t5 = add(sb, &d, &t2);
            let t6 = add(sb, &t3, &t5);
            let t7 = add(sb, &t2, &t4);
            drop_all(sb, &[t0, t1, a, b, c4, d, t2, t3]);
            outs.push([t6, t5, t7, t4]);
        }
        drop_all(sb, &x);
        let mut sums = vec![];
        for j in 0..4 {
            let mut s = add(sb, &outs[0][j], &outs[1][j]);
            for c in 2..6 {
                let t = add(sb, &s, &outs[c][j]);
                sb.drop(&s);
                s = t;
            }
            sums.push(s);
        }
        let mut new = vec![];
        for i in 0..CELLS {
            new.push(add(sb, &outs[i / 4][i % 4], &sums[i % 4]));
        }
        for o in &outs {
            drop_all(sb, o);
        }
        drop_all(sb, &sums);
        new
    }
    let mut x = mext(sb, x);
    for r in 0..29 {
        if !(4..25).contains(&r) {
            let mut y = vec![];
            if form == P2Form::NoDot {
                // the S-boxes of a full round with OpFieldBitProduct on the gathered state
                for i in 0..CELLS {
                    let a = addc(sb, &x[i], rc(r, i));
                    sb.take(&a);
                    if i > 0 {
                        sb.cat();
                    }
                }
                sbox_vec(sb, P2Form::Vector);
                y = split(sb, CELLS);
            } else {
                for i in 0..CELLS {
                    let a = addc(sb, &x[i], rc(r, i));
                    y.push(pow7(sb, &a));
                    sb.drop(&a);
                }
            }
            drop_all(sb, &x);
            x = mext(sb, y);
        } else {
            let a = addc(sb, &x[0], rc(r, 0));
            let s0 = pow7(sb, &a);
            sb.drop(&a);
            sb.drop(&x[0]);
            x[0] = s0;
            let mut sum = add(sb, &x[0], &x[1]);
            for i in 2..CELLS {
                let t = add(sb, &sum, &x[i]);
                sb.drop(&sum);
                sum = t;
            }
            let mut y = vec![];
            for i in 0..CELLS {
                let m = mulc(sb, &x[i], M_INT_DIAG_HZN[i]);
                y.push(add(sb, &sum, &m));
                sb.drop(&m);
            }
            sb.drop(&sum);
            drop_all(sb, &x);
            x = y;
        }
    }
    x
}

/// Cats 8 named slots (left to right) into one 32-byte item on top.
fn cat8(sb: &mut Sb, v: &[String]) {
    sb.pick(&v[0]);
    for n in &v[1..8] {
        sb.pick(n);
        sb.cat();
    }
}

/// Splits the item on top (k elements of 4 bytes) into k named slots; the item is dropped.
fn split(sb: &mut Sb, k: usize) -> Vec<String> {
    let whole = sb.named("w");
    let mut out = vec![];
    for i in 0..k {
        sb.pick(&whole);
        sb.substr(4 * i, 4 * i + 4);
        out.push(sb.named("x"));
    }
    sb.drop(&whole);
    out
}

/// One Merkle opening of RISC Zero (leaf row hashed with the Poseidon2 sponge, then the path).
fn merkle_opening_script(mode: Mode, form: P2Form, o: &Value) -> (Vec<u8>, Vec<u8>, usize) {
    let vector = form.vector();
    let leaf = fes(&o["leaf"]);
    let idx = o["idx"].as_u64().unwrap() as i64;
    let sib: Vec<Vec<Fe>> = o["sib"].as_array().unwrap().iter().map(fes).collect();
    let node = fes(&o["node"]);
    let mut sb = Sb::new(mode);
    let c = p2_consts();
    if vector && form != P2Form::NativeStub {
        p2_vector_consts(&mut sb, &c);
    }
    sb.read(&scriptnum(idx));
    sb.name("idx");
    let mut perms = 0;
    // Leaf: absorb 16 elements at a time, the last block padded with zeros.
    let blocks: Vec<Vec<Fe>> = leaf.chunks(16).map(|c| c.to_vec()).collect();
    let mut cur: Vec<String> = vec![];
    if vector {
        sb.data(&[0u8; 96]);
        for b in &blocks {
            let st = sb.named("st");
            sb.read(&bv(b));
            if b.len() < 16 {
                sb.data(&vec![0u8; 4 * (16 - b.len())]);
                sb.cat();
            }
            sb.take(&st);
            sb.substr(64, 96);
            sb.cat();
            if form != P2Form::NativeStub {
                p2_vector(&mut sb, form);
            }
            perms += 1;
        }
        sb.substr(0, 32);
    } else {
        let mut x: Vec<String> = (0..CELLS)
            .map(|_| {
                sb.data(&eb(Fe::ZERO));
                sb.named("x")
            })
            .collect();
        for b in &blocks {
            for i in 0..16 {
                sb.drop(&x[i]);
                if i < b.len() {
                    sb.read(&eb(b[i]));
                } else {
                    sb.data(&eb(Fe::ZERO));
                }
                x[i] = sb.named("x");
            }
            x = p2_base(&mut sb, x, form);
            perms += 1;
        }
        for n in &x[8..] {
            sb.drop(n);
        }
        cur = x[..8].to_vec();
        cat8(&mut sb, &cur);
    }
    // Path: hash_pair(cur, sibling) or hash_pair(sibling, cur) by the bits of the index.
    for (k, s) in sib.iter().enumerate() {
        if !vector {
            for n in &cur {
                sb.drop(n);
            }
        }
        sb.read(&bv(s));
        sb.bit("idx", k as u32);
        sb.iff(|sb| sb.swap_top());
        sb.cat();
        if vector {
            sb.data(&[0u8; 32]);
            sb.cat();
            if form != P2Form::NativeStub {
                p2_vector(&mut sb, form);
            }
            sb.substr(0, 32);
        } else {
            let mut x = split(&mut sb, 16);
            for _ in 0..8 {
                sb.data(&eb(Fe::ZERO));
                x.push(sb.named("x"));
            }
            let y = p2_base(&mut sb, x, form);
            for n in &y[8..] {
                sb.drop(n);
            }
            cur = y[..8].to_vec();
            cat8(&mut sb, &cur);
        }
        perms += 1;
    }
    sb.read(&bv(&node));
    match form {
        P2Form::NativeStub => sb.op(Op2Drop, 2, None),
        _ => sb.eqv(),
    }
    let (s, p) = sb.finish();
    (s, p, perms)
}

// ---------------------------------------------------------------- helpers shared by the field parts

fn bits_of(n: usize) -> u32 {
    usize::BITS - n.saturating_sub(1).leading_zeros()
}

/// x = g^q from the table g^(2^i): with OpFieldBitProduct, or with one multiplication per set bit.
fn power_from_bits(sb: &mut Sb, vector: bool, q: &str, g: Fe, nbits: u32) {
    let table: Vec<Fe> = (0..nbits).map(|i| g.pow(1usize << i)).collect();
    if vector {
        sb.data(&eb(Fe::ONE));
        sb.data(&bv(&table));
        sb.bitprod(|sb| sb.pick(q), 0, nbits as usize, 1);
    } else {
        sb.data(&eb(Fe::ONE));
        for i in 0..nbits {
            sb.bit(q, i);
            let t = table[i as usize];
            sb.iff(|sb| {
                sb.data(&eb(t));
                sb.f(OpFieldMul);
            });
        }
    }
}

/// Powers 1, y, .., y^(n-1) of the element on top (Dot doubling, as in the Stwo verifier).
fn powers_vector(sb: &mut Sb, n: usize) {
    let w = sb.w();
    let x = sb.named("px");
    let one = if w == 4 { eb(Fe::ONE).to_vec() } else { ee(sb.mode, Ee::ONE) };
    sb.data(&one);
    let v = sb.named("pv");
    let mut len = 1;
    while len < n {
        let take = len.min(n - len);
        sb.pick(&v);
        if take < len {
            sb.substr(0, w * take);
        }
        sb.pick(&x);
        sb.dot(1, take);
        sb.take(&v);
        sb.swap_top();
        sb.cat();
        sb.name(&v);
        len += take;
        if len < n {
            sb.take(&x);
            sb.op(OpDup, 0, Some(w));
            sb.f(OpFieldMul);
            sb.name(&x);
        }
    }
    sb.drop(&x);
    sb.take(&v);
}


// ---------------------------------------------------------------- DEEP-ALI combination (per query)

struct Taps {
    /// group, offset, combo, size, backs
    regs: Vec<(usize, usize, usize, usize, Vec<usize>)>,
    combo_begin: Vec<usize>,
    combos: Vec<Vec<usize>>,
    group_sizes: Vec<usize>,
}

fn taps(d: &Dump) -> Taps {
    let t = &d.j["taps"];
    let us = |v: &Value| nums(v).into_iter().map(|x| x as usize).collect::<Vec<usize>>();
    Taps {
        regs: t["regs"]
            .as_array()
            .unwrap()
            .iter()
            .map(|r| {
                let n = |k: &str| r[k].as_u64().unwrap() as usize;
                (n("group"), n("offset"), n("combo"), n("size"), us(&r["backs"]))
            })
            .collect(),
        combo_begin: us(&t["combo_begin"]),
        combos: t["combos"].as_array().unwrap().iter().map(us).collect(),
        group_sizes: us(&t["group_sizes"]),
    }
}

/// `batch`: with OpFieldBatchInv (the 7-opcode form; vector forms only): one witness value,
/// the inverse of the product of the divisors, instead of one per divisor.
fn deep_script(mode: Mode, vector: bool, batch: bool, d: &Dump, tp: &Taps, q: &Value) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let z = d.ext("z")[0];
    let back_one = fe(d.u("back_one")[0]);
    let mixp = d.ext("tap_mix_pows");
    let chkp = d.ext("check_mix_pows");
    let combo_u = d.ext("combo_u");
    let gen_q = fe(d.u("gen")[0]);
    let rows: Vec<Vec<Fe>> = q["rows"].as_array().unwrap().iter().map(fes).collect();
    let check = fes(&q["check"]);
    let idx = q["idx"].as_u64().unwrap() as usize;
    let want = exts(&q["deep"])[0];
    let nc = tp.combos.len();
    let x = gen_q.pow(idx);
    assert_eq!(x, fe(q["x"].as_u64().unwrap()));
    let xe = Ee::from_subfield(&x);
    let by_combo: Vec<Vec<usize>> = (0..nc).map(|c| (0..tp.regs.len()).filter(|&r| tp.regs[r].2 == c).collect()).collect();
    let col = |r: usize| tp.group_sizes[..tp.regs[r].0].iter().sum::<usize>() + tp.regs[r].1;
    let zb = |b: usize| z * back_one.pow(b);
    // The points z * w^back per combo, then z^4 for the check group.
    let mut zbl: Vec<Ee> = tp.combos.iter().flat_map(|c| c.iter().map(|b| zb(*b))).collect();
    zbl.push(z.pow(4));
    let mut divs: Vec<Ee> = tp.combos.iter().map(|c| c.iter().fold(Ee::ONE, |a, b| a * (xe - zb(*b)))).collect();
    divs.push(xe - z.pow(4));
    let wit: Vec<Ee> = divs.iter().map(|d| d.inv()).collect();
    // Native check that this is RISC Zero's fri_eval_taps.
    {
        let mut ret = Ee::ZERO;
        for c in 0..nc {
            let tot = by_combo[c].iter().fold(Ee::ZERO, |a, r| a + mixp[*r] * rows[tp.regs[*r].0][tp.regs[*r].1]);
            let cu = &combo_u[tp.combo_begin[c]..tp.combo_begin[c + 1]];
            let pe = cu.iter().rev().fold(Ee::ZERO, |a, k| a * xe + *k);
            ret += (tot - pe) * wit[c];
        }
        let tot = chkp.iter().zip(&check).fold(Ee::ZERO, |a, (p, v)| a + *p * *v);
        ret += (tot - combo_u[20]) * wit[nc];
        assert_eq!(ret, want, "native DEEP value");
    }
    let flat_rows: Vec<Fe> = rows.concat();
    let sorted_mix: Vec<Ee> = by_combo.iter().flatten().map(|r| mixp[*r]).collect();
    let mut sb = Sb::new(mode);
    sb.read(&scriptnum(idx as i64));
    sb.name("idx");
    power_from_bits(&mut sb, vector, "idx", gen_q, 20);
    sb.name("x");
    let rows_at = sb.put(&bv(&flat_rows));
    let check_at = sb.put(&bv(&check));
    let mix_at = sb.put(&ev(m, &sorted_mix));
    let chk_at = sb.put(&ev(m, &chkp));
    let cu_at = sb.put(&ev(m, &combo_u));
    let zb_at = sb.put(&ev(m, &zbl));
    let batch = batch && vector;
    let w_at = match batch {
        true => sb.put(&ee(m, divs.iter().fold(Ee::ONE, |a, d| a * *d).inv())),
        false => sb.put(&ev(m, &wit)),
    };
    let want_at = sb.put(&ee(m, want));
    let mut tamper = vec![rows_at + 4 * 7, check_at + 4, mix_at + 16 * 3, cu_at + 16 * 20, w_at, want_at];
    if vector {
        let order: Vec<usize> = by_combo.iter().flatten().map(|r| col(*r)).collect();
        sb.read_at(rows_at, 4 * flat_rows.len());
        sb.gather(&order, 4);
        let g = sb.named("G");
        let mut start = 0;
        for c in 0..nc {
            let k = by_combo[c].len();
            sb.read_at(mix_at + 16 * start, 16 * k);
            sb.pick(&g);
            sb.substr(4 * start, 4 * (start + k));
            sb.dot(k, 1);
            if c > 0 {
                sb.cat();
            }
            start += k;
        }
        sb.read_at(chk_at, 16 * chkp.len());
        sb.read_at(check_at, 4 * check.len());
        sb.dot(check.len(), 1);
        sb.cat();
        let tot = sb.named("TOT");
        sb.drop(&g);
        // poly_eval of combo_u at x for every combo: one Dot over the zero-padded matrix.
        let mut pad = vec![];
        for c in 0..nc {
            let cu = &combo_u[tp.combo_begin[c]..tp.combo_begin[c + 1]];
            pad.extend(cu.iter().copied());
            pad.extend(vec![Ee::ZERO; 6 - cu.len()]);
        }
        let pad_at = sb.put(&ev(m, &pad));
        tamper.push(pad_at + 16 * 7);
        sb.read_at(pad_at, 16 * pad.len());
        sb.pick("x");
        powers_vector(&mut sb, 6);
        sb.dot(6, nc);
        sb.read_at(cu_at + 16 * 20, 16);
        sb.cat();
        let pe = sb.named("PE");
        // numerators tot - pe: one Dot with weights (1, -1)
        sb.take(&tot);
        sb.take(&pe);
        sb.cat();
        let il: Vec<usize> = (0..=nc).flat_map(|i| [i, nc + 1 + i]).collect();
        sb.gather(&il, 16);
        sb.data(&[eb(Fe::ONE), eb(Fe::new(P - 1))].concat());
        sb.dot(2, nc + 1);
        let num = sb.named("NUM");
        // x - z w^b for every point: one Dot of rows (1, zb) with (x, -1)
        let pairs: Vec<Ee> = zbl.iter().flat_map(|v| [Ee::ONE, *v]).collect();
        let pairs_at = sb.put(&ev(m, &pairs));
        tamper.push(pairs_at + 16 * 3);
        sb.read_at(pairs_at, 16 * pairs.len());
        sb.pick("x");
        sb.data(&eb(Fe::new(P - 1)));
        sb.cat();
        sb.dot(2, zbl.len());
        sb.data(&ee(m, Ee::ONE));
        sb.cat();
        let ds = sb.named("DS");
        // products per combo: OpFieldBitProduct over the gathered differences (padded with 1)
        let one = zbl.len();
        let mut first = vec![];
        let mut rest = vec![];
        let mut at = 0;
        for c in 0..=nc {
            let k = if c < nc { tp.combos[c].len() } else { 1 };
            first.push(at);
            for i in 1..6 {
                rest.push(if i < k { at + i } else { one });
            }
            at += k;
        }
        sb.pick(&ds);
        sb.gather(&first, 16);
        sb.take(&ds);
        sb.gather(&rest, 16);
        sb.bitprod(|sb| sb.num(31), 0, 5, nc + 1);
        let dn = sb.named("D");
        if batch {
            // all inverses from one witness value, checked inside OpFieldBatchInv
            sb.read_at(w_at, 16);
            sb.batch_inv(nc + 1);
            let w = sb.named("W");
            sb.take(&num);
            sb.take(&w);
            sb.dot(nc + 1, 1);
        } else {
            // the witness inverses: d * w = 1 for all at once
            sb.read_at(w_at, 16 * wit.len());
            let w = sb.named("W");
            sb.take(&dn);
            sb.pick(&w);
            sb.bitprod(|sb| sb.num(1), 0, 1, nc + 1);
            sb.data(&ev(m, &vec![Ee::ONE; nc + 1]));
            sb.eqv();
            sb.take(&num);
            sb.take(&w);
            sb.dot(nc + 1, 1);
        }
    } else {
        tamper.push(zb_at + 16 * 2);
        tamper.push(cu_at + 16);
        let mut pos = 0;
        let mut zpos = 0;
        for c in 0..=nc {
            // tot
            let terms: Vec<(usize, usize)> = if c < nc {
                by_combo[c]
                    .iter()
                    .map(|r| {
                        pos += 1;
                        (mix_at + 16 * (pos - 1), rows_at + 4 * col(*r))
                    })
                    .collect()
            } else {
                (0..check.len()).map(|i| (chk_at + 16 * i, check_at + 4 * i)).collect()
            };
            for (i, (a, b)) in terms.iter().enumerate() {
                sb.read_at(*a, 16);
                sb.read_at(*b, 4);
                sb.f(OpFieldMul);
                if i > 0 {
                    sb.f(OpFieldAdd);
                }
            }
            // poly_eval(combo_u, x) by Horner
            if c < nc {
                let (b0, b1) = (tp.combo_begin[c], tp.combo_begin[c + 1]);
                sb.read_at(cu_at + 16 * (b1 - 1), 16);
                for k in (b0..b1 - 1).rev() {
                    sb.pick("x");
                    sb.f(OpFieldMul);
                    sb.read_at(cu_at + 16 * k, 16);
                    sb.f(OpFieldAdd);
                }
            } else {
                sb.read_at(cu_at + 16 * 20, 16);
            }
            sb.f(OpFieldSub);
            let num = sb.named("num");
            // divisor
            let k = if c < nc { tp.combos[c].len() } else { 1 };
            for i in 0..k {
                sb.pick("x");
                sb.read_at(zb_at + 16 * zpos, 16);
                zpos += 1;
                sb.f(OpFieldSub);
                if i > 0 {
                    sb.f(OpFieldMul);
                }
            }
            let dn = sb.named("d");
            sb.read_at(w_at + 16 * c, 16);
            let w = sb.named("w");
            sb.pick(&dn);
            sb.pick(&w);
            sb.f(OpFieldMul);
            sb.data(&ee(m, Ee::ONE));
            sb.eqv();
            sb.drop(&dn);
            sb.take(&num);
            sb.take(&w);
            sb.f(OpFieldMul);
            if c > 0 {
                sb.take("ret");
                sb.f(OpFieldAdd);
            }
            sb.name("ret");
        }
    }
    sb.read_at(want_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- FRI: one fold (per query and round)

fn interp_matrix() -> Vec<Vec<Fe>> {
    // coefficients = M . values, as risc0's interpolate_ntt followed by bit_reverse
    let cols: Vec<Vec<Fe>> = (0..16)
        .map(|j| {
            let mut v = vec![Fe::ZERO; 16];
            v[j] = Fe::ONE;
            risc0_zkp::core::ntt::interpolate_ntt::<Fe, Fe>(&mut v);
            risc0_zkp::core::ntt::bit_reverse(&mut v);
            v
        })
        .collect();
    (0..16).map(|k| (0..16).map(|j| cols[j][k]).collect()).collect()
}

fn bitrev(i: usize, bits: u32) -> usize {
    if bits == 0 { 0 } else { i.reverse_bits() >> (usize::BITS - bits) }
}

/// OpFieldFold as the engine computes it: adjacent pairs (e, o) become
/// (e + o) + alpha * t * (e - o), alpha squared after each layer; twiddles layer by layer.
fn fold_native(vals: &[Ee], tw: &[Fe], alpha: Ee) -> Ee {
    let (mut cur, mut a, mut off) = (vals.to_vec(), alpha, 0);
    while cur.len() > 1 {
        let half = cur.len() / 2;
        cur = (0..half).map(|j| cur[2 * j] + cur[2 * j + 1] + (cur[2 * j] - cur[2 * j + 1]) * tw[off + j] * a).collect();
        off += half;
        if cur.len() > 1 {
            a = a * a;
        }
    }
    cur[0]
}

/// The constants of the 15 twiddles of a 16-to-1 OpFieldFold of risc0's row: the row's
/// element k sits at x0 w16^k; in bit-reversed order the pairs of layer l are
/// +-x0^(2^l) w16^(2^l k), and the twiddle is 1 / (x0^(2^l) w16^(2^l k)) = inv_x0^(2^l) c.
fn fold_consts() -> (Vec<Fe>, Vec<usize>) {
    let w16_inv = Fe::ROU_REV[4];
    let (mut c, mut layer) = (vec![], vec![]);
    for l in 0..4u32 {
        let n = 16usize >> l;
        for j in 0..n / 2 {
            let k = bitrev(2 * j, 4 - l);
            c.push(w16_inv.pow((1usize << l) * k));
            layer.push(l as usize);
        }
    }
    (c, layer)
}

/// `fold_op`: with OpFieldFold (the 7-opcode form; vector forms only).
fn fold_script(mode: Mode, vector: bool, fold_op: bool, d: &Dump, f: &Value) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let domain = f["domain"].as_u64().unwrap() as usize;
    let pos = f["pos"].as_u64().unwrap() as usize;
    let data = fes(&f["data"]);
    let goal_in = exts(&f["goal_in"])[0];
    let goal_out = exts(&f["goal_out"])[0];
    let mix = d.j["fri_mix"]
        .as_array()
        .unwrap()
        .iter()
        .find(|x| x["domain"].as_u64().unwrap() as usize == domain)
        .map(|x| exts(&x["mix"])[0])
        .unwrap();
    let root_po2 = bits_of(16 * domain);
    let w = Fe::ROU_REV[root_po2 as usize];
    let (quot, group) = (pos / domain, pos % domain);
    assert_eq!(w.pow(group), fe(f["inv_wk"].as_u64().unwrap()));
    let vals: Vec<Ee> = (0..16).map(|i| ext(&[data[i], data[16 + i], data[32 + i], data[48 + i]])).collect();
    assert_eq!(vals[quot], goal_in);
    let mt = interp_matrix();
    let y = mix * w.pow(group);
    let coeffs: Vec<Ee> = (0..16).map(|k| (0..16).fold(Ee::ZERO, |a, j| a + vals[j] * mt[k][j])).collect();
    assert_eq!(coeffs.iter().rev().fold(Ee::ZERO, |a, c| a * y + *c), goal_out, "native fold");
    // The same fold by OpFieldFold's rule: values in bit-reversed order, twiddles 1/x;
    // the result is 16 times risc0's (no halving per layer).
    let (consts, layer) = fold_consts();
    let inv_x0 = w.pow(group);
    let tw: Vec<Fe> = consts.iter().zip(&layer).map(|(c, l)| *c * inv_x0.pow(1 << l)).collect();
    let rev_vals: Vec<Ee> = (0..16).map(|i| vals[bitrev(i, 4)]).collect();
    assert_eq!(fold_native(&rev_vals, &tw, mix), goal_out * Fe::new(16), "native OpFieldFold rule");
    let order: [usize; 4] = if m == Mode::Tower { [0, 2, 1, 3] } else { [0, 1, 2, 3] };
    let fold_op = fold_op && vector;

    let mut sb = Sb::new(mode);
    sb.read(&scriptnum(pos as i64));
    let p = sb.named("pos");
    sb.pick(&p);
    sb.num(domain as i64);
    sb.op(OpDiv, 2, Some(0));
    sb.name("quot");
    sb.take(&p);
    sb.num(domain as i64);
    sb.op(OpMod, 2, Some(0));
    sb.name("group");
    let data_at = sb.put(&bv(&data));
    let gin_at = sb.put(&ee(m, goal_in));
    let mix_at = sb.put(&ee(m, mix));
    let want_at = sb.put(&ee(m, goal_out));
    let tamper = vec![data_at + 4 * 5, data_at + 4 * (16 * 2 + quot), gin_at, mix_at, want_at];
    if fold_op {
        // twiddles: inv_x0^(2^l), l = 0..3, in one OpFieldBitProduct from the bits of group,
        // spread to the 15 pairs and multiplied by the constants
        let nb = bits_of(domain) as usize;
        sb.data(&bv(&[Fe::ONE; 4]));
        let bases: Vec<Fe> = (0..4).flat_map(|l| (0..nb).map(move |i| w.pow(1usize << (l + i)))).collect();
        sb.data(&bv(&bases));
        sb.bitprod(|sb| sb.pick("group"), 0, nb, 4);
        sb.gather(&layer, 4);
        sb.data(&bv(&consts));
        sb.bitprod(|sb| sb.num(1), 0, 1, 15);
        let tw = sb.named("TW");
        // the 16 values in bit-reversed order, then the fold; it checks the opened value
        // at bitrev(quot) against the goal
        sb.read_at(data_at, 4 * 64);
        let idx: Vec<usize> = (0..16).flat_map(|i| order.map(|j| 16 * j + bitrev(i, 4))).collect();
        sb.gather(&idx, 4);
        sb.take(&tw);
        sb.read_at(mix_at, 16);
        sb.read_at(gin_at, 16);
        sb.fold_op(|sb| {
            for i in 0..4u32 {
                sb.bit("quot", i);
                if i < 3 {
                    sb.num(1 << (3 - i));
                    sb.op(OpMul, 2, Some(0));
                }
                if i > 0 {
                    sb.op(OpAdd, 2, Some(0));
                }
            }
        });
        sb.data(&eb(Fe::new(16).inv()));
        sb.f(OpFieldMul);
        sb.read_at(want_at, 16);
        sb.eqv();
        let (s, p) = sb.finish();
        return (s, p, tamper);
    }
    // y = mix * w^group
    sb.read_at(mix_at, 16);
    power_from_bits(&mut sb, vector, "group", w, bits_of(domain));
    sb.f(OpFieldMul);
    sb.name("y");
    if vector {
        sb.read_at(data_at, 4 * 64);
        let idx: Vec<usize> = (0..16).flat_map(|i| order.map(|j| 16 * j + i)).collect();
        sb.gather(&idx, 4);
        let de = sb.named("DE");
        // the goal: element quot
        sb.pick(&de);
        sb.pick("quot");
        sb.num(16);
        sb.op(OpMul, 2, Some(0));
        sb.op(OpDup, 0, Some(0));
        sb.num(16);
        sb.op(OpAdd, 2, Some(0));
        sb.op(OpSubstr, 3, Some(16));
        sb.read_at(gin_at, 16);
        sb.eqv();
        sb.data(&mt.iter().flat_map(|r| bv(r)).collect::<Vec<u8>>());
        sb.take(&de);
        sb.dot(16, 16);
        sb.pick("y");
        powers_vector(&mut sb, 16);
        sb.dot(16, 1);
    } else {
        // the goal: the four coordinates of element quot, read at computed offsets
        for (k, j) in order.iter().enumerate() {
            sb.pick("quot");
            sb.num(4);
            sb.op(OpMul, 2, Some(0));
            sb.num((data_at + 64 * j) as i64);
            sb.op(OpAdd, 2, Some(0));
            sb.op(OpDup, 0, Some(0));
            sb.num(4);
            sb.op(OpAdd, 2, Some(0));
            sb.op(OpTxPayloadSubstr, 2, Some(4));
            if k > 0 {
                sb.cat();
            }
        }
        sb.read_at(gin_at, 16);
        sb.eqv();
        // the 16 values, then risc0's inverse butterflies (twiddle 1 needs no multiplication)
        let mut v: Vec<String> = (0..16)
            .map(|i| {
                for (k, j) in order.iter().enumerate() {
                    sb.read_at(data_at + 4 * (16 * j + i), 4);
                    if k > 0 {
                        sb.cat();
                    }
                }
                sb.named("v")
            })
            .collect();
        fn rev(sb: &mut Sb, v: &mut [String], n: usize) {
            if n == 0 {
                return;
            }
            let half = v.len() / 2;
            let step = Fe::ROU_REV[n];
            let mut cur = Fe::ONE;
            for i in 0..half {
                let (a, b) = (v[i].clone(), v[i + half].clone());
                sb.pick(&a);
                sb.pick(&b);
                sb.f(OpFieldAdd);
                let s = sb.named("v");
                sb.take(&a);
                sb.take(&b);
                sb.f(OpFieldSub);
                if cur != Fe::ONE {
                    sb.data(&eb(cur));
                    sb.f(OpFieldMul);
                }
                let t = sb.named("v");
                v[i] = s;
                v[i + half] = t;
                cur *= step;
            }
            let (lo, hi) = v.split_at_mut(half);
            rev(sb, lo, n - 1);
            rev(sb, hi, n - 1);
        }
        rev(&mut sb, &mut v, 4);
        let v: Vec<String> = (0..16).map(|i| v[(i as u8).reverse_bits() as usize >> 4].clone()).collect();
        // Horner at y, then the 1/16 of the inverse transform once at the end
        sb.take(&v[15]);
        for k in (0..15).rev() {
            sb.pick("y");
            sb.f(OpFieldMul);
            sb.take(&v[k]);
            sb.f(OpFieldAdd);
        }
        sb.data(&eb(Fe::new(16).inv()));
        sb.f(OpFieldMul);
    }
    sb.read_at(want_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- FRI: the final polynomial (per query)

fn final_script(mode: Mode, vector: bool, d: &Dump, fin: &Value) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let deg = d.j["final_degree"].as_u64().unwrap() as usize;
    let fc = fes(&d.j["final_coeffs"]);
    let coeffs: Vec<Ee> = (0..deg).map(|i| ext(&[fc[i], fc[deg + i], fc[2 * deg + i], fc[3 * deg + i]])).collect();
    let pos = fin["pos"].as_u64().unwrap() as usize;
    let want = exts(&fin["fx"])[0];
    let g = Fe::ROU_FWD[8];
    let x = g.pow(pos);
    assert_eq!(x, fe(fin["x"].as_u64().unwrap()));
    assert_eq!(coeffs.iter().rev().fold(Ee::ZERO, |a, c| a * x + *c), want, "native final");
    let mut sb = Sb::new(mode);
    sb.read(&scriptnum(pos as i64));
    sb.name("pos");
    power_from_bits(&mut sb, vector, "pos", g, 8);
    sb.name("x");
    let c_at = sb.put(&ev(m, &coeffs));
    let want_at = sb.put(&ee(m, want));
    let tamper = vec![c_at + 16 * 7, c_at + 16 * 63, want_at];
    if vector {
        sb.read_at(c_at, 16 * deg);
        sb.pick("x");
        powers_vector(&mut sb, deg);
        sb.dot(deg, 1);
    } else {
        sb.read_at(c_at + 16 * (deg - 1), 16);
        for k in (0..deg - 1).rev() {
            sb.pick("x");
            sb.f(OpFieldMul);
            sb.read_at(c_at + 16 * k, 16);
            sb.f(OpFieldAdd);
        }
    }
    sb.read_at(want_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- DEEP: the U polynomials at z (once)

fn evalu_script(mode: Mode, vector: bool, d: &Dump, tp: &Taps) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let z = d.ext("z")[0];
    let cu = d.ext("coeff_u");
    let want = d.ext("eval_u");
    let back_one = fe(d.u("back_one")[0]);
    // reg r: coefficients start[r]..start[r]+size; its values at the same indices of eval_u
    let mut start = vec![];
    let mut acc = 0;
    for r in &tp.regs {
        start.push(acc);
        acc += r.3;
        assert_eq!(r.4, tp.combos[r.2], "a reg's backs are its combo's backs");
    }
    for (r, reg) in tp.regs.iter().enumerate() {
        for (i, b) in reg.4.iter().enumerate() {
            let x = z * back_one.pow(*b);
            let v = cu[start[r]..start[r] + reg.3].iter().rev().fold(Ee::ZERO, |a, c| a * x + *c);
            assert_eq!(v, want[start[r] + i], "native U value");
        }
    }
    let mut backs: Vec<usize> = tp.combos.iter().flatten().copied().collect();
    backs.sort();
    backs.dedup();
    let bpos = |b: usize| backs.iter().position(|x| *x == b).unwrap();
    let mut sb = Sb::new(mode);
    let cu_at = sb.put(&ev(m, &cu[..acc]));
    let z_at = sb.put(&ee(m, z));
    let mut tamper = vec![cu_at + 16 * 5, z_at];
    if vector {
        // rows (z w^b)^k for every back b: powers of z, tiled, times the constants w^(b k)
        sb.read_at(z_at, 16);
        powers_vector(&mut sb, 6);
        let tile: Vec<usize> = backs.iter().flat_map(|_| 0..6).collect();
        sb.gather(&tile, 16);
        let table: Vec<Fe> = backs.iter().flat_map(|b| (0..6).map(move |k| back_one.pow(b * k))).collect();
        sb.data(&bv(&table));
        sb.bitprod(|sb| sb.num(1), 0, 1, table.len());
        let wall = sb.named("W");
        sb.read_at(cu_at, 16 * acc);
        let c = sb.named("C");
        for (ci, combo) in tp.combos.iter().enumerate() {
            let regs: Vec<usize> = (0..tp.regs.len()).filter(|&r| tp.regs[r].2 == ci).collect();
            let s = combo.len();
            let cidx: Vec<usize> = regs.iter().flat_map(|r| start[*r]..start[*r] + s).collect();
            sb.pick(&c);
            sb.gather(&cidx, 16);
            let cc = sb.named("CC");
            for (i, b) in combo.iter().enumerate() {
                let expect: Vec<Ee> = regs.iter().map(|r| want[start[*r] + i]).collect();
                sb.pick(&cc);
                if s > 1 {
                    // all regs of the combo at the point z w^b: one Dot
                    sb.pick(&wall);
                    sb.substr(16 * 6 * bpos(*b), 16 * (6 * bpos(*b) + s));
                    sb.dot(s, regs.len());
                }
                let at = sb.put(&ev(m, &expect));
                tamper.push(at);
                sb.read_at(at, 16 * expect.len());
                sb.eqv();
            }
            sb.drop(&cc);
        }
    } else {
        for b in &backs {
            sb.read_at(z_at, 16);
            sb.data(&eb(back_one.pow(*b)));
            sb.f(OpFieldMul);
            sb.name(&format!("xb{b}"));
        }
        let want_at = sb.put(&ev(m, &want));
        tamper.push(want_at + 16 * 100);
        for (r, reg) in tp.regs.iter().enumerate() {
            let s = reg.3;
            for (i, b) in reg.4.iter().enumerate() {
                sb.read_at(cu_at + 16 * (start[r] + s - 1), 16);
                for k in (0..s - 1).rev() {
                    sb.pick(&format!("xb{b}"));
                    sb.f(OpFieldMul);
                    sb.read_at(cu_at + 16 * (start[r] + k), 16);
                    sb.f(OpFieldAdd);
                }
                sb.read_at(want_at + 16 * (start[r] + i), 16);
                sb.eqv();
            }
        }
    }
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- the constraint polynomial (once)

#[derive(Clone, Copy, PartialEq, Debug)]
enum Fk {
    Get(usize),
    Const(u32),
    Global(usize, usize),
    Add(usize, usize),
    Sub(usize, usize),
    Mul(usize, usize),
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Mk {
    True,
    Eqz(usize, usize),
    Cond(usize, usize, usize),
}

struct Poly {
    fk: Vec<Fk>,
    fv: Vec<Ee>,
    base: Vec<bool>,
    mk: Vec<Mk>,
    mv: Vec<(Ee, Ee)>,
    ret: usize,
}

fn poly_native(d: &Dump) -> Poly {
    let steps = d.j["poly_ext"]["steps"].as_array().unwrap();
    let ret = d.j["poly_ext"]["ret"].as_u64().unwrap() as usize;
    let mix = d.ext("poly_mix")[0];
    let u = d.ext("eval_u");
    let out = fes(&d.j["globals"]);
    let amix = fes(&d.j["accum_mix"]);
    let args: [&[Fe]; 2] = [&out[..32], &amix];
    let mut p = Poly { fk: vec![], fv: vec![], base: vec![], mk: vec![], mv: vec![], ret };
    for s in steps {
        let a = s.as_array().unwrap();
        let n = |i: usize| a[i].as_u64().unwrap() as usize;
        let (fk, v, b) = match a[0].as_str().unwrap() {
            "Const" => (Fk::Const(n(1) as u32), Ee::from_subfield(&Fe::new(n(1) as u32)), true),
            "Get" => (Fk::Get(n(1)), u[n(1)], false),
            "GetGlobal" => (Fk::Global(n(1), n(2)), Ee::from_subfield(&args[n(1)][n(2)]), true),
            "Add" => (Fk::Add(n(1), n(2)), p.fv[n(1)] + p.fv[n(2)], p.base[n(1)] && p.base[n(2)]),
            "Sub" => (Fk::Sub(n(1), n(2)), p.fv[n(1)] - p.fv[n(2)], p.base[n(1)] && p.base[n(2)]),
            "Mul" => (Fk::Mul(n(1), n(2)), p.fv[n(1)] * p.fv[n(2)], p.base[n(1)] && p.base[n(2)]),
            "True" => {
                p.mk.push(Mk::True);
                p.mv.push((Ee::ZERO, Ee::ONE));
                continue;
            }
            "AndEqz" => {
                let (c, i) = (p.mv[n(1)], p.fv[n(2)]);
                p.mk.push(Mk::Eqz(n(1), n(2)));
                p.mv.push((c.0 + c.1 * i, c.1 * mix));
                continue;
            }
            "AndCond" => {
                let (c, cond, inner) = (p.mv[n(1)], p.fv[n(2)], p.mv[n(3)]);
                p.mk.push(Mk::Cond(n(1), n(2), n(3)));
                p.mv.push((c.0 + cond * inner.0 * c.1, c.1 * inner.1));
                continue;
            }
            other => panic!("step {other}"),
        };
        p.fk.push(fk);
        p.fv.push(v);
        p.base.push(b);
    }
    assert_eq!(p.mv[ret].0, d.ext("result")[0], "native constraint polynomial");
    assert!(p.fk.iter().zip(&p.base).all(|(k, b)| matches!(k, Fk::Const(_) | Fk::Global(..)) == *b), "only leaves are base");
    p
}

fn poly_script(mode: Mode, vector: bool, d: &Dump, p: &Poly) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let u = d.ext("eval_u");
    let out = fes(&d.j["globals"]);
    let amix = fes(&d.j["accum_mix"]);
    let args: Vec<Fe> = [&out[..32], &amix[..]].concat();
    let arg_at = |a: usize, o: usize| if a == 0 { o } else { 32 + o };
    let mix = d.ext("poly_mix")[0];
    let want = d.ext("result")[0];
    let nf = p.fk.len();
    let mut sb = Sb::new(mode);
    let u_at = sb.put(&ev(m, &u));
    let args_at = sb.put(&bv(&args));
    let pm_at = sb.put(&ee(m, mix));
    let want_at = sb.put(&ee(m, want));
    let mp: Vec<Ee> = p.mv.iter().flat_map(|(t, k)| [*t, *k]).collect();
    let mp_at = sb.put(&ev(m, &mp));
    let first_get = p.fk.iter().find_map(|k| if let Fk::Get(t) = k { Some(*t) } else { None }).unwrap();
    let first_global = p.fk.iter().find_map(|k| if let Fk::Global(a, o) = k { Some(arg_at(*a, *o)) } else { None }).unwrap();
    let first_op = (0..nf).find(|&f| matches!(p.fk[f], Fk::Mul(..))).unwrap();
    let mut tamper = vec![u_at + 16 * first_get, args_at + 4 * first_global, pm_at, want_at, mp_at + 32 * 7];
    let operands = |f: usize| match p.fk[f] {
        Fk::Add(a, b) | Fk::Sub(a, b) | Fk::Mul(a, b) => (a, b),
        _ => unreachable!(),
    };
    if vector {
        // The pool: the leaves (from their sources), then the witnessed results by class.
        let cls = |pred: &dyn Fn(Fk) -> bool| (0..nf).filter(|&f| pred(p.fk[f])).collect::<Vec<usize>>();
        let is_ee = |a: usize, b: usize| !p.base[a] && !p.base[b];
        let gets = cls(&|k| matches!(k, Fk::Get(_)));
        let consts = cls(&|k| matches!(k, Fk::Const(_)));
        let globals = cls(&|k| matches!(k, Fk::Global(..)));
        let mul_ee = cls(&|k| matches!(k, Fk::Mul(a, b) if is_ee(a, b)));
        let mul_eb = cls(&|k| matches!(k, Fk::Mul(a, b) if !is_ee(a, b)));
        let adds = cls(&|k| matches!(k, Fk::Add(..)));
        let subs = cls(&|k| matches!(k, Fk::Sub(..)));
        let order: Vec<usize> = [&gets[..], &consts, &globals, &mul_ee, &mul_eb, &adds, &subs].concat();
        assert_eq!(order.len(), nf);
        let mut pos = vec![0; nf];
        for (i, f) in order.iter().enumerate() {
            pos[*f] = i;
        }
        let nleaf = gets.len() + consts.len() + globals.len();
        let wit_at = sb.put(&ev(m, &order[nleaf..].iter().map(|f| p.fv[*f]).collect::<Vec<_>>()));
        tamper.push(wit_at + 16 * 10);
        tamper.push(wit_at + 16 * (mul_ee.len() + mul_eb.len() + 5));
        let sec = |from: usize| wit_at + 16 * (from - nleaf);
        sb.read_at(u_at, 16 * u.len());
        sb.gather(&gets.iter().map(|f| if let Fk::Get(t) = p.fk[*f] { t } else { 0 }).collect::<Vec<_>>(), 16);
        sb.data(&ev(m, &consts.iter().map(|f| p.fv[*f]).collect::<Vec<_>>()));
        sb.cat();
        sb.read_at(args_at, 4 * args.len());
        let gi: Vec<usize> = globals
            .iter()
            .flat_map(|f| if let Fk::Global(a, o) = p.fk[*f] { [arg_at(a, o), 65535, 65535, 65535] } else { unreachable!() })
            .collect();
        sb.gather(&gi, 4);
        sb.cat();
        sb.read_at(wit_at, 16 * (nf - nleaf));
        sb.cat();
        let pool = sb.named("POOL");
        let mut at = nleaf;
        // products of two extension elements: one OpFieldBitProduct
        sb.pick(&pool);
        sb.gather(&mul_ee.iter().map(|f| pos[operands(*f).0]).collect::<Vec<_>>(), 16);
        sb.pick(&pool);
        sb.gather(&mul_ee.iter().map(|f| pos[operands(*f).1]).collect::<Vec<_>>(), 16);
        sb.bitprod(|sb| sb.num(1), 0, 1, mul_ee.len());
        sb.read_at(sec(at), 16 * mul_ee.len());
        sb.eqv();
        at += mul_ee.len();
        // extension times base: the base operand gathered as its 4-byte first coordinate
        let (e, b): (Vec<usize>, Vec<usize>) = mul_eb
            .iter()
            .map(|f| {
                let (a, b) = operands(*f);
                if p.base[a] { (pos[b], 4 * pos[a]) } else { (pos[a], 4 * pos[b]) }
            })
            .unzip();
        sb.pick(&pool);
        sb.gather(&e, 16);
        sb.pick(&pool);
        sb.gather(&b, 4);
        sb.bitprod(|sb| sb.num(1), 0, 1, mul_eb.len());
        sb.read_at(sec(at), 16 * mul_eb.len());
        sb.eqv();
        at += mul_eb.len();
        // sums and differences: one Dot each, weights (1, 1) and (1, -1)
        for (list, neg) in [(&adds, false), (&subs, true)] {
            let il: Vec<usize> = list.iter().flat_map(|f| [pos[operands(*f).0], pos[operands(*f).1]]).collect();
            sb.pick(&pool);
            sb.gather(&il, 16);
            sb.data(&[eb(Fe::ONE), eb(if neg { Fe::new(P - 1) } else { Fe::ONE })].concat());
            sb.dot(2, list.len());
            sb.read_at(sec(at), 16 * list.len());
            sb.eqv();
            at += list.len();
        }
        // the mix chain, witnessed too: tot at 2m, mul at 2m + 1
        sb.read_at(mp_at, 16 * mp.len());
        let mpn = sb.named("MP");
        let eqz: Vec<usize> = (0..p.mk.len()).filter(|&i| matches!(p.mk[i], Mk::Eqz(..))).collect();
        let cnd: Vec<usize> = (0..p.mk.len()).filter(|&i| matches!(p.mk[i], Mk::Cond(..))).collect();
        let trues: Vec<usize> = (0..p.mk.len()).filter(|&i| p.mk[i] == Mk::True).collect();
        sb.pick(&mpn);
        sb.gather(&trues.iter().flat_map(|i| [2 * i, 2 * i + 1]).collect::<Vec<_>>(), 16);
        sb.data(&ev(m, &trues.iter().flat_map(|_| [Ee::ZERO, Ee::ONE]).collect::<Vec<_>>()));
        sb.eqv();
        let sum_check = |sb: &mut Sb, k: usize, outs: Vec<usize>| {
            // [first, second] on top: first + second == MP[outs], element by element
            sb.cat();
            sb.gather(&(0..k).flat_map(|i| [i, k + i]).collect::<Vec<usize>>(), 16);
            sb.data(&[eb(Fe::ONE), eb(Fe::ONE)].concat());
            sb.dot(2, k);
            sb.pick(&mpn);
            sb.gather(&outs, 16);
            sb.eqv();
        };
        {
            let k = eqz.len();
            let (ch, inn): (Vec<usize>, Vec<usize>) =
                eqz.iter().map(|i| if let Mk::Eqz(c, f) = p.mk[*i] { (c, f) } else { unreachable!() }).unzip();
            sb.pick(&mpn);
            sb.gather(&ch.iter().map(|c| 2 * c + 1).collect::<Vec<_>>(), 16);
            let mc = sb.named("MC");
            sb.pick(&mc);
            sb.pick(&pool);
            sb.gather(&inn.iter().map(|f| pos[*f]).collect::<Vec<_>>(), 16);
            sb.bitprod(|sb| sb.num(1), 0, 1, k);
            sb.pick(&mpn);
            sb.gather(&ch.iter().map(|c| 2 * c).collect::<Vec<_>>(), 16);
            sb.swap_top();
            sum_check(&mut sb, k, eqz.iter().map(|i| 2 * i).collect());
            sb.take(&mc);
            sb.read_at(pm_at, 16);
            sb.dot(1, k);
            sb.pick(&mpn);
            sb.gather(&eqz.iter().map(|i| 2 * i + 1).collect::<Vec<_>>(), 16);
            sb.eqv();
        }
        {
            let k = cnd.len();
            let tr: Vec<(usize, usize, usize)> =
                cnd.iter().map(|i| if let Mk::Cond(c, f, n) = p.mk[*i] { (c, f, n) } else { unreachable!() }).collect();
            sb.take(&pool);
            sb.gather(&tr.iter().map(|t| pos[t.1]).collect::<Vec<_>>(), 16);
            sb.pick(&mpn);
            sb.gather(&tr.iter().flat_map(|t| [2 * t.2, 2 * t.0 + 1]).collect::<Vec<_>>(), 16);
            sb.bitprod(|sb| sb.num(3), 0, 2, k);
            sb.pick(&mpn);
            sb.gather(&tr.iter().map(|t| 2 * t.0).collect::<Vec<_>>(), 16);
            sb.swap_top();
            sum_check(&mut sb, k, cnd.iter().map(|i| 2 * i).collect());
            sb.pick(&mpn);
            sb.gather(&tr.iter().map(|t| 2 * t.0 + 1).collect::<Vec<_>>(), 16);
            sb.pick(&mpn);
            sb.gather(&tr.iter().map(|t| 2 * t.2 + 1).collect::<Vec<_>>(), 16);
            sb.bitprod(|sb| sb.num(1), 0, 1, k);
            sb.pick(&mpn);
            sb.gather(&cnd.iter().map(|i| 2 * i + 1).collect::<Vec<_>>(), 16);
            sb.eqv();
        }
        sb.take(&mpn);
        sb.substr(32 * p.ret, 32 * p.ret + 16);
    } else {
        // One field operation per step on values read from the payload; each result is
        // the witnessed value, checked (the base stack holds 244 items, the circuit needs
        // more than 400 live values).
        let wit_at = sb.put(&ev(m, &p.fv));
        tamper.push(wit_at + 16 * first_op);
        let rd = |sb: &mut Sb, f: usize| match p.fk[f] {
            Fk::Get(t) => sb.read_at(u_at + 16 * t, 16),
            Fk::Const(c) => sb.data(&eb(Fe::new(c))),
            Fk::Global(a, o) => sb.read_at(args_at + 4 * arg_at(a, o), 4),
            _ => sb.read_at(wit_at + 16 * f, 16),
        };
        let tot = |i: usize| mp_at + 32 * i;
        let mul = |i: usize| mp_at + 32 * i + 16;
        let mut mi = 0;
        let mut fi = 0;
        for s in d.j["poly_ext"]["steps"].as_array().unwrap() {
            match s[0].as_str().unwrap() {
                "True" => {
                    sb.read_at(tot(mi), 32);
                    sb.data(&ev(m, &[Ee::ZERO, Ee::ONE]));
                    sb.eqv();
                    mi += 1;
                }
                "AndEqz" => {
                    let Mk::Eqz(c, f) = p.mk[mi] else { unreachable!() };
                    sb.read_at(mul(c), 16);
                    rd(&mut sb, f);
                    sb.f(OpFieldMul);
                    sb.read_at(tot(c), 16);
                    sb.f(OpFieldAdd);
                    sb.read_at(tot(mi), 16);
                    sb.eqv();
                    sb.read_at(mul(c), 16);
                    sb.read_at(pm_at, 16);
                    sb.f(OpFieldMul);
                    sb.read_at(mul(mi), 16);
                    sb.eqv();
                    mi += 1;
                }
                "AndCond" => {
                    let Mk::Cond(c, f, n) = p.mk[mi] else { unreachable!() };
                    rd(&mut sb, f);
                    sb.read_at(tot(n), 16);
                    sb.f(OpFieldMul);
                    sb.read_at(mul(c), 16);
                    sb.f(OpFieldMul);
                    sb.read_at(tot(c), 16);
                    sb.f(OpFieldAdd);
                    sb.read_at(tot(mi), 16);
                    sb.eqv();
                    sb.read_at(mul(c), 16);
                    sb.read_at(mul(n), 16);
                    sb.f(OpFieldMul);
                    sb.read_at(mul(mi), 16);
                    sb.eqv();
                    mi += 1;
                }
                _ => {
                    if let Fk::Add(..) | Fk::Sub(..) | Fk::Mul(..) = p.fk[fi] {
                        let code = match p.fk[fi] {
                            Fk::Add(..) => OpFieldAdd,
                            Fk::Sub(..) => OpFieldSub,
                            _ => OpFieldMul,
                        };
                        let (a, b) = operands(fi);
                        rd(&mut sb, a);
                        rd(&mut sb, b);
                        sb.f(code);
                        sb.read_at(wit_at + 16 * fi, 16);
                        sb.eqv();
                    }
                    fi += 1;
                }
            }
        }
        sb.read_at(tot(p.ret), 16);
    }
    sb.read_at(want_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- the benchmark

/// Units of one field operation (both operands pushed by the script), for the parts not scripted.
fn single_op(mode: Mode, code: u8, wa: usize, wb: usize) -> u64 {
    let v = |w: usize, s: u32| {
        if w == 4 { eb(Fe::new(s)).to_vec() } else { ee(mode, ext(&[Fe::new(s), Fe::new(s + 1), Fe::new(s + 2), Fe::new(s + 3)])) }
    };
    let cost = |with_op: bool| {
        let mut sb = Sb::new(mode);
        sb.data(&v(wa, 5));
        sb.data(&v(wb, 9));
        if with_op {
            sb.f(code);
        }
        let (s, p) = sb.finish();
        run(&s, &p).unwrap().units
    };
    cost(true) - cost(false)
}

struct Out {
    lines: Vec<String>,
}

impl Out {
    fn line(&mut self, l: String) {
        println!("{l}");
        self.lines.push(l);
    }
    fn row(&mut self, part: &str, mode: Mode, form: &str, count: u64, m: Meas, extra: &str) {
        self.line(format!(
            "{part:30} {:6} {form:12} units={:>11} compute_mass={:>8} transient_mass={:>8} script={:>7} payload={:>7} count={count:>5} units_x_count={:>14}{extra}",
            format!("{mode:?}"),
            m.units,
            m.compute,
            m.transient,
            m.script,
            m.payload,
            m.units as u128 * count as u128
        ));
    }
}

#[test]
fn risc0_parts() {
    let d = Dump::load();
    let tp = taps(&d);
    let mut out = Out { lines: vec![] };

    // The Poseidon2 port must match risc0's permutation.
    let mut st: [Fe; 24] = std::array::from_fn(|i| Fe::new(i as u32));
    let mine = perm_native(&st);
    poseidon2_mix(&mut st);
    assert_eq!(mine, st.to_vec(), "native Poseidon2 port");

    let opens = d.j["opens"].as_array().unwrap();
    let pick_open = |tree: u64, k: usize| opens.iter().filter(|o| o["tree"].as_u64() == Some(tree)).nth(k).unwrap();
    for mode in [Mode::Base, Mode::Tower] {
        for form in [P2Form::Base, P2Form::Vector, P2Form::NoDot, P2Form::NoBitProduct, P2Form::NoGather] {
            if mode == Mode::Tower && !matches!(form, P2Form::Base | P2Form::Vector) {
                continue;
            }
            for tree in [6u64, 2] {
                let o = pick_open(tree, 0);
                let (s, p, perms) = merkle_opening_script(mode, form, o);
                let m = accept_reject("merkle", &s, &p, &[0, p.len() - 1, p.len() - 40]);
                out.row(
                    &format!("Poseidon2 opening, tree {tree}"),
                    mode,
                    &format!("{form:?}"),
                    1,
                    m,
                    &format!(" permutations={perms} units_per_permutation={}", m.units / perms as u64),
                );
            }
        }
    }
    // the script around the permutations (for a native Poseidon2 opcode), on every tree
    for tree in 0..7u64 {
        let (s, p, perms) = merkle_opening_script(Mode::Base, P2Form::NativeStub, pick_open(tree, 0));
        let m = run(&s, &p).unwrap();
        out.row(
            &format!("Poseidon2 opening, tree {tree}"),
            Mode::Base,
            "NativeStub",
            1,
            m,
            &format!(" permutations={perms} units_per_permutation={}", m.units / perms as u64),
        );
    }
    // other real openings, vector form
    for (tree, k) in [(6u64, 9usize), (4, 3), (1, 5)] {
        let (s, p, _) = merkle_opening_script(Mode::Base, P2Form::Vector, pick_open(tree, k));
        accept_reject("merkle spot check", &s, &p, &[0, p.len() - 1]);
    }

    let poly = poly_native(&d);
    for mode in [Mode::Deg4, Mode::Tower] {
        for (code, wa, wb, name) in [(OpFieldMul, 16, 16, "mul ext*ext"), (OpFieldMul, 16, 4, "mul ext*base"), (OpFieldAdd, 16, 16, "add ext")] {
            out.line(format!("single op {name:14} {mode:?} units={}", single_op(mode, code, wa, wb)));
        }
        // "seven": the vector form with OpFieldBatchInv (DEEP-ALI) and OpFieldFold (FRI folds);
        // the other parts have no use for them, so their seven form is the vector form.
        for (vector, seven) in [(false, false), (true, false), (true, true)] {
            let form = if seven { "seven" } else if vector { "vector" } else { "base" };
            let (s, p, t) = deep_script(mode, vector, seven, &d, &tp, &d.j["queries"][0]);
            out.row("DEEP-ALI per query", mode, form, 50, accept_reject("deep", &s, &p, &t), "");
            for k in 0..3 {
                let f = &d.j["folds"][k];
                let (s, p, t) = fold_script(mode, vector, seven, &d, f);
                out.row(&format!("FRI fold, round {k}"), mode, form, 50, accept_reject("fold", &s, &p, &t), &format!(" domain={}", f["domain"]));
            }
            if seven {
                continue;
            }
            let (s, p, t) = final_script(mode, vector, &d, &d.j["finals"][0]);
            out.row("FRI final polynomial per query", mode, form, 50, accept_reject("final", &s, &p, &t), "");
            let (s, p, t) = evalu_script(mode, vector, &d, &tp);
            out.row("U values at z (once)", mode, form, 1, accept_reject("evalu", &s, &p, &t), "");
            let (s, p, t) = poly_script(mode, vector, &d, &poly);
            out.row("constraint polynomial (once)", mode, form, 1, accept_reject("poly", &s, &p, &t), "");
        }
    }
    // other real queries as spot checks
    for qi in [17usize, 49] {
        for (vector, seven) in [(false, false), (true, false), (true, true)] {
            let (s, p, t) = deep_script(Mode::Deg4, vector, seven, &d, &tp, &d.j["queries"][qi]);
            accept_reject("deep spot check", &s, &p, &t);
            let (s, p, t) = deep_script(Mode::Tower, vector, seven, &d, &tp, &d.j["queries"][qi]);
            accept_reject("deep spot check", &s, &p, &t);
            for r in 0..3 {
                let (s, p, t) = fold_script(Mode::Tower, vector, seven, &d, &d.j["folds"][3 * qi + r]);
                accept_reject("fold spot check", &s, &p, &t);
                let (s, p, t) = fold_script(Mode::Deg4, vector, seven, &d, &d.j["folds"][3 * qi + r]);
                accept_reject("fold spot check", &s, &p, &t);
            }
            let (s, p, t) = final_script(Mode::Deg4, vector, &d, &d.j["finals"][qi]);
            accept_reject("final spot check", &s, &p, &t);
        }
    }
    if let Ok(path) = std::env::var("R0_RESULTS") {
        std::fs::write(path, out.lines.join("\n") + "\n").unwrap();
    }
}

// ---------------------------------------------------------------- where the units go (vector forms)

fn snum(b: &[u8]) -> u64 {
    b.iter().rev().fold(0u64, |a, x| (a << 8) | *x as u64)
}

/// Base-opcode prices measured by single_op, by operand widths.
struct Prices {
    mul: HashMap<(usize, usize), u64>,
    add: HashMap<usize, u64>,
}

fn prices(mode: Mode) -> Prices {
    let mut mul = HashMap::new();
    let mut add = HashMap::new();
    let ws: &[usize] = if mode == Mode::Base { &[4] } else { &[4, 16] };
    for &a in ws {
        add.insert(a, single_op(mode, OpFieldAdd, a, a));
        for &b in ws {
            mul.insert((a, b), single_op(mode, OpFieldMul, a, b));
        }
    }
    Prices { mul, add }
}

/// Runs the script op by op and returns, per opcode name: calls, units spent, and for
/// OpFieldDot and OpFieldBitProduct the units the same arithmetic costs as single
/// OpFieldMul and OpFieldAdd (measured prices; data movement not included).
fn profile(redeem: &[u8], payload: &[u8], pr: &Prices) -> Vec<(String, u64, u64, u64)> {
    use kaspa_txscript::parse_script;
    let mut sig = vec![];
    Sb::raw_data(&mut sig, redeem);
    let outpoint = TransactionOutpoint::new(TransactionId::from_bytes([9; 32]), 0);
    let input = TransactionInput::new_with_compute_budget(outpoint, sig, MAX_TX_IN_SEQUENCE_NUM, 0);
    let entry = UtxoEntry::new(VALUE, pay_to_script_hash_script(redeem), 0, false, None);
    let out = TransactionOutput::new(VALUE - FEE, pay_to_script_hash_script(&[OpTrue]));
    let tx = Transaction::new(1, vec![input], vec![out], 0, SUBNETWORK_ID_NATIVE, 0, payload.to_vec());
    let populated = MutableTransaction::with_entries(tx.clone(), vec![entry.clone()]);
    let verifiable = populated.as_verifiable();
    let covenants = CovenantsContext::from_tx(&verifiable).unwrap();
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
    let mut by: HashMap<String, (u64, u64, u64)> = HashMap::new();
    for op in parse_script::<_, SigHashReusedValuesUnsync>(redeem) {
        let op = op.unwrap();
        let name = if op.is_push_opcode() { "(push)".to_string() } else { format!("{op}").split(' ').next().unwrap().to_string() };
        let st = vm.stacks().dstack;
        let n = st.len();
        let item = |k: usize| st[n - 1 - k].to_vec();
        let equiv = if !vm.is_executing() {
            0
        } else if name.contains("OpFieldDot") {
            let (m, nn) = (snum(&item(0)), snum(&item(1)));
            let (b, a) = (item(2).len() as u64, item(3).len() as u64);
            let (wa, wb) = ((a / (nn * m)) as usize, (b / nn) as usize);
            nn * m * pr.mul[&(wa, wb)] + (nn - 1) * m * pr.add[&wa.max(wb)]
        } else if name.contains("OpFieldBitProduct") {
            let (m, nn, lo, q) = (snum(&item(0)), snum(&item(1)), snum(&item(2)), snum(&item(3)));
            let (b, i) = (item(4).len() as u64, item(5).len() as u64);
            let (wi, wb) = ((i / m) as usize, (b / (nn * m)) as usize);
            let set = ((q >> lo) & ((1u64 << nn) - 1)).count_ones() as u64;
            m * set * pr.mul[&(wi.max(wb), wb.min(wi))]
        } else {
            0
        };
        let before = vm.used_script_units().0;
        vm.execute_opcode(op).unwrap();
        let e = by.entry(name).or_default();
        e.0 += 1;
        e.1 += vm.used_script_units().0 - before;
        e.2 += equiv;
    }
    let mut v: Vec<(String, u64, u64, u64)> = by.into_iter().map(|(k, (c, u, e))| (k, c, u, e)).collect();
    v.sort_by(|a, b| b.2.cmp(&a.2));
    v
}

#[test]
fn risc0_profile() {
    let d = Dump::load();
    let tp = taps(&d);
    let poly = poly_native(&d);
    let mut lines = vec![];
    let mut show = |part: &str, mode: Mode, count: u64, (s, p): (Vec<u8>, Vec<u8>), pr: &Prices| {
        for (op, calls, units, equiv) in profile(&s, &p, pr) {
            if units > 0 && (op.starts_with("OpField") || op == "OpGather") {
                let l = format!(
                    "PROFILE {part:30} {:6} {op:20} calls={calls:>5} units={units:>10} arithmetic_as_single_ops={equiv:>11} count={count}",
                    format!("{mode:?}")
                );
                println!("{l}");
                lines.push(l);
            }
        }
    };
    let opens = d.j["opens"].as_array().unwrap();
    let o = opens.iter().find(|o| o["tree"].as_u64() == Some(2)).unwrap();
    let (s, p, perms) = merkle_opening_script(Mode::Base, P2Form::Vector, o);
    show(&format!("Poseidon2 ({perms} permutations)"), Mode::Base, 1, (s, p), &prices(Mode::Base));
    for mode in [Mode::Deg4, Mode::Tower] {
        let pr = prices(mode);
        let (s, p, _) = deep_script(mode, true, false, &d, &tp, &d.j["queries"][0]);
        show("DEEP-ALI per query", mode, 50, (s, p), &pr);
        for k in 0..3 {
            let (s, p, _) = fold_script(mode, true, false, &d, &d.j["folds"][k]);
            show(&format!("FRI fold, round {k}"), mode, 50, (s, p), &pr);
        }
        let (s, p, _) = deep_script(mode, true, true, &d, &tp, &d.j["queries"][0]);
        show("DEEP-ALI per query, seven", mode, 50, (s, p), &pr);
        for k in 0..3 {
            let (s, p, _) = fold_script(mode, true, true, &d, &d.j["folds"][k]);
            show(&format!("FRI fold, round {k}, seven"), mode, 50, (s, p), &pr);
        }
        let (s, p, _) = final_script(mode, true, &d, &d.j["finals"][0]);
        show("FRI final polynomial per query", mode, 50, (s, p), &pr);
        let (s, p, _) = evalu_script(mode, true, &d, &tp);
        show("U values at z (once)", mode, 1, (s, p), &pr);
        let (s, p, _) = poly_script(mode, true, &d, &poly);
        show("constraint polynomial (once)", mode, 1, (s, p), &pr);
    }
    if let Ok(path) = std::env::var("R0_PROFILE") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

// ---------------------------------------------------------------- prices of the other systems' fields

/// Units of one OpFieldMul and of one more element in an OpFieldDot for a field
/// descriptor (p little-endian, extension levels as OpFieldDefine takes them).
fn field_prices(p: &[u8], levels: &[u8], width: usize) -> (u64, u64) {
    let elem = |s: u8| (0..width).map(|i| if i % 4 == 0 { s } else { 0 }).collect::<Vec<u8>>();
    let cost = |body: &dyn Fn(&mut Sb)| {
        let mut sb = Sb { s: vec![], st: vec![], pay: vec![], ctr: 0, mode: Mode::Base };
        sb.data(p);
        sb.data(levels);
        sb.op(OpFieldDefine, 2, None);
        body(&mut sb);
        let (s, pay) = sb.finish();
        run(&s, &pay).unwrap_or_else(|e| panic!("{e}")).units
    };
    let mul = cost(&|sb| {
        sb.data(&elem(3));
        sb.data(&elem(5));
        sb.f(OpFieldMul);
    }) - cost(&|sb| {
        sb.data(&elem(3));
        sb.data(&elem(5));
    });
    let dot = |n: usize| {
        cost(&|sb| {
            sb.data(&elem(3).repeat(n));
            sb.data(&elem(5).repeat(n));
            sb.dot(n, 1);
        })
    };
    // the price of one more element in an OpFieldDot
    (mul, (dot(8) - dot(4)) / 4)
}

#[test]
fn other_field_prices() {
    let enc = |v: &[u32]| v.iter().flat_map(|x| e4(*x)).collect::<Vec<u8>>();
    const KB: u32 = (1 << 31) - (1 << 24) + 1;
    let mut binius = vec![];
    for i in 0..7 {
        let half = 1usize << i;
        binius.push(2u8);
        binius.extend(&(1u128 | (1 << (half + half / 2))).to_le_bytes()[..(2 * half).div_ceil(8)]);
    }
    let cases: Vec<(&str, Vec<u8>, Vec<u8>, usize)> = vec![
        ("BabyBear^4, x^4 = -11 (RISC Zero; SP1 uses x^4 = 11)", e4(P).to_vec(), levels(Mode::Deg4), 16),
        ("BabyBear^4 as 2x2 tower", e4(P).to_vec(), levels(Mode::Tower), 16),
        ("BabyBear^6, x^6 = 31 (RISC Zero at 128 proven bits)", e4(P).to_vec(), levels(Mode::Deg6), 24),
        ("BabyBear^6 as 3x2 tower (u^3 = 31, v^2 = u)", e4(P).to_vec(), levels(Mode::Tower6), 24),
        ("KoalaBear^4, x^4 = 3 (SP1 Hypercube)", e4(KB).to_vec(), [&[4u8][..], &enc(&[3, 0, 0, 0])].concat(), 16),
        ("KoalaBear^4 as 2x2 tower (u^2 = 3, v^2 = u)", e4(KB).to_vec(), [&[2u8][..], &enc(&[3, 0]), &[2], &enc(&[0, 1, 0, 0])].concat(), 16),
        ("KoalaBear^5, x^5 = 1 - x^2 (a leanMultisig field)", e4(KB).to_vec(), [&[5u8][..], &enc(&[1, 0, KB - 1, 0, 0])].concat(), 20),
        (
            // the defining polynomials are assumed; the price depends only on their term counts
            "GF(2^64)^3, x^64 = x^4+x^3+x+1, y^3 = y+1 (leanVM)",
            vec![2],
            [&[64u8, 0x1b][..], &[0; 7], &[3], &1u64.to_le_bytes(), &1u64.to_le_bytes(), &0u64.to_le_bytes()].concat(),
            24,
        ),
        ("GF(2^128), x^128 = x^7+x^2+x+1 (Flock)", vec![2], [&[128u8, 0x87][..], &[0; 15]].concat(), 16),
        ("GF(2^128) as a 7-level binary tower", vec![2], binius, 16),
    ];
    let mut lines = vec![];
    for (name, p, lv, w) in cases {
        let (mul, dot) = field_prices(&p, &lv, w);
        let l = format!("FIELD {name:52} OpFieldMul={mul:>9} OpFieldDot_per_more_element={dot:>9}");
        println!("{l}");
        lines.push(l);
    }
    if let Ok(path) = std::env::var("R0_FIELDS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

// ---------------------------------------------------------------- the parts at another field, and without one opcode

/// One field-opcode call (or OpGather) by its operand shapes: all its price depends on.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum Call {
    Dot { wa: usize, wb: usize, n: usize, m: usize },
    BitProduct { wi: usize, wb: usize, n: usize, m: usize },
    BatchInv { w: usize, n: usize },
    Fold { wv: usize, n: usize, wt: usize, wa: usize },
    Bin { code: u8, wa: usize, wb: usize },
    Gather { src: usize, count: usize, width: usize },
    Define,
}

/// The element 1 of a field element of w bytes (coordinate 0 is the constant term in every
/// encoding here). Prices depend only on sizes, so 1 serves for every operand.
fn one_of(w: usize) -> Vec<u8> {
    let mut v = vec![0u8; w];
    v[0] = 1;
    v
}

/// The units each executed opcode of a script consumes (name, units), in order.
fn step_units(redeem: &[u8], payload: &[u8]) -> Vec<(String, u64)> {
    use kaspa_txscript::parse_script;
    let mut sig = vec![];
    Sb::raw_data(&mut sig, redeem);
    let outpoint = TransactionOutpoint::new(TransactionId::from_bytes([9; 32]), 0);
    let input = TransactionInput::new_with_compute_budget(outpoint, sig, MAX_TX_IN_SEQUENCE_NUM, 0);
    let entry = UtxoEntry::new(VALUE, pay_to_script_hash_script(redeem), 0, false, None);
    let out = TransactionOutput::new(VALUE - FEE, pay_to_script_hash_script(&[OpTrue]));
    let tx = Transaction::new(1, vec![input], vec![out], 0, SUBNETWORK_ID_NATIVE, 0, payload.to_vec());
    let populated = MutableTransaction::with_entries(tx.clone(), vec![entry.clone()]);
    let verifiable = populated.as_verifiable();
    let covenants = CovenantsContext::from_tx(&verifiable).unwrap();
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
    let mut v = vec![];
    for op in parse_script::<_, SigHashReusedValuesUnsync>(redeem) {
        let op = op.unwrap();
        let name = if op.is_push_opcode() { "(push)".to_string() } else { format!("{op}").split(' ').next().unwrap().to_string() };
        let before = vm.used_script_units().0;
        vm.execute_opcode(op).unwrap_or_else(|e| panic!("{name}: {e}"));
        v.push((name, vm.used_script_units().0 - before));
    }
    v
}

/// Units of one call in a field: what the opcode consumes when the engine executes it.
fn call_units(mode: Mode, c: &Call, cache: &mut HashMap<(Mode, Call), u64>) -> u64 {
    if let Some(u) = cache.get(&(mode, c.clone())) {
        return *u;
    }
    let rep = |w: usize, n: usize| one_of(w).repeat(n);
    let mut sb = Sb::new(mode);
    let target = match c {
        Call::Dot { wa, wb, n, m } => {
            sb.data(&rep(*wa, n * m));
            sb.data(&rep(*wb, *n));
            sb.dot(*n, *m);
            "OpFieldDot"
        }
        Call::BitProduct { wi, wb, n, m } => {
            sb.data(&rep(*wi, *m));
            sb.data(&rep(*wb, n * m));
            sb.bitprod(|sb| sb.num(1), 0, *n, *m);
            "OpFieldBitProduct"
        }
        Call::BatchInv { w, n } => {
            sb.data(&rep(*w, *n));
            sb.data(&one_of(*w));
            sb.batch_inv(*n);
            "OpFieldBatchInv"
        }
        Call::Fold { wv, n, wt, wa } => {
            sb.data(&rep(*wv, *n));
            sb.data(&rep(*wt, n - 1));
            sb.data(&one_of(*wa));
            sb.data(&one_of(*wv));
            sb.fold_op(|sb| sb.num(0));
            "OpFieldFold"
        }
        Call::Bin { code, wa, wb } => {
            sb.data(&one_of(*wa));
            sb.data(&one_of(*wb));
            sb.f(*code);
            match *code {
                OpFieldMul => "OpFieldMul",
                OpFieldAdd => "OpFieldAdd",
                _ => "OpFieldSub",
            }
        }
        Call::Gather { src, count, width } => {
            sb.data(&vec![0u8; *src]);
            sb.gather(&vec![0; *count], *width);
            "OpGather"
        }
        Call::Define => "OpFieldDefine",
    };
    let (s, p) = sb.finish();
    let found: Vec<u64> = step_units(&s, &p).into_iter().filter(|(n, _)| n == target).map(|(_, u)| u).collect();
    assert_eq!(found.len(), 1, "{c:?} in {mode:?}");
    cache.insert((mode, c.clone()), found[0]);
    found[0]
}

/// A part's units in another field: every field opcode and OpGather priced at its shape in
/// `to` (extension elements of `from` become extension elements of `to`), the other opcodes'
/// units scaled by `scale` (they are charged by pushed bytes). Also the units of OpFieldDot,
/// OpFieldBitProduct and OpGather and what the same work costs without each: the arithmetic
/// as single OpFieldMul and OpFieldAdd, the gathered elements read and concatenated by base
/// opcodes (one read each, a balanced tree of OpCat).
#[derive(Default, Debug)]
struct Walk {
    total: u64,
    other: u64,
    by: HashMap<&'static str, (u64, u64)>,
    /// with from == to: calls whose price differs from the units charged (should be none)
    off: Vec<String>,
}

fn reprice(redeem: &[u8], payload: &[u8], from: Mode, to: Mode, scale: f64, cache: &mut HashMap<(Mode, Call), u64>) -> Walk {
    use kaspa_txscript::parse_script;
    let mut sig = vec![];
    Sb::raw_data(&mut sig, redeem);
    let outpoint = TransactionOutpoint::new(TransactionId::from_bytes([9; 32]), 0);
    let input = TransactionInput::new_with_compute_budget(outpoint, sig, MAX_TX_IN_SEQUENCE_NUM, 0);
    let entry = UtxoEntry::new(VALUE, pay_to_script_hash_script(redeem), 0, false, None);
    let out = TransactionOutput::new(VALUE - FEE, pay_to_script_hash_script(&[OpTrue]));
    let tx = Transaction::new(1, vec![input], vec![out], 0, SUBNETWORK_ID_NATIVE, 0, payload.to_vec());
    let populated = MutableTransaction::with_entries(tx.clone(), vec![entry.clone()]);
    let verifiable = populated.as_verifiable();
    let covenants = CovenantsContext::from_tx(&verifiable).unwrap();
    let cache_sig = Cache::new(10);
    let reused = SigHashReusedValuesUnsync::new();
    let ctx = EngineCtx::new(&cache_sig).with_reused(&reused).with_covenants_ctx(&covenants);
    let mut vm = TxScriptEngine::from_transaction_input_with_script_units_limit(
        &verifiable,
        &tx.inputs[0],
        0,
        &entry,
        ctx,
        Default::default(),
        ScriptUnits(u64::MAX),
    );
    let mw = |w: usize| if w == ext_w(from) { ext_w(to) } else { w };
    let mut walk = Walk::default();
    let mut other = 0u64;
    for op in parse_script::<_, SigHashReusedValuesUnsync>(redeem) {
        let op = op.unwrap();
        let name = if op.is_push_opcode() { "(push)".to_string() } else { format!("{op}").split(' ').next().unwrap().to_string() };
        let st = vm.stacks().dstack;
        let n_st = st.len();
        let item = |k: usize| st[n_st - 1 - k].to_vec();
        let mut priced: Option<(&'static str, u64, u64)> = None;
        if vm.is_executing() {
            let mut cu = |c: Call| call_units(to, &c, cache);
            if name.contains("OpFieldDot") {
                let (m, n) = (snum(&item(0)) as usize, snum(&item(1)) as usize);
                let (wa, wb) = (mw(item(3).len() / (n * m)), mw(item(2).len() / n));
                let mul = cu(Call::Bin { code: OpFieldMul, wa: wa.max(wb), wb: wa.min(wb) });
                let add = cu(Call::Bin { code: OpFieldAdd, wa: wa.max(wb), wb: wa.max(wb) });
                let eq = (n * m) as u64 * mul + ((n - 1) * m) as u64 * add;
                priced = Some(("OpFieldDot", cu(Call::Dot { wa, wb, n, m }), eq));
            } else if name.contains("OpFieldBitProduct") {
                let (m, n, lo, q) = (snum(&item(0)) as usize, snum(&item(1)) as usize, snum(&item(2)), snum(&item(3)));
                let (wi, wb) = (mw(item(5).len() / m), mw(item(4).len() / (n * m)));
                let set = ((q >> lo) & ((1u64 << n) - 1)).count_ones() as u64;
                let mul = cu(Call::Bin { code: OpFieldMul, wa: wi.max(wb), wb: wi.min(wb) });
                priced = Some(("OpFieldBitProduct", cu(Call::BitProduct { wi, wb, n, m }), m as u64 * set * mul));
            } else if name.contains("OpFieldBatchInv") {
                let n = snum(&item(0)) as usize;
                priced = Some(("OpFieldBatchInv", cu(Call::BatchInv { w: mw(item(1).len()), n }), 0));
            } else if name.contains("OpFieldFold") {
                let we = item(1).len();
                let n = item(4).len() / we;
                let c = Call::Fold { wv: mw(we), n, wt: mw(item(3).len() / (n - 1)), wa: mw(item(2).len()) };
                priced = Some(("OpFieldFold", cu(c), 0));
            } else if name.contains("OpFieldMul") || name.contains("OpFieldAdd") || name.contains("OpFieldSub") {
                let code = if name.contains("Mul") { OpFieldMul } else if name.contains("Add") { OpFieldAdd } else { OpFieldSub };
                let (wb, wa) = (mw(item(0).len()), mw(item(1).len()));
                priced = Some(("single field ops", cu(Call::Bin { code, wa, wb }), 0));
            } else if name.contains("OpGather") {
                let (width, count, src) = (snum(&item(0)) as usize, item(1).len() / 2, item(2).len());
                let w2 = mw(width);
                let out = (count * w2) as u64;
                let eq = out + out * (usize::BITS - count.saturating_sub(1).leading_zeros()) as u64;
                priced = Some(("OpGather", cu(Call::Gather { src: src / width * w2, count, width: w2 }), eq));
            } else if name.contains("OpFieldDefine") {
                priced = Some(("OpFieldDefine", cu(Call::Define), 0));
            }
        }
        let before = vm.used_script_units().0;
        vm.execute_opcode(op).unwrap();
        let spent = vm.used_script_units().0 - before;
        match priced {
            Some((k, u, eq)) => {
                if from == to && u != spent && walk.off.len() < 8 {
                    walk.off.push(format!("{name}: charged {spent}, priced {u}"));
                }
                let e = walk.by.entry(k).or_default();
                e.0 += u;
                e.1 += eq;
                walk.total += u;
            }
            None => other += spent,
        }
    }
    walk.other = (other as f64 * scale).round() as u64;
    walk.total += walk.other;
    walk
}

#[test]
fn risc0_reprice() {
    let d = Dump::load();
    let tp = taps(&d);
    let poly = poly_native(&d);
    let mut cache = HashMap::new();
    let mut lines = vec![];
    let mut put = |l: String| {
        println!("{l}");
        lines.push(l);
    };
    // field prices used by the model (single opcodes on extension and base elements)
    for mode in [Mode::Deg4, Mode::Tower, Mode::Deg6, Mode::Tower6] {
        let e = ext_w(mode);
        for (code, wa, wb, name) in [(OpFieldMul, e, e, "mul ext*ext"), (OpFieldMul, e, 4, "mul ext*base"), (OpFieldAdd, e, e, "add ext")] {
            put(format!("single op {name:14} {mode:?} units={}", call_units(mode, &Call::Bin { code, wa, wb }, &mut cache)));
        }
        let dot = |n: usize, c: &mut HashMap<(Mode, Call), u64>| call_units(mode, &Call::Dot { wa: e, wb: e, n, m: 1 }, c);
        let dotb = |n: usize, c: &mut HashMap<(Mode, Call), u64>| call_units(mode, &Call::Dot { wa: e, wb: 4, n, m: 1 }, c);
        put(format!(
            "dot element    {mode:?} ext*ext={} ext*base={}",
            (dot(8, &mut cache) - dot(4, &mut cache)) / 4,
            (dotb(8, &mut cache) - dotb(4, &mut cache)) / 4
        ));
    }
    // the parts: base, vector (three opcodes) and seven forms, at their own field (a check:
    // the sum must equal the units the engine charged) and at BabyBear^6
    let parts: Vec<(&str, u64, Box<dyn Fn(Mode, bool, bool) -> (Vec<u8>, Vec<u8>, Vec<usize>)>)> = vec![
        ("DEEP-ALI per query", 50, Box::new(|m, v, s| deep_script(m, v, s, &d, &tp, &d.j["queries"][0]))),
        ("FRI fold, round 0", 50, Box::new(|m, v, s| fold_script(m, v, s, &d, &d.j["folds"][0]))),
        ("FRI fold, round 1", 50, Box::new(|m, v, s| fold_script(m, v, s, &d, &d.j["folds"][1]))),
        ("FRI fold, round 2", 50, Box::new(|m, v, s| fold_script(m, v, s, &d, &d.j["folds"][2]))),
        ("FRI final polynomial per query", 50, Box::new(|m, v, _| final_script(m, v, &d, &d.j["finals"][0]))),
        ("U values at z (once)", 1, Box::new(|m, v, _| evalu_script(m, v, &d, &tp))),
        ("constraint polynomial (once)", 1, Box::new(|m, v, _| poly_script(m, v, &d, &poly))),
    ];
    for (from, to) in [(Mode::Deg4, Mode::Deg4), (Mode::Tower, Mode::Tower), (Mode::Deg4, Mode::Deg6), (Mode::Tower, Mode::Tower6)] {
        let scale = if from == to { 1.0 } else { 1.5 };
        for (vector, seven, form) in [(false, false, "base"), (true, false, "vector"), (true, true, "seven")] {
            for (part, count, f) in &parts {
                let (s, p, _) = f(from, vector, seven);
                let mut w = reprice(&s, &p, from, to, scale, &mut cache);
                // the units the opcodes consume, and the rest of the input's units (the P2SH
                // redeem script pushed and checked), charged by bytes like the other opcodes
                let stepped: u64 = step_units(&s, &p).iter().map(|x| x.1).sum();
                let overhead = run(&s, &p).unwrap().units - stepped;
                if from == to {
                    assert_eq!(w.total, stepped, "{part} {form} {from:?}: repricing must reproduce the charged units; {:?}", w.off);
                }
                let extra = (overhead as f64 * scale).round() as u64;
                w.other += extra;
                w.total += extra;
                let mut ks: Vec<_> = w.by.iter().collect();
                ks.sort_by_key(|(k, _)| *k);
                let by: Vec<String> = ks.iter().map(|(k, (u, e))| format!("{}={u}/{e}", k.replace(' ', "_"))).collect();
                put(format!(
                    "REPRICE {part:30} from={from:?} to={to:?} form={form:6} count={count} units={} other={} {}",
                    w.total,
                    w.other,
                    by.join(" ")
                ));
            }
        }
    }
    if let Ok(path) = std::env::var("R0_REPRICE") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

// ---------------------------------------------------------------- field parts without one of the three

/// The field parts (not Poseidon2) in base opcodes, with the three opcodes, and with the
/// three less one (that one's work done by base opcodes: single OpFieldMul and OpFieldAdd for
/// OpFieldDot, one OpFieldMul per set bit for OpFieldBitProduct, elements read and
/// concatenated for OpGather), on the real seal's values, accepting it and rejecting
/// tampered payloads; RISC Zero's field and its 2x2 re-encoding.
#[test]
fn risc0_field_without() {
    let d = Dump::load();
    let tp = taps(&d);
    let poly = poly_native(&d);
    let mut out = Out { lines: vec![] };
    for mode in [Mode::Deg4, Mode::Tower] {
        for (vector, k, form) in [(false, 0u8, "base"), (true, 0, "vector"), (true, 1, "noDot"), (true, 2, "noGather"), (true, 3, "noBitProduct")] {
            set_without(k);
            let (s, p, t) = deep_script(mode, vector, false, &d, &tp, &d.j["queries"][0]);
            out.row("DEEP-ALI per query", mode, form, 50, accept_reject("deep", &s, &p, &t), "");
            for r in 0..3 {
                let (s, p, t) = fold_script(mode, vector, false, &d, &d.j["folds"][r]);
                out.row(&format!("FRI fold, round {r}"), mode, form, 50, accept_reject("fold", &s, &p, &t), "");
            }
            let (s, p, t) = final_script(mode, vector, &d, &d.j["finals"][0]);
            out.row("FRI final polynomial per query", mode, form, 50, accept_reject("final", &s, &p, &t), "");
            let (s, p, t) = evalu_script(mode, vector, &d, &tp);
            out.row("U values at z (once)", mode, form, 1, accept_reject("evalu", &s, &p, &t), "");
            let (s, p, t) = poly_script(mode, vector, &d, &poly);
            out.row("constraint polynomial (once)", mode, form, 1, accept_reject("poly", &s, &p, &t), "");
            // spot checks on other queries
            for qi in [17usize, 49] {
                let (s, p, t) = deep_script(mode, vector, false, &d, &tp, &d.j["queries"][qi]);
                accept_reject("deep spot check", &s, &p, &t);
                let (s, p, t) = fold_script(mode, vector, false, &d, &d.j["folds"][3 * qi + 2]);
                accept_reject("fold spot check", &s, &p, &t);
                let (s, p, t) = final_script(mode, vector, &d, &d.j["finals"][qi]);
                accept_reject("final spot check", &s, &p, &t);
            }
        }
    }
    set_without(0);
    if let Ok(path) = std::env::var("R0_FIELD") {
        std::fs::write(path, out.lines.join("\n") + "\n").unwrap();
    }
}
