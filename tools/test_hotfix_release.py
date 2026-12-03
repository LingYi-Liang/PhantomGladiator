"""A user who skips every hotfix gets the same fixes and their notes in the next full package."""
import hashlib
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

ROOT=Path(__file__).resolve().parents[1]
TOOL=runpy.run_path(str(ROOT/"tools/release/hotfix.py"))
BASE="0.40.29"


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory();self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.git("init","-q")
        self.git("config","user.name","Fixture");self.git("config","user.email","fixture@example.invalid")
        self.git("config","core.autocrlf","false")
        self.scripts=self.root/TOOL["SCRIPTS"];self.scripts.mkdir(parents=True)
        self.safe=self.root/"release/safe";self.safe.mkdir(parents=True)
        self.zip=self.root/"factory.zip"
        base=b"return 1\r\n"
        with ZipFile(self.zip,"w") as z:
            prefix="PhantomGladiator-"+BASE+"/app/"
            z.writestr(prefix+"version.json",json.dumps({"appVersion":BASE,"modBuild":"v"+BASE,"hotfixSchema":1}))
            index={}
            for name in ("first.lua","second.lua"):
                (self.scripts/name).write_bytes(base.replace(b"\r\n",b"\n"))
                z.writestr(prefix+"payload/mod/PhantomGladiator/Scripts/"+name,base)
                index[name]=hashlib.sha256(base).hexdigest()
            z.writestr(prefix+"hotfix-base.json",json.dumps(index))
        (self.safe/"latest.json").write_text(json.dumps({"version":BASE,"sha256":hashlib.sha256(self.zip.read_bytes()).hexdigest()}))
        self.ui=self.root/"panel/prototype";self.ui.mkdir(parents=True)
        (self.ui/"changelog.js").write_text("window.PG_CHANGELOG = "+json.dumps([{"version":BASE,"notes":{"zh":["原版"],"en":["Base"]}}])+";",encoding="utf8")
        self.commit();self.git("tag","v"+BASE)

    def git(self,*args):
        return subprocess.check_output(["git",*args],cwd=self.root).decode().strip()

    def commit(self):
        self.git("add","Mods","panel");self.git("commit","-qm","fixture")
        return self.git("rev-parse","HEAD")

    def issue(self,rev,*names):
        return TOOL["prepare"](self.root,self.zip,"HEAD",rev,{"zh":[f"修复 {rev}"],"en":[f"Fix {rev}"]},names)

    def test_cumulative_and_rollup(self):
        (self.scripts/"first.lua").write_bytes(b"return 2\n");self.commit()
        one=self.issue(1,"first.lua")
        self.assertNotEqual(one["files"][0]["baseSha256"],one["files"][0]["sha256"])
        (self.scripts/"second.lua").write_bytes(b"return 3\n");self.commit()
        two=self.issue(2,"second.lua")
        self.assertEqual(two["files"][0],one["files"][0]);self.assertEqual(two["notes"]["en"],["Fix 1","Fix 2"])
        for row in two["files"]:
            raw=subprocess.check_output(["git","show",two["commit"]+":"+TOOL["SCRIPTS"]+row["name"]],cwd=self.root)
            self.assertEqual(hashlib.sha256(raw).hexdigest(),row["sha256"])
        next_version="0.40.30"
        notes=self.root/"notes.json"
        notes.write_text(json.dumps({"zh":["更新","问题修复","完整包修复"],"en":["Update","Fixes","Full package fix"]}),encoding="utf8")
        cmd=[sys.executable,"-I",str(ROOT/"tools/release/changelog.py"),str(self.root),next_version,"2026-12-03",str(notes)]
        for _ in range(2):subprocess.run(cmd,check=True,stdout=subprocess.DEVNULL)
        for lang in ("zh","en"):
            final=json.loads(notes.read_text(encoding="utf8"))[lang]
            for line in TOOL["rollup"](two,lang):
                self.assertEqual(final.count(line),1)
                self.assertEqual((self.root/"github-notes.md").read_text(encoding="utf8").count(line),1)
        TOOL["verify_full_package"](self.root,next_version)
        (self.scripts/"first.lua").write_bytes(b"return 1\r\n")
        with self.assertRaises(ValueError):TOOL["verify_full_package"](self.root,next_version)

    def test_failure_leaves_feed_intact(self):
        (self.scripts/"first.lua").write_bytes(b"return 2\n");self.commit();self.issue(1,"first.lua")
        prior=(self.safe/"hotfix.json").read_bytes()
        (self.scripts/"first.lua").write_bytes(b"return 1\n");self.commit()
        for revision,files in ((2,["second.lua"]),(3,["first.lua"]),(2,["config.lua"]),(2,["../first.lua"]),(2,["new.lua"])):
            with self.assertRaises((ValueError,KeyError)):self.issue(revision,*files)
            self.assertEqual(prior,(self.safe/"hotfix.json").read_bytes())
        restored=self.issue(2,"first.lua")
        self.assertEqual(len(restored["history"]),2)
        self.assertEqual(restored["files"][0]["sha256"],hashlib.sha256(b"return 1\n").hexdigest())


if __name__=="__main__":
    unittest.main()
