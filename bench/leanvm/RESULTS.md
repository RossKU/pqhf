# leanVM at 128 proven bits

leanEthereum/leanMultisig commit `5693a0f` (the latest; README: GF(2^64)^3, Keccak-256, "128-bit ROM soundness, no proximity gap conjecture"). The proof is a leaf aggregate of 1,300 leanXMSS signatures, made by leanVM's own prover and checked by its own `verify_execution`, instrumented (counts and the values the scripts read). Numbers marked *(model)* are computed from counts and prices; *(placeholder)* prices come from the proto benchmark's uncommitted code and must be replaced by `bench/proto/RESULTS.md`.

## Parameters: 128 proven bits with no prover change

leanVM's deployed parameters already give 128 proven bits, under the counting of [stwo-one-transaction.md](../../stwo-one-transaction.md) ("How the bits are counted"): round by round, Johnson regime, grinding credited, union over layers (here one layer: a leaf aggregate verifies no proof inside).

- **Bound.** leanVM's Annex B `thm:rbr`, checked in Lean (`formal/.../Whir/Params/Deployed.lean`, `shapeOK_all`): every verifier message has error at most 2^-128. Outside the PCS each error is N/|E| with N ≤ 2^64 and |E| = 2^192 (GF(2^64)^3). In WHIR, level i is RS[E, 2^(κ+R)] analysed at the Johnson threshold A = ⌈(√ρ₋ + η)n⌉ (ArkLib's Johnson exceptional set, no proximity-gap or up-to-capacity conjecture), with certified slack η = e/2^22: fold group (2L + 2^(ℓ−1)·exc)/|E| (L the Johnson list bound), OOD point C(L′,2)κ/|E|, queries (((A−1)/n)^t + (t+1)L′/|E|)/2^17 after a 17-bit grind.
- **Same regime as `soundness.py`.** Both use proven Johnson-regime bounds. `soundness.py` takes η = √ρ/(2m) with m ≥ 3, which gives 1.78 bits per query at rate 1/16. leanVM's free η gives 1.98: the field is large enough to absorb the larger exceptional set.
- **Secure field.** 2^192 is large enough. Every group is at 128 bits or more:
  - The OOD points are at 158 to 163 bits.
  - The fold groups are balanced against the queries, at 129 to 145 bits.
  - Outside the PCS, the bound is exactly 128 (N ≤ 2^64).
- `soundness_leanvm.py` recomputes every group in exact integers from leanVM's certificates (stack 2^26) and matches leanVM's own `gen.py`. Output: `results/soundness.txt`.

| Rate | Queries per level (grind 17) | Proven bits (limited by) | Proof bytes | Prover peak memory |
| --- | --- | --- | --- | --- |
| 1/2 | 224, 56, 32, 23, 18 | 128.00 (level-0 queries; outside the PCS) | 358,024 | 3.5 GB |
| 1/4 (leanVM default) | 112, 45, 28, 21, 16 | 128.00 | 255,784 | 4.6 GB |
| 1/8 | 75, 38, 25, 19, 15 | 128.00 | 219,480 | 6.7 GB |
| **1/16 (used below)** | 56, 32, 23, 18, 14 | 128.00 | 197,896 | 5.2 GB |

Peak memory is the maximum RSS of proving, verifying and the tamper checks, measured. Rate 1/16 has the fewest queries, permutations and products, and the smallest proof, so it is the column. Rate 1/4 is within 4% in compute (`results/summary.txt`). Grinding more does little: with leanVM's bounds, 30 bits instead of 17 cut the rate-1/16 queries from 143 to 128 in all *(model)*.

## What the verifier does (rate 1/16, measured counts)

| Operation | Count | Where |
| --- | --- | --- |
| E × E products (and 3,039 squares) | 98,401 | Keccak reduction (GKR) 53K, bytecode eq table 17K, WHIR 13K, bus GKR 12K |
| E × K products | 133,422 | bytecode pass 128,445 (one per distinct value per block) |
| K × K products (and squares) | 7,903 | WHIR subspace polynomials at query points |
| K inversions | 65 | constants (the subspace normalizers): none in script |
| E additions | 2,712,244 | 2,419,497 of them sum eq weights looked up at the bytecode's nonzero positions |
| Keccak-f[1600] | 3,998 | Merkle leaves 485, Merkle pairs 2,542 (Keccak-256 of bytes), transcript 971 (duplex sponge on the raw permutation) |

**The bytecode pass** evaluates the program's stacked bytecode, 2^23 words with 2,419,497 nonzero, at the bus point. The script must read all of it: about 6.1 MB (positions as u16, the 128,445 values and the group sizes), which is 24.5 blocks of transient mass with any opcodes. The leaf aggregate's deferred bytecode claim sits at the all-zero point, where its value is the first word, so it costs nothing.

## Measured parts (GF(2^64)^3, the verifier's values)

`kaspa/leanvm_field.rs` runs on the values leanVM's verifier read and computed. Every form gives the verifier's value and rejects the payload with one byte changed (3 positions), and uses only its own opcodes of the seven added ones (checked on each script's opcodes).

The five forms:
- **base-E:** OpFieldMul on E, as leanVM computes.
- **base-K:** #1195's OpFieldMul on K only; an E product as 6 K products (Karatsuba).
- **vector:** OpFieldBitProduct (elementwise, K-level Karatsuba) and OpFieldDot (E × K mixed), with operands arranged by OpGather.
- **vector without OpGather:** the same, with operands arranged by OpSubstr and OpCat.
- **table:** no field opcode. Carry-less 8×8-bit products are looked up with OpGather in a 64K-entry table (128 KB), accumulated with OpXor, and reduced with a second 2K-entry lookup table.

| Part | base-E | base-K | vector | vector without OpGather | table (OpGather) |
| --- | --- | --- | --- | --- | --- |
| eq evaluation, 26 coordinates (25 E products), per product | 8,482,457 | 3,932,463 | 2,160,110 (one BitProduct over E: 4,664,291) | 2,159,189 | 80,752 (5 small batches) |
| WHIR fold weights, 6 challenges (124 E products), per product | 8,482,859 | 3,932,864 | 2,154,869 | 2,166,888 | 45,474 |
| WHIR row fold, 64 words (an E × K inner product), per term | 8,349,541 | 2,887,617 | 1,076,473 | 1,076,473 (no OpGather in either) | 22,030 |
| Added opcodes the scripts use | none | none | Dot (row fold); Gather, BitProduct (the others) | Dot (row fold); BitProduct (the others) | Gather |

Units. Other prices:
- **Single operations:** OpFieldMul E 8,481,526, K 655,110; OpFieldAdd E 50,926; OpXor E 26.
- **Table-form overheads:**
  - Every batch copies the tables (147,456 units).
  - The index vectors are 4.7 KB per E product. A verifier reusing one copy per batch shape pays them in units, and the model does so.
- **Batch limit:** a table batch holds at most 511 K products, because lookups are u16-indexed.
- **Keccak-f** (`kaspa/leanvm_parts.rs`, rate-1/16 openings, reaches the verifier's roots, rejects tampering):
  - 597,075 units alone.
  - 794,749 per permutation in an opening with bytes unpacked by arithmetic.
  - 615,935 with OpGather unpacking.
- **Bytecode lookups** (`lookup_part`: a synthetic weight table of the real size, 2^14 elements of E, groups of 16 distinct positions summed; each way accepts and rejects a changed weight). Per lookup with its share of the sum:
  - read from the payload at the position's offset (the table in the payload; positions are the program's, so offsets are script constants): **114.9** units, 11.3 script bytes;
  - OpGather, 32,768 lookups per call (one output's worth), with a copy of the table and the sums by halving: 157.6 units, 3.5 script bytes;
  - a copy of the 128-entry piece that holds the weight and an OpSubstr: 3,188.9 units.

**Binary-field arithmetic is scriptable after all.** OpFieldDot, OpFieldBitProduct and OpFieldMul price a GF(2^64)^3 product per GF(2) multiplication. A table lookup with OpGather costs about one unit per GF(2) multiplication. As a result, the table form is about 190 times cheaper than OpFieldMul on E and 47 times cheaper than the best vector form (fold weights, measured).

## Against the three: the benchmark's column (rate 1/16)

Field parts only, today's generic binary prices, the 197,896-byte proof at 128 proven bits. The hash is taken as native and left out: with the Keccak opcodes of [bench/proto](../proto/RESULTS.md) (OpKeccakF1600 for the transcript, OpKeccak256 and OpHashChain with Keccak-256 for the Merkle trees) it is 0.13M *(model)*. Totals are the measured prices × leanVM's counts (`summarize.py`, `against_three`; `results/summary.txt`).

| Opcodes | Field parts, compute mass | Change |
| --- | --- | --- |
| #1195 base opcodes | 6,666M (13,333 blocks) | |
| + Dot, Gather, BitProduct | **82.0M** (164 blocks) | |
| the three without Dot | 82.0M | **+0** |
| the three without Gather | 3,666M | **+3,584M** |
| the three without BitProduct | 82.0M | **+0** |

- **With the three**, every GF(2^64)^3 product is a table lookup with OpGather (the table form, no field opcode): products 74.9M, table copies 4.3M *(model)*, bytecode lookups 2.8M, additions 0.03M.
- **Without Dot or without BitProduct** nothing changes: the table form uses neither.
- **Without Gather** the products fall to the vector form without OpGather (+3,588M; the table copies go, −4.3M). Arranging the operands with OpSubstr and OpCat instead of OpGather costs 0.6% more per product.
- **Base opcodes only:** OpFieldMul on K, an E product as 6 K products.
- **The bytecode lookups** read the table from the payload in every row, the cheapest way with or without OpGather. The table (393 KB) is checked once against the one the verifier computes (under 0.01M, *model*); the offsets make 27 MB of script for the pass, against 8.5 MB of OpGather indices. The pass does not fit a transaction either way.

What is scripted and what is counted:

| Item | Count | Price |
| --- | --- | --- |
| E × E products and squares outside inner products | 34,819 | scripted: eq evaluation and WHIR fold weights, per product |
| E × E products and squares in inner products (sumcheck, GKR, Keccak reduction) | 66,621 | the same per-product price; their sums by XOR halving, free *(model)* |
| E × K products | 133,422 | scripted: the WHIR row fold, per term |
| K × K products and squares | 7,903 | a third of the row fold's per-term price *(model)* |
| additions outside inner products | 45,545 on E, 4,773 on K | OpXor (measured) and its operand picks at 1 unit per byte |
| bytecode lookups and their sums | 2,419,497 | measured unit price on a synthetic table (above); groups of 16, padding not counted |
| table copies (table form) | 3 per transcript permutation (971) | 147,456 units each *(model)* |

## The column (128 proven bits, rate 1/16)

"Removed from all 7" is the compute mass the verifier gains when only that opcode is taken out. The native Keccak-256 is used for the Merkle trees in all totals. This is the earlier column, kept as it was; the benchmark page uses the one against the three (above).

Measured since: this column and the totals below price a bytecode lookup without OpGather as a copy of a 128-entry piece (3,170 units, *model*; measured 3,189). Reading the table from the payload is cheaper (114.9, measured). With it, the fast path's base total would be about 22.4M instead of 96.3M and its "without OpGather" about +1.7M instead of +74.8M; today's prices change by under 3% (base 6,674M, without OpGather +3,573M). Not restated here.

| Opcode | Where it applies in leanVM | Removed from all 7: today's binary prices | Removed from all 7: binary fast path *(placeholder)* | Status |
| --- | --- | --- | --- | --- |
| OpFieldDot | sumcheck and GKR rounds, WHIR row folds, the bytecode products (E × K inner products) | +0 (table products are cheaper); alone on base −3,011M | +0.15M (its sums fall to OpXor); alone −8.8M | measured parts, model totals |
| OpGather | products by table lookup (carry-less multiplication); Keccak lanes unpacked; the bytecode pass's 2.4M weight lookups | **+3,646M** (products fall to the vector forms, ×49); alone on base −6,659M | **+74.8M** (lookups without it: a table copy each, *model*); alone −74.8M | measured parts; lookup cost *model* |
| OpFieldBitProduct | eq evaluations, eq tables, padding and index weights, WHIR query weights (chained or elementwise products) | +0; alone on base −3,013M | +1.6M (chains take one OpFieldDot call per product); alone −10.2M | measured parts, model totals |
| OpFieldBatchInv | — | n.a. | n.a. | the only inversions are of constants (65 subspace normalizers), written into the script |
| OpFieldFold | — | n.a. | n.a. | in characteristic 2, e + o = e − o, so the opcode's fold is symmetric in e and o; WHIR's fold is an inner product with the tensor of the challenges (Dot, or the table form) |
| OpMerkleMultiVerify | Keccak-256 Merkle multi-openings (shared nodes once), with a Keccak tag | +0.002M (702 more pair hashes as one OpHashChain per path) | +0.002M | *model* (the Keccak tag is the proto benchmark's) |
| OpFieldReduce | — | n.a. | n.a. | challenges are Keccak output bits read as GF(2^64)^3 elements, so nothing is reduced; the opcode refuses p = 2 |
| Hash row: Keccak-f in script | 3,998 permutations | 24.6M of 107.5M (23%) with all 7 and no hash opcode | 24.6M of 29.8M (83%) | measured price × count |

## Totals and one transaction (rate 1/16)

Compute mass is execution only (units / 100). One transaction may use a whole block: 500,000 compute and 1,000,000 transient.

| Configuration | Today's binary prices | Binary fast path *(placeholder)* | What dominates (fast path) |
| --- | --- | --- | --- |
| #1195 base opcodes, native Keccak-256 | 6,748M (13,496 blocks) | 96.3M (193 blocks) | bytecode lookups without OpGather 80% *(model)* |
| all 7, no hash opcode | 107.5M (215 blocks) | 29.8M (60 blocks) | Keccak-f in script 83% |
| all 7, native Keccak-256 | 88.9M (178 blocks) | 11.1M (22 blocks) | transcript Keccak-f in script 54%, bytecode pass 33% |
| all 7, Keccak-f permutation opcode *(model)* | 82.9M (166 blocks) | 5.2M (10 blocks) | bytecode pass 71% |
| the same, bytecode pass left out *(model)* | 43.2M (86 blocks) | 0.98M (2.0 blocks) | GF(2^64)^3 products 95% |

**Does it fit one transaction? No.**
- The proof alone at rate 1/16 is 197,896 bytes, about 0.79M transient. The bytecode the verifier must read adds 24.5M transient *(model)*.
- Compute is 10 to 22 blocks even with the fast path.

### The smallest change that would get there

Each step below is a model on the measured counts and on the placeholder fast-path prices. Transient counts the proof bytes only, not the verifier script's own bytes.

| Rate | Prover peak | As is: compute / transient | + Keccak-f permutation opcode | + preprocessed bytecode commitment (prover change) | + cubic-extension kernel at 6 base products per E product |
| --- | --- | --- | --- | --- | --- |
| 1/2 | 3.5 GB | 11,495K / 25,926K | 5,378K / 25,926K | 1,263K / 2,206K (+194 KB proof) | 688K / 2,206K |
| 1/4 | 4.6 GB | 11,275K / 25,517K | 5,239K / 25,517K | 1,090K / 1,439K (+104 KB) | 574K / 1,439K |
| 1/8 | 6.7 GB | 11,196K / 25,372K | 5,190K / 25,372K | 1,030K / 1,166K (+72 KB) | 534K / 1,166K |
| 1/16 | 5.2 GB | 11,138K / 25,285K | 5,163K / 25,285K | 997K / 1,021K (+57 KB) | 513K / 1,021K |

1. **The transcript hash.** The transcript is a duplex sponge on the raw Keccak-f[1600] state: overwrite mode, with the capacity carried between calls. A Keccak-256 hash opcode cannot compute it. Two ways to fix this:
   - The native hash opcode exposes the permutation (Keccak-f on a 200-byte state); no prover change.
   - Or leanVM's transcript is re-keyed on Keccak-256 of bytes. This is about 100 lines in the prover and verifier transcript, and breaks recursion compatibility (not needed for leaves).
   
   Saves 6.0M.
2. **The bytecode pass** cannot shrink with opcodes. It needs a prover change: commit the 2^23-word bytecode once, with a WHIR root fixed in the verifier like a verifying key, and open it at the bus point together with level 0's queries.
   - It removes 6.1 MB of data and 4.2M compute (3.7M of it the lookups).
   - It adds a second level-0 Merkle opening and a row fold per query: +57 KB proof and +0.02M compute at rate 1/16.
   - Effort: a second commitment in leanVM's stacked WHIR opening, prover and verifier, likely several hundred lines. Not done.
3. **Products** are then 95% of the remaining 1.0M. A fast-path kernel that multiplies GF(2^64)^3 by Karatsuba (6 base products instead of the generic 13) brings the total to 0.51M.
4. **Still not one transaction, even at rate 1/16:**
   - Compute: 513K against 500K.
   - Transient: the proof alone is 1.02M (255 KB with the bytecode opening), before any script bytes.

   Reaching one transaction needs the proof cut by roughly half, with room for the script. The levers are a larger rate exponent than leanVM admits (1/64 or more: the prover's codeword and memory grow 4× per step), larger WHIR folding factors, or fewer transcript scalars (2,569 × 24 B = 62 KB, fixed by the GKR and sumcheck layout). Each is a change to leanVM's PCS parameters and certificates, not a simple one. More grinding does not do it: at 30 bits, 10% fewer queries.

**leanVM is not reachable in one transaction with simple prover changes.** The smallest set that brings compute to the limit is items 1 to 3. Transient stays over: the proof is too large for one 250 KB transaction at 128 proven bits.

## Measured vs model

| Measured | Model |
| --- | --- |
| verifier counts at four rates; prover peak memory | whole-verifier totals (counts × prices) |
| every per-product price of the four field forms, and their acceptance and rejection on real values | additions: OpXor is measured, and its operand picks are added at one unit per byte |
| OpFieldMul, OpFieldAdd, OpXor | the earlier column's bytecode lookups (OpGather's price formula; without OpGather, a copy of a 128-entry piece of the weight table per lookup) |
| Keccak-f in script, three ways | table batches: three per transcript permutation |
| leanVM's proven bits (recomputed exactly) | native Keccak-256 and the binary fast path *(placeholder prices)* |
| the vector form without OpGather; which added opcodes each script uses | inner products and K × K products at the scripted parts' prices |
| the bytecode lookups' unit prices, three ways, on a synthetic table of the real size | the lookups' groups (16 each; the real ones average 18.8) |
|  | the Keccak-f permutation opcode |
|  | the bytecode commitment |
|  | the Karatsuba kernel |
|  | queries at other grinding |

## Scope

- **Scripted parts:** the eq evaluation, the fold weights and the row fold, in four forms. Sumcheck and GKR rounds, the Keccak reduction, the bytecode pass (its lookups measured on a synthetic table of the real size) and the WHIR subspace polynomials are counted at the measured unit prices.
- **Table.** The 128 KB product table is carried in the measured scripts as literal pushes.
- **Prices.** `summarize.py` takes the binary fast-path and native Keccak prices from its constants `BIN_MUL`, `BIN_ADD`, `KECCAK_BLOCK`, `MERKLE_PER_HASH`; the measured prototype prices are in [../proto/RESULTS.md](../proto/RESULTS.md).

## Files

| File | What |
| --- | --- |
| `patches/verifier-counters.patch` | counters by phase, routine and kind; records of the first eq evaluation, fold row, sumcheck round per shape, the WHIR configuration and the bytecode's shape |
| `kaspa_count.rs` | proves, verifies (counted), checks tampering (3 bytes, other claims), writes counts, openings and values |
| `kaspa/leanvm_field.rs` | the field parts in five forms and the bytecode lookups three ways (above) |
| `kaspa/leanvm_parts.rs` | Keccak-256 openings and Keccak-f in script |
| `soundness_leanvm.py` | the proven bits, recomputed from leanVM's certificates |
| `summarize.py` | the totals, the columns and the one-transaction steps |
| `results/rate<R>/` | counts, values, prover time and peak memory (openings not committed) |
| `results/leanvm-field.txt`, `leanvm-parts.txt`, `soundness.txt`, `summary.txt` | outputs |
| `run.sh` | reruns all of it: step 1 in WSL (Rust 1.100.1); step 2 with the opcodes at `6bdd762` (Rust 1.95.0) |

`results/leanvm-counts.txt` is the earlier round's file, identical to `results/rate2/leanvm-counts.txt`.
