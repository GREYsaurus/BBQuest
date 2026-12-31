-- 12. Saved variables: migration keeps progress, is idempotent and never destructive; imports only fill gaps.
local BBQ = NS.BBQ
local Store, U = BBQ.Store, BBQ.Util

T("12a fresh install gets the current schema and defaults", function()
  local acc, char = {}, {}
  local a, c = Store.Load(acc, char)
  H.eq(a.schema, Store.SCHEMA, "account schema")
  H.eq(c.schema, Store.SCHEMA, "char schema")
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
  H.eq(a.schema, Store.SCHEMA, "account migrated")
  H.eq(c.schema, Store.SCHEMA, "char migrated")
  H.eq(a.settings.preset, "strict", "levelBand 2 became the strict preset")
  H.eq(a.legacy.levelBand, 2, "old value kept")
  H.eq(a.settings.levelBand, nil, "old key retired")
  H.eq(a.settings.include.dungeon, true, "user choice kept")
  H.eq(#a.overrides, 1, "user overrides kept")
  H.eq(c.manual[10], "done", "manual mark kept")
  H.eq(c.observed[11], 123, "observed turn-in kept")
  H.ok(c.ignored[20] and c.ignored[21], "ignored list converted to a set")
  H.eq(#c.legacy.ignoredList, 2, "old list kept")
  H.eq(c.someFutureKey, "kept", "unknown keys untouched")
  H.eq(char.otherHostData.x, 1, "host data untouched")
  local snapA, snapC = U.Copy(acc), U.Copy(char)
  Store.Load(acc, char) -- "reload"
  Store.Load(acc, char)
  H.deepEq(acc, snapA, "account after repeated loads")
  H.deepEq(char, snapC, "char after repeated loads")
  H.eq(#c.migrations, Store.SCHEMA - 1, "one record per step that ran (1 -> 2 -> 3), not duplicated")
end)

T("12d the TomTom arrow is on by default, also for installs that saved the old default; turning it off sticks", function()
  local a = Store.Load({}, {})
  H.eq(a.settings.tomtom, true, "fresh install")
  local acc = { completionist = { schema = 2, settings = { preset = "balanced", tomtom = false, include = {} }, overrides = {} } }
  Store.Load(acc, { completionist = { schema = 2 } })
  H.eq(acc.completionist.settings.tomtom, true, "old saved default switched on")
  H.eq(acc.completionist.legacy.tomtom, false, "old value kept")
  acc.completionist.settings.tomtom = false -- the player turns it off
  Store.Load(acc, { completionist = { schema = 3 } })
  H.eq(acc.completionist.settings.tomtom, false, "stays off after a reload")
end)

T("12c data from a newer version is left alone", function()
  local acc = { completionist = { schema = 99, settings = { preset = "x" } } }
  local char = { completionist = { schema = 99 } }
  local snap = U.Copy(acc)
  Store.Load(acc, char)
  H.eq(acc.completionist.schema, 99, "schema not lowered")
  H.eq(acc.completionist.settings.preset, "x", "settings untouched")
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
  H.eq(char.completionist.manual[5], nil, "cleared")
  H.eq(old.manual[5], "done", "old record returned for undo")
  H.eq(acc.completionist.settings.preset, "balanced", "settings kept")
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
  H.eq(char.completionist.itemSkipped[77], true, "skipped item pickup imported")
  H.eq(rep.items, 1, "count")
  local again, why = Store.ImportQuestwarden(G, "Name - Realm")
  H.eq(again, nil, "only once")
  H.ok(why:find("already"), why)
  local G2 = { QuestwardenCharDB = { ["Name - Realm"] = { completionist = { exclude = {} } } } }
  H.ok(Store.ImportQuestwarden(G2, "Name - Realm", true), "per-character layout read too")
  H.eq(Store.ImportQuestwarden({}, "x", true), nil, "no Questwarden data: nothing happens")
end)

T("12g route settings and quest kinds are per character, starting from the account's last choice", function()
  local acc = { completionist = { schema = 3, settings = { preset = "strict", scope = "continent", ahead = 5, flights = false,
                                                         hearth = true, nextAction = true, include = { dungeon = true } },
                                  overrides = {} } }
  local charA = { completionist = { schema = 3 } }
  Store.Load(acc, charA)
  local a, ca = acc.completionist, charA.completionist
  H.eq(ca.settings.preset, "strict", "existing character keeps the preset it had")
  H.eq(ca.settings.scope, "continent", "scope")
  H.eq(ca.settings.ahead, 5, "levels above")
  H.eq(ca.settings.flights, false, "flights")
  H.eq(ca.settings.include.dungeon, true, "quest kinds copied")
  H.eq(ca.setup, nil, "the wizard has not run on it yet")
  local s = Store.Settings()
  s.preset = "travel"
  Store.SetInclude("raid", true)
  Store.Set("nextAction", false)
  H.eq(ca.settings.preset, "travel", "character changed")
  H.eq(ca.settings.nextAction, nil, "shared keys stay on the account")
  H.eq(a.settings.nextAction, false, "shared key written to the account")
  -- a second character: starts from the account's last values, then changes stay its own
  local charB = { completionist = {} }
  Store.Load(acc, charB)
  local cb = charB.completionist
  H.eq(Store.Settings().preset, "travel", "new character starts from the last choice")
  H.eq(Store.Settings().include.raid, true, "and the last kinds")
  Store.Set("preset", "balanced")
  Store.SetInclude("dungeon", false)
  Store.Set("scope", "zone")
  H.eq(cb.settings.preset, "balanced", "B's own preset")
  Store.Load(acc, charA)
  H.eq(Store.Settings().preset, "travel", "A keeps its preset")
  H.eq(Store.Settings().include.dungeon, true, "A keeps its kinds")
  H.eq(Store.Settings().scope, "continent", "A keeps its scope")
  H.eq(Store.Settings().nextAction, false, "shared setting seen by every character")
end)
