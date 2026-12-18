# Opcode border line: a short answer

Consensus needs no Stwo change. All 7 added opcodes are generic and simple; none is specific to Stwo. The minimum for one transaction at 128 proven bits is [TODO].

## Opcodes

| Opcode | Does | Generic ↔ specialized | Simple ↔ complex | Without it (128-bit / 108-bit proof) |
| --- | --- | --- | --- | --- |
| OpFieldDot | inner products | generic | simple, [TODO] lines | [TODO] |
| OpFieldBatchInv | inverses, checked against one witness inverse; no native inversion | generic | simple, [TODO] lines | [TODO] |
| OpMerkleMultiVerify | several Merkle openings against one root | generic | moderate, [TODO] lines | [TODO] |
| OpGather | picks elements by index | generic | simple, [TODO] lines | [TODO] |
| OpFieldReduce | bytes to field elements (hash to field) | generic | simple, [TODO] lines | [TODO] |
| OpFieldBitProduct | products selected by the bits of an index: ω^index for a query point in any FRI/STIR/WHIR system, eq(x, r) for sumcheck-based systems | generic | simple, [TODO] lines | [TODO] |
| OpFieldFold | 2^s → 1 FRI folding with caller-supplied twiddles: circle FRI, and multiplicative-domain FRI (Plonky3, RISC Zero, SP1) up to one constant factor | generic to FRI-based systems | simple, [TODO] lines | [TODO] |

Faster arithmetic for 31-bit fields (about 540 lines) adds no opcode; without it the prices stay higher and the 128-bit proof does not fit one transaction.

## Stwo changes (prover only, no consensus effect)

| Prover | Proven bits in one transaction |
| --- | --- |
| unchanged Stwo | about 74 |
| + proof of work before every challenge (about 80 lines) | 108–111 |
| + M31^6 secure field (about 1,160 lines in Stwo, 650 in stwo-circuits) | 128 |

## Where the line can go

| Line | Opcodes | Result |
| --- | --- | --- |
| minimal | [TODO] | [TODO] |
| [TODO] | [TODO] | [TODO] |
| all 7 | all | 128 proven bits in one transaction, 3.4% compute margin |

Details: [stwo-one-transaction.md](stwo-one-transaction.md) · PR: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5)
