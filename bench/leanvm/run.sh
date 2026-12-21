#!/usr/bin/env bash
# Reruns the leanVM benchmark. Step 1 needs Linux (WSL on Windows: jemalloc) and Rust
# stable >= 1.95; step 2 runs where the rusty-kaspa checkout builds.
#   LEANVM  leanMultisig checkout (default ~/bench-work/leanvm), reset to the pinned commit
#   RK      rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes)
#   STEP    1, 2 or all (default all)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results"
LEANVM=${LEANVM:-$HOME/bench-work/leanvm}
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
STEP=${STEP:-all}
COMMIT=5693a0f899bf77f02e59c567e88c8ac22302555a

if [ "$STEP" = 1 ] || [ "$STEP" = all ]; then
  # 1. leanVM's own verifier on a real aggregate of 1,300 leanXMSS signatures, with counters.
  [ -d "$LEANVM" ] || git clone https://github.com/leanEthereum/leanMultisig "$LEANVM"
  (cd "$LEANVM" && git checkout -q "$COMMIT" && git checkout -q -- crates/verifier \
    && git apply "$here/patches/verifier-counters.patch" \
    && mkdir -p bench/examples && cp "$here/kaspa_count.rs" bench/examples/ \
    && cargo +stable run --release -p leanvm-bench --example kaspa_count -- 1300 2 "$out")
  rm -f "$out/aggregate.bin" "$out/proof.bin"
fi
if [ "$STEP" = 2 ] || [ "$STEP" = all ]; then
  # 2. Keccak-256 openings as Kaspa scripts on those values, then the estimate.
  cp "$here/../common/bench_common.rs" "$here/kaspa/leanvm_parts.rs" "$RK/crypto/txscript/tests/"
  (cd "$RK" && LEANVM_OPENINGS="$out/leanvm-openings.json" LEANVM_RESULTS="$out/leanvm-parts.txt" \
    cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test leanvm_parts -- --nocapture --test-threads 1)
  rm "$RK/crypto/txscript/tests/leanvm_parts.rs" "$RK/crypto/txscript/tests/bench_common.rs"
  python3 "$here/summarize.py" | tee "$out/summary.txt"
fi
