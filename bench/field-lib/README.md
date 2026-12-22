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
