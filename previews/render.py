#!/usr/bin/env python3
"""Render ANSI-escaped terminal output to a PNG that looks like a terminal screenshot."""
import re
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

# Terminal-like palette (against a dark background)
PALETTE = {
    "fg":          (220, 220, 220),
    "dim":         (140, 140, 140),
    "dim_cyan":    (88, 166, 200),
    "dim_green":   (124, 184, 124),
    "dim_yellow":  (200, 184, 120),
    "dim_red":     (200, 120, 120),
    "bold_red":    (255, 70, 70),
}
BG = (24, 24, 28)

ANSI = re.compile(r"\x1b\[([0-9;]*)m")

def style_for(code: str) -> tuple:
    """Map a `[…m` sequence to (color, bold)."""
    parts = [p for p in code.split(";") if p]
    if not parts:                        # \x1b[m
        return PALETTE["fg"], False
    bold = "1" in parts
    dim = "2" in parts
    # Find 31..37 color hint
    color_hint = next((p for p in parts if p in {"31","32","33","34","35","36","37"}), None)
    if bold and color_hint == "31":
        return PALETTE["bold_red"], True
    if dim and color_hint == "36":
        return PALETTE["dim_cyan"], False
    if dim and color_hint == "32":
        return PALETTE["dim_green"], False
    if dim and color_hint == "33":
        return PALETTE["dim_yellow"], False
    if dim and color_hint == "31":
        return PALETTE["dim_red"], False
    if dim:
        return PALETTE["dim"], False
    if parts == ["0"]:
        return PALETTE["fg"], False
    return PALETTE["fg"], bold

def parse(text: str):
    """Yield (color, bold, char) tuples."""
    color, bold = PALETTE["fg"], False
    i = 0
    while i < len(text):
        m = ANSI.match(text, i)
        if m:
            color, bold = style_for(m.group(1))
            i = m.end()
            continue
        yield color, bold, text[i]
        i += 1

def pick_font(size=20):
    candidates = [
        "/System/Library/Fonts/SFNSMono.ttf",
        "/Library/Fonts/Menlo.ttc",
        "/System/Library/Fonts/Menlo.ttc",
        "/Library/Fonts/SF-Mono-Regular.otf",
        "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
    ]
    for p in candidates:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size), ImageFont.truetype(p, size)
            except Exception:
                continue
    return ImageFont.load_default(), ImageFont.load_default()

def render(text: str, out_path: str, padding=20):
    text = text.rstrip("\n")
    regular, bold_font = pick_font(20)
    # Measure cell width via a known character
    bbox = regular.getbbox("M")
    cell_w = bbox[2] - bbox[0]
    cell_h = (bbox[3] - bbox[1]) + 8
    lines = text.split("\n")
    max_cols = max((sum(1 for _ in parse(line)) for line in lines), default=0)
    img_w = padding * 2 + cell_w * max(max_cols, 30)
    img_h = padding * 2 + cell_h * max(len(lines), 1)
    img = Image.new("RGB", (img_w, img_h), BG)
    d = ImageDraw.Draw(img)
    for li, line in enumerate(lines):
        x = padding
        y = padding + li * cell_h
        for color, bold, ch in parse(line):
            font = bold_font if bold else regular
            d.text((x, y), ch, fill=color, font=font)
            x += cell_w
    img.save(out_path, "PNG")
    print(f"wrote {out_path} ({img_w}x{img_h})")

if __name__ == "__main__":
    data = sys.stdin.read()
    out = sys.argv[1] if len(sys.argv) > 1 else "out.png"
    render(data, out)
