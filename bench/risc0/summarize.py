#!/usr/bin/env python3
"""Whole-verifier estimate for RISC Zero from the measured parts.

Reads results/risc0-parts.txt (written by the Kaspa test) and multiplies each part by
its count in RISC Zero's verifier (results/risc0-counts.txt). Prints the tables used
in opcode-generality-benchmark.md. Units are script units; execution compute mass is
units / 100; a block holds 500,000 compute mass.
"""
import re
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
res = here / "results"
parts = (res / "risc0-parts.txt").read_text().splitlines()

PERMUTATIONS = 5693  # Poseidon2 permutations in one verification (risc0-counts.txt)
BLOCK = 500_000


def rows():
    for line in parts:
        m = re.match(r"(.{30}) (\w+)\s+(\w+)\s+units=\s*(\d+).*?count=\s*(\d+)", line)
        if m:
            yield m.group(1).strip(), m.group(2), m.group(3), int(m.group(4)), int(m.group(5)), line


def per_perm(mode, form):
    for part, md, fm, units, _, line in rows():
        if part == "Poseidon2 opening, tree 2" and md == mode and fm == form:
            return int(re.search(r"units_per_permutation=(\d+)", line).group(1))
    raise KeyError((mode, form))


def single(mode):
    out = {}
    for line in parts:
        m = re.match(r"single op (.+?)\s+(\w+) units=(\d+)", line)
        if m and m.group(2) == mode:
            out[m.group(1).strip()] = int(m.group(3))
    return out


def field_parts(mode, form):
    out = {}
    for part, md, fm, units, count, _ in rows():
        if md == mode and fm == form and not part.startswith("Poseidon2"):
            out[part] = (units, count)
    return out


def rest(mode):
    # Parts not scripted, priced at single-op units (same in both forms):
    # check polynomial at z (34 mul + 39 for the powers, 17 add), combo_u mixing
    # (838 mul, 659 add), transcript additions (96 base adds, as ext adds: upper bound).
    s = single(mode)
    return (34 + 39 + 838) * s["mul ext*ext"] + (17 + 659 + 96) * s["add ext"]


def total(mode, form, p2_mode="Base"):
    p2 = PERMUTATIONS * per_perm(p2_mode, "Base" if form == "base" else "Vector")
    f = sum(u * c for u, c in field_parts(mode, form).values())
    return p2, f, rest(mode)


def fmt(u):
    return f"{u / 1e6:,.1f}M"


def mass(u):
    return f"{u / 100 / 1e6:,.1f}M mass, {u / 100 / BLOCK:,.0f} blocks"


print("Per part (units; Deg4 = RISC Zero's degree-4 field, generic path; Tower = 2x2 re-encoding, 31-bit fast path)")
print(f"{'part':32} {'count':>5} {'base Deg4':>12} {'vector Deg4':>12} {'base Tower':>12} {'vector Tower':>12}")
print(f"{'Poseidon2 permutation':32} {PERMUTATIONS:>5} {per_perm('Base', 'Base'):>12,} {per_perm('Base', 'Vector'):>12,} {per_perm('Tower', 'Base'):>12,} {per_perm('Tower', 'Vector'):>12,}")
fb, fv, tb, tv = (field_parts(m, f) for m, f in [("Deg4", "base"), ("Deg4", "vector"), ("Tower", "base"), ("Tower", "vector")])
for k in fb:
    print(f"{k:32} {fb[k][1]:>5} {fb[k][0]:>12,} {fv[k][0]:>12,} {tb[k][0]:>12,} {tv[k][0]:>12,}")
print()
print("Whole verifier")
for label, mode, form in [
    ("base opcodes, Deg4 (path taken)", "Deg4", "base"),
    ("+ Dot, Gather, BitProduct, Deg4 (path taken)", "Deg4", "vector"),
    ("base opcodes, 2x2 re-encoding", "Tower", "base"),
    ("+ Dot, Gather, BitProduct, 2x2 re-encoding", "Tower", "vector"),
]:
    p2, f, r = total(mode, form, "Tower" if (mode == "Tower" and form == "base") else "Base")
    t = p2 + f + r
    print(f"{label:46} total {fmt(t):>12} = {mass(t)}; Poseidon2 {100 * p2 / t:.1f}%, field parts {fmt(f)}, not scripted {fmt(r)} (model)")
print()
print("Without one opcode (Poseidon2, measured on one opening; x 5,693 permutations)")
v = per_perm("Base", "Vector")
for form in ["NoDot", "NoBitProduct", "NoGather"]:
    w = per_perm("Base", form)
    print(f"{form:14} {w:>12,} per permutation, +{w - v:,} (+{fmt(PERMUTATIONS * (w - v))} units, +{(PERMUTATIONS * (w - v)) / 100 / 1e6:,.1f}M mass)")
if len(sys.argv) > 1:
    pass
