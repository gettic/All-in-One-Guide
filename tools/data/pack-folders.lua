-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The guide pack addons (v0.2.5): which packs ship, and in which folder. tools\build.lua writes each folder next to
-- AllinOneGuide\ (its .toc, Routes\*.lua, LICENSE, CREDITS.txt) and the index AllinOneGuide\Data\KnownPacks.lua.
-- A pack that isn't listed here doesn't ship (it is still checked; --all builds it into its faction's folder).
-- Each folder is LoadOnDemand and depends on AllinOneGuide: the guide loads only the folder a character needs.
-- Empty until our first own route ships. Entry: { folder, faction, tag, version, title, notes, packs = { ids } }.
-- `version` is the folder's own version (/commit sets it at a release, tag prefix `alliance-v` / `horde-v`).
-- `icon` (optional): a texture path in the folder (own art only); without it the .toc has no IconTexture line.
return {
}
