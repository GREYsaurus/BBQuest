-- BB Quest - Completionist: saved variables, versioned migrations and imports
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Where things live (BBQuest.toc):
--   BBQuestDB.completionist      (account): settings, the user override layer, the migration log;
--   BBQuestCharDB.completionist  (per character): manual marks, observed turn-ins, ignored quests, last route.
-- Migrations are numbered steps run in order from the stored schema to Store.SCHEMA. Rules:
--   * non-destructive: a step adds or converts; it never deletes a key it does not own, and a converted old value is
--     kept under `legacy` until the user resets;
--   * idempotent: every step checks before it changes, so running it twice (or on a half-migrated table after an
--     error) gives the same result;
--   * logged: each step that ran is appended to `migrations` with the version.
-- Imports (each runs once per character/account unless asked again, and only fills what is missing):
--   * OneForAll host settings: BBQuestDB/BBQuestCharDB start as deep copies of OneForAll's DB/CharDB tables when BB
--     Quest's own tables do not exist yet (the source tables are never modified) - ImportHost;
--   * Questwarden: excluded categories and skipped item pickups of QuestwardenCharDB.completionist - ImportQuestwarden.
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
local BBQ = FLT.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Store = {}
BBQ.Store = Store

Store.SCHEMA = 2

-- Kinds routed by default: none of the special kinds (counted, not routed) - Questwarden's default, kept.
Store.DEFAULT_INCLUDE = { dungeon = false, raid = false, group = false, pvp = false, repeatable = false, seasonal = false,
                          event = false, profession = false, reputation = false }

Store.DEFAULTS = {
  preset = "balanced",
  ahead = 3,           -- quests up to this many levels above you are offered
  scope = "zone",      -- route over: "zone" (current map), "continent", "all"
  pins = true,         -- world map markers for the route
  pinCount = 8,
  nextAction = true,   -- the small "next step" frame
  tomtom = false,      -- also set a TomTom waypoint for the next step (when TomTom is loaded)
  maxSteps = 30,
  dataSource = "auto", -- quest records: "auto" (installed QuestieDB when compatible, else packaged), "questiedb", "packaged"
  logReserve = 1,
}

local ACCOUNT_STEPS = {
  [1] = function(a)
    a.settings = a.settings or {}
    U.FillMissing(a.settings, Store.DEFAULTS)
    a.settings.include = a.settings.include or {}
    U.FillMissing(a.settings.include, Store.DEFAULT_INCLUDE)
    a.overrides = a.overrides or {}
  end,
  -- 2: "levelBand" (an alpha setting) became the preset choice; old value kept under legacy
  [2] = function(a)
    local s = a.settings
    if s.levelBand ~= nil then
      a.legacy = a.legacy or {}
      if a.legacy.levelBand == nil then a.legacy.levelBand = s.levelBand end
      if s.levelBand <= 2 then s.preset = "strict" elseif s.levelBand >= 8 then s.preset = "travel" end
      s.levelBand = nil
    end
  end,
}

local CHAR_STEPS = {
  [1] = function(c)
    c.manual = c.manual or {}       -- [id] = "done" | "notdone"
    c.observed = c.observed or {}   -- [id] = time of the turn-in this client saw
    c.abandoned = c.abandoned or {} -- [id] = time
    c.ignored = c.ignored or {}     -- [id] = true
    c.itemSkipped = c.itemSkipped or {}
    c.route = c.route or {}         -- { keys = {...} } the last route, for stability
  end,
  -- 2: `ignored` was an array of ids in the alpha; it is a set now. An array is converted (and kept under legacy).
  [2] = function(c)
    local ig = c.ignored
    if #ig > 0 then
      c.legacy = c.legacy or {}
      if c.legacy.ignoredList == nil then c.legacy.ignoredList = U.Copy(ig) end
      local set = {}
      for k, v in pairs(ig) do
        if type(k) == "number" and type(v) == "number" and k <= #ig then set[v] = true else set[k] = v end
      end
      c.ignored = set
    end
  end,
}

local function migrate(t, steps)
  local ran = {}
  if (tonumber(t.schema) or 0) > Store.SCHEMA then
    -- saved by a newer BB Quest: change nothing at all (a downgrade must not damage it); Store.newer makes the
    -- settings read through defaults for this session
    Store.newer = true
    return ran
  end
  t.schema = tonumber(t.schema) or 0
  t.migrations = t.migrations or {}
  for v = 1, Store.SCHEMA do
    if t.schema < v then
      steps[v](t)
      t.schema = v
      t.migrations[#t.migrations + 1] = { to = v, at = (time and time()) or 0 }
      ran[#ran + 1] = v
    else
      -- re-running an applied step must be harmless: only the default-filling step is repeated
      if v == 1 then steps[1](t) end
    end
  end
  return ran
end

-- account, char: the BBQuestDB / BBQuestCharDB tables (created by the host). Returns the two completionist records.
function Store.Load(account, char)
  account.completionist = account.completionist or {}
  char.completionist = char.completionist or {}
  local a, c = account.completionist, char.completionist
  Store.ranAccount = migrate(a, ACCOUNT_STEPS)
  Store.ranChar = migrate(c, CHAR_STEPS)
  Store.account, Store.char = a, c
  return a, c
end

-- The live settings. For data saved by a newer BB Quest: a read-through view with this version's defaults, so missing
-- keys never break this version and nothing is written into the newer record.
function Store.Settings()
  local a = Store.account
  if not a or not a.settings then return Store.DEFAULTS end
  if not Store.newer then return a.settings end
  local s = a.settings
  local include = setmetatable({}, { __index = function(_, k) local v = s.include and s.include[k]; if v == nil then return Store.DEFAULT_INCLUDE[k] end return v end })
  return setmetatable({ include = include }, { __index = function(_, k) local v = s[k]; if v == nil then return Store.DEFAULTS[k] end return v end })
end

-- Clears this character's completionist record (manual marks, observed turn-ins, ignored list, last route).
-- The account settings stay. Returns the old record so the caller can offer an undo for this session.
function Store.ResetChar(char)
  local old = char.completionist
  local c = {}
  char.completionist = c
  Store.ranChar = migrate(c, CHAR_STEPS)
  Store.char = c
  return old
end

-- Host import ----------------------------------------------------------------------------------------------------

-- OneForAll's saved-variable names, built from parts so tools/fork/rename_host.py (which renames the host's own
-- globals) can never rewrite them into BB Quest's names.
local HOST = "One" .. "ForAll"
local HOST_PAIRS = { { "BBQuestDB", HOST .. "DB" }, { "BBQuestCharDB", HOST .. "CharDB" } }

-- Called by Core.lua on ADDON_LOADED before it fills defaults. `G` is the global table (_G in game, a table in tests).
-- If BB Quest has no saved tables yet and OneForAll's exist (OneForAll installed and loaded first - OptionalDeps),
-- BB Quest starts from a deep copy. OneForAll's tables are only read.
function Store.ImportHost(G)
  local report = {}
  for _, pair in ipairs(HOST_PAIRS) do
    local mine, theirs = pair[1], pair[2]
    if G[mine] == nil and type(G[theirs]) == "table" then
      G[mine] = U.Copy(G[theirs])
      G[mine].hostMigration = { from = theirs, at = (time and time()) or 0, kind = "copy" }
      report[#report + 1] = theirs .. " copied"
    end
  end
  return report
end

-- "/bbq import oneforall": fills keys BB Quest does not have yet from OneForAll's current tables (never overwrites).
function Store.FillFromHost(G)
  local n = 0
  for _, pair in ipairs(HOST_PAIRS) do
    local mine, theirs = G[pair[1]], G[pair[2]]
    if type(mine) == "table" and type(theirs) == "table" then
      for k in pairs(theirs) do if mine[k] == nil then n = n + 1 end end
      U.FillMissing(mine, theirs)
      mine.hostMigration = mine.hostMigration or {}
      mine.hostMigration.filled = (time and time()) or 0
    end
  end
  return n
end

-- Questwarden import ---------------------------------------------------------------------------------------------

-- QuestwardenCharDB is per character; its completionist record may sit at the top or under a character key
-- ("Name - Realm"). Returns the record or nil.
local function questwardenRecord(qcdb, charKey)
  if type(qcdb) ~= "table" then return nil end
  if type(qcdb.completionist) == "table" then return qcdb.completionist end
  local c = charKey and qcdb[charKey]
  if type(c) == "table" and type(c.completionist) == "table" then return c.completionist end
  return nil
end

-- Imports excluded categories (account settings, only kinds the user has not set in BB Quest) and skipped item
-- pickups (character). Questwarden's visit log and speed-guide state have no meaning here and are not copied.
-- Returns a report table, or nil and a reason.
function Store.ImportQuestwarden(G, charKey, force)
  local a, c = Store.account, Store.char
  if not a or not c then return nil, "not loaded" end
  if c.imports and c.imports.questwarden and not force then return nil, "already imported" end
  local rec = questwardenRecord(G.QuestwardenCharDB, charKey)
  if not rec then return nil, "no Questwarden completionist data for this character (is Questwarden enabled?)" end
  local report = { kinds = 0, items = 0 }
  local touched = a.touchedKinds or {}
  for kind, excluded in pairs(rec.exclude or EMPTY) do
    -- Questwarden "event" covers seasonal too
    local kinds = kind == "event" and { "event", "seasonal" } or { kind }
    for _, k in ipairs(kinds) do
      if Store.DEFAULT_INCLUDE[k] ~= nil and not touched[k] then
        a.settings.include[k] = not excluded
        report.kinds = report.kinds + 1
      end
    end
  end
  for id, v in pairs(rec.itemSkipped or EMPTY) do
    if type(id) == "number" and v and c.itemSkipped[id] == nil then c.itemSkipped[id] = true; report.items = report.items + 1 end
  end
  c.imports = c.imports or {}
  c.imports.questwarden = { at = (time and time()) or 0, kinds = report.kinds, items = report.items }
  return report
end

-- Remember that the user set a kind in BB Quest (an import never overrides it afterwards).
function Store.SetInclude(kind, on)
  local a = Store.account
  a.settings.include[kind] = on and true or false
  a.touchedKinds = a.touchedKinds or {}
  a.touchedKinds[kind] = true
end

-- User override layer ----------------------------------------------------------------------------------------------

-- entry = { kind, id, field, value, source, reason }; source is required ("me, in game" is fine).
function Store.AddOverride(entry)
  local list = Store.account.overrides
  for i, e in ipairs(list) do
    if e.kind == entry.kind and e.id == entry.id and e.field == entry.field then list[i] = entry; return "replaced" end
  end
  list[#list + 1] = entry
  return "added"
end
function Store.RemoveOverride(kind, id, field)
  local list = Store.account.overrides
  for i = #list, 1, -1 do
    local e = list[i]
    if e.kind == kind and e.id == id and e.field == field then table.remove(list, i); return true end
  end
  return false
end
