-- BB Quest: the class quest run offer
-- SPDX-License-Identifier: GPL-3.0-only
-- popup when a class quest is open or in the log. "Not now" and the X ask again after a level-up or login
-- never in combat. the dungeon offer waits while this is up
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local R = BBQ.Runtime

local Offer = UI.NewOffer({
  name = "BBQuestClassOffer", title = L["Class quest"], icon = "Interface\\Icons\\INV_Misc_Book_11",
  entry = function() return R.ClassOffer() end, key = "id",
  go = { text = L["Route it"], click = function(e) R.StartClassRun(e.id) end,
    tip = L["The route follows only this quest, and what it needs first, wherever it is, until it is done; then the next class quest of its chain. Stop: /bbq class stop"] },
  later = { text = L["Not now"], click = function(e) R.SnoozeClass(e.id) end, tip = L["Ask again after your next level-up."] },
  no = { text = L["No thanks"], click = function(e) R.DeclineClass(e.id) end,
    tip = L["Do not suggest this quest again on this character. /bbq class still lists it."] },
})
BBQ.ClassOffer = Offer

function Offer.Title(e) return e.bag and L["Sleeping bag"] or L["Class quest"] end

-- the popup's text. the sleeping bag chain has its own words: what the bag gives, and the danger on the way
function Offer.Texts(e)
  if e.bag then
    local text
    if e.inLog then
      text = string.format(L["The %s chain is in your quest log. Route only it until you have the bag?"], e.name)
    else
      text = string.format(L["Rush the %s? Route only its quest chain, across several zones, until you have it?"], e.name)
    end
    return text, table.concat({
      L["Resting in it gives up to 3% more experience for two hours. The chain also gives 5 Student Fodder."],
      L["It crosses higher-level zones and, for the Horde, Alliance land with guards near Loch Modan: expect some deaths."],
    }, "\n")
  end
  local text
  if e.ready then
    text = string.format(L["%s is ready to turn in. Route only it until it is done?"], e.name)
  elseif e.inLog then
    text = string.format(L["%s is in your quest log. Route only it until it is done?"], e.name)
  else
    text = string.format(L["%s: a class quest for you. Route only it until it is done?"], e.name)
  end
  local why = { L["Class quests often give a new ability or a strong reward."] }
  if e.level then why[#why + 1] = string.format(L["Quest level %d."], e.level) end
  return text, table.concat(why, "\n")
end
