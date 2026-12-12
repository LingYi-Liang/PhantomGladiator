"""Updates replace the app's files in place (desktop/AppUpdate.cs), tested for real on Windows: a test exe built
from the same AppSwap code renames itself and a DLL it has loaded while running, copies the new version in,
starts the new exe and exits; the new exe cleans up. A swap that fails halfway puts the old files back.

usage: python -I tools/test_app_update.py
"""
import pathlib, shutil, subprocess, sys, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[1]
CSC = pathlib.Path(r"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe")
SYSTEM_DLL = pathlib.Path(r"C:\Windows\System32\version.dll")  # any small native DLL stands in for WebView2Loader.dll


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def version(folder, exe, name, extra):
    folder.mkdir(parents=True)
    shutil.copy2(exe, folder / "PhantomGladiator.exe")
    shutil.copy2(SYSTEM_DLL, folder / "Fake.dll")
    for image in ("PhantomGladiator.exe", "Fake.dll"):
        with (folder / image).open("ab") as stream:
            stream.write(name.encode())  # valid PE images with distinct versions
    write(folder / "app" / "version.txt", name)
    write(folder / "app" / "python" / "lib.txt", name)
    for rel, text in extra.items():
        write(folder / rel, text)


def run(installed, new, report):
    subprocess.run([str(installed / "PhantomGladiator.exe"), "--swap", str(new), str(report)], check=False)
    for _ in range(300):
        if report.exists():
            time.sleep(0.2)
            return report.read_text(encoding="utf-8")
        time.sleep(0.1)
    raise AssertionError("no report from the test exe")


def main():
    work = pathlib.Path(tempfile.mkdtemp(prefix="pg-update-"))
    try:
        exe = work / "AppUpdateTest.exe"
        subprocess.run([str(CSC), "/nologo", "/target:exe", "/platform:x64", "/utf8output", "/codepage:65001", f"/out:{exe}",
                        str(ROOT / "tools" / "AppUpdateTest.cs"), str(ROOT / "desktop" / "AppUpdate.cs")], check=True)

        # A normal update replaces the loaded exe and DLL, then cleans only its own completed backup.
        installed, new = work / "installed", work / "new"
        version(installed, exe, "A", {"licenses/old.txt": "A", "my-notes.txt": "mine",
                                     "PhantomGladiator.exe.old": "user backup", "notes.old/notes.txt": "mine"})
        incomplete = ".pg-app-swap-0123456789abcdef0123456789abcdef"
        write(installed / incomplete / "previous.txt", "recoverable")
        version(new, exe, "B", {"licenses/new.txt": "B"})
        foreign = installed / ".pg-app-update-22222222222222222222222222222222"
        write(foreign / "owner", "unrelated installation")
        write(foreign / "before" / "keep.txt", "mine")
        report = run(installed, new, work / "report-ok.txt")
        lines = report.splitlines()
        assert lines[0] == "ok", report
        assert "version=B" in lines and "app/python/lib.txt" in lines and "licenses/new.txt" in lines, report
        assert "licenses/old.txt" not in lines, "a folder is replaced as a whole"
        assert "my-notes.txt" in lines, "files the new version does not bring are kept"
        assert (installed / "PhantomGladiator.exe.old").read_text(encoding="utf-8") == "user backup"
        assert (installed / "notes.old" / "notes.txt").read_text(encoding="utf-8") == "mine"
        assert {p.name for p in installed.glob(".pg-app-swap-*")} == {incomplete}, "only the completed backup is removed"
        assert (installed / "app" / "python" / "lib.txt").read_text(encoding="utf-8") == "B"
        assert (foreign / "before" / "keep.txt").read_text() == "mine"
        print("PASS update in place: running exe and loaded DLL replaced, old files cleaned up by the new exe")

        # A swap that fails halfway (the last entry is held open, so it cannot be set aside) restores everything.
        installed, new = work / "installed2", work / "new2"
        version(installed, exe, "A", {"licenses/old.txt": "A", "zz_locked.txt": "A"})
        version(new, exe, "B", {"licenses/new.txt": "B", "zz_locked.txt": "B"})
        with open(installed / "zz_locked.txt", "r", encoding="utf-8"):
            report = run(installed, new, work / "report-failed.txt")
        lines = report.splitlines()
        assert lines[0].startswith("failed: "), report
        assert "version=A" in lines and "licenses/old.txt" in lines and "Fake.dll" in lines and "PhantomGladiator.exe" in lines, report
        assert not any(line.startswith(".pg-app-swap-") or line.endswith(".old") for line in lines)
        assert "licenses/new.txt" not in lines, report
        assert (installed / "zz_locked.txt").read_text(encoding="utf-8") == "A"
        print("PASS failed swap: the old version is restored, nothing new or set aside is left")
        # Terminate the updater process after durable preparation, in the directory rename gap,
        # after swapping dependencies, and just after installing the complete new executable.
        for i, (phase, expected) in enumerate((
            ("prepared", "A"), ("installed Fake.dll", "A"), ("saved app", "A"),
            ("installed app", "A"), ("installed licenses", "A"), ("installed PhantomGladiator.exe", "B"),
        )):
            active, incoming = work / f"active-{i}", work / f"incoming-{i}"
            version(active, exe, "A", {"licenses/old.txt": "A", "local.txt": "mine"})
            version(incoming, exe, "B", {"licenses/new.txt": "B", "extra.txt": "new"})
            entry = active / "PhantomGladiator.exe"
            cut = subprocess.run([str(entry), "--interrupt", str(incoming), phase], timeout=30)
            assert cut.returncode not in (0, 4), (phase, cut.returncode)
            assert entry.is_file(), "the desktop entry disappeared at " + phase
            report_path = work / f"restart-{i}.txt"
            subprocess.run([str(entry), "--recover", str(report_path)], check=True, timeout=30)
            assert (active / "app" / "version.txt").read_text() == expected, phase
            assert (active / "app" / "python" / "lib.txt").read_text() == expected, phase
            assert (active / "local.txt").read_text() == "mine"
            assert (active / "extra.txt").exists() == (expected == "B")
            assert (active / "licenses" / ("new.txt" if expected == "B" else "old.txt")).read_text() == expected
            assert entry.read_bytes().endswith(expected.encode()), phase
            assert (active / "Fake.dll").read_bytes().endswith(expected.encode()), phase
            assert not list(active.glob(".pg-app-update-*")), phase
            print(f"PASS force-stop at {phase}: original shortcut starts complete version {expected}")

        active, incoming = work / "conflict", work / "incoming-conflict"
        version(active, exe, "A", {}); version(incoming, exe, "B", {})
        entry = active / "PhantomGladiator.exe"
        subprocess.run([str(entry), "--interrupt", str(incoming), "saved app"], check=False, timeout=30)
        write(active / "app" / "external.txt", "other tool")
        report_path = work / "conflict.txt"
        blocked = subprocess.run([str(entry), "--recover", str(report_path)], timeout=30)
        assert blocked.returncode == 2 and (active / "app" / "external.txt").read_text() == "other tool"
        backup = next(active.glob(".pg-app-update-*/before/app/version.txt"))
        assert backup.read_text() == "A" and report_path.read_text().startswith("blocked:")
        (active / "app").rename(work / "external-app")
        subprocess.run([str(entry), "--recover", str(report_path)], check=True, timeout=30)
        assert (active / "app" / "version.txt").read_text() == "A"
        print("PASS recovery retains changed external data and the verified old installation")
    finally:
        for _ in range(20):
            try:
                shutil.rmtree(work)
                break
            except OSError:
                time.sleep(0.5)
    print("app_update: PASS")


if __name__ == "__main__":
    sys.exit(main())
