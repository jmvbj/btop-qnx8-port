#!/usr/bin/env python3
"""Extract the ```markdown ... ``` block of docs/pr/PR-N.md as the pull request body.
Usage: extract_pr_body.py <PR-N.md> <output file>"""
import sys

text = open(sys.argv[1], encoding="utf-8").read().replace("\r\n", "\n")
start = text.find("```markdown\n")
if start < 0:
    sys.exit("[ERROR] no ```markdown block")
body_start = start + len("```markdown\n")
end = text.rfind("\n```")
if end <= body_start:
    sys.exit("[ERROR] unterminated block")
body = text[body_start:end].strip() + "\n"
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write(body)
print(f"[OK] {len(body.splitlines())} lines -> {sys.argv[2]}")
