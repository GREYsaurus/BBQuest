-- BB Quest: leftover quest items marked in your bags
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A quest item no quest of yours needs any more (R.leftovers, BBQ.Leftovers) gets a red tint and a red X on its bag
-- slot, in the game's own bags, in Baganator (an icon corner widget, "BB's Tour Guide: throw away", in its Icons
-- settings) and in Bagnon (its item buttons), and a red line in its tooltip. Read-only: it never deletes an item; the
-- next-step frame asks you to throw it away, or to keep it.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local R = BBQ.Runtime

local LU = {}
BBQ.LeftoverUI = LU
LU.X = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
LU.marked = setmetatable({}, { __mode = "k" }) -- every item button marked or looked at: refreshed when the list changes

function LU.IsLeftover(item)
  return item ~= nil and R.leftoverSet ~= nil and R.leftoverSet[item] ~= nil
end

local call = BBQ.Util.Call

-- The red tint and X on an item button, shown or hidden.
function LU.Mark(button, on)
  if not button then return end
  LU.marked[button] = true
  local m = rawget(button, "bbqLeftover")
  if not m then
    if not on then return end
    m = {}
    m.tint = button:CreateTexture(nil, "OVERLAY", nil, 6)
    m.tint:SetTexture("Interface\\Buttons\\WHITE8X8")
    m.tint:SetVertexColor(1, 0.1, 0.1, 0.35)
    m.tint:SetAllPoints(button)
    m.x = button:CreateTexture(nil, "OVERLAY", nil, 7)
    m.x:SetTexture(LU.X)
    m.x:SetSize(16, 16)
    m.x:SetPoint("TOPRIGHT", button, "TOPRIGHT", 2, 2)
    rawset(button, "bbqLeftover", m)
  end
  m.tint:SetShown(on and true or false)
  m.x:SetShown(on and true or false)
end

-- The game's own bags -------------------------------------------------------------------------------------------------

function LU.StockFrames()
  local out = {}
  if ContainerFrameCombinedBags then out[#out + 1] = ContainerFrameCombinedBags end
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local f = _G["ContainerFrame" .. i]
    if f then out[#out + 1] = f end
  end
  return out
end

function LU.StockButtons(f)
  local out = {}
  if type(f.EnumerateValidItems) == "function" then
    local ok, it, st, k = pcall(f.EnumerateValidItems, f)
    if ok and type(it) == "function" then
      for _, b in it, st, k do out[#out + 1] = b end
      return out
    end
  end
  local name = f.GetName and f:GetName()
  if name then
    for j = 1, 40 do
      local b = _G[name .. "Item" .. j]
      if b then out[#out + 1] = b end
    end
  end
  return out
end

function LU.ButtonItem(b)
  local bag = call(b, "GetBagID")
  if bag == nil then local p = b.GetParent and b:GetParent(); bag = p and call(p, "GetID") end
  local slot = call(b, "GetID")
  local C = C_Container or {}
  local get = C.GetContainerItemID or GetContainerItemID
  if bag == nil or not slot or not get then return nil end
  return get(bag, slot)
end

function LU.UpdateStock()
  for _, f in ipairs(LU.StockFrames()) do
    if call(f, "IsShown") then
      for _, b in ipairs(LU.StockButtons(f)) do LU.Mark(b, LU.IsLeftover(LU.ButtonItem(b))) end
    end
  end
end

-- Baganator: an icon corner widget (Baganator.API) ----------------------------------------------------------------------

function LU.HookBaganator()
  local API = Baganator and Baganator.API
  if LU.baganator or not (API and API.RegisterCornerWidget) then return end
  LU.baganator = true
  pcall(API.RegisterCornerWidget, L["BB's Tour Guide: throw away"], "bbquest_leftover",
    function(_, details) return LU.IsLeftover(details and details.itemID) end,
    function(itemButton)
      local t = itemButton:CreateTexture(nil, "OVERLAY")
      t:SetTexture(LU.X)
      t:SetSize(16, 16)
      return t
    end,
    { corner = "top_right", priority = 1 })
end

-- Bagnon: its item buttons update their border; the mark follows ----------------------------------------------------------

local function bagnonItem(b)
  local info = rawget(b, "info")
  return info and info.itemID
end
function LU.HookBagnon()
  local Item = Bagnon and Bagnon.Item
  if LU.bagnon or not (Item and type(Item.UpdateBorder) == "function" and hooksecurefunc) then return end
  LU.bagnon = true
  hooksecurefunc(Item, "UpdateBorder", function(b)
    rawset(b, "bbqBagnon", true)
    LU.Mark(b, LU.IsLeftover(bagnonItem(b)))
  end)
end

-- Every marked button again (the list changed), then the bag addons -------------------------------------------------

function LU.Refresh()
  for b in pairs(LU.marked) do
    if rawget(b, "bbqBagnon") then LU.Mark(b, LU.IsLeftover(bagnonItem(b))) end
  end
  LU.UpdateStock()
  local API = Baganator and Baganator.API
  if LU.baganator and API and API.RequestItemButtonsRefresh then pcall(API.RequestItemButtonsRefresh) end
end

-- Tooltip: a red line on a leftover ---------------------------------------------------------------------------------------

function LU.TooltipLine(tt, item)
  local e = item and R.leftoverSet and R.leftoverSet[item]
  if not e or not tt or not tt.AddLine then return false end
  tt:AddLine(L["BB's Tour Guide: no quest of yours needs this any more"], 1, 0.25, 0.25, true)
  tt:AddLine(R.LeftoverReason(e), 0.8, 0.8, 0.8, true)
  if tt.Show then tt:Show() end
  return true
end

function LU.HookTooltip()
  if LU.tooltip then return end
  LU.tooltip = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      ns.SafeCall("bbq-leftover-tip", LU.TooltipLine, tt, data and data.id)
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      ns.SafeCall("bbq-leftover-tip", LU.TooltipLine, tt, id)
    end)
  end
end

-- Throw away: your click on the next-step frame's button, then the game's question; only your Yes deletes, one bag
-- slot at a time (the whole stack in it). Never in combat. The game allows deleting an item only from a click.

-- The first bag slot with this item: bag, slot.
function LU.FindSlot(item)
  local C = C_Container or {}
  local slots = C.GetContainerNumSlots or GetContainerNumSlots
  local get = C.GetContainerItemID or GetContainerItemID
  if not (item and slots and get) then return nil end
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, slots(bag) or 0 do
      if get(bag, slot) == item then return bag, slot end
    end
  end
end

local function stackIn(bag, slot)
  local info = C_Container and C_Container.GetContainerItemInfo
  local i = info and info(bag, slot)
  return type(i) == "table" and i.stackCount or 1
end

-- With a controller, a press on an add-on button is not a hardware click, and the game blocks an add-on deleting an
-- item without one (ADDON_ACTION_BLOCKED from Delete, the item possibly left on the cursor). The player throws it
-- away from the bags instead; the red X shows which one.
local function padInUse()
  local W = ns.UI and ns.UI.W
  return W and W.GamePad and W.GamePad() or false
end

-- Deletes the stack in the first slot holding the item, after the question. Returns true when deleted.
function LU.Delete(item)
  if padInUse() then return false end
  if InCombatLockdown and InCombatLockdown() then ns.Msg(L["Not in combat: throw it away afterwards."]) return false end
  local bag, slot = LU.FindSlot(item)
  if not bag then return false end
  local cursor = GetCursorInfo and GetCursorInfo()
  if cursor then ns.Msg(L["Put down what you are holding first."]) return false end
  local pickup = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
  if not (pickup and DeleteCursorItem) then return false end
  pickup(bag, slot)
  local kind, id = GetCursorInfo()
  if kind ~= "item" or id ~= item then
    if ClearCursor then ClearCursor() end
    return false
  end
  DeleteCursorItem()
  return true
end

function LU.ThrowAway(item)
  local e = item and R.leftoverSet and R.leftoverSet[item]
  if not e then return false end
  if InCombatLockdown and InCombatLockdown() then ns.Msg(L["Not in combat: throw it away afterwards."]) return false end
  local bag, slot = LU.FindSlot(item)
  if not bag then return false end
  local W = ns.UI and ns.UI.W
  if not (W and W.Confirm) then return false end
  local n = stackIn(bag, slot)
  local label = n > 1 and string.format("%s (%d)", e.name, n) or e.name
  if padInUse() then
    ns.Msg(string.format(L["With a controller, throw away %s from your bags (it has a red X): the game does not let add-ons delete items on a controller press."], label))
    return true
  end
  -- its own window, not the game's StaticPopup (taints the gamepad interface: W.Confirm)
  W.Confirm(string.format(L["Throw away %s? You can't undo this."], label),
    function() ns.SafeCall("bbq-throw-away", LU.Delete, item) end)
  return true
end

-- Wiring --------------------------------------------------------------------------------------------------------------

local lastKey
local function changed()
  local key = R.LeftoverKey and R.LeftoverKey() or ""
  if key == lastKey then return end
  lastKey = key
  LU.Refresh()
end

function LU.Init()
  LU.HookTooltip()
  LU.HookBaganator()
  LU.HookBagnon()
  for _, f in ipairs(LU.StockFrames()) do
    if f.HookScript then f:HookScript("OnShow", function() ns.SafeCall("bbq-leftover-bags", LU.UpdateStock) end) end
    if type(f.UpdateItems) == "function" and hooksecurefunc then
      hooksecurefunc(f, "UpdateItems", function() ns.SafeCall("bbq-leftover-bags", LU.UpdateStock) end)
    end
  end
  if type(ContainerFrame_Update) == "function" and hooksecurefunc then
    hooksecurefunc("ContainerFrame_Update", function() ns.SafeCall("bbq-leftover-bags", LU.UpdateStock) end)
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:SetScript("OnEvent", function(_, event, name)
  if event == "PLAYER_LOGIN" then ns.SafeCall("bbq-leftover-init", LU.Init)
  elseif event == "ADDON_LOADED" and (name == "Baganator" or name == "Bagnon") then
    ns.SafeCall("bbq-leftover-init", name == "Baganator" and LU.HookBaganator or LU.HookBagnon)
  elseif event == "BAG_UPDATE_DELAYED" then
    ns.SafeCall("bbq-leftover-bags", LU.UpdateStock)
  end
end)
R.OnUpdate(function() ns.SafeCall("bbq-leftover-refresh", changed) end)
