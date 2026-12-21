# Are Dot, Gather and BitProduct generic? A benchmark plan

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page is the plan for that benchmark and its results for RISC Zero, SP1, leanVM and Flock.

## The question

For each proof system, and for each of `OpFieldDot`, `OpGather` and `OpFieldBitProduct`:

1. Where in the system's verifier can the opcode be used?
2. How much compute does it save there, measured against #1195's base opcodes alone?

## Systems

| System | Verifier |
| --- | --- |
| RISC Zero | native STARK verifier |
| SP1 | native STARK verifier |
| leanVM | verifier |
| Flock | verifier |

## Method

1. Run each system's own verifier on a real proof and count the operations in it (field and extension-field multiplications, hashes, folding steps), to find the parts that dominate.
2. Write those parts as Kaspa scripts twice: with #1195's base opcodes only, and with the three opcodes added.
3. Feed both versions the real proof data. Check that they accept it and give the same values as the system's verifier, and that they reject tampered data.
4. Measure compute and transient mass of each version, as for the Stwo results in [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md).
5. Multiply each part's cost by its count from step 1 to estimate the cost of the whole verifier.

## Results

| System | Dot | Gather | BitProduct |
| --- | --- | --- | --- |
| RISC Zero | Poseidon2 linear layers, DEEP sums, FRI interpolation, U values at z, sums of the constraint polynomial. Without it: +7.9M units per Poseidon2 permutation, +449M compute mass for the whole verifier | interleaving in the Poseidon2 S-box, rows by tap group, FRI rows to extension elements, operands of the constraint polynomial. Without it: +8.7K units per permutation, +0.5M compute mass | Poseidon2 S-boxes (x^7 on 24 cells), g^index and ω^index from the bits of the query index, products of the constraint polynomial, DEEP divisors. Without it: +2.2M units per permutation, +124M compute mass |
| SP1 | Poseidon2 linear layers, Basefold's batched input openings (86 columns per query), the 20 folds of a query, sumcheck rounds; also the jagged evaluation, LogUp GKR and zerocheck *(model)*. Without it: +5.1M units per Poseidon2 permutation, +2,021M compute mass | lines up operands: each fold round's opened value by the index bits, x lifted to the extension, sumcheck power tables. No use in Poseidon2 (the x^3 S-box needs no interleaving). Without it: about +0 | Poseidon2 S-boxes (x^3 on 16 cells), the 20 fold points of a query from the bits of its index (one call), elementwise products in folds and sumchecks. Without it: +0.71M units per permutation, +280M compute mass |
| leanVM | sumcheck rounds, WHIR row folds and batching, GKR sums, the bytecode evaluation (128K extension×base products, 2.5M additions). Without it: +13,376M compute mass *(model)* | Keccak: packed bytes spread to bit lanes by one table lookup, 22% less per Keccak-f (measured). Without it: +9M compute mass | eq tables and eq evaluations, padding and index weights, WHIR query weights. Without it: +1,629M compute mass *(model)* |
| Flock | Ligerito's row combinations and the ring-switch inner products (85% of the products), zerocheck and lincheck sumcheck rounds (15%) | opened rows into field elements (data movement, not priced in the model) | eq and tensor products. Dot and BitProduct together: 8,909M → 4,900M compute mass *(model)*; Flock's counters do not split them |

"Without it" is the extra compute when only that opcode is removed from the three. For RISC Zero and SP1 it is measured on Poseidon2, which is 99% or more of their verifiers. For leanVM and Flock the field arithmetic is priced, not scripted (see below), and the split by opcode comes from where the verifier does each product.

### Whole verifiers

| System | Proof | Base opcodes | + Dot, Gather, BitProduct | What dominates | Field path |
| --- | --- | --- | --- | --- | --- |
| RISC Zero | 222,668 B | 645M (1,291 blocks) | 74M (148 blocks) | Poseidon2 over BabyBear, 99% | 31-bit, fast path only as a 2×2 tower |
| SP1 | 1,272,546 B | 2,567M (5,133 blocks) | 269M (538 blocks) | Poseidon2 over KoalaBear, 99.5% | 31-bit, fast path only as a 2×2 tower |
| leanVM *(model)* | 255,784 B | 22,013M (44,026 blocks) | 6,944M (13,887 blocks) | GF(2^64)^3 arithmetic, 99.5% | binary: priced per GF(2) multiplication |
| Flock *(model)* | 319,524 B | 8,909M (17,819 blocks) | 4,900M (9,800 blocks) | GF(2^128) arithmetic, 100% | binary: priced per GF(2) multiplication |

Compute mass, execution only (units / 100; a block holds 500,000). Proof bytes add transient mass (4 per byte, about 1M per block): SP1's proof alone is about 5 blocks of it.

### RISC Zero

The proof is the STARK seal that rusty-kaspa used as the RISC Zero test vector (222,668 bytes; recursion circuit, 2^18 rows, blowup 4, 50 queries, FRI folding by 16 down to degree 64, Poseidon2 over BabyBear). RISC Zero's own verifier accepts it and rejects it with one word or the claim changed.

Every part below runs on the values that RISC Zero's verifier read and computed for this seal, gives the same values, and rejects the payload with one byte changed.

| Part | Count | Base opcodes | + Dot, Gather, BitProduct | Same, 2×2 field encoding (fast path) |
| --- | --- | --- | --- | --- |
| Poseidon2 permutation (Merkle paths, leaves, tree tops, transcript) | 5,693 | 11,277,212 | 1,283,003 | 1,283,003 (base field) |
| DEEP-ALI combination, per query | 50 | 2,192,191 | 259,696 | 145,654 |
| FRI fold, per query and round | 150 | 529,615 to 548,257 | 203,812 to 204,617 | 102,961 to 104,006 |
| FRI final polynomial, per query | 50 | 632,439 | 85,961 | 74,371 |
| U values at z | 1 | 27,284,851 | 5,650,124 | 875,886 |
| Constraint polynomial at z | 1 | 69,438,793 | 16,606,457 | 6,234,330 |
| Whole verifier (units) | | 64,528M | 7,383M | 7,345M |
| Whole verifier (compute mass) | | 645M (1,291 blocks) | 74M (148 blocks) | 73M (147 blocks) |

Units are script units; compute mass here is execution only (units / 100), against a block limit of 500,000. Transaction bytes add about 1 compute mass and 4 transient mass per byte. The check polynomial and the mixing of the U coefficients (911 multiplications, 772 additions) are not scripted and are counted at single-opcode prices in both columns *(model)*.

| Removed from the three | Units per Poseidon2 permutation | Whole verifier |
| --- | --- | --- |
| none | 1,283,003 | 74M compute mass |
| Dot | 9,161,420 | +449M |
| BitProduct | 3,463,147 | +124M |
| Gather | 1,291,659 | +0.5M |

- RISC Zero's verifier does not fit one transaction or one block either way. With the three opcodes compute falls 8.7 times, to about 148 blocks. Poseidon2 over BabyBear is 99% of it, and #1195 has no opcode for it. The seal alone is 222,668 bytes, 89% of a block's transient mass. Without loops the script repeats per permutation: about 1.6 KB each with the three opcodes, 28 KB with base opcodes.
- Without Poseidon2, the field parts cost 319M units with base opcodes, 70M with the three opcodes, and 34M with the fast-path encoding. That is 3.2M, 0.7M and 0.34M compute mass.
- Gather saves almost no compute in Poseidon2. In the other parts its work is to line up operands for Dot and BitProduct, and its own cost there is small: 22K units per query, 0.7M once.

**Fast path.** RISC Zero's extension is one level of degree 4 (x^4 = −11). The 31-bit fast path only takes the shapes 2, 3, 2×2 and 3×2, so every field opcode above runs on the generic code at generic prices: OpFieldMul 5,768 units, one more Dot element 1,642. The same field written as a 2×2 tower (u² = −11, v² = u, coordinates [a0, a2, a1, a3]) takes the fast path: 4,918 and 235. All parts accept the same proof data in that form. The reordering is one Gather per vector, or free inside a Gather that is already there. It cuts the field parts in half but barely moves the total, because Poseidon2 runs in the base field. There, a fast-path tower costs more for vectors (122 units per base element against 92.5), so the Poseidon2 scripts define the plain field. A degree-4 fast-path shape would price an extension product as 19 base multiplications instead of 25, about 7% below the 2×2 price per vector element, and would need no reordering.

### SP1

The proof is a compressed proof (SP1 Hypercube: jagged PCS over stacked Basefold, KoalaBear^4, Poseidon2 width 16) of the prebuilt Fibonacci program, made with SP1's CPU prover (1,272,546 bytes; recursion machine, 124 queries, 20 folds, 22-level Merkle trees). SP1's own `SP1CompressedVerifierRaw` accepts it and rejects it with one byte changed (8 positions) or another verifying-key hash. It needed 16 GB and 4 minutes on this machine.

Every part below runs on the values SP1's verifier read and computed for this proof, gives the same values, and rejects the payload with one byte changed.

| Part | Count | Base opcodes | + Dot, Gather, BitProduct | Same, 2×2 field encoding (fast path) |
| --- | --- | --- | --- | --- |
| Poseidon2 permutation (Merkle paths, leaves, transcript) | 39,585 | 6,456,452 | 675,647 | 675,647 (base field) |
| Basefold folds, per query (20 rounds) | 124 | 670,156 | 185,567 | 141,745 |
| Batched input openings, per query (86 columns) | 124 | 843,705 | 45,143 | 27,109 |
| Jagged sumcheck (27 rounds) | 1 | 857,969 | 267,710 | 81,608 |
| Other field work: jagged evaluation, LogUp GKR, zerocheck, prefix-sum checks *(model)* | 1 | 907.1M | 100.9M | 37.4M |
| Whole verifier (units) | | 256,674M | 26,875M | 26,804M |
| Whole verifier (compute mass) | | 2,567M (5,133 blocks) | 269M (538 blocks) | 268M (536 blocks) |

The verifier does 39,585 Poseidon2 permutations (37,988 in Merkle openings), 35,107 extension products, 30,088 extension×base products, 46,478 base products and 2,608 inversions. The "other" row prices the operations of the unscripted phases at single-opcode units in the base column and at OpFieldDot element units in the others *(model)*.

| Removed from the three | Units per Poseidon2 permutation | Whole verifier |
| --- | --- | --- |
| none | 675,647 | 269M compute mass |
| Dot | 5,780,804 | +2,021M |
| BitProduct | 1,381,599 | +280M |
| Gather | 675,647 (no use) | +0 |

- Like RISC Zero, SP1's verifier does not fit one block either way. With the three opcodes compute falls 9.5 times, to about 538 blocks; Poseidon2 is 99.5% of it, and #1195 has no opcode for it. Without loops the script repeats per permutation: about 1.0 KB each with the three opcodes, 16 KB with base opcodes.
- Without Poseidon2, the field parts cost 1,096M units with base opcodes, 130M with the three opcodes and 58M with the fast-path encoding: 11.0M, 1.3M and 0.6M compute mass (the unscripted ones modelled).
- **Fast path.** SP1's extension is one level of degree 4 (x^4 = 3): generic prices (OpFieldMul 5,768, one more Dot element 1,642). As a 2×2 tower (u² = 3, v² = u) it takes the fast path (4,918 and 235), and every part accepts the same data in that form. Poseidon2 runs in the base field, which keeps the generic code.

### leanVM

The proof is a leaf aggregate of 1,300 leanXMSS signatures at rate 1/4 (256,360 bytes, of which the VM proof is 255,784): GF(2^64) with its cubic extension, WHIR with Keccak-256 Merkle trees (folding 6 then 4, 112 queries at the first level), Keccak-256 transcript. leanVM's own verifier accepts it and rejects it with one byte changed (3 positions) or other claims.

| Operation | Count | Today's prices, base opcodes | + Dot, Gather, BitProduct |
| --- | --- | --- | --- |
| GF(2^64)^3 product (and square) | 106,879 | 8,481,526 | 4,663,336 per Dot element |
| GF(2^64)^3 × GF(2^64) product | 134,866 | 8,481,526 (OpFieldMul prices the wider operand) | 1,076,140 |
| GF(2^64)^3 addition | 2,721,588 | 50,900 | 15,850 (a Dot element with a GF(2) one) |
| GF(2^64) product, square, inversion | 12,495 | 655,100 | 358,720 |
| Keccak-f[1600] (4,120 Merkle, 979 transcript and grinding) | 5,101 | 794,781 (measured) | 615,935 (measured) |
| Whole verifier *(model)* | | 2,201G units, 22,013M compute mass | 694G units, 6,944M compute mass |

- **Binary field: hopeless as priced.** A GF(2^64)^3 product is priced as 56,524 GF(2) multiplications, so the 106,879 extension products alone are about 10,000 blocks even inside OpFieldDot. Writing those parts as scripts would only multiply these prices, so the field rows are a model: counts from leanVM's verifier times the measured prices.
- **Keccak is measured.** Kaspa has no Keccak opcode; Keccak-f is written with base opcodes, each lane as 64 bytes of bits, XOR/AND/NOT as OpXor, OpAnd, OpInvert, rotations as OpSubstr and OpCat. It reaches the roots leanVM's verifier checked for real openings and rejects tampered payloads. One Keccak-f costs 597,075 units alone, 794,781 in an opening with the packed bytes spread to bits by script arithmetic, 615,935 with OpGather doing that by table lookup. Its script is 30 KB per permutation, so without loops the script bytes bind first: 5,101 permutations are 156 MB, about 625 blocks of transient mass *(model)*.
- With a binary fast path (below) the field part falls to 0.5G units, and Keccak becomes 86% of a 73-block verifier *(model)*.

### Flock

The proof is a batch of 1,024 BLAKE3 compressions (R1CS over GF(2), zerocheck and lincheck, Ligerito over GF(2^128) with ring switching; 319,524 bytes), made with Flock's prover with SHA-256 Merkle trees. Flock's default BLAKE3 trees hash chaining values, which OpBlake3 does not compute; SHA-256 trees are plain SHA-256. Flock's own verifier accepts it and rejects it with one byte changed (8 positions).

| Operation | Count | Today's prices, base opcodes | + Dot, Gather, BitProduct |
| --- | --- | --- | --- |
| GF(2^128) product (51,403 in the PIOPs, 299,381 in the PCS opening) | 350,784 | 2,536,718 | 1,393,665 per Dot element |
| GF(2^128) inversion (a witness and one product) | 433 | 2,536,718 | 2,536,718 |
| SHA-256 Merkle leaves (442, 3,918 compressions) and nodes (1,854), BLAKE3 transcript | | 0.9M units in all, native opcodes | same |
| Whole verifier *(model)* | | 891G units, 8,909M compute mass | 490G units, 4,900M compute mass |

- **Binary field: hopeless as priced.** A GF(2^128) product is priced as 16,892 GF(2) multiplications; 351K of them are 9,800 blocks even inside OpFieldDot. The rows are a model: Flock's own counters (`mul-count`, `hash-count`) times the measured prices. Flock's counters do not count additions (34,900 units each as OpFieldAdd; nothing extra inside OpFieldDot), so the base column is a lower bound.
- The hashing is all native opcodes and costs almost nothing. With a binary fast path and the three opcodes, Flock's verifier is about 1.7 blocks of compute *(model)*; its proof is 1.3 blocks of transient mass.

### Field support (measured prices)

The field opcodes take any prime (64-bit arithmetic up to 2^64, big integers above), extension towers with any defining polynomial, and binary fields (p = 2, bits packed). The fast path is only for 2^24 < p < 2^31 with the tower shapes 2, 3, 2×2 and 3×2.

| Field | Used by | OpFieldMul (units) | One more Dot element |
| --- | --- | --- | --- |
| BabyBear^4, x^4 = −11, one level | RISC Zero | 5,768 | 1,642 |
| BabyBear^4 as a 2×2 tower | RISC Zero, re-encoded | 4,918 | 235 |
| KoalaBear^4, x^4 = 3, one level | SP1 Hypercube | 5,768 | 1,642 |
| KoalaBear^4 as a 2×2 tower | SP1 Hypercube, re-encoded | 4,918 | 235 |
| KoalaBear^5, x^5 = 1 − x^2 | earlier leanMultisig | 7,872 | 2,812 |
| GF(2^64)^3, a cubic extension of GF(2^64) | leanVM now | 8,481,526 | 4,663,336 |
| GF(2^128), x^128 = x^7 + x^2 + x + 1 | Flock | 2,536,718 | 1,393,665 |
| GF(2^128) as a 7-level binary tower | Binius-style | 41,993,318 | 23,094,795 |

Only the 2×2 rows take the fast path. A GF(2^128) product is priced as 16,892 GF(2) multiplications, as much as 25 Schnorr verifications, so the binary-field verifiers (leanVM now, Flock) need a binary fast path before their numbers mean much. leanVM's verifier confirms the GF(2^64)^3 polynomials (x^64 = x^4 + x^3 + x + 1, y^3 = y + 1) and Flock's the GF(2^128) one.

## What this says about generality

- **Dot and BitProduct are generic.** Each system uses both, in the same roles: linear layers and S-boxes of algebraic hashes (RISC Zero, SP1), sumcheck rounds (SP1, leanVM, Flock), PCS row combinations and folds (all four), eq and tensor products (SP1, leanVM, Flock), query points from index bits (RISC Zero, SP1). Dot is the largest saving wherever it appears: +449M (RISC Zero) and +2,021M (SP1) compute mass without it, measured; without both, leanVM's field cost is 3.2 times and Flock's 1.8 times higher, modelled.
- **Gather is generic but small.** It lines up operands for the other two in every system and costs little, but saves little on its own: 0.5M compute mass in RISC Zero, nothing in SP1's Poseidon2 (x^3 needs no interleaving), and 22% of a Keccak-f in leanVM, where it spreads bytes to bits by table lookup.
- **What dominates is not field arithmetic the three opcodes can reach.** Hashes with no opcode: Poseidon2 is 99% or more of RISC Zero's and SP1's verifiers even with the three opcodes (148 and 538 blocks). In leanVM and Flock it is binary-field arithmetic priced per GF(2) multiplication (99% or more; 13,887 and 9,800 blocks with the three opcodes, modelled); once that is priced fairly, leanVM's Keccak is 86% (modelled). Flock's hashes are SHA-256 and BLAKE3, which have opcodes.
- **Changes that would widen them:**
  - A binary fast path (carry-less multiplication) for GF(2^64), its extensions and GF(2^128), priced like KoalaBear^4 on the 31-bit fast path *(model)*: leanVM 13,887 → 73 blocks, Flock 9,800 → 1.7 blocks with the three opcodes. Flock would then fit in two blocks of compute.
  - A degree-4 fast-path shape (one level, x^4 = w) *(model)*: an extension product as 19 base multiplications instead of 25, about 7% less per vector element than the 2×2 encoding, and no coordinate reordering. The 2×2 encoding already takes the fast path (measured: 235 units per Dot element against 1,642). It moves the totals by under 1%, because the field parts are 0.6M (SP1) and 0.34M (RISC Zero) of compute mass against hundreds of millions for Poseidon2.
  - A hash opcode is the only lever that moves RISC Zero and SP1 by orders of magnitude *(model)*: each 1,000 units of a Poseidon2 permutation's price would cost 0.11 blocks for RISC Zero and 0.8 blocks for SP1, against today's 676K–1.28M units per permutation in script. The same holds for Keccak in leanVM once the binary fast path is in.

### How measured

- Opcodes: RossKU/rusty-kaspa, branch `stwo-vector-opcodes`, commit `6bdd762`; Rust 1.95.0, Windows 11.
- RISC Zero: risc0-zkp 3.0.6 and risc0-core 3.0.2 with the recursion circuit `kaspa-r0-recursion-legacy` 0.1.0 (the verifier-only port of risc0-circuit-recursion 4.0.4 that rusty-kaspa pins), patched only to count operations and record values. Seal: rusty-kaspa `crypto/txscript/src/zk_precompiles/tests/data/succinct.seal.hex`, verified as rusty-kaspa's `verify_integrity` does.
- SP1: succinctlabs/sp1 commit `78c8c10` (workspace 6.10.0, Hypercube) with Plonky3 0.4.3-succinct (`p3-field`, `p3-koala-bear`, `p3-poseidon2`) patched only to count operations, and SP1's verifier crates patched only to mark phases and record values. The proof: SP1's CPU prover on the prebuilt Fibonacci ELF (`sp1-gpu/crates/prover_components/programs/fibonacci`, n = 1000) in WSL Ubuntu 24.04, Rust 1.100.1; verified with `SP1CompressedVerifierRaw::verify`.
- leanVM: leanEthereum/leanMultisig commit `5693a0f` with `crates/verifier` patched only to count operations and keep the openings it read; `AggregateProof::verify` on a 1,300-signature aggregate from its own prover, WSL, Rust 1.100.1. The counts are `verify_execution`'s; the aggregate's deferred bytecode claim, checked after it in another field type, is not counted (one more pass over the bytecode).
- Flock: succinctlabs/flock commit `d5050a6` with its own `mul-count` and `hash-count` counters and three phase marks; `Blake3Setup` (rate 1/2) proving and verifying 1,024 compressions with SHA-256 Merkle trees and `FsChallenger`, WSL, Rust 1.100.1.
- Scripts and harness: [bench/](bench/README.md). `bench/<system>/run.sh` reruns each system; the counts, parts and estimates are in `bench/<system>/results/`.
