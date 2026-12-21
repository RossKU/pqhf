# SP1: the field parts with and without each of the three opcodes

The same measurement as [../risc0/RESULTS-field.md](../risc0/RESULTS-field.md) for SP1's compressed proof (native parameters: KoalaBear^4, blowup 4, 124 queries), on the scripted field parts of [RESULTS.md](RESULTS.md) ([field/](field/): `sp1_parts.rs` with the test `sp1_field_without`, and `bench_common.rs` with the base-opcode forms). Every part runs on the values SP1's verifier read and computed, gives the same values, and rejects the payload with one byte changed. Totals are parts × counts; "without X" is the cheaper of the in-place form and the base form, "(base)" where the base form is cheaper.

## SP1's field (x^4 = 3, one level; generic path)

| Part | Count | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- | --- |
| Basefold folds, per query (20 rounds) | 124 | 670,156 | 185,567 | 670,156 (base) | 229,041 | 670,156 (base) |
| Batched input openings, per query (86 columns) | 124 | 843,705 | 45,143 | 843,705 (base) | 45,143 | 45,143 |
| Jagged sumcheck (27 rounds) | 1 | 857,969 | 267,710 | 857,969 (base) | 315,925 | 768,892 |
| **Total (parts × counts)** | | 188.58M units, **1.89M mass** | 28.88M, **0.29M** | 188.58M, **1.89M** | 34.31M, **0.34M** | 89.47M, **0.89M** |
| Extra over +3 | | | | **+1.60M** | **+0.05M** | **+0.61M** |

## The 2×2 re-encoding (u² = 3, v² = u; 31-bit fast path)

| Part | Count | Base | +3 | Without Dot | Without Gather | Without BitProduct |
| --- | --- | --- | --- | --- | --- | --- |
| Basefold folds, per query (20 rounds) | 124 | 607,784 | 141,745 | 607,784 (base) | 185,219 | 607,784 (base) |
| Batched input openings, per query (86 columns) | 124 | 736,803 | 27,109 | 736,803 (base) | 27,109 | 27,109 |
| Jagged sumcheck (27 rounds) | 1 | 758,267 | 81,608 | 758,267 (base) | 129,823 | 642,946 |
| **Total (parts × counts)** | | 167.49M units, **1.67M mass** | 21.02M, **0.21M** | 167.49M, **1.67M** | 26.46M, **0.26M** | 79.37M, **0.79M** |
| Extra over +3 | | | | **+1.47M** | **+0.05M** | **+0.58M** |

- **Dot first, BitProduct second, Gather small**, as for RISC Zero. In the Basefold folds, BitProduct makes the 20 fold points of a query from its index bits; done bit by bit in the script, the fold costs more than the base form (1,155,522 units in place against 670,156), so without it the base form is used. In the batched openings neither Gather nor BitProduct is used.
- **Not scripted:** the jagged evaluation, LogUp GKR, zerocheck and the prefix-sum checks. They are not in these totals: priced from counts in [RESULTS.md](RESULTS.md) *(model)*, they are 1.01M of compute mass with the three (0.37M on the 2×2 fast path) and 9.07M with #1195's opcodes only, so these totals are about a fifth of SP1's field work.
- Run: [field/run.sh](field/run.sh) (needs `results/sp1_dump.json`, written by [run.sh](run.sh)); output [field/sp1-field.txt](field/sp1-field.txt), tables [field/summary-field.txt](field/summary-field.txt).
