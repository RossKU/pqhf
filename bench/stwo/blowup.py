#!/usr/bin/env python3
"""Stwo's 128.1-bit proof at lower blowups: does it still fit one transaction? (model)

Queries: the fewest for 128 proven bits of the chain by ../../soundness.py, with the 128.1-bit
row's layers (final layer 2^20 rows, M31^6, query PoW 47 or less, 8 bits before batching; the
inner layer unchanged).
Size and compute: calibrated on the measured rows of stwo-one-transaction.md.
- QM31, blowup 128: 15 queries 148,032 bytes / 292,202 compute; 21 queries 190,798 / 373,668:
  7,128 bytes and 6,450 execution mass per query, 41,112 bytes and 47,420 mass fixed.
- M31^6, 24 queries: 240,841 bytes, 482,911 compute (242,070 execution). Taken as 45,000 bytes
  and 62,000 mass fixed (QM31's, a little larger), so 8,160 bytes and 7,500 mass per query.
- A lower blowup shortens each of about 9 Merkle paths by one 32-byte sibling per halving.
Limits: compute 500,000 (execution plus 1 per byte), transient 1,000,000 (4 per byte).
"""
import importlib.util
import sys
from pathlib import Path

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("s", Path(__file__).resolve().parents[2] / "soundness.py")
S = importlib.util.module_from_spec(spec)
spec.loader.exec_module(S)

inner = S.proven(S.layer(18, 5, 47, 30, 0, S.M31_6, e=6, rule="m31_6"))[0]
print(f"{'blowup':>6} {'query PoW':>9} {'queries':>7} {'bits':>6} {'bytes':>8} {'compute':>8} {'transient':>9}  fits")
for zq in (47, 30, 20):
    for b in range(2, 8):
        q = 1
        while S.union([inner, S.proven(S.layer(20, b, q, zq, 0, S.M31_6, e=6, rule="m31_6", batch=8))[0]]) < 128.05:
            q += 1
        bits = S.union([inner, S.proven(S.layer(20, b, q, zq, 0, S.M31_6, e=6, rule="m31_6", batch=8))[0]])
        by = 45_000 + q * (8_160 - 9 * 32 * (7 - b))
        ex = 62_000 + q * 7_500
        ok = ex + by <= 500_000 and 4 * by <= 1_000_000
        print(f"{2**b:>6} {zq:>9} {q:>7} {bits:>6.2f} {by:>8,} {ex + by:>8,} {4 * by:>9,}  {'yes' if ok else 'no'}")
    print()
