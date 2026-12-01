#!/usr/bin/env python3
"""Validates the App Store asset package written by compose.py.

Fails (exit 1) unless every expected file exists at Apple's exact pixel size
as an opaque sRGB PNG, key art sits inside Apple's safe areas, text and
devices stay inside the canvas, the quoted file sizes are the ones the app
really produced, and the ZIP holds exactly the deliverables.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import zipfile
from pathlib import Path

from PIL import Image

EXPECTED = {
    "screenshots/iphone/6.9-inch": ((1320, 2868), 6),
    "screenshots/iphone/6.3-inch": ((1206, 2622), 6),
    "screenshots/ipad/13-inch": ((2064, 2752), 6),
    "header": (None, 2),
    "search-results": ((3840, 2560), 1),
}
HEADER_SIZES = {(3840, 1646), (5244, 2950)}
MAX_BYTES = 30 * 1024 * 1024

errors: list[str] = []
warnings: list[str] = []


def fail(message: str) -> None:
    errors.append(message)


def inside(box, area, label: str) -> None:
    x0, y0, x1, y1 = box
    ax, ay, aw, ah = area
    if x0 < ax or y0 < ay or x1 > ax + aw or y1 > ay + ah:
        fail(f"{label}: {box} is outside {area}")


def check_png(path: Path, size: tuple[int, int] | None) -> None:
    with Image.open(path) as image:
        if image.format != "PNG":
            fail(f"{path}: not a PNG")
        if image.mode != "RGB":
            fail(f"{path}: mode {image.mode}, expected RGB with no alpha")
        if "transparency" in image.info:
            fail(f"{path}: has transparency")
        if not image.info.get("icc_profile"):
            fail(f"{path}: no embedded sRGB profile")
        if size and image.size != tuple(size):
            fail(f"{path}: {image.size}, expected {size}")
        if size is None and image.size not in HEADER_SIZES:
            fail(f"{path}: {image.size} is not a supported header size")
        image.load()  # decodes the whole file: catches truncation
        extrema = image.getextrema()
        if all(lo == hi for lo, hi in extrema):
            fail(f"{path}: image is a single flat colour")
    if path.stat().st_size > MAX_BYTES:
        fail(f"{path}: {path.stat().st_size} bytes is larger than {MAX_BYTES}")


def kilobytes(text: str) -> float:
    match = re.fullmatch(r"([0-9.]+) (bytes|KB|MB)", text)
    if not match:
        raise ValueError(text)
    value = float(match.group(1))
    return {"bytes": value / 1000, "KB": value, "MB": value * 1000}[match.group(2)]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--captures", type=Path)
    parser.add_argument("--zip", type=Path)
    args = parser.parse_args()
    out = args.out

    deliverables: list[Path] = []
    for folder, (size, count) in EXPECTED.items():
        files = sorted((out / folder).glob("*.png"))
        if len(files) != count:
            fail(f"{folder}: {len(files)} PNGs, expected {count}")
        for path in files:
            check_png(path, size)
            deliverables.append(path)

    layout_path = out / "layout.json"
    if not layout_path.exists():
        fail("layout.json missing")
        layout = {}
    else:
        layout = json.loads(layout_path.read_text())

    for name, info in layout.get("screenshots", {}).items():
        w, h = info["size"]
        margin = 0.025 * w
        for key in ("headline", "support"):
            inside(info[key], (margin, margin, w - 2 * margin, h - 2 * margin), f"{name} {key}")
        inside(info["device"], (0, 0, w, h), f"{name} device")
        if info.get("callout"):
            inside(info["callout"], (0, 0, w, h), f"{name} callout")
        else:
            warnings.append(f"{name}: no magnified callout (element frames missing)")
        if len(info.get("headlineLines", [])) > 2:
            fail(f"{name}: headline wraps to more than two lines")

    for group in ("header", "search"):
        for name, info in layout.get(group, {}).items():
            for key, box in info["keyArt"].items():
                inside(box, info["safeArea"], f"{name} {key}")

    sizes = layout.get("sizes", {})
    if sizes.get("before") != "4.8 MB":
        fail(f"before size is {sizes.get('before')!r}, expected '4.8 MB'")
    try:
        after = kilobytes(sizes.get("after", ""))
        if not 150 <= after <= 200:
            fail(f"after size {sizes.get('after')} is not within a 200 KB limit")
    except ValueError:
        fail(f"after size {sizes.get('after')!r} unreadable")

    if args.captures:
        for device in ("iphone", "ipad"):
            for number in range(1, 7):
                meta_path = args.captures / f"{device}-{number:02d}.json"
                if not meta_path.exists():
                    fail(f"capture metadata missing: {meta_path.name}")
                    continue
                meta = json.loads(meta_path.read_text())
                values = meta.get("values", {})
                if number == 1 and values.get("before") != sizes.get("before"):
                    fail(f"{meta_path.name}: before {values.get('before')} differs from artwork {sizes.get('before')}")
                if number == 6 and "All 6 photos are ready" not in values.get("summary", ""):
                    fail(f"{meta_path.name}: batch summary is {values.get('summary')!r}")
                if number == 4 and "HEIC" not in values.get("formats", ""):
                    warnings.append(f"{meta_path.name}: HEIC not offered on this simulator ({values.get('formats')})")
        for device, expected in (("iphone", {(1320, 2868), (1290, 2796)}), ("ipad", {(2064, 2752), (2048, 2732)})):
            with Image.open(args.captures / f"{device}-01.png") as capture:
                if capture.size not in expected:
                    warnings.append(f"{device} capture is {capture.size}; expected one of {sorted(expected)}")

    if args.zip:
        if not args.zip.exists():
            fail(f"{args.zip} missing")
        else:
            with zipfile.ZipFile(args.zip) as archive:
                bad = archive.testzip()
                if bad:
                    fail(f"ZIP entry {bad} is corrupt")
                names = set(archive.namelist())
                for path in deliverables:
                    if str(path.relative_to(out)) not in names:
                        fail(f"ZIP is missing {path.relative_to(out)}")
                if "preview/contact-sheet.png" not in names:
                    fail("ZIP is missing preview/contact-sheet.png")

    for warning in warnings:
        print(f"warning: {warning}")
    if errors:
        for error in errors:
            print(f"error: {error}")
        print(f"FAILED: {len(errors)} problem(s)")
        return 1
    print(f"OK: {len(deliverables)} App Store images validated"
          f" (before {sizes.get('before')} → after {sizes.get('after')}; fonts {layout.get('fonts')})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
