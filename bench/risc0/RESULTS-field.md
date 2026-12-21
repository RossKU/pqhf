# RISC Zero: the field parts with and without each of the three opcodes

With the hash taken as native, what is left for OpFieldDot, OpGather and OpFieldBitProduct is the field arithmetic of the verifier. Every number below is measured on the real seal (native parameters: BabyBear^4, blowup 4, 50 queries): each part runs on the values RISC Zero's verifier read and computed, gives the same values, and rejects the payload with one byte changed (queries 0, 17 and 49). Totals are parts × counts. Units are script units; compute mass is units / 100.

- **Base**: #1195's opcodes only. **+3**: with OpFieldDot, OpGather and OpFieldBitProduct.
- **Without X**: the cheaper of two measured forms. One is the +3 form with X's work done by base opcodes in place: single OpFieldMul and OpFieldAdd for Dot, one OpFieldMul per set bit for BitProduct (selector bits tested in the script when they are only known at run time), the elements read from the payload or cut from a copy and concatenated for Gather. The other is the base form, which has none of the three. "(base)" marks where the base form is cheaper.

## RISC Zero's field (x^4 = −11, one level; generic path)

| Part | Count | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- | --- |
| DEEP-ALI per query | 50 | 2,192,191 | 259,696 | 2,192,191 (base) | 274,257 | 447,532 |
| FRI fold, round 0 | 50 | 548,257 | 204,617 | 548,257 (base) | 203,955 | 226,896 |
| FRI fold, round 1 | 50 | 541,980 | 204,214 | 541,980 (base) | 203,552 | 220,590 |
| FRI fold, round 2 | 50 | 529,615 | 203,812 | 529,615 (base) | 203,150 | 208,192 |
| FRI final polynomial per query | 50 | 632,439 | 85,961 | 632,439 (base) | 85,961 | 90,341 |
| U values at z | 1 | 27,284,851 | 5,650,124 | 27,284,851 (base) | 5,729,385 | 5,971,388 |
| Constraint polynomial at z | 1 | 69,438,793 | 16,606,457 | 69,438,793 (base) | 23,712,790 | 46,735,268 |
| **Total (parts × counts)** | | 318.95M units, **3.19M mass** | 70.17M, **0.70M** | 318.95M, **3.19M** | 77.99M, **0.78M** | 112.38M, **1.12M** |
| Extra over +3 | | | | **+2.49M** | **+0.08M** | **+0.42M** |

## The 2×2 re-encoding (u² = −11, v² = u; 31-bit fast path)

| Part | Count | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- | --- |
| DEEP-ALI per query | 50 | 1,915,769 | 145,654 | 1,915,769 (base) | 160,215 | 352,172 |
| FRI fold, round 0 | 50 | 487,325 | 104,006 | 487,325 (base) | 103,344 | 125,175 |
| FRI fold, round 1 | 50 | 481,188 | 103,483 | 481,188 (base) | 102,821 | 119,009 |
| FRI fold, round 2 | 50 | 469,103 | 102,961 | 469,103 (base) | 102,299 | 106,891 |
| FRI final polynomial per query | 50 | 553,677 | 74,371 | 553,677 (base) | 74,371 | 78,301 |
| U values at z | 1 | 23,787,399 | 875,886 | 23,787,399 (base) | 955,147 | 1,162,698 |
| Constraint polynomial at z | 1 | 60,575,441 | 6,234,330 | 60,575,441 (base) | 13,340,663 | 37,112,408 |
| **Total (parts × counts)** | | 279.72M units, **2.80M mass** | 33.63M, **0.34M** | 279.72M, **2.80M** | 41.45M, **0.41M** | 77.35M, **0.77M** |
| Extra over +3 | | | | **+2.46M** | **+0.08M** | **+0.44M** |

## What it says

- **Dot is what matters, then BitProduct.** Without OpFieldDot the field parts cost 4.5 times as much (fast path: 8.3 times); replacing only Dot's work in place is worse still (+6.7M, fast path +6.1M), because the vector forms lean on Dot for work the base form does another way (the FRI fold's 16×16 interpolation matrix against the base form's butterflies), so the base form is the better form without Dot in every part. Without OpFieldBitProduct: +0.42M (+0.44M on the fast path), mostly in the constraint polynomial (its 4,679 products are one OpFieldBitProduct in the +3 form) and the DEEP divisors. Without OpGather: +0.08M, almost all in the constraint polynomial (operands lined up from its pool) and DEEP-ALI; in the FRI folds the in-place reads are slightly cheaper than the Gather (by 660 units), because their operands come straight from the payload.
- **The fast path halves the +3 total** (0.70M → 0.34M) and does not change the order.
- **Not scripted:** the check polynomial at z and the mixing of the U coefficients (911 products, 772 additions). They are not in these totals; at single-opcode prices they are 0.083M (generic) and 0.072M (fast path) of compute mass *(model)*.

## How measured

[kaspa/risc0_parts.rs](kaspa/risc0_parts.rs), test `risc0_field_without` (opcodes: RossKU/rusty-kaspa `stwo-vector-opcodes`, `6bdd762`, Rust 1.95.0); the base-opcode forms of the three opcodes are the `dot_base`, `gather_base` and `bitprod_base` methods of the script builder, switched on per run. Output [results/risc0-field.txt](results/risc0-field.txt); tables by [summarize_field.py](summarize_field.py) → [results/summary-field.txt](results/summary-field.txt).
