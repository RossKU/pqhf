# Opcode border line: a short answer

Where the line between generic and specialized opcodes lies, for the opcodes added to rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) (generic field opcodes) to verify a Stwo proof in one transaction. How they fare on other proof systems: [opcode-generality-benchmark.md](opcode-generality-benchmark.md).

## In short

| Design | Simple ↔ complex | Generic ↔ specialized | Unchanged Stwo<br>(conjectured / proven bits) | Changed Stwo<br>(conjectured / proven bits) |
| --- | --- | --- | --- | --- |
| #1195 as it is | simple | generic | does not fit | does not fit |
| + 31-bit speedup of the field arithmetic (~540 lines, no new opcode) | simple | generic | does not fit<br>(96 conjectured bits, 10 queries: 1.10M compute) | does not fit |
| + Dot, Gather, BitProduct, BatchInv (~445 lines) | simple | generic | about 101 / 72.4 | about 116 / 110.5<br>(per-round PoW, 8-bit XOR tables) |
| + Fold, MerkleMultiVerify (~180 lines) | one complex opcode (MerkleMultiVerify) | Fold is FRI-only | about 101 / 72.4 | about 164 / 128.1<br>(M31^6 secure field, per-round PoW in the final layer) |

Conjectured bits count every round under the up-to-capacity conjecture, limited by the field and the earlier layers; with unchanged Stwo (QM31, no grinding before the out-of-domain step) they stop at about 101. 72.4 is unchanged Stwo's chain at blowup 16 and 26 queries, measured in one transaction with all 7 opcodes and the speedup ([stwo-one-transaction.md](stwo-one-transaction.md)); with only the four of its row it was not measured.

The three alone (Dot, Gather, BitProduct on #1195, 271 lines, without the speedup) already verify in one transaction a proof at 96 bits by Stwo's own count: blowup 2^7, query PoW 26, the first 10 queries of a 15-query proof (up to 13 fit). #1195's own fixture (blowup 2, 70 queries) does not fit ([below](#the-three-alone-without-the-speedup)).

The sections below give the details.

For #1195's 96 conjectured bits, no Stwo change is needed; proven bits above about 72 need prover-side changes. None of the 7 added opcodes is tied to Stwo's field or hash, but measured on four other systems only Dot, Gather and BitProduct (and OpFieldFold for RISC Zero, 0.18M) save compute outside Stwo; OpFieldFold serves FRI-based systems only, and over binary fields OpFieldFold and OpFieldReduce do not apply ([opcode-additions.md](opcode-additions.md#the-other-four-of-the-seven)). 6 are simple and 1 (OpMerkleMultiVerify) is complex. Fold (FRI-only) and MerkleMultiVerify (complex) are needed only for 128.1 proven bits; up to 110.5, four generic, simple opcodes suffice. No step needs native inversion. A script takes one witness value w per batch, the claimed inverse of the product of the whole batch, checks product × w = 1 with OpFieldMul, and derives every inverse in the batch with multiplications only; at step 1 this costs about the same as #1195's OpFieldInv. OpFieldBatchInv (step 2) does the same in one opcode, with fewer bytes and less compute. With the 31-bit speedup, the minimum for one transaction is 3 opcodes at 96.3 proven bits, 4 at 110.5 and 6 at 128.1.

Proven bits are for the whole recursion chain; see [stwo-one-transaction.md](stwo-one-transaction.md) for how they are counted.

## Steps

Each step adds to the previous one; the bits are what one transaction reaches once the step is in. The last column uses unchanged Stwo, blowup 2^7 and Stwo's own count (query PoW + log2(blowup) × queries, as #1195 counts its 96): 10 queries with a 26-bit query PoW give 96. For steps 2 to 4 the larger query counts use a 30-bit query PoW and are measured with full proofs; one more query (22 for step 2, 30 for step 4) is over the limit in a run that verifies the first k queries of a 34-query proof. Step 1 is measured on the first k queries of a 21-query proof from a per-round-PoW prover, whose setup costs 3,230 compute more ([bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md#not-measured)).

Sources: steps 0 and 1 are measured in [bench/stwo/](bench/stwo/RESULTS-nospeed.md). Steps 2 to 4 (their query counts and margins), the opcode table's own-line counts and its "Without it" are from the measurements behind [stwo-one-transaction.md](stwo-one-transaction.md): their proofs (the 30-bit-PoW proofs, the 128.1-bit proof) are not in the opcode branch's test data, so they are not rerunnable from bench/.

| Step | Adds | Lines added (total) | Proven bits | #1195's 96 conjectured bits |
| --- | --- | --- | --- | --- |
| 0 | 31-bit speedup of the field arithmetic (no new opcode) | ~540 (540) | does not fit one transaction | does not fit<br>(10 queries: 1.10M compute) |
| 1 | Dot, Gather, BitProduct | ~390 (930) | 96.3<br>(without native inversion: 11.7% compute, 10.3% transient left) | fits<br>(up to 19 queries) |
| 2 | + BatchInv | ~55 (985) | 110.5<br>(5.9% compute, 0.03% transient (272 mass, 68 bytes) left) | fits<br>(up to 21 queries) |
| 3 | + Fold, MerkleMultiVerify | ~180 (1,165) | 128.1<br>(margins: 2.8% compute, 1.8% transient) | fits<br>(up to 28 queries) |
| 4 | + Reduce | ~60 (1,225) | 128.1<br>(margins: 3.4% compute, 3.7% transient) | fits<br>(up to 29 queries) |

Queries beyond 10 add margin, not conjectured bits.

Step 1 is measured with the script of [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md) (`ops3-measurement.patch`, with the speedup), on the first k queries of the branch's 21-query proof (a per-round-PoW prover): 19 queries take 483,466 compute and 981,584 transient; 20 are over both limits. The 96.3-bit proof (per-round PoW, 17 queries; not in the branch's test data), by how the inverses are obtained:

| Inverses at step 1, 96.3 proven bits | Compute | Transient | One transaction |
| --- | --- | --- | --- |
| #1195's OpFieldInv | 441,077 | 892,428 | fits |
| one witness value per batch, checked with OpFieldMul | 441,343 | 896,692 | fits |
| one witness value per element, checked with OpFieldMul | 501,708 | 1,045,752 | does not fit |

The 7 opcodes add about 690 lines in all.

## The three alone, without the speedup

#1195 plus only `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, without the 31-bit speedup (measured; every run accepts the proof, and at the largest query count 10 tampered variants are rejected):

| Proof | Compute | Transient | One transaction |
| --- | --- | --- | --- |
| blowup 2^7, query PoW 26, the first 10 queries of a 15-query proof (96 bits by Stwo's own count) | 405,673 | 578,812 | fits (18.9% compute left) |
| the same proof, its first 13 queries | 486,815 | 709,380 | fits (2.6% left) |
| the same proof, its first 14 queries | 513,781 | 752,844 | does not fit |
| #1195's fixture (blowup 2, 70 queries) | 2,289,016 | 4,460,584 | does not fit (11 of its 70 queries fit) |

These use #1195's OpFieldInv. With witness inverses instead, a 10-query proof also fits: 401,407 compute and 580,948 transient with one witness value per batch, 431,835 and 669,060 with one per element (405,463 and 578,372 with OpFieldInv on the same proof). With the 31-bit speedup (step 1 above) the same script fits up to 19 queries. The three opcodes and the vector code they share are 271 lines; the measured engine also carries 73 lines of changes to #1195's existing field code (Barrett reduction, a fixed charge, recalibrated prices), which the measured prices use and the opcodes' logic does not: 344 in all, counted against #1195. Step 1 above counts about 390 in the Stwo branch, on top of the speedup. Details: [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md).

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

Without the 31-bit speedup, of the proven-bits proofs measured that way (96.3, 108.1 and 128.1 bits, all 7 opcodes), only 96.3 fits one transaction; the 72.4-bit proof was not measured without it (for conjectured bits, the three alone fit 96 bits: [above](#the-three-alone-without-the-speedup)).

## Stwo changes (prover only, no consensus effect)

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | 72.4 |
| per-round PoW, all layers: proof of work before every challenge, nonces in the proof (about 300 lines in Stwo and about 290 in stwo-circuits) | 96.3 and 108.1 |
| the same, plus a smaller final circuit (8-bit XOR tables; stwo-circuits, about 220 lines added and 580 removed) | 110.5 |
| M31^6 secure field in both layers, per-round PoW, final layer only (8 bits before FRI batching), 8-bit XOR tables (Stwo about 1,210 lines; stwo-circuits about 880 added and 1,020 removed, plus a 1,050-line recursion-chain driver; stwo-cairo 3 lines) | 128.1 |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
