-- BB Quest: the "next step" frame
-- SPDX-License-Identifier: GPL-3.0-only
--
-- A small movable frame with the first route step, why it was chosen, and buttons: show on map, skip (ignore the
-- quest), open the quest window. Hidden in combat-free states only by the setting; it never acts on its own.
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local R, Store = BBQ.Runtime, BBQ.Store

local NA = { cur = {} } -- cur: what the frame shows: { step } or { zone } (a suggestion)
BBQ.NextAction = NA

local L = ns.L
local KIND = { pickup = "Pick up", work = "Work", turnin = "Turn in" }

local function button(parent, text, w)
  return ns.UI.makeButton(parent, text, w, 20)
end

function NA.Create()
  if NA.frame then return NA.frame end
  local f = CreateFrame("Frame", "BBQuestNextAction", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(320, 96)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    Store.account.settings.nextPos = { p, rp, x, y }
  end)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropColor(0.05, 0.05, 0.06, 0.9)
    f:SetBackdropBorderColor(0.72, 0.5, 0.16, 0.9)
  end
  local pos = Store.account.settings.nextPos
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("TOP", UIParent, "TOP", 0, -120) end

  f.head = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.head:SetPoint("TOPLEFT", 8, -7); f.head:SetPoint("TOPRIGHT", -8, -7); f.head:SetJustifyH("LEFT")
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.text:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -3); f.text:SetPoint("RIGHT", -8, 0); f.text:SetJustifyH("LEFT")
  f.why = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.why:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -3); f.why:SetPoint("RIGHT", -8, 0); f.why:SetJustifyH("LEFT")

  f.map = button(f, L["Map"], 60); f.map:SetPoint("BOTTOMLEFT", 8, 7)
  f.skip = button(f, L["Ignore"], 60); f.skip:SetPoint("LEFT", f.map, "RIGHT", 4, 0)
  f.open = button(f, L["Route"], 60); f.open:SetPoint("LEFT", f.skip, "RIGHT", 4, 0)
  f.map:SetScript("OnClick", function()
    local s, z = NA.cur.step, NA.cur.zone
    if s and s.loc and s.loc.x then ns.ShowOnMap({ mapID = s.loc.map, x = s.loc.x, y = s.loc.y, name = BBQ.Planner.StepText(R.model, s) })
    elseif z and z.point then ns.ShowOnMap({ mapID = z.point.map, x = z.point.x, y = z.point.y, name = z.name .. " - " .. (z.point.who or "") }) end
  end)
  -- "Ignore" for a step; "Go there" when the frame suggests the next zone
  f.skip:SetScript("OnClick", function()
    local s, z = NA.cur.step, NA.cur.zone
    if s then R.SetIgnored(s.quests[1], true)
    elseif z then R.SetTargetZone(z.map) end
  end)
  f.skip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(NA.cur.zone and not NA.cur.step and L["Route to this zone until you arrive (stop: /bbq suggest stop)"]
      or L["Ignore this quest (restore it in the quest window)"], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  f.skip:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.open:SetScript("OnClick", function() ns.UI.Open() end)
  f:Hide()
  NA.frame = f
  return f
end

function NA.Refresh(route)
  local s = Store.Settings()
  if not s.nextAction or not Store.account then if NA.frame then NA.frame:Hide() end return end
  local f = NA.Create()
  local step = route and route.steps[1]
  NA.cur = { step = step }
  f.skip:SetText(L["Ignore"])
  if not R.model then
    f.head:SetText("BB Quest"); f.text:SetText(R.dataError or L["Quest data not loaded."]); f.why:SetText("")
  elseif not step then
    local waiting = route and route.waitingForRoom or 0
    -- nothing left where the route looks: suggest the next zone (not when the log is just full)
    local zone = waiting == 0 and R.Suggestions()[1] or nil
    if zone then
      NA.cur.zone = zone
      f.skip:SetText(L["Go there"])
      f.head:SetText(L["BB Quest - nothing left here"])
      f.text:SetText(L["Next zone: "] .. zone.name)
      f.why:SetText(table.concat(zone.why, " | "))
    else
      f.head:SetText("BB Quest - " .. (BBQ.Score.PRESET_TEXT[s.preset] or s.preset))
      f.text:SetText(L["No route step in the selected zones and level band."])
      f.why:SetText(waiting > 0 and string.format(L["%d quests wait for room in your quest log."], waiting)
        or L["No other zone has quests for you right now (within your level, with a known giver)."])
    end
  else
    f.head:SetText(string.format("BB Quest - %s%s", L[KIND[step.kind]], step.now and "" or (" " .. L["(after earlier steps)"])))
    f.text:SetText(BBQ.Planner.StepText(R.model, step))
    f.why:SetText(table.concat(step.why or {}, " | "))
  end
  local h = 14 + f.head:GetStringHeight() + f.text:GetStringHeight() + f.why:GetStringHeight() + 40
  f:SetHeight(math.max(80, math.min(220, h)))
  f:Show()
end

R.OnUpdate(function(route) NA.Refresh(route) end)
