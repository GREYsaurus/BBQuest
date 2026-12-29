-- BB Quest: saved variables, versioned migrations and imports
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Where things live (BBQuest.toc):
--   BBQuestDB.completionist      (account): settings, the migration log;
--   BBQuestCharDB.completionist  (per character): manual marks, observed turn-ins, ignored quests, ignored zones
--                                (ignoredZones), last route.
-- Migrations are numbered steps run in order from the stored schema to Store.SCHEMA. Rules:
--   * non-destructive: a step adds or converts; it never deletes a key it does not own, and a converted old value is
--     kept under `legacy` until the user resets;
--   * idempotent: every step checks before it changes, so running it twice (or on a half-migrated table after an
--     error) gives the same result;
--   * logged: each step that ran is appended to `migrations` with the version.
-- Import (runs once per character unless asked again, and only fills what is missing): Questwarden's excluded
-- categories and skipped item pickups of QuestwardenCharDB.completionist - ImportQuestwarden.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util
local EMPTY = U.EMPTY

local Store = {}
BBQ.Store = Store

Store.SCHEMA = 4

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
  theme = "journal",   -- the guide's colors (UI/Themes.lua)
  opacity = 100,       -- of the guide's backgrounds, in percent
  tomtom = true,       -- also set a TomTom waypoint (the arrow) for the next step, when TomTom is loaded
  flights = true,      -- count flights between discovered flight points in travel estimates
  flightPoints = true, -- remind you to pick up flight points you pass (also with flights off: walking everywhere)
  hearth = true,       -- suggest the hearthstone when it is ready and the inn is nearer the next step
  maxSteps = 30,
  logReserve = 1,
  sounds = true,       -- a sound when an objective is finished, a quest is ready, the next step comes up, a zone is done
  flash = true,        -- the next-step frame flashes for the same moments
  trainer = true,      -- at level 4, 8, 12, ...: a reminder in the middle of the screen to visit your class trainer
  together = true,     -- in a group: share your quest log with members running the guide, and do shared quests first
  autoQuest = false,   -- at a quest giver: turn in ready quests, pick up the route's, accept and complete (not a reward choice)
  booksOnly = false,   -- books only mode: the route has nothing but the library books (the Books page)
  booksAt = 10,        -- in books only mode: books carried (bags and bank) before the run to the librarian, 10 to 15
}

-- Settings each character keeps for itself (the rest are shared by the account). The account keeps the last value
-- chosen on any character as the starting point for characters set up later.
Store.CHAR_KEYS = { preset = true, scope = true, ahead = true, flights = true, flightPoints = true, hearth = true, booksOnly = true,
                    booksAt = true }

local ACCOUNT_STEPS = {
  [1] = function(a)
    a.settings = a.settings or {}
    U.FillMissing(a.settings, Store.DEFAULTS)
    a.settings.include = a.settings.include or {}
    U.FillMissing(a.settings.include, Store.DEFAULT_INCLUDE)
    -- a.overrides: a never-used layer of the player's own data corrections (removed in 0.4.2); kept if present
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
  -- 3: the TomTom arrow is on by default (0.2.0-alpha.4). Before, it was off by default and step 1 saved that `false`
  -- into every install, so it is switched on once; the old value is kept under legacy. Turning it off afterwards sticks.
  [3] = function(a)
    local s = a.settings
    if s.tomtom == false then
      a.legacy = a.legacy or {}
      if a.legacy.tomtom == nil then a.legacy.tomtom = false end
      s.tomtom = true
    end
  end,
  -- 4: nothing changes in the account record (route settings move to each character: CHAR_STEPS[4])
  [4] = function() end,
}

local CHAR_STEPS = {
  [1] = function(c)
    c.manual = c.manual or {}       -- [id] = "done" | "notdone"
    c.observed = c.observed or {}   -- [id] = time of the turn-in this client saw
    c.abandoned = c.abandoned or {} -- [id] = time
    c.ignored = c.ignored or {}     -- [id] = true
    c.itemSkipped = c.itemSkipped or {}
    c.route = c.route or {}         -- { keys = {...} } the last route, for stability
    c.flights = c.flights or {}     -- [flight node id] = true: flight points this character has discovered (seen on a flight map)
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
  -- 3: nothing changes in the character record (the schema number is shared with the account record)
  [3] = function() end,
  -- 4: the route settings and quest kinds become this character's own, starting from the account's current values (so
  -- nothing changes until this character picks something else). `setup` stays unset: the setup wizard shows once.
  [4] = function(c, a)
    local from = a and a.settings or Store.DEFAULTS
    local s = c.settings or {}
    for k in pairs(Store.CHAR_KEYS) do
      if s[k] == nil then local v = from[k]; if v == nil then v = Store.DEFAULTS[k] end; s[k] = v end
    end
    s.include = s.include or U.Copy((a and a.settings and a.settings.include) or Store.DEFAULT_INCLUDE)
    U.FillMissing(s.include, Store.DEFAULT_INCLUDE)
    c.settings = s
  end,
}

local function migrate(t, steps, other)
  if (tonumber(t.schema) or 0) > Store.SCHEMA then
    -- saved by a newer BB Quest: change nothing at all (a downgrade must not damage it); Store.newer makes the
    -- settings read through defaults for this session
    Store.newer = true
    return
  end
  t.schema = tonumber(t.schema) or 0
  t.migrations = t.migrations or {}
  for v = 1, Store.SCHEMA do
    if t.schema < v then
      steps[v](t, other)
      t.schema = v
      t.migrations[#t.migrations + 1] = { to = v, at = (time and time()) or 0 }
    else
      -- re-running an applied step must be harmless: only the default-filling step is repeated
      if v == 1 then steps[1](t) end
    end
  end
end

-- account, char: the BBQuestDB / BBQuestCharDB tables (created by Init.lua). Returns the two completionist records.
function Store.Load(account, char)
  account.completionist = account.completionist or {}
  char.completionist = char.completionist or {}
  local a, c = account.completionist, char.completionist
  migrate(a, ACCOUNT_STEPS)
  migrate(c, CHAR_STEPS, a)
  Store.account, Store.char = a, c
  Store.view = nil
  return a, c
end

-- The live settings. For data saved by a newer BB Quest: a read-through view with this version's defaults, so missing
-- keys never break this version and nothing is written into the newer record.
function Store.Settings()
  local a = Store.account
  if not a or not a.settings then return Store.DEFAULTS end
  if not Store.newer then
    -- one read-through view: this character's own settings (CHAR_KEYS, include) over the account's
    if not Store.view then
      local function cs() local c = Store.char; return c and c.settings end
      local include = setmetatable({}, { __index = function(_, k)
        local s = cs()
        local v = s and s.include and s.include[k]
        if v == nil then v = a.settings.include and a.settings.include[k] end
        return v
      end })
      Store.view = setmetatable({ include = include }, {
        __index = function(_, k)
          local s = cs()
          if Store.CHAR_KEYS[k] and s and s[k] ~= nil then return s[k] end
          return a.settings[k]
        end,
        __newindex = function(_, k, v) Store.Set(k, v) end,
      })
    end
    return Store.view
  end
  local s = a.settings
  local include = setmetatable({}, { __index = function(_, k) local v = s.include and s.include[k]; if v == nil then return Store.DEFAULT_INCLUDE[k] end return v end })
  return setmetatable({ include = include }, { __index = function(_, k) local v = s[k]; if v == nil then return Store.DEFAULTS[k] end return v end })
end

-- Changes a setting: this character's own for CHAR_KEYS (and the account's, the default for characters set up
-- later), else the account's.
function Store.Set(key, value)
  local a, c = Store.account, Store.char
  if Store.CHAR_KEYS[key] and c and c.settings then c.settings[key] = value end
  a.settings[key] = value
end

-- Clears this character's completionist record (manual marks, observed turn-ins, ignored list, last route).
-- The account settings stay. Returns the old record so the caller can offer an undo for this session.
function Store.ResetChar(char)
  local old = char.completionist
  local c = {}
  char.completionist = c
  migrate(c, CHAR_STEPS, Store.account)
  Store.char = c
  return old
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
        if c.settings and c.settings.include then c.settings.include[k] = not excluded end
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
  local a, c = Store.account, Store.char
  a.settings.include[kind] = on and true or false
  if c and c.settings and c.settings.include then c.settings.include[kind] = on and true or false end
  a.touchedKinds = a.touchedKinds or {}
  a.touchedKinds[kind] = true
end
