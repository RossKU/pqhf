# Opcode border line: a short answer

With conjectured bits, no Stwo change is needed at any level; proven bits above about 74 need prover-side changes. 6 of the 7 added opcodes are generic, and Fold serves FRI-based systems only; 6 are simple and 1 (MerkleMultiVerify) complex. The verifier uses no native inversion: every inverse is checked against a witness with OpFieldBatchInv, so #1195's OpFieldInv could be removed. The minimum for one transaction is 4 opcodes at 96–111 proven bits and 6 at 128.

## Steps

Each step adds to the previous one; the bits are what one transaction reaches once the step is in.

| Step | Adds | Lines added (total) | Proven bits | Conjectured bits |
| --- | --- | --- | --- | --- |
| 0 | 31-bit speedup of the field arithmetic (no new opcode) | ~540 (540) | does not fit one transaction | [TODO] |
| 1 | Dot, Gather, BitProduct | ~300 (840) | 96 (using #1195's OpFieldInv) | [TODO] |
| 2 | + BatchInv | ~90 (930) | 111 (96 and up without native inversion) | [TODO] |
| 3 | + Fold, MerkleMultiVerify | ~250 (1,170) | 128 (2.8% compute margin) | [TODO] |
| 4 | + Reduce | ~60 (1,230) | 128 (3.4% compute margin) | [TODO] |

The 7 opcodes add about 690 lines in all (step 1 includes about 80 lines they share: dispatch, prices).

## Opcodes

"Without it" is the extra compute mass when only that opcode is removed from all 7, for the 128-bit proof (the margin is 17K).

| Opcode | Does | Generic ↔ specialized | Complexity (own lines) | Without it |
| --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple (no branches), ~99 | +1.86M |
| OpGather | picks elements by index | generic | simple (branches on indices only), ~27 | +239K |
| OpFieldBitProduct | products selected by the bits of an index | generic (FRI/STIR/WHIR query points, eq(x, r) in sumcheck systems) | simple (branches on bits only), ~92 | +212K |
| OpFieldBatchInv | inverses checked against one witness inverse; no native inversion | generic | simple (no branches), ~89 | +134K |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles | FRI-based systems only (circle or multiplicative domain) | simple (no branches), ~152 | +47K |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | complex (branches: sorts and deduplicates positions, 7 failure paths), ~95 | +67K |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple (no branches), ~58 | +3K |
| 31-bit speedup (no new opcode) | faster arithmetic in #1195's field opcodes and in Dot, BatchInv, BitProduct and Fold, so lower prices | generic (primes between 2^24 and 2^31, such as M31, BabyBear and KoalaBear, up to two extension levels) | arithmetic only (no branches), ~540 | +391K |

Without the 31-bit speedup, the only one-transaction result left is 96 proven bits with all 7 opcodes.

## Stwo changes (prover only, no consensus effect)

With conjectured bits (the way #1195 counts its 96), unchanged Stwo is enough: for example, 131 conjectured bits fit one transaction at 292K compute mass. Proven bits need these changes:

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | about 74 |
| proof of work before every challenge, final layer only (79 lines in Stwo, 27 in stwo-circuits) | 99 |
| proof of work before every challenge, all layers (about 300 lines each in Stwo and stwo-circuits) | 108 |
| the same, plus a smaller final circuit (8-bit XOR tables, stwo-circuits) | 111 |
| the same proof of work, plus the M31^6 secure field (about 1,160 lines in Stwo, 650 in stwo-circuits) | 128 |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
