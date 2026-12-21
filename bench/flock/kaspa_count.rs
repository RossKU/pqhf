//! Kaspa opcode benchmark: proves a batch of BLAKE3 compressions with Flock (SHA-256 Merkle
//! trees, so that the openings are plain SHA-256), runs Flock's own verifier with its
//! operation counters and phase marks, checks that tampered proofs fail, and writes the
//! counts and one Merkle opening.
//!   cargo run --release -p flock-prover --example kaspa_count --features mul-count,hash-count -- <blocks> <out dir>
use std::{array::from_fn, fmt::Write as _};

use flock_core::{test_rng::Rng, verifier::bench_marks};
use flock_prover::{
    challenger::{FsChallenger, fs_count},
    field::gf2_128::op_count,
    init_perf_thread_pool,
    merkle::{HashKind, hash_count},
    r1cs_hashes::blake3::{Blake3Setup, Compression},
};

const DOMAIN: &[u8] = b"kaspa-opcode-benchmark";

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let k: usize = args[1].parse().unwrap();
    let out = std::path::PathBuf::from(&args[2]);
    std::fs::create_dir_all(&out).unwrap();
    let _ = init_perf_thread_pool();
    let mut setup = Blake3Setup::new(k);
    setup.pcs_params.merkle_hash = HashKind::Sha256;
    let mut rng = Rng::new(0x4b41_5350);
    let blocks: Vec<Compression> = (0..k)
        .map(|_| {
            let cv: [u32; 8] = from_fn(|_| rng.next_u32());
            let m: [u32; 16] = from_fn(|_| rng.next_u32());
            (cv, m, rng.next_u32() as u64, 64u32, 11u32)
        })
        .collect();
    let mut ch = FsChallenger::new(DOMAIN);
    let (proof, commitment, _) = setup.prove_fast(&blocks, &mut ch);
    let bytes = bincode::serialize(&proof).unwrap();
    let cbytes = bincode::serialize(&commitment).unwrap();

    // Flock's verifier, counted.
    op_count::reset();
    hash_count::reset();
    fs_count::reset();
    bench_marks::MARKS.lock().unwrap().clear();
    let t = std::time::Instant::now();
    let mut chv = FsChallenger::new(DOMAIN);
    setup.verify(&commitment, &proof, &mut chv).expect("the proof verifies");
    let took = t.elapsed();
    let marks = bench_marks::MARKS.lock().unwrap().clone();

    // Tampered proofs must fail (or not even decode).
    let mut rejected = 0;
    for j in 1..=8usize {
        let at = bytes.len() * j / 9;
        let mut bad = bytes.clone();
        bad[at] ^= 1;
        let ok = match bincode::deserialize(&bad) {
            Ok(p) => setup.verify(&commitment, &p, &mut FsChallenger::new(DOMAIN)).is_ok(),
            Err(_) => false,
        };
        assert!(!ok, "a proof with byte {at} changed must be rejected");
        rejected += 1;
    }

    let mut text = format!(
        "Flock BLAKE3 batch: {k} compressions, proof {} bytes (bincode) + commitment {} bytes, verified in {took:?}; {rejected} proofs with one byte changed are rejected\n",
        bytes.len(),
        cbytes.len()
    );
    let _ = writeln!(
        text,
        "{:40} {:>10} {:>8} {:>10} {:>12} {:>10} {:>9} {:>11} {:>6}",
        "phase", "F128 muls", "invs", "leaf hash", "leaf compr", "pair hash", "squeezes", "sq. bytes", "pow"
    );
    let mut prev = [0u64; 8];
    for (name, c) in &marks {
        let mut d = [0u64; 8];
        for i in 0..8 {
            d[i] = c[i] - prev[i];
        }
        // inversion internals (255 muls each) are not separate multiplications
        let muls = d[0] - d[1] * op_count::MULS_PER_INV;
        let _ = writeln!(
            text,
            "{:40} {:>10} {:>8} {:>10} {:>12} {:>10} {:>9} {:>11} {:>6}",
            name, muls, d[1], d[2], d[3], d[4], d[5], d[6], d[7]
        );
        prev = *c;
    }
    std::fs::write(out.join("flock-counts.txt"), &text).unwrap();
    print!("{text}");
    std::fs::write(out.join("proof.bin"), &bytes).unwrap();
}
