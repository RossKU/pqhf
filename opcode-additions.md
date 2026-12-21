# Beyond the three: what other proof systems need

A companion to [opcode-generality-benchmark.md](opcode-generality-benchmark.md), which shows that `OpFieldDot`, `OpGather` and `OpFieldBitProduct` are generic for correctness, with savings that depend on the field. This page lists what each system needs besides them, mostly its own hash, with the size and price of each addition. The additions are prototypes on [RossKU/rusty-kaspa `proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field); their prices are marked *(prototype)*.

## What each system needs

On top of rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) and the three opcodes. Line counts of the three: 271 is the three and the vector code they share, 344 adds the 73 lines of changes to #1195's field code that their measured prices use, and 349 the 5 lines that export price constants for the price benchmark; these are added lines of a stripped engine's diff against #1195, blank and comment lines included (324 of the 349 are code; [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md)). About 390 is the same step as counted in the Stwo branch, on top of the 31-bit speedup ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#steps)). The prototype's counts below are non-blank, non-comment lines outside tests.

"Required" is an opcode for the system's own hash, which its Merkle trees and transcript use throughout; without it the hash runs in script. "Optional" only makes the field arithmetic cheaper. "Security" is the measured proof's proven bits: by [soundness.py](soundness.py)'s rule for Stwo, RISC Zero and SP1, leanVM's certified bound, and for Flock a union bound over its 109 sites ([which rule each uses](bench/NOTES.md#proven-bits)). Lines are "required / with optional".

| System | Security | Required | Optional | Consensus lines beyond the three | Compute with the three: hash in script → hash opcode |
| --- | --- | --- | --- | --- | --- |
| Stwo | 96 conjectured (60.4 proven) | nothing: BLAKE2s is in #1195 | 31-bit speedup (about 540) | 0 / about 540 | already native: 0.52 of a block (measured; 0.81 charged, fits) |
| RISC Zero | native: 48.1 proven | Poseidon2 permutation (173) and Poseidon2 hash tags for `OpHashChain` and `OpMerkleMultiVerify` (about 90, of which about 56 shared with the Keccak tag) | 31-bit speedup (about 540) with the degree-4 shape (3), or the field re-encoded as 2×2 | about 263 / about 806 | 148 → 3.2 blocks *(model)* |
| SP1 | native: 82.1 proven | the same Poseidon2 opcode and tags | the same | 0 / 0, once RISC Zero's are in | 538 → 9.0 blocks *(model)* |
| leanVM | 128 proven (leanVM's bound) | `OpKeccakF1600` for its transcript (16), `OpKeccak256` and a Keccak hash tag for its Merkle trees (17), and the shared tag code (about 56) | binary fast path (237) | about 89 / about 326 | 213 → 164 blocks; with the fast path 60 → 10.7 *(model)* |
| Flock | 121.3 proven (128 by Flock's count) | nothing with its SHA-256 option, as measured: Kaspa has `OpSHA256`. Its default BLAKE3 trees and transcript hash BLAKE3 chaining values and squeeze its XOF, which `OpBlake3` does not compute | binary fast path (the same 237) | 0 / 237 | already native: 123 blocks; with the fast path 37 *(model)* |

- **At 128 proven bits** RISC Zero and SP1 need a secure field of degree 6 or more and a prover that makes such proofs, which neither has as published. BabyBear^6 as a 3×2 tower takes the 31-bit speedup; KoalaBear^6 as a 2×3 tower takes the prototype's 2×3 shape (3 lines on top of the 31-bit speedup); the degree-5 and degree-6 binomial shapes are 31 lines, also on top of it.
- **Which code each fast path builds on.** The degree-4, 2×3, degree-5 and degree-6 shapes are added to the 31-bit speedup's code (`field/word.rs`) and need it. The binary fast path uses none of it: it calls only #1195's generic tower code and the three's vector code, so its 237 lines stand without the speedup (the prototype measures it on top of the opcode branch, which has the speedup).
- **Stwo's proven bits** in one transaction need prover changes and more of the seven: 96.3 with the speedup and the three (step 1), 128.1 with the speedup and six of the seven, about 775 lines beyond the three (835 with all seven) ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)).
- **The three need no change** for any system: the field is described by the caller. Over binary fields they run correctly without the binary fast path, with Gather doing the products as table lookups (per-product prices measured; whole verifiers a model, 164 blocks for leanVM and 123 for Flock). There Dot and BitProduct pay off only with the binary fast path.

## The changes, measured

| Change | Rust lines added | Serves | Units: generic → with the change |
| --- | --- | --- | --- |
| Dot, Gather, BitProduct | 271 (344 with the field-code changes their prices use; about 390 in the Stwo branch) | all five systems | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Using them over BabyBear, KoalaBear, GF(2^64)^3, GF(2^128) | 0 | RISC Zero, SP1, leanVM, Flock | — |
| 31-bit speedup of the field arithmetic | about 540 | M31, BabyBear, KoalaBear in the shapes 2, 3, 2×2 and 3×2; RISC Zero's and SP1's x^4 fields only when re-encoded as 2×2 or with the degree-4 shape below | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Degree-4 fast-path shape (x^4 = c) *(prototype)* | 3, on top of the 31-bit speedup | RISC Zero, SP1 as built | extension product 5,766 → 4,436; Dot element 1,577 → 158 |
| 2×3 fast-path shape *(prototype)* | 3, on top of the 31-bit speedup | KoalaBear^6 (SP1 at 128 bits) | extension product 11,174 → 7,324; Dot element 4,547 → 230 |
| Degree-5 and degree-6 binomial shapes *(prototype)* | 31, on top of the 31-bit speedup | BabyBear^5, BabyBear^6 and M31^6 as x^6 = c | degree 6: extension product 9,074 → 6,204; Dot element 3,392 → 284 |
| `OpPoseidon2Define` + `OpPoseidon2` (field, width, rounds and constants as parameters) *(prototype)* | 173 | RISC Zero, SP1, other Plonky3-style systems | permutation in script → opcode: RISC Zero (BabyBear, width 24) 1,283,003 → 14,100; SP1 (KoalaBear, width 16) 675,647 → 8,140 |
| Poseidon2 as a hash choice in `OpHashChain` and `OpMerkleMultiVerify` *(prototype)* | about 90 (34, and about 56 shared with the Keccak tag) | RISC Zero, SP1 | a Merkle step at the permutation price (+100 per hash in `OpMerkleMultiVerify`) |
| `OpKeccakF1600` (raw permutation, 200-byte state) *(prototype)* | 16 | leanVM's transcript | 597,075 → 2,000 |
| `OpKeccak256` and a Keccak hash tag *(prototype)* | 17 (and the shared tag code) | leanVM's Merkle trees | 615,935 → about 3,400 per Keccak-f |
| Binary fast path (GF(2^64), GF(2^128) and towers over them) *(prototype)* | 237 | leanVM, Flock | GF(2^64)^3 product 8,481,526 → 6,174, Dot element 4,663,336 → 1,797; GF(2^128) product 2,536,718 → 3,516, Dot element 1,393,665 → 340 |

The prototypes are on [`proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field), on top of `stwo-vector-opcodes` (`6bdd762`), priced as the existing opcodes were (`measure_relative`, worst case of repeated runs). Poseidon2 matches RISC Zero's vectors and Plonky3 0.8.0's default instances; real Merkle openings of RISC Zero (350), SP1 (22) and leanVM (222) are accepted and rejected with a changed root. The fast paths give the same bytes as the generic path (property tests). Details: [bench/proto/RESULTS.md](bench/proto/RESULTS.md).

## The other four of the seven

What each saves when it is added to the other six, in compute mass, as measured or counted in the same benchmark; "n.a.": no use in that system. Stwo's column is its 128.1-bit proof with the 31-bit speedup, from [stwo-one-transaction.md](stwo-one-transaction.md)'s measurements (not rerunnable from bench/); the others are at the settings of [opcode-generality-benchmark.md](opcode-generality-benchmark.md#systems-and-proofs).

| Opcode | Stwo | RISC Zero | SP1 | leanVM | Flock |
| --- | --- | --- | --- | --- | --- |
| OpFieldBatchInv | 0.134M (against #1195's OpFieldInv) | none (6 witness inverses checked with one BitProduct are cheaper; saves 4,000 bytes) | at most 0.007M *(model)* | n.a.: only constants are inverted | none: 43,571 per inverse, against 25,384 for a witness checked by OpFieldMul |
| OpFieldFold | 0.047M | 0.18M | none (Basefold folds 2 → 1; −0.09M) | n.a.: in characteristic 2 its fold is symmetric in the two values | n.a., same reason |
| OpMerkleMultiVerify | 0.067M | n.a.: Poseidon2 trees | n.a.: Poseidon2 trees | 0.02M with the prototype's Keccak tag *(model)* | none: 366 per opening, against 186 by OpHashChain |
| OpFieldReduce | 0.003M | n.a.: challenges are taken from field elements | n.a., same | n.a.: refuses p = 2 | n.a.: refuses p = 2 |

None of the four is tied to Stwo's field or hash, but outside Stwo they save little: OpFieldFold 0.18M for RISC Zero, OpMerkleMultiVerify 0.02M for leanVM with the prototype's Keccak tag *(model)*, OpFieldBatchInv at most 0.007M for SP1 *(model)*, OpFieldReduce nothing. Measured on the four other systems, the compute saved outside Stwo comes from Dot, Gather and BitProduct (and OpFieldFold for RISC Zero). OpFieldFold and OpFieldReduce do not apply to binary fields, and OpMerkleMultiVerify takes only byte hashes (BLAKE2b, BLAKE2s, BLAKE3, SHA-256; the prototype adds Poseidon2 and Keccak tags). Sources: [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#opcodes), [bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md), [bench/sp1/RESULTS.md](bench/sp1/RESULTS.md), [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md), [bench/flock/RESULTS.md](bench/flock/RESULTS.md).

## Whole verifiers with the hash as an opcode *(model)*

Measured part prices and the prototype's prices × each verifier's counts; the script between hash calls is not counted. Compute mass; a block holds 500,000. The fast-path column takes RISC Zero's and SP1's x^4 fields re-encoded as 2×2, which needs the 31-bit speedup. RISC Zero's 1.59M is with the three; [bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md)'s 1.37M is with all 7 and the script around each permutation counted.

| System | With the three | With the three and the optional fast path | What is left |
| --- | --- | --- | --- |
| RISC Zero | 1.59M (3.2 blocks) | 1.21M (2.4 blocks) | Poseidon2 0.80M (5,693 permutations); field arithmetic 0.79M (0.41M with the fast path) |
| SP1 | 4.52M (9.0 blocks) | 3.81M (7.6 blocks) | Poseidon2 3.22M (39,585 permutations); field arithmetic 1.30M (0.58M) |
| leanVM (rate 1/16) | 82.1M (164 blocks) | 5.35M (10.7 blocks) | GF(2^64)^3 products: 75M as Gather table lookups, 2.4M with the fast path; the bytecode pass's 2.4 million lookups, 2.8M |
| Flock (rate 1/4) | 61M (123 blocks) | 18.6M (37 blocks) | GF(2^128) products as Gather table lookups, 43M; the R1CS matrix evaluation's 44.5 million additions, 17.8M |

So with its hash as an opcode none of the four fits one transaction (500,000 compute). What keeps them above it is the number of Poseidon2 calls and the field arithmetic (RISC Zero, SP1), and how the verifier is laid out: leanVM's bytecode pass reads its whole bytecode (6.1 MB), and Flock's matrix evaluation adds up the circuit's sparse matrices. Proof size counts too: SP1's proof is 1.27 MB, about five transactions' worth of bytes. Sources: [bench/proto/RESULTS.md](bench/proto/RESULTS.md), [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md), [bench/flock/RESULTS.md](bench/flock/RESULTS.md); field parts in [opcode-generality-benchmark.md](opcode-generality-benchmark.md).
