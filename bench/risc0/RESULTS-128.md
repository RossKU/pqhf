# RISC Zero: the 7 opcodes, native parameters and 128 proven bits

RISC Zero's succinct seal (the rusty-kaspa test vector: recursion circuit, 2^18 rows, blowup 4, 50 queries, FRI folding by 16, Poseidon2 over BabyBear, BabyBear^4), verified by RISC Zero's own verifier with counters; its dominant parts written as Kaspa scripts and run on the seal's values ([README](../README.md), [run.sh](run.sh)). "128 proven bits" is classical security (NIST category 1) counted as pqhf counts Stwo ([stwo-one-transaction.md](../../stwo-one-transaction.md), "How the bits are counted"): round-by-round Johnson-regime bounds (ePrint 2025/2055), grinding credited as in ethSTARK, union bound over the recursion layers, with [soundness.py](../../soundness.py). No proximity-gap conjecture.

## In short

| | Native (as RISC Zero builds it) | 128 proven bits *(model)* |
| --- | --- | --- |
| Parameters | BabyBear^4 (2^123.6), blowup 4, 50 queries, no PoW | BabyBear^6 as a 3×2 tower (2^185.4), blowup 4, 132 queries, no PoW |
| Proven bits (soundness.py) | 49.1 for the seal's layer, 48.1 for the chain (limited by the queries; BabyBear^4 caps the batching round at 84.7 and OODS at 101.4 at any query count) | 129.4 for the seal's layer, 128.05 for the chain (queries 129.4, batching 129.5) |
| Poseidon2 permutations | 5,693 (measured) | 14,302 (99 per query instead of 105, × 132) |
| Proof | 222,668 bytes, 0.89M transient mass | about 583,500 bytes, 2.33M transient mass |
| Compute, base opcodes | 645.3M (1,291 blocks) | 1,621M (3,242 blocks) |
| Compute, + Dot, Gather, BitProduct | 73.8M (148 blocks) | 184.5M (369 blocks) |
| Compute, all 7 opcodes | 73.7M (147 blocks); 73.4M re-encoded as 2×2 (fast path) | 184.2M (368 blocks) with the 3×2 fast path; 185.3M as x^6 = 31 (generic) |
| (a) Total as measured, Poseidon2 in script | 73.7M compute mass (147 blocks) | 184.2M (368 blocks) |
| (b) Total with a native Poseidon2 opcode *(placeholder price 2,850 units per permutation)* | 0.73M (Poseidon2 0.19M, field parts 0.54M) | 1.11M (Poseidon2 and Merkle paths 0.47M, field parts 0.64M) |
| Fits one transaction? | no, either way | no at blowup 4 even with (b). Fits at blowup 64 (29 queries) only with BabyBear^6, 47 bits of query PoW and a final recursion circuit about half the size on the prover side, and the native Poseidon2 inside OpMerkleMultiVerify and query-batched scripts on the Kaspa side: 0.49M compute, 0.85M transient *(model; "One transaction")* |

Compute mass is execution only (units / 100); a block and a transaction hold at most 500,000 compute and 1,000,000 transient mass (4 per byte).

## 128 proven bits: what it takes

- **Field.** BabyBear^4 cannot reach 128 at any query count: under soundness.py the batching round stops at 84.7 bits and the out-of-domain round at 101.4 (best Johnson parameter). BabyBear^5 stops at 115.5 (batching) and is not a fast-path shape. BabyBear^6 reaches 129.5 for batching; built as a 3×2 tower (u^3 = 31, v^2 = u; 31 is neither a square nor a cube, so this is the same field as x^6 = 31) it takes the 31-bit fast path.
- **Queries.** 132 queries at blowup 4, no proof of work: 129.4 bits for the seal's layer. A succinct receipt is a chain of at least two proofs (a segment proof and its lift, the seal); with the segment layer at 2^20 rows and the seal's columns (an assumption), the chain is 128.05 bits. Each doubling of the number of proofs in the chain (joins) costs one bit, about 2 more queries (136 for 8 proofs). Alternatives: 112 queries with 20 bits of query grinding (128.4), or blowup 16 with 67 queries (129.3).
- **RISC Zero's own calculator** (risc0-zkp 3.0.6 `prove/soundness.rs`: the older BCIKS20 bound, m = 16, terms summed) gives 46.0 proven bits for the native seal and 108.3 at the 132-query BabyBear^6 parameters: by its rule BabyBear^6 would need at least 20 bits of grinding before the batching challenge and at least 134 queries. Its toy-model (conjectured) count for the native seal is about 100 bits. The parameters here follow soundness.py so that the columns compare.
- **Prover: not possible as published.** The extension degree is fixed at 4: risc0-core's `BabyBearExtElem` (x^4 = −11), the recursion circuit's generated constraint polynomial over it, and the verifier's check polynomial ("treats the extension degree as hardcoded at 4"). `QUERIES = 50` and `INV_RATE = 4` are compile-time constants of risc0-zkp shared by prover and verifier and baked into the recursion programs, and the protocol has no proof-of-work step. A 128-bit proof needs a degree-6 extension in risc0-core, regenerated circuits and recursion programs, and a new query count. So the 128-bit column takes the parts measured on the native seal and scales them *(model)*:
  - Poseidon2 runs in the base field: its measured units per permutation are unchanged. The permutation count is rebuilt from the seal's structure: leaves of 23, 128, 18 and 24 columns and FRI rows of 96 base elements (32 sponge blocks per query instead of 24); Merkle paths below a top layer of 128 (67 hashes per query instead of 81; tops 889 instead of 217); the hashed U coefficients and final polynomial at degree 6 (283); the transcript's extra draws (54). The same rule gives the native count exactly (5,693).
  - The field parts are the scripts measured on the seal, every field opcode and OpGather priced at its operand shapes in BabyBear^6 by running it in that field; other opcodes (charged by pushed bytes) × 1.5; DEEP-ALI × 1.078 and the U values × 1.012 for the extra extension columns.

## Opcodes and hashes (compute saved by each, or the cost of each hash part)

"Without it" is the extra compute when only that opcode is removed from all 7. The Poseidon2 share is measured (one real opening per form × the permutation count); the field parts' share is the same arithmetic as single OpFieldMul and OpFieldAdd, or the gathered elements read and concatenated by base opcodes *(model)*; OpFieldBatchInv and OpFieldFold are measured both ways.

| Row | Native (50 queries, BabyBear^4, RISC Zero's x^4 = −11) | 128 proven bits (132 queries, BabyBear^6 3×2) *(model)* |
| --- | --- | --- |
| OpFieldDot | +451.3M: Poseidon2 linear layers +448.5M (measured: 9,161,420 units per permutation against 1,283,003), DEEP sums, polynomial evaluations, U values, constraint polynomial +2.8M | +1,133.5M (Poseidon2 +1,126.8M, field parts +6.7M) |
| OpGather | +0.54M (Poseidon2 S-box interleaving +0.49M, measured; operand line-up in the field parts +0.05M) | +1.30M |
| OpFieldBitProduct | +124.6M: Poseidon2 S-boxes +124.1M (measured), g^index, FRI twiddles, constraint products +0.5M | +313.0M (Poseidon2 +311.8M) |
| OpFieldBatchInv | −0.010M: no compute saved. The 6 DEEP divisors per query are checked against 6 witness inverses with one OpFieldBitProduct, which is cheaper than OpFieldBatchInv on 6 elements (measured: 259,696 units per query without it, 279,359 with it). It saves witness bytes: 4,000 bytes, 16,000 transient mass | −0.001M (3×2: 156,367 without, 157,001 with, per query); saves 15,840 bytes, 63,360 transient mass |
| OpFieldFold | +0.18M (measured: a 16-to-1 fold 81,317 to 84,523 units with it, 203,812 to 204,617 without, where OpFieldDot applies the 16×16 interpolation matrix); 150 folds | +0.25M (396 folds) |
| OpMerkleMultiVerify | not applicable: the Merkle trees hash with Poseidon2; the opcode takes BLAKE2b, BLAKE2s, BLAKE3 and SHA-256 (RISC Zero's SHA-256 suite would not match either: its tree nodes are one bare compression) | not applicable |
| OpFieldReduce | not applicable: the transcript is a Poseidon2 sponge over BabyBear; challenges and query bits are taken from field elements, no bytes are reduced | not applicable |
| 31-bit speedup | −0.28M if re-encoded as a 2×2 tower (field parts 0.53M → 0.26M, the rest 0.083M → 0.072M); as RISC Zero encodes it (one level of degree 4) it does not apply | +1.04M without it (x^6 = 31, generic: field parts 0.63M → 1.65M, the rest 0.100M → 0.121M) |
| Hash: Poseidon2 (BabyBear, width 24), in script | 5,693 permutations at 1,283,003 units: 73.0M, 99.2% of the verifier (base opcodes: 11,277,212 units each, 642.0M, 99.5%) | 14,302 permutations: 183.5M, 99.6% (base opcodes 1,612.9M) |
| Hash: BLAKE2s, Keccak-256, SHA-256 | not used | not used |
| **Total, and one transaction** | **73.7M compute mass (147 blocks)** with the 7 opcodes; 73.4M as 2×2. Does not fit: 147 times the compute limit. The seal is 0.89M transient mass, but the script without loops repeats about 1.6 KB per permutation (about 9 MB) | **184.2M (368 blocks)** with the 7 opcodes. Does not fit: 368 times the compute limit; the proof alone is 2.3 times the transient limit, the script about 23 MB |

### With the hash native

Line (b) prices a native Poseidon2 permutation as a **placeholder**: OpBlake2s's fixed 1,500 units plus its 900 units per 64 bytes scaled to the 96-byte state (2,850 units), until a measured price exists (`summarize128.py <price>` and `onetx.py <price>` take one). The script around the permutations is measured (the vector form's Merkle opening with each permutation left out): 347 units and 58 bytes per two-to-one hash, 212 units and 12 bytes per sponge block, 315 units and 111 bytes per opening.

With the hash native, the field opcodes decide what is left (128 proven bits, 3×2 prices, compute mass):

| Without | blowup 4, 132 queries | blowup 128, 39 queries |
| --- | --- | --- |
| OpFieldDot | +6.73M | +3.14M |
| OpFieldBitProduct | +1.20M | +0.67M |
| 31-bit speedup | +1.05M | +0.56M |
| OpFieldFold | +0.25M | +0.07M |
| OpGather | +0.06M | +0.08M |
| OpFieldBatchInv | −0.00M (saves 15,840 bytes) | −0.00M (saves 4,680 bytes) |
| OpMerkleMultiVerify | not applicable; if it took Poseidon2: +0.05M and 719,000 bytes of script | +0.02M and 322,000 bytes |
| OpFieldReduce | not applicable | not applicable |

## One transaction *(model)*

[onetx.py](onetx.py) → [results/onetx.txt](results/onetx.txt). Assumed on the Kaspa side: the 7 opcodes, the 3×2 fast path, and the native Poseidon2 as a hash of OpMerkleMultiVerify and OpHashChain (without that, the Merkle paths alone are 58 bytes of script per hash, 0.3 to 0.7 MB). Limits: compute 500,000 (execution / 100 plus 1 per byte), transient 1,000,000 (4 per byte: at most 250 KB). Each step adds to the previous one; queries are the fewest for 128.0 proven bits (chain of segment proof and seal, soundness.py).

| Step | Kind | Blowup 4 | Blowup 16 | Blowup 64 | Blowup 128 | Lowest blowup that fits |
| --- | --- | --- | --- | --- | --- | --- |
| 1. BabyBear^6, no PoW; per-query scripts repeated; constraint polynomial with its 13.9K intermediate values as witness (as measured) | prover: field | 132 q, 2.61M / 6.21M | 67 q, 1.69M / 4.21M | 45 q, 1.37M / 3.53M | 39 q, 1.28M / 3.34M | none |
| 2. Verifier scripts: one call per step for all queries; constraint polynomial evaluated layer by layer (27 layers, no witness) | Kaspa script only | 1.53M / 2.62M | 1.00M / 1.68M | 0.82M / 1.35M | 0.77M / 1.25M | none |
| 3. 30 bits of query PoW | prover: grinding | 102 q, 1.28M / 2.16M | 51 q, 0.85M / 1.39M | 35 q, 0.71M / 1.13M | 30 q, 0.67M / 1.06M | none |
| 4. 47 bits of query PoW (as Stwo's 128.1-bit proof) | prover: grinding | 84 q, 1.11M / 1.85M | 42 q, 0.75M / 1.21M | 29 q, 0.64M / 1.01M | 25 q, 0.61M / 0.95M | none |
| 5. A final recursion circuit about half the size (64 data columns, half the constraints, 2^17 rows), 30-bit PoW | prover: circuit | 1.03M / 1.86M | 0.67M / 1.18M | 0.55M / 0.96M | 0.51M / 0.90M | none |
| 6. Same, 47-bit PoW | prover: circuit, grinding | 0.88M / 1.58M | 0.58M / 1.02M | **0.49M / 0.85M** | **0.46M / 0.79M** | **64** (29 queries) |

Cells: queries, then compute / transient mass (charged; limits 0.5M / 1.0M).

- **Reachable only with steps 1 to 6 together, at blowup 64 or more.** At blowup 4 nothing fits: the proof alone is 350 to 580 KB (132 queries without PoW; each query opens 193 base columns plus three 16-element FRI rows, about 1.9 KB, and 7 Merkle paths, about 2 to 3.5 KB). The limit at blowup 64 is close on both masses (0.49M, 0.85M), so the placeholder hash price and the layered constraint polynomial (the least certain parts) decide it.
- **Where the bytes and compute go at step 6, blowup 64:** proof 169 KB (Merkle siblings 101 KB, opened rows 48 KB), scripts and witnesses 44 KB; execution 0.13M for hashing (placeholder price), 0.15M for the field parts, of which the constraint polynomial and U values are about 0.1M.
- **Prover cost** (committed cells of the low-degree extension and its Merkle trees, against RISC Zero's seal today, about 1 GB): blowup 64 at the native circuit size 16 GB (17×), with the half-size circuit 6 GB (6×); blowup 128: 32 GB and 12 GB. Grinding: 2^30 Poseidon2 permutations is seconds on a GPU and minutes on a phone; 2^47 is 1.4 × 10^14, days on one GPU. None of the configurations that fit is a mobile prover.
- **Effort of the changes (none implemented):** BabyBear^6 means a new extension in risc0-core, the recursion circuit regenerated by zirgen and the verifier's degree-4 code generalised; query grinding is small in risc0-zkp (prover and verifier, about as Stwo's per-round PoW, a few hundred lines) but changes the seal format and the recursion programs; blowup and query count are constants, but the recursion programs that verify inner proofs must be rebuilt; a half-size final recursion circuit is a new circuit. On the Kaspa side, step 2 is script work only (measurable; not written here), and a Poseidon2 hash tag in OpMerkleMultiVerify needs the native Poseidon2 opcode.

## Parts (units per call)

Native columns measured on the seal: each part gives the same values as RISC Zero's verifier, and rejects the payload with one byte changed (checked on queries 0, 17 and 49, all three FRI rounds). BabyBear^6 columns priced *(model)*.

| Part | Count (native / 128) | Base opcodes | + three | + seven | + seven, 2×2 | + seven, BabyBear^6 3×2 | + seven, x^6 = 31 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Poseidon2 permutation | 5,693 / 14,302 | 11,277,212 | 1,283,003 | 1,283,003 | 1,283,003 (base field) | 1,283,003 | 1,283,003 |
| DEEP-ALI per query | 50 / 132 | 2,192,191 | 259,696 | 279,359 | 145,700 | 157,001 | 429,439 |
| FRI fold, rounds 0, 1, 2 | 50 / 132 each | 548,257; 541,980; 529,615 | 204,617; 204,214; 203,812 | 84,523; 82,915; 81,317 | 52,428; 50,340; 48,262 | 57,095; 54,939; 52,798 | 125,761; 124,085; 122,424 |
| FRI final polynomial per query | 50 / 132 | 632,439 | 85,961 | 85,961 | 74,371 | 75,988 | 97,793 |
| U values at z | 1 | 27,284,851 | 5,650,124 | 5,650,124 | 875,886 | 1,169,837 | 11,893,400 |
| Constraint polynomial at z | 1 | 69,438,793 | 16,606,457 | 16,606,457 | 6,234,330 | 8,155,096 | 29,849,655 |

"Seven" adds OpFieldBatchInv to DEEP-ALI (one witness value, the inverse of the product of the 6 divisors) and OpFieldFold to the FRI folds (the 16 values in bit-reversed order, 15 twiddles from the query bits by OpFieldBitProduct, the result times 1/16 because OpFieldFold does not halve). The check polynomial and the mixing of the U coefficients are not scripted and are counted at single-opcode prices in every column *(model)*.

## Field prices (measured)

| Field | Bits | OpFieldMul | One more OpFieldDot element |
| --- | --- | --- | --- |
| BabyBear^4, x^4 = −11 (RISC Zero) | 123.6 | 5,768 | 1,642 |
| BabyBear^4 as 2×2 (fast path) | 123.6 | 4,918 | 235 |
| BabyBear^6, x^6 = 31 | 185.4 | 9,076 | 3,488 |
| BabyBear^6 as 3×2 (fast path) | 185.4 | 7,326 | 326 |

Measured as in `field-prices.txt` (a Dot element includes its operand bytes in the script). The 3×2 shape takes the fast path: a degree-6 product is 55 base multiplications on the 31-bit kernels.

## How measured

- RISC Zero: risc0-zkp 3.0.6, risc0-core 3.0.2, `kaspa-r0-recursion-legacy` 0.1.0, patched only to count and record ([prepare.sh](prepare.sh)); the seal from rusty-kaspa's `succinct.seal.hex`; counts in [results/risc0-counts.txt](results/risc0-counts.txt).
- Kaspa scripts: RossKU/rusty-kaspa branch `stwo-vector-opcodes`, commit `6bdd762`, Rust 1.95.0, Windows 11 ([kaspa/risc0_parts.rs](kaspa/risc0_parts.rs): tests `risc0_parts`, `risc0_profile`, `risc0_reprice`, `other_field_prices`). `risc0_reprice` checks that, priced in their own field, the parts reproduce the units the engine charged.
- Soundness: [soundness128.py](soundness128.py) (uses ../../soundness.py) → [results/soundness-128.txt](results/soundness-128.txt). Estimates: [summarize128.py](summarize128.py) → [results/summary-128.txt](results/summary-128.txt); parts in [results/risc0-parts.txt](results/risc0-parts.txt) and [results/risc0-reprice.txt](results/risc0-reprice.txt).
