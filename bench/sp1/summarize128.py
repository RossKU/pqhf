#!/usr/bin/env python3
"""SP1 at its native parameters (measured parts x counts) and at 128 proven bits (model).

Native: the compressed proof as SP1 makes it (recursion FRI config: blowup 4, 124 queries,
16-bit PoW, KoalaBear^4). 128 proven bits: the parameters soundness_sp1.py finds with the
rule of pqhf's soundness.py (Johnson regime, ethSTARK grinding, union bound over the chain)
and KoalaBear^6 as a 2x3 tower: blowup 4 and 117 queries (main), blowup 16 and 59 queries
(cheaper to verify); SP1's own unique-decoding rule (166 queries) is kept as a note.
SP1 cannot prove at that strength (its recursion circuits fix the field and the query
count), so the 128-bit column takes the parts measured on the native proof and scales the
counts: a model. Units are script units; execution compute mass is units / 100; a block
holds 500,000 compute mass and 1,000,000 transient mass (4 per transaction byte).
"""
import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import soundness_sp1 as SS  # noqa: E402

here = Path(__file__).resolve().parent
res = here / "results"
BLOCK, TBLOCK = 500_000, 1_000_000
KINDS = ["F*F", "F+F", "F inv", "EF*EF", "EF*F", "EF+EF", "EF+F", "EF inv", "poseidon2"]
P = 2130706433

# ---------------------------------------------------------------- inputs
phase = {}
for line in (res / "sp1-counts.txt").read_text().splitlines()[2:]:
    cols = line.split()
    if len(cols) >= 10 and cols[-9].isdigit():
        phase[" ".join(cols[:-9])] = dict(zip(KINDS, map(int, cols[-9:])))
total = phase.pop("total")
parts = (res / "sp1-parts.txt").read_text().splitlines()
fields = (res / "sp1-field-prices.txt").read_text().splitlines()
proof_bytes = int(re.search(r"\((\d+) bytes\)", (res / "sp1-counts.txt").read_text()).group(1))


def part(name, mode, form):
    for line in parts:
        m = re.match(r"(.{34}) (\w+)\s+(\S+)\s+units=\s*(\d+)", line)
        if m and m.group(1).strip() == name and m.group(2) == mode and m.group(3) == form:
            return int(m.group(4))
    raise KeyError((name, mode, form))


def perm(form):
    for line in parts:
        if line.startswith("Poseidon2") and re.search(rf"\s{form}\s+units=", line):
            return int(re.search(r"units_per_permutation=(\d+)", line).group(1))
    raise KeyError(form)


def field(prefix):
    for line in fields:
        if line.startswith("FIELD " + prefix):
            return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)(?=\s|$)", line)}
    raise KeyError(prefix)


def prices(mode):
    out = {}
    for line in parts:
        m = re.match(r"(single op|dot element) (.+?)\s+(\w+) units=(\d+)", line)
        if m and m.group(3) == mode:
            out[(m.group(1), m.group(2).strip())] = int(m.group(4))
    return out


# per-field price tables: (single ops, Dot elements); base-field prices are the same in all
# KoalaBear fields with the generic code
def table(f, base):
    return {"mul": f["mul_ext_ext"], "mulb": f["mul_ext_base"], "add": f["add_ext"], "dot": f["dot_ext_ext"],
            "dotb": f["dot_ext_base"], "fmul": base[("single op", "mul base")], "fadd": base[("single op", "add base")],
            "fdot": base[("dot element", "base*base")]}


deg4 = table(field("KoalaBear^4, x^4 = 3"), prices("Deg4"))
tow4 = table(field("KoalaBear^4 as 2x2"), prices("Tower"))
deg6 = table(field("KoalaBear^6 as 2x3"), prices("Deg4"))
# a 2x3 fast-path shape (not in the opcodes): the 2x2 prices plus the 31-bit kernels' per-base-
# multiplication prices for the extra multiplications (55 against 25; extension x base 6 against 4)
fast6 = dict(tow4)
fast6.update(mul=tow4["mul"] + 80 * 30, mulb=tow4["mulb"] + 80 * 30, add=tow4["add"] + 2 * 150,
             dot=tow4["dot"] + 2 * 30, dotb=tow4["dotb"] + 2 * 2)

# ---------------------------------------------------------------- 128 proven bits: parameters
LOG_BLOWUP, POW = 2, 16
rho = 2.0 ** -LOG_BLOWUP
per_query_bits = -math.log2(0.5 + rho / 2)          # SP1's unique-decoding rule
q_native = math.ceil((100 - POW) / per_query_bits)   # SP1_TARGET_BITS_OF_SECURITY = 100
q_ud = math.ceil((128 - POW) / per_query_bits)
assert q_native == 124
native_bits = SS.chain(2, 124, POW, 4)[0]
q128 = SS.queries_for(128.0, 2, POW, 6)              # main: SP1's blowup 4
q128_b16 = SS.queries_for(128.0, 4, POW, 6)          # blowup 16
LOG_N = 22                                           # codeword length 2^22 (2^20 rows, blowup 4)
FOLDS = 20


def field_rounds_bits(log_f):
    # field-dependent rounds (model): Basefold's batching and 20 folds in the unique-decoding
    # regime, about n / |F| each, and LogUp's grand sum over 2^25 terms
    return min(log_f - LOG_N - math.log2(FOLDS + 1), log_f - 25)


bits4 = 4 * math.log2(P)
bits6 = 6 * math.log2(P)

# ---------------------------------------------------------------- 128 proven bits: counts (model)
merkle = phase["basefold: Merkle, input openings"]["poseidon2"] + phase["basefold: Merkle, fold openings"]["poseidon2"]
fixed = total["poseidon2"] - merkle
per_query4 = merkle / q_native                          # 56 input-opening + 250 fold-opening permutations
# degree 6: a fold leaf holds 12 base elements, two sponge blocks instead of one; each more bit
# of blowup deepens the two input trees and the 20 fold trees by one level
def per_query6(b):
    return per_query4 + FOLDS + (2 + FOLDS) * (b - LOG_BLOWUP)


EF_PHASES = ["LogUp GKR", "zerocheck", "jagged: column claims", "jagged: sumcheck", "jagged: jagged evaluation",
             "stacked: batch evaluations", "basefold: sumcheck and challenges"]
fixed_ef = sum(phase[p]["poseidon2"] for p in EF_PHASES)
def fixed6(q):
    # extension elements absorbed as 6 words instead of 4; query samples, 8 per permutation
    return fixed - fixed_ef + 1.5 * fixed_ef + (q - q_native) / 8


def perm_count(q, b):
    return round(fixed6(q) + per_query6(b) * q)


perms128 = perm_count(q128, 2)

# proof bytes: per query, the input openings (86 values and two 22-level paths) and the fold
# openings (two extension values and a path per round); the rest scales with the extension degree
per_query_bytes4 = 86 * 4 + 2 * 22 * 32 + sum(8 * 4 + d * 32 for d in range(2, 22))
rest_bytes = proof_bytes - q_native * per_query_bytes4


def proof_bytes6(q, b):
    per = per_query_bytes4 + FOLDS * 4 * 4 + (2 + FOLDS) * 32 * (b - LOG_BLOWUP)
    return q * per + 1.5 * rest_bytes


bytes128 = proof_bytes6(q128, 2)


# ---------------------------------------------------------------- totals
def unscripted(pr, vector):
    if vector:
        price = {"F*F": pr["fdot"], "F+F": pr["fdot"], "F inv": pr["fdot"], "EF*EF": pr["dot"], "EF*F": pr["dotb"],
                 "EF+EF": pr["dotb"], "EF+F": pr["dotb"], "EF inv": pr["dot"]}
    else:
        price = {"F*F": pr["fmul"], "F+F": pr["fadd"], "F inv": pr["fmul"], "EF*EF": pr["mul"], "EF*F": pr["mulb"],
                 "EF+EF": pr["add"], "EF+F": pr["add"], "EF inv": pr["mul"]}
    u = 0
    for name, c in phase.items():
        if name in ("basefold: folds", "basefold: batched input openings"):
            continue
        if name == "jagged: sumcheck":
            c = {k: (0 if k.startswith("EF") else v) for k, v in c.items()}
        u += sum(c[k] * price[k] for k in price)
    return u


def scripted(mode, form, pr, q):
    """The scripted field parts, scaled from the measured field to the price table `pr` by the
    ratio of their dominant operation's price (model when pr is not the measured field)."""
    meas = deg4 if mode == "Deg4" else tow4
    key, keyb = ("dot", "dotb") if form != "base" else ("mul", "mulb")
    fold = part("Basefold folds, per query", mode, form) * pr[key] / meas[key]
    batch = part("batched input openings, per query", mode, "vector" if form != "base" else "base") * pr[keyb] / meas[keyb]
    sc = part("jagged sumcheck (once)", mode, "vector" if form != "base" else "base") * pr[key] / meas[key]
    return q * (fold + batch) + sc


def whole(perms, perm_units, mode, form, pr, q):
    p2 = perms * perm_units
    f = scripted(mode, form, pr, q)
    un = unscripted(pr, form != "base")
    return p2, f, un


def m(u):
    return u / 100


def blocks(u):
    return m(u) / BLOCK


print(f"Shared rule (soundness_sp1.py: Johnson regime, chain of 3): native proof {native_bits:.1f} proven bits; "
      f"128 bits with KoalaBear^6 and {POW}-bit PoW: {q128} queries at blowup 4, {q128_b16} at blowup 16")
print(f"SP1's own rule (unique decoding, blowup 4, {POW}-bit PoW): {per_query_bits:.3f} bits per query; "
      f"100 bits -> {q_native} queries (as built), 128 bits -> {q_ud} queries")
print(f"field-dependent rounds, unique-decoding bound (model): KoalaBear^4 ({bits4:.1f} bits) -> {field_rounds_bits(bits4):.1f} bits; "
      f"KoalaBear^6 ({bits6:.1f} bits) -> {field_rounds_bits(bits6):.1f} bits")
print(f"Poseidon2 permutations: native {total['poseidon2']:,} ({merkle:,} in Merkle openings, {per_query4:.1f} per query); "
      f"128 bits {perms128:,} at blowup 4 ({per_query6(2):.1f} per query x {q128} + {fixed6(q128):,.0f}), "
      f"{perm_count(q128_b16, 4):,} at blowup 16, {perm_count(q_ud, 2):,} with the unique-decoding rule (model)")
for label, q, b in [("blowup 4", q128, 2), ("blowup 16", q128_b16, 4), ("unique decoding", q_ud, 2)]:
    pb = proof_bytes6(q, b)
    print(f"proof bytes at 128 bits, {label}: about {pb:,.0f} (model) = {4 * pb / TBLOCK:.1f} blocks of transient mass")
print(f"proof bytes native: {proof_bytes:,}")
print()
rows = [
    ("native, base opcodes", total["poseidon2"], perm("Base"), "Deg4", "base", deg4, q_native),
    ("native, + Dot, Gather, BitProduct", total["poseidon2"], perm("Vector"), "Deg4", "vector", deg4, q_native),
    ("native, + three, 2x2 encoding (31-bit fast path)", total["poseidon2"], perm("Vector"), "Tower", "vector", tow4, q_native),
    ("128 bits, base opcodes (KoalaBear^6 2x3)", perms128, perm("Base"), "Deg4", "base", deg6, q128),
    ("128 bits, + Dot, Gather, BitProduct", perms128, perm("Vector"), "Deg4", "vector", deg6, q128),
    ("128 bits, + three, a 2x3 fast-path shape (model)", perms128, perm("Vector"), "Tower", "vector", fast6, q128),
    ("128 bits, blowup 16, base opcodes", perm_count(q128_b16, 4), perm("Base"), "Deg4", "base", deg6, q128_b16),
    ("128 bits, blowup 16, + three", perm_count(q128_b16, 4), perm("Vector"), "Deg4", "vector", deg6, q128_b16),
    ("128 bits, unique-decoding rule, base opcodes", perm_count(q_ud, 2), perm("Base"), "Deg4", "base", deg6, q_ud),
    ("128 bits, unique-decoding rule, + three", perm_count(q_ud, 2), perm("Vector"), "Deg4", "vector", deg6, q_ud),
]
res_rows = {}
for label, perms, pu, mode, form, pr, q in rows:
    p2, f, un = whole(perms, pu, mode, form, pr, q)
    t = p2 + f + un
    res_rows[label] = (p2, f, un, t)
    print(f"{label:50} {m(t) / 1e6:>9,.1f}M mass ({blocks(t):>6,.0f} blocks); Poseidon2 {100 * p2 / t:.2f}%, "
          f"field parts {m(f + un) / 1e6:.2f}M (scripted {m(f) / 1e6:.2f}M, unscripted {m(un) / 1e6:.2f}M)")
print()

# ---------------------------------------------------------------- what each opcode saves at 128 bits
v = res_rows["128 bits, + Dot, Gather, BitProduct"]
print("Saved by each opcode at 128 proven bits (Poseidon2 measured per permutation x modelled count; field parts model)")
for form in ["NoDot", "NoBitProduct"]:
    d = (perm(form) - perm("Vector")) * perms128
    print(f"  {form:14} +{m(d) / 1e6:,.1f}M mass")
fold_vec = part("Basefold folds, per query", "Deg4", "vector")
fold_op = part("Basefold folds, per query", "Deg4", "OpFieldFold")
fold_vec_t = part("Basefold folds, per query", "Tower", "vector")
fold_op_t = part("Basefold folds, per query", "Tower", "OpFieldFold")
print(f"  OpFieldFold    per query {fold_op:,} with it against {fold_vec:,} without (Deg4), {fold_op_t:,} against {fold_vec_t:,} (2x2); "
      f"x {q128} queries: {m((fold_op - fold_vec) * q128) / 1e6:+.2f}M mass (Deg4), {m((fold_op_t - fold_vec_t) * q128) / 1e6:+.2f}M (2x2)")
inv = total["EF inv"] - phase["basefold: folds"]["EF inv"]
print(f"  OpFieldBatchInv {inv} extension inversions outside the folds (LogUp GKR); one OpFieldBatchInv instead of a witness and "
      f"an OpFieldMul each saves at most {m(inv * deg6['mul']) / 1e6:.3f}M mass (model)")
fast_gain = res_rows["128 bits, + Dot, Gather, BitProduct"][3] - res_rows["128 bits, + three, a 2x3 fast-path shape (model)"][3]
nat_gain = res_rows["native, + Dot, Gather, BitProduct"][3] - res_rows["native, + three, 2x2 encoding (31-bit fast path)"][3]
print(f"  31-bit speedup native (2x2 encoding, measured parts): -{m(nat_gain) / 1e6:.2f}M mass; "
      f"128 bits: no KoalaBear degree-6 fast-path shape (0); a 2x3 shape would save {m(fast_gain) / 1e6:.2f}M (model)")
p2b = perms128 * perm("Base")
print(f"  Poseidon2 part at 128 bits: base {m(p2b) / 1e6:,.0f}M mass, with the three {m(v[0]) / 1e6:,.1f}M ({100 * v[0] / v[3]:.2f}% of the verifier)")
print(f"  fits one transaction (500,000 compute, 1,000,000 transient)? no: {m(v[3]) / BLOCK:,.0f}x the compute limit, "
      f"{4 * bytes128 / TBLOCK:.1f}x the transient limit for the proof bytes alone")

# ---------------------------------------------------------------- 128 proven bits by blowup (model)
print()
print("128 proven bits by blowup (KoalaBear^6, 16-bit PoW, the shared rule; model)")
print(f"{'blowup':>7} {'queries':>8} {'bits':>7} {'Poseidon2':>10} {'base opcodes':>24} {'+ the three':>22} {'proof bytes':>12} {'transient':>10} {'LDE vs blowup 4':>16}")
for b in range(2, 8):
    q = SS.queries_for(128.0, b, POW, 6)
    bits = SS.chain(b, q, POW, 6)[0]
    n = perm_count(q, b)
    tb = sum(whole(n, perm("Base"), "Deg4", "base", deg6, q))
    tv = sum(whole(n, perm("Vector"), "Deg4", "vector", deg6, q))
    pb = proof_bytes6(q, b)
    print(f"{2**b:>7} {q:>8} {bits:>7.1f} {n:>10,} {m(tb) / 1e6:>10,.0f}M ({blocks(tb):>6,.0f} bl.) {m(tv) / 1e6:>8,.0f}M ({blocks(tv):>5,.0f} bl.) "
          f"{pb:>12,.0f} {4 * pb / TBLOCK:>8.1f} bl. {2**(b - 2):>14}x")

# ---------------------------------------------------------------- with a native Poseidon2 opcode (model)
# Price per permutation: from bench/proto/RESULTS.md (pqhf-proto, branch bench-proto) once it is
# committed; until then a PLACEHOLDER: OpBlake2s on a 64-byte input (1,500 fixed + 900 per block).
# Override with P2_OPCODE_UNITS=<units>. Around each call the Merkle script still reads the
# sibling, picks the side by the index bit and joins the halves: about 150 units and 16 script
# bytes per permutation (model).
import os  # noqa: E402

P2_OPCODE = int(os.environ.get("P2_OPCODE_UNITS", 1500 + 900))
P2_PLACEHOLDER = "P2_OPCODE_UNITS" not in os.environ
P2_MOVE, P2_SCRIPT_BYTES = 150, 16
print()
print(f"128 proven bits with a native Poseidon2 opcode at {P2_OPCODE:,} units per permutation"
      f"{' (PLACEHOLDER: OpBlake2s on 64 bytes)' if P2_PLACEHOLDER else ''} + {P2_MOVE} around it (model)")
print(f"{'blowup':>7} {'Poseidon2 part':>15} {'field, 2x3 generic':>19} {'total':>16} {'field, 2x3 fast shape':>22} {'total':>16} {'transient (proof + script)':>27} fits?")
for b in range(2, 8):
    q = SS.queries_for(128.0, b, POW, 6)
    n = perm_count(q, b)
    p2 = n * (P2_OPCODE + P2_MOVE)
    _, f, un = whole(n, 0, "Deg4", "vector", deg6, q)
    _, ff, unf = whole(n, 0, "Tower", "vector", fast6, q)
    t, tf = p2 + f + un, p2 + ff + unf
    trans = 4 * (proof_bytes6(q, b) + n * P2_SCRIPT_BYTES + 6_000)
    fits = m(tf) <= BLOCK and trans <= TBLOCK
    print(f"{2**b:>7} {m(p2) / 1e6:>13.2f}M {m(f + un) / 1e6:>17.2f}M {m(t) / 1e6:>8.2f}M ({blocks(t):>4.1f} bl.) "
          f"{m(ff + unf) / 1e6:>20.2f}M {m(tf) / 1e6:>8.2f}M ({blocks(tf):>4.1f} bl.) {trans / 1e6:>21.2f}M ({trans / TBLOCK:.1f} bl.) {'yes' if fits else 'no'}")
