#!/usr/bin/env python3
"""Whole-verifier estimate for Flock (model) from its verifier's own counters.

GF(2^128) products are priced at today's generic prices for p = 2 (measured in
bench/risc0/results/field-prices.txt) and at a binary fast path priced like KoalaBear^4 on
the 31-bit fast path (model). Inversions are a witness and one product. Additions are not
counted by Flock's counters (an OpFieldAdd costs 34,900 units; inside OpFieldDot they cost
nothing extra), so the base column is a lower bound. Hashing is priced at the native
opcodes: OpSHA256 at 1 unit per byte plus the pushed digest, a Merkle node as one
OpSHA256 of 64 bytes and an OpCat; the BLAKE3 transcript at 1 unit per byte over the
proof (an upper bound for what it absorbs) and its squeezed bytes.
"""
import re
from pathlib import Path

here = Path(__file__).resolve().parent
res = here / "results"
BLOCK = 500_000
lines = (res / "flock-counts.txt").read_text().splitlines()
head = lines[0]
proof_bytes = int(re.search(r"proof (\d+) bytes", head).group(1))
tot = [0] * 8
for line in lines[2:]:
    cols = line.split()
    nums = [int(x) for x in cols[-8:]]
    tot = [a + b for a, b in zip(tot, nums)]
muls, invs, leaf_calls, leaf_compr, pair_calls, squeezes, sq_bytes, pow_ = tot
hashing = leaf_compr * 64 + leaf_calls * 32 + pair_calls * (64 + 64 + 32) + proof_bytes + sq_bytes + pow_ * 72
print(f"Flock verify: {muls:,} GF(2^128) products, {invs} inversions, {leaf_calls} SHA-256 leaves ({leaf_compr} compressions), {pair_calls} SHA-256 nodes, {squeezes} transcript squeezes ({sq_bytes:,} bytes), {pow_} PoW checks; proof {proof_bytes:,} bytes")
print(f"hashing at native opcode prices (model): {hashing / 1e6:,.2f}M units")
for label, mul in [("base opcodes, today's prices", 2_536_718), ("+ Dot, Gather, BitProduct, today's prices", 1_393_665),
                   ("base opcodes, binary fast path (model)", 4918), ("+ Dot, Gather, BitProduct, binary fast path (model)", 235)]:
    single = 2_536_718 if "today" in label else 4918
    f = muls * mul + invs * single
    t = f + hashing
    print(f"{label:52} total {t / 1e9:,.2f}G = {t / 100 / 1e6:,.2f}M mass, {t / 100 / BLOCK:,.1f} blocks; field {100 * f / t:.1f}%")
