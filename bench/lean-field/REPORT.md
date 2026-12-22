# Report

**Result.** The generic field path computes in the right ring for every modulus and every tower, and the 31-bit speedup returns exactly what the generic path returns, for all inputs, valid or not. This is proved about a hand transcription of the Rust code into Lean. No bug was found.

Below, "all inputs" theorems have two cases: the input is well formed and the result is canonical and correct, or it is not and the call returns an error. A Rust panic (index out of bounds) is a separate outcome in the model and is excluded.

## Layer 1: generic path (`field.rs`)

Hypotheses: modulus p >= 2, not assumed prime; levels as accepted by `Tower::new`, not assumed irreducible; any number of levels.

| Theorem | Statement |
|---|---|
| `smallP_ok`, `small1195_ok` | For 2 <= p < 2^64, base add, sub and mul are arithmetic mod p with results < p. Covers the carry in `add`, and Barrett and `u128 %` in `mul`; `a * b % p` of #1195 does not overflow for p <= 2^32. |
| `bigP_ok` | The same for `BigUint`, **assuming** num-bigint's `+ - * %` and `<` are exact. |
| `mul_into_ok` | Tower multiplication equals the product in the iterated quotient S[X]/(X^k - sum c_i X^i). Never panics; `4n` scratch elements suffice, whatever they contain. Proved for the #1195 version and the PR #5 version. |
| `ev_inj` | Two canonical elements with the same value in the quotient are identical, so "correct" fixes every output word. |
| `apply_spec` | Add, sub, mul of operands of any two levels, all inputs. |
| `apply_eq_1195` | For 2 <= p < 2^64, add, sub and mul of PR #5 return the same as #1195, all inputs. |
| `define_small_ok`, `define_big_ok`, `relOf_terms` | Every tower that `Tower::new` accepts satisfies the hypotheses above, and its relations are those written in the description. |
| `decode_iff`, `decode_flatB_spec`, `decode_packed_iff` | Accepted bytes are exactly the encodings of canonical elements; decode and encode are inverse. The last one is the packed format of p = 2, for single elements. |
| `dot_spec`, `bit_product_spec`, `fold_spec`, `batch_inv_spec` | The PR #5 vector operations equal their formulas in the ring, all inputs. `batch_inv` accepts a witness w iff (v_1 ... v_n) w = 1, and then returns inverses. |

**Compared with #1195 (68f1444b).** Identical: `Tower::{bytes, level, decode, encode, apply, mul, inv}`, and base `add` and `sub`. `Tower::new` only sets one more field. Changed by PR #5: `mul_into` has a shortcut for the first level, base `mul` uses Barrett for p <= 2^32, base `decode` has a 4-byte case. The vector operations and `reduce` are new.

## Layer 2: 31-bit speedup (`word.rs`)

Hypotheses: a tower from `Tower::new` that `Word::recognize` accepts (2^24 < p < 2^31, p not assumed prime; shapes 2x1, 3x1, 2x2, 3x2).

| Theorem | Statement |
|---|---|
| `apply_refines`, `bit_product_refines`, `fold_refines`, `batch_inv_refines` | The speedup returns the same result as the generic path: same output, same rejections, all inputs. |
| `dot_refines` | The same for n <= 2^33. A script operand is at most 1,000,000 bytes, so n <= 250,000. |
| `red_spec`, `red_wide_spec` | `red(x)` = x mod p for every `u64`; `red_wide(x)` = x mod p for every `u128`. |
| `mul_ok`, `mul_coeff` | Multiplication for all shapes and level pairs, also as an explicit coefficient formula. |
| `Modulus.inv_spec` | The base inverse is correct, and exists iff gcd(a, p) = 1. |

The arithmetic of the model wraps like the Rust code, so these theorems hold only because the lazy sums do not overflow; the bounds are proved on the way.

## Checks

- Axioms: all 54 listed theorems use only `propext`, `Classical.choice` and `Quot.sound`, the standard ones of Lean (`axioms.txt`). No `sorry`, no `native_decide`, no axioms of our own.
- Test vectors from the unmodified Rust code, evaluated on the Lean definitions: 44,840 for layer 2 and 37,754 for layer 1 (moduli from 2 to 256 bits, prime and composite, up to 3 levels, damaged inputs, and the #1195 code): 0 mismatches. Eleven deliberate errors put into the definitions were all detected.

## Not proved

- **The transcription.** That the Lean definitions say what the Rust code says rests on reading (line references are given) and on the vectors. Slice indices are unbounded naturals; in layer 2 bytes are represented as 32-bit words and some reused buffers as fresh ones. That each opcode is decode, then operation, then encode is read off the code, not a theorem.
- Splitting a vector into elements in the packed format (p = 2); covered by vectors only.
- Tower inverse (Gaussian elimination, both layers), base inverses of the generic path.
- num-bigint, the Rust compiler, opcode parsing and stack handling, prices and limits.
