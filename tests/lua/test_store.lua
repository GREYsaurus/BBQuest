-- 12. Saved variables: migration keeps progress, is idempotent and never destructive; imports only fill gaps.
local BBQ = FLT.BBQ
local Store, U = BBQ.Store, BBQ.Util

T("12a fresh install gets the current schema and defaults", function()
  local acc, char = {}, {}
  local a, c = Store.Load(acc, char)
  H.eq(a.schema, Store.SCHEMA, "account schema"); H.eq(c.schema, Store.SCHEMA, "char schema")
  H.eq(a.settings.preset, "balanced", "default preset")
  H.eq(a.settings.include.dungeon, false, "special kinds not routed by default")
  H.ok(c.manual and c.observed and c.ignored, "char tables")
end)

T("12b old data survives migration; running it again changes nothing", function()
  local acc = { completionist = { schema = 1, settings = { preset = "balanced", levelBand = 2, include = { dungeon = true } },
                                  overrides = { { kind = "quest", id = 1, field = "reqLevel", value = 2, source = "me" } } } }
  local char = { completionist = { schema = 1, manual = { [10] = "done" }, observed = { [11] = 123 }, ignored = { 20, 21 },
                                   someFutureKey = "kept" }, otherHostData = { x = 1 } }
  Store.Load(acc, char)
  local a, c = acc.completionist, char.completionist
  H.eq(a.schema, 2, "account migrated"); H.eq(c.schema, 2, "char migrated")
  H.eq(a.settings.preset, "strict", "levelBand 2 became the strict preset"); H.eq(a.legacy.levelBand, 2, "old value kept")
  H.eq(a.settings.levelBand, nil, "old key retired")
  H.eq(a.settings.include.dungeon, true, "user choice kept"); H.eq(#a.overrides, 1, "user overrides kept")
  H.eq(c.manual[10], "done", "manual mark kept"); H.eq(c.observed[11], 123, "observed turn-in kept")
  H.ok(c.ignored[20] and c.ignored[21], "ignored list converted to a set"); H.eq(#c.legacy.ignoredList, 2, "old list kept")
  H.eq(c.someFutureKey, "kept", "unknown keys untouched"); H.eq(char.otherHostData.x, 1, "host data untouched")
  local snapA, snapC = U.Copy(acc), U.Copy(char)
  Store.Load(acc, char) -- "reload"
  Store.Load(acc, char)
  H.deepEq(acc, snapA, "account after repeated loads"); H.deepEq(char, snapC, "char after repeated loads")
  H.eq(#c.migrations, 1, "one migration recorded (1 -> 2), not duplicated")
end)

T("12c data from a newer version is left alone", function()
  local acc = { completionist = { schema = 99, settings = { preset = "x" } } }
  local char = { completionist = { schema = 99 } }
  local snap = U.Copy(acc)
  Store.Load(acc, char)
  H.eq(acc.completionist.schema, 99, "schema not lowered"); H.eq(acc.completionist.settings.preset, "x", "settings untouched")
  H.ok(Store.newer, "flagged as newer (in memory only)")
  H.deepEq(acc, snap, "nothing written into the newer record")
  H.eq(Store.Settings().ahead, Store.DEFAULTS.ahead, "missing settings read through this version's defaults")
  H.eq(Store.Settings().preset, "x", "its own settings are read")
  Store.newer = nil
end)

T("12d reset keeps settings and can be undone by the caller", function()
  local acc, char = {}, {}
  Store.Load(acc, char)
  char.completionist.manual[5] = "done"
  local old = Store.ResetChar(char)
  H.eq(char.completionist.manual[5], nil, "cleared"); H.eq(old.manual[5], "done", "old record returned for undo")
  H.eq(acc.completionist.settings.preset, "balanced", "settings kept")
end)

T("12e OneForAll import copies once and never modifies the source", function()
  local host = "One" .. "ForAll"
  local G = { [host .. "DB"] = { qol = { quickLoot = true }, minimapAngle = 200 }, [host .. "CharDB"] = { manualDone = { [1] = true } } }
  local snap = U.Copy(G)
  local rep = Store.ImportHost(G)
  H.eq(#rep, 2, "both tables copied")
  H.eq(G.BBQuestDB.minimapAngle, 200, "copied value"); H.ok(G.BBQuestDB.hostMigration, "migration recorded")
  H.ok(G.BBQuestDB ~= G[host .. "DB"], "a copy, not the same table")
  G.BBQuestDB.minimapAngle = 10
  H.deepEq(G[host .. "DB"], snap[host .. "DB"], "source unchanged")
  H.eq(#Store.ImportHost(G), 0, "second run does nothing"); H.eq(G.BBQuestDB.minimapAngle, 10, "own value kept")
  G[host .. "DB"].newKey = "n"
  local n = Store.FillFromHost(G)
  H.eq(n, 1, "fill adds only missing keys"); H.eq(G.BBQuestDB.newKey, "n", "filled"); H.eq(G.BBQuestDB.minimapAngle, 10, "not overwritten")
end)

T("12f Questwarden import fills only what the user has not set", function()
  local acc, char = {}, {}
  Store.Load(acc, char)
  Store.SetInclude("raid", true) -- the user chose this in BB Quest
  local G = { QuestwardenCharDB = { completionist = { exclude = { dungeon = false, raid = true, event = false }, itemSkipped = { [77] = true }, visits = { {} } } } }
  local rep = Store.ImportQuestwarden(G, "Name - Realm")
  H.eq(acc.completionist.settings.include.dungeon, true, "dungeon routed (Questwarden did not exclude it)")
  H.eq(acc.completionist.settings.include.raid, true, "user choice not overridden")
  H.eq(acc.completionist.settings.include.seasonal, true, "Questwarden 'event' covers seasonal")
  H.eq(char.completionist.itemSkipped[77], true, "skipped item pickup imported"); H.eq(rep.items, 1, "count")
  local again, why = Store.ImportQuestwarden(G, "Name - Realm")
  H.eq(again, nil, "only once"); H.ok(why:find("already"), why)
  local G2 = { QuestwardenCharDB = { ["Name - Realm"] = { completionist = { exclude = {} } } } }
  H.ok(Store.ImportQuestwarden(G2, "Name - Realm", true), "per-character layout read too")
  H.eq(Store.ImportQuestwarden({}, "x", true), nil, "no Questwarden data: nothing happens")
end)
