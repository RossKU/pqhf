#!/usr/bin/env python3
"""Proven soundness of RISC Zero's seal, counted as pqhf counts Stwo's, and the
parameters for 128 proven bits.

Counted with ../../soundness.py (the rule of stwo-one-transaction.md, "How the bits are
counted"): round-by-round bounds in the Johnson regime (BCHKS25, eprint 2025/2055, as the
S-two whitepaper applies them), the best Johnson parameter m >= 3, grinding credited as in
ethSTARK, layers of a recursion chain added by the union bound. RISC Zero's parameters are
passed as one layer each:

- L = 18 (2^18 rows of the recursion circuit), blowup 4 (b = 2), FRI folding by 16 (fold 4);
- secure field BabyBear^e, given by its size (e * log2 p bits);
- functions batched into the DEEP quotient: code 23 + data 128 base columns, accum 3 and
  check 4 extension columns (cols 23,128,5,0: soundness.py adds 2 to the third entry);
- constraint degree 5 (AIR_DEG); the logUp and composition constants are stwo-circuits'
  (RISC Zero's accumulator is a grand product, not logUp); neither round binds here;
- soundness.py folds down to degree 1; RISC Zero stops at degree 64 and sends the last
  polynomial. The extra rounds only add terms (conservative).
- RISC Zero has no proof of work: no grinding unless a row says so (a prover change).

A succinct receipt is a recursion chain: at least a segment proof (rv32im, 2^20 rows by
default) and its lift (the seal). Both are counted with the seal's columns and the same
field, blowup and queries (an assumption for the segment layer).

For comparison, RISC Zero's own calculator (risc0-zkp 3.0.6, src/prove/soundness.rs, the
older BCIKS20 bound, m = 16, error terms summed) is also printed.

Usage: python3 soundness128.py
"""
import importlib.util
import math
import sys
from pathlib import Path

sys.dont_write_bytecode = True
root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("pqhf_soundness", root / "soundness.py")
S = importlib.util.module_from_spec(spec)
spec.loader.exec_module(S)
S.AIR_DEG = 5                      # RISC Zero's maximum constraint degree

P = 15 * 2**27 + 1
LOG_P = math.log2(P)
COLS = (23, 128, 5, 0)
SEAL_L, SEGMENT_L = 18, 20


def layer(L, b, q, e, zq=0, **rp):
    c = S.layer(L, b, q, zq, 0, COLS, e=e, fold=4, rule="nominal", **rp)
    c["field_bits"] = e * LOG_P
    return c


def chain(b, q, e, zq=0, **rp):
    seal = S.proven(layer(SEAL_L, b, q, e, zq, **rp))[0]
    seg = S.proven(layer(SEGMENT_L, b, q, e, zq, **rp))[0]
    return S.union([seal, seg]), seal, seg


def show(name, b, q, e, zq=0, **rp):
    v, m, r = S.proven(layer(SEAL_L, b, q, e, zq, **rp))
    ch, _, seg = chain(b, q, e, zq, **rp)
    rr = "  ".join(f"{k} {x:.1f}" for k, x in r.items())
    pw = f"query PoW {zq}" if zq else "no PoW"
    if rp:
        pw += ", " + ", ".join(f"{k} PoW {x}" for k, x in rp.items())
    print(f"{name}: BabyBear^{e} (2^{e * LOG_P:.1f}), blowup {2**b}, {q} queries, {pw}")
    print(f"   seal layer: {rr}")
    print(f"   seal layer {v:.2f} (m = {m}, limited by {min(r, key=r.get)}); segment layer {seg:.2f}; "
          f"chain of the two {ch:.2f} proven bits")
    print()
    return ch


def min_q(b, e, target=128.0, zq=0, **rp):
    q = 1
    while chain(b, q, e, zq, **rp)[0] < target:
        q += 1
    return q


# ---------------------------------------------------------------- RISC Zero's own calculator

def r0_own(d, inv_rate, q, m=16.0):
    log_k = d * LOG_P
    rho = 1.0 / inv_rate
    n = 3 * d + 23 + 128
    h, dom = 2.0**SEAL_L, 2.0**SEAL_L * inv_rate
    alpha = (1 + 1 / (2 * m)) * math.sqrt(rho)
    rho_p = (h + 6) / dom
    m_p = math.ceil(1 / (6 * (alpha / math.sqrt(rho_p) - 1)))
    l_p = (m_p + 0.5) / math.sqrt(rho_p)
    e_pg = (m + 0.5)**7 / (3 * math.sqrt(rho)**3) * dom**2 / 2**log_k
    terms = [3 * 3 * h / 2**log_k, (n + 3.5) * e_pg, 33 * (dom + 1) * 16 * 3 / (math.sqrt(rho) * 2**log_k),
             alpha**q, l_p * n / 2**log_k, l_p * (4 * (h + 5) + h - 1) / 2**log_k]
    return -math.log2(sum(terms))


def main():
    show("Native (the seal as RISC Zero makes it)", 2, 50, 4)
    for e in (4, 5):
        v, m, r = S.proven(layer(SEAL_L, 2, 1000, e))
        low = {k: round(x, 1) for k, x in r.items() if x < 128}
        print(f"BabyBear^{e}: at any query count, rounds under 128 bits: {low}")
    print()
    q = min_q(2, 6)
    show("128 proven bits (used in RESULTS-128.md)", 2, q, 6)
    q20 = min_q(2, 6, zq=20)
    show("same, 20 bits of query grinding", 2, q20, 6, zq=20)
    q16 = min_q(4, 6)
    show("blowup 16", 4, q16, 6)
    for k in (2, 4, 8):
        need = 128 + math.log2(k / 2)
        qk = q
        while chain(2, qk, 6)[0] < need:
            qk += 1
        print(f"chain of {k} proofs (every segment, lift and join proof counts): about {qk} queries")
    print()
    print("RISC Zero's own calculator (BCIKS20, m = 16, terms summed):")
    print(f"   native: {r0_own(4, 4, 50):.1f} proven bits; BabyBear^6, blowup 4, {q} queries: "
          f"{r0_own(6, 4, q):.1f}")


if __name__ == "__main__":
    main()
