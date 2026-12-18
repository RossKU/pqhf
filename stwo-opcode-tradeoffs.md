# Opcode border line: a short answer

With conjectured bits, no Stwo change is needed at any level; proven bits above about 74 need prover-side changes. 6 of the 7 added opcodes are generic, and Fold serves FRI-based systems only; 6 are simple and 1 (MerkleMultiVerify) complex. The verifier uses no native inversion: every inverse is checked against a witness with OpFieldBatchInv, so #1195's OpFieldInv could be removed. The minimum for one transaction is 4 opcodes at 96–111 proven bits and 6 at 128.

## Opcodes

| Item | Does | Generic ↔ specialized | Complexity (own lines) | Without it | 128 bits | 108 bits |
| --- | --- | --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple (no branches), ~99 | +1.86M | does not fit | does not fit |
| Speedup of the field opcodes for 31-bit fields | faster arithmetic for 31-bit fields in #1195's field opcodes and in Dot, BatchInv, BitProduct and Fold, so lower prices | generic (primes between 2^24 and 2^31, such as M31, BabyBear and KoalaBear, with up to two extension levels) | arithmetic only (no branches), ~540 | +391K | does not fit | does not fit |
| OpGather | picks elements by index | generic | simple (branches on indices only), ~27 | +239K | does not fit | does not fit |
| OpFieldBitProduct | products selected by the bits of an index | generic (FRI/STIR/WHIR query points, eq(x, r) in sumcheck systems) | simple (branches on bits only), ~92 | +212K | does not fit | does not fit |
| OpFieldBatchInv | inverses checked against one witness inverse; no native inversion | generic | simple (no branches), ~89 | +134K | does not fit | fits |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | complex (branches: sorts and deduplicates positions, 7 failure paths), ~95 | +67K | does not fit | fits |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles | FRI-based systems only (circle or multiplicative domain) | simple (no branches), ~152 | +47K | does not fit | fits |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple (no branches), ~58 | +3K | fits | fits |

Lines count each item's own consensus code; about 80 more are shared by the opcodes (dispatch, prices).

## Stwo changes (prover only, no consensus effect)

With conjectured bits (the way #1195 counts its 96), unchanged Stwo is enough: for example, 131 conjectured bits fit one transaction at 292K compute mass. Proven bits need these changes:

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | about 74 |
| proof of work before every challenge, final layer only (79 lines in Stwo, 27 in stwo-circuits) | 99 |
| proof of work before every challenge, all layers (about 300 lines each in Stwo and stwo-circuits) | 108 |
| the same, plus a smaller final circuit (8-bit XOR tables, stwo-circuits) | 111 |
| the same proof of work, plus the M31^6 secure field (about 1,160 lines in Stwo, 650 in stwo-circuits) | 128 |

## Where the line can go

| Opcodes | Consensus code (incl. the 31-bit speedup) | Result |
| --- | --- | --- |
| none (#1195 only) | none | 128 bits: 7 transactions, 108 bits: 6 (plus a join) |
| Dot, BatchInv, Gather, BitProduct | ~930 lines | 108–111 proven bits in one transaction |
| + Fold, MerkleMultiVerify | ~1,170 lines | 128 proven bits in one transaction (2.8% compute margin) |
| + Reduce (all 7) | ~1,230 lines | 128 proven bits in one transaction (3.4% compute margin) |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
