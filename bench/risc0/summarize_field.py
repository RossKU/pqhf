#!/usr/bin/env python3
"""Field parts only (the hash taken as native, so not counted): each part in base opcodes,
with OpFieldDot, OpGather and OpFieldBitProduct, and with the three less one, all measured
on the real proof (results/risc0-field.txt, or bench/sp1/field/sp1-field.txt), times the
part's count in the verifier.

"Without X" is the cheaper of two measured forms: the vector form with X's work done by base
opcodes in place (single OpFieldMul and OpFieldAdd for Dot; one OpFieldMul per set bit for
BitProduct; elements read and concatenated for Gather), and the base form (which has none of
the three); "(base)" marks where the base form is cheaper.

Usage: python3 summarize_field.py [file] [risc0|sp1]
"""
import re
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
path = Path(sys.argv[1]) if len(sys.argv) > 1 else here / "results" / "risc0-field.txt"
system = sys.argv[2] if len(sys.argv) > 2 else "risc0"

rows = {}
order = []
for line in path.read_text().splitlines():
    m = re.match(r"(.+?)\s+(Deg4|Tower)\s+(\w+)\s+units=\s*(\d+).*?count=\s*(\d+)", line)
    if m:
        part, mode, form, units, count = m.group(1).strip(), m.group(2), m.group(3), int(m.group(4)), int(m.group(5))
        rows[(part, mode, form)] = (units, count)
        if part not in order:
            order.append(part)

FORMS = [("noDot", "Dot"), ("noGather", "Gather"), ("noBitProduct", "BitProduct")]
enc = {"Deg4": "RISC Zero's x^4 = -11" if system == "risc0" else "SP1's x^4 = 3", "Tower": "2x2 re-encoding (fast path)"}

for mode in ("Deg4", "Tower"):
    print(f"{system}, {enc[mode]}: units per part; totals = units x count (compute mass = units / 100)")
    print(f"   {'part':34} {'count':>5} {'base':>11} {'+3':>11} " + " ".join(f"{'w/o ' + n:>18}" for _, n in FORMS))
    tot = {"base": 0, "vector": 0, **{f: 0 for f, _ in FORMS}}
    mech = {f: 0 for f, _ in FORMS}
    for part in order:
        base, count = rows[(part, mode, "base")]
        vec = rows[(part, mode, "vector")][0]
        cells = []
        tot["base"] += base * count
        tot["vector"] += vec * count
        for f, _ in FORMS:
            u = rows[(part, mode, f)][0]
            mech[f] += u * count
            best = min(u, base)
            tot[f] += best * count
            cells.append(f"{best:>11,}{' (base)' if base < u else '       '}")
        print(f"   {part:34} {count:>5} {base:>11,} {vec:>11,} " + " ".join(cells))
    print(f"   {'total (parts x counts)':34} {'':>5} {tot['base'] / 1e6:>10,.2f}M {tot['vector'] / 1e6:>10,.2f}M "
          + " ".join(f"{tot[f] / 1e6:>10,.2f}M       " for f, _ in FORMS))
    print(f"   {'  compute mass':34} {'':>5} {tot['base'] / 1e8:>10,.3f}M {tot['vector'] / 1e8:>10,.3f}M "
          + " ".join(f"{tot[f] / 1e8:>10,.3f}M       " for f, _ in FORMS))
    print("   without it, extra compute mass over +3: "
          + ", ".join(f"{n} +{(tot[f] - tot['vector']) / 1e8:,.3f}M" for f, n in FORMS)
          + "; the in-place forms alone: "
          + ", ".join(f"{n} +{(mech[f] - tot['vector']) / 1e8:,.3f}M" for f, n in FORMS))
    print()
