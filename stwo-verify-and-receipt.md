# Verify a Stwo proof and issue the receipt in one transaction

For Michael Sutton's [verifier service](https://github.com/michaelsutton/kaspa-stwo-covenant-poc/tree/experiments/zk-dispatch/examples/zk_dispatch): does the receipt fit in the transaction that verifies the proof, at each step of the opcode set?

**Yes, already with Dot, Gather and BitProduct alone.** One transaction verifies the proof, recreates the service slot and issues the receipt; the application spends the receipt in a second one. The receipt adds at most about 1,700 compute and 740 transient.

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
- **Checked:** a tampered proof, a wrong digest or target, a changed or missing slot, a second receipt and a forged statement are all rejected.
- **Scope:** hand-written scripts in the script engine, with a 43-byte statement; not run on a node. Compiled Argent actors will be larger.
