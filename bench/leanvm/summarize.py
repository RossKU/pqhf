#!/usr/bin/env python3
"""Whole-verifier estimate for leanVM (model) from its verifier's counts and the measured parts.

Field operations (GF(2^64) and its cubic extension) are priced, not scripted: today's
generic prices for p = 2 (each GF(2) multiplication priced; OpFieldMul and per-element
OpFieldDot from bench/risc0/results/field-prices.txt where measured, otherwise the same
formulas from the opcodes' constants), and a binary fast path priced like KoalaBear^4 on
the 31-bit fast path (model). Keccak-f is the measured script (results/leanvm-parts.txt).
Units are script units; execution compute mass is units / 100; a block holds 500,000.
"""
import re
from collections import defaultdict
from pathlib import Path

here = Path(__file__).resolve().parent
res = here / "results"
BLOCK = 500_000

count = defaultdict(int)
for line in (res / "leanvm-counts.txt").read_text().splitlines():
    if line.startswith("COUNT"):
        phase, site, kind, c = [x.strip() for x in line[6:].split("|")]
        count[kind] += int(c)
parts = (res / "leanvm-parts.txt").read_text()
kf = {f: int(re.search(rf"level 0 .*? {f} units=.*?units_per_keccak_f=(\d+)", parts).group(1)) for f in ["Base", "Gather"]}
kf_alone = int(re.search(r"Keccak-f\[1600\] alone .*?units=(\d+)", parts).group(1))

# generic prices for p = 2 (opcodes' constants: 150 per GF(2) multiplication, 250 per element added,
# 2,900 per field opcode; per OpFieldDot element 10 + 44 * muls * 150 / 80)
K_MULS = 64 * 64 + 63 * 4  # x^64 = x^4 + x^3 + x + 1
E_MULS = K_MULS * (3 * 3 + 2 * 2)  # y^3 = y + 1
single = lambda muls: 150 * muls + 2900
elem = lambda muls: 10 + 44 * muls * 150 // 80
today_base = {"E*E": 8_481_526, "E^2": 8_481_526, "E*K": 8_481_526, "K*K": single(K_MULS), "K^2": single(K_MULS),
              "K inv": single(K_MULS), "E inv": 8_481_526, "E+E": 250 * 192 + 2900, "K+K": 250 * 64 + 2900}
today_vec = {"E*E": 4_663_336, "E^2": 4_663_336, "E*K": elem(3 * K_MULS), "K*K": elem(K_MULS), "K^2": elem(K_MULS),
             "K inv": single(K_MULS), "E inv": 8_481_526, "E+E": elem(192), "K+K": elem(64)}
# binary fast path (model): extension products like KoalaBear^4 on the fast path, GF(2^64) like KoalaBear
fast_base = {"E*E": 4918, "E^2": 4918, "E*K": 4918, "K*K": 2986, "K^2": 2986, "K inv": 2986, "E inv": 4918, "E+E": 3518, "K+K": 3056}
fast_vec = {"E*E": 235, "E^2": 235, "E*K": 168, "K*K": 138, "K^2": 138, "K inv": 2986, "E inv": 4918, "E+E": 168, "K+K": 138}


def total(prices, keccak):
    field = sum(count[k] * p for k, p in prices.items())
    return field, count["keccak-f"] * keccak


def fmt(u):
    return f"{u / 1e9:,.1f}G"


print("leanVM operation counts (whole verify_execution):", {k: count[k] for k in sorted(count)})
print(f"Keccak-f in script: {kf_alone:,} units alone; per permutation in a real opening (with unpacking): base {kf['Base']:,}, with OpGather {kf['Gather']:,}")
for label, pr, k in [("base opcodes, today's binary prices", today_base, kf["Base"]),
                     ("+ Dot, Gather, BitProduct, today's binary prices", today_vec, kf["Gather"]),
                     ("base opcodes, binary fast path (model)", fast_base, kf["Base"]),
                     ("+ Dot, Gather, BitProduct, binary fast path (model)", fast_vec, kf["Gather"])]:
    f, h = total(pr, k)
    t = f + h
    print(f"{label:52} total {fmt(t):>9} = {t / 100 / 1e6:,.1f}M mass, {t / 100 / BLOCK:,.0f} blocks; field {100 * f / t:.1f}%, Keccak {100 * h / t:.1f}%")
