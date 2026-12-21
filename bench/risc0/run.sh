#!/usr/bin/env bash
# Reruns the RISC Zero benchmark end to end.
#   RK         rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes);
#              default: ../../../rk-opcodes next to this repository
#   TOOLCHAIN  cargo toolchain for rusty-kaspa (needs Rust 1.95); default +1.95.0
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
out="$here/results"
mkdir -p "$out"

# 1. RISC Zero's own verifier on the real seal, with counters; writes the counts and
#    the verifier's values (r0_dump.json, not committed).
"$here/prepare.sh"
(cd "$here/count" && cargo run --release -- "$RK/crypto/txscript/src/zk_precompiles/tests/data" "$out")

# 2. The parts as Kaspa scripts, both ways, on those values.
cp "$here/kaspa/risc0_parts.rs" "$RK/crypto/txscript/tests/risc0_parts.rs"
(cd "$RK" && R0_DUMP="$out/r0_dump.json" R0_RESULTS="$out/risc0-parts.txt" R0_PROFILE="$out/risc0-profile.txt" \
  R0_FIELDS="$out/field-prices.txt" R0_REPRICE="$out/risc0-reprice.txt" R0_FIELD="$out/risc0-field.txt" cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test risc0_parts -- --nocapture --test-threads 1)
rm "$RK/crypto/txscript/tests/risc0_parts.rs"

# 3. The whole verifier from the parts; then the 7 opcodes at native parameters and at
#    128 proven bits (soundness128.py: the parameters, counted with ../../soundness.py).
python3 "$here/summarize.py" | tee "$out/summary.txt"
python3 "$here/soundness128.py" | tee "$out/soundness-128.txt"
python3 "$here/summarize128.py" | tee "$out/summary-128.txt"
python3 "$here/onetx.py" | tee "$out/onetx.txt"
python3 "$here/summarize_field.py" | tee "$out/summary-field.txt"
