//! Kaspa opcode benchmark: proves a batch of BLAKE3 compressions with Flock, with SHA-256
//! Merkle trees and a SHA-256 Fiat-Shamir transcript (Flock's own options; every hash of
//! its verifier is then a plain SHA-256 that OpSHA256 computes), runs Flock's own verifier
//! with the benchmark's counters and phase marks, checks that tampered proofs fail, and
//! writes the counts, the parameters and the values the Kaspa scripts read.
//!   cargo run --release -p flock-prover --example kaspa_count --features mul-count,hash-count \
//!     -- <compressions> <fast|slim> <out dir>
use std::{array::from_fn, fmt::Write as _};

use flock_core::{
    field::gf2_128::op_count,
    pcs::ligerito::LigeritoProfile,
    test_rng::Rng,
    verifier::bench_marks,
};
use flock_prover::{
    challenger::{FsChallenger, fs_count},
    init_perf_thread_pool,
    merkle::{HashKind, hash_count},
    r1cs_hashes::blake3::{Blake3Setup, Compression},
};

const DOMAIN: &[u8] = b"kaspa-opcode-benchmark";
const NAMES: [&str; 19] = [
    "muls", "invs", "squares", "unreduced", "reduces", "F256 muls", "F256xF128", "adds", "F8 muls", "F8 invs", "phi8",
    "leaf calls", "leaf compr", "pair calls", "squeezes", "sq bytes", "pow", "sha calls", "sha bytes",
];

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let k: usize = args[1].parse().unwrap();
    let profile = match args[2].as_str() {
        "fast" => LigeritoProfile::Fast,
        "slim" => LigeritoProfile::Slim,
        p => panic!("profile {p}"),
    };
    let out = std::path::PathBuf::from(&args[3]);
    std::fs::create_dir_all(&out).unwrap();
    let _ = init_perf_thread_pool();
    let mut setup = Blake3Setup::with_profile(k, profile);
    setup.pcs_params.merkle_hash = HashKind::Sha256;
    let mut rng = Rng::new(0x4b41_5350);
    let blocks: Vec<Compression> = (0..k)
        .map(|_| {
            let cv: [u32; 8] = from_fn(|_| rng.next_u32());
            let m: [u32; 16] = from_fn(|_| rng.next_u32());
            (cv, m, rng.next_u32() as u64, 64u32, 11u32)
        })
        .collect();
    let t = std::time::Instant::now();
    let mut ch = FsChallenger::with_hash(DOMAIN, HashKind::Sha256);
    let (proof, commitment, _) = setup.prove_fast(&blocks, &mut ch);
    let prove_time = t.elapsed();
    let bytes = bincode::serialize(&proof).unwrap();
    let cbytes = bincode::serialize(&commitment).unwrap();

    // Flock's verifier, counted.
    op_count::reset();
    op_count::reset_extra();
    hash_count::reset();
    fs_count::reset();
    bench_marks::MARKS.lock().unwrap().clear();
    bench_marks::RECORDS.lock().unwrap().clear();
    op_count::ON.store(true, std::sync::atomic::Ordering::Relaxed);
    fs_count::ON.store(true, std::sync::atomic::Ordering::Relaxed);
    let mut chv = FsChallenger::with_hash(DOMAIN, HashKind::Sha256);
    bench_marks::mark("start");
    let t = std::time::Instant::now();
    setup.verify(&commitment, &proof, &mut chv).expect("the proof verifies");
    let took = t.elapsed();
    bench_marks::mark("end");
    op_count::ON.store(false, std::sync::atomic::Ordering::Relaxed);
    fs_count::ON.store(false, std::sync::atomic::Ordering::Relaxed);
    let marks = bench_marks::MARKS.lock().unwrap().clone();
    let records = bench_marks::RECORDS.lock().unwrap().clone();
    let inv_inputs = op_count::INV_INPUTS.lock().unwrap().clone();
    let squeezes = fs_count::SQUEEZE_LOG.lock().unwrap().clone();
    let pow_bits = fs_count::POW_BITS.lock().unwrap().clone();

    // Tampered proofs must fail (or not even decode).
    let mut rejected = 0;
    for j in 1..=8usize {
        let at = bytes.len() * j / 9;
        let mut bad = bytes.clone();
        bad[at] ^= 1;
        let ok = match bincode::deserialize(&bad) {
            Ok(p) => setup.verify(&commitment, &p, &mut FsChallenger::with_hash(DOMAIN, HashKind::Sha256)).is_ok(),
            Err(_) => false,
        };
        assert!(!ok, "a proof with byte {at} changed must be rejected");
        rejected += 1;
    }

    let cfg = setup.pcs_params.ligerito_verifier_config().expect("Ligerito verifier config");
    let mut text = format!(
        "Flock BLAKE3 batch: {k} compressions, profile {profile:?}, SHA-256 Merkle trees and transcript; proof {} bytes (bincode) + commitment {} bytes; proved in {prove_time:?}, verified in {took:?}; {rejected} proofs with one byte changed are rejected\n",
        bytes.len(),
        cbytes.len()
    );
    let _ = writeln!(
        text,
        "PCS: m {} (2^m witness bits), rate 1/2^{}, batch 2^{}, lanes {:?}",
        setup.pcs_params.m, setup.pcs_params.log_inv_rate, setup.pcs_params.log_batch_size, setup.pcs_params.num_lanes
    );
    let _ = writeln!(
        text,
        "Ligerito: initial_k {}, recursive_ks {:?}, log_inv_rates {:?}, queries {:?}, query PoW {:?}, claim batch PoW {:?}, consistency batch PoW {:?}, fold PoW {:?}, OOD samples {:?}, msg cols {} {:?}",
        cfg.initial_k,
        cfg.recursive_ks,
        cfg.log_inv_rates,
        cfg.queries,
        cfg.grinding_bits,
        cfg.claim_batch_grinding_bits,
        cfg.consistency_batch_grinding_bits,
        cfg.fold_grinding_bits,
        cfg.ood_samples,
        cfg.initial_log_msg_cols,
        cfg.recursive_log_msg_cols
    );
    let extra: u32 = std::env::var("FLOCK_EXTRA_POW_BITS").ok().and_then(|v| v.parse().ok()).unwrap_or(0);
    let mut hist = std::collections::BTreeMap::new();
    for b in &pow_bits {
        *hist.entry(*b).or_insert(0usize) += 1;
    }
    let _ = writeln!(
        text,
        "PoW sites verified: {} (Flock's base bits -> count; 100+z means a target with z leading zero bits): {hist:?}; extra bits at every site: {extra}",
        pow_bits.len()
    );
    let _ = writeln!(text, "opening grinding {:?}", setup.pcs_params.opening_grinding());
    let _ = writeln!(text, "zerocheck grinding {:?}", setup.pcs_params.zerocheck_grinding());
    let _ = writeln!(text, "lincheck grinding {:?}", setup.pcs_params.lincheck_grinding());
    let _ = write!(text, "{:52}", "phase");
    for n in NAMES {
        let _ = write!(text, " {:>10}", n.replace(' ', "_"));
    }
    let _ = writeln!(text);
    let mut prev = marks[0].1.clone();
    for (name, c) in &marks[1..] {
        let _ = write!(text, "{:52}", name.replace(' ', "_"));
        for i in 0..NAMES.len() {
            let mut d = c[i] - prev[i];
            if i == 0 {
                // inversion internals are not separate products
                d -= (c[1] - prev[1]) * op_count::MULS_PER_INV;
            }
            let _ = write!(text, " {d:>10}");
        }
        let _ = writeln!(text);
        prev = c.clone();
    }
    std::fs::write(out.join(format!("flock-counts-{k}-{}-x{extra}.txt", args[2])), &text).unwrap();
    print!("{text}");

    // The values the scripts read: name and hex per line.
    let mut dump = String::new();
    for (name, b) in &records {
        let _ = writeln!(dump, "{}\t{}", name, hex(b));
    }
    let inv: Vec<u8> = inv_inputs.iter().flat_map(|(lo, hi)| lo.to_le_bytes().into_iter().chain(hi.to_le_bytes())).collect();
    let _ = writeln!(dump, "inversion inputs\t{}", hex(&inv));
    let lens: Vec<u8> = squeezes
        .iter()
        .flat_map(|(p, o)| (p.len() as u64).to_le_bytes().into_iter().chain((o.len() as u64).to_le_bytes()))
        .collect();
    let _ = writeln!(dump, "squeeze prefix and output lengths\t{}", hex(&lens));
    for (i, (p, o)) in squeezes.iter().take(4).enumerate() {
        let _ = writeln!(dump, "squeeze {i} prefix\t{}", hex(p));
        let _ = writeln!(dump, "squeeze {i} output\t{}", hex(o));
    }
    if let Some((i, (p, o))) = squeezes.iter().enumerate().max_by_key(|(_, (_, o))| o.len()) {
        let _ = writeln!(dump, "largest squeeze index\t{}", hex(&(i as u64).to_le_bytes()));
        let _ = writeln!(dump, "largest squeeze prefix\t{}", hex(p));
        let _ = writeln!(dump, "largest squeeze output\t{}", hex(o));
    }
    std::fs::write(out.join(format!("flock-dump-{k}-{}-x{extra}.txt", args[2])), &dump).unwrap();
}
