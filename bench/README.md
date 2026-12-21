# Opcode benchmark harness

Code behind [opcode-generality-benchmark.md](../opcode-generality-benchmark.md): a proof system's own verifier is run on a real proof with operation counters; its dominant parts are written as Kaspa scripts with #1195's base opcodes and with `OpFieldDot`, `OpGather` and `OpFieldBitProduct`; both run on the real values and are measured. Where a field is priced per GF(2) multiplication (leanVM, Flock), its operations are priced from the counts instead *(model)*.

Systems: Stwo, RISC Zero, SP1, leanVM, Flock.

## Rerun

Needs Git Bash or a Unix shell, Python 3, and a checkout of the opcodes next to this repository (`git clone --depth 1 --branch stwo-vector-opcodes https://github.com/RossKU/rusty-kaspa ../rk-opcodes`). The Kaspa scripts build with Rust 1.95 (`TOOLCHAIN=+<toolchain>` overrides); SP1, leanVM and Flock build on Linux (WSL on Windows) with a recent stable Rust.

| System | Command | Notes |
| --- | --- | --- |
| Stwo | `bench/stwo/field.sh` | ten runs of the whole verifier, a few minutes after the first build; Rust 1.95; applies its two patches to the opcodes checkout and takes them out afterwards |
| RISC Zero | `bench/risc0/run.sh` | a few minutes after the first build; Rust 1.95, curl, `patch` |
| SP1 | `bench/sp1/run.sh` (`STEP=1`, `2`, `3`) | clones SP1, `prepare.sh` adds the counters; step 1 proves (about 5 minutes, 16 GB, needs `protoc`); step 3 runs where rusty-kaspa builds |
| leanVM | `bench/leanvm/run.sh` (`STEP=1`, `2`) | clones leanMultisig and applies the counter patch; step 1 proves 1,300 signatures (5 GB) |
| Flock | `bench/flock/run.sh` | clones Flock, applies the phase marks; model only |

The first rusty-kaspa test build takes longer and about 1.5 GB of disk; `cargo clean` it afterwards (and the SP1, leanVM and Flock checkouts, several GB each).

## Results

| File | What |
| --- | --- |
| `stwo/results/stwo-field.txt` | Stwo's whole verifier in each form: the run, the tamper checks, units by mark and by opcode with the BLAKE2s work apart |
| `risc0/results/risc0-counts.txt` | operations of RISC Zero's verifier on the seal, by phase |
| `risc0/results/risc0-parts.txt` | each RISC Zero part as a Kaspa script, both forms, both field encodings |
| `risc0/results/risc0-profile.txt` | units per opcode inside the vector forms |
| `risc0/results/field-prices.txt` | `OpFieldMul` and per-element `OpFieldDot` prices for the fields of all four systems |
| `risc0/results/r0_dump.json`, `leanvm/results/leanvm-openings.json` | the verifiers' values for the scripts (1.1 MB and 0.5 MB, not committed) |
| `sp1/results/sp1-counts.txt` | operations of SP1's compressed verifier by phase (Poseidon2 permutations, base and extension operations) |
| `sp1/results/sp1-parts.txt` | each SP1 part as a Kaspa script, both forms, both field encodings; single-op and Dot-element prices |
| `sp1/results/sp1_dump.json` | the values the scripts use: Poseidon2 constants and matrices, Merkle openings, folds, batching, sumchecks |
| `leanvm/results/rate<R>/leanvm-counts.txt` | leanVM's verifier operations by phase, helper and kind, per rate |
| `leanvm/results/leanvm-parts.txt` | Keccak-256 openings and Keccak-f as Kaspa scripts |
| `flock/results/flock-counts.txt` | Flock's verifier products, inversions and hashes by phase |
| `*/results/summary.txt` | the whole-verifier estimate (`summarize.py`) |
| `*/results/summary-field.txt` | the field parts with and without each of the three (`summarize_field.py`) |

## Layout

| Path | What |
| --- | --- |
| `stwo/patches/` | the measurement copies of rusty-kaspa's Stwo verifier test: only the three opcodes (`ops3-measurement.patch`), and the field-part profile and in-place forms on top of it (`field-parts.patch`); the stripped engine (`three-opcodes-engine.patch`) |
| `common/bench_common.rs` | the script builder `Sb`, `run` (one-input transaction; units, compute and transient mass as consensus computes them), `accept_reject`, `units_of`; shared by the SP1 and leanVM scripts |
| `risc0/count/`, `risc0/patches/`, `risc0/prepare.sh` | runs RISC Zero's verifier (risc0-zkp 3.0.6, recursion circuit as pinned by rusty-kaspa) with counters; the only changes to the three published crates |
| `risc0/kaspa/risc0_parts.rs` | the RISC Zero parts as Kaspa scripts (with its own copy of the builder) |
| `sp1/instrument.py`, `sp1/phases.py`, `sp1/prepare.sh` | counters in Plonky3 0.4.3-succinct (`p3-field`, `p3-koala-bear`, `p3-poseidon2`, copied to `bench-vendor/` and patched in), phase marks and value records in SP1's verifier crates |
| `sp1/kaspa-count/` | `prove` (CPU prover, compressed proof) and `count` (SP1's verifier with counters, tamper checks, dump) |
| `sp1/kaspa/sp1_parts.rs` | Poseidon2 openings, Basefold folds, batched input openings and a sumcheck as Kaspa scripts |
| `leanvm/patches/`, `leanvm/kaspa_count.rs` | counters and opening records in leanVM's verifier; the example that proves, verifies, checks tampering and writes the counts |
| `leanvm/kaspa/leanvm_parts.rs` | Keccak-f[1600] in base opcodes (bit lanes) on real openings |
| `flock/patches/`, `flock/kaspa_count.rs` | phase marks in Flock's verifier; the example on its own counters |

## Reusing it for another system

- **Counting.** Patch the system's field arithmetic and hash to bump counters (one counter per operation kind and verifier phase; work inside a composite operation such as an extension multiplication or a permutation counts once), mark the verifier's phases, and dump the values each part reads and produces.
- **Scripts.** `common/bench_common.rs` has the pieces that do not depend on a system; each `*_parts.rs` includes it with `#[path = "bench_common.rs"] mod common;`.
- **Field descriptors.** `levels()` in each parts file shows how a field is given to `OpFieldDefine`; `risc0/results/field-prices.txt` says whether the fast path applies.
