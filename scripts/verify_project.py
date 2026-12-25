#!/usr/bin/env python3
"""Static verification suite for the MacBrush macOS project and web preview."""

from __future__ import annotations

import plistlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

EXPECTED_FILES = [
    "DESIGN_AND_PLAN.md",
    "README.md",
    "Package.swift",
    "Resources/Info.plist",
    "scripts/build_app.sh",
    "preview/index.html",
    "Sources/MacBrush/main.swift",
    "Sources/MacBrush/AppDelegate.swift",
    "Sources/MacBrush/Models/DrawingTool.swift",
    "Sources/MacBrush/Models/AnnotationItem.swift",
    "Sources/MacBrush/Models/AnnotationState.swift",
    "Sources/MacBrush/Services/GlobalHotKeyManager.swift",
    "Sources/MacBrush/Services/SnapshotExporter.swift",
    "Sources/MacBrush/Canvas/StrokeSmoother.swift",
    "Sources/MacBrush/Canvas/AnnotationRenderer.swift",
    "Sources/MacBrush/Canvas/CanvasView.swift",
    "Sources/MacBrush/Windows/AnnotationPanel.swift",
    "Sources/MacBrush/Windows/ToolbarPanel.swift",
    "Sources/MacBrush/Windows/ShortcutsHUDPanel.swift",
    "Sources/MacBrush/UI/ToolbarView.swift",
    "Sources/MacBrush/UI/ShortcutsHUDView.swift",
]

DRAWING_TOOLS = [
    "pen",
    "highlighter",
    "laser",
    "arrow",
    "line",
    "rectangle",
    "ellipse",
    "text",
    "stepBadge",
    "mosaic",
    "select",
    "eraser",
]


def strip_swift_comments_and_strings(src: str) -> str:
    """Removes Swift comments (including nested block comments) and string literals."""
    out: list[str] = []
    i = 0
    n = len(src)
    while i < n:
        ch = src[i]
        nxt = src[i + 1] if i + 1 < n else ""

        # Line comment
        if ch == "/" and nxt == "/":
            i += 2
            while i < n and src[i] != "\n":
                i += 1
            continue

        # Block comment (supports nesting)
        if ch == "/" and nxt == "*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if src[i] == "/" and i + 1 < n and src[i + 1] == "*":
                    depth += 1
                    i += 2
                elif src[i] == "*" and i + 1 < n and src[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue

        # Multiline string
        if src[i : i + 3] == '"""':
            i += 3
            while i < n and src[i : i + 3] != '"""':
                if src[i] == "\\":
                    i += 2
                else:
                    i += 1
            i += 3
            out.append(" ")
            continue

        # Normal string literal
        if ch == '"':
            i += 1
            while i < n:
                if src[i] == "\\":
                    # Preserve balanced parens inside string interpolation skip
                    i += 2
                elif src[i] == '"':
                    i += 1
                    break
                else:
                    i += 1
            out.append(" ")
            continue

        out.append(ch)
        i += 1
    return "".join(out)


def check_balanced_delimiters(text: str, label: str, errors: list[str]) -> None:
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = {v: k for k, v in pairs.items()}
    stack: list[str] = []
    for ch in text:
        if ch in pairs:
            stack.append(ch)
        elif ch in closing:
            if not stack or stack[-1] != closing[ch]:
                errors.append(f"[DELIMITER] Unmatched '{ch}' in {label}")
                return
            stack.pop()
    if stack:
        errors.append(f"[DELIMITER] Unclosed {stack} in {label}")


def main() -> int:
    errors: list[str] = []
    checks = 0

    # 1. File existence & non-empty
    for rel in EXPECTED_FILES:
        checks += 1
        p = ROOT / rel
        if not p.is_file():
            errors.append(f"[MISSING] {rel}")
        elif p.stat().st_size == 0:
            errors.append(f"[EMPTY] {rel}")

    # 2. Info.plist validation
    checks += 1
    plist_path = ROOT / "Resources/Info.plist"
    if plist_path.is_file():
        try:
            ET.parse(plist_path)
            with plist_path.open("rb") as f:
                data = plistlib.load(f)
            for key in (
                "CFBundleIdentifier",
                "CFBundleName",
                "CFBundleExecutable",
                "CFBundleShortVersionString",
                "LSMinimumSystemVersion",
                "LSUIElement",
                "NSHighResolutionCapable",
            ):
                if key not in data:
                    errors.append(f"[PLIST] Missing key: {key}")
            if data.get("LSUIElement") is not True:
                errors.append("[PLIST] LSUIElement should be true for menu bar app")
            if data.get("CFBundleExecutable") != "MacBrush":
                errors.append("[PLIST] CFBundleExecutable should be 'MacBrush'")
        except Exception as exc:
            errors.append(f"[PLIST] Parse error: {exc}")

    # 3. Package.swift validation
    checks += 1
    pkg_text = (ROOT / "Package.swift").read_text(encoding="utf-8")
    for snippet in ('swift-tools-version: 5.9', '.macOS(.v13)', 'name: "MacBrush"', 'path: "Sources/MacBrush"'):
        if snippet not in pkg_text:
            errors.append(f"[PACKAGE] Missing '{snippet}' in Package.swift")

    # 4. Swift static checks
    swift_files = sorted((ROOT / "Sources").rglob("*.swift"))
    swift_files.append(ROOT / "Package.swift")
    for sf in swift_files:
        checks += 1
        rel = sf.relative_to(ROOT).as_posix()
        raw = sf.read_text(encoding="utf-8")
        cleaned = strip_swift_comments_and_strings(raw)

        check_balanced_delimiters(cleaned, rel, errors)

        if re.search(r"\b(TODO|FIXME|XXX)\b", raw):
            errors.append(f"[STUB] Found TODO/FIXME in {rel}")
        if "@main" in cleaned:
            errors.append(f"[ENTRY] Unexpected @main found in {rel} (conflicts with main.swift)")
        if re.search(r"NSWindow\.Level\.screenSaver\s*[+-]", cleaned):
            errors.append(f"[API] Invalid NSWindow.Level arithmetic in {rel}")
        if re.search(r"\.alpha\b", cleaned) and "context.alpha" in cleaned:
            errors.append(f"[API] Invalid CGContext.alpha property access in {rel}")

    # 5. Cross-file symbol coverage checks
    checks += 1
    tool_src = (ROOT / "Sources/MacBrush/Models/DrawingTool.swift").read_text(encoding="utf-8")
    renderer_src = (ROOT / "Sources/MacBrush/Canvas/AnnotationRenderer.swift").read_text(encoding="utf-8")
    canvas_src = (ROOT / "Sources/MacBrush/Canvas/CanvasView.swift").read_text(encoding="utf-8")
    item_src = (ROOT / "Sources/MacBrush/Models/AnnotationItem.swift").read_text(encoding="utf-8")
    toolbar_src = (ROOT / "Sources/MacBrush/UI/ToolbarView.swift").read_text(encoding="utf-8")

    for t in DRAWING_TOOLS:
        if f"case {t}" not in tool_src:
            errors.append(f"[SYMBOL] Tool case '{t}' missing from DrawingTool.swift")
        if f".{t}" not in canvas_src:
            errors.append(f"[SYMBOL] Tool '.{t}' not handled in CanvasView.swift")

    for kind in ("freehand", "highlighter", "laser", "arrow", "line", "rectangle", "ellipse", "text", "stepBadge", "mosaic"):
        if f"case .{kind}" not in renderer_src:
            errors.append(f"[SYMBOL] Render case '.{kind}' missing from AnnotationRenderer.swift")
        if f"case {kind}" not in item_src:
            errors.append(f"[SYMBOL] Kind case '{kind}' missing from AnnotationItem.swift")

    if "DrawingTool.allCases" not in toolbar_src:
        errors.append("[SYMBOL] ToolbarView.swift should render all DrawingTool.allCases")

    if "import QuartzCore" not in item_src:
        errors.append("[IMPORT] AnnotationItem.swift should import QuartzCore for CACurrentMediaTime()")
    if "import QuartzCore" not in canvas_src:
        errors.append("[IMPORT] CanvasView.swift should import QuartzCore for CACurrentMediaTime()")
    if "NSGraphicsContext(cgContext: cg, flipped: true)" not in (
        ROOT / "Sources/MacBrush/Services/SnapshotExporter.swift"
    ).read_text(encoding="utf-8"):
        errors.append("[EXPORT] SnapshotExporter should bind flipped NSGraphicsContext for upright text export")

    # 6. Build script check
    checks += 1
    build_sh = (ROOT / "scripts/build_app.sh").read_text(encoding="utf-8")
    for snippet in ("#!/usr/bin/env bash", "swift build -c release", "Info.plist", "codesign"):
        if snippet not in build_sh:
            errors.append(f"[SCRIPT] Missing '{snippet}' in scripts/build_app.sh")

    # 7. Interactive HTML preview validation
    checks += 1
    html = (ROOT / "preview/index.html").read_text(encoding="utf-8")
    if html.count("<script") != html.count("</script>"):
        errors.append("[HTML] Unbalanced <script> tags in preview/index.html")
    if html.count("<style") != html.count("</style>"):
        errors.append("[HTML] Unbalanced <style> tags in preview/index.html")
    if "</html>" not in html:
        errors.append("[HTML] Missing </html> in preview/index.html")
    for t in DRAWING_TOOLS:
        if f'"{t}"' not in html:
            errors.append(f"[HTML] Tool '{t}' missing from preview/index.html")

    # Check JS balanced braces/parens inside <script>
    script_match = re.search(r"<script>(.*)</script>", html, re.DOTALL)
    if not script_match:
        errors.append("[HTML] Could not extract inline <script> block")
    else:
        js = script_match.group(1)
        # Strip line comments and simple strings/regexes not overly risky: just verify key markers
        for fn in ("renderSlide", "resizeCanvas", "drawElement", "ensureAnimLoop", "exportPNG", "setDrawingMode"):
            if f"function {fn}" not in js:
                errors.append(f"[HTML] Missing JS function '{fn}' in preview/index.html")

    if errors:
        print(f"FAIL: {len(errors)} issue(s) found across {checks} checks:")
        for e in errors:
            print("  -", e)
        return 1

    print(f"PASS: All {checks} static verification checks passed ({len(EXPECTED_FILES)} project files, {len(swift_files)} Swift files, {len(DRAWING_TOOLS)} tools).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
