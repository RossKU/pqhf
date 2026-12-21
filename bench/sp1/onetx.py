#!/usr/bin/env python3
"""Can an SP1 proof at 128 proven bits be verified in ONE Kaspa transaction? A model.

Prover-side changes are allowed (as for Stwo); the on-chain verifier checks SP1's own final
proof (no wrapping into another system). The verifier side assumes the 7 opcodes, a native
Poseidon2 opcode (the prototype's measured price, bench/proto/RESULTS.md) and a 2x3 fast-path
shape for KoalaBear^6 (model prices; the prototype's measured shape is close: 7,324 per product,
230 per Dot element without operand reads). Every number below is a model built on:
  - soundness_sp1.py's rounds (the rule of pqhf's soundness.py), extended with the FRI fold
    arity and the final polynomial's size, and the union bound over the recursion chain;
  - SP1's measured counts and parts (results/), scaled as stated per step.
A transaction holds 500,000 compute mass (units / 100 + 1 per byte) and 1,000,000 transient
mass (4 per byte), so about 250 KB of bytes leave 250,000 compute mass for execution.
"""
import math
import os
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
sys.path.insert(0, str(here.parents[1]))
import soundness as S  # noqa: E402
import soundness_sp1 as SS  # noqa: E402

P = SS.P
LOG_P = SS.LOG_P
COMPUTE, TRANSIENT = 500_000, 1_000_000

# ---------------------------------------------------------------- prices (units)
# Poseidon2: the prototype's OpPoseidon2 (8,140 units per permutation, measured) plus about 150
# units to move its operands; inside a multi-opening opcode (as the prototype's OpMerkleMultiVerify
# with a Poseidon2 tag: 5,000 per call, the permutation + 100 per hash) a node or a sponge block
# costs 8,240.
P2_CALL = int(os.environ.get("P2_OPCODE_UNITS", 8140)) + 150
P2_NODE = int(os.environ.get("P2_NODE_UNITS", 8240))
MULTI_FIXED = 5000
# KoalaBear^6 with a 2x3 fast-path shape (summarize128.py's fast6 model): OpFieldDot elements
DOT, DOTB, FDOT, MUL = 295, 172, 138, 7318
PAIR_FOLD = 2000   # one 2 -> 1 fold inside a vectorised fold (about 6 Dot elements and lifting)

# ---------------------------------------------------------------- what SP1's verifier does besides the PCS
# Counts of the native compressed proof (results/sp1-counts.txt), the phases outside the
# Basefold query phase, priced at the 2x3 prices; the prefix sums' monotonicity check (36,736
# base products) is an integer comparison in a script and costs about nothing.
FIXED_OPS = {  # EF*EF, EF*F, EF adds, F*F, F adds, EF inv
    "LogUp GKR": (4094, 528, 7464, 0, 352, 128),
    "zerocheck": (4217, 528, 5537, 344, 528, 0),
    "jagged: column claims": (1023, 0, 1525, 0, 0, 0),
    "jagged: sumcheck": (81, 0, 189, 0, 0, 0),
    "jagged: jagged evaluation": (20245, 18368, 58099 + 18368, 0, 0, 0),
    "stacked and basefold sumcheck": (486, 0, 571, 0, 0, 0),
    "shard observe": (0, 0, 0, 176, 176, 0),
}


def fixed_field_units(scale, adds_absorbed):
    u = 0
    for ee, ef, ea, ff, fa, inv in FIXED_OPS.values():
        u += ee * DOT + ef * DOTB + ff * FDOT + inv * MUL
        u += 0 if adds_absorbed else ea * DOTB + fa * FDOT
    return u * scale


TRANSCRIPT_PERMS = 2353     # Poseidon2 permutations outside the Merkle openings at degree 6
REST_BYTES = 1.5 * 63_298   # proof bytes outside the query phase, degree 6 (sumchecks, GKR, openings, vk)


# ---------------------------------------------------------------- soundness with fold arity and a final polynomial
def rounds(L, b, q, zq, e, m, k, final_log, n_batch):
    log_f = e * LOG_P
    rho = 2.0**-b
    sr = math.sqrt(rho)
    alpha = sr * (1 + 1 / (2 * m))
    ell = (alpha - rho) / (alpha**2 - rho)
    lgs = (m + 0.5) / sr
    g = lgs * (2 * lgs**4 * rho / 3 + 1)
    r = {"LogUp GKR": log_f - math.log2(ell * SS.TUPLE * SS.LOOKUPS),
         "zerocheck": log_f - math.log2(ell * SS.ZC_DEG * (L + 8)),
         "batch": log_f - math.log2((n_batch - 1) * g) - (L + b)}
    d, deg, j = L + b - 1, L, 0
    while deg > final_log:
        s = min(k, deg - final_log)
        r[f"fold{j}"] = log_f - math.log2(((1 << s) - 1) * 3 * g) - d
        d, deg, j = d - s, deg - s, j + 1
    r["query"] = q * -math.log2(alpha) + S.pow_bits(zq, "nominal")
    return r


def proven(L, b, q, zq, k, final_log, n_batch, e=6):
    return max(min(rounds(L, b, q, zq, e, m, k, final_log, n_batch).values()) for m in range(3, 61))


# The layers before the final proof (core shard 2^21, recursion 2^20) move to KoalaBear^6 too,
# at blowup 4, 125 queries, 16-bit PoW (their size does not reach the chain).
INNER = [proven(21, 2, 125, 16, 1, 0, 86), proven(20, 2, 125, 16, 1, 0, 86)]


def chain_bits(final):
    return S.union(INNER + [final])


# ---------------------------------------------------------------- the final proof's bytes and the verifier's cost
def tree_nodes(q, depth):
    """(digests sent, distinct nodes hashed) for q random openings of a 2^depth-leaf tree,
    shared nodes sent and hashed once."""
    sent = hashed = 0.0
    for lvl in range(depth):
        n_here = 2**(depth - lvl) * (1 - (1 - 2.0**-(depth - lvl))**q)
        n_up = 2**(depth - lvl - 1) * (1 - (1 - 2.0**-(depth - lvl - 1))**q)
        sent += max(2 * n_up - n_here, 0)
        hashed += n_up
    return sent, hashed


def cost(cfg, q):
    L, b, k, final_log, cols, scale, multi = cfg["L"], cfg["b"], cfg["k"], cfg["final_log"], cfg["cols"], cfg["scale"], cfg["multi"]
    trees = [(L + b, c) for c in cols]                                  # input trees: (depth, base elements per leaf)
    d, deg = L + b, L
    while deg > final_log:
        s = min(k, deg - final_log)
        d -= s
        trees.append((d, (1 << s) * 6))                                 # a fold tree: a coset of 2^s degree-6 values
        deg -= s
    proof = REST_BYTES * scale + (1 << final_log) * 24
    perms_leaf = perms_node = 0.0
    units = 0.0
    script = 6000 * scale
    for depth, leaf in trees:
        blocks = math.ceil(leaf / 8)
        if multi:
            sent, hashed = tree_nodes(q, depth)
            units += MULTI_FIXED + q * blocks * P2_NODE + hashed * P2_NODE
            script += 40
        else:
            sent, hashed = q * depth, q * depth
            units += (q * blocks + hashed) * P2_CALL
            script += 16 * (q * blocks + hashed)
        proof += q * leaf * 4 + sent * 32
        perms_leaf += q * blocks
        perms_node += hashed
    folds = sum((1 << min(k, L - final_log - k * j)) - 1 for j in range(math.ceil((L - final_log) / k)))
    units += TRANSCRIPT_PERMS * scale * P2_CALL
    units += q * (folds * PAIR_FOLD + sum(cols) * DOTB)
    units += fixed_field_units(scale, cfg.get("adds_absorbed", False))
    script += q * 12 * len(trees)                                       # index bits and selection per query and tree
    tx = proof + script
    compute = units / 100 + tx
    return dict(proof=proof, script=script, perms=perms_leaf + perms_node + TRANSCRIPT_PERMS * scale,
                compute=compute, transient=4 * tx, fits=compute <= COMPUTE and 4 * tx <= TRANSIENT)


def best(cfg):
    """The fewest queries that give the chain 128.0 proven bits, and the cost."""
    n_batch = sum(cfg["cols"])
    for q in range(1, 400):
        bits = chain_bits(proven(cfg["L"], cfg["b"], q, cfg["zq"], cfg["k"], cfg["final_log"], max(n_batch, 2)))
        if bits >= 128.0:
            return q, bits, cost(cfg, q)
    return None, None, None


BASE = dict(L=20, k=1, final_log=0, cols=(34, 52), scale=1.0, zq=16, multi=False)
STEPS = [
    ("A. KoalaBear^6 (2x3 fast shape), native Poseidon2 opcode", {}),
    ("B. + Poseidon2 multi-opening (shared nodes once)", dict(multi=True)),
    ("C. + fold arity 16 (commit every 4 Basefold rounds)", dict(k=4)),
    ("D. + final polynomial of 2^8 values", dict(final_log=8)),
    ("E. + 26-bit query PoW", dict(zq=26)),
    ("F. + adds inside OpFieldDot", dict(adds_absorbed=True)),
    ("G. + a final circuit of 2^18 rows and half the columns", dict(L=18, cols=(17, 26), scale=0.5)),
    ("H. + 32-bit query PoW", dict(zq=32)),
]


def main():
    ph = "prototype, measured" if "P2_OPCODE_UNITS" not in os.environ else "given"
    print(f"Poseidon2 opcode: {P2_CALL:,} units per call ({ph}), {P2_NODE:,} per node in a multi-opening; "
          f"inner layers {INNER[0]:.1f} / {INNER[1]:.1f} proven bits")
    cfg = dict(BASE)
    print(f"{'step':58} {'blowup':>6} {'q':>4} {'bits':>6} {'proof KB':>9} {'script KB':>9} {'Poseidon2':>9} {'compute':>9} {'transient':>9} fits")
    for name, change in STEPS:
        cfg.update(change)
        first = True
        for b in range(2, 8):
            c = dict(cfg, b=b)
            q, bits, r = best(c)
            if q is None:
                continue
            flag = "yes" if r["fits"] else "no"
            print(f"{name if first else '':58} {2**b:>6} {q:>4} {bits:>6.1f} {r['proof'] / 1e3:>9.0f} {r['script'] / 1e3:>9.1f} "
                  f"{r['perms']:>9,.0f} {r['compute'] / 1e3:>8.0f}K {r['transient'] / 1e3:>8.0f}K {flag}")
            first = False


if __name__ == "__main__":
    main()
