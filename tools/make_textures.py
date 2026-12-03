"""Draws the FarmOps GUI sheet with Pillow:

  gui/farmOps_ui.dds    white shapes and icons (512x512, 8x8 cells of 64 px, DXT5), tinted in the game
  previews/ui_sheet.png    the same sheet on a dark background, to look at

Usage: python -I tools/make_textures.py

The cell order is CELLS below; tools/make_gui.py copies it into scripts/gui/FOLayout.lua (FOLayout.CELLS), so the
Lua side always matches. The mod icon (icon_FarmOps.dds) is not made here.
"""
import io
import math
import struct
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

CELLS = [
    # shapes
    "solid", "round", "circle", "ring", "fadeV", "fadeH", "dot", "frame",
    # modules (FarmOps.MODULES order)
    "home", "map", "calendar", "field", "work", "plan", "animal", "factory",
    "silo", "tractor", "contract", "coins", "market", "people", "gear", "logo",
    # small icons
    "bell", "check", "cross", "warn", "info", "up", "down", "chevron",
    "back", "plus", "minus", "pin", "user", "clock", "sun", "cloud",
    "rain", "drop", "leaf", "wheat", "star", "search", "sort", "eye",
    "lock", "fuel", "heart", "bolt", "box", "bale", "truck", "refresh",
    "snow", "wrench", "flag", "link",
    # modules added later (appended: the cells before keep their place)
    "advisor", "report",
]

S = 4            # supersampling
CELL = 64
SIZE = 512
W = 255


def leaf(im, cx, cy, rx, ry, angle):
    """draws a leaf (a pointed ellipse) centered on cx, cy, rotated by angle degrees, into the L image"""
    big = Image.new("L", (CELL * S, CELL * S), 0)
    d = ImageDraw.Draw(big)
    pts = []
    for i in range(64):
        t = i / 64 * 2 * math.pi
        x = math.cos(t)
        y = math.sin(t) * (abs(math.cos(t)) ** 0.0) * (1 - 0.35 * abs(math.cos(t)) ** 3)
        pts.append(((cx + rx * x) * S, (cy + ry * y) * S))
    d.polygon(pts, fill=W)
    big = big.rotate(-angle, resample=Image.BICUBIC, center=(cx * S, cy * S))
    im.paste(W, (0, 0), big)


def draw_cell(name):
    im = Image.new("L", (CELL * S, CELL * S), 0)
    d = ImageDraw.Draw(im)
    c = CELL * S

    def b(x0, y0, x1, y1):
        return [x0 * S, y0 * S, x1 * S, y1 * S]

    def p(*pts):
        return [(x * S, y * S) for x, y in pts]

    def line(pts, width, fill=W):
        d.line(p(*pts), fill=fill, width=int(width * S), joint="curve")
        for x, y in (pts[0], pts[-1]):
            r = width / 2
            d.ellipse(b(x - r, y - r, x + r, y + r), fill=fill)

    if name == "solid":
        d.rectangle([0, 0, c, c], fill=W)
    elif name == "round":
        d.rounded_rectangle([0, 0, c - 1, c - 1], radius=14 * S, fill=W)
    elif name == "circle":
        d.ellipse(b(2, 2, 62, 62), fill=W)
    elif name == "ring":
        d.ellipse(b(4, 4, 60, 60), outline=W, width=6 * S)
    elif name == "fadeV":
        for y in range(c):
            d.line([(0, y), (c, y)], fill=int(W * (1 - y / c)))
    elif name == "fadeH":
        for x in range(c):
            d.line([(x, 0), (x, c)], fill=int(W * (1 - x / c)))
    elif name == "dot":
        d.ellipse(b(20, 20, 44, 44), fill=W)
    elif name == "frame":
        d.rounded_rectangle([0, 0, c - 1, c - 1], radius=14 * S, outline=W, width=3 * S)
    # ---------------------------------------------------------------- modules
    elif name == "home":
        d.polygon(p((32, 8), (58, 30), (52, 30), (52, 56), (12, 56), (12, 30), (6, 30)), fill=W)
        d.rectangle(b(26, 38, 38, 56), fill=0)
    elif name == "map":
        d.polygon(p((6, 14), (22, 8), (42, 14), (58, 8), (58, 50), (42, 56), (22, 50), (6, 56)), fill=W)
        d.line(p((22, 10), (22, 50)), fill=0, width=3 * S)
        d.line(p((42, 14), (42, 54)), fill=0, width=3 * S)
    elif name == "calendar":
        d.rounded_rectangle(b(6, 12, 58, 58), radius=6 * S, fill=W)
        d.rectangle(b(10, 24, 54, 54), fill=0)
        for x in (18, 46):
            d.rounded_rectangle(b(x - 3, 4, x + 3, 18), radius=3 * S, fill=W)
        for row in range(2):
            for col in range(3):
                x0, y0 = 15 + col * 13, 29 + row * 12
                d.rectangle(b(x0, y0, x0 + 8, y0 + 7), fill=W)
    elif name == "field":
        # a field seen from above: rows in perspective
        d.polygon(p((4, 56), (18, 10), (46, 10), (60, 56)), fill=W)
        for i in range(1, 5):
            t = i / 5
            xa, xb = 4 + (18 - 4) * (1 - t) + 0, 60 - (60 - 46) * (1 - t)
            d.line(p((18 + (46 - 18) * t, 10), (4 + 56 * t, 56)), fill=0, width=2 * S)
    elif name == "work":
        # sprayer nozzle with drops
        d.rounded_rectangle(b(8, 10, 56, 22), radius=4 * S, fill=W)
        for x in (16, 32, 48):
            d.polygon(p((x - 4, 22), (x + 4, 22), (x + 2, 30), (x - 2, 30)), fill=W)
            d.ellipse(b(x - 4, 36, x + 4, 44), fill=W)
            d.ellipse(b(x - 3, 48, x + 3, 54), fill=W)
    elif name == "plan":
        # crop rotation: three arrows in a circle
        for i in range(3):
            a0 = math.radians(i * 120 - 80)
            a1 = math.radians(i * 120 + 10)
            d.arc(b(10, 10, 54, 54), start=math.degrees(a0), end=math.degrees(a1), fill=W, width=7 * S)
            ax, ay = 32 + 22 * math.cos(a1), 32 + 22 * math.sin(a1)
            tx, ty = -math.sin(a1), math.cos(a1)
            nx, ny = math.cos(a1), math.sin(a1)
            d.polygon(p((ax + tx * 9, ay + ty * 9), (ax + nx * 8, ay + ny * 8), (ax - nx * 8, ay - ny * 8)), fill=W)
    elif name == "animal":
        # cow head
        d.ellipse(b(14, 12, 50, 50), fill=W)
        d.polygon(p((14, 22), (2, 14), (6, 26)), fill=W)
        d.polygon(p((50, 22), (62, 14), (58, 26)), fill=W)
        d.rounded_rectangle(b(18, 38, 46, 60), radius=10 * S, fill=W)
        d.ellipse(b(22, 26, 28, 32), fill=0)
        d.ellipse(b(36, 26, 42, 32), fill=0)
        d.ellipse(b(24, 48, 28, 52), fill=0)
        d.ellipse(b(36, 48, 40, 52), fill=0)
    elif name == "factory":
        d.polygon(p((6, 58), (6, 28), (20, 36), (20, 28), (34, 36), (34, 28), (48, 36), (48, 8), (58, 8), (58, 58)),
                  fill=W)
        for x in (12, 26, 40):
            d.rectangle(b(x, 44, x + 6, 50), fill=0)
    elif name == "silo":
        d.rounded_rectangle(b(10, 18, 30, 58), radius=3 * S, fill=W)
        d.pieslice(b(10, 6, 30, 30), start=180, end=360, fill=W)
        d.rounded_rectangle(b(34, 26, 54, 58), radius=3 * S, fill=W)
        d.pieslice(b(34, 14, 54, 38), start=180, end=360, fill=W)
        for y in (30, 40, 50):
            d.line(p((10, y), (30, y)), fill=0, width=2 * S)
        for y in (38, 48):
            d.line(p((34, y), (54, y)), fill=0, width=2 * S)
    elif name == "tractor":
        d.rounded_rectangle(b(10, 12, 32, 36), radius=3 * S, fill=W)
        d.rectangle(b(14, 16, 28, 26), fill=0)
        d.rounded_rectangle(b(30, 24, 56, 38), radius=3 * S, fill=W)
        d.rectangle(b(40, 16, 43, 24), fill=W)
        d.ellipse(b(4, 30, 32, 58), fill=0)
        d.ellipse(b(7, 33, 29, 55), outline=W, width=5 * S)
        d.ellipse(b(14, 40, 22, 48), fill=W)
        d.ellipse(b(38, 38, 60, 60), fill=0)
        d.ellipse(b(41, 41, 57, 57), outline=W, width=4 * S)
        d.ellipse(b(47, 47, 51, 51), fill=W)
    elif name == "contract":
        d.rounded_rectangle(b(12, 6, 52, 58), radius=5 * S, fill=W)
        for y in (16, 24, 32):
            d.rectangle(b(18, y, 46, y + 3), fill=0)
        d.line(p((22, 44), (29, 51), (44, 38)), fill=0, width=5 * S, joint="curve")
    elif name == "coins":
        # a stack of coins and one standing coin
        for y in (46, 37, 28):
            d.ellipse(b(4, y, 36, y + 12), fill=W)
            d.rectangle(b(4, y + 6, 36, y + 12), fill=W)
            d.arc(b(4, y, 36, y + 12), start=0, end=180, fill=0, width=2 * S)
        d.ellipse(b(4, 20, 36, 32), fill=W)
        d.ellipse(b(32, 18, 62, 48), fill=0)
        d.ellipse(b(35, 21, 59, 45), fill=W)
        d.ellipse(b(40, 26, 54, 40), outline=0, width=2 * S)
    elif name == "market":
        # rising bars with an arrow
        for i, h in enumerate((14, 24, 34)):
            x0 = 8 + i * 15
            d.rounded_rectangle(b(x0, 58 - h, x0 + 10, 58), radius=2 * S, fill=W)
        line([(8, 30), (24, 20), (36, 24), (54, 8)], 4)
        d.polygon(p((56, 4), (58, 18), (44, 8)), fill=W)
    elif name == "people":
        d.ellipse(b(10, 10, 26, 26), fill=W)
        d.rounded_rectangle(b(4, 28, 32, 52), radius=10 * S, fill=W)
        d.ellipse(b(36, 14, 52, 30), fill=W)
        d.rounded_rectangle(b(30, 32, 58, 56), radius=10 * S, fill=W)
    elif name == "gear":
        for i in range(8):
            a = math.radians(i * 45)
            cx, cy = 32 + 22 * math.cos(a), 32 + 22 * math.sin(a)
            d.ellipse(b(cx - 6, cy - 6, cx + 6, cy + 6), fill=W)
        d.ellipse(b(12, 12, 52, 52), fill=W)
        d.ellipse(b(24, 24, 40, 40), fill=0)
    elif name == "logo":
        # FarmOps mark: a sprout growing out of field rows
        for i, y in enumerate((44, 52, 60)):
            d.rounded_rectangle(b(6 + i * 3, y - 3, 58 - i * 3, y), radius=1.5 * S, fill=W)
        line([(32, 40), (32, 20)], 4)
        leaf(im, 20, 22, 13, 7, -30)
        leaf(im, 44, 16, 14, 7, 30)
    # ---------------------------------------------------------------- small icons
    elif name == "bell":
        d.pieslice(b(14, 8, 50, 44), start=180, end=360, fill=W)
        d.rectangle(b(14, 26, 50, 44), fill=W)
        d.polygon(p((8, 48), (14, 40), (50, 40), (56, 48)), fill=W)
        d.ellipse(b(26, 48, 38, 60), fill=W)
    elif name == "check":
        line([(12, 33), (26, 47), (52, 18)], 8)
    elif name == "cross":
        line([(16, 16), (48, 48)], 7)
        line([(48, 16), (16, 48)], 7)
    elif name == "warn":
        d.polygon(p((32, 4), (62, 58), (2, 58)), fill=W)
        d.rounded_rectangle(b(29, 22, 35, 42), radius=2 * S, fill=0)
        d.ellipse(b(28.5, 46, 35.5, 53), fill=0)
    elif name == "info":
        d.ellipse(b(2, 2, 62, 62), fill=W)
        d.ellipse(b(28, 12, 36, 20), fill=0)
        d.rounded_rectangle(b(28, 26, 36, 52), radius=2 * S, fill=0)
    elif name == "up":
        d.polygon(p((32, 10), (54, 36), (10, 36)), fill=W)
        d.rounded_rectangle(b(25, 32, 39, 54), radius=2 * S, fill=W)
    elif name == "down":
        d.polygon(p((32, 54), (54, 28), (10, 28)), fill=W)
        d.rounded_rectangle(b(25, 10, 39, 32), radius=2 * S, fill=W)
    elif name == "chevron":
        line([(24, 14), (42, 32), (24, 50)], 7)
    elif name == "back":
        line([(40, 14), (22, 32), (40, 50)], 7)
    elif name == "plus":
        line([(32, 12), (32, 52)], 8)
        line([(12, 32), (52, 32)], 8)
    elif name == "minus":
        line([(12, 32), (52, 32)], 8)
    elif name == "pin":
        d.pieslice(b(12, 4, 52, 44), start=150, end=390, fill=W)
        d.polygon(p((15, 32), (49, 32), (32, 60)), fill=W)
        d.ellipse(b(24, 16, 40, 32), fill=0)
    elif name == "user":
        d.ellipse(b(22, 8, 42, 28), fill=W)
        d.rounded_rectangle(b(12, 32, 52, 58), radius=16 * S, fill=W)
        d.rectangle(b(12, 50, 52, 58), fill=W)
    elif name == "clock":
        d.ellipse(b(4, 4, 60, 60), outline=W, width=6 * S)
        line([(32, 16), (32, 33), (44, 40)], 5)
    elif name == "sun":
        d.ellipse(b(18, 18, 46, 46), fill=W)
        for i in range(8):
            a = math.radians(i * 45)
            line([(32 + 21 * math.cos(a), 32 + 21 * math.sin(a)), (32 + 28 * math.cos(a), 32 + 28 * math.sin(a))], 5)
    elif name == "cloud":
        d.ellipse(b(8, 26, 32, 50), fill=W)
        d.ellipse(b(20, 14, 48, 42), fill=W)
        d.ellipse(b(36, 26, 58, 48), fill=W)
        d.rectangle(b(20, 34, 46, 50), fill=W)
    elif name == "rain":
        d.ellipse(b(8, 12, 30, 34), fill=W)
        d.ellipse(b(18, 4, 46, 30), fill=W)
        d.ellipse(b(34, 12, 56, 34), fill=W)
        d.rectangle(b(18, 20, 46, 34), fill=W)
        for x in (18, 32, 46):
            line([(x, 42), (x - 4, 56)], 4)
    elif name == "drop":
        d.polygon(p((32, 4), (50, 34), (14, 34)), fill=W)
        d.ellipse(b(14, 22, 50, 58), fill=W)
    elif name == "leaf":
        leaf(im, 32, 32, 26, 13, -45)
        line([(14, 50), (44, 20)], 3, fill=0)
    elif name == "wheat":
        line([(32, 58), (32, 18)], 4)
        for y in (14, 24, 34, 44):
            d.ellipse(b(18, y - 4, 31, y + 6), fill=W)
            d.ellipse(b(33, y - 4, 46, y + 6), fill=W)
        d.ellipse(b(27, 4, 37, 16), fill=W)
    elif name == "star":
        pts = []
        for i in range(10):
            r = 28 if i % 2 == 0 else 12
            a = math.radians(-90 + i * 36)
            pts.append((32 + r * math.cos(a), 33 + r * math.sin(a)))
        d.polygon(p(*pts), fill=W)
    elif name == "search":
        d.ellipse(b(8, 8, 42, 42), outline=W, width=7 * S)
        line([(38, 38), (55, 55)], 9)
    elif name == "sort":
        d.polygon(p((32, 4), (48, 24), (16, 24)), fill=W)
        d.polygon(p((32, 60), (48, 40), (16, 40)), fill=W)
    elif name == "eye":
        d.ellipse(b(2, 16, 62, 48), fill=W)
        d.ellipse(b(20, 20, 44, 44), fill=0)
        d.ellipse(b(26, 26, 38, 38), fill=W)
    elif name == "lock":
        d.arc(b(18, 8, 46, 40), start=180, end=360, fill=W, width=6 * S)
        d.rectangle(b(18, 23, 24, 30), fill=W)
        d.rectangle(b(40, 23, 46, 30), fill=W)
        d.rounded_rectangle(b(12, 28, 52, 56), radius=5 * S, fill=W)
        d.ellipse(b(28, 36, 36, 44), fill=0)
    elif name == "fuel":
        d.rounded_rectangle(b(10, 8, 40, 58), radius=4 * S, fill=W)
        d.rectangle(b(15, 14, 35, 28), fill=0)
        line([(40, 22), (50, 28), (50, 46), (54, 50)], 4)
    elif name == "heart":
        d.ellipse(b(6, 10, 34, 38), fill=W)
        d.ellipse(b(30, 10, 58, 38), fill=W)
        d.polygon(p((8, 30), (56, 30), (32, 56)), fill=W)
    elif name == "bolt":
        d.polygon(p((36, 2), (12, 36), (30, 36), (24, 62), (52, 24), (34, 24)), fill=W)
    elif name == "box":
        # a pallet with a load
        d.rounded_rectangle(b(12, 8, 52, 40), radius=3 * S, fill=W)
        d.rectangle(b(8, 44, 56, 48), fill=W)
        for x in (10, 29, 48):
            d.rectangle(b(x, 48, x + 6, 56), fill=W)
        d.rectangle(b(8, 56, 56, 59), fill=W)
    elif name == "bale":
        d.ellipse(b(4, 10, 48, 54), fill=W)
        d.rectangle(b(26, 10, 46, 54), fill=W)
        d.ellipse(b(26, 10, 60, 54), fill=W)
        d.ellipse(b(14, 22, 38, 42), outline=0, width=2 * S)
        d.ellipse(b(20, 28, 32, 36), outline=0, width=2 * S)
    elif name == "truck":
        d.rounded_rectangle(b(4, 14, 40, 44), radius=3 * S, fill=W)
        d.rounded_rectangle(b(40, 24, 60, 44), radius=4 * S, fill=W)
        d.rectangle(b(44, 28, 54, 34), fill=0)
        for x in (14, 48):
            d.ellipse(b(x - 8, 40, x + 8, 56), fill=0)
            d.ellipse(b(x - 6, 42, x + 6, 54), fill=W)
    elif name == "refresh":
        d.arc(b(10, 10, 54, 54), start=30, end=320, fill=W, width=7 * S)
        d.polygon(p((54, 4), (58, 26), (38, 20)), fill=W)
    elif name == "snow":
        for i in range(3):
            a = math.radians(i * 60)
            line([(32 - 26 * math.cos(a), 32 - 26 * math.sin(a)), (32 + 26 * math.cos(a), 32 + 26 * math.sin(a))], 5)
    elif name == "wrench":
        line([(16, 48), (40, 24)], 9)
        d.ellipse(b(32, 6, 58, 32), fill=W)
        d.polygon(p((44, 4), (60, 4), (60, 20), (50, 20), (44, 14)), fill=0)
        d.ellipse(b(10, 42, 22, 54), fill=W)
    elif name == "flag":
        line([(14, 6), (14, 58)], 5)
        d.polygon(p((16, 8), (54, 16), (16, 32)), fill=W)
    elif name == "link":
        d.rounded_rectangle(b(4, 22, 36, 42), radius=10 * S, outline=W, width=5 * S)
        d.rounded_rectangle(b(28, 22, 60, 42), radius=10 * S, outline=W, width=5 * S)
    elif name == "advisor":
        # a light bulb: the glass, its neck and the screw base
        d.ellipse(b(14, 4, 50, 40), fill=W)
        d.polygon(p((21, 33), (43, 33), (39, 46), (25, 46)), fill=W)
        d.rounded_rectangle(b(24, 48, 40, 53), radius=2 * S, fill=W)
        d.rounded_rectangle(b(26, 55, 38, 60), radius=2 * S, fill=W)
        line([(27, 24), (32, 30), (37, 24)], 3, fill=0)
    elif name == "report":
        # a sheet with a folded corner and three bars
        d.polygon(p((10, 4), (42, 4), (54, 16), (54, 60), (10, 60)), fill=W)
        d.polygon(p((42, 4), (42, 16), (54, 16)), fill=0)
        for i, h in enumerate((10, 20, 15)):
            x0 = 17 + i * 11
            d.rectangle(b(x0, 52 - h, x0 + 7, 52), fill=0)
    else:
        raise SystemExit("no drawing for cell " + name)
    return im.resize((CELL, CELL), Image.LANCZOS)


def save_dds(image, out, fmt):
    buf = io.BytesIO()
    image.save(buf, "DDS", pixel_format=fmt)
    data = buf.getvalue()
    # Pillow writes one level; make sure the header says so (no mipmaps)
    header = bytearray(data[:128])
    struct.pack_into("<I", header, 28, 0)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(bytes(header) + data[128:])


def make_sheet():
    assert len(CELLS) <= 64, len(CELLS)
    assert len(set(CELLS)) == len(CELLS)
    sheet = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 0))
    for i, name in enumerate(CELLS):
        col, row = i % 8, i // 8
        alpha = draw_cell(name)
        white = Image.new("RGBA", (CELL, CELL), (255, 255, 255, 255))
        white.putalpha(alpha)
        sheet.paste(white, (col * CELL, row * CELL))
    save_dds(sheet, ROOT / "gui" / "farmOps_ui.dds", "DXT5")
    rows = (len(CELLS) + 7) // 8
    preview = Image.new("RGBA", (SIZE, rows * CELL), (20, 36, 27, 255))
    preview.alpha_composite(sheet.crop((0, 0, SIZE, rows * CELL)))
    (ROOT / "previews").mkdir(exist_ok=True)
    preview.resize((SIZE * 2, rows * CELL * 2), Image.NEAREST).save(ROOT / "previews" / "ui_sheet.png")
    sheet.save(ROOT / "previews" / "ui_sheet_rgba.png")


if __name__ == "__main__":
    make_sheet()
    print("done", len(CELLS), "cells")
