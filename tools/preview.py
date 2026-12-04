#!/usr/bin/env python3
"""Mac-side preview: turns render.awk's drawing commands into an HTML page at the screen's size.

  awk -v W=1072 -v H=1448 -v place=Vienna -f extensions/dashboard/render.awk weather.csv | python3 tools/preview.py > preview.html
Add --zones to outline the tap zones. The icons are embedded, so the page opens from anywhere.
Text is approximated with Helvetica (baseline ~0.8*px below the FBInk top margin).
"""
import base64
import html
import struct
import sys
from pathlib import Path

ICONS = Path(__file__).resolve().parent.parent / "extensions" / "dashboard" / "icons"
show_zones = "--zones" in sys.argv
width, height = 600, 800
parts = []
for line in sys.stdin.read().splitlines():
    kind, *f = line.split("|")
    if kind == "S":
        width, height = int(f[0]), int(f[1])
    elif kind == "R":
        x, y, w, h, color = f
        fill = {"B": "#000", "W": "#fff"}.get(color) or "#" + color[-1].lower() * 6  # GRAYA -> #aaaaaa
        parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{fill}"/>')
    elif kind == "I":
        name, x, y = f
        png = (ICONS / f"{name}.png").read_bytes()
        w, h = struct.unpack(">II", png[16:24])
        parts.append(f'<image href="data:image/png;base64,{base64.b64encode(png).decode()}" x="{x}" y="{y}" width="{w}" height="{h}"/>')
    elif kind == "T":
        style, px, left, right, top, flags, text = f[0], int(f[1]), int(f[2]), int(f[3]), int(f[4]), f[5], "|".join(f[6:])
        centred = "c" in flags
        x = (left + width - right) / 2 if centred else left
        parts.append(f'<text x="{x}" y="{top + 0.8 * px}" font-size="{px}" font-weight="{"bold" if style == "B" else "normal"}"'
                     f' text-anchor="{"middle" if centred else "start"}" fill="{"#fff" if "i" in flags else "#000"}">{html.escape(text)}</text>')
    elif kind == "Z" and show_zones:
        x1, y1, x2, y2 = (min(int(v), limit) for v, limit in zip(f[:4], (width, height, width, height)))
        parts.append(f'<rect x="{x1 + 2}" y="{y1 + 2}" width="{x2 - x1 - 4}" height="{y2 - y1 - 4}" fill="none" stroke="#d00"'
                     f' stroke-width="3" stroke-dasharray="12 8"/><text x="{x1 + 10}" y="{y2 - 12}" font-size="22" fill="#d00">{html.escape(f[4])}</text>')
print('<!doctype html><meta charset="utf-8"><title>Dashboard preview</title>'
      f'<body style="margin:0;background:#888"><svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}"'
      ' style="background:#fff;font-family:Helvetica,Arial,sans-serif;display:block">' + "".join(parts) + "</svg></body>")
