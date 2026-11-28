#!/usr/bin/env python3
"""Write README.md / README.th.md as plain-text manuals with the licence at the end.

The first "## " section (Download) is dropped, links become their text, and markdown marks go.
Usage: make_manuals.py <output folder>
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = pathlib.Path(sys.argv[1])
LICENSE = (ROOT / "LICENSE").read_text(encoding="utf-8").strip()


def convert(markdown: str) -> str:
    lines, skip, sections = [], False, 0
    for line in markdown.splitlines():
        if line.startswith("## "):
            sections += 1
            skip = sections == 1
        if skip or "](README" in line:
            continue
        line = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r"\1", line)
        line = re.sub(r"^#+ ", "", line.replace("`", "").replace("**", ""))
        lines.append(line)
    text = re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()
    return text + "\n\n" + "-" * 40 + "\n\n" + LICENSE + "\n"


OUT.mkdir(parents=True, exist_ok=True)
for source, target in (("README.md", "OabiRemoteMac_README.txt"), ("README.th.md", "OabiRemoteMac_README_TH.txt")):
    (OUT / target).write_text(convert((ROOT / source).read_text(encoding="utf-8")), encoding="utf-8")
    print("wrote", OUT / target)
