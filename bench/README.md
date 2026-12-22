# Opcode benchmark harness

Code behind [opcode-generality-benchmark.md](../opcode-generality-benchmark.md) and [opcode-additions.md](../opcode-additions.md). A proof system's own verifier is run on a real proof with operation counters. Its dominant field parts are written as Kaspa scripts with #1195's base opcodes and with `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, run on the proof's values and measured: each gives the verifier's values and rejects the payload with a byte changed. Whole-verifier totals are the measured part prices × the verifier's counts *(model)*. `proto/` measures the prototype hash opcodes and fast paths.

Systems: Stwo, RISC Zero, SP1, leanVM, Flock.

The field arithmetic itself is compared with FLINT in [field-lib/](field-lib/README.md) and proved in Lean in [lean-field/](lean-field/README.md).

## Per-system results

| System | Field parts with and without each of the three | Native parameters, 128 proven bits, one transaction |
| --- | --- | --- |
| Stwo | [stwo/RESULTS-field.md](stwo/RESULTS-field.md) | [stwo/RESULTS-nospeed.md](stwo/RESULTS-nospeed.md) (the three alone), [stwo/RESULTS.md](stwo/RESULTS.md) (the 128.1-bit proof, collected from [stwo-one-transaction.md](../stwo-one-transaction.md); not rerunnable from bench/) |
| RISC Zero | [risc0/RESULTS-field.md](risc0/RESULTS-field.md) | [risc0/RESULTS-128.md](risc0/RESULTS-128.md) |
| SP1 | [sp1/RESULTS-field.md](sp1/RESULTS-field.md) | [sp1/RESULTS.md](sp1/RESULTS.md) |
| leanVM | [leanvm/RESULTS.md](leanvm/RESULTS.md) ("Against the three") | [leanvm/RESULTS.md](leanvm/RESULTS.md) |
| Flock | [flock/RESULTS.md](flock/RESULTS.md) | [flock/RESULTS.md](flock/RESULTS.md) |
| Prototype opcodes (Poseidon2, Keccak, fast-path shapes, binary fast path) | | [proto/RESULTS.md](proto/RESULTS.md) |

## Rerun

Needs a Unix shell (Git Bash or WSL on Windows), Python 3, and a checkout of the opcodes next to this repository at the measured commit (`git clone --branch stwo-vector-opcodes https://github.com/RossKU/rusty-kaspa ../rk-opcodes && git -C ../rk-opcodes checkout 6bdd762`; for `proto/`, branch `proto-hash-field` at `48fbbf2` in `../rk-opcodes-proto`). The Kaspa scripts build with Rust 1.95 (`TOOLCHAIN=+<toolchain>` overrides); SP1, leanVM and Flock build on Linux with a recent stable Rust.

| System | Command | Notes |
| --- | --- | --- |
| Stwo | `bench/stwo/field.sh` | ten runs of the whole verifier, a few minutes after the first build; applies its two patches to the opcodes checkout and takes them out afterwards. The three alone: the command in [stwo/RESULTS-nospeed.md](stwo/RESULTS-nospeed.md) |
| RISC Zero | `bench/risc0/run.sh` | a few minutes after the first build; curl, `patch` |
| SP1 | `bench/sp1/run.sh` (`STEP=1`, `2`, `3`) | clones SP1, `prepare.sh` adds the counters; step 1 proves (needs about 16 GB of memory and `protoc`); step 3 runs where rusty-kaspa builds |
| SP1 field parts | `bench/sp1/field/run.sh` | on `sp1/results/sp1_dump.json` |
| leanVM | `bench/leanvm/run.sh` (`STEP=1`, `2`) | clones leanMultisig and applies the counter patch; step 1 proves 1,300 signatures at four rates (peak memory 3.5 to 6.7 GB) |
| Flock | `bench/flock/run.sh` (`STEP=1`, `2`) | clones Flock and applies the counter patch; step 2 runs the parts as Kaspa scripts |
| Prototype opcodes | `bench/proto/run.sh` | on the `proto-hash-field` checkout: unit tests, prices against time, the real Merkle openings |

The Python steps (`summarize*.py`, `onetx.py`, `soundness*.py`) rerun on the committed results alone. The first rusty-kaspa test build takes longer and about 1.5 GB of disk; `cargo clean` it afterwards (and the SP1, leanVM and Flock checkouts, several GB each).

## Results

| File | What |
| --- | --- |
| `stwo/results/stwo-field.txt` | Stwo's whole verifier in each form: the run, the tamper checks, units by mark and by opcode with the BLAKE2s work apart |
| `risc0/results/risc0-counts.txt` | operations of RISC Zero's verifier on the seal, by phase |
| `risc0/results/risc0-parts.txt` | each RISC Zero part as a Kaspa script, both forms, both field encodings |
| `risc0/results/risc0-field.txt` | the RISC Zero parts with each of the three replaced by base opcodes |
| `risc0/results/risc0-profile.txt` | units per opcode inside the vector forms |
| `risc0/results/field-prices.txt` | `OpFieldMul` and per-element `OpFieldDot` prices for the fields of all four systems |
| `risc0/results/r0_dump.json`, `leanvm/results/rate<R>/leanvm-openings.json` | the verifiers' values for the scripts (1.1 MB and 0.5 MB, not committed; `proto/` reads the rate-1/4 openings in `rate2/`) |
| `sp1/results/sp1-counts.txt` | operations of SP1's compressed verifier by phase (Poseidon2 permutations, base and extension operations) |
| `sp1/results/sp1-parts.txt` | each SP1 part as a Kaspa script, both forms, both field encodings; single-op and Dot-element prices |
| `sp1/results/sp1_dump.json` | the values the scripts use: Poseidon2 constants and matrices, Merkle openings, folds, batching, sumchecks |
| `sp1/field/sp1-field.txt` | the SP1 parts with each of the three replaced by base opcodes |
| `leanvm/results/rate<R>/leanvm-counts.txt` | leanVM's verifier operations by phase, helper and kind, per rate |
| `leanvm/results/leanvm-field.txt` | the leanVM field parts in five forms and the bytecode lookups three ways |
| `leanvm/results/leanvm-parts.txt` | Keccak-256 openings and Keccak-f as Kaspa scripts |
| `flock/results/flock-counts-256-slim-x0.txt`, `flock-counts-256-fast-x0.txt` | Flock's verifier products, inversions, additions and hashes by phase (Slim, Fast) |
| `flock/results/flock-parts.txt` | the Flock parts as Kaspa scripts, base and with the opcodes, and products by Gather tables |
| `proto/proto-prices.txt`, `proto/proto-openings.txt` | the prototypes' prices against time, and the real Merkle openings with the hash opcodes |
| `*/results/summary.txt` | the whole-verifier estimate (`summarize.py`) |
| `*/results/summary-field.txt`, `sp1/field/summary-field.txt` | the field parts with and without each of the three (`summarize_field.py`) |
| `risc0/results/onetx.txt`, `sp1/results/onetx.txt` | one transaction at 128 proven bits, step by step (`onetx.py`) |

## Layout

| Path | What |
| --- | --- |
| `stwo/patches/` | the measurement copies of rusty-kaspa's Stwo verifier test: only the three opcodes (`ops3-measurement.patch`), and the field-part profile and in-place forms on top of it (`field-parts.patch`); the stripped engine (`three-opcodes-engine.patch`) |
| `common/bench_common.rs` | the script builder `Sb`, `run` (one-input transaction; units, compute and transient mass as consensus computes them), `accept_reject`, `units_of`; shared by the SP1, leanVM, Flock and prototype scripts |
| `risc0/count/`, `risc0/patches/`, `risc0/prepare.sh` | runs RISC Zero's verifier (risc0-zkp 3.0.6, recursion circuit as pinned by rusty-kaspa) with counters; the only changes to the three published crates |
| `risc0/kaspa/risc0_parts.rs` | the RISC Zero parts as Kaspa scripts (with its own copy of the builder) |
| `sp1/instrument.py`, `sp1/phases.py`, `sp1/prepare.sh` | counters in Plonky3 0.4.3-succinct (`p3-field`, `p3-koala-bear`, `p3-poseidon2`, copied to `bench-vendor/` and patched in), phase marks and value records in SP1's verifier crates |
| `sp1/kaspa-count/` | `prove` (CPU prover, compressed proof) and `count` (SP1's verifier with counters, tamper checks, dump) |
| `sp1/kaspa/sp1_parts.rs` | Poseidon2 openings, Basefold folds, batched input openings and a sumcheck as Kaspa scripts |
| `sp1/field/` | the SP1 parts with the base-opcode forms of the three (`sp1_field_without`) |
| `leanvm/patches/`, `leanvm/kaspa_count.rs` | counters and opening records in leanVM's verifier; the example that proves, verifies, checks tampering and writes the counts |
| `leanvm/kaspa/leanvm_field.rs` | the field parts in five forms (including products as Gather table lookups) and the bytecode lookups |
| `leanvm/kaspa/leanvm_parts.rs` | Keccak-f[1600] in base opcodes (bit lanes) on real openings |
| `flock/patches/`, `flock/kaspa_count.rs` | counters, phase marks and value records in Flock's verifier; the example on its own counters |
| `flock/kaspa/flock_parts.rs` | the Flock parts as Kaspa scripts, and GF(2^128) products as Gather table lookups |
| `proto/proto_parts.rs`, `proto/p3-vectors/` | the real Merkle openings with the prototype hash opcodes; Plonky3's Poseidon2 test vectors |

## Reusing it for another system

- **Counting.** Patch the system's field arithmetic and hash to bump counters (one counter per operation kind and verifier phase; work inside a composite operation such as an extension multiplication or a permutation counts once), mark the verifier's phases, and dump the values each part reads and produces.
- **Scripts.** `common/bench_common.rs` has the pieces that do not depend on a system; the SP1, leanVM, Flock and prototype scripts include it with `#[path = "bench_common.rs"] mod common;` (`sp1/field/` with its own extended `bench_common.rs`; `risc0_parts.rs` has the builder inside).
- **Field descriptors.** `levels()` in `risc0_parts.rs`, `sp1_parts.rs` and `leanvm_field.rs`, and `levels128()` and `levels256()` in `flock_parts.rs`, show how a field is given to `OpFieldDefine`; `risc0/results/field-prices.txt` says whether the fast path applies.
