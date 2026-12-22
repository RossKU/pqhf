#!/bin/bash
# usage: FLINT_PREFIX=/path RK=/path/to/rusty-kaspa run.sh oracle|bench   (RK: RossKU/rusty-kaspa, branch stwo-receipt)
set -e
cd "$(dirname "$0")"
python3 mkvariants.py "${RK:?}"
cargo build --release --locked
T=${CARGO_TARGET_DIR:-target}/release
case $1 in
  oracle) "$T/oracle" "${SCALE:-1}" "${SEED:-1}";;
  bench) "$T/bench";;
  *) echo "oracle or bench"; exit 2;;
esac
