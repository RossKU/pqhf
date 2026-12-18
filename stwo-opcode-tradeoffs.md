# Opcode border line: a short answer

With conjectured bits, no Stwo change is needed at any level; proven bits above about 72 need prover-side changes. None of the 7 added opcodes is Stwo-specific: 6 are generic, and OpFieldFold serves FRI-based systems only. 6 are simple and 1 (OpMerkleMultiVerify) is complex. From step 2 on, consensus never computes an inverse: OpFieldBatchInv takes one witness value w, the claimed inverse of the product of a whole batch, checks product × w = 1, and derives every inverse in the batch with multiplications only (the few single inverses are witness values checked with one OpFieldMul). The minimum for one transaction is 3 opcodes at 96.3 proven bits (using #1195's OpFieldInv), 4 without native inversion (96.3 to 110.5 proven bits) and 6 at 128.1.

Proven bits are for the whole recursion chain (union bound over its layers), rounded to one decimal.

## Steps

Each step adds to the previous one; the bits are what one transaction reaches once the step is in. Conjectured bits use Stwo's own count (query PoW + log2(blowup) × queries, as #1195 counts its 96) with unchanged Stwo, blowup 2^7 and a 30-bit query PoW; 96 conjectured bits need 10 queries and fit from step 1 on. Conjectured values are a first pass, to be confirmed with full proofs.

| Step | Adds | Lines added (total) | Proven bits | Conjectured bits |
| --- | --- | --- | --- | --- |
| 0 | 31-bit speedup of the field arithmetic (no new opcode) | ~540 (540) | does not fit one transaction | — |
| 1 | Dot, Gather, BitProduct | ~390 (930) | 96.3<br>(using #1195's OpFieldInv) | up to 149<br>(17 queries) |
| 2 | + BatchInv | ~55 (985) | 96.3 to 110.5<br>(without native inversion) | up to 177<br>(21 queries) |
| 3 | + Fold, MerkleMultiVerify | ~180 (1,165) | 128.1<br>(margins: 2.8% compute, 1.8% transient) | up to 226<br>(28 queries) |
| 4 | + Reduce | ~60 (1,225) | 128.1<br>(margins: 3.4% compute, 3.7% transient) | up to 233<br>(29 queries) |

The 7 opcodes add about 690 lines in all; step 1 includes about 270 lines they share (element encoding, mixed-level multiplication, size checks, prices). About 200 of the 540 lines of step 0 are the 31-bit kernels of Dot, BatchInv, BitProduct and Fold.

## Opcodes

"Without it" is the extra compute mass when only that opcode is removed from all 7, for the 128.1-bit proof (the margin is 17K).

| Opcode | Does | Generic ↔ specialized | Complexity (own lines, without 31-bit kernels) | Without it |
| --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple (no branches), ~50 | +1.86M |
| OpGather | picks elements by index | generic | simple (branches on indices only), ~27 | +239K |
| OpFieldBitProduct | products of bases selected by the bits of an index | generic (points selected by the bits of a query index: query points, FRI twiddles; element-wise products) | simple (branches on bits only), ~46 | +212K |
| OpFieldBatchInv | all inverses of a batch from one witness value (the inverse of their product), checked with one comparison; multiplications only | generic | simple (no branches), ~54 | +134K |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles | FRI-based systems only (circle or multiplicative domain) | simple (one position check), ~82 | +47K |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | complex (sorts and deduplicates positions, sibling count depends on positions, 9 failure paths), ~95 | +67K |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple (no branches), ~58 | +3K |
| 31-bit speedup (no new opcode) | faster arithmetic in #1195's field opcodes and in Dot, BatchInv, BitProduct and Fold, so lower prices | 31-bit moduli (2^24 < p < 2^31, such as M31, BabyBear and KoalaBear) with binomial extensions of degree 2, 3, 2×2 or 3×2 | arithmetic only (no branches), ~540 | +391K |

Without the 31-bit speedup, the only proven-bits result left in one transaction is 96.3 bits with all 7 opcodes.

## Stwo changes (prover only, no consensus effect)

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | 72.4 |
| per-round PoW, all layers: proof of work before every challenge, nonces in the proof (about 300 lines each in Stwo and stwo-circuits) | 96.3 and 108.1 |
| the same, plus a smaller final circuit (8-bit XOR tables; stwo-circuits, about 220 lines added and 580 removed) | 110.5 |
| M31^6 secure field in both layers, per-round PoW, final layer only (8 bits before FRI batching), 8-bit XOR tables (Stwo about 1,210 lines; stwo-circuits about 880 added and 1,020 removed, plus a 1,050-line recursion-chain driver; stwo-cairo 3 lines) | 128.1 |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
