-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The All-in-One Guide Data Helper (AllinOneGuideHelper\) records with the guide's own recorder: tools\build.lua copies
-- these files unchanged (readable, same bytes) from AllinOneGuide\ into AllinOneGuideHelper\Shared\, and
-- build.lua --check fails when a copy differs from its source. Order = the order in the helper's .toc.
-- None of them may make a global (the helper's own files hold the slash command and its SavedVariables).
return {
    folder = "AllinOneGuideHelper",
    files = {
        "Core\\Util.lua",
        "Core\\Errors.lua",
        "Core\\Events.lua",
        "Core\\Callbacks.lua",
        "Compat\\ApiList.lua",
        "Compat\\Compat.lua",
        "DB\\Serializer.lua",
        "Packs\\Format.lua",
        "Data\\GameState.lua",
        "Data\\Taxi.lua",
        "Data\\Gather.lua",
        "Data\\GatherMore.lua",
        "Data\\GatherWorld.lua",
        "Data\\GatherFacts.lua",
    },
}
