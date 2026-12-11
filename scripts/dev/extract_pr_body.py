#!/usr/bin/env python3
"""从 docs/pr/PR-N.md 中提取 ```markdown ... ``` 代码块作为 PR 正文。
用法：extract_pr_body.py <PR-N.md> <输出文件>"""
import sys

text = open(sys.argv[1], encoding="utf-8").read().replace("\r\n", "\n")
start = text.find("```markdown\n")
if start < 0:
    sys.exit("[ERROR] 未找到 ```markdown 代码块")
body_start = start + len("```markdown\n")
end = text.rfind("\n```")
if end <= body_start:
    sys.exit("[ERROR] 代码块未闭合")
body = text[body_start:end].strip() + "\n"
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write(body)
print(f"[OK] {len(body.splitlines())} 行 -> {sys.argv[2]}")
