-- BB Quest: hand-maintained WoW Forever corrections (layer 2 of 3)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Quest data comes from the installed QuestieDB addon (its Forever data, with its own corrections). Where WoW Forever
-- differs and the difference is VERIFIED, add an entry here. Never bulk-copy from a website: one entry per checked
-- fact, with where it was checked.
--
-- Entry format (Core/Model.lua compiles these; bad entries are reported by /bbq validate):
--   { kind = "quest"|"npc"|"object"|"item", id = <number>,
--     field = "<name from Schema.lua>", value = <new value>,      -- one field, or
--     record = { <positional record, Schema.lua layout> },         -- a whole new record (a Forever-only quest)
--     source = "where this was verified (required; entries without it are ignored)",
--     reason = "what was wrong",
--     verified = "YYYY-MM-DD in game, character level/race" }      -- optional, but please
-- Use BBQ.Schema.NONE as `value` to clear a field (e.g. a prerequisite Forever removed).
-- Example (not active):
--   { kind = "quest", id = 788, field = "reqLevel", value = 1, source = "in game, Valley of Trials",
--     reason = "example only", verified = "2026-11-21" },
local _, ns = ...
ns.BBQ = ns.BBQ or {}
ns.BBQ.FOREVER_OVERRIDES = {
  -- In Search of Thaelrid: QuestieDB's Forever record has no race mask (0) and its giver, Dawnwatcher Shaedlass in
  -- Darnassus, is marked friendly to both factions, so a Horde character was sent to Darnassus for it. The rest of
  -- the chain (Twilight Falls 1199, Blackfathom Villainy 1200) has the Alliance mask; this takes the same one.
  { kind = "quest", id = 1198, field = "races", value = 4294967373,
    source = "QuestieDB Forever data: the chain's other quests (1199, 1200) carry this Alliance mask; giver in Darnassus",
    reason = "race mask missing (0): offered to the Horde",
    verified = "2026-11-27 seen in game: a level 29 Undead Paladin (Horde) was routed to Darnassus for it" },
  -- Zephras Isle's Horde side (the Windshapers): QuestieDB's Forever data gives these two the Tauren-only mask (32),
  -- so no other Horde race was offered them. Take the mask of the zone's other Horde quests (Horde races plus the
  -- Windshaper Skyborne's bit). Confront Lorthuna's Alliance twin is 93835 (High Order).
  { kind = "quest", id = 92646, field = "races", value = 8589934770,
    source = "Wowhead WoW Forever quest=92646 (Horde); in game at Valennia Stormfist",
    reason = "race mask Tauren only (32): not offered to other Horde races",
    verified = "2026-11-29 seen in game: a level 35 Undead Paladin (Horde) was offered it, the guide moved on" },
  { kind = "quest", id = 92700, field = "races", value = 8589934770,
    source = "in game: offered to an Undead at Valennia Stormfist (ends at Ayessa Dawnsinger, Windshapers)",
    reason = "race mask Tauren only (32): not offered to other Horde races",
    verified = "2026-11-29 seen in game: a level 35 Undead Paladin (Horde) took it by hand" },
}

-- Quests that only show while you carry an item (the data has no field for it): the route leaves them out until the
-- item is in your bags. [quest id] = { item = <item id>, source = "where this was checked" }.
ns.BBQ.NEEDS_CARRIED = {
  -- The Ancient Hilt, a secret chain on Zephras Isle (then Eluvi'ana, 97029): the Ancient Hilt at the Ruins of
  -- Ban'aethal only shows with the Night Watchman's Torch (from Duskwood) out. Without it the quest looked like any
  -- level 1 quest and was routed first, next to a far stronger guard.
  [93161] = { item = 280612, source = "Icy Veins, \"A Torch, an Ancient Sword, and a Secret WoW Forever Players Can't Solve\" (2026-11-11); seen in game 2026-11-27" },
}

-- Quests in the data that no one can take on Forever, though Questie's list does not hide them. Each one checked, with
-- where: [questID] = { reason = shown with the quest, source = where it was checked }.
ns.BBQ.FOREVER_NOT_OFFERED = {
  -- A Taste of Darkness: a quest with no objectives, given and taken by Ada Gelhardt at the Darkened Bank. On Forever,
  -- as in Season of Discovery, Ada is a rune encounter: she fights a Paladin who has found the Charred Note, and
  -- defeating her gives the Rune of Divine Light. Talking to her offers nothing.
  [95771] = {
    reason = "not a quest to take: Ada Gelhardt fights Paladins who have found the Charred Note (a rune encounter)",
    source = "warcraft.wiki.gg Ada Gelhardt (Season of Discovery and Forever); in game 2026-12-07, a level 7 Human "
      .. "Paladin: she offered nothing",
  },
}

-- Quests a giver offers only while you carry an item (like the librarians' book quests, Model.NEEDS_A_BOOK):
-- [questID] = { items = { item ids, any one }, note = what to bring and where it comes from, source = where checked }.
ns.BBQ.FOREVER_NEEDS_ITEM = {
  -- An Apple Treat asks for a Thunder Applejack, which only the Applejack Still (91736, a repeatable at the still at
  -- Elwynn Forest 24.5, 58.0) gives, for a Shiny Red Apple from a general goods vendor. Sergeant De Vries did not
  -- offer it to a level 8 Human Paladin without one. Carrying one also means the still was used, so this holds
  -- whether he waits for the item or for the still.
  [91738] = {
    items = { 247824 },
    note = "offered only while you carry a Thunder Applejack: bring a Shiny Red Apple to the Applejack Still "
      .. "(Elwynn Forest 24.5, 58.0) first",
    source = "QuestieDB Forever data (objective Thunder Applejack 247824, rewarded only by Applejack Still 91736); "
      .. "in game 2026-12-07, a level 8 Human Paladin: not offered without it",
  },
}
