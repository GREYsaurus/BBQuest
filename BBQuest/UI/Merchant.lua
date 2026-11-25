-- BB Quest: quest items in the vendor window
-- SPDX-License-Identifier: GPL-3.0-only
--
-- When a vendor window opens, the items a quest in your log still needs (an item objective not finished, that this
-- vendor sells) get a gold glow on their button, on every page, and one chat line says what to buy and for which
-- quest: "Buy here: Toxic Skullcap (Unending Torment)". Read-only: it never buys anything.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local R = BBQ.Runtime

local M = {}
BBQ.Merchant = M

-- The items quests in your log still need: { [itemId] = { name, quest = quest name } }.
function M.Wanted()
  local out = {}
  local model, progress = R.model, R.Progress and R.Progress()
  if not (model and progress and progress.log) then return out end
  for id, e in pairs(progress.log) do
    local q = not e.complete and model:Quest(id)
    for _, item in ipairs(q and q.objectives and q.objectives.i or {}) do
      local it = model:Item(item)
      if it and it.name and progress:ObjectiveFinished(id, it.name) ~= true then
        out[item] = { name = it.name, quest = q.name or ("quest " .. id) }
      end
    end
    -- items to get first (Objectives.For, source: Traditions of the Bluff's four), not in your bags yet, nor what they
    -- are made into
    if q then
      local objs = BBQ.Objectives.For(model, q)
      local function have(item) local n = R.ItemCount(item); return n ~= nil and n > 0 end
      local made = false
      for _, o in ipairs(objs) do if o.made and have(o.id) then made = true end end
      for _, o in ipairs(objs) do
        if o.source and not made and o.name and not have(o.id) then
          out[o.id] = { name = o.name, quest = q.name or ("quest " .. id) }
        end
      end
    end
  end
  return out
end

-- The item id at a vendor slot.
function M.SlotItem(index)
  local id = GetMerchantItemID and GetMerchantItemID(index)
  if not id and GetMerchantItemLink then
    local link = GetMerchantItemLink(index)
    id = link and tonumber(link:match("item:(%d+)"))
  end
  return id
end

M.glows = {}
local function glow(button)
  local g = M.glows[button]
  if not g then
    g = button:CreateTexture(nil, "OVERLAY")
    g:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    if g.SetBlendMode then g:SetBlendMode("ADD") end
    local w = (button.GetWidth and button:GetWidth()) or 37
    g:SetSize(w * 1.9, w * 1.9)
    g:SetPoint("CENTER", button, "CENTER", 0, 0)
    local c = ns.UI.W.THEME.gold
    g:SetVertexColor(c[1], c[2], c[3], 1)
    M.glows[button] = g
  end
  return g
end

-- Glows the shown page's buttons of wanted items, and hides the rest. Returns how many glow.
function M.Update()
  local wanted = M.wanted or {}
  local per = MERCHANT_ITEMS_PER_PAGE or 10
  local page = (MerchantFrame and MerchantFrame.page) or 1
  local shown = 0
  for i = 1, per do
    local button = _G["MerchantItem" .. i .. "ItemButton"]
    if button then
      local id = M.SlotItem((page - 1) * per + i)
      local on = id ~= nil and wanted[id] ~= nil and not (MerchantFrame and MerchantFrame.selectedTab == 2) -- not buyback
      if on then glow(button):Show(); shown = shown + 1
      elseif M.glows[button] then M.glows[button]:Hide() end
    end
  end
  M.shown = shown
  return shown
end

-- The vendor window opened: what quests need from this vendor, a chat line, then the glow.
function M.Show()
  M.wanted = M.Wanted()
  local here, seen = {}, {}
  for i = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
    local id = M.SlotItem(i)
    local w = id and M.wanted[id]
    if w and not seen[id] then seen[id] = true; here[#here + 1] = string.format("%s (%s)", w.name, w.quest) end
  end
  if #here > 0 and ns.Msg then ns.Msg(L["Buy here: "] .. table.concat(here, ", ")) end
  M.Update()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_UPDATE")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function(_, event)
  if event == "MERCHANT_SHOW" then ns.SafeCall("bbq-merchant", M.Show)
  elseif event == "BAG_UPDATE_DELAYED" then
    -- bought something with the window open: an item to get first is no longer wanted once it is in your bags
    if MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() then
      ns.SafeCall("bbq-merchant", function() M.wanted = M.Wanted(); M.Update() end)
    end
  else ns.SafeCall("bbq-merchant", M.Update) end
end)
-- page changes and the buyback tab redraw the buttons
for _, fn in ipairs({ "MerchantFrame_UpdateMerchantInfo", "MerchantFrame_Update" }) do
  if hooksecurefunc and type(_G[fn]) == "function" then
    hooksecurefunc(fn, function() ns.SafeCall("bbq-merchant", M.Update) end)
  end
end
