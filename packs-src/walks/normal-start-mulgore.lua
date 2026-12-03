-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Walk points of pack normal-start-mulgore (packs-src\FORMAT.md section 8, `walk`): positions found on Shortest
-- Path Forever's walking grid (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later, SPF 1.49.2
-- baked from WoW Forever 1.60.1.71037) by tools\import\walkbake.lua. Coordinates only. Generated: do not
-- edit by hand; a step whose two spots (a, b) no longer match gets no walk until it is baked again.
return {
    pack = "normal-start-mulgore", formatVersion = 1, license = "GPL-3.0-or-later", spf = "1.49.2", corridor = 12,
    steps = {
        ["mul-ti-96659"] = { from = "nar-acc-96659", a = { 1412, 43.9, 76.7 }, b = { 1412, 46.2, 67.2 }, za = 56, zb = -10,
            points = { { 1412, 43.19, 78.99 }, { 1412, 41.25, 81.51 }, { 1412, 40.35, 81.32, "VIA_WALK_UP" }, { 1412, 39.05, 80.74 }, { 1412, 38.28, 78.99 }, { 1412, 38.92, 77.24, "VIA_WALK_AROUND" }, { 1412, 44.75, 68.7, "VIA_WALK_DOWN" } } },
        ["mul-obj-99411"] = { from = "mul-fa.learn", a = { 1412, 46.1, 64 }, b = { 1412, 47.7, 65 }, za = -8, zb = -8,
            points = { { 1412, 46.3, 63.85 } } },
        ["mul-obj-759"] = { from = "mul-acc-773", a = { 1412, 34.3, 43.3 }, b = { 1412, 46.2, 37.3 }, za = 150, zb = -34,
            points = { { 1412, 30.26, 42.7, "VIA_WALK_UP" }, { 1412, 27.28, 40.18 }, { 1412, 26.64, 37.46, "VIA_WALK_DOWN" }, { 1412, 26.38, 30.67 }, { 1412, 24.83, 26.01, "VIA_WALK_AROUND" }, { 1412, 24.57, 23.29 }, { 1412, 27.28, 21.94 }, { 1412, 28.32, 21.74, "VIA_WALK_UP" }, { 1412, 32.46, 22.52 }, { 1412, 35.56, 21.16, "VIA_WALK_AROUND" }, { 1412, 35.95, 21.35, "VIA_WALK_DOWN" }, { 1412, 36.47, 22.71 }, { 1412, 38.15, 24.07 }, { 1412, 43.71, 33.97, "VIA_WALK_UP" }, { 1412, 45.78, 37.07, "VIA_WALK_DOWN" } } },
        ["mul-obj-833"] = { from = "mul-obj-759", a = { 1412, 46.2, 37.3 }, b = { 1412, 58.1, 30.8 }, za = -34, zb = 44,
            points = { { 1412, 57.81, 30.48, "VIA_WALK_UP" } } },
        ["tb-fp"] = { from = "mul-obj-833", a = { 1412, 58.1, 30.8 }, b = { 1456, 46, 50 }, za = 44, zb = 128,
            points = { { 1412, 56.9, 30.48, "VIA_WALK_DOWN" }, { 1412, 43.45, 29.7, "VIA_WALK_AROUND" }, "tb-lift-n-bottom", "tb-lift-n-top" } },
        ["tb-fa.jman"] = { from = "tb-fp", a = { 1456, 46, 50 }, b = { 1456, 29.7, 21.2 }, za = 128, zb = 137,
            points = { { 1456, 46.09, 51.15 }, { 1456, 46.09, 48.86, "VIA_WALK_UP" }, { 1456, 41.52, 38.56, "VIA_WALK_AROUND" }, { 1456, 36.94, 35.13 }, { 1456, 30.84, 24.84, "VIA_WALK_DOWN" } } },
        ["tb-cls-dru-moon.ti-5928"] = { from = "tb-fa.jman", a = { 1456, 29.7, 21.2 }, b = { 1456, 76.4, 27.6 }, za = 137, zb = 160,
            points = { { 1456, 36.18, 33.99 }, { 1456, 39.99, 37.42 }, { 1456, 46.85, 38.56, "VIA_WALK_DOWN" }, { 1456, 68.96, 28.27, "VIA_WALK_UP" }, { 1456, 75.83, 28.27, "VIA_WALK_AROUND" } } },
        ["tb-cls-dru-moon.acc-5922"] = { from = "tb-fa.jman", a = { 1456, 29.7, 21.2 }, b = { 1456, 76.4, 27.6 }, za = 137, zb = 160,
            points = { { 1456, 36.18, 33.99 }, { 1456, 39.99, 37.42 }, { 1456, 46.85, 38.56, "VIA_WALK_DOWN" }, { 1456, 68.96, 28.27, "VIA_WALK_UP" }, { 1456, 75.83, 28.27, "VIA_WALK_AROUND" } } },
        ["tb-cls-dru-moon.obj-5930"] = { from = "tb-cls-dru-moon.acc-5930", a = { 1450, 56.2, 30.4 }, b = { 1450, 39.1, 27.6 }, za = 512, zb = 500,
            points = { { 1450, 43.1, 32.21, "VIA_WALK_DOWN" } } },
        ["tb-cls-dru-moon.ti-5930"] = { from = "tb-cls-dru-moon.obj-5930", a = { 1450, 39.1, 27.6 }, b = { 1450, 56.2, 30.4 }, za = 500, zb = 512,
            points = { { 1450, 43.79, 32.21 } } },
        ["tb-cls-dru-moon.ti-5932"] = { from = "tb-cls-dru-moon.fly", a = { 1456, 46, 50 }, b = { 1456, 76.4, 27.6 }, za = 128, zb = 160,
            points = { { 1456, 46.85, 51.15, nil, 1, 136 }, { 1456, 46.09, 48.86, "VIA_WALK_UPSTAIRS", 2, 172 }, { 1456, 58.29, 45.43, "VIA_WALK_DOWN", 2, 162 }, { 1456, 62.86, 39.71, "VIA_WALK_AROUND", 2, 168 } } },
        ["mul-obj-98424"] = { from = "mul-obj-765", a = { 1412, 61.2, 49.3 }, b = { 1412, 60, 47 }, za = 290, zb = 210,
            points = { { 1412, 61.82, 50.85, "VIA_WALK_DOWN" }, { 1412, 61.82, 51.43, "VIA_WALK_AROUND" }, { 1412, 61.43, 51.82, "VIA_WALK_DOWN" } } },
        ["mul-ti-764"] = { from = "mul-obj-98424", a = { 1412, 60, 47 }, b = { 1412, 54.8, 64.3 }, za = 210, zb = -10,
            points = { { 1412, 59.49, 53.96, "VIA_WALK_DOWN" }, { 1412, 58.97, 57.45 } } },
        ["mbar-cls-dru-tb.q.ti-5928"] = { from = "mbar-cls-dru-tb.go.fly", a = { 1456, 46, 50 }, b = { 1456, 76.4, 27.6 }, za = 128, zb = 160,
            points = { { 1456, 46.85, 51.15, nil, 1, 136 }, { 1456, 46.09, 48.86, "VIA_WALK_UPSTAIRS", 2, 172 }, { 1456, 58.29, 45.43, "VIA_WALK_DOWN", 2, 162 }, { 1456, 62.86, 39.71, "VIA_WALK_AROUND", 2, 168 } } },
        ["mbar-cls-dru-tb.q.obj-5930"] = { from = "mbar-cls-dru-tb.q.acc-5930", a = { 1450, 56.2, 30.4 }, b = { 1450, 39.1, 27.6 }, za = 512, zb = 500,
            points = { { 1450, 43.1, 32.21, "VIA_WALK_DOWN" } } },
        ["mbar-cls-dru-tb.q.ti-5930"] = { from = "mbar-cls-dru-tb.q.obj-5930", a = { 1450, 39.1, 27.6 }, b = { 1450, 56.2, 30.4 }, za = 500, zb = 512,
            points = { { 1450, 43.79, 32.21 } } },
        ["mbar-cls-dru-tb.q.ti-5932"] = { from = "mbar-cls-dru-tb.q.fly", a = { 1456, 46, 50 }, b = { 1456, 76.4, 27.6 }, za = 128, zb = 160,
            points = { { 1456, 46.85, 51.15, nil, 1, 136 }, { 1456, 46.09, 48.86, "VIA_WALK_UPSTAIRS", 2, 172 }, { 1456, 58.29, 45.43, "VIA_WALK_DOWN", 2, 162 }, { 1456, 62.86, 39.71, "VIA_WALK_AROUND", 2, 168 } } },
        ["mbar-ti-854"] = { from = "mbar-fp-taurajo", a = { 1413, 44.5, 59.2 }, b = { 1413, 51.5, 30.9 }, za = 96, zb = 104,
            points = { { 1413, 45.88, 54.2 }, { 1413, 50.28, 43.48 } } },
        ["mbar-cls-dru-bear2.ti-6002"] = { from = "mbar-cls-dru-bear2.fly-tb", a = { 1456, 46, 50 }, b = { 1456, 76.4, 27.6 }, za = 128, zb = 160,
            points = { { 1456, 46.85, 51.15, nil, 1, 136 }, { 1456, 46.09, 48.86, "VIA_WALK_UPSTAIRS", 2, 172 }, { 1456, 58.29, 45.43, "VIA_WALK_DOWN", 2, 162 }, { 1456, 62.86, 39.71, "VIA_WALK_AROUND", 2, 168 } } },
    },
}
