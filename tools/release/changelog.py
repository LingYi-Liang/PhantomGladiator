"""Writes panel/prototype/changelog.js: every released version's notes (newest first): what the file
already lists, plus the version being released now.

usage: python -I tools/release/changelog.py <repo> <new version> <new date, ISO 8601 with offset> <notes.json>
notes.json: {"zh": [...], "en": [...]}; historical language notices may also be included.
"""
import json
import pathlib
import re
import runpy
import sys

LANGS = ["zh", "en", "ja", "fr", "de", "es"]
REQUIRED_LANGS = {"zh", "en"}


def validate_notes(notes):
    assert REQUIRED_LANGS <= set(notes) <= set(LANGS), sorted(notes)
    assert all(isinstance(lines, list) and lines and all(isinstance(line, str) and line.strip() for line in lines) for lines in notes.values())


def main():
    root, version, date, notes_path = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]

    path = root / "panel/prototype/changelog.js"
    listed = json.loads(re.search(r"window\.PG_CHANGELOG = (\[.*\]);", path.read_text(encoding="utf-8"), re.S).group(1))
    entries = {e["version"]: e for e in listed}
    assert len(entries) == len(listed), "a version is listed twice"
    for e in listed:
        validate_notes(e["notes"])

    new = json.loads(pathlib.Path(notes_path).read_text(encoding="utf-8"))
    validate_notes(new)
    previous = max((v for v in entries if tuple(map(int,v.split("."))) < tuple(map(int,version.split(".")))),
                   key=lambda v:tuple(map(int,v.split("."))), default=None)
    hotfix = runpy.run_path(str(pathlib.Path(__file__).with_name("hotfix.py")))
    if hotfix["include_in_release"](root,previous,version,new):
        # The package history, release manifest and GitHub release body share the same full notes.
        notes_file=pathlib.Path(notes_path)
        notes_file.write_text(json.dumps(new,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        markdown=[]
        for lang,headings in (("zh",{"新增内容","对战调整","问题修复"}),("en",{"What's new","What’s new","Combat adjustments","Fixes"})):
            title,*lines=new[lang]
            markdown.extend(["## "+title,""])
            for line in lines:
                if line in headings:
                    markdown.extend(["","### "+line,""])
                else:
                    markdown.append("- "+line)
            markdown.append("")
        notes_file.with_name("github-notes.md").write_text("\n".join(markdown),encoding="utf-8")
    entries[version] = {"version": version, "date": date, "notes": {k: new[k] for k in LANGS if k in new}}

    def key(v):
        return tuple(int(p) for p in v.split("."))

    ordered = sorted(entries.values(), key=lambda e: key(e["version"]), reverse=True)
    body = ",\n".join("  " + json.dumps(e, ensure_ascii=False) for e in ordered)
    text = ("// Release history for the update dialog: maintained in Chinese and English; historical translations are retained,\n"
            "// newest first. Each entry is the notes release/latest.json published for that version; a release adds its own.\n"
            "window.PG_CHANGELOG = [\n" + body + "\n];\n")
    path.write_text(text, encoding="utf-8", newline="\n")
    print("changelog:", ", ".join(e["version"] for e in ordered))


if __name__ == "__main__":
    main()
