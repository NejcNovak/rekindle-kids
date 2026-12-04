#!/usr/bin/env python3
"""Draws the dashboard's icons as grayscale PNGs (stdlib only): the line-style weather icons
and the pictures of the morning checklist.

Run: python3 tools/make_icons.py   ->  extensions/dashboard/icons/<name>-<pixels>.png
The layout (render.awk) is written for a 600 px wide screen and scaled to SCREEN_W from
config.sh; the icons are drawn at that scale, with the same rounding as render.awk's sx().
Rerun after changing SCREEN_W: the old PNGs in icons/ are replaced.
Weather shapes are defined in unit coordinates (0..1, y down) and supersampled for smooth
edges. The checklist's pictures are the family's own drawings in kindle-all-icons/, scaled
to size and framed as its design has them (see the second half of this file).
"""
import math
import re
import struct
import sys
import zlib
from pathlib import Path

EXT = Path(__file__).resolve().parent.parent / "extensions" / "dashboard"
OUT = EXT / "icons"
# The settings: config.sh, and after it the household's own config.local.sh if there is
# one, whose lines replace the ones of the same name. So the last match of a name counts.
CONFIG = "\n".join(f.read_text() for f in (EXT / "config.sh", EXT / "config.local.sh") if f.exists())
SCREEN_W = int(re.findall(r"^SCREEN_W=(\d+)", CONFIG, re.M)[-1])
SCALE = SCREEN_W / 600
SIZES = {160: 6, 48: 3}  # icon size -> stroke width, in 600 px layout units
SS = 4  # supersampling factor


def scaled(v):
    """Layout units -> screen pixels, rounded like render.awk's sx()."""
    return int(v * SCALE + 0.5)


def circle(cx, cy, r):
    return lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def capsule(x1, y1, x2, y2, w):
    def inside(x, y):
        dx, dy = x2 - x1, y2 - y1
        t = max(0.0, min(1.0, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)))
        return (x - x1 - t * dx) ** 2 + (y - y1 - t * dy) ** 2 <= (w / 2) ** 2
    return inside


def polygon(points):
    def inside(x, y):
        hit = False
        for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
            if (ay > y) != (by > y) and x < ax + (y - ay) * (bx - ax) / (by - ay):
                hit = not hit
        return hit
    return inside


def cloud(d, dx=0.0, dy=0.0):
    """Cloud silhouette shrunk by d (so cloud(0) minus cloud(stroke) is its outline)."""
    parts = [circle(0.34 + dx, 0.58 + dy, 0.17 - d), circle(0.55 + dx, 0.46 + dy, 0.23 - d),
             circle(0.76 + dx, 0.60 + dy, 0.15 - d)]
    bottom = 0.75 + dy - d

    def inside(x, y):
        if y > bottom:
            return False
        if 0.34 + dx <= x <= 0.76 + dx and y >= 0.58 + dy:
            return True
        return any(p(x, y) for p in parts)
    return inside


def outline(shape, s):
    return [("ink", shape(0)), ("erase", shape(s))]


def sun(cx, cy, r, s):
    ops = [("ink", circle(cx, cy, r)), ("erase", circle(cx, cy, r - s))]
    for i in range(8):
        a = i * math.pi / 4
        ops.append(("ink", capsule(cx + (r + 0.07) * math.cos(a), cy + (r + 0.07) * math.sin(a),
                                   cx + (r + 0.15) * math.cos(a), cy + (r + 0.15) * math.sin(a), s)))
    return ops


def moon(cx, cy, r, s):
    ox, oy, k = 0.13 * r / 0.22, -0.09 * r / 0.22, 0.82
    outer = lambda x, y: circle(cx, cy, r)(x, y) and not circle(cx + ox, cy + oy, r * k)(x, y)
    inner = lambda x, y: circle(cx, cy, r - s)(x, y) and not circle(cx + ox, cy + oy, r * k + s)(x, y)
    return [("ink", outer), ("erase", inner)]


def with_cloud(back, s, dx=0.06, dy=0.08):
    return back + outline(lambda d: cloud(d, dx, dy), s)


def precip(s, kind):
    ops = outline(lambda d: cloud(d, 0, -0.12), s)
    xs = (0.36, 0.53, 0.70)
    for i, x in enumerate(xs):
        if kind == "rain":
            ops.append(("ink", capsule(x, 0.72, x - 0.05, 0.88, s)))
        elif kind == "drizzle":
            ops.append(("ink", circle(x - 0.02, 0.78 + 0.06 * (i % 2), s * 0.8)))
        elif kind == "snow":
            for y in (0.76, 0.90):
                ops.append(("ink", circle(x + (0.06 if y > 0.8 else 0), y, s * 0.9)))
    if kind == "storm":
        ops.append(("ink", polygon([(0.56, 0.62), (0.40, 0.82), (0.51, 0.82), (0.45, 0.97),
                                    (0.64, 0.75), (0.53, 0.75), (0.60, 0.62)])))
    return ops


def icons(s):
    return {
        "sun": sun(0.5, 0.5, 0.2, s),
        "moon": moon(0.48, 0.52, 0.28, s),
        "partly": with_cloud(sun(0.36, 0.36, 0.13, s), s),
        "partly-night": with_cloud(moon(0.36, 0.38, 0.17, s), s),
        "cloud": outline(lambda d: cloud(d, 0, 0.02), s),
        "fog": [("ink", capsule(x1, y, x2, y, s)) for x1, x2, y in
                ((0.18, 0.70, 0.34), (0.30, 0.82, 0.48), (0.18, 0.74, 0.62), (0.32, 0.82, 0.76))],
        "drizzle": precip(s, "drizzle"),
        "rain": precip(s, "rain"),
        "snow": precip(s, "snow"),
        "storm": precip(s, "storm"),
    }


def umbrella(s, part):
    """Chance of rain, from the checklist's design: a 32-unit drawing taking `part` of the box."""
    def u(c):
        return 0.5 + (c - 16) / 32 * part
    cx, cy, r = u(16), u(17), 13 / 32 * part
    ops = [("ink", lambda x, y: circle(cx, cy, r + s / 2)(x, y) and y <= cy + s / 2),      # canopy, flat underneath
           ("erase", lambda x, y: circle(cx, cy, r - s / 2)(x, y) and y <= cy - s / 2),
           ("ink", capsule(u(16), u(17), u(16), u(25.5), s)), ("ink", capsule(u(16), u(2.5), u(16), u(4), s))]
    hook = [(u(19 + 3 * math.cos(math.pi * (1 - i / 6))), u(25.5 + 3 * math.sin(math.pi * (1 - i / 6)))) for i in range(7)]
    return ops + [("ink", capsule(*a, *b, s)) for a, b in zip(hook, hook[1:])]


def render(ops, size):
    n = size * SS
    rows = []
    for py in range(size):
        row = bytearray()
        for px in range(size):
            ink = 0
            for sy in range(SS):
                for sx in range(SS):
                    x, y = (px * SS + sx + 0.5) / n, (py * SS + sy + 0.5) / n
                    for mode, shape in reversed(ops):
                        if shape(x, y):
                            ink += mode == "ink"
                            break
            row.append(255 - round(255 * ink / (SS * SS)))
        rows.append(bytes(row))
    return rows


def dots(filled, n=5):
    """Rain-chance strip: n circles, the first `filled` solid, the rest outlined."""
    d, gap, stroke = scaled(13), scaled(24), scaled(2)  # diameter, spacing, outline
    w, h = gap * (n - 1) + d + 1, d + 1
    rows = []
    for py in range(h):
        row = bytearray()
        for px in range(w):
            ink = 0
            for sy in range(SS):
                for sx in range(SS):
                    x, y = px + (sx + 0.5) / SS, py + (sy + 0.5) / SS
                    k = min(n - 1, int(x // gap))
                    r = math.hypot(x - (k * gap + h / 2), y - h / 2)
                    ink += r <= d / 2 and (k < filled or r >= d / 2 - stroke)
            row.append(255 - round(255 * ink / (SS * SS)))
        rows.append(bytes(row))
    return rows


# --- The morning checklist's pictures ------------------------------------------------------
# The checklist follows a design drawn on an artboard 920 px wide and 1240 high. render.awk
# lays it out in those units, and the sizes here are in them too: dpx() scales them to the
# screen with render.awk's rounding, and the files are named by the result.
# The drawings are the family's own, in kindle-all-icons/: white-filled figures with black
# lines and a black contour on a transparent background, shown whole (their own margins and
# all), as the design shows them:
#   checklist-states/<thing>-outline.png, <thing>-filled.png   a thing to do: not done, done
#   routine-and-activities/ and the rest of checklist-states/  what a child has on that day
#   kid-portraits/                                             the children's faces
# config.sh (KID1, KID2, KID1_TAKE, KID2_TAKE) and render.awk use the files' own names.
# Made here, having no drawing: a thing's tile around its picture, the star, and (with the
# weather icons) the umbrella.
DESIGN = 920
GIVEN = EXT.parent.parent / "kindle-all-icons"
TILE_W, TILE_H, EDGE = 198, 170, 2  # a thing's tile; its thick "done" border reaches EDGE beyond it, so every tile file does
PICTURE, STAR, FACE, ACTIVITY, WEATHER = 146, 132, 144, (92, 96), 84  # ACTIVITY: two side by side, or one. WEATHER: stroke 5.
# The rewards for a finished list (rewards/). An avatar, named like a child's face (KID1,
# KID2 in config.sh: boy-curly-hair -> boy-*), takes the face's place; anything else is a
# friend, beside the face. These drawings leave more margin than the faces do, so they are
# drawn larger by these factors: an avatar's figure then is as tall as the face's.
FRIEND, AVATAR_ZOOM, FRIEND_ZOOM = 128, 1.06, 1.15
# The weekend's checklist has only the first three things, so there is room to draw it all
# bigger: those three tiles, frames and ticks and pictures included, by BIG; the faces and
# the avatars at FACE2, the friends at FRIEND2. (Its star is the weekday's.)
BIG_THINGS = ("toilet", "brush-teeth", "get-dressed")  # the first three of THING in render.awk
TILE2_W, TILE2_H, EDGE2 = 268, 230, 3
BIG = TILE2_W / TILE_W
PICTURE2, FACE2, FRIEND2 = 197, 216, 180
KIDS = tuple(re.findall(rf"^{kid}=\"?([^\"\s#]+)", CONFIG, re.M)[-1].split("-")[0] + "-" for kid in ("KID1", "KID2"))


def dpx(v):
    """Design px -> screen pixels, rounded like render.awk's sx()."""
    return int(v * SCREEN_W / DESIGN + 0.5)


def read_png(path):
    """An 8-bit PNG that isn't interlaced -> (width, height, bytes per pixel, rows)."""
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{path} is not a PNG"
    w, h, bits, kind, _, _, laced = struct.unpack(">IIBBBBB", data[16:29])
    assert bits == 8 and not laced and kind in (0, 2, 4, 6), f"{path}: only plain 8-bit PNGs"
    n = {0: 1, 2: 3, 4: 2, 6: 4}[kind]
    packed, i = b"", 8
    while i < len(data):
        size, chunk = struct.unpack(">I4s", data[i:i + 8])
        if chunk == b"IDAT":
            packed += data[i + 8:i + 8 + size]
        i += 12 + size
    raw, stride = zlib.decompress(packed), w * n
    rows, prev = [], bytearray(stride)
    for y in range(h):  # undo each row's filter
        f = raw[y * (stride + 1)]
        cur = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if f == 1:
            for x in range(n, stride):
                cur[x] = (cur[x] + cur[x - n]) & 255
        elif f == 2:
            for x in range(stride):
                cur[x] = (cur[x] + prev[x]) & 255
        elif f == 3:
            for x in range(stride):
                cur[x] = (cur[x] + (((cur[x - n] if x >= n else 0) + prev[x]) >> 1)) & 255
        elif f == 4:
            for x in range(stride):
                a, b, c = cur[x - n] if x >= n else 0, prev[x], prev[x - n] if x >= n else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                cur[x] = (cur[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(cur)
        prev = cur
    return w, h, n, rows


def on_white(path):
    """A drawing as it looks on a white screen -> (width, height, rows of grey)."""
    w, h, n, rows = read_png(path)
    assert n == 4, f"{path}: expected a PNG with a transparent background"
    return w, h, [bytes(((r[4 * x] + r[4 * x + 1] + r[4 * x + 2]) * r[4 * x + 3] // 3 + 255 * (255 - r[4 * x + 3])) // 255
                        for x in range(w)) for r in rows]


def fit(image, size, zoom=1.0):
    """A picture scaled to size x size, a pixel clear of the edges; with a zoom, larger
    than that about its middle, losing margin. Smoothed both ways: these go down a little
    (256 px drawings) and a lot (the 1254 px portraits)."""
    w, h, rows = image
    k = max(w, h) / (size - 2) / zoom  # source pixels per pixel
    left, top = (w - k * size) / 2, (h - k * size) / 2
    n = max(2, math.ceil(k))  # samples per pixel, each way

    def at(x, y):
        return rows[y][x] if 0 <= x < w and 0 <= y < h else 255

    out = []
    for py in range(size):
        row = bytearray()
        for px in range(size):
            total = 0.0
            for j in range(n):
                y = top + (py + (j + 0.5) / n) * k - 0.5
                y0 = math.floor(y)
                fy = y - y0
                for i in range(n):
                    x = left + (px + (i + 0.5) / n) * k - 0.5
                    x0 = math.floor(x)
                    fx = x - x0
                    total += ((at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx) * (1 - fy)
                              + (at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx) * fy)
            row.append(round(total / (n * n)))
        out.append(bytes(row))
    return out


# What is drawn here is made of signed distance functions: negative inside a shape,
# positive outside, in the picture's own units. That gives smooth edges from one sample
# per pixel, and a border is the band just inside a shape's edge.
def sd_circle(cx, cy, r):
    return lambda x, y: math.hypot(x - cx, y - cy) - r


def sd_seg(x1, y1, x2, y2, w):
    dx, dy = x2 - x1, y2 - y1
    n = dx * dx + dy * dy

    def dist(x, y):
        t = max(0.0, min(1.0, ((x - x1) * dx + (y - y1) * dy) / n))
        return math.hypot(x - x1 - t * dx, y - y1 - t * dy) - w / 2
    return dist


def sd_box(x1, y1, x2, y2, r):
    cx, cy, hx, hy = (x1 + x2) / 2, (y1 + y2) / 2, (x2 - x1) / 2 - r, (y2 - y1) / 2 - r

    def dist(x, y):
        qx, qy = abs(x - cx) - hx, abs(y - cy) - hy
        return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r
    return dist


def sd_poly(points, grow=0.0):
    """A polygon, grown by `grow` (which also rounds its corners)."""
    edges = [(ax, ay, bx - ax, by - ay) for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1])]

    def dist(x, y):
        best, inside = 1e18, False
        for ax, ay, ex, ey in edges:
            t = max(0.0, min(1.0, ((x - ax) * ex + (y - ay) * ey) / (ex * ex + ey * ey)))
            best = min(best, (x - ax - t * ex) ** 2 + (y - ay - t * ey) ** 2)
            if (ay > y) != (ay + ey > y) and x < ax + (y - ay) * ex / ey:
                inside = not inside
        return (-math.sqrt(best) if inside else math.sqrt(best)) - grow
    return dist


def sd_dashes(points, width, dash, gap):
    """A dashed line with round ends along a polygon's edge."""
    edges, run = [], 0.0
    for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
        length = math.hypot(bx - ax, by - ay)
        edges.append((ax, ay, (bx - ax) / length, (by - ay) / length, length, run))
        run += length

    def dist(x, y):
        best = 1e18
        for ax, ay, ux, uy, length, start in edges:
            t = max(0.0, min(length, (x - ax) * ux + (y - ay) * uy))
            d = math.hypot(x - ax - t * ux, y - ay - t * uy)
            along = (start + t) % (dash + gap)
            if along > dash:  # in a gap: as far as the nearer dash's end
                d = math.hypot(d, min(along - dash, dash + gap - along))
            best = min(best, d)
        return best - width / 2
    return dist


def paint(w, h, k, origin=(0.0, 0.0), before=(), under=None, after=()):
    """Rows of a w x h picture, k pixels to the unit, its corner at `origin`. `before` and
    `after` are steps (inks, shape, edge): black or white wherever shape(x, y) <= edge, in
    order. `under` is (rows of grey, left, top): a picture laid in between the two."""
    rows = []
    for py in range(h):
        y = (py + 0.5) / k + origin[1]
        row = bytearray()
        for px in range(w):
            x = (px + 0.5) / k + origin[0]
            v = 0.0
            for steps in (before, None, after):
                if steps is None:
                    if under and 0 <= py - under[2] < len(under[0]) and 0 <= px - under[1] < len(under[0][0]):
                        v += (1 - v) * (1 - under[0][py - under[2]][px - under[1]] / 255)
                    continue
                for inks, shape, edge in steps:
                    a = 0.5 - (shape(x, y) - edge) * k  # how much of the pixel the shape covers
                    if a > 0:
                        a = min(a, 1.0)
                        v = v + (1 - v) * a if inks else v * (1 - a)
            row.append(255 - round(255 * v))
        rows.append(bytes(row))
    return rows


def tile(picture, done, w=TILE_W, h=TILE_H, edge=EDGE, q=1.0):
    """A thing to do as the design draws it: its picture in a rounded frame, w x h. Done: a
    thick frame, which reaches `edge` beyond that, and a tick in a black disc at the top
    right. Both come out the same size. q is how much bigger than the design's tile this
    one is: its frame, corners and tick grow with it."""
    k = SCREEN_W / DESIGN
    if done:
        frame = sd_box(-edge, -edge, w + edge, h + edge, 14 * q)
        cx, cy = w - 30 * q, 30 * q
        down = sd_seg(cx - 7 * q, cy + 0.5 * q, cx - 2.5 * q, cy + 5 * q, 3.6 * q)
        up = sd_seg(cx - 2.5 * q, cy + 5 * q, cx + 7 * q, cy - 4.5 * q, 3.6 * q)
        before = [(True, frame, 0.0), (False, frame, -7.0 * q)]
        after = [(False, sd_circle(cx, cy, 21 * q), 0.0), (True, sd_circle(cx, cy, 18 * q), 0.0),
                 (False, lambda x, y: min(down(x, y), up(x, y)), 0.0)]
    else:
        frame = sd_box(0, 0, w, h, 14 * q)
        before, after = [(True, frame, 0.0), (False, frame, -2.0 * q)], []
    left = round((w / 2 + edge) * k - len(picture) / 2)
    top = round((h / 2 + edge) * k - len(picture) / 2)
    return paint(dpx(w + 2 * edge), dpx(h + 2 * edge), k, (-edge, -edge), before, (picture, left, top), after)


def star(earned):
    """The star beside the first three things: a dashed outline until it is earned."""
    points = [(50, 8.4), (61.76, 38.22), (93.75, 40.19), (69.02, 60.58), (77.04, 91.61),
              (50, 74.4), (22.96, 91.61), (30.98, 60.58), (6.25, 40.19), (38.24, 38.22)]  # the design's, in a 100 box
    size = dpx(STAR)
    steps = [(True, sd_poly(points, 3.5), 0.0)] if earned else [(True, sd_dashes(points, 3, 7, 7), 0.0)]
    return paint(size, size, size / 100, before=steps)


def png(rows):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    raw = b"".join(b"\x00" + r for r in rows)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 0, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.png"):  # sizes from another SCREEN_W
        old.unlink()
    sizes = [(scaled(size), scaled(stroke)) for size, stroke in SIZES.items()] + [(dpx(WEATHER), dpx(5))]
    for size, stroke in sizes:
        drawings = icons(stroke / size)
        if size == dpx(WEATHER):  # the checklist's: the umbrella goes with them
            drawings["umbrella"] = umbrella(stroke / size, 68 / WEATHER)
        for name, ops in drawings.items():
            rows = render(ops, size)
            assert len(rows) == size and all(len(r) == size for r in rows)
            ink = sum(255 - v for r in rows for v in r)
            assert ink > 0, f"{name} came out blank"
            (OUT / f"{name}-{size}.png").write_bytes(png(rows))
            print(f"{name}-{size}.png")
    for n in range(6):
        (OUT / f"dots-{n}.png").write_bytes(png(dots(n)))
        print(f"dots-{n}.png")
    assert GIVEN.is_dir(), f"{GIVEN} is missing: the checklist's drawings"

    def save(name, rows):
        assert any(v < 128 for r in rows for v in r), f"{name} came out blank"
        (OUT / f"{name}.png").write_bytes(png(rows))
        print(f"{name}.png")

    states = GIVEN / "checklist-states"
    for outline in sorted(states.glob("*-outline.png")):
        thing = outline.name[:-len("-outline.png")]
        size = f"{dpx(TILE_W + 2 * EDGE)}x{dpx(TILE_H + 2 * EDGE)}"
        save(f"{thing}-todo-{size}", tile(fit(on_white(outline), dpx(PICTURE)), False))
        save(f"{thing}-done-{size}", tile(fit(on_white(states / f"{thing}-filled.png"), dpx(PICTURE)), True))
        if thing in BIG_THINGS:
            size = f"{dpx(TILE2_W + 2 * EDGE2)}x{dpx(TILE2_H + 2 * EDGE2)}"
            big = TILE2_W, TILE2_H, EDGE2, BIG
            save(f"{thing}-todo-{size}", tile(fit(on_white(outline), dpx(PICTURE2)), False, *big))
            save(f"{thing}-done-{size}", tile(fit(on_white(states / f"{thing}-filled.png"), dpx(PICTURE2)), True, *big))
    for source in sorted([*(GIVEN / "routine-and-activities").glob("*.png"), *states.glob("*.png")]):
        if source.stem.endswith(("-outline", "-filled")) or (states / f"{source.stem}-outline.png").exists():
            continue  # a thing to do, made above
        image = on_white(source)
        for size in ACTIVITY:
            save(f"{source.stem}-{dpx(size)}", fit(image, dpx(size)))
    for source in sorted((GIVEN / "rewards").glob("*.png")):
        image = on_white(source)
        if source.stem.startswith(KIDS):
            for size in (FACE, FACE2):
                save(f"{source.stem}-{dpx(size)}", fit(image, dpx(size), AVATAR_ZOOM))
        else:
            for size in (FRIEND, FRIEND2):
                save(f"{source.stem}-{dpx(size)}", fit(image, dpx(size), FRIEND_ZOOM))
    for source in sorted((GIVEN / "kid-portraits").glob("*.png")):
        image = on_white(source)
        for size in (FACE, FACE2):
            save(f"{source.stem}-{dpx(size)}", fit(image, dpx(size)))
    save(f"star-todo-{dpx(STAR)}", star(False))
    save(f"star-done-{dpx(STAR)}", star(True))


if __name__ == "__main__":
    sys.exit(main())
