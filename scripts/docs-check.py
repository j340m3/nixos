#!/usr/bin/env python3
"""Check that relative Markdown links point at files that exist.

Only local links are checked; http(s), mailto, anchors and absolute paths are
ignored. All documentation is tracked, so a missing local target is always a
failure.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlparse

ROOT = Path(__file__).resolve().parents[1]

LINK_RE = re.compile(r"\[[^\]]*\]\(\s*(<[^>]+>|[^)\s]+)")
FENCE_RE = re.compile(r"^\s*(```|~~~)")


def markdown_files() -> list[Path]:
    files = [ROOT / "README.md", ROOT / "HOSTS.md", ROOT / "GLOSSARY.md"]
    files += sorted((ROOT / "docs").rglob("*.md"))
    return [f for f in files if f.is_file()]


def links(path: Path) -> list[tuple[int, str]]:
    found: list[tuple[int, str]] = []
    in_fence = False
    for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if FENCE_RE.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        for match in LINK_RE.finditer(line):
            target = match.group(1)
            if target.startswith("<") and target.endswith(">"):
                target = target[1:-1]
            found.append((lineno, target))
    return found


def main() -> int:
    broken: list[tuple[str, int, str]] = []

    for path in markdown_files():
        for lineno, raw in links(path):
            parsed = urlparse(raw)
            if parsed.scheme or raw.startswith(("#", "/")):
                continue
            target = unquote(parsed.path)
            if not target:
                continue
            resolved = (path.parent / target).resolve()
            if resolved.exists():
                continue
            broken.append((path.relative_to(ROOT).as_posix(), lineno, raw))

    for where, lineno, target in broken:
        print(f"{where}:{lineno}: missing link target: {target}")

    if broken:
        print(f"\n{len(broken)} broken relative link(s).", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
