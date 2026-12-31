"""copies BBQuest plus the play recorder to a test PC. dev only, use this instead of robocopy, that removes the recorder
python tools/dev/sync_dev.py "<AddOns folder>"     no default, so it never lands in my own game folder by accident
"""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def main():
    if len(sys.argv) != 2:
        sys.exit("give the AddOns folder to copy to (see the top of this file)")
    addons = Path(sys.argv[1])
    if not addons.is_dir():
        sys.exit(f"{addons} is not available")
    dest = addons / "BBQuest"
    rc = subprocess.call(["robocopy", str(ROOT / "BBQuest"), str(dest), "/MIR", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"])
    if rc >= 8:
        sys.exit(f"robocopy failed ({rc})")
    (dest / "Dev").mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "tools" / "dev" / "PlayLog.lua", dest / "Dev" / "PlayLog.lua")
    toc = dest / "BBQuest.toc"
    text = toc.read_text(encoding="utf-8")
    if "Dev\\PlayLog.lua" not in text:
        toc.write_text(text.rstrip("\r\n") + "\nDev\\PlayLog.lua\n", encoding="utf-8")
    print(f"synced to {dest} with the play recorder (development copy)")


if __name__ == "__main__":
    main()
