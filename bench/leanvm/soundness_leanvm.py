#!/usr/bin/env python3
"""Proven soundness of the leanVM proofs measured here, round by round, as leanVM's own analysis counts it.

leanVM (commit 5693a0f) fixes a round-by-round target of 2^-128 for every verifier message and proves
it in Lean (formal/Proofs/lean_vm/LeanVM/Protocol/Whir/Params/Deployed.lean, `shapeOK_all`):

* outside the PCS every message's error is at most N/|E| with N <= 2^64 and |E| = 2^192 (GF(2^64)^3);
* the WHIR opening (Annex B, thm:rbr) at each level i is the Reed-Solomon code RS[E, 2^(kappa+R)] analysed
  at a Johnson-regime threshold A = ceil((sqrt(rho) + eta) n) (ArkLib's Johnson exceptional set,
  `lineExactAgreementBound_johnson`; no proximity-gap or up-to-capacity conjecture), with
    fold group   (2 L + 2^(fold-1) exc) / |E|          L the Johnson list bound jl(n, A, d)
    OOD point    C(L', 2) kappa / |E|                  L' the next level's list
    queries      (((A-1)/n)^t + (t+1) L'/|E|) / 2^17   t queries after a 17-bit grind (credited as in ethSTARK)
    final level  ((A-1)/n)^t / 2^17, and its tail rounds 2/|E|.

This file recomputes those groups in exact integers from the level certificates (kappa, R, e, s) that
leanVM's Deployed.lean tabulates (copied below for the stack of 2^26 elements these proofs open) and the
query counts its verifier uses (Spec/Verifier/Parameters.lean, `queryTable`). The proof is a leaf
aggregate: one proof, no recursion, so the chain is this one layer. Run: python3 soundness_leanvm.py
"""
from fractions import Fraction as F
from math import comb, log2

S, N = 2 ** 40, 2 ** 22  # Deployed.lean's sqrtDen and slackDen
FIELD_BITS, GRIND, MU = 192, 17, 26
FOLDS = [6, 4, 4, 4, 4]  # derive_config at mu = 26: 26 = 6 + 4 * 4 + 4 left, the final level sends 2^4
# Deployed.lean certTable, mu = 26, rate exponent R = 1..4: (kappa, R, e, s) per level
CERTS = {
    1: [(20, 1, 9194, 777471757266), (16, 4, 152, 274875809783), (12, 7, 82, 97172151991), (8, 10, 91, 34292563839), (4, 13, 95, 11762252358)],
    2: [(20, 2, 13021, 549755551743), (16, 5, 187, 194366549082), (12, 8, 91, 68711087615), (8, 11, 114, 24248504435), (4, 14, 33, 8317168404)],
    3: [(20, 3, 20701, 388735878633), (16, 6, 292, 137437904891), (12, 9, 114, 48586075995), (8, 12, 90, 17146281919), (4, 15, 41, 5881126179)],
    4: [(20, 4, 13060, 274877775871), (16, 7, 204, 97183274541), (12, 10, 224, 34355543807), (8, 13, 198, 12124252217), (4, 16, 41, 4158584202)],
}
# Parameters.lean queryTable, mu = 26
QUERIES = {1: [224, 56, 32, 23, 18], 2: [112, 45, 28, 21, 16], 3: [75, 38, 25, 19, 15], 4: [56, 32, 23, 18, 14]}


def cd(a, b):
    return (a + b - 1) // b


def vals(c):
    """Cert's bounds (Cert.lean): threshold A = thrHi, exception count, Johnson list bound."""
    k, R, e, s = c
    n, D = 2 ** (k + R), 2 ** k - 1
    assert s * s * n <= D * S * S <= (s + 1) ** 2 * n, "s/2^40 brackets sqrt(rho)"
    A = cd(((s + 1) * N + e * S) * n, S * N)
    lo = cd((s * N + e * S) * n, S * N)
    m = max(cd((s + 1) * N, 2 * e * S), 3)
    mu = cd((2 * m + 1) * S, 2 * s) - 1
    h = cd((2 * m + 1) ** 2 * n, 12 * D) - 1
    exc = ((2 * mu - 1) * h + (n - D - 1) * mu) * (lo - D) + (n - D) * (h + mu + 4 * D * mu * h)
    exc //= lo - D
    assert n * D < A * A
    return dict(n=n, D=D, A=A, exc=exc, L=n * (A - D) // (A * A - n * D))


def bits(x):
    return -(log2(x.numerator) - log2(x.denominator))


def rounds(R):
    E = F(1, 2 ** FIELD_BITS)
    cs, ts, out = CERTS[R], QUERIES[R], []
    for i, (c, t, fold) in enumerate(zip(cs, ts, FOLDS)):
        v = vals(c)
        out.append((f"L{i} fold ({fold} rounds)", (2 * v["L"] + 2 ** (fold - 1) * v["exc"]) * E))
        p = F(v["A"] - 1, v["n"]) ** t
        if i + 1 < len(cs):
            L1 = vals(cs[i + 1])["L"]
            out.append((f"L{i + 1} OOD point", comb(L1, 2) * c[0] * E))
            out.append((f"L{i} queries ({t}, grind {GRIND})", (p + (t + 1) * L1 * E) / 2 ** GRIND))
        else:
            out.append((f"L{i} queries ({t}, grind {GRIND})", p / 2 ** GRIND))
            out.append(("tail rounds", 2 * E))
    out.append(("outside the PCS, N/|E| with N <= 2^64", F(2 ** 64) * E))
    return out


def main():
    print(f"leanVM WHIR at 2^{MU} (folds {FOLDS}), |E| = 2^{FIELD_BITS}, query grind {GRIND} bits; Johnson regime, proven")
    for R in [1, 2, 3, 4]:
        r = rounds(R)
        worst = min(r, key=lambda x: bits(x[1]))
        per_query = [f"{-log2(vals(c)['A'] / vals(c)['n']):.2f}" for c in CERTS[R]]
        print(f"rate 1/{2 ** R}: queries {QUERIES[R]}, bits per query {per_query} (sqrt(rho) alone: {R / 2:.1f}); "
              f"proven {bits(worst[1]):.2f} bits, limited by {worst[0]}")
        print("   " + ", ".join(f"{name} {bits(x):.2f}" for name, x in r))


if __name__ == "__main__":
    main()
