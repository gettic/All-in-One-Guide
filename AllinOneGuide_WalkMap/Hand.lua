-- SPDX-License-Identifier: GPL-3.0-or-later
-- Hands the danger list (Danger.lua) to the All-in-One Guide's walk search. Loaded last.
local _, WM = ...
if AllinOneGuide and AllinOneGuide.RegisterDanger and WM.danger then AllinOneGuide.RegisterDanger(WM.danger) end
