// Compares field.rs (with and without the 31-bit kernels) and two library-backed variants with FLINT.
use fieldbench::{cb, cur, ml, *};
use num_bigint::BigUint;
use rand::{rngs::StdRng, Rng, SeedableRng};
use std::collections::BTreeMap;

struct Tow { p: BigUint, w: usize, two: bool, lv: Vec<u8>, degs: Vec<usize>, o: *mut Opaque, prime: bool, kind: &'static str }
impl Tow { fn by(&self, d: usize) -> usize { if self.two { d.div_ceil(8) } else { d * self.w } }
    /// degree the opcode assigns to a byte length: the highest level with that width
    fn canon(&self, d: usize) -> usize { *self.degs.iter().rev().find(|x| self.by(**x) == self.by(d)).unwrap() } }
fn limb(v: &BigUint, w: usize) -> Vec<u8> { let mut b = v.to_bytes_le(); b.resize(w, 0); b }
fn enc(p: &BigUint, w: usize, c: &[BigUint]) -> Vec<u8> {
    if *p == BigUint::from(2u8) { let mut b = vec![0u8; c.len().div_ceil(8)]; for (i, x) in c.iter().enumerate() { b[i / 8] |= (x.bit(0) as u8) << (i % 8); } b }
    else { c.iter().flat_map(|x| limb(x, w)).collect() }
}
fn rnd(r: &mut StdRng, p: &BigUint) -> BigUint { BigUint::from_bytes_le(&(0..p.bits() as usize / 8 + 9).map(|_| r.r#gen::<u8>()).collect::<Vec<_>>()) % p }
fn elem(r: &mut StdRng, t: &Tow, d: usize) -> Vec<u8> {
    let s = r.gen_range(0..16);
    let c: Vec<BigUint> = (0..d).map(|i| match s { 0 => BigUint::ZERO, 1 => BigUint::from((i == 0) as u8), 2 => &t.p - 1u8, 3 if i > 0 => BigUint::ZERO, 4 if i % 2 == 1 => BigUint::ZERO, 5 if i + 1 < d => BigUint::ZERO,
        6 => if r.r#gen() { &t.p - 1u8 } else { BigUint::ZERO }, _ => rnd(r, &t.p) }).collect();
    enc(&t.p, t.w, &c)
}
/// mode per level: 0 dense, 1 binomial with coefficient in the level below, 2 binomial base constant, 3 zero (nilpotent)
fn tower(r: &mut StdRng, p: BigUint, ks: &[usize], modes: Option<&[u8]>, kind: &'static str) -> Tow {
    let two = p == BigUint::from(2u8); let w = (((&p - 1u8).bits()) as usize).div_ceil(8).max(1);
    let (mut lv, mut degs) = (vec![], vec![1usize]);
    for (i, k) in ks.iter().enumerate() {
        let s = *degs.last().unwrap(); let m = modes.map_or_else(|| [0u8, 1, 1, 2, 2, 0, 1, 3][r.gen_range(0..8)], |m| m[i]);
        let mut c: Vec<BigUint> = (0..s * k).map(|j| match m { 0 => rnd(r, &p), 1 if j < s => rnd(r, &p), 2 if j == 0 => rnd(r, &p), _ => BigUint::ZERO }).collect();
        if m == 0 && r.gen_bool(0.3) { for x in c.iter_mut() { if r.r#gen() { *x = BigUint::ZERO } } }
        lv.push(*k as u8); lv.extend(enc(&p, w, &c)); degs.push(s * k);
    }
    raw(p, w, two, lv, degs, kind)
}
fn raw(p: BigUint, w: usize, two: bool, lv: Vec<u8>, degs: Vec<usize>, kind: &'static str) -> Tow {
    let pb = p.to_bytes_le(); let o = unsafe { orc_new(pb.as_ptr(), pb.len(), lv.as_ptr(), lv.len()) }; let prime = unsafe { orc_is_prime(o) } != 0;
    Tow { p, w, two, lv, degs, o, prime, kind }
}
macro_rules! imp { ($m:ident, $t:expr) => { { use $m::field::*; Field::define(&$t.p.to_bytes_le(), &$t.lv).unwrap() } } }
trait F { fn op(&self, o: u8, a: &[u8], b: &[u8]) -> Result<Vec<u8>, String>; fn dot(&self, a: &[u8], b: &[u8], n: usize, m: usize) -> Result<Vec<u8>, String>;
    fn binv(&self, v: &[u8], w: &[u8], n: usize) -> Result<Vec<u8>, String>; fn fold(&self, v: &[u8], t: &[u8], a: &[u8], e: &[u8], p: usize) -> Result<Vec<u8>, String>;
    fn bitp(&self, i: &[u8], b: &[u8], q: u64, lo: u32, n: usize, m: usize) -> Result<Vec<u8>, String>; fn red(&self, b: &[u8], n: usize) -> Result<Vec<u8>, String>; }
macro_rules! wrap { ($m:ident) => { impl F for $m::field::Field {
    fn op(&self, o: u8, a: &[u8], b: &[u8]) -> Result<Vec<u8>, String> { use $m::field::FieldOp::*; self.apply(match o { 0 => Add, 1 => Sub, 2 => Mul, _ => Inv }, a, b).map_err(|e| format!("{e:?}")) }
    fn dot(&self, a: &[u8], b: &[u8], n: usize, m: usize) -> Result<Vec<u8>, String> { $m::field::Field::dot(self, a, b, n, m).map_err(|e| format!("{e:?}")) }
    fn binv(&self, v: &[u8], w: &[u8], n: usize) -> Result<Vec<u8>, String> { self.batch_inv(v, w, n).map_err(|e| format!("{e:?}")) }
    fn fold(&self, v: &[u8], t: &[u8], a: &[u8], e: &[u8], p: usize) -> Result<Vec<u8>, String> { $m::field::Field::fold(self, v, t, a, e, p).map_err(|e| format!("{e:?}")) }
    fn bitp(&self, i: &[u8], b: &[u8], q: u64, lo: u32, n: usize, m: usize) -> Result<Vec<u8>, String> { self.bit_product(i, b, q, lo, n, m).map_err(|e| format!("{e:?}")) }
    fn red(&self, b: &[u8], n: usize) -> Result<Vec<u8>, String> { self.reduce(b, n).map_err(|e| format!("{e:?}")) }
} } }
wrap!(cur); wrap!(cb); wrap!(ml);

#[derive(Default)] struct St { n: BTreeMap<(String, &'static str, &'static str), u64>, bad: u64, policy: u64, policy_ex: Vec<String>, native: u64, fields: BTreeMap<&'static str, u64>, words: u64, noinv: u64 }
impl St { fn ok(&mut self, v: &str, k: &'static str, op: &'static str) { *self.n.entry((v.to_string(), k, op)).or_default() += 1; }
    fn bad(&mut self, s: String) { self.bad += 1; if self.bad <= 20 { println!("MISMATCH {s}"); } } }
fn h(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }

fn run(t: &Tow, r: &mut StdRng, st: &mut St, reps: usize) {
    let opname = ["add", "sub", "mul", "inv"];
    *st.fields.entry(t.kind).or_default() += 1;
    unsafe { std::env::remove_var("STWO_NO_WORD_KERNELS") }; let k = imp!(cur, t); let word = k.has_word();
    unsafe { std::env::set_var("STWO_NO_WORD_KERNELS", "1") }; let g = imp!(cur, t); assert!(!g.has_word());
    let big = t.p.bits() > 64;
    let mut v: Vec<(&str, Box<dyn F>)> = vec![("current, no kernels", Box::new(g))];
    if word { st.words += 1; v.push(("current, 31-bit kernels", Box::new(k))); }
    if big && t.p.bit(0) { v.push(("tower over crypto-bigint", Box::new(imp!(cb, t)))); }
    if big { v.push(("tower over malachite", Box::new(imp!(ml, t)))); }
    let orc = |op: i32, a: &[u8], da: usize, b: &[u8], db: usize| { let mut o = vec![0u8; t.by(da.max(db))]; assert_eq!(unsafe { orc_op(t.o, op, a.as_ptr(), da as i64, b.as_ptr(), db as i64, o.as_mut_ptr()) }, 0); o };
    let ds: Vec<usize> = { let mut d: Vec<usize> = t.degs.iter().map(|d| t.canon(*d)).collect(); d.dedup(); d };
    let ctx = |t: &Tow| format!("p={} levels={}", t.p, h(&t.lv));
    // native FLINT finite field for one-level towers
    let nat = if t.prime && t.degs.len() == 2 { let pb = t.p.to_bytes_le(); let f = unsafe { fqd_new(pb.as_ptr(), pb.len(), t.lv[1..].as_ptr(), t.degs[1] as i64, t.w, t.two as i32) };
        if unsafe { fqd_irred(f) } != 0 { Some(f) } else { unsafe { fqd_free(f) }; None } } else { None };
    for _ in 0..reps {
        let (da, db) = (ds[r.gen_range(0..ds.len())], ds[r.gen_range(0..ds.len())]);
        let (da, db) = if r.gen_bool(0.5) { let m = *ds.last().unwrap(); (m, m) } else { (da, db) };
        let (a, b) = (elem(r, t, da), elem(r, t, db));
        for op in 0..3u8 { let want = orc(op as i32, &a, da, &b, db);
            for (n, f) in &v { let got = f.op(op, &a, &b); if got.as_ref() != Ok(&want) { st.bad(format!("{n} {} {} a={} b={} got={got:?} want={}", opname[op as usize], ctx(t), h(&a), h(&b), h(&want))); } st.ok(n, t.kind, opname[op as usize]); } 
            if let Some(f) = nat { if da == t.degs[1] && db == da { let mut o = vec![0u8; a.len()]; unsafe { fqd_op(f, op as i32, a.as_ptr(), b.as_ptr(), o.as_mut_ptr()) }; if o != want { st.bad(format!("FLINT fq_default vs FLINT ideal {} op {op}", ctx(t))); } st.native += 1; } } }
        let unit = unsafe { orc_is_unit(t.o, a.as_ptr(), da as i64) } != 0; if !unit { st.noinv += 1; }
        let mut one = vec![0u8; a.len()]; one[0] = 1;
        let mut first: Option<Vec<u8>> = None;
        for (n, f) in &v { let got = f.op(3, &a, &[]);
            match &got { Ok(x) => { if orc(2, &a, da, x, da) != one { st.bad(format!("{n} inv {} a={} got={}", ctx(t), h(&a), h(x))); } 
                    if let Some(y) = &first { if y != x { st.bad(format!("{n} inverse differs")); } } else { first = Some(x.clone()); } }
                Err(e) if !e.contains("no inverse") => st.bad(format!("{n} inv error {e}")),
                Err(_) if unit && t.prime => st.bad(format!("{n} inv rejected a unit {} a={}", ctx(t), h(&a))),
                Err(_) if unit => { st.policy += 1; let s = format!("{n} {} a={}", ctx(t), h(&a)); if st.policy_ex.is_empty() || s.len() < st.policy_ex[0].len() { st.policy_ex = vec![s]; } }
                Err(_) => {} }
            st.ok(n, t.kind, "inv"); }
        if let Some(f) = nat { if da == t.degs[1] { let mut o = vec![0u8; a.len()]; let rc = unsafe { fqd_op(f, 3, a.as_ptr(), a.as_ptr(), o.as_mut_ptr()) }; if (rc == 0) != first.is_some() || (rc == 0 && first.as_ref() != Some(&o)) { st.bad(format!("fq_default inv {} a={}", ctx(t), h(&a))); } st.native += 1; } }
    }
    if let Some(f) = nat { unsafe { fqd_free(f) } }
    // vector operations against their definitions, evaluated by the oracle
    for _ in 0..(reps / 4).max(1) {
        let (da, db) = (ds[r.gen_range(0..ds.len())], ds[r.gen_range(0..ds.len())]);
        let (n, m) = ([1usize, 2, 5, 17, 40][r.gen_range(0..5)], r.gen_range(1..3usize));
        let a: Vec<Vec<u8>> = (0..n * m).map(|_| elem(r, t, da)).collect(); let b: Vec<Vec<u8>> = (0..n).map(|_| elem(r, t, db)).collect();
        let bf = b.concat(); let mut want = vec![];
        for row in a.chunks(n) { let rf = row.concat(); let mut o = vec![0u8; t.by(da.max(db))]; assert_eq!(unsafe { orc_dot(t.o, rf.as_ptr(), da as i64, bf.as_ptr(), db as i64, n as i64, o.as_mut_ptr()) }, 0); want.extend(o); }
        for (nm, f) in &v { let got = f.dot(&a.concat(), &bf, n, m); if got.as_ref() != Ok(&want) { st.bad(format!("{nm} dot {} n={n} m={m} da={da} db={db}", ctx(t))); } st.ok(nm, t.kind, "dot"); }
        // bit product
        let nn = r.gen_range(1..9usize); let lo = r.gen_range(0..5u32); let q = r.gen_range(0..1u64 << (lo as usize + nn));
        let init: Vec<Vec<u8>> = (0..m).map(|_| elem(r, t, da)).collect(); let bases: Vec<Vec<u8>> = (0..nn * m).map(|_| elem(r, t, db)).collect();
        let d = da.max(db); let want: Vec<u8> = (0..m).flat_map(|i| { let mut acc = init[i].clone(); let mut dd = da; if dd < d { acc.resize(t.by(d), 0); dd = d; }
            for j in 0..nn { if q >> (lo as usize + j) & 1 == 1 { acc = orc(2, &acc, dd, &bases[i * nn + j], db); } } acc }).collect();
        for (nm, f) in &v { let got = f.bitp(&init.concat(), &bases.concat(), q, lo, nn, m); if got.as_ref() != Ok(&want) { st.bad(format!("{nm} bitproduct {} da={da} db={db}", ctx(t))); } st.ok(nm, t.kind, "bitproduct"); }
        // fold
        let s = r.gen_range(1..4u32); let n = 1usize << s; let (de, dt, dal) = (ds[r.gen_range(0..ds.len())], ds[r.gen_range(0..ds.len())], ds[r.gen_range(0..ds.len())]); let d = de.max(dt).max(dal);
        let vals: Vec<Vec<u8>> = (0..n).map(|_| elem(r, t, de)).collect(); let tw: Vec<Vec<u8>> = (0..n - 1).map(|_| elem(r, t, dt)).collect(); let al = elem(r, t, dal);
        let mut c: Vec<Vec<u8>> = vals.iter().map(|x| { let mut x = x.clone(); x.resize(t.by(d), 0); x }).collect(); let (mut aa, mut off) = (al.clone(), 0);
        while c.len() > 1 { let half = c.len() / 2; c = (0..half).map(|j| { let (e, o) = (&c[2 * j], &c[2 * j + 1]); let x = orc(2, &orc(2, &orc(1, e, d, o, d), d, &tw[off + j], dt), d, &aa, dal); orc(0, &orc(0, e, d, o, d), d, &x, d) }).collect(); off += half; aa = orc(2, &aa, dal, &aa, dal); }
        let pos = r.gen_range(0..n);
        for (nm, f) in &v { let got = f.fold(&vals.concat(), &tw.concat(), &al, &vals[pos], pos); if got.as_ref() != Ok(&c[0]) { st.bad(format!("{nm} fold {} got {got:?}", ctx(t))); } st.ok(nm, t.kind, "fold"); }
        // batch inverse
        let xs: Vec<Vec<u8>> = (0..7).map(|_| elem(r, t, da)).filter(|x| unsafe { orc_is_unit(t.o, x.as_ptr(), da as i64) } != 0).collect();
        if !xs.is_empty() { let prod = xs[1..].iter().fold(xs[0].clone(), |p, x| orc(2, &p, da, x, da));
            if let Ok(w) = v[0].1.op(3, &prod, &[]) { for (nm, f) in &v { match f.binv(&xs.concat(), &w, xs.len()) { Ok(o) => for (x, y) in xs.iter().zip(o.chunks(w.len())) { let mut one = vec![0u8; w.len()]; one[0] = 1; if orc(2, x, da, y, da) != one { st.bad(format!("{nm} batchinv {}", ctx(t))); } }, Err(e) => st.bad(format!("{nm} batchinv {e}")) } st.ok(nm, t.kind, "batchinv"); } } }
        // reduce
        if !t.two { let (n, c) = (r.gen_range(1..5usize), r.gen_range(1..=64usize)); let b: Vec<u8> = (0..n * c).map(|_| r.r#gen()).collect(); let mut want = vec![];
            for x in b.chunks(c) { let mut o = vec![0u8; t.w]; unsafe { orc_reduce(t.o, x.as_ptr(), c, o.as_mut_ptr()) }; want.extend(o); }
            for (nm, f) in &v { let got = f.red(&b, n); if got.as_ref() != Ok(&want) { st.bad(format!("{nm} reduce {}", ctx(t))); } st.ok(nm, t.kind, "reduce"); } }
    }
    unsafe { orc_free(t.o) };
}
fn main() {
    let scale: usize = std::env::args().nth(1).map_or(1, |s| s.parse().unwrap()); let seed: u64 = std::env::args().nth(2).map_or(1, |s| s.parse().unwrap());
    let mut r = StdRng::seed_from_u64(seed); let mut st = St::default(); let t0 = std::time::Instant::now();
    println!("PR2892 nmod_poly_mul mod 23 len 541 squaring: wrong coefficients = {}", unsafe { bug2892(23, 541) });
    for n in [2u64, 3, 5, 7, 11, 13, 17, 19, 23] { let w: Vec<i64> = (3..2401).step_by(2).filter(|l| unsafe { bug2892(n, *l as i64) } != 0).take(3).collect(); println!("  mod {n}: first wrong odd lengths up to 2400: {w:?}"); }
    println!("  same through fq_nmod_mul, F_23 degree 541..547: {:?}", (541..548).map(|d| unsafe { bug2892_fq(23, d) }).collect::<Vec<_>>());
    let is_prime = |p: &BigUint| { let pb = p.to_bytes_le(); let o = unsafe { orc_new(pb.as_ptr(), pb.len(), std::ptr::null(), 0) }; let x = unsafe { orc_is_prime(o) } != 0; unsafe { orc_free(o) }; x };
    let prime = |r: &mut StdRng, bits: u32| loop { let mut p = BigUint::ZERO; for i in 0..bits { if r.r#gen() { p.set_bit(i as u64, true); } } p.set_bit(bits as u64 - 1, true); p.set_bit(0, true); if is_prime(&p) { break p; } };
    let l4 = |k: u8, c: &[u32]| [&[k][..], &c.iter().flat_map(|x| x.to_le_bytes()).collect::<Vec<_>>()].concat();
    const P: u32 = (1 << 31) - 1; let bb = 2013265921u32;
    // shapes used in the repository tests
    let repo: Vec<(u32, Vec<u8>, Vec<usize>)> = vec![
        (P, [l4(2, &[P - 1, 0]), l4(2, &[2, 1, 0, 0])].concat(), vec![1, 2, 4]), (P, [l4(3, &[5, 0, 0]), l4(2, &[P - 1, 0, 0, 0, 0, 0])].concat(), vec![1, 3, 6]),
        (P, [l4(2, &[P - 1, 0]), l4(3, &[0, 5, 0, 0, 0, 0])].concat(), vec![1, 2, 6]), (P, l4(2, &[P - 1, 0]), vec![1, 2]), (P, l4(3, &[5, 0, 0]), vec![1, 3]),
        (bb, l4(4, &[bb - 11, 0, 0, 0]), vec![1, 4]), (bb, [l4(2, &[11, 0]), l4(2, &[3, 7, 0, 0])].concat(), vec![1, 2, 4]), (bb, [l4(3, &[2, 0, 0]), l4(2, &[5, 1, 0, 0, 0, 0])].concat(), vec![1, 3, 6]),
        (P, [l4(3, &[0, 0, 0]), l4(2, &[0; 6])].concat(), vec![1, 3, 6]), (P, [l4(3, &[5, 1, 0]), l4(2, &[P - 1, 0, 0, 0, 0, 0])].concat(), vec![1, 3, 6]),
        (P, [l4(2, &[P - 1, 0]), l4(2, &[2, 1, 0, 0]), l4(2, &[0, 0, 1, 0, 0, 0, 0, 0])].concat(), vec![1, 2, 4, 8]),
        (P, [l4(2, &[P - 1, 0]), l4(2, &[2, 1, 0, 0]), l4(3, &[0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0])].concat(), vec![1, 2, 4, 12])];
    for (p, lv, d) in repo { let t = raw(p.into(), 4, false, lv, d, "31-bit, repo shapes"); run(&t, &mut r, &mut st, 400 * scale); }
    let shapes: &[&[usize]] = &[&[2], &[3], &[2, 2], &[3, 2], &[2, 3], &[4], &[2, 2, 2], &[5], &[2, 2, 3], &[]];
    for _ in 0..150 * scale { let b = r.gen_range(25..32); let p = prime(&mut r, b); let s = shapes[r.gen_range(0..10)]; let m: Vec<u8> = s.iter().map(|_| [1, 1, 2, 2, 0, 3][r.gen_range(0..6)]).collect(); let t = tower(&mut r, p, s, Some(&m), "25..31-bit prime"); run(&t, &mut r, &mut st, 40); }
    for _ in 0..60 * scale { let b = r.gen_range(2..25); let p = prime(&mut r, b); let s = shapes[r.gen_range(0..10)]; let t = tower(&mut r, p, s, None, "2..24-bit prime"); run(&t, &mut r, &mut st, 40); }
    for _ in 0..80 * scale { let b = if r.r#gen() { 64 } else { r.gen_range(32..65) }; let p = prime(&mut r, b); let s = shapes[r.gen_range(0..10)]; let t = tower(&mut r, p, s, None, "32..64-bit prime"); run(&t, &mut r, &mut st, 40); }
    for _ in 0..80 * scale { let b = if r.r#gen() { 256 } else { [65, 100, 128, 129, 192, 255, 381, 521][r.gen_range(0..8)] }; let p = prime(&mut r, b); let s = shapes[r.gen_range(0..10)]; let t = tower(&mut r, p, s, None, "65..521-bit prime"); run(&t, &mut r, &mut st, 30); }
    let bin: &[&[usize]] = &[&[8], &[2, 2], &[2, 2, 2], &[2, 2, 2, 2, 2], &[3, 2], &[16], &[31], &[2, 4, 2], &[7, 3], &[32, 2], &[128], &[2, 2, 2, 2, 2, 2, 2]];
    for i in 0..60 * scale { let s = bin[i % 12]; let t = tower(&mut r, 2u8.into(), s, None, "p = 2"); let reps = if t.degs.last().unwrap() > &40 { 4 } else { 24 }; run(&t, &mut r, &mut st, reps); }
    { // AES field, GHASH-type field, 7-level Binius tower
        for i in 0..4 * scale { let _ = i; let t = raw(2u8.into(), 1, true, vec![8, 0x1b], vec![1, 8], "p = 2"); run(&t, &mut r, &mut st, 40);
            let mut l = vec![128u8, 0x87]; l.extend([0; 15]); let t = raw(2u8.into(), 1, true, l, vec![1, 128], "p = 2"); run(&t, &mut r, &mut st, 6);
            let (mut l, mut d) = (vec![], vec![1]); for i in 0..7 { let h = 1usize << i; l.push(2); l.extend(&(1u128 | (1 << (h + h / 2))).to_le_bytes()[..(2 * h).div_ceil(8)]); d.push(2 * h); }
            let t = raw(2u8.into(), 1, true, l, d, "p = 2"); run(&t, &mut r, &mut st, 6); } }
    for _ in 0..80 * scale { let b = [4u64, 8, 12, 30, 31, 32, 33, 64, 65, 128, 256][r.gen_range(0..11)]; let mut p = BigUint::ZERO; while p < BigUint::from(4u8) || is_prime(&p) { p = rnd(&mut r, &(BigUint::from(1u8) << b)); } let s = shapes[r.gen_range(0..10)]; let t = tower(&mut r, p, s, None, "composite modulus"); run(&t, &mut r, &mut st, 30); }
    println!("fields {:?}, with 31-bit kernels {}", st.fields, st.words);
    let mut tot: BTreeMap<String, u64> = BTreeMap::new(); let mut byk: BTreeMap<(String, &str), u64> = BTreeMap::new(); let mut byo: BTreeMap<(String, &str), u64> = BTreeMap::new();
    for ((v, k, o), n) in &st.n { *tot.entry(v.clone()).or_default() += n; *byk.entry((v.clone(), k)).or_default() += n; *byo.entry((v.clone(), o)).or_default() += n; }
    println!("cases {tot:?}"); for (k, n) in byk { println!("  {k:?} {n}"); } for (k, n) in byo { println!("  {k:?} {n}"); }
    println!("FLINT fq_default vs FLINT ideal reduction: {} cases; non-invertible operands seen {}", st.native, st.noinv);
    println!("composite modulus: unit rejected as 'no inverse' {} e.g. {:?}", st.policy, st.policy_ex);
    println!("MISMATCHES {}   ({:.0} s)", st.bad, t0.elapsed().as_secs_f64());
}
