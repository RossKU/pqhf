#!/usr/bin/env bash
# Reruns the Flock benchmark (Linux or WSL, Rust stable): proves 1,024 BLAKE3 compressions
# with SHA-256 Merkle trees, runs Flock's verifier with its mul-count and hash-count
# counters and the phase marks of the patch, then the estimate (a model).
#   FLOCK  Flock checkout (default ~/bench-work/flock), reset to the pinned commit
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out="$here/results"
FLOCK=${FLOCK:-$HOME/bench-work/flock}
COMMIT=d5050a6baaccec3270c0609dd74c9f8d75dd5f24
[ -d "$FLOCK" ] || git clone https://github.com/succinctlabs/flock "$FLOCK"
(cd "$FLOCK" && git checkout -q "$COMMIT" && git checkout -q -- crates/flock-core \
  && git apply "$here/patches/verifier-phase-marks.patch" \
  && mkdir -p crates/flock-prover/examples && cp "$here/kaspa_count.rs" crates/flock-prover/examples/ \
  && cargo +stable run --release -p flock-prover --example kaspa_count --features mul-count,hash-count -- 1024 "$out")
rm -f "$out/proof.bin"
python3 "$here/summarize.py" | tee "$out/summary.txt"
