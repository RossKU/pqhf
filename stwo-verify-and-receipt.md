# Verify a Stwo proof and issue the receipt in one transaction

For Michael Sutton's [verifier service](https://github.com/michaelsutton/kaspa-stwo-covenant-poc/tree/experiments/zk-dispatch/examples/zk_dispatch): does the receipt fit in the transaction that verifies the proof, at each step of the opcode set?

**Yes, already with Dot, Gather and BitProduct alone.** One transaction verifies the proof, recreates the service slot and issues the receipt; the application spends the receipt in a second one. The receipt adds at most about 1,700 compute and 740 transient. With the slot, receipt and application compiled from Argent every row still fits: 410 bytes more (+410 compute, +1,640 transient).

| Opcodes on #1195 | Bits | Compute | Transient | One transaction |
| --- | --- | --- | --- | --- |
| Dot, Gather, BitProduct | 96 conjectured | 402,952 | 581,648 | fits |
| the three + 31-bit speedup | 96 conjectured | 293,752 | 581,648 | fits |
| the three + 31-bit speedup | 96.3 proven | 442,883 | 897,372 | fits |
| + BatchInv | 110.5 proven | 468,753 | 991,252 | fits (*) |
| + Fold, MerkleMultiVerify | 128.1 proven | 487,493 | 981,812 | fits |
| + Reduce (all seven) | 128.1 proven | 484,154 | 962,856 | fits |

Limits: 500,000 compute, 1,000,000 transient. Storage is 36,176 in every row. The 31-bit speedup alone, without new opcodes, needs about 4 transactions at 96 conjectured bits (estimate).

(*) With a redundant copy of transcript values left out of the payload; with it, transient is 464 over.

- **No native inversion** in any row. In the first three rows the inverse of each batch's product is a witness value, checked with OpFieldMul (x·y = 1).
- **Proofs:** 96 conjectured bits is unchanged Stwo at blowup 2^7, 10 queries, 26-bit PoW. The proven rows need the prover changes in [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#stwo-changes-prover-only-no-consensus-effect).
- **Checked in the script engine:** a tampered proof, a wrong digest or target, a changed or missing slot, a second receipt and a forged statement are all rejected.
- **On nodes:** every row also ran on two connected `kaspad` nodes in a private network, with the prices, mass limits, mempool policy and consensus rules of [PR #5](https://github.com/saefstroem/rusty-kaspa/pull/5) unchanged: submitted over RPC, relayed, mined and accepted on both, the receipt spent, and a second request served from the recreated slot. A tampered proof, a wrong digest, a slot not recreated and a short compute budget were refused by the mempool and, when forced into a block, by consensus.
- **Compiled from Argent:** the slot, receipt and application follow the zk_dispatch example, with dynamic dispatch and its 71-byte statement; the Stwo verifier is a raw script in a second input that the slot pins with `bind_input`. Measured in the script engine for every row, not on nodes. The tightest rows keep 7,196 transient (110.5 bits) and 13,119 compute (128.1 bits, six opcodes). [Details](https://github.com/RossKU/rusty-kaspa/tree/stwo-receipt/receipt/argent).
- **Two slots, one proof:** in a one-transaction service `emits` counts only the outputs of the slot's own input, so two slots spent together over one payload would issue two receipts. `require(OpCovOutputCount(self.cov_id) == 2)` in the slot prevents it.
- **Without the speedup:** the first row runs with a measurement switch that turns the 31-bit speedup off and charges the higher prices, in the nodes as well.
- **Mempool:** the transactions are standard. The minimum fee is 0.29 to 0.50 KAS (100 sompi per gram of the larger of compute and half the transient mass).
- **Scope:** the table and the node runs are hand-written scripts with a 43-byte statement. Not covered: competing traffic, and a second proof through the same slot. The opcodes are not active on any public network.
- **Code:** scripts, proofs, results and how to rerun are on the branch [stwo-receipt](https://github.com/RossKU/rusty-kaspa/tree/stwo-receipt/receipt).
