# SP1: native parameters and 128 proven bits

SP1 Hypercube's compressed proof, verified by SP1's own `SP1CompressedVerifierRaw` with operation counters; its dominant parts written as Kaspa scripts and run on the proof's values ([README](../README.md), [run.sh](run.sh)). "128 proven bits" is classical security (NIST category 1), counted with proven bounds only, no proximity-gap conjecture; quantum 128 bits (category 5) is out of scope.

## In short

| | Native (as SP1 builds it) | 128 proven bits *(model)* |
| --- | --- | --- |
| Parameters | blowup 4, 124 queries, 16-bit PoW (SP1's own rule: 100 bits) | blowup 4, 117 queries, 16-bit PoW |
| Proven bits (the rule of [soundness.py](../../soundness.py), chain of 3 proofs) | 82.1 (limited by the batching round: the field is too small) | 128.5 |
| Secure field | KoalaBear^4 (about 2^124) | KoalaBear^6 as a 2×3 tower (about 2^186) |
| Poseidon2 permutations | 39,585 (measured) | 40,536 (326 per query) |
| Proof | 1,272,546 bytes, 5.1 blocks of transient mass | about 1,273,000 bytes, 5.1 blocks |
| Compute, base opcodes | 2,567M (5,133 blocks) | 2,633M (5,266 blocks) |
| Compute, + Dot, Gather, BitProduct | 269M (538 blocks); 268M with the 2×2 encoding | 277M (553 blocks); 275M with a 2×3 fast-path shape |
| Fits one transaction? | no | no |

Compute mass is execution only (units / 100); a block holds 500,000 compute and 1,000,000 transient mass (4 per byte).

## 128 proven bits: what it takes

- **The rule.** Proven bits are counted as for Stwo (stwo-one-transaction.md, "How the bits are counted"): round-by-round bounds in the Johnson regime (ePrint 2025/2055), grinding credited as in ethSTARK, the best Johnson parameter m ≥ 3, and the union bound over the recursion chain. [soundness_sp1.py](soundness_sp1.py) applies soundness.py's batching, fold (step 1: Basefold folds by 2) and query rounds to SP1's stacked Basefold opening (2^20 rows in the recursion proofs, 2^21 in the core shard, 86 batched columns), adds LogUp GKR and the zerocheck as list-size-weighted field rounds, and takes the chain behind a one-shard compressed proof as 3 proofs (core shard, its recursion proof, the compress proof) with the same parameters. The machine constants are conservative estimates.
- **Field.** With KoalaBear^4 the batching round caps every layer near 84 bits at any query count (82.1 for the chain), so 128 proven bits need a larger extension. KoalaBear has no cubic binomial (3 does not divide p − 1 = 2^24 · 127), so the 31-bit fast path's degree-3 and 3×2 shapes do not exist for it. Degree 6 is a 2×3 tower (u² = 3, v³ = 1 + u), which the fast path does not take; degree 8 (x^8 = 3, or 2×2×2) is the other choice.
- **Queries.** With KoalaBear^6 and SP1's 16-bit PoW, 128.0 proven bits for the chain need 117 queries at blowup 4 (SP1's), 78 at blowup 8 and 59 at blowup 16. The main column keeps blowup 4. Blowup 16 cuts the verifier by 40%: 24,196 permutations, 166M compute mass (332 blocks) with the three opcodes, a 772 KB proof (3.1 blocks of transient mass) *(model)*.
- **SP1's own rule (note).** SP1 counts queries in the unique-decoding regime (`unique_decoding_queries` in `sp1-primitives`): 0.678 bits per query at blowup 4 plus 16 bits of PoW, 124 queries for its 100-bit target. At a 128-bit target it gives 166 queries: 56,534 permutations, 3,667M compute mass with base opcodes and 385M (770 blocks) with the three, a 1.77 MB proof *(model)*.
- **Prover.** SP1 cannot produce these proofs: its recursion circuits fix KoalaBear^4 and the 124-query configuration (the recursion verifying keys depend on them). The 128-bit column therefore takes the parts measured on the native proof and scales the counts: 326 Poseidon2 permutations per query instead of 306 (a fold leaf of two degree-6 values is two sponge blocks; 22 more per query for each doubling of the blowup), the transcript's extension elements absorbed as 6 words instead of 4, the field parts at degree-6 prices.

## 128 proven bits by blowup *(model)*

KoalaBear^6 (2×3), 16-bit PoW, the shared rule ([soundness_sp1.py](soundness_sp1.py)); Stwo's 128.1-bit row uses blowup 128. Compute mass in millions (blocks); transient is the proof's bytes × 4.

| Blowup | Queries | Proven bits (chain) | Poseidon2 permutations | Base opcodes | + Dot, Gather, BitProduct | Proof bytes | Transient | Prover: LDE and Merkle trees vs blowup 4 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 4 | 117 | 128.5 | 40,536 | 2,633M (5,266) | 277M (553) | 1,273,371 | 5.1 blocks | 1× |
| 8 | 78 | 128.7 | 29,519 | 1,920M (3,841) | 202M (404) | 935,475 | 3.7 blocks | 2× |
| 16 | 59 | 129.1 | 24,196 | 1,576M (3,152) | 166M (332) | 772,267 | 3.1 blocks | 4× |
| 32 | 47 | 128.5 | 20,785 | 1,356M (2,711) | 143M (286) | 667,595 | 2.7 blocks | 8× |
| 64 | 40 | 129.5 | 18,917 | 1,235M (2,470) | 130M (260) | 610,467 | 2.4 blocks | 16× |
| 128 | 34 | 128.3 | 17,178 | 1,122M (2,245) | 118M (237) | 557,075 | 2.2 blocks | 32× |

Prover cost: the committed codewords (the LDE) and their Merkle trees grow with the blowup, 2^20 rows × blowup per stacked column, so the commit phase's time and memory are about blowup/4 times those at blowup 4 (32× at blowup 128; the native proof took about 4 minutes and 16 GB at blowup 4, not all of it in the commit) *(model)*.

### With a native Poseidon2 opcode *(model)*

Priced at **2,400 units per permutation, a placeholder**: OpBlake2s on a 64-byte input (1,500 fixed + 900 per block), until the prototype's price in bench/proto/RESULTS.md (pqhf-proto, branch bench-proto) is committed (`P2_OPCODE_UNITS=<units> python3 summarize128.py` reprices). Around each call the script still reads the sibling, picks the side by the index bit and joins the halves: about 150 units and 16 script bytes per permutation. Field parts with the three opcodes.

| Blowup | Poseidon2 part | Field parts, 2×3 generic | Total | Field parts, a 2×3 fast-path shape | Total | Transient (proof + script) | Fits one transaction? |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 4 | 1.03M | 2.81M | 3.85M (7.7) | 0.64M | 1.67M (3.3) | 7.7 blocks | no |
| 16 | 0.62M | 2.47M | 3.09M (6.2) | 0.52M | 1.14M (2.3) | 4.7 blocks | no |
| 32 | 0.53M | 2.40M | 2.93M (5.9) | 0.49M | 1.02M (2.0) | 4.0 blocks | no |
| 64 | 0.48M | 2.36M | 2.84M (5.7) | 0.48M | 0.96M (1.9) | 3.7 blocks | no |
| 128 | 0.44M | 2.32M | 2.76M (5.5) | 0.47M | 0.91M (1.8) | 3.4 blocks | no |

- **No blowup up to 128 fits one transaction.** At blowup 128 the compute is 0.91M with a 2×3 fast-path shape (1.8 times the limit) and 2.76M without it; the proof alone is 2.2 times the transient limit, and the Merkle scripts (17,178 permutations × 16 bytes) add 1.1 blocks more.
- **What then matters most:** the field arithmetic, no longer Poseidon2. Without OpFieldDot and OpFieldBitProduct the field parts cost 13.2M (blowup 128) to 15.7M (blowup 4) instead of 2.3M to 2.8M. The 31-bit speedup comes next, but only with a 2×3 shape for KoalaBear^6 (2.3M → 0.47M); today it does not apply. Of what is left, the unscripted per-proof work (jagged evaluation, LogUp GKR, zerocheck: 2.12M generic, 0.40M with a 2×3 shape) dominates, and on the transient side a multi-opening form of the Poseidon2 Merkle check, as OpMerkleMultiVerify does for byte hashes, would remove the per-permutation script bytes and the repeated tree nodes. OpGather and OpFieldBatchInv save little; OpFieldFold, OpFieldReduce and OpMerkleMultiVerify (byte hashes only) do not apply.

## One transaction at 128 proven bits: what it would take *(model)*

Goal: SP1's own final proof, at 128.0+ proven bits under the shared rule (chain included), verified in one transaction (500,000 compute mass counting 1 per byte, 1,000,000 transient mass, so about 250 KB), with the 7 opcodes, a native Poseidon2 opcode and a 2×3 fast-path shape for KoalaBear^6; prover-side changes allowed, the lowest blowup preferred. [onetx.py](onetx.py) (output in [results/onetx.txt](results/onetx.txt)) builds on soundness_sp1.py (extended with the fold arity and a final polynomial) and on the measured counts and parts. Poseidon2 is priced at a **placeholder**: 2,550 units per standalone call (OpBlake2s on 64 bytes plus moving its operands) and 1,000 per node or sponge block inside a multi-opening opcode (as OpMerkleMultiVerify prices a 64-byte block), until bench/proto/RESULTS.md gives a price.

Each step adds to the previous ones; the row gives the lowest blowup that fits, or the best one if none does (compute / transient, limits 500K / 1,000K).

| Step | Who changes | Lowest blowup that fits (queries) | Proof | Compute | Transient |
| --- | --- | --- | --- | --- | --- |
| A. KoalaBear^6 in every layer, native Poseidon2 opcode | prover (large), verifier (opcode) | none; at 128: 33 queries | 544 KB | 1,525K | 3,154K |
| B. + Poseidon2 multi-opening: shared nodes sent and hashed once | prover (small), verifier (opcode) | none; at 128: 33 | 407 KB | 902K | 1,690K |
| C. + fold arity 16 (Basefold commits every 4 rounds) | prover and verifier (moderate) | none; at 128: 33 | 263 KB | 733K | 1,087K |
| D. + final polynomial of 2^8 values | prover (small) | none; at 128: 33 | 236 KB | 675K | 979K |
| E. + 26-bit query PoW | prover (configuration) | none; at 128: 31 | 229 KB | 663K | 947K |
| F. + additions inside OpFieldDot | verifier script | none; at 128: 31 | 229 KB | 504K | 947K |
| G. + a final circuit of 2^18 rows and half the columns | prover (a shrink-like final layer) | **8** (69 queries) | 231 KB | 446K | 955K |
| H. + 32-bit query PoW | prover (configuration) | 8 (65) | 222 KB | 430K | 916K |

The trade-off for the recipe A–G (KoalaBear^6, multi-opening, arity 16, final polynomial 2^8, 26-bit PoW, a 2^18-row final circuit):

| Final layer blowup | Queries | Proven bits (chain) | Proof | Compute | Transient | Fits | Final layer's LDE and Merkle trees |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 4 | 104 | 128.7 | 295 KB | 560K | 1,219K | no | 2^20 per stacked column (¼ of today's compress layer) |
| 8 | 69 | 128.3 | 231 KB | 446K | 955K | yes (4.5% transient margin) | 2^21 (½) |
| 16 | 52 | 128.7 | 199 KB | 389K | 822K | yes | 2^22 (as today's compress layer) |
| 32 | 42 | 129.3 | 180 KB | 355K | 743K | yes | 2^23 (2×) |
| 64 | 35 | 129.0 | 166 KB | 331K | 685K | yes | 2^24 (4×) |
| 128 | 30 | 128.6 | 156 KB | 313K | 643K | yes | 2^25 (8×) |

Prover memory and time: the final layer's commit phase grows with its codeword (last column, relative to today's compress layer of 2^20 rows at blowup 4, which with the rest of the pipeline took about 4 minutes and 16 GB). The earlier layers (core shard, recursion) stay at blowup 4 and dominate the prover; KoalaBear^6 makes their extension-field data 1.5 times larger. The 26-bit PoW costs about 2^26 Poseidon2 permutations, seconds on a desktop *(model)*.

- **Smallest change set that reaches one transaction** (model, placeholder Poseidon2 price): KoalaBear^6 in every layer; in the final layer only: a 2^18-row shrink-like circuit, Basefold folding by 16, a final polynomial of 2^8 values, shared Merkle nodes, 26-bit query PoW; blowup 8 (tight) or 16 (margin 22% compute, 18% transient). Without the smaller final circuit no blowup up to 128 fits; fold arity 16 is the most effective single step (alone with the smaller circuit it fits at blowup 32).
- **Effort.** The secure field is the large part and gates everything: under this rule KoalaBear^4 caps every layer near 84 proven bits, and every layer of the chain must reach 128. KoalaBear has no cubic binomial, so degree 6 needs a new 2×3 extension type in Plonky3/slop (about 400 to 600 lines), and SP1's recursion VM works in 4-limb blocks (`Block<T>([T; D])`, `D = 4` in sp1-recursion-executor; 35 files name `BinomialExtensionField<_, 4>`), so its executor, chips, compiler and circuits would move to 6 limbs or emulate them: thousands of lines and new verifying keys. The rest is final-layer only and moderate: SP1 already proves a shrink layer of 2^18 stacked rows (blowup 8, 22-bit PoW) before its BN254 wrap; fold arity 16 in slop-basefold's prover and verifier (about 300 to 500 lines), the early final polynomial (100 to 200), shared Merkle nodes in the final proof (100 to 150), and the PoW bits (configuration). None of these is implemented: each needs a new proof pipeline and recursion keys, which the memory budget of this run does not allow.
- **Sensitivity.** With a Poseidon2 node at 500 units blowup 8 has 84K of compute margin; at 2,000 units the recipe needs blowup 16, at 3,000 still blowup 16 (487K). A final circuit with 75% of the columns needs blowup 16; with all of them (2^18 rows), blowup 64.
- **Measured check of the path-sharing model.** On the real proof's 124 query indices, sharing nodes cuts the digests of all 22 trees from 33,976 to 15,499 (−54%); the model gives 15,290.

## Opcodes and hashes (compute saved by each, or the cost of each hash part)

| Row | Native (124 queries, KoalaBear^4) | 128 proven bits (117 queries, blowup 4, KoalaBear^6) |
| --- | --- | --- |
| OpFieldDot | +2,021M (measured per Poseidon2 permutation × 39,585) | +2,069M *(model: measured per permutation × 40,536)* |
| OpGather | about +0: no use in Poseidon2 (the x^3 S-box needs no interleaving); elsewhere it only selects and lifts operands in field parts that are 0.5% of the total | about +0, same reason |
| OpFieldBitProduct | +280M (measured per permutation × count) | +286M *(model)* |
| OpFieldBatchInv | no use in the folds: their inverses are 1/x of points known from the query index, made by OpFieldBitProduct over an inverted table (measured in the OpFieldFold form); the 128 extension inversions of LogUp GKR, batched, save at most 0.007M *(model)* | at most 0.014M *(model)* |
| OpFieldFold | none: −0.09M (measured: 259,078 units per query with it against 185,567 without). It folds 2^s → 1 per call; Basefold folds 2 → 1, and the vector form does all 20 rounds of a query in a few calls | −0.09M *(model)* |
| OpMerkleMultiVerify | not applicable: SP1's Merkle trees hash with Poseidon2; the opcode takes BLAKE2b, BLAKE2s, BLAKE3 and SHA-256 | not applicable |
| OpFieldReduce | not applicable: the transcript is a Poseidon2 duplex over field elements; no bytes are reduced to the field | not applicable |
| 31-bit speedup | −0.71M with the 2×2 encoding (field parts 1.30M → 0.58M; scripted parts measured, the rest priced) | 0: KoalaBear^6 has no fast-path shape. A 2×3 shape would save 2.2M *(model)* |
| Hash: Poseidon2 (KoalaBear, width 16) | 2,556M with base opcodes; 267.5M with the three, 99.5% of the verifier (39,585 permutations at 675,647 units, measured) | 2,617M; 273.9M with the three, 99.0% *(model)* |
| Hash: BLAKE2s | not used | not used |
| Hash: Keccak-256 | not used | not used |
| Hash: SHA-256 or BLAKE3 | one hash of the public values (either is accepted): one native opcode, negligible | same |
| Binary-field arithmetic | not applicable (prime field) | not applicable |
| **Total** | 2,567M (5,133 blocks) with base opcodes; 269M (538 blocks) with the three; 268M with the 2×2 encoding. Does not fit one transaction: 538 times the compute limit, and the proof alone is 5.1 times the transient limit | 2,633M (5,266 blocks); 277M (553 blocks) with the three; 275M with a 2×3 shape *(model)*. Does not fit: 553 times the compute limit, the proof 5.1 times the transient limit |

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
- Proven bits: [soundness_sp1.py](soundness_sp1.py) on top of pqhf's [soundness.py](../../soundness.py). Estimates: [summarize.py](summarize.py) (native) and [summarize128.py](summarize128.py) (both columns and the notes); outputs in [results/](results/).
