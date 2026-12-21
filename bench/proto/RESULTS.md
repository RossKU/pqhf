# Prototype opcodes for the hash and field rows: results

Prototypes of the opcodes the [benchmark](../../opcode-generality-benchmark.md) asks about, priced the way the existing opcodes were priced: `price_bench.rs`'s `measure_relative` (each case timed against Schnorr verifications in the same loop, 25 repetitions; a price must be at least 1.5 × the measured time in units where one Schnorr verification is 100,000, so the printed need/charged must stay below 1). Rust 1.95.0, `--release`; each case was run two to five times and the worst ratio is reported.

Code: [RossKU/rusty-kaspa `proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field), on `stwo-vector-opcodes` (`6bdd762`): commits `41811c3` (the prototypes) and `48fbbf2` (OpKeccakF1600, prices). Rerun: [`run.sh`](run.sh); measured rows in [`proto-prices.txt`](proto-prices.txt) and [`proto-openings.txt`](proto-openings.txt). Lines are consensus code only: non-blank, non-comment lines outside `#[cfg(test)]`.

## Summary

| Opcode or change | Consensus lines added | Unit | Without → with the change (units) | Systems |
| --- | --- | --- | --- | --- |
| `OpPoseidon2Define` + `OpPoseidon2` (parameterized permutation) | 173 (133 permutation, 40 opcodes and `Field` plumbing) | one permutation | RISC Zero (BabyBear t = 24): 1,283,003 → **14,100**; SP1 (KoalaBear t = 16): 675,647 → **8,140**; BabyBear t = 16: **8,852** | RISC Zero, SP1, any Plonky3 Poseidon2 (BabyBear, KoalaBear, M31; t = 8 to 24) |
| Poseidon2 as hash tags 5, 6 of `OpHashChain` / `OpMerkleMultiVerify` (2-to-1 compression; leaf sponge) | 34 in `poseidon2.rs` + the shared `ChainHash` (46) and wrappers (about 10) | one Merkle step | per permutation as above (+100 per hash in OpMerkleMultiVerify) | RISC Zero, SP1 |
| `OpKeccakF1600` (raw permutation, 200-byte state) | 16 | one Keccak-f[1600] | 597,075 → **2,000** (1,800 + the 200-byte push) | leanVM (duplex transcript) |
| `OpKeccak256` + Keccak-256 as hash tag 4 | 17 (+ the shared `ChainHash`) | one Keccak-f in a Merkle opening | 615,935 → **3,400** (Merkle step 3,100) | leanVM (Merkle trees) |
| Degree-4 binomial fast shape (x^4 = c) | **3** | extension mul; one Dot element (ext × ext) | 5,766 → **4,436**; 1,577 → **158** (2×2 tower: 4,916; 170) | RISC Zero (BabyBear x^4 = −11), SP1 (KoalaBear x^4 = 3) |
| 2×3 fast shape | 3 | extension mul; Dot element | 11,174 → 7,324; 4,547 → 230 | KoalaBear^6 (u² = 3, v³ = 1 + u), SP1 at 128 bits |
| Degree-5 and degree-6 binomial fast shapes | 31 (u128 accumulation, own vector price) | extension mul; Dot element | deg 5: 7,270 → 5,240; 2,402 → 236. deg 6: 9,074 → 6,204; 3,392 → 284 | BabyBear^5 (x^5 = 2), degree-6 fields |
| Binary fast path (GF(2^64), GF(2^128) by carry-less multiplication, and towers over them) | 237 (123 arithmetic, 98 lifting GF(2) operands, 16 dispatch) | extension mul; Dot element | GF(2^64)^3: 8,481,526 → **6,174**; 4,663,336 → **1,797**. GF(2^128): 2,536,718 → **3,516**; 1,393,665 → **340** | leanVM, Flock |

"Without" for the hash rows is the measured scripted cost per permutation (with Dot, Gather, BitProduct) from the benchmark; for the field rows the generic-path price of the same opcode (OpFieldMul with its output push; one more OpFieldDot element). The benchmark's `field-prices.txt` harness reads operands from the payload, which adds 2 units per OpFieldMul and 2 per operand byte to a Dot element (5,768 and 1,642 for BabyBear^4 generic; 4,438 and 223 for the degree-4 shape in that harness).

## Poseidon2

| Opcode | What |
| --- | --- |
| `OpPoseidon2Define` (0xec) | takes the parameters: width t (8 to 24, step 4), S-box x^d (3, 5, 7), rf full and rp partial rounds, M4 (external matrix circ(2·M4, M4, ...)), the internal matrix c·J + diag(v), round constants; over the base prime of the defined field (2^24 < p < 2^31); stays defined with the field |
| `OpPoseidon2` (0xed) | permutes a t-word state on the stack |
| `OpHashChain` / `OpMerkleMultiVerify` tag 5, 6 | nodes by the 2-to-1 compression perm(left ‖ right ‖ 0…)[..8]; leaves by the overwrite sponge of rate t − 8 (tag 5 Plonky3's padding-free sponge, tag 6 RISC Zero's zero-padded tail) |

Price (units) = 1,500 + 6 × (S-box multiplications: (rf·t + rp) × 2, 3, 4 for d = 3, 5, 7) + 16 × (rf + 1)·t + 8 × rp·t; `OpPoseidon2Define` 1,500 + 1 per byte (700 to 1,028 bytes, once per script).

| Instance | Used by | Price per permutation | Per Merkle-path step (OpHashChain / OpMerkleMultiVerify) | Worst need/charged | Without the opcode: scripted, per permutation (+ Dot, Gather, BitProduct / base) |
| --- | --- | --- | --- | --- | --- |
| BabyBear t = 24, x^7, 8 + 21 | RISC Zero | **14,100** | 14,100 / 14,200 | 0.72 | 1,283,003 / 11,277,212 |
| KoalaBear t = 16, x^3, 8 + 20 | SP1 (its own constants; Plonky3's default has the same counts) | **8,140** | 8,140 / 8,240 | 0.69 | 675,647 / 6,456,452 |
| BabyBear t = 16, x^7, 8 + 13 | Plonky3 default | **8,852** | 8,852 / 8,952 | 0.72 | |
| KoalaBear t = 24, x^3, 8 + 23 | Plonky3 default | 11,952 | 11,952 / 12,052 | 0.69 | |
| M31 t = 16, x^5, 8 + 14 | Plonky3 default | 8,152 | 8,152 / 8,252 | 0.70 | |
| M31 t = 24, x^5, 8 + 22 | Plonky3 default | 13,032 | 13,032 / 13,132 | 0.79 | |

- A bare `OpPoseidon2` also charges its output push (4·t units: +64 or +96). OpHashChain charges the permutation price per step (plus its 32-byte output once); OpMerkleMultiVerify 5,000 per call plus (permutation + 100) per hash, leaves included (`ceil(words / (t − 8))` permutations per leaf).
- Measured time: about 1.2 µs (BabyBear t = 16), 1.5 µs (KoalaBear t = 16), 2.0 to 2.3 µs (t = 24) per permutation; scalar code, no SIMD.
- SP1 at 128 bits, 326 Poseidon2 per query: 326 × 8,240 = **2.69M units** (26.9K compute mass) per query in OpMerkleMultiVerify, plus 5,000 per call *(model)*.

On the systems' real Merkle openings (`proto_parts.rs`; every opening accepted, a changed root rejected; per opening including OpMerkleMultiVerify's fixed 5,000):

| Openings | Count | Units per opening | Permutations per opening | Units per permutation | Script bytes |
| --- | --- | --- | --- | --- | --- |
| RISC Zero, tag 6 | 350 | 219,017 | 15.0 | 14,601 | 1,662 |
| SP1 Basefold input openings, tag 5 (SP1's own constants, c ≠ 1; its permutation test vector matches) | 2 | 237,070 | 28.0 | 8,466 | 1,665 |
| SP1 Basefold fold openings, tag 5 | 20 | 108,893 | 12.5 | 8,711 | 1,186 |

Whole verifiers *(model: the permutation counts of the benchmark × these prices; the glue between transcript permutations is not counted)*:

| System | Permutations | Poseidon2 in script (+ three opcodes) | Poseidon2 with the opcode | Field parts (three opcodes / fast path) | Whole verifier with the opcode | Whole verifier, Poseidon2 in script |
| --- | --- | --- | --- | --- | --- | --- |
| RISC Zero | 5,693 | 7,304M units | 80M units | 79M / 41M (not scripted: 8M / 7M) | 159M / 121M units = 1.59M / 1.21M compute mass, **3.2 / 2.4 blocks** | 148 blocks |
| SP1 | 39,585 | 26,746M units | 322M units | 130M / 58M (not scripted: 101M / 37M) | 452M / 380M units = 4.5M / 3.8M compute mass, **9.0 / 7.6 blocks** | 538 blocks |

Field parts: the scripted parts of [../risc0/RESULTS-field.md](../risc0/RESULTS-field.md) and [../sp1/RESULTS-field.md](../sp1/RESULTS-field.md) and the work they leave out, priced from counts *(model)*; fast path: the field re-encoded as a 2×2 tower (measured; the degree-4 shape below is slightly cheaper).

Tests: RISC Zero (risc0-zkp 3.0.6): its own vector (0..23), 200 random states against `poseidon2_mix`, `unpadded_hash` over 0 to 100 elements against the tag-6 sponge, `hash_pair` against the compression. Plonky3 0.8.0 default instances (`p3-vectors/` writes [`p3_poseidon2_vectors.json`](p3_poseidon2_vectors.json); BabyBear, KoalaBear, M31 at t = 16 and 24; the generator checks M_E = circ(2·M4, M4, …) and M_I = c·J + diag(v)): 8 permutations, the padding-free sponge over 9 lengths and 4 compressions each. In scripts: OpPoseidon2 twice in a row (plain field and BabyBear^4), OpHashChain and OpMerkleMultiVerify (tag 6, one opening of depth 5; two openings of two leaves sharing nodes) against risc0-zkp's roots, tampered roots rejected. Rejected: bad header, short or long parameters, constants ≥ p, a non-31-bit field, a state of the wrong width or with a word ≥ p, compression input over the width or not whole words, no field or no instance defined.

## Keccak

| Opcode | What | Price (units) |
| --- | --- | --- |
| `OpKeccakF1600` (0xee) | Keccak-f[1600] on a 200-byte state (25 little-endian lanes), as leanVM's duplex transcript uses it; RustCrypto's `keccak` crate (already in the workspace) | 1,800 (+200 for the pushed state) |
| `OpKeccak256` (0xeb) | Keccak-256 of a stack element (`sha3` crate, already in the workspace) | 1,000 + 3,000 per 136-byte block |
| `OpHashChain` / `OpMerkleMultiVerify` tag 4 | Keccak-256 as a hash choice: leanVM's leaves keccak256(leaf) and nodes keccak256(left ‖ right) | 3,000 per block (+100 per hash in OpMerkleMultiVerify) |

Worst need/charged: OpKeccakF1600 0.79, OpKeccak256 0.40, OpHashChain tag 4 0.61 (depth 1) and 0.42 (depth 22). The per-block price is set so that every case stays below 1: at 2,000 per block the depth-1 chain needs up to 1.3, at 3,000 0.61. Time: about 0.35 to 0.6 µs per Keccak-f.

On leanVM's real Merkle openings (Keccak-256 leaves of 512 to 384 bytes and 21 to 22 levels; every opening accepted, a changed root rejected):

| Openings | Count | Units per opening | Keccak-f per opening | Units per Keccak-f | Without the opcode: per Keccak-f, scripted in bit lanes (base / with Gather) |
| --- | --- | --- | --- | --- | --- |
| level 0 | 112 | 87,832 | 26 | 3,378 | 794,781 / 615,935 |
| level 1 | 45 | 81,412 | 24 | 3,392 | 777,268 / 615,275 |
| levels 2 to 4 | 65 | 71,920 to 78,248 | 21 to 23 | 3,402 to 3,424 | |

*(model)* leanVM's 5,101 Keccak-f at rate 1/4, whose openings these are (4,120 in Merkle openings in OpMerkleMultiVerify at about 3,400, 979 in the transcript and grinding at 2,000 plus glue): about 16M units, 0.16M compute mass, against 3,142M units in script (Gather form); the script falls from 30 KB per permutation to about 1 KB per opening.

Tests: Keccak-256 of "" and "abc" (the standard vectors) and of 300 other lengths up to 4,096 bytes against a Keccak-f written from the specification; Keccak-f[1600] of the zero state against the Keccak team's intermediate values, applied twice, and a random state; wrong state lengths rejected; OpHashChain and OpMerkleMultiVerify with tag 4 against the same reference; leanVM's 222 real openings.

## Fast-path shapes (31-bit fields)

The degree-4 shape reuses `Shape<K1, K2>` as it is: three lines (an enum variant, its dispatch arm, its recognition arm). Its multiplication is the existing level-1 kernel with K1 = 4; a coefficient sums at most four products below 2^62 (p < 2^31), which fits u64 without a change. Its price is the existing word-path formula (OpFieldMul 2,900 + 80 per base multiplication; a Dot element 120 + 2 per base multiplication), with 19 base multiplications against the 2×2 tower's 25. Degrees 5 and 6 sum up to six products, so they take a u128 kernel (16 lines) and twice the per-multiplication vector price (4), set from measurement; 2×3 reuses the K2 = 3 schoolbook path, three lines.

| Field | OpFieldMul | Dot element ext × ext | ext × base | Worst need/charged (all field opcodes) |
| --- | --- | --- | --- | --- |
| BabyBear^4, x^4 = 11 (generic → fast) | 5,766 → 4,436 | 1,577 → 158 | 340 → 128 | 0.40 |
| KoalaBear^4, x^4 = 3 | 5,766 → 4,436 | 1,577 → 158 | 340 → 128 | 0.40 |
| the same field as a 2×2 tower (already fast) | 4,916 | 170 | 128 | |
| KoalaBear^6, 2×3 (u² = 3, v³ = 1 + u) | 11,174 → 7,324 | 4,547 → 230 | 505 → 132 | 0.80 |
| BabyBear^5, x^5 = 2 | 7,270 → 5,240 | 2,402 → 236 | 422 → 140 | 0.67 |
| BabyBear^6, x^6 = 31 / M31^6, x^6 = 5 | 9,074 → 6,204 | 3,392 → 284 | 505 → 144 | 0.78 |

Tests: the existing property test (every field opcode, fast against the generic path on the same descriptor, outcomes and errors identical, special values 0, 1, p − 1, non-canonical) over 10 more towers: BabyBear x^4 = −11, KoalaBear x^4 = 3, M31 x^4 = −1, KoalaBear and M31 degree 5, BabyBear and M31 degree 6, KoalaBear 2×3 (twice, with p − 1 constants), M31 2×3, and a trinomial that must stay generic; RISC Zero's BabyBear^4 against risc0-core.

## Binary fast path

A p = 2 tower whose first level is GF(2^64) or GF(2^128) in polynomial basis with a reduction polynomial of degree below k/2 (leanVM's x^64 = x^4 + x^3 + x + 1, Flock's x^128 = x^7 + x^2 + x + 1) runs on 64- and 128-bit words: carry-less multiplication by integer multiplications with gaps (portable, 25 multiplications per 64 × 64 product; Karatsuba for 128), reduction by shifts. Higher levels (leanVM's y^3 = y + 1) use the generic tower code over these words. GF(2) operands mixed with higher levels are widened to words; GF(2)-only operations, inversion and OpFieldReduce stay on the generic path. The descriptor needs no change: the fast path is recognized from it. A Binius-style canonical tower (levels of degree 2) is not recognized (it would need its own tower kernel).

| Field | OpFieldMul | Dot element ext × ext | ext × first level | ext × GF(2) (an addition) | Worst need/charged |
| --- | --- | --- | --- | --- | --- |
| GF(2^64)^3 (leanVM), generic → fast | 8,481,526 → 6,174 | 4,663,336 → 1,797 | 1,076,140 → 422 | 15,850 → 422 | 0.63 |
| GF(2^128) (Flock) | 2,536,718 → 3,516 | 1,393,665 → 340 | | 10,570 → 340 | 0.61 |
| GF(2^64) | 655,108 → 3,158 | 358,720 → 147 | | 640 → 147 | 0.85 |

Prices: GF(2^64) multiplication 250 units, GF(2^128) 600, the generic tower formula above them. Tests: property test (all field opcodes, fast against the generic path, outcomes and errors identical, GF(2) operands valid and invalid) over 10 binary towers including reducible polynomials and towers that must stay generic; GF(2^64) and GF(2^128) multiplication against a bitwise reference for four reduction polynomials (500 products each); the existing AES-field, GF(2^128) and Binius tests.

*(model)* With these prices, the whole verifiers of the binary-field systems, with the three and the hash as opcodes: leanVM (rate 1/16) 5.35M compute mass, 10.7 blocks, of which the bytecode pass's lookups 2.8M and the products 2.4M (82.1M, 164 blocks, with the generic binary prices and Gather table products; [../leanvm/RESULTS.md](../leanvm/RESULTS.md)); Flock (Slim) 18.6M, 37 blocks, of which the R1CS matrix evaluation's 44.5 million additions 17.8M (61M, 123 blocks, with Gather table products; [../flock/RESULTS.md](../flock/RESULTS.md)). Additions are OpXor in both (74 units on GF(2^64)^3 with the operand picks, 40 on GF(2^128)), not Dot elements with a GF(2) operand (422 and 340 units).
