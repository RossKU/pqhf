#!/usr/bin/env bash
# Reruns the SP1 benchmark. Steps 1-2 need Linux (WSL on Windows), Rust stable and
# protoc; step 1 proves with the CPU prover (about 5 minutes and 16 GB on 32 threads).
#   SP1    SP1 checkout (default ~/bench-work/sp1), reset to the pinned commit
#   RK     rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes); step 3 copies two
#          test files into it and removes them after (point RK at a copy to keep it untouched)
#   STEP   1 (prove), 2 (count), 3 (Kaspa scripts and estimate) or all (default)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results"
SP1=${SP1:-$HOME/bench-work/sp1}
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
STEP=${STEP:-all}
COMMIT=78c8c10c2e359cb240ec3ee74da567766a480818
proof=${PROOF_DIR:-$HOME/bench-work/sp1-out}

if [ "$STEP" != 3 ]; then
  [ -d "$SP1" ] || git clone https://github.com/succinctlabs/sp1 "$SP1"
  (cd "$SP1" && git checkout -q "$COMMIT")
  SP1="$SP1" "$here/prepare.sh"
fi
if [ "$STEP" = 1 ] || [ "$STEP" = all ]; then
  # 1. A compressed proof of the prebuilt Fibonacci program (n = 1000), CPU prover.
  (cd "$SP1" && cargo +stable run --release -p kaspa-count --bin prove -- \
    sp1-gpu/crates/prover_components/programs/fibonacci/riscv64im-succinct-zkvm-elf 1000 "$proof")
fi
if [ "$STEP" = 2 ] || [ "$STEP" = all ]; then
  # 2. SP1's own verifier on it, with counters by phase; the values for the scripts.
  (cd "$SP1" && cargo +stable run --release -p kaspa-count --bin count -- "$proof" "$out")
fi
if [ "$STEP" = 3 ] || [ "$STEP" = all ]; then
  # 3. The parts as Kaspa scripts, both ways, both field encodings; then the estimate.
  cp "$here/../common/bench_common.rs" "$here/kaspa/sp1_parts.rs" "$RK/crypto/txscript/tests/"
  (cd "$RK" && SP1_DUMP="$out/sp1_dump.json" SP1_RESULTS="$out/sp1-parts.txt" SP1_FIELDS="$out/sp1-field-prices.txt" \
    cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test sp1_parts -- --nocapture --test-threads 1)
  rm "$RK/crypto/txscript/tests/sp1_parts.rs" "$RK/crypto/txscript/tests/bench_common.rs"
  python3 "$here/summarize.py" | tee "$out/summary.txt"
  python3 "$here/summarize128.py" | tee "$out/summary128.txt"
  python3 "$here/onetx.py" | tee "$out/onetx.txt"
fi
