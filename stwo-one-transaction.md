# Stwo verification in one Kaspa transaction with generic field opcodes

**Status: a suggestion for discussion.** It builds on PR #1195 (saefstroem), Michael Sutton's [covenant PoC](https://github.com/michaelsutton/kaspa-stwo-covenant-poc), and the design points raised in the R&D chat on loops, pricing, block capacity and native inversion. Numbers marked *(model)* are computed from measured parts; all others are measured.

## In short

Add 7 generic opcodes to #1195, about 690 lines of consensus code. With them, one Stwo proof with up to about 111 bits of proven soundness is verified in one transaction. No loops, no change to any mass limit, no STARK-specific opcode.

Strongly recommended in addition: faster arithmetic for 31-bit fields, about 540 lines, no new opcode (the "(+ ~540)" in the table). Every result is the same without it, but the opcodes then keep higher prices and the 128-bit proof does not fit one transaction *(model)*.


| Who | What they gain | Numbers |
| --- | --- | --- |
| Covenant and app builders | One proof is verified in one transaction, atomically: no start, parallel and join stages, and no state handed between them | At the strength of #1195's test proof (96 conjectured bits) or more: 17 transactions → 1 |
| Holders and users | Security that does not rest on a conjecture, up to the AES-128 level | up to 128 proven bits |
| Nodes | No loops, all work prepaid from operand sizes, bounded verification time, less block space per proof | 128-bit proof: about 6.5 ms (about 145 Schnorr verifications) and 0.23 MB *(model)* |
| The protocol | Generic field and hash building blocks, no STARK-specific opcode; other proof systems can use them, and a broken verifier can be replaced without a hard fork | 7 opcodes |

| Proof | Soundness (bits) | Counted as | NIST category | Stwo prover change | Tx with #1195 as is | Tx with the 7 opcodes | Consensus code added | Tx bytes | Compute mass (charged) | Transient mass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| #1195 fixture (blowup 2, 70 queries, PoW 26) | 96 (proven: 60) | conjectured | — | none | 17 (#1195's staged test) | 4 (at most 20 of the 70 queries per tx) | none (#1195 as is) | 2.08 MB over all txs | — | — |
| blowup 128, 15 queries | 131 (proven: 70) | conjectured | — | none | does not fit | **1** | 7 opcodes, ~690 lines | 148,032 | 309,802 | 592,128 |
| blowup 16, 26 queries, PoW 26, unchanged Stwo | 74 | proven | — | none | does not fit | **1** | 7 opcodes, ~690 lines | 198,977 | 419,847 | 795,908 |
| blowup 128, per-round PoW (final layer only) | 99 | proven | — | 6 files, +79 lines | does not fit | **1** | 7 opcodes, ~690 lines | 198,559 | 412,929 | 794,236 |
| blowup 128, 21 queries, per-round PoW | 108 | proven | — | ~300 lines (per-round PoW) | does not fit | **1** | 7 opcodes, ~690 lines | 190,798 | 397,568 | 763,192 |
| blowup 128, 23 queries, per-round PoW, 8-bit XOR tables | 111 (110.5 over the recursion chain) | proven | — | per-round PoW + smaller final circuit (stwo-circuits) | does not fit | **1** | 7 opcodes, ~690 lines | 188,978 | 393,148 | 755,912 |
| M31^6 secure field, blowup 128, 24 queries, PoW 47 | 128 | proven | 1 (AES-128) | M31^6 field + per-round PoW | does not fit | **1** *(model)* | 7 opcodes, ~690 (+ ~540) lines | 229,900 *(model)* | 488,752 *(model)* | 919,602 *(model)* |
| M31^6 secure field, blowup 256, 23 queries, PoW 44 | 128 | proven | 1 (AES-128) | M31^6 field + per-round PoW | does not fit | **1** *(model)* | 7 opcodes, ~690 (+ ~540) lines | 228,767 *(model)* | 483,699 *(model)* | 915,068 *(model)* |

Block limits: compute mass 500,000, transient mass 1,000,000; one transaction may use up to a whole block. The two 128-bit rows trade proof of work against prover memory: blowup 128 needs 8 times more grinding, blowup 256 about twice the memory (about 130–220 GB against 260–440 GB for the last layer *(model)*). "Conjectured" counts each query as log2(blowup) bits; this relies on a proximity-gap conjecture whose strongest form was disproved in December 2025 (ePrint 2025/2046). "Proven" uses only proven bounds.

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
| No loops; execution time should stay at most proportional to script size | No opcode jumps or repeats. Each does a fixed amount of work per element, the element count comes from its operands, and every output must fit the maximum element size. Outputs larger than their inputs, as from OpGather, have a size fixed by the operands, capped at the maximum element size and charged per byte. |
| Mass is a function of the transaction alone, known before execution | Each price depends only on operand sizes and counts, never on values, and is charged before any work. The compute budget is committed per input, so the mass is known from the transaction alone. |
| Opcode prices come from benchmarks, per byte where data-dependent | Every price is at least 1.5 × the measured time, in units where one Schnorr verification is 100,000, measured in the same run, per element or per hashed byte. The same rule raises the prices of #1195's existing field opcodes (a fixed charge per call, higher prices for large moduli). Inside the verifier scripts of every row, each opcode, including the #1195 ones they use, costs at most 0.90 of its price under this rule; in separate benchmarks over 383 cases, at most 0.84. |
| Avoid native inversion; check a claimed inverse from the witness | OpFieldBatchInv takes the claimed inverse of the product from the witness, checks that product × inverse = 1, and derives each inverse by multiplications. The verifier uses no native inversion. One witness value per call instead of one per element saves about 12 KB and 48,000 transient mass in the 128-bit row *(model)*. |
| A ladder of complexity: M31 + BLAKE2s is the base; where to draw the line | The base stays #1195's field and hash opcodes. The table below lists each added opcode and what it replaces. Polynomial evaluation and powers of an element are not opcodes: the verifier builds them from OpFieldDot at almost no extra cost. The FRI fold is an opcode because without it the 128-bit proof would not fit one transaction. |
| Field operations look inefficient | For M31^6, word-sized kernels for 31-bit fields run the vector opcodes 3 to 9 times faster and inversion 6 times faster than the generic code, with identical results, and prices follow the measured time. |
| Higher security bits take space | Yes: see the bytes column. The opcodes recompute data the proof would otherwise carry, so 128 proven bits still fit. From 108 to 128 proven bits the transaction grows by about 38 KB. |
| One transaction is at most half a block | These verifiers use most of a block: 76% (108-bit row) to 92% (128-bit row) of the transient mass. A builder who wants a smaller share can verify fewer queries per transaction and split the rest, as #1195's staged test does. |
| The covenant builder chooses the security level | The opcodes fix no parameter; blowup, queries and PoW are chosen by the verifier script |
| Proof parallelism through DAG parallelism | Independent proofs verify in independent transactions, in parallel |

## The opcodes

| Opcode | What it does | What it replaces | Other uses | Price (units; e = 120 + 2 per base multiplication with the 31-bit kernels) |
| --- | --- | --- | --- | --- |
| OpFieldDot | m inner products of length n | n multiplications and n additions per product | any linear combination: polynomial evaluation, random linear combinations | 3600 + n·m·e |
| OpFieldBatchInv | inverses of n elements, checked against a claimed inverse of their product from the witness; no native inversion | n inversions | rational checks, denominators | 3600 + n·(e + 60) + e |
| OpFieldFold | one folding step of circle FRI, checked against an expected value | a few multiplications, additions and a comparison per position | FRI-based proof systems over the circle domain | 4900 + (2^s − 1)·(e + 200) + s·e |
| OpMerkleMultiVerify | several Merkle openings checked against one root, shared nodes hashed once | one OpHashChain per path | any batched Merkle membership: state commitments, data availability | 5000 + 700 per hash + hashing at 900 per 64-byte block |
| OpGather | picks fixed-width elements from a vector by index | one split and one concatenation per element | table lookups, reordering columns | 2500 + 5 per element, plus output bytes |
| OpFieldReduce | splits bytes into n equal chunks and reduces each modulo the base field | one conversion per chunk | hash-to-field for any Fiat–Shamir transcript | 3600 + n·e |
| OpFieldBitProduct | m products of bases selected by the bits of an integer | one multiplication per set bit, with branching on bits | evaluation of selector and vanishing polynomials at a queried point | 4300 + n·m·e, for every selector |

## Prover side (outside the hard fork)

None of this is consensus code. The proven rows need two prover changes:

- **Proof of work in every round.** Stock Stwo grinds only before the logUp draw and the queries, which caps proven soundness at about 75 bits at blowup 16 and above. Grinding before each random challenge (OODS, batching, each FRI fold) lifts it. In Stwo this is 6 files and 79 lines, plus 27 lines in stwo-circuits; the version with the proof-of-work nonces carried in the proof is about 300 lines in each.
- **A larger secure field.** QM31 (about 2^124) limits how many bits each round can give. The 128-bit row uses a degree-6 extension of M31, built in the verifier with #1195's OpFieldDefine. In Stwo this is about 1,160 lines outside tests, and about 650 in stwo-circuits.

Proof generation for the 128-bit rows needs about 130–220 GB (blowup 128) or 260–440 GB (blowup 256) of memory for the last layer *(model)*.

## Reference

- Code: [RossKU/rusty-kaspa `stwo-vector-opcodes`](https://github.com/RossKU/rusty-kaspa/tree/stwo-vector-opcodes), on top of #1195
- Tests: `cargo test --release -p kaspa-txscript`
- Price benchmark: `cargo test --release -p kaspa-txscript --test price_bench -- --ignored --nocapture`
- Soundness: `python3 soundness.py`
