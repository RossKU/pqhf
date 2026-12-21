//! The dominant parts of SP1's compressed-proof verifier (Hypercube: jagged PCS over stacked
//! Basefold, KoalaBear, Poseidon2 width 16) as Kaspa scripts, written with #1195's base
//! opcodes only ("base") and with OpFieldDot, OpGather and OpFieldBitProduct ("vector").
//! Each part runs on values SP1's own verifier read or computed for a real compressed proof
//! (bench/sp1 writes them to sp1_dump.json), must give the same values, and must reject
//! tampered data.
//!
//! The field-parts benchmark's version of bench/sp1/kaspa/sp1_parts.rs: the same parts, and
//! `sp1_field_without` at the end, on the bench_common.rs of this directory (with the
//! base-opcode forms of the three).
//!
//! Copied into rusty-kaspa's crypto/txscript/tests with bench_common.rs by bench/sp1/field/run.sh:
//!   SP1_DUMP=<sp1_dump.json> cargo test --release -p kaspa-txscript --test sp1_parts -- --nocapture sp1_field_without
#![allow(clippy::arithmetic_side_effects, clippy::needless_range_loop, clippy::too_many_arguments, clippy::type_complexity)]

#[path = "bench_common.rs"]
mod common;

use common::*;
use kaspa_txscript::opcodes::codes::*;
use serde_json::Value;

const P: u64 = 2130706433; // KoalaBear, 2^31 - 2^24 + 1
const W: u64 = 3; // x^4 = 3
const WIDTH: usize = 16;
const RATE: usize = 8;
const HALF_FULL: usize = 4;
const PARTIAL: usize = 20;

// ---------------------------------------------------------------- KoalaBear and its degree-4 extension

fn add(a: u64, b: u64) -> u64 {
    (a + b) % P
}
fn sub(a: u64, b: u64) -> u64 {
    (a + P - b) % P
}
fn mul(a: u64, b: u64) -> u64 {
    a * b % P
}
fn pw(mut a: u64, mut e: u64) -> u64 {
    let mut r = 1;
    while e > 0 {
        if e & 1 == 1 {
            r = mul(r, a);
        }
        a = mul(a, a);
        e >>= 1;
    }
    r
}
fn inv(a: u64) -> u64 {
    pw(a, P - 2)
}

type E = [u64; 4];
const E1: E = [1, 0, 0, 0];
const E0: E = [0, 0, 0, 0];

fn eadd(a: E, b: E) -> E {
    std::array::from_fn(|i| add(a[i], b[i]))
}
fn esub(a: E, b: E) -> E {
    std::array::from_fn(|i| sub(a[i], b[i]))
}
fn emul(a: E, b: E) -> E {
    let mut r = [0u64; 7];
    for i in 0..4 {
        for j in 0..4 {
            r[i + j] = add(r[i + j], mul(a[i], b[j]));
        }
    }
    std::array::from_fn(|i| if i < 3 { add(r[i], mul(W, r[i + 4])) } else { r[3] })
}
fn escale(a: E, b: u64) -> E {
    a.map(|x| mul(x, b))
}
fn eb(x: u64) -> E {
    [x, 0, 0, 0]
}

/// How the extension is given to OpFieldDefine.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Mode {
    /// KoalaBear alone (Poseidon2 works in the base field).
    Base,
    /// SP1's own form: one level of degree 4, x^4 = 3 (generic path).
    Deg4,
    /// The same field as a 2x2 tower (u^2 = 3, v^2 = u; coordinates [a0, a2, a1, a3]),
    /// which takes the 31-bit fast path.
    Tower,
}

fn e4(x: u64) -> [u8; 4] {
    (x as u32).to_le_bytes()
}
fn enc(v: &[u64]) -> Vec<u8> {
    v.iter().flat_map(|x| e4(*x)).collect()
}
fn levels(mode: Mode) -> Vec<u8> {
    match mode {
        Mode::Base => vec![],
        Mode::Deg4 => [&[4u8][..], &enc(&[W, 0, 0, 0])].concat(),
        Mode::Tower => [&[2u8][..], &enc(&[W, 0]), &[2], &enc(&[0, 1, 0, 0])].concat(),
    }
}
fn sb(mode: Mode) -> Sb {
    Sb::new(&e4(P), &levels(mode))
}
fn ee(mode: Mode, x: E) -> Vec<u8> {
    let order = if mode == Mode::Tower { [0, 2, 1, 3] } else { [0, 1, 2, 3] };
    order.iter().flat_map(|i| e4(x[*i])).collect()
}
fn ev(mode: Mode, xs: &[E]) -> Vec<u8> {
    xs.iter().flat_map(|x| ee(mode, *x)).collect()
}
fn bv(xs: &[u64]) -> Vec<u8> {
    enc(xs)
}

// ---------------------------------------------------------------- the dump

fn nums(s: &str) -> Vec<u64> {
    let mut out = vec![];
    let mut cur: Option<u64> = None;
    for c in s.chars() {
        match c.to_digit(10) {
            Some(d) => cur = Some(cur.unwrap_or(0) * 10 + d as u64),
            None => {
                if let Some(v) = cur.take() {
                    out.push(v);
                }
            }
        }
    }
    out.extend(cur);
    out
}
fn exts(s: &str) -> Vec<E> {
    // "BinomialExtensionField { value: [a, b, c, d] }" items
    s.split("value: [").skip(1).map(|t| nums(&t[..t.find(']').unwrap()]).try_into().unwrap()).collect()
}
fn mat(v: &Value) -> Vec<Vec<u64>> {
    v.as_array().unwrap().iter().map(|r| r.as_array().unwrap().iter().map(|x| x.as_u64().unwrap()).collect()).collect()
}
fn vecu(v: &Value) -> Vec<u64> {
    v.as_array().unwrap().iter().map(|x| x.as_u64().unwrap()).collect()
}

struct Dump {
    j: Value,
}

impl Dump {
    fn load() -> Self {
        let path = std::env::var("SP1_DUMP").expect("set SP1_DUMP to bench/sp1/results/sp1_dump.json");
        Self { j: serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap() }
    }
    fn stash(&self, name: &str) -> Vec<(String, String)> {
        self.j["stash"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|s| s["name"] == name)
            .map(|s| (s["phase"].as_str().unwrap().to_string(), s["value"].as_str().unwrap().to_string()))
            .collect()
    }
}

struct Opening {
    index: u64,
    root: Vec<u64>,
    leaf: Vec<u64>,
    path: Vec<Vec<u64>>,
}

fn openings(d: &Dump, phase: &str) -> Vec<Opening> {
    d.stash("merkle opening")
        .into_iter()
        .filter(|(p, _)| p == phase)
        .map(|(_, v)| {
            let after = |k: &str| &v[v.find(k).unwrap() + k.len()..];
            let index = nums(after("index="))[0];
            let root = nums(&after("root=")[..after("root=").find(']').unwrap()]);
            let leaf = nums(&after("leaf=")[..after("leaf=").find(']').unwrap()]);
            let path_s = after("path=");
            let path: Vec<Vec<u64>> = path_s[1..].split('[').skip(1).map(|t| nums(&t[..t.find(']').unwrap()])).collect();
            Opening { index, root, leaf, path }
        })
        .collect()
}

// ---------------------------------------------------------------- Poseidon2 (KoalaBear, width 16, x^3)

struct P2 {
    mext: Vec<Vec<u64>>,
    mint: Vec<Vec<u64>>,
    rc_begin: Vec<Vec<u64>>,
    rc_end: Vec<Vec<u64>>,
    rc_partial: Vec<u64>,
}

impl P2 {
    fn load(d: &Dump) -> Self {
        Self {
            mext: mat(&d.j["mext"]),
            mint: mat(&d.j["mint"]),
            rc_begin: mat(&d.j["rc_begin"]),
            rc_end: mat(&d.j["rc_end"]),
            rc_partial: vecu(&d.j["rc_partial"]),
        }
    }
    fn apply(m: &[Vec<u64>], s: &[u64]) -> Vec<u64> {
        m.iter().map(|r| r.iter().zip(s).fold(0, |a, (x, y)| add(a, mul(*x, *y)))).collect()
    }
    fn native(&self, s: &[u64]) -> Vec<u64> {
        let cube = |x: u64| mul(mul(x, x), x);
        let mut c = Self::apply(&self.mext, s);
        for r in 0..HALF_FULL {
            c = (0..WIDTH).map(|i| cube(add(c[i], self.rc_begin[r][i]))).collect();
            c = Self::apply(&self.mext, &c);
        }
        for r in 0..PARTIAL {
            c[0] = cube(add(c[0], self.rc_partial[r]));
            c = Self::apply(&self.mint, &c);
        }
        for r in 0..HALF_FULL {
            c = (0..WIDTH).map(|i| cube(add(c[i], self.rc_end[r][i]))).collect();
            c = Self::apply(&self.mext, &c);
        }
        c
    }
    /// M_int = c J + diag(D): (c, D).
    fn mint_parts(&self) -> (u64, Vec<u64>) {
        let c = self.mint[0][1];
        assert!((0..WIDTH).all(|i| (0..WIDTH).all(|j| i == j || self.mint[i][j] == c)), "M_int = c J + D");
        (c, (0..WIDTH).map(|i| sub(self.mint[i][i], c)).collect())
    }
}

/// The vector form's constants: [M_ext | rc] for the full rounds, the partial rounds
/// linearised (c_j = rows[j] . [S0, 1, s_0 .. s_(j-1)]), and the state after them plus the
/// first final round's constants.
struct P2Consts {
    aug: Vec<(String, Vec<u8>)>,
    rows: Vec<Vec<u64>>,
    last: Vec<Vec<u64>>,
}

fn p2_consts(p: &P2) -> P2Consts {
    let aug_of = |rc: Option<&Vec<u64>>| -> Vec<u8> {
        let mut out = vec![];
        for i in 0..WIDTH {
            out.extend(bv(&p.mext[i]));
            out.extend(e4(rc.map_or(0, |r| r[i])));
        }
        out
    };
    let mut aug = vec![];
    for r in 0..HALF_FULL {
        aug.push((format!("MB{r}"), aug_of(Some(&p.rc_begin[r]))));
    }
    aug.push(("MZ".to_string(), aug_of(None)));
    for r in 1..HALF_FULL {
        aug.push((format!("ME{r}"), aug_of(Some(&p.rc_end[r]))));
    }
    let w = WIDTH + 1 + PARTIAL;
    let unit = |k: usize| (0..w).map(|t| if t == k { 1 } else { 0 }).collect::<Vec<u64>>();
    let mut l: Vec<Vec<u64>> = (0..WIDTH).map(unit).collect();
    let mut rows = vec![];
    for j in 0..PARTIAL {
        let mut row = l[0].clone();
        row[WIDTH] = add(row[WIDTH], p.rc_partial[j]);
        rows.push(row[..WIDTH + 1 + j].to_vec());
        l[0] = unit(WIDTH + 1 + j);
        l = (0..WIDTH).map(|i| (0..w).map(|k| (0..WIDTH).fold(0, |a, t| add(a, mul(p.mint[i][t], l[t][k])))).collect()).collect();
    }
    for i in 0..WIDTH {
        l[i][WIDTH] = add(l[i][WIDTH], p.rc_end[0][i]);
    }
    P2Consts { aug, rows, last: l }
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum P2Form {
    Base,
    Vector,
    NoDot,
    NoBitProduct,
}

impl P2Form {
    fn vector(self) -> bool {
        matches!(self, P2Form::Vector | P2Form::NoBitProduct)
    }
}

/// Splits the item on top (k elements of 4 bytes) into k named slots.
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

/// x^3 for each of the 16 elements of the vector on top.
fn sbox_vec(sb: &mut Sb, form: P2Form) {
    if form == P2Form::NoBitProduct {
        let x = split(sb, WIDTH);
        for (i, n) in x.iter().enumerate() {
            sb.pick(n);
            sb.op(OpDup, 0, Some(4));
            sb.op(OpDup, 0, Some(4));
            sb.f(OpFieldMul);
            sb.f(OpFieldMul);
            if i > 0 {
                sb.cat();
            }
        }
        let v = sb.named("s3");
        for n in &x {
            sb.drop(n);
        }
        sb.take(&v);
    } else {
        sb.op(OpDup, 0, Some(64));
        sb.op(OpDup, 0, Some(64));
        sb.bitprod(|sb| sb.num(1), 0, 1, WIDTH); // x, x^2
        sb.bitprod(|sb| sb.num(1), 0, 1, WIDTH); // x^3
    }
}

/// One permutation of the state on top (64 bytes), vector form.
fn p2_vector(sb: &mut Sb, form: P2Form) {
    fn affine(sb: &mut Sb, m: &str) {
        let s = sb.named("S");
        sb.pick(m);
        sb.take(&s);
        sb.data(&e4(1));
        sb.cat();
        sb.dot(WIDTH + 1, WIDTH);
    }
    affine(sb, "MB0");
    for r in 1..HALF_FULL {
        sbox_vec(sb, form);
        affine(sb, &format!("MB{r}"));
    }
    sbox_vec(sb, form);
    affine(sb, "MZ");
    sb.data(&e4(1));
    sb.cat();
    let v = sb.named("v");
    for j in 0..PARTIAL {
        sb.pick(&format!("PR{j}"));
        sb.pick(&v);
        sb.dot(WIDTH + 1 + j, 1);
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul);
        sb.f(OpFieldMul); // c^3
        sb.take(&v);
        sb.swap_top();
        sb.cat();
        sb.name(&v);
    }
    sb.pick("PLAST");
    sb.take(&v);
    sb.dot(WIDTH + 1 + PARTIAL, WIDTH);
    for r in 1..HALF_FULL {
        sbox_vec(sb, form);
        affine(sb, &format!("ME{r}"));
    }
    sbox_vec(sb, form);
    affine(sb, "MZ");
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

/// One permutation, base form: the state is 16 named slots; returns the new names.
fn p2_base(sb: &mut Sb, p: &P2, x: Vec<String>, form: P2Form) -> Vec<String> {
    fn add2(sb: &mut Sb, a: &str, b: &str) -> String {
        sb.pick(a);
        sb.pick(b);
        sb.f(OpFieldAdd);
        sb.named("t")
    }
    fn dbl(sb: &mut Sb, a: &str) -> String {
        add2(sb, a, a)
    }
    fn mulc(sb: &mut Sb, a: &str, c: u64) -> String {
        sb.pick(a);
        sb.data(&e4(c));
        sb.f(OpFieldMul);
        sb.named("t")
    }
    fn addc(sb: &mut Sb, a: &str, c: u64) -> String {
        sb.pick(a);
        sb.data(&e4(c));
        sb.f(OpFieldAdd);
        sb.named("t")
    }
    fn cube(sb: &mut Sb, a: &str) -> String {
        sb.pick(a);
        sb.op(OpDup, 0, Some(4));
        sb.op(OpDup, 0, Some(4));
        sb.f(OpFieldMul);
        sb.f(OpFieldMul);
        sb.named("t")
    }
    fn drop_all(sb: &mut Sb, v: &[String]) {
        for n in v {
            sb.drop(n);
        }
    }
    // Plonky3's MDSMat4 addition chain, then the sums across the four blocks.
    fn mext(sb: &mut Sb, x: Vec<String>) -> Vec<String> {
        let mut outs = vec![];
        for c in 0..WIDTH / 4 {
            let [x0, x1, x2, x3] = [&x[4 * c], &x[4 * c + 1], &x[4 * c + 2], &x[4 * c + 3]];
            let t01 = add2(sb, x0, x1);
            let t23 = add2(sb, x2, x3);
            let t0123 = add2(sb, &t01, &t23);
            let t01123 = add2(sb, &t0123, x1);
            let t01233 = add2(sb, &t0123, x3);
            let d0 = dbl(sb, x0);
            let y3 = add2(sb, &t01233, &d0);
            let d2 = dbl(sb, x2);
            let y1 = add2(sb, &t01123, &d2);
            let y0 = add2(sb, &t01123, &t01);
            let y2 = add2(sb, &t01233, &t23);
            drop_all(sb, &[t01, t23, t0123, t01123, t01233, d0, d2]);
            outs.push([y0, y1, y2, y3]);
        }
        drop_all(sb, &x);
        let mut sums = vec![];
        for j in 0..4 {
            let mut s = add2(sb, &outs[0][j], &outs[1][j]);
            for c in 2..WIDTH / 4 {
                let t = add2(sb, &s, &outs[c][j]);
                sb.drop(&s);
                s = t;
            }
            sums.push(s);
        }
        let mut new = vec![];
        for i in 0..WIDTH {
            new.push(add2(sb, &outs[i / 4][i % 4], &sums[i % 4]));
        }
        for o in &outs {
            drop_all(sb, o);
        }
        drop_all(sb, &sums);
        new
    }
    let (ci, di) = p.mint_parts();
    let full = |sb: &mut Sb, x: Vec<String>, rc: &[u64]| -> Vec<String> {
        let mut y = vec![];
        if form == P2Form::NoDot {
            for i in 0..WIDTH {
                let a = addc(sb, &x[i], rc[i]);
                sb.take(&a);
                if i > 0 {
                    sb.cat();
                }
            }
            sbox_vec(sb, P2Form::Vector);
            y = split(sb, WIDTH);
        } else {
            for i in 0..WIDTH {
                let a = addc(sb, &x[i], rc[i]);
                y.push(cube(sb, &a));
                sb.drop(&a);
            }
        }
        drop_all(sb, &x);
        mext(sb, y)
    };
    let mut x = mext(sb, x);
    for r in 0..HALF_FULL {
        x = full(sb, x, &p.rc_begin[r]);
    }
    for r in 0..PARTIAL {
        let a = addc(sb, &x[0], p.rc_partial[r]);
        let s0 = cube(sb, &a);
        sb.drop(&a);
        sb.drop(&x[0]);
        x[0] = s0;
        let mut sum = add2(sb, &x[0], &x[1]);
        for i in 2..WIDTH {
            let t = add2(sb, &sum, &x[i]);
            sb.drop(&sum);
            sum = t;
        }
        let cs = mulc(sb, &sum, ci);
        sb.drop(&sum);
        let mut y = vec![];
        for i in 0..WIDTH {
            let m = mulc(sb, &x[i], di[i]);
            y.push(add2(sb, &cs, &m));
            sb.drop(&m);
        }
        sb.drop(&cs);
        drop_all(sb, &x);
        x = y;
    }
    for r in 0..HALF_FULL {
        x = full(sb, x, &p.rc_end[r]);
    }
    x
}

/// Cats the first k named slots into one item on top.
fn catn(sb: &mut Sb, v: &[String]) {
    sb.pick(&v[0]);
    for n in &v[1..] {
        sb.pick(n);
        sb.cat();
    }
}

/// One Merkle opening: the leaf row absorbed by the overwrite sponge (rate 8), then the path
/// with the truncated-permutation compression, checked against the root.
fn merkle_script(p: &P2, form: P2Form, o: &Opening) -> (Vec<u8>, Vec<u8>, usize) {
    let vector = form.vector();
    let mut sb = sb(Mode::Base);
    let c = p2_consts(p);
    if vector {
        p2_vector_consts(&mut sb, &c);
    }
    sb.read(&scriptnum(o.index as i64));
    sb.name("idx");
    let mut perms = 0;
    let mut cur: Vec<String> = vec![];
    let chunks: Vec<Vec<u64>> = o.leaf.chunks(RATE).map(|c| c.to_vec()).collect();
    if vector {
        sb.data(&[0u8; 4 * WIDTH]);
        for ch in &chunks {
            let st = sb.named("st");
            sb.read(&bv(ch));
            sb.take(&st);
            sb.substr(4 * ch.len(), 4 * WIDTH);
            sb.cat();
            p2_vector(&mut sb, form);
            perms += 1;
        }
        sb.substr(0, 32);
    } else {
        let mut x: Vec<String> = (0..WIDTH)
            .map(|_| {
                sb.data(&e4(0));
                sb.named("x")
            })
            .collect();
        for ch in &chunks {
            for (i, v) in ch.iter().enumerate() {
                sb.drop(&x[i]);
                sb.read(&e4(*v));
                x[i] = sb.named("x");
            }
            x = p2_base(&mut sb, p, x, form);
            perms += 1;
        }
        for n in &x[RATE..] {
            sb.drop(n);
        }
        cur = x[..RATE].to_vec();
        catn(&mut sb, &cur);
    }
    for (k, s) in o.path.iter().enumerate() {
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
            p2_vector(&mut sb, form);
            sb.substr(0, 32);
        } else {
            let x = split(&mut sb, WIDTH);
            let y = p2_base(&mut sb, p, x, form);
            for n in &y[RATE..] {
                sb.drop(n);
            }
            cur = y[..RATE].to_vec();
            catn(&mut sb, &cur);
        }
        perms += 1;
    }
    sb.read(&bv(&o.root));
    sb.eqv();
    let (s, pay) = sb.finish();
    (s, pay, perms)
}

fn merkle_native(p: &P2, o: &Opening) -> Vec<u64> {
    let mut st = vec![0u64; WIDTH];
    for ch in o.leaf.chunks(RATE) {
        st[..ch.len()].copy_from_slice(ch);
        st = p.native(&st);
    }
    let mut cur = st[..RATE].to_vec();
    for (k, s) in o.path.iter().enumerate() {
        let input = if o.index >> k & 1 == 0 { [&cur[..], &s[..]].concat() } else { [&s[..], &cur[..]].concat() };
        cur = p.native(&input)[..RATE].to_vec();
    }
    cur
}

// ---------------------------------------------------------------- Basefold: one query's 20 folds

struct FoldQuery {
    index: u64,
    log_height: u32,
    reduced: E,
    pairs: Vec<[E; 2]>,
    betas: Vec<E>,
    fin: E,
    g0: u64,
}

fn fold_query(d: &Dump) -> FoldQuery {
    let idx = nums(&d.stash("basefold query indices")[0].1);
    let betas = exts(&d.stash("basefold betas")[0].1);
    let reduced = exts(&d.stash("basefold reduced openings")[0].1);
    let fin = exts(&d.stash("basefold final poly")[0].1)[0];
    let rounds = openings(d, "basefold: Merkle, fold openings");
    assert_eq!(rounds.len(), betas.len());
    let log_height = rounds[0].path.len() as u32 + 1;
    let pairs = rounds.iter().map(|o| [o.leaf[..4].try_into().unwrap(), o.leaf[4..].try_into().unwrap()]).collect();
    let g0 = vecu(&d.j["two_adic_generators"])[log_height as usize];
    FoldQuery { index: idx[0], log_height, reduced: reduced[0], pairs, betas, fin, g0 }
}

fn bitrev(x: u64, bits: u32) -> u64 {
    x.reverse_bits() >> (64 - bits)
}

/// x of the even member of each round's pair: g^(bitrev(index)) squared r times, the factor
/// of bit r (which is -1) left out.
fn fold_xs(q: &FoldQuery) -> Vec<u64> {
    let x0 = pw(q.g0, bitrev(q.index, q.log_height));
    let mut x = x0;
    let mut out = vec![];
    for r in 0..q.pairs.len() {
        out.push(if q.index >> r & 1 == 1 { sub(0, x) } else { x });
        x = mul(x, x);
    }
    out
}

fn fold_native(q: &FoldQuery) {
    let mut folded = q.reduced;
    let mut index = q.index;
    let mut x = pw(q.g0, bitrev(q.index, q.log_height));
    for (r, (ev, beta)) in q.pairs.iter().zip(&q.betas).enumerate() {
        assert_eq!(ev[(index % 2) as usize], folded, "round {r} value");
        let mut xs = [x, x];
        xs[((index ^ 1) % 2) as usize] = sub(0, x);
        let d = inv(sub(xs[1], xs[0]));
        folded = eadd(ev[0], escale(emul(esub(*beta, eb(xs[0])), esub(ev[1], ev[0])), d));
        index >>= 1;
        x = mul(x, x);
    }
    assert_eq!(folded, q.fin, "native Basefold folds");
}

fn fold_script(mode: Mode, vector: bool, q: &FoldQuery) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let n = q.pairs.len();
    let xs = fold_xs(q);
    // 1 / (x_odd - x_even) = 1 / (-2 x_even)
    let wit: Vec<u64> = xs.iter().map(|x| inv(sub(0, mul(2, *x)))).collect();
    let mut sb = sb(mode);
    sb.read(&scriptnum(q.index as i64));
    sb.name("idx");
    let flat: Vec<E> = q.pairs.iter().flat_map(|p| p.iter().copied()).collect();
    let e_at = sb.put(&ev(m, &flat));
    let b_at = sb.put(&ev(m, &q.betas));
    let w_at = sb.put(&bv(&wit));
    let r_at = sb.put(&ee(m, q.reduced));
    let f_at = sb.put(&ee(m, q.fin));
    let tamper = vec![e_at + 16 * 5, e_at + 16 * (2 * n - 1), b_at + 16 * 3, w_at + 4 * 7, r_at, f_at];
    let l = q.log_height;
    if vector {
        // the selection index of each round, 2r + bit r of the query index, as u16s
        for r in 0..n {
            sb.bit("idx", r as u32);
            sb.num(2 * r as i64);
            sb.op(OpAdd, 2, Some(0));
            sb.num(2);
            sb.op(OpNum2Bin, 2, Some(2));
            if r > 0 {
                sb.cat();
            }
        }
        let si = sb.named("SI");
        sb.read_at(e_at, 16 * 2 * n);
        let e = sb.named("E");
        // each round's opened value at the query: equal to the value folded so far
        sb.pick(&e);
        sb.take(&si);
        sb.num(16);
        sb.op(OpGather, 3, Some(16 * n));
        let sel = sb.named("SEL");
        // the even x of every round at once: products of g^(2^(l-1-i+r)) over the set bits i
        let table: Vec<u64> = (0..n)
            .flat_map(|r| {
                (0..l as usize).map(move |i| {
                    if i == r {
                        1
                    } else if l as usize - 1 - i + r >= l as usize {
                        1
                    } else {
                        pw(q.g0, 1 << (l as usize - 1 - i + r))
                    }
                })
            })
            .collect();
        sb.data(&bv(&vec![1; n]));
        sb.data(&bv(&table));
        sb.bitprod(|sb| sb.pick("idx"), 0, l as usize, n);
        let x = sb.named("X");
        // the witness inverses: x * w = -1/2
        sb.read_at(w_at, 4 * n);
        let w = sb.named("W");
        sb.pick(&x);
        sb.pick(&w);
        sb.bitprod(|sb| sb.num(1), 0, 1, n);
        sb.data(&bv(&vec![sub(0, inv(2)); n]));
        sb.eqv();
        // D = e1 - e0
        sb.pick(&e);
        sb.data(&bv(&[P - 1, 1]));
        sb.dot(2, n);
        let dd = sb.named("D");
        // A = beta - x, with x lifted to the extension by OpGather
        sb.read_at(b_at, 16 * n);
        sb.pick(&x);
        let lift: Vec<usize> = (0..n).flat_map(|r| [r, 65535, 65535, 65535]).collect();
        sb.gather(&lift, 4);
        sb.cat();
        let pairs: Vec<usize> = (0..n).flat_map(|r| [r, n + r]).collect();
        sb.gather(&pairs, 16);
        sb.data(&bv(&[1, P - 1]));
        sb.dot(2, n);
        // A * D * w
        sb.take(&dd);
        sb.bitprod(|sb| sb.num(1), 0, 1, n);
        sb.take(&w);
        sb.bitprod(|sb| sb.num(1), 0, 1, n);
        // folded = e0 + A D w
        let prod = sb.named("PR");
        sb.take(&e);
        sb.take(&prod);
        sb.cat();
        let pick: Vec<usize> = (0..n).flat_map(|r| [2 * r, 2 * n + r]).collect();
        sb.gather(&pick, 16);
        sb.data(&bv(&[1, 1]));
        sb.dot(2, n);
        let f = sb.named("F");
        // the values at the query are the reduced opening, then each round's fold
        sb.take(&sel);
        sb.read_at(r_at, 16);
        sb.pick(&f);
        sb.substr(0, 16 * (n - 1));
        sb.cat();
        sb.eqv();
        sb.take(&f);
        sb.substr(16 * (n - 1), 16 * n);
        sb.drop(&x);
    } else {
        // x: g^(bitrev(index)) from the set bits, squared each round
        sb.data(&e4(1));
        for i in 0..l {
            sb.bit("idx", i);
            let t = pw(q.g0, 1 << (l - 1 - i));
            sb.iff(|sb| {
                sb.data(&e4(t));
                sb.f(OpFieldMul);
            });
        }
        sb.name("x");
        sb.read_at(r_at, 16);
        sb.name("fold");
        for r in 0..n {
            // the opened value at the query
            sb.bit("idx", r as u32);
            sb.num(16);
            sb.op(OpMul, 2, Some(0));
            sb.num((e_at + 32 * r) as i64);
            sb.op(OpAdd, 2, Some(0));
            sb.op(OpDup, 0, Some(0));
            sb.num(16);
            sb.op(OpAdd, 2, Some(0));
            sb.op(OpTxPayloadSubstr, 2, Some(16));
            sb.take("fold");
            sb.eqv();
            // the even x: -x when bit r is set
            sb.pick("x");
            sb.bit("idx", r as u32);
            sb.iff(|sb| {
                sb.data(&e4(0));
                sb.swap_top();
                sb.f(OpFieldSub);
            });
            let xe = sb.named("xe");
            sb.read_at(w_at + 4 * r, 4);
            let w = sb.named("w");
            sb.pick(&xe);
            sb.pick(&w);
            sb.f(OpFieldMul);
            sb.data(&e4(sub(0, inv(2))));
            sb.eqv();
            // e0 + (beta - x)(e1 - e0) w
            sb.read_at(b_at + 16 * r, 16);
            sb.take(&xe);
            sb.f(OpFieldSub);
            sb.read_at(e_at + 32 * r + 16, 16);
            sb.read_at(e_at + 32 * r, 16);
            sb.f(OpFieldSub);
            sb.f(OpFieldMul);
            sb.take(&w);
            sb.f(OpFieldMul);
            sb.read_at(e_at + 32 * r, 16);
            sb.f(OpFieldAdd);
            sb.name("fold");
            if r + 1 < n {
                sb.take("x");
                sb.op(OpDup, 0, Some(4));
                sb.f(OpFieldMul);
                sb.name("x");
            }
        }
        sb.take("fold");
    }
    sb.read_at(f_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

/// The same 20 folds with OpFieldFold, one call per round. OpFieldFold folds a pair as
/// (e + o) + alpha (e - o) t, twice Basefold's value with t = 1 / x_even, so each call is
/// given its own opened value as the expected one, and the chain is checked after all
/// rounds: half of every result against the next round's opened value.
fn fold_script_foldop(mode: Mode, q: &FoldQuery) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let n = q.pairs.len();
    let l = q.log_height as usize;
    let mut sb = sb(mode);
    sb.read(&scriptnum(q.index as i64));
    sb.name("idx");
    let flat: Vec<E> = q.pairs.iter().flat_map(|p| p.iter().copied()).collect();
    let e_at = sb.put(&ev(m, &flat));
    let b_at = sb.put(&ev(m, &q.betas));
    let r_at = sb.put(&ee(m, q.reduced));
    let f_at = sb.put(&ee(m, q.fin));
    let tamper = vec![e_at + 16 * 5, e_at + 16 * (2 * n - 1), b_at + 16 * 3, r_at, f_at];
    // the twiddles 1 / x_even of every round: OpFieldBitProduct over the inverted table
    let table: Vec<u64> = (0..n)
        .flat_map(|r| {
            (0..l).map(move |i| if i == r || l - 1 - i + r >= l { 1 } else { inv(pw(q.g0, 1 << (l - 1 - i + r))) })
        })
        .collect();
    sb.data(&bv(&vec![1; n]));
    sb.data(&bv(&table));
    sb.bitprod(|sb| sb.pick("idx"), 0, l, n);
    let tw = sb.named("TW");
    for r in 0..n {
        sb.read_at(e_at + 32 * r, 32);
        sb.pick(&tw);
        sb.substr(4 * r, 4 * r + 4);
        sb.read_at(b_at + 16 * r, 16);
        // the opened value at the query, as the expected value
        sb.bit("idx", r as u32);
        sb.num(16);
        sb.op(OpMul, 2, Some(0));
        sb.num((e_at + 32 * r) as i64);
        sb.op(OpAdd, 2, Some(0));
        sb.op(OpDup, 0, Some(0));
        sb.num(16);
        sb.op(OpAdd, 2, Some(0));
        sb.op(OpTxPayloadSubstr, 2, Some(16));
        sb.bit("idx", r as u32);
        sb.op(OpFieldFold, 5, Some(16));
        if r > 0 {
            sb.cat();
        }
    }
    // Basefold's folds: half of each result
    sb.data(&e4(inv(2)));
    sb.dot(1, n);
    let f = sb.named("F");
    sb.drop(&tw);
    // the opened values at the query: the reduced opening, then each round's fold
    for r in 0..n {
        sb.bit("idx", r as u32);
        sb.num(2 * r as i64);
        sb.op(OpAdd, 2, Some(0));
        sb.num(2);
        sb.op(OpNum2Bin, 2, Some(2));
        if r > 0 {
            sb.cat();
        }
    }
    let si = sb.named("SI");
    sb.read_at(e_at, 16 * 2 * n);
    sb.take(&si);
    sb.num(16);
    sb.op(OpGather, 3, Some(16 * n));
    sb.read_at(r_at, 16);
    sb.pick(&f);
    sb.substr(0, 16 * (n - 1));
    sb.cat();
    sb.eqv();
    sb.take(&f);
    sb.substr(16 * (n - 1), 16 * n);
    sb.read_at(f_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- Basefold: one query's batched input openings

/// sum_i coeff_i value_i over the columns of both commitments (extension times base).
fn batch_script(mode: Mode, vector: bool, coeffs: &[E], values: &[u64], want: E) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let n = values.len();
    let mut sb = sb(mode);
    let c_at = sb.put(&ev(m, &coeffs[..n]));
    let v_at = sb.put(&bv(values));
    let w_at = sb.put(&ee(m, want));
    let tamper = vec![c_at + 16 * 7, v_at + 4 * (n - 1), w_at];
    if vector {
        sb.read_at(c_at, 16 * n);
        sb.read_at(v_at, 4 * n);
        sb.dot(n, 1);
    } else {
        for i in 0..n {
            sb.read_at(c_at + 16 * i, 16);
            sb.read_at(v_at + 4 * i, 4);
            sb.f(OpFieldMul);
            if i > 0 {
                sb.f(OpFieldAdd);
            }
        }
    }
    sb.read_at(w_at, 16);
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, tamper)
}

// ---------------------------------------------------------------- a sumcheck (degree 2, the jagged PCS's)

struct Sumcheck {
    polys: Vec<Vec<E>>,
    claimed: E,
    point: Vec<E>,
    eval: E,
}

fn sumcheck(d: &Dump, name: &str) -> Sumcheck {
    let j = &d.j[name];
    let polys_s = j["polys"].as_str().unwrap();
    let polys: Vec<Vec<E>> = polys_s[1..polys_s.len() - 1]
        .split("], [")
        .map(exts)
        .collect();
    Sumcheck {
        polys,
        claimed: exts(j["claimed_sum"].as_str().unwrap())[0],
        // slop's Point::add_dimension puts each new challenge first: the last round's is point[0]
        point: exts(j["point"].as_str().unwrap()).into_iter().rev().collect(),
        eval: exts(j["eval"].as_str().unwrap())[0],
    }
}

fn peval(c: &[E], x: E) -> E {
    c.iter().rev().fold(E0, |a, k| eadd(emul(a, x), *k))
}

fn sumcheck_native(s: &Sumcheck) {
    let mut claim = s.claimed;
    for (p, a) in s.polys.iter().zip(&s.point) {
        let sum = eadd(peval(p, E0), peval(p, E1));
        assert_eq!(sum, claim, "sumcheck round");
        claim = peval(p, *a);
    }
    assert_eq!(claim, s.eval, "sumcheck end");
}

fn sumcheck_script(mode: Mode, vector: bool, s: &Sumcheck) -> (Vec<u8>, Vec<u8>, Vec<usize>) {
    let m = mode;
    let n = s.polys.len();
    let k = s.polys[0].len();
    let flat: Vec<E> = s.polys.iter().flatten().copied().collect();
    let mut sb = sb(mode);
    let c_at = sb.put(&ev(m, &flat));
    let a_at = sb.put(&ev(m, &s.point));
    let cl_at = sb.put(&ee(m, s.claimed));
    let e_at = sb.put(&ee(m, s.eval));
    let tamper = vec![c_at + 16 * 4, c_at + 16 * (k * n - 1), a_at + 16 * 3, cl_at, e_at];
    if vector {
        // p(0) + p(1) of every round: one Dot with weights (2, 1, .., 1)
        sb.read_at(c_at, 16 * k * n);
        let c = sb.named("C");
        sb.pick(&c);
        let wts: Vec<u64> = (0..k).map(|i| if i == 0 { 2 } else { 1 }).collect();
        sb.data(&bv(&wts));
        sb.dot(k, n);
        let sums = sb.named("SUMS");
        // the powers alpha^i of every round's challenge, then p(alpha) for all rounds at once:
        // elementwise products with OpFieldBitProduct, summed by a Dot with ones
        sb.read_at(a_at, 16 * n);
        let a = sb.named("A");
        let mut pows = vec![];
        sb.data(&ev(m, &vec![E1; n]));
        pows.push(sb.named("P0"));
        sb.pick(&a);
        pows.push(sb.named("P1"));
        for i in 2..k {
            sb.pick(&pows[i - 1]);
            sb.pick(&a);
            sb.bitprod(|sb| sb.num(1), 0, 1, n);
            pows.push(sb.named("Pi"));
        }
        for (i, pn) in pows.iter().enumerate() {
            sb.take(pn);
            if i > 0 {
                sb.cat();
            }
        }
        // pows is power-major: [P0 x n, P1 x n, ..]; the coefficients are round-major
        let order: Vec<usize> = (0..n).flat_map(|r| (0..k).map(move |i| i * n + r)).collect();
        sb.gather(&order, 16);
        sb.take(&c);
        sb.bitprod(|sb| sb.num(1), 0, 1, k * n);
        sb.data(&bv(&vec![1; k]));
        sb.dot(k, n);
        let ev_ = sb.named("EV");
        sb.drop(&a);
        // the sums are the claimed sum, then each round's value
        sb.take(&sums);
        sb.read_at(cl_at, 16);
        sb.pick(&ev_);
        sb.substr(0, 16 * (n - 1));
        sb.cat();
        sb.eqv();
        sb.take(&ev_);
        sb.substr(16 * (n - 1), 16 * n);
    } else {
        sb.read_at(cl_at, 16);
        sb.name("claim");
        for r in 0..n {
            let at = |i: usize| c_at + 16 * (k * r + i);
            // p(0) + p(1) = 2 c0 + c1 + .. + c(k-1)
            sb.read_at(at(0), 16);
            sb.op(OpDup, 0, Some(16));
            sb.f(OpFieldAdd);
            for i in 1..k {
                sb.read_at(at(i), 16);
                sb.f(OpFieldAdd);
            }
            sb.take("claim");
            sb.eqv();
            // p(alpha) by Horner
            sb.read_at(at(k - 1), 16);
            for i in (0..k - 1).rev() {
                sb.read_at(a_at + 16 * r, 16);
                sb.f(OpFieldMul);
                sb.read_at(at(i), 16);
                sb.f(OpFieldAdd);
            }
            sb.name("claim");
        }
        sb.take("claim");
    }
    sb.read_at(e_at, 16);
    sb.eqv();
    let (sc, p) = sb.finish();
    (sc, p, tamper)
}

// ---------------------------------------------------------------- extension fields big enough for 128 proven bits

/// Prices of KoalaBear extensions: SP1's degree 4 (about 2^124, too small for 128 proven
/// bits) and degree 6 and 8 candidates. KoalaBear has no cubic binomial (3 does not divide
/// p - 1), so the 31-bit fast path's 3 and 3x2 shapes do not exist for it; degree 6 is
/// 2x3 (u^2 = 3, v^3 = 1 + u), which the fast path does not take.
#[test]
fn sp1_field_prices() {
    let lv = |levels: &[(u8, Vec<u64>)]| levels.iter().flat_map(|(k, c)| [&[*k][..], &enc(c)].concat()).collect::<Vec<u8>>();
    let cases: Vec<(&str, Vec<u8>, usize)> = vec![
        ("KoalaBear^4, x^4 = 3, one level (SP1)", lv(&[(4, vec![W, 0, 0, 0])]), 4),
        ("KoalaBear^4 as 2x2 (u^2 = 3, v^2 = u)", lv(&[(2, vec![W, 0]), (2, vec![0, 1, 0, 0])]), 4),
        ("KoalaBear^6 as 2x3 (u^2 = 3, v^3 = 1 + u)", lv(&[(2, vec![W, 0]), (3, vec![1, 1, 0, 0, 0, 0])]), 6),
        ("KoalaBear^8, x^8 = 3, one level", lv(&[(8, vec![W, 0, 0, 0, 0, 0, 0, 0])]), 8),
        ("KoalaBear^8 as 2x2x2 (u^2 = 3, v^2 = u, w^2 = v)", lv(&[(2, vec![W, 0]), (2, vec![0, 1, 0, 0]), (2, vec![0, 0, 1, 0, 0, 0, 0, 0])]), 8),
    ];
    let mut lines = vec![];
    for (name, levels, d) in cases {
        let el = |s: u64, d: usize| enc(&(0..d as u64).map(|i| s + i).collect::<Vec<_>>());
        let one = |wa: usize, wb: usize, code: u8| {
            units_of(&e4(P), &levels, &|sb| {
                sb.data(&el(5, wa));
                sb.data(&el(9, wb));
                sb.f(code);
            }, &|sb| {
                sb.data(&el(5, wa));
                sb.data(&el(9, wb));
            })
        };
        let dot = |wa: usize, wb: usize| {
            let at = |k: usize| {
                units_of(&e4(P), &levels, &|sb| {
                    sb.data(&el(3, wa).repeat(k));
                    sb.data(&el(7, wb).repeat(k));
                    sb.dot(k, 1);
                }, &|_| {})
            };
            (at(8) - at(4)) / 4
        };
        let l = format!(
            "FIELD {name:52} bits={:.1} mul_ext_ext={} mul_ext_base={} add_ext={} dot_ext_ext={} dot_ext_base={}",
            d as f64 * (P as f64).log2(),
            one(d, d, OpFieldMul),
            one(d, 1, OpFieldMul),
            one(d, d, OpFieldAdd),
            dot(d, d),
            dot(d, 1)
        );
        println!("{l}");
        lines.push(l);
    }
    if let Ok(path) = std::env::var("SP1_FIELDS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

// ---------------------------------------------------------------- the benchmark

/// Units of one field operation (both operands pushed by the script).
fn single_op(mode: Mode, code: u8, wa: usize, wb: usize) -> u64 {
    let v = |w: usize, s: u64| if w == 4 { e4(s).to_vec() } else { ee(mode, [s, s + 1, s + 2, s + 3]) };
    units_of(&e4(P), &levels(mode), &|sb| {
        sb.data(&v(wa, 5));
        sb.data(&v(wb, 9));
        sb.f(code);
    }, &|sb| {
        sb.data(&v(wa, 5));
        sb.data(&v(wb, 9));
    })
}

/// Units of one more element in an OpFieldDot of widths (wa, wb).
fn dot_elem(mode: Mode, wa: usize, wb: usize) -> u64 {
    let v = |w: usize, s: u64| if w == 4 { e4(s).to_vec() } else { ee(mode, [s, s + 1, s + 2, s + 3]) };
    let dot = |n: usize| {
        units_of(&e4(P), &levels(mode), &|sb| {
            sb.data(&v(wa, 3).repeat(n));
            sb.data(&v(wb, 5).repeat(n));
            sb.dot(n, 1);
        }, &|_| {})
    };
    (dot(8) - dot(4)) / 4
}

fn row(lines: &mut Vec<String>, part: &str, mode: Mode, form: &str, count: u64, m: Meas, extra: &str) {
    let l = format!(
        "{part:34} {:6} {form:12} units={:>11} compute_mass={:>8} transient_mass={:>8} script={:>7} payload={:>7} count={count:>6}{extra}",
        format!("{mode:?}"),
        m.units,
        m.compute,
        m.transient,
        m.script,
        m.payload
    );
    println!("{l}");
    lines.push(l);
}

#[test]
fn sp1_parts() {
    let d = Dump::load();
    let p = P2::load(&d);
    let mut lines = vec![];

    // The Poseidon2 port must match SP1's permutation, and the openings their roots.
    let input: Vec<u64> = (0..WIDTH as u64).collect();
    assert_eq!(p.native(&input), vecu(&d.j["perm_test_out"]), "native Poseidon2 port");
    let inputs = openings(&d, "basefold: Merkle, input openings");
    let folds = openings(&d, "basefold: Merkle, fold openings");
    for o in inputs.iter().chain(&folds) {
        assert_eq!(merkle_native(&p, o), o.root, "native Merkle opening");
    }
    // Poseidon2: the main commitment's input opening (52 columns, 22 levels), every form.
    let main = &inputs[1];
    // (OpGather has no use in this Poseidon2: the x^3 S-box needs no interleaving.)
    for form in [P2Form::Base, P2Form::Vector, P2Form::NoDot, P2Form::NoBitProduct] {
        let (s, pay, perms) = merkle_script(&p, form, main);
        let m = accept_reject("merkle", &s, &pay, &[0, pay.len() - 1, pay.len() - 40]);
        row(&mut lines, "Poseidon2 opening, main commitment", Mode::Base, &format!("{form:?}"), 1, m, &format!(" permutations={perms} units_per_permutation={}", m.units / perms as u64));
    }
    // other real openings as spot checks: the preprocessed commitment and two fold rounds
    for o in [&inputs[0], &folds[0], &folds[19]] {
        for form in [P2Form::Base, P2Form::Vector] {
            let (s, pay, _) = merkle_script(&p, form, o);
            accept_reject("merkle spot check", &s, &pay, &[0, pay.len() - 1]);
        }
    }

    let q = fold_query(&d);
    fold_native(&q);
    let coeffs = exts(&d.stash("basefold batching coefficients")[0].1);
    let values: Vec<u64> = [inputs[0].leaf.clone(), inputs[1].leaf.clone()].concat();
    let want = q.reduced;
    let native: E = values.iter().zip(&coeffs).fold(E0, |a, (v, c)| eadd(a, escale(*c, *v)));
    assert_eq!(native, want, "native batched opening");
    let sc = sumcheck(&d, "sumcheck_jagged");
    sumcheck_native(&sc);
    let n_queries = nums(&d.stash("basefold query indices")[0].1).len() as u64;
    for mode in [Mode::Deg4, Mode::Tower] {
        for (code, wa, wb, name) in [(OpFieldMul, 16, 16, "mul ext*ext"), (OpFieldMul, 16, 4, "mul ext*base"), (OpFieldAdd, 16, 16, "add ext"), (OpFieldMul, 4, 4, "mul base"), (OpFieldAdd, 4, 4, "add base")] {
            let l = format!("single op {name:14} {mode:?} units={}", single_op(mode, code, wa, wb));
            println!("{l}");
            lines.push(l);
        }
        for (wa, wb, name) in [(16, 16, "ext*ext"), (16, 4, "ext*base"), (4, 4, "base*base")] {
            let l = format!("dot element {name:12} {mode:?} units={}", dot_elem(mode, wa, wb));
            println!("{l}");
            lines.push(l);
        }
        for vector in [false, true] {
            let form = if vector { "vector" } else { "base" };
            let (s, pay, t) = fold_script(mode, vector, &q);
            row(&mut lines, "Basefold folds, per query", mode, form, n_queries, accept_reject("fold", &s, &pay, &t), &format!(" rounds={}", q.pairs.len()));
            if vector {
                let (s, pay, t) = fold_script_foldop(mode, &q);
                row(&mut lines, "Basefold folds, per query", mode, "OpFieldFold", n_queries, accept_reject("fold op", &s, &pay, &t), &format!(" rounds={}", q.pairs.len()));
            }
            let (s, pay, t) = batch_script(mode, vector, &coeffs, &values, want);
            row(&mut lines, "batched input openings, per query", mode, form, n_queries, accept_reject("batch", &s, &pay, &t), &format!(" columns={}", values.len()));
            let (s, pay, t) = sumcheck_script(mode, vector, &sc);
            row(&mut lines, "jagged sumcheck (once)", mode, form, 1, accept_reject("sumcheck", &s, &pay, &t), &format!(" rounds={}", sc.polys.len()));
        }
    }
    if let Ok(path) = std::env::var("SP1_RESULTS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

/// The field parts (not Poseidon2) in base opcodes, with the three opcodes, and with the three
/// less one (that one's work done by base opcodes), on the real proof's values, accepting them
/// and rejecting tampered payloads; KoalaBear^4 as SP1 defines it and the 2x2 re-encoding.
#[test]
fn sp1_field_without() {
    let d = Dump::load();
    let q = fold_query(&d);
    fold_native(&q);
    let inputs = openings(&d, "basefold: Merkle, input openings");
    let coeffs = exts(&d.stash("basefold batching coefficients")[0].1);
    let values: Vec<u64> = [inputs[0].leaf.clone(), inputs[1].leaf.clone()].concat();
    let want = q.reduced;
    let sc = sumcheck(&d, "sumcheck_jagged");
    sumcheck_native(&sc);
    let n_queries = nums(&d.stash("basefold query indices")[0].1).len() as u64;
    let mut lines = vec![];
    for mode in [Mode::Deg4, Mode::Tower] {
        for (vector, k, form) in [(false, 0u8, "base"), (true, 0, "vector"), (true, 1, "noDot"), (true, 2, "noGather"), (true, 3, "noBitProduct")] {
            set_without(k);
            let (s, pay, t) = fold_script(mode, vector, &q);
            row(&mut lines, "Basefold folds, per query", mode, form, n_queries, accept_reject("fold", &s, &pay, &t), &format!(" rounds={}", q.pairs.len()));
            let (s, pay, t) = batch_script(mode, vector, &coeffs, &values, want);
            row(&mut lines, "batched input openings, per query", mode, form, n_queries, accept_reject("batch", &s, &pay, &t), &format!(" columns={}", values.len()));
            let (s, pay, t) = sumcheck_script(mode, vector, &sc);
            row(&mut lines, "jagged sumcheck (once)", mode, form, 1, accept_reject("sumcheck", &s, &pay, &t), &format!(" rounds={}", sc.polys.len()));
        }
    }
    set_without(0);
    if let Ok(path) = std::env::var("SP1_FIELD") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}
