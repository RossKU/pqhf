//! Runs RISC Zero's STARK verifier (risc0-zkp 3.0.6 with the recursion circuit that
//! Kaspa's zk_precompiles used) on the real succinct seal, as `verify_integrity` in
//! rusty-kaspa's `zk_precompiles/risc0/rcpt.rs` does, and writes
//!   <out>/risc0-counts.txt  operation counts by verifier phase
//!   <out>/r0_dump.json      the verifier's values (canonical BabyBear), for the Kaspa scripts
//!
//! Usage: risc0-count <dir with succinct.*.hex> <out dir>

use std::{collections::BTreeMap, fmt::Write as _, fs, path::PathBuf};

use kaspa_r0_recursion_legacy::{control_id::ALLOWED_CONTROL_ROOT, poly_ext::DEF, CIRCUIT};
use risc0_core::{
    counters as ct,
    field::{
        baby_bear::{BabyBearElem, P},
        RootsOfUnity,
    },
};
use risc0_zkp::{
    adapter::{CircuitInfo, PolyExtStep, TapsProvider},
    core::{
        digest::Digest,
        hash::poseidon2::{Poseidon2HashSuite, M_INT_DIAG_HZN, ROUNDS_HALF_FULL, ROUNDS_PARTIAL, ROUND_CONSTANTS},
    },
    verify::VerificationError,
};
use serde_json::{json, Value};

fn hexfile(dir: &PathBuf, name: &str) -> Vec<u8> {
    let s = fs::read_to_string(dir.join(format!("succinct.{name}.hex"))).expect(name);
    hex::decode(s.trim()).expect(name)
}

fn canon(w: u32) -> u64 {
    BabyBearElem::new_raw(w).as_u32() as u64
}

fn run(seal: &[u32], control_id: Digest, index: u32, digests: &[Digest], claim: Digest) -> Result<(), VerificationError> {
    let suite = Poseidon2HashSuite::new_suite();
    let check_code = |_, cid: &Digest| -> Result<(), VerificationError> {
        let old = ct::set_phase(ct::CONTROL);
        let mut ok = *cid == control_id;
        let mut cur = *cid;
        let mut i = index;
        for sib in digests {
            cur = if i & 1 == 0 { *suite.hashfn.hash_pair(&cur, sib) } else { *suite.hashfn.hash_pair(sib, &cur) };
            i >>= 1;
        }
        ok &= cur == ALLOWED_CONTROL_ROOT;
        ct::set_phase(old);
        if ok {
            Ok(())
        } else {
            Err(VerificationError::ControlVerificationError { control_id: *cid })
        }
    };
    risc0_zkp::verify::verify(&CIRCUIT, &suite, seal, check_code)?;
    // As rcpt.rs: the globals hold the control root (even words of the first 16) and
    // the claim digest as 16 half-words.
    let out = &seal[..kaspa_r0_recursion_legacy::CircuitImpl::OUTPUT_SIZE];
    let words: Vec<u32> = out.iter().map(|w| BabyBearElem::new_raw(*w).as_u32()).collect();
    let root: Vec<u32> = words[..16].iter().step_by(2).copied().collect();
    if root != ALLOWED_CONTROL_ROOT.as_words() {
        return Err(VerificationError::ControlVerificationError { control_id: ALLOWED_CONTROL_ROOT });
    }
    let halves = &words[16..32];
    let claim_words: Vec<u32> = (0..8).map(|i| halves[2 * i] | (halves[2 * i + 1] << 16)).collect();
    if claim_words != claim.as_words() {
        return Err(VerificationError::JournalDigestMismatch);
    }
    Ok(())
}

fn nums(rest: &str) -> Vec<u64> {
    rest.split_whitespace().map(|t| canon(t.parse::<u32>().expect("word"))).collect()
}

/// Splits "key a b c key2 d e" into the numbers following each named key.
fn fields(line: &str, keys: &[&str]) -> BTreeMap<String, Vec<String>> {
    let mut out: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut cur = String::from("_");
    let mut n = 0usize;
    for t in line.split_whitespace() {
        let name = t.trim_end_matches(|c: char| c.is_ascii_digit());
        if keys.contains(&t) || (keys.contains(&name) && !name.is_empty() && t.parse::<u64>().is_err()) {
            cur = if keys.contains(&t) { t.to_string() } else { name.to_string() };
            if cur == "row" {
                cur = format!("row{n}");
                n += 1;
            }
            out.entry(cur.clone()).or_default();
        } else {
            out.entry(cur.clone()).or_default().push(t.to_string());
        }
    }
    out
}

fn w2c(v: &[String]) -> Vec<u64> {
    v.iter().map(|t| canon(t.parse::<u32>().unwrap())).collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let data = PathBuf::from(args.get(1).expect("usage: risc0-count <data dir> <out dir>"));
    let out_dir = PathBuf::from(args.get(2).map(String::as_str).unwrap_or("out"));
    fs::create_dir_all(&out_dir).unwrap();

    let seal_bytes = hexfile(&data, "seal");
    let seal: Vec<u32> = seal_bytes.chunks(4).map(|c| u32::from_le_bytes(c.try_into().unwrap())).collect();
    let control_id = Digest::try_from(hexfile(&data, "control_id").as_slice()).unwrap();
    let claim = Digest::try_from(hexfile(&data, "claim").as_slice()).unwrap();
    let index = u32::from_le_bytes(hexfile(&data, "control_index").try_into().unwrap());
    let digests: Vec<Digest> = hexfile(&data, "control_digests").chunks(32).map(|c| Digest::try_from(c).unwrap()).collect();
    assert_eq!(hexfile(&data, "hashfn"), vec![1], "Poseidon2 receipt expected");

    ct::reset();
    let t = std::time::Instant::now();
    let res = run(&seal, control_id, index, &digests, claim);
    let elapsed = t.elapsed();
    let counts = ct::snapshot();
    let dump = ct::take_dump();
    assert!(res.is_ok(), "the real seal must verify: {res:?}");

    // Tampered seals must be rejected (one word changed in the middle and near the end,
    // the claim changed).
    let mut rejected = vec![];
    for at in [seal.len() / 2, seal.len() - 40] {
        let mut bad = seal.clone();
        bad[at] = (bad[at] + 1) % P;
        rejected.push((format!("seal word {at} changed"), run(&bad, control_id, index, &digests, claim).is_err()));
    }
    let mut bad_claim = claim;
    bad_claim.as_mut_words()[0] ^= 1;
    rejected.push(("claim changed".into(), run(&seal, control_id, index, &digests, bad_claim).is_err()));
    ct::take_dump();

    // ---- counts ----
    let mut txt = String::new();
    writeln!(txt, "RISC Zero succinct receipt (recursion circuit, Poseidon2), seal {} bytes", seal_bytes.len()).unwrap();
    writeln!(txt, "risc0-zkp 3.0.6, risc0-core 3.0.2, kaspa-r0-recursion-legacy 0.1.0 (port of risc0-circuit-recursion 4.0.4)").unwrap();
    writeln!(txt, "verify: accepted; native time with counters {:.2} ms", elapsed.as_secs_f64() * 1e3).unwrap();
    for (what, ok) in &rejected {
        writeln!(txt, "tampered ({what}): {}", if *ok { "rejected" } else { "ACCEPTED (bad)" }).unwrap();
    }
    writeln!(txt).unwrap();
    let mut totals = [0u64; ct::KINDS];
    for (p, row) in counts.iter().enumerate() {
        if row.iter().all(|c| *c == 0) {
            continue;
        }
        writeln!(txt, "[{}]", ct::PHASE_NAMES[p]).unwrap();
        for (k, c) in row.iter().enumerate() {
            if *c > 0 {
                writeln!(txt, "  {:28} {c}", ct::KIND_NAMES[k]).unwrap();
                totals[k] += c;
            }
        }
    }
    writeln!(txt, "[total]").unwrap();
    for (k, c) in totals.iter().enumerate() {
        if *c > 0 {
            writeln!(txt, "  {:28} {c}", ct::KIND_NAMES[k]).unwrap();
        }
    }
    fs::write(out_dir.join("risc0-counts.txt"), &txt).unwrap();
    print!("{txt}");

    // ---- dump ----
    let mut j = serde_json::Map::new();
    let mut trees = vec![];
    let mut opens = vec![];
    let mut queries = vec![];
    let mut folds = vec![];
    let mut fri_mix = vec![];
    let mut finals = vec![];
    for line in &dump {
        let (key, rest) = line.split_once(' ').unwrap_or((line.as_str(), ""));
        match key {
            "tree" => {
                let v: Vec<u64> = rest.split_whitespace().filter_map(|t| t.parse().ok()).collect();
                trees.push(json!({"id": v[0], "rows": v[1], "cols": v[2], "top": v[3]}));
            }
            "root" => {
                let v: Vec<&str> = rest.split_whitespace().collect();
                let id: usize = v[0].parse().unwrap();
                let root: Vec<u64> = v[1..].iter().map(|t| canon(t.parse().unwrap())).collect();
                trees[id]["root"] = json!(root);
            }
            "open" => {
                let f = fields(rest, &["leaf", "leafhash", "sib", "node"]);
                let head = &f["_"];
                let sib = w2c(&f["sib"]);
                opens.push(json!({
                    "tree": head[0].parse::<u64>().unwrap(),
                    "idx": head[1].parse::<u64>().unwrap(),
                    "leaf": w2c(&f["leaf"]),
                    "leafhash": w2c(&f["leafhash"]),
                    "sib": sib.chunks(8).collect::<Vec<_>>(),
                    "node": w2c(&f["node"]),
                }));
            }
            "query" => {
                let f = fields(rest, &["x", "row", "check", "deep"]);
                let rows: Vec<Vec<u64>> = (0..3).map(|i| w2c(&f[&format!("row{i}")])).collect();
                queries.push(json!({
                    "idx": f["_"][0].parse::<u64>().unwrap(),
                    "x": w2c(&f["x"])[0],
                    "rows": rows,
                    "check": w2c(&f["check"]),
                    "deep": w2c(&f["deep"]),
                }));
            }
            "fold" => {
                let f = fields(rest, &["domain", "pos", "quot", "group", "goal_in", "data", "inv_wk", "goal_out"]);
                let n = |k: &str| f[k][0].parse::<u64>().unwrap();
                folds.push(json!({
                    "domain": n("domain"), "pos": n("pos"), "quot": n("quot"), "group": n("group"),
                    "goal_in": w2c(&f["goal_in"]), "data": w2c(&f["data"]),
                    "inv_wk": w2c(&f["inv_wk"])[0], "goal_out": w2c(&f["goal_out"]),
                }));
            }
            "fri_mix" => {
                let f = fields(rest, &["domain"]);
                let d = &f["domain"];
                fri_mix.push(json!({"domain": d[0].parse::<u64>().unwrap(), "mix": w2c(&d[1..])}));
            }
            "final" => {
                let f = fields(rest, &["pos", "x", "fx"]);
                finals.push(json!({"pos": f["pos"][0].parse::<u64>().unwrap(), "x": w2c(&f["x"])[0], "fx": w2c(&f["fx"])}));
            }
            "final_coeffs" => {
                let v: Vec<&str> = rest.split_whitespace().collect();
                j.insert("final_degree".into(), json!(v[1].parse::<u64>().unwrap()));
                j.insert("final_coeffs".into(), json!(v[2..].iter().map(|t| canon(t.parse().unwrap())).collect::<Vec<_>>()));
            }
            "po2" => {
                j.insert("po2".into(), json!(rest.trim().parse::<u64>().unwrap()));
            }
            _ => {
                j.insert(key.to_string(), json!(nums(rest)));
            }
        }
    }
    j.insert("trees".into(), json!(trees));
    j.insert("opens".into(), json!(opens));
    j.insert("queries".into(), json!(queries));
    j.insert("folds".into(), json!(folds));
    j.insert("fri_mix".into(), json!(fri_mix));
    j.insert("finals".into(), json!(finals));

    let taps = CIRCUIT.get_taps();
    let regs: Vec<Value> = taps
        .regs()
        .map(|r| {
            json!({"group": r.group(), "offset": r.offset(), "combo": r.combo_id(), "size": r.size(),
                   "backs": (0..r.size()).map(|i| r.back(i)).collect::<Vec<_>>()})
        })
        .collect();
    let combos: Vec<Vec<u16>> = (0..taps.combos_size()).map(|i| taps.get_combo(i).slice().to_vec()).collect();
    j.insert(
        "taps".into(),
        json!({"regs": regs, "combo_begin": taps.combo_begin, "combos": combos, "tot_combo_backs": taps.tot_combo_backs,
               "group_sizes": (0..taps.num_groups()).map(|g| taps.group_size(g)).collect::<Vec<_>>(),
               "group_names": (0..taps.num_groups()).map(|g| taps.group_name(g).to_string()).collect::<Vec<_>>()}),
    );
    let steps: Vec<Value> = DEF
        .block
        .iter()
        .map(|s| match s {
            PolyExtStep::Const(c) => json!(["Const", c]),
            PolyExtStep::ConstExt(a, b, c, d) => json!(["ConstExt", a, b, c, d]),
            PolyExtStep::Get(t) => json!(["Get", t]),
            PolyExtStep::GetGlobal(a, o) => json!(["GetGlobal", a, o]),
            PolyExtStep::Add(a, b) => json!(["Add", a, b]),
            PolyExtStep::Sub(a, b) => json!(["Sub", a, b]),
            PolyExtStep::Mul(a, b) => json!(["Mul", a, b]),
            PolyExtStep::True => json!(["True"]),
            PolyExtStep::AndEqz(a, b) => json!(["AndEqz", a, b]),
            PolyExtStep::AndCond(a, b, c) => json!(["AndCond", a, b, c]),
            other => panic!("unknown step {other:?}"),
        })
        .collect();
    j.insert("poly_ext".into(), json!({"ret": DEF.ret, "steps": steps}));
    j.insert(
        "poseidon2".into(),
        json!({
            "round_constants": ROUND_CONSTANTS.iter().map(|e| e.as_u32()).collect::<Vec<_>>(),
            "m_int_diag": M_INT_DIAG_HZN.iter().map(|e| e.as_u32()).collect::<Vec<_>>(),
            "rounds_half_full": ROUNDS_HALF_FULL, "rounds_partial": ROUNDS_PARTIAL,
        }),
    );
    j.insert("rou_fwd".into(), json!(BabyBearElem::ROU_FWD.iter().map(|e| e.as_u32()).collect::<Vec<_>>()));
    j.insert("rou_rev".into(), json!(BabyBearElem::ROU_REV.iter().map(|e| e.as_u32()).collect::<Vec<_>>()));
    fs::write(out_dir.join("r0_dump.json"), serde_json::to_string(&Value::Object(j)).unwrap()).unwrap();
    println!("wrote {}", out_dir.display());
}
