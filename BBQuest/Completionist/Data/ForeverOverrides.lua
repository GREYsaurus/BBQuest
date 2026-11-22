-- BB Quest - Completionist: hand-maintained WoW Forever corrections (layer 2 of 3)
-- SPDX-License-Identifier: GPL-3.0-only
--
-- The packaged data (BBQuest_QuestData) is QuestieDB's Forever data as Questwarden imported it. Where WoW Forever
-- differs and the difference is VERIFIED, add an entry here. Never bulk-copy from a website: one entry per checked
-- fact, with where it was checked.
--
-- Entry format (Completionist/Core/Model.lua compiles these; bad entries are reported by /bbq quests validate):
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
local _, FLT = ...
FLT.BBQ = FLT.BBQ or {}
FLT.BBQ.FOREVER_OVERRIDES = {
}
