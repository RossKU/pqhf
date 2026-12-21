# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page gives the answer for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, measured on real proofs of Stwo, RISC Zero, SP1, leanVM and Flock.

**Status: draft, results still being merged.** Rows marked *pending* are being measured.

## In short

- All three are used, unchanged, by every system tested. The field is described by the caller, so the same opcodes run over M31, BabyBear, KoalaBear and binary fields with no added consensus code.
- Which one matters depends on the field. Over prime fields (Stwo, RISC Zero, SP1) Dot saves the most, then BitProduct. Over binary fields (leanVM, Flock) Gather saves the most: a GF(2^64)^3 or GF(2^128) product done as byte-table lookups with Gather costs about 1/100 of `OpFieldMul`.
- What each system needs beyond the three is a native opcode for its own hash: BLAKE2s (Stwo), Poseidon2 (RISC Zero, SP1), the Keccak-f permutation (leanVM). Flock's Merkle trees can use SHA-256, which Kaspa already has.

## Systems and proofs

Each system's own, unmodified prover, at the largest blowup its configuration allows. Every proof below is real; each system's own verifier accepts it and rejects it with one byte changed.

| System | Field | Hash | Setting | Proof |
| --- | --- | --- | --- | --- |
| Stwo | M31^4 (QM31) | BLAKE2s | as in [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) | see there |
| RISC Zero | BabyBear^4 | Poseidon2 | blowup 4 (fixed), 50 queries | 222,668 B |
| SP1 | KoalaBear^4 | Poseidon2 | blowup 4 (fixed in recursion), 124 queries | 1,272,546 B |
| leanVM | GF(2^64)^3 | Keccak-f | rate 1/16 | 197,896 B |
| Flock | GF(2^128) | SHA-256 | rate 1/4 | 172,309 B |

## The three opcodes, system by system

Extra compute mass when only that opcode is removed. The hash is taken as native, so only field arithmetic is counted. Each part was run as a Kaspa script on the system's real proof data (same values as its verifier; tampered data rejected); totals are parts × the counts from the system's own verifier.

| Removed | Stwo | RISC Zero | SP1 | leanVM | Flock |
| --- | --- | --- | --- | --- | --- |
| none: field parts with the three | — | 0.70M | 0.29M | *pending* | 61M |
| Dot | +1.86M | +2.49M | +1.60M | +0 | +0.14M |
| Gather | +0.24M | +0.08M | +0.05M | +3,646M | +2,265M |
| BitProduct | +0.21M | +0.42M | +0.61M | +0 | +2.4M |
| field parts, base opcodes only | — | 3.19M | 1.89M | *pending* | 4,212M |

Compute mass, execution only; a block holds 500,000.

- Stwo: from the 128.1-bit proof with all seven opcodes ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)), so its baseline differs from the other columns.
- SP1: the scripted parts only (Basefold folds, batched openings, jagged sumcheck); the jagged evaluation, LogUp GKR and zerocheck are not included.
- leanVM: removed from all seven opcodes at today's binary-field prices; to be restated against the three.
- leanVM and Flock: Dot and BitProduct do a product at the same price, so removing one moves the work to the other; with Gather doing the products as table lookups, Dot and BitProduct add little.

## Consensus code

| Change | Rust lines added | Serves |
| --- | --- | --- |
| Dot, Gather, BitProduct | about 390 | all five systems |
| Using them over BabyBear, KoalaBear, GF(2^64)^3, GF(2^128) | 0 | RISC Zero, SP1, leanVM, Flock |
| 31-bit speedup of the field arithmetic | about 540 | M31, BabyBear, KoalaBear (fast path for the shapes 2, 3, 2×2, 3×2) |
| Degree-4 fast-path shape (x^4 = w) | *pending* | BabyBear^4, KoalaBear^4 without re-encoding |
| Poseidon2 permutation | *pending* | RISC Zero, SP1 |
| Keccak-f permutation | *pending* | leanVM |

## Open

- Whether #1195's 96-conjectured-bit Stwo proof fits one transaction with the three opcodes and without the 31-bit speedup: *pending*.

## Details

Per-system results, scripts and the harness to rerun them are in [bench/](bench/README.md).
