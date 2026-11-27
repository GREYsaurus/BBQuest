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
}
