#!/usr/bin/env python3
"""Can RISC Zero's own proof, at 128 proven bits, be verified in one Kaspa transaction?
A model built from the parts measured on the real seal (all numbers here are a model).

Assumed on the Kaspa side: the 7 opcodes, the 31-bit fast path with the 3x2 shape over
BabyBear, and a native Poseidon2 (BabyBear, width 24) usable as a hash of OpMerkleMultiVerify
and OpHashChain, at the prototype's measured price (bench/proto/RESULTS.md: 14,100 units per
permutation, 100 more per hash inside OpMerkleMultiVerify; the first argument overrides it).

Limits: one transaction, compute mass 500,000 (execution units / 100 plus 1 per byte) and
transient mass 1,000,000 (4 per byte), so at most 250,000 bytes.

Each step adds one change, cumulatively, and is evaluated at every blowup 4 .. 128; the
queries are the fewest that give 128.0 proven bits for the chain (segment proof + seal) by
../../soundness.py (see soundness128.py).

Usage: python3 onetx.py [native Poseidon2 price in units]
"""
import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))  # soundness128.py, also under python -I
import soundness128 as SND  # noqa: E402

here = Path(__file__).resolve().parent
res = here / "results"
P2 = int(sys.argv[1]) if len(sys.argv) > 1 else 14_100
D = 6                     # BabyBear^6, 3x2 tower

# ---------------------------------------------------------------- measured inputs

rep = {}
for line in (res / "risc0-reprice.txt").read_text().splitlines():
    m = re.match(r"REPRICE (.{30}) from=(\w+) to=(\w+) form=(\w+)\s+count=(\d+) units=(\d+)", line)
    if m:
        rep[(m.group(1).strip(), m.group(3), m.group(4))] = int(m.group(6))
script = {}
for line in (res / "risc0-parts.txt").read_text().splitlines():
    m = re.match(r"(.{30}) (\w+)\s+(\w+)\s+units=.*script=\s*(\d+)\s+payload=\s*(\d+)", line)
    if m:
        script[(m.group(1).strip(), m.group(2), m.group(3))] = (int(m.group(4)), int(m.group(5)))
dot_e = int(re.search(r"dot element\s+Tower6 ext\*ext=(\d+)", (res / "risc0-reprice.txt").read_text()).group(1))

grow0 = (169 + 24) / (163 + 16)
DEEP = rep[("DEEP-ALI per query", "Tower6", "seven")] * grow0
FOLD = sum(rep[(f"FRI fold, round {k}", "Tower6", "seven")] for k in range(3)) / 3
FINAL = rep[("FRI final polynomial per query", "Tower6", "seven")]
U_AT_Z = rep[("U values at z (once)", "Tower6", "seven")] * 651 / 643
POLY = rep[("constraint polynomial (once)", "Tower6", "seven")]
REST = ((34 * 1.5 + 39) + 838 * 675 / 659) * dot_e + 10 * 3600
# script around one native permutation not inside OpMerkleMultiVerify (sponge block), measured
BLOCK_U, BLOCK_S = 212, 12
# Constraint polynomial without witnessed intermediate values (the measured vector form reads
# 13.9K intermediate results from the payload: 212 KB at degree 4, 318 KB at degree 6, which no
# transaction holds): evaluated layer by layer (27 layers of products and sums), operand index
# tables in the script (2 bytes per operand), the pool of results copied twice per layer.
POLY_OPS = 4679 + 4061 + 1385
POLY_POOL = 13_900 * 24
POLY_LAYERED_U = POLY + 27 * 2 * POLY_POOL / 2 + 27 * 4 * 4900
POLY_LAYERED_S = POLY_OPS * 2 * 2 + 284 * 24 + 27 * 40
# verifier scripts across queries: the per-query parts written once for all queries (one call
# per step with m = queries), not once per query
PER_QUERY_S = 1.5 * sum(script[(p, "Tower", f)][0] for p, f in [("DEEP-ALI per query", "seven"), ("FRI fold, round 0", "seven"),
                                                              ("FRI fold, round 1", "seven"), ("FRI fold, round 2", "seven"),
                                                              ("FRI final polynomial per query", "vector")])
U_S = 1.5 * script[("U values at z (once)", "Tower", "vector")][0]
# Per-call fixed charges inside one query's parts (risc0-profile.txt, seven forms: calls x
# VEC_FIXED 3,600, +700 for OpFieldBitProduct, +1,300 for OpFieldFold, OpGather 2,500, the field
# definition): paid once, not per query, when one call serves all queries (model).
FIXED_Q = {"DEEP": 13 * 3600 + 2 * 4300 + 4 * 2500 + 3600 + 10840,
           "FOLD": 2 * 4300 + 4900 + 2 * 2500 + 10840,
           "FINAL": 7 * 3600 + 4300 + 10840}


def top_of(q):
    t = 0
    while 2**(t + 1) <= q:
        t += 1
    return t


def config(b, zq=0, small=False, vec_scripts=True, layered=True):
    """One verification. small: a smaller final recursion circuit (hypothetical: data columns
    128 -> 64, constraint polynomial halved, 2^17 rows)."""
    L = 17 if small else 18
    data = 64 if small else 128
    pf = 0.5 if small else 1.0
    q = 1
    while True:
        seal = SND.S.proven(SND.layer(L, b, q, D, zq))[0]
        seg = SND.S.proven(SND.layer(SND.SEGMENT_L, b, q, D, zq))[0]
        if SND.S.union([seal, seg]) >= 128.0:
            break
        q += 1
    top = top_of(q)
    rounds = 0
    deg = L
    while deg > 6:
        deg -= 4
        rounds += 1
    tree_rows = [L + b] * 4 + [L + b - 4 * k for k in range(1, rounds + 1)]
    path = sum(max(0, r - top) for r in tree_rows)
    cols = [23, data, 3 * D, 4 * D] + [16 * D] * rounds
    blocks = sum(-(-c // 16) for c in cols)
    opened = sum(cols)
    taps = 643 + 4 * (D - 4) - (64 if small else 0)
    coeff_u = (taps + 4 * D) * D
    final = 2**deg * D
    slices = -(-coeff_u // 16) + -(-final // 16) + 5
    transcript = 32 + -(-(4 * (q - 50) + 10 * (D - 4)) // 16)
    ntrees = 4 + rounds
    merkle_hashes = q * (blocks + path) + ntrees * (2**top - 1)
    other_perms = slices + transcript + 8 + 2
    # execution units
    hash_u = ntrees * 5000 + merkle_hashes * (P2 + 100) + other_perms * (P2 + 96 + BLOCK_U)
    grow = (23 + data + 7 * D) / (23 + 128 + 7 * D)
    if vec_scripts:
        fq = q * ((DEEP / grow0 - FIXED_Q["DEEP"]) * grow0 * grow + rounds * (FOLD - FIXED_Q["FOLD"])
                  + (FINAL - FIXED_Q["FINAL"]) * 2**deg / 64) + FIXED_Q["DEEP"] + rounds * FIXED_Q["FOLD"] + FIXED_Q["FINAL"]
    else:
        fq = q * (DEEP * grow + rounds * FOLD + FINAL * 2**deg / 64)
    poly_u = (POLY_LAYERED_U if layered else POLY) * pf
    once_u = U_AT_Z * taps / 651 + poly_u + REST
    units = hash_u + fq + once_u
    # bytes
    proof = q * (opened * 4 + path * 32) + ntrees * 2**top * 32 + coeff_u * 4 + final * 4 + 132
    scripts = (PER_QUERY_S if vec_scripts else PER_QUERY_S * q) + U_S + (POLY_LAYERED_S * pf if layered else
                                                                         1.5 * sum(script[("constraint polynomial (once)", "Tower", "vector")]))
    scripts += ntrees * 40 + other_perms * BLOCK_S + 2000
    extra = q * 24 + 6000
    tx = proof + scripts + extra
    compute = units / 100 + tx
    # prover: committed cells of the low-degree extension (base elements), Merkle nodes
    cells = 2**(L + b) * (23 + data + 7 * D)
    mem = cells * 4 + 2 * 4 * 2**(L + b) * 32
    return dict(b=b, q=q, zq=zq, proof=proof, tx=tx, units=units, hash=hash_u, field=fq + once_u, compute=compute,
                transient=4 * tx, fits=compute <= 500_000 and 4 * tx <= 1_000_000, mem=mem, cells=cells)


NATIVE_CELLS = 2**20 * (23 + 128 + 7 * 4)        # the seal as RISC Zero proves it


def table(name, **kw):
    print(name)
    print(f"   {'blowup':>6} {'queries':>7} {'proof B':>8} {'tx B':>8} {'hash':>7} {'field':>7} {'compute':>8} {'transient':>9} "
          f"{'fits':>4}  {'prover LDE+trees':>16} {'vs native':>9}")
    rows = []
    for b in range(2, 8):
        r = config(b, **kw)
        rows.append(r)
        print(f"   {2**b:>6} {r['q']:>7} {r['proof']:>8,.0f} {r['tx']:>8,.0f} {r['hash'] / 1e8:>6.3f}M {r['field'] / 1e8:>6.3f}M "
              f"{r['compute']:>8,.0f} {r['transient']:>9,.0f} {'yes' if r['fits'] else 'no':>4}  {r['mem'] / 2**30:>13.1f} GB "
              f"{r['cells'] / NATIVE_CELLS:>8.1f}x")
    ok = [r for r in rows if r["fits"]]
    print(f"   lowest blowup that fits: {2**ok[0]['b'] if ok else 'none'}"
          + (f" ({ok[0]['q']} queries, query PoW {ok[0]['zq']} bits = 2^{ok[0]['zq']} Poseidon2 permutations)" if ok else ""))
    print()
    return rows


def main():
    print(f"Native Poseidon2 price: {P2:,} units per permutation" + (" (prototype, measured)" if len(sys.argv) < 2 else ""))
    print(f"Measured parts at BabyBear^6 3x2 (units): DEEP-ALI {DEEP:,.0f}, FRI fold {FOLD:,.0f}, final polynomial {FINAL:,}, "
          f"U values {U_AT_Z:,.0f}, constraint polynomial {POLY:,} (witnessed) / {POLY_LAYERED_U:,.0f} (layered, model)")
    print()
    table("1. BabyBear^6, no PoW; Poseidon2 Merkle paths in OpMerkleMultiVerify; per-query scripts repeated; "
          "constraint polynomial witnessed (as measured)", vec_scripts=False, layered=False)
    table("2. + verifier scripts across queries (one call per step for all queries), constraint polynomial layered "
          "(verifier only)")
    table("3. + 30 bits of query PoW (prover change)", zq=30)
    table("4. + 47 bits of query PoW (as Stwo's 128.1-bit proof)", zq=47)
    table("5. + a smaller final recursion circuit (hypothetical: 64 data columns, half the constraints, 2^17 rows), 30-bit PoW",
          zq=30, small=True)
    table("6. same, 47-bit PoW", zq=47, small=True)


if __name__ == "__main__":
    main()
