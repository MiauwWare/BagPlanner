"""Generate the VendorPlanner logo without any third-party packages.

Outputs (paths relative to the addon folder):
  media/logo.tga    64x64 32-bit TGA  - in-game icon (## IconTexture)
  art/logo.png      512x512 PNG       - CurseForge project avatar
  art/logo-64.png   64x64 PNG         - preview of the in-game icon

Design: a tilted clipboard holding a sell-list (ticked boxes = marked items) with a
cat-eared gold coin in front (vendor money + Miauwware), on a purple tile. All shapes are signed distance
fields in 0..1 coordinates, so the same design renders crisply at any size.

Run:  python tools/make_logo.py
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


# --------------------------------------------------------------------------- SDFs
def sd_circle(x, y, cx, cy, r):
    return math.hypot(x - cx, y - cy) - r


def sd_round_box(x, y, cx, cy, hw, hh, r):
    qx = abs(x - cx) - hw + r
    qy = abs(y - cy) - hh + r
    return math.hypot(max(qx, 0.0), max(qy, 0.0)) + min(max(qx, qy), 0.0) - r


def sd_segment(x, y, ax, ay, bx, by):
    px, py, dx, dy = x - ax, y - ay, bx - ax, by - ay
    h = max(0.0, min(1.0, (px * dx + py * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - dx * h, py - dy * h)


def sd_polygon(x, y, pts):
    d = (x - pts[0][0]) ** 2 + (y - pts[0][1]) ** 2
    s = 1.0
    n = len(pts)
    j = n - 1
    for i in range(n):
        ex, ey = pts[j][0] - pts[i][0], pts[j][1] - pts[i][1]
        wx, wy = x - pts[i][0], y - pts[i][1]
        h = max(0.0, min(1.0, (wx * ex + wy * ey) / (ex * ex + ey * ey)))
        bx, by = wx - ex * h, wy - ey * h
        d = min(d, bx * bx + by * by)
        c1 = y >= pts[i][1]
        c2 = y < pts[j][1]
        c3 = ex * wy > ey * wx
        if (c1 and c2 and c3) or (not c1 and not c2 and not c3):
            s = -s
        j = i
    return s * math.sqrt(d)


def sd_star4(x, y, cx, cy, r):
    # 4-point sparkle: union of two thin diamonds
    dx, dy = abs(x - cx), abs(y - cy)
    a = (dx / (r * 0.28) + dy / r) - 1.0
    b = (dx / r + dy / (r * 0.28)) - 1.0
    return min(a, b) * r * 0.25


# --------------------------------------------------------------------------- colors
def hexc(h, a=1.0):
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, a)


def lerp(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(4))


BG_TOP, BG_BOT = hexc("#4b2a7a"), hexc("#1c0f30")
RIM = hexc("#d9ad45")
OUTLINE = hexc("#3a2204")
SHADOW = hexc("#000000", 0.35)
WOOD_LIGHT, WOOD_DARK = hexc("#a86b34"), hexc("#6e4019")
PAPER_LIGHT, PAPER_DARK = hexc("#fff6dc"), hexc("#ead29a")
INK = hexc("#5a3a17")
TICK = hexc("#2f8f3a")
CLIP_LIGHT, CLIP_DARK = hexc("#e9edf2"), hexc("#8d96a3")
GOLD_LIGHT, GOLD_DARK = hexc("#ffe58a"), hexc("#c98512")
RING = hexc("#a8700f", 0.9)
EAR_INNER = hexc("#f4a6b8")
SHINE = hexc("#ffffff", 0.55)
SPARKLE = hexc("#fff4c4")


def clamp01(t):
    return max(0.0, min(1.0, t))


# ---- clipboard (drawn in its own tilted frame) ----
BOARD_C = (0.42, 0.47)
BOARD_TILT = math.radians(-7)
_cos, _sin = math.cos(BOARD_TILT), math.sin(BOARD_TILT)


def board_local(x, y):
    """Screen -> clipboard-local coordinates (un-rotated, same scale)."""
    dx, dy = x - BOARD_C[0], y - BOARD_C[1]
    return BOARD_C[0] + dx * _cos + dy * _sin, BOARD_C[1] - dx * _sin + dy * _cos


def tilted(sdf):
    return lambda x, y: sdf(*board_local(x, y))


def board(x, y):
    return sd_round_box(x, y, 0.42, 0.49, 0.27, 0.35, 0.05)


def paper(x, y):
    return sd_round_box(x, y, 0.42, 0.52, 0.22, 0.28, 0.025)


def clip(x, y):
    return min(sd_round_box(x, y, 0.42, 0.155, 0.10, 0.045, 0.02),
               sd_round_box(x, y, 0.42, 0.115, 0.045, 0.035, 0.02))


ROWS_Y = (0.36, 0.50, 0.64)
BOX_X, BOX_H = 0.285, 0.042


def boxes(x, y):
    return min(abs(sd_round_box(x, y, BOX_X, ry, BOX_H, BOX_H, 0.01)) - 0.011 for ry in ROWS_Y)


def lines(x, y):
    # long line + short line per row (text placeholders)
    return min(min(sd_segment(x, y, 0.36, ry - 0.012, 0.56, ry - 0.012),
                   sd_segment(x, y, 0.36, ry + 0.028, 0.47, ry + 0.028)) for ry in ROWS_Y) - 0.012


def ticks(x, y):
    # first two rows are ticked ("marked for sale")
    d = 9.0
    for ry in ROWS_Y[:2]:
        d = min(d, sd_segment(x, y, BOX_X - 0.035, ry - 0.005, BOX_X - 0.005, ry + 0.03),
                sd_segment(x, y, BOX_X - 0.005, ry + 0.03, BOX_X + 0.06, ry - 0.06))
    return d - 0.019


# ---- cat-eared coin (screen frame, front-right) ----
COIN = (0.715, 0.735, 0.175)
_ear = [(-0.17, -0.06), (-0.145, -0.255), (-0.035, -0.165)]
LEFT_EAR = [(COIN[0] + ex, COIN[1] + ey) for ex, ey in _ear]
RIGHT_EAR = [(COIN[0] - ex, COIN[1] + ey) for ex, ey in _ear]
_ear_in = [(-0.135, -0.10), (-0.128, -0.205), (-0.065, -0.16)]
LEFT_EAR_IN = [(COIN[0] + ex, COIN[1] + ey) for ex, ey in _ear_in]
RIGHT_EAR_IN = [(COIN[0] - ex, COIN[1] + ey) for ex, ey in _ear_in]
GLINT = [(COIN[0] + 0.158 * math.cos(math.radians(a)), COIN[1] + 0.158 * math.sin(math.radians(a)))
         for a in (195, 215, 238)]


def coin_body(x, y):
    return min(sd_circle(x, y, *COIN), sd_polygon(x, y, LEFT_EAR), sd_polygon(x, y, RIGHT_EAR))


def coin_mark(x, y):
    # embossed "sold" arrow-free mark: a simple 4-point star in the coin centre
    return sd_star4(x, y, COIN[0], COIN[1], 0.075)


# Each layer: (sdf(x, y) -> distance, color(x, y) -> rgba). Painted in order.
LAYERS = [
    # tile + rim
    (lambda x, y: sd_round_box(x, y, 0.5, 0.5, 0.47, 0.47, 0.13),
     lambda x, y: lerp(BG_TOP, BG_BOT, y)),
    (lambda x, y: abs(sd_round_box(x, y, 0.5, 0.5, 0.47, 0.47, 0.13) + 0.012) - 0.012,
     lambda x, y: RIM),

    # clipboard: soft shadow, outline, wood, paper, clip
    (lambda x, y: tilted(board)(x - 0.015, y - 0.02) - 0.01, lambda x, y: SHADOW),
    (lambda x, y: tilted(board)(x, y) - 0.018, lambda x, y: OUTLINE),
    (tilted(board), lambda x, y: lerp(WOOD_LIGHT, WOOD_DARK, clamp01((y - 0.12) / 0.75))),
    (tilted(paper), lambda x, y: lerp(PAPER_LIGHT, PAPER_DARK, clamp01((y - 0.2) / 0.65))),
    (lambda x, y: tilted(clip)(x, y) - 0.014, lambda x, y: OUTLINE),
    (tilted(clip), lambda x, y: lerp(CLIP_LIGHT, CLIP_DARK, clamp01((y - 0.07) / 0.14))),

    # the list: boxes, text lines, ticks
    (tilted(boxes), lambda x, y: INK),
    (tilted(lines), lambda x, y: hexc("#8a6a44")),
    (lambda x, y: tilted(ticks)(x, y) - 0.012, lambda x, y: hexc("#fff6dc")),  # paper halo
    (tilted(ticks), lambda x, y: TICK),

    # coin: shadow, outline, gold, ears, ring, mark, glint
    (lambda x, y: coin_body(x - 0.012, y - 0.018) - 0.01, lambda x, y: SHADOW),
    (lambda x, y: coin_body(x, y) - 0.02, lambda x, y: OUTLINE),
    (coin_body, lambda x, y: lerp(GOLD_LIGHT, GOLD_DARK,
                                  clamp01(((x - COIN[0]) + (y - COIN[1])) / 0.4 + 0.5))),
    (lambda x, y: min(sd_polygon(x, y, LEFT_EAR_IN), sd_polygon(x, y, RIGHT_EAR_IN)),
     lambda x, y: EAR_INNER),
    (lambda x, y: abs(sd_circle(x, y, COIN[0], COIN[1], 0.13)) - 0.009, lambda x, y: RING),
    (coin_mark, lambda x, y: RING),
    (lambda x, y: min(sd_segment(x, y, *GLINT[0], *GLINT[1]),
                      sd_segment(x, y, *GLINT[1], *GLINT[2])) - 0.009,
     lambda x, y: SHINE),

    # sparkle
    (lambda x, y: sd_star4(x, y, 0.865, 0.22, 0.08), lambda x, y: SPARKLE),
]


# --------------------------------------------------------------------------- render
def render(size):
    """Returns rows of RGBA bytes (top row first), anti-aliased via the SDF."""
    px = 1.0 / size
    rows = []
    for j in range(size):
        y = (j + 0.5) * px
        row = bytearray()
        for i in range(size):
            x = (i + 0.5) * px
            r = g = b = a = 0.0
            for sdf, color in LAYERS:
                cov = 0.5 - sdf(x, y) / px
                if cov <= 0.0:
                    continue
                cov = min(cov, 1.0)
                cr, cg, cb, ca = color(x, y)
                sa = ca * cov
                # premultiplied "over"
                r = cr * sa + r * (1 - sa)
                g = cg * sa + g * (1 - sa)
                b = cb * sa + b * (1 - sa)
                a = sa + a * (1 - sa)
            if a > 0:
                row += bytes((round(r / a * 255), round(g / a * 255), round(b / a * 255), round(a * 255)))
            else:
                row += b"\0\0\0\0"
        rows.append(bytes(row))
    return rows


def downsample(rows, factor):
    """Box-filter downsample (premultiplied) for a crisp small icon."""
    size = len(rows) // factor
    out = []
    for j in range(size):
        row = bytearray()
        for i in range(size):
            acc = [0.0, 0.0, 0.0, 0.0]
            for dj in range(factor):
                src = rows[j * factor + dj]
                for di in range(factor):
                    k = (i * factor + di) * 4
                    al = src[k + 3] / 255
                    acc[0] += src[k] * al
                    acc[1] += src[k + 1] * al
                    acc[2] += src[k + 2] * al
                    acc[3] += al
            n = factor * factor
            al = acc[3] / n
            if al > 0:
                row += bytes((round(acc[0] / n / al), round(acc[1] / n / al), round(acc[2] / n / al), round(al * 255)))
            else:
                row += b"\0\0\0\0"
        out.append(bytes(row))
    return out


def write_png(path, rows):
    size = len(rows)
    raw = b"".join(b"\0" + r for r in rows)

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def write_tga(path, rows):
    size = len(rows)
    # uncompressed true-color, 32 bpp, 8 alpha bits, top-left origin (0x28)
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28)
    data = bytearray()
    for r in rows:
        for i in range(0, len(r), 4):
            data += bytes((r[i + 2], r[i + 1], r[i], r[i + 3]))  # BGRA
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(header + data)


if __name__ == "__main__":
    big = render(512)
    write_png(os.path.join(ROOT, "art", "logo.png"), big)
    icon = downsample(render(256), 4)
    write_png(os.path.join(ROOT, "art", "logo-64.png"), icon)
    write_tga(os.path.join(ROOT, "media", "logo.tga"), icon)
    print("wrote art/logo.png, art/logo-64.png, media/logo.tga")
