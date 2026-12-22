# Field arithmetic: own code or a library?

For the field opcodes of [rusty-kaspa #1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) and [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5), without native inversion.

**A middle way: own Rust code in the node, [FLINT](https://flintlib.org) as the reference in the tests.**

- **An own layer stays either way.** No library examined takes the opcode's tower definition as it is.
- **The code agrees with FLINT:** 856,641 comparisons over 3,156 fields, no mismatch.
- **Speed is in the same range:** a Stwo-field Dot of 1,024 elements takes 34 µs, against 23 to 276 µs with FLINT, depending on how it is used.
- **FLINT inside the node** would bring C dependencies, code paths that depend on the build, and errors that abort the process.
- **Primes above 64 bits** can stay on `num-bigint`; `crypto-bigint` is faster, for odd moduli only. (If `OpFieldInv` stays: `malachite`, already used for MuHash.)

Limits: agreement on samples is not a proof, no outside audit of the code is known, and speed was measured on one machine. NTL, PARI and Plonky3's field code were not examined.

All options, figures and how to rerun: [bench/field-lib/](bench/field-lib/README.md).
