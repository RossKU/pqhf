//! leanVM's Merkle openings (Keccak-256) as Kaspa scripts. Kaspa has no Keccak opcode, so
//! Keccak-f[1600] is written with base opcodes: each lane is 64 bytes, one per bit (0 or 1),
//! XOR, AND and NOT are OpXor, OpAnd and OpInvert on lanes, and a lane rotation is two
//! OpSubstr and an OpCat. The packed bytes the proof carries are spread to bits either with
//! script arithmetic ("base") or with one table lookup by OpGather ("gather"). OpFieldDot and
//! OpFieldBitProduct have no use here. Each opening is one that leanVM's own verifier read for
//! a real proof (bench/leanvm writes them to results/rate<R>/leanvm-openings.json); the script must reach the
//! root the verifier checked and reject tampered data.
//!
//! Copied into rusty-kaspa's crypto/txscript/tests with bench_common.rs by bench/leanvm/run.sh:
//!   LEANVM_OPENINGS=<leanvm-openings.json> cargo test --release -p kaspa-txscript --test leanvm_parts -- --nocapture
#![allow(clippy::arithmetic_side_effects, clippy::needless_range_loop)]

#[path = "bench_common.rs"]
mod common;

use common::*;
use kaspa_txscript::opcodes::codes::*;
use serde_json::Value;

const RC: [u64; 24] = [
    0x0000000000000001,
    0x0000000000008082,
    0x800000000000808A,
    0x8000000080008000,
    0x000000000000808B,
    0x0000000080000001,
    0x8000000080008081,
    0x8000000000008009,
    0x000000000000008A,
    0x0000000000000088,
    0x0000000080008009,
    0x000000008000000A,
    0x000000008000808B,
    0x800000000000008B,
    0x8000000000008089,
    0x8000000000008003,
    0x8000000000008002,
    0x8000000000000080,
    0x000000000000800A,
    0x800000008000000A,
    0x8000000080008081,
    0x8000000000008080,
    0x0000000080000001,
    0x8000000080008008,
];
const RHO: [u32; 25] = [0, 1, 62, 28, 27, 36, 44, 6, 55, 20, 3, 10, 43, 25, 39, 41, 45, 15, 21, 8, 18, 2, 61, 56, 14];
const RATE: usize = 136;

fn pi(i: usize) -> usize {
    i / 5 + 5 * ((2 * (i % 5) + 3 * (i / 5)) % 5)
}

fn keccak_f(a: &mut [u64; 25]) {
    for rc in RC {
        let c: [u64; 5] = std::array::from_fn(|x| a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20]);
        let d: [u64; 5] = std::array::from_fn(|x| c[(x + 4) % 5] ^ c[(x + 1) % 5].rotate_left(1));
        for i in 0..25 {
            a[i] ^= d[i % 5];
        }
        let mut b = [0u64; 25];
        for i in 0..25 {
            b[pi(i)] = a[i].rotate_left(RHO[i]);
        }
        for y in 0..5 {
            for x in 0..5 {
                a[x + 5 * y] = b[x + 5 * y] ^ (!b[(x + 1) % 5 + 5 * y] & b[(x + 2) % 5 + 5 * y]);
            }
        }
        a[0] ^= rc;
    }
}

fn keccak256(data: &[u8]) -> [u8; 32] {
    let mut st = [0u64; 25];
    let mut padded = data.to_vec();
    padded.push(0x01);
    while padded.len() % RATE != 0 {
        padded.push(0);
    }
    *padded.last_mut().unwrap() ^= 0x80;
    for block in padded.chunks(RATE) {
        for (i, w) in block.chunks(8).enumerate() {
            st[i] ^= u64::from_le_bytes(w.try_into().unwrap());
        }
        keccak_f(&mut st);
    }
    let mut out = [0u8; 32];
    for i in 0..4 {
        out[8 * i..8 * i + 8].copy_from_slice(&st[i].to_le_bytes());
    }
    out
}

fn bits(x: u64) -> Vec<u8> {
    (0..64).map(|z| (x >> z & 1) as u8).collect()
}

fn unhex(s: &str) -> Vec<u8> {
    (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
}

/// A script over no field: the opcodes used here need none.
fn sb() -> Sb {
    Sb { s: vec![], st: vec![], pay: vec![], ctr: 0 }
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Form {
    Base,
    Gather,
}

const TABLE: &str = "BITTABLE";

/// Spreads the packed item on top (n bytes) into n * 8 bit bytes, LSB first.
fn unpack(sb: &mut Sb, form: Form, n: usize) {
    match form {
        Form::Gather => {
            // u16 indices: each byte followed by a zero byte, then the table lookup
            sb.data(&[0u8]);
            sb.cat();
            let il: Vec<usize> = (0..n).flat_map(|k| [k, n]).collect();
            sb.gather(&il, 1);
            let idx = sb.named("ix");
            sb.pick(TABLE);
            sb.take(&idx);
            sb.num(8);
            sb.op(OpGather, 3, Some(8 * n));
        }
        Form::Base => {
            // each byte as a positive number, halved eight times; the remainders are the bits
            let src = sb.named("src");
            let mut acc: Option<String> = None;
            for k in 0..n {
                sb.pick(&src);
                sb.substr(k, k + 1);
                sb.data(&[0u8]);
                sb.cat();
                sb.op(OpBin2Num, 1, Some(0));
                let mut v = sb.named("v");
                for _ in 0..8 {
                    sb.pick(&v);
                    sb.num(2);
                    sb.op(OpMod, 2, Some(0));
                    sb.num(1);
                    sb.op(OpNum2Bin, 2, Some(1));
                    acc = Some(match acc.take() {
                        None => sb.named("acc"),
                        Some(a) => {
                            sb.take(&a);
                            sb.swap_top();
                            sb.cat();
                            sb.named("acc")
                        }
                    });
                    sb.take(&v);
                    sb.num(2);
                    sb.op(OpDiv, 2, Some(0));
                    v = sb.named("v");
                }
                sb.drop(&v);
            }
            sb.drop(&src);
            sb.take(&acc.unwrap());
        }
    }
}

/// Rotates the 64-byte lane on top left by r bits.
fn rotl(sb: &mut Sb, r: u32) {
    if r == 0 {
        return;
    }
    let r = r as usize;
    let v = sb.named("rot");
    sb.pick(&v);
    sb.substr(64 - r, 64);
    sb.take(&v);
    sb.substr(0, 64 - r);
    sb.cat();
}

/// Keccak-f[1600] on the lanes named in `l` (25 slots of 64 bit bytes); returns the new names.
fn keccak_f_script(sb: &mut Sb, mut l: Vec<String>) -> Vec<String> {
    for rc in RC {
        // theta
        let mut c = vec![];
        for x in 0..5 {
            sb.pick(&l[x]);
            for y in 1..5 {
                sb.pick(&l[x + 5 * y]);
                sb.op(OpXor, 2, Some(64));
            }
            c.push(sb.named("c"));
        }
        let mut d = vec![];
        for x in 0..5 {
            sb.pick(&c[(x + 4) % 5]);
            sb.pick(&c[(x + 1) % 5]);
            rotl(sb, 1);
            sb.op(OpXor, 2, Some(64));
            d.push(sb.named("d"));
        }
        for n in &c {
            sb.drop(n);
        }
        for i in 0..25 {
            sb.take(&l[i]);
            sb.pick(&d[i % 5]);
            sb.op(OpXor, 2, Some(64));
            l[i] = sb.named("a");
        }
        for n in &d {
            sb.drop(n);
        }
        // rho and pi
        let mut b = vec![String::new(); 25];
        for i in 0..25 {
            sb.take(&l[i]);
            rotl(sb, RHO[i]);
            b[pi(i)] = sb.named("b");
        }
        // chi, and iota on lane 0
        let mut a = vec![];
        for i in 0..25 {
            let (x, y) = (i % 5, i / 5);
            sb.pick(&b[(x + 1) % 5 + 5 * y]);
            sb.op(OpInvert, 1, Some(64));
            sb.pick(&b[(x + 2) % 5 + 5 * y]);
            sb.op(OpAnd, 2, Some(64));
            sb.pick(&b[i]);
            sb.op(OpXor, 2, Some(64));
            if i == 0 {
                sb.data(&bits(rc));
                sb.op(OpXor, 2, Some(64));
            }
            a.push(sb.named("a"));
        }
        for n in &b {
            sb.drop(n);
        }
        l = a;
    }
    l
}

/// Keccak-256 of the bit lanes `input` (whole lanes; the padding is added here); returns the
/// four output lanes, named.
fn keccak256_script(sb: &mut Sb, input: Vec<String>, len_bytes: usize) -> Vec<String> {
    let mut padded_len = len_bytes + 1;
    while padded_len % RATE != 0 {
        padded_len += 1;
    }
    let blocks = padded_len / RATE;
    let lanes_in = len_bytes / 8;
    assert_eq!(lanes_in * 8, len_bytes, "whole lanes");
    let zero = || vec![0u8; 64];
    let mut st: Vec<String> = (0..25)
        .map(|_| {
            sb.data(&zero());
            sb.named("a")
        })
        .collect();
    let mut next = 0;
    for blk in 0..blocks {
        for i in 0..RATE / 8 {
            let pos = blk * RATE / 8 + i;
            let mut pad = vec![0u8; 64];
            if pos == lanes_in {
                pad[0] = 1; // 0x01 after the data
            }
            if pos == padded_len / 8 - 1 {
                pad[63] = 1; // 0x80 at the end of the last block
            }
            if pos < lanes_in {
                sb.take(&st[i]);
                sb.take(&input[next]);
                next += 1;
                sb.op(OpXor, 2, Some(64));
                if pad.iter().any(|b| *b != 0) {
                    sb.data(&pad);
                    sb.op(OpXor, 2, Some(64));
                }
                st[i] = sb.named("a");
            } else if pad.iter().any(|b| *b != 0) {
                sb.take(&st[i]);
                sb.data(&pad);
                sb.op(OpXor, 2, Some(64));
                st[i] = sb.named("a");
            }
        }
        st = keccak_f_script(sb, st);
    }
    for n in &st[4..] {
        sb.drop(n);
    }
    st[..4].to_vec()
}

/// The item on top (8 k bit bytes) as k lanes.
fn lanes(sb: &mut Sb, k: usize) -> Vec<String> {
    let whole = sb.named("w");
    let mut out = vec![];
    for i in 0..k {
        sb.pick(&whole);
        sb.substr(64 * i, 64 * i + 64);
        out.push(sb.named("lane"));
    }
    sb.drop(&whole);
    out
}

struct Opening {
    index: u64,
    leaf: Vec<u8>,
    siblings: Vec<Vec<u8>>,
    root: Vec<u8>,
}

fn opening(v: &Value) -> Opening {
    Opening {
        index: v["index"].as_u64().unwrap(),
        leaf: unhex(v["leaf"].as_str().unwrap()),
        siblings: v["siblings"].as_array().unwrap().iter().map(|s| unhex(s.as_str().unwrap())).collect(),
        root: unhex(v["root"].as_str().unwrap()),
    }
}

fn opening_native(o: &Opening) -> Vec<u8> {
    let mut node = keccak256(&o.leaf).to_vec();
    for (k, s) in o.siblings.iter().enumerate() {
        let pair = if o.index >> k & 1 == 0 { [&node[..], &s[..]].concat() } else { [&s[..], &node[..]].concat() };
        node = keccak256(&pair).to_vec();
    }
    node
}

fn node_after(o: &Opening, levels: usize) -> Vec<u8> {
    let mut node = keccak256(&o.leaf).to_vec();
    for (k, s) in o.siblings.iter().take(levels).enumerate() {
        let pair = if o.index >> k & 1 == 0 { [&node[..], &s[..]].concat() } else { [&s[..], &node[..]].concat() };
        node = keccak256(&pair).to_vec();
    }
    node
}

/// One Merkle opening: the leaf words hashed, then `levels` levels of the path, compared
/// with the node the verifier's hashes give there (the root after the whole path).
fn opening_script(form: Form, o: &Opening, levels: usize) -> (Vec<u8>, Vec<u8>, usize) {
    let mut sb = sb();
    if form == Form::Gather {
        let table: Vec<u8> = (0..256u32).flat_map(|b| (0..8).map(move |j| (b >> j & 1) as u8)).collect();
        sb.data(&table);
        sb.name(TABLE);
    }
    sb.read(&scriptnum(o.index as i64));
    sb.name("idx");
    let mut perms = 0;
    // the leaf, 64 bytes (8 lanes) at a time
    let mut input = vec![];
    for chunk in o.leaf.chunks(64) {
        sb.read(chunk);
        unpack(&mut sb, form, chunk.len());
        input.extend(lanes(&mut sb, chunk.len() / 8));
    }
    let mut padded = o.leaf.len() + 1;
    while padded % RATE != 0 {
        padded += 1;
    }
    perms += padded / RATE;
    let mut cur = keccak256_script(&mut sb, input, o.leaf.len());
    for (k, s) in o.siblings.iter().take(levels).enumerate() {
        sb.read(s);
        unpack(&mut sb, form, 32);
        let sib = lanes(&mut sb, 4);
        // left and right by the index bit
        sb.bit("idx", k as u32);
        sb.op(OpIf, 1, None);
        let saved = sb.st.clone();
        for n in sib.iter().chain(cur.iter()) {
            sb.pick(n);
        }
        sb.s.push(OpElse);
        sb.st = saved;
        for n in cur.iter().chain(sib.iter()) {
            sb.pick(n);
        }
        sb.s.push(OpEndIf);
        let len = sb.st.len();
        let names: Vec<String> = (0..8)
            .map(|i| {
                let n = format!("in{k}_{i}");
                sb.st[len - 8 + i].name = Some(n.clone());
                n
            })
            .collect();
        for n in cur.iter().chain(sib.iter()) {
            sb.drop(n);
        }
        cur = keccak256_script(&mut sb, names, 64);
        perms += 1;
    }
    sb.read(&node_after(o, levels));
    unpack(&mut sb, form, 32);
    for n in cur.iter() {
        sb.take(n);
    }
    sb.cat();
    sb.cat();
    sb.cat();
    sb.eqv();
    let (s, p) = sb.finish();
    (s, p, perms)
}

#[test]
fn leanvm_parts() {
    let path = std::env::var("LEANVM_OPENINGS").expect("set LEANVM_OPENINGS to bench/leanvm/results/rate<R>/leanvm-openings.json");
    let j: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
    let levels = j["openings"].as_array().unwrap();
    let mut lines = vec![];
    for (li, lv) in levels.iter().enumerate() {
        for q in lv.as_array().unwrap() {
            let o = opening(q);
            assert_eq!(opening_native(&o), o.root, "native opening, level {li}");
        }
    }
    for (li, k, depth) in [(0usize, 0usize, 3usize), (1, 0, 3)] {
        let o = opening(&levels[li][k]);
        assert_eq!(node_after(&o, o.siblings.len()), o.root);
        for form in [Form::Base, Form::Gather] {
            let (s, p, perms) = opening_script(form, &o, depth);
            let m = accept_reject("keccak opening", &s, &p, &[0, 30, p.len() - 1, p.len() - 33]);
            let l = format!(
                "Keccak-256 opening, level {li} ({} leaf bytes, first {depth} of {} levels) {form:?} units={} compute_mass={} transient_mass={} script={} payload={} keccak_f={perms} units_per_keccak_f={}",
                o.leaf.len(),
                o.siblings.len(),
                m.units,
                m.compute,
                m.transient,
                m.script,
                m.payload,
                m.units / perms as u64
            );
            println!("{l}");
            lines.push(l);
        }
    }
    // one Keccak-f alone: a pair hash of two unpacked digests (no unpacking)
    {
        let mut sb = sb();
        let names: Vec<String> = (0..8)
            .map(|i| {
                sb.data(&bits(0x0123_4567_89ab_cdef ^ i as u64));
                sb.named("in")
            })
            .collect();
        let out = keccak256_script(&mut sb, names, 64);
        let pair: Vec<u8> = (0..8).flat_map(|i| (0x0123_4567_89ab_cdefu64 ^ i as u64).to_le_bytes()).collect();
        let want = keccak256(&pair);
        let wbits: Vec<u8> = (0..4).flat_map(|i| bits(u64::from_le_bytes(want[8 * i..8 * i + 8].try_into().unwrap()))).collect();
        for n in &out {
            sb.take(n);
        }
        sb.cat();
        sb.cat();
        sb.cat();
        sb.data(&wbits);
        sb.eqv();
        let (s, p) = sb.finish();
        let m = run(&s, &p).expect("Keccak-f alone");
        let l = format!("Keccak-f[1600] alone (64-byte input, bit lanes) units={} script={}", m.units, m.script);
        println!("{l}");
        lines.push(l);
    }
    if let Ok(path) = std::env::var("LEANVM_RESULTS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}
