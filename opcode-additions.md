# Beyond the three: what other proof systems need

A companion to [opcode-generality-benchmark.md](opcode-generality-benchmark.md), which shows that `OpFieldDot`, `OpGather` and `OpFieldBitProduct` are generic. This page lists what each system needs besides them, mostly its own hash, with the size and price of each addition.

## What each system needs

On top of #1195 and the three opcodes (271 lines by themselves, measured; about 390 in the Stwo branch, with the changes they share there). "Required" is what the system cannot do without; "optional" only makes it cheaper.

| System | Required | Optional | Consensus lines beyond the three |
| --- | --- | --- | --- |
| Stwo | BLAKE2s (in #1195's plan) | 31-bit speedup (about 540) | 0 |
| RISC Zero | Poseidon2 permutation (173) | degree-4 fast-path shape (3) | 173, or 176 |
| SP1 | Poseidon2 permutation (same opcode) | degree-4 fast-path shape (same) | 0 more once RISC Zero's are in |
| leanVM | Keccak-f permutation (16) | binary fast path (237) | 16, or 253 |
| Flock | nothing: its Merkle trees can use SHA-256, which Kaspa has | binary fast path (same as leanVM's) | 0 |

The three opcodes need no change for any of them: the field is described by the caller. The binary fields work without the binary fast path, because Gather does their products as table lookups (measured in [opcode-generality-benchmark.md](opcode-generality-benchmark.md)).

## The changes, measured

| Change | Rust lines added | Serves | Unit cost before → after (units) |
| --- | --- | --- | --- |
| Dot, Gather, BitProduct | 271 (about 390 in the Stwo branch) | all five systems | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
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
