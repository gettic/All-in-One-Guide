-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The two route addons of before beta 24. They aren't made or updated anymore and nothing of them is in this download,
-- but who still has one can go on using it: Packs\Loader.lua adds its routes to the known ones, only when the folder is
-- there and its .toc lists them.
local _, ns = ...
ns.OldPacks = {
    folders = {
        { folder = "AllinOneGuide_Alliance", faction = "Alliance", title = "All-in-One Guide: Alliance routes" },
        { folder = "AllinOneGuide_Horde", faction = "Horde", title = "All-in-One Guide: Horde routes" },
    },
    packs = {
        ["demo-durotar"] = { conditions = "faction=Horde", entry = "race=Orc,Troll", faction = "Horde", folder = "AllinOneGuide_Horde", kind = "route", levels = { 1, 6 }, title = "Durotar 1-6" },
        ["demo-elwynn"] = { conditions = "faction=Alliance", entry = "race=Human", faction = "Alliance", folder = "AllinOneGuide_Alliance", kind = "route", levels = { 1, 6 }, title = "Elwynn Forest 1-6" },
        ["normal-alliance"] = { conditions = "faction=Alliance", entry = "race=Human", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance-20-30", step = "wet2-start" }, kind = "route", levels = { 1, 20 }, title = "Alliance 1-20 (Normal)" },
        ["normal-alliance-20-30"] = { conditions = "faction=Alliance", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance-30-40", step = "a3-start" }, kind = "route", levels = { 19, 30 }, title = "Alliance 20-30 (Normal)" },
        ["normal-alliance-30-40"] = { conditions = "faction=Alliance", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance-40-50", step = "a4-start" }, kind = "route", levels = { 29, 40 }, title = "Alliance 30-40 (Normal)" },
        ["normal-alliance-40-50"] = { conditions = "faction=Alliance", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance-50-60", step = "a5-start" }, kind = "route", levels = { 40, 50 }, title = "Alliance 40-50 (Normal)" },
        ["normal-alliance-50-60"] = { conditions = "faction=Alliance", faction = "Alliance", folder = "AllinOneGuide_Alliance", kind = "route", levels = { 50, 60 }, title = "Alliance 50-60 (Normal)" },
        ["normal-horde"] = { conditions = "faction=Horde", entry = "race=Orc,Troll", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde-20-30", step = "h2-start" }, kind = "route", levels = { 1, 20 }, title = "Horde 1-20 (Normal)" },
        ["normal-horde-20-30"] = { conditions = "faction=Horde", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde-30-40", step = "h3-start" }, kind = "route", levels = { 19, 30 }, title = "Horde 20-30 (Normal)" },
        ["normal-horde-30-40"] = { conditions = "faction=Horde", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde-40-50", step = "h4-start" }, kind = "route", levels = { 30, 40 }, title = "Horde 30-40 (Normal)" },
        ["normal-horde-40-50"] = { conditions = "faction=Horde", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde-50-60", step = "h5-start" }, kind = "route", levels = { 40, 50 }, title = "Horde 40-50 (Normal)" },
        ["normal-horde-50-60"] = { conditions = "faction=Horde", faction = "Horde", folder = "AllinOneGuide_Horde", kind = "route", levels = { 50, 60 }, title = "Horde 50-60 (Normal)" },
        ["normal-start-dunmorogh"] = { conditions = "faction=Alliance", entry = "race=Dwarf,Gnome", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance", step = "wfl-cls-pal-linen" }, kind = "route", levels = { 1, 11 }, title = "Dun Morogh 1-11 (Normal)" },
        ["normal-start-mulgore"] = { conditions = "faction=Horde", entry = "race=Tauren", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde", step = "bar-acc-844" }, kind = "route", levels = { 1, 11 }, title = "Mulgore 1-11 (Normal)" },
        ["normal-start-teldrassil"] = { conditions = "faction=Alliance", entry = "race=NightElf", faction = "Alliance", folder = "AllinOneGuide_Alliance", joins = { pack = "normal-alliance-20-30", step = "ash2-start" }, kind = "route", levels = { 1, 19 }, title = "Teldrassil, Darkshore and Ashenvale 1-19 (Normal)" },
        ["normal-start-tirisfal"] = { conditions = "faction=Horde", entry = "race=Scourge", faction = "Horde", folder = "AllinOneGuide_Horde", joins = { pack = "normal-horde", step = "bar-acc-844" }, kind = "route", levels = { 1, 14 }, title = "Tirisfal and Silverpine 1-14 (Normal)" },
    },
}
