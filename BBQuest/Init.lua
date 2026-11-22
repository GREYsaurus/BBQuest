-- BB Quest: addon namespace, saved variables, messages, error capture, slash commands
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Loaded first (BBQuest.toc). Everything else hangs off the addon namespace `ns`; the only globals BB Quest creates
-- are its saved variables (BBQuestDB, BBQuestCharDB), the data table BBQuestQuestData (Data/*.lua and the optional
-- BBQuest_QuestData addon), its named frames and the slash commands.
local ADDON, ns = ...
ns.BBQ = ns.BBQ or {}
ns.UI = ns.UI or {}

local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (meta and meta(ADDON, "Version")) or "?"

-- Translations: English only for now. L["text"] returns the text; a locale file can fill ns.L before use.
ns.L = ns.L or setmetatable({}, { __index = function(_, k) return k end })

function ns.Msg(s)
  local out = DEFAULT_CHAT_FRAME or { AddMessage = function(_, t) print(t) end }
  out:AddMessage("|cffe6a83aBB Quest|r: " .. tostring(s))
end

-- Error capture: a failing handler is reported once per tag and kept for /bbq errors; it never breaks the caller.
ns.errors = {}
local reported = {}
function ns.SafeCall(tag, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    ns.errors[#ns.errors + 1] = { tag = tag, err = tostring(err), at = time and time() or 0 }
    if #ns.errors > 50 then table.remove(ns.errors, 1) end
    if not reported[tag] then
      reported[tag] = true
      ns.Msg(string.format("error in %s (/bbq errors): %s", tag, tostring(err)))
    end
  end
  return ok, err
end

-- Saved variables exist once ADDON_LOADED fired for this addon; Runtime.lua loads them at PLAYER_LOGIN.
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  if type(BBQuestDB) ~= "table" then BBQuestDB = {} end
  if type(BBQuestCharDB) ~= "table" then BBQuestCharDB = {} end
  -- window position and minimap button (own table: 0.1.0 left other `window` / `minimap` keys behind)
  if type(BBQuestDB.ui) ~= "table" then BBQuestDB.ui = {} end
  self:UnregisterEvent("ADDON_LOADED")
end)

SLASH_BBQUEST1, SLASH_BBQUEST2 = "/bbq", "/bbquest"
SlashCmdList.BBQUEST = function(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if msg == "errors" then
    if #ns.errors == 0 then ns.Msg("no errors captured") end
    for i, e in ipairs(ns.errors) do ns.Msg(string.format("%d. [%s] %s", i, e.tag, e.err)) end
    return
  end
  if ns.BBQ.Command then ns.SafeCall("bbq-command", ns.BBQ.Command, msg) end
end
