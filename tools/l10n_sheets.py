"""Translation sheets for FarmOps's languages besides English and German.

  python tools/l10n_sheets.py export <dir> [lang]  one sheet per text file: <dir>/<area>.tsv with lines
                                                    "number TAB key TAB English", and <dir>/_desc.txt (the English
                                                    mod description); with a language only the lines it lacks or has
                                                    from an older English, plus _desc_current.txt (its description)
  python tools/l10n_sheets.py import <lang> <dir>  reads <dir>/<area>.tsv with lines "number TAB translation" and
                                                    <dir>/_desc.txt, checks them, writes tools/l10n/i18n/<lang>/<area>.py
                                                    and tools/l10n/desc/<lang>.txt; a sheet adds to what was
                                                    imported before; exit 1 while any text lacks a translation
                                                    of today's English
  python tools/l10n_sheets.py apply <file>         single texts: lines "lang TAB key TAB text" (checked the same way)
  python tools/l10n_sheets.py status               per language: texts missing, from an older English, same as English

The numbers count the translatable texts of an area in the order of tools/l10n/<area>.py; texts without letters and
FIXED keys (language names, the brand) are not on the sheets, they stay as in English. tools/make_l10n.py reads the
imported files; a translation keeps the English it was made from, so `status` shows which ones need a new translation
after the English changed.
"""
import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
L10N = ROOT / "tools" / "l10n"
I18N = L10N / "i18n"
DESC = L10N / "desc"
# every language of the game besides en / de, in the order of modDesc's descriptions
LANGS = ["fr", "fc", "es", "ea", "it", "pt", "br", "nl", "pl", "cz", "hu", "ro", "tr", "ru", "uk", "da", "fi", "no",
         "sv", "jp", "kr", "cs", "ct", "id", "vi"]
FIXED_PREFIXES = ("set_lang_", "input_")
FIXED_KEYS = {"ui_brand"}
# besides every "Changelog ..." line of the English description, which stays English (ModHub)
DESC_MUST = ["https://github.com/DTM-Mods/FS25_FarmOps", "Alt+C"]

# Lua 5.1 string.format: a placeholder (no space flag: the texts never use one) and anything string.format would
# take as one, a "% " followed by a conversion letter included ("80 % e..." in a formatted text breaks it)
SPEC = re.compile(r"%(?:%|[-+#0]*\d*(?:\.\d+)?[cdEefgGiouXxqs])")
ANY_SPEC = re.compile(r"%(?:%|[-+ #0]*\d*(?:\.\d+)?[aAcdEefgGiouXxqs])")


def placeholder_problem(english, text):
    """None when `text` can replace `english` in FarmOps.text(key, ...), else what is wrong."""
    want = SPEC.findall(english)
    if want:
        have = ANY_SPEC.findall(text)
        if have != want:
            return f"placeholders {have} but the English has {want} (same ones, same order; a percent sign is %%)"
    else:
        have = SPEC.findall(text)
        if have:
            return f"placeholders {have} but the English has none"
    return None


def load_module(path):
    spec = importlib.util.spec_from_file_location("l10n_" + path.parent.name + "_" + path.stem, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def areas():
    """{area: {key: English}} in file order"""
    out = {}
    for path in sorted(L10N.glob("*.py")):
        if path.name.startswith("_"):
            continue
        texts = load_module(path).TEXTS
        out[path.stem] = {k: (v if isinstance(v, str) else v[0]) for k, v in texts.items()}
    return out


def translatable(key, english):
    if key in FIXED_KEYS or key.startswith(FIXED_PREFIXES):
        return False
    return re.search(r"[^\W\d_]", SPEC.sub("", english)) is not None


def sheet(texts):
    """[(number, key, English)] of the texts to translate"""
    keys = [k for k, e in texts.items() if translatable(k, e)]
    return [(i + 1, k, texts[k]) for i, k in enumerate(keys)]


def english_description():
    return (DESC / "en.txt").read_text(encoding="utf-8").strip("\n")


def existing(lang, area):
    """{key: (translation, English it was made from)} already imported for one area"""
    path = I18N / lang / f"{area}.py"
    return load_module(path).TEXTS if path.exists() else {}


def export(out, lang=None):
    """all sheets, or (with lang) only the lines that language lacks or has from an older English"""
    out.mkdir(parents=True, exist_ok=True)
    total = files = 0
    for area, texts in areas().items():
        rows = sheet(texts)
        if lang is not None:
            have = existing(lang, area)
            rows = [(n, k, e) for n, k, e in rows if k not in have or have[k][1] != e]
        if not rows:
            continue
        total += len(rows)
        files += 1
        lines = [f"{n}\t{k}\t{e}" for n, k, e in rows]
        (out / f"{area}.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    (out / "_desc.txt").write_text(english_description() + "\n", encoding="utf-8", newline="\n")
    if lang is not None and (DESC / f"{lang}.txt").exists():
        (out / "_desc_current.txt").write_text((DESC / f"{lang}.txt").read_text(encoding="utf-8"), encoding="utf-8",
                                               newline="\n")
    print(f"{total} texts on {files} sheets in {out}, plus _desc.txt")


def quote(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def edge(english, text):
    """the translation with the English's leading / trailing spaces (they join texts in the code)"""
    lead = english[:len(english) - len(english.lstrip())]
    trail = english[len(english.rstrip()):]
    return lead + text.strip() + trail


LINE = re.compile(r"^\s*(\d+)[\t ]+(.*?)\s*$")


def import_area(lang, area, texts, path, report):
    """the area's translations after reading its sheet (if there is one) over what was imported before"""
    rows = sheet(texts)
    by_number = {n: (k, e) for n, k, e in rows}
    current = {k for _, k, _ in rows}
    got = {k: v for k, v in existing(lang, area).items() if k in current}
    read, errors, warnings = 0, [], []
    seen = set()
    lines = path.read_text(encoding="utf-8-sig").splitlines() if path.exists() else []
    for i, raw in enumerate(lines, 1):
        if raw.strip() == "":
            continue
        m = LINE.match(raw)
        if m is None:
            errors.append(f"{path.name}:{i}: not 'number TAB translation': {raw[:80]!r}")
            continue
        n, text = int(m.group(1)), m.group(2)
        if n not in by_number:
            errors.append(f"{path.name}:{i}: no text number {n} on this sheet (1..{len(rows)})")
            continue
        key, english = by_number[n]
        if key in seen:
            errors.append(f"{path.name}:{i}: number {n} ({key}) twice")
            continue
        seen.add(key)
        copied = re.match(re.escape(key) + r"[\t ]+", text)
        if copied:  # the key copied along
            text = text[copied.end():].strip()
            if text == english.strip():
                errors.append(f"{path.name}:{i}: {key}: this is the English line of the sheet, not a translation")
                continue
        if text == "":
            errors.append(f"{path.name}:{i}: {key}: empty")
            continue
        if "\t" in text:
            errors.append(f"{path.name}:{i}: {key}: a TAB inside the text")
            continue
        problem = placeholder_problem(english, text)
        if problem:
            errors.append(f"{path.name}:{i}: {key}: {problem}: {text!r}")
            continue
        if len(english) <= 24 and len(text) > max(2 * len(english), len(english) + 12):
            warnings.append(f"{path.name}:{i}: {key}: long for a short label ({len(english)} -> {len(text)} chars): {text!r}")
        got[key] = (edge(english, text), english)
        read += 1
    if errors and any("English line of the sheet" in e for e in errors):
        return {}, errors, warnings  # an English sheet given as translations: write nothing for this area
    missing = [f"{n} {k}" for n, k, e in rows if k not in got or got[k][1] != e]
    if missing:
        errors.append(f"{area}.tsv: {len(missing)} of {len(rows)} texts have no translation of today's English: "
                      + ", ".join(missing[:12]) + (" ..." if len(missing) > 12 else ""))
    report.append(f"{area}: {len(rows) - len(missing)}/{len(rows)}" + (f" ({read} from the sheet)" if lines else ""))
    ordered = {k: got[k] for _, k, _ in rows if k in got}
    return ordered, errors, warnings


def write_area(lang, area, got):
    folder = I18N / lang
    folder.mkdir(parents=True, exist_ok=True)
    lines = [f"# GENERATED by tools/l10n_sheets.py import ({lang}): the texts of tools/l10n/{area}.py.",
             "# key: (translation, the English it was made from). Fix a text here or import a new sheet.",
             "TEXTS = {"]
    for key, (text, english) in got.items():
        lines.append(f"    {quote(key)}: ({quote(text)}, {quote(english)}),")
    lines.append("}")
    path, text = folder / f"{area}.py", "\n".join(lines) + "\n"
    if path.exists() and path.read_text(encoding="utf-8").replace("\r\n", "\n") == text:
        return  # unchanged: keep the file as it is (line endings included)
    path.write_text(text, encoding="utf-8", newline="\n")


def import_desc(lang, path):
    """(text or None, errors); no file keeps the description imported before"""
    errors = []
    if not path.exists():
        if (DESC / f"{lang}.txt").exists():
            return None, []
        return None, [f"{path.name}: missing"]
    text = path.read_text(encoding="utf-8-sig").replace("\r\n", "\n").strip("\n")
    english = english_description()
    if text == english:
        return None, [f"{path.name}: this is the English description, not a translation"]
    must = [line for line in english.splitlines() if line.startswith("Changelog ")] + DESC_MUST
    for item in must:
        if item not in text:
            errors.append(f"{path.name}: must contain {item!r} unchanged")
    if "]]>" in text or "<![CDATA[" in text:
        errors.append(f"{path.name}: no CDATA markers")
    en_items = sum(1 for line in english.splitlines() if line.startswith("- "))
    items = sum(1 for line in text.splitlines() if line.startswith("- "))
    if items != en_items:
        errors.append(f"{path.name}: {items} lines start with '- ', the English has {en_items}")
    return text, errors


def do_import(lang, src):
    if lang not in LANGS:
        sys.exit(f"unknown language {lang!r}: one of {', '.join(LANGS)}")
    all_errors, all_warnings, report = [], [], []
    for area, texts in areas().items():
        got, errors, warnings = import_area(lang, area, texts, src / f"{area}.tsv", report)
        all_errors += errors
        all_warnings += warnings
        if got:
            write_area(lang, area, got)
    desc, errors = import_desc(lang, src / "_desc.txt")
    all_errors += errors
    if desc is not None and not errors:
        DESC.mkdir(exist_ok=True)
        (DESC / f"{lang}.txt").write_text(desc + "\n", encoding="utf-8", newline="\n")
        report.append("description: ok")
    print(f"{lang}: " + ", ".join(report))
    for w in all_warnings:
        print("WARNING", w)
    for e in all_errors:
        print("ERROR", e)
    print(f"{lang}: {len(all_errors)} errors, {len(all_warnings)} warnings")
    return 1 if all_errors else 0


def load_language(lang):
    """{key: (translation, English it was made from)} of an imported language"""
    out = {}
    for path in sorted((I18N / lang).glob("*.py")):
        out.update(load_module(path).TEXTS)
    return out


def apply(path):
    """single texts from a file of lines "lang TAB key TAB text": checked like an import, the English they are made
    from is today's"""
    current, area_of = {}, {}
    for area, texts in areas().items():
        for key, english in texts.items():
            current[key] = english
            area_of[key] = area
    changes, errors = {}, []
    for i, raw in enumerate(Path(path).read_text(encoding="utf-8-sig").splitlines(), 1):
        if raw.strip() == "":
            continue
        parts = raw.split("\t")
        if len(parts) != 3:
            errors.append(f"line {i}: not 'lang TAB key TAB text': {raw[:80]!r}")
            continue
        lang, key, text = parts[0].strip(), parts[1].strip(), parts[2].strip()
        if lang not in LANGS:
            errors.append(f"line {i}: unknown language {lang!r}")
        elif key not in current:
            errors.append(f"line {i}: no text key {key!r} in tools/l10n/*.py")
        elif text == "":
            errors.append(f"line {i}: {lang} {key}: empty")
        elif placeholder_problem(current[key], text):
            errors.append(f"line {i}: {lang} {key}: {placeholder_problem(current[key], text)}: {text!r}")
        else:
            changes.setdefault((lang, area_of[key]), {})[key] = edge(current[key], text)
    if errors:
        for e in errors:
            print("ERROR", e)
        print(f"{len(errors)} errors, nothing written")
        return 1
    all_areas = areas()
    for (lang, area), new in sorted(changes.items()):
        path_area = I18N / lang / f"{area}.py"
        have = load_module(path_area).TEXTS if path_area.exists() else {}
        merged = dict(have)
        for key, text in new.items():
            merged[key] = (text, current[key])
        order = [k for k in all_areas[area] if k in merged]
        write_area(lang, area, {k: merged[k] for k in order})
        print(f"{lang} {area}: {len(new)} texts set")
    return 0


def status():
    current = {}
    for texts in areas().values():
        current.update({k: e for k, e in texts.items() if translatable(k, e)})
    for lang in LANGS:
        done = load_language(lang)
        missing = [k for k in current if k not in done]
        stale = [k for k in current if k in done and done[k][1] != current[k]]
        same = [k for k in current if k in done and done[k][0].strip() == current[k].strip()]
        path = DESC / f"{lang}.txt"
        changelogs = [line for line in english_description().splitlines() if line.startswith("Changelog ")]
        if not path.exists():
            desc = "NO desc"
        elif all(c in path.read_text(encoding="utf-8") for c in changelogs):
            desc = "desc ok"
        else:
            desc = "desc OLD (a changelog of the English is missing)"
        print(f"{lang}: {len(done)} texts, {len(missing)} missing, {len(stale)} from an older English, "
              f"{len(same)} same as English, {desc}")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):  # a Windows console is not UTF-8: warnings quote any script
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if len(sys.argv) >= 3 and sys.argv[1] == "export":
        export(Path(sys.argv[2]), sys.argv[3] if len(sys.argv) >= 4 else None)
    elif len(sys.argv) >= 4 and sys.argv[1] == "import":
        sys.exit(do_import(sys.argv[2], Path(sys.argv[3])))
    elif len(sys.argv) >= 3 and sys.argv[1] == "apply":
        sys.exit(apply(sys.argv[2]))
    elif len(sys.argv) >= 2 and sys.argv[1] == "status":
        status()
    else:
        sys.exit(__doc__)
