#!/usr/bin/env python3
"""Whole-verifier estimate for leanVM at 128 proven bits, from its verifier's counts and the measured parts.

Counts: results/rate<R>/leanvm-counts.txt, leanVM's verify_execution on a leaf aggregate of 1,300 leanXMSS
signatures at rate 1/2^R (every rate is 128.0 proven bits: soundness_leanvm.py). Measured prices:
results/leanvm-field.txt (E and K products in four script forms, on the verifier's values) and
results/leanvm-parts.txt (Keccak-f in script). Everything else is a model, priced from the opcodes' formulas:

* the hash: Merkle hashing is Keccak-256 of bytes and goes to the prototype's native Keccak-256
  (OpKeccak256 for a leaf, OpHashChain or OpMerkleMultiVerify with the Keccak tag: 1,000 per OpKeccak256 call,
  3,000 units per 136-byte block, 100 per hash in OpMerkleMultiVerify; bench/proto/RESULTS.md). The
  Fiat-Shamir transcript is a duplex sponge on the raw Keccak-f[1600] state (overwrite mode, capacity
  carried), which a Keccak-256 hash opcode cannot compute: it stays in script (measured price) unless the
  prototype's OpKeccakF1600 is used (2,000 units).
* the binary fast path: the prototype's prices (bench/proto/RESULTS.md): 250 units per GF(2^64) product in
  the opcodes' generic formulas, OpFieldMul 2,900 + 250 per base product, a vector element 10 + 44 * 250 / 80
  per base product (E x E is 13 base products, E x K 3, K x K 1): 6,150 (+24 for the output), 1,797, 422
  and 147 units, as measured there.
* additions: OpXor with both operands picked (74 units on E); inside an inner product they are part of it.
* the bytecode pass: 2,419,497 weights looked up by position and summed, at the cheapest of the three ways
  measured in results/leanvm-field.txt (on a synthetic table of the real size) that the opcodes allow.
* inversions are of constants only (the subspace normalizers): none in script.
Units are script units; execution compute mass = units / 100; a block holds 500,000 (one transaction may
use a whole block: compute 500,000, transient 1,000,000).

against_three() is the benchmark's column: the field parts only (the hash native and left out), #1195's
opcodes with the three (OpFieldDot, OpGather, OpFieldBitProduct) and with each one of them removed. Products
at the scripted parts' per-product prices (results/leanvm-field.txt, including the vector form without
OpGather); the bytecode pass's lookups at the price measured there on a synthetic table of the real size,
the cheapest way the opcodes allow; additions and table copies as above.
"""
import re
from collections import defaultdict
from pathlib import Path

here = Path(__file__).resolve().parent
res = here / "results"
BLOCK = 500_000
TABLE_PICK = 131_072 + 16_384  # one copy of each lookup table per batch of products (table form)
# sites whose products are chained or elementwise (OpFieldBitProduct); the rest are inner products (OpFieldDot)
CHAIN = {"eq_eval", "padding_weight", "index_mle", "whir induced_weight", "powers", "whir terminal weights", "whir subspace", "eq_kernel"}
# the prototype's measured prices (bench/proto/RESULTS.md)
KECCAK_F_OP, KECCAK_BLOCK, KECCAK256_FIXED, MERKLE_PER_HASH, OUT32 = 2_000, 3_000, 1_000, 100, 32
BIN_MUL = 250


def counts(rate, bytecode_pass=True):
    c = defaultdict(int)
    text = (res / f"rate{rate}" / "leanvm-counts.txt").read_text()
    for line in text.splitlines():
        if not line.startswith("COUNT"):
            continue
        phase, site, kind, n = [x.strip() for x in line[6:].split("|")]
        if phase.startswith("9") and not bytecode_pass:
            continue
        n = int(n)
        c[kind] += n
        if kind in ("E*E", "E^2", "E*K", "K*K", "K^2"):
            c["chain " + kind if site in CHAIN else "inner " + kind] += n
        if kind == "E+E":
            c["E+E chain" if site in CHAIN else "E+E inner"] += n
        if kind == "keccak-f":
            c[{"merkle leaf": "keccak leaf", "merkle pair": "keccak pair"}.get(site, "keccak transcript")] += n
    c["proof bytes"] = int(re.search(r"VM proof (\d+) bytes", text).group(1))
    vals = (res / f"rate{rate}" / "leanvm-values.json").read_text()
    c["lookups"] = int(re.search(r'"nonzero":(\d+)', vals).group(1))
    c["groups"] = int(re.search(r'"groups":(\d+)', vals).group(1))
    cfg = re.search(r'"folds":\[([^\]]*)\],"log_inv_rates":\[([^\]]*)\],"queries":\[([^\]]*)\]', vals)
    folds, rates, queries = ([int(x) for x in g.split(",")] for g in cfg.groups())
    left, depths = 26, []
    for f, r in zip(folds, rates):
        left -= f
        depths.append(left + r)
    c["path hashes"] = sum(q * d for q, d in zip(queries, depths))  # without shared nodes
    c["queries"] = sum(queries)
    # the bytecode pass: its lookups and their sums are E+E of phase 9 beyond the group and block sums
    if bytecode_pass:
        c["E+E inner"] -= c["lookups"]
    else:
        c["lookups"] = c["groups"] = 0
    return c


field = (res / "leanvm-field.txt").read_text()
part = {}
for m in re.finditer(r"^PART (.+?)\s+\| (\w+) \| units=(\d+) per_product=(\d+)(.*)$", field, re.M):
    name = m.group(1).split(" (")[0].split(",")[0]
    extra = dict(re.findall(r"(pattern_bytes|batches)=(\d+)", m.group(5)))
    part[(name, m.group(2))] = dict(units=int(m.group(3)), per=int(m.group(4)),
                                    patterns=int(extra.get("pattern_bytes", 0)), batches=int(extra.get("batches", 0)))
single = {k: int(v) for k, v in re.findall(r"(OpFieldMul E|OpFieldMul K|OpFieldAdd E|OpXor E)=(\d+)", field)}
kparts = (res / "leanvm-parts.txt").read_text()
keccak = {f: int(re.search(rf"level 0 .*? {f} units=.*?units_per_keccak_f=(\d+)", kparts).group(1)) for f in ["Base", "Gather"]}

lookup = {m.group(1): float(m.group(2)) for m in re.finditer(r"^LOOKUP (\w+) \|.*? per_lookup=([\d.]+)", field, re.M)}
tensor, row = "fold weights", "row fold"
ADD_E, ADD_K = single["OpXor E"] + 2 * 24, 2 + 3 * 8


def marginal(p, n):
    """A table-form part per product: its batches' table copies taken out (charged per batch), the index
    vectors it writes into the script charged as picked copies (1 unit per byte)."""
    return (p["units"] - p["batches"] * TABLE_PICK + p["patterns"]) / n


def elem(muls):  # a vector element on the fast path (the prototype's prices in the opcodes' generic formula)
    return 10 + 44 * muls * BIN_MUL // 80


# prices: products (E x E, E x K, K x K) for inner-product and chain sites, the per-call cost a chain product
# pays without OpFieldBitProduct, whether sums inside inner products are free, and table batches
GENERIC = {
    "base": dict(ee=min(part[(tensor, "BaseE")]["per"], part[(tensor, "BaseK")]["per"]),
                 ek=(part[(row, "BaseK")]["units"] - 31 * part[(tensor, "BaseK")]["per"]) / 32, kk=single["OpFieldMul K"]),
    "vector": dict(ee=part[(tensor, "Vector")]["per"], ek=part[(row, "Vector")]["per"], kk=part[(row, "Vector")]["per"] / 3),
    "table": dict(ee=marginal(part[(tensor, "Table")], 124), ek=marginal(part[(row, "Table")], 64),
                  kk=marginal(part[(row, "Table")], 64) / 3),
}
FAST = {
    "base": dict(ee=2900 + 13 * BIN_MUL, ek=2900 + 13 * BIN_MUL, kk=2900 + BIN_MUL),
    "vector": dict(ee=elem(13), ek=elem(3), kk=elem(1)),
}


def verifier(c, fast, have, perm_opcode=False, native_hash=True):
    """Units of the whole verifier with the opcodes in `have` (a set of names) and a native Keccak-256
    (native_hash=False: every Keccak-f in script, the measured price)."""
    prices = FAST if fast else GENERIC
    vec = "Dot" in have or "BitProduct" in have
    forms = [prices["base"]] + ([prices["vector"]] if vec else []) + ([prices["table"]] if "Gather" in have and not fast else [])
    best = {k: min(f[k] for f in forms) for k in ("ee", "ek", "kk")}
    table = "Gather" in have and not fast and best["ee"] == prices["table"]["ee"]
    rows = {}
    for kind, key in (("E*E", "ee"), ("E^2", "ee"), ("E*K", "ek"), ("K*K", "kk"), ("K^2", "kk")):
        for where in ("inner", "chain"):
            n, p = c[f"{where} {kind}"], best[key]
            # without one of the two vector opcodes, its sites take the other: a chain product one OpFieldDot
            # call each (3,600), an inner product's sum by OpXor
            if vec and not table and best[key] == prices["vector"][key]:
                if where == "chain" and "BitProduct" not in have:
                    p += 3600
                if where == "inner" and "Dot" not in have:
                    p += ADD_E
            rows["products"] = rows.get("products", 0) + n * p
    free_sums = vec or table
    rows["additions"] = c["E+E chain"] * ADD_E + (0 if free_sums else c["E+E inner"] * ADD_E) + c["K+K"] * ADD_K
    ways = ["Piece", "Payload"] + (["Gather"] if "Gather" in have else [])
    rows["bytecode lookups"] = c["lookups"] * min(lookup[w] for w in ways)
    if table:
        rows["table copies"] = 3 * c["keccak transcript"] * TABLE_PICK  # three batches per transcript permutation (model)
    rows["transcript Keccak-f"] = c["keccak transcript"] * (KECCAK_F_OP if perm_opcode else keccak["Gather" if "Gather" in have else "Base"])
    if not native_hash:
        rows["Merkle Keccak-f in script"] = (c["keccak leaf"] + c["keccak pair"]) * keccak["Gather" if "Gather" in have else "Base"]
    elif "MerkleMultiVerify" in have:  # shared nodes hashed once, 100 units per hash
        rows["Merkle Keccak-256"] = (c["keccak leaf"] + c["keccak pair"]) * KECCAK_BLOCK + (c["queries"] + c["keccak pair"]) * MERKLE_PER_HASH
    else:  # one OpHashChain per path
        rows["Merkle Keccak-256"] = (c["keccak leaf"] + c["path hashes"]) * KECCAK_BLOCK + c["queries"] * (KECCAK256_FIXED + OUT32)
    return rows


ALL7 = {"Dot", "Gather", "BitProduct", "BatchInv", "Fold", "MerkleMultiVerify", "Reduce"}


def mass(units):
    return units / 100


def show(label, rows):
    t = sum(rows.values())
    share = ", ".join(f"{k} {100 * v / t:.0f}%" for k, v in sorted(rows.items(), key=lambda kv: -kv[1]) if v / t >= 0.01)
    print(f"  {label:58} {mass(t) / 1e6:10,.2f}M compute mass ({mass(t) / BLOCK:8,.1f} blocks); {share}")
    return t


def main():
    print("measured prices (units): OpFieldMul E {OpFieldMul E:,}, K {OpFieldMul K:,}; OpFieldAdd E {OpFieldAdd E:,}; OpXor E {OpXor E}".format(**single))
    for name, p in GENERIC.items():
        print(f"  generic {name:7} E x E {p['ee']:>12,.0f}  E x K {p['ek']:>12,.0f}  K x K {p['kk']:>10,.0f}")
    for name, p in FAST.items():
        print(f"  fast    {name:7} E x E {p['ee']:>12,.0f}  E x K {p['ek']:>12,.0f}  K x K {p['kk']:>10,.0f}   (prototype)")
    print(f"  Keccak-f in script: {keccak['Base']:,} (base), {keccak['Gather']:,} (OpGather unpacking); native: {KECCAK_BLOCK:,} per block, OpKeccakF1600 {KECCAK_F_OP:,} (prototype)")
    for rate in [4, 2]:
        c = counts(rate)
        print(f"\nrate 1/{2 ** rate}: proof {c['proof bytes']:,} bytes; " + ", ".join(f"{k} {c[k]:,}" for k in sorted(c)))
        for fast in (False, True):
            print(f" {'binary fast path (prototype prices)' if fast else 'generic binary prices'}, native Keccak-256 for the Merkle trees:")
            base = show("#1195 base opcodes", verifier(c, fast, set()))
            show("all 7, every Keccak-f in script (no hash opcode)", verifier(c, fast, ALL7, native_hash=False))
            all7 = show("all 7", verifier(c, fast, ALL7))
            show("all 7, and a Keccak-f permutation opcode (model)", verifier(c, fast, ALL7, perm_opcode=True))
            show("the same without the bytecode pass (model)", verifier(counts(rate, False), fast, ALL7, perm_opcode=True))
            for op in ["Dot", "Gather", "BitProduct", "BatchInv", "Fold", "MerkleMultiVerify", "Reduce"]:
                t = sum(verifier(c, fast, ALL7 - {op}).values())
                print(f"    without {op:18} {mass(t - all7) / 1e6:+12,.3f}M compute mass")
            for op in ["Dot", "Gather", "BitProduct"]:
                t = sum(verifier(c, fast, {op}).values())
                print(f"    base + {op:19} alone saves {mass(base - t) / 1e6:12,.2f}M")
        data = c["lookups"] * 2 + c["groups"] * (8 + 2)
        print(f" bytes: proof {c['proof bytes']:,} (transient {4 * c['proof bytes']:,}); the bytecode the pass reads (positions as u16, "
              f"values and group sizes) {data:,} (transient {4 * data:,} = {4 * data / 1e6:.1f} blocks); lookup tables 147,456 (table form)")


def one_transaction():
    """Steps toward one transaction (compute 500,000, transient 1,000,000), all 7 opcodes, a native hash and
    the binary fast path (prototype prices); every step past the first is a model. Transient counts the
    proof (and the bytecode the pass reads), 4 per byte; the verifier script's own bytes are not counted."""
    print("\none transaction: all 7, native hash, binary fast path (prototype prices); compute / transient (proof bytes only)")
    print(f"  {'rate':6} {'queries':22} {'proof B':>8} {'prover peak':>11} | {'as is':>17} | {'+ Keccak-f opcode':>17} | "
          f"{'+ bytecode commitment':>28} | {'+ Karatsuba kernel':>18}")
    for rate in [1, 2, 3, 4]:
        c, c0 = counts(rate), counts(rate, False)
        run = (res / f"rate{rate}" / "run.txt").read_text().split()
        q = [int(x) for x in re.search(r'"queries":\[([^\]]*)\]', (res / f"rate{rate}" / "leanvm-values.json").read_text()).group(1).split(",")]
        data = c["lookups"] * 2 + c["groups"] * (8 + 2)
        s0 = sum(verifier(c, True, ALL7).values())
        s1 = sum(verifier(c, True, ALL7, perm_opcode=True).values())
        # a fixed WHIR commitment to the 2^23-word bytecode, opened at the bus point with level 0's queries:
        # its leaves (64 words), its paths (depth 17 + R), each leaf folded by the level's weights
        q0, depth = q[0], 17 + rate
        shared = q0.bit_length() - 1
        pairs = q0 * (depth - shared) + (1 << shared) - 1
        open_units = q0 * 4 * KECCAK_BLOCK + pairs * (KECCAK_BLOCK + MERKLE_PER_HASH) + q0 * (3600 + 64 * elem(3))
        open_bytes = q0 * 512 + q0 * (depth - shared) * 32
        s2 = sum(verifier(c0, True, ALL7, perm_opcode=True).values()) + open_units
        # a cubic-extension kernel by Karatsuba: an E x E element as 6 base products
        ee = c0["E*E"] + c0["E^2"]
        s3 = s2 - ee * (elem(13) - elem(6))
        cell = lambda u, b: f"{mass(u) / 1e3:>8,.0f}K / {4 * b / 1e3:>6,.0f}K"
        print(f"  1/{2 ** rate:<4} {str(q):22} {c['proof bytes']:>8,} {int(run[2]) / 1e6:>8.1f} GB | {cell(s0, c['proof bytes'] + data)} | "
              f"{cell(s1, c['proof bytes'] + data)} | {cell(s2, c['proof bytes'] + open_bytes)} (+{open_bytes / 1e3:.0f} KB) | "
              f"{cell(s3, c['proof bytes'] + open_bytes)}")


NOGATHER = dict(ee=part[(tensor, "VectorNoGather")]["per"], ek=part[(row, "VectorNoGather")]["per"],
                kk=part[(row, "VectorNoGather")]["per"] / 3)
THREE = {"Dot", "Gather", "BitProduct"}


def field_parts(c, have):
    """Units of leanVM's field arithmetic with #1195's opcodes and those of the three in `have`, at the
    generic binary prices; the hash is left out. Products at the per-product price of the scripted parts
    (the cheapest form `have` allows); additions, the bytecode pass's lookups and the table copies counted."""
    vec = "Dot" in have or "BitProduct" in have
    forms = [GENERIC["base"]]
    if vec:
        forms.append(GENERIC["vector"] if "Gather" in have else NOGATHER)
    if "Gather" in have:
        forms.append(GENERIC["table"])
    best = {k: min(f[k] for f in forms) for k in ("ee", "ek", "kk")}
    table = "Gather" in have and best["ee"] == GENERIC["table"]["ee"]
    rows = defaultdict(float)
    for kind, key in (("E*E", "ee"), ("E^2", "ee"), ("E*K", "ek"), ("K*K", "kk"), ("K^2", "kk")):
        for where in ("inner", "chain"):
            p = best[key]
            if vec and not table and best[key] != GENERIC["base"][key]:
                if where == "chain" and "BitProduct" not in have:
                    p += 3600  # a chain product as a length-1 OpFieldDot call
                if where == "inner" and "Dot" not in have:
                    p += ADD_E  # an inner product's sum by OpXor
            rows["products"] += c[f"{where} {kind}"] * p
    rows["additions"] = c["E+E chain"] * ADD_E + (0 if (vec or table) else c["E+E inner"] * ADD_E) + c["K+K"] * ADD_K
    ways = ["Piece", "Payload"] + (["Gather"] if "Gather" in have else [])
    way = min(ways, key=lambda w: lookup[w])
    rows["bytecode lookups"] = c["lookups"] * lookup[way]
    if table:
        rows["table copies"] = 3 * c["keccak transcript"] * TABLE_PICK  # three batches per transcript permutation (model)
    return rows, way


def native_hash(c):
    """Units of the hash with the prototype's Keccak opcodes (OpKeccakF1600 for the transcript, OpKeccak256 for
    the leaves, OpHashChain with the Keccak tag per path; OpMerkleMultiVerify is not one of the three)."""
    leaves = c["queries"] * (KECCAK256_FIXED + OUT32) + c["keccak leaf"] * KECCAK_BLOCK
    paths = c["path hashes"] * KECCAK_BLOCK + c["queries"] * OUT32
    return c["keccak transcript"] * KECCAK_F_OP + leaves + paths


def against_three():
    print("\nagainst the three (field parts only: the hash native and left out; generic binary prices)")
    print("  unit prices: products " + ", ".join(f"{n} E x E {p['ee']:,.0f} E x K {p['ek']:,.0f}" for n, p in
                                                 [("base", GENERIC["base"]), ("vector", GENERIC["vector"]),
                                                  ("vector without OpGather", NOGATHER), ("table", GENERIC["table"])]))
    print("  bytecode lookups, per lookup and its sum: " + ", ".join(f"{w} {u:,.1f}" for w, u in lookup.items()))
    for rate in [4, 2]:
        c = counts(rate)
        print(f" rate 1/{2 ** rate}:")
        base, way = field_parts(c, set())
        t0 = show(f"field parts, base opcodes only (lookups: {way})", dict(base))
        three, way = field_parts(c, THREE)
        t3 = show(f"field parts, + Dot, Gather, BitProduct (lookups: {way})", dict(three))
        for op in ["Dot", "Gather", "BitProduct"]:
            rows, way = field_parts(c, THREE - {op})
            t = sum(rows.values())
            diff = {k: rows.get(k, 0) - three.get(k, 0) for k in {**three, **rows}}
            parts = ", ".join(f"{k} {mass(v) / 1e6:+,.3f}M" for k, v in sorted(diff.items(), key=lambda kv: -abs(kv[1])) if v)
            print(f"    without {op:12} {mass(t - t3) / 1e6:+12,.3f}M compute mass (lookups: {way}){'; ' + parts if parts else ''}")
        print(f"    base opcodes only        {mass(t0 - t3) / 1e6:+12,.3f}M compute mass")
        print(f"  hash, native (OpKeccakF1600, OpKeccak256, OpHashChain with Keccak-256; not in the totals): "
              f"{mass(native_hash(c)) / 1e6:,.3f}M compute mass")
        s0 = sum(verifier(c, False, THREE, native_hash=False).values())
        s1 = sum(verifier(c, True, THREE, native_hash=False).values())
        print(f"  whole verifier, the three, every Keccak-f in script (model): {mass(s0) / 1e6:,.2f}M compute mass "
              f"({mass(s0) / BLOCK:,.1f} blocks); with the binary fast path (prototype prices) {mass(s1) / 1e6:,.2f}M "
              f"({mass(s1) / BLOCK:,.1f} blocks)")
        w0 = t3 + native_hash(c)
        w1 = sum(verifier(c, True, THREE, perm_opcode=True).values())
        print(f"  whole verifier, the three and the Keccak opcodes (model): {mass(w0) / 1e6:,.2f}M compute mass "
              f"({mass(w0) / BLOCK:,.1f} blocks); with the binary fast path (prototype prices) {mass(w1) / 1e6:,.2f}M "
              f"({mass(w1) / BLOCK:,.1f} blocks)")


if __name__ == "__main__":
    main()
    one_transaction()
    against_three()
