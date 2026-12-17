"""BB Quest offline test runner.

Runs BB Quest's pure-Lua core modules (BBQuest/Core) in Lua 5.1 (lupa.lua51) - the game's Lua version - and the test files in
tests/lua/*.lua. Each test file gets a fresh Lua state with the addon namespace loaded the way the game loads it
(`local ADDON, NS = ...`). No game client is involved: these tests check logic, not in-game behaviour.

  python tests/run.py            all test files
  python tests/run.py planner    only files whose name contains "planner"
  python tests/run.py --compile  also syntax-check every .lua file of the addon (static validation)

Requires: pip install lupa   (lupa >= 2.0, which ships Lua 5.1 as lupa.lua51)
"""
import sys
import time
from pathlib import Path

try:
    import lupa.lua51 as lupa
except ImportError:  # pragma: no cover
    sys.exit("lupa with Lua 5.1 is required: pip install lupa")

ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT / "BBQuest"
TESTS = ROOT / "tests" / "lua"

CORE = ["Schema", "Util", "Model", "Geo", "Progress", "Eligibility", "Objectives", "Cluster", "Together", "Cues", "Score", "Planner",
        "Summary", "Store", "QuestieSource", "Suggest", "Upcoming", "DungeonRun", "ClassRun", "LevelZones", "Leveling", "DropRates", "Leftovers",
        "Snapshot"]


def new_state(raw_bytes=False):
    # raw_bytes: strings cross the Python/Lua boundary byte for byte (latin-1), needed when binary data (QuestieDB's
    # compressed CBOR) passes through Python; Lua itself still sees the files' UTF-8 bytes unchanged
    enc = "latin-1" if raw_bytes else "UTF-8"
    lua = lupa.LuaRuntime(unpack_returned_tuples=True, encoding=enc)
    g = lua.globals()
    g.ROOT = str(ROOT).replace("\\", "/")

    def load_file(path, *args):
        src = Path(path).read_bytes().decode(enc if raw_bytes else "utf-8")
        fn = lua.eval("function(src, name) local f, err = loadstring(src, '@' .. name); if not f then error(err, 0) end return f end")(src, Path(path).name)
        return fn(*args)

    g.py_load = load_file
    lua.execute("""
      NS = {}
      function LoadAddonFile(rel) return py_load(ROOT .. '/BBQuest/' .. rel, 'BBQuest', NS) end
      function LoadTestFile(rel) return py_load(ROOT .. '/tests/lua/' .. rel) end
      -- BB Quest's own data as the game has it: maps, travel, timers, zone crossings (BBQuest/Data)
      function LoadAllData()
        for _, f in ipairs({ 'Data/Maps.lua', 'Data/Travel.lua', 'Data/Timers.lua', 'Data/ZoneTransitions.lua' }) do LoadAddonFile(f) end
      end
      -- the data the game builds: the installed QuestieDB's records (loaded offline, files marked "needs: QuestieDB")
      -- with BB Quest's own data; built once per test file
      function LiveData()
        if not LIVE_DATA then
          LoadAllData()
          LIVE_DATA = NS.BBQ.QuestieSource.Build(LibQuestieDB, BBQuestQuestData, { version = QDB_INFO and QDB_INFO.version })
        end
        return LIVE_DATA
      end
    """)
    for name in CORE:
        g.LoadAddonFile(f"Core/{name}.lua")
    g.LoadAddonFile("Data/ForeverOverrides.lua")
    g.LoadTestFile("harness.lua")
    return lua, g


def compile_all():
    lua = lupa.LuaRuntime()
    check = lua.eval("function(src, name) local f, err = loadstring(src, '@' .. name); return err end")
    files = sorted(list(ADDON.rglob("*.lua")) + list(TESTS.glob("*.lua")))
    bad = []
    for f in files:
        err = check(f.read_text(encoding="utf-8", errors="replace"), str(f.relative_to(ROOT)))
        if err:
            bad.append(err)
    print(f"static: {len(files)} Lua files compiled with Lua 5.1, {len(bad)} syntax errors")
    for e in bad:
        print("  ", e)
    return not bad


def main(argv):
    filt = [a for a in argv if not a.startswith("--")]
    ok = True
    if "--compile" in argv:
        ok = compile_all() and ok
    files = sorted(p for p in TESTS.glob("test_*.lua") if not filt or any(f in p.name for f in filt))
    total = failed = 0
    for path in files:
        # test files that read real quest data need the installed QuestieDB (first line: "-- needs: QuestieDB")
        live = "questiedb" in path.name or "needs: QuestieDB" in path.read_text(encoding="utf-8").split("\n", 1)[0]
        lua, g = new_state(raw_bytes=live)
        t0 = time.perf_counter()
        if live:
            import questiedb_env
            qdir = questiedb_env.find_questiedb()
            if not qdir:
                print(f"[skip] {path.name}: no installed QuestieDB found (set BBQ_QUESTIEDB to its folder)")
                continue
            try:
                info = questiedb_env.install(lua, qdir)
            except Exception as e:
                print(f"[FAIL] {path.name}: QuestieDB did not load offline: {e}")
                failed += 1
                total += 1
                continue
            g.QDB_INFO = lua.table_from(info)
            print(f"       QuestieDB {info['version']} loaded offline ({info['files']} files, "
                  f"{(time.perf_counter() - t0):.1f} s)")
        try:
            g.LoadTestFile(path.name)
        except Exception as e:  # a file that fails to load counts as one failure
            print(f"[FAIL] {path.name}: {e}")
            failed += 1
            total += 1
            continue
        res = g.H.results
        n = len(res)
        for i in range(1, n + 1):
            r = res[i]
            total += 1
            if r.ok:
                print(f"[ ok ] {path.stem} :: {r.name}")
            else:
                failed += 1
                print(f"[FAIL] {path.stem} :: {r.name}\n       {r.err}")
        for i in range(1, len(g.H.notes) + 1):
            print(f"       note: {g.H.notes[i]}")
        print(f"       ({(time.perf_counter() - t0) * 1000:.0f} ms)")
    print(f"\n{total - failed} passed, {failed} failed, {total} total")
    return 0 if (failed == 0 and ok) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
