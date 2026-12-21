#!/usr/bin/env python3
"""RISC Zero's verifier with the 7 opcodes, at native parameters and at 128 proven bits.

Native: the parts measured on the real seal (results/risc0-parts.txt) times their counts in
RISC Zero's verifier (results/risc0-counts.txt).
128 proven bits (model; soundness128.py): BabyBear^6, blowup 4, 132 queries, no PoW. The
Poseidon2 permutation is measured (it runs in the base field, unchanged); the permutation
count is scaled from the seal's structure; the field parts are the scripts measured on the
seal, each field opcode priced at its operand shapes in BabyBear^6 (results/risc0-reprice.txt).
Units are script units; compute mass is units / 100 (execution only); a block holds 500,000
compute and 1,000,000 transient mass (4 per transaction byte).
"""
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))  # soundness128.py, also under python -I
res = here / "results"
BLOCK = 500_000
Q_NATIVE, Q128 = 50, 132

# ---------------------------------------------------------------- Poseidon2 (measured)

parts = (res / "risc0-parts.txt").read_text().splitlines()
perm = {}
for line in parts:
    m = re.match(r"Poseidon2 opening, tree 2\s+Base\s+(\w+)\s.*units_per_permutation=(\d+)", line)
    if m:
        perm[m.group(1)] = int(m.group(2))


def perms(q, d, top):
    """Poseidon2 permutations of one verification: q queries, BabyBear^d, Merkle top layer 2^top.
    Native (q 50, d 4, top 5): 50 x (24 + 81) + 217 + 186 + 32 + 8 = 5,693, as counted."""
    rate = 16
    leaf = sum(-(-c // rate) for c in (23, 128, 3 * d, 4 * d)) + 3 * -(-(16 * d) // rate)
    path = 4 * (20 - top) + (16 - top) + (12 - top) + (8 - top)
    tops = 7 * (2**top - 1)
    coeff_u = (643 + 4 * (d - 4) + 4 * d) * d   # taps (16 accum taps per 4 coordinates) + check, base elements
    slices = -(-coeff_u // rate) + -(-(64 * d) // rate) + 5
    transcript = 32 + -(-(4 * (q - Q_NATIVE) + 10 * (d - 4)) // rate)
    return q * (leaf + path) + tops + slices + transcript + 8, dict(leaf=leaf, path=path, tops=tops, slices=slices,
                                                                   transcript=transcript, control=8)


def top_of(q):
    t = 0
    while 2**(t + 1) <= q:
        t += 1
    return t


assert perms(50, 4, 5)[0] == 5693, perms(50, 4, 5)

# ---------------------------------------------------------------- field parts

rep = {}
for line in (res / "risc0-reprice.txt").read_text().splitlines():
    m = re.match(r"REPRICE (.{30}) from=(\w+) to=(\w+) form=(\w+)\s+count=(\d+) units=(\d+) other=(\d+) ?(.*)", line)
    if m:
        by = {k: tuple(map(int, v.split("/"))) for k, v in (x.split("=") for x in m.group(8).split())}
        rep[(m.group(1).strip(), m.group(3), m.group(4))] = (int(m.group(6)), by)
single = {}
for line in (res / "risc0-reprice.txt").read_text().splitlines():
    m = re.match(r"single op (\w+ \S+)\s+(\w+) units=(\d+)", line)
    if m:
        single[(m.group(1), m.group(2))] = int(m.group(3))

PER_QUERY = ["DEEP-ALI per query", "FRI fold, round 0", "FRI fold, round 1", "FRI fold, round 2", "FRI final polynomial per query"]
ONCE = ["U values at z (once)", "constraint polynomial (once)"]
# BabyBear^6 changes the circuit's extension columns: accum 12 -> 18 registers (taps 643 -> 651),
# check 16 -> 24 columns. The DEEP-ALI sums and the U values grow with them (model).
GROW = {6: {"DEEP-ALI per query": (169 + 24) / (163 + 16), "U values at z (once)": 651 / 643}}


def field(to, form, q, d):
    tot = 0
    for p in PER_QUERY + ONCE:
        u = rep[(p, to, form)][0] * GROW.get(d, {}).get(p, 1.0)
        tot += u * (q if p in PER_QUERY else 1)
    return tot


def saved(to, op, q, d):
    """Extra units of the field parts (seven form) without one of Dot, BitProduct, Gather:
    the same arithmetic as single opcodes, the gathered elements read and concatenated (model)."""
    tot = 0
    for p in PER_QUERY + ONCE:
        u, eq = rep[(p, to, "seven")][1].get(op, (0, 0))
        tot += (eq - u) * GROW.get(d, {}).get(p, 1.0) * (q if p in PER_QUERY else 1)
    return tot


def rest(to, d):
    # not scripted, at single-opcode prices: the check polynomial at z (34 mul, 39 for the powers,
    # 17 add; its terms grow with d), the mixing of the U coefficients (838 mul, 659 add; grows with
    # the taps), transcript additions (96, as extension additions)
    mul, add = single[("mul ext*ext", to)], single[("add ext", to)]
    g, gc = (1.0, 1.0) if d == 4 else ((651 + 24) / (643 + 16), 1.5)
    return (34 * gc + 39) * mul + 838 * g * mul + 17 * gc * add + 659 * g * add + 96 * add


dot_elem = {}
for line in (res / "risc0-reprice.txt").read_text().splitlines():
    m = re.match(r"dot element\s+(\w+) ext\*ext=(\d+)", line)
    if m:
        dot_elem[m.group(1)] = int(m.group(2))


def rest_vec(to, d):
    # the same unscripted work with OpFieldDot (each product a Dot element, the sums inside;
    # about 10 calls), used where the hash is native and these parts weigh (model)
    g, gc = (1.0, 1.0) if d == 4 else ((651 + 24) / (643 + 16), 1.5)
    return ((34 * gc + 39) + 838 * g) * dot_elem[to] + 10 * 3600


def column(q, d, fast, generic):
    top = top_of(q) if q != Q_NATIVE else 5
    n, br = perms(q, d, top)
    c = {"perms": n, "break": br}
    for form, pf in [("base", "Base"), ("vector", "Vector"), ("seven", "Vector")]:
        for enc in (fast, generic):
            c[(form, enc)] = (n * perm[pf], field(enc, form, q, d), rest(enc, d))
    main = generic if d == 4 else fast       # native: RISC Zero's own encoding; 128: the 3x2 fast path
    c["main"] = main
    c["no"] = {
        "OpFieldDot": n * (perm["NoDot"] - perm["Vector"]) + saved(main, "OpFieldDot", q, d),
        "OpGather": n * (perm["NoGather"] - perm["Vector"]) + saved(main, "OpGather", q, d),
        "OpFieldBitProduct": n * (perm["NoBitProduct"] - perm["Vector"]) + saved(main, "OpFieldBitProduct", q, d),
        "OpFieldBatchInv": (rep[(PER_QUERY[0], main, "vector")][0] - rep[(PER_QUERY[0], main, "seven")][0])
        * GROW.get(d, {}).get(PER_QUERY[0], 1.0) * q,
        "OpFieldFold": sum(rep[(p, main, "vector")][0] - rep[(p, main, "seven")][0] for p in PER_QUERY[1:4]) * q,
        "OpMerkleMultiVerify": 0,
        "OpFieldReduce": 0,
        "31-bit speedup": sum(c[("seven", generic)]) - sum(c[("seven", fast)]),
    }
    c["Pfield"] = {(p, e): rep[(p, e, f)][0] for p in PER_QUERY + ONCE for e in (fast, generic) for f in ("seven",)}
    return c


def proof_bytes(q, d, top):
    per_query = (23 + 128 + 3 * d + 4 * d + 3 * 16 * d) * 4 + (4 * (20 - top) + (16 - top) + (12 - top) + (8 - top)) * 32
    return q * per_query + 7 * 2**top * 32 + (651 + 24 if d == 6 else 659) * d * 4 + 64 * d * 4 + 132


def M(u):
    return u / 100 / 1e6


def blocks(u):
    return u / 100 / BLOCK


nat = column(Q_NATIVE, 4, "Tower", "Deg4")
hi = column(Q128, 6, "Tower6", "Deg6")
assert proof_bytes(50, 4, 5) == 222_668

print("Poseidon2 permutations: native", nat["perms"], nat["break"])
print(f"                         128 bits ({Q128} queries, BabyBear^6)", hi["perms"], hi["break"])
pb = proof_bytes(Q128, 6, top_of(Q128))
print(f"Proof bytes: native 222,668 (measured; {4 * 222_668 / 1e6:.2f}M transient mass); 128 bits {pb:,} (model; {4 * pb / 1e6:.2f}M)")
print(f"OpFieldBatchInv saves witness bytes: native {5 * 16 * Q_NATIVE:,} ({4 * 5 * 16 * Q_NATIVE:,} transient mass); "
      f"128 bits {5 * 24 * Q128:,} ({4 * 5 * 24 * Q128:,})")
print(f"Script without loops, about 1,590 bytes per Poseidon2 permutation (vector form): native {5693 * 1590 / 1e6:.1f} MB, "
      f"128 bits {14302 * 1590 / 1e6:.1f} MB (model)")
print()
for name, c in [("native (50 queries, BabyBear^4)", nat), (f"128 proven bits ({Q128} queries, BabyBear^6; model)", hi)]:
    print(name)
    for form in ("base", "vector", "seven"):
        for enc in sorted({k[1] for k in c if isinstance(k, tuple) and k[0] == form}):
            p2, f, r = c[(form, enc)]
            t = p2 + f + r
            print(f"   {form:6} {enc:6} total {t / 1e6:>10,.1f}M units = {M(t):>8,.1f}M mass, {blocks(t):>6,.0f} blocks; "
                  f"Poseidon2 {M(p2):,.1f}M ({100 * p2 / t:.1f}%), field parts {M(f):,.2f}M, not scripted {M(r):,.3f}M")
    print(f"   without one of the 7 (compute mass, {c['main']} prices):")
    for k, v in c["no"].items():
        print(f"      {k:20} {M(v):+,.3f}M")
    print()
print("Field parts, seven form, units per call (native measured on the seal; BabyBear^6 priced):")
for p in PER_QUERY + ONCE:
    print(f"   {p:32} Deg4 {nat['Pfield'][(p, 'Deg4')]:>10,}  2x2 {nat['Pfield'][(p, 'Tower')]:>10,}  "
          f"x^6 {hi['Pfield'][(p, 'Deg6')]:>10,}  3x2 {hi['Pfield'][(p, 'Tower6')]:>10,}")


# ---------------------------------------------------------------- (b) with a native Poseidon2 opcode

# Price of one native Poseidon2 permutation (BabyBear, width 24): the prototype's measured
# 14,100 units (bench/proto/RESULTS.md). Pass another price as the first argument.
P2_NATIVE = int(sys.argv[1]) if len(sys.argv) > 1 else 14_100
P2_PUSH = 96            # the permutation's output, charged as pushed bytes

# The script around the permutations, measured (P2Form::NativeStub: the vector form's Merkle
# opening with each permutation left out), fitted per path step, leaf block and opening.
stub = []
for line in parts:
    m = re.match(r"Poseidon2 opening, tree (\d)\s+Base\s+NativeStub\s+units=\s*(\d+).*script=\s*(\d+).*permutations=(\d+)", line)
    if m:
        stub.append(tuple(int(x) for x in m.groups()))
LEAF_COLS = {0: 23, 1: 128, 2: 12, 3: 16, 4: 64, 5: 64, 6: 64}


def lstsq3(rows):
    # least squares y = a + b x1 + c x2 (normal equations)
    import itertools
    n = [[0.0] * 3 for _ in range(3)]
    v = [0.0] * 3
    for x1, x2, y in rows:
        f = (1.0, x1, x2)
        for i, j in itertools.product(range(3), range(3)):
            n[i][j] += f[i] * f[j]
        for i in range(3):
            v[i] += f[i] * y
    for i in range(3):                          # Gauss-Jordan
        piv = n[i][i]
        n[i] = [x / piv for x in n[i]]
        v[i] /= piv
        for k in range(3):
            if k != i:
                f = n[k][i]
                n[k] = [a - f * b for a, b in zip(n[k], n[i])]
                v[k] -= f * v[i]
    return v


feat = [((perms_ - -(-LEAF_COLS[t] // 16)), -(-LEAF_COLS[t] // 16)) for t, _, _, perms_ in stub]
U_OPEN, U_STEP, U_BLOCK = lstsq3([(f[0], f[1], u) for f, (_, u, _, _) in zip(feat, stub)])
S_OPEN, S_STEP, S_BLOCK = lstsq3([(f[0], f[1], sc) for f, (_, _, sc, _) in zip(feat, stub)])
DEFINE_BASE = 10_080    # OpFieldDefine of BabyBear (risc0-profile.txt), once per opening in the stub
U_OPEN -= DEFINE_BASE

script_of = {}
for line in parts:
    m = re.match(r"(.{30}) (\w+)\s+(\w+)\s+units=.*script=\s*(\d+)", line)
    if m:
        script_of[(m.group(1).strip(), m.group(2), m.group(3))] = int(m.group(4))


def native(b, q=None, mmv=False, price=P2_NATIVE):
    """One verification at 128 proven bits with blowup 2^b: compute and bytes (model)."""
    import soundness128
    if q is None:
        q = soundness128.min_q(b, 6)
    d = 6
    top = top_of(q)
    rows = [18 + b] * 4 + [14 + b, 10 + b, 6 + b]
    path = sum(r - top for r in rows)
    leaf = 32
    br = perms(q, d, top)[1]
    n = q * (leaf + path) + 7 * (2**top - 1) + br["slices"] + br["transcript"] + 8
    steps = q * path + 7 * (2**top - 1) + 8          # two-to-one hashes
    blocks = n - steps                                # sponge blocks (leaves, slices, transcript)
    if mmv:
        # OpMerkleMultiVerify, if it took Poseidon2: its price formula, every hash counted
        # (no sharing below the top layer), one call per tree and query batch
        hash_u = (price + 100) * (q * (leaf + path)) + 5000 * 7 + steps * 0
        merkle = hash_u + (price + P2_PUSH) * (n - q * (leaf + path))
        merkle_script = 7 * 40
    else:
        merkle = n * (price + P2_PUSH) + U_OPEN * 7 * q + U_STEP * steps + U_BLOCK * blocks
        merkle_script = S_OPEN * 7 * q + S_STEP * steps + S_BLOCK * blocks
    g = GROW[6]
    per_q = sum(rep[(p, "Tower6", "seven")][0] * g.get(p, 1.0) for p in PER_QUERY)
    once = sum(rep[(p, "Tower6", "seven")][0] * g.get(p, 1.0) for p in ONCE)
    fld = per_q * q + once + rest_vec("Tower6", 6)
    units = merkle + fld
    proof = q * ((23 + 128 + 18 + 24 + 288) * 4 + path * 32) + 7 * 2**top * 32 + 675 * 6 * 4 + 64 * 6 * 4 + 132
    shared = 250 * 24                                 # verifier values read by every query (mix powers, points), once
    fscript = 1.5 * (sum(script_of.get((p, "Tower", "seven"), script_of[(p, "Tower", "vector")]) for p in PER_QUERY) * q
                     + sum(script_of[(p, "Tower", "vector")] for p in ONCE))
    tx = proof + q * 24 + shared + fscript + merkle_script
    return dict(b=b, q=q, perms=n, units=units, merkle=merkle, field=fld, proof=proof, tx=tx,
                compute=units / 100 + tx, transient=4 * tx)


print()
print(f"(b) Native Poseidon2 opcode, {P2_NATIVE:,} units per permutation (+{P2_PUSH} pushed bytes);")
print(f"    script around it measured: {U_STEP:,.0f} units and {S_STEP:.0f} bytes per two-to-one hash, "
      f"{U_BLOCK:,.0f} units and {S_BLOCK:.0f} bytes per sponge block, {U_OPEN:,.0f} units and {S_OPEN:.0f} bytes per opening")
nat_b = 5693 * (P2_NATIVE + P2_PUSH) + U_OPEN * 350 + U_STEP * (4050 + 217 + 8) + U_BLOCK * (5693 - 4275)
nat_f = field("Deg4", "seven", 50, 4) + rest_vec("Deg4", 4)
print(f"    native parameters: Poseidon2 {M(nat_b):.2f}M + field parts and rest {M(nat_f):.2f}M = {M(nat_b + nat_f):.2f}M compute mass "
      f"(execution; 73.7M with Poseidon2 in script)")
r4 = native(2, Q128)
print(f"    128 proven bits, blowup 4, {Q128} queries: Poseidon2 and Merkle paths {M(r4['merkle']):.3f}M + field parts and rest "
      f"{M(r4['field']):.3f}M = {M(r4['units']):.3f}M compute mass (execution; 184.2M with Poseidon2 in script). Fit in one transaction, by blowup "
      "and with prover changes: onetx.py")
best = native(7)
bb, qq = best["b"], best["q"]
print(f"Without one of the 7, hash native, 128 proven bits (compute mass, 3x2 prices): blowup 4 ({Q128} queries) and blowup {2**bb} ({qq} queries)")
for k in ("OpFieldDot", "OpGather", "OpFieldBitProduct", "OpFieldBatchInv", "OpFieldFold", "31-bit speedup"):
    vals = []
    for q in (Q128, qq):
        if k in ("OpFieldDot", "OpGather", "OpFieldBitProduct"):
            v = saved("Tower6", k, q, 6)
        elif k == "OpFieldBatchInv":
            v = (rep[(PER_QUERY[0], "Tower6", "vector")][0] - rep[(PER_QUERY[0], "Tower6", "seven")][0]) * GROW[6][PER_QUERY[0]] * q
        elif k == "OpFieldFold":
            v = sum(rep[(p, "Tower6", "vector")][0] - rep[(p, "Tower6", "seven")][0] for p in PER_QUERY[1:4]) * q
        else:
            v = (field("Deg6", "seven", q, 6) + rest_vec("Deg6", 6)) - (field("Tower6", "seven", q, 6) + rest_vec("Tower6", 6))
        vals.append(v)
    print(f"   {k:20} {M(vals[0]):+.3f}M   {M(vals[1]):+.3f}M")
rb = native(bb, qq)
r4m, rbm = native(2, Q128, mmv=True), native(bb, qq, mmv=True)
print(f"   {'OpMerkleMultiVerify':20} not applicable (Poseidon2); if it took Poseidon2: {M(r4['merkle'] - r4m['merkle']):+.3f}M and "
      f"{r4['tx'] - r4m['tx']:,.0f} bytes; {M(rb['merkle'] - rbm['merkle']):+.3f}M and {rb['tx'] - rbm['tx']:,.0f} bytes")
print(f"   {'OpFieldReduce':20} not applicable")
