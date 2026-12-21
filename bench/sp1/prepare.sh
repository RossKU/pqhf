#!/usr/bin/env bash
# Prepares an SP1 checkout (SP1=<dir>, default ~/bench-work/sp1) for the benchmark:
# copies Plonky3's p3-field, p3-koala-bear and p3-poseidon2 0.4.3-succinct into
# bench-vendor/ with operation counters, patches the workspace to use them, adds the
# verifier's phase marks and the kaspa-count crate. Linux (WSL) only.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
SP1=${SP1:-$HOME/bench-work/sp1}
cd "$SP1"
git checkout -q -- crates/verifier crates/hypercube slop Cargo.toml
reg=$(ls -d "$HOME"/.cargo/registry/src/*/ | head -1)
mkdir -p bench-vendor
for c in p3-field p3-koala-bear p3-poseidon2; do
  rm -rf "bench-vendor/$c-0.4.3-succinct"
  cp -r "$reg/$c-0.4.3-succinct" bench-vendor/
done
python3 "$here/instrument.py" bench-vendor
python3 "$here/phases.py"
sed -i 's#  "crates/verifier",#  "crates/verifier",\n  "crates/kaspa-count",#' Cargo.toml
cat >> Cargo.toml <<'TOML'

[patch.crates-io]
p3-field = { path = "bench-vendor/p3-field-0.4.3-succinct" }
p3-koala-bear = { path = "bench-vendor/p3-koala-bear-0.4.3-succinct" }
p3-poseidon2 = { path = "bench-vendor/p3-poseidon2-0.4.3-succinct" }
TOML
rm -rf crates/kaspa-count
cp -r "$here/kaspa-count" crates/kaspa-count
sed -i 's/\r$//' crates/kaspa-count/Cargo.toml crates/kaspa-count/src/*.rs
echo "prepared $SP1"
