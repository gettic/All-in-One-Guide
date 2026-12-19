<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<!-- Copyright (C) 2026 gettic -->
# All-in-One Guide pack format, version 1

This is the format of the guide packs. The readable **sources** live here in `packs-src\` (public, GPL-3.0-or-later).
`tools\build.ps1` compiles them into **readable rows** in the addon (`AllinOneGuide\Routes\*.lua`). The compiled
rows are never compressed, packed or encoded: one plain text line per step. `tools\packcheck.lua` checks both,
using the addon's own parser (`AllinOneGuide\Packs\Format.lua`, `Conditions.lua`).

Packs are **data, never code**. A source file is one Lua table and nothing else (the build loads it with an empty
environment, so it can't call anything). The addon never runs `loadstring`.

## 1. A source file

```lua
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Contains facts from warcraft.wiki.gg (CC BY-SA 4.0), see CREDITS.txt
return {
    id = "demo-elwynn",                 -- pack id: lowercase letters, digits, "-"
    file = "Elwynn",                    -- compiled file name: AllinOneGuide\Routes\Elwynn.lua
    title = "Elwynn Forest 1-6",
    author = "All-in-One Guide",
    category = "leveling",              -- leveling | dungeon | profession | reputation | other
    kind = "route",
    faction = "Alliance",               -- Alliance | Horde | Neutral
    levels = { 1, 6 },
    conditions = "faction=Alliance",    -- who the pack is for (grammar, section 5)
    entry = "race=Human",               -- start-area entry condition (used from v0.3)
    joins = { pack = "normal-alliance", step = "wfl-acc-1" },   -- v0.2.5: where the player goes on when this ends
                                        -- (optional route = "<route id>", cond = "<condition>"; or a list of these:
                                        -- the first whose cond fits wins). "Play next" opens it at that step.
    mustDoSkip = { [1234] = "it's in the next stretch" },        -- v0.2.5 (rare): waive a must-do quest here
    formatVersion = 1, minFormat = 1,   -- format this pack is written in / oldest format that can read it
    version = "0.1.0",
    license = "GPL-3.0-or-later",
    source = "packs-src/elwynn.lua at the matching GitHub tag",
    credits = { "https://warcraft.wiki.gg/wiki/..." },   -- one URL per wiki page used
    renamedSteps = { ["eln-004"] = "eln-004a" },          -- old id -> new id (saves follow the rename)
    retiredSteps = { "eln-009" },                         -- ids that are gone; never used again
    blocks = {                                            -- shared step blocks for `include`
        letter = { { id = "acc", type = "accept", quest = "{q}", text = "Accept the letter" } },
    },
    routes = {
        { id = "normal", title = "Normal", sections = {
            { title = "Northshire", steps = {
                { id = "eln-001", type = "accept", quest = 783, npc = 823, map = 1429, x = 48.2, y = 42.1,
                  text = "Accept {quest}", src = "wiki", seen = "2026-11", confirmed = false },
                { include = "letter", id = "eln-war", params = { q = 1234 }, cond = "class=WARRIOR" },
            } },
        } },
    },
}
```

## 2. Step fields

| Field | Meaning |
|---|---|
| `id` | **stable** id, lowercase `a-z 0-9 - .`, unique in its route after includes are expanded; never the list position; never reused (see `retiredSteps`). `:` is reserved for detour ids (`<kind>:<id>:<n>`). |
| `type` | `accept`, `turnin`, `objective`, `goto`, `level` (v0.1); `learn`, `train`, `note`, `useitem`, `grind`, `fly`, `hearth`, `getfp`, `sethearth` (format 2, below). An unknown type is shown as a plain manual step. |
| `quest` | quest id (accept, turnin, objective) |
| `npc` | NPC id (who to talk to / what to kill); names are never stored, the step text says it in our words |
| `map`, `x`, `y` | `uiMapId` and coordinates in percent (0-100, at most 2 decimals). Optional on `accept`, `turnin`, `objective` and `level` steps: a step without them simply has no arrow (the text says where, e.g. "wolves around the valley"); it still ticks by itself. Required on `goto`. |
| `r` | radius in yards for `goto` / `leaveArea` (empty = 10). `r = 0` on a `goto` means no arrow and no auto-complete (the player moves on by hand); not needed on steps that have no spot. |
| `text`, `da` | short step text in our own words (verb + target + count + place), English. `da` (Danish) is optional and left out until v1.0 (rule "Danish waits until v1.0"): a missing `da` shows the English, and no check warns about it. `{quest}` is replaced by the quest name from the game (fallback: `qname`). `{item:<id>}` is replaced by the item's name with its icon in front (see "Item tokens"). No `|`, no line breaks. |
| `flags` | list of words: `elite`, `group`, `deadly`, `ahStep`, `tradeStep`, `extra`, `future`, `noAutoAccept`, `walk`, `leaveArea`, `grind` |
| `cond` | when the step applies (grammar, section 5). Checked while playing, so ids stay the same for every character. |
| `src` | where the facts come from: `own, rec, lookup, wiki, client, questie, forevdb, codex, cmangos, lpdb, att, legacy`. Steps with no looked-up fact (e.g. `level` steps, our own route choices) use `own` and need no `seen`. |
| `seen`, `confirmed` | when the fact was looked up (`YYYY-MM`); `confirmed = false` until the recorder / reports confirm it on Forever |
| `obj` | objective step: which quest objectives count (`{ 1, 2 }`; empty = all) |
| `any` | objective group: done when any `any` of the listed objectives are done |
| `override` | goal grammar: the step is also done when this is true (e.g. `done=812 or inlog=813`) |
| `whileUntil` | background goal: shown next to the current step until the step with this id is reached; there it must be done. **Hand-over:** when that step is an `objective` step of the same quest that covers the goal's objectives (its `obj` is empty, or holds each of the goal's), the goal just stops showing there (that step shows the same counts at its spot) |
| `onWay` | (source only) travel side goals of a step: "kill / loot this on the way". A list of entries `{ id, quest, obj, any, item, count, useItem, text, da, cond, flags, src, seen, confirmed, qname, whileUntil }`. The build writes each entry as an `objective` row (`useitem` with `useItem`) **right before** the step, id `<step id>.<entry id>`, the entry's `whileUntil` or the default (the first later step of the same quest that is a covering `objective` step, i.e. a hand-over, or its `turnin`), and the extra key `onWay=<step id>`. Not on `fly` / `hearth` steps. The window shows each goal's objectives with live counts and a kill / loot / use icon (at most 3 lines, then "+n more on the way"); a goal whose quest isn't in the log hides until it is. Kills without a quest objective are never counted (no combat log). |
| `leadsTo` | travel step (`goto`): auto-skips when the step it leads to is already done (empty = the next non-travel step) |
| `why` | required on every `grind` step and every return to a zone left earlier (route rules) |
| `level` | `level` step: the level to reach |
| `item`, `count` | objective step without a quest objective: have `count` of `item` in the bags |
| `useItem`, `targetNpc`, `model`, `useWhen`, `classQuest` | accepted and kept (used from v0.2 on) |
| `model` (v0.3) | a creature **display id** only (a whole number above 0), for the 3D viewer when the NPC data is wrong or missing. NPC ids go in `npc` / `targetNpc`. The viewer shows, in order: `model`, `targetNpc`, `npc`. The display-id fallback for pack NPCs is generated by `tools/model_ids.lua` into `AllinOneGuide/Data/ModelIds.lua` |
| target button (2026-11-26) | an `objective` step's `npc` and any `targetNpc` name the mob the target button targets (`/targetexact <name>`, English clients). The names are generated by `tools/mob_names.lua` into `AllinOneGuide/Data/MobNames.lua` (creature names only); rerun it after adding mobs |
| `buttonNpc` (2026-12-06) | a list of 1-8 creature ids, **target button only**: an escort NPC or the mob kinds of a mixed kill step each get their own target button (up to 8, the ones still needed first). It never moves the arrow, the spawn spots or the 3D view. Checked by packcheck (whole creature ids, 1-8) |
| no spot (2026-12-06) | an `accept`, `turnin`, `train`, `getfp`, `sethearth`, `learn` or `objective` step without `map` / `x` / `y` gets one at build time from `packs-src/places/places.lua` (made by `tools/import/places.lua` from QuestieDB): its NPC / object, its quest's starter or ender, its class trainer (one class in `cond`), its flight master / innkeeper, or its objective's mobs / objects / drop sources, the spawn nearest the step placed before it. Objectives the guide places in game (spawn spots, section 10) keep none. Left without one on purpose: a quest started by an item, a `learn` step with no NPC, a `train` step for several classes (picked live), an objective inside a dungeon; anything else fails the build (an objective with nothing in the data is a warning). Rerun `tools/import/places.lua` after adding such steps |
| estimated spots (2026-12-06) | an objective that has a place in the game but nothing in our usable data to place it by gets a hand-written `map` / `x` / `y` worked out from the quest's text, the spawns around it or the zone that fits; its line in `packs-src/places/estimates.lua` (`["<pack id>/<step id>"] = "what it rests on"`) marks the spot as an estimate. A spot recorded by players (`/data`) or found in a usable source replaces it, and the line goes. The build doesn't read that file (the step simply has a spot, so the build fill leaves it alone); a `spotSrc` step key can replace the list once the format has one. QuestieDB facts the fill doesn't read yet (an exploration trigger's spot, an extra objective's object, a needed item's drop source) are written into the step the same way, without an estimates line, since they are data |
| `qname` | our short fallback name for the quest while the game hasn't loaded its name |
| `knownIssue` | accepted from v0.2 |

### Format 2 (v0.2)

Rows look the same as in format 1, so a pack using these writes `formatVersion = 2, minFormat = 1`: a v0.1 reader
shows the new types as plain manual steps and ignores the new keys.

| Type | Done when | Needs |
|---|---|---|
| `learn`, `train`, `note` | the player presses "next" (it ticks them as done, not skipped) | `text` |
| `useitem` | its quest objective is done (with `quest`), else "next" | `useItem` (v0.2 M2: the step button) |
| `grind` | the level is reached; shows a live XP goal line | `level`, `why` (last resort only) |
| `fly` | arrival within `r` (default 80) after the taxi lands, or "next" | `map`, `x`, `y`; `node` for the lint |
| `hearth` | arrival within `r` (default 100), or "next" | `map`, `x`, `y` |
| `getfp` | the taxi reader knows `node` (v0.2 M2), or "next" | `node` |
| `sethearth` | the bind location is `inn`, or it changed while the step was up, or "next" | `inn` (client language) |

| Field / flag | Meaning |
|---|---|
| `optional` (flag) | never blocks: passed over and shown as an "Optional:" goal line (at most 3 at once) |
| `anyOrder` | steps next to each other with the same `anyOrder` word can be done in any order; the nearest is shown first |
| `from` | where an accept comes from when it isn't an NPC (`item`, `object`); also quiets "turn-in before accept" |
| `pre` | quest ids this quest follows (`pre = { 783 }`): "not doing" a quest also drops its follow-ups |
| `xp` | the quest's XP (for the route test's XP model; `xp = 0` needs a `why`) |
| `estMin` | minutes the step takes (time estimates, v0.2 M5) |
| `node` | taxi node id (`fly`, `getfp`) |
| `inn` | the bind location the route expects (`sethearth`) |
| `spell` | spell id (`learn`, `train`) |
| `minLevel` | the step waits for this level: until then it shows "in N levels" and the route goes on; it comes back once the level is there |
| `dungeon` | a dungeon id; packcheck warns at more than 2 visits of the same dungeon in a row (the instance limit is a limit, not a target) |
| `waits` (v0.2.5) | on an `accept` (or `objective`) step: what the quest makes you wait for: `escort`, `timed`, `event` (scripted event / spawn wave), `respawn` (one NPC / object others also need). The window counts it down (a timed quest's timer while it runs; "wait up to N min" for the others) |
| `waitMin` (v0.2.5) | `escort` / `event` / `respawn`: wait up to this many minutes (1-60, needed) |
| `timeLimit` (v0.2.5) | `timed`: the quest's own timer in minutes (1-180, needed); packcheck warns on a hearth / fly / ride leg while it runs and when the steps' `estMin` from accept to turn-in add up to more. `tools\data\quest-waits.lua` lists the known timed quests (CMaNGOS LimitTime) and escorts: a route step for one without `waits` gets a warning |

### Format 3 (v0.3, B2): the `ride` step

A boat, zeppelin or tram leg. The writer names only the leg; packs using it write `formatVersion = 3, minFormat = 1`
(an older reader shows it as a plain step with its text and "next").

```lua
{ id = "wet2-boat", type = "ride", leg = "menethil>auberdine", text = "Take the boat from Menethil to Auberdine", src = "own" },
```

| Type | Done when | Needs |
|---|---|---|
| `ride` | arrival within the leg's `to` radius by any way (the ride, a flight, a portal, the hearthstone), or "next"; never while dead or on a flight | `leg` (an id of `ns.Travel.Leg`, `packs-src\travel\travel.lua`: `"<from>><to>"`, e.g. `orgrimmar>undercity`, `stormwind>ironforge`) |

- `map` / `x` / `y` / `r` are the dock (where the arrow leads and the player waits); the build fills them from the
  leg when the step has none. The addon reads the destination, kind (boat / zeppelin / tram) and "about every N min"
  from the travel table at runtime.
- The window: "Go to the end of the pier" > "Wait here for the boat · about every 5 min" + the time waited > "On the
  boat: ticks when you arrive" (the arrow hides on board). Display only; the phase never ticks or skips the step.
- `travel = true`: auto-skipped when the step it leads to is done, like `goto` / `fly`. No `onWay`, no `anyOrder`.
- A leg's `dock` may carry a 5th value, the dock's height in yards (`{ map, x, y, r, z }`; round 13: the 6 zeppelin
  tower legs, from `packs-src/travel/legs.lua` docks `at = { x, y }, z = <yd>`, the platform spot, radius 8); with
  it the walking map pins `"dock:<leg id>"` (section 11 `pins`) and TravelPick gives the dock point that pin. The arrow counts the dock reached only on that surface (the tower top, not the ground under it).

`lands` (v0.3.1 P3, any step without a spot of its own, e.g. the `note` "Use Teleport: Moonglade"): "map/x/y" in
percent, where the step takes you without a walk. The build tools start the next walking leg there (on a class / race
step the side steps after it chain on from it). Older readers ignore it. Packcheck: an error when it doesn't read as
`map/x/y` or the step has a spot; WARNs (route-writer help): a `note` / `goto` that says "Fly from / to" or "Use your
hearthstone" (use a `fly` / `hearth` step), and legs the route walks where the arrow's travel pick (`Engine\TravelPick.lua`
via `tools\travellib.lua`, the pack's own flight paths only) saves 2+ min or there is no walking way (an island).

Class flights (v0.3.1): `packs-src\travel\legs.lua` `gossip = { { id = "<from>><to>", class, side = "A" | "H", npc,
map, x, y, to = <landing taxi node>, s = <seconds>, src, seen, confirmed }, ... }` (the druid flights out of
Nighthaven); the import copies it into `travel.lua`, the build into `ns.Travel.Gossip`. TR.Check: id form, class token,
side, npc, spot, `to` a node of the same side (or neutral), `s > 0`, src / seen / confirmed. The arrow's travel pick
offers it only to that class and side, only from the NPC's map (or a teleport landing there), and only points at the
NPC. A route `fly` step that is such a flight says so in its text ("... the druid flight to ...") and leads to the NPC
with `via = { { map = 1450, x = 44.2, y = 45.2, hint = "VIA_KIND_GOSSIP" } }` (the table form: packcheck reads a
string item as a connector id). Packcheck WARN (`PC.FlyReach`): a `fly` step whose landing node
can't be reached over the flight paths the pack has learnt by then (every hop known, from the flight masters nearest
the player), unless it is a class flight (that via, or the text says "druid flight" / names the NPC).

Header extras: `startInn` (the hearthstone is already set at the start), `knownNodes` (taxi nodes known at the start),
`xpModel = true` (warn when the XP model doesn't reach a `minLevel`), `phase` (the WoW Forever content phase the
pack is written for, a number; it is copied into the compiled header, `tools\packdiff.lua` reports a change, the
addon doesn't act on it yet).

Players can also say "not doing" a quest (saved per character) and undo their last 10 skips this session
(`/aog undo`); quests the server says don't exist (asked twice, at most one request per 0.5 s, 60 per session) are
passed over as "not on WoW Forever" until the next game build.

### Includes

`{ include = "<block>", id = "<prefix>", params = { ... }, cond = "..." }` expands the block in place. Every
expanded id is `<prefix>.<block step id>`; `{name}` in any block field is replaced by `params.name`; the include's
`cond` is joined to each step's with `and`. Includes may include other blocks, at most 4 deep. A missing block
is a build error. Block names are any Lua name (letters, digits, `_`; camelCase is fine); they never appear in
step ids. A `{name}` that is the whole field value keeps the parameter's type (`x = "{x}"` with `x = 50.4` gives
the number 50.4). Each expanded step's compiled row carries `inc=<block>@<params>` in `extra` (a trace for the
checker and bug reports; the addon ignores it).

The header `conditions` apply to the whole pack: they are not copied into each row's `cond`. The addon checks them
when it picks or lists packs for the character (v0.1: the faction-picked demo route).

### Item tokens (beta.9, item pictures)

The addon puts the item's own game icon before the item's name in the current step's text by itself when the step
names the item in a field (`item`, `useItem`, a `useitem` step's `item`, `item=<id>` in `cond`) and the text uses the
item's real English name (`Data\ItemNames.lua`, or the game's name). Write a token only where that isn't so: the text
names an item that has no field, or calls it something else than its real name.

- Form: `{item:<id>}` with a number above 0, e.g. `text = "Use the {item:247834} to start {quest}"`. It becomes the
  item's name (the game's, else `Data\ItemNames.lua`, else "item") with its icon; hovering shows the item's tooltip.
- In `text` and `da` (the same tokens in both); not in `why`, `qname` or other fields.
- Checks: packcheck errors on a malformed token (`{item}`, `{item:abc}`, `{item:0}`) and on `da` with other tokens
  than `text`; the 90-character rule and textlint count a token as the item's name (12 characters when unknown).
- After adding items, run `luajit tools/item_names.lua <ClassicDB.sql>` so `Data\ItemNames.lua` knows their names
  (Forever-only items aren't in CMaNGOS: the game's name is used).

## 3. Compiled file (`<pack folder>\Routes\<file>.lua`)

From v0.2.5 the packs ship in their own LoadOnDemand addons next to the guide: `AllinOneGuide_Alliance\` and
`AllinOneGuide_Horde\`, listed in `tools\data\pack-folders.lua` (a pack not listed there doesn't ship). The build writes
each folder's `.toc` (`<folder>_Forever.toc`: LoadOnDemand, `Dependencies: AllinOneGuide`, `X-AOG-Packs: <ids>`),
LICENSE and CREDITS.txt, and the index `AllinOneGuide\Data\KnownPacks.lua` (which pack is in which folder). The guide
loads only the folder a character needs. A compiled pack file is plain data and nothing else (tos T29): the build's
scan fails on any other code, `\ddd` escapes or long encoded-looking runs. Must-do quests (`tools\data\must-do.lua`):
a pack of the quest's faction whose levels overlap gets a warning without it; in the build's chain check (every
shipped pack of a faction) a must-do quest no pack has is an error, and so is a `joins` target that isn't built.

```lua
-- (SPDX header, wiki line, "compiled by tools\build.ps1 from packs-src\elwynn.lua; do not edit")
-- row fields: id|type|quest|npc|map|x|y|r|text|da|flags|cond|src|extra
local AOG = AllinOneGuide
if not (AOG and AOG.RegisterPack) then return end
AOG.RegisterPack({ id = "demo-elwynn", ... header ... }, {
    { id = "normal", title = "Normal", da = "Normal",
      sections = { "1|Northshire|Northshire" },          -- first row|title|da
      rows = {
        "eln-001|accept|783|823|1429|48.2|42.1||Accept {quest}|Tag imod {quest}||faction=Alliance|wiki|seen=2026-11;confirmed=0",
      } },
})
```

- The header is the source header without `routes`, `blocks`, `file` and `credits` (the credits are in
  `AllinOneGuide\CREDITS.txt`; the build fails when a URL is missing there).
- One string per step, 14 fields separated by `|`. Empty field = not set. Numbers are written plainly
  (`48.2`, no exponent). `flags` is comma-separated.
- `extra` holds the less common fields as `key=value;key=value` (keys sorted, lists comma-separated, booleans 1/0).
- Escaping in any field: `%` -> `%25`, `|` -> `%7C`, `;` -> `%3B`, `=` -> `%3D` (only in `extra` values),
  line breaks are not allowed. Nothing else is escaped; the checker fails on long encoded-looking strings.
- One row array per route; modes (from v0.3) are filter flags on the same rows. A mode gets its own route
  only where its path really differs.

## 4. Reading packs (addon side)

- `ns.Packs.Register(header, routes)` is the only entry point (pack addons reach it through the public
  `AllinOneGuide.RegisterPack(header, routes)`). Headers are read at login; rows are decoded only
  when a guide opens, a window at a time, through **one accessor** `ns.Packs.GetStep(route, index)` (frozen step
  tables). Nothing else reads rows.
- **Forward compatible:** a pack with `formatVersion` newer than the addon loads if `minFormat` is not newer;
  unknown fields are ignored, an unknown step type becomes a manual step, an unknown condition word makes the step
  "not applicable". A pack whose `minFormat` is newer is refused with "needs a newer All-in-One Guide".
- Saves keep progress by step id. On load, ids in `renamedSteps` are followed; skips of `retiredSteps` are kept
  in the save but ignored.
- Imported packs (v0.8) are stored as the pasted text, parsed into a cache kept in memory only.

## 5. Condition grammar (data, never Lua)

```
expr   := term { "or" term }
term   := factor { "and" factor }
factor := "not" factor | "(" expr ")" | atom
atom   := key "=" value { "," value }        -- any of the values
        | key (">=" | "<=" | ">" | "<") number
```

| Key | Values | Read from |
|---|---|---|
| `level` | number (`=`, `>=`, `<=`, `>`, `<`) | the player's level |
| `class` | class file names (`WARRIOR`, `PALADIN`, `HUNTER`, `ROGUE`, `PRIEST`, `SHAMAN`, `MAGE`, `WARLOCK`, `DRUID`) | client |
| `race` | race file names (`Human`, `Dwarf`, `NightElf`, `Gnome`, `Orc`, `Scourge`, `Tauren`, `Troll`, Forever races as the client names them) | client |
| `faction` | `Alliance`, `Horde`, `Neutral` | client |
| `sex` | `male`, `female` | client |
| `prof` | profession name | not read in v0.1: counts as true |
| `flag` | a named flag set by the player's mode / filters (`hardcore`, ...) | our settings |
| `spec`, `role` | reserved in format v1; count as true until v0.4 | - |
| goal words (only in `override` and checker goals): `done`, `inlog`, `ready`, `item` | `done=812`, `inlog=813`, `ready=813`, `item=750:3` | game state |
| `item` (v0.2, also in `cond`) | `item=<id>` or `item=<id>:<count>` (count 1 or more): that many in the bags. Only on steps with the `optional` flag (packcheck error otherwise); the step rides along while the item is there and comes back if it's looted after the step was passed (up to 15 steps back) | bag count (`C_Item.GetItemCount`, read only) |
| `skill` (v0.2) | `skill=firstaid>=50`, `skill=firstaid<50` (also `>`, `<=`); only `firstaid` so far; not learned / unknown = false | skill line rank (`C_SkillInfo`, read only) |
| `ammo` (basics batch) | `ammo<200` (also `<=`, `>`, `>=`, `=`): arrows / bullets the character has; a character whose ranged weapon needs no ammo, or an unreadable count = false (so `and ammo<200` shows a restock row only to whoever is low) | ammo slot count (`GetInventoryItemCount("player", 0)`, `UnitUsesAmmo`, read only) |

Conditions are parsed once and cached; they are evaluated while playing. A word the addon doesn't know makes
the step not applicable (packs from newer versions keep working).

## 6. Checks (`tools\packcheck.lua`)

Errors stop the build: duplicate or malformed ids (after includes), a missing block, include depth over 4, a
`renamedSteps` source that still exists or target that doesn't, a reused retired id, missing fields for the type,
coordinates outside 0-100, a condition that doesn't parse or uses an unknown word, a `src` not on the list, a `wiki`
fact without `seen` or without `confirmed`, a step text that doesn't start with a capital letter, a `grind` step or a zone return without `why`, a known-exploit id
(`packs-src\known-exploits.lua`), an encoded-looking string, a never-use word, a `|` or line break in a text,
`da` text with different `{placeholders}` than `text`, a `whileUntil` / `leadsTo` target that isn't a later step,
an `onWay` on a `fly` / `hearth` step, an `onWay` entry without `id` / `text` / (`quest` or `item`), an item-only
entry without `whileUntil`, a quest with no later covering objective or turn-in step, an `onWay` goal whose quest has
no accept step before it. Route lint warns at more than 3 `onWay` goals on one step, an explicit `whileUntil` on an
objective step that doesn't cover the goal (due there, not handed over), a quest already riding along as another
background goal, and an `onWay` goal with its own spot.
Reported (not errors in v0.1): total grind steps, travel per map in map percent, zone changes, backtracking, texts
over 90 characters, texts that don't start with a known verb.

Route lint (v0.2, `WARN` lines, never errors; facts from `tools\data\forever-facts.lua`, map ids from
`tools\data\maps.lua`): a turn-in before its accept, the quest log over its size minus 2, a quest with `xp = 0` and
no `why`, a level step more than 3 levels up with few hand-ins between, a grind without `why`, `hearth` before any
`sethearth` (or `startInn`), `fly` to a `node` before its `getfp` (or `knownNodes`), an unknown map id, the same
`dungeon` more than 2 visits in a row, and with `--previous <folder>` an id from the last release that is gone
without `retiredSteps` / `renamedSteps`.

Ride steps (format 3, B2): a `leg` that isn't in `packs-src\travel\travel.lua`, a leg of the other faction, a step
spot on another map or further than the dock radius from the leg's dock, a `ride` with `anyOrder` and an `onWay` on a
`ride` are errors; a `note` / `goto` whose text says "take the ... boat / zeppelin / tram / ferry" is a `WARN`
(migration help: use a `ride` step).

### Text style lint (`tools\textlint.lua`, from v0.1.1)

Step `text`, `da` and `why` are also checked against `tools\data\textrules.lua`: at most 90 characters, no
never-use words, no `&`, no version numbers, no `%s`-style formats, and no signs of copied quest text (Blizzard
tokens such as `$N`, narration words, more than 2 sentences, quote marks, runs of capital letters). These are
warnings, unless the pack header says `strict = true`; then they are errors. The addon's own locale texts are
always checked (English / Danish key and `{field}` parity, a length cap per spot with 40 % more room for Danish),
and `tools\build.lua` fails on a locale error.

Optional header field: `strict = true` (text lint findings are errors for this pack).

## 7. Where facts come from (v0.2)

Every step names its source in `src` (section 2). Two of them come from our own tools:

- **`rec`**: the dev recorder in the addon (`/aog dev on`, then `/aog rec on`; never on for players). It notes where
  quests are taken and handed in, loot and gather spots, vendors, trainers and dungeon entrances: map id, x / y and
  the NPC / object id (only from NPC and object GUIDs, never a player, never a name). `/aog rec export` gives plain
  `AOGREC1 k=v;...` records (header record `h=1;v=<addon version>;c=<client>;cnt=<records>;pg=<i>/<n>`; record
  fields `k` (accept, turnin, loot, gather, merchant, trainer, entrance), `q`, `npc`, `obj`, `ins`, `from` (start
  item), `m`, `x`, `y` (0-100), `n` (sightings), `it` (item ids)). `tools\recmerge.lua` merges exports: median
  coordinates, `seen` = sightings, at least 2 sightings by default, far-apart sightings marked `spread`. A recorder
  fact in a step: `src = "rec"`, `seen = "YYYY-MM"`, and `confirmed = true` once it matches the route.
- **imported facts** (`questie`, `forevdb`, `codex`, `cmangos`): `tools\import\import.lua` reads another project's
  data dump as data only (nothing in it is ever run), keeps only sources whose exact SPDX licence id is on the
  allowed list and whose version is pinned, drops Wowhead-derived, non-consenting and "all rights reserved"
  records, never keeps names, and writes a facts file whose every record carries `src` and the source's `spdx`,
  plus a data manifest (source, pinned version, counts, `dataVersion`). Each real source needs its licence checked
  before it is downloaded.

Between pack versions, `tools\packdiff.lua <old> <new>` lists kept / changed / gone / new step ids, suggests
`renamedSteps` and `retiredSteps` entries, and fails on a reused retired id.

Players report mistakes with the **report string** (`AOGR2 ...`, one line, from the Hub's "Report a mistake" page):
it is built by `AllinOneGuide\Data\Report.lua` (its fields are listed in `AllinOneGuide\DB\Serializer.lua`, kind
`R2`, with an Adler-32 checksum) and pasted into the issue form (`.github\ISSUE_TEMPLATE\mistake-report.yml`). A
report names the pack, version, step id and step hash, so a fixed step can be found again after renames.

## 8. Connectors (smart arrow, v0.2)

`packs-src\connectors\<area>.lua` holds the points the smart arrow leads through (doors, cave mouths, ramps, bridges,
gates, the tram, paths) and the "rooms" you can only leave through them. One file per area; all areas form one
graph (links may cross files and maps on one continent). Data only, one returned table:

```lua
return {
    area = "elwynn", formatVersion = 1, license = "GPL-3.0-or-later",
    connectors = {
        { id = "nsh-abbey-door-in", map = 1429, x = 48.7, y = 41.9, r = 3, kind = "door", hint = "VIA_ABBEY_DOOR",
          inside = "nsh-abbey", link = { "nsh-abbey-door-out" }, src = "own", confirmed = false },
    },
    rooms = {
        { id = "nsh-abbey", map = 1429, indoor = true, subzone = "Northshire Abbey",
          poly = { { 48.3, 40.8 }, { 50.0, 40.8 }, { 50.0, 42.1 }, { 48.3, 42.1 } }, src = "own", confirmed = false },
    },
}
```

| Field | Meaning |
|---|---|
| `id` | lower-case letters, digits, `-`; unique over all areas (connectors and rooms) |
| `map`, `x`, `y` | uiMapID and percent (0-100), like steps |
| `r` | yards that count as "reached" (1-15); default by kind: door / stairs 3, cave / ramp / tram 5, gate / bridge 6, path 10 |
| `z` | optional: the point's world height in yards (a lift's landing over a canal, two lift landings over each other); not shipped in `Connectors.lua`: the walking map's importer pins the point to the surface at that height (section 11 `pins`) so a live walk to it ends there |
| `kind` | `door`, `cave`, `ramp`, `bridge`, `gate`, `tram`, `path`, `stairs`, `lift`, `portal` (lift / portal: radius 5, "Take the lift" / "Through the portal") |
| `hint` | locale key of the line under the arrow ("Through the abbey door"); must exist in enUS and daDK; without it the kind's text (`VIA_KIND_*`) |
| `inside` | the room this point is in (nil = outdoors). A door is two points: one inside, one outside, linked. The arrow aims at the middle between them (when both are on one map), so place them on one line straight through the middle of the doorway (cave mouth), about the same distance from it on each side |
| `link` | walkable neighbours, both ways. An entry may be `{ "id", cost = <yards>, oneWay = true }`; `oneWay` only for a safe drop a normal player walks off, never a jump or trick |
| `src`, `confirmed` | `"own"` (our own estimate or a tester's `/aog rec` recording), `"spf"` (placed on Shortest Path Forever's baked walking grid, GPL-3.0-or-later: its floors, heights and steps) or `"cmangos"` (a bare position fact from CMaNGOS classic-db: a door / gate game object, or a cave's size from its dwellers' spawns on a 0.5 % grid; never paths or waypoints). Nothing is copied from other addons' waypoint data. `confirmed = true` once checked on Forever |
| room `poly` | 3+ corners in percent, not crossing itself; `indoor = true` also needs `IsIndoors()` (when the game answers) |
| room `chain` | `true` for a stairwell whose points inside it are walked in order (linked one to the next): the arrow joins at the nearest leg between two of them instead of aiming straight at any point of the room |
| room `grid` | `true` for a whole city (v0.3.1 P2): the baked walks lead inside it (from the walking grid), its lifts / portals / tram are where walks leave it; any other room keeps its hand connectors inside. Not with `chain` |
| room `openRoofs` | `true` only on a `grid` room (2026-12-04): the walking grid's ceiling data puts a roof over the city's open streets (Stormwind: one big building model), so the live walk lets roofs there cost as open ground (as in an indoor grid city) instead of going round them |
| `ramps` (file key) | (round 16) a list of tower ramps: `{ id, map, points = { { x, y, z }, ... }, pins = { "dock:<leg>", ... }, hint, hintDown, r, upLead, src, confirmed }`. (round 18) `upLead = false`: no lead up (the live walk finds the way up itself), only `down` (required then). (round 21) `down` points keep their z in the built file: from the platform the arrow starts down at the platform-height point nearest you (off a zeppelin at the platform's far end it no longer aims straight across the tower). A zeppelin tower's spiral whose loops lie over each other on the map: points foot first (3 or more, cell middles of the walking grid on the ramp, z for the checker only), `pins` the docks on its top (travel legs' tower docks). Up to a pinned dock the live walk leads to the foot, then the points in order (each reached only by standing within `r`, default 3 yd; never cut or planned again on it); from its platform down `down` (top first, 2 or more `{ x, y, z }`; a walker's way down differs from its way up on a spiral), then the live walk from the foot; no `down` = no ramp lead down. Points are chained by straight (not diagonal) grid steps. `hint` / `hintDown`: locale keys shown on the arrow (VIA_RAMP_UP / VIA_RAMP_DOWN). (phase 11) Stairs up to an NPC on an upper floor or a raised platform (file `stairs.lua`): the same ramp with `pins = { "npc:<id>", ... }` (CMaNGOS creature ids), hints VIA_WALK_UPSTAIRS / VIA_WALK_DOWNSTAIRS: a step whose NPC is pinned walks live to the foot, then up the points; its `down` leads down only from inside the room round its top. (routing G, 2026-12-11) A tower with a flight master on top: `pins` may also hold `"fp:<flight node>"` (the travel pick's flight pin, TravelPick `p.pin`), so a flight pick up there is led up the points too. Compiled without z |
| room `streets` | (round 13) only on an `openRoofs` room: lines `{ { x, y, z }, ... }` (percent, game yards for z) along the city's streets where people walk (Stormwind: CMaNGOS classic-db positions of its street walkers, a bare position fact, thinned to 1.5 yd). A roofed spot within 6 yd sideways and 6 yd of the line's height is a street (open ground) for the walking map and the wander test (`tools/import/streets.lua`). Not shipped: only the walking map bake reads it |
| room `subzone` | English name for the checker and people only; not shipped |

A whole walled city can be one room with `indoor = false` (its map's corners): you leave it through its gate.
A step may set `via = { "id", ... }` (forced points, also inline `{ map = 1429, x = 50.1, y = 39.0, hint = "VIA_KIND_PATH" }`)
or `via = false` (straight). In a row it is the extra key `via`: `-` for false, else comma-separated items, each a
connector id or `map/x/y[/HINT]`. The build also writes `room=<room id>` for every step whose spot lies in a
connector room (the addon then needn't test the outline for the goal). Step rules (`CC.StepCheck`, run by
packcheck and the build): a `via` id must exist; a spot inside a room needs a room with an exit; a `via` way
longer than 1.5x the straight line from the step before, with no `why`, is a warning.

`luajit tools/connectors.lua` checks the files (ids, links, rooms with an exit, no islands, map ids, ranges, kinds,
hint keys, one-way trick words from `known-exploits.lua`, `src = "own"`) and writes
`AllinOneGuide\Routes\Connectors.lua` (one `ns.SmartRoute.Register{...}` per area, without `subzone`, `src`,
`confirmed`; all of them inside one long string handed to `ns.SmartRoute.Later`, read on the arrow's first plan, not
at login); `--check` fails when that file is out of date.

### Baked walks (v0.3.1): `packs-src\walks\<pack id>.lua`

Outdoor legs whose straight line runs into a fence, wall, cliff or water get a **walk**: the points round it. A leg
is the walk from one step to the next (`tools\walklegs.lua`: every step with a spot ends one; fly / hearth start
the next at their landing, and so does a step with `lands`; a ride's leg is the walk to its dock and nothing follows it; class / race steps never
start one). The files are generated by `tools\import\walkbake.lua` from Shortest Path Forever's walking grid
(GPL-3.0-or-later; a local copy given with `--spf`, unpacked once with `tools\import\spf-unpack.py`; nothing of it is
stored but the points). The pull keeps the fewest points a player can follow while staying within 12 yd of each
straight piece. Steps with their own `via` and legs inside one building / cave are left out.

v0.3.1 P2 (several floors): an end on the wrong floor (a roof, the mountain over Ironforge, the floor under a lift)
is tried on every floor near it; flight / hearth legs start on the flight master's / innkeeper's floor. Legs in a
`grid` room (a city) are walked on the grid; a walk that needs a lift, portal or tram goes to it and on from its
other end, with the two connector ids in the walk. Legs into or out of any other room are walked from its way out /
to its way in (the connectors lead inside). Outdoor legs whose walk is over 1.5x the straight line (or missing) also
try the lifts. A walk that passes over or under itself gets a floor number on its points (and "Upstairs" /
"Downstairs" hints). `--report <file>` lists the legs with no walk.

```lua
return { pack = "<id>", formatVersion = 1, license = "GPL-3.0-or-later", spf = "1.49.2", corridor = 12, steps = {
    ["<step id>"] = { from = "<step id before>", a = { map, x, y }, b = { map, x, y }, za = <yd>, zb = <yd>,
        points = { { map, x, y, "VIA_WALK_UP" }, { map, x, y }, "uc-lift-w-bottom", "uc-lift-w-top",
            { map, x, y, nil, 2 }, ... } },
} }
```

`a` / `b` are the leg's two spots (percent, 2 decimals); `za` / `zb` the heights the bake stood them at (for the
test only, not shipped). A point's hint is stored only where it changes; the arrow carries the last one on (from
`VIA_WALK_AROUND`). Hints: `VIA_WALK_AROUND`, `VIA_WALK_UP`, `VIA_WALK_DOWN`, `VIA_WALK_SWIM`, `VIA_KIND_GATE`,
`VIA_WALK_UPSTAIRS`, `VIA_WALK_DOWNSTAIRS`; the 5th field is the floor (1-9). The build (after rooms and ride docks)
gives a step `walk = { a, points ... }` (row extra key `walk`, same item format as `via`, a floor as `/f<n>` after the
hint; written short: a point right after another point leaves out its map when it is the same (`x/y`), and a
`VIA_WALK_*` hint is written `~*`, e.g. `1429/41.2/65.3,41.5/66/~UP,1453/60.1/70.2/f2`; `Fm.DecodeVia` reads both
forms, `via` stays in the long form; the walks source files keep the long form) only while `a` and `b` still match the route; otherwise packcheck and the build warn "baked walk no longer
fits its leg" and the step has no walk until walkbake runs again. The build never needs SPF. `CC.WalkCheck`
(build): items in 0-100, hint keys in enUS, connector ids exist and come as linked pairs, floors 1-9, never with
`via`. In the addon the arrow joins the walk at its nearest piece (within 50 yd, else as before) and leads along it;
`via` beats `walk`. In a building it first leads out by the connectors; a walk to a building's way in goes on
inside by them; in a city the walk leads. A lift / portal in a walk: the arrow holds on its far landing until you
are on that map (both landings on one map: until you walk 15 yd off the shaft). A walk with floors is joined at the
first piece in reach and re-planned in walking order (the game gives no height), unless every point within 3 yd of
you is on one floor (then the nearest piece). v0.3.1 P5 (back to the walk): more than 12 yd off the piece it joins,
the arrow first leads to the nearest spot on it ("Back to the path"; not in combat), and on a walk it re-plans from
20 yd off (2 polls, at most every 3 s; in combat 40 yd / 5 s as before). So the bake keeps a piece only when every
spot on it (every 10 yd, up to 10 yd before its end) also reaches its end within the corridor ("foot-safe"), not
only its start. Tests: `routing_walk_all` (heavy, needs the SPF copy), `smart_arrow.lua`, `routing_perf.lua`.

## 9. Hunt paths (v0.3)

A kill / collect step (`objective`, `useitem`, `grind`) may carry a loop of points round the area where its mobs
usually spawn. Once the player is in the area (inside the step's `r`, or near a loop point) the arrow leads round
the loop, point by point, until the step is done; in combat it holds its point. Display only: our own static data.

```lua
{ id = "eln-obj-7", type = "objective", quest = 7, npc = 6, map = 1429, x = 50.0, y = 36.6, r = 30,
  path = "auto" },                                    -- filled from packs-src\paths\<pack id>.lua by the build
  path = { { 49.7, 36.1 }, { 49.4, 35.2 }, { 47.1, 35.6 } }, pathSrc = "hand",   -- or written by hand
  path = false,                                       -- checked: one target, no loop
```

| Field | Meaning |
|---|---|
| `path` | 3-12 `{ x, y }` points in percent on the step's map (a closed loop), `"auto"`, or `false` |
| `pathSrc` | `"gen"` (made by `tools\import\huntpath.lua`) or `"hand"`; needed with a point list |
| `pathOpen` | `true`: a there-and-back line (the arrow turns round at the ends) instead of a loop |
| `pathR` | yards that count as "reached" per point (5-30, default 12) |

In a row: `path=49.7:36.1,49.4:35.2,...` (`-` for false), `pathSrc=gen`, `pathOpen=1`, `pathR=15`. Older addons
ignore these keys.

`packs-src\paths\<pack id>.lua` (data only) holds `steps = { ["<step id>"] = { src = "gen", points = { ... } } }`.
`luajit tools/import/huntpath.lua --sql <local cmangos classic-db dump> packs-src/<pack>.lua` writes it from bare
spawn positions (never waypoints or other guides' points): spawns near the step spot and in its connector room, the
biggest cluster, group middles snapped to a 10 yd grid, ordered as a short loop. A step whose spawns give no loop
is reported: write `path = false` there.

Checks (`tools\pathcheck.lua`, run by packcheck and the build): errors for a `path` on another step type, an
unfilled `"auto"`, not 3-12 points, a point outside 0-100, no step spot, `pathSrc` missing, `pathR` outside 5-30,
a point more than 250 yd from the step spot, a leg over 120 yd, a point in another connector room than the step
spot, a point inside a `known-exploits.lua` `places` circle (`places = { { map, x, y, r yards } }`); warnings for
a loop over 600 yd (least travel) and two points closer than 5 yd.

## 10. Spawn spots (v0.3)

Kill / collect steps whose mob (`targetNpc` or `npc`) has spawn spots on the step's map get a spawn spot arrow
(setting `huntMode`: `auto` keeps the step's loop, hand-made or generated, and uses spots only where there is no
loop; `spots` prefers spots over any loop; `loops` only loops). Display only:
static data plus the player's own position.

`packs-src\spots\<pack id>.lua` (data only), one list per mob and map, nearest to the route's steps first:

```lua
return { pack = "demo-elwynn", formatVersion = 1, license = "GPL-3.0-or-later",
  targets = { ["6@1429"] = { { 49.7, 36.1, 180 }, ... } } }   -- { x %, y %, respawn seconds }
```

`luajit tools/import/spots.lua --sql <local cmangos classic-db dump> packs-src/<pack>.lua` writes it from bare
creature spawn rows (position and `spawntimesecsmin`): spawns within 400 yd of the pack's steps for that mob, grouped
within 20 yd, middles snapped to 5 yd, 2-40 spots per mob, respawn = the group's median clamped to 120-900 s (300 s
when unknown); spots inside a `known-exploits.lua` place are dropped. Only creatures, never gameobjects or waypoints.
The build compiles every file to `AllinOneGuide\Routes\Spots.lua` (`"x,y,r;..."` with x / y in 0.1 % and r in 10 s;
the targets and the rounds below are one packed text handed to `ns.Spots.Later`, unpacked on the first spot lookup,
not at login - line format in `tools\import\spots.lua` `SP.Compile`); `--check` fails when the compiled file is out of date. Respawn times are estimates: the addon always shows them with
"~" and never in combat.

### Spawn spot rounds (v0.3.1)

The arrow leads round a step's spots in a fixed order ("Spawn spot 1 of n", "2 of n", ...): it joins the round at the
nearest open spot, a spot reached (20 yd) is cleared at once and the next open one of the round follows.
`packs-src\spottours\tours.lua` (data only, generated) holds the round per spot list, keyed as the addon builds the
list (`"npc|npc@uiMapID"`: the step's targetNpc / npc, else its quest's mobs):

```lua
return { formatVersion = 1, license = "GPL-3.0-or-later", spf = "1.49.2",
  tours = { ["1890@1420"] = { o = "1890#1 1890#6 ...", d = "1890#2 1890#5",
    w = { ["1890#6"] = "33.12,62.5;33.2,61.9,VIA_WALK_UP" },
    e = "30.8,66.2>1890#6>31.5,66.2;31.98,65.15;32.16,62.77,VIA_WALK_ROAD" } } }
```

`e` (smart walk, 2026-12-03) = entry walks, `|`-separated: `from x,y>spot>walk`. `from` = where an "as you go" kill
step (no place of its own) starts: the step before it with a place on that map (map %); `spot` = the round's spot the
arrow joins at (of the nearest 4, the one with the lowest walk length minus half its yards on road); `walk` = the
points from where the walk starts (a building's way out by its connectors, else `from`) to that spot, same form as
`w`, empty when the straight line can be walked. The addon (`Engine\Spots.lua` `SP.Stand`) uses an entry when the
player is within 60 yd of its `from`. Walks follow a road only where it leads the same way (`tools\import\spfwalk.lua`
`W:Choose`: at most 20 % longer than the best walk without roads, 60 %+ of it and 40 yd+ on road); hints
`VIA_WALK_ROAD` ("Follow the road") and `VIA_WALK_ROAD_OFF` ("Leave the road here"). Step walks (`walk`, section 8)
follow the same rule.

`o` = the round (`npc#i` = that npc's i-th spot in `packs-src\spots`), `d` = spots left out (boxed in by walls, e.g.
in a house, while the camp has enough open ones), `w` = the walk to a spot from the one before it in the round
(`x,y[,HINT][,f<floor>][,m<map>]` in map %, the hint only where it changes), only on legs that can't be walked
straight. `luajit tools/import/spottour.lua --spf <SPF dir> --cache <unpacked grid> [--sql <cmangos dump>]
[--report file] [--check]` writes it from Shortest Path Forever's walking grid (rerun after `spots.lua`); the build
checks it against the spots and compiles it into `Routes\Spots.lua` (`ns.Spots.RegisterTours`). A list with no round
(or one that no longer matches its spots) gets a round worked out by the addon (straight legs).
## 11. Walking map (smart arrow live walk, 2026-12-04)

`AllinOneGuide_WalkMap\WalkMap<continent>.lua` (LoadOnDemand addon, loaded at PLAYER_ENTERING_WORLD while the smart arrow is on; generated, never edit) holds the walking surfaces of each continent for `Engine\LiveWalk.lua` (format 3). The same addon's first file, `LiveSearch.lua` (hand-written code, not generated), is the live walk's search (tiles, floor tracker, A*, straightening, frame driver): it calls `AllinOneGuide.RegisterWalkSearch(fn)` and `fn(LW, ns)` fills `ns.LiveWalk`, so that code is only read when the map loads, never at login. A walking-map addon without it counts as "old" (the arrow points straight):

- Made by `luajit tools/import/walkmap.lua <SPF folder> <SPF cache> AllinOneGuide_WalkMap` from Shortest Path Forever's walking grid (cells, steps, heights, ceiling, Data\RoadCells.lua road cover; never RoadEdges / RoadNodeCoverage). About 2 minutes for both continents.
- Each file: `AllinOneGuide.RegisterWalkMap(c, { v = 3, x0, y0, cs, C, ny, GX, GY, tiles = { [k] = ... }, layers = { [k] = ... }, pins = { [connector id] = node } })`; the addon reads only `v = 3` (other data is left unused). World x / y (yards, x north, y west) to cell: `gx = floor((x - x0) / cs)`, `gy = floor((y - y0) / cs)`; tile `k = floor(gx / C) * ny + floor(gy / C)`, cell in it `lc = (gx % C) * C + gy % C` (x-major). A missing tile = blocked.
- Surfaces: a cell has up to 4 (layer 0 = the land itself when it has one, else the main surface; then a roof, a bridge, a ledge or a cave over / under it). SPF surfaces of one cell within `WM.SAME` 5 yd of each other, stepping the same ways and joined both ways within 3 steps, are one layer (a steep slope sampled twice); such a layer steps only where every one of its surfaces does. Kinds: 0 blocked, 1 ground, 2 road (cover >= 0.5), 3 water, 4 under a roof. Steps go 8 ways (d = 1..8: (+1,0), (0,+1), (+1,+1), (-1,+1), (-1,0), (0,-1), (-1,-1), (+1,-1)), one way too (a drop off a ledge), each onto the next cell's surface nearest in height, unless that one is a dead end that way and another one goes on (round 10, `W:PickStep` / `W:Ahead` in `tools/import/spfwalk.lua`: from it, never stepping back against the way, no surface `SW.AHEAD` 4 cells farther on that way is reached; the ground under Thunder Bluff's bridge deck, a 3-surface ledge; the wander test's walker uses the same rule). Pieces that can't reach a piece of 150+ surfaces by their steps (roof tops, closed ledges) are left out, so is every surface whose own steps reach fewer than `WM.LAND` 300 surfaces (2026-12-11: a ridge or shelf of 150-299 surfaces with no way out, which a player's steps would only drop off; the same "part of the land" rule as SPF's walker), and so is the land under a city (`W:Buried` in `tools/import/spfwalk.lua`: a land surface with a built floor at least 15 yd over it, on at least 60 % of the cells within 5 round it - Stormwind's streets over a sheet of land, Orgrimmar, Grommash Hold; a bridge or an arch covers only a strip, so the road under it stays). (B13, 2026-12-14, `WM.TRAP`) A step whose landing nearest in height (where a walker ends up) is such a left-out pocket is no step either (it gets a cut mark): the walk goes round a rock top or ledge with no way off instead of over it.
- `pins[id]` = node `(gx * GY + gy) * 4 + layer` of a connector with a `z` (section 8; `--pins <dir>`, default `packs-src/connectors`): `LW.Start(..., goalId)` ends a walk to that connector on that surface only (a stale pin more than 2 cells off the point is ignored). Also `pins["dock:<leg id>"]` for a travel leg whose dock has a 5th value z (section 2, `ride` steps). (round 25) `pins["fp:<node>"]` for each flight master (its CMaNGOS spawn height; `--sql <ClassicDB.sql>`, default `plans/tools/data/cmangos/ClassicDB.sql`); a `door` / `cave` connector with no `z` whose spot has an open surface (a hill) over a roofed one is pinned on the roofed floor (its way in) or the surface nearest that (its outer point); and `pins["npc:<id>"]`, `["npc:<id>/2"]` ... for each NPC of a shipped route's talk / train step whose spawn's cell has several surfaces (`LW.NpcPin`: the one within 2 cells of the step's spot), so the walk ends on the floor the NPC stands on (a cave under a hill, a house's upper floor), never on the hill or roof over it. (B13, 2026-12-14) `pins["s:<mob>@<uiMap>:<x>,<y>"]` (x, y = the spot data's own 0.1 % numbers, `AllinOneGuide\Routes\Spots.lua`): the surface of a hunt spawn spot's CMaNGOS spawn (within `WM.SPOT_NEAR` 12 yd, the surface within `WM.SPOT_DZ` 6 yd of its height), only where the spot's cell has several surfaces and the spawn is not on the cell's ground layer (a cave under a hill, under a cliff top, a bridge deck); `Engine\Spots.lua` can give it to the walk to a camp as the camp's pin (`SP.CAMP_PIN`, off for now: measured worse; never while a stand-in point is led to). Only a floor with a way to the land is pinned.
- (round 12) In a connector room with `openRoofs` (Stormwind) a roofed spot is a street (kind GROUND / ROAD, not ROOF) when its ceiling is at least 10 yd up and it is open on two opposite sides (no roof there or as high a one): `WM.Street`; the addon no longer prices that city's roofs as open ground.
- (round 13) ... and also a roofed spot on a room's `streets` line (section 8) is a street.
- (round 13) **Danger** (`AllinOneGuide_WalkMap\Danger.lua`, made by `luajit tools/import/danger.lua --sql <classic-db dump> --csv <FactionTemplate / Faction CSV folder>`; never edit): `WM.danger = { format = 1, B = 64, off = 20000, rep = { [creature id] = faction id }, [0] / [1] = { [square] = records } }`, square = `(floor(x / 64) + 500) * 1000 + floor(y / 64) + 500` (world yards), 11-letter records in a 64-letter alphabet (A-Z a-z 0-9 - _, lowest first): x + off (3), y + off (3), level (1), flags (1: 1 hostile to Alliance, 2 to Horde, 4 elite, 8 reputation faction), creature id (3). Kept: creatures hostile to a side, or of a reputation faction. (round 18) With `--spf <SPF folder> --cache <SPF cache>` also `lay = { [0] / [1] = { [square] = 3 letters a record } }` for squares with a creature in a cell with several walking-map surfaces: the surfaces it reaches from its spot (round 19: a layer bit set 1-15 (bit l = layer l) as one letter of the 64-letter alphabet - every layer of its own cell with an SPF surface within `layDz` (15) yd of its height; `x` = any) and its height (z + 1000, 2 letters); a camp's reach then starts on those surfaces only (wildlife under a bridge stays under it; a guard on a ledge 3 yd under the ground's surface, or an inn's cellar under its floor, still steps onto it). `layDz = 15` is written next to `lay` (the wander test's judge seeds SPF's nodes within it). (round 20) Also `r3 = { [0] / [1] = { [square] = per record a count (1 letter, at most 63) then 3 letters a surface } }` and `r3Dz = 10`: the walking-map surfaces within a creature's reach in 3-D at most `r3Dz` yd over / under its spawn height that its steps may not reach (aggro is distance and sight: a creature on a ledge over a path); a surface is cell offset + layer `((dx + 8) * 17 + dy + 8) * 4 + layer` (2 letters) and its 3-D yards (1 letter, floor); the live walk counts it when those yards <= the reach + one cell (LiveSearch `Reaches`). (round 22) `r3` now holds the creature's TRUE reach wherever the arrow's own walk-map steps would need more: per walking-map surface the least reach at which it gets there by SPF's own steps or in 3-D within `r3Dz` yd of its height (the smallest over that surface's SPF nodes, `tools\import\danger.lua` `TrueNeed`), kept only where LiveSearch's walk-map steps (`ReachNeed`) need more; its yards letter = that reach + one cell (floor, at most 63); the count is 1 letter 0..62, or `_` (63) and 2 letters. The arrow and the wander test's judge read this same table. (round 21) Both are written into the square's own string, not separate tables: `[square] = "records|lay|r3"` (either part empty when that square has none; a square with neither is the records alone), one line a square, no indent (the same data, 1.94 -> 1.44 MB); LiveSearch `Square` reads both layouts. The live walk prices a cell within a creature's reach (20 yd +/- 1 a level, 5-40) that attacks you: x10 when it attacks only your side (towns, guards), x6 an elite of at least your level - 2, x3 a camp 3+ levels over you; the start's and goal's own 30 yd are free, and straightened pieces never cut into it. Who attacks you: this session's nameplates / target (`LW.seen`, LiveWalk.lua) first, then your standing (`Co.FactionStandings`, Hostile = -3001 or lower) for a reputation faction, then the side bits.
- Letters: an 88-letter alphabet (printable ASCII from `#` on, without `[`, `\`, `]`; letter i = value i); numbers of several letters are base 88, highest first.
- `tiles[k]` = layer 0 of each cell: value = kind * 256 + its 8 steps onto layer 0 (bit d - 1); below 256 = blocked. A number (every cell that value) or a string: first letter P = palette size (P <= 80), P palette values of 2 letters, then per run a palette letter, optional repeat letters P..86 (= 1..87-P more) or letter 87 + 2 letters (= that many more). Wide tiles: letter 87, the palette size in 2 letters, the palette, then runs of (entry 2 letters, length - 1 in 1).
- `layers[k]` = records of the tile's cells with more than one layer or whose layer 0 steps onto a layer above 0 next door, in cell order: the gap to the record before (1 letter; letter 87 + 2 letters = the cell itself), a header (layers - 1) + 4 x (has an up part) + 8 x the ground layer, the up part (layer 0's steps onto layers 1-3: 2 bits a way, 3 letters), per layer 1.. its steps (base 5 a way, d = 1 lowest: 0 none, t + 1 = onto layer t; 3 letters), and with more than one layer their kinds (kind - 1, 2 bits a layer, 1 letter). (round 19) Header + 32 = the cell has extra one-way drop steps, written last: a count (1 letter), then per step 2 letters `la * 32 + (d - 1) * 4 + t` (out of layer la, way d, onto layer t of the next cell): SPF steps onto another surface of the next cell at least `WM.DROP_DZ` 3 and less than `WM.DROP_MAX` 12 yd under you (into water less than `WM.DROP_WET` 7: a canal, not the sea under a pier) that the layer's own step that way (nearest in height) doesn't take (a merged layer: every one of its surfaces has it), kept only when the layers' own steps don't reach that surface within `WM.DROP_NEAR` 6 steps - a drop off Stormwind's roofed walk into the canal. (walk map 1.0.0-beta.7, `WM.SIDE_STEPS`; env `AOG_WM_SIDE=0` = off) The same list also holds every other SPF step that way onto a kept surface of the next cell, from any surface of a merged layer (not only steps every surface has), except a step `WM.TRAP` cut: a house's doorway or a tower's stair whose floor is not the surface nearest in height (the land under it is), or that a merged layer's surfaces disagree on, stays a way in. One 3-12 yd down is a drop as above (< 128); one level with you or up (the target less than `WM.DROP_DZ` 3 yd under you) is a side step, written `WM.UP_BASE` 256 + la * 32 + (d - 1) * 4 + t (256-383): a normal step, not a drop (no drop price, no "Walk down" point; the walker takes that surface). Cut marks stay 128-159. Same `WM.DROP_NEAR` filter for both. Such a cell always has a record. The live walk takes a drop only in its search (`LW.DROP_COST` 40 yd extra), never in a straight-line check; the arrow's point there is a drop (hint "Walk down").
- The router (A*, from every surface you may stand on, the ground layer first): road 1 per yard, other ground `OFF_ROAD` 1.25, water x3, roof x6 (not the building the walk starts in or goes into), ground beside a roof x1.5; diagonals only past two walkable cells and never brushing a house; straightened pieces (`LW.Pull`) keep 0.3 cell off walls and houses, keep 75 % of the road, at most 70 yd, the last one checked to the goal itself. `LW.Here` follows the surface you stand on from read to read (indoors picks roofed / open); stuck (trying to move, no closer for 3 s) drops the surface the walk assumed (`LW.Doubt`).
