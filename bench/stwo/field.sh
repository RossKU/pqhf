#!/usr/bin/env bash
# Stwo's field parts with and without each of OpFieldDot, OpGather and OpFieldBitProduct
# (RESULTS-field.md), on the 96-bit proof: blowup 2^7, the first 10 queries of the branch's
# 15-query proof, query PoW 26. Every run must accept the proof and reject 10 tampered payloads.
#   RK         rusty-kaspa checkout with the opcodes (branch stwo-vector-opcodes, 6bdd762);
#              default: ../../../rk-opcodes next to this repository. The two patches are
#              applied for the runs and taken out afterwards.
#   TOOLCHAIN  cargo toolchain for rusty-kaspa (needs Rust 1.95); default +1.95.0
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
RK=${RK:-$(cd "$here/../../.." && pwd)/rk-opcodes}
TOOLCHAIN=${TOOLCHAIN:-+1.95.0}
out="$here/results"
mkdir -p "$out"
(cd "$RK" && git apply "$here/patches/ops3-measurement.patch" "$here/patches/field-parts.patch")
trap '(cd "$RK" && git apply -R "$here/patches/field-parts.patch" "$here/patches/ops3-measurement.patch")' EXIT

raw="$out/stwo-field.txt"
: > "$raw"
run() { # speed form env...
  local speed=$1 form=$2
  shift 2
  local env=(STWO_PROOF_JSON=test-data/stwo/circuit_proof_b7_q15_sc4d8a7a0.json ONETX_KS=10 FIELD_PROFILE=1 "$@")
  [ "$speed" = generic ] && env+=(KASPA_NO_WORD=1)
  echo "== $speed $form" >> "$raw"
  (cd "$RK/crypto/txscript" && env "${env[@]}" cargo "$TOOLCHAIN" test --release -p kaspa-txscript \
    --test stwo_cairo_verifier onetx_measure -- --exact --nocapture) | grep -E '^(ONETX|FIELD|FSEG|FOP)' >> "$raw"
}
vec=(STWO_VECTOR=1 STWO_V2=1 STWO_V3=1 STWO_OPS3=1)
for speed in generic speedup; do
  run "$speed" three "${vec[@]}"
  run "$speed" without-dot "${vec[@]}" STWO_WITHOUT=dot
  run "$speed" without-gather "${vec[@]}" STWO_WITHOUT=gather
  run "$speed" without-bitproduct "${vec[@]}" STWO_WITHOUT=bitproduct
  run "$speed" base STWO_VECTOR=0 STWO_V2=0 STWO_V3=0
done
python3 "$here/summarize_field.py" | tee "$out/summary-field.txt"
