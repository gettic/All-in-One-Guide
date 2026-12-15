# All-in-One Guide

One leveling guide addon with one guide window and a waypoint arrow. It can hold many guides as guide packs, so you only need one guide addon in game.

Made for WoW Forever (interface 16001). Version: 0.3.1-beta.11.

## What you get

Normal leveling routes from level 1 to 60, for both factions.

| Part | What it has |
|---|---|
| Start routes | One for each starting area (for example Elwynn Forest, Dun Morogh, Teldrassil, Durotar, Mulgore, Tirisfal), up to about level 11-18 |
| Normal routes | Alliance and Horde 1-20, 20-30, 30-40, 40-50 and 50-60, one after the other |
| Demo routes | Elwynn Forest (Alliance) and Durotar (Horde), about 1-6 |

- Alliance 20-30 reaches about level 30 for night elves too (a Darkshore and Wetlands prospector chain, Redridge quests). New Duskwood quests for everyone.
- First pass: in places your level may run a bit behind the route. Version 0.3.0 goes over every route.
- Routes avoid grinding. A short, optional "keep killing until it drops" step appears only when the item starts a quest chain.
- When a route ends, an end card shows the level you reached and a **Play next** button. It opens the route that goes on from there, at the right step. The Guides page has the same card. When you finish a route while playing, the next one opens by itself after 2 seconds (after the fight, if you are in one), and Undo goes back. A routes addon that is turned off still needs your click. Switch: Steps > "Open the next guide by itself" (on by default).
- Timed quests show the quest's time left, and escorts and events show "wait up to N min". It is only a countdown; it never does anything for you.
- The guide follows the game itself (quest log, finished quests, level, bags, position). It only remembers which step you are on, and your skips.
- The guide window shows only the step to do now, with its optional box under it. The arrow points to the spot.
- Quest facts come from the Warcraft Wiki, Questie, CMaNGOS and ForeverDB (see [Credits](#credits)). They are not yet all confirmed on WoW Forever. If a step looks wrong, please [report it](#report-a-mistake).
- Texts are in English only for now (see [Language](#language)).

## What it can do

| Part | What it does |
|---|---|
| Steps | Optional steps never block. Some steps can be done in any order. Steps that need a higher level say "in 2 levels" and return when you get there. A quest the guide passed because you were a little under its level comes back once you reach the level, as an optional extra while you are near its quest giver (or when the route goes back there); its follow-up steps come back when you take it. Quests that don't exist on WoW Forever are skipped by themselves. If you play out of order while the guide shows a walk, a flight path, a trainer or a note (or a step you picked), it moves on by itself once you do a step further on, such as taking the next quest or learning a flight path. |
| "Only if you have it" steps | Some optional steps show only while an item is in your bags (for example "use the book if a kobold drops it"). If you loot it later, the step comes back. Optional turn-in and objective steps show only once their quest is in your quest log. In Elwynn, one short optional step (about 3 minutes, skip it any time) kills more kobold vermin until the Nibbled-On Book drops, because it starts a quest chain worth about 1,700 XP. |
| Skips | Skip a step, or say you're not doing a quest (its follow-ups drop out too). The Undo line stays 30 seconds and names what it takes back ("Skipped: Kill Hogger"); `/aog undo` works later too. The "Skipped steps" page (`/aog skipped`) lists your skips with **Bring back** for each. |
| Item button | Above the window, to the right of the target buttons (on the left when it is the only one). It holds the quest item the step needs, or your hearthstone. When [smart travel](#smart-travel) finds your hearthstone or a class teleport faster, it offers that (the step's own quest item always comes first). It also shows an item that starts a quest (like the Nibbled-On Book) as soon as it is in your bags, with a yellow "!". It is offered on the steps before the step that uses it and shortly after, not only on that step. Click it to open the quest (you still press Accept); a plain mouse click works, also with the game's "cast on key down" option on. While you farm for such an item, it shows "Farming for: {item}". Its "use it now" ring is gold; red only means the item is missing. You click it; the addon never uses anything by itself. In combat it stays as it is and catches up right after. Setting: Guide window > "Item button" (on by default). `/aog selftest` says why the button is hidden. |
| Step notes | A short dim note right under the current step's text says why the guide does it. It fills the room beside the 3D view, then goes on under the view for at most two more lines; a longer note ends in "..." and the whole text is in the step's tooltip. When the window can't grow (in combat, at the top of the screen), the note waits. Setting: Steps > "Step notes" (on by default). |
| Item pictures | The guide window shows an item's own game icon on the current step only, never in step tooltips. The icon is a small tile at the left of the note line under the step (like the kill sword on goal lines), and at the left of the step text only when that line has no step icon (next to the 3D view). Goal lines show the item icon instead of the small square. The item's name in the step text and the note is a coloured name: hover it to see the game's item tooltip (clicking does nothing). Items a step only names in its text (like the Nibbled-On Book) get their picture too, and so do items new in WoW Forever. Setting: Steps > "Item pictures" (on by default). Item names come from the game, or from CMaNGOS (GPL) data before the game has loaded the item. |
| "Use it now" reminders | The step button glows (and gently pulses) when the target is in range, when you are at the spot, or right after you loot the item. In the menu: off, glow, glow and text, or glow, text and sound (sound is off unless you pick it). |
| Hints | Hearthstone (ready now or in N minutes; a warning if it is set to another inn than the route expects) and flight paths (new one here, one you lack, which place to pick on the flight map). Known flight paths are remembered per character. A flight path counts as known only when the game clearly says so or you open a flight master. When the game hides a cooldown (in combat and similar), the hearthstone or a quest item is never called ready. |
| Arrow | One arrow for everything: your corpse after you release, then a spot another addon asks for, then a spot you picked, then the step. It turns green when you face it (a lighter green dead ahead), yellow to the side and red behind. It shows the distance along its way and the time to get there. Every step with a place in the world gets an arrow. See [Arrow and steps](#arrow-and-steps). |
| Smart arrow | The arrow leads round fences, walls, cliffs and water, through doors, cave mouths and gates, and up and down floors, stairs and lifts. See [Smart arrow](#smart-arrow). |
| Smart travel | For far steps the arrow says when a flight, boat, zeppelin, the tram, your hearthstone or a class teleport is clearly faster than walking. See [Smart travel](#smart-travel). |
| Path line | The way the arrow leads you (round obstacles, through doors and cave mouths, or straight) shows as dots on the world map and the minimap. See [Path line](#path-line). |
| Corpse arrow | After you release, the arrow leads you back to your corpse the way you came. See [Corpse run](#corpse-run). |
| Quest items | Tells you when a looted item starts a quest, and gives advice for each quest item in your bags. See [Quest items](#quest-items). |
| First Aid | With First Aid learned, an optional box says what bandages to make and when to train. See [First Aid](#first-aid). |
| Map pins | Pins for the current step only (an any-order group's other open stops too, at most 12) on the world map and the minimap, in the same colours as the step icons. Minimap pins follow you smoothly as you move. Click one to point the arrow there. Each kind can be turned off in the menu. |
| Guide window | One window with the zone, the current step, its optional box, info chips and a progress bar, in a black and red look with rounded corners. See [The guide window](#the-guide-window). |
| Target buttons | Buttons that target the NPCs and mobs your step names, one per kind (English game only). See [Target buttons](#target-buttons). |
| Quest giver check | Quests your race or class can't take are left out of the route up front. If a quest NPC doesn't offer a quest the guide wants, the guide skips it for now. See [Quest giver check](#quest-giver-check). |
| Lost quests | When a route quest leaves your quest log, the guide goes back for it or skips it by itself. See [Lost quests](#lost-quests). |
| Time left | A chip shows how long the rest of the guide should take. It learns your own pace. |
| Optional box | Quests you do "as you go" and optional steps each get a box under the current step, with a **Skip it** button. See [Optional box](#optional-box). |
| NPC talk helper | In an NPC's quest list, quests your route takes get a small tag and the rest can be faded. See [NPC talk helper](#npc-talk-helper). |
| Tooltip step line | Mobs, NPCs and objects that are part of your current step get one line on their tooltip. See [Tooltip step line](#tooltip-step-line). |
| Guide menu | One window for guides, settings, quest items, reports and About. See [The guide menu](#the-guide-menu). |
| 3D view | The NPC or mob of your current step turns as a 3D model, by default inside the guide window. See [3D view](#3d-view). |
| Mob areas | On kill and collect steps the arrow leads you round the spots where the mobs spawn, one after the other. See [Mob areas](#mob-areas). |
| Ghost | Walking as a ghost doesn't tick travel steps. |
| Full quest log | Shows which quests the route doesn't need. |
| Travel steps | Fly, hearthstone, get a flight path, set your hearthstone, learn, train, use an item, notes, and grind as a last resort. A hearthstone step also ticks when you are bound at the innkeeper, not only by the inn's name. |
| Train steps | The guide picks your class trainer live: the nearest one on the map you are on, else the one in the step's city, else the nearest. A druid who knows Teleport: Moonglade gets the Moonglade trainer. The arrow and the target button go to that trainer. |
| Live training | The guide knows which class spells you can learn at your level and what they cost. After a level-up (also after a quest, a revive or money you looted), when your class trainer is close (at most about 60 seconds out of your way), "Train <spells> (<cost>)" comes first by itself, with a "Training first: your trainer is 12 yd away" line and Undo. Never in a fight, dead, on a flight or a boat, or while you picked a step yourself. The step ticks itself when you close the trainer window having learned it all. Walk about 100 yd away, or press Next or Undo, and that trainer waits until your next level. Spells you can't pay for yet show as one line: "Train <spells> when you have <gold> more". It comes back when you loot the money. Only your own class trainer's spells count: no mage teleports or portals (the portal trainer in each capital teaches those), no other faction's spells. A spell the trainer shows as unavailable at your level (it needs a quest spell first) drops out once you have opened the trainer window, and comes back after you learn that spell. The route's own class train steps show only when there is something to learn. |
| Boat, zeppelin and tram | Each trip is its own step with its own icon. The arrow leads to the dock (end of the pier, zeppelin tower, tram platform). The window then says to wait there, how often it leaves ("about every N min") and how long you have waited. On board the arrow hides, and the step ticks when you arrive, by the ride or any other way (a flight, the hearthstone). |
| Start at my level | A character past the start of its route, with no guide open (or an untouched one), gets an offer on the guide window's notice line: start the route where someone following it from level 1 would be at your level. Nothing opens or moves until you click **Start here**. **Don't ask again** turns the offer off. The Guides page has the same card, and `/aog start` does it too. `/aog undo` goes back. Earlier quests below your level are left out and never pull the guide back. |
| Travel table | The guide knows every flight master, inn, boat, zeppelin and the Deeprun Tram. Flight paths you already have are ticked off by themselves. The arrow knows the lifts (Undercity, Thunder Bluff, Freewind Post and the Great Lift), the Ironforge gate and tram, and the Darnassus portal. |

### The guide window

From the top:

- The title: the zone, then the current step's coordinates (for example "Elwynn Forest  50.0, 36.6"). A step in another zone shows that zone's name instead. The distance shows at the right of the title when the window is wide enough.
- The current step: the 3D view on its left, the verb in colour, "for <quest>", the grey note, and its goals underneath. The goal to do now is marked red. Note steps are tagged TIP.
- Quest levels show as "[11]" in a colour for how hard the quest is, and turn-ins show the XP ("+1,350 XP"; less once you have outlevelled the quest). Switch: Steps > "Quest level, XP and enemy level" (on by default).
- Elite, group and dangerous steps get a red warning line, for example "Elite: bring a friend or skip it". A group quest shows "N players suggested" only when the quest data gives a size; otherwise it just says "Group quest". In the small window such a step ends with " · Elite" (or Group / Danger).
- The tick box at the right end of the step's first line. Tick it when you have done something the game can't see (a trainer, a note, a flight) and the guide moves on; on a quest step a tick skips it. Undo takes it back; after a `/reload`, go Back to the step instead. Right-click the box for the step's menu. Switch: Guide window > "Tick box on the step" (on by default).
- The [optional box](#optional-box), when the step has optional work.
- Kill steps show a sword icon, and go-to steps a map pin. A finished step shows only a green tick tile at its left.
- Info chips: guide, level / XP (with your rested XP) and time left.
- Back, a progress bar ("step 14 / 53 · 26 %") and next. Only the current step shows; use these arrows to move between steps. The progress bar's menu lists "Coming up" (the next 5 steps) and "Done".
- "Peek at the next steps" (Guide window settings: Off by default, Next step, or Next 3 steps) shows the next steps under the current one. Click one to make it the current step (Undo goes back). Not in the small window; during a fight it waits until the fight is over.
- With no guide open, the window has a **Choose a guide** button.

How it behaves:

- The window fits the step's height by itself. A tall step makes it grow up (its bottom edge stays), and it shrinks back on the next step. It keeps its top on screen.
- You can move the window right up against every screen edge. It can't be lost off screen. At the very top, the item and target buttons move under the window.
- The window redraws at once on a level-up or XP change.
- A finished route stays finished after `/reload`.
- Finished goals fold into one "3 done" line (click to open). A goal that just finished flashes green first.
- Drag the right edge or the bottom-right corner to make it wider or narrower. Not while locked or in combat (the corner not in small mode). Width is saved per character.
- Default background opacity is 90 % (Settings > Guide window: "Background opacity").
- The window looks the same in and out of combat. It stays put at login, also when its scale isn't 100 %.
- Settings > General: "Hide during fights" (the window comes back after; the item and target buttons stay for that fight) and "Hide in dungeons" (it opens again when you leave). Both are off by default.
- An optional game sound when a goal or the step is done: Steps > "Sound on goal or step done" (off by default).

### Target buttons

- English game only. Setting: Settings > Guide window > "Target button" (on by default). Each button has its own key binding (see [Key bindings](#key-bindings)).
- Buttons above the window, on the left (the item button is to their right). Not in small mode. When you press one, it targets the NPC or mob it names (`/targetexact`).
- It works on every step that names someone: mobs to kill, quest givers and hand-ins, flight masters, innkeepers, your class trainer on train steps, and the NPC you escort (the arrow still goes where the step says).
- A step with more than one kind of mob gets one button per kind, up to 8. The ones you still need come first; a kind your quest log shows as done is left out. With no kill goal open, the kind with a spawn spot nearest to you comes first.
- Its tooltip says "Click to target it (when it's in range)".
- It also puts a raid marker on the mob it targets (the moon by default); the marker icon is not drawn on the button itself. It never covers another marker, and pressing again moves the marker to the next mob. Settings > Guide window: "Marker on the target" picks any of the 8 markers or off, and "Mark in groups" (on by default) allows it in a group.
- If your target is already tagged by someone else (no XP or loot), the window says so under the step.
- It never targets by itself. The buttons only change outside fights.
- Mob names come from CMaNGOS data (GPL).

### Quest giver check

- Setting: Settings > Steps > "Skip quests not offered yet" (on by default).
- Quests your race or class can't take, or that another quest you did closed, are left out of the route up front.
- When you talk to a quest NPC and a quest the guide wants isn't in their list, the guide skips that quest and its follow-ups for now. A short "Undo" line shows for 10 seconds (right-click it: Report this). Hover it to see why (level, a quest first, or the data). A one-quest window that opens straight away is checked too. It brings the quest back when it may be ready.
- Notice lines in the guide window wrap onto a second or third line, so the whole quest name and reason show. The key fact comes first, for example "Quest not available yet: <quest>".
- The guide knows the levels of most route quests (CMaNGOS data), so grey quests of an overlevelled character are never marked "not offered yet".
- The notice's menu has "Show it again", and "Report" fills in a report draft that you send yourself.
- The quest comes back by itself when the NPC offers it later, after a level up (only if you are near), or after a hand-in that may unlock it.

### Lost quests

- Setting: Settings > Steps > "Handle lost quests" (on by default).
- When a route quest leaves your quest log (it vanished, failed, or you abandoned it), the guide decides by itself:
  - near its quest giver, it goes back for it;
  - far away and little XP, it skips it;
  - far away and a lot of XP, it asks once ("Lost quest, 1,250 XP: <quest>" with **Go back** and **Skip it**), and skips by itself after 15 more steps or in another zone.
- A quest you abandon yourself is left out. Take it again and it is back.
- Every choice has a 10-second Undo.

### Optional box

- Quests you do "as you go" and optional steps each get their own box under the current step.
- A box has the heading "OPTIONAL - do it at the same time", the quest's name and XP, a short line on which creatures drop what and what to do ("Kill them as you meet them"), and the live counts (for example 3/8).
- **Skip it** is the same as "Not doing this quest". Undo brings it back.
- At most 2 boxes show, then "+n more optional". Hover the step to see the "as you go" goals by name, under "Optional, for <quest>:". Small mode shows one short line per box.
- Finished parts move to the bottom and stay until the whole goal is done.
- A box goes away when you reach the step that does the same work, and hides while its quest isn't in your log.
- Only quest progress is counted, never kills from the combat log.
- A walk is not skipped just because the "as you go" goal right after it is already done.
- The First Aid tips have a box of their own (see [First Aid](#first-aid)).

### NPC talk helper

- In an NPC's quest list (gossip and quest greeting), quests your route takes get a small tag: "Route: step 14", "Turn in: step 9" or "In a later guide". Quests not on your route are faded.
- Under the accept window one line says "On your route: step 14, ~450 XP", "Not on your route", "Skipped on your route: ..." or "Not on this route: in <guide>".
- Hints only. It never clicks, accepts or closes anything, and every quest stays clickable.
- Setting: Settings > Steps > "Mark route quests at NPCs": Off, Mark, or Mark and dim (default).
- Addons that replace or reskin the quest and gossip windows may hide the tags or the line. Nothing breaks.

### Tooltip step line

- Hover a mob, NPC or object that is part of your current step and its tooltip gets a last line, for example "Step: Kobold Vermin slain 4/10", "On the way: Young Wolf slain 0/4" or "Step: Accept <quest>". A finished goal says "(done)".
- It matches by the NPC id in the step or by the goal's name. Loot-only goals show only when the step names the mob.
- If the tooltip already shows the quest (the game's own quest lines, or Questie is installed), the line is short: "Part of your step" or "Do this on the way".
- Hints only. Nothing else happens on hover.
- Setting: Settings > Steps > "Step line on tooltips": Off, Short (no counts) or With counts (default).

### The guide menu

Open it with `/aog`, the first row of the minimap button's right-click menu, left-click the menu button in the guide window's title bar, or "Open guide menu" in the options menu. It always opens on the Guides page, where you pick guides. "Choose a guide" in the right-click menu and the guide chip ("Click to choose a guide") open it too. The page always opens with every guide showing (an old search or filter is cleared). With no routes installed, it says where to get them. Pages:

| Page | What it has |
|---|---|
| Guides | Every installed guide as a card with its levels, steps and how far you got. **Switch** changes guide. Search, and Alliance / Horde filters. A guide whose pack is missing or turned off says so, with a **Turn on** button when it is turned off. The open guide's card has a "..." menu (Start over, Skipped steps) and a **Show the guide** button while the window is hidden. |
| Settings | Find a setting, General, Guide window, Arrow, Map pins, Steps and Advanced, with sliders and drop-downs. |
| Quest items | Advice for each quest item in your bags. |
| Report a mistake | See [Report a mistake](#report-a-mistake). |
| About | Version, licence, links and credits. |

**Start over** asks first and clears your skips, ticks and place in that guide (quests the game says are done stay done). Undo, or "Bring back my old progress" on the guide's card, takes it back, also after a `/reload`. `/aog restart` does the same for the open guide.

Options > AddOns > All-in-One Guide has one button that opens the guide menu. The small options menu is short; the rest is in Settings.

Settings that move the guide window (width, scale, follow UI scale, "Reset this page" on Guide window, `/aog resetpos`) wait until a fight is over and say so in chat, so the step button stays in place.

### Arrow and steps

- Every step that has a place in the world gets an arrow: quest pick-ups, hand-ins, trainers, flight paths, inns and objectives (places from QuestieDB spawn data, the one nearest the route). Left without one: quests started by an item, learn steps with no NPC, objectives inside dungeons, and a few quests with no known place.
- A go-to step ticks and the guide moves on when you are close enough: 15 yd on foot, 25 yd mounted, 40 yd when you are faster still. A step that sets a wider spot keeps it. Inside buildings and caves, on steps led through a door, and on "leave the area" steps the step's own spot counts.
- When you can't get any closer (a wall or a cliff is in the way), the step counts as reached too: within 30 yd (40 mounted, 8 yd when the goal is indoors), after about 10 seconds of running without getting nearer, out of combat.
- A go-to step you already left behind on the way to the next place ticks by itself.
- A "use an item" step that isn't part of a quest ticks when you use the item.
- "You're there" under the arrow stays until you are 3 yd past the spot, so it doesn't flicker at the edge.

**Distance and time.** The arrow's number is the way left along the route it leads (round buildings, through doors), not a straight line. The guide's title bar shows the same. While you walk toward the goal it adds the time to get there, for example "214 yd · 0:31". The time comes from your real speed, so it also fits when mounted or as a ghost. Standing still or walking away shows the distance only.

- Settings > Arrow > "Arrow shows": Distance and time (default), Distance, or Time.
- Settings > Arrow > "Distance": yards (default, the game's own unit) or meters.

**Arrival.** When you get there, the arrow becomes an arrival mark that gently fades in and out, one ripple goes out, and "You're there in 0:42" shows for 5 seconds, then "You're there". With General > "Stop flashing and pulsing" the mark stays still.

**More on the arrow.**

- Hover the arrow to see what it points at ("Next:") and the way ("Way:"). When the arrow shows "+3", a line says "+3: 3 more stops on the way".
- A goal on another continent says so under the arrow, for example "Go to Kalimdor". Lifts show "Lift up to <place>" or "Lift down to <place>".
- Park the arrow at a screen edge and the text under it stays on screen.
- Settings > Arrow > "Keep the arrow when hidden" (off by default) keeps the arrow while the guide window is hidden.

### Corpse run

- After you release, the arrow points to your corpse, also when the graveyard is in the next zone. There is no corpse arrow when the corpse is on another continent.
- Settings > Arrow > "Lead me back the way I came" (on by default): the arrow leads you back along the way you walked before you died. The way is kept over a `/reload` or relog. A flight, hearth or portal starts the way fresh.
- Died in a dungeon: the arrow leads to its entrance ("Back into the dungeon").
- As a ghost the arrow always shows, also with the guide window closed (unless you turned the arrow off). A gravestone sits left of the distance.
- A `/way` or "Point the arrow here" you set as a ghost goes first, until you clear it. Spots other addons ask for never go before your corpse.
- When the game says you are close enough, the arrow says "Close enough to revive".
- The addon never releases, revives or clicks anything for you.

### Smart arrow

Settings > Arrow > "Arrow" (also "Arrow: ..." in the arrow's right-click menu) picks how the arrow leads:

| Choice | What it does |
|---|---|
| Steady (default) | One place at a time: a door, a flight master, the way round a hill, then the goal. The line under it ends with where that is ("on your left", "ahead"). |
| Walking | Follows the whole walk. |
| Straight | Points straight at the goal. |

- While it leads to a door, cave mouth, gate or a point on the way, the arrow has the same red-to-green colour as everywhere else (red when facing away, green when on course). Under it is a line like "Through the abbey door". "+2" at the end of that line means two more doors, lifts or caves follow.
- The arrow always says where it leads under the distance, for example "To the nearest spawn spot" or the step's own text.
- The arrow turns smoothly: small changes ease in, a big turn shows at once. Your own turning is never slowed.
- The arrow gives one short pulse when you pass a door (not with "Stop flashing and pulsing", and not when it points straight).
- "Point straight at the goal" in the arrow's right-click menu turns it off for that one spot.
- It only shows the way. It never moves your character.

**Walking map.** The arrow plans the walk from where you stand, every time you move. It never leads you back to where a walk started. The map is the `AllinOneGuide_WalkMap` addon (see [Install](#install); it loads while the loading screen is up). It knows several levels (a bridge and the road under it, a cave under a hill, a ledge), follows which level you are on, and leads into the building or cave a goal is in. If the folder is missing, turned off or doesn't match the guide's version, the guide says so once per login in chat (not again after a `/reload`) and the arrow points straight. `/aog selftest` shows the map's state.

**Round obstacles.** The arrow leads round houses, fences, walls, cliffs and water. The line under it says what to do: "Go around", "Follow the path up", "Follow the path down" or "Swim across". When you run into something and get stuck, it plans again after a second or two. It never cuts a corner onto a ledge. While a long walk is still being worked out, it leads round a hut right beside you. While you follow a walk it keeps it: a new way takes over only when it is clearly shorter (at least 30 yd).

**Danger.** In every mode the arrow walks round towns and guard posts of the other faction and round camps of creatures well above your level and elites. It goes by your real standing with each faction and by how creatures react to you this session. It never shows an alert.

**Roads.** Walks go round houses and fences, and follow a road when the road leads the same way (never a detour just to reach one). The line under the arrow says "Follow the road" and, where the walk leaves it, "Leave the road here". An "as you go" kill step starts at the quest giver's door and leads to the best spawn spot.

**Floors and lifts.** The arrow also finds the way on several floors:

- inside the cities (all the capital cities: Stormwind, Ironforge, Orgrimmar, Thunder Bluff and the Undercity), through halls, streets and round canals, and to and from buildings and caves (Cathedral of Light by its real doors, Grommash Hold by its east ramp, zeppelin towers up to the platform);
- by lift (Undercity in both directions, from Tirisfal down to it too, Thunder Bluff, Freewind Post, the Great Lift): it points at the lift, says "Take the lift" and waits until you have ridden it, then goes on. It also walks you on from a ship or zeppelin landing;
- to trainers and quest givers on an upper floor (Northshire Abbey, the Goldshire inn, the Brill town hall, Razor Hill, the Crossroads and more): it leads up their stairs with "Upstairs" instead of stopping under them;
- where a walk passes over or under itself, it says "Upstairs" or "Downstairs".

**Back to the path.** When you are off the walk, the arrow leads you back onto it a little ahead of you, where you can walk straight there, not straight through what the walk goes round. Only when you are far off (about 80 yd) does it plan a new way. In combat it keeps the way it has.

**Doors, caves and gates.** It knows Northshire Abbey, Echo Ridge Mine, Fargodeep Mine, Jasperlode Mine, the Goldshire inn, the Den and Burning Blade Coven in the Valley of Trials, Dustwind Cave, Skull Rock, the Razor Hill inn, and the main gates of Stormwind and Orgrimmar. Their positions are first estimates and get better as testers check them. In the undead start (Deathknell), the arrow leads you out of the crypt point by point (to the stairs, up both flights, out), and to the chapel through the gap in the fence and in by its door.

The walking map is built from Shortest Path Forever's navigation data (GPL), with Polestar's list of road textures for the roads (see [Credits](#credits)).

### Smart travel

For far steps the arrow works out whether another way is clearly faster than walking: a flight, a boat, a zeppelin, the tram, your hearthstone or a class teleport (Teleport: Moonglade, Astral Recall, the mage city teleports). It only picks one when it saves at least a minute and at least a fifth of the time.

- It only uses flight paths you know.
- It never spends your hearthstone when a later route step needs it.
- For a flight, boat or zeppelin it leads you to the flight master or dock, with a line like "Fly from Thelsamar to Ironforge (saves ~3 min)".
- For the hearthstone it says, for example, "Hearth to Goldshire (saves ~4 min)". The [item button](#what-it-can-do) offers the hearthstone or class teleport for you to click (never in combat; the step's own quest item always comes first).
- To Teldrassil and Darnassus from the mainland it goes by boat or flight, never across the sea.
- Once walking to the step is quicker (for example you got there another way), the hearthstone or teleport hint and its button go away.
- After a flight the arrow no longer points back at the flight master you left.
- It only shows the way. You pick the flight and press the button yourself.

**Druid flights.** Druids get their class flights out of Moonglade. In Nighthaven (or after Teleport: Moonglade), the arrow leads to Silva Fil'naveth (Alliance, to Rut'theran Village) or Bunthen Plainswind (Horde, to Thunder Bluff) when that is faster, with a line like "Talk to Silva Fil'naveth for the druid flight to Rut'theran Village". From elsewhere it can say "Teleport: Moonglade, then talk to ...". You talk to the NPC yourself.

Setting: Settings > Arrow > "Smart travel" (on by default), also in the arrow's right-click menu. When it is off, the arrow never picks another way, and the item button only offers what the step itself needs.

### Path line

- The arrow's way (round obstacles, through doors and cave mouths to the goal, or a straight line) shows as a dotted line on the world map and a solid line on the minimap. The solid line is easy to tell apart from the dotted loop round mob areas.
- While you are led round a mob area, the minimap line from you to the next loop point is solid like every other go-to line. Only the loop itself is dots, and they stay steady while you walk.
- The minimap line follows its zoom, rotation and shape (square minimaps too) and stops at its edge.
- The minimap line also stops where the way changes floor (it shows the stairs up, not the floor above), and before a tram, portal or lift ride. No line is drawn over the land under a ride.
- Two switches in Settings > Map pins: "Path line on the world map" and "Path line on the minimap". Both are on by default.

### 3D view

- The NPC or mob of your current step shows as a 3D model, by default inside the guide window: an upright frame (3:4, taller than wide) at the top left of the current step, with the step text beside it. It is one fixed size. The model is turned about 45 degrees toward the text.
- The frame stays on every step, so the layout doesn't jump. A step without a model shows a big picture there instead: the item it is about, or else the step's own icon (accept, turn in, go to ...). The big item pictures have no light corners.
- Accept and turn-in steps show the quest giver or ender as a 3D model, also when the step names nobody. Other steps show the nearest flight master, innkeeper or your class trainer, your flight mount on flying steps, the chest, poster or object a quest is about, the item itself (where the game has a model for it), and your own character on hearth, level and note steps. The game's own "!" and "?" quest marker, item icon or flight icon is only the stand-in when no model can be shown.
- Kill and loot steps that don't name their mob show the quest's mobs (they take turns when there are several), and the target button works for them too.
- On go-to steps it shows a small murloc pet walking on the spot, standing low in the view and walking slowly (Azurky, else Murky; if neither loads, the go-to picture). Turn it off with Settings > Guide window > "Walking murloc on go-to steps" (on by default).
- Drag it to turn the model, use the mouse wheel to zoom, double-click to reset (back to 45 degrees), right-click for options. Each new model starts at 45 degrees. The model stays centred when you zoom in and turn it, and when the view switches between models. The camera fits each kind of creature, so wolves, spiders and other long or big mobs are pulled back to fit the frame. Models start closer, so a humanoid fills most of the view. Zooming in moves up to the chest and head; not zoomed, the whole model shows. A step without a model shows a sharp picture.
- Settings > Guide window: "Show the 3D view", "3D view position" (inside the window, left, right, below or free; Shift+drag it when free), "3D view size" and "Hide the 3D view in combat" (on by default; this applies to the outside positions, inside the window it stays during fights).
- Switch it on or off with the options menu or `/aog model`.

### Mob areas

- On kill and collect steps the arrow leads you round the spots where the mobs spawn, nearest first. The line under it shows your quest's own count, for example "Scavenger Paw: 3 of 6". A spot is cleared when you get within 20 yd of it, and the arrow moves on to the next one at once. Spots under a roof (inside houses) are left out. A way between spots never runs through a house or wall: the arrow goes round, or points at the door first ("Scavenger Paw: 3 of 6: Go around"). The path line follows it, and on the map and minimap the rest of the round shows as a dotted line ahead of the spot you are led to.
- Spots the arrow finds no way to walk to are left out, unless that is all of them.
- When the mobs are in the water, the arrow leads you to the shore next to them (up to 40 yd away) and says "Pull from the shore". When the next group of mobs is outside the step's circle, it says "To the next camp, outside the circle". In both cases your quest count shows on its own line below.
- A cleared spot turns grey until its mobs respawn. The respawn time is an estimate, shown with "~".
- Dots for the spots show on the world map and the minimap (Settings > Map pins: "Spawn spots on the world map" and "Spawn spots on the minimap", both on by default).
- The arrow keeps its spot in combat, when you stop to loot, after a corpse run and after a `/reload`. It lets go once you walk about 150 yd farther away from it.
- Settings > Arrow: "Lead me round mob areas" (on by default) and "Spawn spot order": Mixed (default: the guide's loop, with its "spot 1 of 6" counter, wherever a step has one; spawn spots where it has none), Spawn spots (round the spawn spots, nearest first, cleared ones skipped), or Loop. In the arrow's right-click menu: "Lead me round the mob area" on or off, "Spawn spot order: {mode}" (changes the order), and "Point at the middle instead".
- When every spot is cleared, the arrow says "All cleared: they respawn here in ~N min".
- Loops so far (only in the demo routes): the Northshire kobolds (the camp and Echo Ridge), and the Valley of Trials boars and vile familiars.
- Spawn spots are in every shipped route (start zones and Normal 1-60, both factions): about 686 kill and collect steps have them. Kill steps that name no mob use all the mobs of their quest, and "as you go" kill steps with no place of their own get an arrow to the spawn spots of the mobs you need. The rest are lone named mobs or zones without spawn data yet.
- Spawn spots and respawn times come from CMaNGOS classic-db (GPL), and from Questie (GPL) for NPC positions, quest objectives and item drops, so WoW Forever's spawns may differ a little.

### Quest items

- When you loot an item that starts a quest, the hint line says "This starts a quest: right-click it". When the guide knows the quest, it also says where to hand it in and the XP. This shows once per item and character.
- After login and on a level-up, the guide gives one piece of advice for each quest item in your bags: **Do it now**, **Keep for later**, **Bank it** (it can't be got again), **Safe to delete** (quest done, or grey and it drops again) or **Keep it** (unknown). An item whose quest is in your log is never called safe to delete. Items that only belong to quests your race or class can't take get no "keep it, it's for a quest" hint.
- The full list is on the guide menu's "Quest items" page.
- The guide never uses, moves or deletes items. You do that yourself.

### First Aid

With First Aid learned, the guide shows a "First Aid" box under the current step (an [optional box](#optional-box)), for example:

- "Make 12 Linen Bandage (First Aid 10 to 22)", when your cloth allows it;
- "Train Journeyman First Aid at the trainer in ...", when you reach a training point.

The skill caps and costs are not yet checked on WoW Forever. The guide never crafts or trains for you. The box's **Skip it** turns the tips off; General > "First Aid steps" turns them on again.

## Install

Use the Addon Manager (v0.24.0 or newer). Install three things:

| Addon | What it is |
|---|---|
| All-in-One Guide | The guide window, arrow and menu |
| All-in-One Guide: Alliance | The Alliance routes |
| All-in-One Guide: Horde | The Horde routes |

Install the guide and the routes for your faction (or both). Only the routes a character needs are loaded. If a routes addon is missing or turned off, the Guides page and the guide window say so (your progress is kept). To try a beta, switch the Addon Manager to its beta channel for All-in-One Guide; to go back, switch it to stable.

The [walking map](#smart-arrow) (`AllinOneGuide_WalkMap`, about 7 MB to download) is its own download. The newest Addon Manager installs, updates and removes it together with the guide. With an older Addon Manager it isn't there, and the arrow points straight (the chat line says to update the Addon Manager).

The addon records game data by default and sends nothing itself (see [Your data](#your-data)).

### Data Helper (optional)

**All-in-One Guide Data Helper** is a separate small addon for players who don't use the guide but want to help. It records the same game facts as the guide (never names; no floors, since it has no walking map), and only while the guide isn't installed. With both installed, the guide records and the helper stays idle. The Addon Manager shares the data after the game is closed. You can switch that off in its settings. The data stays private, like the guide's.

| Command | What it does |
|---|---|
| `/aogdata` | One status line |
| `/aogdata off` | Don't record (this also stops the guide's recording) |
| `/aogdata on` | Record again |
| `/aogdata clear` | Type it twice within 10 seconds to delete what the helper recorded (never the guide's data) |

## Use it

The first time you log in, the addon opens the guide only if it starts where your character starts. Otherwise the window says no guide is open and lists the guides you can open. If a longer route for your start is installed later, a character on the demo guide is asked once whether to switch (progress comes along).

If v0.1 gave a character the guide for another start area (for example a gnome on the Elwynn guide) and it hasn't been started, it is closed once at login with a chat line, and the right guide opens (or the list of guides shows). Guides you opened yourself, or made progress in, are never closed.

- `/aog` opens the [guide menu](#the-guide-menu). `/aog show` shows or hides the guide window. Esc never closes the guide window.
- Drag the title bar to move the window. The padlock locks the window and the arrow (Alt+drag still moves them). The minus button switches to a small window (the current step and one short line per optional box).
- The menu button in the title bar: left-click opens the guide menu, right-click opens the options menu (also on a right-click of the title bar): open guide menu, choose a guide, settings, report a mistake, small mode, lock, quiet mode, "Show the arrow" and a few more.
- Hover the step for its quest, zone, coordinates and why it waits. Click it to point the arrow there. Shift-click puts the quest link into an open chat box (it is never sent). Ctrl-click opens the map there.
- Right-click the step for skip, not doing this quest, point the arrow here, copy a `/way` line, copy the quest's Wowhead link, report a mistake on this step, or undo the last change.
- Right-click the arrow for skip, hide until the next step, clear a picked spot, the arrow mode, smart travel, lock, size, opacity, click-through and arrival sound (off). The mouse wheel changes its size.
- Right-click a hint for "Later" (1 hour, this session, tomorrow), or to hide it on this character or hide hints like it.

### Minimap button

A button on the minimap. Drag it around the minimap. It follows square and other minimap shapes from minimap addons. Left-click shows or hides the guide. Right-click opens quick switches (arrow, lock, quiet mode, small window, keep the arrow when hidden, hide this button); the first row opens the guide menu. Its tooltip shows the current step. `/aog minimap` shows or hides the button. With a minimap button-bar addon (one that collects the buttons of other addons), the guide's button goes into that bar. Without one, the button stays on the minimap with its own name, so bars that collect named minimap buttons can take it. If another addon already provides a data-broker display, the guide shows up there too.

### Look of the windows

The guide menu, dialogs, copy box and menus are almost solid, so they are easy to read over a bright world. The guide menu opens on top of the game's Options window.

### Settings

`/aog config` opens the Settings pages in the guide menu: Find a setting, General, Guide window, Arrow, Map pins, Steps and Advanced. They open on "Find a setting": type a word (arrow, sound, combat) and the matching settings show right there. Each setting has a tooltip with its default. Sliders take the mouse wheel only after you click them once (until then the wheel scrolls the page). "Reset this page" resets only that page. Among them: language, use the guide on this character, hide it in battlegrounds and raids, First Aid steps, which chat window gets messages (shown by its tab name, for example "3: Loot"), window size, text size (-4 to +4, default +2; the window keeps its top-left corner while you drag it), text font (see [Text font](#text-font)), high contrast, colour-blind colours, the arrow mode and smart travel.

### Text font

Settings > Guide window > "Text font" sets the guide's font:

| Choice | What it is |
|---|---|
| Open Sans (default) | A clean, modern font. |
| Easy-read (dyslexia) | A font made to be easier to read with dyslexia. It is set about as big as Open Sans and is wider, so long lines wrap sooner. |
| Classic | WoW's own Friz Quadrata. |

Game languages with other alphabets (Russian, Korean, Chinese) keep the game's own font.

### Language

The addon is English only for now. The choice under General > Language (or `/aog lang`) is still there, but Dansk shows the English texts too. The game doesn't let addons reload the UI, so type `/reload` yourself after a switch.

### Key bindings

Under "All-in-One Guide" in the game's key binding page: show or hide, next, previous, skip, use the step's item, target the step's NPC or mob (one key per target button, 1-8), arrow on or off, point the arrow at the next step, undo the last step change, small or full window, the options menu and the guide menu. The addon sets no keys itself.

### Other addons

When a quest-map addon that draws its own quest pins (Questie, pfQuest or ClassicCodex) is found, also when it loads later, the guide turns its own map and minimap pins off by itself, once. Turn them back on in Settings > Map pins and they stay on. If the Gear Set addon is installed, the options menu has "Link with Gear Set" (on by default). Other addons can read the current step through the read-only `AllinOneGuide.API` (version 1) and can point the arrow with it.

`/way 45.2 61.8` (or `/way <map id> x y name`, `/way clear`) points the arrow. If another addon already has `/way`, ours stays off and `/aog way` works instead.

## Slash commands

| Command | What it does |
|---|---|
| `/aog` | Open the guide menu |
| `/aog show` | Show or hide the guide window |
| `/aog guides` | Open the guide list in the guide menu |
| `/aog help` | Show the main commands (`/aog help all` shows every one) |
| `/aog guide` | List the guides. `/aog guide elwynn`, `/aog guide durotar` or a full guide id such as `/aog guide normal-horde-20-30` opens one |
| `/aog next` | Go to the next step |
| `/aog skip` | Skip the current step (it is remembered) |
| `/aog skipped` | Open the Skipped steps page, to bring skipped steps back |
| `/aog restart` | Start the open guide over (asks first; Undo takes it back) |
| `/aog start` | Start the route at a spot that fits your level |
| `/aog undo` | Take back your last skips, or the start at your level |
| `/aog back` | Go back one step |
| `/aog way 45.2 61.8` | Point the arrow at a spot (same as `/way`) |
| `/aog hub` | Open the guide menu (same as `/aog`) |
| `/aog report` | Open Report a mistake |
| `/aog config` | Open the settings |
| `/aog minimap` | Show or hide the minimap button |
| `/aog model` | Show or hide the 3D view |
| `/aog where` | Print your map id, zone and position, the selected quest's id and your target's NPC or object id |
| `/aog restore` | Put back the saved-data backup (asks first; then type `/reload`) |
| `/aog resetpos` | Put the window and the arrow back in their start places |
| `/aog lang en`, `da` or `auto` | Choose the language (then type `/reload`); only English has texts for now |
| `/aog status` | One line with version, client, self-test result and switched-off features |
| `/aog selftest` | The addon checks itself (`/aog selftest full` checks more) |
| `/aog debug on`, `off` | Switch the debug log on or off (`/aog debug` shows it) |
| `/aog error` | Details of the last error |

## Report a mistake

1. Open the Report page (`/aog report`, or "Report a mistake" in the options menu).
2. Pick what is wrong ("Wrong place on the map", "Wrong order", "Quest isn't there", "Step doesn't tick", "Text is wrong", "Dangerous spot" or "Something else") and which step (the current one or one of the last three). Add a note if you like. `/aog where` helps.
3. Press **Send**. The report is saved, and the Addon Manager (v0.21.0 or newer) sends it the next time the game is closed. It becomes a public GitHub issue. You can turn this off in the Addon Manager's settings ("Send guide reports").

You can also copy the report and paste it in a new issue with the **Mistake report** form: https://github.com/gettic/All-in-One-Guide/issues/new/choose

Saved reports wait in the outbox (up to 40). If the outbox is full with reports from this session, it says so.

- If the guide is open but has no step to pick, the page says so.
- Reports are public on GitHub. The report holds no character name, realm or other personal data (a name is removed and your realm is left out), so please don't write names in the note.
- The report carries the facts needed to find the mistake: the step and its state, your quest progress and quest log, what the arrow points at, your facing, level, race, class, spec, language and addon version. Never your account, guild, chat, other players or gold.
- The NPC you target is added by default (its number only, never a player). Untick "Add the NPC I'm targeting" to leave it out.
- Your map position, facing and the arrow's distance are in the report unless you tick "Leave out my location".
- The last 20 reports are kept so you can copy one again.

For a bug in the addon itself, use the **Addon bug** form: run `/aog selftest`, then `/aog status`, and paste the lines. If the addon hit an error, `/aog error` shows the details.

An error is shown once, as one chat line. The guide window, the guide moving on and the arrow keep running after errors, and your clicks and keys always work. Other parts switch themselves off after 3 errors; `/aog status` lists them.

## Help on Discord

The addon's Discord has a help channel, #gettics-guide-support-desk, where an AI helper called Murloc Helper answers questions.

- Every message the helper writes says it was written by AI.
- It passes Lua errors and guide mistakes on to the developer.
- Under each answer it asks whether it solved your problem: react with the check mark if it did, the X if you still need help (writing "solved" works too).
- Solved conversations are deleted, and so are conversations with no replies for 5 days.
- Messages are read and answered with Claude (Anthropic's AI) and are not used to train AI.
- Error and report texts are kept until the fix is out (30 days at most). Anyone can ask for their messages to be deleted.
- It keeps no names or message texts, only short notes in its own words on the developer's PC. It only runs while the developer has it open, so answers can wait.
- Coming with this release: a `/guide` command in the Discord.

## Your data

**Game data is recorded by default.** There is no notice in the game. The addon keeps game facts on your PC: quest XP, NPC spots, item drops, gold looted, professions, reputation gains, dungeon run and flight times, mob levels, how you use the guide (skips, stuck steps, settings), quests the guide misses, deaths, fight times, gear item levels at level-ups, flight paths learned, addon errors and speed. It also notes:

- **Walking:** which coarse squares of the map you cross on foot, riding or swimming, indoors and water spots, doors, falls (how long you fall), rides on boats, zeppelins and trams, teleports, flight costs and mount speed. Walking is kept as squares of half a map percent, without times and without the order you walked. Where the guide can tell, it notes which floor you walked on (the ground or the open top of a tower); it never stores a height.
- **Arrow:** where you really reach an NPC (its square, and indoors or not), whether the arrow was shown while you walked, and spots where the arrow got lost (counts only, no times or step order).
- **Creatures:** how close they come before they attack, packs, how far they chase, rares seen on the minimap, and how they react to you (hostile, unfriendly, neutral or friendly, and whether one attacked you first; read from your target, the creature under your mouse and new nameplates; never other players, pets or your reputation standing).
- **Quests:** what a quest giver offers, quest tags and goals, and quests the guide misses.
- **Loot:** drops from mobs, fishing and opened boxes.
- **Shops and trainers:** vendor and trainer lists, recipes, and services such as banks and stable masters (the spot only, never what is in your mail, bank or auction house).
- **Character:** the talent trees and your own picks, currency gains (never your totals), resurrection sickness, reputation caps, tamed pets' abilities, the dungeon entry limit, your own battleground result, holidays and the daily and weekly reset hours.

Spots are rounded to whole map percent. Each page also notes your race, realm, game language, addon version and the day. It never records your character name, account, guild, chat or gold total. This data is collected for the developer's own use and kept private; it is never made public. The addon itself sends nothing: the Addon Manager sends it after the game is closed, unless you turn that off there. `/aog data` opens the Game data page: what is kept, the exact lines, **Don't record** (switches recording off) and **Delete recorded data**.

Reports you press **Send** on are different: they become public issues (see [Report a mistake](#report-a-mistake)). The addon saves its settings and your progress in `AllinOneGuideDB` (account) and `AllinOneGuideCharDB` (per character). Before saved data is updated to a new version, a backup is made; `/aog restore` puts it back, and it goes away by itself a few logins later. If a character gets a paid name change, the guide asks once whether to move the old name's progress to it ("Move" or "Start fresh"). If loading fails twice in a row, the addon starts once in safe mode (defaults, saved data untouched). Numbers and dates follow the language.

## For people who change the code

| Folder | What is in it |
|---|---|
| `AllinOneGuide\` | The addon. Load order is in `AllinOneGuide_Forever.toc` |
| `AllinOneGuide_Alliance\`, `AllinOneGuide_Horde\` | The route addons (load on demand). Their `Routes\` folders hold the compiled guide packs. Generated: never edit by hand |
| `AllinOneGuide\Routes\` | Smart arrow data (`Connectors.lua`) and spawn spots (`Spots.lua`). Generated: never edit by hand |
| `packs-src\` | Readable guide pack sources. The format is in `packs-src\FORMAT.md` |
| `packs-src\connectors\` | Smart arrow doors, caves, gates and lifts per area (FORMAT.md section 8) |
| `packs-src\walks\` | Baked walks round obstacles, one file per pack (FORMAT.md section 8, "Baked walks"). Generated by `tools\import\walkbake.lua` |
| `tools\` | The pack checker, the build script, the connector tool (`connectors.lua`), the text checker (`textlint.lua`), `packdiff.lua`, `recmerge.lua` and the data importer (`import\`) |
| `art-src\` | Scripts that draw the addon's own art (`MANIFEST.md` lists it) |
| `.github\ISSUE_TEMPLATE\` | The bug report and mistake report forms |

- **Build a pack:** edit a file in `packs-src\`, then run `powershell -NoProfile -File tools\build.ps1`. It needs LuaJIT (`luajit` on the PATH, or `-LuaJit <path>`). The checker runs first, then the compiled files are written to the `Routes\` folder of the route addon that lists the pack. That list is `tools\data\pack-folders.lua`; a pack not listed there doesn't ship. The build also writes the route addons' `.toc` files and `AllinOneGuide\Data\KnownPacks.lua`. `-Check` writes nothing and fails if a generated file is out of date.
- **Checks:** the Lua is checked with luacheck, and the addon is run against a fake game world in offline test scenarios. Both are kept by the maintainer and are not in this repo.
- **Pack format:** guide pack format 2 is in `packs-src\FORMAT.md`. Conditions can test bag items (`item=<id>`, only on optional steps) and First Aid skill (`skill=firstaid>=50`). `tools\packcheck.lua` also warns about route mistakes (turn-in before accept, full log, hearth before setting it, the same dungeon too often). `tools\textlint.lua` checks our own texts (length, banned words, signs of copied text); a pack can set `strict = true` to make its findings errors.
- **Trial build:** `tools\build.lua --out <folder>` builds to another folder and puts every folder under it and skips packs not listed in `pack-folders.lua`. `--all` builds them too.
- **Importer:** `tools\import` reads other projects' data as data only and keeps a record only when its licence and origin allow it (`--provenance <file>`).
- **Facts in packs:** every fact has a source. Ones from the Warcraft Wiki are marked `wiki`.

## Credits

Quest facts (ids, coordinates, levels) in the routes come in part from the [Warcraft Wiki](https://warcraft.wiki.gg), by its contributors, under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The facts are restated in our own words; no wiki text or images are copied. The full list of pages is in `AllinOneGuide\CREDITS.txt`.

[Questie](https://github.com/Questie/Questie) and QuestieDB, GPL-3.0, by the Questie contributors: quest givers, turn-ins, levels, chains, objectives and NPC spots, used as facts for the routes.

[CMaNGOS classic-db](https://github.com/cmangos/classic-db), GPL-3.0: some NPC positions, quest giver and turn-in ids, creature spawn areas (grid-snapped), city gate object positions (smart arrow), quest item ids and loot / vendor sources, and model display ids were checked against or derived from this database. Game facts in it come from World of Warcraft, (c) Blizzard Entertainment; they are not covered by our GPL licence and are used only as reference facts in a free, non-commercial addon. Not affiliated with or endorsed by CMaNGOS or Blizzard.

[ForeverDB](https://foreverdb.net/): some quest ids, levels, XP, prerequisites, NPC ids and quest item ids for quests only on WoW Forever, used as reference facts. ForeverDB states no licence for its data; no texts were copied. Not affiliated with ForeverDB or Blizzard.

[Shortest Path Forever](https://github.com/cjber/shortest-path-forever) (Cillian Berragan), GPL-3.0-or-later: the travel data (flight masters, inns, boats, zeppelins, tram and lifts), the teleport landing spots, and the walks round obstacles and across floors (worked out from its walking map; only the points ship). [InFlight](https://github.com/LudiusMaximus/InFlight), MIT: flight times. Flight masters and innkeepers also come from QuestieDB.

[wago.tools](https://wago.tools): the game object model file ids of the 3D view were read from its export of the game's data. Game data is (c) Blizzard Entertainment. Not affiliated with wago.tools or Blizzard.

Fonts: [Open Sans](https://github.com/googlefonts/opensans) (Copyright 2020 The Open Sans Project Authors) and a renamed copy of [OpenDyslexic](https://github.com/antijingoist/opendyslexic) by Abbie Gonzalez (shown as "Easy-read"; the original name is reserved, so our copy has its own). Both are under the SIL Open Font License 1.1; the notices are in `AllinOneGuide\media\fonts\OFL.txt`.

World of Warcraft and its content are trademarks and copyrights of Blizzard Entertainment. This addon is not made or endorsed by Blizzard Entertainment.

## Licence

All-in-One Guide, Copyright (C) 2026 gettic. Free software under the GNU General Public License, version 3 or (at your option) any later version (GPL-3.0-or-later). See `LICENSE`. There is no warranty. The source for each release is the matching tag at https://github.com/gettic/All-in-One-Guide.
