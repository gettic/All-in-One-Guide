-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Which guide packs ship, and in which folder. tools\build.lua writes them and the index
-- AllinOneGuide\Data\KnownPacks.lua. A pack that isn't listed here doesn't ship (it is still checked; --all builds it
-- into its faction's folder, when there is one).
--   { main = true, packs = { ids } }   in the guide's own folder (AllinOneGuide\Routes\*.lua, listed in its .toc by
--       hand): one download, one update, nothing to match
--   { folder, faction, tag, version, title, notes, packs = { ids } }   a folder of its own next to AllinOneGuide\ (its
--       .toc, Routes\*.lua, LICENSE, Licenses\CREDITS.txt), LoadOnDemand: the guide loads only the one a character needs.
--       `version` is the folder's own version (tag prefix `alliance-v` / `horde-v`), `icon` (optional) a texture path
-- The routes of before beta 24 (AllinOneGuide_Alliance / _Horde) don't ship anymore; who still has them can go on using
-- them (AllinOneGuide\Data\OldPacks.lua).
return {
    { main = true, packs = { "horde-undead", "horde-durotar", "horde-mulgore", "alliance-elwynn", "alliance-westfall",
         "alliance-dunmorogh", "alliance-teldrassil", "horde-20-30", "horde-30-40", "horde-40-50", "horde-50-60", "alliance-duskwood",
         "alliance-stranglethorn", "alliance-tanaris", "alliance-50-60", "horde-zephras", "alliance-zephras" } },
}
