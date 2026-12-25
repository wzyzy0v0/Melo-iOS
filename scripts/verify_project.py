#!/usr/bin/env python3
"""Static structural verifier for Melo-iOS on Windows/Linux/macOS."""

from pathlib import Path
import json
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_GROUP = "group.com.wzyzy0v0.melo"
errors: list[str] = []


def check(cond: bool, message: str) -> None:
    if not cond:
        errors.append(message)


def check_swift_balance(path: Path) -> None:
    text = path.read_text(encoding="utf-8")
    check(len(text.strip()) > 0, f"Empty Swift file: {path.relative_to(ROOT)}")

    # Strip comments & string literals for lightweight brace/paren balance check.
    i = 0
    n = len(text)
    stack: list[str] = []
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = set(pairs.values())

    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if ch == "/" and nxt == "/":
            end = text.find("\n", i)
            i = n if end == -1 else end + 1
            continue
        if ch == "/" and nxt == "*":
            end = text.find("*/", i + 2)
            if end == -1:
                errors.append(f"Unclosed block comment in {path.relative_to(ROOT)}")
                return
            i = end + 2
            continue
        if text[i:i + 3] == '"""':
            end = text.find('"""', i + 3)
            if end == -1:
                errors.append(f"Unclosed multiline string in {path.relative_to(ROOT)}")
                return
            i = end + 3
            continue
        if text[i:i + 2] == '#"' or ch == "#":
            # Handle raw string literals like #"..."#
            hashes = 0
            j = i
            while j < n and text[j] == "#":
                hashes += 1
                j += 1
            if j < n and text[j] == '"':
                closer = '"' + ("#" * hashes)
                end = text.find(closer, j + 1)
                if end == -1:
                    errors.append(f"Unclosed raw string in {path.relative_to(ROOT)}")
                    return
                i = end + len(closer)
                continue
        if ch == '"':
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch in pairs:
            stack.append(pairs[ch])
        elif ch in closing:
            if not stack or stack[-1] != ch:
                line = text.count("\n", 0, i) + 1
                errors.append(f"Mismatched '{ch}' in {path.relative_to(ROOT)}:{line}")
                return
            stack.pop()
        i += 1

    if stack:
        errors.append(f"Unclosed delimiters {stack} in {path.relative_to(ROOT)}")


def main() -> int:
    # 1. Required files
    required = [
        "project.yml",
        ".github/workflows/ios.yml",
        "source.json",
        "Melo/Melo.entitlements",
        "WidgetExtension/MeloWidgets.entitlements",
        "Melo/Resources/Assets.xcassets/Contents.json",
        "Melo/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
        "Melo/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png",
        "Shared/WidgetSnapshot.swift",
        "Shared/MeloLiveActivityAttributes.swift",
    ]
    for rel in required:
        check((ROOT / rel).is_file(), f"Missing required file: {rel}")

    # 2. App Group consistency across entitlements and Shared code
    for ent in ["Melo/Melo.entitlements", "WidgetExtension/MeloWidgets.entitlements"]:
        p = ROOT / ent
        if p.is_file():
            check(EXPECTED_GROUP in p.read_text(encoding="utf-8"), f"Missing App Group {EXPECTED_GROUP} in {ent}")
    snap = ROOT / "Shared/WidgetSnapshot.swift"
    if snap.is_file():
        check(EXPECTED_GROUP in snap.read_text(encoding="utf-8"), "App Group mismatch in Shared/WidgetSnapshot.swift")

    # 3. Validate JSON files
    for rel in [
        "source.json",
        "Melo/Resources/Assets.xcassets/Contents.json",
        "Melo/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json",
    ]:
        p = ROOT / rel
        if p.is_file():
            try:
                json.loads(p.read_text(encoding="utf-8"))
            except Exception as exc:
                errors.append(f"Invalid JSON in {rel}: {exc}")

    # 4. Validate icon-1024.png dimensions if Pillow is installed
    icon_path = ROOT / "Melo/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
    if icon_path.is_file():
        try:
            from PIL import Image
            with Image.open(icon_path) as img:
                check(img.size == (1024, 1024), f"AppIcon must be 1024x1024, got {img.size}")
                check(img.mode == "RGB", f"AppIcon should be opaque RGB, got {img.mode}")
        except ImportError:
            pass

    # 5. Check project.yml essentials
    proj = (ROOT / "project.yml").read_text(encoding="utf-8") if (ROOT / "project.yml").is_file() else ""
    check("https://github.com/Fab1e2000/FrontAM.git" in proj, "project.yml missing FrontAM package URL")
    check("ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon" in proj, "project.yml missing AppIcon compiler setting")
    check("MeloWidgetExtension" in proj, "project.yml missing widget extension target")

    # 6. Check all Swift files for syntax balance and forbidden NeoMusic leftovers
    swift_files = sorted(ROOT.rglob("*.swift"))
    check(len(swift_files) >= 15, f"Expected >= 15 Swift files, found {len(swift_files)}")
    forbidden = ["NeteaseAccount", "NowPlayingWidgetStore", "NeoMusicApp", "AppTabOrder.defaultRaw"]
    for sf in swift_files:
        check_swift_balance(sf)
        content = sf.read_text(encoding="utf-8")
        for sym in forbidden:
            check(re.search(rf"\b{re.escape(sym)}\b", content) is None,
                  f"Forbidden NeoMusic leftover '{sym}' in {sf.relative_to(ROOT)}")

    if errors:
        print("VERIFICATION FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print(f"VERIFICATION PASSED: checked {len(swift_files)} Swift files, project.yml, entitlements, icons, and source.json.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
