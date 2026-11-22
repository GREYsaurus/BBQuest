# BB Quest - build the packaged quest data (BBQuest_QuestData) from a Questwarden Forever import.
# SPDX-License-Identifier: GPL-3.0-only
#
# Input: a Questwarden checkout (https://github.com/GREYsaurus/Questwarden) whose targets/Forever/addon/Database holds
# the QuestieDB Forever import (tools/build.ps1 import-questie -Target Forever). That import is QuestieDB data, trimmed,
# re-keyed and with QuestieDB's quest correction layers applied (see Questwarden's NOTICE.md / DATA_PIPELINE.md).
# This script never edits the input. It:
#   1. loads the generated Lua files in a Lua 5.1 runtime (lupa), exactly as the game would (no hand parsing);
#   2. converts every spawn / trigger / port key from QuestieDB area ids to the client's uiMap ids (the ids the map
#      APIs use); areas that map to the same uiMap share its coordinate frame (QuestieDB semantics);
#   3. keeps quests and the NPCs, objects and items they reference; adds quest time limits;
#   4. validates (missing references, coordinates outside 0..100 or at 0,0, maps without geometry, prerequisite
#      cycles, exclusive groups pointing at unknown quests) and writes docs/generated/questdata-report.md;
#   5. writes BBQuest/Data/{Maps,Travel,Timers}.lua, BBQuest_QuestData/*.lua (load-on-demand) and
#      BBQuest_QuestData/Meta.lua with provenance
#      (input commit, QuestieDB commit, client build, record counts, input file hashes).
# Run it again after updating the input; the output is deterministic for the same input.
#
# Output split: the geometry BB Quest always needs (Maps.lua, Travel.lua, Timers.lua) goes into the core addon
# (BBQuest/Data, --core-out); the quest records (Quests, Npcs, Objects, Items, Meta) go into the optional
# load-on-demand BBQuest_QuestData (--out), which BB Quest loads only when no usable QuestieDB is installed.
#
# Usage: python -I tools/data/build_questdata.py [--questwarden PATH] [--out PATH] [--core-out PATH]
import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys

import lupa.lua51 as lua51

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_QW = os.path.join(os.path.expanduser("~"), "Documents", "CLASSIC+FOREVER")
CONVERTER_VERSION = 1
SCHEMA_VERSION = 1

INPUT_FILES = [
    "Questie/Zones.lua", "Questie/Quests.lua", "Questie/Npcs.lua", "Questie/Objects.lua", "Questie/Items.lua",
    "ZoneGeo.lua", "Travel.lua", "Flights.lua", "QuestTimers.lua", "RaceClass.lua",
]

# Questwarden positional layouts (its addon/Database/Schema.lua); BB Quest's own layout is
# BBQuest/Core/Schema.lua. Keep both in sync with this script.
QW_Q = dict(NAME=1, REQ_LEVEL=2, LEVEL=3, RACES=4, CLASSES=5, START_NPCS=6, START_OBJECTS=7, START_ITEMS=8,
            END_NPCS=9, END_OBJECTS=10, OBJECTIVES_TEXT=11, OBJECTIVES=12, PRE_GROUP=13, PRE_SINGLE=14, ZONE=15,
            EXCLUSIVE=16, NEXT=17, BREADCRUMB_FOR=18, SPECIAL_FLAGS=19, MAX_LEVEL=20, TRIGGER=21, REQ_SKILL=22,
            REQ_MIN_REP=23, SOURCE_ITEM=24, PARENT=25, FLAGS=26, REQ_SOURCE=27)
QW_N = dict(NAME=1, MIN_LEVEL=2, MAX_LEVEL=3, RANK=4, ZONE=5, SPAWNS=6, FRIENDLY=7, SUBNAME=8, FLAGS=9)
QW_O = dict(NAME=1, ZONE=2, SPAWNS=3)
QW_I = dict(NAME=1, NPC_DROPS=2, OBJECT_DROPS=3, START_QUEST=4)

# BB Quest quest record (positional): see BBQuest/Core/Schema.lua
BQ = ["name", "reqLevel", "level", "races", "classes", "startNpcs", "startObjects", "startItems", "endNpcs",
      "endObjects", "objectives", "preAll", "preAny", "exclusive", "next", "breadcrumbFor", "specialFlags",
      "maxLevel", "sort", "reqSkill", "reqRep", "sourceItem", "reqSource", "questFlags", "timeLimit", "text"]


def lua_to_py(v):
    """lupa table -> dict/list (1..n array part becomes a list when it is a proper sequence)."""
    if lupa_type(v) != "table":
        return v
    keys = list(v.keys())
    if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
        return [lua_to_py(v[k]) for k in range(1, len(keys) + 1)]
    return {k: lua_to_py(v[k]) for k in keys}


def lupa_type(v):
    return lua51.lua_type(v)


def field(rec, idx):
    """1-based positional field of a converted record (list or sparse dict)."""
    if isinstance(rec, list):
        return rec[idx - 1] if idx - 1 < len(rec) else None
    if isinstance(rec, dict):
        return rec.get(idx)
    return None


def load_questwarden(db_dir):
    rt = lua51.LuaRuntime(unpack_returned_tuples=True)
    ns = rt.eval("{ QDB = { quests = {}, npcs = {}, objects = {}, items = {}, zones = {} } }")
    loader = rt.eval("""function(path, ns)
        local f, err = loadfile(path)
        if not f then error(err) end
        f("Questwarden", ns)
    end""")
    for rel in INPUT_FILES:
        loader(os.path.join(db_dir, rel).replace("\\", "/"), ns)
    q = ns["QDB"]  # index, not attribute: lupa table proxies have their own .items()/.keys()
    return {
        "quests": lua_to_py(q["quests"]), "npcs": lua_to_py(q["npcs"]), "objects": lua_to_py(q["objects"]),
        "items": lua_to_py(q["items"]), "zones": lua_to_py(q["zones"]), "geo": lua_to_py(ns["ZoneGeo"]),
        "travel": lua_to_py(ns["TravelData"]), "flights": lua_to_py(ns["Flights"]), "timers": lua_to_py(ns["QuestTimers"]),
        "raceclass": lua_to_py(ns["RaceClass"]), "npcFlags": lua_to_py(q["NPC_FLAGS"]),
    }


def header_of(path):
    with open(path, encoding="utf-8") as f:
        return "".join(f.readline() for _ in range(4))


def git_info(path):
    def run(*args):
        try:
            return subprocess.run(["git", "-C", path, *args], capture_output=True, text=True, check=True).stdout.strip()
        except Exception:
            return None
    return {"commit": run("rev-parse", "HEAD"), "dirty": bool(run("status", "--porcelain")), "remote": run("remote", "get-url", "origin")}


class Converter:
    def __init__(self, src):
        self.src = src
        z = src["zones"]
        self.uimap = {int(k): int(v) for k, v in (z.get("uiMap") or {}).items()}
        self.names = {int(k): v for k, v in (z.get("names") or {}).items()}
        self.parent = {int(k): int(v) for k, v in (z.get("parent") or {}).items()}
        self.issues = {}  # kind -> list of strings
        self.unmapped_areas = {}

    def issue(self, kind, text):
        self.issues.setdefault(kind, []).append(text)

    def area_map(self, area):
        """uiMap of an area id (walks subzone parents); None when the client has no map for it."""
        guard = 0
        a = area
        while a is not None and guard < 10:
            m = self.uimap.get(a)
            if m and m > 0:
                return m
            a = self.parent.get(a)
            guard += 1
        self.unmapped_areas[area] = self.unmapped_areas.get(area, 0) + 1
        return None

    def spawns(self, sp, owner):
        """{area: [[x,y]...]} -> {uiMap: [[x,y]...]}; drops points outside 0..100 or at 0,0 (logged)."""
        out = {}
        if isinstance(sp, list):  # area keys 1..n came back as a Lua sequence
            sp = {i: v for i, v in enumerate(sp, 1)}
        if not isinstance(sp, dict):
            return out
        for area in sorted(sp, key=int):
            pts = sp[area]
            m = self.area_map(int(area))
            if m is None:
                self.issue("spawn area without a client map", f"{owner}: area {area}")
                continue
            for p in pts or []:
                x, y = p[0], p[1]
                if not (0 < x <= 100 and 0 < y <= 100):
                    self.issue("invalid coordinates (dropped)", f"{owner}: area {area} ({x}, {y})")
                    continue
                lst = out.setdefault(m, [])
                if [x, y] not in lst:
                    lst.append([x, y])
        return out


def build(qw_root, out_dir, report_path, core_dir=None):
    core_dir = core_dir or os.path.join(ROOT, "BBQuest", "Data")
    db_dir = os.path.join(qw_root, "targets", "Forever", "addon", "Database")
    src = load_questwarden(db_dir)
    c = Converter(src)

    quests_in, npcs_in, objs_in, items_in = src["quests"], src["npcs"], src["objects"], src["items"]
    quests_in = {int(k): v for k, v in (quests_in.items() if isinstance(quests_in, dict) else enumerate(quests_in, 1))}
    npcs_in = {int(k): v for k, v in npcs_in.items()}
    objs_in = {int(k): v for k, v in objs_in.items()}
    items_in = {int(k): v for k, v in items_in.items()}
    timers = {int(k): int(v) for k, v in (src["timers"] or {}).items()}

    def ids(v):
        return [int(x) for x in v] if isinstance(v, list) else []

    quests, used_npcs, used_objs, used_items = {}, set(), set(), set()
    for qid in sorted(quests_in):
        r = quests_in[qid]
        name = field(r, QW_Q["NAME"])
        if not isinstance(name, str):
            c.issue("quest without a name (skipped)", str(qid))
            continue
        obj = field(r, QW_Q["OBJECTIVES"]) or {}
        objectives = {}
        for key in ("c", "k", "o", "i"):
            lst = ids(obj.get(key)) if isinstance(obj, dict) else []
            if lst:
                objectives[key] = lst
        if isinstance(obj, dict) and obj.get("r"):
            objectives["r"] = obj["r"]
        trig = field(r, QW_Q["TRIGGER"])
        if isinstance(trig, list) and len(trig) >= 2 and isinstance(trig[1], dict):
            pts = c.spawns(trig[1], f"quest {qid} trigger")
            if pts:
                objectives["t"] = [trig[0], pts]
        rec = [
            name, field(r, QW_Q["REQ_LEVEL"]), field(r, QW_Q["LEVEL"]), field(r, QW_Q["RACES"]) or 0,
            field(r, QW_Q["CLASSES"]) or 0, ids(field(r, QW_Q["START_NPCS"])), ids(field(r, QW_Q["START_OBJECTS"])),
            ids(field(r, QW_Q["START_ITEMS"])), ids(field(r, QW_Q["END_NPCS"])), ids(field(r, QW_Q["END_OBJECTS"])),
            objectives, ids(field(r, QW_Q["PRE_GROUP"])), ids(field(r, QW_Q["PRE_SINGLE"])),
            ids(field(r, QW_Q["EXCLUSIVE"])), field(r, QW_Q["NEXT"]), field(r, QW_Q["BREADCRUMB_FOR"]),
            field(r, QW_Q["SPECIAL_FLAGS"]) or 0, field(r, QW_Q["MAX_LEVEL"]), field(r, QW_Q["ZONE"]),
            field(r, QW_Q["REQ_SKILL"]), field(r, QW_Q["REQ_MIN_REP"]), field(r, QW_Q["SOURCE_ITEM"]),
            ids(field(r, QW_Q["REQ_SOURCE"])), field(r, QW_Q["FLAGS"]) or 0, timers.get(qid),
            field(r, QW_Q["OBJECTIVES_TEXT"]),
        ]
        quests[qid] = rec
        used_npcs.update(rec[5] + rec[8] + objectives.get("c", []) + objectives.get("k", []))
        used_objs.update(rec[6] + rec[9] + objectives.get("o", []))
        used_items.update(rec[7] + objectives.get("i", []) + rec[22] + ([rec[21]] if rec[21] else []))

    items = {}
    for iid in sorted(used_items):
        it = items_in.get(iid)
        if not it:
            continue
        drops, odrops = ids(field(it, QW_I["NPC_DROPS"])), ids(field(it, QW_I["OBJECT_DROPS"]))
        used_npcs.update(drops)
        used_objs.update(odrops)
        items[iid] = [field(it, QW_I["NAME"]), drops, odrops, field(it, QW_I["START_QUEST"]) or None]

    npcs = {}
    for nid in sorted(used_npcs):
        n = npcs_in.get(nid)
        if not n:
            continue
        npcs[nid] = [field(n, QW_N["NAME"]), field(n, QW_N["MIN_LEVEL"]), field(n, QW_N["MAX_LEVEL"]),
                     field(n, QW_N["RANK"]) or 0, field(n, QW_N["ZONE"]),
                     c.spawns(field(n, QW_N["SPAWNS"]), f"npc {nid}"), field(n, QW_N["FRIENDLY"])]
    objects = {}
    for oid in sorted(used_objs):
        o = objs_in.get(oid)
        if not o:
            continue
        objects[oid] = [field(o, QW_O["NAME"]), field(o, QW_O["ZONE"]), c.spawns(field(o, QW_O["SPAWNS"]), f"object {oid}")]

    # maps: geometry per uiMap from the client's UiMapAssignment (ZoneGeo is keyed by area)
    maps = {}
    for area, g in sorted((int(k), v) for k, v in (src["geo"] or {}).items()):
        m = c.area_map(area)
        if m is None:
            continue
        if m not in maps or c.uimap.get(area) == m and area not in c.parent:
            maps[m] = {"name": c.names.get(area, "").split(" -> ")[-1] or None, "area": area,
                       "continent": g[0], "rect": [g[1], g[2], g[3], g[4]]}
    for area, m in sorted(c.uimap.items()):
        if m > 0 and m not in maps:
            maps[m] = {"name": c.names.get(area, "").split(" -> ")[-1] or None, "area": area}
    areas = {a: [m, c.names.get(a)] for a, m in sorted(c.uimap.items()) if m > 0}

    # travel: boats / zeppelins (client TaxiPath), walkable zone pairs, flight nodes; area ids -> uiMap
    transports = []
    for t in (src["travel"] or {}).get("transports") or []:
        a, b = t[2], t[3]
        ma, mb = c.area_map(int(a[0])), c.area_map(int(b[0]))
        if ma and mb:
            transports.append([t[0], t[1], [ma, a[1], a[2], a[3]], [mb, b[1], b[2], b[3]]])
    flights = []
    for nid, n in sorted((int(k), v) for k, v in ((src["flights"] or {}).get("nodes") or {}).items()):
        m = c.area_map(int(n["zone"]))
        if m:
            links = ((src["flights"] or {}).get("links") or {}).get(nid) or []
            flights.append([nid, n["name"], m, n["x"], n["y"], n["faction"], ids(links)])

    # validation ---------------------------------------------------------------------------------------------
    for qid, r in quests.items():
        for kind, lst, table in (("start NPC", r[5], npcs), ("end NPC", r[8], npcs), ("start object", r[6], objects),
                                 ("end object", r[9], objects), ("objective NPC", r[10].get("c", []) + r[10].get("k", []), npcs),
                                 ("objective object", r[10].get("o", []), objects), ("objective item", r[10].get("i", []), items)):
            for i in lst:
                if i not in table:
                    c.issue(f"missing {kind}", f"quest {qid} -> {i}")
        for p in r[11] + r[12] + r[13]:
            if p not in quests:
                c.issue("prerequisite / exclusive quest not in data", f"quest {qid} -> {p}")
        if not r[5] and not r[6] and not r[7]:
            c.issue("no quest giver, object or item", f"quest {qid} {r[0]}")
    for kind, table, idx in (("npc", npcs, 5), ("object", objects, 2)):
        for i, rec in table.items():
            for m in rec[idx]:
                if "rect" not in maps.get(m, {}):
                    c.issue("spawn on a map without geometry (distances unknown)", f"{kind} {i} map {m}")
    # prerequisite cycles (AND and OR edges): iterative DFS
    state = {}
    for start in quests:
        if start in state:
            continue
        stack = [(start, iter(quests[start][11] + quests[start][12]))]
        state[start] = 1
        path = [start]
        while stack:
            node, it = stack[-1]
            nxt = next(it, None)
            if nxt is None:
                stack.pop(); path.pop(); state[node] = 2
                continue
            if nxt not in quests:
                continue
            if state.get(nxt) == 1:
                c.issue("prerequisite cycle", " -> ".join(map(str, path[path.index(nxt):] + [nxt])))
            elif nxt not in state:
                state[nxt] = 1
                path.append(nxt)
                stack.append((nxt, iter(quests[nxt][11] + quests[nxt][12])))

    # output -----------------------------------------------------------------------------------------------
    os.makedirs(out_dir, exist_ok=True)
    qw_git = git_info(qw_root)
    hashes = {}
    for rel in INPUT_FILES:
        with open(os.path.join(db_dir, rel), "rb") as f:
            hashes[rel] = hashlib.sha256(f.read()).hexdigest()
    qheader = header_of(os.path.join(db_dir, "Questie", "Quests.lua"))
    m = re.search(r"QuestieDB commit ([0-9a-f]{40}) \(([^)]*\([^)]*\)[^)]*|[^)]*)\)", qheader)
    questie_commit = m.group(1) if m else None
    questie_release = m.group(2) if m else None
    geo_header = header_of(os.path.join(db_dir, "ZoneGeo.lua"))
    mb = re.search(r"build ([0-9.]+)", geo_header)
    meta = {
        "schema": SCHEMA_VERSION, "converter": CONVERTER_VERSION,
        "generated": datetime.date.today().isoformat(),
        "game": "World of Warcraft: Forever", "interface": 16001,
        "sources": {
            "questiedb": {"repository": "https://github.com/Questie/QuestieDB", "commit": questie_commit,
                          "release": questie_release, "flavor": "Forever", "license": "GPL-3.0 (see THIRD_PARTY_NOTICES.md)"},
            "questwarden": {"repository": "https://github.com/GREYsaurus/Questwarden", "commit": qw_git["commit"],
                            "dirty": qw_git["dirty"], "license": "GPL-3.0-only",
                            "role": "QuestieDB import with quest correction layers applied (tools/src/QuestieImport.cs)"},
            "clientTables": {"source": "wago.tools product wowf", "build": mb.group(1) if mb else None,
                             "tables": "UiMapAssignment (map geometry), TaxiNodes/TaxiPath (flights, boats, zeppelins)"},
            "questTimers": {"source": "CMaNGOS classic-db quest_template.LimitTime via Questwarden", "license": "GPL-3.0"},
        },
        "inputHashes": hashes,
        "counts": {"quests": len(quests), "npcs": len(npcs), "objects": len(objects), "items": len(items),
                   "maps": len(maps), "transports": len(transports), "flights": len(flights)},
        "verification": "unverified-upstream: QuestieDB Forever data (Classic data converted to Forever map frames plus "
                        "a generated delta base). Not verified in the live client by BB Quest.",
    }

    def w(name, body, where=None):
        with open(os.path.join(where or out_dir, name), "w", encoding="utf-8", newline="\n") as f:
            f.write("-- BB Quest quest data: GENERATED by tools/data/build_questdata.py. DO NOT EDIT BY HAND.\n")
            f.write("-- Derived from QuestieDB Forever data via Questwarden (GPL-3.0); provenance in BBQuest_QuestData/Meta.lua.\n")
            f.write("-- Hand-maintained Forever corrections live in BBQuest/Data/ForeverOverrides.lua.\n")
            f.write("local D = BBQuestQuestData or {}\nBBQuestQuestData = D\n")
            f.write(body)

    w("Meta.lua", "D.meta = " + lua(meta) + "\n")
    lines = ["D.areas = {}\nlocal A = D.areas\n"] + [f"A[{a}]={lua(v)}\n" for a, v in areas.items()]
    lines += ["D.maps = {}\nlocal M = D.maps\n"] + [f"M[{mid}]={lua(v)}\n" for mid, v in sorted(maps.items())]
    os.makedirs(core_dir, exist_ok=True)
    w("Maps.lua", "".join(lines), core_dir)
    w("Quests.lua", "D.quests = {}\nlocal Q = D.quests\n" + "".join(f"Q[{i}]={lua(r)}\n" for i, r in sorted(quests.items())))
    w("Npcs.lua", "D.npcs = {}\nlocal N = D.npcs\n" + "".join(f"N[{i}]={lua(r)}\n" for i, r in sorted(npcs.items())))
    w("Objects.lua", "D.objects = {}\nlocal O = D.objects\n" + "".join(f"O[{i}]={lua(r)}\n" for i, r in sorted(objects.items())))
    w("Items.lua", "D.items = {}\nlocal I = D.items\n" + "".join(f"I[{i}]={lua(r)}\n" for i, r in sorted(items.items())))
    w("Travel.lua", "D.travel = " + lua({"transports": transports, "flights": flights}) + "\n", core_dir)
    w("Timers.lua", "D.timers = {" + ",".join(f"[{k}]={v}" for k, v in sorted(timers.items()) if k in quests) + "}\n",
      core_dir)

    # report
    os.makedirs(os.path.dirname(report_path), exist_ok=True)
    with open(report_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("# Quest data build report\n\nGENERATED by `tools/data/build_questdata.py`. Do not edit.\n\n")
        f.write("```json\n" + json.dumps({k: meta[k] for k in ("generated", "sources", "counts")}, indent=2) + "\n```\n\n")
        f.write("## Validation\n\nEvery issue below degrades gracefully at runtime (the quest is shown with the reason, "
                "never routed to an invented place). Counts, then up to 25 examples each.\n\n")
        for kind in sorted(c.issues):
            lst = c.issues[kind]
            f.write(f"### {kind}: {len(lst)}\n\n")
            for s in lst[:25]:
                f.write(f"- {s}\n")
            f.write("\n")
        if c.unmapped_areas:
            f.write(f"### Areas with no client map: {len(c.unmapped_areas)}\n\n")
            for a, n in sorted(c.unmapped_areas.items(), key=lambda kv: -kv[1])[:25]:
                f.write(f"- area {a} ({c.names.get(a, '?')}): {n} references\n")
    print(json.dumps(meta["counts"]), {k: len(v) for k, v in sorted(c.issues.items())})


def lua(v):
    """Deterministic Lua literal."""
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        s = ("%.4f" % v).rstrip("0").rstrip(".")
        return s if s not in ("", "-0") else "0"
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'
    if isinstance(v, list):
        # trailing nils are dropped; inner nils stay positional
        while v and v[-1] is None:
            v = v[:-1]
        return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, dict):
        parts = []
        for k in sorted(v, key=lambda k: (isinstance(k, str), k)):
            if v[k] is None:
                continue
            key = k if isinstance(k, str) and re.match(r"^[A-Za-z_]\w*$", k) else "[" + lua(k) + "]"
            parts.append(f"{key}={lua(v[k])}")
        return "{" + ",".join(parts) + "}"
    raise TypeError(type(v))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--questwarden", default=DEFAULT_QW)
    ap.add_argument("--out", default=os.path.join(ROOT, "BBQuest_QuestData"))
    ap.add_argument("--report", default=os.path.join(ROOT, "docs", "generated", "questdata-report.md"))
    ap.add_argument("--core-out", default=os.path.join(ROOT, "BBQuest", "Data"))
    a = ap.parse_args()
    build(a.questwarden, a.out, a.report, a.core_out)
