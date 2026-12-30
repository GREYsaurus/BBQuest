"""Read the play recorder's lines (tools/dev/PlayLog.lua) from your WoW saved variables and summarize them.

DEVELOPMENT ONLY, offline. Reads WTF/Account/**/SavedVariables/BBQuest.lua of each character that has recorded.

  python tools/dev/playlog.py                 every character with a recording
  python tools/dev/playlog.py <name>          only characters whose folder contains <name>
  python tools/dev/playlog.py --wtf <folder>  another WTF folder

Requires: pip install lupa
"""
import math
import sys
from collections import Counter
from pathlib import Path

import lupa.lua51 as lupa

ROOT = Path(__file__).resolve().parents[2]
WTF = Path(r"E:\Blizzard Games\World of Warcraft\_forever_\WTF")
IDLE = 300  # seconds: a longer gap between two lines is standing still (no place lines while you don't move)
# Cities, for recordings from before the resting lines (Z): standing still in one counts as away
CITIES = {"Orgrimmar", "Thunder Bluff", "Undercity", "Stormwind City", "Ironforge", "Darnassus"}


def lua_state():
    lua = lupa.LuaRuntime(unpack_returned_tuples=True, encoding="utf-8")
    lua.execute((ROOT / "BBQuest" / "Data" / "Maps.lua").read_text(encoding="utf-8"))
    return lua


def to_py(v):
    if lupa.lua_type(v) == "table":
        keys = list(v.keys())
        # a recorded line is a list that may have blanks (nil fields); a table keyed by map ids is not
        if keys and all(isinstance(k, int) for k in keys) and min(keys) >= 1 and max(keys) <= 2 * len(keys) + 16:
            return [to_py(v[i]) if i in keys else None for i in range(1, max(keys) + 1)]
        return {k: to_py(v[k]) for k in keys}
    return v


def world(maps, m, x, y):
    r = (maps.get(m) or {}).get("rect")
    if not r or x is None or y is None:
        return None
    r = list(r)
    return maps[m].get("continent"), r[2] - y / 100 * (r[2] - r[0]), r[3] - x / 100 * (r[3] - r[1])


def show_settings(entries, saved):
    """The settings lines (G): the first in full, then only what changed. Recordings from before G lines: this
    character's own settings as saved now (preset, scope and the others it keeps for itself)."""
    gs = [e for e in entries if e[1] == "G" and e[2]]
    if not gs:
        if saved:
            print("settings (saved now; recorded before settings lines): "
                  + "; ".join(f"{k}={v}" for k, v in sorted(saved.items()) if not isinstance(v, (dict, list))))
        return
    def parse(t):
        return dict(p.split("=", 1) for p in t.split(";") if "=" in p)
    prev = parse(gs[0][2])
    print("settings: " + "; ".join(f"{k}={v}" for k, v in prev.items()))
    t0 = entries[0][0]
    for e in gs[1:]:
        cur = parse(e[2])
        diff = [f"{k} {prev.get(k)} -> {cur.get(k)}" for k in sorted(set(prev) | set(cur)) if prev.get(k) != cur.get(k)]
        if diff:
            print(f"  changed at +{(e[0] - t0) / 60:.0f} min: " + ", ".join(diff))
        prev = cur


def saved_settings(lua, sv, db):
    """The settings this character runs with as saved now: the account's (BBQuestDB.completionist.settings, in the
    account's SavedVariables folder) with the character's own (BBQuestCharDB.completionist.settings) on top."""
    out = {}
    account = sv.parents[3] / "SavedVariables" / "BBQuest.lua"  # Account/<account>/<realm>/<character>/SavedVariables
    if account.exists():
        g = lua.globals()
        g.BBQuestDB = None
        lua.execute(account.read_text(encoding="utf-8", errors="replace"))
        a = g.BBQuestDB and g.BBQuestDB["completionist"]
        if a and a["settings"]:
            out.update(to_py(a["settings"]) or {})
    c = db["completionist"]
    if c and c["settings"]:
        own = to_py(c["settings"]) or {}
        inc = {**(out.get("include") or {}), **(own.pop("include", None) or {})}
        out.update(own)
        out["include"] = inc
    if isinstance(out.get("include"), dict):
        out["include"] = ",".join(sorted(k for k, v in out["include"].items() if v))
    return out or None


def still_split(entries, maps):
    """Gaps over IDLE inside a session (no logout or login between): in a town (resting, Z 1; before Z lines, a
    capital city's map) it is away from the keyboard; elsewhere, waiting (for a spawn), which counts as play.
    Returns (active seconds, [(start, seconds) waiting], [(start, seconds) away])."""
    active, waiting, away = 0, [], []
    resting, place = None, None
    for a, b in zip(entries, entries[1:]):
        if a[1] == "Z":
            resting = a[2] == 1
        elif a[1] == "P":
            place = a[2]
        elif a[1] == "S":
            resting = None
        g = b[0] - a[0]
        if g <= 0:
            continue
        if g <= IDLE:
            active += g
            continue
        if a[1] == "E" or b[1] == "S":
            continue  # logged out (or the game stopped) in between
        town = resting if resting is not None else (maps.get(place) or {}).get("name") in CITIES
        if town:
            away.append((a[0], g))
        else:
            waiting.append((a[0], g))
            active += g
    return active, waiting, away


def summarize(name, entries, maps, mapname, saved=None):
    print(f"\n=== {name}: {len(entries)} lines")
    if not entries:
        return
    # active time: long stretches standing still in town do not count; outside town they are waiting and do
    active, waiting, away = still_split(entries, maps)
    hours = active / 3600 or 1e-9
    starts = [e for e in entries if e[1] == "S"]
    first, lastS = starts[0] if starts else None, starts[-1] if starts else None
    if first:
        print(f"version {first[2]} -> {lastS[2]}; level {first[3]}; preset {first[6]}, scope {first[7]}; race {first[8]} class {first[9]} {first[10]}")
    show_settings(entries, saved)
    levels = [e for e in entries if e[1] == "L"]
    print(f"played (active) {active / 3600:.2f} h over {len(starts)} sessions; levels gained {len(levels)}"
          + (f" (to {levels[-1][2]})" if levels else ""))
    if waiting:
        print(f"  waiting outside town (still over {IDLE // 60} min, likely for a spawn; counted as play): "
              f"{sum(g for _, g in waiting) / 60:.0f} min in {len(waiting)} stretches, longest {max(g for _, g in waiting) / 60:.0f} min")
    if away:
        print(f"  away in town (still over {IDLE // 60} min; not counted): {sum(g for _, g in away) / 60:.0f} min in {len(away)} stretches")
    qxp = sum((e[3] or 0) for e in entries if e[1] == "T")
    oxp = sum((e[2] or 0) for e in entries if e[1] == "K")
    tot = qxp + oxp or 1
    print(f"experience: quests {qxp} ({100 * qxp / tot:.0f}%), other (kills, exploring, rested) {oxp} ({100 * oxp / tot:.0f}%); "
          f"{(qxp + oxp) / hours:.0f} xp/h, quests alone {qxp / hours:.0f} xp/h")
    # level times
    prev = entries[0][0]
    for e in levels:
        print(f"  level {e[2]} after {(e[0] - prev) / 60:.0f} min (wall clock)")
        prev = e[0]
    # walking
    walked, flown = 0.0, 0
    last, lastT = None, 0
    for e in entries:
        if e[1] != "P":
            continue
        w = world(maps, e[2], e[3], e[4])
        if last and w and last[0] == w[0] and e[5] != 1 and e[0] - lastT <= IDLE:
            walked += math.hypot(w[1] - last[1], w[2] - last[2])
        if e[5] == 1:
            flown += 1
        last, lastT = w, e[0]
    print(f"walked (straight lines between places, flights left out) {walked:.0f} yd, {walked / (active / 60 or 1):.0f} yd per active minute")
    # route adherence
    # recordings made before the recorder marked follow-ups (3): an accept within 15 s of a turn-in counts as one
    lastT = None
    accepts = []
    for e in entries:
        if e[1] == "T":
            lastT = e[0]
        elif e[1] == "A":
            where = e[3]
            if where == 0 and lastT is not None and e[0] - lastT <= 15:
                where = 3
            accepts.append((e[2], where))
    acc = Counter(w for _, w in accepts)
    tin = Counter(e[5] for e in entries if e[1] == "T")
    def share(c):
        n = sum(c.values()) or 1
        follow = f", {c[3]} follow-ups at a turn-in" if c.get(3) else ""
        return (f"{c.get(1, 0)} step 1, {c.get(2, 0)} later in the route{follow}, {c.get(0, 0)} not in it "
                f"({100 * c.get(0, 0) / n:.0f}% off-route)")
    print(f"accepted: {share(acc)}")
    print(f"turned in: {share(tin)}")
    off = [i for i, w in accepts if w == 0]
    if off:
        print(f"  off-route accepts: {', '.join(str(i) for i in off[:40])}")
    ab = [e[2] for e in entries if e[1] == "X"]
    print(f"abandoned: {len(ab)}" + (f" ({', '.join(str(i) for i in ab[:30])})" if ab else ""))
    deaths = [e for e in entries if e[1] == "D"]
    print(f"deaths: {len(deaths)}" + (": " + "; ".join(f"{mapname(e[2])} {e[3]},{e[4]}" for e in deaths[:15]) if deaths else ""))
    # steps: time on each first step until it changed
    steps = []
    rs = [i for i, e in enumerate(entries) if e[1] == "R"]
    for a, b in zip(rs, rs[1:] + [len(entries) - 1]):
        e, t = entries[a], entries[b][0] - entries[a][0]
        if 0 < t <= 3 * 3600:
            steps.append((t, e))
    kinds = Counter()
    for t, e in steps:
        kinds[e[2]] += t
    print("time on step 1 by kind: " + ", ".join(f"{k} {v / 60:.0f} min" for k, v in kinds.most_common()))
    print("longest steps (minutes, kind, quests, estimated yards, place):")
    for t, e in sorted(steps, key=lambda s: -s[0])[:12]:
        print(f"  {t / 60:5.1f}  {e[2]:8} {e[3]:24} {e[4]:>6} yd  {mapname(e[5]) if e[5] else ''} {e[6] or ''},{e[7] or ''}")
    # fighting
    kills = [e for e in entries if e[1] == "k"]
    fight, since = 0, None
    for e in entries:
        if e[1] == "C" and e[2] == 1:
            since = e[0]
        elif e[1] == "C" and e[2] == 0 and since is not None:
            if e[0] - since <= IDLE:
                fight += e[0] - since
            since = None
    kxp = sum((e[3] or 0) for e in kills if len(e) > 3 and isinstance(e[3], (int, float)))
    print(f"kills: {len(kills)} ({len(kills) / hours:.0f} an hour), {kxp / max(len(kills), 1):.0f} xp a kill, {kxp / hours:.0f} kill xp/h; "
          f"in combat {fight / 60:.0f} min ({100 * fight / (active or 1):.0f}% of active time)")
    top = Counter(e[2] for e in kills).most_common(8)
    if top:
        print("  most killed: " + ", ".join(f"{k} x{v}" for k, v in top))
    pl = [e for e in entries if e[1] == "P" and len(e) > 6]
    if pl:
        mounted = sum(1 for e in pl if e[6] == 1)
        speeds = [e[7] for e in pl if len(e) > 7 and e[7] and e[5] != 1]
        print(f"places: {len(pl)}, mounted in {100 * mounted / len(pl):.0f}%"
              + (f", moving speed {sorted(speeds)[len(speeds) // 2]} yd/s (median)" if speeds else ""))
    hs = [e for e in entries if e[1] == "H"]
    if hs:
        print(f"hearthstone used {len(hs)} times: " + "; ".join(f"{mapname(e[2])} {e[3]},{e[4]}" for e in hs[:10]))
    offered = {e[2] for e in entries if e[1] == "Q"}
    taken = {e[2] for e in entries if e[1] == "A"}
    left = sorted(offered - taken)
    if offered:
        print(f"quests offered {len(offered)}, left without accepting {len(left)}" + (f": {', '.join(map(str, left[:30]))}" if left else ""))
    objs = [e for e in entries if e[1] == "O"]
    if objs:
        print(f"objective progress: {len(objs)} counts up over {len({e[2] for e in objs})} quests")
    # real map sizes against Data/Maps.lua (world yards of the corners)
    for e in entries:
        if e[1] != "M" or len(e) < 11 or e[7] is None:
            continue
        r = (maps.get(e[2]) or {}).get("rect")
        real = (e[7], e[8], e[9], e[10])
        if not r:
            print(f"map {e[2]} {e[3]}: no rect in Data/Maps.lua; real corners {real}")
            continue
        r = list(r)
        ours = (r[2], r[3], r[0], r[1])  # top left (map 0,0) then bottom right (100,100), as Geo.World reads them
        diff = max(abs(a - b) for a, b in zip(ours, real))
        if diff > 2:
            print(f"map {e[2]} {e[3]}: Data/Maps.lua corners {ours} differ from the game's {real} by up to {diff:.0f} yd")
    slow = [e for e in entries if e[1] == "W"]
    if slow:
        print(f"slow updates (>= 20 ms in one stretch): {len(slow)}, worst {max(e[3] for e in slow)} ms ({Counter(e[2] for e in slow).most_common(3)})")
    errs = [e for e in entries if e[1] == "!"]
    if errs:
        print(f"errors: {len(errs)}")
        for e in errs[:10]:
            print(f"  [{e[2]}] {e[3]}")


def main():
    args = sys.argv[1:]
    wtf = WTF
    if "--wtf" in args:
        i = args.index("--wtf")
        wtf = Path(args[i + 1])
        del args[i:i + 2]
    want = args[0].lower() if args else None
    lua = lua_state()
    maps = to_py(lua.globals().BBQuestQuestData.maps)
    def mapname(m):
        return (maps.get(m) or {}).get("name", f"map {m}")
    found = 0
    for sv in sorted(wtf.glob("Account/**/SavedVariables/BBQuest.lua")):
        char = sv.parent.parent.name
        if sv.parent.parent.parent.name == "Account" or (want and want not in char.lower()):
            continue
        g = lua.globals()
        g.BBQuestCharDB = None
        lua.execute(sv.read_text(encoding="utf-8", errors="replace"))
        db = g.BBQuestCharDB
        pl = db and db["playLog"]
        if not pl:
            continue
        found += 1
        summarize(char, to_py(pl["entries"]) or [], maps, mapname, saved_settings(lua, sv, db))
    if not found:
        print("No recording found. In game: /bbq record on (development copy, tools/dev/sync_dev.py).")


if __name__ == "__main__":
    main()
