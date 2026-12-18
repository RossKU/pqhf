# Stwo verification in one Kaspa transaction with generic field opcodes

**Status: a suggestion for discussion, draft.** It builds on PR #1195 (saefstroem), Michael Sutton's [covenant PoC](https://github.com/michaelsutton/kaspa-stwo-covenant-poc), and the design points raised in the R&D chat on loops, pricing, block capacity and native inversion. Numbers marked *(model)* are computed from measured parts; all others are measured. [TODO: refresh every number from the final branch]

## In short

Add 7 generic opcodes to #1195, about 650 lines of consensus code. With them, one Stwo proof with up to about 111 bits of proven soundness is verified in one transaction. No loops, no change to any mass limit, no STARK-specific opcode.

Strongly recommended in addition: faster arithmetic for 31-bit fields, about 550 lines, no new opcode (the "(+ ~550)" in the table). Every result is the same without it, but the opcodes then keep higher prices and the 128-bit proof does not fit one transaction.


| Who | What they gain | Numbers |
| --- | --- | --- |
| Covenant and app builders | One proof is verified in one transaction, atomically: no start, parallel and join stages, and no state handed between them | 1 transaction for a proof made with blowup 128 (15–25 queries). #1195's test proof uses blowup 2 and needs 70 queries: 17 → 4 transactions |
| Holders and users | Security that does not rest on a conjecture, up to the AES-128 level | up to 128 proven bits |
| Nodes | No loops, all work prepaid from operand sizes, bounded verification time, less block space per proof | 128-bit proof: about 7 ms (about 150 Schnorr verifications) and 0.24 MB *(model)* |
| The protocol | Generic field and hash building blocks, no STARK-specific opcode; other proof systems can use them, and a broken verifier can be replaced without a hard fork | 7 opcodes |

| Proof | Soundness (bits) | Counted as | NIST category | Stwo prover change | Tx with #1195 as is | Tx with the 7 opcodes | Consensus code added | Tx bytes | Compute mass (charged) | Transient mass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| #1195 fixture (blowup 2, 70 queries, PoW 26) | 96 (proven: 60) | conjectured | — | none | 17 (#1195's staged test) | 4 (at most 21 of the 70 queries per tx) | none (#1195 as is) | 2.08 MB over all txs | — | — |
| blowup 128, 15 queries | 131 (proven: 70) | conjectured | — | none | does not fit | **1** | 7 opcodes, ~650 lines | 151,914† | 345,084† | 607,656† |
| blowup 16, 25 queries, PoW 30, unchanged Stwo | 75 | proven | — | none | does not fit | [TODO] | 7 opcodes, ~650 lines | [TODO] | [TODO] | [TODO] |
| blowup 128, per-round PoW (final layer only) | 99 | proven | — | 6 files, +79 lines | does not fit | **1** | 7 opcodes, ~650 lines | 197,406† | 454,476† | 789,624† |
| blowup 128, 21 queries, per-round PoW | 108 | proven | — | ~300 lines (per-round PoW) | does not fit | **1** | 7 opcodes, ~650 lines | 190,661 | 379,231 | 762,644 |
| blowup 128, 23 queries, per-round PoW, 8-bit XOR tables | 111 (110.5 over the recursion chain) | proven | — | per-round PoW + smaller final circuit (stwo-circuits) | does not fit | **1** | 7 opcodes, ~650 lines | 187,796† | 431,266† | 751,184† |
| M31^6 secure field, blowup 128, 25 queries, PoW 44 | 128 | proven | 1 (AES-128) | M31^6 field + per-round PoW | does not fit | **1** *(model)* | 7 opcodes, ~650 (+ ~550) lines | 237,362 *(model)* | 474,534 *(model)* | 949,448 *(model)* |

Block limits: compute mass 500,000, transient mass 1,000,000; one transaction may use up to a whole block. [TODO: re-measure † rows] "Conjectured" counts each query as log2(blowup) bits; this relies on a proximity-gap conjecture whose strongest form was disproved in December 2025 (ePrint 2025/2046). "Proven" uses only proven bounds.

## How the bits are counted

- Proven bits follow the round-by-round bounds of the S-two whitepaper ([ePrint 2026/532](https://eprint.iacr.org/2026/532)) in the Johnson regime ([ePrint 2025/2055](https://eprint.iacr.org/2025/2055)), with grinding credited as in [ethSTARK](https://eprint.iacr.org/2021/582).
- Conjectured bits (log2(blowup) per query) rely on the up-to-capacity conjecture, disproved in [ePrint 2025/2046](https://eprint.iacr.org/2025/2046).
- Under these bounds, 128 proven bits needs a large blowup, proof of work before every challenge, and a secure field larger than QM31 (here M31^6). Within that, blowup, query count and proof of work are chosen to fit one transaction.
- [`soundness.py`](soundness.py) recomputes every row (`python3 soundness.py`, or pass your own parameters); its batching and query rounds match Ethereum's [soundcalc](https://github.com/ethereum/soundcalc) at the same Johnson parameter.

## Why proven 128 bits

Ori Newman's [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) moves Kaspa to hash-based cryptography because "the pace of AI-assisted cryptanalysis has made us less confident" in today's assumptions. The same reasoning applies to STARK parameters: a security level counted under a conjecture can shrink when the conjecture is weakened, as happened in December 2025. A level that rests only on proven bounds keeps its margin, and 128 proven bits is comparable to AES-128. The 7 opcodes make that level fit one transaction; the covenant builder can still choose a lower one.

## Design points and how this follows them

| Point raised | How this change follows it |
| --- | --- |
| No loops; execution time should stay at most proportional to script size | No opcode jumps or repeats. Each does a fixed amount of work per element, the element count comes from its operands, and every output must fit the maximum element size. [TODO: note on outputs larger than inputs, charged in advance] |
| Mass is a function of the transaction alone, known before execution | Each price depends only on operand sizes and counts, never on values, and is charged before any work. The compute budget is committed per input, so the mass is known from the transaction alone. |
| Opcode prices come from benchmarks, per byte where data-dependent | Every price is at least 1.5 × the measured time, in units where one Schnorr verification is 100,000, measured in the same run, per element or per hashed byte. The same rule raises the prices of #1195's existing field opcodes (a fixed charge per call, higher prices for large moduli). [TODO: final price-vs-time figures from the final branch] |
| Avoid native inversion; check a claimed inverse from the witness | OpFieldBatchInv takes the claimed inverse of the product from the witness, checks that product × inverse = 1, and derives each inverse by multiplications. The verifier uses no native inversion. One witness value per call instead of one per element keeps the 128-bit proof within the transient limit: 949,448 against 1,001,416 *(model)*. |
| A ladder of complexity: M31 + BLAKE2s is the base; where to draw the line | The base stays #1195's field and hash opcodes. The table below lists each added opcode and what it replaces. Polynomial evaluation and powers of an element are not opcodes: the verifier builds them from OpFieldDot at almost no extra cost. The FRI fold is an opcode because without it the 128-bit proof would not fit one transaction. |
| Field operations look inefficient | For M31^6, word-sized kernels for 31-bit fields run the vector opcodes 3 to 9 times faster and inversion 6 times faster than the generic code, with identical results, and prices follow the measured time. |
| Higher security bits take space | Yes: see the bytes column. The opcodes recompute data the proof would otherwise carry, so 128 proven bits still fit. [TODO: bytes per added bit] |
| One transaction is at most half a block | These verifiers use most of a block: 76% (108-bit row) to 95% (128-bit row) of the transient mass. A builder who wants a smaller share can verify fewer queries per transaction and split the rest, as #1195's staged test does. |
| The covenant builder chooses the security level | The opcodes fix no parameter; blowup, queries and PoW are chosen by the verifier script |
| Proof parallelism through DAG parallelism | Independent proofs verify in independent transactions, in parallel |

## The opcodes

| Opcode | What it does | What it replaces | Other uses | Price |
| --- | --- | --- | --- | --- |
| OpFieldDot | m inner products of length n | n multiplications and n additions per product | any linear combination: polynomial evaluation, random linear combinations | [TODO] |
| OpFieldBatchInv | inverses of n elements, checked against a claimed inverse of their product from the witness; no native inversion | n inversions | rational checks, denominators | [TODO] |
| OpFieldFold | one folding step of circle FRI, checked against an expected value | a few multiplications, additions and a comparison per position | FRI-based proof systems over the circle domain | [TODO] |
| OpMerkleMultiVerify | several Merkle openings checked against one root, shared nodes hashed once | one OpHashChain per path | any batched Merkle membership: state commitments, data availability | [TODO] |
| OpGather | picks fixed-width elements from a vector by index | one split and one concatenation per element | table lookups, reordering columns | [TODO] |
| OpFieldReduce | splits bytes into n equal chunks and reduces each modulo the base field | one conversion per chunk | hash-to-field for any Fiat–Shamir transcript | [TODO] |
| OpFieldBitProduct | m products of bases selected by the bits of an integer | one multiplication per set bit, with branching on bits | evaluation of selector and vanishing polynomials at a queried point | [TODO] |

## Prover side (outside the hard fork)

None of this is consensus code. The proven rows need two prover changes:

- **Proof of work in every round.** Stock Stwo grinds only before the logUp draw and the queries, which caps proven soundness at about 75 bits at blowup 16 and above. Grinding before each random challenge (OODS, batching, each FRI fold) lifts it. In Stwo this is 6 files and 79 lines, plus 27 lines in stwo-circuits; the version with the proof-of-work nonces carried in the proof is about 300 lines in each.
- **A larger secure field.** QM31 (about 2^124) limits how many bits each round can give. The 128-bit row uses a degree-6 extension of M31, built in the verifier with #1195's OpFieldDefine. In Stwo this is about 1,160 lines outside tests, and about 650 in stwo-circuits.

Proof generation for the 128-bit row needs about 130–220 GB of memory for the last layer *(model)*.

## Reference

[TODO: PR link, test commands.]
