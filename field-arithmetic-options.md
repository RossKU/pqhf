# Field arithmetic for the generic field opcodes: own code, library, or both

[rusty-kaspa #1195](https://github.com/kaspanet/rusty-kaspa/pull/1195) lets a script define a prime and a tower of extensions; [saefstroem/rusty-kaspa#5](https://github.com/saefstroem/rusty-kaspa/pull/5) adds vector opcodes and a 31-bit speedup on top. This page compares what the arithmetic behind them could rest on. Own code is easy to ship and harder to review; a library is the reverse.

## A middle way

1. **Tower, byte rules and 31-bit speedup: own Rust code.** None of the libraries examined takes the opcode's tower definition as it is.
2. **Primes above 64 bits: `malachite` in place of `num-bigint`.** Consensus already uses it for MuHash. It accepts the same moduli, and a 256-bit inverse is about 25 times faster.
3. **[FLINT](https://flintlib.org): the reference in the tests**, outside the node.

## The code against FLINT

**856,641 comparisons over 3,156 fields, no mismatch.** The current code, with and without the speedup, against FLINT computing the same products by reduction modulo the defining polynomials. Fields: primes of 2 to 521 bits, the 31-bit towers of the repository's tests, binary fields up to degree 128, composite moduli. Operations: add, sub, mul, inverse, Dot, BatchInv, Fold, BitProduct, Reduce. The version over `malachite` agrees as well (91,897 comparisons). One error put into the speedup on purpose gave 2,764 mismatches.

This is agreement on samples, not a proof, and it does not replace a review.

**One rule to settle:** with a composite modulus the opcode can answer "no inverse" for an element that has one (p = 12, X² = 10, element 9 + 4X). Either the specification defines this exactly or composite moduli are rejected.

## Options

| | Prime at run time | Towers | Points for consensus |
| --- | --- | --- | --- |
| Own code | yes | yes | no assembly or CPU dispatch; about 1,350 lines without tests |
| `num-bigint` (now, above 64 bits) | yes | no | locked at 0.4.6; [0.4.7 had a division regression, fixed in 0.4.8](https://github.com/rust-num/num-bigint/blob/master/RELEASES.md) |
| `malachite` 0.9.2 | yes | no | already in consensus and in the wasm build; [LGPL-3.0-only](https://crates.io/crates/malachite-nz/0.9.2) |
| `crypto-bigint` 0.7.12 | odd only | no | [audited; the code has changed significantly since](https://github.com/RustCrypto/crypto-bigint); early 0.7 releases withdrawn for a [carry bug](https://github.com/RustCrypto/crypto-bigint/pull/1305); fastest of the three for 256-bit products |
| `ark-ff` 0.6 | none found | compile-time types | suits a fixed list of primes |
| `fiat-crypto` | [argument of the generator](https://github.com/mit-plv/fiat-crypto) | no | formally verified; suits a fixed list of primes |
| FLINT 3.6.0 | yes | one level; stacked levels need a basis change or an own layer | C with GMP and MPFR, LGPL v3 or later; errors abort the process by default; code paths [depend on the build](https://github.com/flintlib/flint/issues/2236) |

FLINT 3.6.0, the newest release, also returns wrong products of long polynomials modulo 17, 19 and 23 ([fixed after the release](https://github.com/flintlib/flint/pull/2892); [example](bench/field-lib/repro/pr2892.c)). Fields like Stwo's are not affected.

## Speed

Medians of 15 on one aarch64 machine; ratios matter more than the values. QM31, from opcode bytes to opcode bytes:

| | Own, with the speedup | Own, without | FLINT |
| --- | ---: | ---: | ---: |
| product | 359 ns | 639 ns | 326 ns |
| inverse | 857 ns | 5,559 ns | 1,182 ns |
| Dot, 1,024 elements | 33.8 µs | 309 µs | 276 µs; 23.1 µs with its word-size dot and an own layer |

256-bit prime, inside the opcode's tower code:

| | product | inverse | Dot, 1,024 elements |
| --- | ---: | ---: | ---: |
| `num-bigint` (now) | 619 ns | 74.6 µs | 959 µs |
| `malachite` | 508 ns | 3.0 µs | 712 µs |
| `crypto-bigint`, fixed width | 248 ns | 4.3 µs | 252 µs |

Not measured: x86-64, wasm, and speed above 256 bits or over binary fields.

## What would change in the opcodes

About 40 lines (the big-prime base). Prices of 31-bit fields stay; those above 64 bits need a new measurement, mainly the inverse.

Code, logs and how to rerun: [bench/field-lib/](bench/field-lib/README.md).
