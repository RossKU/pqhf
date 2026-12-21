#!/usr/bin/env python3
"""Proven bits of SP1 Hypercube proofs, round by round, with the rule of pqhf's soundness.py
(stwo-one-transaction.md, "How the bits are counted"): Johnson-regime proximity gaps
(ePrint 2025/2055, as in the S-two whitepaper's FRI bounds), grinding credited as in
ethSTARK, the union bound over the recursion chain, the best Johnson parameter m >= 3.

SP1's PCS is Basefold over a stacked commitment: FRI on the stacked codeword, folding by 2
per round, so the batching, fold and query rounds take soundness.py's formulas with fold
step 1. The IOP's own rounds have no codeword of their own; like soundness.py's logUp,
composition and OODS rounds they carry the Johnson list size: LogUp GKR (lookups x tuple
width), the zerocheck and the jagged sumchecks (degree x variables). The constants are
conservative estimates for SP1's machines, not from a paper.

Usage: python3 soundness_sp1.py            the native proof and the 128-bit parameters
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
import soundness as S  # noqa: E402

P = 2130706433  # KoalaBear
LOG_P = math.log2(P)
N_BATCH = 86        # columns batched into the stacked opening (34 preprocessed + 52 main, the proof's)
LOOKUPS = 2.0**25   # LogUp: interactions per shard (rows x interactions per row), upper estimate
TUPLE = 8           # longest interaction tuple
ZC_DEG = 4          # zerocheck round degree (constraint degree 3, times eq)


def rounds(L, b, q, zq, e, m, fold=1):
    log_f = e * LOG_P
    rho = 2.0**-b
    sr = math.sqrt(rho)
    alpha = sr * (1 + 1 / (2 * m))
    ell = (alpha - rho) / (alpha**2 - rho)
    lgs = (m + 0.5) / sr
    g = lgs * (2 * lgs**4 * rho / 3 + 1)
    r = {}
    r["LogUp GKR"] = log_f - math.log2(ell * TUPLE * LOOKUPS)
    r["zerocheck"] = log_f - math.log2(ell * ZC_DEG * (L + 8))
    r["batch"] = log_f - math.log2((N_BATCH - 1) * g) - (L + b)
    d, deg, k = L + b - 1, L, 0
    while deg > 0:
        s = min(fold, deg)
        r[f"fold{k}"] = log_f - math.log2(((1 << s) - 1) * 3 * g) - d
        d, deg, k = d - s, deg - s, k + 1
    r["query"] = q * -math.log2(alpha) + S.pow_bits(zq, "nominal")
    return r


def proven(L, b, q, zq, e):
    best = None
    for m in range(3, 61):
        r = rounds(L, b, q, zq, e, m)
        v = min(r.values())
        if best is None or v > best[0]:
            best = (v, m, min(r, key=r.get))
    return best


# The chain behind a compressed proof of one core shard: the core shard (stacking height
# 2^21), its recursion proof and the compress proof (2^20), all with the same FRI parameters.
CHAIN_L = [21, 20, 20]


def chain(b, q, zq, e):
    layers = [proven(L, b, q, zq, e) for L in CHAIN_L]
    return S.union([x[0] for x in layers]), layers


def queries_for(target, b, zq, e):
    q = 1
    while q <= 1000 and chain(b, q, zq, e)[0] < target:
        q += 1
    return q if q <= 1000 else None


def main():
    for label, b, q, zq, e in [("native (KoalaBear^4, blowup 4, 124 queries, 16-bit PoW)", 2, 124, 16, 4)]:
        c, layers = chain(b, q, zq, e)
        print(f"{label}: chain {c:.2f} proven bits; layers " + ", ".join(f"{v:.2f} (m={m}, {w})" for v, m, w in layers))
    for b in (1, 2, 3, 4):
        q = queries_for(128.0, b, 16, 6)
        c, layers = chain(b, q, 16, 6)
        v, m, w = layers[-1]
        print(f"KoalaBear^6, blowup {2**b:>2}, 16-bit PoW: {q:>3} queries -> chain {c:.2f} proven bits "
              f"(per layer {v:.2f}, m={m}, limited by {w})")
    c4, layers4 = chain(2, 1000, 16, 4)
    print(f"KoalaBear^4, blowup 4: at most {c4:.2f} proven bits at any query count (limited by {layers4[0][2]}); "
          f"128 is out of reach")


if __name__ == "__main__":
    main()
