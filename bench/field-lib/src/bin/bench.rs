use ark_ff::{fields::*, AdditiveGroup, BigInteger, PrimeField, SmallFp, SmallFpConfig, UniformRand};
use fieldbench::*;
use rand::{rngs::StdRng, Rng, SeedableRng};
use std::{hint::black_box as bb, time::Instant};
#[derive(SmallFpConfig)] #[modulus = "2147483647"] #[generator = "7"] pub struct MC; type M = SmallFp<MC>;
pub struct C2; impl Fp2Config for C2 { type Fp = M; const NONRESIDUE: M = <M as Field>::NEG_ONE; const FROBENIUS_COEFF_FP2_C1: &'static [M] = &[]; }
pub struct C4; impl Fp4Config for C4 { type Fp2Config = C2; const NONRESIDUE: Fp2<C2> = Fp2::new(<M as AdditiveGroup>::ZERO, <M as Field>::ONE); const FROBENIUS_COEFF_FP4_C1: &'static [M] = &[];
    fn mul_fp2_by_nonresidue_in_place(x: &mut Fp2<C2>) -> &mut Fp2<C2> { let (a, b) = (x.c0, x.c1); x.c0 = a.double() - b; x.c1 = b.double() + a; x } }
type Q = Fp4<C4>;
#[derive(MontConfig)] #[modulus = "115792089237316195423570985008687907853269984665640564039457584007908834671663"] #[generator = "3"] pub struct KC; type K = Fp256<MontBackend<KC, 4>>;
const R: usize = 15;
fn row(name: &str, mut v: Vec<f64>) { v.sort_by(|a, b| a.partial_cmp(b).unwrap()); println!("{name:<66} {:>10.1} ns   [{:.1} .. {:.1}]", v[v.len() / 2], v[0], v[v.len() - 1]); }
/// calls f `n` times per sample; ns per call / div
fn t(name: &str, n: usize, div: usize, mut f: impl FnMut()) { for _ in 0..n / 5 + 1 { f() } row(name, (0..R).map(|_| { let s = Instant::now(); for _ in 0..n { f() } s.elapsed().as_nanos() as f64 / n as f64 / div as f64 }).collect()); }
macro_rules! arith { ($name:expr, $f:expr, $a:expr, $b:expr, $n:expr) => { { let f = $f; for (op, o) in [(0u8, "mul"), (1, "inv")] { let n = if op == 0 { $n } else { $n / 10 }; f.probe(op, $a, $b, n);
    row(&format!("{o}, arithmetic only: {}", $name), (0..R).map(|_| f.probe(op, $a, $b, n).1.as_nanos() as f64 / n as f64).collect()); } } } }
fn main() {
    let mut r = StdRng::seed_from_u64(5); const P: u32 = (1 << 31) - 1; let nmax = 1024usize;
    let lv: Vec<u8> = [vec![2u8], [P - 1, 0].iter().flat_map(|x| x.to_le_bytes()).collect(), vec![2], [2u32, 1, 0, 0].iter().flat_map(|x| x.to_le_bytes()).collect()].concat(); let pb = P.to_le_bytes();
    let mut gen_ = || (0..4 * nmax).flat_map(|_| r.gen_range(1..P).to_le_bytes()).collect::<Vec<u8>>(); let (a, b) = (gen_(), gen_()); let (x, y) = (&a[..16], &b[..16]);
    let k = cur::field::Field::define(&pb, &lv).unwrap(); assert!(k.has_word());
    unsafe { std::env::set_var("STWO_NO_WORD_KERNELS", "1") }; let g = cur::field::Field::define(&pb, &lv).unwrap(); assert!(!g.has_word()); unsafe { std::env::remove_var("STWO_NO_WORD_KERNELS"); q_init() };
    use cur::field::FieldOp::*;
    // agreement of every route before timing
    let aq = |b: &[u8]| { let w = |i: usize| M::from(u32::from_le_bytes(b[4 * i..4 * i + 4].try_into().unwrap())); Q::new(Fp2::new(w(0), w(1)), Fp2::new(w(2), w(3))) };
    let qb = |q: &Q| [q.c0.c0, q.c0.c1, q.c1.c0, q.c1.c1].iter().flat_map(|v| (v.into_bigint().0[0] as u32).to_le_bytes()).collect::<Vec<u8>>();
    let mut o = [0u8; 16]; let m = k.apply(Mul, x, y).unwrap(); let iv = k.apply(Inv, x, &[]).unwrap();
    unsafe { qa_op_bytes(2, x.as_ptr(), y.as_ptr(), o.as_mut_ptr()); assert_eq!(m, o); qa_op_bytes(3, x.as_ptr(), y.as_ptr(), o.as_mut_ptr()); assert_eq!(iv, o); }
    assert_eq!(qb(&(aq(x) * aq(y))), m); assert_eq!(qb(&aq(x).inverse().unwrap()), iv);
    for n in [128usize, 1024] { let w = k.dot(&a[..16 * n], &b[..16 * n], n, 1).unwrap(); assert_eq!(w, g.dot(&a[..16 * n], &b[..16 * n], n, 1).unwrap());
        unsafe { qa_dot_bytes(a.as_ptr(), b.as_ptr(), n as i64, o.as_mut_ptr()); assert_eq!(w, o); qs_dot_bytes(a.as_ptr(), b.as_ptr(), n as i64, o.as_mut_ptr()); assert_eq!(w, o); } }
    println!("== QM31, one operation");
    arith!("current, 31-bit kernels", &k, x, y, 200000); arith!("current, no kernels", &g, x, y, 50000);
    arith!("tower over num-bigint", cur::field::Field::define_big(&pb, &lv), x, y, 5000);
    arith!("tower over crypto-bigint FixedMontyForm<1>", fx1::field::Field::define_big(&pb, &lv), x, y, 5000); arith!("tower over crypto-bigint BoxedMontyForm", cb::field::Field::define_big(&pb, &lv), x, y, 5000);
    unsafe { let (u, v) = (qt_load(x.as_ptr(), 1), qt_load(y.as_ptr(), 1)); t("mul, arithmetic only: FLINT fq_nmod(i) + own quadratic layer", 20, 1000, || qt_mul_chain(u, v, 1000)); t("inv, arithmetic only: FLINT fq_nmod(i) + own quadratic layer", 20, 100, || qt_inv_chain(u, 100));
        let (u, v) = (qa_load(x.as_ptr(), 1), qa_load(y.as_ptr(), 1)); t("mul, arithmetic only: FLINT fq_nmod degree 4 (basis change)", 20, 1000, || qa_mul_chain(u, v, 1000)); t("inv, arithmetic only: FLINT fq_nmod degree 4 (basis change)", 20, 100, || qa_inv_chain(u, 100)); }
    { let (mut u, v) = (aq(x), aq(y)); t("mul, arithmetic only: ark-ff 0.6 SmallFp, compile-time field", 200000, 1, || u *= bb(&v)); t("inv, arithmetic only: ark-ff 0.6 SmallFp, compile-time field", 20000, 1, || u = bb(&u).inverse().unwrap()); }
    for (o, nm) in [(Mul, "mul"), (Inv, "inv")] { let y: &[u8] = if nm == "mul" { y } else { &[] }; let n = if nm == "mul" { 50000 } else { 10000 };
        t(&format!("{nm}, bytes to bytes: current, 31-bit kernels"), n, 1, || { bb(k.apply(o, bb(x), y).unwrap()); }); t(&format!("{nm}, bytes to bytes: current, no kernels"), n, 1, || { bb(g.apply(o, bb(x), y).unwrap()); }); }
    for (op, nm) in [(2, "mul"), (3, "inv")] { t(&format!("{nm}, bytes to bytes: FLINT fq_nmod degree 4"), 20000, 1, || unsafe { qa_op_bytes(op, bb(x).as_ptr(), y.as_ptr(), o.as_mut_ptr()) }); }
    println!("== QM31 x QM31 inner product, whole call");
    for n in [128usize, 1024] { let c = 16 * n; let (a, b) = (&a[..c], &b[..c]); let z = 200000 / n; let ni = n as i64;
        t(&format!("dot {n}, bytes to bytes: current, 31-bit kernels"), z, 1, || { bb(k.dot(bb(a), b, n, 1).unwrap()); }); t(&format!("dot {n}, bytes to bytes: current, no kernels"), z / 8, 1, || { bb(g.dot(bb(a), b, n, 1).unwrap()); });
        unsafe { t(&format!("dot {n}, bytes to bytes: FLINT fq_nmod degree 4, gr dot"), z / 8, 1, || qa_dot_bytes(bb(a).as_ptr(), b.as_ptr(), ni, o.as_mut_ptr())); t(&format!("dot {n}, bytes to bytes: FLINT nmod_vec_dot x16 + own layer"), z, 1, || qs_dot_bytes(bb(a).as_ptr(), b.as_ptr(), ni, o.as_mut_ptr()));
            let (u, v) = (qa_load(a.as_ptr(), ni), qa_load(b.as_ptr(), ni)); t(&format!("dot {n}, arithmetic only: FLINT fq_nmod degree 4, gr dot"), z / 8, 1, || { qa_grdot(o.as_mut_ptr(), u, v, ni); }); t(&format!("dot {n}, arithmetic only: FLINT _fq_nmod_vec_dot"), z / 8, 1, || qa_dot(o.as_mut_ptr(), u, v, ni));
            let (mut s, mut w) = (vec![0u64; 4 * n], vec![0u64; 4 * n]); qs_split(a.as_ptr(), ni, s.as_mut_ptr()); qs_split(b.as_ptr(), ni, w.as_mut_ptr()); t(&format!("dot {n}, arithmetic only: FLINT nmod_vec_dot x16"), z, 1, || qs_dot(bb(&s).as_ptr(), w.as_ptr(), ni, o.as_mut_ptr())); }
        let (u, v): (Vec<Q>, Vec<Q>) = (a.chunks(16).map(aq).collect(), b.chunks(16).map(aq).collect()); t(&format!("dot {n}, arithmetic only: ark-ff, compile-time field"), z, 1, || { bb(bb(&u).iter().zip(&v).map(|(x, y)| *x * y).sum::<Q>()); }); }
    println!("== QM31 conversion, bytes -> internal -> bytes, per element (1024)");
    t("conversion: current, 31-bit kernels", 200, nmax, || { bb(k.probe_conv(bb(&a), nmax)); }); t("conversion: current, no kernels", 100, nmax, || { bb(g.probe_conv(bb(&a), nmax)); });
    unsafe { let v = qa_load(a.as_ptr(), 1024); let mut o = vec![0u8; a.len()]; t("conversion: FLINT fq_nmod degree 4, objects reused", 100, nmax, || { qa_reload(v, bb(&a).as_ptr(), 1024); qa_store(o.as_mut_ptr(), v, 1024) }); assert_eq!(o, a); }

    println!("== 256-bit prime (secp256k1 base field)");
    let kp = <K as PrimeField>::MODULUS.to_bytes_le(); let kb = |v: &K| v.into_bigint().to_bytes_le(); let mut e = || (0..nmax).map(|_| K::rand(&mut r)).collect::<Vec<_>>(); let (u, v) = (e(), e());
    let (a, b): (Vec<u8>, Vec<u8>) = (u.iter().flat_map(kb).collect(), v.iter().flat_map(kb).collect()); let (x, y) = (&a[..32], &b[..32]);
    let fc = cur::field::Field::define(&kp, &[]).unwrap(); let fb = cb::field::Field::define(&kp, &[]).unwrap(); let ff = fx::field::Field::define(&kp, &[]).unwrap(); let fm = ml::field::Field::define(&kp, &[]).unwrap();
    let (m, i) = (fc.apply(Mul, x, y).unwrap(), fc.apply(Inv, x, &[]).unwrap()); assert_eq!(m, kb(&(u[0] * v[0]))); assert_eq!(i, kb(&u[0].inverse().unwrap()));
    macro_rules! chk { ($m:ident, $f:expr) => { assert_eq!(m, $f.apply($m::field::FieldOp::Mul, x, y).unwrap()); assert_eq!(i, $f.apply($m::field::FieldOp::Inv, x, &[]).unwrap()); assert_eq!(fc.dot(&a, &b, nmax, 1).unwrap(), $f.dot(&a, &b, nmax, 1).unwrap()); } } chk!(cb, fb); chk!(fx, ff); chk!(ml, fm);
    arith!("num-bigint 0.4.6 (current)", &fc, x, y, 20000); arith!("crypto-bigint BoxedMontyForm", &fb, x, y, 20000); arith!("crypto-bigint FixedMontyForm<4>", &ff, x, y, 20000); arith!("malachite 0.9.2", &fm, x, y, 20000);
    let lim = |b: &[u8]| b.chunks(8).map(|c| u64::from_le_bytes(c.try_into().unwrap())).collect::<Vec<u64>>();
    unsafe { assert_eq!(b_init(kp.as_ptr()), 0); let (p, q) = (b_load(x.as_ptr(), 1), b_load(y.as_ptr(), 1)); let mut c = [0u8; 32]; b_mul_chain(p, q, 1); b_get(c.as_mut_ptr(), p); assert_eq!(c.to_vec(), m);
        t("mul, arithmetic only: FLINT fmpz_mod", 20, 1000, || b_mul_chain(p, q, 1000)); t("inv, arithmetic only: FLINT fmpz_mod", 20, 100, || b_inv_chain(p, 100));
        let (mut p, q) = (lim(x), lim(y)); m_mul_chain(p.as_mut_ptr(), q.as_ptr(), 1); assert_eq!(p, lim(&m)); t("mul, arithmetic only: FLINT mpn_mod", 20, 1000, || m_mul_chain(p.as_mut_ptr(), q.as_ptr(), 1000)); t("inv, arithmetic only: FLINT mpn_mod", 20, 100, || { m_inv_chain(p.as_mut_ptr(), 100); }); }
    { let (mut p, q) = (u[0], v[0]); t("mul, arithmetic only: ark-ff, compile-time field", 50000, 1, || p *= bb(&q)); t("inv, arithmetic only: ark-ff, compile-time field", 5000, 1, || p = bb(&p).inverse().unwrap()); }
    for n in [128usize, 1024] { let (a, b) = (&a[..32 * n], &b[..32 * n]); let z = 20000 / n + 2;
        macro_rules! d { ($n:expr, $f:expr) => { t(&format!("dot {n}, bytes to bytes: {}", $n), z, 1, || { bb($f.dot(bb(a), b, n, 1).unwrap()); }); } }
        d!("num-bigint 0.4.6 (current)", fc); d!("crypto-bigint BoxedMontyForm", fb); d!("crypto-bigint FixedMontyForm<4>", ff); d!("malachite 0.9.2", fm);
        unsafe { let (p, q) = (lim(a), lim(b)); let mut c = [0u64; 4]; assert_eq!(m_dot(c.as_mut_ptr(), p.as_ptr(), q.as_ptr(), n as i64), 0); assert_eq!(c.to_vec(), lim(&fc.dot(a, b, n, 1).unwrap()));
            t(&format!("dot {n}, limbs to limbs: FLINT mpn_mod"), z * 5, 1, || { m_dot(c.as_mut_ptr(), bb(&p).as_ptr(), q.as_ptr(), n as i64); });
            let (p, q, s) = (b_load(a.as_ptr(), n as i64), b_load(b.as_ptr(), n as i64), b_load(a.as_ptr(), 1)); t(&format!("dot {n}, arithmetic only: FLINT fmpz_mod"), z * 5, 1, || b_dot(s, p, q, n as i64)); }
        t(&format!("dot {n}, arithmetic only: ark-ff sum of products"), z * 5, 1, || { bb(bb(&u[..n]).iter().zip(&v[..n]).map(|(x, y)| *x * y).sum::<K>()); }); }
    macro_rules! c { ($n:expr, $f:expr) => { t(&format!("conversion per element: {}", $n), 20, nmax, || { bb($f.probe_conv(bb(&a), nmax)); }); } } c!("num-bigint 0.4.6 (current)", fc); c!("crypto-bigint BoxedMontyForm", fb); c!("crypto-bigint FixedMontyForm<4>", ff); c!("malachite 0.9.2", fm);
}
