"""Builds FS25_FarmAssist.zip from the shipped files only (forward-slash paths, modDesc at the root) and checks every
entry against the source by SHA-256, plus GIANTS' limits (at most 128 files, every Lua file at most 0.5 MB, only game
file types, no pcall).

Usage: python tools/build_zip.py [out.zip]        (default dist/FS25_FarmAssist.zip; an existing file is replaced)
Run tools/make_gui.py, tools/make_l10n.py and the offline tests first.
"""
import hashlib
import pathlib
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

project = pathlib.Path(__file__).resolve().parent.parent
out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else project / "dist" / "FS25_FarmAssist.zip"

files = ["modDesc.xml", "icon_FarmAssist.dds", "gui/FarmAssistScreen.xml", "gui/farmAssist_ui.dds"]
files += sorted(p.relative_to(project).as_posix() for p in (project / "scripts").rglob("*.lua"))
files += sorted(p.relative_to(project).as_posix() for p in (project / "translations").glob("*.xml"))

# every script modDesc loads must be in the zip, and nothing else under scripts/
moddesc = ET.parse(project / "modDesc.xml").getroot()
listed = [e.get("filename") for e in moddesc.iter("sourceFile")]
missing = [f for f in listed if f not in files]
extra = [f for f in files if f.startswith("scripts/") and f not in listed]
if missing or extra:
    sys.exit(f"modDesc and scripts/ differ: missing {missing}, not listed {extra}")

ALLOWED = (".xml", ".lua", ".dds")
for name in files:
    assert name.endswith(ALLOWED), name
    if name.endswith(".lua"):
        src = (project / name).read_text(encoding="utf-8")
        if re.search(r"\b(pcall|xpcall)\s*\(", src):
            sys.exit(f"{name} uses pcall / xpcall (ModHub refuses it)")

out.parent.mkdir(parents=True, exist_ok=True)
if out.exists():
    out.unlink()
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
    for name in files:
        zf.write(project / name, name)

with zipfile.ZipFile(out) as zf:
    names = zf.namelist()
    assert names == files, (names, files)
    for name in files:
        assert "\\" not in name
        if hashlib.sha256(zf.read(name)).digest() != hashlib.sha256((project / name).read_bytes()).digest():
            sys.exit(f"mismatch: {name}")
        if name.endswith(".lua"):
            assert len(zf.read(name)) <= 512 * 1024, f"{name} is over 0.5 MB"
    assert len(files) <= 128, f"{len(files)} files (GIANTS allows 128)"

print(f"{out} {out.stat().st_size:,} B, {len(files)} files, all match the source")
print("sha256", hashlib.sha256(out.read_bytes()).hexdigest())
