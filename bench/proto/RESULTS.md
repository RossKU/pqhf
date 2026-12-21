# Prototype opcodes for the hash and field rows: results

Prototypes of the opcodes the [benchmark](../../opcode-generality-benchmark.md) asks about, priced the way the existing opcodes were priced: `price_bench.rs`'s `measure_relative` (each case timed against Schnorr verifications in the same loop, 25 repetitions; a price must be at least 1.5 × the measured time in units where one Schnorr verification is 100,000, so the printed need/charged must stay below 1). Same machine as the benchmark (Windows 11, Rust 1.95.0, `--release`); the machine was shared with other jobs (CPU about 60% busy), so each case was run three to five times and the worst ratio is reported.

Code: `RossKU/rusty-kaspa` branch `proto-hash-field` from `stwo-vector-opcodes` `6bdd762` (not pushed).

Status: **Poseidon2 measured.** Keccak, the fast-path shapes and the binary path are implemented and tested; their prices follow below as they are measured.

## Poseidon2

| Opcode | What | Lines (consensus) |
| --- | --- | --- |
| `OpPoseidon2Define` (0xec) | takes the parameters: width t (8 to 24, step 4), S-box x^d (3, 5, 7), rf full and rp partial rounds, M4 (external matrix circ(2·M4, M4, ...)), the internal matrix c·J + diag(v), round constants; over the base prime of the defined field (2^24 < p < 2^31); stays defined with the field | ~15 opcode + 15 in `Field` |
| `OpPoseidon2` (0xed) | permutes a t-word state on the stack | (shared) `field/poseidon2.rs` ~135 |
| `OpHashChain` / `OpMerkleMultiVerify` tag 5, 6 | Poseidon2 as a hash choice: nodes by the 2-to-1 compression perm(left ‖ right ‖ 0…)[..8]; leaves by the overwrite sponge of rate t − 8 (tag 5 Plonky3's padding-free sponge, tag 6 RISC Zero's zero-padded tail) | ~45 in `poseidon2.rs` + ~60 in `opcodes` (shared with Keccak's tag 4) |

Generic: one parameter set covers RISC Zero (BabyBear, t = 24, HL M4, c = 1), Plonky3's defaults (BabyBear, KoalaBear, M31; t = 16, 24) and SP1 (KoalaBear t = 16 with c ≠ 1). Price (units) = 1,500 + 6 × (S-box multiplications: (rf·t + rp) × 2, 3, 4 for d = 3, 5, 7) + 16 × (rf + 1)·t + 8 × rp·t; `OpPoseidon2Define` 1,500 + 1 per byte (700 to 1,028 bytes, once per script).

| Instance | Used by | Price per permutation (units) | Per Merkle-path step (2-to-1) | Worst need/charged | Before: scripted, per permutation (+ Dot, Gather, BitProduct / base) |
| --- | --- | --- | --- | --- | --- |
| BabyBear t = 24, x^7, 8 + 21 | RISC Zero | **14,100** | 14,100 in OpHashChain, 14,200 in OpMerkleMultiVerify | 0.72 | 1,283,003 / 11,277,212 |
| KoalaBear t = 16, x^3, 8 + 20 | SP1 (Plonky3 default constants; SP1's own constants have the same counts) | **8,140** | 8,140 / 8,240 | 0.69 | 675,647 / 6,456,452 |
| BabyBear t = 16, x^7, 8 + 13 | Plonky3 default | **8,852** | 8,852 / 8,952 | 0.72 | |
| KoalaBear t = 24, x^3, 8 + 23 | Plonky3 default | 11,952 | 11,952 / 12,052 | 0.69 | |
| M31 t = 16, x^5, 8 + 14 | Plonky3 default | 8,152 | 8,152 / 8,252 | 0.70 | |
| M31 t = 24, x^5, 8 + 22 | Plonky3 default | 13,032 | 13,032 / 13,132 | 0.79 | |

- A bare `OpPoseidon2` also charges its output push (4·t units: +64 or +96). OpHashChain charges the permutation price per step (plus its 32-byte output once); OpMerkleMultiVerify 5,000 per call plus (permutation + 100) per hash, leaves included (`ceil(words / (t − 8))` permutations per leaf).
- Measured time on this machine: about 1.2 µs (BabyBear t = 16), 1.5 µs (KoalaBear t = 16), 2.0 to 2.3 µs (t = 24) per permutation; scalar code, lazy reduction, no SIMD.
- Per query at 128 bits for SP1 (326 Poseidon2 per query): 326 × 8,240 = **2.69M units** (26.9K compute mass) per query in OpMerkleMultiVerify, plus 5,000 per call.
- Whole verifiers *(model: the permutation counts of the benchmark × these prices; the glue between transcript permutations is not counted)*:

| System | Permutations | Poseidon2 now (+ three opcodes) | Poseidon2 with the opcode | Field parts (three opcodes / fast path) | Whole verifier |
| --- | --- | --- | --- | --- | --- |
| RISC Zero | 5,693 | 7,304M units | 80M units | 70M / 34M | 150M / 114M units = 1.5M / 1.1M compute mass, **3.0 / 2.3 blocks** (was 148) |
| SP1 | 39,585 | 26,746M units | 322M units | 130M / 58M | 452M / 380M units = 4.5M / 3.8M compute mass, **9.0 / 7.6 blocks** (was 538) |

### Tests

- RISC Zero (risc0-zkp 3.0.6, the crate the opcodes already depend on): its own test vector (0..23), 200 random states against `poseidon2_mix`, `unpadded_hash` over 0 to 100 elements against the tag-6 sponge, `hash_pair` against the compression; in scripts, `OpPoseidon2` (twice in a row, plain field and BabyBear^4), OpHashChain and OpMerkleMultiVerify (tag 6: one opening of depth 5; two openings of two leaves sharing nodes) against roots computed by risc0-zkp, tampered roots rejected.
- Plonky3 0.8.0's default instances (`p3-vectors/`, which writes [`p3_poseidon2_vectors.json`](p3_poseidon2_vectors.json)): BabyBear, KoalaBear and M31 at t = 16 and 24; the parameters read from Plonky3's public constants and its linear layers (the generator checks M_E = circ(2·M4, M4, …) and M_I = c·J + diag(v)); 8 permutations each (including 0..t−1 and all p − 1), the padding-free sponge over 9 lengths (0 to 100) and 4 compressions each, all equal.
- Rejected: bad header (width, degree, rounds), short or long parameters, constants ≥ p, a non-31-bit field, a state of the wrong width or with a word ≥ p, compression input over the width or not whole words, no field or no instance defined.
