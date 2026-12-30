#!/usr/bin/env python3
"""Count nonblank/noncomment source, tests, comparator and configuration."""
import importlib.util
import json
import sys
sys.dont_write_bytecode = True
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("prior_count", ROOT / "poc/go/linecount.py")
prior = importlib.util.module_from_spec(spec)
spec.loader.exec_module(prior)
SOURCES = {**prior.SOURCES, "blood": ["poc/blood/core.blood", "poc/blood/search.blood"], "rust": ["poc/rust/src/lib.rs"], "odin": ["poc/odin/core.odin", "poc/odin/search.odin"], "d": ["poc/d/rules.d", "poc/d/search.d"],
           "compact": ["poc/zig-compact/rules.zig", "poc/zig-compact/search.zig"]}
TESTS = {
    "zig": ["src/core/engine_tests.zig"],
    "nim": ["poc/nim/tests/test_rules.nim", "poc/nim/tests/test_search.nim"],
    "go": ["poc/go/core/core_test.go"],
    "blood": ["poc/blood/core_tests.blood"],
    "rust": ["poc/rust/tests/engine.rs", "poc/rust/tests/cli.rs"],
    "odin": ["poc/odin/core_test.odin"],
    "d": ["poc/d/core_test.d"],
    "compact": ["poc/zig-compact/tests.zig", "poc/zig-compact/reference.zig"],
}
CLI = {"zig": "src/core/nim_compare.zig", "nim": "poc/nim/src/compare.nim",
       "go": "poc/go/cmd/compare/main.go", "blood": "poc/blood/main.blood", "rust": "poc/rust/src/main.rs", "odin": "poc/odin/main.odin", "d": "poc/d/main.d", "compact": "poc/zig-compact/main.zig"}
CONFIG = {"zig": [], "nim": [], "go": ["poc/go/go.mod"],
          "blood": ["poc/blood/package.blood", "poc/blood/blood-lint.json"], "rust": ["poc/rust/Cargo.toml"], "odin": [], "d": [], "compact": []}


def count(path, lang):
    return prior.count_lines(ROOT / path, lang)


def zig_embedded_tests(path):
    count_tests = 0
    depth = 0
    for line in (ROOT / path).read_text().splitlines():
        code = line.split("//", 1)[0].strip()
        if depth or code.startswith("test "):
            if code:
                count_tests += 1
            depth += code.count("{") - code.count("}")
    return count_tests


def zig_function_lines(name):
    """Count explicitly identified top-level minimax functions."""
    lines = (ROOT / "src/core/engine/minimax.zig").read_text().splitlines()
    depth = result = 0
    for line in lines:
        code = line.split("//", 1)[0].strip()
        if depth or code.startswith((f"pub fn {name}(", f"fn {name}(")):
            if code:
                result += 1
            depth += code.count("{") - code.count("}")
    return result


def main():
    report = {}
    for lang, files in SOURCES.items():
        report[lang] = {
            "core": sum(count(p, lang) for p in files),
            "tests": sum(count(p, lang) for p in TESTS[lang]),
            "comparator": count(CLI[lang], lang),
            "config": sum(count(p, lang) for p in CONFIG[lang]),
        }
        if lang == "zig":
            helpers = sum(zig_function_lines(n) for n in ("evaluateMaterial", "sidePositional"))
            timed = zig_function_lines("search")
            report[lang]["tests"] += sum(zig_embedded_tests(p) for p in files) + helpers
            report[lang]["core_raw"] = report[lang]["core"]
            report[lang]["core"] -= helpers + timed
            report[lang]["excluded_test_helpers"] = helpers
            report[lang]["excluded_timed_entrypoint"] = timed
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
