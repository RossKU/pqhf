//! leanVM's field arithmetic (K = GF(2^64), x^64 = x^4 + x^3 + x + 1; E = K[y]/(y^3 + y + 1)) as Kaspa
//! scripts, on values leanVM's own verifier read and computed (bench/leanvm writes them to
//! results/rate<R>/leanvm-values.json). Three parts, each in four forms:
//!
//!   eq evaluation     eq(l, r) = prod (1 + l_i + r_i) over 26 coordinates: 25 products of E
//!   tensor            the 64 weights of a WHIR level-0 fold, prod_j (bit j ? a_j : 1 + a_j), from the
//!                     level's 6 fold challenges (once per level; 124 products of E)
//!   row fold          one opened level-0 row (64 words of K) folded by those weights: an inner
//!                     product of 64 E x K terms (once per query)
//!
//!   base-E   #1195's OpFieldMul on E, as leanVM computes (additions OpXor)
//!   base-K   #1195's OpFieldMul on K only: an E product as 6 K products (Karatsuba), E x K as 3
//!   vector   OpFieldBitProduct (elementwise products, K-level Karatsuba) and OpFieldDot (inner
//!            products, E x K mixed), operands arranged with OpGather
//!   vector without OpGather   the same, operands arranged with OpSubstr and OpCat
//!   table    no field opcode: carry-less 8x8-bit products by table lookup with OpGather (a 64K-entry
//!            table), XOR accumulation, reduction by a second lookup table
//!
//! The bytecode pass's lookups (weights of 24 bytes looked up by position and summed per group) are
//! measured on a synthetic table of the real size, three ways (`lookup_part`).
//!
//! Every script must reproduce the verifier's value and reject a payload with one byte changed, and
//! may use only its form's opcodes of the seven added ones (checked on the script's opcodes).
//! Copied into rusty-kaspa's crypto/txscript/tests with bench_common.rs by bench/leanvm/run.sh:
//!   LEANVM_VALUES=<leanvm-values.json> cargo test --release -p kaspa-txscript --test leanvm_field -- --nocapture
#![allow(clippy::arithmetic_side_effects, clippy::needless_range_loop)]

#[path = "bench_common.rs"]
mod common;

use common::*;
use kaspa_consensus_core::{
    constants::MAX_TX_IN_SEQUENCE_NUM,
    hashing::sighash::SigHashReusedValuesUnsync,
    mass::ScriptUnits,
    subnets::SUBNETWORK_ID_NATIVE,
    tx::{MutableTransaction, Transaction, TransactionId, TransactionInput, TransactionOutpoint, TransactionOutput, UtxoEntry},
};
use kaspa_txscript::{EngineCtx, TxScriptEngine, caches::Cache, covenants::CovenantsContext, opcodes::codes::*, pay_to_script_hash_script};
use serde_json::Value;

// ---------------------------------------------------------------- the verifier's arithmetic, natively

type E3 = [u64; 3];
const ONE: E3 = [1, 0, 0];

fn clmul(a: u64, b: u64) -> u128 {
    (0..64).filter(|i| a >> i & 1 == 1).fold(0u128, |r, i| r ^ (b as u128) << i)
}

/// Reduction modulo x^64 + x^4 + x^3 + x + 1.
fn red(mut p: u128) -> u64 {
    for i in (64..128).rev() {
        if p >> i & 1 == 1 {
            p ^= (1u128 << i) ^ (0x1bu128 << (i - 64));
        }
    }
    p as u64
}

fn kmul(a: u64, b: u64) -> u64 {
    red(clmul(a, b))
}

fn emul(a: E3, b: E3) -> E3 {
    let mut c = [0u128; 5];
    for i in 0..3 {
        for j in 0..3 {
            c[i + j] ^= clmul(a[i], b[j]);
        }
    }
    // y^3 = y + 1, y^4 = y^2 + y
    [red(c[0] ^ c[3]), red(c[1] ^ c[3] ^ c[4]), red(c[2] ^ c[4])]
}

fn eadd(a: E3, b: E3) -> E3 {
    [a[0] ^ b[0], a[1] ^ b[1], a[2] ^ b[2]]
}

fn ek(a: E3, k: u64) -> E3 {
    [kmul(a[0], k), kmul(a[1], k), kmul(a[2], k)]
}

fn enc(e: &E3) -> Vec<u8> {
    e.iter().flat_map(|w| w.to_le_bytes()).collect()
}

fn encs(v: &[E3]) -> Vec<u8> {
    v.iter().flat_map(enc).collect()
}

fn unhex(s: &str) -> Vec<u8> {
    (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
}

fn e_of(v: &Value) -> E3 {
    let b = unhex(v.as_str().unwrap());
    std::array::from_fn(|i| u64::from_le_bytes(b[8 * i..8 * i + 8].try_into().unwrap()))
}

fn es_of(v: &Value) -> Vec<E3> {
    v.as_array().unwrap().iter().map(e_of).collect()
}

/// The 2^k weights of a fold by `alphas` (round j folds by bit j of the lane index).
fn tensor(alphas: &[E3]) -> Vec<E3> {
    (0..1usize << alphas.len())
        .map(|i| alphas.iter().enumerate().fold(ONE, |w, (j, &a)| emul(w, if i >> j & 1 == 1 { a } else { eadd(ONE, a) })))
        .collect()
}

/// leanVM's fold_row: round j takes lanes 2m, 2m+1 to v_2m + a_j (v_2m + v_2m+1).
fn fold_row(mut v: Vec<E3>, alphas: &[E3]) -> E3 {
    for &a in alphas {
        let half = v.len() / 2;
        for i in 0..half {
            v[i] = eadd(v[2 * i], emul(a, eadd(v[2 * i], v[2 * i + 1])));
        }
        v.truncate(half);
    }
    v[0]
}

// ---------------------------------------------------------------- scripts

/// x^64 = x^4 + x^3 + x + 1 over GF(2), then y^3 = y + 1 over it, as OpFieldDefine takes them.
fn levels() -> Vec<u8> {
    [&[64u8, 0x1b][..], &[0; 7], &[3], &1u64.to_le_bytes(), &1u64.to_le_bytes(), &0u64.to_le_bytes()].concat()
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Form {
    BaseE,
    BaseK,
    Vector,
    VectorNoGather,
    Table,
}

const FORMS: [Form; 5] = [Form::BaseE, Form::BaseK, Form::Vector, Form::VectorNoGather, Form::Table];

/// The seven added opcodes, by name.
const ADDED: [(u8, &str); 7] = [
    (OpFieldDot, "Dot"),
    (OpGather, "Gather"),
    (OpFieldBitProduct, "BitProduct"),
    (OpFieldBatchInv, "BatchInv"),
    (OpFieldFold, "Fold"),
    (OpMerkleMultiVerify, "MerkleMultiVerify"),
    (OpFieldReduce, "Reduce"),
];

impl Form {
    /// The added opcodes this form may use.
    fn allowed(self) -> &'static [&'static str] {
        match self {
            Form::BaseE | Form::BaseK => &[],
            Form::Vector => &["Dot", "Gather", "BitProduct"],
            Form::VectorNoGather => &["Dot", "BitProduct"],
            Form::Table => &["Gather"],
        }
    }
}

/// The opcodes a script contains (push data skipped).
fn opcodes(s: &[u8]) -> std::collections::BTreeSet<u8> {
    let mut out = std::collections::BTreeSet::new();
    let mut i = 0;
    while i < s.len() {
        let c = s[i];
        i += 1;
        let len_bytes = [(OpPushData1, 1), (OpPushData2, 2), (OpPushData4, 4)].iter().find(|(o, _)| *o == c).map(|&(_, k)| k);
        let n = if (0x01..=0x4b).contains(&c) {
            c as usize
        } else if let Some(k) = len_bytes {
            i += k;
            s[i - k..i].iter().rev().fold(0usize, |n, &b| n << 8 | b as usize)
        } else {
            out.insert(c);
            0
        };
        i += n;
    }
    out
}

/// The added opcodes a script uses, checked against what its form may use; returns their names.
fn check_added(label: &str, s: &[u8], allowed: &[&str]) -> String {
    let ops = opcodes(s);
    let used: Vec<&str> = ADDED.iter().filter(|(c, _)| ops.contains(c)).map(|&(_, n)| n).collect();
    for n in &used {
        assert!(allowed.contains(n), "{label}: uses Op{n}, which its form may not use");
    }
    if allowed == ["Gather"] {
        for c in [OpFieldMul, OpFieldAdd, OpFieldSub, OpFieldInv] {
            assert!(!ops.contains(&c), "{label}: a table-form script uses a field opcode");
        }
    }
    if used.is_empty() { "none".into() } else { used.join("+") }
}

/// The product table: entry b + 256 * (!a) is the 15-bit carry-less product of the bytes a and b, two
/// bytes little-endian (a = 0, b = 255 lands on 0xFFFF, which OpGather reads as zeros: also its value).
fn table8() -> Vec<u8> {
    let mut t = vec![0u8; 2 << 16];
    for a in 0..256u64 {
        for b in 0..256u64 {
            let at = (b + 256 * (!a & 255)) as usize;
            t[2 * at..2 * at + 2].copy_from_slice(&(clmul(a, b) as u16).to_le_bytes());
        }
    }
    t
}

/// The reduction table: entry v + 256 k is v x^(64 + 8k) reduced, 8 bytes.
fn table_red() -> Vec<u8> {
    (0..8).flat_map(|k| (0..256u128).flat_map(move |v| red(v << (64 + 8 * k)).to_le_bytes())).collect()
}

struct Script {
    sb: Sb,
    form: Form,
    /// bytes of OpGather index vectors written into the script: a verifier reusing one copy per batch
    /// shape would pick them instead, at one unit per byte
    patterns: usize,
    /// products done, in K
    kprods: usize,
    batches: usize,
}

impl Script {
    fn new(form: Form) -> Self {
        let sb = match form {
            Form::Table => {
                let mut sb = Sb { s: vec![], st: vec![], pay: vec![], ctr: 0 };
                sb.data(&table8());
                sb.name("T8");
                sb.data(&table_red());
                sb.name("TR");
                sb
            }
            _ => Sb::new(&[2], &levels()),
        };
        Self { sb, form, patterns: 0, kprods: 0, batches: 0 }
    }

    /// The elements idx of the vector on top (elements of `width` bytes), in that order. Without
    /// OpGather: each run of consecutive indices is an OpSubstr of a copy, joined by OpCat.
    fn gather(&mut self, idx: &[usize], width: usize) {
        if self.form != Form::VectorNoGather {
            self.patterns += 2 * idx.len();
            self.sb.gather(idx, width);
            return;
        }
        let mut runs: Vec<(usize, usize)> = vec![];
        for &i in idx {
            match runs.last_mut() {
                Some((at, n)) if *at + *n == i => *n += 1,
                _ => runs.push((i, 1)),
            }
        }
        let src = self.sb.named("src");
        for (k, &(at, n)) in runs.iter().enumerate() {
            self.sb.pick(&src);
            self.sb.substr(at * width, (at + n) * width);
            if k > 0 {
                self.sb.cat();
            }
        }
        self.sb.drop(&src);
    }

    fn read(&mut self, bytes: &[u8]) -> String {
        self.sb.read(bytes);
        self.sb.named("in")
    }

    fn xor(&mut self, a: &str, b: &str) -> String {
        let w = self.sb.st[self.sb.st.len() - 1 - self.sb.depth(a)].w;
        self.sb.pick(a);
        self.sb.pick(b);
        self.sb.op(OpXor, 2, Some(w));
        self.sb.named("x")
    }

    /// XOR of the halves of the item on top, `times` times.
    fn fold_halves(&mut self, times: usize) {
        for _ in 0..times {
            let w = self.sb.w();
            let x = self.sb.named("f");
            self.sb.pick(&x);
            self.sb.substr(0, w / 2);
            self.sb.take(&x);
            self.sb.substr(w / 2, w);
            self.sb.op(OpXor, 2, Some(w / 2));
        }
    }

    // ---- base forms: one OpFieldMul per product

    fn mul(&mut self, a: &str, b: &str) -> String {
        self.sb.pick(a);
        self.sb.pick(b);
        self.sb.f(OpFieldMul);
        self.kprods += 1;
        self.sb.named("m")
    }

    fn part(&mut self, x: &str, c: usize) -> String {
        self.sb.pick(x);
        self.sb.substr(8 * c, 8 * c + 8);
        self.sb.named("k")
    }

    /// a * b in E, by 6 OpFieldMul on K (Karatsuba); b of 8 bytes (a K) takes 3. Leaves a and b.
    fn emul_k(&mut self, a: &str, b: &str) -> String {
        let ap: Vec<String> = (0..3).map(|c| self.part(a, c)).collect();
        let out = if self.sb.st[self.sb.st.len() - 1 - self.sb.depth(b)].w == 8 {
            let m: Vec<String> = (0..3).map(|c| self.mul(&ap[c], b)).collect();
            for n in &m {
                self.sb.take(n);
            }
            self.sb.cat();
            self.sb.cat();
            for n in &ap {
                self.sb.drop(n);
            }
            return self.sb.named("p");
        } else {
            let bp: Vec<String> = (0..3).map(|c| self.part(b, c)).collect();
            let mut m: Vec<String> = (0..3).map(|c| self.mul(&ap[c], &bp[c])).collect();
            for (i, j) in [(0, 1), (0, 2), (1, 2)] {
                let sa = self.xor(&ap[i], &ap[j]);
                let sb_ = self.xor(&bp[i], &bp[j]);
                m.push(self.mul(&sa, &sb_));
                self.sb.drop(&sa);
                self.sb.drop(&sb_);
            }
            for n in ap.iter().chain(&bp) {
                self.sb.drop(n);
            }
            // d0 = m0+m1+m2+m12, d1 = m0+m01+m12, d2 = m0+m1+m02
            let d: Vec<String> = [[0usize, 1, 2, 5], [0, 3, 5, 9], [0, 1, 4, 9]]
                .iter()
                .map(|terms| {
                    self.sb.pick(&m[terms[0]]);
                    for &t in &terms[1..] {
                        if t < 9 {
                            self.sb.pick(&m[t]);
                            self.sb.op(OpXor, 2, Some(8));
                        }
                    }
                    self.sb.named("d")
                })
                .collect();
            for n in &m {
                self.sb.drop(n);
            }
            for n in &d {
                self.sb.take(n);
            }
            self.sb.cat();
            self.sb.cat();
            self.sb.named("p")
        };
        out
    }

    // ---- table form: carry-less products by lookup

    /// The n products of the K vectors a and b (8 bytes each), unreduced (16 bytes each). Consumes a, b.
    fn kclmul(&mut self, a: &str, b: &str, n: usize, last: bool) -> String {
        assert!(n <= 511, "a batch of at most 511 products: its lookups are indexed by u16");
        self.sb.take(b);
        self.sb.take(a);
        self.sb.op(OpInvert, 1, Some(8 * n));
        self.sb.cat();
        // the u16 index of each byte pair: [b_j, !a_i]
        let idx1: Vec<usize> = (0..n).flat_map(|p| (0..8).flat_map(move |i| (0..8).flat_map(move |j| [8 * p + j, 8 * n + 8 * p + i]))).collect();
        self.gather(&idx1, 1);
        let l = self.sb.named("l");
        if last {
            self.sb.take("T8");
        } else {
            self.sb.pick("T8");
        }
        self.sb.take(&l);
        self.sb.num(2);
        self.sb.op(OpGather, 3, Some(128 * n));
        // 16 rows: row k holds, for every output byte r, the k-th term that lands on it
        let mut rows = vec![vec![u16::MAX as usize; 16 * n]; 16];
        for p in 0..n {
            for r in 0..16usize {
                let lo = (0..8usize).filter(|&i| r >= i && r - i < 8).map(|i| 2 * (64 * p + 8 * i + r - i));
                let hi = (0..8usize).filter(|&i| r >= i + 1 && r - 1 - i < 8).map(|i| 2 * (64 * p + 8 * i + r - 1 - i) + 1);
                for (k, at) in lo.chain(hi).enumerate() {
                    rows[k][16 * p + r] = at;
                }
            }
        }
        let idx3: Vec<usize> = rows.concat();
        self.gather(&idx3, 1);
        self.fold_halves(4);
        self.kprods += n;
        self.batches += 1;
        self.sb.named("u")
    }

    /// The n unreduced products in u (16 bytes each), reduced (8 bytes each). Consumes u.
    fn kred(&mut self, u: &str, n: usize) {
        self.sb.pick(u);
        self.sb.data(&[0, 1, 2, 3, 4, 5, 6, 7]);
        self.sb.cat();
        let idx: Vec<usize> = (0..8).flat_map(|k| (0..n).flat_map(move |p| [16 * p + 8 + k, 16 * n + k])).collect();
        self.gather(&idx, 1);
        let l = self.sb.named("l");
        self.sb.pick("TR");
        self.sb.take(&l);
        self.sb.num(8);
        self.sb.op(OpGather, 3, Some(64 * n));
        self.fold_halves(3);
        let h = self.sb.named("h");
        self.sb.take(u);
        self.gather(&(0..n).map(|p| 2 * p).collect::<Vec<_>>(), 8);
        self.sb.take(&h);
        self.sb.op(OpXor, 2, Some(8 * n));
    }

    // ---- elementwise products of E vectors (vector and table forms): K-level Karatsuba

    /// The n products a_p b_p of the E vectors a and b. Consumes a and b.
    fn emul_vec(&mut self, form: Form, a: &str, b: &str, n: usize, last: bool) -> String {
        let mut six = vec![];
        for x in [a, b] {
            let c: Vec<String> = (0..3)
                .map(|c| {
                    self.sb.pick(x);
                    self.gather(&(0..n).map(|p| 3 * p + c).collect::<Vec<_>>(), 8);
                    self.sb.named("c")
                })
                .collect();
            self.sb.drop(x);
            let s: Vec<String> = [(0, 1), (0, 2), (1, 2)].iter().map(|&(i, j)| self.xor(&c[i], &c[j])).collect();
            for v in c.iter().chain(&s) {
                self.sb.take(v);
            }
            for _ in 0..5 {
                self.sb.cat();
            }
            six.push(self.sb.named("six"));
        }
        let w = match form {
            Form::Vector | Form::VectorNoGather => {
                self.sb.take(&six[0]);
                self.sb.take(&six[1]);
                self.sb.bitprod(|sb| sb.num(1), 0, 1, 6 * n);
                self.kprods += 6 * n;
                self.batches += 1;
                8
            }
            Form::Table => {
                let u = self.kclmul(&six[0], &six[1], 6 * n, last);
                self.sb.take(&u);
                16
            }
            _ => unreachable!(),
        };
        let m = self.sb.named("m6");
        let blk = n * w;
        let mb: Vec<String> = (0..6)
            .map(|k| {
                self.sb.pick(&m);
                self.sb.substr(k * blk, (k + 1) * blk);
                self.sb.named("mb")
            })
            .collect();
        self.sb.drop(&m);
        // d0 = m0+m1+m2+m12, d1 = m0+m01+m12, d2 = m0+m1+m02
        for terms in [&[0usize, 1, 2, 5][..], &[0, 3, 5], &[0, 1, 4]] {
            self.sb.pick(&mb[terms[0]]);
            for &t in &terms[1..] {
                self.sb.pick(&mb[t]);
                self.sb.op(OpXor, 2, Some(blk));
            }
        }
        self.sb.cat();
        self.sb.cat();
        for v in &mb {
            self.sb.drop(v);
        }
        if form == Form::Table {
            let d = self.sb.named("d");
            self.kred(&d, 3 * n);
        }
        self.gather(&(0..n).flat_map(|p| [p, n + p, 2 * n + p]).collect::<Vec<_>>(), 8);
        self.sb.named("prod")
    }

    fn finish(self, expected: &[u8], label: &str, tamper: &[usize]) -> PartOut {
        let Script { mut sb, form, patterns, kprods, batches } = self;
        sb.data(expected);
        sb.eqv();
        let (s, p) = sb.finish();
        let used = check_added(&format!("{label} ({form:?})"), &s, form.allowed());
        (measure(label, &s, &p, tamper), patterns, kprods, batches, used)
    }
}

/// A part's measurement, index-vector bytes, K products, batches and the added opcodes it uses.
type PartOut = (Meas, usize, usize, usize, String);

/// Units of a script, also beyond the compute budget a transaction can commit (its masses are then left at 0).
fn exec_units(redeem: &[u8], payload: &[u8]) -> Result<u64, String> {
    let mut sig = vec![];
    Sb::raw_data(&mut sig, redeem);
    let outpoint = TransactionOutpoint::new(TransactionId::from_bytes([9; 32]), 0);
    let input = TransactionInput::new_with_compute_budget(outpoint, sig, MAX_TX_IN_SEQUENCE_NUM, 0);
    let entry = UtxoEntry::new(VALUE, pay_to_script_hash_script(redeem), 0, false, None);
    let out = TransactionOutput::new(VALUE - FEE, pay_to_script_hash_script(&[OpTrue]));
    let tx = Transaction::new(1, vec![input], vec![out], 0, SUBNETWORK_ID_NATIVE, 0, payload.to_vec());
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
    Ok(vm.used_script_units().0)
}

/// Accepts the real payload and rejects each tampered one; masses when the transaction can commit its budget.
fn measure(label: &str, s: &[u8], p: &[u8], tamper: &[usize]) -> Meas {
    let m = match run(s, p) {
        Ok(m) => m,
        Err(e) if e.contains("exceeds u16") => {
            let units = exec_units(s, p).unwrap_or_else(|e| panic!("{label}: the real data must be accepted: {e}"));
            Meas { units, compute: 0, transient: 0, script: s.len(), payload: p.len() }
        }
        Err(e) => panic!("{label}: the real data must be accepted: {e}"),
    };
    for &at in tamper {
        let mut bad = p.to_vec();
        bad[at] ^= 1;
        assert!(exec_units(s, &bad).is_err(), "{label}: tampered payload byte {at} must be rejected");
    }
    m
}

// ---------------------------------------------------------------- the parts

/// eq(l, r) = prod_i (1 + l_i + r_i).
fn eq_part(form: Form, l: &[E3], r: &[E3], out: &E3) -> PartOut {
    let n = l.len();
    let mut s = Script::new(form);
    match form {
        Form::BaseE | Form::BaseK => {
            let mut acc: Option<String> = None;
            for i in 0..n {
                let a = s.read(&enc(&l[i]));
                let b = s.read(&enc(&r[i]));
                let x = s.xor(&a, &b);
                s.sb.drop(&a);
                s.sb.drop(&b);
                s.sb.take(&x);
                s.sb.data(&enc(&ONE));
                s.sb.op(OpXor, 2, Some(24));
                let f = s.sb.named("f");
                acc = Some(match acc {
                    None => f,
                    Some(a) => {
                        let p = if form == Form::BaseE { s.mul(&a, &f) } else { s.emul_k(&a, &f) };
                        s.sb.drop(&a);
                        s.sb.drop(&f);
                        p
                    }
                });
            }
            s.sb.take(&acc.unwrap());
        }
        Form::Vector | Form::VectorNoGather | Form::Table => {
            let a = s.read(&encs(l));
            let b = s.read(&encs(r));
            let x = s.xor(&a, &b);
            s.sb.drop(&a);
            s.sb.drop(&b);
            s.sb.take(&x);
            s.sb.data(&enc(&ONE).repeat(n));
            s.sb.op(OpXor, 2, Some(24 * n));
            // a product tree: pair up the factors, carry an odd one
            let mut cur = s.sb.named("f");
            let mut len = n;
            while len > 1 {
                let half = len / 2;
                let odd = len % 2 == 1;
                let parts: Vec<String> = [0, 1]
                    .iter()
                    .map(|&o| {
                        s.sb.pick(&cur);
                        s.gather(&(0..half).map(|p| 2 * p + o).collect::<Vec<_>>(), 24);
                        s.sb.named("half")
                    })
                    .collect();
                let carry = odd.then(|| {
                    s.sb.pick(&cur);
                    s.sb.substr(24 * (len - 1), 24 * len);
                    s.sb.named("carry")
                });
                s.sb.drop(&cur);
                let p = s.emul_vec(form, &parts[0], &parts[1], half, half == 1 && !odd);
                if let Some(c) = carry {
                    s.sb.take(&p);
                    s.sb.take(&c);
                    s.sb.cat();
                    cur = s.sb.named("f");
                } else {
                    cur = p;
                }
                len = half + odd as usize;
            }
            s.sb.take(&cur);
        }
    }
    let pay = s.sb.pay.len();
    s.finish(&enc(out), "eq evaluation", &[0, 30, pay - 1])
}

/// The same eq evaluation with one OpFieldBitProduct over E (n = 25, all bits set).
fn eq_part_bitproduct_e(l: &[E3], r: &[E3], out: &E3) -> Meas {
    let n = l.len();
    let mut s = Script::new(Form::Vector);
    let a = s.read(&encs(l));
    let b = s.read(&encs(r));
    let x = s.xor(&a, &b);
    s.sb.drop(&a);
    s.sb.drop(&b);
    s.sb.take(&x);
    s.sb.data(&enc(&ONE).repeat(n));
    s.sb.op(OpXor, 2, Some(24 * n));
    let f = s.sb.named("f");
    s.sb.pick(&f);
    s.sb.substr(0, 24);
    s.sb.take(&f);
    s.sb.substr(24, 24 * n);
    s.sb.bitprod(|sb| sb.num((1i64 << (n - 1)) - 1), 0, n - 1, 1);
    let pay = s.sb.pay.len();
    s.finish(&enc(out), "eq evaluation, one BitProduct", &[0, pay - 1]).0
}

/// The 64 fold weights from the 6 challenges: w = [1 + a0, a0], then w = (w (1 + a_k)) || (w a_k).
fn tensor_part(form: Form, alphas: &[E3], want: &[E3]) -> PartOut {
    let mut s = Script::new(form);
    let mut tw: Vec<(String, String)> = vec![];
    for a in alphas {
        let x = s.read(&enc(a));
        s.sb.pick(&x);
        s.sb.data(&enc(&ONE));
        s.sb.op(OpXor, 2, Some(24));
        let y = s.sb.named("1+a");
        tw.push((y, x));
    }
    // first step: no product
    s.sb.pick(&tw[0].0);
    s.sb.pick(&tw[0].1);
    s.sb.cat();
    let mut w = s.sb.named("w");
    for k in 1..alphas.len() {
        let m = 1usize << k;
        match form {
            Form::BaseE | Form::BaseK => {
                let mut outs = vec![];
                for bit in 0..2 {
                    let c = if bit == 0 { tw[k].0.clone() } else { tw[k].1.clone() };
                    for i in 0..m {
                        s.sb.pick(&w);
                        s.sb.substr(24 * i, 24 * i + 24);
                        let wi = s.sb.named("wi");
                        let p = if form == Form::BaseE { s.mul(&wi, &c) } else { s.emul_k(&wi, &c) };
                        s.sb.drop(&wi);
                        outs.push(p);
                    }
                }
                s.sb.drop(&w);
                for o in &outs {
                    s.sb.take(o);
                }
                for _ in 1..outs.len() {
                    s.sb.cat();
                }
                w = s.sb.named("w");
            }
            Form::Vector | Form::VectorNoGather | Form::Table => {
                s.sb.pick(&w);
                s.sb.take(&w);
                s.sb.cat();
                let aa = s.sb.named("ww");
                s.sb.pick(&tw[k].0);
                s.sb.pick(&tw[k].1);
                s.sb.cat();
                s.gather(&(0..2 * m).map(|i| i / m).collect::<Vec<_>>(), 24);
                let bb = s.sb.named("cc");
                w = s.emul_vec(form, &aa, &bb, 2 * m, k == alphas.len() - 1);
            }
        }
    }
    for (y, x) in &tw {
        s.sb.drop(y);
        s.sb.drop(x);
    }
    s.sb.take(&w);
    let pay = s.sb.pay.len();
    s.finish(&encs(want), "fold weights", &[0, 30, pay - 1])
}

/// One level-0 row (64 words of K) folded: the verifier's rounds (base forms) or the inner product with
/// the weights, which are read from the payload as the tensor part computes them.
fn row_part(form: Form, words: &[u64], alphas: &[E3], w: &[E3], out: &E3) -> PartOut {
    let mut s = Script::new(form);
    let kbytes: Vec<u8> = words.iter().flat_map(|k| k.to_le_bytes()).collect();
    match form {
        Form::BaseE | Form::BaseK => {
            let a: Vec<String> = alphas.iter().map(|a| s.read(&enc(a))).collect();
            // round 0 on the words: v_2m + a0 (v_2m + v_2m+1)
            let mut vals: Vec<String> = vec![];
            for m in 0..32 {
                let (x, y) = (s.read(&words[2 * m].to_le_bytes()), s.read(&words[2 * m + 1].to_le_bytes()));
                let t = s.xor(&x, &y);
                s.sb.drop(&y);
                let wide = |s: &mut Script, n: &str| {
                    s.sb.take(n);
                    s.sb.data(&[0; 16]);
                    s.sb.cat();
                    s.sb.named("e")
                };
                let p = if form == Form::BaseE {
                    let t = wide(&mut s, &t);
                    let p = s.mul(&a[0], &t);
                    s.sb.drop(&t);
                    p
                } else {
                    let p = s.emul_k(&a[0], &t);
                    s.sb.drop(&t);
                    p
                };
                let x = wide(&mut s, &x);
                let v = s.xor(&x, &p);
                s.sb.drop(&x);
                s.sb.drop(&p);
                vals.push(v);
            }
            for j in 1..alphas.len() {
                let mut next = vec![];
                for m in 0..vals.len() / 2 {
                    let t = s.xor(&vals[2 * m], &vals[2 * m + 1]);
                    let p = if form == Form::BaseE { s.mul(&a[j], &t) } else { s.emul_k(&a[j], &t) };
                    s.sb.drop(&t);
                    let v = s.xor(&vals[2 * m], &p);
                    s.sb.drop(&p);
                    next.push(v);
                }
                for v in &vals {
                    s.sb.drop(v);
                }
                vals = next;
            }
            for x in &a {
                s.sb.drop(x);
            }
            s.sb.take(&vals[0]);
        }
        Form::Vector | Form::VectorNoGather => {
            let wn = s.read(&encs(w));
            let v = s.read(&kbytes);
            s.sb.take(&wn);
            s.sb.take(&v);
            s.sb.dot(64, 1);
            s.kprods += 3 * 64;
            s.batches += 1;
        }
        Form::Table => {
            let wn = s.read(&encs(w));
            let v = s.read(&kbytes);
            s.sb.take(&v);
            s.gather(&(0..64).flat_map(|i| [i, i, i]).collect::<Vec<_>>(), 8);
            let vv = s.sb.named("vvv");
            // the 192 products w_i,c v_i, in [i][c] order: halving folds the sum over i
            let u = s.kclmul(&wn, &vv, 192, true);
            s.sb.take(&u);
            s.fold_halves(6);
            let u = s.sb.named("u");
            s.kred(&u, 3);
        }
    }
    let pay = s.sb.pay.len();
    s.finish(&enc(out), "row fold", &[0, 9, pay - 1])
}

// ---------------------------------------------------------------- the bytecode pass's lookups

/// How a weight is looked up by its position: OpGather from a copy of the table, many at once; a copy
/// of the 128-entry piece of the table that holds it and an OpSubstr; or a read of the table in the
/// payload at the position's offset (positions are the program's, so offsets are script constants).
#[derive(Clone, Copy, PartialEq, Debug)]
enum Way {
    Gather,
    Piece,
    Payload,
}

/// One block's weight table: eq over the block's 14 coordinates, 2^14 elements of E (24 bytes).
const LOOKUP_TABLE: usize = 1 << 14;
const PIECE: usize = 128;

/// The groups' sums: each group's weights looked up and added. The table is in the payload (Gather and
/// Piece ways read it once, as the verifier would hold it after computing it). Returns the
/// measurement of the whole script (accepting the real data, rejecting tampering), the units of the
/// lookups and sums alone (the script without them subtracted) and their script bytes.
fn lookup_part(way: Way, table: &[u8], groups: &[Vec<usize>], label: &str) -> (Meas, u64, usize) {
    let (g, per) = (groups.len(), groups[0].len());
    assert!(groups.iter().all(|x| x.len() == per) && per.is_power_of_two());
    let build = |lookups: bool, compare: bool| -> (Vec<u8>, Vec<u8>, usize) {
        let mut sb = Sb { s: vec![], st: vec![], pay: table.to_vec(), ctr: 0 };
        match way {
            Way::Gather => {
                sb.read_at(0, table.len());
                sb.name("TB");
            }
            Way::Piece => {
                for k in 0..table.len() / (24 * PIECE) {
                    sb.read_at(24 * PIECE * k, 24 * PIECE);
                    sb.name(&format!("P{k}"));
                }
            }
            Way::Payload => {}
        }
        let before = sb.s.len();
        if lookups {
            match way {
                Way::Gather => {
                    // slot-major: element s * g + j is group j's s-th weight; halving sums the slots
                    sb.pick("TB");
                    let idx: Vec<usize> = (0..per).flat_map(|s| groups.iter().map(move |x| x[s])).collect();
                    sb.gather(&idx, 24);
                    for _ in 0..per.trailing_zeros() {
                        let w = sb.w();
                        let x = sb.named("f");
                        sb.pick(&x);
                        sb.substr(0, w / 2);
                        sb.take(&x);
                        sb.substr(w / 2, w);
                        sb.op(OpXor, 2, Some(w / 2));
                    }
                }
                Way::Piece | Way::Payload => {
                    for (j, x) in groups.iter().enumerate() {
                        for (s, &pos) in x.iter().enumerate() {
                            if way == Way::Piece {
                                sb.pick(&format!("P{}", pos / PIECE));
                                sb.substr(24 * (pos % PIECE), 24 * (pos % PIECE) + 24);
                            } else {
                                sb.read_at(24 * pos, 24);
                            }
                            if s > 0 {
                                sb.op(OpXor, 2, Some(24));
                            }
                        }
                        if j > 0 {
                            sb.cat();
                        }
                    }
                }
            }
            if compare {
                let sums: Vec<u8> = groups
                    .iter()
                    .flat_map(|x| x.iter().fold([0u8; 24], |mut acc, &pos| {
                        acc.iter_mut().zip(&table[24 * pos..24 * pos + 24]).for_each(|(a, b)| *a ^= b);
                        acc
                    }))
                    .collect();
                sb.data(&sums);
                sb.eqv();
            } else {
                sb.op(OpDrop, 1, None);
            }
        }
        let bytes = sb.s.len() - before;
        let (s, p) = sb.finish();
        (s, p, bytes)
    };
    let (s, p, bytes) = build(true, true);
    check_added(label, &s, if way == Way::Gather { &["Gather"] } else { &[] });
    let tamper = [24 * groups[0][0], 24 * groups[g - 1][per - 1] + 23];
    let m = measure(label, &s, &p, &tamper);
    let units = |l: bool| {
        let (s, p, _) = build(l, false);
        exec_units(&s, &p).unwrap_or_else(|e| panic!("{label}: {e}"))
    };
    (m, units(true) - units(false), bytes)
}

#[test]
fn leanvm_field() {
    let path = std::env::var("LEANVM_VALUES").expect("set LEANVM_VALUES to bench/leanvm/results/rate<R>/leanvm-values.json");
    let j: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();

    // the native arithmetic gives the verifier's values
    let eq = &j["eq_eval_26"];
    let (l, r, eq_out) = (es_of(&eq["left"]), es_of(&eq["right"]), e_of(&eq["out"]));
    assert_eq!(l.iter().zip(&r).fold(ONE, |acc, (&a, &b)| emul(acc, eadd(eadd(ONE, a), b))), eq_out, "eq_eval");
    let fr = &j["fold_row_64"];
    let (vals, alphas, fold_out) = (es_of(&fr["values"]), es_of(&fr["alphas"]), e_of(&fr["out"]));
    assert!(vals.iter().all(|v| v[1] == 0 && v[2] == 0), "level-0 lanes are words of K");
    assert_eq!(fold_row(vals.clone(), &alphas), fold_out, "fold_row");
    let w = tensor(&alphas);
    let words: Vec<u64> = vals.iter().map(|v| v[0]).collect();
    assert_eq!(w.iter().zip(&words).fold([0; 3], |acc, (&wi, &v)| eadd(acc, ek(wi, v))), fold_out, "fold as an inner product");
    for (name, v) in [("fold_row_16", &j["fold_row_16"])] {
        assert_eq!(fold_row(es_of(&v["values"]), &es_of(&v["alphas"])), e_of(&v["out"]), "{name}");
    }

    let mut lines = vec![];
    let mut say = |l: String| {
        println!("{l}");
        lines.push(l);
    };
    // single operations
    {
        let e1 = enc(&[0x1234_5678_9abc_def0, 0x0fed_cba9_8765_4321, 0x1111_2222_3333_4444]);
        let e2 = enc(&[0x9999_aaaa_bbbb_cccc, 0x1357_9bdf_2468_ace0, 0x0f0f_f0f0_3c3c_c3c3]);
        let lv = levels();
        let unit = |a: Vec<u8>, b: Vec<u8>, code: u8| {
            units_of(
                &[2],
                &lv,
                &|sb| {
                    sb.data(&a);
                    sb.data(&b);
                    sb.f(code);
                },
                &|sb| {
                    sb.data(&a);
                    sb.data(&b);
                },
            )
        };
        say(format!(
            "SINGLE OpFieldMul E={} OpFieldMul K={} OpFieldAdd E={} OpXor E={}",
            unit(e1.clone(), e2.clone(), OpFieldMul),
            unit(e1[..8].to_vec(), e2[..8].to_vec(), OpFieldMul),
            unit(e1.clone(), e2.clone(), OpFieldAdd),
            unit(e1.clone(), e2.clone(), OpXor)
        ));
    }
    let tw = tensor(&alphas);
    for form in FORMS {
        let parts = [
            ("eq evaluation (26 coordinates, 25 E products)", eq_part(form, &l, &r, &eq_out), 25usize),
            ("fold weights (6 challenges, 124 E products)", tensor_part(form, &alphas, &tw), 124),
            ("row fold (64 words, 64 E x K terms)", row_part(form, &words, &alphas, &tw, &fold_out), 64),
        ];
        for (name, (m, patterns, kprods, batches, used), count) in parts {
            say(format!(
                "PART {name:48} | {form:?} | units={} per_product={} compute_mass={} transient_mass={} script={} payload={} pattern_bytes={patterns} k_products={kprods} batches={batches} added={used}",
                m.units,
                m.units / count as u64,
                m.compute,
                m.transient,
                m.script,
                m.payload
            ));
        }
    }
    let m = eq_part_bitproduct_e(&l, &r, &eq_out);
    say(format!(
        "PART {:48} | VectorE | units={} per_product={} compute_mass={} transient_mass={} script={} payload={}",
        "eq evaluation, one BitProduct over E",
        m.units,
        m.units / 25,
        m.compute,
        m.transient,
        m.script,
        m.payload
    ));
    say(format!("TABLES product table {} bytes, reduction table {} bytes", table8().len(), table_red().len()));

    // the bytecode pass's lookups: a synthetic weight table of the real size, groups of 16 distinct
    // positions (the real groups average 18.8), as many groups as one OpGather output holds
    let mut seed = 0x5eed_u64;
    let mut next = move || {
        seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        seed >> 17
    };
    let table: Vec<u8> = (0..24 * LOOKUP_TABLE).map(|_| next() as u8).collect();
    let mut group = |n: usize| -> Vec<Vec<usize>> {
        (0..n)
            .map(|_| {
                let mut x: Vec<usize> = vec![];
                while x.len() < 16 {
                    let p = next() as usize % LOOKUP_TABLE;
                    if !x.contains(&p) {
                        x.push(p);
                    }
                }
                x
            })
            .collect()
    };
    let (big, small) = (group(2048), group(64));
    for (way, groups) in [(Way::Gather, &big), (Way::Piece, &small), (Way::Payload, &small)] {
        let n = groups.len() * groups[0].len();
        let (m, units, bytes) = lookup_part(way, &table, groups, &format!("bytecode lookups ({way:?})"));
        say(format!(
            "LOOKUP {way:?} | lookups={n} groups={} table={} units={units} per_lookup={:.1} script_per_lookup={:.2} whole_script_units={}",
            groups.len(),
            LOOKUP_TABLE,
            units as f64 / n as f64,
            bytes as f64 / n as f64,
            m.units
        ));
    }
    if let Ok(path) = std::env::var("LEANVM_RESULTS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}
