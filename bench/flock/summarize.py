#!/usr/bin/env python3
"""Whole-verifier estimate for Flock (model) from its verifier's own counts and the measured
parts: #1195's base opcodes against OpFieldDot, OpGather and OpFieldBitProduct, with SHA-256
(Flock's Merkle and transcript hash here) as the native OpSHA256.

Products are priced as the parts measured them: OpFieldMul (base) or one OpFieldDot /
OpFieldBitProduct element (vector) per GF(2^128) product; a GF(2^256) product is Flock's
Karatsuba (3 products, in its count) plus one product by the constant x^-1. Inverses of
challenge-dependent values are witnesses checked with one OpFieldMul in both columns (the 32
proof-independent ones are constants). Additions are OpXor (40 units with their stack moves),
free inside OpFieldDot. Hashing as measured (OpSHA256 Merkle openings, transcript squeezes).
Two separate lines: GF(2^128) products by OpGather byte-table lookups (measured per product in a
batch of 127, plus two table copies per challenge, since a round's products wait for it) and the
prototype's binary fast path (bench/proto/RESULTS.md: 3,516 units per OpFieldMul, 340 per OpFieldDot
element over GF(2^128)).
"""
import math
import re
from pathlib import Path

res = Path(__file__).resolve().parent / "results"
BLOCK = 500_000
MUL, DOT = 2_536_718, 1_393_665  # OpFieldMul, one more OpFieldDot element, GF(2^128) (field-prices.txt)
ADD = 40
CONST_INV = 32
TABLE_COPY = (2 << 16) + 16 * 256 * 16  # picking the two lookup tables for a batch: 1 unit per byte
FAST_MUL, FAST_DOT = 3_516, 340  # the prototype's binary fast path over GF(2^128), measured

parts = (res / "flock-parts.txt").read_text()
m_sha = int(re.search(r"Merkle opening, OpSHA256/OpCat.*?base\s+(\d+) units", parts).group(1))
sq = [tuple(map(int, m)) for m in re.findall(r": (\d+) bytes absorbed, (\d+) bytes out: (\d+) units", parts)]
per_byte = min(u / (a * math.ceil(o / 32)) for a, o, u in sq)
# measured: GF(2^128) products by OpGather tables, per product in a batch of 127 (table copies included)
TABLE = int(re.search(r"127 products in one batch: \d+ units, (\d+) per product", parts).group(1))

def load(fn):
    ls = (res / fn).read_text().splitlines()
    proof = int(re.search(r"proof (\d+) bytes", ls[0]).group(1))
    comm = int(re.search(r"commitment (\d+) bytes", ls[0]).group(1))
    h = next(i for i, l in enumerate(ls) if l.startswith("phase"))
    nm = ls[h].split()[1:]
    ph = [(l.split()[0], dict(zip(nm, map(int, l.split()[1:])))) for l in ls[h + 1:]]
    return proof, comm, ls[2], ph, {n: sum(p[n] for _, p in ph) for n in nm}

for fn, name in (("flock-counts-256-slim-x0.txt", "Slim (rate 1/4, the largest blowup Flock's configs offer)"),
                 ("flock-counts-256-fast-x0.txt", "Fast (rate 1/2, the default)")):
    proof, comm, lig, ph, T = load(fn)
    mx = next(p for n, p in ph if "matrix" in n)
    P = T["muls"] + T["F256_muls"]
    inv = T["invs"] - CONST_INV
    lv = [(p["leaf_calls"], (p["leaf_compr"] // p["leaf_calls"]) * 64 - 9, p["pair_calls"] // p["leaf_calls"]) for _, p in ph if p["leaf_calls"]]
    merkle = sum(q * (leaf + path * (m_sha - 736) / 5) for q, leaf, path in lv)
    hashing = merkle + T["sha_bytes"] * per_byte + T["pow"] * 200
    print(f"{name}: 256 BLAKE3 compressions, m = 22; proof {proof:,} B + commitment {comm:,} B")
    print(f"  {lig}")
    print(f"  {T['muls']:,} GF(2^128) products, {T['F256_muls']:,} GF(2^256) products among them, {T['invs']} inversions ({inv} challenge-dependent), "
          f"{T['adds']:,} additions ({mx['adds']:,} in the R1CS matrix evaluation, with {mx['muls']:,} products), {T['leaf_calls']} SHA-256 leaves, "
          f"{T['pair_calls']} nodes, {T['sha_calls']} transcript hashes ({T['sha_bytes']:,} B), {T['pow']} PoW, {T['phi8']} phi8 lookups")
    def put(label, units):
        print(f"  {label:62} {units / 1e9:10.3f}G units = {units / 100 / 1e6:9.2f}M compute mass = {units / 100 / BLOCK:9.1f} blocks")
    base = P * MUL + inv * MUL + T["adds"] * ADD + hashing
    vec = P * DOT + inv * MUL + max(T["adds"] - P, 0) * ADD + hashing
    put("#1195 base opcodes, native SHA-256", base)
    put("+ OpFieldDot, OpGather, OpFieldBitProduct, vector form", vec)
    put("  without OpFieldDot (model)", vec + P * (ADD + 700 / 16))
    put("  without OpFieldBitProduct (model, at most)", vec + 0.4 * P * 3600)
    put("  without OpGather, as the vector form uses it (3 phi8 lookups by OpSubstr)", vec)
    draws = T["squeezes"] - T["pow"]  # challenges: each a round whose products wait for it
    table = P * TABLE + 2 * draws * TABLE_COPY + inv * TABLE + T["adds"] * ADD + hashing
    put("products by OpGather tables (measured price, model total)", table)
    put("  without OpGather: back to OpFieldDot (model)", vec - table)
    put("binary fast path, + the three (model, prototype prices)", P * FAST_DOT + inv * FAST_MUL + max(T["adds"] - P, 0) * ADD + hashing)
    put("  of which the R1CS matrix evaluation (its O(nnz) additions)", mx["adds"] * ADD)
    print(f"  hashing {hashing / 1e6:.2f}M units ({100 * hashing / vec:.4f}% of the vector total); "
          f"Dot+BitProduct save {100 * (1 - vec / base):.1f}%; a table product {MUL / TABLE:.0f}x cheaper than OpFieldMul, {DOT / TABLE:.0f}x than a Dot element")
    print()

# Proven bits by the common rule (union bound, grinding credited), for information.
def union(lig, other=100):
    return -math.log2(other * 2.0 ** -128 + sum(2.0 ** -b for b in lig))
slim = [128.3, 128.4, 128.5, 129.3, 128.4, 128.8, 130.2, 128.4, 128.8]
fast = [128.2, 128.9, 128.9, 128.3, 128.4, 128.5, 129.3, 128.4, 128.8]
print(f"proven bits, union bound over 109 PoW sites (100 at < 2^-128 each, Flock's rule; 9 Ligerito terms from its m22 configs): "
      f"Slim {union(slim):.1f}, Fast {union(fast):.1f} (Flock's own per-component count: 128)")
