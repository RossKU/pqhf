# Stwo with only Dot, Gather and BitProduct, without the 31-bit speedup

Question: does #1195's Stwo test proof at 96 conjectured bits verify in one transaction (compute mass 500,000, transient mass 1,000,000) when only OpFieldDot, OpGather and OpFieldBitProduct are added to #1195 and the field arithmetic keeps the generic code?

**Yes, at blowup 2^7 and 10 queries** (query PoW 26: Stwo's count 26 + 7 × 10 = 96, the configuration of the "Steps" table in [stwo-opcode-tradeoffs.md](../../stwo-opcode-tradeoffs.md)): 405,673 compute mass (charged), 578,812 transient mass. Up to **13 queries** fit; compute is the limit. The same script with the speedup fits 19.

#1195's own fixture (blowup 2, 70 queries, PoW 26) does not fit one transaction: 2,289,016 compute, 4,460,584 transient; at most 11 of its 70 queries fit in one.

## One transaction, by query count (measured)

The blowup-128 proof in the branch's test data (`circuit_proof_b7_q15_sc4d8a7a0.json`, unchanged Stwo, 15 queries, query PoW 26), verifying its first k queries. Queries 16 to 21 use the 21-query proof `qm31_proof_b7_q21.json` (same circuit size; per query within 0.1% of the first).

| Queries | Without the speedup: compute | Transient | Fits | With the speedup: compute | Transient | Fits |
| --- | --- | --- | --- | --- | --- | --- |
| 0 (setup only) | 130,322 | 125,008 | yes | 78,522 | 125,008 | yes |
| 10 | 405,673 | 578,812 | **yes** (18.9% compute left) | 292,173 | 578,812 | yes |
| 11 | 432,685 | 622,460 | yes | | | |
| 12 | 459,751 | 665,924 | yes | | | |
| 13 | 486,815 | 709,380 | **yes** (2.6% compute left) | | | |
| 14 | 513,781 | 752,844 | no (compute) | | | |
| 15 | 540,847 | 796,308 | no (compute) | 396,547 | 796,308 | yes |
| 16 | | | | 420,845 | 851,100 | yes (q21 proof) |
| 17 | | | | 441,714 | 894,576 | yes (q21 proof) |
| 18 | | | | 462,592 | 938,088 | yes (q21 proof) |
| 19 | | | | 483,466 | 981,584 | **yes** (q21 proof; 3.3% compute, 1.8% transient left) |
| 20 | | | | 504,340 | 1,025,080 | no (both) |

Each further query adds about 27,040 compute and 43,500 transient without the speedup (20,880 compute with it; transient is the same). Bytes per transaction are a quarter of the transient mass.

The raw output of the 10-query rows is committed: the `three` runs of [field.sh](field.sh) in [results/stwo-field.txt](results/stwo-field.txt) (405,673 and 292,173 compute, 578,812 transient). The other rows, and the all-7 reference below, are from runs of the command under [Rerun](#rerun); their output is quoted here and not committed.

The speedup columns are [stwo-opcode-tradeoffs.md](../../stwo-opcode-tradeoffs.md)'s step 1 (the three opcodes, the speedup, #1195's OpFieldInv), measured with this script: up to 19 queries. The speedup is worth 6 queries in this script (19 → 13), and 10 queries fit either way.

Step 1's 96.3-proven-bit proof (per-round PoW, 17 queries; [soundness.py](../../soundness.py)) is not in the branch's test data. The first 17 queries of the 108.1-bit proof `qm31_proof_b7_q21.json` (same prover, same circuit size, one more PoW check) stand in for it: 441,714 compute (11.7% left) and 894,576 transient (10.5% left) with this script and the speedup, the margins stwo-opcode-tradeoffs.md gives for step 1.

For reference, all 7 opcodes without the speedup: 10 queries 330,994 compute, 15 queries 428,965 (fits).

## What was run

- **Engine.** RossKU/rusty-kaspa `stwo-vector-opcodes` (6bdd762). The speedup is switched off where it is chosen (`Word::recognize` returns `None` when `KASPA_NO_WORD=1`), so every field opcode takes the generic code and the generic prices of the branch: base add, mul, inv 250, 150, 4500 units (p ≤ 2^32), 2,900 per scalar field call, 3,600 per vector call, 10 + 44 · (base multiplications) · 150/80 per vector element (a QM31 × QM31 element: 2,072 units, against 170 with the speedup), 700 more per OpFieldBitProduct. These are the branch's prices (commit ec92370, with the vector opcodes and the speedup), not #1195's own (150, 80, 4500, no fixed charge).
- **Only the three opcodes.** The same numbers come out of a stripped engine: #1195 (68f1444) plus OpFieldDot, OpGather, OpFieldBitProduct and no word kernels ([patches/three-opcodes-engine.patch](patches/three-opcodes-engine.patch)). There the 7-opcode script fails with `InvalidOpcode(0xe9)`, so the three-opcode script uses none of the other four.
- **Script** ([patches/ops3-measurement.patch](patches/ops3-measurement.patch), `STWO_OPS3=1` on top of the branch's vector script `STWO_VECTOR=1 STWO_V2=1 STWO_V3=1`):
  - batch inverses: a product tree of element-wise OpFieldBitProduct products, one #1195 OpFieldInv per batch (instead of OpFieldBatchInv);
  - FRI folds: all layers of a query fold together, one round at a time, with OpFieldDot (e − o, and e + o + the product), OpFieldBitProduct (α · twiddle, then (e − o) · α · twiddle) and OpGather; the opened values are compared with the previous layers' results and the last layer in one OpEqualVerify per query (instead of OpFieldFold);
  - Merkle openings: OpBlake2s per leaf and #1195's OpHashChain per path, with each query's full path in the payload (instead of OpMerkleMultiVerify);
  - hash to field: OpMod and OpNum2Bin per word (instead of OpFieldReduce).
  Every run verifies (`Ok`), and at the last query count 10 tampered payloads (records, context, setup, PoW nonces) are rejected.

## Lines for the three opcodes alone

From the stripped engine, against #1195 (68f1444), compiled:

| Part | Lines added |
| --- | --- |
| OpFieldDot, OpGather, OpFieldBitProduct and the vector code they share (shapes, packed decoding, mixed-degree products, element prices); `field.rs` 195, `opcodes/mod.rs` 73, opcode names 3 | **271** |
| Changes to #1195's existing field code and prices that the measured generic path carries (Barrett reduction for small moduli, a degree-2 product path, the fixed charge per call, recalibrated prices of the field opcodes, OpFieldDefine and OpBlake2s); the measured prices use them, the opcodes' logic does not | 73 |
| Price constants exported for the price benchmark | 5 |
| Total (33 lines removed) | 349 |

## Not measured

- Full proofs with exactly k queries and a 30-bit query PoW (as step 1 used): not generated. Queries 1 to 15 are the first k queries of the 15-query proof, 16 to 21 of the 21-query proof (a per-round-PoW prover; its setup costs 3,230 compute more).
- The 96.3-bit proof itself.
- Run time: the prices are the branch's; the scripts were not timed against them.

## Rerun

On `stwo-vector-opcodes` with [patches/ops3-measurement.patch](patches/ops3-measurement.patch) applied, in `crypto/txscript`:

```
STWO_VECTOR=1 STWO_V2=1 STWO_V3=1 STWO_OPS3=1 KASPA_NO_WORD=1 \
STWO_PROOF_JSON=test-data/stwo/circuit_proof_b7_q15_sc4d8a7a0.json ONETX_KS=0,10,11,12,13,14,15 \
cargo +1.95.0 test --release -p kaspa-txscript --test stwo_cairo_verifier onetx_measure -- --exact --nocapture
```

Leave out `KASPA_NO_WORD=1` for the speedup; `qm31_proof_b7_q21.json` gives queries up to 21, `recursion_proof_b1_q70.json` is #1195's fixture. The stripped engine: 68f1444 with [patches/three-opcodes-engine.patch](patches/three-opcodes-engine.patch), the branch's `crypto/txscript/tests/stwo_cairo_verifier.rs` and `crypto/txscript/test-data`, and the test part of the measurement patch.
