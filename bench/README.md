# Opcode benchmark harness

Code behind [opcode-generality-benchmark.md](../opcode-generality-benchmark.md): a proof system's own verifier is run on a real proof with operation counters; its dominant parts are written as Kaspa scripts with #1195's base opcodes and with `OpFieldDot`, `OpGather` and `OpFieldBitProduct`; both run on the real values and are measured.

Done: RISC Zero. Next: SP1, leanVM, Flock ([NEXT.md](NEXT.md)).

## Rerun RISC Zero

Needs Git Bash or a Unix shell, Rust 1.95, Python 3, curl, `patch`, and a checkout of the opcodes next to this repository:

```sh
git clone --depth 1 --branch stwo-vector-opcodes https://github.com/RossKU/rusty-kaspa ../rk-opcodes
bench/risc0/run.sh            # RK=<checkout> and TOOLCHAIN=+<toolchain> override the defaults
```

It takes a few minutes after the first build (the first rusty-kaspa test build takes longer and about 1.5 GB of disk; `cargo clean` it afterwards). Results go to `bench/risc0/results/`:

| File | What |
| --- | --- |
| `risc0-counts.txt` | operations of RISC Zero's verifier on the seal, by phase |
| `risc0-parts.txt` | each part as a Kaspa script, both forms, both field encodings: units, compute and transient mass, bytes |
| `risc0-profile.txt` | units per opcode inside the vector forms |
| `field-prices.txt` | `OpFieldMul` and per-element `OpFieldDot` prices for the fields of all four systems |
| `summary.txt` | the whole-verifier estimate (`summarize.py`) |
| `r0_dump.json` | the verifier's values for the scripts (1.1 MB, not committed) |

## Layout

| Path | What |
| --- | --- |
| `risc0/count/` | runs RISC Zero's verifier (risc0-zkp 3.0.6, recursion circuit as pinned by rusty-kaspa) on the seal, counts operations by phase, checks that tampered seals fail, writes the counts and `r0_dump.json` |
| `risc0/patches/` | the only changes to the three published crates: counters in risc0-core's BabyBear arithmetic and Poseidon2, phase marks and value dumps in risc0-zkp's verifier, the constraint-polynomial table made public |
| `risc0/prepare.sh` | downloads the crates from crates.io into `risc0/count/vendor/` and applies the patches |
| `risc0/kaspa/risc0_parts.rs` | the parts as Kaspa scripts; `run.sh` copies it into rusty-kaspa's `crypto/txscript/tests/` for the run and removes it after |
| `risc0/summarize.py` | multiplies each part by its count |

## Reusing it for another system

- **Counting.** Patch the system's field arithmetic and hash to bump counters (see `risc0/patches/risc0-core-3.0.2.patch`: one counter per operation kind and verifier phase; work inside a composite operation such as an extension multiplication or a permutation counts once), mark the verifier's phases, and dump the values each part reads and produces.
- **Scripts.** `risc0_parts.rs` has the pieces that do not depend on RISC Zero: the script builder `Sb` (named stack slots, payload reads, `dot`, `gather`, `bitprod`), `run` (one-input transaction with the data in the payload; units, compute and transient mass as consensus computes them), `accept_reject` (real data must pass, each listed payload byte flipped must fail), `profile` (units per opcode), `powers_vector` and `power_from_bits`, and `field_prices`.
- **Field descriptors.** `levels()` shows how a field is given to `OpFieldDefine`; check `field-prices.txt` for whether the fast path applies.
