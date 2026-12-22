# Field arithmetic: own code or a library?

For the field opcodes of [rusty-kaspa #1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) and [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5), without native inversion.

**The author leans towards saefstroem's approach: [own code for the extension tower](https://t.me/kasparnd/17190), with [FLINT as a test oracle](https://t.me/kasparnd/17196).**

| | Any prime at run time | Extension towers | Dot, 1,024 Stwo-field elements | In the node |
| --- | --- | --- | --- | --- |
| **Own Rust code** | yes | yes | **34 µs** (309 µs without the 31-bit speedup) | no new dependency; own code to review |
| FLINT | yes | one level; an own layer for the rest | 276 µs (23 µs with an own layer) | C, GMP and MPFR; code paths depend on the build; errors abort the process |
| `crypto-bigint` | odd only | no: own layer | not measured | Rust; faster than today's `num-bigint` above 64 bits |
| `malachite` | yes | no: own layer | not measured | Rust; already used for MuHash |
| `ark-ff`, `fiat-crypto` | not found | `ark-ff` only, fixed at compile time | not measured | suit a fixed list of primes |

- **Every library still needs an own layer** for the opcode's towers and byte rules, so own code has to be reviewed either way.
- **Own code against FLINT: 856,641 comparisons over 3,156 fields, no mismatch.**
- **[Proved in Lean](bench/lean-field/REPORT.md), for a transcription of the Rust code:** add, sub and mul of #1195 are correct for any modulus and any tower (above 64 bits given a correct `num-bigint`), and the 31-bit speedup returns the same results as the generic code.

This is a prototype; corrections are welcome.

Details and how to rerun: [bench/field-lib/](bench/field-lib/README.md).
