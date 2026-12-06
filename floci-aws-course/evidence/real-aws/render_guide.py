"""Instructor tool: build docs/student-guide/real-aws/02-deploy-the-app.md from its template.

The template holds the prose. Code comes from the answer key in infra-aws/, so the guide and the
answer key can't drift apart:
  {{file:app/network.tf}}              the whole file, as an hcl block (bash for .tftpl)
  {{block:app/variables.tf:region}}    one top-level block, e.g. variable "region" { ... }
  {{blocks:app/variables.tf:a,b}}      several top-level blocks in one hcl block

Usage, from the course root:  python -I evidence/real-aws/render_guide.py
"""
import re
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parents[2]
KEY = ROOT / "infra-aws"
TEMPLATE = Path(__file__).with_name("02-deploy-the-app.template.md")
OUT = ROOT / "docs/student-guide/real-aws/02-deploy-the-app.md"


def read(rel: str) -> str:
    return (KEY / rel).read_text(encoding="utf-8").rstrip("\n")


def top_blocks(text: str) -> dict[str, str]:
    """Top-level `variable "x" {` / `output "x" {` blocks with the comment lines just above them."""
    lines = text.splitlines()
    blocks, i = {}, 0
    while i < len(lines):
        m = re.match(r'^(variable|output) "([^"]+)" \{', lines[i])
        if not m:
            i += 1
            continue
        start = i
        while start > 0 and lines[start - 1].startswith("#"):
            start -= 1
        depth, j = 0, i
        while True:
            depth += lines[j].count("{") - lines[j].count("}")
            if depth == 0:
                break
            j += 1
        blocks[m.group(2)] = "\n".join(lines[start : j + 1])
        i = j + 1
    return blocks


def fence(code: str, lang: str) -> str:
    return f"```{lang}\n{code}\n```"


def render(match: re.Match) -> str:
    kind, arg = match.group(1), match.group(2)
    if kind == "file":
        lang = "bash" if arg.endswith(".tftpl") else "hcl"
        return fence(read(arg), lang)
    path, names = arg.split(":")
    blocks = top_blocks(read(path))
    missing = [n for n in names.split(",") if n not in blocks]
    if missing:
        raise SystemExit(f"{path}: no block named {missing}")
    return fence("\n\n".join(blocks[n] for n in names.split(",")), "hcl")


text = TEMPLATE.read_text(encoding="utf-8")
out = re.sub(r"\{\{(file|block|blocks):([^}]+)\}\}", render, text)
OUT.write_text(out, encoding="utf-8", newline="\n")
print(f"wrote {OUT.relative_to(ROOT)}")
