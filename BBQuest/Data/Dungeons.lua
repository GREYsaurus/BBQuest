-- BB Quest: dungeon and raid quest membership
-- SPDX-License-Identifier: GPL-3.0-only
--
-- { name, raid, minLevel, { quest ids } }. Taken once from OneForAll_Forever 6.2.13's dungeon lists (Data/Dungeons,
-- GPL-3.0-or-later), whose quest ids come from QuestieDB Forever. minLevel is OneForAll's grouping level for the
-- dungeon, used here only to hold dungeon quests back until that level; it is not a verified entry requirement.
-- Used to classify quests as "dungeon" / "raid" (not routed unless switched on) - see Runtime.lua dungeonQuests().
-- Checked on 2026-11-24 against Wowhead's WoW Forever guide "Every Dungeon Quest" (quest ids per dungeon, read by
-- hand). Added from it, as their work is inside the dungeon (no place outside in the data): A Moon-Kissed Blade
-- (Deadmines; also Shadowfang Keep for its ingot, see DUNGEON_PARTS below), Gnogaine (Gnomeregan; its phials can be filled outside), Rituals of Power (SM Library), The Drowned
-- City / Take Two With Water / Magics of the Drowned City, both Krol'dok Moulding quests (started by Tunk's drop) and
-- Eye of the Emberseer (UBRS). Left as they are: quests the guide lists and these lists do not (chain steps and
-- follow-ups, already routed through the run's chains) and the other way round (chain starters kept here), except
-- Old Fire-Eye (95140), taken out of the Deadmines: an elite worgen near the gates of Gilneas in Silverpine Forest
-- (Wowhead's quest page), the end of A Moon-Kissed Blade's chain, not done in any dungeon.
local _, ns = ...
ns.DUNGEON_QUESTS = {
  { "Hall of Thanes", false, 13, { 96393, 96394, 96395, 96403, 98423 } },
  { "Ragefire Chasm", false, 13, { 5722, 5723, 5724, 5725, 5728, 5761 } },
  { "Ruins of Lordaeron", false, 15, { 92401, 92415, 92421, 92422, 95189, 95195, 95204, 95216, 95250, 97288, 97289, 97291, 97292 } },
  { "The Deadmines", false, 15, { 166, 167, 168, 214, 373, 2040, 92753, 95036 } },
  { "Wailing Caverns", false, 17, { 914, 959, 962, 1486, 1487, 1491, 3369, 3370, 6981 } },
  { "Shadowfang Keep", false, 20, { 1013, 1014, 1098, 1654, 1740, 78261, 95036 } },
  { "Blackfathom Deeps", false, 22, { 971, 1198, 1199, 1200, 1275, 1740, 6561, 6562, 6563, 6564, 6565, 6921, 6922 } },
  { "The Stockade", false, 25, { 377, 378, 386, 387, 388, 391 } },
  { "Excavation Site: Wetlands", false, 26, { 95646, 95647, 95663, 95664, 95682, 95697, 95737, 95772, 95795, 95809, 95810, 98815, 98823, 98824 } },
  { "City of Dalaran", false, 28, { 92432, 92456, 92457, 92458, 92459, 92489, 96984, 96986, 96987, 96988 } },
  { "Gnomeregan", false, 29, { 2841, 2843, 2904, 2922, 2924, 2928, 2929, 2930, 2926, 2945, 2947, 2948, 2949, 2950, 2951, 2962, 80325 } },
  { "Razorfen Kraul", false, 29, { 1101, 1102, 1109, 1142, 1144, 1221, 6522, 79360, 96264 } },
  { "Scarlet Monastery: Graveyard", false, 30, { 1051, 1113, 79946 } },
  { "Scarlet Monastery: Library", false, 33, { 1049, 1050, 1053, 1160, 1394, 1951, 78676, 96800 } },
  { "The Drowned City", false, 35, { 95775, 95776, 95787, 95788, 95789, 95791, 95798, 95799, 96078, 96774, 97130 } },
  { "Scarlet Monastery: Armory", false, 36, { 1048, 1053 } },
  { "Razorfen Downs", false, 37, { 3341, 3523, 3525, 3636, 6521, 6626, 93604, 96773, 97196 } },
  { "Scarlet Monastery: Cathedral", false, 38, { 1048, 1053 } },
  { "Krol'dok Stronghold", false, 40, { 94968, 94972, 94973, 94975, 94980, 94982, 94983, 94984, 94998, 96771 } },
  { "Uldaman", false, 41, { 17, 704, 709, 721, 722, 1139, 1360, 1956, 2198, 2200, 2201, 2202, 2204, 2240, 2278, 2279, 2280, 2283, 2284, 2339, 2342, 2361, 2398, 2418 } },
  { "Zul'Farrak", false, 44, { 2768, 2769, 2770, 2846, 2861, 2865, 2936, 2991, 3042, 3527, 80411, 96770, 96775 } },
  { "Maraudon", false, 46, { 7028, 7029, 7041, 7044, 7046, 7064, 7065, 7066, 7067, 7068, 7070, 93404, 96776 } },
  { "Alcaz Prison", false, 48, { 95262, 95309, 95454, 96332, 96334, 96335, 96381, 96772 } },
  { "The Temple of Atal'Hakkar", false, 50, { 1445, 1446, 1475, 3373, 3446, 3447, 3528, 4143, 4146, 8232, 8236, 8253, 8257, 8413, 8415, 8417, 8418, 8422, 8425, 9053 } },
  { "Blackrock Depths", false, 52, { 3802, 3906, 3907, 3981, 4003, 4024, 4063, 4081, 4082, 4083, 4123, 4126, 4132, 4134, 4136, 4201, 4241, 4262, 4263, 4286, 4295, 4322, 4341, 4362, 7201, 7604, 7848, 97197 } },
  { "Dire Maul: East", false, 54, { 5526, 7441, 7463, 7488, 7489, 7581, 96076 } },
  { "Blackmaw Hold", false, 55, { 92066, 92069, 92070, 92343, 92344, 97173, 97198, 97327, 99187 } },
  { "Lower Blackrock Spire", false, 55, { 4701, 4724, 4729, 4742, 4788, 4862, 4866, 4867, 4903, 4981, 4982, 5001, 5081, 5089, 5306 } },
  { "Dire Maul: North", false, 56, { 1193, 1318, 5518, 5519, 5525, 5528, 7481, 7482, 7483, 7484, 7485, 7498, 7499, 7500, 7501, 7502, 7503, 7504, 7505, 7506, 7703 } },
  { "Dire Maul: West", false, 56, { 7461, 7462, 7507, 7508, 7631, 7877 } },
  { "Scholomance", false, 58, { 4771, 5341, 5343, 5382, 5384, 5466, 5505, 5511, 5515, 5529, 5531, 5582, 7629, 7647, 7668, 8258 } },
  { "Shaper's Terrace", false, 58, { 95790, 95924, 95925, 95926, 95928, 97049 } },
  { "Stratholme", false, 58, { 5122, 5125, 5212, 5213, 5214, 5243, 5251, 5262, 5263, 5281, 5282, 5305, 5307, 5463, 5848, 6163, 8945, 84330 } },
  { "Upper Blackrock Spire", false, 59, { 4734, 4735, 4743, 4764, 4766, 4768, 4974, 5047, 5102, 5127, 5160, 6502, 6569, 6602, 6821, 7761 } },
  { "Barrow Deeps", true, 60, {  } },
  { "Hyjal Summit", true, 60, {  } },
  { "Onyxia's Lair", true, 60, { 7490, 7495, 7635 } },
}

-- Level ranges { min, max } for dungeon suggestions (Core/DungeonRun.lua) and for holding dungeon quests back
-- until `min`. From Wowhead's WoW Forever dungeon guides (2026-11-24, each dungeon's own "...-dungeon-overview-
-- location-rewards" page): min = its "Hard" level, max = its "Easy" level. The level-60 dungeons give no "Easy" level
-- and end at 60; Ragefire Chasm's "Easy" (19) is from the guide "Every Dungeon Quest"; Shaper's Terrace has no guide
-- yet and keeps Wowhead's dungeon level table (58-60). A dungeon is offered from 2 levels below `max` (DR.WINDOW).
-- No faction here: a dungeon is offered to whoever still has quests in it. Raids have no entry: never suggested.
ns.DUNGEON_LEVELS = {
  ["Ragefire Chasm"] = { 9, 19 },
  ["Hall of Thanes"] = { 11, 19 },
  ["The Deadmines"] = { 14, 24 },
  ["Ruins of Lordaeron"] = { 15, 24 },
  ["Wailing Caverns"] = { 15, 24 },
  ["Shadowfang Keep"] = { 18, 28 },
  ["Blackfathom Deeps"] = { 21, 30 },
  ["The Stockade"] = { 22, 30 },
  ["Excavation Site: Wetlands"] = { 22, 29 },
  ["Gnomeregan"] = { 25, 38 },
  ["Razorfen Kraul"] = { 25, 34 },
  ["City of Dalaran"] = { 26, 34 },
  ["Scarlet Monastery: Graveyard"] = { 26, 36 },
  ["Scarlet Monastery: Library"] = { 29, 39 },
  ["The Drowned City"] = { 30, 43 },
  ["Scarlet Monastery: Armory"] = { 32, 42 },
  ["Razorfen Downs"] = { 35, 41 },
  ["Scarlet Monastery: Cathedral"] = { 35, 45 },
  ["Krol'dok Stronghold"] = { 37, 47 },
  ["Uldaman"] = { 37, 47 },
  ["Zul'Farrak"] = { 40, 50 },
  ["Maraudon"] = { 41, 50 },
  ["The Temple of Atal'Hakkar"] = { 46, 54 },
  ["Alcaz Prison"] = { 48, 56 },
  ["Blackrock Depths"] = { 50, 60 },
  ["Dire Maul: East"] = { 52, 60 },
  ["Lower Blackrock Spire"] = { 54, 60 },
  ["Upper Blackrock Spire"] = { 54, 60 },
  ["Dire Maul: North"] = { 54, 60 },
  ["Dire Maul: West"] = { 54, 60 },
  ["Scholomance"] = { 54, 60 },
  ["Stratholme"] = { 54, 60 },
  ["Blackmaw Hold"] = { 55, 60 },
  ["Shaper's Terrace"] = { 58, 60 },
}

-- Quests whose items come from different places: which item comes from which dungeon, so a run lists only the
-- objectives done in its dungeon, and a quest whose part in there is done is not "finish these inside first".
-- { [quest id] = { { item id, dungeon name or nil, quest id it comes from (outside) or nil } } }. An objective that
-- names none of these items is done elsewhere. A Moon-Kissed Blade (Undead paladin), from the comments on Wowhead's
-- quest page (2026-11-24): the lumber from the goblins in the Deadmines, the ingot on the table next to Arugal in
-- Shadowfang Keep, the gem the reward of Seeking the Kor Gem (Zoram Strand, Ashenvale; the naga outside Blackfathom
-- Deeps); Trevan's note is given outside.
ns.DUNGEON_PARTS = {
  [95036] = { { 6994, "The Deadmines" }, { 267361, "Shadowfang Keep" }, { 272448, nil, 95042 } },
}
