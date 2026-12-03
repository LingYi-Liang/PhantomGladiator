"""Prepare a cumulative Lua hotfix manifest locally. Publishing is a separate git operation.

python -I tools/release/hotfix.py REPO STABLE_ZIP COMMIT NEXT_REV NOTES_JSON name.lua [...]
NOTES_JSON contains nonempty zh and en arrays for this revision. Files named in earlier
revisions are carried forward from COMMIT. To revert a file, commit the intended contents.
"""
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile

SCRIPTS = "Mods/PhantomGladiator/Scripts/"
FEED = Path("release/safe/hotfix.json")
LANGS = ("zh", "en")
MAX_FILE = 4 * 1024 * 1024


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def validate_name(name):
    if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_-]{0,127}\.lua", name) or name.lower() == "config.lua":
        raise ValueError(f"Unsupported hotfix file: {name!r}")
    return name


def validate_notes(notes):
    for lang in LANGS:
        lines = notes.get(lang) if isinstance(notes, dict) else None
        if not isinstance(lines, list) or not 1<=len(lines)<=100 or not all(isinstance(s, str) and s.strip() and len(s.encode("utf-16-le"))<=4000 and
                not any(ord(c) < 32 for c in s) for s in lines):
            raise ValueError(f"Expected nonempty {lang} hotfix notes")
    return {lang: notes[lang] for lang in LANGS}


def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root)


def sha(data):
    return hashlib.sha256(data).hexdigest()


@contextmanager
def publish_lock(target):
    # Concurrent CLI runs share a kernel lock; a crashed process releases it automatically.
    key=sha(os.path.normcase(str(target.resolve())).encode("utf-8"))
    with (Path(tempfile.gettempdir())/("pg-hotfix-"+key+".lock")).open("a+b") as lock:
        if os.name=="nt":
            import msvcrt
            if not lock.tell():
                lock.write(b"0")
                lock.flush()
            lock.seek(0)
            msvcrt.locking(lock.fileno(),msvcrt.LK_NBLCK,1)
        else:
            import fcntl
            fcntl.flock(lock,fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def load_feed(root):
    path = root / FEED
    if not path.is_file():
        return None
    feed = read_json(path)
    if feed["schema"] != 1 or not re.fullmatch(r"\d+\.\d+\.\d+", feed["baseVersion"]):
        raise ValueError("Invalid hotfix base or schema")
    history = feed["history"]
    if [row["revision"] for row in history] != list(range(1, len(history)+1)) or feed["revision"] != len(history):
        raise ValueError("Incomplete hotfix history")
    for row in history:
        validate_notes(row["notes"])
    expected = {lang: [s for row in history for s in row["notes"][lang]] for lang in LANGS}
    if feed["notes"] != expected:
        raise ValueError("Hotfix history differs from the cumulative notes")
    return feed


def prepare(root, archive, ref, revision, notes, names):
    notes = validate_notes(notes)
    latest = read_json(root / "release/safe/latest.json")
    base = latest["version"]
    with archive.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != latest["sha256"]:
            raise ValueError("The factory ZIP does not match the current stable release")
    previous = load_feed(root)
    history, carried = [], {}
    if previous and previous["baseVersion"] == base:
        history = list(previous["history"])
        carried = {validate_name(f["name"]): f for f in previous["files"]}
    elif previous and previous["revision"]:
        # Retire an older feed only after its complete notes reached the full release.
        published = read_json(root / "release/safe/versions.json")["versions"]
        if not any(all(line in entry["notes"][lang] for lang in LANGS for line in rollup(previous, lang))
                   for entry in published if version_key(entry["version"]) > version_key(previous["baseVersion"])):
            raise ValueError("The previous hotfix series is missing from the stable release notes")
    if revision != len(history)+1 or revision>2147483647:
        raise ValueError(f"Expected revision {len(history)+1}")
    if not names:
        raise ValueError("No scripts specified")
    chosen = {validate_name(n) for n in names}
    commit = git(root, "rev-parse", "--verify", "--end-of-options", ref+"^{commit}").decode().strip()
    entries = []
    with ZipFile(archive) as package:
        prefix = f"PhantomGladiator-{base}/app/"
        info = json.loads(package.read(prefix+"version.json"))
        if info.get("modBuild") != "v"+base or info.get("appVersion") != base or info.get("channel") == "nexus" or info.get("hotfixSchema")!=1:
            raise ValueError("Expected a hotfix-capable GitHub stable package")
        index=json.loads(package.read(prefix+"hotfix-base.json"))
        for name in sorted(chosen | carried.keys()):
            factory = package.read(prefix+"payload/mod/PhantomGladiator/Scripts/"+name)
            if index.get(name)!=sha(factory):
                raise ValueError(f"Factory index does not match {name}")
            body = git(root, "show", f"{commit}:{SCRIPTS}{name}")
            if name not in chosen and sha(body)!=carried[name]["sha256"]:
                raise ValueError(f"Previously released script changed: review and explicitly include {name}")
            if not 0 < len(body) <= MAX_FILE or "\0" in body.decode("utf-8"):
                raise ValueError(f"Invalid script: {name}")
            if name == "main.lua" and f'local BUILD = "v{base}"' not in body.decode("utf-8").splitlines():
                raise ValueError("Hotfix cannot change the stable build label")
            entries.append({"name": name, "baseSha256": sha(factory), "sha256": sha(body), "size": len(body)})
    if sum(f["size"] for f in entries) > 32 * 1024 * 1024:
        raise ValueError("Cumulative hotfix exceeds 32 MiB")
    history.append({"revision": revision, "commit": commit, "notes": notes})
    manifest = {"schema": 1, "baseVersion": base, "revision": revision, "commit": commit, "files": entries,
                "history": history, "notes": {lang: [s for row in history for s in row["notes"][lang]] for lang in LANGS}}
    validate_notes(manifest["notes"])
    data = (json.dumps(manifest, ensure_ascii=False, indent=2)+"\n").encode("utf-8")
    if len(data) > 128 * 1024:
        raise ValueError("Manifest exceeds 128 KiB; publish a full version")
    target = root / FEED
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=target.parent, suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        with publish_lock(target):
            if previous != load_feed(root):
                raise ValueError("Hotfix manifest changed during preparation")
            os.replace(tmp, target)
    finally:
        Path(tmp).unlink(missing_ok=True)
    return manifest


def version_key(version):
    return tuple(map(int, version.split(".")))


def rollup(feed, lang):
    label = "热更新" if lang == "zh" else "Hotfix"
    return [f"{label} {feed['baseVersion']} #{row['revision']} · {line}" for row in feed["history"] for line in row["notes"][lang]]


def include_in_release(root, previous_version, next_version, notes):
    feed = load_feed(root)
    if not feed or not feed["revision"] or feed["baseVersion"] != previous_version:
        return False
    if version_key(next_version) <= version_key(previous_version):
        raise ValueError("Full release version must advance")
    # A release checkout can have a different ancestry (the project promotes from a beta worktree).
    # A three-way merge proves the hotfix delta is already present while allowing unrelated later changes.
    for f in feed["files"]:
        name = validate_name(f["name"])
        path = SCRIPTS+name
        current_bytes = (root / path).read_bytes()
        current = current_bytes.replace(b"\r\n",b"\n")
        if sha(current_bytes)==f["sha256"] or sha(current)==f["sha256"]:
            continue
        patch = git(root, "show", feed["commit"]+":"+path)
        if sha(patch) != f["sha256"]:
            raise ValueError(f"Hotfix blob mismatch: {name}")
        crlf = lambda data: data.replace(b"\r\n", b"\n")
        if current == crlf(patch):
            continue
        original = crlf(git(root, "show", "v"+previous_version+":"+path))
        # Later verified descendants may legitimately evolve the same lines. A checkout which
        # simply restored the original unpatched file is still rejected.
        if current != original and subprocess.run(["git","merge-base","--is-ancestor",feed["commit"],"HEAD"],
                                                   cwd=root).returncode == 0 and current == crlf(git(root,"show","HEAD:"+path)):
            continue
        if original == crlf(patch):
            raise ValueError(f"Check that the hotfix rollback for {name} is included in the release")
        with tempfile.TemporaryDirectory() as td:
            inputs = [Path(td)/f for f in ("current","original","hotfix")]
            for target,data in zip(inputs,(current,original,crlf(patch))):
                target.write_bytes(data)
            check = subprocess.run(["git","merge-file","-p",*map(str,inputs)],capture_output=True)
        if check.returncode or check.stdout != current:
            raise ValueError(f"Reconcile and verify the released hotfix for {name} before building the full update")
    for lang in LANGS:
        lines = notes[lang]
        for line in rollup(feed, lang):
            if line not in lines:
                lines.append(line)
    return True


def verify_full_package(root, version):
    feed=load_feed(root)
    if not feed or not feed["revision"] or version_key(version)<=version_key(feed["baseVersion"]):
        return
    entries=json.loads((root/"panel/prototype/changelog.js").read_text(encoding="utf-8").split("window.PG_CHANGELOG = ",1)[1].strip().removesuffix(";"))
    earlier=[row for row in entries if version_key(row["version"])<version_key(version)]
    previous=max((row["version"] for row in earlier),key=version_key,default=None)
    if previous!=feed["baseVersion"]:
        return
    current=next((row["notes"] for row in entries if row["version"]==version),None)
    if current is None:
        raise ValueError("Generate full release notes with changelog.py first")
    assembled={lang:list(lines) for lang,lines in current.items()}
    include_in_release(root,previous,version,assembled)
    if assembled!=current:
        raise ValueError("Full release notes are missing published hotfixes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root",type=Path)
    parser.add_argument("archive",type=Path)
    parser.add_argument("commit")
    parser.add_argument("revision",type=int)
    parser.add_argument("notes",type=Path)
    parser.add_argument("files",nargs="+")
    args=parser.parse_args()
    made=prepare(args.root,args.archive,args.commit,args.revision,read_json(args.notes),args.files)
    print("Prepared",made["baseVersion"],"hotfix",made["revision"],"with",len(made["files"]),"files")
