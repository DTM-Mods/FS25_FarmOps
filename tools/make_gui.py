"""Builds the FarmOps window from one layout model:

  gui/FarmOpsScreen.xml     the GUI the game loads (elements + our own profiles)
  scripts/gui/FOLayout.lua    the same model for the Lua side: sheet cells, theme roles of every named element,
                               the geometry the screen needs at run time (table, chart, map, detail rows)

Usage: python tools/make_gui.py

Coordinates are pixels of a 1920 x 1080 screen, top left = 0 0, y down. Every element hangs directly under the root
(anchor top left), except the cells of the lists (relative to their row). The game scales the whole thing with the
UI size. Colours: the profiles get the default theme ("field") as linear light; the screen re-tints everything from
the active theme when it opens (FOScreen.applyTheme), so the profile colours only matter for the first frame.
"""
import importlib.util
import json
from pathlib import Path
from xml.sax.saxutils import quoteattr

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("make_textures", ROOT / "tools" / "make_textures.py")
textures = importlib.util.module_from_spec(spec)
spec.loader.exec_module(textures)
CELLS = textures.CELLS

# default theme (sRGB), the same as FarmOps.THEMES.violet in scripts/FarmOps.lua
THEME = {
    "bg": "#0A0B0F", "bg2": "#0F1117", "panel": "#151821", "panel2": "#1C2030", "line": "#2A2F42",
    "text": "#F3F2F8", "dim": "#A4A8BA", "faint": "#6A6F86", "accent": "#B81EFF", "onAccent": "#FFFFFF",
    "good": "#7FC48A", "warn": "#E9B949", "bad": "#E6735A", "info": "#7FB4D9",
}


def lin(c):
    c = c / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def color(role, alpha=1.0):
    h = THEME[role].lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return f"{lin(r):.4f} {lin(g):.4f} {lin(b):.4f} {alpha:g}"


# ---------------------------------------------------------------------------------------------------------------------
# text styles -> profiles
# ---------------------------------------------------------------------------------------------------------------------

STYLES = {
    # name: size, bold, align, role, extras
    "brand": (13, True, "left", "accent", {"textUpperCase": "true"}),
    "title": (25, True, "left", "text", {}),
    "chip": (16, False, "left", "text", {}),
    "chipStrong": (18, True, "left", "accent", {}),
    "tiny": (11, True, "center", "onAccent", {}),
    "cardTitle": (18, True, "left", "text", {}),
    "small": (13, False, "left", "dim", {}),
    "smallRight": (13, False, "right", "dim", {}),
    "nav": (16, False, "left", "text", {}),
    "tab": (15, True, "center", "dim", {}),
    "kpiLabel": (12, True, "left", "dim", {"textUpperCase": "true"}),
    "kpiValue": (27, True, "left", "text", {}),
    "header": (12, True, "left", "dim", {"textUpperCase": "true"}),
    "cell": (15, False, "left", "text", {}),
    "cellSmall": (12, False, "center", "text", {}),
    "badge": (12, True, "center", "text", {}),
    "empty": (16, False, "center", "faint", {}),
    "detailTitle": (21, True, "left", "text", {}),
    "lineLabel": (14, False, "left", "dim", {}),
    "lineValue": (14, True, "right", "text", {}),
    "notes": (13, False, "left", "dim", {"textMaxNumLines": "5"}),
    "action": (15, True, "center", "onAccent", {}),
    "chartLabel": (11, False, "center", "faint", {}),
    "chartValue": (11, True, "center", "dim", {}),
    "legend": (13, False, "left", "text", {}),
    "toast": (14, False, "left", "text", {"textMaxNumLines": "2"}),
}


class Model:
    def __init__(self):
        self.root = []          # (xml string) elements under the root
        self.roles = {}         # name/id -> [kind, role, alpha]
        self.cells = {}         # name/id -> sheet cell
        self.preview = []       # draw list for the preview
        self.auto = 0

    def key(self, ident, name):
        if ident is None and name is None:
            self.auto += 1
            name = "foAuto%d" % self.auto
        return ident, name

    def bitmap(self, x, y, w, h, cell="solid", role="panel", alpha=1.0, ident=None, name=None, profile="foShape",
               into=None, extra=""):
        ident, name = self.key(ident, name)
        attrs = f'profile="{profile}" position="{x:g}px {-y:g}px" size="{w:g}px {h:g}px"'
        if ident:
            attrs += f' id="{ident}"'
        if name:
            attrs += f' name="{name}"'
        (into if into is not None else self.root).append(f"<Bitmap {attrs}{extra}/>")
        k = ident or name
        if role is not None:
            self.roles[k] = ["img", role, alpha]
        if cell is not None:
            self.cells[k] = cell
        self.preview.append(("bmp", x, y, w, h, cell, role, alpha, k, into is not None))
        return k

    def text(self, x, y, w, h, style, ident=None, name=None, text="", into=None, role=None):
        ident, name = self.key(ident, name)
        attrs = f'profile="foT_{style}" position="{x:g}px {-y:g}px" size="{w:g}px {h:g}px"'
        if ident:
            attrs += f' id="{ident}"'
        if name:
            attrs += f' name="{name}"'
        if text:
            attrs += f" text={quoteattr(text)}"
        (into if into is not None else self.root).append(f"<Text {attrs}/>")
        k = ident or name
        self.roles[k] = ["txt", role or STYLES[style][3], 1]
        self.preview.append(("txt", x, y, w, h, style, text, k, into is not None))
        return k

    def button(self, x, y, w, h, ident, onClick, into=None):
        attrs = f'profile="foClick" position="{x:g}px {-y:g}px" size="{w:g}px {h:g}px" id="{ident}" onClick="{onClick}"'
        (into if into is not None else self.root).append(f"<Button {attrs}/>")


M = Model()
GEO = {}

# ---------------------------------------------------------------------------------------------------------------------
# frame
# ---------------------------------------------------------------------------------------------------------------------

M.bitmap(0, 0, 1920, 1080, role="bg", alpha=0.97, ident="foBackdrop")
M.bitmap(24, 20, 1872, 1040, role="bg", ident="foWindow")
M.bitmap(24, 20, 1872, 72, role="bg2", ident="foTopBand")
M.bitmap(24, 92, 1872, 1, role="line")
M.bitmap(24, 93, 272, 967, role="bg2", ident="foSideBand")
M.bitmap(296, 93, 1, 967, role="line")

# top bar
M.bitmap(40, 30, 52, 52, cell="round", role="accent", ident="logoTile")
M.bitmap(46, 36, 40, 40, cell="logo", role="onAccent", ident="logoIcon")
M.text(106, 29, 400, 20, "brand", ident="brandText", text="FarmOps")
M.text(106, 49, 820, 34, "title", ident="titleText", text="Home  ·  Overview")

M.bitmap(1000, 44, 22, 22, cell="clock", role="dim", ident="dateIcon")
M.text(1030, 38, 290, 34, "chip", ident="dateText", text="March · Day 2/3 · 08:25")
M.bitmap(1330, 44, 22, 22, cell="sun", role="dim", ident="weatherIcon")
M.text(1360, 38, 120, 34, "chip", ident="weatherText", text="18 °C")
M.bitmap(1490, 44, 22, 22, cell="coins", role="accent", ident="moneyIcon")
M.text(1520, 38, 190, 34, "chipStrong", ident="moneyText", text="193,325 €")

M.bitmap(1724, 42, 26, 26, cell="bell", role="dim", ident="bellIcon")
M.bitmap(1740, 33, 22, 22, cell="circle", role="bad", ident="bellBadge")
M.text(1740, 33, 22, 22, "tiny", ident="bellCount", text="3", role="text")
M.button(1712, 30, 52, 52, "bellButton", "onClickBell")
M.bitmap(1818, 43, 26, 26, cell="cross", role="dim", ident="closeIcon")
M.button(1806, 30, 52, 52, "closeButton", "onClickClose")

# sidebar: farm card
M.bitmap(40, 108, 240, 82, cell="round", role="panel", ident="farmCard")
M.bitmap(40, 108, 6, 82, role="accent", ident="farmColor")
M.text(60, 116, 212, 30, "cardTitle", ident="farmName", text="My Farm")
M.text(60, 146, 212, 20, "small", ident="farmSub", text="Year 1 · Spring")
M.text(60, 164, 212, 20, "small", ident="farmSub2", text="4 players online", role="faint")

# sidebar: module list (SmoothList)
NAV_Y, NAV_ITEM, NAV_GAP, NAV_COUNT = 204, 42, 2, 17
nav = []
M.bitmap(0, 0, 240, 42, cell="round", role="navBg", alpha=0, name="navBg", profile="foNavBg", into=nav)
M.bitmap(0, 7, 4, 28, role="accent", name="navBar", into=nav)
M.bitmap(14, 9, 24, 24, cell="home", role="dim", name="navIcon", into=nav)
M.text(48, 0, 150, 42, "nav", name="navLabel", text="Home", into=nav)
M.bitmap(198, 11, 32, 20, cell="round", role="bad", name="navBadgeBg", into=nav)
M.text(198, 11, 32, 20, "tiny", name="navBadge", text="2", into=nav, role="text")
nav_h = NAV_COUNT * NAV_ITEM + (NAV_COUNT - 1) * NAV_GAP
M.root.append(f'<SmoothList profile="foNavList" id="moduleList" position="40px {-NAV_Y}px" size="240px {nav_h}px" '
              f'listItemSpacing="{NAV_GAP}px">'
              f'<ListItem profile="foNavItem">' + "".join(nav) + "</ListItem></SmoothList>")
GEO["nav"] = dict(y=NAV_Y, item=NAV_ITEM, gap=NAV_GAP, count=NAV_COUNT)

M.text(40, 1000, 240, 20, "small", ident="versionText", text="FarmOps 1.3.0.1", role="faint")
M.text(40, 1022, 240, 20, "small", ident="hotkeyText", text="Alt+F opens and closes", role="faint")

# ---------------------------------------------------------------------------------------------------------------------
# main: tabs, KPI tiles
# ---------------------------------------------------------------------------------------------------------------------

MX, MW = 320, 1552
TABS, TAB_W, TAB_GAP, TAB_Y, TAB_H = 8, 186, 9.43, 108, 44
GEO["tabs"] = dict(count=TABS, x=MX, y=TAB_Y, w=TAB_W, h=TAB_H, gap=TAB_GAP)
for i in range(TABS):
    x = MX + i * (TAB_W + TAB_GAP)
    M.bitmap(x, TAB_Y, TAB_W, TAB_H, cell="round", role="panel", ident=f"tabBg{i + 1}")
    M.text(x + 8, TAB_Y, TAB_W - 16, TAB_H, "tab", ident=f"tabText{i + 1}", text=f"Tab {i + 1}")
    M.bitmap(x + 16, TAB_Y + TAB_H - 4, TAB_W - 32, 3, role="accent", ident=f"tabLine{i + 1}")
    M.button(x, TAB_Y, TAB_W, TAB_H, f"tabButton{i + 1}", f"onClickTab{i + 1}")

KPIS, KPI_W, KPI_Y, KPI_H = 5, 300, 168, 96
KPI_GAP = (MW - KPIS * KPI_W) / (KPIS - 1)
GEO["kpi"] = dict(count=KPIS, y=KPI_Y, h=KPI_H)
for i in range(KPIS):
    x = MX + i * (KPI_W + KPI_GAP)
    n = i + 1
    M.bitmap(x, KPI_Y, KPI_W, KPI_H, cell="round", role="panel", ident=f"kpiBg{n}")
    M.bitmap(x, KPI_Y + 18, 4, 60, role="accent", ident=f"kpiBar{n}")
    M.bitmap(x + KPI_W - 40, KPI_Y + 14, 24, 24, cell="info", role="faint", ident=f"kpiIcon{n}")
    M.text(x + 20, KPI_Y + 12, KPI_W - 70, 20, "kpiLabel", ident=f"kpiLabel{n}", text="Label")
    M.text(x + 20, KPI_Y + 32, KPI_W - 36, 36, "kpiValue", ident=f"kpiValue{n}", text="0")
    M.text(x + 20, KPI_Y + 66, KPI_W - 36, 20, "small", ident=f"kpiSub{n}", text="sub line")
    M.bitmap(x + 20, KPI_Y + 86, KPI_W - 40, 3, role="line", ident=f"kpiTrack{n}")
    M.bitmap(x + 20, KPI_Y + 86, KPI_W - 40, 3, role="accent", ident=f"kpiFill{n}")
    # a tile with kpi.open is clickable: it opens that module / tab / row
    M.button(x, KPI_Y, KPI_W, KPI_H, f"kpiButton{n}", f"onClickKpi{n}")

# ---------------------------------------------------------------------------------------------------------------------
# table panel (left) with header, list, slider; the map and the big chart share this panel
# ---------------------------------------------------------------------------------------------------------------------

BY, BH = 280, 672
TX, TW = MX, 1012
M.bitmap(TX, BY, TW, BH, cell="round", role="panel", ident="tablePanel")

LIST_X, LIST_Y, LIST_W, LIST_H = TX + 12, BY + 50, 972, 610
ROW_H, ROW_GAP = 42, 2
HEADERS = 10
GEO["table"] = dict(x=LIST_X, y=LIST_Y, w=LIST_W, h=LIST_H, row=ROW_H, gap=ROW_GAP, headers=HEADERS,
                    headerY=BY + 12, headerH=28, iconW=48, pad=12)
for i in range(HEADERS):
    M.text(LIST_X + i * 90, BY + 12, 86, 28, "header", ident=f"head{i + 1}", text=f"Col {i + 1}")
    M.button(LIST_X + i * 90, BY + 8, 86, 36, f"headButton{i + 1}", f"onClickHeader{i + 1}")
M.bitmap(LIST_X, BY + 18, 12, 12, cell="down", role="accent", ident="sortIcon")
M.bitmap(TX + 12, BY + 44, TW - 24, 1, role="line", ident="headRule")

row = []
M.bitmap(0, 0, LIST_W, ROW_H, cell="round", role="row", alpha=1, name="rowBg", profile="foRowBg", into=row)
M.bitmap(0, 7, 3, ROW_H - 14, role="accent", alpha=0, name="rowMark", profile="foRowMark", into=row)
M.bitmap(10, 7, 28, 28, cell="field", role="dim", name="rowIcon", into=row)
CELLS_TEXT, BARS, BADGES, MONTHS = 8, 2, 2, 12
for i in range(CELLS_TEXT):
    M.text(48 + i * 110, 0, 104, ROW_H, "cell", name=f"rowC{i + 1}", text=f"cell {i + 1}", into=row)
for i in range(BARS):
    x = 400 + i * 200
    M.bitmap(x, 15, 120, 12, cell="round", role="line", name=f"rowB{i + 1}Bg", into=row)
    M.bitmap(x, 15, 60, 12, cell="round", role="accent", name=f"rowB{i + 1}Fill", into=row)
    M.text(x + 126, 0, 64, ROW_H, "cellSmall", name=f"rowB{i + 1}Text", text="50 %", into=row, role="dim")
for i in range(BADGES):
    x = 700 + i * 120
    M.bitmap(x, 10, 110, 22, cell="round", role="accent", alpha=0.18, name=f"rowG{i + 1}Bg", into=row)
    M.text(x, 10, 110, 22, "badge", name=f"rowG{i + 1}Text", text="Badge", into=row, role="accent")
for i in range(MONTHS):
    x = 300 + i * 40
    M.bitmap(x, 9, 36, 24, cell="solid", role="line", name=f"rowM{i + 1}Bg", into=row)
    M.text(x, 9, 36, 24, "cellSmall", name=f"rowM{i + 1}Text", text="", into=row)
M.root.append(f'<SmoothList profile="foList" id="itemList" position="{LIST_X}px {-LIST_Y}px" '
              f'size="{LIST_W}px {LIST_H}px" listItemSpacing="{ROW_GAP}px">'
              f'<ListItem profile="foRow">' + "".join(row) + "</ListItem></SmoothList>")
M.root.append(f'<ThreePartBitmap profile="foSliderBox" position="{LIST_X + LIST_W + 6}px {-LIST_Y}px" '
              f'size="10px {LIST_H}px" id="itemSliderBox">'
              f'<Slider profile="foSlider" size="6px {LIST_H - 8}px" dataElementId="itemList"/></ThreePartBitmap>')
M.text(TX + 12, BY + 280, TW - 24, 60, "empty", ident="emptyText", text="Nothing to show")
GEO["cells"] = dict(text=CELLS_TEXT, bars=BARS, badges=BADGES, months=MONTHS)

# map (drawn by FOMap in the screen's draw; these are the frame, the zoom buttons, the legend and the hit area)
MAP_X, MAP_Y = TX + 12, BY + 12
MAP_W, MAP_H = 760, BH - 24
M.bitmap(MAP_X - 1, MAP_Y - 1, MAP_W + 2, MAP_H + 2, role="line", ident="mapFrame")
M.bitmap(MAP_X, MAP_Y, MAP_W, MAP_H, role="bg", ident="mapBack")
M.root.append(f'<GuiElement profile="foArea" position="{MAP_X}px {-MAP_Y}px" size="{MAP_W}px {MAP_H}px" id="mapArea"/>')
# zoom box bottom right of the map: label, -, +, reset
ZX, ZY = MAP_X + MAP_W - 262, MAP_Y + MAP_H - 58
M.bitmap(ZX, ZY, 250, 46, cell="round", role="panel", alpha=0.92, ident="zoomBg")
M.text(ZX + 14, ZY, 90, 46, "cardTitle", ident="zoomText", text="Zoom 1x")
for i, (cell, ident, click) in enumerate((("minus", "zoomOut", "onClickZoomOut"), ("plus", "zoomIn", "onClickZoomIn"),
                                          ("refresh", "zoomReset", "onClickZoomReset"))):
    x = ZX + 104 + i * 48
    M.bitmap(x, ZY + 5, 40, 36, cell="round", role="panel2", ident=ident + "Bg")
    M.bitmap(x + 10, ZY + 13, 20, 20, cell=cell, role="accent", ident=ident + "Icon")
    M.button(x, ZY + 5, 40, 36, ident + "Button", click)
M.text(MAP_X + 12, MAP_Y + MAP_H - 30, 400, 22, "small", ident="mapHint", text="Wheel: zoom  ·  drag: move  ·  click: select")
LEG_X = MAP_X + MAP_W + 16
LEG_W = TX + TW - 12 - LEG_X
M.text(LEG_X, MAP_Y, LEG_W, 26, "header", ident="legendTitle", text="Legend")
LEGEND = 18
for i in range(LEGEND):
    y = MAP_Y + 34 + i * 30
    M.bitmap(LEG_X, y + 6, 16, 16, cell="round", role="accent", ident=f"legSwatch{i + 1}")
    M.text(LEG_X + 24, y, LEG_W - 24, 28, "legend", ident=f"legText{i + 1}", text=f"Legend {i + 1}")
    M.button(LEG_X, y, LEG_W, 28, f"legButton{i + 1}", f"onClickLegend{i + 1}")
GEO["map"] = dict(x=MAP_X, y=MAP_Y, w=MAP_W, h=MAP_H, legend=LEGEND, legendX=LEG_X, legendW=LEG_W)

# big chart (24 slots, two series)
CH_X, CH_Y, CH_W, CH_H = TX + 70, BY + 70, TW - 100, BH - 150
SLOTS = 24
M.text(TX + 20, BY + 14, 700, 26, "header", ident="chartTitle", text="Chart")
M.text(TX + 20 + 700, BY + 14, TW - 760, 26, "smallRight", ident="chartLegend", text="")
for i in range(4):
    y = CH_Y + i * CH_H / 4
    M.bitmap(CH_X, y, CH_W, 1, role="line", alpha=0.5, ident=f"chartGrid{i + 1}")
    M.text(TX + 12, y - 10, 54, 20, "smallRight", ident=f"chartAxis{i + 1}", text="0", role="faint")
M.bitmap(CH_X, CH_Y + CH_H, CH_W, 1, role="dim", ident="chartBase")
slot = CH_W / SLOTS
for i in range(SLOTS):
    x = CH_X + i * slot
    M.bitmap(x + slot * 0.18, CH_Y + CH_H / 2, slot * 0.64, CH_H / 2, role="accent", ident=f"chartBar{i + 1}")
    M.bitmap(x + slot * 0.38, CH_Y + CH_H / 2, slot * 0.24, CH_H / 2, role="info", ident=f"chartBarB{i + 1}")
    M.text(x, CH_Y + CH_H / 2 - 18, slot, 16, "chartValue", ident=f"chartValue{i + 1}", text="")
    M.text(x, CH_Y + CH_H + 6, slot, 18, "chartLabel", ident=f"chartLabel{i + 1}", text=str(i + 1))
GEO["chart"] = dict(x=CH_X, y=CH_Y, w=CH_W, h=CH_H, slots=SLOTS)

# ---------------------------------------------------------------------------------------------------------------------
# detail panel (right)
# ---------------------------------------------------------------------------------------------------------------------

DX, DW = TX + TW + 16, MW - TW - 16
M.bitmap(DX, BY, DW, BH, cell="round", role="panel", ident="detailPanel")
M.bitmap(DX + DW - 108, BY + 16, 92, 92, cell="round", role="panel2", ident="detailPicTile")
M.bitmap(DX + DW - 88, BY + 36, 52, 52, cell="info", role="dim", ident="detailIcon")
M.bitmap(DX + DW - 104, BY + 20, 84, 84, cell=None, role=None, ident="detailPicture", profile="foPicture")
M.text(DX + 20, BY + 16, DW - 140, 32, "detailTitle", ident="detailTitle", text="Field 12")
M.text(DX + 20, BY + 48, DW - 140, 22, "small", ident="detailSub", text="Wheat · 4.2 ha")
M.bitmap(DX + 20, BY + 78, 170, 26, cell="round", role="accent", alpha=0.18, ident="detailBadgeBg")
M.text(DX + 20, BY + 78, 170, 26, "badge", ident="detailBadge", text="Ready to harvest", role="accent")
M.bitmap(DX + 16, BY + 118, DW - 32, 1, role="line", ident="detailRule")
DROWS, DROW_Y, DROW_H = 13, BY + 126, 30
for i in range(DROWS):
    y = DROW_Y + i * DROW_H
    n = i + 1
    M.text(DX + 20, y, 230, DROW_H, "lineLabel", ident=f"lineLabel{n}", text=f"Label {n}")
    M.text(DX + 250, y, DW - 270, DROW_H, "lineValue", ident=f"lineValue{n}", text="value")
    M.bitmap(DX + DW - 176, y + 12, 156, 6, cell="round", role="line", ident=f"lineTrack{n}")
    M.bitmap(DX + DW - 176, y + 12, 78, 6, cell="round", role="accent", ident=f"lineFill{n}")
GEO["detail"] = dict(x=DX, w=DW, rows=DROWS, rowY=DROW_Y, rowH=DROW_H, barW=156)
NOTES_Y = DROW_Y + DROWS * DROW_H + 6
M.text(DX + 20, NOTES_Y, DW - 40, 96, "notes", ident="detailNotes", text="Notes")
MINI = 12
mslot = (DW - 40) / MINI
for i in range(MINI):
    x = DX + 20 + i * mslot
    M.bitmap(x + mslot * 0.2, NOTES_Y + 20, mslot * 0.6, 56, role="accent", ident=f"miniBar{i + 1}")
    M.text(x, NOTES_Y + 80, mslot, 16, "chartLabel", ident=f"miniLabel{i + 1}", text=str(i + 1))
M.text(DX + 20, NOTES_Y, DW - 40, 18, "chartValue", ident="miniTitle", text="", role="faint")
GEO["mini"] = dict(slots=MINI, y=NOTES_Y + 20, h=56)
ACTIONS, ACT_Y, ACT_H = 3, BY + BH - 60, 46
ACT_W = (DW - 40 - (ACTIONS - 1) * 8) / ACTIONS
for i in range(ACTIONS):
    x = DX + 20 + i * (ACT_W + 8)
    n = i + 1
    M.bitmap(x, ACT_Y, ACT_W, ACT_H, cell="round", role="accent", ident=f"actionBg{n}")
    M.text(x + 6, ACT_Y, ACT_W - 12, ACT_H, "action", ident=f"actionText{n}", text=f"Action {n}")
    M.button(x, ACT_Y, ACT_W, ACT_H, f"actionButton{n}", f"onClickAction{n}")
GEO["actions"] = dict(count=ACTIONS, y=ACT_Y)
M.text(DX + 20, BY + 300, DW - 40, 60, "empty", ident="detailEmpty", text="Select a row")

# ---------------------------------------------------------------------------------------------------------------------
# bottom bar: status line, game buttons (their keys show as glyphs), toast
# ---------------------------------------------------------------------------------------------------------------------

M.text(MX, 972, 560, 44, "small", ident="statusText", text="Updated just now")
M.root.append('<BoxLayout profile="foButtonBox" id="buttonBox">'
              '<Button profile="buttonOK" id="okButton" onClick="onClickOk"/>'
              '<Bitmap profile="fs25_dialogButtonBoxSeparator" id="okSeparator"/>'
              '<Button profile="buttonActivate" id="activateButton" onClick="onClickActivate"/>'
              '<Bitmap profile="fs25_dialogButtonBoxSeparator" id="activateSeparator"/>'
              '<Button profile="buttonExtra1" id="extra1Button" onClick="onClickExtra1"/>'
              '<Bitmap profile="fs25_dialogButtonBoxSeparator" id="extra1Separator"/>'
              # FS25 has no buttonExtra2 profile (log: "Could not retrieve GUI profile"): Extra 1's look, Extra 2's key
              '<Button profile="buttonExtra1" inputAction="MENU_EXTRA_2" id="extra2Button" onClick="onClickExtra2"/>'
              '<Bitmap profile="fs25_dialogButtonBoxSeparator" id="extra2Separator"/>'
              '<Button profile="buttonBack" id="backButton" text="$l10n_fo_ui_close" onClick="onClickBack"/>'
              '</BoxLayout>')

# toast (short messages after an action)
M.bitmap(MX + MW / 2 - 300, 900, 600, 48, cell="round", role="panel2", ident="toastBg")
M.bitmap(MX + MW / 2 - 300, 900, 4, 48, role="accent", ident="toastBar")
M.text(MX + MW / 2 - 284, 900, 568, 48, "toast", ident="toastText", text="Saved")

# calibration: 1000 x 1000 px, invisible; the screen measures it to turn pixels into the game's GUI units
M.root.append('<GuiElement profile="foArea" position="0px 0px" size="1000px 1000px" id="ruler"/>')

# ---------------------------------------------------------------------------------------------------------------------
# profiles
# ---------------------------------------------------------------------------------------------------------------------

def profiles():
    out = []
    out.append(f'''<Profile name="foRootProfile" extends="emptyPanel" with="anchorMiddleCenter">
            <size value="1920px 1080px"/>
        </Profile>
        <Profile name="foArea" extends="emptyPanel" with="anchorTopLeft"/>
        <Profile name="foShape" extends="baseReference" with="anchorTopLeft">
            <imageColor value="1 1 1 1"/>
        </Profile>
        <Profile name="foPicture" extends="foShape">
            <imageColor value="1 1 1 1"/>
        </Profile>
        <Profile name="foNavBg" extends="foShape">
            <imageColor value="{color("panel", 0)}"/>
            <imageSelectedColor value="{color("panel2")}"/>
            <imageHighlightedColor value="{color("panel", 0.8)}"/>
            <imageFocusedColor value="{color("panel2")}"/>
        </Profile>
        <Profile name="foRowBg" extends="foShape">
            <imageColor value="{color("panel2", 0.55)}"/>
            <imageSelectedColor value="{color("accent", 0.16)}"/>
            <imageHighlightedColor value="{color("panel2")}"/>
            <imageFocusedColor value="{color("accent", 0.16)}"/>
        </Profile>
        <Profile name="foRowMark" extends="foShape">
            <imageColor value="{color("accent", 0)}"/>
            <imageSelectedColor value="{color("accent")}"/>
            <imageFocusedColor value="{color("accent")}"/>
        </Profile>
        <Profile name="foClick" extends="baseReference" with="anchorTopLeft">
            <handleFocus value="false"/>
            <hideKeyboardGlyph value="true"/>
            <imageColor value="0 0 0 0"/>
            <imageFocusedColor value="0 0 0 0"/>
            <imageHighlightedColor value="1 1 1 0.05"/>
            <imageSelectedColor value="0 0 0 0"/>
            <imageDisabledColor value="0 0 0 0"/>
            <imagePressedColor value="1 1 1 0.08"/>
            <textColor value="0 0 0 0"/>
            <textFocusedColor value="0 0 0 0"/>
            <textHighlightedColor value="0 0 0 0"/>
            <textSelectedColor value="0 0 0 0"/>
            <textDisabledColor value="0 0 0 0"/>
            <textPressedColor value="0 0 0 0"/>
        </Profile>
        <Profile name="foList" extends="emptyPanel" with="anchorTopLeft">
            <selectedWithoutFocus value="true"/>
        </Profile>
        <Profile name="foNavList" extends="emptyPanel" with="anchorTopLeft">
            <selectedWithoutFocus value="true"/>
        </Profile>
        <Profile name="foRow" extends="baseReference" with="anchorTopStretchingX">
            <height value="{ROW_H}px"/>
            <imageColor value="0 0 0 0"/>
            <imageSelectedColor value="0 0 0 0"/>
            <imageFocusedColor value="0 0 0 0"/>
            <imageHighlightedColor value="0 0 0 0"/>
        </Profile>
        <Profile name="foNavItem" extends="baseReference" with="anchorTopStretchingX">
            <height value="{NAV_ITEM}px"/>
            <imageColor value="0 0 0 0"/>
            <imageSelectedColor value="0 0 0 0"/>
            <imageFocusedColor value="0 0 0 0"/>
            <imageHighlightedColor value="0 0 0 0"/>
        </Profile>
        <Profile name="foSliderBox" extends="fs25_listSliderBox" with="anchorTopLeft"/>
        <Profile name="foSlider" extends="fs25_listSlider"/>
        <Profile name="foButtonBox" extends="fs25_dialogButtonBox" with="anchorTopLeft">
            <position value="{MX + 560}px -964px"/>
            <size value="{MW - 560}px 60px"/>
        </Profile>''')
    for name, (size, bold, align, role, extras) in STYLES.items():
        lines = [f'<Profile name="foT_{name}" extends="baseReference" with="anchorTopLeft">',
                 f'    <textSize value="{size}px"/>',
                 f'    <textBold value="{"true" if bold else "false"}"/>',
                 f'    <textColor value="{color(role)}"/>',
                 f'    <textAlignment value="{align}"/>',
                 '    <textVerticalAlignment value="middle"/>']
        for k, v in extras.items():
            lines.append(f'    <{k} value="{v}"/>')
        lines.append("</Profile>")
        out.append("\n        ".join(lines))
    return "\n        ".join(out)


def write_xml():
    body = "\n            ".join(M.root)
    xml = f'''<?xml version="1.0" encoding="utf-8" standalone="no" ?>
<!-- FarmOps window. GENERATED by tools/make_gui.py: edit the generator, not this file.
     One generic screen for every module: top bar, module list, 8 tabs, 5 summary tiles, a table (or the map or a
     chart) on the left, details with up to 3 actions on the right, the game's buttons at the bottom.
     Sizes for 1920 x 1080; colours are re-tinted at run time from the active theme (FOScreen.applyTheme). -->
<GUI onOpen="onOpen" onClose="onClose" onCreate="onCreate">
    <GuiElement profile="newLayer"/>
    <GuiElement profile="foRootProfile" id="dialogElement">
            {body}
    </GuiElement>

    <GUIProfiles>
        {profiles()}
    </GUIProfiles>
</GUI>
'''
    (ROOT / "gui" / "FarmOpsScreen.xml").write_text(xml, encoding="utf-8")


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return f"{v:g}"
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, list):
        return "{" + ", ".join(lua_value(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ", ".join(f"{k} = {lua_value(x)}" for k, x in sorted(v.items())) + "}"
    raise TypeError(v)


def write_lua():
    lines = ["-- FOLayout: GENERATED by tools/make_gui.py (the same model as gui/FarmOpsScreen.xml). Do not edit.",
             "-- CELLS = cells of gui/farmOps_ui.dds; ROLES[name or id] = {kind, theme role, alpha};",
             "-- CELL_OF[name or id] = sheet cell of a Bitmap; GEO = pixel geometry (1920 x 1080) the screen needs.",
             "",
             "FOLayout = {}",
             "FOLayout.CELLS = {"]
    for i in range(0, len(CELLS), 8):
        lines.append("    " + ", ".join(json.dumps(c) for c in CELLS[i:i + 8]) + ",")
    lines.append("}")
    lines.append("FOLayout.ROLES = {")
    for k in sorted(M.roles):
        kind, role, alpha = M.roles[k]
        lines.append(f'    {k} = {{"{kind}", "{role}", {alpha:g}}},')
    lines.append("}")
    lines.append("FOLayout.CELL_OF = {")
    for k in sorted(M.cells):
        lines.append(f'    {k} = "{M.cells[k]}",')
    lines.append("}")
    lines.append("FOLayout.GEO = {")
    for k in sorted(GEO):
        lines.append(f"    {k} = {lua_value(GEO[k])},")
    lines.append("}")
    lines.append("FOLayout.DEFAULT_THEME = {")
    for k in sorted(THEME):
        lines.append(f'    {k} = "{THEME[k]}",')
    lines.append("}")
    (ROOT / "scripts" / "gui").mkdir(parents=True, exist_ok=True)
    (ROOT / "scripts" / "gui" / "FOLayout.lua").write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_preview_model():
    """the element list for tools/preview_screen.py (static layout, before data)"""
    data = {"styles": STYLES, "theme": THEME, "cells": CELLS, "elements": M.preview, "geo": GEO}
    (ROOT / "previews").mkdir(exist_ok=True)
    (ROOT / "previews" / "layout.json").write_text(json.dumps(data), encoding="utf-8")


if __name__ == "__main__":
    write_xml()
    write_lua()
    write_preview_model()
    print("gui/FarmOpsScreen.xml, scripts/gui/FOLayout.lua,", len(M.roles), "themed elements")
