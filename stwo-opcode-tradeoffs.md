# Opcode border line: a short answer

For #1195's 96 conjectured bits, no Stwo change is needed; proven bits above about 72 need prover-side changes. None of the 7 added opcodes is Stwo-specific: 6 are generic, and OpFieldFold serves FRI-based systems only. 6 are simple and 1 (OpMerkleMultiVerify) is complex. Fold (FRI-only) and MerkleMultiVerify (complex) are needed only for 128.1 proven bits; up to 110.5, four generic, simple opcodes suffice. From step 2 on, consensus never computes an inverse: OpFieldBatchInv takes one witness value w, the claimed inverse of the product of a whole batch, checks product × w = 1, and derives every inverse in the batch with multiplications only (the few single inverses are witness values checked with one OpFieldMul). The minimum for one transaction is 3 opcodes at 96.3 proven bits (using #1195's OpFieldInv), 4 without native inversion (96.3 to 110.5 proven bits) and 6 at 128.1.

Proven bits are for the whole recursion chain (union bound over its layers), rounded to one decimal. The Cairo test proof at the start of the 72.4- to 110.5-bit chains is not included; the 128.1-bit chain has none.

## Steps

Each step adds to the previous one; the bits are what one transaction reaches once the step is in. The last column uses unchanged Stwo, blowup 2^7 and Stwo's own count (query PoW + log2(blowup) × queries, as #1195 counts its 96): 10 queries with a 26-bit query PoW give 96. The larger query counts use a 30-bit query PoW and are measured with full proofs; for steps 2 and 4, one more query (22, 30) is over the limit in a run that verifies the first k queries of a 34-query proof.

| Step | Adds | Lines added (total) | Proven bits | #1195's 96 conjectured bits |
| --- | --- | --- | --- | --- |
| 0 | 31-bit speedup of the field arithmetic (no new opcode) | ~540 (540) | does not fit one transaction | does not fit<br>(10 queries: 1.12M compute) |
| 1 | Dot, Gather, BitProduct | ~390 (930) | 96.3<br>(using #1195's OpFieldInv; margins: 3.0% compute, 12.4% transient) | fits<br>(up to 17 queries) |
| 2 | + BatchInv | ~55 (985) | 96.3 to 110.5<br>(without native inversion; at 110.5: 5.9% compute, 272 B transient left) | fits<br>(up to 21 queries) |
| 3 | + Fold, MerkleMultiVerify | ~180 (1,165) | 128.1<br>(margins: 2.8% compute, 1.8% transient) | fits<br>(up to 28 queries) |
| 4 | + Reduce | ~60 (1,225) | 128.1<br>(margins: 3.4% compute, 3.7% transient) | fits<br>(up to 29 queries) |

Queries beyond 10 add margin, not conjectured bits: Stwo's count leaves out the field and the earlier layers. The two inner layers of this chain count 128 and 130, and with QM31 (about 2^124) the out-of-domain step limits each layer (2^20 or 2^21 rows) to about 101 to 102 bits. Conjectured bits also rely on the up-to-capacity conjecture, whose strongest form was disproved in December 2025 ([ePrint 2025/2046](https://eprint.iacr.org/2025/2046)).

The 7 opcodes add about 690 lines in all; step 1 includes about 270 lines they share (element encoding, mixed-level multiplication, size checks, prices). About 200 of the 540 lines of step 0 are the 31-bit kernels of Dot, BitProduct (step 1), BatchInv (step 2) and Fold (step 3); they take effect only once those opcodes are in.

## Opcodes

"Without it" is the extra compute mass when only that opcode is removed from all 7, for the 128.1-bit proof (the margin is 17K).

| Opcode | Does | Generic ↔ specialized | Complexity (own lines, without 31-bit kernels) | Without it |
| --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple (no branches), ~50 | +1.86M |
| OpGather | picks elements by index | generic | simple (branches on indices only), ~27 | +239K |
| OpFieldBitProduct | products of bases selected by the bits of an index | generic (points selected by the bits of a query index: query points, FRI twiddles; element-wise products) | simple (branches on bits only), ~46 | +212K |
| OpFieldBatchInv | all inverses of a batch from one witness value (the inverse of their product), checked with one comparison; multiplications only | generic | simple (no branches), ~54 | +134K with #1195's OpFieldInv as substitute<br>(+147K and over transient with per-element witness inverses) |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles | FRI-based systems only (circle or multiplicative domain) | simple (one position check), ~82 | +47K |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | complex (sorts and deduplicates positions, sibling count depends on positions, 9 failure paths), ~95 | +67K |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple (no branches), ~58 | +3K |
| 31-bit speedup (no new opcode) | faster extension-field arithmetic in #1195's field opcodes and in Dot, BatchInv, BitProduct and Fold, so lower prices (base-field operations, such as plain M31, keep the generic code) | 31-bit moduli (2^24 < p < 2^31, such as M31, BabyBear and KoalaBear) with binomial extensions of degree 2, 3, 2×2 or 3×2 | arithmetic only (no branches), ~540 | +391K |

Without the 31-bit speedup, the only proven-bits result left in one transaction is 96.3 bits with all 7 opcodes.

## Stwo changes (prover only, no consensus effect)

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | 72.4 |
| per-round PoW, all layers: proof of work before every challenge, nonces in the proof (about 300 lines each in Stwo and stwo-circuits) | 96.3 and 108.1 |
| the same, plus a smaller final circuit (8-bit XOR tables; stwo-circuits, about 220 lines added and 580 removed) | 110.5 |
| M31^6 secure field in both layers, per-round PoW, final layer only (8 bits before FRI batching), 8-bit XOR tables (Stwo about 1,210 lines; stwo-circuits about 880 added and 1,020 removed, plus a 1,050-line recursion-chain driver; stwo-cairo 3 lines) | 128.1 |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
