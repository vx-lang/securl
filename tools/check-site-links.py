#!/usr/bin/env python3
"""Check that every relative link and image of the built site points to a file that exists.

  tools/check-site-links.py _site

Links to other sites, and anchors within a page, are not checked. Exits with 1 when a link is
broken.
"""
import os
import re
import sys

site = sys.argv[1]
broken = []
count = 0
for root, _dirs, files in os.walk(site):
    for name in files:
        if not name.endswith(".html"):
            continue
        page = os.path.join(root, name)
        text = open(page, encoding="utf-8", errors="replace").read()
        for link in re.findall(r'(?:href|src)="([^"]*)"', text):
            link = link.split("#")[0].split("?")[0]
            if not link or ":" in link or link.startswith("//"):
                continue
            count += 1
            if link.startswith("/"):
                # The site is served under /securl/.
                target = os.path.join(site, link[len("/securl/"):]) if link.startswith("/securl/") else None
            else:
                target = os.path.normpath(os.path.join(root, link))
            if target and os.path.isdir(target):
                target = os.path.join(target, "index.html")
            if target is None or not os.path.exists(target):
                broken.append("%s: %s" % (os.path.relpath(page, site), link))

for b in sorted(set(broken)):
    print("broken link in", b)
print("%d links, %d broken" % (count, len(set(broken))))
sys.exit(1 if broken else 0)
