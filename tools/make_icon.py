"""Draws the mod icon in the ModHub style of the DTM mods (the FS Icon Generator background, a white glyph, the title):

  icon_FarmAssist.png    512x512, the editable source (not shipped)
  icon_FarmAssist.dds    512x512 DXT1 without mipmaps (ModHub rule), the file modDesc.xml names

Usage: python tools/make_icon.py
Needs Pillow 13+ (writes DXT1 .dds) and the brand kit next to this repository (../_brand: modhub/modIcon_background.png,
font/Outfit.ttf). No modder names or logos on the icon (ModHub rule).
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
BRAND = ROOT.parent / "_brand"
S = 4
W = 512 * S

bg = Image.open(BRAND / "modhub" / "modIcon_background.png").convert("RGBA").resize((W, W), Image.LANCZOS)
layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
d = ImageDraw.Draw(layer)
WHITE = (255, 255, 255, 255)
PURPLE = (184, 30, 255, 255)


def P(x, y):
    return (x * S, y * S)


# a window frame: the "command centre" of the farm
d.rounded_rectangle([P(96, 70), P(416, 330)], radius=26 * S, outline=WHITE, width=14 * S)
d.line([P(96, 116), P(416, 116)], fill=WHITE, width=12 * S)
for i, x in enumerate((122, 148, 174)):
    d.ellipse([P(x - 8, 93 - 8), P(x + 8, 93 + 8)], fill=WHITE)
# inside: field rows on the left, rising bars on the right
for i, y in enumerate((150, 182, 214, 246, 278)):
    d.rounded_rectangle([P(126, y), P(250, y + 16)], radius=8 * S, fill=WHITE if i % 2 == 0 else PURPLE)
for i, h in enumerate((60, 100, 140)):
    x = 282 + i * 40
    d.rounded_rectangle([P(x, 300 - h), P(x + 26, 300)], radius=6 * S, fill=WHITE)
# a sprout over the frame's corner
cx, cy = 388, 318
d.ellipse([P(cx - 46, cy - 46), P(cx + 46, cy + 46)], fill=PURPLE)
d.line([P(cx, cy + 26), P(cx, cy - 10)], fill=WHITE, width=9 * S)
for sign in (-1, 1):
    pts = []
    for k in range(40):
        t = k / 39 * math.pi
        x = math.cos(t) * 20
        y = math.sin(t) * 9
        a = math.radians(-30 * sign)
        rx = x * math.cos(a) - y * math.sin(a)
        ry = x * math.sin(a) + y * math.cos(a)
        pts.append(P(cx + sign * 18 + rx, cy - 14 + ry))
    for k in range(40):
        t = math.pi + k / 39 * math.pi
        x = math.cos(t) * 20
        y = math.sin(t) * 9
        a = math.radians(-30 * sign)
        rx = x * math.cos(a) - y * math.sin(a)
        ry = x * math.sin(a) + y * math.cos(a)
        pts.append(P(cx + sign * 18 + rx, cy - 14 + ry))
    d.polygon(pts, fill=WHITE)

font = ImageFont.truetype(str(BRAND / "font" / "Outfit.ttf"), 64 * S)
if hasattr(font, "set_variation_by_axes"):
    try:
        font.set_variation_by_axes([700])
    except OSError:
        pass
text = "Farm Assist"
box = d.textbbox((0, 0), text, font=font)
d.text(((W - (box[2] - box[0])) / 2 - box[0], 470 * S - (box[3] - box[1]) / 2 - box[1]), text, font=font, fill=WHITE)

icon = Image.alpha_composite(bg, layer).resize((512, 512), Image.LANCZOS).convert("RGB")
icon.save(ROOT / "icon_FarmAssist.png")
icon.save(ROOT / "icon_FarmAssist.dds", pixel_format="DXT1")
print("icon_FarmAssist.png, icon_FarmAssist.dds")
