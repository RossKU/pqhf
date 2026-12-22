#!/bin/sh
# usage: gen.sh DIR [FIELD_1195]
#   DIR         crypto/txscript/src of the version under test
#   FIELD_1195  optional, field.rs of rusty-kaspa #1195 (commit 68f1444b)
# Writes ../vectors.txt (31-bit layer) and ../vectors_generic.txt (generic layer).
set -e
dir=$(cd "$1" && pwd)
old=${2:+$(cd "$(dirname "$2")" && pwd)/$(basename "$2")}
cd "$(dirname "$0")"
mkdir -p src/field
cat "$dir/field.rs" probe_generic.rs > src/field.rs
echo 'pub fn run_probe() { word::probe::run() }' >> src/field.rs
cat "$dir/field/word.rs" probe.rs > src/field/word.rs
features=
if [ -n "$old" ]; then cp "$old" src/field_1195.rs; features="--features old"; fi
cargo run -q --release $features ${CARGO_FLAGS} -- word > ../vectors.txt
# this switch of the code under test turns the 31-bit speedup off
STWO_NO_WORD_KERNELS=1 cargo run -q --release $features ${CARGO_FLAGS} -- generic > ../vectors_generic.txt
