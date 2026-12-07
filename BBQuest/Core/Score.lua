-- BB Quest: route scoring
-- SPDX-License-Identifier: GPL-3.0-only
--
-- Each candidate action (pick up, work on an area, turn in) gets a COST; the planner takes the cheapest.
-- Every term is normalized to 0..1 before weighting, so weights compare like with like (yards and levels never
-- meet raw):
--   level      L = (action level - lowest open level) / LEVEL_SPAN, clamped        (lower-level first)
--   travel     T = yards / (yards + TRAVEL_HALF, or the preset's half); 1 when the route is unknown   (nearby first)
--   difficulty D = (level above the character) / DIFF_SPAN + 0.5 for elite targets, clamped
--   shared     S = 1 - 1/n, n = quests this action advances together               (bonus)
--   batch      B = 1 - 1/(1+k), k = other pickups / turn-ins at the same spot       (bonus)
--   chain      C = min(1, unlocked follow-ups / 2)                                  (bonus)
--   stability  St = 1 for the action the previous route had here, 0.5 if it was in that route (bonus)
--   experience X = v / 2, clamped; v = the quests' experience against a typical quest of your level (Leveling.lua);
--                0.5 when not known. Only the Leveling (beta) preset weighs it (wX)                  (bonus)
--   cost = wL*L + wT*T + wD*D + UNKNOWN*(route unknown) - wS*S - wB*B - wC*C - wSt*St - wX*X
-- Presets change the weights and the level band (how far above the lowest open level work may be considered).
local _, ns = ...
ns.BBQ = ns.BBQ or {}
local BBQ = ns.BBQ
local U = BBQ.Util

local Score = {}
BBQ.Score = Score

Score.LEVEL_SPAN = 10
Score.TRAVEL_HALF = 500   -- yards at which the travel term is 0.5
Score.DIFF_SPAN = 5
Score.UNKNOWN_ROUTE = 1.0 -- extra cost when the travel cost is unknown (work there only when nothing else is left)
Score.STABILITY_MARGIN = 0.10 -- the previous first step stays while it costs at most this much more than the best

Score.PRESETS = {
  -- Strict lower-level-first: narrow band, level dominates; dependencies and shared work still respected.
  strict = { band = 2, wL = 4.0, wT = 0.8, wD = 1.0, wS = 0.6, wB = 0.4, wC = 0.3, wSt = 0.15 },
  -- Balanced completionist (default): lower levels first, but nearby work within the band wins over far trips.
  balanced = { band = 5, wL = 1.5, wT = 1.5, wD = 1.0, wS = 1.0, wB = 0.6, wC = 0.5, wSt = 0.15 },
  -- Travel-efficient within the difficulty limits: wide band, distance dominates.
  travel = { band = 8, wL = 0.6, wT = 2.5, wD = 1.0, wS = 1.2, wB = 0.8, wC = 0.5, wSt = 0.15 },
  -- Leveling (beta): experience for the walk. Quests far below you are not picked up (Leveling.lua), quests that give
  -- more experience win, travel weighs most, level least. Weights first picked offline from the experience per yard
  -- of 60-step routes: an Orc at 6 and 12 in Durotar, at 14 and 18 from the Crossroads. Since retuned
  -- over 28 zones from 6 to 59, both factions: the walk to earn the same quest experience. Travel keeps growing with
  -- the distance (half 1000 yards, not 500: a 5,000-yard trip to Thunder Bluff for one delivery cost hardly more than
  -- a 2,000-yard one) and a pickup counts the walk its quest takes (Leveling.Efficiency).
  leveling = { band = 8, wL = 0.5, wT = 5.0, half = 1000, wD = 1.2, wS = 1.2, wB = 0.8, wC = 0.5, wSt = 0.15, wX = 3.0,
    leveling = true },
}
Score.PRESET_TEXT = { strict = "Strict lower level first", balanced = "Balanced completionist", travel = "Travel-efficient",
  leveling = "Leveling (beta)" }
Score.PRESET_ORDER = { "strict", "balanced", "travel", "leveling" }

function Score.Preset(name) return Score.PRESETS[name] or Score.PRESETS.balanced end

function Score.Level(level, lowest)
  if not level or not lowest then return 0.5 end -- unknown level: middle, not "easiest"
  return U.Clamp((level - lowest) / Score.LEVEL_SPAN, 0, 1)
end
function Score.Travel(yards, half)
  if yards == nil then return 1 end
  half = half or Score.TRAVEL_HALF
  return yards / (yards + half)
end
function Score.Difficulty(level, charLevel, elite)
  local d = 0
  if level and charLevel then d = U.Clamp((level - charLevel) / Score.DIFF_SPAN, 0, 1) end
  if elite then d = d + 0.5 end
  return U.Clamp(d, 0, 1)
end
function Score.Shared(n) return (n and n > 1) and (1 - 1 / n) or 0 end
function Score.Batch(k) return (k and k > 0) and (1 - 1 / (1 + k)) or 0 end
function Score.Chain(k) return U.Clamp((k or 0) / 2, 0, 1) end
function Score.XP(v) if v == nil then return 0.5 end return U.Clamp(v / 2, 0, 1) end

-- terms = { L, T, D, S, B, C, St, unknown = bool } -> cost (rounded: deterministic comparisons)
function Score.Combine(terms, w)
  local cost = w.wL * terms.L + w.wT * terms.T + w.wD * terms.D
    - w.wS * terms.S - w.wB * terms.B - w.wC * terms.C - w.wSt * (terms.St or 0) - (w.wX or 0) * (terms.X or 0)
  if terms.unknown then cost = cost + Score.UNKNOWN_ROUTE end
  return U.Round(cost, 6)
end

-- Deterministic order of two scored candidates: cost, then kind (turn-in, pick-up, get item, work, flight point,
-- hearthstone), then key.
local KIND_ORDER = { turnin = 1, pickup = 2, getitem = 3, work = 4, flight = 5, sethearth = 6 }
function Score.Before(a, b)
  if a.cost ~= b.cost then return a.cost < b.cost end
  if a.kind ~= b.kind then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
  return a.key < b.key
end
