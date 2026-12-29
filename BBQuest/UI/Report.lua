-- BB Quest: "report a problem" - a copyable text about one quest, ready to paste into a CurseForge comment
-- SPDX-License-Identifier: GPL-3.0-only
--
-- WoW addons cannot write to the clipboard, so the text is shown selected in an edit box: Ctrl+C copies it.
-- The text names the quest, the step, where you stand and your level, race and class; never your name or realm. It ends
-- with the quest state as numbers (Core/Snapshot.lua: completed quests, quest log counts, settings), so the route
-- can be planned again offline.
local _, ns = ...
local BBQ = ns.BBQ
local L = ns.L
local UI = ns.UI
local Wg = UI.W
local TH = Wg.THEME

local popup

local function create()
  local f = Wg.Panel("BBQuestReport", UIParent, 460, 300)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  Wg.TitleBar(f, L["Report a problem"], Wg.BUG)
  Wg.CloseButton(f, function() f:Hide() end)
  local hint = Wg.Text(f, "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", 12, -(Wg.TITLE_H + 10)); hint:SetPoint("RIGHT", -12, 0)
  hint:SetText(L["Press Ctrl+C to copy, then paste it into #bug-reports on the guide's Discord (discord.gg/2e2tkJx5k5), a CurseForge comment or a GitHub issue (GREYsaurus/BBQuest), and add what looks wrong."])
  Wg.TextColor(hint, TH.muted)
  local box = Wg.Box(f)
  box:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", -2, -8); box:SetPoint("BOTTOMRIGHT", -10, 40)
  local scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 6, -6); scroll:SetPoint("BOTTOMRIGHT", -26, 6)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetAutoFocus(false)
  if edit.SetMaxLetters then edit:SetMaxLetters(0) end -- no limit: the quest state line can run to thousands of characters
  edit:SetFontObject(ChatFontNormal or "GameFontHighlightSmall")
  Wg.TextColor(edit, TH.plain)
  edit:SetWidth(400)
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  -- keep the text as written: typing is undone, so a stray key cannot spoil the report
  edit:SetScript("OnTextChanged", function(self, user) if user and f.text then self:SetText(f.text); self:HighlightText() end end)
  scroll:SetScrollChild(edit)
  f.edit = edit
  local done = UI.makeButton(f, L["Close"], 90, 22)
  done:SetPoint("BOTTOMRIGHT", -10, 10)
  done:SetScript("OnClick", function() f:Hide() end)
  if UISpecialFrames then table.insert(UISpecialFrames, "BBQuestReport") end
  return f
end

-- Shows the report for a quest (default: the quest of the next step).
function UI.ShowReport(id)
  local R = BBQ.Runtime
  local text, why = R.ReportText(id)
  if not text then
    print("|cff33ff99BB's Tour Guide|r: " .. tostring(why))
    return
  end
  popup = popup or create()
  popup.text = text
  popup.edit:SetText(text)
  popup:SetScale(Wg.ClampScale(popup, UI.WindowScale()))
  popup:Show()
  Wg.CopyFocus(popup.edit)
end
