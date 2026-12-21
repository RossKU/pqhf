# Next: SP1, leanVM, Flock

Notes for running the same benchmark on the other three systems. Items marked *check* are from a quick read of the projects' pages and code, not tried yet.

This machine: Windows 11, 128 GB RAM of which about 50 GB is free while kaspad runs. WSL Ubuntu-24.04 exists; WSL2 may take up to half the RAM by default, so set `memory=40GB` in `%UserProfile%\.wslconfig` before a large proving run.

## What carries over

- **Counting**: patch the system's field arithmetic and hash with counters by phase, as in `risc0/patches/`, and dump the values each part reads and produces.
- **Scripts**: the builder, runner, accept/reject check, profiler and price probe in `risc0/kaspa/risc0_parts.rs` (see [README.md](README.md)).
- **Field prices**: `risc0/results/field-prices.txt` already has `OpFieldMul` and Dot-element prices for each system's field.

## SP1

| | |
| --- | --- |
| Proof system | SP1 Hypercube (current): multilinear, jagged PCS over a stacked Basefold commitment (FRI for multilinears), sumcheck. Its crates use KoalaBear and Poseidon2 (`slop-koala-bear`, `slop-poseidon2`). Earlier SP1 (up to v5): Plonky3 STARK over BabyBear (x^4 = 11), FRI, Poseidon2 |
| Field path | KoalaBear^4 (x^4 = 3, *check*) is one level of degree 4: generic prices. As a 2×2 tower (u² = 3, v² = u) it takes the fast path, as for RISC Zero |
| Real proof | `sp1up` supports Linux and macOS, so use WSL. Prove a small program (the fibonacci example) to a compressed proof with the CPU prover and save it (`proof.save`). CPU proving needs at least 16 GB; the recursion to a compressed proof needs more (*check*; plan 32 to 40 GB in WSL) |
| Likely dominant | Poseidon2 Merkle openings of the Basefold queries, as for RISC Zero: no Poseidon2 opcode, so the same wall |
| Where the opcodes fit | Dot: sumcheck round polynomials, Basefold folds, linear combinations of opened columns, Poseidon2 linear layers. BitProduct: Poseidon2 S-boxes, fold twiddles from query bits, eq-polynomial products. Gather: columns by table, operands of the constraint evaluation |

## leanVM

| | |
| --- | --- |
| Proof system | leanEthereum/leanVM (was leanMultisig). Its README now lists a 192-bit binary field (a degree-3 tower over GF(2^64)), the WHIR PCS ("aka Ligerito"), Keccak-256 as the hash, and Keccak proved by GKR. Earlier versions used KoalaBear^5 (x^5 = 1 − x^2) and Poseidon2 |
| Field path | binary: the opcodes accept it (p = 2, packed), but a GF(2^64)^3 product is priced at 8.5M units (polynomials assumed); no fast path. KoalaBear^5 (earlier) also has no fast shape (degree 5 cannot be a 2/3 tower) |
| Real proof | pure Rust, `.cargo/config.toml` builds with `-C target-cpu=native`. Try native Windows first, then WSL. `cargo leanvm-bench aggregate --xmss 1300 --log-inv-rate 2 --repeat 3` proves 1,300 signatures (README on an M4 Max: 252 KiB proof, 7.8 ms to verify, 4.8 GiB peak memory); the 2-to-1 recursion bench peaks at 1.1 GiB. The bench prints sizes only, so add a few lines to write the proof to a file |
| Likely dominant | Keccak-256 Merkle openings of the WHIR queries: Kaspa has no Keccak opcode (only BLAKE2b, BLAKE2s, BLAKE3, SHA-256), so this is the RISC Zero wall again, worse because Keccak is bit operations. Then sumcheck and WHIR folds over the binary field |
| Where the opcodes fit | Dot: sumcheck rounds, WHIR folds and out-of-domain combinations. BitProduct: eq-polynomial products, fold points from query bits. Gather: opened rows into extension elements. Over a binary field all of these pay the binary prices above |

## Flock

| | |
| --- | --- |
| Proof system | succinctlabs/flock (Succinct, eprint 2026/1329; research prototype): R1CS over GF(2), zerocheck and lincheck PIOPs, the Ligerito multilinear PCS over GF(2^128) (GHASH-style multiplier), ring switching from Binius. Merkle trees with BLAKE3 or SHA-256 (`flock-merkle`, selectable) |
| Field path | GF(2^128) is accepted (p = 2, packed) but priced as 16,892 GF(2) multiplications: 2.5M units per product, 1.4M per Dot element. Measuring the verifier needs a binary fast path (carry-less multiply) with its own price first; with today's prices it is all field cost |
| Real proof | Rust stable (edition 2024). Docs cover Linux x86-64 and macOS; kernels for AVX-512/VPCLMULQDQ and NEON with portable fallbacks, so native Windows may build (*check*), else WSL. No prove command: the proofs come from `cargo bench --bench blake3_proof`; write a small binary on `flock-core` that proves a small BLAKE3 batch, saves the proof and runs the verifier with counters. The bench machines had 36 GB and 256 GB; a small instance should need a few GB (*check*) |
| Likely dominant | the field arithmetic: sumcheck rounds, Ligerito's checks of opened rows against tensor combinations, ring switching. The hashing maps to native opcodes (OpBlake3, OpSHA256, OpHashChain) |
| Where the opcodes fit | Dot: row combinations with the challenge tensor, sumcheck rounds, ring-switching inner products. BitProduct: eq-polynomial and tensor products. Gather: opened columns, bit slices |

## Sources

- SP1 Hypercube: [jagged PCS](https://docs.succinct.xyz/docs/sp1/hypercube/jagged), [PCS](https://docs.succinct.xyz/docs/sp1/hypercube/pcs), [sp1-hypercube crate](https://docs.rs/crate/sp1-hypercube/6.2.2/source/Cargo.toml)
- leanVM: [README](https://github.com/leanEthereum/leanMultisig), [WHIR over a 31-bit field (earlier design)](https://ethresear.ch/t/evm-verification-of-whir-over-a-31-bit-field/24902)
- Flock: [announcement](https://blog.succinct.xyz/introducing-flock/), [repository](https://github.com/succinctlabs/flock)
