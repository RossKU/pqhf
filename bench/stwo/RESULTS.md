# Stwo: the 128.1-bit proof and the seven opcodes

The Stwo column of the opcode benchmark is measured in [RESULTS-field.md](RESULTS-field.md). This page collects pqhf's measurements of the 128.1-bit proof, not rerun here: [stwo-one-transaction.md](../../stwo-one-transaction.md) (the 128.1-bit row) and [stwo-opcode-tradeoffs.md](../../stwo-opcode-tradeoffs.md) ("Without it"). Bits are counted by [soundness.py](../../soundness.py), the rule of the other columns. The Kaspa scripts: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5) (the opcodes as in RossKU/rusty-kaspa `stwo-vector-opcodes`).

## The proof

| | Unchanged Stwo | 128 proven bits (the 128.1 row) |
| --- | --- | --- |
| Proven bits | 72.4 (blowup 16, 26 queries, PoW 26; a chain over a Cairo test proof) | 128.1 for the chain (final layer 128.13, inner layer 136.73) |
| Parameters | QM31 secure field (about 2^124) | M31^6 secure field (about 2^186), final layer blowup 128, 24 queries, query PoW 47, 8 bits of PoW before FRI batching; inner layer blowup 32, 47 queries, PoW 30 |
| Prover changes | none | M31^6 field and the grinder hook (Stwo about 1,210 lines), per-round PoW in the final layer only, 8-bit XOR tables in a smaller final circuit (stwo-circuits about 880 added and 1,020 removed, plus a 1,050-line recursion-chain driver; stwo-cairo 3 lines) |
| One transaction | does not fit (#1195 as it is: 17 transactions for the 96-conjectured-bit fixture) | **fits**: 240,841 bytes, 482,911 compute mass (charged), 963,364 transient mass (measured) |

## Opcodes and hashes (128.1-bit row)

"Without it" is the extra compute mass when only that opcode is removed from all 7 (stwo-opcode-tradeoffs.md; the margin is 17K). BLAKE2s is already native (#1195's OpBlake2s and OpHashChain, and OpMerkleMultiVerify), so this column is already the "hash native" case.

| Row | 128.1 proven bits |
| --- | --- |
| OpFieldDot | +1.86M |
| OpGather | +239K |
| OpFieldBitProduct | +212K |
| OpFieldBatchInv | +134K with #1195's OpFieldInv as the substitute (+147K and over the transient limit with one witness inverse per element) |
| OpFieldFold | +47K |
| OpMerkleMultiVerify | +67K |
| OpFieldReduce | +3K |
| 31-bit speedup | +391K (then 874,074 compute: does not fit) |
| Hash: BLAKE2s (native opcodes) | cost and share not available: pqhf's measurements do not break the 128.1-bit verifier down by opcode, and the 128.1-bit proof is not in the opcode branch's test data (it holds the #1195 fixture, blowup-128 QM31 proofs with 15 and 21 queries and a small M31^6 test proof with blowup 4 and 4 queries), so it cannot be rerun here. The only hash-specific number is OpMerkleMultiVerify's +67K. |
| **Total, one transaction** | **482,911 compute mass, 963,364 transient mass: fits** (with OpFieldReduce: 3.4% compute and 3.7% transient left) |

## Lower blowups *(model)*

pqhf has no 128-bit Stwo proof at a lower blowup. [blowup.py](blowup.py) → [blowup.txt](blowup.txt) keeps the 128.1 row's layers and changes the final layer's blowup and query PoW; queries come from soundness.py; size and compute are calibrated on the measured rows (per query 8,160 bytes and 7,500 execution mass, one 32-byte sibling less per Merkle path for each halving of the blowup).

| Final-layer blowup | Queries (PoW 47) | Bytes | Compute (charged) | Transient | Fits |
| --- | --- | --- | --- | --- | --- |
| 4 | 84 | 609,000 | 1,301,000 | 2,438,000 | no |
| 16 | 42 | 351,000 | 728,000 | 1,406,000 | no |
| 32 | 34 | 303,000 | 620,000 | 1,211,000 | no |
| 64 | 28 | 265,000 | 537,000 | 1,062,000 | no |
| 128 | 24 | 240,840 | 482,840 | 963,360 | yes (the model at the measured row's parameters; measured: 240,841 bytes, 482,911 compute, 963,364 transient) |

With 30 or 20 bits of query PoW nothing fits, not even at blowup 128 (29 and 32 queries). So the lowest blowup at which Stwo's 128-bit proof fits one transaction is 128, with 47 bits of query PoW: both a large low-degree extension and a long grind on the prover.
