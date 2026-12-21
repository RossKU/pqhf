#!/usr/bin/env python3
"""Whole-verifier estimate for SP1 (compressed proof) from the measured parts.

Reads results/sp1-parts.txt (the Kaspa test) and results/sp1-counts.txt (SP1's verifier
with counters) and multiplies each part by its count. Operations in phases with no
script are priced at single-opcode units in the base column and at OpFieldDot element
units in the vector column (model). Units are script units; execution compute mass is
units / 100; a block holds 500,000 compute mass.
"""
import re
from pathlib import Path

here = Path(__file__).resolve().parent
res = here / "results"
parts = (res / "sp1-parts.txt").read_text().splitlines()
counts = (res / "sp1-counts.txt").read_text().splitlines()
BLOCK = 500_000
KINDS = ["F*F", "F+F", "F inv", "EF*EF", "EF*F", "EF+EF", "EF+F", "EF inv", "poseidon2"]

phase = {}
for line in counts[2:]:
    cols = line.split()
    if len(cols) >= 10 and cols[-9].isdigit():
        phase[" ".join(cols[:-9])] = dict(zip(KINDS, map(int, cols[-9:])))
total = phase.pop("total")
perms = total["poseidon2"]
# phases whose field work a script covers (the Merkle phases are Poseidon2 only)
SCRIPTED = {"basefold: folds", "basefold: batched input openings"}


def rows():
    for line in parts:
        m = re.match(r"(.{34}) (\w+)\s+(\w+)\s+units=\s*(\d+).*?count=\s*(\d+)", line)
        if m:
            yield m.group(1).strip(), m.group(2), m.group(3), int(m.group(4)), int(m.group(5)), line


def per_perm(form):
    for part, _, fm, _, _, line in rows():
        if part.startswith("Poseidon2") and fm == form:
            return int(re.search(r"units_per_permutation=(\d+)", line).group(1))
    raise KeyError(form)


def prices(mode):
    out = {}
    for line in parts:
        m = re.match(r"(single op|dot element) (.+?)\s+(\w+) units=(\d+)", line)
        if m and m.group(3) == mode:
            out[(m.group(1), m.group(2).strip())] = int(m.group(4))
    return out


def field_parts(mode, form):
    return {p: (u, c) for p, md, fm, u, c, _ in rows() if md == mode and fm == form}


def unscripted(mode, vector):
    pr = prices(mode)
    s = lambda k: pr[("single op", k)]
    d = lambda k: pr[("dot element", k)]
    if vector:
        price = {"F*F": d("base*base"), "F+F": d("base*base"), "F inv": d("base*base"), "EF*EF": d("ext*ext"),
                 "EF*F": d("ext*base"), "EF+EF": d("ext*base"), "EF+F": d("ext*base"), "EF inv": d("ext*ext")}
    else:
        price = {"F*F": s("mul base"), "F+F": s("add base"), "F inv": s("mul base"), "EF*EF": s("mul ext*ext"),
                 "EF*F": s("mul ext*base"), "EF+EF": s("add ext"), "EF+F": s("add ext"), "EF inv": s("mul ext*ext")}
    out = {}
    for name, c in phase.items():
        if name in SCRIPTED:
            continue
        if name == "jagged: sumcheck":
            # the sumcheck itself is scripted; what is left is the prefix sums' monotonicity check
            c = {k: (0 if k.startswith("EF") else v) for k, v in c.items()}
        u = sum(c[k] * price[k] for k in price)
        if u:
            out[name] = u
    return out


def fmt(u):
    return f"{u / 1e6:,.1f}M"


def mass(u):
    return f"{u / 100 / 1e6:,.1f}M mass, {u / 100 / BLOCK:,.0f} blocks"


print("Per part (units; Deg4 = SP1's degree-4 field, generic path; Tower = 2x2 re-encoding, 31-bit fast path)")
print(f"{'part':36} {'count':>6} {'base Deg4':>12} {'vector Deg4':>12} {'base Tower':>12} {'vector Tower':>12}")
print(f"{'Poseidon2 permutation (base field)':36} {perms:>6} {per_perm('Base'):>12,} {per_perm('Vector'):>12,} {per_perm('Base'):>12,} {per_perm('Vector'):>12,}")
fb, fv, tb, tv = (field_parts(m, f) for m, f in [("Deg4", "base"), ("Deg4", "vector"), ("Tower", "base"), ("Tower", "vector")])
for k in fb:
    print(f"{k:36} {fb[k][1]:>6} {fb[k][0]:>12,} {fv[k][0]:>12,} {tb[k][0]:>12,} {tv[k][0]:>12,}")
print()
print("Unscripted phases (model: single ops in base, OpFieldDot elements in vector)")
ub, uv, ubt, uvt = unscripted("Deg4", False), unscripted("Deg4", True), unscripted("Tower", False), unscripted("Tower", True)
for k in ub:
    print(f"{k:36} {fmt(ub[k]):>12} {fmt(uv[k]):>12} {fmt(ubt[k]):>12} {fmt(uvt[k]):>12}")
print()
print("Whole verifier")
for label, mode, form, un in [("base opcodes, Deg4", "Deg4", "base", ub), ("+ Dot, Gather, BitProduct, Deg4", "Deg4", "vector", uv),
                              ("base opcodes, 2x2 re-encoding", "Tower", "base", ubt), ("+ Dot, Gather, BitProduct, 2x2 re-encoding", "Tower", "vector", uvt)]:
    p2 = perms * per_perm("Base" if form == "base" else "Vector")
    f = sum(u * c for u, c in field_parts(mode, form).values())
    rest = sum(un.values())
    t = p2 + f + rest
    print(f"{label:44} total {fmt(t):>11} = {mass(t)}; Poseidon2 {100 * p2 / t:.1f}%, scripted field parts {f / 100 / 1e6:,.1f}M mass, unscripted {rest / 100 / 1e6:,.1f}M mass (model)")
print()
print(f"Without one opcode (Poseidon2, measured on one opening; x {perms:,} permutations)")
base = per_perm("Vector")
for form in ["NoDot", "NoBitProduct"]:
    u = per_perm(form)
    print(f"{form:14} {u:>11,} per permutation, +{u - base:,} (+{(u - base) * perms / 1e6:,.1f}M units, +{(u - base) * perms / 100 / 1e6:,.1f}M mass)")
print("NoGather        OpGather has no use in this Poseidon2 (x^3 S-box): +0")
