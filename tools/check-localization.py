#!/usr/bin/env python3
"""Validate the DNS Swap localization setup.

Checks, in order:
  1. Every language file contains every key defined in the English source
     (locales/en.lproj). A missing key renders the raw key in the UI.
  2. Format specifiers (%@, %s, %d, …) match between languages, otherwise
     interpolated strings crash or misformat at runtime.
  3. Every key referenced in DNSSwapApp.swift exists in English.

Usage:
    python3 tools/check-localization.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCALES = ROOT / "locales"
SWIFT = ROOT / "DNSSwapApp.swift"
EN = "en.lproj"

# Quoted strings that look like localization keys (lowercase dotted names).
KEY_REF_PATTERNS = [
    r'loc\(\s*"([^"]+)"',
    r'LocalizedStringKey\(\s*"([^"]+)"',
    r'(?:title|subtitle)Key:\s*"([^"]+)"',
    r'return\s*"([^"]+)"',
    r'bodyKeys:\s*\[\s*"([^"]+)"',
]


def parse_strings(path: Path) -> dict:
    """Parse a NeXTStep .strings file into {key: value}."""
    text = path.read_text(encoding="utf-8")
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)  # strip block comments
    out = {}
    # "key" = "value";  — values may contain \" escapes
    for m in re.finditer(r'"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', text):
        out[m.group(1)] = m.group(2)
    return out


def format_specs(value: str) -> list:
    """Sorted list of distinct format specifiers, e.g. ['%@', '%s']."""
    return sorted(set(re.findall(r"%[@dsu]", value)))


def strip_comments(src: str) -> str:
    """Remove // line comments and /* */ block comments.

    String-aware: quotes are tracked so `//` inside a string literal
    (e.g. "https://github.com/skottles") is preserved.
    """
    out, i, in_str = [], 0, False
    n = len(src)
    while i < n:
        c = src[i]
        if in_str:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(src[i + 1]); i += 2; continue
            if c == '"':
                in_str = False
            i += 1
        elif c == '"':
            in_str = True; out.append(c); i += 1
        elif c == "/" and i + 1 < n and src[i + 1] == "/":
            while i < n and src[i] != "\n":
                i += 1
            out.append("\n"); i += 1
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            i = j + 2 if j != -1 else n
        else:
            out.append(c); i += 1
    return "".join(out)


def referenced_keys(src: str) -> set:
    """Keys referenced in Swift source, deduplicated.

    Comments are stripped first — doc comments legitimately mention
    LocalizedStringKey("key") as an example.
    """
    src = strip_comments(src)
    keys = set()
    for pattern in KEY_REF_PATTERNS:
        for m in re.finditer(pattern, src):
            keys.add(m.group(1))
    return keys


def main() -> int:
    en_path = LOCALES / EN / "Localizable.strings"
    if not en_path.exists():
        print(f"ERROR: {en_path} not found", file=sys.stderr)
        return 1

    en = parse_strings(en_path)
    languages = sorted(p.stem for p in LOCALES.glob("*.lproj"))

    errors = []

    # 1 + 2: key parity and matching format specifiers per language.
    for lang in languages:
        if lang == EN:
            continue
        path = LOCALES / f"{lang}.lproj" / "Localizable.strings"
        if not path.exists():
            errors.append(f"[{lang}] missing file {path}")
            continue
        other = parse_strings(path)
        for key in sorted(en):
            if key not in other:
                errors.append(f"[{lang}] missing key: {key}")
                continue
            if format_specs(en[key]) != format_specs(other[key]):
                errors.append(
                    f"[{lang}] format specifiers differ for {key}: "
                    f"en uses {format_specs(en[key]) or 'none'}, "
                    f"{lang} uses {format_specs(other[key]) or 'none'}"
                )

    # 3: every key referenced in code must exist in English.
    src = SWIFT.read_text(encoding="utf-8")
    for key in sorted(referenced_keys(src) - set(en)):
        errors.append(f"code references key not defined in en.lproj: {key}")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        print(f"\n{len(errors)} problem(s) found", file=sys.stderr)
        return 1

    print(f"OK: {len(en)} keys, languages: {', '.join(languages)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())