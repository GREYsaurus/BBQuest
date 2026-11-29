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
    verified = "2026-11-27 tester report, level 29 Undead Paladin (Horde) was routed to Darnassus for it" },
  -- Zephras Isle's Horde side (the Windshapers): QuestieDB's Forever data gives these two the Tauren-only mask (32),
  -- so no other Horde race was offered them. Take the mask of the zone's other Horde quests (Horde races plus the
  -- Windshaper Skyborne's bit). Confront Lorthuna's Alliance twin is 93835 (High Order).
  { kind = "quest", id = 92646, field = "races", value = 8589934770,
    source = "Wowhead WoW Forever quest=92646 (Horde), given by the tester; in game at Valennia Stormfist",
    reason = "race mask Tauren only (32): not offered to other Horde races",
    verified = "2026-11-29 tester report, level 35 Undead Paladin (Horde) was offered it, the guide moved on" },
  { kind = "quest", id = 92700, field = "races", value = 8589934770,
    source = "in game: offered to the tester's Undead at Valennia Stormfist (ends at Ayessa Dawnsinger, Windshapers)",
    reason = "race mask Tauren only (32): not offered to other Horde races",
    verified = "2026-11-29 tester report, level 35 Undead Paladin (Horde) took it by hand" },
}

-- Quests that only show while you carry an item (the data has no field for it): the route leaves them out until the
-- item is in your bags. [quest id] = { item = <item id>, source = "where this was checked" }.
ns.BBQ.NEEDS_CARRIED = {
  -- The Ancient Hilt, a secret chain on Zephras Isle (then Eluvi'ana, 97029): the Ancient Hilt at the Ruins of
  -- Ban'aethal only shows with the Night Watchman's Torch (from Duskwood) out. Without it the quest looked like any
  -- level 1 quest and was routed first, next to a far stronger guard.
  [93161] = { item = 280612, source = "Icy Veins, \"A Torch, an Ancient Sword, and a Secret WoW Forever Players Can't Solve\" (2026-11-11); tester report 2026-11-27" },
}
