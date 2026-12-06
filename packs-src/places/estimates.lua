-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Step spots that are our own ESTIMATES (packs-src\FORMAT.md, "estimated spots"). Data only, hand-written, nothing reads
-- it at build time. These objective steps have a place in the game, but no data we may use places the thing to collect
-- or kill (QuestieDB has the quest, not the object's or creature's spawns), so the spot in the route file was worked
-- out from the quest's own text, the NPC spawns around it, or the zone that fits. A spot recorded by players (the game
-- data recorder, /data) or found in a usable data source replaces the step's map / x / y; then remove its line here.
-- [ "<pack id>/<step id>" ] = "what the estimate rests on"
return {
    format = 1,
    steps = {
        -- Farholde Keep's zone (Forever, map 2548), Alliance 40-50
        ["normal-alliance-40-50/a4rg-obj-95156"] = "hay: quest text 'at the training grounds'; Ember Bladewhisper's spot in the keep",
        ["normal-alliance-40-50/a4rg-obj-95943"] = "foreman's crate: the Farholde miners' spawns north of the keep",
        ["normal-alliance-40-50/a4rg-obj-95561"] = "apples: no place in the quest text; near Tessa Dawnbright's keep",
        ["normal-alliance-40-50/a4rg-obj-96009"] = "wood bundles: quest text 'Turner's Logging Camp'; lumberjack spawns round Halligan Turner",
        ["normal-alliance-40-50/a4rg-obj-94615"] = "pawprints: quest text 'near the stables at Wheeler's Grange'; Benjy Wheeler's spot",
        ["normal-alliance-40-50/a4rg-obj-95975"] = "wildflowers: no place in the quest text; the plains between Powderfuse Port and Watcher Cornelius",
        ["normal-alliance-40-50/a4rg-obj-94923"] = "hat: quest text 'along the river near the murlocs'; Mudfin spawns nearest Robbie Holmsby",
        ["normal-alliance-40-50/a4rg-obj-94931"] = "saw blades: quest text 'gnoll camps in Bristle Hills'; Redridge gnoll and Snargl spawns",
        ["normal-alliance-40-50/a4rg-obj-94879"] = "Twilight pages: quest text 'within Sunnyglade'; the Twilight camp's spawns by Apprentice Claire",
        ["normal-alliance-40-50/a4rg-obj-95426"] = "supply crates: quest text 'training camps north of Rog'mar'; Rog'mar trainee spawns",
        ["normal-alliance-40-50/a4rg-obj-96084"] = "water sample: quest text 'drinking water from the plains'; the river (crocolisk / crawfish spawns) nearest the keep",
        ["normal-alliance-40-50/a4rg-obj-96085"] = "the polluting creature is in no usable data; the river's north end (crocolisk / crawfish spawns)",
        -- Azshara (1447), Alliance 50-60
        ["normal-alliance-50-60/azs-obj-88812"] = "the naga are data (Spitelash battlemaster / enchantress spawns); the 3 power stones are not",
        ["normal-alliance-50-60/azs-obj-88917"] = "staff: quest text 'Ruins of Eldarath'; Lord Sarthiss / Lady Sesspira naga spawns",
        ["normal-alliance-50-60/azs-obj-88884"] = "tablets: quest text 'ruins of Southridge Beach'; the south coast (crustacean spawns), weakest of the set",
        ["normal-alliance-50-60/azs-obj-89038"] = "mark: quest text 'ruins of the Ravencrest Monument'; the battlemaster / enchantress spawns there",
        -- Hyjal (2482)
        ["normal-alliance-50-60/hyj-obj-92702"] = "branch: quest text 'a sturdy branch capable of reaching Fenwick'; Fenwick Togglespring's tree",
        ["normal-alliance-50-60/hyj-obj-96992"] = "nails and brackets: quest text 'burned buildings in the Cradle of Tranquility'; placed by Johun's camp",
        ["normal-horde-50-60/hyj-obj-96616"] = "Hyjal silphium (herb): no place in the quest text; the route's next stop east of the camp",
    },
}
