"""Offline tests for FarmOps: the real scripts in Lua 5.1 (lupa) against a fake game (tests/fakegame.lua and
tests/fake/*.lua) and a fake GUI built from the real gui/FarmOpsScreen.xml. No game needed.

    pip install lupa
    python tests/test_offline.py              exit code 0 = all passed
    python tests/test_offline.py -v           also print every check
    python tests/test_offline.py --shots      also draw every tab to previews/shots/<module>_<tab>.png

What is checked:
  - every script loads in Lua 5.1 in modDesc order; no pcall / xpcall / goto; Lua lines under 200 characters
  - every module and tab is registered, has a title text, builds a view without an error, every row has a unique
    key and cells that fit their column kind; every row's details build; the window draws them (fake GUI)
  - HUD, alerts, notifications, history, settings and the shared farm data (incl. the network events) work
  - every text key the scripts ask for exists (also the ones built at run time)
"""
import importlib.util
import json
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

import lupa.lua51 as lua51

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import make_l10n  # noqa: E402

VERBOSE = "-v" in sys.argv
DUMP = "--dump" in sys.argv
SHOTS = "--shots" in sys.argv
failures = []


def check(cond, name, detail=""):
    if cond:
        if VERBOSE:
            print("ok  ", name)
    else:
        failures.append(f"{name}: {detail}")
        print("FAIL", name, detail)


# ---------------------------------------------------------------------------------------------------------------------
# static checks
# ---------------------------------------------------------------------------------------------------------------------

moddesc = ET.parse(ROOT / "modDesc.xml").getroot()
scripts = [e.get("filename") for e in moddesc.iter("sourceFile")]
for rel in scripts:
    path = ROOT / rel
    if not path.exists():
        check(False, f"CORE-231 script exists {rel}", "missing")
        continue
    src = path.read_text(encoding="utf-8")
    check(re.search(r"\b(pcall|xpcall)\s*\(", src) is None, f"CORE-235 no pcall in {rel}")
    check(re.search(r"\bgoto\b", src) is None, f"CORE-236 no goto in {rel}")
    long = [i + 1 for i, line in enumerate(src.splitlines()) if len(line) > 200]
    check(not long, f"CORE-236 lines under 200 chars in {rel}", str(long[:5]))

texts, _ = make_l10n.load_tables()
make_l10n.write(texts)
# CORE-241: a second run leaves the translation files alone; a changed file is moved into place from a temporary file
_tr = ROOT / "translations"
_stamps = {p.name: p.stat().st_mtime_ns for p in _tr.glob("*.xml")}
make_l10n.write(texts)
check(_stamps == {p.name: p.stat().st_mtime_ns for p in _tr.glob("*.xml")} and not list(_tr.glob(".*.tmp")),
      "CORE-241 make_l10n rewrites no translation file whose text is unchanged")
import tempfile  # noqa: E402

with tempfile.TemporaryDirectory() as _tmp:
    _f = pathlib.Path(_tmp) / "translation_xx.xml"
    _steps = [make_l10n.write_if_changed(_f, "a b"), make_l10n.write_if_changed(_f, "a b"),
              make_l10n.write_if_changed(_f, "a c")]
    check(_steps == [True, False, True] and _f.read_text(encoding="utf-8") == "a c"
          and [p.name for p in pathlib.Path(_tmp).iterdir()] == ["translation_xx.xml"],
          "CORE-241 a translation file is written only when its text changes, through a temporary file moved into place",
          str(_steps))
missing_static = make_l10n.check(texts)
check(not missing_static, "CORE-131 every literal text key exists", ", ".join(missing_static))
lua_texts = {}
for key, values in texts.items():
    name = key if key.startswith(make_l10n.RAW_PREFIXES) else make_l10n.PREFIX + key
    lua_texts[name] = values[0]
    check(all(len(v) > 0 for v in values), f"CORE-131 text {key} not empty")

# every language file: the same keys as English, placeholders string.format takes the same way
import l10n_sheets  # noqa: E402

LANGUAGE_FILES = {}
for lang in make_l10n.LANGS:
    path = ROOT / "translations" / f"translation_{lang}.xml"
    check(path.exists(), f"CORE-130 language file {lang}")
    if not path.exists():
        continue
    values = {e.get("name"): e.get("text") for e in ET.parse(path).getroot().iter("text")}
    LANGUAGE_FILES[lang] = values
    check(set(values) == set(lua_texts), f"CORE-130 language {lang} has every key", str(len(set(lua_texts) ^ set(values))))
    bad = [f"{k}: {l10n_sheets.placeholder_problem(lua_texts[k], v)}" for k, v in values.items()
           if k in lua_texts and l10n_sheets.placeholder_problem(lua_texts[k], v)]
    check(not bad, f"CORE-132 language {lang} placeholders", " | ".join(bad[:5]))

# the window's game profiles: only ones the game is known to have (its log of 2026-11-29 warned only about
# "buttonExtra2", which FS25 doesn't have); a new one must be seen working in game before it goes on this list
KNOWN_GAME_PROFILES = {"baseReference", "emptyPanel", "newLayer", "buttonOK", "buttonBack", "buttonActivate",
                       "buttonExtra1", "fs25_dialogButtonBox", "fs25_dialogButtonBoxSeparator", "fs25_listSlider",
                       "fs25_listSliderBox"}
gui_text = (ROOT / "gui" / "FarmOpsScreen.xml").read_text(encoding="utf-8")
own_profiles = set(re.findall(r'<Profile name="([^"]+)"', gui_text))
used_profiles = set(re.findall(r'profile="([^"]+)"', gui_text)) | set(re.findall(r'extends="([^"]+)"', gui_text))
unknown_profiles = sorted(used_profiles - own_profiles - KNOWN_GAME_PROFILES)
check(not unknown_profiles, "CORE-094 the window uses only game profiles known to exist", ", ".join(unknown_profiles))
missing_refs = sorted(set(k for k in re.findall(r"\$l10n_([A-Za-z0-9_]+)", gui_text) if k not in lua_texts))
check(not missing_refs, "CORE-094 every $l10n_ text of the window exists", ", ".join(missing_refs))

# the mod description: every language has this version's changelog (ModHub)
version = moddesc.findtext("version")
for desc in moddesc.find("description"):
    check(f"Changelog {version}:" in (desc.text or ""), f"CORE-237 description {desc.tag} has the changelog of {version}")
# the version FarmOps shows (window foot, farmOpsInfo, Settings > Data) is modDesc's (it stayed behind in 1.3.3.1)
shown = re.search(r'FarmOps\.VERSION\s*=\s*"([^"]+)"', (ROOT / "scripts" / "FarmOps.lua").read_text(encoding="utf-8"))
check(shown is not None and shown.group(1) == version, "CORE-223 FarmOps.VERSION is the modDesc version",
      f"{shown.group(1) if shown else '?'} vs {version}")
gui_version = re.search(r'id="versionText" text="FarmOps ([^"]+)"', (ROOT / "gui" / "FarmOpsScreen.xml").read_text(encoding="utf-8"))
check(gui_version is not None and gui_version.group(1) == version, "CORE-223 the window's version text is the modDesc version",
      f"{gui_version.group(1) if gui_version else '?'} vs {version}")

# ---------------------------------------------------------------------------------------------------------------------
# the GUI tree for the fake GUI
# ---------------------------------------------------------------------------------------------------------------------

gui = ET.parse(ROOT / "gui" / "FarmOpsScreen.xml").getroot()
root_el = next(e for e in gui if e.get("id") == "dialogElement")
ids = [e.get("id") for e in gui.iter() if e.get("id")]
check(len(ids) == len(set(ids)), "CORE-238 GUI ids are unique", str([i for i in ids if ids.count(i) > 1][:5]))


def px_box(e):
    pos, size = e.get("position"), e.get("size")
    if pos is None or size is None or "px" not in pos or "px" not in size:
        return None
    x, y = (float(v.replace("px", "")) for v in pos.split())
    w, h = (float(v.replace("px", "")) for v in size.split())
    return [x, -y, w, h]


# a text's alignment from its profile (tools/make_gui.py STYLES), as the game sets TextElement.textAlignment
_gui_spec = importlib.util.spec_from_file_location("make_gui_for_tests", ROOT / "tools" / "make_gui.py")
_gui = importlib.util.module_from_spec(_gui_spec)
_gui_spec.loader.exec_module(_gui)


def text_align(e):
    style = _gui.STYLES.get((e.get("profile") or "").replace("foT_", ""))
    return {"left": 0, "center": 1, "right": 2}.get(style[2], 0) if e.tag == "Text" and style else None


def to_tree(e):
    return {"kind": e.tag, "id": e.get("id"), "name": e.get("name"), "profile": e.get("profile"),
            "text": e.get("text"), "px": px_box(e), "align": text_align(e), "children": [to_tree(c) for c in e]}


lua = lua51.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()


def lua_table(value):
    if isinstance(value, dict):
        return lua.table_from({k: lua_table(v) for k, v in value.items() if v is not None})
    if isinstance(value, list):
        return lua.table_from([lua_table(v) for v in value])
    return value


g.TEXTS = lua_table(lua_texts)
g.FAKE_GUI_TREE = lua_table(to_tree(root_el))
g.FAKE_XML = lua.table()


def run(path):
    src = pathlib.Path(path).read_text(encoding="utf-8")
    fn = lua.eval("function(src, name) local f, err = loadstring(src, '@' .. name) if f == nil then error(err) end f() end")
    fn(src, str(pathlib.Path(path).relative_to(ROOT)))


run(ROOT / "tests" / "fakegame.lua")
for path in sorted((ROOT / "tests" / "fake").glob("*.lua")):
    run(path)
for rel in scripts:
    if (ROOT / rel).exists():
        try:
            run(ROOT / rel)
        except Exception as e:  # a script that doesn't load
            check(False, f"CORE-236 script loads {rel}", str(e).splitlines()[0])

lua.execute("""
    for _, l in ipairs(modListeners) do l:loadMap("test") end
    Mission00.loadMission00Finished()
    PlayerInputComponent.registerGlobalPlayerActionEvents({}, "PLAYER")
""")

# ---------------------------------------------------------------------------------------------------------------------
# modules and tabs through the window
# ---------------------------------------------------------------------------------------------------------------------

EXPECTED = ["home", "map", "calendar", "fields", "work", "plan", "animals", "production", "storage", "machines",
            "contracts", "economy", "market", "advisor", "reports", "multiplayer", "settings"]
mods = lua.eval("FarmOps.modules")
have = [mods[i + 1].id for i in range(len(mods))]
for m in EXPECTED:
    check(m in have, f"CORE-020 module {m} registered")

check(lua.eval("FOScreen.instance ~= nil"), "CORE-001 screen registered")
check(len(lua.eval("g_inputBinding.events")) > 0, "CORE-001 hotkey registered")

lua.execute("FOScreen.open()")
check(lua.eval("FOScreen.getIsOpen()"), "CORE-001 screen opens")

inspect = lua.eval("""
function(moduleId, tabId)
    local screen = FOScreen.instance
    local before = #errors
    FOScreen.open(moduleId, tabId)
    local view = screen.view
    -- draw the window once (the map tabs draw the map, layers, labels, shapes)
    FarmOps.guard("draw " .. moduleId .. "/" .. tabId, screen.draw, screen)
    local out = {errors = {}, rows = 0, keys = {}, problems = {}}
    for i = before + 1, #errors do out.errors[#out.errors + 1] = errors[i] end
    if view == nil then out.problems[#out.problems + 1] = "no view" return out end
    if screen.tab == nil or screen.tab.id ~= tabId then out.problems[#out.problems + 1] = "tab not selected" end
    local kinds = {}
    for _, col in ipairs(view.columns or {}) do
        if col.key == nil then out.problems[#out.problems + 1] = "column without key" end
        kinds[col.key or "?"] = col.kind or "text"
    end
    local seen = {}
    for i, row in ipairs(view.rows or {}) do
        out.rows = out.rows + 1
        if row.key == nil then out.problems[#out.problems + 1] = "row " .. i .. " has no key"
        elseif seen[row.key] then out.problems[#out.problems + 1] = "duplicate row key " .. tostring(row.key)
        end
        if row.key ~= nil then seen[row.key] = true end
        for key, value in pairs(row.cells or {}) do
            local kind = kinds[key]
            if kind == "bar" and (type(value) ~= "table" or value.value == nil) then
                out.problems[#out.problems + 1] = "bar cell " .. key .. " needs {value}"
            elseif kind == "months" and type(value) ~= "table" then
                out.problems[#out.problems + 1] = "months cell " .. key .. " needs a table"
            elseif (kind == "text" or kind == "badge") and type(value) == "table" and value.text == nil then
                out.problems[#out.problems + 1] = "cell " .. key .. " table needs .text"
            end
        end
        if i <= 25 then
            screen:setRow(row)
        end
    end
    for i = before + 1, #errors do out.errors[#out.errors + 1] = errors[i] end
    if view.empty ~= nil and string.find(view.empty, "error", 1, true) then out.problems[#out.problems + 1] = view.empty end
    return out
end
""")

dump = {}
total_tabs = 0
for i in range(len(mods)):
    module = mods[i + 1]
    check(lua.eval(f'FarmOps.hasText("module_{module.id}")'), f"CORE-021 title text of module {module.id}")
    for j in range(len(module.tabs)):
        tab = module.tabs[j + 1]
        total_tabs += 1
        check(lua.eval(f'FarmOps.hasText("tab_{module.id}_{tab.id}")'), f"CORE-021 title text of tab {module.id}/{tab.id}")
        result = inspect(module.id, tab.id)
        errs = list(result.errors.values())
        probs = list(result.problems.values())
        # covers ANIM-001, CAL-002, FLD-002, MACH-001, PROD-001, STOR-001, WORK-002 (every tab of a module builds; the
        # language loop below builds them in every language)
        check(not errs, f"CORE-027 tab {module.id}/{tab.id} builds without errors", " | ".join(errs)[:400])
        check(not probs, f"CORE-028 tab {module.id}/{tab.id} view model", " | ".join(probs)[:400])
        if SHOTS:
            import preview_screen
            lua.execute("""
                local s = FOScreen.instance
                if s.rows[1] ~= nil and s.itemList ~= nil then s.itemList:setSelectedItem(1, 1) end
                s:updateTopBar()
            """)
            preview_screen.shoot(lua, lua.eval("FOScreen.instance"), ROOT / "previews" / "shots" / f"{module.id}_{tab.id}.png")
print(f"{len(mods)} modules, {total_tabs} tabs built")

# every tab once more in each other language (FarmOps's own language setting): a translated text that string.format
# can't take breaks the tab there
translated = 0
for lang, values in LANGUAGE_FILES.items():
    if lang == "en" or all(values.get(k) == v for k, v in lua_texts.items()):
        continue
    translated += 1
    g.FO_TEST_LANGUAGE = lua_table(values)
    lua.execute("FarmOps.languageTexts = FO_TEST_LANGUAGE")
    broken = []
    for i in range(len(mods)):
        module = mods[i + 1]
        for j in range(len(module.tabs)):
            tab = module.tabs[j + 1]
            result = inspect(module.id, tab.id)
            errs = list(result.errors.values())
            if errs:
                broken.append(f"{module.id}/{tab.id}: {errs[0][:160]}")
    lua.execute("FarmOps.languageTexts = nil")
    check(not broken, f"CORE-132 every tab builds in {lang}", " | ".join(broken[:4]))
print(f"tabs built in {translated} more languages")

# ---------------------------------------------------------------------------------------------------------------------
# HUD, alerts, notifications, history, settings, shared data
# ---------------------------------------------------------------------------------------------------------------------

before = len(lua.eval("errors"))
lua.execute("FOScreen.instance:close()")
lua.execute("g_time = g_time + 5000; FOHud.update(2000); rendered = {}; FOHud.draw()")
rendered = list(lua.eval("rendered").values())
check(len(rendered) > 3, "CORE-140 HUD draws", str(rendered[:6]))
check(any("Field 2" in str(t) for t in rendered), "CORE-144 HUD shows the field under the player", str(rendered[:12]))

alerts = lua.eval("FOData.getAlerts()")
check(len(alerts) > 0, "alerts exist")
lua.execute("FONotify.timer = 0; FONotify.update(1); g_time = g_time + 20000; FOData.invalidate()")
check(len(lua.eval("FONotify.list")) > 0, "CORE-160 notifications collected")

lua.execute("""
    FOHistory.sampleFields()
    fieldDefs[3].fruit = BARLEY.index; fieldDefs[3].growth = 1; fieldDefs[3].ground = FieldGroundType.SOWN
    g_time = g_time + 10000; FOData.invalidate()
    FOHistory.sampleFields()
    FOHistory.save()
    FOHistory.load()
""")
check(len(lua.eval("FOHistory.getFieldEvents(3)")) > 0, "FLD-071, CORE-212 field history records a sowing and survives save/load")
check(len(lua.eval("FOHistory.activity")) > 0, "CORE-213 activity log")

lua.execute("""
    FOSettings.set("theme", "night"); FOSettings.set("hudScale", 1.25); FOSettings.save()
    FarmOps.settings = nil; FOSettings.load()
""")
check(lua.eval('FarmOps.settings.theme') == "night", "SET-004 settings survive save/load")
check(abs(lua.eval('FarmOps.settings.hudScale') - 1.25) < 0.001, "SET-004 number settings survive save/load")
lua.execute('FOSettings.set("theme", "violet")')

lua.execute("""
    FOShared.request({kind = "plan", fieldId = 3, year = 2, crop = "BARLEY"})
    FOShared.request({kind = "plan", fieldId = 7, year = 2, crop = "WHEAT"})
    FOShared.request({kind = "task", op = "add", text = "Fix the fence", author = "Player One"})
    FOShared.save(); FOShared.load()
""")
check(lua.eval('FOShared.getPlannedCrop(3, 2)') == "BARLEY", "PLAN-005, CORE-181 plan saved and loaded")
check(lua.eval('FOShared.getPlannedCrop(7, 2)') is None, "PLAN-003, CORE-193 a farm can't plan a field it doesn't own")
check(len(lua.eval("FOShared.getTasks(1)")) == 1, "CORE-181 task board saved and loaded")

# generic kinds: put / list / delete, typed values, limits, save and load
lua.execute("""
    FOShared.registerKind("testNote", {max = 2, validate = function(record, data) return data.text ~= "bad" end})
    FOShared.put("testNote", nil, {text = "007", amount = 12.5, done = false})
    FOShared.put("testNote", nil, {text = "bad"})
    FOShared.put("testNote", "x", {text = "second"})
    FOShared.put("testNote", nil, {text = "third, over the limit"})
    FOShared.save(); FOShared.load()
""")
notes = lua.eval("FOShared.list('testNote')")
check(len(notes) == 2, "CORE-189 generic kind: limit and validation", str(len(notes)))
first = notes[1]
check(first.text == "007" and first.amount == 12.5 and first.done is False, "CORE-190 generic kind: typed values survive save/load",
      f"{first.text!r} {first.amount!r} {first.done!r}")
lua.execute("FOShared.remove('testNote', 'x')")
check(len(lua.eval("FOShared.list('testNote')")) == 1, "CORE-188 generic kind: delete")

# network: a client sends a change, the server checks and broadcasts; a joining player gets everything
lua.execute("""
    g_currentMission.missionDynamicInfo.isMultiplayer = true
    streamReset()
    local e = FOSharedEvent.new({kind = "task", op = "add", farmId = 1, text = "From a client"})
    e:writeStream(1, {})
    local r = FOSharedEvent.emptyNew()
    broadcasted = {}
    r:readStream(1, {getIsServer = function() return false end, userId = 1})
    streamReset()
    local s = FOSyncEvent.new(FOShared.allRecords())
    s:writeStream(1, {})
    local c = FOSyncEvent.emptyNew()
    c:readStream(1, {getIsServer = function() return true end})
""")
check(len(lua.eval("broadcasted")) == 1, "CORE-186 the server broadcasts an allowed change")
check(len(lua.eval("FOShared.getTasks(1)")) == 2, "CORE-187 a joining player gets the full farm data")
lua.execute("""
    streamReset()
    local e = FOSharedEvent.new({kind = "task", op = "add", farmId = 1, text = "Sneaky"})
    e:writeStream(1, {})
    local r = FOSharedEvent.emptyNew()
    broadcasted = {}
    refusedBack = {}
    r:readStream(1, {getIsServer = function() return false end, userId = 2,
                     sendEvent = function(_, ev) refusedBack[#refusedBack + 1] = ev end})
    -- the sender's game gets it back marked refused: it changes nothing and tells the player
    tasksBefore = #FOShared.getTasks(1)
    refusedTold = 0
    local told = FOShared.onRefused
    FOShared.onRefused = function(rec) refusedTold = refusedTold + 1 end
    if refusedBack[1] ~= nil then
        streamReset()
        refusedBack[1]:writeStream(1, {})
        local back = FOSharedEvent.emptyNew()
        back:readStream(1, {getIsServer = function() return true end})
    end
    FOShared.onRefused = told
""")
check(len(lua.eval("broadcasted")) == 0, "CORE-192 the server refuses changes to another farm and tells no other player")
check(len(lua.eval("refusedBack")) == 1 and str(lua.eval("refusedBack[1].record.refused")) == "true",
      "CORE-192 a refused change goes back to its sender, marked refused")
check(lua.eval("refusedTold") == 1 and lua.eval("#FOShared.getTasks(1)") == lua.eval("tasksBefore"),
      "CORE-192 the sender's game changes nothing and tells the player")
lua.execute("g_currentMission.missionDynamicInfo.isMultiplayer = false")

# server logs: append, daily sampler, save / load, a client fetching its farm's entries (and not another farm's)
lua.execute("""
    FOServerLog.register("testLog", {max = 3})
    for i = 1, 5 do FOServerLog.append("testLog", 1, {amount = i * 10, note = "a;b=c%d"}) end
    FOServerLog.addDailySampler("testDaily", function(farmId) return {farm = farmId} end)
    FOServerLog.lastDay = nil
    FOServerLog.update(1)
    FOServerLog.save(); FOServerLog.load()
""")
entries = lua.eval("FOServerLog.get('testLog', 1)")
check(len(entries) == 3 and entries[1].amount == 30 and entries[3].note == "a;b=c%d", "CORE-201 server log keeps the newest entries, escapes text",
      f"{len(entries)}")
check(len(lua.eval("FOServerLog.get('testDaily', 1)")) == 1 and len(lua.eval("FOServerLog.get('testDaily', 2)")) == 1,
      "CORE-202 daily sampler runs once for every farm")
lua.execute("""
    streamReset()
    local q = FOLogRequestEvent.new("testLog", 1, 3)
    q:writeStream(1, {})
    local r = FOLogRequestEvent.emptyNew()
    sentBack = {}
    r:readStream(1, {getIsServer = function() return false end, userId = 2, sendEvent = function(_, e) sentBack[#sentBack + 1] = e end})
    deniedCount = #sentBack
    streamReset()
    q:writeStream(1, {})
    r = FOLogRequestEvent.emptyNew()
    r:readStream(1, {getIsServer = function() return false end, userId = 1, sendEvent = function(_, e) sentBack[#sentBack + 1] = e end})
    streamReset()
    sentBack[1]:writeStream(1, {})
    local d = FOLogDataEvent.emptyNew()
    d:readStream(1, {getIsServer = function() return true end})
    gotEntries = #d.entries
""")
check(lua.eval("deniedCount") == 0, "CORE-203 server log: another farm's player gets nothing")
check(lua.eval("gotEntries") == 2, "CORE-203 server log: own farm's newer entries come over the network", str(lua.eval("gotEntries")))

# a tab added from another file, a module's own setting, notifications saved
lua.execute("""
    FarmOps.addTab("fields", {id = "testTab", build = function() return {rows = {}} end}, "list")
    FarmOps.addTab("laterModule", {id = "early", build = function() return {rows = {}} end})
    FarmOps.registerModule({id = "laterModule", tabs = {{id = "first", build = function() return {rows = {}} end}}})
    laterTabs = #FarmOps.getModule("laterModule").tabs
    FarmOps.moduleById.laterModule = nil
    FOSettings.register({key = "testSetting", kind = "bool", default = true, group = "fields"})
    FONotify.list = {{key = "k1", severity = 2, title = "Saved note", text = "t", read = false, stamp = FarmOps.now()}}
    FONotify.save(); FONotify.load()
""")
fields_tabs = lua.eval("FarmOps.getModule('fields').tabs")
check(fields_tabs[2].id == "testTab", "addTab puts a tab behind the named one")
check(lua.eval("laterTabs") == 2, "addTab before the module registers")
check(lua.eval("FOSettings.get('testSetting')") is True, "SET-092 a registered setting has its default")
check(len(lua.eval("FONotify.list")) == 1 and lua.eval("FONotify.list[1].title") == "Saved note", "CORE-165 notifications survive save/load")
lua.execute("table.remove(FarmOps.getModule('fields').tabs, 2)")

# repair / repaint only at a workshop unless the setting allows anywhere
at_ws = lua.eval("""(function()
    FOData.invalidate()
    local at, away
    for _, e in ipairs(FOFleet.getAll()) do
        if e.vehicle.rootNode.x == 20 and e.vehicle.rootNode.z == 40 then at = e.vehicle end
        if e.vehicle.rootNode.x == -450 then away = e.vehicle end
    end
    FarmOps.settings.serviceAnywhere = false
    local a = FOFleet.canService(at)
    local b = FOFleet.canService(away)
    FarmOps.settings.serviceAnywhere = true
    local c = FOFleet.canService(away)
    FarmOps.settings.serviceAnywhere = false
    return tostring(a) .. "," .. tostring(b) .. "," .. tostring(c)
end)()""")
check(at_ws == "true,false,true", "MACH-071, SET-061 repair only at a workshop unless allowed anywhere", at_ws)

# more checks of single modules: tests/checks/<module>.py, run here with this file's globals (lua, check, inspect,
# lua_table, g, ROOT, ...); one file per module so module authors don't edit this file at the same time
for path in sorted((ROOT / "tests" / "checks").glob("*.py")):
    exec(compile(path.read_text(encoding="utf-8"), str(path), "exec"), globals())

lua.execute("FOMain:consoleInfo()")
lua.execute("for _, l in ipairs(modListeners) do l:deleteMap() end")
after = list(lua.eval("errors").values())[before:]
check(not after, "no errors in HUD / alerts / history / shared / console", " | ".join(after)[:400])

missing = sorted(lua.eval("missingTexts").keys())
check(not missing, "CORE-131 every text key asked for at run time exists", ", ".join(missing[:40]))


print()
if failures:
    print(f"{len(failures)} FAILED")
    sys.exit(1)
print("ALL OK")
