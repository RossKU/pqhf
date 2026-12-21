#!/usr/bin/env bash
# Reruns the leanVM benchmark. Step 1 needs Linux (WSL on Windows: jemalloc) and Rust
# stable >= 1.95; step 2 runs where the rusty-kaspa checkout builds.
#   LEANVM  leanMultisig checkout (default ~/bench-work/leanvm), reset to the pinned commit
#   RK      rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes)
#   STEP    1, 2 or all (default all)
#   RATES   the rate exponents R (rate 1/2^R) step 1 proves at (default 1 2 3 4; all are 128 proven bits)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results"
LEANVM=${LEANVM:-$HOME/bench-work/leanvm}
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
STEP=${STEP:-all}
RATES=${RATES:-1 2 3 4}
COMMIT=5693a0f899bf77f02e59c567e88c8ac22302555a

if [ "$STEP" = 1 ] || [ "$STEP" = all ]; then
  # 1. leanVM's own verifier on a real aggregate of 1,300 leanXMSS signatures, with counters and
  #    value records, at each rate.
  [ -d "$LEANVM" ] || git clone https://github.com/leanEthereum/leanMultisig "$LEANVM"
  (cd "$LEANVM" && git checkout -q "$COMMIT" && git checkout -q -- crates/verifier \
    && git apply "$here/patches/verifier-counters.patch" \
    && mkdir -p bench/examples && cp "$here/kaspa_count.rs" bench/examples/ \
    && cargo +stable build --release -p leanvm-bench --example kaspa_count)
  for r in $RATES; do
    mkdir -p "$out/rate$r"
    (cd "$LEANVM" && /usr/bin/time -f "%e s %M KB" -o "$out/rate$r/run.txt" \
      ./target/release/examples/kaspa_count 1300 "$r" "$out/rate$r")
    rm -f "$out/rate$r/aggregate.bin" "$out/rate$r/proof.bin"
  done
fi
if [ "$STEP" = 2 ] || [ "$STEP" = all ]; then
  # 2. Keccak-256 openings and the field parts as Kaspa scripts on the rate-1/16 values, then the estimate.
  cp "$here/../common/bench_common.rs" "$here/kaspa/leanvm_parts.rs" "$here/kaspa/leanvm_field.rs" "$RK/crypto/txscript/tests/"
  (cd "$RK" && LEANVM_OPENINGS="$out/rate4/leanvm-openings.json" LEANVM_RESULTS="$out/leanvm-parts.txt" \
    cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test leanvm_parts -- --nocapture --test-threads 1 \
    && LEANVM_VALUES="$out/rate4/leanvm-values.json" LEANVM_RESULTS="$out/leanvm-field.txt" \
    cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test leanvm_field -- --nocapture --test-threads 1)
  rm "$RK/crypto/txscript/tests/leanvm_parts.rs" "$RK/crypto/txscript/tests/leanvm_field.rs" "$RK/crypto/txscript/tests/bench_common.rs"
  python3 "$here/soundness_leanvm.py" | tee "$out/soundness.txt"
  python3 "$here/summarize.py" | tee "$out/summary.txt"
fi
