#!/usr/bin/env bash
# Reruns the Flock benchmark. Step 1 needs Linux (WSL on Windows) and a recent stable Rust;
# step 2 runs where the rusty-kaspa checkout builds.
#   1. Proves 256 BLAKE3 compressions with Flock's own prover (m = 22, SHA-256 Merkle trees and
#      SHA-256 transcript) in the Slim profile (rate 1/4, the largest blowup its configs offer)
#      and in the default Fast profile (rate 1/2), runs Flock's own verifier with the counters
#      and phase marks of patches/kaspa-bench.patch, checks tampered proofs, and writes the
#      counts and the values the scripts read. (The patch also carries an extra-PoW knob,
#      FLOCK_EXTRA_POW_BITS, and m = 20 configs; both are unused here.)
#   2. The parts as Kaspa scripts on those values, then the whole-verifier estimate.
#   FLOCK  Flock checkout (default ~/pqhf-bench/flock), reset to the pinned commit
#   RK     rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes)
#   STEP   1, 2 or all (default all)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results"
FLOCK=${FLOCK:-$HOME/pqhf-bench/flock}
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
STEP=${STEP:-all}
COMMIT=d5050a6baaccec3270c0609dd74c9f8d75dd5f24
mkdir -p "$out"

if [ "$STEP" = 1 ] || [ "$STEP" = all ]; then
  [ -d "$FLOCK" ] || git clone https://github.com/succinctlabs/flock "$FLOCK"
  (cd "$FLOCK" && git checkout -q "$COMMIT" && git checkout -q -- crates \
    && git apply "$here/patches/kaspa-bench.patch" \
    && mkdir -p crates/flock-prover/examples && cp "$here/kaspa_count.rs" crates/flock-prover/examples/ \
    && cargo +stable build --release -p flock-prover --example kaspa_count --features mul-count,hash-count \
    && ./target/release/examples/kaspa_count 256 slim "$out"     && ./target/release/examples/kaspa_count 256 fast "$out")
  rm -f "$out"/flock-dump-256-fast-x0.txt
fi
if [ "$STEP" = 2 ] || [ "$STEP" = all ]; then
  cp "$here/../common/bench_common.rs" "$here/kaspa/flock_parts.rs" "$RK/crypto/txscript/tests/"
  (cd "$RK" && FLOCK_DUMP="$out/flock-dump-256-slim-x0.txt" FLOCK_RESULTS="$out/flock-parts.txt" \
    cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test flock_parts -- --nocapture --test-threads 1)
  rm "$RK/crypto/txscript/tests/flock_parts.rs" "$RK/crypto/txscript/tests/bench_common.rs"
  python3 "$here/summarize.py" | tee "$out/summary.txt"
fi
