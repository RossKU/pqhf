# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page gives the answer for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, measured on real proofs of Stwo, RISC Zero, SP1, leanVM and Flock.

## Answer

**Yes, the three are generic.**

All five systems use them unchanged, with no consensus code added for any system: the caller describes the field, so the same opcodes run over M31, BabyBear, KoalaBear and binary fields. Every system relies heavily on at least one of them, measured on its own real proof.

- Which one matters depends on the field. Over prime fields (Stwo, RISC Zero, SP1) Dot saves the most, then BitProduct. Over binary fields (leanVM, Flock) Gather saves the most: a GF(2^64)^3 or GF(2^128) product done as byte-table lookups with Gather costs about 1/100 of `OpFieldMul`.
- What each system needs beyond the three is a native opcode for its own hash: BLAKE2s (Stwo), Poseidon2 (RISC Zero, SP1), the Keccak-f permutation (leanVM). Flock's Merkle trees can use SHA-256, which Kaspa already has. Their sizes and prices: [opcode-additions.md](opcode-additions.md).
- For Stwo, the three alone, without the 31-bit speedup, verify #1195's 96-conjectured-bit proof in one transaction ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#the-three-alone-without-the-speedup)).

## Systems and proofs

Each system's own, unmodified prover, at the setting below (for RISC Zero, SP1, leanVM and Flock the largest blowup their configuration allows; for Stwo the test proof of #1195's opcode branch). Every proof below is real; each system's own verifier accepts it and rejects it with one byte changed.

| System | Field | Hash | Setting | Proof |
| --- | --- | --- | --- | --- |
| Stwo | M31^4 (QM31) | BLAKE2s | blowup 2^7, 10 queries, query PoW 26 (96 bits by Stwo's own count) | 92,196 B payload |
| RISC Zero | BabyBear^4 | Poseidon2 | blowup 4 (its only setting), 50 queries | 222,668 B |
| SP1 | KoalaBear^4 | Poseidon2 | blowup 4 (the only setting of its recursion), 124 queries | 1,272,546 B |
| leanVM | GF(2^64)^3 | Keccak-f | rate 1/16 | 197,896 B |
| Flock | GF(2^128) | SHA-256 | rate 1/4 | 172,309 B |

## The three opcodes, system by system

Extra compute mass when only that opcode is removed. The hash is taken as native, so only field arithmetic is counted. The dominant field parts were run as Kaspa scripts on each system's real proof data (same values as its verifier; tampered data rejected); the other operations are counted at measured unit prices, and totals are parts × the counts from each system's own verifier.

| Removed | Stwo | RISC Zero | SP1 | leanVM | Flock |
| --- | --- | --- | --- | --- | --- |
| none (with the three) | 0.23M | 0.70M | 0.29M | 82M | 61M |
| Dot | +0.85M | +2.49M | +1.60M | +0 | +0.14M *(model)* |
| Gather | +0.08M | +0.08M | +0.05M | +3,584M | +2,265M |
| BitProduct | +0.24M | +0.42M | +0.61M | +0 | +2.4M *(model)* |
| #1195's opcodes only | 1.08M | 3.19M | 1.89M | 6,666M | 4,212M |

Compute mass, execution only; a block holds 500,000.

- Stwo: the whole verifier runs as one script, on the first 10 queries of a 15-query proof; its BLAKE2s work is left out. Details: [bench/stwo/RESULTS-field.md](bench/stwo/RESULTS-field.md).
- SP1: the scripted parts only (Basefold folds, batched openings, jagged sumcheck); the jagged evaluation, LogUp GKR and zerocheck are not included.
- leanVM: rate 1/16. Scripted: the eq evaluation, the WHIR fold weights and a WHIR row fold, whose prices are applied to all 242,765 products. Counted at measured unit prices: the bytecode pass's 2.4M weight lookups (on a synthetic table of the real size; 2.8M) and the additions. The table copies are a model (4.3M). The native Keccak opcodes would add 0.13M. Details: [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md).
- Flock: rate 1/4. Scripted: a GF(2^128) and a GF(2^256) sumcheck round, a row combination of the opening and the eq weights, and a GF(2^128) product as Gather table lookups (127 per call); totals apply their prices to Flock's verifier counts. Dot and BitProduct are split by phase *(model)*. Details: [bench/flock/RESULTS.md](bench/flock/RESULTS.md).
- leanVM and Flock: Dot and BitProduct do a product at the same price, so removing one moves the work to the other; with Gather doing the products as table lookups, Dot and BitProduct add little (for leanVM nothing: its table form uses neither).

## Details

Per-system results, scripts and the harness to rerun them are in [bench/](bench/README.md).
