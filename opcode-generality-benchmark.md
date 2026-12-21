# Are Dot, Gather and BitProduct generic?

Michael Sutton [suggests](https://t.me/kasparnd/5467/17134) benchmarking the proposed opcode sets against other proof systems, to see how general the choices are and which additions help most across systems. This page answers it for `OpFieldDot`, `OpGather` and `OpFieldBitProduct`, three of the seven opcodes proposed for Stwo on top of rusty-kaspa [#1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) (generic field opcodes; the seven: [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)). Their parts are measured on real proofs of Stwo, RISC Zero, SP1, leanVM and Flock; the other four are in [The other four](#the-other-four-of-the-seven).

## Answer

**Yes, the three are generic.**

All five systems use them unchanged, with no consensus code added for any system: the caller describes the field, so the same opcodes run over M31, BabyBear, KoalaBear and binary fields. Every system relies heavily on at least one of them (on the measured parts; leanVM's and Flock's totals are a model).

- Which one matters depends on the field. Over prime fields (Stwo, RISC Zero, SP1) Dot saves the most (0.85M to 2.49M compute mass), then BitProduct. Over binary fields (leanVM, Flock) Gather saves the most: a GF(2^64)^3 or GF(2^128) product done as byte-table lookups with Gather costs about 1/190 (leanVM) to 1/100 (Flock) of `OpFieldMul` in a full batch (Flock, a batch of 8: about 1/50). There a Dot or BitProduct element costs about half an `OpFieldMul`, 54 (Flock) to 105 (leanVM) times a table lookup, so they go unused; they pay off only with the optional binary fast path.
- Beyond the three, the largest addition is each system's own hash as an opcode, where Kaspa lacks it. With the prototype's Poseidon2 opcode, RISC Zero's verifier falls from 148 blocks of compute to 3.2 and SP1's from 538 to 9.0; with its Keccak opcodes, leanVM's from 213 to 164 (60 to 10.7 with the binary fast path) *(model)*. Stwo's BLAKE2s is already in #1195, and Flock's SHA-256 (its option, as measured) is already in Kaspa. Sizes and prices: [opcode-additions.md](opcode-additions.md).
- Outside Stwo, no verifier fits one transaction even then. With their hash opcodes and the optional fast paths (the 31-bit fast path for RISC Zero's and SP1's fields, the binary fast path for leanVM's and Flock's), RISC Zero, SP1, leanVM and Flock need about 2.4, 7.6, 10.7 and 37 blocks of compute *(model)*, and SP1's proof alone is 1.27 MB (a transaction holds about 250 KB). What is left: the number of Poseidon2 calls (RISC Zero, SP1), field arithmetic, and the verifier's layout (leanVM's bytecode pass, Flock's R1CS matrix evaluation). At 128 proven bits RISC Zero and SP1 also need a degree-6 secure field and a changed prover, and still do not fit ([bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md), [bench/sp1/RESULTS.md](bench/sp1/RESULTS.md)).
- For Stwo, the three alone, without the 31-bit speedup (faster extension-field code for 31-bit primes, no new opcode), verify #1195's 96-conjectured-bit proof in one transaction ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#the-three-alone-without-the-speedup)).

## Systems and proofs

Each system's own, unmodified prover and verifier, at the setting below: for RISC Zero, SP1, leanVM and Flock the largest blowup their configuration allows, for Stwo the test proof of the opcode branch. Every proof below is real; each system's own verifier accepts it and rejects it with one byte changed. Proven bits follow the rule of [soundness.py](soundness.py): round by round in the Johnson regime, grinding credited, union bound over the recursion layers, no proximity-gap conjecture.

| System | Field | Hash | Setting | Proven bits | Proof |
| --- | --- | --- | --- | --- | --- |
| Stwo | M31^4 (QM31) | BLAKE2s | blowup 128, 10 queries, query PoW 26 | 60.4 (96 conjectured, Stwo's own count) | 92,196 B payload |
| RISC Zero | BabyBear^4 | Poseidon2 | blowup 4 (its only setting), 50 queries | 49.1 for the seal, 48.1 for the chain | 222,668 B |
| SP1 | KoalaBear^4 | Poseidon2 | blowup 4 (fixed by its recursion), 124 queries | 82.1 (chain of 3 proofs) | 1,272,546 B |
| leanVM | GF(2^64)^3 | Keccak-f | blowup 16 (rate 1/16) | 128.0 | 197,896 B |
| Flock | GF(2^128) | SHA-256 (its option) | blowup 4 (rate 1/4) | 121.3 (128 by Flock's own count) | 172,309 B |

RISC Zero and SP1 run at their native parameters, below 128 proven bits; their 128-bit parameters (BabyBear^6, KoalaBear^6) are in [bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md) and [bench/sp1/RESULTS.md](bench/sp1/RESULTS.md). Stwo's 60.4 is `python3 soundness.py -L 20 -b 7 -q 10` (limited by the batching round and the queries); proven bits up to 128.1 need prover changes ([stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md)).

## The three opcodes, system by system

The hash is taken as native and left out, so only field arithmetic is counted (the "field parts"). Each system's dominant field parts were run as Kaspa scripts on its real proof's values (they give the verifier's values and reject a changed byte); totals are the parts' measured prices × the counts of each system's own verifier. "Base opcodes": #1195's field opcodes (`OpFieldMul`, `OpFieldAdd` and the rest) without the three. Prime fields on the generic path, without the 31-bit speedup or a fast-path shape (those values are in each system's results page); binary fields at the generic binary prices.

Compute mass is script units / 100, execution only. One transaction may use a whole block: 500,000 compute mass and 1,000,000 transient mass (4 per byte of the transaction, so at most about 250 KB).

| | Stwo | RISC Zero | SP1 (part) | leanVM *(model total)* | Flock *(model total)* |
| --- | --- | --- | --- | --- | --- |
| Field parts with the three | 0.23M | 0.70M | 0.29M | 82M | 61M |
| *Extra when only one is removed (not additive):* | | | | | |
| Dot | +0.85M | +2.49M | +1.60M | +0 | +0 |
| Gather | +0.08M | +0.08M | +0.05M | +3,584M | +2,265M |
| BitProduct | +0.24M | +0.42M | +0.61M | +0 | +0 |
| Field parts with base opcodes only | 1.08M | 3.19M | 1.89M | 6,666M | 4,212M |

- Stwo: the whole verifier runs as one script, on the first 10 queries of a 15-query proof; its BLAKE2s work is left out. Source: [bench/stwo/RESULTS-field.md](bench/stwo/RESULTS-field.md).
- RISC Zero: all of its field work is scripted except the check polynomial and the mixing of the U coefficients, 0.08M *(model)*, which are left out. Source: [bench/risc0/RESULTS-field.md](bench/risc0/RESULTS-field.md).
- SP1: the scripted parts only (Basefold folds, batched openings, jagged sumcheck), about a fifth of SP1's field work. Left out: the jagged evaluation, LogUp GKR and zerocheck, 1.01M with the three and 9.07M with base opcodes *(model)*. Source: [bench/sp1/RESULTS-field.md](bench/sp1/RESULTS-field.md).
- leanVM: scripted, the eq evaluation, the WHIR fold weights and a WHIR row fold, whose per-product prices are applied to all 242,765 products (K × K products at a third of the row fold's price, inner-product sums free and operand picks at 1 unit per byte: *model*). Counted at measured unit prices: the bytecode pass's 2.4 million weight lookups (on a synthetic table of the real size; 2.8M compute) and the additions. The table copies are a model (4.3M). With the Keccak opcodes of [opcode-additions.md](opcode-additions.md) the hash itself adds 0.13M. Source: [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md).
- Flock: scripted, a GF(2^128) and a GF(2^256) sumcheck round, a row combination of the opening, the eq weights, and GF(2^128) products as Gather table lookups (127 per call); the totals apply their prices to Flock's verifier counts and are the whole verifier, with its additions and SHA-256 hashing. Source: [bench/flock/RESULTS.md](bench/flock/RESULTS.md).
- leanVM and Flock: with the three, every product is a Gather table lookup (the table form), which uses neither Dot nor BitProduct, hence +0. Without Gather the products fall back to Dot and BitProduct (the vector form). In Flock's vector form (2,326M), removing Dot costs +0.14M and removing BitProduct at most +2.4M *(model)*: each stands in for the other at the same element price.

## The other four of the seven

What each saves when it is added to the other six, as measured or counted in the same benchmark; "n.a.": no use in that system. Stwo's column is for its 128.1-bit proof, the others at the settings above.

| Opcode | Stwo | RISC Zero | SP1 | leanVM | Flock |
| --- | --- | --- | --- | --- | --- |
| OpFieldBatchInv | 134K (against #1195's OpFieldInv) | none (6 witness inverses checked with one BitProduct are cheaper; saves 4,000 bytes) | at most 0.007M *(model)* | n.a.: only constants are inverted | none: 4,357,147 units per inverse, against 2,538,411 for a witness checked by OpFieldMul |
| OpFieldFold | 47K | 0.18M | none (Basefold folds 2 → 1; −0.09M) | n.a.: in characteristic 2 its fold is symmetric in the two values | n.a., same reason |
| OpMerkleMultiVerify | 67K | n.a.: Poseidon2 trees | n.a.: Poseidon2 trees | 0.02M with the prototype's Keccak tag *(model)* | none: 36,604 units per opening, against 18,589 by OpHashChain |
| OpFieldReduce | 3K | n.a.: challenges are taken from field elements | n.a., same | n.a.: refuses p = 2 | n.a.: refuses p = 2 |

So OpFieldFold and OpFieldReduce do not apply to binary fields, and OpMerkleMultiVerify takes only byte hashes (BLAKE2b, BLAKE2s, BLAKE3, SHA-256; the prototype adds Poseidon2 and Keccak tags). Sources: [stwo-opcode-tradeoffs.md](stwo-opcode-tradeoffs.md#opcodes), [bench/risc0/RESULTS-128.md](bench/risc0/RESULTS-128.md), [bench/sp1/RESULTS.md](bench/sp1/RESULTS.md), [bench/leanvm/RESULTS.md](bench/leanvm/RESULTS.md), [bench/flock/RESULTS.md](bench/flock/RESULTS.md).

## Details

Per-system results, scripts and the harness to rerun them are in [bench/](bench/README.md).
