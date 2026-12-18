# Opcode border line: a short answer

With conjectured bits, no Stwo change is needed at any level; proven bits above about 74 need prover-side changes. 6 of the 7 added opcodes are generic, and Fold serves FRI-based systems only; 6 are simple and 1 (MerkleMultiVerify) complex. The verifier uses no native inversion: every inverse is checked against a witness with OpFieldBatchInv, so #1195's OpFieldInv could be removed. The minimum for one transaction is 4 opcodes at 96–111 proven bits and 6 at 128.

## Opcodes, step by step

Proven and conjectured bits are what one transaction reaches once the whole step is in; opcodes in the same step are needed together.

| Step | Opcode | Does | Generic ↔ specialized | Complexity (own lines) | Proven bits | Conjectured bits |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | OpFieldDot | inner products | generic | simple (no branches), ~99 | 96 (using #1195's OpFieldInv) | [TODO] |
| 1 | OpGather | picks elements by index | generic | simple (branches on indices only), ~27 | 96 (using #1195's OpFieldInv) | [TODO] |
| 1 | OpFieldBitProduct | products selected by the bits of an index | generic (FRI/STIR/WHIR query points, eq(x, r) in sumcheck systems) | simple (branches on bits only), ~92 | 96 (using #1195's OpFieldInv) | [TODO] |
| 2 | OpFieldBatchInv | inverses checked against one witness inverse; no native inversion | generic | simple (no branches), ~89 | 111 (96 and up without native inversion) | [TODO] |
| 3 | OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles | FRI-based systems only (circle or multiplicative domain) | simple (no branches), ~152 | 128 (2.8% compute margin) | [TODO] |
| 3 | OpMerkleMultiVerify | several Merkle openings against one root | generic | complex (branches: sorts and deduplicates positions, 7 failure paths), ~95 | 128 (2.8% compute margin) | [TODO] |
| 4 | OpFieldReduce | bytes to field elements (hash to field) | generic | simple (no branches), ~58 | 128 (3.4% compute margin) | [TODO] |

Consensus code after each step: about 840, 930, 1,170 and 1,230 lines. This includes about 80 lines shared by the opcodes (dispatch, prices) and the speedup below.

Every step also needs a speedup of the field opcodes for 31-bit fields (about 540 lines, no branches, no new opcode). It makes the arithmetic of #1195's field opcodes and of Dot, BatchInv, BitProduct and Fold faster for primes between 2^24 and 2^31 (M31, BabyBear, KoalaBear, up to two extension levels), so their prices are lower. Without it, only 96 proven bits with all 7 opcodes fit one transaction; the 128-bit proof needs 391K more compute mass.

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
