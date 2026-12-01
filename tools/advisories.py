#!/usr/bin/env python3
"""Check docs/advisories.tsv and print its counts for docs/advisories.md.

  tools/advisories.py [VULN_JSON]

docs/advisories.tsv has one row for each of curl's security advisories. With VULN_JSON, curl's
list from https://curl.se/docs/vuln.json, it also checks that the table has every advisory in
the list and no other. Exits with 1 when a check fails.
"""
import collections
import csv
import json
import os
import sys

CLASSES = [
    ("memory", "Memory safety"),
    ("resource", "Resource limits"),
    ("tls", "TLS and certificates"),
    ("cleartext", "Clear text instead of TLS"),
    ("leak", "Data to the wrong party"),
    ("input", "Parsing and injection"),
    ("files", "Local files"),
    ("other", "Other"),
]
OUTCOMES = ["ruled out", "not affected", "affected", "unclear"]

here = os.path.dirname(os.path.abspath(__file__))
table = os.path.join(here, "..", "docs", "advisories.tsv")
rows = list(csv.DictReader(open(table, encoding="utf-8"), delimiter="\t"))
bad = []
for r in rows:
    if r["class"] not in dict(CLASSES):
        bad.append(r["advisory"] + ": class " + r["class"])
    if r["scope"] == "securl":
        if r["outcome"] not in OUTCOMES:
            bad.append(r["advisory"] + ": outcome " + r["outcome"])
        if not r["evidence"]:
            bad.append(r["advisory"] + ": no evidence")
    elif r["scope"] == "not in securl":
        if r["outcome"] or not r["evidence"]:
            bad.append(r["advisory"] + ": a feature securl does not have needs only its name")
    else:
        bad.append(r["advisory"] + ": scope " + r["scope"])
names = [r["advisory"] for r in rows]
for name, n in collections.Counter(names).items():
    if n > 1:
        bad.append(name + ": twice")
if len(sys.argv) > 1:
    listed = set()
    for e in json.load(open(sys.argv[1], encoding="utf-8")):
        listed.add(e["aliases"][0] if e.get("aliases") else e["id"])
    for name in sorted(listed - set(names)):
        bad.append(name + ": in curl's list, not in the table")
    for name in sorted(set(names) - listed):
        bad.append(name + ": in the table, not in curl's list")
for b in bad:
    print("FAIL " + b)
if bad:
    sys.exit(1)

count = collections.Counter()
for r in rows:
    key = "not in securl" if r["scope"] != "securl" else r["outcome"]
    count[(r["class"], key)] += 1
    count[("all", key)] += 1
    count[(r["class"], "total")] += 1
    count[("all", "total")] += 1
print("| Class | Advisories | Not in securl | Ruled out by Vx | Checked: not affected"
      " | Affected | Unclear |")
print("|---|---|---|---|---|---|---|")
for key, title in CLASSES + [("all", "**All**")]:
    cells = [str(count[(key, c)]) for c in ["total", "not in securl"] + OUTCOMES]
    print("| " + title + " | " + " | ".join(cells) + " |")
