//! Runs SP1's own compressed-proof verifier on a saved proof with the operation counters
//! of the instrumented Plonky3 crates, checks that tampered proofs fail, and writes the
//! counts by phase plus the values the Kaspa scripts need (JSON).
//!   count <proof dir> <out dir>
use slop_algebra::{bench_count as bc, AbstractField, PrimeField32};
use slop_koala_bear::{DiffusionMatrixKoalaBear, KoalaBear, my_kb_16_perm, KoalaBear_BEGIN_EXT_CONSTS, KoalaBear_END_EXT_CONSTS, KoalaBear_PARTIAL_CONSTS};
use slop_poseidon2::Poseidon2ExternalMatrixGeneral;
use slop_symmetric::Permutation;
use sp1_verifier::compressed::SP1CompressedVerifierRaw;
use std::fmt::Write as _;

fn u(x: KoalaBear) -> u32 {
    x.as_canonical_u32()
}

fn matrix(f: impl Fn(&mut [KoalaBear; 16])) -> Vec<Vec<u32>> {
    let cols: Vec<[KoalaBear; 16]> = (0..16)
        .map(|j| {
            let mut e = [KoalaBear::zero(); 16];
            e[j] = KoalaBear::one();
            f(&mut e);
            e
        })
        .collect();
    (0..16).map(|i| (0..16).map(|j| u(cols[j][i])).collect()).collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let dir = std::path::PathBuf::from(&args[1]);
    let out = std::path::PathBuf::from(&args[2]);
    std::fs::create_dir_all(&out).unwrap();
    let proof = std::fs::read(dir.join("proof.bin")).unwrap();
    let vk = std::fs::read(dir.join("vk_hash.bin")).unwrap();

    // SP1's verifier, counted.
    bc::reset();
    let t = std::time::Instant::now();
    SP1CompressedVerifierRaw::verify(&proof, &vk).expect("the proof verifies");
    let took = t.elapsed();
    bc::phase("end");
    let report = bc::report();
    let stash = bc::take_stash();

    // Tampered proofs and another program's key must fail.
    let mut rejected = 0;
    for k in 1..=8usize {
        let at = proof.len() * k / 9;
        let mut bad = proof.clone();
        bad[at] ^= 1;
        assert!(SP1CompressedVerifierRaw::verify(&bad, &vk).is_err(), "byte {at} changed must be rejected");
        rejected += 1;
    }
    let mut other = vk.clone();
    other[0] ^= 1;
    assert!(SP1CompressedVerifierRaw::verify(&proof, &other).is_err(), "another vk hash must be rejected");
    let _ = bc::take_stash();

    let mut text = format!(
        "SP1 compressed proof ({} bytes), SP1CompressedVerifierRaw::verify accepts it in {:?}; {} proofs with one byte changed and another vk hash are rejected\n",
        proof.len(),
        took,
        rejected
    );
    let _ = writeln!(text, "{:40} {}", "phase", bc::KINDS.map(|k| format!("{k:>10}")).join(" "));
    for (name, c) in &report {
        let _ = writeln!(text, "{:40} {}", name, c.map(|v| format!("{v:>10}")).join(" "));
    }
    let tot: Vec<u64> = (0..9).map(|k| report.iter().map(|r| r.1[k]).sum()).collect();
    let _ = writeln!(text, "{:40} {}", "total", tot.iter().map(|v| format!("{v:>10}")).collect::<Vec<_>>().join(" "));
    std::fs::write(out.join("sp1-counts.txt"), &text).unwrap();
    print!("{text}");

    // Poseidon2 (KoalaBear, width 16, x^3): linear layers as matrices, round constants, a test vector.
    let mext = matrix(|s| Poseidon2ExternalMatrixGeneral.permute_mut(s));
    let mint = matrix(|s| DiffusionMatrixKoalaBear.permute_mut(s));
    let begin: Vec<Vec<u32>> = KoalaBear_BEGIN_EXT_CONSTS.iter().map(|r| r.iter().map(|x| u(*x)).collect()).collect();
    let end: Vec<Vec<u32>> = KoalaBear_END_EXT_CONSTS.iter().map(|r| r.iter().map(|x| u(*x)).collect()).collect();
    let partial: Vec<u32> = KoalaBear_PARTIAL_CONSTS.iter().map(|x| u(*x)).collect();
    let input: [KoalaBear; 16] = std::array::from_fn(|i| KoalaBear::from_canonical_u32(i as u32));
    let output: Vec<u32> = my_kb_16_perm().permute(input).iter().map(|x| u(*x)).collect();

    let mut js = serde_json::Map::new();
    js.insert("mext".into(), serde_json::json!(mext));
    js.insert("mint".into(), serde_json::json!(mint));
    js.insert("rc_begin".into(), serde_json::json!(begin));
    js.insert("rc_end".into(), serde_json::json!(end));
    js.insert("rc_partial".into(), serde_json::json!(partial));
    js.insert("perm_test_out".into(), serde_json::json!(output));
    use slop_algebra::TwoAdicField;
    let gens: Vec<u32> = (0..=24).map(|b| u(KoalaBear::two_adic_generator(b))).collect();
    js.insert("two_adic_generators".into(), serde_json::json!(gens));
    let st: Vec<serde_json::Value> =
        stash.iter().map(|(p, n, v)| serde_json::json!({"phase": p, "name": n, "value": v})).collect();
    js.insert("stash".into(), serde_json::Value::Array(st));

    // The proof's sumchecks (coefficients, the point, claimed sum and evaluation), from the proof itself.
    let rp: sp1_verifier::SP1Proof = bincode::deserialize(&proof).unwrap();
    let sp1_verifier::SP1Proof::Compressed(rp) = rp else { panic!("compressed proof expected") };
    let z = &rp.proof.zerocheck_proof;
    let j = &rp.proof.evaluation_proof.sumcheck_proof;
    for (name, p) in [("zerocheck", z), ("jagged", j)] {
        js.insert(
            format!("sumcheck_{name}"),
            serde_json::json!({
                "polys": format!("{:?}", p.univariate_polys.iter().map(|q| q.coefficients.clone()).collect::<Vec<_>>()),
                "claimed_sum": format!("{:?}", p.claimed_sum),
                "point": format!("{:?}", p.point_and_eval.0.iter().copied().collect::<Vec<_>>()),
                "eval": format!("{:?}", p.point_and_eval.1),
            }),
        );
    }
    std::fs::write(out.join("sp1_dump.json"), serde_json::to_string(&js).unwrap()).unwrap();
    eprintln!("wrote {}", out.display());
}

