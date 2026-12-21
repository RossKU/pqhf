#!/usr/bin/env bash
# Reruns the prototype measurements (bench/proto/RESULTS.md).
#   RK         rusty-kaspa checkout with the prototypes, branch proto-hash-field
#              (https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field); default:
#              rk-opcodes-proto next to this repository, made from the repository root by
#              git clone --branch proto-hash-field https://github.com/RossKU/rusty-kaspa ../rk-opcodes-proto
#   TOOLCHAIN  cargo toolchain (Rust 1.95); default +1.95.0
#   SETS       price sets: poseidon2, keccak, fields, binary (default: all)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes-proto}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
SETS=${SETS:-poseidon2,keccak,fields,binary}
out="$here"


# 1. Correctness: unit tests (Plonky3 and RISC Zero vectors, property tests against the
#    generic tower paths) and the script tests.
(cd "$RK" && cargo "$TOOLCHAIN" test --release -p kaspa-txscript --lib field::)
(cd "$RK" && cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test proto_hash_opcodes)

# 2. Price against time (need/charged must stay below 1).
(cd "$RK" && BENCH_SETS="$SETS" cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test price_bench proto_price_vs_time \
  -- --ignored --nocapture --test-threads 1) | grep REL | sed 's/test proto_price_vs_time ... //' | tee "$out/proto-prices.txt"

# 3. The real Merkle openings of RISC Zero, SP1 and leanVM with the hash opcodes (leanVM's
#    are the rate-1/4 ones, written by bench/leanvm/run.sh step 1 to results/rate2/).
cp "$here/../common/bench_common.rs" "$here/proto_parts.rs" "$RK/crypto/txscript/tests/"
(cd "$RK" && R0_DUMP="$here/../risc0/results/r0_dump.json" SP1_DUMP="$here/../sp1/results/sp1_dump.json" \
  LEANVM_OPENINGS="$here/../leanvm/results/rate2/leanvm-openings.json" PROTO_RESULTS="$out/proto-openings.txt" \
  cargo "$TOOLCHAIN" test --release -p kaspa-txscript --test proto_parts -- --nocapture --test-threads 1)
rm "$RK/crypto/txscript/tests/proto_parts.rs" "$RK/crypto/txscript/tests/bench_common.rs"
