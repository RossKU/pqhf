//! Kaspa opcode benchmark: proves one leaf aggregate of leanXMSS signatures, then runs leanVM's
//! own verifier on it with the operation counters of the patched `verifier` crate, checks that
//! tampered proofs fail, and writes the counts and the Merkle openings the verifier read.
//!   cargo run --release -p leanvm-bench --example kaspa_count -- <n_xmss> <log_inv_rate> <out dir>
use aggregation::{OutputClaims, aggregate, signers_cache};
use std::fmt::Write as _;

fn hex(b: &[u8]) -> String {
    b.iter().fold(String::new(), |mut s, x| {
        let _ = write!(s, "{x:02x}");
        s
    })
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let n: usize = args[1].parse().unwrap();
    let rate: usize = args[2].parse().unwrap();
    let out = std::path::PathBuf::from(&args[3]);
    std::fs::create_dir_all(&out).unwrap();
    let signers = signers_cache::get_signers(n)[..n].to_vec();
    let (claims, sig, _) =
        aggregate(&[], signers, vec![], None, OutputClaims::All, rate).expect("leaf aggregates");
    let bytes = sig.to_bytes();
    std::fs::write(out.join("aggregate.bin"), &bytes).unwrap();

    // The verifier's own run, counted, and the values a few routines read and computed.
    let _ = verifier::rec::take();
    assert!(sig.verify(&claims), "the aggregate verifies");
    let counts = verifier::count::take();
    let records = verifier::rec::take();
    let (summary, public_input, proof) = verifier::last_verified().expect("a verified proof");
    std::fs::write(out.join("proof.bin"), &proof).unwrap();

    // Tampered: one byte of the proof (front: a scalar; back: a Merkle sibling) or of the claim.
    for at in [100usize, bytes.len() / 2, bytes.len() - 1] {
        let mut bad = bytes.clone();
        bad[at] ^= 1;
        let rejected = match aggregation::AggregateProof::from_bytes(&bad) {
            Some(p) => !p.verify(&claims),
            None => true,
        };
        assert!(rejected, "a proof with byte {at} changed must be rejected");
    }
    let mut other = claims.clone();
    other.lean_xmss.pop();
    assert!(!sig.verify(&other), "other claims must be rejected");

    // Counts as text, and the openings as JSON (words in hex, the root rebuilt by the verifier's hashes).
    let mut text = format!(
        "leanVM verify_execution: {n} leanXMSS signatures, log_inv_rate {rate}, aggregate {} bytes, VM proof {} bytes, log_memory {}, scalars read {}\n",
        bytes.len(),
        proof.len(),
        summary.log_memory,
        summary.read.scalars.len()
    );
    for ((phase, site, kind), c) in &counts {
        let _ = writeln!(text, "COUNT {phase:24} | {site:24} | {kind:10} | {c}");
    }
    std::fs::write(out.join("leanvm-counts.txt"), &text).unwrap();
    print!("{text}");
    let mut js = String::from("{\"public_input\":\"");
    js += &hex(&public_input);
    js += "\",\"openings\":[";
    for (li, level) in summary.read.openings.iter().enumerate() {
        if li > 0 {
            js += ",";
        }
        js += "[";
        for (qi, path) in level.iter().enumerate() {
            let mut node = verifier::hash_leaf(&path.leaf);
            for (k, s) in path.siblings.iter().enumerate() {
                node = if path.leaf_index >> k & 1 == 0 {
                    verifier::hash_pair(&node.0, s)
                } else {
                    verifier::hash_pair(s, &node.0)
                };
            }
            if qi > 0 {
                js += ",";
            }
            let leaf: Vec<u8> = path.leaf.iter().flat_map(|w| w.to_bytes()).collect();
            let sibs: Vec<String> = path.siblings.iter().map(|s| format!("\"{}\"", hex(s))).collect();
            let _ = write!(
                js,
                "{{\"index\":{},\"leaf\":\"{}\",\"siblings\":[{}],\"root\":\"{}\"}}",
                path.leaf_index,
                hex(&leaf),
                sibs.join(","),
                hex(&node.0)
            );
        }
        js += "]";
    }
    js += "]}";
    std::fs::write(out.join("leanvm-openings.json"), js).unwrap();
    let values: Vec<String> = records.iter().map(|(k, v)| format!("\"{k}\":{v}")).collect();
    std::fs::write(out.join("leanvm-values.json"), format!("{{{}}}\n", values.join(",\n"))).unwrap();
    eprintln!("wrote {}", out.display());
}
