# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/17134) benchmarking the proposed opcodes against other proof systems, to see how general the choices are. This page answers it for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, three of the seven opcodes proposed for Stwo on top of rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)), measured on real proofs of Stwo, RISC Zero, SP1 Hypercube, leanVM and Flock.

| Opcode | What it does |
| --- | --- |
| `OpFieldDot` | m inner products of length n |
| `OpGather` | picks fixed-width elements from a vector by index |
| `OpFieldBitProduct` | m products of bases selected by the bits of an integer |

Specification: [stwo-one-transaction.md](stwo-one-transaction.md#the-opcodes). Code: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5).

## Answer

**Yes.** All five systems use the three unchanged, with no consensus code added for any system: the caller describes the field, so the same opcodes run over M31, BabyBear, KoalaBear, GF(2^64)^3 and GF(2^128). Each system saves heavily with at least one of them; which one depends on the field:

- Prime fields (Stwo, RISC Zero, SP1): Dot saves the most, then BitProduct, then Gather.
- Binary fields (leanVM, Flock): Gather saves the most, by doing each field product as byte-table lookups (about 1/100 to 1/190 of `OpFieldMul`). Dot and BitProduct go unused at today's prices; they pay off there only with a binary fast path.

What each system needs besides the three (mostly its own hash) is in [opcode-additions.md](opcode-additions.md).

## Systems and proofs

| System | Field, hash | Setting | Proof | Proven bits |
| --- | --- | --- | --- | --- |
| Stwo | M31^4, BLAKE2s | blowup 2^7, first 10 of 15 queries | 92,196 B (10 queries) | 60.4 |
| RISC Zero | BabyBear^4, Poseidon2 | blowup 4, 50 queries | 222,668 B | 48.1 |
| SP1 Hypercube | KoalaBear^4, Poseidon2 | blowup 4, 124 queries | 1,272,546 B | 82.1 |
| leanVM | GF(2^64)^3, Keccak-f | rate 1/16 | 197,896 B | 128.0 |
| Flock | GF(2^128), SHA-256 | rate 1/4 | 172,309 B | 121.3 |

Each system's own prover and verifier, unmodified apart from operation counters. Proven bits use one strict rule for all (proven bounds only), stricter than most systems' published targets. Statements, rules and each system's own count: [bench/NOTES.md](bench/NOTES.md).

## The three opcodes, system by system

Field arithmetic only (the hash is taken as native). Compute mass; a transaction holds at most 500,000.

| Compute mass | Stwo | RISC Zero | SP1 | leanVM *(model)* | Flock *(model)* |
| --- | --- | --- | --- | --- | --- |
| With the three | 0.23M | 0.70M | 0.29M | 82M | 61M |
| Extra without Dot | +0.85M | +2.49M | +1.60M | +0 | +0 |
| Extra without Gather | +0.08M | +0.08M | +0.05M | +3,584M | +2,265M |
| Extra without BitProduct | +0.24M | +0.42M | +0.61M | +0 | +0 |
| Base opcodes only | 1.08M | 3.19M | 1.89M | 6,666M | 4,212M |

- The "without" rows remove one of the three at a time; they do not add up.
- Measured parts on each real proof; leanVM's and Flock's totals are parts × counts *(model)*. SP1 covers its scripted parts only. All opcodes, #1195's included, are priced by the opcode branch's rule, not #1195's own prices.
- Per-column detail, prices and sources: [bench/NOTES.md](bench/NOTES.md#the-main-table-column-by-column).

## Stwo in one transaction

With the three alone (no 31-bit speedup), a Stwo proof at 96 bits by Stwo's own count (blowup 2^7) verifies in one transaction: 405,673 compute, 578,812 transient. #1195's own fixture (blowup 2, 70 queries) does not fit. Details: [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#the-three-alone-without-the-speedup).

## Reproduce

Engine: RossKU/rusty-kaspa [`stwo-vector-opcodes` at `6bdd762`](https://github.com/RossKU/rusty-kaspa/commit/6bdd762). Scripts, results and how to rerun: [bench/](bench/README.md), [bench/NOTES.md](bench/NOTES.md#reproduce).
