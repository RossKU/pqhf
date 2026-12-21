# SP1: native parameters and 128 proven bits

SP1 Hypercube's compressed proof, verified by SP1's own `SP1CompressedVerifierRaw` with operation counters; its dominant parts written as Kaspa scripts and run on the proof's values ([README](../README.md), [run.sh](run.sh)). "128 proven bits" is classical security (NIST category 1), counted with proven bounds only, no proximity-gap conjecture; quantum 128 bits (category 5) is out of scope.

## In short

| | Native (as SP1 builds it) | 128 proven bits *(model)* |
| --- | --- | --- |
| Query rule (SP1's own: unique-decoding FRI) | 124 queries, blowup 4, 16-bit PoW, target 100 bits | 166 queries, blowup 4, 16-bit PoW |
| Secure field | KoalaBear^4 (about 2^124) | KoalaBear^6 as a 2×3 tower (about 2^186) |
| Poseidon2 permutations | 39,585 (measured) | 56,534 (326 per query) |
| Proof | 1,272,546 bytes, 5.1 blocks of transient mass | about 1,770,000 bytes, 7.1 blocks |
| Compute, base opcodes | 2,567M (5,133 blocks) | 3,667M (7,334 blocks) |
| Compute, + Dot, Gather, BitProduct | 269M (538 blocks); 268M with the 2×2 encoding | 385M (770 blocks); 383M with a 2×3 fast-path shape |
| Fits one transaction? | no | no |

Compute mass is execution only (units / 100); a block holds 500,000 compute and 1,000,000 transient mass (4 per byte).

## 128 proven bits: what it takes

- **Queries.** SP1 counts queries in the unique-decoding regime (`unique_decoding_queries` in `sp1-primitives`): each query gives −log2((1 + ρ)/2) = 0.678 bits at blowup 4, plus 16 bits of PoW. Its target of 100 bits gives the 124 queries of the proof; 128 bits gives 166. A chain of up to 8 proofs (union bound) would need 131 bits each, 170 queries.
- **Field.** The field-dependent rounds (Basefold's batching and 20 folds at about n/|F| each with n = 2^22, LogUp's sum over about 2^25 terms) are bounded near 98 bits with KoalaBear^4 *(model; SP1's own count covers the query rounds)*, so 128 proven bits need a larger extension. KoalaBear has no cubic binomial (3 does not divide p − 1 = 2^24 · 127), so the 31-bit fast path's degree-3 and 3×2 shapes do not exist for it. Degree 6 is a 2×3 tower (u² = 3, v³ = 1 + u; about 160 bits *(model)*), which the fast path does not take; degree 8 (x^8 = 3, or 2×2×2) is the other choice.
- **Prover.** SP1 cannot produce this proof: its recursion circuits fix KoalaBear^4 and the 124-query configuration (the recursion verifying keys depend on them). The 128-bit column therefore takes the parts measured on the native proof and scales the counts: 326 Poseidon2 permutations per query instead of 306 (a fold leaf of two degree-6 values is two sponge blocks), the transcript's extension elements absorbed as 6 words instead of 4, the field parts at degree-6 prices.

## Opcodes and hashes (compute saved by each, or the cost of each hash part)

| Row | Native (124 queries, KoalaBear^4) | 128 proven bits (166 queries, KoalaBear^6) |
| --- | --- | --- |
| OpFieldDot | +2,021M (measured per Poseidon2 permutation × 39,585) | +2,886M *(model: measured per permutation × 56,534)* |
| OpGather | about +0: no use in Poseidon2 (the x^3 S-box needs no interleaving); elsewhere it only selects and lifts operands in field parts that are 0.5% of the total | about +0, same reason |
| OpFieldBitProduct | +280M (measured per permutation × count) | +399M *(model)* |
| OpFieldBatchInv | no use in the folds: their inverses are 1/x of points known from the query index, made by OpFieldBitProduct over an inverted table (measured in the OpFieldFold form); the 128 extension inversions of LogUp GKR, batched, save at most 0.007M *(model)* | at most 0.014M *(model)* |
| OpFieldFold | none: −0.09M (measured: 259,078 units per query with it against 185,567 without). It folds 2^s → 1 per call; Basefold folds 2 → 1, and the vector form does all 20 rounds of a query in a few calls | −0.12M *(model)* |
| OpMerkleMultiVerify | not applicable: SP1's Merkle trees hash with Poseidon2; the opcode takes BLAKE2b, BLAKE2s, BLAKE3 and SHA-256 | not applicable |
| OpFieldReduce | not applicable: the transcript is a Poseidon2 duplex over field elements; no bytes are reduced to the field | not applicable |
| 31-bit speedup | −0.71M with the 2×2 encoding (field parts 1.30M → 0.58M; scripted parts measured, the rest priced) | 0: KoalaBear^6 has no fast-path shape. A 2×3 shape would save 2.4M *(model)* |
| Hash: Poseidon2 (KoalaBear, width 16) | 2,556M with base opcodes; 267.5M with the three, 99.5% of the verifier (39,585 permutations at 675,647 units, measured) | 3,650M; 382.0M with the three, 99.2% *(model)* |
| Hash: BLAKE2s | not used | not used |
| Hash: Keccak-256 | not used | not used |
| Hash: SHA-256 or BLAKE3 | one hash of the public values (either is accepted): one native opcode, negligible | same |
| Binary-field arithmetic | not applicable (prime field) | not applicable |
| **Total** | 2,567M (5,133 blocks) with base opcodes; 269M (538 blocks) with the three; 268M with the 2×2 encoding. Does not fit one transaction: 538 times the compute limit, and the proof alone is 5.1 times the transient limit | 3,667M (7,334 blocks); 385M (770 blocks) with the three; 383M with a 2×3 shape *(model)*. Does not fit: 770 times the compute limit, the proof 7.1 times the transient limit |

## Parts (measured on the native proof)

Every part runs on values SP1's verifier read or computed for the proof, gives the same values, and rejects the payload with one byte changed. Units per part.

| Part | Count (native) | Base opcodes | + Dot, Gather, BitProduct | + the three, OpFieldFold for the folds | Same, 2×2 encoding (fast path) |
| --- | --- | --- | --- | --- | --- |
| Poseidon2 permutation (Merkle paths, leaves, transcript) | 39,585 | 6,456,452 | 675,647 | 675,647 | 675,647 (base field) |
| Basefold folds, per query (20 rounds) | 124 | 670,156 | 185,567 | 259,078 | 141,745 (202,516 with OpFieldFold) |
| Batched input openings, per query (86 columns) | 124 | 843,705 | 45,143 | 45,143 | 27,109 |
| Jagged sumcheck (27 rounds) | 1 | 857,969 | 267,710 | 267,710 | 81,608 |
| Other field work: jagged evaluation, LogUp GKR, zerocheck, prefix-sum checks *(model)* | 1 | 907.1M | 100.9M | 100.9M | 37.4M |

Without one of the three, per Poseidon2 permutation (measured): Dot 5,780,804, BitProduct 1,381,599; Gather has no use there. The "other" row prices the operations SP1's verifier counted in the unscripted phases at single-opcode units (base) and OpFieldDot element units (vector) *(model)*. At 128 bits the scripted parts are scaled to KoalaBear^6 prices by their dominant operation's price ratio *(model)*.

## Field prices (measured)

| Field | Bits | OpFieldMul ext×ext | ext×base | OpFieldAdd | Dot element ext×ext | ext×base |
| --- | --- | --- | --- | --- | --- | --- |
| KoalaBear^4, x^4 = 3, one level (SP1 today) | 124.0 | 5,768 | 5,768 | 3,918 | 1,642 | 380 |
| KoalaBear^4 as 2×2 (u² = 3, v² = u) | 124.0 | 4,918 | 4,918 | 3,518 | 235 | 168 |
| KoalaBear^6 as 2×3 (u² = 3, v³ = 1 + u) | 185.9 | 11,176 | 11,176 | 4,426 | 4,643 | 561 |
| KoalaBear^8, x^8 = 3, one level | 247.9 | 13,584 | 13,584 | 4,934 | 5,996 | 742 |
| KoalaBear^8 as 2×2×2 | 247.9 | 21,684 | 21,684 | 4,934 | 10,451 | 742 |

Only the 2×2 row takes the 31-bit fast path. A 2×3 fast-path shape (not in the opcodes) would price a degree-6 product as 55 base multiplications on the 31-bit kernels *(model, used in the matrix)*.

## How measured

- SP1: succinctlabs/sp1 commit `78c8c10` (workspace 6.10.0, Hypercube); Plonky3 0.4.3-succinct (`p3-field`, `p3-koala-bear`, `p3-poseidon2`) patched only to count operations ([instrument.py](instrument.py)), SP1's verifier crates only to mark phases and record values ([phases.py](phases.py)). The proof: SP1's CPU prover on the prebuilt Fibonacci ELF (`sp1-gpu/crates/prover_components/programs/fibonacci`, n = 1000), WSL Ubuntu 24.04, Rust 1.100.1, about 4 minutes and 16 GB. Rejected with one byte changed (8 positions) and with another verifying-key hash.
- Kaspa scripts: RossKU/rusty-kaspa branch `stwo-vector-opcodes`, commit `6bdd762`, Rust 1.95.0, Windows 11 ([kaspa/sp1_parts.rs](kaspa/sp1_parts.rs), shared builder [../common/bench_common.rs](../common/bench_common.rs)).
- Estimates: [summarize.py](summarize.py) (native) and [summarize128.py](summarize128.py) (both columns); outputs in [results/](results/).
