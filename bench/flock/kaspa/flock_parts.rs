//! The parts of Flock's verifier as Kaspa scripts, written with #1195's base opcodes only
//! ("base") and with the vector opcodes ("vector"). Each part runs on values Flock's own
//! verifier read or computed for a real proof (bench/flock writes them to
//! flock-dump-256-slim-x0.txt), must give the same values, and must reject tampered data.
//! GF(2^128) is Flock's field (x^128 = x^7 + x^2 + x + 1); its elements are 16 bytes, bit i
//! the coefficient of x^i, which is both Flock's in-memory layout and the field opcodes'
//! packed encoding for p = 2. GF(2^256) = GF(2^128)[u] / (u^2 + u + x^-1) is written as two
//! GF(2^128) coordinates and multiplied by Karatsuba, as Flock does. Additions are OpXor.
//!
//! Copied into rusty-kaspa's crypto/txscript/tests with bench_common.rs by bench/flock/run.sh:
//!   FLOCK_DUMP=<dump> FLOCK_RESULTS=<out> cargo test --release -p kaspa-txscript --test flock_parts -- --nocapture
#![allow(clippy::arithmetic_side_effects, clippy::needless_range_loop, clippy::type_complexity)]

#[path = "bench_common.rs"]
mod common;

use common::*;
use kaspa_txscript::opcodes::codes::*;
use std::{collections::HashMap, fmt::Write as _};

// ---------------------------------------------------------------- GF(2^128) and GF(2^256) on the host

const XINV: u128 = 0x43 | (1u128 << 127); // x^-1, the constant of u^2 = u + x^-1

fn fmul(a: u128, b: u128) -> u128 {
    let (mut lo, mut hi) = (0u128, 0u128);
    for i in 0..128 {
        if (b >> i) & 1 == 1 {
            lo ^= a << i;
            if i > 0 {
                hi ^= a >> (128 - i);
            }
        }
    }
    let over = (hi >> 127) ^ (hi >> 126) ^ (hi >> 121);
    lo ^ hi ^ (hi << 1) ^ (hi << 2) ^ (hi << 7) ^ over ^ (over << 1) ^ (over << 2) ^ (over << 7)
}
fn finv(a: u128) -> u128 {
    // a^(2^128 - 2)
    let (mut r, mut cur) = (1u128, fmul(a, a));
    for _ in 1..128 {
        r = fmul(r, cur);
        cur = fmul(cur, cur);
    }
    r
}
type F2 = (u128, u128);
fn f2mul(a: F2, b: F2) -> F2 {
    let p0 = fmul(a.0, b.0);
    let p1 = fmul(a.1, b.1);
    let p2 = fmul(a.0 ^ a.1, b.0 ^ b.1);
    (p0 ^ fmul(XINV, p1), p2 ^ p0)
}
fn f2scale(a: F2, b: u128) -> F2 {
    (fmul(a.0, b), fmul(a.1, b))
}
fn f2add(a: F2, b: F2) -> F2 {
    (a.0 ^ b.0, a.1 ^ b.1)
}
fn eq_table<T: Copy>(point: &[T], one: T, mul: impl Fn(T, T) -> T, add1: impl Fn(T) -> T) -> Vec<T> {
    // table[i] = prod_j (bit j of i ? p_j : 1 + p_j), as Flock's eq_table (LowToHigh)
    (0..1usize << point.len())
        .map(|i| point.iter().enumerate().fold(one, |acc, (j, &p)| mul(acc, if (i >> j) & 1 == 1 { p } else { add1(p) })))
        .collect()
}

fn b16(x: u128) -> Vec<u8> {
    x.to_le_bytes().to_vec()
}
fn b32(x: F2) -> Vec<u8> {
    [b16(x.0), b16(x.1)].concat()
}
fn f128s(b: &[u8]) -> Vec<u128> {
    b.chunks(16).map(|c| u128::from_le_bytes(c.try_into().unwrap())).collect()
}
fn u64s(b: &[u8]) -> Vec<u64> {
    b.chunks(8).map(|c| u64::from_le_bytes(c.try_into().unwrap())).collect()
}

const P2: [u8; 1] = [2];
fn levels128() -> Vec<u8> {
    [&[128u8, 0x87][..], &[0u8; 15]].concat()
}
fn levels256() -> Vec<u8> {
    [levels128(), vec![2], b16(XINV), b16(1)].concat()
}

// ---------------------------------------------------------------- script helpers

fn xor(sb: &mut Sb) {
    let w = sb.w();
    sb.op(OpXor, 2, Some(w));
}
fn mul(sb: &mut Sb) {
    sb.f(OpFieldMul);
}
/// The two GF(2^128) coordinates of the GF(2^256) element in slot `n`.
fn halves(sb: &mut Sb, n: &str) -> (String, String) {
    sb.pick(n);
    sb.substr(0, 16);
    let a0 = sb.named("lo");
    sb.pick(n);
    sb.substr(16, 32);
    let a1 = sb.named("hi");
    (a0, a1)
}
/// GF(2^256) product of slots `a` and `b` with OpFieldMul: Karatsuba, 4 products.
fn mul256_base(sb: &mut Sb, a: &str, b: &str) {
    let (a0, a1) = halves(sb, a);
    let (b0, b1) = halves(sb, b);
    sb.pick(&a0);
    sb.pick(&b0);
    mul(sb);
    let p0 = sb.named("p0");
    sb.pick(&a1);
    sb.pick(&b1);
    mul(sb);
    sb.data(&b16(XINV));
    mul(sb);
    sb.pick(&p0);
    xor(sb); // c0 = p0 + x^-1 p1
    sb.take(&a0);
    sb.take(&a1);
    xor(sb);
    sb.take(&b0);
    sb.take(&b1);
    xor(sb);
    mul(sb); // p2
    sb.take(&p0);
    xor(sb); // c1 = p2 + p0
    sb.cat();
}
/// GF(2^256) square of slot `a` with OpFieldMul: (r0 + r1 u)^2 = r0^2 + x^-1 r1^2 + r1^2 u, 3 products.
fn square256_base(sb: &mut Sb, a: &str) {
    let (a0, a1) = halves(sb, a);
    sb.take(&a1);
    sb.op(OpDup, 0, Some(16));
    mul(sb);
    let s1 = sb.named("s1");
    sb.take(&a0);
    sb.op(OpDup, 0, Some(16));
    mul(sb);
    sb.pick(&s1);
    sb.data(&b16(XINV));
    mul(sb);
    xor(sb);
    sb.take(&s1);
    sb.cat();
}

// ---------------------------------------------------------------- the parts

/// Sumcheck round over GF(2^128) (merged dense sumcheck; zerocheck, lincheck, Frobenius
/// assist rounds have the same shape): G(X) = g0 + (g1 + g0 + ginf) X + ginf X^2 with
/// g0 = claim + g1, evaluated at r and compared with the next claim.
fn round128(v: &[u128], vector: bool) -> (Vec<u8>, Vec<u8>) {
    let mut sb = Sb::new(&P2, &levels128());
    for (x, n) in v[..4].iter().zip(["claim", "g1", "ginf", "r"]) {
        sb.read(&b16(*x));
        sb.name(n);
    }
    sb.pick("claim");
    sb.pick("g1");
    xor(&mut sb);
    sb.name("g0");
    sb.pick("g1");
    sb.pick("g0");
    xor(&mut sb);
    sb.pick("ginf");
    xor(&mut sb);
    sb.name("c1");
    if vector {
        sb.pick("r");
        sb.pick("r");
        sb.dot(1, 1);
        sb.name("rr");
        sb.pick("c1");
        sb.pick("ginf");
        sb.cat();
        sb.pick("r");
        sb.pick("rr");
        sb.cat();
        sb.dot(2, 1);
    } else {
        sb.pick("r");
        sb.pick("r");
        mul(&mut sb);
        sb.name("rr");
        sb.pick("c1");
        sb.pick("r");
        mul(&mut sb);
        sb.pick("ginf");
        sb.pick("rr");
        mul(&mut sb);
        xor(&mut sb);
    }
    sb.pick("g0");
    xor(&mut sb);
    sb.read(&b16(v[4]));
    sb.eqv();
    sb.finish()
}

/// Sumcheck round over GF(2^256) (Ligerito's quadratic rounds): c + r b + r^2 a.
/// Vector form: the two products summed by Karatsuba as three OpFieldDot of length 2, the
/// squares of r's coordinates as one element-wise OpFieldBitProduct.
fn round256(v: &[F2], vector: bool) -> (Vec<u8>, Vec<u8>) {
    let mut sb = Sb::new(&P2, &levels128());
    for (x, n) in v[..4].iter().zip(["c", "b", "a", "r"]) {
        sb.read(&b32(*x));
        sb.name(n);
    }
    if vector {
        let (r0, r1) = halves(&mut sb, "r");
        // [r0^2, r1^2] in one element-wise product
        sb.pick(&r0);
        sb.pick(&r1);
        sb.cat();
        sb.op(OpDup, 0, Some(32));
        sb.bitprod(|s| s.num(1), 0, 1, 2);
        sb.name("sq");
        sb.pick("sq");
        sb.substr(16, 32);
        sb.name("s1");
        sb.take("sq");
        sb.substr(0, 16);
        sb.pick("s1");
        sb.data(&b16(XINV));
        sb.dot(1, 1);
        xor(&mut sb);
        sb.name("rr0");
        // x = [r, rr], y = [b, a]; X0 = [r0, rr0], X1 = [r1, s1]
        sb.pick(&r0);
        sb.pick("rr0");
        sb.cat();
        sb.name("X0");
        sb.pick(&r1);
        sb.pick("s1");
        sb.cat();
        sb.name("X1");
        let (b0, b1) = halves(&mut sb, "b");
        let (a0, a1) = halves(&mut sb, "a");
        sb.take(&b0);
        sb.take(&a0);
        sb.cat();
        sb.name("Y0");
        sb.take(&b1);
        sb.take(&a1);
        sb.cat();
        sb.name("Y1");
        sb.pick("X0");
        sb.pick("Y0");
        sb.dot(2, 1);
        sb.name("P0");
        sb.pick("X1");
        sb.pick("Y1");
        sb.dot(2, 1);
        sb.data(&b16(XINV));
        sb.dot(1, 1);
        sb.pick("P0");
        xor(&mut sb);
        sb.name("C0");
        sb.take("X0");
        sb.take("X1");
        xor(&mut sb);
        sb.take("Y0");
        sb.take("Y1");
        xor(&mut sb);
        sb.dot(2, 1);
        sb.take("P0");
        xor(&mut sb);
        sb.take("C0");
        sb.swap_top();
        sb.cat();
    } else {
        square256_base(&mut sb, "r");
        sb.name("rr");
        mul256_base(&mut sb, "r", "b");
        sb.name("rb");
        mul256_base(&mut sb, "rr", "a");
        sb.take("rb");
        xor(&mut sb);
    }
    sb.pick("c");
    xor(&mut sb);
    sb.read(&b32(v[4]));
    sb.eqv();
    sb.finish()
}

/// Ligerito's queried-row combination (induce_enforced_sum) for `rows.len()` queries: each
/// opened row (GF(2^128) words, one per lane) against the lanes' eq weights (GF(2^256)),
/// then the queries batched by their eq weights in alpha (GF(2^128)).
fn rowcomb(rows: &[Vec<u128>], lane_w: &[F2], row_w: &[u128], expect: F2, vector: bool) -> (Vec<u8>, Vec<u8>) {
    let n = rows[0].len();
    let q = rows.len();
    let mut sb = Sb::new(&P2, &levels256());
    let rb: Vec<u8> = rows.iter().flatten().flat_map(|x| b16(*x)).collect();
    let wb: Vec<u8> = lane_w[..n].iter().flat_map(|x| b32(*x)).collect();
    let qb: Vec<u8> = row_w.iter().flat_map(|x| b16(*x)).collect();
    if vector {
        sb.read(&rb);
        sb.read(&wb);
        sb.dot(n, q); // q sums in GF(2^256)
        sb.read(&qb);
        sb.dot(q, 1);
    } else {
        sb.read(&wb);
        sb.name("W");
        sb.read(&rb);
        sb.name("R");
        sb.read(&qb);
        sb.name("Q");
        for i in 0..q {
            // x * (w0 + w1 u) = x w0 + x w1 u, accumulated per coordinate
            for j in 0..n {
                for (h, acc) in ["acc0", "acc1"].into_iter().enumerate() {
                    sb.pick("R");
                    sb.substr(16 * (i * n + j), 16 * (i * n + j + 1));
                    sb.pick("W");
                    sb.substr(32 * j + 16 * h, 32 * j + 16 * h + 16);
                    mul(&mut sb);
                    if j > 0 {
                        sb.take(acc);
                        xor(&mut sb);
                    }
                    sb.name(acc);
                }
            }
            for acc in ["acc0", "acc1"] {
                sb.take(acc);
                sb.pick("Q");
                sb.substr(16 * i, 16 * (i + 1));
                mul(&mut sb);
                sb.name(acc);
            }
            sb.take("acc0");
            sb.take("acc1");
            sb.cat();
            if i > 0 {
                sb.take("total");
                xor(&mut sb);
            }
            sb.name("total");
        }
        sb.take("total");
    }
    sb.read(&b32(expect));
    sb.eqv();
    sb.finish()
}

/// One eq weight at a query's index: prod_j (bit j ? alpha_j : 1 + alpha_j). The index is
/// fixed when the script is built, so the base form picks the factors without branching.
fn eq_at(alpha: &[u128], i: usize, expect: u128, vector: bool) -> (Vec<u8>, Vec<u8>) {
    let n = alpha.len();
    let mut sb = Sb::new(&P2, &levels128());
    let ab: Vec<u8> = alpha.iter().flat_map(|x| b16(*x)).collect();
    if vector {
        // the factors: alpha_j, plus one where bit j of i is 0 (one OpXor with a fixed mask),
        // multiplied by one OpFieldBitProduct (the first factor as its start value)
        sb.read(&ab);
        sb.data(&(0..n).flat_map(|j| b16(((i >> j) & 1 == 0) as u128)).collect::<Vec<u8>>());
        xor(&mut sb);
        sb.name("F");
        sb.pick("F");
        sb.substr(0, 16);
        sb.take("F");
        sb.substr(16, 16 * n);
        sb.bitprod(|s| s.num((1 << (n - 1)) - 1), 0, n - 1, 1);
    } else {
        sb.read(&ab);
        sb.name("A");
        for j in 0..n {
            sb.pick("A");
            sb.substr(16 * j, 16 * (j + 1));
            if (i >> j) & 1 == 0 {
                sb.data(&b16(1));
                xor(&mut sb);
            }
            if j > 0 {
                mul(&mut sb);
            }
        }
    }
    sb.read(&b16(expect));
    sb.eqv();
    sb.finish()
}

/// Inverses of challenge-dependent values. Base: each inverse a witness, checked with one
/// OpFieldMul (or #1195's OpFieldInv); vector: OpFieldBatchInv with one witness, the inverse
/// of the product.
fn inverses(vals: &[u128], mode: u8) -> (Vec<u8>, Vec<u8>) {
    let mut sb = Sb::new(&P2, &levels128());
    let invs: Vec<u128> = vals.iter().map(|v| finv(*v)).collect();
    match mode {
        0 => {
            for (v, w) in vals.iter().zip(&invs) {
                sb.read(&b16(*v));
                sb.read(&b16(*w));
                mul(&mut sb);
                sb.data(&b16(1));
                sb.eqv();
            }
        }
        1 => {
            for (v, w) in vals.iter().zip(&invs) {
                sb.read(&b16(*v));
                sb.op(OpFieldInv, 1, Some(16));
                sb.read(&b16(*w));
                sb.eqv();
            }
        }
        _ => {
            let prod = vals.iter().fold(1u128, |a, v| fmul(a, *v));
            sb.read(&vals.iter().flat_map(|v| b16(*v)).collect::<Vec<u8>>());
            sb.read(&b16(finv(prod)));
            sb.num(vals.len() as i64);
            sb.op(OpFieldBatchInv, 3, Some(16 * vals.len()));
            sb.read(&invs.iter().flat_map(|v| b16(*v)).collect::<Vec<u8>>());
            sb.eqv();
        }
    }
    sb.finish()
}

/// Capped SHA-256 Merkle openings of queried rows (leaf = SHA-256 of the row's bytes, node =
/// SHA-256 of left || right, paths end at the cap). mode 0: OpSHA256 and OpCat with the order
/// picked by the index bits (OpIf); 1: #1195's OpHashChain; 2: OpMerkleMultiVerify.
fn merkle(cap: &[u8], path_len: usize, opens: &[(u64, Vec<u8>, Vec<u8>)], mode: u8) -> (Vec<u8>, Vec<u8>) {
    let mut sb = Sb::new(&P2, &levels128());
    sb.read(cap);
    sb.name("cap");
    for (q, row, path) in opens {
        sb.read(&scriptnum(*q as i64));
        let qn = sb.named("q");
        // the cap node: cap[q >> path_len]
        sb.pick("cap");
        sb.pick(&qn);
        sb.num(1 << path_len);
        sb.op(OpDiv, 2, Some(0));
        sb.num(32);
        sb.op(OpMul, 2, Some(0));
        sb.op(OpDup, 0, Some(0));
        sb.num(32);
        sb.op(OpAdd, 2, Some(0));
        sb.op(OpSubstr, 3, Some(32));
        let root = sb.named("root");
        match mode {
            0 => {
                sb.read(path);
                sb.name("path");
                sb.read(row);
                sb.op(OpSHA256, 1, Some(32));
                for k in 0..path_len {
                    sb.pick("path");
                    sb.substr(32 * k, 32 * (k + 1));
                    sb.bit(&qn, k as u32);
                    sb.op(OpIf, 1, None);
                    sb.s.push(OpSwap);
                    sb.s.push(OpEndIf);
                    sb.cat();
                    sb.op(OpSHA256, 1, Some(32));
                }
                sb.drop("path");
                sb.take(&root);
                sb.eqv();
            }
            1 => {
                sb.data(&[]);
                sb.read(row);
                sb.op(OpSHA256, 1, Some(32));
                sb.read(path);
                sb.pick(&qn);
                sb.num(path_len as i64);
                sb.num(3);
                sb.op(OpHashChain, 6, Some(32));
                sb.take(&root);
                sb.eqv();
            }
            _ => {
                sb.read(row);
                sb.pick(&qn);
                sb.num(1 << path_len);
                sb.op(OpMod, 2, Some(0));
                sb.num(4);
                sb.op(OpNum2Bin, 2, Some(4));
                sb.read(path);
                sb.take(&root);
                sb.num(path_len as i64);
                sb.num(0);
                sb.num(0);
                sb.num(3);
                sb.op(OpMerkleMultiVerify, 8, None);
            }
        }
        sb.drop(&qn);
    }
    sb.finish()
}

/// A transcript squeeze of Flock's SHA-256 discipline: block t = SHA-256(absorbed || t as u64 LE).
fn squeeze(prefix: &[u8], out: &[u8]) -> (Vec<u8>, Vec<u8>) {
    let mut sb = Sb::new(&P2, &levels128());
    sb.read(prefix);
    sb.name("prefix");
    let blocks = out.len().div_ceil(32);
    for t in 0..blocks {
        sb.pick("prefix");
        sb.data(&(t as u64).to_le_bytes());
        sb.cat();
        sb.op(OpSHA256, 1, Some(32));
        if t > 0 {
            sb.cat();
        }
    }
    sb.substr(0, out.len());
    sb.read(out);
    sb.eqv();
    sb.finish()
}

// ---------------------------------------------------------------- driver

fn load() -> HashMap<String, Vec<u8>> {
    let path = std::env::var("FLOCK_DUMP").expect("FLOCK_DUMP");
    std::fs::read_to_string(path)
        .unwrap()
        .lines()
        .map(|l| {
            let (n, h) = l.split_once('\t').unwrap();
            (n.to_string(), (0..h.len()).step_by(2).map(|i| u8::from_str_radix(&h[i..i + 2], 16).unwrap()).collect())
        })
        .collect()
}

fn tampers(pay: &[u8]) -> Vec<usize> {
    vec![0, pay.len() / 3, pay.len() / 2, pay.len() - 1]
}

#[test]
fn flock_parts() {
    let d = load();
    let mut out = String::new();
    let line = |out: &mut String, label: &str, per: &str, b: Meas, v: Meas| {
        let _ = writeln!(
            out,
            "{label:44} {per:>14}  base {:>12} units ({:>7} B script)  vector {:>12} units ({:>6} B script)  saved {:>5.1}%",
            b.units,
            b.script,
            v.units,
            v.script,
            100.0 * (1.0 - v.units as f64 / b.units as f64)
        );
    };
    let _ = writeln!(out, "Flock verifier parts as Kaspa scripts (units; compute mass = units / 100; block 500,000 compute)");

    // Sumcheck round, GF(2^128)
    let v = f128s(&d["merged sumcheck round: claim g1 ginf r out"]);
    let g0 = v[0] ^ v[1];
    let r = v[3];
    assert_eq!(g0 ^ fmul(v[1] ^ g0 ^ v[2], r) ^ fmul(v[2], fmul(r, r)), v[4], "host round matches Flock");
    let run2 = |f: &dyn Fn(bool) -> (Vec<u8>, Vec<u8>), label: &str| {
        let (s, p) = f(false);
        let b = accept_reject(label, &s, &p, &tampers(&p));
        let (s, p) = f(true);
        let v = accept_reject(label, &s, &p, &tampers(&p));
        (b, v)
    };
    let (b, vv) = run2(&|x| round128(&v, x), "round128");
    line(&mut out, "sumcheck round, GF(2^128)", "per round", b, vv);

    // Sumcheck round, GF(2^256)
    let w = f128s(&d["F256 sumcheck round: c b a r out"]);
    let w2: Vec<F2> = w.chunks(2).map(|c| (c[0], c[1])).collect();
    let (c, bb, a, r2) = (w2[0], w2[1], w2[2], w2[3]);
    assert_eq!(f2add(f2add(c, f2mul(r2, bb)), f2mul(f2mul(r2, r2), a)), w2[4], "host F256 round matches Flock");
    let (b, vv) = run2(&|x| round256(&w2, x), "round256");
    line(&mut out, "sumcheck round, GF(2^256)", "per round", b, vv);

    // Ligerito L0 row combination
    let width = u64s(&d["L0 row width"])[0] as usize;
    let rows: Vec<Vec<u128>> = f128s(&d["L0 opened rows"]).chunks(width).map(|c| c.to_vec()).collect();
    let lane_ch: Vec<F2> = f128s(&d["L0 lane challenges (F256)"]).chunks(2).map(|c| (c[0], c[1])).collect();
    let alpha = f128s(&d["L0 alpha"]);
    let es = f128s(&d["L0 enforced sum (F256)"]);
    let lane_w = eq_table(&lane_ch, (1u128, 0u128), f2mul, |p| (p.0 ^ 1, p.1));
    let row_w = eq_table(&alpha, 1u128, fmul, |p| p ^ 1);
    let sum_of = |rs: &[Vec<u128>], ws: &[u128]| {
        rs.iter().zip(ws).fold((0u128, 0u128), |acc, (row, &rw)| {
            let s = row.iter().zip(&lane_w).fold((0, 0), |s, (&x, &lw)| f2add(s, f2scale(lw, x)));
            f2add(acc, f2scale(s, rw))
        })
    };
    assert_eq!(sum_of(&rows, &row_w), (es[0], es[1]), "host row combination matches Flock");
    let q2 = 2;
    let exp = sum_of(&rows[..q2], &row_w[..q2]);
    let (b, vv) = run2(&|x| rowcomb(&rows[..q2], &lane_w, &row_w[..q2], exp, x), "rowcomb");
    line(&mut out, &format!("L0 row combination, {q2} queries x {width} lanes"), "per query", per(b, q2), per(vv, q2));

    // eq weight at a query index
    let i = 5usize;
    let (b, vv) = run2(&|x| eq_at(&alpha, i, row_w[i], x), "eq_at");
    line(&mut out, &format!("eq weight at an index ({} factors)", alpha.len()), "per weight", b, vv);

    // inverses
    let inv_in = f128s(&d["inversion inputs"]);
    let vals: Vec<u128> = inv_in[4..12].to_vec();
    let (s, p) = inverses(&vals, 0);
    let wit = accept_reject("inv witness", &s, &p, &tampers(&p));
    let (s, p) = inverses(&vals, 2);
    let bat = accept_reject("inv batch", &s, &p, &tampers(&p));
    let (s, p) = inverses(&vals[..1], 1);
    let nat = accept_reject("inv native", &s, &p, &tampers(&p));
    line(&mut out, "inverse, witness + OpFieldMul vs BatchInv (8)", "per inverse", per(wit, 8), per(bat, 8));
    line(&mut out, "inverse, #1195 OpFieldInv vs BatchInv (8)", "per inverse", nat, per(bat, 8));

    // Merkle openings at L0
    let cap = d["L0 cap hashes"].clone();
    let block_len = u64s(&d["L0 block_len"])[0] as usize;
    let path_len = block_len.trailing_zeros() as usize - (cap.len() / 32).trailing_zeros() as usize;
    let qs = u64s(&d["L0 queries"]);
    let paths = &d["L0 paths"];
    let rowb = &d["L0 opened rows"];
    let k = 4;
    let opens: Vec<(u64, Vec<u8>, Vec<u8>)> = (0..k)
        .map(|i| (qs[i], rowb[i * width * 16..(i + 1) * width * 16].to_vec(), paths[i * path_len * 32..(i + 1) * path_len * 32].to_vec()))
        .collect();
    let mk = |mode| {
        let (s, p) = merkle(&cap, path_len, &opens, mode);
        let t = vec![cap.len() + 5, p.len() / 2, p.len() - 3];
        accept_reject("merkle", &s, &p, &t)
    };
    let (m0, m1, m2) = (mk(0), mk(1), mk(2));
    line(&mut out, &format!("Merkle opening, OpSHA256/OpCat vs MultiVerify ({k})"), "per opening", per(m0, k), per(m2, k));
    line(&mut out, &format!("Merkle opening, OpHashChain vs MultiVerify ({k})"), "per opening", per(m1, k), per(m2, k));

    // transcript squeezes
    for (label, pre, o) in [("squeeze 3", "squeeze 3 prefix", "squeeze 3 output"), ("largest squeeze", "largest squeeze prefix", "largest squeeze output")] {
        let (s, p) = squeeze(&d[pre], &d[o]);
        let m = accept_reject(label, &s, &p, &tampers(&p));
        let _ = writeln!(
            out,
            "transcript {label}: {} bytes absorbed, {} bytes out: {} units, {} B script",
            d[pre].len(),
            d[o].len(),
            m.units,
            m.script
        );
    }

    // OpFieldReduce and OpFieldFold on GF(2^128)
    let mut sb = Sb::new(&P2, &levels128());
    sb.data(&[7u8; 16]);
    sb.num(1);
    sb.op(OpFieldReduce, 2, Some(16));
    let (s, p) = sb.finish();
    let e = run(&s, &p).expect_err("OpFieldReduce rejects a binary field");
    let _ = writeln!(out, "OpFieldReduce on GF(2^128): {e}");
    let fold = |e0: u128, o0: u128| {
        let mut sb = Sb::new(&P2, &levels128());
        sb.data(&[b16(e0), b16(o0)].concat());
        sb.data(&b16(r));
        sb.data(&b16(v[1]));
        sb.data(&b16(e0));
        sb.num(0);
        sb.op(OpFieldFold, 5, Some(16));
        sb.data(&b16(fmul(e0 ^ o0, 1 ^ fmul(v[1], r))));
        sb.eqv();
        let (s, p) = sb.finish();
        run(&s, &p).is_ok()
    };
    let _ = writeln!(
        out,
        "OpFieldFold over GF(2^128) gives (e + o)(1 + alpha t), symmetric in e and o: {} (Ligerito needs e + r (e + o))",
        fold(v[0], v[2]) && fold(v[2], v[0])
    );

    print!("{out}");
    if let Ok(p) = std::env::var("FLOCK_RESULTS") {
        std::fs::write(p, &out).unwrap();
    }
}

fn per(m: Meas, k: usize) -> Meas {
    Meas { units: m.units / k as u64, compute: m.compute / k as u64, transient: m.transient / k as u64, script: m.script / k, payload: m.payload / k }
}
