#!/usr/bin/env python3
"""Comparable *production* source-line count for all three POC cores.

Counts lines containing executable code (nonempty, ignoring standalone and
inline comments), not tests, CLI comparators, build glue or packaging.
Zig embeds tests in source files; skip those test blocks. Nim/Go tests are
separate. The Zig rules source interleaves code and tests, so skip individual
test blocks instead of truncating at the first one.
"""
from __future__ import annotations

from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[2]
SOURCES = {
    "zig": [
        "src/core/board.zig",
        "src/core/move.zig",
        "src/core/rules.zig",
        "src/core/engine/minimax.zig",
        "src/core/engine/tt.zig",
        "src/core/engine/zobrist.zig",
    ],
    "nim": [
        "poc/nim/src/board.nim",
        "poc/nim/src/moves.nim",
        "poc/nim/src/rules.nim",
        "poc/nim/src/minimax.nim",
        "poc/nim/src/evaluation.nim",
        "poc/nim/src/transposition.nim",
        "poc/nim/src/zobrist.nim",
    ],
    "go": [
        "poc/go/core/board.go",
        "poc/go/core/moves.go",
        "poc/go/core/rules.go",
        "poc/go/core/search.go",
        "poc/go/core/evaluation.go",
        "poc/go/core/transposition.go",
        "poc/go/core/zobrist.go",
    ],
}


def count_lines(path: Path, language: str) -> int:
    lines = path.read_text().splitlines()
    count = 0
    in_block_comment = False
    in_zig_test = False
    brace_depth = 0
    for line in lines:
        s = line.strip()
        if language == "zig":
            # Zig tests are declarations with brace-delimited bodies.
            if not in_zig_test and s.startswith("test "):
                in_zig_test = True
                brace_depth = s.count("{") - s.count("}")
                continue
            if in_zig_test:
                brace_depth += s.count("{") - s.count("}")
                if brace_depth <= 0:
                    in_zig_test = False
                continue
        if language == "go":
            if in_block_comment:
                if "*/" in s:
                    in_block_comment = False
                    s = s.split("*/", 1)[1]
                else:
                    continue
            if "/*" in s:
                before, after = s.split("/*", 1)
                s = before
                if "*/" not in after:
                    in_block_comment = True
        marker = "#" if language == "nim" else "//"
        code = s.split(marker, 1)[0].strip()
        if code:
            count += 1
    return count


def main():
    data = {}
    for language, paths in SOURCES.items():
        counts = {p: count_lines(ROOT / p, language) for p in paths}
        data[language] = {"lines": sum(counts.values()), "files": counts}
        print(f"{language:4s}: {data[language]['lines']:5d} lines across {len(paths)} source files")
    print("Definition: nonblank noncomment core lines; excludes tests, CLI, CI, packaging.")
    print("JSON:", json.dumps(data))


if __name__ == "__main__":
    main()
