# Stwo: the field parts with and without each of the three opcodes

With the hash taken as native, what is left for OpFieldDot, OpGather and OpFieldBitProduct is the field arithmetic of the verifier. The proof is the branch's test proof from unchanged Stwo (QM31, blowup 2^7, query PoW 26), verified on its first 10 queries: 96 bits by Stwo's own count, the setting of [stwo-opcode-tradeoffs.md](../../stwo-opcode-tradeoffs.md#the-three-alone-without-the-speedup). Every form below verifies the whole proof in one script and is measured: the proof is accepted, and 10 tampered payloads (records, context, setup, PoW nonces) are rejected. The units of each run are split by the script's marks; the BLAKE2s work (transcript, proof of work, Merkle checks, context digest: 3,204,940 units in every form) is left out. Units are script units; compute mass is units / 100.

- **Base**: #1195's opcodes only, the branch's scalar verifier script. **+3**: with OpFieldDot, OpGather and OpFieldBitProduct, the script of [RESULTS-nospeed.md](RESULTS-nospeed.md).
- **Without X**: the cheaper of two measured forms in each part, the rule of [../risc0/RESULTS-field.md](../risc0/RESULTS-field.md). One is the +3 form with X's work done by #1195's opcodes in place: single OpFieldMul and OpFieldAdd for Dot, one OpFieldMul per set bit for BitProduct (selector bits tested in the script when they are only known at run time), the elements read from the payload or cut from a copy and concatenated for Gather. The other is the base form. "(base)" marks where the base form is cheaper.
- Parts: the setup and query prologue once (the LogUp sum, the OODS point, the composition check, the DEEP coefficients); the query points, DEEP quotients and FRI (points, twiddles, folds, last layer) over the 10 queries.

## Without the 31-bit speedup (generic prices)

| Part | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- |
| Setup and query prologue | 21,617,592 | 9,485,654 | 21,617,592 (base) | 16,036,948 | 12,860,224 |
| Query points | 457,119 | 167,716 | 167,716 | 167,716 | 457,119 (base) |
| DEEP quotients | 56,252,560 | 5,551,980 | 56,252,560 (base) | 5,551,980 | 7,053,780 |
| FRI | 29,395,915 | 7,545,643 | 29,395,915 (base) | 8,841,323 | 25,958,769 |
| **Total** | 107.72M units, **1.08M mass** | 22.75M, **0.23M** | 107.43M, **1.07M** | 30.60M, **0.31M** | 46.33M, **0.46M** |
| Extra over +3 | | | **+0.85M** | **+0.08M** | **+0.24M** |

## With the 31-bit speedup

| Part | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- |
| Setup and query prologue | 17,149,652 | 4,301,714 | 17,149,652 (base) | 10,853,008 | 7,769,460 |
| Query points | 414,369 | 91,396 | 91,396 | 91,396 | 414,369 (base) |
| DEEP quotients | 41,153,200 | 2,448,800 | 41,153,200 (base) | 2,448,800 | 4,014,440 |
| FRI | 23,144,355 | 4,563,043 | 23,144,355 (base) | 5,858,723 | 22,059,309 |
| **Total** | 81.86M units, **0.82M mass** | 11.40M, **0.11M** | 81.54M, **0.82M** | 19.25M, **0.19M** | 34.26M, **0.34M** |
| Extra over +3 | | | **+0.70M** | **+0.08M** | **+0.23M** |

## What it says

- **Dot is what matters, then BitProduct, then Gather.** Without OpFieldDot the field parts cost 4.7 times as much (fast path: 7.1 times). Doing only Dot's work in place is worse still (1.89M), so the base form is the better form without Dot in the setup, the DEEP quotients and FRI. Without OpFieldBitProduct: +0.24M, mostly in FRI (the folds' products and the batch inverses' product trees), then the setup and the DEEP quotients. Without OpGather: +0.08M, mostly in the setup (operands lined up for the composition check and the DEEP weights), the rest in the FRI folds.
- **The speedup halves the +3 total** (0.23M → 0.11M) and does not change the order.
- Of the +3 form's 405,673 compute mass for the whole transaction, the field parts are 227,510 and the BLAKE2s work 32,049; the rest is the script's own push and the transaction's size.

## How measured

[patches/field-parts.patch](patches/field-parts.patch) on top of [patches/ops3-measurement.patch](patches/ops3-measurement.patch), on RossKU/rusty-kaspa `stwo-vector-opcodes` (`6bdd762`, Rust 1.95.0), test `onetx_measure` with `ONETX_KS=10`: `FIELD_PROFILE=1` adds the units by mark and by opcode with the script's BLAKE2s ranges apart; `STWO_WITHOUT=dot|gather|bitproduct` makes the script builder do that opcode's work in place; `KASPA_NO_WORD=1` turns the speedup off (generic prices); the base form is `STWO_VECTOR=0`. The removed opcode does not occur in its run, and the base run uses none of the three. The 10 queries are the first 10 of the branch's 15-query proof (`circuit_proof_b7_q15_sc4d8a7a0.json`); a proof with exactly 10 queries was not generated. [field.sh](field.sh) runs all ten → [results/stwo-field.txt](results/stwo-field.txt); tables by [summarize_field.py](summarize_field.py) → [results/summary-field.txt](results/summary-field.txt).
