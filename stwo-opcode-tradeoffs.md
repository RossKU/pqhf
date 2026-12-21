# Opcode border line: a short answer

## In short

| Design | Simple ↔ complex | Generic ↔ specialized | Unchanged Stwo<br>(conjectured / proven bits) | Changed Stwo<br>(conjectured / proven bits) |
| --- | --- | --- | --- | --- |
| #1195 as it is | simple | generic | does not fit | does not fit |
| + 31-bit speedup of the field arithmetic (~540 lines, no new opcode) | simple | generic | does not fit<br>(96 conjectured bits: 3 transactions plus a join) | does not fit |
| + Dot, Gather, BitProduct, BatchInv (~445 lines) | simple | generic | about 101 / about 70 | about 116 / 110.5<br>(per-round PoW) |
| + Fold, MerkleMultiVerify (~180 lines) | one complex opcode (MerkleMultiVerify) | Fold is FRI-only | about 101 / about 70 | about 164 / 128.1<br>(M31^6 secure field, per-round PoW in the final layer) |

Conjectured bits count every round under the up-to-capacity conjecture, limited by the field and the earlier layers; with unchanged Stwo (QM31, no grinding before the out-of-domain step) they stop at about 101.

The sections below give the details.

For #1195's 96 conjectured bits, no Stwo change is needed; proven bits above about 72 need prover-side changes. None of the 7 added opcodes is Stwo-specific: 6 are generic, and OpFieldFold serves FRI-based systems only. 6 are simple and 1 (OpMerkleMultiVerify) is complex. Fold (FRI-only) and MerkleMultiVerify (complex) are needed only for 128.1 proven bits; up to 110.5, four generic, simple opcodes suffice. From step 2 on, consensus never computes an inverse: OpFieldBatchInv takes one witness value w, the claimed inverse of the product of a whole batch, checks product × w = 1, and derives every inverse in the batch with multiplications only (the few single inverses are witness values checked with one OpFieldMul). The minimum for one transaction is 3 opcodes at 96.3 proven bits (using #1195's OpFieldInv), 4 without native inversion (96.3 to 110.5 proven bits) and 6 at 128.1.

Proven bits are for the whole recursion chain; see [stwo-one-transaction.md](stwo-one-transaction.md) for how they are counted.

## Steps

Each step adds to the previous one; the bits are what one transaction reaches once the step is in. The last column uses unchanged Stwo, blowup 2^7 and Stwo's own count (query PoW + log2(blowup) × queries, as #1195 counts its 96): 10 queries with a 26-bit query PoW give 96. The larger query counts use a 30-bit query PoW and are measured with full proofs; for steps 2 and 4, one more query (22, 30) is over the limit in a run that verifies the first k queries of a 34-query proof.

| Step | Adds | Lines added (total) | Proven bits | #1195's 96 conjectured bits |
| --- | --- | --- | --- | --- |
| 0 | 31-bit speedup of the field arithmetic (no new opcode) | ~540 (540) | does not fit one transaction | does not fit<br>(10 queries: 1.12M compute) |
| 1 | Dot, Gather, BitProduct | ~390 (930) | 96.3<br>(using #1195's OpFieldInv; margins: 3.0% compute, 12.4% transient) | fits<br>(up to 19 queries) |
| 2 | + BatchInv | ~55 (985) | 96.3 to 110.5<br>(without native inversion; at 110.5: 5.9% compute, 272 B transient left) | fits<br>(up to 21 queries) |
| 3 | + Fold, MerkleMultiVerify | ~180 (1,165) | 128.1<br>(margins: 2.8% compute, 1.8% transient) | fits<br>(up to 28 queries) |
| 4 | + Reduce | ~60 (1,225) | 128.1<br>(margins: 3.4% compute, 3.7% transient) | fits<br>(up to 29 queries) |

Queries beyond 10 add margin, not conjectured bits.

Step 1's query count is measured with the replacement script of [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md) (`ops3-measurement.patch`, with the speedup), on the first k queries of the branch's 21-query proof: 19 queries take 483,466 compute and 981,584 transient; 20 are over both limits. The 96.3-bit margins are measured on the 96.3-bit proof, which is not in the branch's test data. With the replacement script, the first 17 queries of the 108.1-bit proof (same prover, same circuit size) take 441,714 compute (11.7% left) and 894,576 transient (10.5% left).

The 7 opcodes add about 690 lines in all.

## The three alone, without the speedup

#1195 plus only `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, without the 31-bit speedup (measured; every run accepts the proof and rejects 10 tampered variants):

| Proof | Compute | Transient | One transaction |
| --- | --- | --- | --- |
| blowup 2^7, 10 queries, query PoW 26 (96 bits by Stwo's own count) | 405,673 | 578,812 | fits (18.9% compute left) |
| the same, 13 queries | 486,815 | 709,380 | fits (2.6% left) |
| the same, 14 queries | 513,781 | 752,844 | does not fit |
| #1195's fixture (blowup 2, 70 queries) | 2,289,016 | 4,460,584 | does not fit (11 of its 70 queries fit) |

With the 31-bit speedup (step 1 above) the same script fits up to 19 queries. The three opcodes and the vector code they share are 271 lines; the measured engine also carries 73 lines of changes to #1195's existing field code (Barrett reduction, a fixed charge, recalibrated prices), which the three do not need. Details: [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md).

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
