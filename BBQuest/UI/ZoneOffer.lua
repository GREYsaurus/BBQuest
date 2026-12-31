-- BB Quest: the "next zone" offer (zone by level)
-- SPDX-License-Identifier: GPL-3.0-only
-- popup when it's time to move on (Core/LevelZones.lua): reached the next zone's level, halfway through a big one, or nearly
-- done here. the class quest offer comes first, the dungeon offer waits for this one
--   Move on  finishes this zone's quests in the log, picks up the ones that lead on, then goes there (R.MoveOnZone)
--   Not now  asks again after the next level-up or login. the X does the same
-- never in combat, the next route update after combat shows it
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local R = BBQ.Runtime

local Offer = UI.NewOffer({
  name = "BBQuestZoneOffer", title = L["Next zone"], icon = "Interface\\Icons\\INV_Misc_Map_01",
  entry = function() return R.ZoneOffer() end, key = "map",
  go = { text = L["Move on"], click = function(e) R.MoveOnZone(e.map) end,
    tip = L["First the quests in your log from this zone, and quests that lead to the next one; no other pickups. Then the route takes you there."] },
  later = { text = L["Not now"], click = function() R.SnoozeZone() end, tip = L["Ask again after your next level-up."] },
})
BBQ.ZoneOffer = Offer

-- The popup's text for an offer: { text, why }.
function Offer.Texts(e)
  local model = R.model
  local from = model and model:MapName(e.from) or "?"
  local range = string.format(L["levels %d-%d"], e.min, e.max)
  local text
  if e.back then
    text = string.format(L["Head back to %s (%s) for its quests at your level?"], e.name, range)
  elseif e.reason == "halfway" then
    text = string.format(L["You are halfway through %s. Try %s (%s) for a while? It offers to come back later."], from, e.name, range)
  elseif e.reason == "done" then
    text = string.format(L["%s is nearly done. Move on to %s (%s)?"], from, e.name, range)
  else
    text = string.format(L["You reached %s's level (%s). Move on?"], e.name, range)
  end
  local why = {
    string.format(L["First the quests in your log from %s, and quests that lead to %s; then the route takes you there."], from, e.name),
    string.format(L["%d quests there for your level."], e.count),
  }
  return text, table.concat(why, "\n")
end
