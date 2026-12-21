#!/usr/bin/env python3
"""Stwo's field parts (the hash taken as native, so not counted), from results/stwo-field.txt.

Each run verifies the whole proof in one script and splits the units it uses: the script's
BLAKE2s work (transcript, proof of work, Merkle checks, context digest) is left out; the rest
is grouped into parts by the script's marks.

"Without X" is the cheaper of two measured forms in each part: the +3 form with X's work done
by #1195's opcodes in place (single OpFieldMul and OpFieldAdd for Dot; one OpFieldMul per set
bit for BitProduct, selector bits tested in the script when only known at run time; elements
read and concatenated for Gather), and the base form, the branch's scalar script, which has
none of the three. "(base)" marks where the base form is cheaper.

Usage: python3 summarize_field.py [file]
"""
import re
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
path = Path(sys.argv[1]) if len(sys.argv) > 1 else here / "results" / "stwo-field.txt"

FORMS = ["base", "three", "without-dot", "without-gather", "without-bitproduct"]
HEAD = ["Base", "+3", "Without Dot", "Without Gather", "Without BitProduct"]
PARTS = [
    ("setup", "Setup and query prologue (once)"),
    ("point", "Query points"),
    ("deep", "DEEP quotients"),
    ("fri", "FRI (points, twiddles, folds, last layer)"),
]


def part_of(label):
    if label.startswith("setup") or label == "query prologue":
        return "setup"
    if label == "query point":
        return "point"
    if label == "DEEP quotient":
        return "deep"
    if label.startswith("FRI") and "Merkle" not in label:
        return "fri"
    return None


runs = {}
cur = None
for line in path.read_text().splitlines():
    m = re.match(r"== (\w+) ([\w-]+)", line)
    if m:
        cur = (m.group(1), m.group(2))
        runs[cur] = {"parts": dict.fromkeys([k for k, _ in PARTS], 0), "ok": False, "rejected": 0, "field": None}
        continue
    r = runs[cur]
    if re.match(r"ONETX k=\s*\d+ .*result=Ok\(\(\)\)", line):
        r["ok"] = True
    elif line.startswith("ONETX tamper") and "Err(" in line:
        r["rejected"] += 1
    elif line.startswith("FIELD "):
        r["field"] = int(re.search(r" field=(\d+)", line).group(1))
    elif line.startswith("FSEG "):
        m = re.match(r"FSEG k=\d+ (.+?)\s+total=\s*\d+ hash=\s*\d+ field=\s*(\d+)", line)
        p = part_of(m.group(1))
        if p is None:
            assert int(m.group(2)) == 0, line
        else:
            r["parts"][p] += int(m.group(2))

M = lambda u: f"{u / 1e8:.2f}M"
for speed, title in [("generic", "without the 31-bit speedup (generic prices)"), ("speedup", "with the 31-bit speedup")]:
    P = {f: runs[(speed, f)]["parts"] for f in FORMS}
    for f in FORMS:
        r = runs[(speed, f)]
        assert sum(r["parts"].values()) == r["field"], (speed, f)
        assert r["ok"] and r["rejected"] == 10, (speed, f, r["ok"], r["rejected"])
    print(f"## {title}: script units (compute mass = units / 100)\n")
    print("| Part | " + " | ".join(HEAD) + " |")
    print("| --- |" + " --- |" * len(HEAD))
    tot = dict.fromkeys(FORMS, 0)
    for key, name in PARTS:
        cells = []
        for f in FORMS:
            u = P[f][key]
            if f.startswith("without"):
                if P["base"][key] < u:
                    u = P["base"][key]
                    cells.append(f"{u:,} (base)")
                else:
                    cells.append(f"{u:,}")
            else:
                cells.append(f"{u:,}")
            tot[f] += u
        print(f"| {name} | " + " | ".join(cells) + " |")
    print("| **Total** | " + " | ".join(f"{tot[f]:,}, **{M(tot[f])}**" for f in FORMS) + " |")
    print("| Extra over +3 | | | " + " | ".join(f"**+{M(tot[f] - tot['three'])}**" for f in FORMS[2:]) + " |")
    print()
print("Every run: the proof accepted, 10 tampered payloads rejected.")
