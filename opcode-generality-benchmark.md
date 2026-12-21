# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are. This page answers it for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, three of the seven opcodes proposed for Stwo on top of rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) (generic field opcodes; the seven: [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)): where each is used and how much it saves, measured on real proofs of Stwo, RISC Zero, SP1 Hypercube, leanVM and Flock. What each system needs besides the three is in [opcode-additions.md](opcode-additions.md).

| Opcode | What it does | What it replaces |
| --- | --- | --- |
| `OpFieldDot` | m inner products of length n | n multiplications and n additions per product |
| `OpGather` | picks fixed-width elements from a vector by index | one split and one concatenation per element |
| `OpFieldBitProduct` | m products of bases selected by the bits of an integer | one multiplication per set bit, with branching on bits |

Specification and prices: [stwo-one-transaction.md](stwo-one-transaction.md#the-opcodes). Code: [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5).

Terms:

- **The opcode branch**: RossKU/rusty-kaspa [`stwo-vector-opcodes`](https://github.com/RossKU/rusty-kaspa/tree/stwo-vector-opcodes) at `6bdd762`, #1195 with the seven opcodes and the 31-bit speedup. Every Kaspa script below runs on it.
- **The 31-bit speedup**: faster extension-field arithmetic for 31-bit primes (M31, BabyBear, KoalaBear) in binomial extensions of degree 2, 3, 2×2 and 3×2, in #1195's field opcodes and the new ones; about 540 lines, no new opcode.
- **The prototype**: RossKU/rusty-kaspa [`proto-hash-field`](https://github.com/RossKU/rusty-kaspa/tree/proto-hash-field) at `48fbbf2`, on top of the opcode branch: hash opcodes, more fast-path shapes and the binary fast path.
- **The binary fast path**: the prototype's arithmetic for GF(2^64), GF(2^128) and towers over them on machine words (237 lines).
- **Units**: compute mass is script units / 100. A block, and at most one transaction, holds 500,000 compute mass (50M script units) and 1,000,000 transient mass (4 per transaction byte, so about 250 KB). "Blocks" are compute mass / 500,000, execution only unless marked "charged" (execution plus the transaction's bytes). *(model)* marks numbers computed from measured prices and counts; all others are measured.

## Answer

**Generic for correctness; what they save depends on the field.**

All five systems use them unchanged, with no consensus code added for any system: the caller describes the field, so the same opcodes run over M31, BabyBear, KoalaBear, GF(2^64)^3 and GF(2^128). Every system relies heavily on at least one of them (on the measured parts; leanVM's and Flock's totals are a model).

- Prime fields (Stwo, RISC Zero, SP1): Dot saves the most (0.85M to 2.49M compute mass), then BitProduct (0.24M to 0.61M), then Gather (0.05M to 0.08M).
- Binary fields (leanVM, Flock), at the generic prices: only Gather is used. A GF(2^64)^3 or GF(2^128) product done as byte-table lookups with Gather costs about 1/190 (leanVM) to 1/98 (Flock) of `OpFieldMul` in a full batch (Flock, a batch of 8: about 1/50). The best vector form, with Dot and BitProduct, costs 47 (leanVM) to 54 (Flock) times a table lookup, so they go unused; they pay off there only with the binary fast path. The tables take 147,456 bytes (leanVM) to 196,608 (Flock), carried as script constants (Flock's: 786K transient mass) or built in the script (Flock's: 1.67M units).
- Beyond the three, the largest savings are RISC Zero's and SP1's hash as an opcode (Poseidon2: 148 → 3.2 and 538 → 9.0 blocks of compute) and, for leanVM and Flock, the binary fast path (164 → 10.7 and 123 → 37) *(model)*. Even with these and their other additions no verifier outside Stwo fits one transaction: RISC Zero, SP1, leanVM and Flock need about 2.4, 7.6, 10.7 and 37 blocks *(model)*, and SP1's proof alone is 1.27 MB. Details: [opcode-additions.md](opcode-additions.md).
- For Stwo, the three alone, without the 31-bit speedup, verify in one transaction a proof at 96 bits by Stwo's own count, at a blowup chosen for Kaspa: blowup 2^7, query PoW 26, the first 10 queries of a 15-query proof (405,673 compute charged, 578,812 transient). #1195's own fixture (blowup 2, 70 queries) does not fit: 2,289,016 compute, 4,460,584 transient; 11 of its 70 queries fit ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#the-three-alone-without-the-speedup)).

## Systems and proofs

Each system's own prover and verifier, unmodified apart from operation counters, on one real proof. For RISC Zero, SP1, leanVM and Flock the setting is the largest blowup their configuration allows, and their own verifier accepts the proof and rejects it with one byte changed. For Stwo the proof is the opcode branch's test proof from unchanged Stwo; the Kaspa script is its whole verifier, and it accepts the proof and rejects 10 tampered payloads.

| System | Statement proved | Field, hash | Setting | Proof |
| --- | --- | --- | --- | --- |
| Stwo | the opcode branch's test proof, [`circuit_proof_b7_q15_sc4d8a7a0.json`](https://github.com/RossKU/rusty-kaspa/blob/6bdd762/crypto/txscript/test-data/stwo/circuit_proof_b7_q15_sc4d8a7a0.json) | M31^4 (QM31), BLAKE2s | blowup 2^7, query PoW 26, the first 10 of its 15 queries | 92,196 B payload for those 10 queries |
| RISC Zero | the succinct seal of rusty-kaspa's test vector, [`succinct.seal.hex`](https://github.com/RossKU/rusty-kaspa/blob/6bdd762/crypto/txscript/src/zk_precompiles/tests/data/succinct.seal.hex) (`kaspa-r0-recursion-legacy` 0.1.0, risc0-zkp 3.0.6) | BabyBear^4, Poseidon2 | blowup 4 (its only setting), 50 queries | 222,668 B |
| SP1 Hypercube | compressed proof of Fibonacci, n = 1000 ([succinctlabs/sp1 `78c8c10`](https://github.com/succinctlabs/sp1/commit/78c8c10)) | KoalaBear^4, Poseidon2 | blowup 4 (fixed by its recursion), 124 queries, 16-bit PoW | 1,272,546 B |
| leanVM | leaf aggregate of 1,300 leanXMSS signatures ([leanEthereum/leanMultisig `5693a0f`](https://github.com/leanEthereum/leanMultisig/commit/5693a0f)) | GF(2^64)^3, Keccak-f | rate 1/16 | 197,896 B |
| Flock | 256 BLAKE3 compressions, the smallest shape Flock registers ([succinctlabs/flock `d5050a6`](https://github.com/succinctlabs/flock/commit/d5050a6)) | GF(2^128), SHA-256 (its option) | rate 1/4 | 172,309 B |

| System | Proven bits | Rule | System's own count |
| --- | --- | --- | --- |
| Stwo | 60.4 | soundness.py | 96, conjectured |
| RISC Zero | 49.1 seal, 48.1 chain | soundness.py | 46.0 proven, about 100 conjectured |
| SP1 Hypercube | 82.1, chain of 3 proofs | soundness.py's rounds | 100 |
| leanVM | 128.0 | leanVM's certified bound | 128 |
| Flock | 121.3 | union over 109 sites | 128 |

- **soundness.py** ([soundness.py](soundness.py)): round by round in the Johnson regime, grinding credited, the weakest round of each proof, union bound over the recursion layers, no proximity-gap conjecture. Stwo's 60.4 is `python3 soundness.py -L 20 -b 7 -q 10` (limited by the batching round and the queries); SP1's applies its rounds to SP1's Basefold opening ([bench/sp1/soundness_sp1.py](bench/sp1/soundness_sp1.py)).
- **leanVM's certified bound** (leanVM's Annex B, checked in Lean; recomputed exactly by [bench/leanvm/soundness_leanvm.py](bench/leanvm/soundness_leanvm.py)): the same regime with a finer slack, 1.98 bits per query at rate 1/16. soundness.py's query term at m = 3, its largest slack, gives 1.78: 116.5 bits for leanVM's 56 level-0 queries with their 17-bit grind.
- **Flock's 121.3** adds up the errors of its 109 PoW-protected sites. Each site is at 128 bits or more, so the weakest site, as soundness.py takes the weakest round of a proof, gives 128, Flock's own count.
- **Own counts**: Stwo's is query PoW + log2(blowup) × queries, as #1195 counts its 96; RISC Zero's calculator (risc0-zkp `prove/soundness.rs`) gives 46.0 proven and about 100 by its toy model; SP1's counts queries in the unique-decoding regime with 16 bits of PoW.
- These rules count proven bounds only, which is stricter than the targets most of these systems publish. At 128 proven bits RISC Zero and SP1 need a secure field of degree 6 or more and a changed prover ([bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md), [bench/sp1/RESULTS.md](bench/sp1/RESULTS.md)).
- **One transaction.** Stwo fits only at a blowup chosen for Kaspa (2^7, 60.4 proven bits); #1195's own fixture does not ([bench/stwo/RESULTS-nospeed.md](bench/stwo/RESULTS-nospeed.md)). RISC Zero, SP1 and leanVM do not fit even with the prover changes modelled in their results pages; Flock needs 37 blocks with every addition of [opcode-additions.md](opcode-additions.md) *(model)*.

## The three opcodes, system by system

The hash is taken as native and left out, so only field arithmetic is counted (the "field parts"). Each system's dominant field parts were run as Kaspa scripts on its real proof's values (they give the verifier's values and reject a changed byte); totals are the parts' measured prices × the counts of each system's own verifier. Prime fields are on the generic path, without the 31-bit speedup or a fast-path shape (those values are in each system's results page); binary fields at the generic binary prices.

Prices: every opcode, #1195's included, is priced by the opcode branch's rule, at least 1.5 × its measured time in units where one Schnorr verification is 100,000. Under it #1195's field opcodes charge 2,900 per call plus 250, 150 and 4,500 units per base-field addition, multiplication and inversion (p ≤ 2^32); #1195 itself charges 150, 80 and 4,500 with no fixed charge. The base row was not measured at #1195's own prices.

| Compute mass | Stwo | RISC Zero | SP1 | leanVM *(model)* | Flock *(model)* |
| --- | --- | --- | --- | --- | --- |
| Field parts with the three | 0.23M | 0.70M | 0.29M (+1.01M) | 82M | 61M |
| Extra without Dot | +0.85M | +2.49M | +1.60M | +0 | +0 |
| Extra without Gather | +0.08M | +0.08M | +0.05M | +3,584M | +2,265M |
| Extra without BitProduct | +0.24M | +0.42M | +0.61M | +0 | +0 |
| Base opcodes only | 1.08M | 3.19M | 1.89M (+9.07M) | 6,666M | 4,212M |

The "without" rows remove one of the three at a time; they do not add up.

- Stwo: the whole verifier runs as one script, on the first 10 queries of the 15-query proof; its BLAKE2s work is left out. Source: [bench/stwo/RESULTS-field.md](bench/stwo/RESULTS-field.md).
- RISC Zero: all of its field work is scripted except the check polynomial and the mixing of the U coefficients, 0.08M *(model)*, which are left out. Source: [bench/risc0/RESULTS-field.md](bench/risc0/RESULTS-field.md).
- SP1: the scripted parts (Basefold folds, batched openings, jagged sumcheck) are measured, and the "without" rows are theirs. In brackets, the phases left out of the scripts (the jagged evaluation, LogUp GKR, zerocheck and prefix-sum checks) at single-opcode and Dot-element prices *(model)*: with them the field parts are 1.30M with the three and 10.96M with base opcodes. Source: [bench/sp1/RESULTS-field.md](bench/sp1/RESULTS-field.md).
- leanVM: scripted, the eq evaluation, the WHIR fold weights and a WHIR row fold, whose per-product prices are applied to all 242,765 products (K × K products at a third of the row fold's price, inner-product sums free and operand picks at 1 unit per byte: *model*). Counted at measured unit prices: the bytecode pass's 2.4 million weight lookups (on a synthetic table of the real size; 2.8M compute) and the additions. The table copies are a model (4.3M). With the Keccak opcodes the hash itself adds 0.13M. Source: [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md).
- Flock: scripted, a GF(2^128) and a GF(2^256) sumcheck round, a row combination of the opening, the eq weights, and GF(2^128) products as Gather table lookups (up to 127 per batch). The totals apply their prices to Flock's verifier counts and are the whole verifier in the table form, with its additions and its SHA-256 hashing as native opcodes (0.20M of the 61M). Source: [bench/flock/RESULTS.md](bench/flock/RESULTS.md).
- leanVM and Flock: with the three, every product is a Gather table lookup (the table form), which uses neither Dot nor BitProduct, hence +0. Without Gather the products fall back to Dot and BitProduct (the vector form). In Flock's vector form (2,326M), removing Dot costs +0.14M and removing BitProduct at most +2.4M *(model)*: each stands in for the other at the same element price.

## Details and reproduce

- Engine: RossKU/rusty-kaspa [`stwo-vector-opcodes` at `6bdd762`](https://github.com/RossKU/rusty-kaspa/commit/6bdd762), Rust 1.95.0. Prototypes: [`proto-hash-field` at `48fbbf2`](https://github.com/RossKU/rusty-kaspa/commit/48fbbf2).
- Stwo column: `bench/stwo/field.sh` (ten runs of the whole verifier) → [bench/stwo/results/stwo-field.txt](bench/stwo/results/stwo-field.txt). Other systems: `bench/<system>/run.sh`, which clones the system at its pinned commit and applies the counter patches.
- The Python summaries (`summarize*.py`, `soundness*.py`, `onetx.py`) rerun on the committed results alone, for example `python3 bench/stwo/summarize_field.py`.
- Per-system results, scripts and the harness: [bench/](bench/README.md).
