//! The prototype hash opcodes on the systems' real Merkle openings: RISC Zero's (Poseidon2,
//! BabyBear t = 24, tag 6), SP1's (Poseidon2, KoalaBear t = 16 with SP1's own constants,
//! tag 5) and leanVM's (Keccak-256, tag 4), each opening one OpMerkleMultiVerify that must
//! reach the root the system's verifier checked and must reject a changed root. Units,
//! compute and transient mass as consensus computes them (bench_common's `run`).
//!
//! Copied into rusty-kaspa's crypto/txscript/tests with bench_common.rs by bench/proto/run.sh:
//!   R0_DUMP=.. SP1_DUMP=.. LEANVM_OPENINGS=.. cargo test --release -p kaspa-txscript --test proto_parts -- --nocapture
#![allow(clippy::arithmetic_side_effects)]

#[path = "bench_common.rs"]
mod common;

use common::*;
use kaspa_txscript::opcodes::codes::*;
use risc0_zkp::core::hash::poseidon2::{CELLS, M_INT_DIAG_HZN, ROUND_CONSTANTS, ROUNDS_PARTIAL};
use serde_json::Value;

const BB: u32 = 15 * (1 << 27) + 1;
const KB: u32 = (1 << 31) - (1 << 24) + 1;

fn words(v: &[u32]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_le_bytes()).collect()
}

fn nums(v: &Value) -> Vec<u32> {
    v.as_array().unwrap().iter().map(|x| x.as_u64().unwrap() as u32).collect()
}

fn unhex(s: &str) -> Vec<u8> {
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap()).collect()
}

fn push(s: &mut Vec<u8>, d: &[u8]) {
    Sb::raw_data(s, d);
}

fn pushn(s: &mut Vec<u8>, n: i64) {
    Sb::raw_num(s, n);
}

/// RISC Zero's Poseidon2 in OpPoseidon2Define's form.
fn risc0_params() -> Vec<u8> {
    let rc = |r: usize, i: usize| ROUND_CONSTANTS[r * CELLS + i].as_u32();
    let mut w = vec![5, 7, 1, 3, 4, 6, 1, 1, 1, 3, 5, 7, 1, 1, 4, 6, 1];
    w.extend(M_INT_DIAG_HZN.iter().map(|x| x.as_u32()));
    for r in (0..4).chain(4 + ROUNDS_PARTIAL..8 + ROUNDS_PARTIAL) {
        w.extend((0..CELLS).map(|i| rc(r, i)));
    }
    w.extend((4..4 + ROUNDS_PARTIAL).map(|r| rc(r, 0)));
    [vec![24, 7, 8, ROUNDS_PARTIAL as u8], words(&w)].concat()
}

/// SP1's Poseidon2 from the matrices and constants its verifier used (sp1_dump.json).
fn sp1_params(d: &Value) -> Vec<u8> {
    let mat = |k: &str| -> Vec<Vec<u32>> { d[k].as_array().unwrap().iter().map(nums).collect() };
    let (mext, mint) = (mat("mext"), mat("mint"));
    let m4: Vec<u32> = (0..16).map(|k| mext[k / 4][4 + k % 4]).collect();
    for i in 0..16 {
        for j in 0..16 {
            let m = m4[(i % 4) * 4 + j % 4] as u64 * if i / 4 == j / 4 { 2 } else { 1 };
            assert_eq!(mext[i][j] as u64, m % KB as u64, "M_E = circ(2 M4, M4, ...)");
        }
    }
    let c = mint[0][1];
    assert!((0..16).all(|i| (0..16).all(|j| i == j || mint[i][j] == c)), "M_I = c J + diag(v)");
    let mut w = m4;
    w.push(c);
    w.extend((0..16).map(|i| ((mint[i][i] as u64 + KB as u64 - c as u64) % KB as u64) as u32));
    let (begin, end) = (mat("rc_begin"), mat("rc_end"));
    for r in begin.iter().chain(&end) {
        w.extend(r);
    }
    let partial = nums(&d["rc_partial"]);
    w.extend(&partial);
    [vec![16, 3, (begin.len() + end.len()) as u8, partial.len() as u8], words(&w)].concat()
}

fn define(p: u32, params: Option<&[u8]>) -> Vec<u8> {
    let mut s = vec![];
    push(&mut s, &p.to_le_bytes());
    push(&mut s, &[]);
    s.push(OpFieldDefine);
    if let Some(params) = params {
        push(&mut s, params);
        s.push(OpPoseidon2Define);
    }
    s
}

struct Opening {
    index: u64,
    leaf: Vec<u8>,
    siblings: Vec<u8>,
    depth: usize,
    root: Vec<u8>,
}

fn merkle(pre: &[u8], o: &Opening, root: &[u8], tag: i64) -> Vec<u8> {
    let mut s = pre.to_vec();
    push(&mut s, &o.leaf);
    push(&mut s, &((o.index & ((1u64 << o.depth) - 1)) as u32).to_le_bytes());
    push(&mut s, &o.siblings);
    push(&mut s, root);
    pushn(&mut s, o.depth as i64);
    pushn(&mut s, 0);
    pushn(&mut s, 0);
    pushn(&mut s, tag);
    s.push(OpMerkleMultiVerify);
    s.push(OpTrue);
    s
}

/// Runs every opening (accept; a changed root rejects); the per-opening and per-permutation
/// units, with the units of the field and Poseidon2 definitions taken out.
fn measure(label: &str, pre: &[u8], openings: &[Opening], tag: i64, perms: &dyn Fn(&Opening) -> usize) -> String {
    let base = run(&[pre, &[OpTrue][..]].concat(), &[]).unwrap().units;
    let (mut units, mut n_perms, mut script, mut transient) = (0u64, 0usize, 0usize, 0u64);
    for o in openings {
        let m = run(&merkle(pre, o, &o.root, tag), &[]).unwrap_or_else(|e| panic!("{label}: a real opening must be accepted: {e}"));
        let mut bad = o.root.clone();
        bad[3] ^= 1;
        assert!(run(&merkle(pre, o, &bad, tag), &[]).is_err(), "{label}: a changed root must be rejected");
        units += m.units - base;
        n_perms += perms(o);
        script += m.script;
        transient += m.transient;
    }
    let k = openings.len();
    format!(
        "{label}: {k} openings, per opening units={} perms={:.1} units_per_perm={} script_bytes={} transient_mass={}",
        units / k as u64,
        n_perms as f64 / k as f64,
        units / n_perms as u64,
        script / k,
        transient / k as u64
    )
}

#[test]
fn proto_parts() {
    let mut lines = vec![];
    if let Ok(path) = std::env::var("R0_DUMP") {
        let d: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        let openings: Vec<Opening> = d["opens"]
            .as_array()
            .unwrap()
            .iter()
            .map(|o| {
                let sib: Vec<Vec<u32>> = o["sib"].as_array().unwrap().iter().map(nums).collect();
                Opening {
                    index: o["idx"].as_u64().unwrap(),
                    leaf: words(&nums(&o["leaf"])),
                    depth: sib.len(),
                    siblings: words(&sib.concat()),
                    root: words(&nums(&o["node"])),
                }
            })
            .collect();
        let pre = define(BB, Some(&risc0_params()));
        let perms = |o: &Opening| (o.leaf.len() / 4).div_ceil(16).max(1) + o.depth;
        lines.push(measure("RISC Zero Merkle openings, Poseidon2 tag 6", &pre, &openings, 6, &perms));
    }
    if let Ok(path) = std::env::var("SP1_DUMP") {
        let d: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        let params = sp1_params(&d);
        let mut s = define(KB, Some(&params));
        push(&mut s, &words(&(0..16).collect::<Vec<u32>>()));
        s.push(OpPoseidon2);
        push(&mut s, &words(&nums(&d["perm_test_out"])));
        s.push(OpEqual);
        assert!(run(&s, &[]).is_ok(), "SP1's permutation test vector");
        let mut openings = vec![];
        for e in d["stash"].as_array().unwrap().iter().filter(|e| e["name"] == "merkle opening") {
            let v = e["value"].as_str().unwrap();
            let after = |k: &str| &v[v.find(k).unwrap() + k.len()..];
            let list = |t: &str| -> Vec<u32> {
                t[..t.find(']').unwrap()].trim_start_matches('[').split(',').filter(|x| !x.trim().is_empty()).map(|x| x.trim().parse().unwrap()).collect()
            };
            let index: u64 = after("index=").split(|c: char| !c.is_ascii_digit()).next().unwrap().parse().unwrap();
            let path: Vec<Vec<u32>> = after("path=")[1..].split('[').skip(1).map(list).collect();
            openings.push((
                e["phase"].as_str().unwrap().to_string(),
                Opening {
                    index,
                    leaf: words(&list(after("leaf="))),
                    depth: path.len(),
                    siblings: words(&path.concat()),
                    root: words(&list(after("root="))),
                },
            ));
        }
        let pre = define(KB, Some(&params));
        let perms = |o: &Opening| (o.leaf.len() / 4).div_ceil(8) + o.depth;
        for phase in ["basefold: Merkle, input openings", "basefold: Merkle, fold openings"] {
            let these: Vec<Opening> = openings.iter().filter(|(p, _)| p == phase).map(|(_, o)| clone(o)).collect();
            if !these.is_empty() {
                lines.push(measure(&format!("SP1 {phase}, Poseidon2 tag 5"), &pre, &these, 5, &perms));
            }
        }
    }
    if let Ok(path) = std::env::var("LEANVM_OPENINGS") {
        let j: Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for (li, lv) in j["openings"].as_array().unwrap().iter().enumerate() {
            let openings: Vec<Opening> = lv
                .as_array()
                .unwrap()
                .iter()
                .map(|q| {
                    let sib: Vec<Vec<u8>> = q["siblings"].as_array().unwrap().iter().map(|s| unhex(s.as_str().unwrap())).collect();
                    Opening {
                        index: q["index"].as_u64().unwrap(),
                        leaf: unhex(q["leaf"].as_str().unwrap()),
                        depth: sib.len(),
                        siblings: sib.concat(),
                        root: unhex(q["root"].as_str().unwrap()),
                    }
                })
                .collect();
            let perms = |o: &Opening| (o.leaf.len() + 1).div_ceil(136) + o.depth;
            lines.push(measure(&format!("leanVM Merkle openings, level {li}, Keccak-256 tag 4"), &[], &openings, 4, &perms));
        }
    }
    for l in &lines {
        println!("{l}");
    }
    if let Ok(path) = std::env::var("PROTO_RESULTS") {
        std::fs::write(path, lines.join("\n") + "\n").unwrap();
    }
}

fn clone(o: &Opening) -> Opening {
    Opening { index: o.index, leaf: o.leaf.clone(), siblings: o.siblings.clone(), depth: o.depth, root: o.root.clone() }
}
