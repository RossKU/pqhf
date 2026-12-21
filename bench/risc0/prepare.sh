#!/usr/bin/env bash
# Downloads the three published crates that the counter needs and applies the
# counter patches (operation counters and a dump of the verifier's values).
# The patched copies go to count/vendor (not committed).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
vendor="$here/count/vendor"
mkdir -p "$vendor"
for crate in risc0-core-3.0.2 risc0-zkp-3.0.6 kaspa-r0-recursion-legacy-0.1.0; do
  if [ -f "$vendor/$crate/.patched" ]; then
    continue
  fi
  rm -rf "${vendor:?}/$crate"
  name=${crate%-*}
  version=${crate##*-}
  curl -sSfL "https://static.crates.io/crates/$name/$crate.crate" | tar xz -C "$vendor"
  patch -s -p1 -d "$vendor/$crate" < "$here/patches/$crate.patch"
  touch "$vendor/$crate/.patched"
  echo "patched $name $version"
done
