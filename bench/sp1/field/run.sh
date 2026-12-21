#!/usr/bin/env bash
# SP1's field parts with the three opcodes less one (base opcodes in its place), measured on
# the real proof's values. Needs bench/sp1/results/sp1_dump.json (written by bench/sp1/run.sh)
#   SP1_DUMP   path to sp1_dump.json (default ../results/sp1_dump.json)
#   RK, TOOLCHAIN as in bench/risc0/run.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
RK=${RK:-$(cd "$here/../../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
SP1_DUMP=${SP1_DUMP:-$here/../results/sp1_dump.json}
cp "$here/bench_common.rs" "$here/sp1_parts.rs" "$RK/crypto/txscript/tests/"
(cd "$RK" && SP1_DUMP="$SP1_DUMP" SP1_FIELD="$here/sp1-field.txt" \
  cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test sp1_parts -- --nocapture --test-threads 1 sp1_field_without)
rm "$RK/crypto/txscript/tests/sp1_parts.rs" "$RK/crypto/txscript/tests/bench_common.rs"
python3 "$here/../../risc0/summarize_field.py" "$here/sp1-field.txt" sp1 | tee "$here/summary-field.txt"
