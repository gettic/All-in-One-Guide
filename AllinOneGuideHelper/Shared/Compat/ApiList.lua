-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- The game API we use, as data. Source of truth: this list (filled from Blizzard's UI source
-- 1.60.1.70959; "doc" = the Blizzard_APIDocumentationGenerated file, "xml" = a FrameXML file).
-- Compat.lua resolves these once at load; the self-test probe (M4) reads the same list and only checks
-- that each one exists and has the right type. It never calls anything protected.
--   feature: the feature that is switched off when this entry is missing (nil = report only)
--   kind:    "function", "table" or "value"
--   secret:  "args" = SecretArguments AllowedWhenUntainted (fine from our own untainted code),
--            "returns" = may return secret values (guard with issecretvalue)
--   later:   recorded now, used from that version on
local _, ns = ...

ns.ApiList = {
    -- core and timers
    { id = "GetTime", path = "GetTime", feature = "core", kind = "function", src = "doc SystemTimeDocumentation" },
    { id = "debugprofilestop", path = "debugprofilestop", feature = "core", kind = "function", src = "doc FrameScriptDocumentation" },
    { id = "CreateFrame", path = "CreateFrame", feature = "core", kind = "function", src = "xml (used everywhere)" },
    { id = "TimerAfter", path = "C_Timer.After", feature = "core", kind = "function", src = "doc UITimerDocumentation" },
    { id = "TimerTicker", path = "C_Timer.NewTicker", feature = "core", kind = "function", src = "doc UITimerDocumentation" },
    { id = "InCombatLockdown", path = "InCombatLockdown", feature = "core", kind = "function", src = "doc RestrictedActionsDocumentation" },
    { id = "GetBuildInfo", path = "GetBuildInfo", kind = "function", src = "doc BuildDocumentation" },
    { id = "GetLocale", path = "GetLocale", kind = "function", src = "doc LocaleDocumentation" },
    { id = "IsLoggedIn", path = "IsLoggedIn", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "issecretvalue", path = "issecretvalue", kind = "function", src = "doc FrameScriptDocumentation" },
    { id = "ProjectID", path = "WOW_PROJECT_ID", kind = "value", src = "xml Blizzard_ProjectConstants\\Camelot\\ProjectConstants.lua (= 18)" },
    { id = "ProjectCamelot", path = "WOW_PROJECT_CAMELOT", kind = "value", src = "xml Blizzard_ProjectConstants\\Camelot\\ProjectConstants.lua" },

    -- add-ons (module registry, own version)
    { id = "AddOnMetadata", path = "C_AddOns.GetAddOnMetadata", kind = "function", secret = "args", src = "doc AddOnsDocumentation" },
    { id = "IsAddOnLoaded", path = "C_AddOns.IsAddOnLoaded", feature = "modules", kind = "function", src = "doc AddOnsDocumentation" },
    { id = "LoadAddOn", path = "C_AddOns.LoadAddOn", feature = "modules", kind = "function", secret = "args", src = "doc AddOnsDocumentation" },
    -- v0.2.5 pack loader (Packs\Loader.lua): state of the guide pack addons; EnableAddOn only after a click (tos T27)
    { id = "AddOnInfo", path = "C_AddOns.GetAddOnInfo", kind = "function", secret = "args", src = "doc AddOnsDocumentation" },
    { id = "AddOnEnableState", path = "C_AddOns.GetAddOnEnableState", kind = "function", secret = "args", src = "doc AddOnsDocumentation" },
    { id = "EnableAddOn", path = "C_AddOns.EnableAddOn", kind = "function", secret = "args", src = "doc AddOnsDocumentation" },
    -- v0.2.6 hotfix: the old globals (before C_AddOns), fallback only when the C_AddOns one is missing
    { id = "AddOnMetadataOld", path = "GetAddOnMetadata", kind = "function", src = "xml (global before C_AddOns; fallback only)" },
    { id = "IsAddOnLoadedOld", path = "IsAddOnLoaded", kind = "function", src = "xml (global before C_AddOns; fallback only)" },
    { id = "LoadAddOnOld", path = "LoadAddOn", kind = "function", src = "xml (global before C_AddOns; fallback only)" },
    { id = "AddOnInfoOld", path = "GetAddOnInfo", kind = "function", src = "xml (global before C_AddOns; fallback only)" },
    { id = "AddOnEnableStateOld", path = "GetAddOnEnableState", kind = "function", src = "xml (global before C_AddOns, args (character, name); fallback only)" },
    { id = "EnableAddOnOld", path = "EnableAddOn", kind = "function", src = "xml (global before C_AddOns; fallback only)" },
    -- v0.2.5 waits countdown: the timed quests' seconds left ({ questID, questTimer }; Blizzard_QuestTimer uses it)
    { id = "QuestTimers", path = "C_QuestLog.GetQuestTimers", kind = "function", src = "doc QuestLogDocumentation" },

    -- the player
    { id = "UnitLevel", path = "UnitLevel", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitClass", path = "UnitClass", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitRace", path = "UnitRace", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitFactionGroup", path = "UnitFactionGroup", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitSex", path = "UnitSex", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitName", path = "UnitName", feature = "player", kind = "function", src = "doc UnitDocumentation" },
    { id = "RealmName", path = "GetNormalizedRealmName", feature = "player", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "UnitOnTaxi", path = "UnitOnTaxi", kind = "function", src = "doc UnitDocumentation" },
    { id = "IsIndoors", path = "IsIndoors", kind = "function", src = "doc PlayerScriptDocumentation" },

    -- quest log
    { id = "QuestNumEntries", path = "C_QuestLog.GetNumQuestLogEntries", feature = "questlog", kind = "function", src = "doc QuestLogDocumentation" },
    { id = "QuestInfo", path = "C_QuestLog.GetInfo", feature = "questlog", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestObjectives", path = "C_QuestLog.GetQuestObjectives", feature = "questlog", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestIsComplete", path = "C_QuestLog.IsComplete", feature = "questlog", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestReady", path = "C_QuestLog.ReadyForTurnIn", feature = "questlog", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestOnQuest", path = "C_QuestLog.IsOnQuest", feature = "questlog", kind = "function", src = "doc QuestLogDocumentation" },
    { id = "QuestFlagged", path = "C_QuestLog.IsQuestFlaggedCompleted", feature = "questlog", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestLogIndex", path = "C_QuestLog.GetLogIndexForQuestID", kind = "function", secret = "args", src = "doc QuestLogDocumentation" },
    { id = "QuestFailed", path = "C_QuestLog.IsFailed", kind = "function", src = "doc QuestLogDocumentation" },
    { id = "QuestMax", path = "C_QuestLog.GetMaxNumQuestsCanAccept", feature = "questlimit", kind = "function", src = "doc QuestLogDocumentation" },
    { id = "QuestTitle", path = "C_QuestLog.GetTitleForQuestID", feature = "names", kind = "function", src = "doc QuestLogDocumentation" },
    { id = "QuestRequest", path = "C_QuestLog.RequestLoadQuestByID", feature = "names", kind = "function", src = "doc QuestLogDocumentation" },

    -- position (only the player's own position, only these calls; nothing else is used when they return nil)
    { id = "MapForUnit", path = "C_Map.GetBestMapForUnit", feature = "position", kind = "function", secret = "args", src = "doc MapDocumentation" },
    { id = "MapPlayerPos", path = "C_Map.GetPlayerMapPosition", feature = "position", kind = "function", secret = "args", src = "doc MapDocumentation" },
    { id = "Vector2D", path = "CreateVector2D", feature = "worldpos", kind = "function", src = "xml Blizzard_SharedXML\\Vector2D.lua" },
    { id = "MapWorldPos", path = "C_Map.GetWorldPosFromMapPos", feature = "worldpos", kind = "function", secret = "args", src = "doc MapDocumentation" },
    { id = "PlayerFacing", path = "GetPlayerFacing", feature = "facing", kind = "function", src = "doc PlayerScriptDocumentation (nilable)" },

    -- v0.2 M1: XP, death, instance, hearthstone bind
    { id = "UnitXP", path = "UnitXP", feature = "xp", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitXPMax", path = "UnitXPMax", feature = "xp", kind = "function", src = "doc UnitDocumentation" },
    { id = "DeadOrGhost", path = "UnitIsDeadOrGhost", kind = "function", src = "doc UnitDocumentation" },
    { id = "InInstance", path = "IsInInstance", kind = "function", src = "doc InstanceDocumentation" },
    { id = "BindLocation", path = "GetBindLocation", feature = "hearth", kind = "function", src = "doc PlayerScriptDocumentation" },

    -- v0.2 M2: the step button, reminders, flight paths
    { id = "ItemIcon", path = "C_Item.GetItemIconByID", feature = "stepbutton", kind = "function", secret = "args", src = "doc ItemDocumentation" },
    { id = "ItemName", path = "C_Item.GetItemNameByID", kind = "function", secret = "args", src = "doc ItemDocumentation" },
    { id = "ItemCooldown", path = "C_Item.GetItemCooldown", kind = "function", secret = "args", src = "doc ItemDocumentation" },
    -- (2026-12-11 arrival plan part 4) a non-quest useitem step is done on your own cast of its item's spell: the item's
    -- spell id here, compared with UNIT_SPELLCAST_SUCCEEDED's (registered for "player" only, Engine\Arrival.lua; its
    -- spellID may be secret = never compared)
    { id = "ItemSpell", path = "C_Item.GetItemSpell", kind = "function", secret = "args", src = "doc ItemDocumentation (spellName, spellID; nilable)" },
    -- v0.3.1 P3 smart travel pick: spell cooldowns (SecretWhenCooldownsRestricted) and the run speed (SecretWhenUnitStatsRestricted)
    { id = "SpellCooldown", path = "C_Spell.GetSpellCooldown", kind = "function", secret = "returns", src = "doc SpellDocumentation (SpellCooldownInfo, MayReturnNothing)" },
    { id = "UnitSpeed", path = "GetUnitSpeed", kind = "function", secret = "returns", src = "doc UnitDocumentation" },
    { id = "SpellKnown", path = "C_SpellBook.IsSpellKnown", kind = "function", secret = "args", src = "doc SpellBookDocumentation (spellBank default Player)" },
    { id = "IsPlayerSpellOld", path = "IsPlayerSpell", kind = "function", src = "xml Blizzard_DeprecatedSpellBook\\Deprecated_SpellBook.lua (fallback only)" },
    { id = "SpellName", path = "C_Spell.GetSpellName", kind = "function", src = "doc SpellDocumentation (MayReturnNothing)" },
    { id = "SpellIcon", path = "C_Spell.GetSpellTexture", kind = "function", src = "doc SpellDocumentation (MayReturnNothing)" },
    { id = "ItemInRange", path = "C_Item.IsItemInRange", kind = "function", secret = "args", src = "doc ItemDocumentation (nilable)" },
    { id = "TaxiForMap", path = "C_TaxiMap.GetTaxiNodesForMap", feature = "taxi", kind = "function", src = "doc TaxiMapDocumentation" },
    { id = "TaxiAllNodes", path = "C_TaxiMap.GetAllTaxiNodes", kind = "function", src = "doc TaxiMapDocumentation" },
    { id = "BindingKey", path = "GetBindingKey", kind = "function", src = "xml Blizzard_ActionBar\\Shared\\ActionButton.lua" },
    { id = "PlaySound", path = "PlaySound", kind = "function", src = "doc SoundDocumentation" },
    -- basics batch Q14 (2026-12-10): the chat tab setting shows the tab's name ("3: Loot")
    { id = "ChatWindowInfo", path = "GetChatWindowInfo", kind = "function",
        src = "xml Blizzard_ChatFrameBase\\Mainline\\FloatingChatFrame.lua:461 (1st return = name)" },
    -- basics batch P14: the ammo= condition (does the ranged weapon need ammo; the count is InvCount slot 0)
    { id = "UnitUsesAmmo", path = "UnitUsesAmmo", kind = "function",
        src = "xml Blizzard_UIPanels_Game\\Camelot\\PaperDollFrame.lua:1517" },

    -- v0.2 M3: the corpse arrow
    { id = "UnitIsGhost", path = "UnitIsGhost", kind = "function", src = "doc UnitDocumentation" },
    { id = "CorpsePos", path = "C_DeathInfo.GetCorpseMapPosition", kind = "function", secret = "args", src = "doc DeathInfoDocumentation (nilable vector2)" },

    -- v0.2 M3 part 2: hooks, map pins, minimap pins, step clicks, notice snooze
    { id = "hooksecurefunc", path = "hooksecurefunc", feature = "hooks", kind = "function", src = "xml (used across FrameXML; not in the docs)" },
    { id = "WorldMapFrame", path = "WorldMapFrame", feature = "mappins", kind = "table", src = "xml Blizzard_WorldMap\\Blizzard_WorldMap.xml" },
    { id = "MapProviderMixin", path = "MapCanvasDataProviderMixin", feature = "mappins", kind = "table", src = "xml Blizzard_MapCanvas\\MapCanvas_DataProviderBase.lua" },
    { id = "CreateFromMixins", path = "CreateFromMixins", feature = "mappins", kind = "function", src = "xml Blizzard_SharedXMLBase\\Mixin.lua" },
    { id = "Minimap", path = "Minimap", feature = "minimappins", kind = "table", src = "xml Blizzard_Minimap\\Mainline\\Minimap.xml" },
    { id = "MinimapRadius", path = "C_Minimap.GetViewRadius", feature = "minimappins", kind = "function", src = "doc MinimapDocumentation" },
    { id = "CVarBool", path = "C_CVar.GetCVarBool", kind = "function", src = "doc CVarDocumentation" },
    -- the welcome page's game settings (UI\Welcome.lua): read, and changed only by the player's own tick
    { id = "GetCVar", path = "C_CVar.GetCVar", kind = "function", src = "doc CVarDocumentation" },
    { id = "GetCVarDefault", path = "C_CVar.GetCVarDefault", kind = "function", src = "doc CVarDocumentation" },
    { id = "SetCVar", path = "C_CVar.SetCVar", kind = "function", src = "doc CVarDocumentation" },
    { id = "MapInfo", path = "C_Map.GetMapInfo", kind = "function", src = "doc MapDocumentation" },
    { id = "QuestLink", path = "GetQuestLink", kind = "function", src = "xml Blizzard_ChatFrameBase\\Shared\\ChatFrameUtil.lua (not in the docs)" },
    { id = "ChatInsertLink", path = "ChatFrameUtil.InsertLink", kind = "function", src = "xml Blizzard_ChatFrameBase\\Mainline\\ChatFrameUtilOverrides.lua" },
    { id = "ChatActiveWindow", path = "ChatFrameUtil.GetActiveWindow", kind = "function", src = "xml Blizzard_ChatFrameBase\\Shared\\ChatFrameUtil.lua" },
    { id = "OpenWorldMap", path = "OpenWorldMap", kind = "function", src = "xml Blizzard_WorldMap\\Blizzard_WorldMap.lua" },
    { id = "IsShiftKeyDown", path = "IsShiftKeyDown", kind = "function", src = "doc InputDocumentation" },
    { id = "IsControlKeyDown", path = "IsControlKeyDown", kind = "function", src = "doc InputDocumentation" },
    { id = "IsAltKeyDown", path = "IsAltKeyDown", kind = "function", src = "doc InputDocumentation" },
    { id = "GetCursorPosition", path = "GetCursorPosition", kind = "function", src = "doc InputDocumentation" },
    { id = "GetServerTime", path = "GetServerTime", kind = "function", src = "doc SystemTimeDocumentation" },

    -- v0.2 M4: our one entry in Options > AddOns (Blizzard_Settings_Shared\Blizzard_Settings.lua, loaded with
    -- the UI, not on demand: its .toc has no LoadOnDemand), the button initializer (Blizzard_SettingControls.lua).
    -- 2026-11-25: the settings themselves moved into the main window, so the proxy / control calls are gone.
    { id = "SetRegCat", path = "Settings.RegisterVerticalLayoutCategory", feature = "settings", kind = "function", src = "xml Blizzard_Settings_Shared\\Blizzard_Settings.lua" },
    { id = "SetRegAddOn", path = "Settings.RegisterAddOnCategory", feature = "settings", kind = "function", src = "xml Blizzard_Settings_Shared\\Blizzard_Settings.lua" },
    { id = "SetButtonInit", path = "CreateSettingsButtonInitializer", kind = "function", src = "xml Blizzard_Settings_Shared\\Blizzard_SettingControls.lua" },
    -- v0.2 M4: the minimap button (Minimap's size / scale; the cursor for dragging around the ring)
    { id = "MinimapButton", path = "Minimap", feature = "minimap", kind = "table", src = "xml Blizzard_Minimap\\Mainline\\Minimap.xml" },
    -- (GetMinimapShape is not listed: minimap addons define it, not Blizzard; UI\Minimap.lua looks it up each time.)

    -- v0.2 M5 / M6: NPC ids from a GUID (report evidence, dev recorder; never Player- or Pet- GUIDs)
    { id = "UnitGUID", path = "UnitGUID", kind = "function", secret = "returns", src = "doc UnitDocumentation" },
    -- v0.2 M6: dev recorder and /aog where (report only: a missing one just records less)
    { id = "LootNum", path = "GetNumLootItems", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\LootFrame.lua" },
    { id = "LootLink", path = "GetLootSlotLink", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\LootFrame.lua" },
    { id = "LootSource", path = "GetLootSourceInfo", kind = "function", secret = "returns", src = "warcraft.wiki.gg API_GetLootSourceInfo (lists Forever 1.60.1; not used in the UI source)" },
    { id = "InstanceInfo", path = "GetInstanceInfo", kind = "function", src = "xml Blizzard_FrameXML\\InstanceDifficulty.lua (8th return = instance map id)" },
    { id = "QuestSelected", path = "C_QuestLog.GetSelectedQuest", kind = "function", src = "doc QuestLogDocumentation" },

    -- v0.3 game data recording (Data\Gather.lua): read only, report only (a missing
    -- one just records less; nothing else changes). Checked 2026-11-26 in the 1.60.1.70959 UI source.
    { id = "LootSlotInfo", path = "GetLootSlotInfo", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\LootFrame.lua:228 (texture, item, quantity, currencyID, quality, locked, isQuestItem, questID, isActive, isCoin)" },
    { id = "Money", path = "GetMoney", kind = "function", src = "doc PlayerScriptDocumentation (only a difference inside a loot window; never saved)" },
    { id = "ItemInstant", path = "C_Item.GetItemInfoInstant", kind = "function", secret = "args", src = "doc ItemDocumentation (classID 6th, subClassID 7th)" },
    { id = "ItemInfo", path = "C_Item.GetItemInfo", kind = "function", secret = "args", src = "doc ItemDocumentation (sellPrice 11th)" },
    { id = "UnitClassif", path = "UnitClassification", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitIsDead", path = "UnitIsDead", kind = "function", src = "doc UnitDocumentation" },
    { id = "GroupMembers", path = "GetNumGroupMembers", kind = "function", src = "xml Blizzard_FrameXMLUtil\\ChatFrameUtil.lua:470 (a count only)" },
    { id = "RepNum", path = "C_Reputation.GetNumFactions", kind = "function", src = "doc ReputationInfoDocumentation" },
    { id = "RepByIndex", path = "C_Reputation.GetFactionDataByIndex", kind = "function", secret = "args", src = "doc ReputationInfoDocumentation (FactionData: factionID, currentStanding, isHeader, isHeaderWithRep)" },
    { id = "RecipeProf", path = "C_TradeSkillUI.GetProfessionInfoByRecipeID", kind = "function", secret = "args", src = "doc TradeSkillUIDocumentation:473 (ProfessionInfo: professionID, skillLevel)" },
    { id = "RecipeInfo", path = "C_TradeSkillUI.GetRecipeInfo", kind = "function", secret = "args", src = "doc TradeSkillUIDocumentation:639 (relativeDifficulty 0-3)" },
    { id = "TrainerNum", path = "GetNumTrainerServices", kind = "function", src = "xml Blizzard_TrainerUI.lua:460" },
    { id = "TrainerInfo", path = "GetTrainerServiceInfo", kind = "function", src = "xml Blizzard_TrainerUI.lua:469 (name, type, texture, reqLevel)" },
    { id = "TrainerSkill", path = "GetTrainerServiceSkillReq", kind = "function", src = "xml Blizzard_TrainerUI.lua:637 (skill, rank, hasReq)" },
    { id = "TrainerCost", path = "GetTrainerServiceCost", kind = "function", src = "xml Blizzard_TrainerUI.lua:692" },
    -- live brain S2 (Engine\Training.lua, the class trainer window check): guarded, a missing one only skips the check.
    -- Checked 2026-12-12 in the 1.60.1.70959 UI source (Blizzard_TrainerUI\Mainline\Blizzard_TrainerUI.lua:230, :871).
    { id = "TrainerTypeFilter", path = "GetTrainerServiceTypeFilter", kind = "function", src = "xml Blizzard_TrainerUI\\Mainline\\Blizzard_TrainerUI.lua:230" },
    { id = "TradeskillTrainer", path = "IsTradeskillTrainer", kind = "function", src = "xml Blizzard_TrainerUI\\Mainline\\Blizzard_TrainerUI.lua:871" },
    { id = "MerchantNum", path = "GetMerchantNumItems", kind = "function", src = "xml MerchantFrame.lua:253" },
    { id = "MerchantItemID", path = "GetMerchantItemID", kind = "function", src = "xml MerchantFrame.lua:261" },
    { id = "MerchantInfo", path = "GetMerchantItemInfo", kind = "function", src = "xml MerchantFrame.lua:200 (name, texture, price, stackCount, numAvailable)" },
    -- v0.3 rev 5 page header: the UTC day (date as in GameTimeUtil.lua:78)
    { id = "Date", path = "date", kind = "function", src = "xml Blizzard_FrameXMLUtil\\GameTimeUtil.lua:78" },
    -- v0.3 rev 6: rested XP, hostile target (death spots), quest greeting titles (when no quest id)
    { id = "XPRested", path = "GetXPExhaustion", kind = "function", src = "doc PlayerScriptDocumentation (ExpBar.lua:128)" },
    { id = "CanAttack", path = "UnitCanAttack", kind = "function", src = "doc UnitDocumentation" },
    { id = "AvailTitle", path = "GetAvailableTitle", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:396" },
    -- v0.3 rev 6 (Data\GatherMore.lua; all read out of combat or plain flags, never health / power: tos R1)
    { id = "SubZone", path = "GetSubZoneText", kind = "function", src = "doc ZoneScriptDocumentation" },
    { id = "TapDenied", path = "UnitIsTapDenied", kind = "function", src = "doc UnitDocumentation" },
    { id = "Mounted", path = "IsMounted", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "Swimming", path = "IsSwimming", kind = "function", src = "doc UnitDocumentation" },
    { id = "CreatureType", path = "UnitCreatureType", kind = "function", src = "doc UnitDocumentation" },
    { id = "CreatureFamily", path = "UnitCreatureFamily", kind = "function", src = "doc UnitDocumentation" },
    { id = "NumChoices", path = "GetNumQuestChoices", kind = "function", src = "xml Blizzard_BoostTutorial\\Blizzard_TutorialLogic.lua:1972" },
    { id = "QuestItemLink", path = "GetQuestItemLink", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestInfo.lua:526" },
    { id = "InvItemID", path = "GetInventoryItemID", kind = "function", src = "xml Blizzard_ActionBar\\WoWLabs\\ActionButtonOverrides.lua:470" },
    { id = "Durability", path = "GetInventoryItemDurability", kind = "function", src = "xml Blizzard_FrameXML\\Mainline\\EquipmentManager.lua:234" },
    { id = "InvCount", path = "GetInventoryItemCount", kind = "function", src = "xml Blizzard_FrameXML\\Mainline\\EquipmentManager.lua:233" },
    { id = "FreeSlots", path = "C_Container.GetContainerNumFreeSlots", kind = "function", src = "doc ContainerDocumentation" },
    { id = "PlayerAura", path = "C_UnitAuras.GetPlayerAuraBySpellID", kind = "function", src = "doc UnitAuraDocumentation" },
    { id = "ItemLevel", path = "C_Item.GetDetailedItemLevelInfo", kind = "function", src = "doc ItemDocumentation" },
    { id = "UnitStat", path = "UnitStat", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitArmor", path = "UnitArmor", kind = "function", src = "doc UnitDocumentation" },
    { id = "UnitAP", path = "UnitAttackPower", kind = "function", src = "doc UnitDocumentation" },
    { id = "Crit", path = "GetCritChance", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "SpellCrit", path = "GetSpellCritChance", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "SpellDmg", path = "GetSpellBonusDamage", kind = "function", src = "doc PlayerScriptDocumentation" },
    { id = "ManaRegen", path = "GetManaRegen", kind = "function", src = "doc PlayerScriptDocumentation" },
    -- v0.3 recorder kind react (Data\GatherMore.lua; tos-reactions.md 2026-12-04): read only, secret checked first
    { id = "Reaction", path = "UnitReaction", kind = "function", secret = "args", src = "doc UnitDocumentation:2983 (GameTooltip.lua:166 reads UnitReaction(unit, \"player\"))" },
    { id = "IsPVP", path = "UnitIsPVP", kind = "function", secret = "returns", src = "doc UnitDocumentation:2225" },
    { id = "IsPlayer", path = "UnitIsPlayer", kind = "function", src = "doc UnitDocumentation:2271" },
    { id = "PlayerControlled", path = "UnitPlayerControlled", kind = "function", src = "doc UnitDocumentation:2667" },
    { id = "OtherPet", path = "UnitIsOtherPlayersPet", kind = "function", src = "doc UnitDocumentation:2193" },
    { id = "IsCharmed", path = "UnitIsCharmed", kind = "function", secret = "returns", src = "doc UnitDocumentation:1839" },
    { id = "IsPossessed", path = "UnitIsPossessed", kind = "function", secret = "returns", src = "doc UnitDocumentation:2303" },
    { id = "IsUnit", path = "UnitIsUnit", kind = "function", src = "doc UnitDocumentation:2410" },
    -- rev 8 recorder data gaps (Data\GatherWorld.lua, Data\GatherFacts.lua; the data gaps tos check): read only, report
    -- only (a missing one just records less). Checked 2026-12-05 in the Forever 16001 Blizzard_APIDocumentationGenerated
    -- / FrameXML copy.
    { id = "UnitPosition", path = "UnitPosition", kind = "function", secret = "args", src = "doc UnitDocumentation:2714 (x, y only; 3rd = z is always 0, never read; nil / restricted in instances)" },
    { id = "Falling", path = "IsFalling", kind = "function", secret = "args", src = "doc UnitDocumentation:405" },
    { id = "Submerged", path = "IsSubmerged", kind = "function", secret = "args", src = "doc UnitDocumentation:450" },
    { id = "CheckInteract", path = "CheckInteractDistance", kind = "function", secret = "args", src = "doc PlayerScriptDocumentation:114 (hostile NPCs only, tos A13; blocked = ADDON_ACTION_BLOCKED -> level only)" },
    { id = "NamePlates", path = "C_NamePlate.GetNamePlates", kind = "function", src = "doc NamePlateDocumentation:37" },
    { id = "ThreatSit", path = "UnitThreatSituation", kind = "function", secret = "returns", src = "doc UnitDocumentation:3279 (SecretWhenUnitThreatStateRestricted)" },
    { id = "QuestTagInfo", path = "C_QuestLog.GetQuestTagInfo", kind = "function", secret = "args", src = "doc QuestLogDocumentation:525 (QuestTagInfo:1594)" },
    { id = "QuestGroupSize", path = "C_QuestLog.GetSuggestedGroupSize", kind = "function", secret = "args", src = "doc QuestLogDocumentation:620" },
    { id = "QuestRepeatable", path = "C_QuestLog.IsRepeatableQuest", kind = "function", secret = "args", src = "doc QuestLogDocumentation:1036" },
    { id = "QuestsOnMap", path = "C_QuestLog.GetQuestsOnMap", kind = "function", secret = "args", src = "doc QuestLogDocumentation:579 (QuestPOIMapInfo)" },
    { id = "InQuestBlob", path = "C_Minimap.IsInsideQuestBlob", kind = "function", secret = "args", src = "warcraft.wiki.gg API_C_Minimap.IsInsideQuestBlob (Forever 1.60.1); not known if it ever says yes" },
    { id = "NextWaypoint", path = "C_QuestLog.GetNextWaypoint", kind = "function", secret = "args", src = "doc QuestLogDocumentation:251 (MayReturnNothing)" },
    { id = "TaxiCost", path = "TaxiNodeCost", kind = "function", src = "xml Blizzard_FlightMap\\FM_FlightPathDataProvider.lua:250 (open flight map only)" },
    { id = "TaxiRoutes", path = "GetNumRoutes", kind = "function", src = "xml Blizzard_FlightMap\\FM_FlightPathDataProvider.lua:74 (hops)" },
    { id = "FishingLoot", path = "IsFishingLoot", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\LootFrame.lua:138" },
    { id = "MerchantCostInfo", path = "GetMerchantItemCostInfo", kind = "function", src = "xml Blizzard_UIPanels_Game\\Vanilla\\MerchantFrame.lua:380" },
    { id = "MerchantCostItem", path = "GetMerchantItemCostItem", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\MerchantFrame.lua:505 (texture, value, link, currencyName: the name is never read)" },
    { id = "CanRepair", path = "CanMerchantRepair", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\MerchantFrame.lua:988" },
    { id = "TrainerTip", path = "C_TooltipInfo.GetTrainerService", kind = "function", src = "doc TooltipInfoDocumentation:1148 (TooltipData.id = the spell id, TooltipUtil.lua:28)" },
    { id = "RecipeIDs", path = "C_TradeSkillUI.GetFilteredRecipeIDs", kind = "function", src = "xml Blizzard_ProfessionsTemplates\\Blizzard_Professions.lua:847" },
    { id = "RecipeSchematic", path = "C_TradeSkillUI.GetRecipeSchematic", kind = "function", secret = "args", src = "doc TradeSkillUIDocumentation:753 (CraftingRecipeSchematic)" },
    { id = "ActiveConfig", path = "C_ClassTalents.GetActiveConfigID", kind = "function", src = "doc ClassTalentsDocumentation:73" },
    { id = "TraitConfigInfo", path = "C_Traits.GetConfigInfo", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:201 (treeIDs)" },
    { id = "TraitConfigByTree", path = "C_Traits.GetConfigIDByTreeID", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:185" },
    { id = "TraitTreeNodes", path = "C_Traits.GetTreeNodes", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:586" },
    { id = "TraitNodeInfo", path = "C_Traits.GetNodeInfo", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:370 (TraitNodeInfo:1093)" },
    { id = "TraitEntryInfo", path = "C_Traits.GetEntryInfo", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:264" },
    { id = "TraitDefInfo", path = "C_Traits.GetDefinitionInfo", kind = "function", secret = "args", src = "doc SharedTraitsDocumentation:248 (spellID)" },
    { id = "ResetDaily", path = "C_DateAndTime.GetSecondsUntilDailyReset", kind = "function", src = "doc DateAndTimeDocumentation:99 (self-test probe)" },
    { id = "ResetWeekly", path = "C_DateAndTime.GetSecondsUntilWeeklyReset", kind = "function", src = "doc DateAndTimeDocumentation:108 (self-test probe)" },
    { id = "CalendarTime", path = "C_DateAndTime.GetCurrentCalendarTime", kind = "function", src = "doc DateAndTimeDocumentation:90 (monthDay)" },
    { id = "VignetteInfo", path = "C_VignetteInfo.GetVignetteInfo", kind = "function", secret = "args", src = "doc VignetteInfoDocumentation:58 (vignetteID, objectGUID, type; the name is never read)" },
    { id = "VignettePos", path = "C_VignetteInfo.GetVignettePosition", kind = "function", secret = "args", src = "doc VignetteInfoDocumentation:73" },
    { id = "AreaPOIs", path = "C_AreaPoiInfo.GetAreaPOIForMap", kind = "function", src = "doc AreaPoiInfoDocumentation:11" },
    { id = "AreaPOIInfo", path = "C_AreaPoiInfo.GetAreaPOIInfo", kind = "function", src = "doc AreaPoiInfoDocumentation:26 (position; the name is never read)" },
    { id = "CalOpen", path = "C_Calendar.OpenCalendar", kind = "function", src = "doc CalendarDocumentation:821 (once per session, tos C10)" },
    { id = "CalNumDay", path = "C_Calendar.GetNumDayEvents", kind = "function", src = "doc CalendarDocumentation:717" },
    { id = "CalDayEvent", path = "C_Calendar.GetDayEvent", kind = "function", src = "doc CalendarDocumentation:544 (only calendarType HOLIDAY + eventID are read)" },
    { id = "PvPScore", path = "C_PvP.GetScoreInfoByPlayerGuid", kind = "function", src = "doc PvpInfoDocumentation:733 (own row only, tos C11)" },
    { id = "PetAction", path = "GetPetActionInfo", kind = "function", src = "xml Blizzard_ActionBar\\Shared\\PetActionBar.lua:110 (7th = spellID)" },
    { id = "PetByPetID", path = "C_PetJournal.GetPetInfoByPetID", kind = "function", src = "xml Blizzard_Collections\\Classic\\Blizzard_PetCollection.lua:489 (1st = speciesID)" },
    { id = "GameMessage", path = "GetGameMessageInfo", kind = "function", secret = "args", src = "doc GameErrorDocumentation:10 (errorName; never the message text)" },
    { id = "EventValid", path = "C_EventUtils.IsEventValid", kind = "function", src = "doc EventUtilsDocumentation:26" },
    { id = "UseContainerItem", path = "C_Container.UseContainerItem", kind = "function", src = "doc ContainerDocumentation (hooksecurefunc only, never called: which item the player opened, L4 / L5)" },

    -- NPC talk helper: read only; hooked with hooksecurefunc / HookScript, never
    -- clicked. A missing frame = that window gets no marks; a missing quest-id read = the helper is off.
    { id = "GossipFrame", path = "GossipFrame", kind = "table", src = "xml Blizzard_UIPanels_Game\\Mainline\\GossipFrame.xml (GossipFrameMixin:Update)" },
    { id = "QuestGreetingPanel", path = "QuestFrameGreetingPanel", kind = "table", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.xml (titleButtonPool)" },
    { id = "QuestDetailPanel", path = "QuestFrameDetailPanel", kind = "table", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.xml:196" },
    { id = "QuestID", path = "GetQuestID", feature = "npchelper", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:48 (not in the docs)" },
    { id = "ActiveQuestID", path = "GetActiveQuestID", feature = "npchelper", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:362 (not in the docs)" },
    { id = "AvailQuestInfo", path = "GetAvailableQuestInfo", feature = "npchelper", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:393 (5th return = questID; not in the docs)" },
    -- Automatic quests (Engine\AutoQuest.lua; the calls that do something are looked up there, when used)
    { id = "ActiveTitle", path = "GetActiveTitle", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua (2nd = complete; not in the docs)" },
    { id = "QuestCompletable", path = "IsQuestCompletable", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua (not in the docs)" },
    { id = "QuestMoney", path = "GetQuestMoneyToGet", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua (what a hand-in costs; not in the docs)" },
    { id = "QuestAutoTaken", path = "QuestGetAutoAccept", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua (the game took it already; not in the docs)" },
    { id = "DebugStack", path = "debugstack", kind = "function", src = "global (which addon folder a quest call came from)" },
    { id = "ScrollInitCb", path = "ScrollUtil.AddInitializedFrameCallback", kind = "function", src = "xml Blizzard_SharedXML\\Shared\\Scroll\\ScrollUtil.lua:21 (callbacks run through secureexecuterange)" },
    { id = "GossipAvail", path = "C_GossipInfo.GetAvailableQuests", kind = "function", src = "doc GossipInfoDocumentation.lua:33 (self-check only)" },
    { id = "GossipActive", path = "C_GossipInfo.GetActiveQuests", kind = "function", src = "doc GossipInfoDocumentation.lua:24 (self-check, quest giver check)" },
    -- Quest giver check (Engine\QuestGiver.lua): the open NPC's quest lists, read only
    { id = "GossipNumAvail", path = "C_GossipInfo.GetNumAvailableQuests", feature = "questgiver", kind = "function", src = "doc GossipInfoDocumentation.lua:100" },
    { id = "GossipNumActive", path = "C_GossipInfo.GetNumActiveQuests", feature = "questgiver", kind = "function", src = "doc GossipInfoDocumentation.lua:91" },
    { id = "GossipOptions", path = "C_GossipInfo.GetOptions", kind = "function", src = "doc GossipInfoDocumentation.lua:124 (missing = no option count)" },
    { id = "GreetNumAvail", path = "GetNumAvailableQuests", feature = "questgiver", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:337" },
    { id = "GreetNumActive", path = "GetNumActiveQuests", feature = "questgiver", kind = "function", src = "xml Blizzard_UIPanels_Game\\Mainline\\QuestFrame.lua:336" },
    -- v0.3 C8 lost quests (Engine\LostQuest.lua): which quest the player is about to abandon, read after a
    -- hooksecurefunc on SetAbandonQuest (never called by us); missing = every loss counts as "vanished"
    { id = "SetAbandonQuest", path = "C_QuestLog.SetAbandonQuest", kind = "function", src = "doc QuestLogDocumentation.lua:1229 (hooked only)" },
    { id = "GetAbandonQuest", path = "C_QuestLog.GetAbandonQuest", kind = "function", src = "doc QuestLogDocumentation.lua:77" },

    -- Tooltip step line: our own lines after Blizzard builds a unit / object tooltip.
    -- Enum.TooltipDataType / TooltipDataLineType are read in UI\TooltipStep.lua (pcall; missing = no post-call).
    { id = "TipPostCall", path = "TooltipDataProcessor.AddTooltipPostCall", feature = "tooltipstep", kind = "function", src = "xml Blizzard_SharedXMLGame\\Tooltip\\TooltipDataHandler.lua:199 (insecure callers forced insecure, 181-193)" },

    -- bags, rules
    { id = "ItemCount", path = "C_Item.GetItemCount", feature = "bags", kind = "function", secret = "args", src = "doc ItemDocumentation" },
    { id = "ItemCountOld", path = "GetItemCount", kind = "function", src = "xml (global before C_Item; fallback only)" },
    -- v0.2 First Aid: skill lines, read only (never Expand / CollapseSkillHeader)
    { id = "SkillLines", path = "C_SkillInfo.GetNumSkillLines", kind = "function", src = "doc SkillInfoDocumentation (line 41); Camelot SkillsFrame.lua:153" },
    { id = "SkillLineInfo", path = "C_SkillInfo.GetSkillLineInfo", kind = "function", secret = "args", src = "doc SkillInfoDocumentation (line 59); Camelot SkillsFrame.lua:154" },
    { id = "SkillLineByID", path = "C_SkillInfo.GetSkillLineInfoByID", kind = "function", secret = "args", src = "doc SkillInfoDocumentation (line 74); Camelot PaperDollFrame.lua:730" },
    -- v0.2 quest items in the bags (read only; missing = no quest-item advice, nothing else changes)
    { id = "BagSlots", path = "C_Container.GetContainerNumSlots", kind = "function", secret = "args", src = "doc ContainerDocumentation (line 313)" },
    { id = "BagItemID", path = "C_Container.GetContainerItemID", kind = "function", secret = "args", src = "doc ContainerDocumentation (line 175)" },
    { id = "BagQuestInfo", path = "C_Container.GetContainerItemQuestInfo", kind = "function", secret = "args", src = "doc ContainerDocumentation (line 281; ItemQuestInfo line 817)" },
    { id = "Hardcore", path = "C_GameRules.IsHardcoreActive", feature = "hardcore", kind = "function", secret = "returns", src = "doc GameRulesDocumentation" },
    -- 3D viewer (UI\ModelView.lua): follow the SD / HD character models (report only: missing = not followed)
    { id = "SDHDToggle", path = "C_GameRules.IsSDHDToggleEnabled", kind = "function", secret = "returns", src = "doc GameRulesDocumentation:277" },
    { id = "SDEnabled", path = "C_GameRules.AccountHasSDEnabled", kind = "function", secret = "returns", src = "doc GameRulesDocumentation:11" },
    -- 3D viewer, the walking murloc on go-to steps: Azurky's display id from the pet journal (report only: missing =
    -- SetCreature(275487), then Murky's display id). Not in the generated docs (C-side legacy functions).
    { id = "PetNumPets", path = "C_PetJournal.GetNumPets", kind = "function", src = "xml Blizzard_Collections\\Classic\\Blizzard_PetCollection.lua:239" },
    { id = "PetInfoByIndex", path = "C_PetJournal.GetPetInfoByIndex", kind = "function", src = "xml Blizzard_Collections\\Classic\\Blizzard_PetCollection.lua:335" },
    { id = "PetInfoBySpecies", path = "C_PetJournal.GetPetInfoBySpeciesID", kind = "function", src = "xml Blizzard_Collections\\Classic\\Blizzard_PetCollection.lua:593 (4th creatureID, 12th displayID)" },

    -- the window and arrow (M3)
    { id = "UIParent", path = "UIParent", feature = "ui", kind = "table", src = "xml (parent across the UI source)" },
    { id = "CreateColor", path = "CreateColor", feature = "ui", kind = "function", src = "xml Blizzard_SharedXMLBase\\Color.lua" },
    { id = "GameTooltip", path = "GameTooltip", kind = "table", src = "xml Blizzard_GameTooltip\\Mainline\\GameTooltip.xml" },
    -- ReloadUI / C_UI.Reload: PROTECTED on 16001 (ADDON_ACTION_BLOCKED from addon code, beta.1). Not listed so
    -- it is never resolved; the player types /reload. The offline tester traps both (world\interact.lua).
    { id = "SpecialFrames", path = "UISpecialFrames", kind = "table", src = "xml Blizzard_UIParentPanelManager\\Shared\\UIParentPanelManager.lua" },

    -- the self-test's perf check (M4; only when the player runs it or once per new version)
    { id = "UpdateMemory", path = "UpdateAddOnMemoryUsage", kind = "function", src = "doc PerformanceDocumentation" },
    { id = "AddOnMemory", path = "GetAddOnMemoryUsage", kind = "function", secret = "args", src = "doc PerformanceDocumentation" },

    -- recorded for later versions (probe only)
    { id = "SetUserWaypoint", path = "C_Map.SetUserWaypoint", kind = "function", later = "v0.2", src = "doc MapDocumentation" },
    { id = "SuperTrack", path = "C_SuperTrack.SetSuperTrackedUserWaypoint", kind = "function", later = "v0.2", src = "doc SuperTrackManagerDocumentation" },
    { id = "AtlasInfo", path = "C_Texture.GetAtlasInfo", kind = "function", src = "doc TextureUtilsDocumentation (atlas check helper, v0.1.1)" },
    { id = "Spec", path = "C_SpecializationInfo.GetSpecialization", kind = "function", later = "v0.4", src = "doc SpecializationInfoDocumentation" },
    { id = "UnitHealth", path = "UnitHealth", kind = "function", secret = "returns", later = "not used (tos R1)", src = "doc UnitDocumentation" },
    { id = "ConfirmBinder", path = "ConfirmBinder", kind = "function", later = "v0.3 (player's click only)", src = "doc UnitDocumentation" },
    { id = "BinderInteraction", path = "C_PlayerInteractionManager.ConfirmationInteraction", kind = "function", later = "v0.3 (player's click only)", src = "doc PlayerInteractionManagerDocumentation" },
    { id = "issecurevariable", path = "issecurevariable", kind = "function", later = "v0.1 probe (not in the UI source docs)", src = "not found in the 1.60.1 UI source" },
}
