# Machine-checked field arithmetic for the field opcodes

Lean 4 proofs about `crypto/txscript/src/field.rs` and `field/word.rs` of
[this branch](https://github.com/RossKU/rusty-kaspa/tree/stwo-receipt).
See `REPORT.md` for what is proved and what is not.

## Check it

1. Install [elan](https://github.com/leanprover/elan). `lean-toolchain` pins Lean 4.37.1. No Mathlib, no other dependency.
2. `lake build` checks all proofs (about 2 minutes).
3. `lake env lean Axioms.lean` prints the axioms behind every main theorem; compare with `axioms.txt`.
4. `sh vectors/gen.sh PATH/crypto/txscript/src [FIELD_1195]` writes test vectors from the Rust code; the
   optional second argument is `field.rs` of rusty-kaspa #1195 at commit `68f1444b`. The script copies the
   Rust files unchanged and appends a module that prints vectors.
5. `lake env lean --run Check.lean vectors.txt` and the same with `vectors_generic.txt`
   evaluate the Lean definitions on them.

## Where to look

What a reviewer has to read are the definitions and the theorem statements; Lean checks the rest.

| File | Content |
|---|---|
| `WordField/Generic/Defs.lean`, `VecDefs.lean`, `BytesDefs.lean` | transcription of `field.rs`, with line references (`F:`) |
| `WordField/Defs.lean` | transcription of `word.rs`, with line references (`W:`) |
| `WordField/Generic/Mul.lean` | the quotient ring of a tower (`Tower.lev`), `mul_into_ok` |
| `WordField/Generic/Base.lean` | base fields: `smallP_ok`, `small1195_ok`, `bigP_ok` |
| `WordField/Generic/Elem.lean`, `Vec.lean` | `apply_spec`, `dot_spec`, `bit_product_spec`, `fold_spec`, `batch_inv_spec` |
| `WordField/Generic/Bytes.lean` | byte format, `Tower::new` |
| `WordField/Refine.lean` | `recognize`, and the theorems `*_refines`: speedup = generic path |
| other files in `WordField/` | the speedup on its own, including the bounds of the lazy sums |

Rust files used (SHA-256): `field.rs` `2b56a261e457d6dc...`, `field/word.rs` `cd1cc5196adfa9a2...`.
