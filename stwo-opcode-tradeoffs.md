# Opcode border line: a short answer

Consensus needs no Stwo change. All 7 added opcodes are generic, none specific to Stwo; 5 are simple and 2 (MerkleMultiVerify, Fold) moderate. The minimum for one transaction is 4 opcodes at 108–111 proven bits and 6 at 128. With #1195's opcodes alone the same proofs need 6–7 transactions plus a join.

## Opcodes

| Opcode | Does | Generic ↔ specialized | Simple ↔ complex (consensus lines) | Without it: extra compute at 128 bits; fits 128 / 108? |
| --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple, ~99 lines | +1.86M; no / no |
| OpFieldBatchInv | inverses, checked against one witness inverse; no native inversion | generic | simple, ~89 lines | +134K; no / yes |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | moderate (sorts positions), ~95 lines | +67K; no / yes |
| OpGather | picks elements by index | generic | simple, ~27 lines | +239K; no / no |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple, ~58 lines | +3K; yes / yes |
| OpFieldBitProduct | products selected by the bits of an index: ω^index for a query point in any FRI/STIR/WHIR system, eq(x, r) for sumcheck-based systems | generic | simple, ~92 lines | +212K; no / no |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles: circle FRI, and multiplicative-domain FRI (Plonky3, RISC Zero, SP1) up to one constant factor | generic to FRI-based systems | moderate, ~152 lines | +47K; no / yes |

Lines count each opcode's own consensus code; about 80 more are shared by all of them (dispatch, prices), included in the totals below. Faster arithmetic for 31-bit fields (about 540 lines) adds no opcode; without it the prices stay higher and the 128-bit proof does not fit one transaction.

## Stwo changes (prover only, no consensus effect)

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | about 74 |
| + proof of work before every challenge (about 80 lines) | 108–111 |
| + M31^6 secure field (about 1,160 lines in Stwo, 650 in stwo-circuits) | 128 |

## Where the line can go

| Line | Opcodes | Result |
| --- | --- | --- |
| #1195 only | none added | 128 bits: 7 transactions, 108 bits: 6 (plus a join) |
| 4 opcodes, ~390 lines | Dot, BatchInv, Gather, BitProduct | 108–111 proven bits in one transaction |
| 6 opcodes, ~630 lines | + Fold, MerkleMultiVerify | 128 proven bits in one transaction (2.8% compute margin) |
| all 7, ~690 lines | + Reduce | 128 proven bits in one transaction (3.4% compute margin) |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
