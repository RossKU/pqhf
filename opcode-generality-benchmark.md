# Are Dot, Gather and BitProduct generic? A benchmark plan

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page is the plan for that benchmark and its results so far (RISC Zero).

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
| SP1 | — | — | — |
| leanVM | — | — | — |
| Flock | — | — | — |

"Without it" is the extra compute when only that opcode is removed from the three, measured on Poseidon2, which is 99% of RISC Zero's verifier. A dash means not yet measured; [bench/NEXT.md](bench/NEXT.md) has the notes for the other three.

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

Only the 2×2 rows take the fast path. A GF(2^128) product is priced as 16,892 GF(2) multiplications, as much as 25 Schnorr verifications, so the binary-field verifiers (leanVM now, Flock) need a binary fast path before their numbers mean much. The GF(2^64)^3 polynomials are assumed (x^64 = x^4 + x^3 + x + 1, y^3 = y + 1); the price depends only on their numbers of terms.

### How measured

- Opcodes: RossKU/rusty-kaspa, branch `stwo-vector-opcodes`, commit `6bdd762`; Rust 1.95.0, Windows 11.
- RISC Zero: risc0-zkp 3.0.6 and risc0-core 3.0.2 with the recursion circuit `kaspa-r0-recursion-legacy` 0.1.0 (the verifier-only port of risc0-circuit-recursion 4.0.4 that rusty-kaspa pins), patched only to count operations and record values. Seal: rusty-kaspa `crypto/txscript/src/zk_precompiles/tests/data/succinct.seal.hex`, verified as rusty-kaspa's `verify_integrity` does.
- Scripts and harness: [bench/](bench/README.md). `bench/risc0/run.sh` reruns everything; the counts, parts and prices are in `bench/risc0/results/`.
