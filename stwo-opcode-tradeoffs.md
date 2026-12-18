# Opcode border line: a short answer

Consensus needs no Stwo change. All 7 added opcodes are generic, none specific to Stwo; 5 are simple and 2 (MerkleMultiVerify, Fold) moderate. The minimum for one transaction is 4 opcodes at 108–111 proven bits and 6 at 128. With #1195's opcodes alone the same proofs need 6–7 transactions plus a join.

## Opcodes

Sorted by what removing each one costs a 128-bit proof (extra compute mass; the margin is 17K):

| Opcode | Does | Complexity (own lines) | Without it | 128 bits | 108 bits |
| --- | --- | --- | --- | --- | --- |
| OpFieldDot | inner products | simple, ~99 | +1.86M | does not fit | does not fit |
| OpGather | picks elements by index | simple, ~27 | +239K | does not fit | does not fit |
| OpFieldBitProduct | products selected by the bits of an index: ω^index for any FRI/STIR/WHIR query, eq(x, r) for sumcheck systems | simple, ~92 | +212K | does not fit | does not fit |
| OpFieldBatchInv | inverses checked against one witness inverse; no native inversion | simple, ~89 | +134K | does not fit | fits |
| OpMerkleMultiVerify | several Merkle openings against one root | moderate (sorts positions), ~95 | +67K | does not fit | fits |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles, circle or multiplicative domain | moderate, ~152 | +47K | does not fit | fits |
| OpFieldReduce | bytes to field elements (hash to field) | simple, ~58 | +3K | fits | fits |

Lines count each opcode's own consensus code; about 80 more are shared by all of them (dispatch, prices), included in the totals below. Faster arithmetic for 31-bit fields (about 540 lines) adds no opcode; without it the prices stay higher and the 128-bit proof does not fit one transaction *(model)*.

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
| 4 opcodes, ~390 (+ ~540) lines | Dot, BatchInv, Gather, BitProduct | 108–111 proven bits in one transaction |
| 6 opcodes, ~630 (+ ~540) lines | + Fold, MerkleMultiVerify | 128 proven bits in one transaction (2.8% compute margin) |
| all 7, ~690 (+ ~540) lines | + Reduce | 128 proven bits in one transaction (3.4% compute margin) |

(+ ~540): faster arithmetic for 31-bit fields, no new opcode; the one-transaction results above use its prices.

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
