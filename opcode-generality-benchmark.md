# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page gives the answer for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, measured on real proofs of Stwo, RISC Zero, SP1, leanVM and Flock.

**Status: draft.**

## Answer

**Yes, the three are generic.**

All five systems use them unchanged, with no consensus code added for any system: the caller describes the field, so the same opcodes run over M31, BabyBear, KoalaBear and binary fields. Every system relies heavily on at least one of them, measured on its own real proof.

- Which one matters depends on the field. Over prime fields (Stwo, RISC Zero, SP1) Dot saves the most, then BitProduct. Over binary fields (leanVM, Flock) Gather saves the most: a GF(2^64)^3 or GF(2^128) product done as byte-table lookups with Gather costs about 1/100 of `OpFieldMul`.
- What each system needs beyond the three is a native opcode for its own hash: BLAKE2s (Stwo), Poseidon2 (RISC Zero, SP1), the Keccak-f permutation (leanVM). Flock's Merkle trees can use SHA-256, which Kaspa already has.

## Systems and proofs

Each system's own, unmodified prover, at the largest blowup its configuration allows. Every proof below is real; each system's own verifier accepts it and rejects it with one byte changed.

| System | Field | Hash | Setting | Proof |
| --- | --- | --- | --- | --- |
| Stwo | M31^4 (QM31) | BLAKE2s | as in [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md) | see there |
| RISC Zero | BabyBear^4 | Poseidon2 | blowup 4 (its only setting), 50 queries | 222,668 B |
| SP1 | KoalaBear^4 | Poseidon2 | blowup 4 (the only setting of its recursion), 124 queries | 1,272,546 B |
| leanVM | GF(2^64)^3 | Keccak-f | rate 1/16 | 197,896 B |
| Flock | GF(2^128) | SHA-256 | rate 1/4 | 172,309 B |

## The three opcodes, system by system

Extra compute mass when only that opcode is removed. The hash is taken as native, so only field arithmetic is counted. The dominant field parts were run as Kaspa scripts on each system's real proof data (same values as its verifier; tampered data rejected); the other operations are counted at measured unit prices, and totals are parts × the counts from each system's own verifier.

| Removed | Stwo | RISC Zero | SP1 | leanVM | Flock |
| --- | --- | --- | --- | --- | --- |
| none: field parts with the three | — | 0.70M | 0.29M | 82M | 61M |
| Dot | +1.86M | +2.49M | +1.60M | +0 | +0.14M |
| Gather | +0.24M | +0.08M | +0.05M | +3,584M | +2,265M |
| BitProduct | +0.21M | +0.42M | +0.61M | +0 | +2.4M |
| field parts, #1195's opcodes only (no Dot, Gather, BitProduct) | — | 3.19M | 1.89M | 6,666M | 4,212M |

Compute mass, execution only; a block holds 500,000.

- Stwo: from the 128.1-bit proof with all seven opcodes ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)), so its baseline differs from the other columns.
- SP1: the scripted parts only (Basefold folds, batched openings, jagged sumcheck); the jagged evaluation, LogUp GKR and zerocheck are not included.
- leanVM: rate 1/16. Scripted: the eq evaluation, the WHIR fold weights and a WHIR row fold, whose prices are applied to all 242,765 products. Counted at measured unit prices: the bytecode pass's 2.4M weight lookups (on a synthetic table of the real size; 2.8M) and the additions. The table copies are a model (4.3M). The native Keccak opcodes would add 0.13M. Details: [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md).
- leanVM and Flock: Dot and BitProduct do a product at the same price, so removing one moves the work to the other; with Gather doing the products as table lookups, Dot and BitProduct add little (for leanVM nothing: its table form uses neither).

## Beyond the three

The three opcodes need no change for any of these systems. What each system needs besides them is mostly its own hash (Poseidon2 for RISC Zero and SP1, the Keccak-f permutation for leanVM; Flock can use SHA-256, which Kaspa has). Those additions, their sizes in consensus code and their prices are in [opcode-additions.md](opcode-additions.md).

## The three alone, for Stwo

#1195 plus only `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, without the 31-bit speedup (measured; every run accepts the proof and rejects 10 tampered variants):

| Proof | Compute | Transient | One transaction |
| --- | --- | --- | --- |
| blowup 2^7, 10 queries, query PoW 26 (96 bits by Stwo's own count) | 405,673 | 578,812 | fits (18.9% compute left) |
| the same, 13 queries | 486,815 | 709,380 | fits (2.6% left) |
| the same, 14 queries | 513,781 | 752,844 | does not fit |
| #1195's fixture (blowup 2, 70 queries) | 2,289,016 | 4,460,584 | does not fit (11 of its 70 queries fit) |

With the 31-bit speedup (step 1 of [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)) the same script fits up to 19 queries. The three opcodes and the vector code they share are 271 lines; the measured engine also carries 73 lines of changes to #1195's existing field code (Barrett reduction, a fixed charge, recalibrated prices), which the three do not need. Details: [bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md).

## Details

Per-system results, scripts and the harness to rerun them are in [bench/](bench/README.md).
