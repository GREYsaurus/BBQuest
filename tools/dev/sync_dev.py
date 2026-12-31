"""Development copy of BB's Tour Guide in the test PC's AddOns folder, with the play recorder (tools/dev/PlayLog.lua).

DEVELOPMENT ONLY. Releases zip up the BBQuest folder alone; the recorder lives here in tools/dev and is added only to
the installed copy this script makes: BBQuest is mirrored to the AddOns folder, then PlayLog.lua goes to
BBQuest/Dev/ there and that copy's TOC gets one more line. The repository's BBQuest folder is never changed.

  python tools/dev/sync_dev.py "<AddOns folder>"

The folder must be given: there is no default, so a copy never lands in this PC's own game folder by accident.

Use this instead of a plain robocopy while testing: a plain mirror removes the recorder again (it is not in BBQuest).
In game: /bbq record on | off | clear | status. Read it with tools/dev/playlog.py.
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
