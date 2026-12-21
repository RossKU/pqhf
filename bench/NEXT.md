# What is left

The four systems are measured or modelled ([opcode-generality-benchmark.md](../opcode-generality-benchmark.md)). Not done:

- **A binary fast path.** leanVM's and Flock's field rows are a model at today's prices for p = 2 and at a fast path priced like KoalaBear^4 on the 31-bit fast path. Implementing carry-less multiplication for GF(2^64), its towers and GF(2^128), with its own price, would let those parts be scripted and measured.
- **leanVM and Flock field parts as scripts.** Not written: at today's prices they only multiply the measured per-operation prices. Worth doing once a binary fast path exists, starting with the bytecode evaluation and WHIR folds (leanVM) and Ligerito's row combinations (Flock).
- **SP1's unscripted phases.** The jagged evaluation, LogUp GKR, zerocheck and the prefix-sum checks are priced from counts (single opcodes against Dot elements). They are under 0.4% of the verifier either way.
- **Flock's split by opcode.** Flock's counters give products per phase, not per routine; per-routine marks (as in leanVM's patch) would split Dot from BitProduct.
- **Flock with BLAKE3 Merkle trees.** Its default trees hash BLAKE3 chaining values, which OpBlake3 does not compute; the benchmark proves with SHA-256 trees.
- **leanVM's deferred bytecode claim.** `AggregateProof::verify` checks it after `verify_execution` in another field type; not counted.
- **Hash opcodes.** Poseidon2 (RISC Zero, SP1) and Keccak (leanVM) dominate; pricing a native permutation would need its own benchmark.
