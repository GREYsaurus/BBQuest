-- BB Quest: data layout and shared constants
-- Copyright (C) 2026 BB Quest contributors. Completionist logic adapted from Questwarden (C) 2026 GREYsaurus.
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Quest, NPC, object and item records are positional arrays (QuestieSource.lua converts QuestieDB's records into
-- them) to keep memory low. These constants name the positions.
-- Unknown is nil everywhere: a missing level, position or restriction is never replaced by a guess.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ

BBQ.Schema = {
  QUEST = {
    name = 1, reqLevel = 2, level = 3, races = 4, classes = 5, startNpcs = 6, startObjects = 7, startItems = 8,
    endNpcs = 9, endObjects = 10,
    objectives = 11,   -- { c = {npc..} kill, k = {npc..} kill credit, o = {object..}, i = {item..}, r = {faction, value},
                       --   t = { text, { [uiMap] = { {x, y}, ... } } } exploration area }
    preAll = 12, preAny = 13, -- every quest of preAll AND at least one of preAny must be turned in
    exclusive = 14,    -- quests that close this one once taken or done (mutually exclusive branches)
    next = 15, breadcrumbFor = 16, specialFlags = 17, maxLevel = 18,
    sort = 19,         -- QuestieDB zone/sort: AreaTable id (> 0) or QuestSort (< 0: class, profession, seasonal ...)
    reqSkill = 20, reqRep = 21, sourceItem = 22, reqSource = 23, questFlags = 24, timeLimit = 25, text = 26,
    trigger = 27,      -- the event objective's text ("Escort Miran to the excavation site"), from triggerEnd
  },
  NPC = { name = 1, minLevel = 2, maxLevel = 3, rank = 4, area = 5, spawns = 6, friendly = 7 }, -- spawns: { [uiMap] = { {x,y} } }
  OBJECT = { name = 1, area = 2, spawns = 3 },
  -- itemDrops: items this one comes out of (containers); questRewards: quests that give it
  ITEM = { name = 1, npcDrops = 2, objectDrops = 3, startQuest = 4, vendors = 5, questRewards = 6, itemDrops = 7 },
  SPECIAL_FLAG_REPEATABLE = 1,
  QUEST_FLAG_PARTY_ACCEPT = 2, -- escort / scripted event (cmangos questFlags)
  RANK = { [0] = "normal", [1] = "elite", [2] = "rare elite", [3] = "boss", [4] = "rare" },
  -- QuestSort ids (negative "zone" of QuestieDB records) with a meaning for routing
  SORT_PVP = { [-25] = true },
  SORT_SEASONAL = { [-22] = true, [-364] = true, [-366] = true, [-369] = true, [-370] = true, [-374] = true,
                    [-375] = true, [-376] = true, [-1002] = true, [-1003] = true, [-41] = true },
  SORT_PROFESSION = { [-24] = true, [-101] = true, [-121] = true, [-181] = true, [-182] = true, [-201] = true,
                      [-264] = true, [-304] = true, [-324] = true },
  -- class QuestSort ids -> class id (UnitClass): class quests whose record names no class mask
  SORT_CLASS = { [-61] = 9, [-81] = 1, [-82] = 7, [-141] = 2, [-161] = 8, [-162] = 4, [-261] = 3, [-262] = 5,
                 [-263] = 11 },
  -- QuestSort ids WoW Forever added for ordinary quests (Questie's lookupQuestCategories): Camping (The Great Outdoors,
  -- The Adventurer, Camping 101) and Night Elf. Not world events, whatever the "negative sort, no class" rule says.
  SORT_ORDINARY = { [-666] = true, [-676] = true },
  -- Alterac Valley, Warsong Gulch, Arathi Basin, Darkspear Islands (WoW Forever's own battleground)
  PVP_AREAS = { [2597] = true, [3277] = true, [3358] = true, [16606] = true },
  NONE = "__bbq_none__", -- override value meaning "this field is empty" (never written by the converter)
}

-- Route step kinds as shown (the next-step frame's header, the Route view's tooltips).
BBQ.STEP_KIND_TEXT = { pickup = "Pick up", getitem = "Get item", work = "Objectives", turnin = "Turn in",
                       flight = "Flight point", sethearth = "Hearthstone" }

-- The quest states (Core/Eligibility.lua) as shown.
BBQ.STATE_TEXT = {
  completed = "Completed", inprogress = "In your quest log", ready = "Ready to turn in", available = "Available",
  blocked_prereq = "Needs a prerequisite", blocked_level = "Later (level)", ineligible = "Not for this character",
  excluded = "Excluded by your settings", unavailable = "Unavailable (other branch or closed)",
  unknown = "Completion unknown", missing = "Missing data",
}
-- Professions by skill line id (English names, as the client's skill list shows them), and the profession QuestSort
-- ids of quests that name no required skill.
BBQ.PROFESSIONS = {
  [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
  [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking",
  [129] = "First Aid", [356] = "Fishing", [755] = "Jewelcrafting",
}
BBQ.SORT_SKILL = { [-24] = 182, [-101] = 356, [-121] = 164, [-181] = 171, [-182] = 165, [-201] = 202, [-264] = 197,
                   [-304] = 185, [-324] = 129 }
-- Content kinds that can be included or excluded from routing (counted either way).
BBQ.KINDS = { "dungeon", "raid", "group", "pvp", "repeatable", "seasonal", "event", "profession", "reputation" }
BBQ.KIND_TEXT = {
  dungeon = "Dungeon", raid = "Raid", group = "Group/elite", pvp = "PvP", repeatable = "Repeatable",
  seasonal = "Seasonal", event = "Event/special", profession = "Profession", reputation = "Reputation",
}
