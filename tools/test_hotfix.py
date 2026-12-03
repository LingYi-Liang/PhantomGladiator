"""Exercise the shipped Windows transaction engine on separate payload and game roots, with an offline feed."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="pg-script-hotfix-") as tmp:
    folder = Path(tmp)
    exe = folder / "HotfixTest.exe"
    subprocess.run([r"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe", "/nologo", "/utf8output", "/codepage:65001",
                    "/r:System.Web.Extensions.dll", "/out:" + str(exe), str(ROOT / "desktop/Hotfix.cs"),
                    str(ROOT / "tools/test_hotfix.cs")], check=True)
    subprocess.run([str(exe), str(folder)], check=True, timeout=60)
