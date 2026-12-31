# BB's Tour Guide: architecture

BB's Tour Guide is a lightweight quest-completionist guide for **WoW Forever** (Interface 16001, client 1.60.1, Lua 5.1). It
is a standalone addon. Its completionist logic is adapted from **Questwarden** (commit `0fa8ef0`), and its quest data
comes from **QuestieDB**: the user's installed QuestieDB addon (required), read live.

Status: **0.9.12, out of beta.** The logic is tested offline. In game
(2026-11-22) on a level-34 Skyborne druid, a level-1 human paladin and a level-8 Skyborne warrior: completion flags,
quest events, saved data and performance (no stutters) work, as do item-started quests, the new look and the
"quests not offered" fix. 0.3.0 makes QuestieDB required and drops
the packaged quest copy. 0.3.0-beta.2 adds flight paths, the hearthstone, "coming up", vendor and container
item sources and problem reports; flight paths, the hearthstone, "coming up" and problem reports work in game
(2026-11-22, after 0.4.0-beta.2), vendor and container item sources are not checked yet. 0.3.0-beta.3 reads the quest log through
`C_QuestLog`, the only quest-log API on WoW Forever (checked in game).
See [BBQUEST_TESTING.md](BBQUEST_TESTING.md).

## 1. History and decisions

* **0.1.0-alpha.1** was built inside a fork of OneForAll_Forever 6.2.13, which acted as the host: it provided the
  window, tabs, map helpers and every OneForAll feature.
* **0.2.0** removed the host. BB's Tour Guide now has its own small shell:
  * `Init.lua`: namespace, saved variables, error capture and `/bbq`.
  * A single window, a minimap button and a world-map target marker.
  * Two data tables taken once from OneForAll: zone crossings (from Carbonite) and the dungeon quest lists.
* **Name:** called BB Quest until 0.4.0-beta.2, then BB's Tour Guide. Only the shown name changed: the folder
  `BBQuest`, the TOC file, `/bbq`, the saved variables (`BBQuestDB`, `BBQuestCharDB`), the CurseForge project and the
  release zips (`BBQuest-<version>.zip`) keep the old name, so existing installs, settings and updates carry over.
* **License:** GPL-3.0-only, because Questwarden's code is GPL-3.0-only.
* **QuestieDB only.** Quest records are read from the installed QuestieDB addon through its public API
  (`LibQuestieDB`, contract v4). QuestieDB is a required dependency (`## Dependencies` in the TOC). The older
  packaged copy (`BBQuest_QuestData`) was removed in 0.3.0: it lagged QuestieDB and left Forever's new races out.
* **Geometry is the guide's own:** map rectangles, area-to-map table, boats and zeppelins, flight nodes and time limits
  are in `BBQuest/Data`, about 70 KB. QuestieDB has none of these.
* **Questwarden import.** Excluded categories and skipped item pickups are copied once. A kind the user already set
  in BB's Tour Guide is not overridden. Questwarden's visit log and speed-guide state have no equivalent and are not copied.

## 2. Module layout

```
BBQuest/
  Init.lua           namespace, saved variables (BBQuestDB, BBQuestCharDB), Msg, SafeCall + /bbq errors, /bbq
  Core/              pure Lua, no WoW API, tested offline (tests/)
    Schema.lua         data layout, states, kinds
    Util.lua           helpers (64-bit-safe HasBit: Forever race masks reach 2^33)
    Model.lua          layered data: upstream -> Forever overrides, with provenance; indexes
    Geo.lua            map geometry, honest travel costs (same map / zone borders / boats / unknown)
    Progress.lua       completion evidence (manual > observed > server flag > unknown) and the quest log
    Eligibility.lua    the ten states and their reasons
    Objectives.lua     objectives as located work; spot choice among many spawns
    Cluster.lua        shared kills / shared mobs / same object / nearby
    Together.lua       play together: the group's quest-log messages and the quests you share
    Cues.lua           when to play a sound or flash: objectives finished, quests ready, step done, zone finished
    Score.lua          normalized scoring and presets
    Leveling.lua       quest experience (QuestieDB's Forever XP table) for the Leveling (beta) preset
    Planner.lua        action-level route simulation
    Summary.lua        zone totals with explicit denominators, missing list, prerequisite chains
    Suggest.lua        next-zone suggestions, ranked with the route preset
    Upcoming.lua       "coming up": quests that open in the next levels
    Leftovers.lua      leftover quest items: in your bags, no quest of yours needs them any more
    Store.lua          saved variables, versioned migrations, Questwarden import
    QuestieSource.lua  live adapter for the installed QuestieDB addon
  Data/
    ForeverOverrides.lua   hand-verified Forever corrections (empty; format documented in the file)
    Maps.lua, Travel.lua, Timers.lua   generated geometry, boats/zeppelins/flights, quest time limits
    ZoneTransitions.lua    zone crossing points (Carbonite)
    Dungeons.lua           dungeon / raid quest lists
  Runtime.lua        client glue: data source choice, events, debounce, position watcher, /bbq commands
  Group.lua          play together, the client side: addon messages to the group, the roster
  UI/Themes.lua      the color themes, the background opacity, and the painters that repaint every frame on a change
  UI/Widgets.lua     the look (Questwarden's flat dark theme, one accent colour) and the widgets built from it
  UI/QuestPanel.lua  the window's content: Route, Zones, Missing here, Ignored, Books, Settings, quest details
  UI/NextAction.lua  the next-step frame
  UI/Cues.lua        the sounds, the frame's flash, the "zone complete" message
  UI/Trainer.lua     the "visit your trainer" reminder at level 4, 8, 12, ... (never in combat)
  UI/Merchant.lua    the vendor window: a gold glow on items quests in your log still need, and a chat line
  UI/Leftovers.lua   leftover quest items marked in the bags (game bags, Baganator, Bagnon) and their tooltip
  UI/Report.lua      "report a problem": a copyable text about one quest
  UI/Discord.lua     "Join our Discord": the blurple button on the Settings page, the link window, /bbq discord,
                     and the one-time announcement at login (once per account)
  UI/Setup.lua       the setup wizard, once per character
  UI/Offer.lua         the frame the three offer popups below share
  UI/DungeonOffer.lua  the "dungeon before you outlevel it" popup
  UI/ClassOffer.lua    the "class quest" popup (Core/ClassRun.lua: which quests, what a run routes)
  UI/ZoneOffer.lua     the "next zone" popup of the Zone by level scope (Core/LevelZones.lua: which zone, when)
  UI/MapPins.lua     numbered route markers, the "show on map" target, the TomTom waypoint (zone by zone via Travel:NextHop)
  UI/Window.lua      the main window and ns.ShowOnMap
  UI/MinimapButton.lua
  Media/             the logo (title bars, next-step frame, addon list), its round cut (minimap button) and the
                     bug on "report a problem"; 32-bit uncompressed TGA, power-of-two sizes. The logo is made from
                     media/logo.png (the CurseForge logo); the bug is drawn for BB's Tour Guide.
```

## 3. States

| State | Meaning |
|---|---|
| `completed` | Done. Evidence comes from your own mark, a turn-in BB's Tour Guide saw, or the server's completion flag. |
| `inprogress` / `ready` | In your quest log; `ready` means it can be turned in. |
| `available` | Can be picked up now. |
| `blocked_prereq` | Waits for prerequisite quests. The AND / OR structure of the prerequisites is kept. |
| `blocked_level` | Waits for a level: the required level, the difficulty setting, or the dungeon's minimum level. The difficulty setting does not hold back a holiday's errands, which the data all rates 60. |
| `ineligible` | Not for this race, class or faction, or above the quest's maximum level. |
| `excluded` | A kind switched off in Settings, ignored by you, or a profession quest for a profession this character lacks or has below the rank it asks for. Still counted in zone totals. A quest already in your log is `inprogress` / `ready` and routed whatever its kind. |
| `unavailable` | Closed for good: the quest is not offered in this game (see below), the other branch was taken, a lead-in's target was taken, or the quest needs a quest that can no longer be done. |
| `unknown` | Completion cannot be determined: no evidence, or the client has no completion API. Never shown as "not done". |
| `missing` | The data lacks the record or any way to pick the quest up. |

**Drop chances.** A collect target on an objectives step shows the item's drop chance in gray ("Collect Durotar Tiger Fur
(35%)"), and a "get the item" step's notes say "drop chance about N% per kill". The rate comes from the drop tables the
installed QuestieDB ships for Questie (`Core/DropRates.lua`), in Questie's order: Questie's correction, then cMaNGOS
(quest-only drops), then Wowhead. Several creatures near the work area give a range ("44-63%"). The tables are about
570 KB of Lua text and are never loaded whole: an item's block is found by plain text search the first time a step
needs it, then kept. They are classic rates; WoW Forever may differ. Without the tables no percentage is shown.

**Professions.** A profession quest's skill is QuestieDB's `requiredSkill` (skill line id and minimum rank), else its
profession quest category (`BBQ.SORT_SKILL`). `Runtime.lua` reads the character's professions with `GetProfessions` /
`GetProfessionInfo` (the Professions window's API: skill line ids, any language) when the client has it, else from the
classic skill list (`GetNumSkillLines` / `GetSkillLineInfo`, names in English, `BBQ.PROFESSIONS`). It never expands a
collapsed header; with one collapsed, or without either API, the professions are not known and profession quests are
not filtered.
`SKILL_LINES_CHANGED` evaluates again only when a profession or its rank changed (weapon skill-ups fire it too).
`/bbq report` lists the professions read and which API gave them.

**Quests not offered in this game.** QuestieDB lists every quest record it knows, including promotion quests,
removed or duplicate quests, and quests of other game flavors. Example: "Your Reward has Arrived!" (60860) is listed at
six capital innkeepers but is a promotion quest. The full Questie addon keeps the list of these quests.

* **Where the list comes from:**
  * With Questie installed and initialised, `Runtime.lua` uses Questie's own computed list
    (`QuestieCorrections.hiddenQuests`). That list follows Questie's updates. Questie fills it in a startup stage a
    few seconds after login, after the model is built, so the model starts on the snapshot and `R.WatchHidden` checks
    every 2 seconds (for up to a minute) and swaps Questie's list in once it is there.
  * Otherwise, the snapshot in `Data/Hidden.lua` is used (`tools/data/build_hidden.py`, Questie 12.12.0: 2,442 ids,
    391 of them in QuestieDB 1.1.4).
* **What it does:** such a quest is `unavailable`, unless you completed it or it is in your log. Quests that need it
  close too.
* **What stays:**
  * World-event quests are offered only while their event runs, whatever the seasonal / event settings. With the
    Questie addon loaded, BB's Tour Guide asks it per quest (`QuestieEvent.IsEventActiveForQuest`: Questie's event
    dates, and the calendar for the Darkmoon Faire); a quest of an event that is not running is "unavailable: its
    world event is not running now". Questie works the events out a few seconds after login; BB's Tour Guide checks
    every 30 s and evaluates again when that answer changes. Without Questie, a seasonal or event quest on the hidden
    list counts as not running. A quest already in the log is always routed. The dates are Questie's; WoW Forever
    may run events on other days.
  * Questie's "hide on map" entries are real quests and stay routable.

## 4. Routing

The route is a list of **actions**: pick up, get item (for a quest that starts from an item), work (a cluster of open
objectives), and turn in. Travel is implicit
between them. A follow-up appears as soon as the plan turns in its prerequisite. The planner is a deterministic greedy
simulation:

1. Candidates:
   * pickups: available quests inside the level band, while the log has room;
   * get item: an available quest that starts from an item not in your bags. The step goes to the nearest place the
     item drops (`Objectives.ItemSource`: the same dropper rule as quest items) or lies (an object), names the
     creatures or objects there (elite and rare marked), and says to right-click the item to start the quest. The drop
     chance is not in the data, so the step says it may take several kills. Items that more than 20 creatures drop
     are random drops: they get a note, not a step. Vendors that sell the item count as places too ("buy it from").
     When the item comes out of another item, the places that container drops or lies count, and the step adds "it
     comes out of ..." (unless the container is itself a random drop). When the item is only a quest reward, there is
     no place to send you: the note names the quest. With the item in your bags, the step is "use it from your bags";
   * work areas: clusters of open objectives of quests in the simulated log (objectives within 150 yards of each
     other, of the same quest or not, or the same targets within 400 yards). For quests already in your log, each
     target shows its progress from the log ("kill Mottled Boar 3/8"; one count per quest when quests share a target). Creatures QuestieDB marks with
     Questie's talk icon read "talk to". When every objective line of a quest in your log matches the data, a data
     objective with no line is left out: not part of the quest in this game, or not shown yet (some quests add
     objectives as you go; the log is read again on every change). One unmatched line: nothing is left out;
   * turn-ins.
2. Each candidate gets a cost (`Score.lua`). Every term is normalized to 0..1 and can be tested on its own:
   `cost = wL·level + wT·travel + wD·difficulty + unknown − wS·shared − wB·batch − wC·chain − wSt·stability`.
3. **Pickup before travel.** When the chosen work area has an available quest that shares its targets or sits near
   it, and fetching it is a small detour, that pickup comes first.
4. The chosen action is applied to the simulation: log, objectives, turn-ins, newly opened follow-ups.

Hard rules: no pickup before its prerequisites are turned in; no work before its pickup; ineligible quests never become
steps; the quest-log capacity is respected (minus a reserve). Ties break on cost, then turn-in < pickup < get item < work, then
key. **Stability:** the previous first step stays while it costs at most 0.10 more than the best candidate.
**Full quest log:** while the log is full, the ready turn-ins of the area with the most of them (within 500 yards of
each other; ties: the nearer area) get a large bonus (`P.FULL_LOG`, below the timed-quest bonus), and that area is kept
until its turn-ins are done, so the route goes there and makes room before working anywhere else.
When the route's zones have nothing to do, turn-ins in any other zone count (`Sim:MakeRoom`), and with none ready, the
work of the quests in the log. With 5 free slots or fewer, ready turn-ins within 500 yards of you are handed in whatever
the route's zones. If nothing in a full log can be routed, the next-step frame says so.

| Preset | Level band | Character |
|---|---|---|
| Strict lower level first | 2 | Level dominates. |
| Balanced completionist (default) | 5 | Lower levels first; nearby work inside the band beats long trips. |
| Travel-efficient | 8 | Distance dominates, within the difficulty limit. |
| Leveling (beta) | 8 | Experience for the walk: low quests skipped, quests worth more experience win, travel weighs most. |

**Leveling (beta)** (user, 2026-12-04: "an optimized route ... more akin to a leveling guide"), for players who want to
level efficiently from 1 to 60; best with the Zone by level scope. Beta, because it is tuned offline and changes as the
tester plays it:

* **Experience** comes from the installed QuestieDB's QuestXP table for WoW Forever (classic rewards, updated from
  players' traces), read at runtime and never bundled. A quest below you gives less, as in the classic game: all of it
  up to 5 levels below, then 80, 60, 40, 20%, and 10% from 10 levels below.
* **Skipped:** pickups of quests 7 or more levels below you (60% of their experience or less), unless a follow-up is
  worth doing. The quest's note says so. A run (class quest, dungeon, a zone move) still takes its whole chain; quests
  already in your log are still finished.
* **Abandon:** a grey quest in your log (6 or more levels below you, 80% of its experience or less) with nothing of
  it done yet (every objective at 0, none finished; not one that is ready to turn in, a talk-to or delivery quest, or
  part of a run), no quest anywhere down its chain (up to 12 steps) 5 levels below you or closer, higher ones included
  ("for when/if you come back to a zone"), not in a chain to a dungeon or class quest ("it will be
  done eventually") and no lead into a new zone (a breadcrumb, or turned in only in another zone, cities aside), gets a
  next-step prompt to abandon it (user, 2026-12-04: "suggest abandoning low level quests if they aren't
  worked at all"). Abandon asks the game's question first; Keep stops asking about that quest on this character.
  `/bbq abandon` lists them; `/bbq abandon reset` (or the Ignored page's "Quests you kept from abandoning") asks
  about kept ones again; `/bbq abandon off` stops asking. Until
  you answer, the route still routes the quest.
* **Scored:** each step gets a bonus for its quests' experience against a typical quest of your level (the median
  reward of the table's quests of that level), weighed against travel, which weighs more than in the other presets.
* **Not modelled:** how long a quest takes (kill counts, drop chances), experience from mobs on the way, rested
  experience. Weights picked offline from 60-step routes of an Orc at 6 and 12 in Durotar, 14 and 18 from the
  Crossroads: in each, more turn-in experience than the balanced route, and more per yard walked (Durotar at 12:
  nearly twice both).

The band counts up from the **lowest open level**: the lowest level among quests in your log and quests you can pick
up in the route's area (a giver there, or the item that starts the quest found there). Quests open in zones outside the
area don't count: before 0.4.0-beta.2 one level-1 quest anywhere in the world set it to 1 and hid the zone's own pickups
above level 6 (Balanced). With the scope "everywhere", every open quest counts.

**Travel is honest:**

* Same map: straight line in yards.
* Other maps: through known zone crossings.
* Other continents: through known boats and zeppelins of your faction. The crossing adds a fixed 1,500-yard penalty,
  which is a ranking weight, not a travel time.
* Instances and maps without geometry: **unknown**.
* **Flights:** between flight points of your faction that this character has discovered, and only through discovered
  points. BB's Tour Guide reads them when a flight master's map opens (`C_TaxiMap`, or the older `TaxiNode*` calls) and keeps
  them per character. A flight counts as its straight distance x 1.15 (the path bends), divided by 4 (flying is
  faster than running), plus a fixed 200 yards for taking off and landing. Only the 3 flight points nearest each end
  are tried. These are ranking weights, not flight times. Before you open a flight master's map, no flights count.
* **Hearthstone:** once per plan, any trip may start at your inn instead, for a fixed 300 yards (the cast and the
  loading screen), when the stone is in your bags and off cooldown. The inn's place is recorded at the innkeeper
  (`CONFIRM_BINDER`) and counts once `GetBindLocation` names it; until then the flight point of the same name stands
  in, marked approximate. The cooldown is checked at each re-plan.
* **Elite and group warnings:** a pick-up or objectives step whose quest has a kill target that is elite, rare elite
  or a boss (QuestieDB rank 1-3) and hostile to you, outside the dungeon and raid lists, or whose suggested group size
  (`GetQuestLogTitle` / `C_QuestLog.GetInfo`, kept per character once seen in the log) is 2 or more, shows an orange
  "find a group if it is too hard alone" line. A "get the item" step whose item drops only from such elites (no normal
  creature, object or vendor for it at that spot) shows "Elite drop: ...". Escorts keep their own warning. This is a hint, not a difficulty rating.
* **Errands** (steps of their own, not part of a quest): a flight point of your faction on your map, undiscovered by
  this character, within 250 yards (straight line) becomes "Grab the flight point at <place>"; an inn of your faction
  on your map within 250 yards, when your home is on another map or over 1,000 yards from it, and at least 3 pick-up,
  objectives or turn-in candidates lie within 800 yards of the inn, becomes "Set your hearthstone at <innkeeper>".
  Both score as travel only, with the "found here" bonus, so they come early when you are next to them. Innkeepers are
  QuestieDB NPCs with the innkeeper flag (`BBQuest/Data/Inns.lua`, ids only, built by `tools/data/build_inns.py`);
  their names and places are read live from the installed QuestieDB. Skip stores the errand per character. Flight
  errands need the known flight points (switched off with flight paths); home errands need the bind place (switched
  off with the hearthstone). An errand that becomes step 1 is pinned (`pinnedErrands` per character, Runtime
  `R.PinErrands`): it stays a candidate without the distance, map and work-around-the-inn limits and goes before every
  other step, timed quests included, until the planner stops offering it (flight point known, the inn is your home,
  skipped, or the setting switched off). Pins are left alone while your position is unknown.

Raw map percentages of different maps are never compared. Unknown routes are labelled and ranked last; they are never
given a distance.

### Play together

In a party or raid, `Group.lua` sends your quest log to the group as addon messages (prefix `BBQuest`): the quest ids
and which are ready, in parts of at most 240 characters (`Together.Encode`), when quests come, go or become ready,
and when you join a group (with a request, so the others answer with theirs). Members' logs are kept while they are in
the group (`Inbox:Keep` on roster changes) and given to the planner as `ctx.together` = { [quest id] = names }. A
candidate with such a quest costs `P.TOGETHER` (0.75) less and says "<name> has <quest> too: do it together". The
bonus is about the travel term of 300 yards in the balanced preset: a shared quest nearby goes first, one across the
zone does not. Nothing is sent outside a group or with the setting off; no position or name is sent.

### The next-step frame's notes

Kept short for players new to the game: warnings first (timed, escort, elite or group quests, one short line each),
then travel tips in yellow (`step.travel`, from `P.TravelTips` on the step's travel label and the flight point and
inn errands: "Fly from A to B.", "Use your hearthstone (Inn).", or "Walk to <zone>." for a step in another zone
reached without a flight), then the step's tips (`step.tips`, from `Sim:Tips`:
what to do in a few words, such as "Then right-click it in your bags."),
then the zone's progress. No distances (TomTom shows them) and no reasons: `step.why` keeps those for the Route view,
the map pins and `/bbq why`.

### Cues

`Cues.Diff` compares two reads of the quest log: objectives finished and quests that became ready (a quest new to the
log counts for nothing). `Cues.StepDone`: the route's first step is new and the old one is not in the route any more
(done or gone, not just put later); checked only after the log changed, a flight point was learned or the home was
set. `Cues.ZoneComplete`: after a turn-in, its zone (home map) has nothing open (`Summary.Count`: done > 0, open 0,
unknown 0; quests switched off or ignored do not keep it open). One cue per update, the biggest news wins (zone, ready,
objective, step); `UI/Cues.lua` plays it: a sound (at most one a second, the zone fanfare always) and a flash of the
next-step frame, each with its own setting; a finished zone also presses a big "COMPLETE" passport stamp in the middle
of the screen (`UICues.ShowStamp`). The zone's progress is the stamp in the next-step frame's corner
(`NextAction.SetStamp`).

### Coming up

`Upcoming.lua` lists, on your continent:

* quests in state `blocked_prereq` whose every missing prerequisite is in your log (taken or ready to turn in; for
  "one of", one of them is enough), and whose own level opens within 2 levels of yours: "After Plainstrider Menace:
  Raptor Thieves - Gazrog, The Barrens". These come first. One that also waits on a quest you are not on, or on an
  item you carry, is not listed;
* quests in state `blocked_level` that open within 2 levels of yours.

Then sooner first, then nearer. Candidates are ranked by straight line; the travel cost is worked out only for the 8
shown. They never enter the route until they open.

### Zone by level

The scope "Zone by level" (`/bbq scope level`; the Settings dropdown and the setup) keeps the route in one zone for your
level at a time, and a popup offers the next one (`LevelZones.lua`, `UI/ZoneOffer.lua`; user, 2026-12-04).

* **Level ranges:** `LevelZones.RANGES`, the classic ranges, plus Wowhead's Forever zones guide for the new zones
  (Zephras Isle 1-12, Riverglades 35-45, Mount Hyjal 55-60). Shen'dralas has no published range: 40-45, from its quests'
  levels. Not checked: whether Forever changed any classic zone's range.
* **A zone's work:** quests given there that are open to you now or later (available, waiting for a level or an
  earlier quest), at most 5 levels below you (not grey), at most 10 above, not class quests. A zone with fewer than 5
  is not offered, so each faction's zones pick themselves. Its start is the higher of its range's low end and its
  third-lowest work quest's level: a zone you left half done starts at the quests you left there.
* **Where the route goes:** the level zone, plus cities on its continent where a chain from it carries on or where a
  quest given there is turned in (Durotar's chains into Orgrimmar; user: "it's okay to route players into places close
  by to cleanup/finish quest chains"). Quests in your log are routed wherever they are, as always.
* **The popup** (never within 2 levels of arriving, unless the zone is done):
  * a zone of a higher range whose low end you reached (Durotar at 10: the Barrens);
  * a zone with a large range (10 levels or more), at its middle level, if you came in below it: any zone for your
    level, a zone in between or one you left half done (the northern Barrens, then Stonetalon or Ashenvale at 17, then
    back to the southern Barrens; user: "north barrens is lower level than southern barrens so a zone in-between them
    is usually what people do");
  * the zone has fewer than 5 quests left: any zone for your level.

  Zones are ranked by their start plus their distance (5 levels for each 2,000 yd), so the nearby zone wins a tie and a
  zone on the other continent does not. It waits for the class quest popup; the dungeon popup waits for it.
  * Move on: the route follows only this zone's quests in your log (given or turned in here) and quests given here that
    are turned in in the next zone (breadcrumbs, `LevelZones.WrapFocus`), as a run does. With none left, the next zone
    becomes the level zone, and the old one is remembered as left with work (the popup then says "head back").
  * Not now (or the X): asks again after your next level-up or login.
* **Where it shows:** the Route view's "Zone by level" line (the zone, its range, and the zone you are moving on to).
* **Offline results on real data:** an Orc gets Durotar, the Barrens at 10, Stonetalon or Ashenvale at 17 with the
  northern Barrens done, and the Barrens again at that zone's middle level; a Tauren goes from Mulgore to the Barrens,
  an Undead from Tirisfal to Silverpine. A level 20 who switches it on in Orgrimmar gets a zone whose range holds 20.

### Next zone

The route covers only the maps of the scope setting: your zone by default. When nothing is left there, `Suggest.lua`
ranks the other zones where this character has work waiting.

* **What counts:**
  * pickups: quests in state `available` whose giver stands in that zone;
  * turn-ins: quests in state `ready` whose turn-in is there.

  Instances, maps without geometry, and the maps the route already covers are left out. Quests with no known giver
  position are not counted.
* **Ranking** uses the route preset's weights, so it keeps the same priorities: lower levels first, nearby wins.
  * `cost = wL·level + wT·travel + unknown − 0.5·wS·count`.
  * The level term compares the zone's lowest pickup level with the lowest of all candidates.
  * The travel term is the estimate from you to the zone's nearest giver, on a zone-sized scale where 2,000 yd gives
    0.5. The route's 500-yd scale would make every trip between zones look equally far.
  * The count term (1 − 1/n) is halved, so a far zone with a few more quests does not beat a near one.
* **Where it shows:**
  * the next-step frame, when the route is empty and the log is not just full;
  * the Route view (top three);
  * `/bbq suggest`.
* **"Go there"** (frame button, click in the Route view, `/bbq suggest <n>`) saves the zone as the character's target.
  * The route's maps then include it next to the normal scope, so the planner routes into it with its usual travel
    estimates.
  * Arriving in the zone clears the target.
  * `/bbq suggest stop` clears it by hand.
* **Offline results on real data (QuestieDB 1.1.4):**
  * A level-1 orc in Durotar gets Orgrimmar, then Undercity, then Stranglethorn Vale.
  * A level-22 orc in the Barrens who has done everything up to level 14 gets Orgrimmar, Undercity and Thunder Bluff
    (quests of level 15-25 whose givers stand in the capitals).

### Found quests (library books)

Some quests' only objective is an item that lies in the world, and the data also lists that object as a start
(`Model:FoundAt`). In QuestieDB 1.1.4 these are the 39 library books for Owen Thadd and Oran Snakewrithe in Undercity.
On WoW Forever the book gives the item only, no quest (seen in game: The Apothecary's Metaphysical Primer in Brill);
the librarian offers the quest and takes it at once. The route follows that:

1. **Get the book** where it lies ("Get The Apothecary's Metaphysical Primer from Apothecary Society Primer"): a
   `getitem` step that takes no log slot. A book within 60 yards (`P.HUB`) comes first, since it is one click;
   otherwise distance decides, like any other stop.
2. **Bring it to the librarian** when you are there ("Bring ... to Owen Thadd and accept ..."), then **turn it in**
   at once. Away from Undercity the Route view notes "bring <book> to Owen Thadd in Undercity; routed when you are
   there".

* **Any level.** Every book needs only level 1 (the quest levels 20, 35, 45 and 60 are reward tiers). The "levels
  above you" setting does not hold them back, and they have no level in the ranking, so a book never becomes the
  "lowest open level".
* **Not a reason to travel:** next-zone suggestions do not count books as pickups at the librarian.
* A turn-in outside the route's area notes who takes it and where, for every quest.
* **Books only mode** (the Books page in the window, per character): the route has nothing but the books, Friend of
  the Library and errands, on every map. The nearest book by travel comes next, whatever the preset; the route goes
  to the librarian once you carry the count chosen there (10 to 15, bags and bank), when you are in his city, or when
  no book is left to get. The other faction's towns still wait until nothing else is left. A book in a zone more than
  5 levels above you is routed in this mode, with a warning on its step. The Books page also lists the books you carry
  and the ones left to find, with their zones.

### Class quest runs

`ClassRun.lua` offers a run for a class quest; a run routes only that quest until it is done (user, 2026-12-02).

* **A class quest:** filed under a class (a class QuestSort, `Schema.SORT_CLASS`), or limited to at most three
  classes by its class mask. A mask that allows more (Vile Familiars: every class but the warlock) is an ordinary
  quest with an exception.
* **Offered:** each class quest open for this character now: one to pick up, one in the quest log, or one ready to
  turn in. In the log first, then the lowest level. A small popup under the next-step frame (never in combat; the
  dungeon popup waits while it is up), and `/bbq class`.
  * Route it (or `/bbq class <n>`): the route follows only that quest and what it needs first, on any map and ignoring
    the level band (`ctx.focus`, as for a dungeon run). The next-step frame's header says "class quest run", and the
    Route view has a "Class quest run" line (click: stop).
  * Not now (or the X): asks again after the next level-up or login.
  * No thanks: not offered again on this character (`classDeclined`); `/bbq class` still lists it, and the Ignored page or
    `/bbq class reset` offers it again.
  * `/bbq class off` stops the popup for good (`classRuns` setting); `/bbq class on` brings it back.
* **The chain:** once the quest is turned in, the run carries on with the next class quest of its chain that is open
  now (Taming the Beast parts 1 to 3, then Training the Beast). It ends when nothing of the chain is open now (done,
  or the next quest needs a higher level: that one is offered on its own once it opens), with `/bbq class stop`, or
  "Stop run" on the next-step frame.
* **One run at a time:** starting a class run stops a dungeon run, and the other way round.
* **The Cozy Sleeping Bag** (`ClassRun.CHAINS`; user, 2026-12-04): its chain is offered in the same popup (titled
  "Sleeping bag") from level 16, or at any level once one of its quests is in your log; after the class quests.
  Horde starts at the Barrens remains (79007), Alliance in Westfall (79008), then Stepping Stones, Scramble, Wet Job,
  Eagle's Fist and This Must Be The Place (the bag). A run follows the whole chain, though none of it is a class quest.
  Its quests are rated level 22 to 32 but are objects to click, so only their required level (14) counts, not the
  difficulty setting (like library books). The popup says what the bag gives (up to 3% more experience for two hours,
  from Wowhead's Forever guide) and warns of higher-level zones and, for the Horde, Alliance guards near Loch Modan.
  The optional campfire quest Rekindle (80001) is not part of the run: the data does not link it to the chain.
* Outside a run, class quests still get a small route bonus (`P.CLASS_FIRST`).

### Dungeon runs

`DungeonRun.lua` suggests a dungeon before this character outlevels it, and a run routes its quests.

* **Only with dungeon quests switched on** in Settings (or `/bbq include dungeon on`). Raids are never suggested.
* **When:** from 2 levels below the top of the dungeon's level range (`ns.DUNGEON_LEVELS` in `Data/Dungeons.lua`,
  from the owner-supplied WoW Forever table), and only while you still have open quests there. Example: Ragefire
  Chasm is 13-18, so it is offered at 16, 17 and 18. Past the top level it is still listed in the Route view and
  `/bbq dungeon` but no longer pops up. A dungeon without a level range is never suggested.
* **Faction:** a dungeon marked for one faction (Hall of Thanes and The Stockade: Alliance; Ragefire Chasm: Horde) is
  never suggested to the other.
* **Open quests:** available, in the log, ready to turn in, or waiting on a prerequisite that can be done now.
  Prerequisites are followed back through the chain (all of `preAll`; for `preAny` one done, in-progress or the
  lowest-level doable one). Quests for another faction, race or class, closed ones and ones above your level don't
  count.
* **Where it shows:** a small popup under the next-step frame (never in combat), a "Dungeons you will soon outlevel"
  section in the Route view, and `/bbq dungeon`.
  * Route it (or `/bbq dungeon <n>` or `<name>`): the route follows only that dungeon's open quests and the quests
    leading to them, on any map and ignoring the level band (`ctx.focus` in the planner). The next-step frame's
    header names the dungeon.
  * Not now (or the X): asks again after the next level-up or login.
  * No thanks: not suggested again on this character (`dungeonDeclined` in its saved data); the Ignored page or
    `/bbq dungeon reset` offers it again.
* **A done dungeon:** when none of a dungeon's quests is left for this character (all turned in, or none it can do),
  the dungeon counts as done: it is never suggested, and `/bbq dungeon <name>` says so instead of starting a run.
* **The run ends** when none of its quests is left (turned in, or no longer doable), or with `/bbq dungeon stop`,
  "Stop run" on the next-step frame or a click on the run in the Route view.
* **Inside the dungeon:** the data has no spawn positions inside instances, so dungeon objectives are not placed.
  When only those are left, the next-step frame says to run the dungeon; the turn-ins are routed after. Once inside
  (the game's `IsInInstance` / `GetInstanceInfo`, matched to Data/Dungeons.lua by name; run or not), the frame shows
  "In <dungeon>" with that dungeon's quests from the quest log (`DungeonRun.Inside`, `R.Inside`): the log's objective
  lines with counts, done quests with their turn-in NPC, quests with no turn-in outside ("turn it in in here"), and
  open quests with no giver in the data ("pick it up in here", e.g. Returning the Lost Satchel).
* **Offline result on real data (QuestieDB 1.1.4):** a level-20 orc in Durotar gets Ragefire Chasm (6 quests, level
  15-16, 8 with the quests leading to them). The run's first step is "Searching for the Lost Satchel" in Thunder
  Bluff, which leads to an RFC quest.

### Leftover quest items

* A quest item in your bags (item class 12) is a **leftover** when at least one quest in the data uses it (an
  objective, the item that starts it, an item it hands you or needs you to bring), none of those quests is in your
  log, and each is done or closed to this character (`completed`, `ineligible`, or `unavailable` other than "event not
  running"). A quest that only waits (a level, an earlier quest, an event that comes back, a kind switched off) still
  needs it. Items no quest in the data uses are never flagged. First case: Sapphire of Aku'Mai after The Essence of
  Aku'Mai (tester, 2026-12-01).
* The next-step frame shows "Throw away <item> (<count>)" before the route's step, with the reason; **Keep** stops
  asking about that item on this character (`/bbq junk reset`, or the Ignored page's "Quest items you kept", asks
  again). `/bbq junk` lists them all; `/bbq junk
  off|on` switches it.
* In the bags: a red tint and a red X on the slot, in the game's bags, in **Baganator** (an icon corner widget,
  "BB's Tour Guide: throw away", placed top right; move or remove it in Baganator's Icons settings) and in **Bagnon**
  (its item buttons). The tooltip gets a red line. Advisory only: the guide never deletes an item.
* Not checked against Bagnon in game (only its source); Baganator's API was read from the installed copy.

## 5. Performance

* Event-driven. Quest events mark the evaluation dirty, and a 0.4 s debounce merges a burst into one update. Moving
  only re-plans; it never re-evaluates. The position check is two API calls every 2 s, and a re-plan needs 40 yards of
  movement or a map change. A re-plan from walking runs in slices of at most 4 ms per frame (`R.SLICE_MS`, a
  coroutine paused between planner steps, while scoring and while gathering candidates), so walking never stalls the
  game; the old route stays until the new one is done. Event-driven updates re-plan the same way; only reading the
  log and the evaluation (about 25 ms offline for 6,079 quests) run in one frame.
* Updates that change nothing are skipped: QUEST_LOG_UPDATE reads the log and evaluates only when a quest, its
  completion or an objective line changed; BAG_UPDATE_DELAYED re-plans only when an item the last route asked about
  (a quest-starting or found item) came or went. Accepting, turning in, abandoning, levelling and settings still
  evaluate again.
* `/bbq perf` lists the last updates: what started each, and the time to read the log, evaluate, plan (and over how
  many frames) and refresh the display, plus the longest single-frame part.
* Indexes built on first use: prerequisite → follow-ups, kill NPC, item, dropper, object, home map, exclusive pairs.
* Caches: record views per id, travel results on a 2 % grid (numeric keys; a boat or zeppelin trip reuses the
  cached legs on each side), where each objective is best done from each 2 % cell, shortest paths per zone-crossing
  pin, objectives and start/end points per plan. The travel caches live as long as the travel graph, so re-plans
  while you walk mostly reuse them.
* Re-plans while walking, measured offline (Lua 5.1 via lupa) with a level-10 Undercity character in Tirisfal: about
  80-150 ms with zone scope, 110-250 ms with a far zone such as Durotar added by "go there" (about 0.33 s for the
  first plan). Before the numeric keys and the objective cache it was about twice that.
  Split into slices, the longest uninterrupted piece was 2-10 ms on a warm cache and 22-28 ms for the first plan
  after a change. Settings shows the last route's time and over how many frames it ran.
* Measured offline (Lua 5.1 via lupa, desktop CPU): about 45 ms for a full evaluation of 5,232 quests plus a 30-step
  route. In-game timing is not measured yet; `/bbq` → Settings shows the last route time.
* Flights: the flight-point graph is built once (all pairs over discovered points), the walk from each flight point
  to every zone-crossing pin is precomputed, and same-map trips are cached on the 2 % grid. Offline, a real-data
  route takes about the same time with known flight points as without (about 0.4 s for the whole check, data
  loading included), and about 0.5 s with the hearthstone ready.

### Settings per character

The route preset, scope, levels above you, flight paths, hearthstone and the quest kinds belong to each character
(`Store.CHAR_KEYS` and `include` in the character's saved data). The account keeps the last values chosen on any
character, which a new character starts from. The display settings are the account's. Saved data from schema 3 is
migrated by copying the account's values to the character, so nothing changes until a character chooses something
else. The setup wizard opens about four seconds after login on a character whose data has no `setup` mark; Finish and
Skip set the mark, closing it with the X asks again at the next login.

**Timed quests.** A quest is timed when the game shows a timer for it in the log (`GetQuestTimers` matched to its log
line by `GetQuestIndexForTimer`, else `C_QuestLog.GetTimeAllowed`; `R.timers` holds the deadlines) or when the data has
a time limit (Data/Timers.lua, cMaNGOS via Questwarden). Once one is in the (simulated) log, the planner takes its
objectives and turn-in first (`P.TIMED_FIRST`, a cost bonus larger than any other term) and routes them on any map,
outside the selected zones and during a dungeon run. Picking a timed quest up gets no priority, and no pick-up is put before a timed step (the "pick up first" rule is off for it). A quest in the log that rewards an item a timed quest in the log asks for runs on its clock (Finding the Antidote gives the Venomtail Antidote for Need for a Cure): same priority, same countdown, and no trip for that item itself, since turning the other quest in gives it. The next-step frame
shows a red warning on its pick-up ("you have 45:00 to finish it once you take it"), and a countdown once it is in the
log, updated every second (orange, red in the last 5 minutes); the Route view tags it "(timed)".

**Escort quests.** QuestieDB has no escort marker, and the "party accept" quest flag also marks trials, duels and
scripted events while WoW Forever's own escorts lack it. `Model:IsEscort` reads the quest's event objective
(triggerEnd, kept as `trigger`): "escort", "protect", "defend", "rescue", "escape", "must reach", or starting "Help",
"Lead" or "Take ... to". On QuestieDB 1.1.4 that finds 49 quests, all escort or protect-the-NPC quests; three more are
listed by id (Jail Break!, The Great Masquerade, Corrupted Sabers). Escorts with other wording are missed. Pick-up and
objectives steps of an escort show a red warning on the next-step frame, the Route view marks them "(escort)", and the quest
details add a red line.

**Looks.** The Looks page (all characters): a color theme (Journal, Dark, Parchment, High contrast) and the
backgrounds' opacity. UI/Themes.lua keeps the colors in use in W.THEME, whose tables stay the same while their
numbers change; the painters (W.Color, W.TextColor, W.Border, W.Fill, W.Tint, W.Skin) remember what they painted, so
a change shows without a reload. Use them, not the client's Set...Color, for a color of the theme; W.GAME holds the
colors for tooltips and the game's own windows, which no theme changes. `/bbq theme`, `/bbq opacity`.

**Frame size.** A grip in the bottom-right corner of the next-step frame and of the main window (UI/Widgets.lua
`W.ScaleGrip`) sets the frame's scale, 0.6 to 2 and never larger than the screen, keeping its top-left corner; a
right-click gives normal size. The sizes are display settings (`nextScale`, `windowScale`), saved with the positions.
The dungeon popup uses the next-step frame's size, the setup and the report popup the main window's. `/bbq size <n> |
reset` sets both frames.

## 6. Commands

`/bbq` opens or closes the window. `/bbq help` lists everything else:

* `next`, `suggest`, `suggest <n>`, `suggest stop`, `why <id>`, `report [id]`, `discord`, `log`
* `junk`, `junk on|off|reset`
* `abandon`, `abandon on|off|reset` (Leveling (beta) only)
* `setup`, `dungeon [n|name|stop]`, `preset`, `scope`, `include <kind> on|off`
* `ignore|restore <id>`, `done|notdone|clear <id>`
* `frame on|off`, `minimap on|off`, `size <0.6-2>|reset`
* `refresh`, `validate`, `reset`, `undo`, `errors`
* `import questwarden`

The older form `/bbq quests <command>` still works.

## 7. Limitations (known, not hidden)

* **In-game verification is partial.** The checks listed as done in BBQUEST_TESTING.md passed on three characters
  (2026-11-22). The rest, and every claim marked "tested" here, rests on offline tests.
* **Coverage is the data's.** QuestieDB 1.1.4 has 6,079 quests. Some lack a giver, a turn-in NPC or an objective's
  place, and such steps say "location unknown". (The older Questwarden import, validated in
  `docs/generated/questdata-report.md`, had hundreds of such gaps; the live data has not been counted the same way.)
  Forever-only content is partly missing. Example: "Wayward Weapons" (97279)
  has an item with no known source, so the route says "objective location unknown".
* **The plan does not project level-ups.** Quests above your level stay out of the route until you reach the level, so
  a fresh character sees a short route.
* **Flight paths are only as good as what BB's Tour Guide has seen.** Flight points count once you open a flight master's
  map on this character; ones discovered before installing BB's Tour Guide are learned the same way. The flight network is a
  fixed snapshot (68 points); Forever-only flight points are missing. Flight costs are weights, not times. Reading the
  flight map and the hearthstone work on WoW Forever (checked in game, 2026-11-22).
* **Hearthstone:** before you set your home with BB's Tour Guide running, the inn's place is the town's flight point
  (approx.); a home with no flight point of that name is not used. Hearthing is suggested once per plan.
* **Errands are only as good as the data.** Forever-only flight points are missing from the flight snapshot, so no
  reminder is given for them; an inn whose innkeeper QuestieDB places wrongly is suggested in the wrong spot. Both
  reminders work in game (Orgrimmar's flight point, an inn in the Sepulcher, 2026-11-22). A flight point on a continent
  whose flight map this character never opened is not known, so it may be suggested though you have it.
* **Coming up** shows quests that open by level, or once you turn in a quest in your log. A quest further down a chain
  (two turn-ins away) is not listed.
* **Item-started quests are routed only when the data says where the item comes from.** Of 371 such quests in
  QuestieDB 1.1.4 (after the hidden list), a place to get the item is known for 93: drops or objects for 81, a vendor
  for 2, another item it comes out of for 69 (counts overlap). For 4 more, the data names only the quest that rewards
  the item, and the note says so. The others are random drops or have no spawn positions; the Route view notes say
  which.
* **Objective progress is matched by name** (quest-log text against NPC, object and item names). Translated clients
  may not match, which leaves an objective "open" until the quest is complete.
* **Distances are straight lines** (approx.). No terrain, walls, cliffs or swimming are modelled.
* **Dungeon grouping levels are approximate.** `Data/Dungeons.lua` holds dungeon quests back until OneForAll's grouping
  level for the dungeon. That level is not a verified entry requirement. The lists are a fixed snapshot, so dungeon
  quests that only a newer QuestieDB knows are routed as ordinary quests.
* **Questie's event-timed lists are not used.** Questie also hides invasion and AQ war-effort quests outside their
  events. The guide's snapshot leaves those to the record data.
* **Next-zone suggestions count givers, not the whole trip.** A zone's quests may lead elsewhere (the capitals hold
  many givers for quests done in other zones), and work inside the zone is not part of the ranking.
* **Dungeon level ranges are a fixed table** (`ns.DUNGEON_LEVELS`), and the dungeon quest lists are the fixed snapshot
  above. Objectives inside dungeons are not placed on the map.
* **English only.** Text goes through `ns.L`, but no translations ship.
