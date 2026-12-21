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

## What each system needs in consensus

On top of #1195 and the three opcodes (about 390 lines, already proposed for Stwo). "Required" is what the system cannot do without; "optional" only makes it cheaper.

| System | Required | Optional | Consensus lines beyond the three |
| --- | --- | --- | --- |
| Stwo | BLAKE2s (in #1195's plan) | 31-bit speedup (about 540) | 0 |
| RISC Zero | Poseidon2 permutation (173) | degree-4 fast-path shape (3) | 173, or 176 |
| SP1 | Poseidon2 permutation (same opcode) | degree-4 fast-path shape (same) | 0 more once RISC Zero's are in |
| leanVM | Keccak-f permutation (16) | binary fast path (237) | 16, or 253 |
| Flock | nothing: its Merkle trees can use SHA-256, which Kaspa has | binary fast path (same as leanVM's) | 0 |

The three opcodes need no change for any of them: the field is described by the caller. The binary fields work without the binary fast path, because Gather does their products as table lookups (measured above).

### The changes, measured

| Change | Rust lines added | Serves | Unit cost before → after (units) |
| --- | --- | --- | --- |
| Dot, Gather, BitProduct | about 390 | all five systems | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Using them over BabyBear, KoalaBear, GF(2^64)^3, GF(2^128) | 0 | RISC Zero, SP1, leanVM, Flock | — |
| 31-bit speedup of the field arithmetic | about 540 | M31, BabyBear, KoalaBear (shapes 2, 3, 2×2, 3×2) | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Degree-4 fast-path shape (x^4 = w), prototype | 3 | RISC Zero, SP1 | extension product 5,766 → 4,436; Dot element 1,577 → 158 |
| `OpPoseidon2Define` + `OpPoseidon2` (field, width, rounds and constants as parameters), prototype | 173 | RISC Zero, SP1, other Plonky3-style systems | permutation in script → opcode: RISC Zero (BabyBear, width 24) 1,283,003 → 14,100; SP1 (KoalaBear, width 16) 675,647 → 8,140 |
| Poseidon2 as a hash choice in `OpHashChain` and `OpMerkleMultiVerify`, prototype | about 90 (shared with Keccak) | RISC Zero, SP1 | a Merkle step at the permutation price |
| `OpKeccakF1600` (raw permutation, 200-byte state), prototype | 16 | leanVM's transcript | 597,075 → 2,000 |
| `OpKeccak256` and a Keccak hash tag, prototype | 17 | leanVM's Merkle trees | 615,935 → about 3,400 per Keccak-f |
| Binary fast path (GF(2^64), GF(2^128) and towers over them), prototype | 237 | leanVM, Flock | GF(2^64)^3 product 8,481,526 → 6,174; GF(2^128) product 2,536,718 → 3,516 |

Prototypes: branch `proto-hash-field` on top of `stwo-vector-opcodes` (`6bdd762`), not yet published, priced as the existing opcodes were (`measure_relative`, worst case of repeated runs on a loaded machine). Poseidon2 matches RISC Zero's vectors and Plonky3 0.8.0's default instances; real Merkle openings of RISC Zero (350), SP1 (22) and leanVM (222) are accepted and rejected with a changed root. The fast paths give the same bytes as the generic path (property tests). Details: [bench/proto/RESULTS.md](bench/proto/RESULTS.md).

With the hash as an opcode, whole verifiers come to about 3.0 blocks of compute (RISC Zero), 9.0 (SP1), 29 (leanVM's field part) and 2.4 (Flock) *(model: counts × prices; the glue between permutations is not counted)*. What keeps them above one block is no longer field arithmetic the three opcodes serve, but proof size and how each verifier is laid out (for example, leanVM reads its whole bytecode).

## Open

- Whether #1195's 96-conjectured-bit Stwo proof fits one transaction with the three opcodes and without the 31-bit speedup: *pending*.

## Details

Per-system results, scripts and the harness to rerun them are in [bench/](bench/README.md).
