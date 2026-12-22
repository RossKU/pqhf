# Field arithmetic against FLINT

Code behind [field-arithmetic-options.md](../../field-arithmetic-options.md). `oracle` compares `field.rs` with FLINT; `bench` times it beside the libraries.

Needs Rust 1.94 or later, Python 3, a C compiler, FLINT 3.6.0 with GMP and MPFR, and [RossKU/rusty-kaspa `stwo-receipt`](https://github.com/RossKU/rusty-kaspa/tree/stwo-receipt), whose measurement switch turns the 31-bit speedup off.

```
FLINT_PREFIX=/usr/local RK=/path/to/rusty-kaspa bench/field-lib/run.sh oracle
FLINT_PREFIX=/usr/local RK=/path/to/rusty-kaspa bench/field-lib/run.sh bench
```

Both paths are absolute. `FLINT_PREFIX` holds `include/flint` and `lib/libflint.a`; `GMP_LIB` adds a directory for GMP and MPFR. `SCALE` and `SEED` choose the oracle run.

| File | What |
| --- | --- |
| `results/oracle1.txt`, `oracle2.txt` | scale 1 seed 1, scale 4 seed 2 |
| `results/bench1.txt`, `bench2.txt` | two timing runs |
| `mkvariants.py`, `variant_*.rs`, `probe*.rs` | copy `field.rs` and exchange the big-prime base: `ml` malachite, `cb` and `fx` crypto-bigint |
| `shim.c` | the FLINT side |
| `repro/` | the FLINT 3.6.0 products modulo 23 |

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

FLINT 3.6.0, the newest release, also returns wrong products of long polynomials modulo 17, 19 and 23 ([fixed after the release](https://github.com/flintlib/flint/pull/2892); [example](repro/pr2892.c)). Fields like Stwo's are not affected.

## Speed

Medians of 15 on one aarch64 machine; ratios matter more than the values. QM31, from opcode bytes to opcode bytes:

| | Own, with the speedup | Own, without | FLINT |
| --- | ---: | ---: | ---: |
| product | 359 ns | 639 ns | 326 ns |
| Dot, 1,024 elements | 33.8 µs | 309 µs | 276 µs; 23.1 µs with its word-size dot and an own layer |
| (inverse) | (857 ns) | (5,559 ns) | (1,182 ns) |

256-bit prime, inside the opcode's tower code:

| | product | Dot, 1,024 elements | (inverse) |
| --- | ---: | ---: | ---: |
| `num-bigint` (now) | 619 ns | 959 µs | (74.6 µs) |
| `malachite` | 508 ns | 712 µs | (3.0 µs) |
| `crypto-bigint`, fixed width | 248 ns | 252 µs | (4.3 µs) |

Not measured: x86-64, wasm, and speed above 256 bits or over binary fields.

## Composite moduli

(With `OpFieldInv` there is one rule to settle: with a composite modulus the opcode can answer "no inverse" for an element that has one, for example p = 12, X² = 10, element 9 + 4X. Either the specification defines this exactly or composite moduli are rejected.)

NTL, PARI and Plonky3's field code were not examined.
