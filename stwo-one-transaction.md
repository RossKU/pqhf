# Stwo verification in one Kaspa transaction with generic field opcodes

**Status: a suggestion for discussion, draft.** It builds on PR #1195 (saefstroem), Michael Sutton's [covenant PoC](https://github.com/michaelsutton/kaspa-stwo-covenant-poc), and the design points raised in the R&D chat on loops, pricing, block capacity and native inversion. Numbers marked *(model)* are computed from measured parts; all others are measured. [TODO: refresh every number from the final branch]

## In short

Add 7 generic opcodes to #1195, about 670 lines of consensus code. With them, one Stwo proof with up to about 111 bits of proven soundness is verified in one transaction. No loops, no change to any mass limit, no STARK-specific opcode.

Strongly recommended in addition: faster arithmetic for 31-bit fields, about 500 lines, no new opcode (the "(+ ~500)" in the table). Every result is the same without it, but the opcodes then keep higher prices and the 128-bit proof does not fit one transaction.

| Proof | Soundness (bits) | Counted as | NIST category | Stwo prover change | Tx with #1195 as is | Tx with the 7 opcodes | Consensus code added | Tx bytes | Compute mass (charged) | Transient mass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| #1195 fixture (blowup 2, 70 queries, PoW 26) | 96 (proven: 60) | conjectured | — | none | 17–21 (PoC) | 4 (at most 21 of the 70 queries per tx) | 7 opcodes, ~670 lines | 242,464 per tx at 21 queries | 478,334 per tx | 969,856 per tx |
| blowup 128, 15 queries | 131 (proven: 70) | conjectured | — | none | does not fit | **1** | 7 opcodes, ~670 lines | 151,914† | 345,084† | 607,656† |
| blowup 16, 25 queries, PoW 30, unchanged Stwo | 75 | proven | — | none | does not fit | [TODO] | 7 opcodes, ~670 lines | [TODO] | [TODO] | [TODO] |
| blowup 128, final layer with per-round PoW | 99 | proven | — | 4 files, +16 lines | does not fit | **1** | 7 opcodes, ~670 lines | 197,406† | 454,476† | 789,624† |
| blowup 128, 21 queries, per-round PoW | 108 | proven | — | small (per-round PoW) | does not fit | **1** | 7 opcodes, ~670 lines | 190,661 | 379,231 | 762,644 |
| blowup 128, 23 queries, per-round PoW, 8-bit XOR tables | 111 | proven | — | per-round PoW + smaller final circuit (stwo-circuits) | does not fit | **1** | 7 opcodes, ~670 lines | 187,796† | 431,266† | 751,184† |
| M31^6 secure field, blowup 128, 25 queries, PoW 44 | 128 | proven | 1 (AES-128) | M31^6 field + per-round PoW | does not fit | **1** *(model)* | 7 opcodes, ~670 (+ ~500) lines | 237,362 *(model)* | 474,534 *(model)* | 949,448 *(model)* |

Limits per transaction: compute mass 500,000, transient mass 1,000,000. [TODO: re-measure † rows] "Conjectured" counts each query as log2(blowup) bits; this relies on a proximity-gap conjecture whose strongest form was disproved in December 2025 (ePrint 2025/2046). "Proven" uses only proven bounds.

## How the bits are counted

The proven figures are not chosen by us. They follow published bounds, round by round:

- **Stwo's own analysis.** The S-two whitepaper ([ePrint 2026/532](https://eprint.iacr.org/2026/532)) gives the round-by-round errors of the Stwo protocol in the Johnson regime (logUp, composition, OODS, batching, each FRI fold, queries). Every row above is computed from those formulas.
- **Proximity gaps.** The Johnson-regime bound is from Ben-Sasson, Carmon, Haböck, Kopparty and Saraf ([ePrint 2025/2055](https://eprint.iacr.org/2025/2055)). The same paper shows that going beyond the Johnson radius would need a breakthrough in list decoding, so no proven result exists there today.
- **Why not count conjectured bits.** The up-to-capacity conjecture behind "log2(blowup) bits per query" was disproved by Crites and Stewart ([ePrint 2025/2046](https://eprint.iacr.org/2025/2046)).
- **Grinding.** Proof of work before a challenge is credited as in the ethSTARK documentation ([ePrint 2021/582](https://eprint.iacr.org/2021/582)).

Under these bounds 128 proven bits is reachable only one way: a large blowup so each query gives about half of log2(blowup) bits, proof of work before every random challenge, and a secure field large enough that no single round falls below 128 bits. QM31 (about 2^124) is too small for that, so the 128-bit row uses a degree-6 extension of M31. Each of these choices is forced by the published bounds, not tuned to fit a transaction. [`soundness.py`](soundness.py) recomputes every row from these formulas (standard-library Python; `python3 soundness.py`, or pass your own parameters). For the FRI batching and query rounds it agrees exactly with Ethereum's [soundcalc](https://github.com/ethereum/soundcalc); its fold-round bound follows the whitepaper and is more conservative by a constant log2(24). The logUp, composition and OODS rounds use conservative circuit constants; they bind no row except the 111-bit one, where every round is within 0.2 bits of the others.

## Why proven 128 bits

Ori Newman's [roadmap](https://someone235.medium.com/kaspas-roadmap-to-the-pqai-era-f8a2560c194e) moves Kaspa to hash-based cryptography because "the pace of AI-assisted cryptanalysis has made us less confident" in today's assumptions. The same reasoning applies to STARK parameters: a security level counted under a conjecture can shrink when the conjecture is weakened, as happened in December 2025. A level that rests only on proven bounds keeps its margin, and 128 proven bits is comparable to AES-128. The 9 opcodes make that level fit one transaction; the covenant builder can still choose a lower one.

## Design points and how this follows them

| Point raised | How this change follows it |
| --- | --- |
| No loops; execution time should stay at most proportional to script size | No opcode jumps or repeats. Each does a fixed amount of work per element, the element count comes from its operands, and every output must fit the maximum element size. [TODO: note on outputs larger than inputs, charged in advance] |
| Mass is a function of the transaction alone, known before execution | Each price depends only on operand sizes and counts, never on values, and is charged before any work. The compute budget is committed per input, so the mass is known from the transaction alone. |
| Opcode prices come from benchmarks, per byte where data-dependent | Every price is 1.5 × the measured time divided by the time of one Schnorr verification per unit, measured in the same run, per element or per hashed byte. Over 383 measured cases (31-bit, 64-bit, 127-bit, 254-bit, 381-bit, 521-bit and binary fields), measured cost never exceeds 95% of the charged price. |
| Avoid native inversion; check a claimed inverse from the witness | OpFieldBatchInv takes the claimed inverse of the product from the witness, checks that product × inverse = 1, and derives each inverse by multiplications. The verifier uses no native inversion. One witness value per call instead of one per element keeps the 128-bit proof within the transient limit: 949,448 against 1,001,416 *(model)*. |
| A ladder of complexity: M31 + BLAKE2s is the base; where to draw the line | The base stays #1195's field and hash opcodes. The table below lists each added opcode and what it replaces. Polynomial evaluation and powers of an element are not opcodes: the verifier builds them from OpFieldDot at almost no extra cost. The FRI fold is an opcode because without it the 128-bit proof would not fit one transaction. |
| Field operations look inefficient | Word-sized kernels for 31-bit fields run vector operations 3 to 10 times faster and inversion 6 times faster than the generic code, with identical results, and prices follow the measured time. |
| Higher security bits take space | Yes: see the bytes column. The opcodes recompute data the proof would otherwise carry, so 128 proven bits still fit. [TODO: bytes per added bit] |
| One transaction is at most half a block | [TODO: largest row vs block and transaction limits] |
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

- **Proof of work in every round.** Stock Stwo grinds only before the queries, which caps proven soundness at about 75 bits. Grinding before each random challenge (OODS, batching, each FRI fold) lifts it. In Stwo this is 4 files and 16 lines, plus 2 files and 22 lines in stwo-circuits [TODO: final size with the explicit configuration].
- **A larger secure field.** QM31 (about 2^124) limits how many bits each round can give. The 128-bit row uses a degree-6 extension of M31, built in the verifier with #1195's OpFieldDefine. In Stwo this is about 1,450 added lines and in stwo-circuits about 1,700 [TODO: exact].

Proof generation for the 128-bit row needs about 130–220 GB of memory for the last layer [TODO: confirm].

## Reference

[TODO: PR link, test commands.]
