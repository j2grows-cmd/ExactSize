#!/usr/bin/env python3
"""Composites ExactSize's App Store marketing artwork from real app captures.

Input: the PNG + JSON pairs written by ExactSizeUITests/MarketingCaptureTests
(iphone-01 … iphone-06, ipad-01 … ipad-06) and the app icon.
Output (under --out):

    screenshots/iphone/6.9-inch/   1320 x 2868  (iPhone, large display)
    screenshots/iphone/6.3-inch/   1206 x 2622  (iPhone, medium display)
    screenshots/ipad/13-inch/      2064 x 2752
    header/                        3840 x 1646 and 5244 x 2950
    search-results/                3840 x 2560
    preview/                       contact sheet and safe-area overlays
    layout.json                    element boxes, read by validate.py

Only Pillow is needed. Fonts: SF Pro (macOS system font) when present,
otherwise Inter, otherwise DejaVu; the chosen files are recorded in layout.json.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image, ImageChops, ImageCms, ImageDraw, ImageFilter, ImageFont

# --------------------------------------------------------------------------
# Brand (from ExactSize/DesignSystem/BrandPalette.swift and the app icon)

DEEP = (30, 27, 75)            # BrandPalette.deep (light)
DEEPER = (17, 15, 46)
PRIMARY = (49, 46, 129)        # BrandPalette.primary
ACCENT = (79, 70, 229)         # BrandPalette.accent, #4F46E5
ICON_TOP = (82, 72, 226)       # top of the icon background
GLOW = (110, 104, 230)         # the icon's soft centre glow
ACCENT_SOFT = (176, 172, 243)  # BrandPalette.accentSoft
LAVENDER = (214, 212, 255)     # supporting text on indigo (> 7:1 on DEEP)
HIGHLIGHT = (245, 158, 11)     # BrandPalette.highlight (the icon's sun)
WHITE = (255, 255, 255)
BEZEL = (14, 14, 22)

SHOTS = [
    (1, "Perfect Size. Every Time.", "Your precision image toolkit."),
    (2, "Compress to Your Target Size", "Choose your desired KB or MB."),
    (3, "Resize with Precision", "Take control of image dimensions."),
    (4, "Convert Image Formats", "Save in the format you need."),
    (5, "Your Photos Stay Private", "On-device image processing."),
    (6, "Pay Once. Yours Forever.", "No subscriptions or adverts."),
]
SLUGS = {1: "perfect-size", 2: "target-size", 3: "precise-dimensions", 4: "image-formats", 5: "private", 6: "pay-once"}

SCREENSHOT_SIZES = {
    ("iphone", "6.9-inch"): (1320, 2868),
    ("iphone", "6.3-inch"): (1206, 2622),
    ("ipad", "13-inch"): (2064, 2752),
}

# Apple App Store Connect Help, "Creative assets specifications" (checked 2026-12-01):
# safe areas as (x, y, width, height) in canvas pixels.
HEADER_SIZES = {
    "21x9": ((3840, 1646), (1097, 493, 1646, 661)),
    "16x9-universal": ((5244, 2950), (1921, 660, 1402, 962)),
}
SEARCH_SIZE = ((3840, 2560), (836, 765, 2168, 1030))

HEADER_HEADLINE = "Perfect Size. Every Time."
HEADER_SUPPORT = "Resize and compress your images with precision."
SEARCH_BENEFITS = [("gauge", "Precise", "compression"), ("frame", "Custom", "dimensions"), ("lock", "Private,", "on-device")]

# --------------------------------------------------------------------------
# Fonts

FONT_CANDIDATES = {
    "display": [("/System/Library/Fonts/SFNS.ttf", 700), ("/Library/Fonts/SF-Pro-Display-Bold.otf", None),
                ("/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf", None),
                ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", None)],
    "text": [("/System/Library/Fonts/SFNS.ttf", 500), ("/Library/Fonts/SF-Pro-Text-Medium.otf", None),
             ("/usr/share/fonts/opentype/inter/Inter-Medium.otf", None),
             ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", None)],
    "semibold": [("/System/Library/Fonts/SFNS.ttf", 600), ("/Library/Fonts/SF-Pro-Text-Semibold.otf", None),
                 ("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf", None),
                 ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", None)],
}
_font_cache: dict = {}
FONTS_USED: dict = {}


def font(role: str, size: float) -> ImageFont.FreeTypeFont:
    size = max(8, int(round(size)))
    key = (role, size)
    if key in _font_cache:
        return _font_cache[key]
    for path, weight in FONT_CANDIDATES[role]:
        if not os.path.exists(path):
            continue
        try:
            f = ImageFont.truetype(path, size)
            if weight is not None:
                try:
                    axes = f.get_variation_axes()
                except Exception:
                    axes = []
                if axes:
                    values = []
                    for axis in axes:
                        name = axis.get("name", b"")
                        name = name.decode() if isinstance(name, bytes) else str(name)
                        lo, hi, default = axis["minimum"], axis["maximum"], axis["default"]
                        if "eight" in name or name.lower().startswith("wght"):
                            values.append(max(lo, min(hi, weight)))
                        elif "ptical" in name or name.lower().startswith("opsz"):
                            # SF switches from Text to Display drawing at 20 pt and up.
                            values.append(max(lo, min(hi, size / 3 if role == "display" else 17)))
                        else:
                            values.append(default)
                    f.set_variation_by_axes(values)
            _font_cache[key] = f
            FONTS_USED[role] = f"{path}" + (f" (wght {weight})" if weight else "")
            return f
        except Exception as error:  # try the next candidate
            print(f"font {path} unusable: {error}", file=sys.stderr)
    raise SystemExit(f"No usable font for {role}")


def text_width(text: str, f: ImageFont.FreeTypeFont, tracking: float = 0) -> float:
    return f.getlength(text) + tracking * max(0, len(text) - 1)


def wrap_balanced(text: str, f: ImageFont.FreeTypeFont, max_width: float, max_lines: int) -> list[str] | None:
    """Fewest lines that fit; among those, the most even split."""
    words = text.split()
    if text_width(text, f) <= max_width:
        return [text]
    best = None
    if max_lines >= 2:
        for i in range(1, len(words)):
            lines = [" ".join(words[:i]), " ".join(words[i:])]
            widths = [text_width(line, f) for line in lines]
            if max(widths) <= max_width:
                score = max(widths) - min(widths)
                if best is None or score < best[0]:
                    best = (score, lines)
    if best:
        return best[1]
    if max_lines >= 3:
        for i in range(1, len(words)):
            for j in range(i + 1, len(words)):
                lines = [" ".join(words[:i]), " ".join(words[i:j]), " ".join(words[j:])]
                widths = [text_width(line, f) for line in lines]
                if max(widths) <= max_width:
                    score = max(widths) - min(widths)
                    if best is None or score < best[0]:
                        best = (score, lines)
    return best[1] if best else None


def fit_size(texts: list[str], role: str, start: float, max_width: float, max_lines: int) -> float:
    size = start
    while size > 10:
        f = font(role, size)
        if all(wrap_balanced(t, f, max_width, max_lines) for t in texts):
            return size
        size *= 0.97
    return size


# --------------------------------------------------------------------------
# Drawing helpers

SS = 3  # supersampling for anti-aliased shape masks


def rounded_mask(size: tuple[int, int], radius: float) -> Image.Image:
    w, h = size
    big = Image.new("L", (w * SS, h * SS), 0)
    ImageDraw.Draw(big).rounded_rectangle([0, 0, w * SS - 1, h * SS - 1], radius=radius * SS, fill=255)
    return big.resize((w, h), Image.LANCZOS)


def vertical_gradient(size: tuple[int, int], stops: list[tuple[float, tuple]]) -> Image.Image:
    w, h = size
    column = Image.new("RGB", (1, h))
    px = column.load()
    for y in range(h):
        t = y / max(1, h - 1)
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t0 <= t <= t1:
                k = (t - t0) / max(1e-6, t1 - t0)
                k = k * k * (3 - 2 * k)  # smoothstep
                px[0, y] = tuple(int(round(c0[i] + (c1[i] - c0[i]) * k)) for i in range(3))
                break
    return column.resize((w, h), Image.BILINEAR)


def add_glow(base: Image.Image, center: tuple[float, float], radius: float, color: tuple, strength: float) -> None:
    w, h = base.size
    g = Image.radial_gradient("L")  # 256x256, 0 at centre
    g = ImageChops.invert(g)
    size = int(radius * 2)
    if size < 2:
        return
    g = g.resize((size, size), Image.BICUBIC).point(lambda v: int((v / 255) ** 2.2 * 255 * strength))
    layer = Image.new("RGB", (w, h), color)
    mask = Image.new("L", (w, h), 0)
    mask.paste(g, (int(center[0] - radius), int(center[1] - radius)))
    base.paste(layer, (0, 0), mask)


def add_grain(base: Image.Image, amount: float = 5) -> Image.Image:
    """Subtle monochrome noise so large gradients don't band."""
    noise = Image.effect_noise(base.size, 64).point(lambda v: 128 + (v - 128) * amount / 64)
    noise_rgb = Image.merge("RGB", [noise] * 3)
    return _grain_blend(base, noise_rgb)


def _grain_blend(base: Image.Image, noise_rgb: Image.Image) -> Image.Image:
    # base + (noise - 128): split into positive and negative parts.
    gray = Image.new("RGB", base.size, (128, 128, 128))
    positive = ImageChops.subtract(noise_rgb, gray)
    negative = ImageChops.subtract(gray, noise_rgb)
    return ImageChops.subtract(ImageChops.add(base, positive), negative)


def background(size: tuple[int, int], glow_center: tuple[float, float] | None = None, glow_radius: float | None = None) -> Image.Image:
    w, h = size
    img = vertical_gradient(size, [(0.0, ICON_TOP), (0.42, PRIMARY), (1.0, DEEPER)])
    if glow_center is not None:
        add_glow(img, glow_center, glow_radius or w * 0.6, GLOW, 0.55)
    return add_grain(img, 4)


def shadow(canvas: Image.Image, box: tuple[int, int, int, int], radius: float, blur: float, offset: tuple[float, float], opacity: float) -> None:
    x0, y0, x1, y1 = box
    pad = int(blur * 3)
    w, h = x1 - x0 + pad * 2, y1 - y0 + pad * 2
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([pad, pad, w - pad, h - pad], radius=radius, fill=int(255 * opacity))
    mask = mask.filter(ImageFilter.GaussianBlur(blur))
    canvas.paste(Image.new("RGB", (w, h), (5, 4, 20)), (int(x0 - pad + offset[0]), int(y0 - pad + offset[1])), mask)


def corner_brackets(draw: ImageDraw.ImageDraw, box: tuple[float, float, float, float], length: float, width: float, color: tuple) -> None:
    """The viewfinder corners from the app icon."""
    x0, y0, x1, y1 = box
    r = width / 2
    for (cx, cy, dx, dy) in [(x0, y0, 1, 1), (x1, y0, -1, 1), (x0, y1, 1, -1), (x1, y1, -1, -1)]:
        draw.line([(cx, cy + dy * length), (cx, cy), (cx + dx * length, cy)], fill=color, width=int(width), joint="curve")
        for px, py in [(cx, cy + dy * length), (cx + dx * length, cy)]:
            draw.ellipse([px - r, py - r, px + r, py + r], fill=color)


def draw_text_centered(draw: ImageDraw.ImageDraw, lines: list[str], f: ImageFont.FreeTypeFont, cx: float, top: float,
                       line_height: float, color: tuple) -> tuple[float, float, float, float]:
    """Draws centred lines; returns the ink bounding box."""
    boxes = []
    for i, line in enumerate(lines):
        y = top + i * line_height
        draw.text((cx, y), line, font=f, fill=color, anchor="ma")
        boxes.append(draw.textbbox((cx, y), line, font=f, anchor="ma"))
    return (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))


# --------------------------------------------------------------------------
# Device frames

@dataclass
class Capture:
    device: str
    number: int
    image: Image.Image
    meta: dict

    @property
    def callout(self) -> tuple[float, float, float, float] | None:
        c = self.meta.get("callout")
        return tuple(c) if c else None


def device_frame(capture: Capture, screen_width: int) -> tuple[Image.Image, Image.Image, float, tuple[int, int]]:
    """Returns (frame RGB, alpha mask, screen scale, screen offset inside frame)."""
    shot = capture.image.convert("RGB")
    scale = screen_width / shot.width
    screen_h = int(round(shot.height * scale))
    screen = shot.resize((screen_width, screen_h), Image.LANCZOS)
    phone = capture.device == "iphone"
    bezel = int(round(screen_width * (0.034 if phone else 0.026)))
    screen_radius = screen_width * (0.135 if phone else 0.045)
    outer_radius = screen_radius + bezel
    w, h = screen_width + bezel * 2, screen_h + bezel * 2
    frame = Image.new("RGB", (w, h), BEZEL)
    # A faint metallic rim.
    rim = Image.new("RGB", (w, h), (72, 72, 96))
    inner = rounded_mask((w - 6, h - 6), outer_radius - 3)
    ring = rounded_mask((w, h), outer_radius)
    ring_inner = Image.new("L", (w, h), 0)
    ring_inner.paste(inner, (3, 3))
    rim_mask = ImageChops.subtract(ring, ring_inner)
    frame.paste(rim, (0, 0), rim_mask)
    frame.paste(screen, (bezel, bezel), rounded_mask((screen_width, screen_h), screen_radius))
    if phone:
        # Dynamic Island (screenshots don't include it).
        island_w, island_h = screen_width * 0.31, screen_width * 0.092
        top = bezel + screen_width * 0.027
        d = ImageDraw.Draw(frame)
        d.rounded_rectangle([w / 2 - island_w / 2, top, w / 2 + island_w / 2, top + island_h], radius=island_h / 2, fill=(0, 0, 0))
    return frame, ring, scale, (bezel, bezel)


def place_device(canvas: Image.Image, capture: Capture, screen_width: int, x: float, y: float, shadow_strength: float = 0.55):
    frame, mask, scale, offset = device_frame(capture, screen_width)
    box = (int(x), int(y), int(x + frame.width), int(y + frame.height))
    shadow(canvas, box, radius=frame.width * 0.12, blur=frame.width * 0.035, offset=(0, frame.width * 0.03), opacity=shadow_strength)
    canvas.paste(frame, (int(x), int(y)), mask)
    return box, scale, (int(x) + offset[0], int(y) + offset[1])


def magnified_callout(canvas: Image.Image, capture: Capture, scale: float, screen_origin: tuple[int, int],
                      magnify: float, margin: float, unit: float) -> tuple[int, int, int, int] | None:
    region = capture.callout
    if not region:
        return None
    rx, ry, rw, rh = region
    rx, ry = max(0, rx), max(0, ry)
    rw, rh = min(rw, capture.image.width - rx), min(rh, capture.image.height - ry)
    if rw < 10 or rh < 10:
        return None
    crop = capture.image.convert("RGB").crop((int(rx), int(ry), int(rx + rw), int(ry + rh)))
    k = scale * magnify
    cw, ch = int(rw * k), int(rh * k)
    max_w = canvas.width - 2 * margin
    if cw > max_w:
        k *= max_w / cw
        cw, ch = int(rw * k), int(rh * k)
    crop = crop.resize((cw, ch), Image.LANCZOS)
    # Centre the magnified card on the original element.
    cx = screen_origin[0] + (rx + rw / 2) * scale
    cy = screen_origin[1] + (ry + rh / 2) * scale
    x = min(max(cx - cw / 2, margin), canvas.width - margin - cw)
    y = min(max(cy - ch / 2, margin), canvas.height - margin - ch)
    radius = 22 * unit * magnify
    box = (int(x), int(y), int(x + cw), int(y + ch))
    shadow(canvas, box, radius=radius, blur=34 * unit, offset=(0, 18 * unit), opacity=0.5)
    border = int(max(2, 5 * unit))
    ImageDraw.Draw(canvas).rounded_rectangle([box[0] - border, box[1] - border, box[2] + border, box[3] + border],
                                             radius=radius + border, fill=ACCENT_SOFT)
    canvas.paste(crop, (box[0], box[1]), rounded_mask((cw, ch), radius))
    return box


# --------------------------------------------------------------------------
# App Store screenshots

def compose_screenshot(capture: Capture, headline: str, support: str, size: tuple[int, int],
                       headline_size: float, support_size: float, headline_lines: int) -> tuple[Image.Image, dict]:
    W, H = size
    phone = capture.device == "iphone"
    unit = W / 1320 if phone else H / 2868
    canvas = background(size, glow_center=(W / 2, H * 0.58), glow_radius=W * 0.75)
    draw = ImageDraw.Draw(canvas)
    side = 90 * unit if phone else 160 * unit

    top = 150 * unit if phone else 130 * unit
    hf = font("display", headline_size)
    lines = wrap_balanced(headline, hf, W - 2 * side, 2) or [headline]
    line_h = headline_size * 1.08
    # Every screenshot reserves the same text height; shorter headlines are centred in it.
    reserved_top = top
    top += (headline_lines - len(lines)) * line_h / 2
    hbox = draw_text_centered(draw, lines, hf, W / 2, top, line_h, WHITE)
    support_top = top + len(lines) * line_h + 30 * unit
    sf = font("text", support_size)
    sbox = draw_text_centered(draw, [support], sf, W / 2, support_top, support_size * 1.2, LAVENDER)
    text_bottom = reserved_top + headline_lines * line_h + 30 * unit + support_size * 1.25

    # Device: as large as fits, fully visible, centred.
    gap = 100 * unit
    bottom_margin = 120 * unit
    available_h = H - text_bottom - gap - bottom_margin
    ratio = capture.image.height / capture.image.width
    bezel_k = 0.034 if phone else 0.026
    screen_w = int(available_h / (ratio + 2 * bezel_k))
    screen_w = min(screen_w, int(W * (0.80 if phone else 0.82)))
    frame_w = screen_w * (1 + 2 * bezel_k)
    frame_h = screen_w * (ratio + 2 * bezel_k)
    x = (W - frame_w) / 2
    y = text_bottom + gap + (available_h - frame_h) / 2

    # Viewfinder corners around the device, as in the icon.
    inset = 46 * unit
    corner_brackets(draw, (x - inset, y - inset, x + frame_w + inset, y + frame_h + inset), 92 * unit, 12 * unit, (255, 255, 255))
    device_box, scale, origin = place_device(canvas, capture, screen_w, x, y)
    callout_box = magnified_callout(canvas, capture, scale, origin, 1.16 if phone else 1.12, 44 * unit, unit)

    layout = {"headline": list(hbox), "support": list(sbox), "device": list(device_box), "callout": list(callout_box) if callout_box else None,
              "headlineLines": lines}
    return canvas, layout


# --------------------------------------------------------------------------
# Header and search artwork

def paste_icon(canvas: Image.Image, icon: Image.Image, x: float, y: float, size: float) -> tuple[int, int, int, int]:
    s = int(size)
    art = icon.convert("RGB").resize((s, s), Image.LANCZOS)
    radius = s * 0.225  # App Store icon corner shape (approximation of the squircle)
    shadow(canvas, (int(x), int(y), int(x) + s, int(y) + s), radius, s * 0.08, (0, s * 0.05), 0.45)
    canvas.paste(art, (int(x), int(y)), rounded_mask((s, s), radius))
    return (int(x), int(y), int(x) + s, int(y) + s)


def brand_row(canvas: Image.Image, icon: Image.Image, cx: float, top: float, icon_size: float, word_size: float) -> tuple[int, int, int, int]:
    draw = ImageDraw.Draw(canvas)
    wf = font("display", word_size)
    gap = icon_size * 0.28
    word_w = text_width("ExactSize", wf)
    total = icon_size + gap + word_w
    x = cx - total / 2
    ibox = paste_icon(canvas, icon, x, top, icon_size)
    tx = x + icon_size + gap
    ty = top + icon_size / 2
    draw.text((tx, ty), "ExactSize", font=wf, fill=WHITE, anchor="lm")
    tb = draw.textbbox((tx, ty), "ExactSize", font=wf, anchor="lm")
    return (min(ibox[0], tb[0]), min(ibox[1], tb[1]), max(ibox[2], tb[2]), max(ibox[3], tb[3]))


def size_pills(canvas: Image.Image, cx: float, top: float, height: float, before: str, after: str) -> tuple[int, int, int, int]:
    """[Before 4.8 MB] → [After 196 KB]: the real numbers from screenshot 1."""
    draw = ImageDraw.Draw(canvas)
    label_f = font("semibold", height * 0.26)
    value_f = font("display", height * 0.46)
    arrow_f = font("display", height * 0.5)
    pad = height * 0.42

    def pill_width(label: str, value: str) -> float:
        return pad * 2 + max(text_width(label.upper(), label_f, height * 0.02), text_width(value, value_f))

    w1, w2 = pill_width("Before", before), pill_width("After", after)
    arrow_w = height * 0.9
    total = w1 + arrow_w + w2
    x = cx - total / 2
    boxes = []
    for (label, value, w, fill, value_color, label_color) in [
        ("Before", before, w1, (255, 255, 255), WHITE, LAVENDER),
        ("After", after, w2, HIGHLIGHT, DEEPER, (70, 45, 5)),
    ]:
        box = (int(x), int(top), int(x + w), int(top + height))
        if label == "Before":
            overlay = Image.new("RGB", (box[2] - box[0], box[3] - box[1]), (255, 255, 255))
            mask = rounded_mask(overlay.size, height / 2).point(lambda v: int(v * 0.16))
            canvas.paste(overlay, box[:2], mask)
            ring = rounded_mask(overlay.size, height / 2)
            inner = Image.new("L", overlay.size, 0)
            k = max(2, int(height * 0.025))
            inner.paste(rounded_mask((overlay.width - 2 * k, overlay.height - 2 * k), height / 2 - k), (k, k))
            canvas.paste(Image.new("RGB", overlay.size, ACCENT_SOFT), box[:2], ImageChops.subtract(ring, inner))
        else:
            shadow(canvas, box, height / 2, height * 0.18, (0, height * 0.08), 0.45)
            canvas.paste(Image.new("RGB", (box[2] - box[0], box[3] - box[1]), fill), box[:2], rounded_mask((box[2] - box[0], box[3] - box[1]), height / 2))
        mid = x + w / 2
        draw.text((mid, top + height * 0.33), label.upper(), font=label_f, fill=label_color, anchor="mm")
        draw.text((mid, top + height * 0.66), value, font=value_f, fill=value_color, anchor="mm")
        boxes.append(box)
        x += w
        if label == "Before":
            draw.text((x + arrow_w / 2, top + height / 2), "→", font=arrow_f, fill=WHITE, anchor="mm")
            x += arrow_w
    return (boxes[0][0], boxes[0][1], boxes[1][2], boxes[1][3])


def compose_header(name: str, size: tuple[int, int], safe: tuple[int, int, int, int], captures: dict, icon: Image.Image,
                   sizes: tuple[str, str]) -> tuple[Image.Image, dict]:
    W, H = size
    sx, sy, sw, sh = safe
    canvas = background(size, glow_center=(sx + sw / 2, sy + sh / 2), glow_radius=W * 0.42)
    draw = ImageDraw.Draw(canvas)

    # Auxiliary art: the real app before (Configure, 4.8 MB original) and after (Export, result).
    phone_w = int(min(W * 0.17, H * 0.40)) if name == "21x9" else int(W * 0.19)
    left_cap, right_cap = captures[("iphone", 2)], captures[("iphone", 1)]
    gap_to_safe = W * 0.045
    left_x = sx - gap_to_safe - phone_w * 1.068
    right_x = sx + sw + gap_to_safe
    phone_top = sy - (H * 0.10 if name == "21x9" else H * 0.06)
    corner_brackets(draw, (left_x - 30, phone_top - 30, left_x + phone_w * 1.068 + 30, H + 200), phone_w * 0.1, max(6, phone_w * 0.012), WHITE)
    corner_brackets(draw, (right_x - 30, phone_top - 30, right_x + phone_w * 1.068 + 30, H + 200), phone_w * 0.1, max(6, phone_w * 0.012), WHITE)
    left_box, _, _ = place_device(canvas, left_cap, phone_w, left_x, phone_top)
    right_box, _, _ = place_device(canvas, right_cap, phone_w, right_x, phone_top)
    tag_f = font("semibold", phone_w * 0.07)
    for box, label in [(left_box, "Before"), (right_box, "After")]:
        draw.text(((box[0] + box[2]) / 2, box[1] - phone_w * 0.13), label.upper(), font=tag_f, fill=LAVENDER, anchor="ms")

    # Key art, all inside the safe area.
    cx = sx + sw / 2
    if name == "21x9":
        icon_size, word, head, sup, pill_h, gaps = sh * 0.20, sh * 0.105, sh * 0.175, sh * 0.075, sh * 0.17, (sh * 0.055, sh * 0.035, sh * 0.075)
        head_lines_max, sup_lines_max = 1, 1
    else:
        icon_size, word, head, sup, pill_h, gaps = sh * 0.15, sh * 0.08, sh * 0.15, sh * 0.06, sh * 0.13, (sh * 0.05, sh * 0.03, sh * 0.06)
        head_lines_max, sup_lines_max = 2, 2
    head = fit_size([HEADER_HEADLINE], "display", head, sw * 0.98, head_lines_max)
    sup = fit_size([HEADER_SUPPORT], "text", sup, sw * 0.98, sup_lines_max)
    hf, sf = font("display", head), font("text", sup)
    head_lines = wrap_balanced(HEADER_HEADLINE, hf, sw * 0.98, head_lines_max)
    sup_lines = wrap_balanced(HEADER_SUPPORT, sf, sw * 0.98, sup_lines_max)
    block_h = icon_size + gaps[0] + len(head_lines) * head * 1.06 + gaps[1] + len(sup_lines) * sup * 1.25 + gaps[2] + pill_h
    top = sy + (sh - block_h) / 2
    brand = brand_row(canvas, icon, cx, top, icon_size, word)
    y = top + icon_size + gaps[0]
    hbox = draw_text_centered(draw, head_lines, hf, cx, y, head * 1.06, WHITE)
    y += len(head_lines) * head * 1.06 + gaps[1]
    sbox = draw_text_centered(draw, sup_lines, sf, cx, y, sup * 1.25, LAVENDER)
    y += len(sup_lines) * sup * 1.25 + gaps[2]
    pbox = size_pills(canvas, cx, y, pill_h, *sizes)
    layout = {"safeArea": list(safe), "keyArt": {"brand": list(brand), "headline": list(hbox), "support": list(sbox), "sizes": list(pbox)},
              "auxiliary": {"before": list(left_box), "after": list(right_box)}}
    return canvas, layout


def benefit_glyph(draw: ImageDraw.ImageDraw, kind: str, cx: float, cy: float, s: float, color: tuple, accent: tuple) -> None:
    w = max(3, s * 0.085)
    if kind == "gauge":
        r = s * 0.42
        draw.arc([cx - r, cy - r, cx + r, cy + r], 150, 390, fill=color, width=int(w))
        angle = math.radians(-30)
        draw.line([(cx, cy), (cx + r * 0.78 * math.cos(angle), cy + r * 0.78 * math.sin(angle))], fill=accent, width=int(w))
        draw.ellipse([cx - w, cy - w, cx + w, cy + w], fill=accent)
    elif kind == "frame":
        b = s * 0.42
        corner_brackets(draw, (cx - b, cy - b, cx + b, cy + b), s * 0.22, w, color)
        draw.rounded_rectangle([cx - s * 0.2, cy - s * 0.2, cx + s * 0.2, cy + s * 0.2], radius=s * 0.06, outline=accent, width=int(w))
    elif kind == "lock":
        bw, bh = s * 0.62, s * 0.46
        top = cy - s * 0.02
        r = s * 0.2
        draw.arc([cx - r, top - r * 1.9, cx + r, top + r * 0.1], 180, 360, fill=color, width=int(w))
        draw.line([(cx - r, top - r * 0.9), (cx - r, top)], fill=color, width=int(w))
        draw.line([(cx + r, top - r * 0.9), (cx + r, top)], fill=color, width=int(w))
        draw.rounded_rectangle([cx - bw / 2, top, cx + bw / 2, top + bh], radius=s * 0.08, fill=color)
        draw.ellipse([cx - s * 0.06, top + bh * 0.32, cx + s * 0.06, top + bh * 0.32 + s * 0.12], fill=accent)


def compose_search(size: tuple[int, int], safe: tuple[int, int, int, int], captures: dict, icon: Image.Image,
                   sizes: tuple[str, str]) -> tuple[Image.Image, dict]:
    W, H = size
    sx, sy, sw, sh = safe
    canvas = background(size, glow_center=(W / 2, sy + sh * 0.45), glow_radius=W * 0.45)
    draw = ImageDraw.Draw(canvas)

    # Auxiliary art: two real screens peeking in from the edges, tilted inwards.
    phone_w = int(sx * 0.80)
    for cap, side in [(captures[("iphone", 5)], "left"), (captures[("iphone", 3)], "right")]:
        frame, mask, _, _ = device_frame(cap, phone_w)
        layer = Image.new("RGBA", frame.size)
        layer.paste(frame, (0, 0), mask)
        angle = 8 if side == "left" else -8
        rotated = layer.rotate(angle, resample=Image.BICUBIC, expand=True)
        # Entirely outside the safe area, so they never cover the key art.
        x = int(sx - rotated.width - sx * 0.02) if side == "left" else int(sx + sw + sx * 0.02)
        y = int(sy - H * 0.04)
        shadow_mask = rotated.getchannel("A").filter(ImageFilter.GaussianBlur(phone_w * 0.04)).point(lambda v: int(v * 0.55))
        canvas.paste(Image.new("RGB", rotated.size, (5, 4, 20)), (x, int(y + phone_w * 0.04)), shadow_mask)
        canvas.paste(rotated.convert("RGB"), (x, y), rotated.getchannel("A"))

    cx = sx + sw / 2
    # 1. Brand row.
    icon_size = sh * 0.15
    brand = brand_row(canvas, icon, cx, sy + sh * 0.02, icon_size, sh * 0.08)
    # 2. The proof: real before and after sizes.
    pill_h = sh * 0.24
    pills = size_pills(canvas, cx, sy + sh * 0.25, pill_h, *sizes)
    # 3. Three benefits.
    tiles_top = sy + sh * 0.60
    tile_h = sh * 0.38
    tile_gap = sw * 0.03
    tile_w = (sw - 2 * tile_gap) / 3
    label_size = fit_size([f"{a} {b}" for _, a, b in SEARCH_BENEFITS], "display", tile_h * 0.3, tile_w * 0.56, 2)
    lf = font("display", label_size)
    tiles = []
    for i, (kind, first, second) in enumerate(SEARCH_BENEFITS):
        x0 = sx + i * (tile_w + tile_gap)
        box = (int(x0), int(tiles_top), int(x0 + tile_w), int(tiles_top + tile_h))
        overlay = Image.new("RGB", (box[2] - box[0], box[3] - box[1]), (255, 255, 255))
        canvas.paste(overlay, box[:2], rounded_mask(overlay.size, tile_h * 0.22).point(lambda v: int(v * 0.13)))
        glyph = tile_h * 0.52
        benefit_glyph(draw, kind, x0 + tile_h * 0.16 + glyph / 2, tiles_top + tile_h / 2, glyph, WHITE, HIGHLIGHT)
        tx = x0 + tile_h * 0.24 + glyph
        draw.text((tx, tiles_top + tile_h / 2 - label_size * 0.56), first, font=lf, fill=WHITE, anchor="lm")
        draw.text((tx, tiles_top + tile_h / 2 + label_size * 0.56), second, font=lf, fill=WHITE, anchor="lm")
        tiles.append(list(box))
    layout = {"safeArea": list(safe), "keyArt": {"brand": list(brand), "sizes": list(pills), **{f"benefit{i + 1}": t for i, t in enumerate(tiles)}}}
    return canvas, layout


# --------------------------------------------------------------------------
# Output

def srgb_profile() -> bytes:
    return ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()


def save_png(image: Image.Image, path: Path, icc: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGB").save(path, "PNG", optimize=True, icc_profile=icc)


def contact_sheet(out: Path, files: dict, icc: bytes) -> Path:
    W = 4200
    pad = 70
    bg = vertical_gradient((W, 10), [(0, (22, 21, 40)), (1, (22, 21, 40))])
    title_f, label_f = font("display", 64), font("text", 30)
    rows = []

    def row(paths: list[Path], height: int, caption: str):
        imgs = [Image.open(p) for p in paths]
        scaled = [im.resize((int(im.width * height / im.height), height), Image.LANCZOS) for im in imgs]
        rows.append((caption, scaled, [p.name for p in paths]))

    row(files["iphone"], 1000, "iPhone 6.9-inch (1320 × 2868) — also exported at 6.3-inch (1206 × 2622)")
    row(files["ipad"], 760, "iPad 13-inch (2064 × 2752)")
    row(files["header"], 700, "Product page header (3840 × 1646, 5244 × 2950 universal) and search results (3840 × 2560)")
    total_h = pad + 120
    for _, imgs, _ in rows:
        total_h += 60 + imgs[0].height + 60 + pad
    sheet = Image.new("RGB", (W, total_h), (22, 21, 40))
    d = ImageDraw.Draw(sheet)
    d.text((pad, pad), "ExactSize — App Store assets (en-GB)", font=title_f, fill=WHITE)
    y = pad + 120
    for caption, imgs, names in rows:
        d.text((pad, y), caption, font=label_f, fill=LAVENDER)
        y += 60
        total_w = sum(im.width for im in imgs) + pad * (len(imgs) - 1)
        k = min(1.0, (W - 2 * pad) / total_w)
        x = pad
        for im, name in zip(imgs, names):
            im2 = im if k == 1 else im.resize((int(im.width * k), int(im.height * k)), Image.LANCZOS)
            sheet.paste(im2, (int(x), int(y)))
            d.text((x, y + im2.height + 14), name, font=label_f, fill=(170, 170, 200))
            x += im2.width + pad * k
        y += int(imgs[0].height * k) + 60 + pad
    sheet = sheet.crop((0, 0, W, y))
    path = out / "preview" / "contact-sheet.png"
    save_png(sheet, path, icc)
    return path


def safe_area_preview(image: Image.Image, safe: tuple[int, int, int, int], path: Path, icc: bytes) -> None:
    preview = image.copy()
    d = ImageDraw.Draw(preview)
    x, y, w, h = safe
    width = max(4, image.width // 600)
    d.rectangle([x, y, x + w, y + h], outline=(0, 255, 160), width=width)
    d.text((x + 20, y + 16), "Apple art safe area", font=font("semibold", image.width / 90), fill=(0, 255, 160))
    preview.thumbnail((2400, 2400), Image.LANCZOS)
    save_png(preview, path, icc)


def load_captures(directory: Path) -> dict:
    captures = {}
    for device in ("iphone", "ipad"):
        for number, _, _ in SHOTS:
            png = directory / f"{device}-{number:02d}.png"
            meta_path = directory / f"{device}-{number:02d}.json"
            if not png.exists():
                raise SystemExit(f"Missing capture {png}")
            meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
            captures[(device, number)] = Capture(device, number, Image.open(png).convert("RGB"), meta)
    return captures


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--captures", required=True, type=Path)
    parser.add_argument("--icon", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()

    captures = load_captures(args.captures)
    icon = Image.open(args.icon)
    icc = srgb_profile()
    out = args.out
    layout: dict = {"screenshots": {}, "header": {}, "search": {}}

    hero = captures[("iphone", 1)].meta.get("values", {})
    before, after = hero.get("before"), hero.get("after")
    if not before or not after:
        raise SystemExit("Capture iphone-01.json has no before/after sizes")
    layout["sizes"] = {"before": before, "after": after}

    sheet_files: dict = {"iphone": [], "ipad": [], "header": []}
    for (device, label), size in SCREENSHOT_SIZES.items():
        W, H = size
        phone = device == "iphone"
        unit = W / 1320 if phone else H / 2868
        side = 90 * unit if phone else 160 * unit
        headline_size = fit_size([h for _, h, _ in SHOTS], "display", (118 if phone else 120) * unit, W - 2 * side, 2)
        support_size = fit_size([s for _, _, s in SHOTS], "text", (60 if phone else 62) * unit, W - 2 * side, 1)
        hf = font("display", headline_size)
        lines = max(len(wrap_balanced(h, hf, W - 2 * side, 2) or [1, 2]) for _, h, _ in SHOTS)
        for number, headline, support in SHOTS:
            image, info = compose_screenshot(captures[(device, number)], headline, support, size, headline_size, support_size, lines)
            path = out / "screenshots" / device / label / f"{number:02d}-{SLUGS[number]}.png"
            save_png(image, path, icc)
            layout["screenshots"][str(path.relative_to(out))] = {"size": [W, H], **info}
            if label in ("6.9-inch", "13-inch"):
                sheet_files[device].append(path)
            print(f"wrote {path} ({W}x{H})")

    for name, (size, safe) in HEADER_SIZES.items():
        image, info = compose_header(name, size, safe, captures, icon, (before, after))
        path = out / "header" / f"ExactSize-header-{name}-{size[0]}x{size[1]}.png"
        save_png(image, path, icc)
        safe_area_preview(image, safe, out / "preview" / f"safe-area-header-{name}.png", icc)
        layout["header"][str(path.relative_to(out))] = {"size": list(size), **info}
        sheet_files["header"].append(path)
        print(f"wrote {path}")

    size, safe = SEARCH_SIZE
    image, info = compose_search(size, safe, captures, icon, (before, after))
    path = out / "search-results" / f"ExactSize-search-{size[0]}x{size[1]}.png"
    save_png(image, path, icc)
    safe_area_preview(image, safe, out / "preview" / "safe-area-search.png", icc)
    layout["search"][str(path.relative_to(out))] = {"size": list(size), **info}
    sheet_files["header"].append(path)
    print(f"wrote {path}")

    sheet = contact_sheet(out, sheet_files, icc)
    print(f"wrote {sheet}")
    layout["fonts"] = FONTS_USED
    (out / "layout.json").write_text(json.dumps(layout, indent=2))
    print("fonts:", json.dumps(FONTS_USED))


if __name__ == "__main__":
    main()
