# Beyond the three: what other proof systems need

A companion to [opcode-generality-benchmark.md](opcode-generality-benchmark.md), which shows that `OpFieldDot`, `OpGather` and `OpFieldBitProduct` are generic. This page lists what each system needs besides them, mostly its own hash, with the size and price of each addition. The additions are prototypes on [RossKU/rusty-kaspa `proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field); their prices are marked *(prototype)*.

## What each system needs

On top of rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) and the three opcodes. The three take 271 consensus lines by themselves, and 344 with the 73 lines of changes to #1195's field code that their measured prices use (both counted against #1195); in the Stwo branch they are step 1, about 390 lines on top of the 31-bit speedup ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#steps)).

"Required" is an opcode for the system's own hash, which its Merkle trees and transcript use throughout; without it the hash runs in script. "Optional" only makes the field arithmetic cheaper. "At" is the measured proof's setting, in proven bits by the rule of [soundness.py](soundness.py).

| System | At | Required | Optional | Consensus lines beyond the three | Compute with the three: hash in script → hash opcode *(model)* |
| --- | --- | --- | --- | --- | --- |
| Stwo | 96 conjectured (60.4 proven) | nothing: BLAKE2s is in #1195 | 31-bit speedup (about 540) | 0, or about 540 | already native: 0.81 of a block (fits) |
| RISC Zero | native: 48.1 proven | Poseidon2 permutation (173) and Poseidon2 hash tags for `OpHashChain` and `OpMerkleMultiVerify` (about 90, of which about 56 shared with the Keccak tag) | degree-4 fast-path shape (3) | about 263, or 266 | 148 → 3.2 blocks |
| SP1 | native: 82.1 proven | the same Poseidon2 opcode and tags | the same shape | 0 more once RISC Zero's are in | 538 → 9.0 blocks |
| leanVM | 128 proven | `OpKeccakF1600` for its transcript (16), `OpKeccak256` and a Keccak hash tag for its Merkle trees (17), and the shared tag code (about 56) | binary fast path (237) | about 89, or about 326 | 213 → 164 blocks; with the fast path 60 → 10.7 |
| Flock | 121.3 proven (128 by Flock's count) | nothing with its SHA-256 option, as measured: Kaspa has `OpSHA256`. Its default BLAKE3 trees and transcript hash BLAKE3 chaining values and squeeze its XOF, which `OpBlake3` does not compute | binary fast path (the same 237) | 0, or 237 | already native: 123 blocks; with the fast path 37 |

- **At 128 proven bits** RISC Zero and SP1 need a degree-6 secure field and a prover that makes such proofs, which neither has as published. BabyBear^6 as a 3×2 tower takes the 31-bit speedup; KoalaBear^6 as a 2×3 tower takes the prototype's 2×3 shape (3 lines); the degree-5 and degree-6 binomial shapes are 31 lines.
- **Stwo's proven bits** in one transaction need prover changes and more of the seven: 96.3 with the speedup and the three (step 1), 128.1 with the speedup and all seven, about 835 lines beyond the three ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)).
- **The three need no change** for any system: the field is described by the caller. Over binary fields they run correctly without the binary fast path, with Gather doing the products as table lookups (per-product prices measured; whole verifiers a model, 164 blocks for leanVM and 123 for Flock). There Dot and BitProduct pay off only with the binary fast path.

## The changes, measured

| Change | Rust lines added | Serves | Units: generic → with the change |
| --- | --- | --- | --- |
| Dot, Gather, BitProduct | 271 (344 with the field-code changes their prices use; about 390 in the Stwo branch) | all five systems | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Using them over BabyBear, KoalaBear, GF(2^64)^3, GF(2^128) | 0 | RISC Zero, SP1, leanVM, Flock | — |
| 31-bit speedup of the field arithmetic | about 540 | M31, BabyBear, KoalaBear in the shapes 2, 3, 2×2 and 3×2; RISC Zero's and SP1's x^4 fields only when re-encoded as 2×2 or with the degree-4 shape below | see [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) |
| Degree-4 fast-path shape (x^4 = c) *(prototype)* | 3 | RISC Zero, SP1 as built | extension product 5,766 → 4,436; Dot element 1,577 → 158 |
| 2×3 fast-path shape *(prototype)* | 3 | KoalaBear^6 (SP1 at 128 bits) | extension product 11,174 → 7,324; Dot element 4,547 → 230 |
| Degree-5 and degree-6 binomial shapes *(prototype)* | 31 | BabyBear^5, BabyBear^6 and M31^6 as x^6 = c | degree 6: extension product 9,074 → 6,204; Dot element 3,392 → 284 |
| `OpPoseidon2Define` + `OpPoseidon2` (field, width, rounds and constants as parameters) *(prototype)* | 173 | RISC Zero, SP1, other Plonky3-style systems | permutation in script → opcode: RISC Zero (BabyBear, width 24) 1,283,003 → 14,100; SP1 (KoalaBear, width 16) 675,647 → 8,140 |
| Poseidon2 as a hash choice in `OpHashChain` and `OpMerkleMultiVerify` *(prototype)* | about 90 (34, and about 56 shared with the Keccak tag) | RISC Zero, SP1 | a Merkle step at the permutation price (+100 per hash in `OpMerkleMultiVerify`) |
| `OpKeccakF1600` (raw permutation, 200-byte state) *(prototype)* | 16 | leanVM's transcript | 597,075 → 2,000 |
| `OpKeccak256` and a Keccak hash tag *(prototype)* | 17 (and the shared tag code) | leanVM's Merkle trees | 615,935 → about 3,400 per Keccak-f |
| Binary fast path (GF(2^64), GF(2^128) and towers over them) *(prototype)* | 237 | leanVM, Flock | GF(2^64)^3 product 8,481,526 → 6,174, Dot element 4,663,336 → 1,797; GF(2^128) product 2,536,718 → 3,516, Dot element 1,393,665 → 340 |

The prototypes are on [`proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field), on top of `stwo-vector-opcodes` (`6bdd762`), priced as the existing opcodes were (`measure_relative`, worst case of repeated runs). Poseidon2 matches RISC Zero's vectors and Plonky3 0.8.0's default instances; real Merkle openings of RISC Zero (350), SP1 (22) and leanVM (222) are accepted and rejected with a changed root. The fast paths give the same bytes as the generic path (property tests). Details: [bench/proto/RESULTS.md](bench/proto/RESULTS.md).

## Whole verifiers with the hash as an opcode *(model)*

Measured part prices and the prototype's prices × each verifier's counts; the script between hash calls is not counted. Compute mass; a block holds 500,000.

| System | With the three | With the three and the optional fast path | What is left |
| --- | --- | --- | --- |
| RISC Zero | 1.59M (3.2 blocks) | 1.21M (2.4 blocks) | Poseidon2 0.80M (5,693 permutations); field arithmetic 0.79M (0.41M with the fast path) |
| SP1 | 4.52M (9.0 blocks) | 3.81M (7.6 blocks) | Poseidon2 3.22M (39,585 permutations); field arithmetic 1.30M (0.58M) |
| leanVM (rate 1/16) | 82.1M (164 blocks) | 5.35M (10.7 blocks) | GF(2^64)^3 products: 75M as Gather table lookups, 2.4M with the fast path; the bytecode pass's 2.4 million lookups, 2.8M |
| Flock (rate 1/4) | 61M (123 blocks) | 18.6M (37 blocks) | GF(2^128) products as Gather table lookups, 43M; the R1CS matrix evaluation's 44.5 million additions, 17.8M |

So with its hash as an opcode none of the four fits one transaction (500,000 compute). What keeps them above it is the number of Poseidon2 calls and the field arithmetic (RISC Zero, SP1), and how the verifier is laid out: leanVM's bytecode pass reads its whole bytecode (6.1 MB), and Flock's matrix evaluation adds up the circuit's sparse matrices. Proof size counts too: SP1's proof is 1.27 MB, about five transactions' worth of bytes. Sources: [bench/proto/RESULTS.md](bench/proto/RESULTS.md), [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md), [bench/flock/RESULTS.md](bench/flock/RESULTS.md); field parts in [opcode-generality-benchmark.md](opcode-generality-benchmark.md).
