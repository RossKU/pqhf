# Stwo verification in one Kaspa transaction with generic field opcodes

**Status: a suggestion for discussion, draft.** It builds on PR #1195 (saefstroem), Michael Sutton's [covenant PoC](https://github.com/michaelsutton/kaspa-stwo-covenant-poc), and the design points raised in the R&D chat on loops, pricing, block capacity and native inversion. Numbers marked *(model)* are computed from measured parts; all others are measured. [TODO: refresh every number from the final branch]

## In short

Add 9 generic opcodes to #1195, about 750 lines of consensus code [TODO: final count]. No loops, no change to any mass limit, no STARK-specific opcode. With them, one Stwo proof is verified in one transaction, up to 128 bits of proven soundness.

| Proof | Soundness (bits) | Counted as | NIST category | Stwo prover change | Tx with #1195 as is | Tx with the 9 opcodes | Tx bytes | Compute mass (charged) | Transient mass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| #1195 fixture (blowup 2, 70 queries, PoW 26) | 96 | conjectured | — | none | 17–21 (PoC) | [TODO] | 2.08 MB over all txs (PoC) | [TODO] | [TODO] |
| blowup 128, 15 queries | 131 | conjectured | — | none | does not fit | **1** | 151,914 | 345,084 | 607,656 |
| blowup 128, final layer with per-round PoW | 99 | proven | — | 4 files, +16 lines | does not fit | **1** | 197,406 | 454,476 | [TODO] |
| blowup 128, 21 queries, per-round PoW | ~108 | proven | — | small (per-round PoW) | does not fit | **1** | 189,683 | 437,653 | 758,732 |
| M31^6 secure field, blowup 128, 25 queries, PoW 44 | 128 | proven | 1 (AES-128) | M31^6 field + per-round PoW | does not fit | **1** *(model)* | 235,878 *(model)* | 460,280 *(model)* | 943,512 *(model)* |

Limits per transaction: compute mass 500,000, transient mass 1,000,000. "Conjectured" counts each query as log2(blowup) bits; this relies on a proximity-gap conjecture whose strongest form was disproved in December 2025 (ePrint 2025/2046). "Proven" uses only proven bounds.

## Why proven 128 bits

Ori Newman's [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) moves Kaspa to hash-based cryptography because "the pace of AI-assisted cryptanalysis has made us less confident" in today's assumptions. The same reasoning applies to STARK parameters: a security level counted under a conjecture can shrink when the conjecture is weakened, as happened in December 2025. A level that rests only on proven bounds keeps its margin, and 128 proven bits is comparable to AES-128. The 9 opcodes make that level fit one transaction; the covenant builder can still choose a lower one.

## Design points and how this follows them

| Point raised | How this change follows it |
| --- | --- |
| No loops; execution time should stay at most proportional to script size | [TODO] |
| Mass is a function of the transaction alone, known before execution | [TODO] |
| Opcode prices come from benchmarks, per byte where data-dependent | [TODO] |
| Avoid native inversion; check a claimed inverse from the witness | [TODO] |
| A ladder of complexity: M31 + BLAKE2s is the base; where to draw the line | [TODO: see the opcode table] |
| Field ops look inefficient (BN254 PoC at 43× the Groth16 precompile price) | [TODO: speedups, Groth16 before/after] |
| Higher security bits take space | [TODO: bytes per bit from the table] |
| One transaction is at most half a block | [TODO] |
| The covenant builder chooses the security level | The opcodes fix no parameter; blowup, queries and PoW are chosen by the verifier script |
| Proof parallelism through DAG parallelism | Independent proofs verify in independent transactions, in parallel |

## The opcodes

| Opcode | What it does | What it replaces | Other uses | Price |
| --- | --- | --- | --- | --- |
| [TODO: one row per opcode after the final set is fixed] | | | | |

## Prover side (outside the hard fork)

[TODO: Stwo changes needed for the proven rows: per-round proof of work, M31^6 secure field; size of each change.]

## Reference

[TODO: PR link, test commands.]
