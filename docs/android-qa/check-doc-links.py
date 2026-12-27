#!/usr/bin/env python3
"""Check repository-relative Markdown links/HTML image sources in QDone guides.
Run from any directory. Offline: HTTP links and intra-page anchors are excluded.
"""
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

root = Path(__file__).resolve().parents[2]
files = [root / "README.md", root / "CHANGELOG.md", root / "AGENTS.md",
         root / "AGENT_ENTRYPOINT_RU.md", root / "tool/brand/README.md"]
files += sorted((root / "docs").rglob("*.md"))
errors = []
total = 0
for document in files:
    fenced = False
    for number, line in enumerate(document.read_text(encoding="utf-8").splitlines(), 1):
        if line.lstrip().startswith(("```", "~~~")):
            fenced = not fenced
            continue
        if fenced:
            continue
        refs = re.findall(r'\]\(([^ )]+)(?:\s+"[^"]*")?\)', line)
        refs += re.findall(r'<(?:img|a)\b[^>]*\b(?:src|href)=["\']([^"\']+)["\']', line)
        for ref in refs:
            url = urlsplit(ref.strip("<>"))
            if not url.path or url.scheme or url.netloc:
                continue
            total += 1
            path = ((root if url.path.startswith("/") else document.parent) /
                    unquote(url.path).lstrip("/")).resolve()
            if not path.is_relative_to(root) or not path.exists():
                errors.append(f"{document.relative_to(root)}:{number}: {ref}")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"OK: {total} local references in {len(files)} Markdown files.")
