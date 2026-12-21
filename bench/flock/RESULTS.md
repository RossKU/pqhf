# Flock: Dot, Gather and BitProduct

Flock's own verifier, counted on real proofs from Flock's own prover; its dominant parts as Kaspa scripts on the proof's values, with #1195's base opcodes and with the opcodes; the whole verifier estimated from the counts and the measured prices. SHA-256 is assumed native (OpSHA256, as Kaspa has it). *(model)* marks numbers computed from measured parts and counts; all others are measured.

## In short

Statement: 256 BLAKE3 compressions (m = 22, the smallest shape Flock registers), SHA-256 Merkle trees and SHA-256 transcript (Flock options). Two settings Flock exposes: **Slim** (rate 1/4, the largest blowup of its configs) and the default **Fast** (rate 1/2).

| | Slim (rate 1/4) | Fast (rate 1/2, default) |
| --- | --- | --- |
| Proven bits, common rule (union bound, grinding credited; for information) | 121.3 | 121.3 |
| Flock's own count (every component ≥ 128, no union bound) | 128 | 128 |
| Proof + commitment | 170,212 + 2,097 B | 287,868 + 4,145 B |
| GF(2^128) products (of them GF(2^256) products) | 159,271 (5,650) | 198,706 (10,637) |
| Inversions (challenge-dependent) | 425 (393) | 425 (393) |
| Additions | 44,755,368 (44,508,243 in the R1CS matrix evaluation) | 44,796,995 |
| SHA-256: leaves, nodes, transcript hashes, PoW | 220, 1,059, 391 (5.7 MB), 109 | 423, 1,090, 493 (9.5 MB), 109 |
| #1195 base opcodes, native SHA-256 *(model)* | 4,212M compute mass (8,423 blocks) | 5,339M (10,677 blocks) |
| + the three, vector form (products by OpFieldDot and OpFieldBitProduct) *(model)* | 2,326M (4,653 blocks) | 2,946M (5,891 blocks) |
| Without OpFieldDot, vector form *(model)* | +0.14M | +0.17M |
| Without OpFieldBitProduct, vector form *(model, at most)* | +2.4M | +3.0M |
| Without OpGather, vector form (it only does 3 phi8 lookups) | +0 | +0 |
| Products by OpGather byte tables instead (measured price, model total) | 61M (123 blocks) | 73M (146 blocks) |
| Without OpFieldDot or OpFieldBitProduct, table form | +0 (the table form uses neither) | +0 |
| Without OpGather, table form: products back to OpFieldDot *(model)* | +2,265M | +2,873M |
| Binary fast path, + the three *(model, the prototype's prices)* | 18.6M (37 blocks), 96% the matrix evaluation's additions | 18.9M (38 blocks) |

Compute mass is execution only (units / 100); a block holds 500,000. "Without it" is the extra compute when only that opcode is removed from the three. Neither setting fits a transaction.

- **Dot and BitProduct**: the same element price, so together they save 44.8% of the verifier *(model)* (45% to 50% measured per part), and either alone stands in for the other: OpFieldBitProduct does products element-wise, OpFieldDot does a chained product as length-1 calls. Removing one of them costs under 0.2%.
- **Gather**: in the vector form it does only three table lookups (phi8) per proof; opened rows are already in the field opcodes' encoding of GF(2^128). As in leanVM, though, it multiplies binary-field elements far more cheaply than the field opcodes: the 256 carry-less byte products of a GF(2^128) product are looked up in a 64K-entry table, placed by a second OpGather and summed with OpXor, and the high half is reduced with a 4,096-entry table. Measured on the proof's values: **25,838 units per product** in a batch of 127, 98 times cheaper than OpFieldMul and 54 times cheaper than an OpFieldDot element (about 1.6 units per GF(2) multiplication). A sumcheck round costs 0.50M units instead of 4.20M with OpFieldDot (small batches: the two table copies dominate), an L0 query's row combination 2.61M instead of 131M. Used that way, removing OpGather costs +2,265M (Slim, *model*): the opcode is the largest saving of the three for Flock.
- **What dominates** *(model)*: GF(2^128) products at the generic field-opcode prices (a product is priced as 16,892 GF(2) multiplications). With table products, products are still 69% (4.3G units) and the R1CS matrix evaluation's 44.5M additions 29%: Flock's lincheck evaluates the circuit's sparse matrices in O(nnz) (BLAKE3 here; a small circuit makes it small). With a fast path the additions dominate. Hashing is 0.01% to 0.3%.

## Proven bits (for information)

Flock's strict profiles put every component at 128 bits or more, work-normalized (`docs/128-bit-grinding-audit.md`): Ligerito in the Johnson regime (η = 0.02, BCHKS25 Thm 4.6, [ePrint 2025/2055](https://eprint.iacr.org/2025/2055); proximity and MCA arithmetic over GF(2^256)), the query term (√ρ + η)^Q with 16-bit query PoW, and every algebraic challenge over GF(2^128) ground with `floor(log2 D) + 1` bits for degree D. A union bound over its 109 PoW-protected sites (100 PIOP and transport sites below 2^-128 each, 9 Ligerito terms of 128.2 to 130.2 bits; the remaining terms are 218 bits and more) gives 121.3 bits for both settings. Measured but outside this scope: 7 more PoW bits at every site (prover and verifier, `FLOCK_EXTRA_POW_BITS=7`) give 128.3 bits with the same verifier counts.

## Flock's verifier, counted (Slim)

`kaspa_count.rs` proves with `Blake3Setup::with_profile`, runs `setup.verify` with the patch's counters (every GF(2^128) product, square, unreduced product, GF(2^256) product, addition, inversion and its input, F8 product, phi8 lookup, SHA-256 call and byte), and checks that 8 proofs with one byte changed are rejected.

| Phase | GF(2^128) products | of them in GF(2^256) | Inversions | Additions | Hashing |
| --- | --- | --- | --- | --- | --- |
| Zerocheck | 551 | | 148 | 597 | 37 squeezes, 18 PoW |
| Lincheck sumcheck | 219 | | 64 | 234 | 22 squeezes, 11 PoW |
| Lincheck: R1CS matrix evaluation (O(nnz) of the circuit) | 50,621 | | 64 | 44,508,243 | |
| Ring switch | 1,534 | | 128 | 784 | 4 squeezes, 2 PoW |
| Claim batching, merged sumcheck (15 rounds) | 92 | | | 152 | 32 squeezes, 16 PoW |
| Fold tables: Moore-inverse coefficients (2 × 128 × 128) | 33,024 | | | 69,376 | |
| Jagged Frobenius assist | 30,589 | | | 130,429 | 98 squeezes, 48 PoW |
| Ligerito L0 (119 queries × 46 lanes), L1 (60 × 16), L2 (41 × 16): sumchecks, Merkle, row combinations | 15,928 | 252 F256 × F256, 7,330 F256 × F128 | | 15,862 | 220 leaves, 1,059 nodes, 46 squeezes, 13 PoW |
| Ligerito residual (OOD and consistency claims) | 26,570 | 5,378, 2,782 | 21 | 29,499 | |
| Rest | 143 | 20, 25 | | 192 | 4 squeezes, 1 PoW |
| Total | 159,271 | | 425 | 44,755,368 | 391 SHA-256 transcript hashes (5.73 MB), 109 PoW |

GF(2^256) products are counted as Flock computes them (Karatsuba, 3 GF(2^128) products; F256 × F128, 2). 32 of the 425 inversion inputs are the same in different proofs (constants). Tables: `results/flock-counts-256-slim-x0.txt`, `results/flock-counts-256-fast-x0.txt`.

## Parts as Kaspa scripts (measured)

On the values Flock's verifier read or computed for the Slim proof; each gives the same value (the row combination also checked against Flock's whole L0 sum recomputed on the host) and rejects the payload with one byte changed. GF(2^128) is `x^128 = x^7 + x^2 + x + 1` (Flock's bit layout is the opcodes' packed encoding); GF(2^256) is two coordinates with Karatsuba, as in Flock; additions are OpXor.

| Part | Per | Base opcodes | + opcodes | Saved |
| --- | --- | --- | --- | --- |
| Sumcheck round, GF(2^128) (zerocheck, lincheck, merged, Frobenius rounds) | round | 7,623,431 | 4,201,371 (OpFieldDot) | 44.9% |
| Sumcheck round, GF(2^256) (Ligerito) | round | 27,918,281 | 13,972,749 (three OpFieldDot by Karatsuba; squares by element-wise OpFieldBitProduct) | 50.0% |
| L0 row combination, 46 lanes, and the query batching | query | 238,741,115 | 131,012,197 (OpFieldDot) | 45.1% |
| eq weight at a query index, 7 factors | weight | 15,234,511 | 8,379,479 (OpFieldBitProduct) | 45.0% |
| Capped Merkle opening at L0 (736-byte leaf, 5 nodes), OpSHA256 and OpCat | opening | 9,490 | | |
| Transcript squeeze, 19,216 absorbed bytes, 1,904 out | squeeze | 3,557,725 | | |

Products by OpGather table lookup, no field opcode (`tmul` in the parts file); each accepts, gives the verifier's values and rejects one changed byte:

| Part | Table form | OpFieldDot form | Without OpGather |
| --- | --- | --- | --- |
| 1 GF(2^128) product (a batch of 1; the two table copies, 196,608 units, dominate) | 236,161 | 1,393,665 per element | |
| 8 products in one batch, per product | 50,674 | | |
| 127 products in one batch (the most a batch holds: u16 indices), per product | 25,838 | | |
| Sumcheck round, GF(2^128) (2 batches, 3 products) | 496,903 | 4,201,371 | +3,704,468 (8.5×) |
| L0 row combination, per query (2 queries: 3 batches, 188 products) | 2,610,602 | 131,012,197 | +128,401,595 (50×) |

The tables are a 128 KB product table (entry b + 256·(!a) the carry-less product of the bytes a and b) and a 64 KB reduction table (entry v + 256k = v·x^(128+8k) reduced): 196,608 bytes. Built in the script from 6 KB of constants (the products by the 8 powers of two and the 128 reduced powers of x, doubled by OpGather copies and OpXor, then reversed by one OpGather): **1,670,335 units** and 17,465 bytes of script, checked against the constant tables. Carried as script constants instead: 196,608 bytes (786K transient mass), 0 units. The OpGather index patterns are 3,138 bytes per product, the same for every batch of one shape (script data, or picked from one copy at 1 unit per byte).

Also measured, for the other opcodes of the seven: an inverse costs 2,538,411 as a witness checked by OpFieldMul, 4,357,147 with OpFieldBatchInv, 639,490,983 with #1195's OpFieldInv; OpMerkleMultiVerify costs 36,604 per opening (OpHashChain 18,589); OpFieldReduce rejects p = 2; OpFieldFold over GF(2^128) is symmetric in its two values, (e + o)(1 + αt), unlike Ligerito's multilinear fold. Script and output: `kaspa/flock_parts.rs`, `results/flock-parts.txt`.

## Whole verifier *(model)*

`summarize.py` (`results/summary.txt`): products (159,271 plus 5,650 products by the constant x^-1 a script needs per GF(2^256) product) at OpFieldMul's 2,536,718 units or an OpFieldDot element's 1,393,665; 393 inverses as witnesses checked with OpFieldMul in both columns; additions 40 units as OpXor, free inside OpFieldDot; hashing as measured. The table line prices a GF(2^128) product (and each inverse check) at the measured 25,838 units and adds two table copies (196,608 units each) per challenge draw, since a round's products wait for its challenge. The fast-path line uses the prototype's binary fast path over GF(2^128), measured: 3,516 units per OpFieldMul and 340 per Dot element ([../proto/RESULTS.md](../proto/RESULTS.md)).

## Scope

- The table form's whole-verifier total is a model (measured price × counts, two table copies per challenge); only the parts above are scripted that way. Its GF(2^256) products are counted as Flock's 3 GF(2^128) products plus one by x^-1.
- The split of products between OpFieldDot and OpFieldBitProduct is by phase; both have the same element price, so the totals do not depend on it, only the small "without it" rows *(model)*.
- Flock's default BLAKE3 trees and transcript were not used: they hash BLAKE3 chaining values and squeeze its XOF, which OpBlake3 does not compute.

## How measured

- Flock: succinctlabs/flock `d5050a6` with `patches/kaspa-bench.patch` (counters, phase marks, value records; also an extra-PoW knob and m = 20 configs, unused here). Linux, Rust stable.
- Opcodes: RossKU/rusty-kaspa `stwo-vector-opcodes` `6bdd762`, Rust 1.95.0.
- Rerun: `bench/flock/run.sh` (`STEP=1` in Linux, `STEP=2` where rusty-kaspa builds).
