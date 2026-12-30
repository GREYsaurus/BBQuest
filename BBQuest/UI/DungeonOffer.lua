-- BB Quest: the dungeon-run offer
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A small popup from 2 levels below a dungeon's top level until that level (Core/DungeonRun.lua), only while
-- dungeon quests are switched on in Settings and no run is going:
--   Route it   - the route follows that dungeon's quests and the quests leading to them, on any map (R.StartRun);
--   Not now    - asks again after your next level-up or login;
--   No thanks  - never asks about this dungeon again on this character (`/bbq dungeon <name>` still starts a run).
-- The X is "Not now".
-- It never shows in combat; the next route update after combat shows it.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local R = BBQ.Runtime

local Offer = UI.NewOffer({
  name = "BBQuestDungeonOffer", title = L["Dungeon before you outlevel it"], icon = "Interface\\Icons\\INV_Misc_Key_03",
  entry = function() return R.DungeonOffer() end, key = "name",
  go = { text = L["Route it"], click = function(e) R.StartRun(e.name) end,
    tip = L["The route follows this dungeon's quests and the quests that lead to them, wherever they are, until they are done. Stop: /bbq dungeon stop"] },
  later = { text = L["Not now"], click = function(e) R.SnoozeDungeon(e.name) end, tip = L["Ask again after your next level-up."] },
  no = { text = L["No thanks"], click = function(e) R.DeclineDungeon(e.name) end,
    tip = L["Do not suggest this dungeon again on this character. /bbq dungeon <name> still routes it."] },
})
BBQ.DungeonOffer = Offer

-- Dungeons inside the other faction's city: a warning for that faction. The Hall of Thanes is in
-- Ironforge, so the Horde die to its guards on the way and corpse run in.
Offer.ENEMY_CITY = {
  ["Hall of Thanes"] = { faction = "Horde", text = "The Hall of Thanes is inside Ironforge: as Horde, expect to die to the city guards and corpse run in to reach it." },
}

-- The popup's text for an offer: { text, why }.
function Offer.Texts(e)
  local text = string.format(L["%s: you will soon outlevel it. Do its quests now?"], e.name)
  local why = {}
  for _, w in ipairs(e.why or {}) do why[#why + 1] = w end
  local enemy = Offer.ENEMY_CITY[e.name]
  if enemy and UnitFactionGroup and UnitFactionGroup("player") == enemy.faction then why[#why + 1] = L[enemy.text] end
  return text, table.concat(why, "\n")
end
