"""Plan a route again offline from a problem report's quest state line (Core/Snapshot.lua: "BBQ1|...").

DEVELOPMENT ONLY, offline, with the installed QuestieDB (as the real-data tests load it). Paste the whole report into
a file, or give the line itself:

  python tools/dev/replay.py report.txt          the report (or any text holding the line) in a file
  python tools/dev/replay.py -                   read it from stdin
  python tools/dev/replay.py report.txt --steps 40 --why 1712

Prints the character, the first steps of the route, and for --why <id> the quest's state and reason. The quest log's
objective lines carry only counts (no text): they are matched to the data's objectives in order, which is how the
game lists them for nearly every quest.

Requires: pip install lupa
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests"))

import run  # noqa: E402  (the test runner: a Lua 5.1 state with BB Quest's core loaded)
import questiedb_env  # noqa: E402


def main(argv):
    if not argv:
        print(__doc__)
        return 2
    src = argv[0]
    if src == "-":
        text = sys.stdin.read()
    elif Path(src).exists():
        text = Path(src).read_text(encoding="utf-8")
    else:
        text = src
    steps, why = 30, None
    if "--steps" in argv:
        steps = int(argv[argv.index("--steps") + 1])
    if "--why" in argv:
        why = int(argv[argv.index("--why") + 1])
    lua, g = run.new_state(raw_bytes=True)
    qdir = questiedb_env.find_questiedb()
    if not qdir:
        print("no installed QuestieDB found (set BBQ_QUESTIEDB to its folder)")
        return 1
    info = questiedb_env.install(lua, qdir)
    g.QDB_INFO = lua.table_from(info)
    lua.execute((Path(__file__).with_name("Replay.lua")).read_text(encoding="utf-8"))
    out = g.Replay(text, steps, why)
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
