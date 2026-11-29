"""Draws the FarmAssist window as the offline tests left it (fake GUI elements filled by the real Lua), one PNG per tab.

Used by tests/test_offline.py --shots (writes previews/shots/<module>_<tab>.png). The fake elements carry their pixel
box (from gui/FarmAssistScreen.xml, moved / resized by the screen code), their tint, sheet cell, text and visibility,
so the picture shows what the screen code did. The game's own pieces (button glyphs, slider, fonts) are look-alikes,
the map is a stand-in (the game draws its map picture and layer there).
"""
import importlib.util
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONTS = {False: "C:/Windows/Fonts/segoeui.ttf", True: "C:/Windows/Fonts/segoeuib.ttf"}
_spec = importlib.util.spec_from_file_location("make_gui_for_preview", ROOT / "tools" / "make_gui.py")
_gui = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_gui)
STYLES = _gui.STYLES
CELLS = _gui.CELLS
SHEET = Image.open(ROOT / "previews" / "ui_sheet_rgba.png").convert("RGBA") if (ROOT / "previews" / "ui_sheet_rgba.png").exists() else None
_fonts = {}


def font(size, bold):
    key = (int(size), bold)
    if key not in _fonts:
        _fonts[key] = ImageFont.truetype(FONTS[bold], int(size * 1.0))
    return _fonts[key]


def srgb(c):
    c = max(0.0, min(1.0, float(c)))
    v = c * 12.92 if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055
    return int(v * 255 + 0.5)


def lua_color(t, default=(255, 255, 255, 255)):
    if t is None:
        return default
    r, g, b, a = t[1], t[2], t[3], t[4]
    return (srgb(r), srgb(g), srgb(b), int(max(0, min(1, a)) * 255))


def cell_mask(name, w, h):
    if SHEET is None or name not in CELLS or w < 1 or h < 1:
        return None
    i = CELLS.index(name)
    col, row = i % 8, i // 8
    crop = SHEET.crop((col * 64 + 2, row * 64 + 2, col * 64 + 62, row * 64 + 62)).getchannel("A")
    return crop.resize((max(1, int(w)), max(1, int(h))), Image.LANCZOS)


class Shot:
    def __init__(self, lua, screen):
        self.lua = lua
        self.screen = screen
        self.img = Image.new("RGBA", (1920, 1080), (40, 60, 40, 255))
        self.draw = ImageDraw.Draw(self.img, "RGBA")
        geo = lua.eval("FASLayout.GEO")
        self.rows = {"itemList": (geo.table.row, geo.table.gap), "moduleList": (geo.nav.item, geo.nav.gap)}

    def bitmap(self, e, x, y, w, h, selected):
        colors = e.imageColors
        color = None
        if colors is not None:
            if selected and colors[4] is not None:
                color = colors[4]
            elif colors[0] is not None:
                color = colors[0]
        fill = lua_color(color)
        if e.fasPicture is not None:
            self.draw.rounded_rectangle([x, y, x + w, y + h], radius=6, fill=(150, 140, 120, 255))
            self.draw.text((x + w / 2, y + h / 2), "img", fill=(40, 40, 40, 255), font=font(11, True), anchor="mm")
            return
        cell = e.fasIcon
        if cell is None:
            return
        if fill[3] == 0:
            return
        if cell == "solid":
            self.draw.rectangle([x, y, x + w, y + h], fill=fill)
            return
        mask = cell_mask(cell, w, h)
        if mask is None:
            return
        if fill[3] < 255:
            mask = mask.point(lambda v: v * fill[3] // 255)
        layer = Image.new("RGBA", mask.size, fill[:3] + (255,))
        self.img.paste(layer, (int(x), int(y)), mask)

    def text(self, e, x, y, w, h):
        value = e.text
        if value is None or value == "" or str(value).startswith("$l10n"):
            return
        profile = str(e.profile or "")
        style = STYLES.get(profile.replace("fasT_", ""), (15, False, "left", "text", {}))
        size, bold, align = style[0], style[1], style[2]
        if e.textAlignment is not None:
            align = {0: "left", 1: "center", 2: "right"}.get(int(e.textAlignment), align)
        color = lua_color(e.textColor, (240, 240, 240, 255))
        f = font(size * 1.02, bold)
        text = str(value)
        if style[4].get("textUpperCase") == "true":
            text = text.upper()
        max_lines = int(style[4].get("textMaxNumLines", "1"))
        lines = []
        if max_lines > 1:
            for paragraph in text.split("\n"):
                words, line = paragraph.split(" "), ""
                for word in words:
                    trial = (line + " " + word).strip()
                    if self.draw.textlength(trial, font=f) <= w or not line:
                        line = trial
                    else:
                        lines.append(line)
                        line = word
                lines.append(line)
            lines = lines[:max_lines]
        else:
            line = text.replace("\n", " ")
            while self.draw.textlength(line, font=f) > w and len(line) > 1:
                line = line[:-2] + "…"
            lines = [line]
        lh = size * 1.3
        total = lh * len(lines)
        ty = y + (h - total) / 2 if max_lines == 1 else y
        for i, line in enumerate(lines):
            tw = self.draw.textlength(line, font=f)
            tx = x if align == "left" else (x + (w - tw) / 2 if align == "center" else x + w - tw)
            self.draw.text((tx, ty + i * lh + lh / 2), line, fill=color, font=f, anchor="lm")

    def element(self, e, ox, oy, selected=False):
        if e.visible is False:
            return
        px = e.px
        kind = e.kind
        if px is not None:
            x, y, w, h = ox + px[1], oy + px[2], px[3], px[4]
            if kind == "Bitmap":
                self.bitmap(e, x, y, w, h, selected)
            elif kind == "Text":
                self.text(e, x, y, w, h)
            elif kind == "SmoothList":
                self.list(e, x, y, w, h)
                return
            elif kind == "GuiElement" and e.id == "mapArea":
                self.map(x, y, w, h)
        if kind == "BoxLayout":
            self.buttons(e)
            return
        children = e.elements
        if children is not None:
            for i in range(1, len(children) + 1):
                self.element(children[i], ox, oy, selected)

    def list(self, e, x, y, w, h):
        row, gap = self.rows.get(e.id, (42, 2))
        cells = e.cells
        if cells is None:
            return
        for i in range(1, len(cells) + 1):
            cy = y + (i - 1) * (row + gap)
            if cy + row > y + h:
                break
            cell = cells[i]
            for j in range(1, len(cell.elements) + 1):
                self.element(cell.elements[j], x, cy, selected=(e.selected == i))

    def buttons(self, box):
        items = []
        for i in range(1, len(box.elements) + 1):
            b = box.elements[i]
            if b.kind == "Button" and b.visible is not False and b.text:
                label = str(b.text)
                if label.startswith("$l10n"):
                    label = "Close"
                key = {"okButton": "Enter", "activateButton": "Space", "extra1Button": "X", "extra2Button": "R",
                       "backButton": "Esc"}.get(b.id, "?")
                items.append((key, label))
        x = 1872
        f = font(15, True)
        for key, label in reversed(items):
            tw = self.draw.textlength(label, font=f)
            kw = self.draw.textlength(key, font=font(13, True)) + 16
            x -= tw
            self.draw.text((x, 994), label, fill=(235, 235, 235, 255), font=f, anchor="lm")
            x -= kw + 8
            self.draw.rounded_rectangle([x, 982, x + kw, 1006], radius=5, fill=(225, 225, 225, 255))
            self.draw.text((x + kw / 2, 994), key, fill=(20, 20, 20, 255), font=font(13, True), anchor="mm")
            x -= 34

    def map(self, x, y, w, h):
        # a stand-in for the game's map: patchwork fields, the own ones labelled
        self.draw.rectangle([x, y, x + w, y + h], fill=(58, 74, 48, 255))
        lua = self.lua
        area = self.screen.mapArea
        to_screen = lua.eval("FASMap.toScreen")
        infos = lua.eval("FASFields.getAll()")
        row = self.screen.row
        selected = row.fieldId if row is not None else None
        for i in range(1, len(infos) + 1):
            info = infos[i]
            sx, sy = to_screen(area, info.x, info.z)
            px, py = sx * 1920, (1 - sy) * 1080
            color = (110, 140, 70, 255) if info.isOwn else (90, 100, 80, 255)
            self.draw.rectangle([px - 40, py - 30, px + 40, py + 30], fill=color)
            if selected == info.id:
                for k in range(0, 320, 9):
                    t = k / 320
                    edge = [(px - 40 + 80 * t, py - 30), (px + 40, py - 30 + 60 * t), (px + 40 - 80 * t, py + 30), (px - 40, py + 30 - 60 * t)]
                    for ex, ey in edge:
                        self.draw.ellipse([ex - 2, ey - 2, ex + 2, ey + 2], fill=(184, 30, 255, 255))
            self.draw.text((px, py), str(info.name), fill=(255, 255, 255, 255), font=font(14, True), anchor="mm")
        self.draw.text((x + 12, y + 12), "(game map + layer drawn here)", fill=(220, 220, 220, 160), font=font(12, False))

    def save(self, path):
        self.element(self.screen.dialogElement, 0, 0)
        path.parent.mkdir(parents=True, exist_ok=True)
        self.img.convert("RGB").save(path)


def shoot(lua, screen, path):
    Shot(lua, screen).save(Path(path))
