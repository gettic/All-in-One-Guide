-- SPDX-License-Identifier: GPL-3.0-or-later
-- Copyright (C) 2026 gettic
-- Generated: the quests our data still has a gap for, for the data guide (Engine\DataGuide.lua). Never edit by hand.
-- [quest] = { map, x, y of its giver in percent, h = 1: who takes it back isn't known, g = goals without a place,
--   lv = level, f = "A" / "H" side, r = races, c = classes (bits as in Engine\QuestGiver.lua), sky = 1: Skyborne,
--   pre = all of these first, any = one of these first, n = its name until the game gives it }
local _, ns = ...
local W = {}
ns.QuestGaps = W
W[116] = { 1433, 21.4, 44, g = { 2, 4 }, lv = 12, f = "A", n = "Dry Times" }
W[793] = { 1418, 2.8, 45.8, g = { 1, 2 }, lv = 40, f = "H", pre = { 782 }, n = "Broken Alliances" }
W[944] = { 1439, 43.5, 76.3, h = 1, lv = 12, f = "A", pre = { 948 }, n = "The Master's Glaive" }
W[1016] = { 1440, 49.8, 67.2, g = { 1 }, lv = 20, f = "A", n = "Retaking Mystral Lake" }
W[1046] = { 1440, 50.8, 75, g = { 2 }, lv = 18, f = "A", pre = { 1045 }, n = "True Power of the Rod" }
W[1474] = { 1458, 85, 25.6, g = { 1 }, lv = 20, f = "H", c = 256, pre = { 1476 }, n = "The Binding" }
W[1513] = { 1454, 48.2, 45.6, g = { 1 }, lv = 20, f = "H", c = 256, pre = { 1512 }, n = "The Binding" }
W[1579] = { 1439, 37, 44, g = { 1 }, lv = 10, f = "A", n = "Gaffer Jacks" }
W[1739] = { 1453, 39.2, 85.2, g = { 1 }, lv = 20, f = "A", r = 65, c = 256, pre = { 1738 }, n = "The Binding" }
W[1795] = { 1413, 62.6, 35.4, g = { 1 }, lv = 30, c = 256, n = "The Binding" }
W[1955] = { 1445, 46, 57, g = { 1 }, lv = 35, c = 128, pre = { 1954 }, n = "The Exorcism" }
W[1957] = { 1445, 46, 57, g = { 1 }, lv = 35, c = 128, pre = { 1956 }, n = "Mana Surges" }
W[1999] = { 1458, 83.2, 69, g = { 1 }, lv = 16, f = "H", r = 16, c = 8, pre = { 1998 }, n = "Tools of the Trade" }
W[2282] = { 1433, 23, 52, g = { 1 }, lv = 16, f = "A", c = 8, pre = { 2281 }, n = "Alther's Mill" }
W[2381] = { 1413, 63, 36.4, g = { 1 }, lv = 16, f = "H", c = 8, pre = { 2382 }, n = "Plundering the Plunderers" }
W[2478] = { 1413, 55.4, 5.6, g = { 6 }, lv = 20, f = "H", c = 8, pre = { 2458 }, n = "Mission: Possible But Not Probable" }
W[2520] = { 1457, 36.4, 86, g = { 1 }, lv = 5, f = "A", pre = { 2518 }, n = "Sathrah's Sacrifice" }
W[2581] = { 1419, 50.6, 14.2, g = { 3 }, lv = 45, n = "Snickerfang Jowls" }
W[2583] = { 1419, 50.6, 14.2, g = { 2 }, lv = 45, n = "A Boar's Vitality" }
W[2585] = { 1419, 50.6, 14.2, g = { 1, 2 }, lv = 45, n = "The Decisive Striker" }
W[2601] = { 1419, 50.6, 14.3, g = { 2 }, lv = 45, n = "The Basilisk's Bite" }
W[2603] = { 1419, 50.6, 14.3, g = { 1 }, lv = 45, n = "Vulture's Vigor" }
W[2608] = { 1453, 80.1, 69.9, g = { 1 }, lv = 20, f = "A", c = 8, pre = { 2607 }, n = "The Touch of Zanzil" }
W[2741] = { 1446, 52.4, 27, g = { 1 }, lv = 42, n = "The Super Egg-O-Matic" }
W[2879] = { 1444, 31.8, 45.4, g = { 1 }, lv = 42, f = "A", pre = { 2943 }, n = "The Stave of Equinex" }
W[3381] = { 1447, 26.4, 46.2, h = 1, lv = 45, n = "A Meeting with the Master" }
W[3602] = { 1447, 60.8, 66.4, g = { 1 }, lv = 45, pre = { 3511 }, n = "Azsharite" }
W[3638] = { 1446, 54.4, 27.2, g = { 1 }, lv = 30, pre = { 3526, 3629, 3633, 4181 }, n = "The Pledge of Secrecy" }
W[3640] = { 1455, 69.8, 50.2, g = { 1 }, lv = 30, f = "A", pre = { 3630, 3630, 3630 }, n = "The Pledge of Secrecy" }
W[3642] = { 1434, 28.2, 76.2, g = { 1 }, lv = 30, f = "H", pre = { 3635, 3637 }, n = "The Pledge of Secrecy" }
W[4784] = { 1413, 62.4, 35.4, g = { 1 }, lv = 31, c = 256, pre = { 4783 }, n = "Components for the Enchanted Gold Bloodrobe" }
W[4861] = { 1452, 52, 30.4, h = 1, lv = 53, f = "A", pre = { 6604 }, n = "Enraged Wildkin" }
W[4863] = { 1452, 59, 59.7, h = 1, lv = 53, f = "A", pre = { 4861 }, n = "Enraged Wildkin" }
W[4961] = { 1445, 46, 57, g = { 1 }, lv = 35, c = 256, pre = { 1799 }, n = "Cleansing of the Orb of Orahil" }
W[5051] = { 1422, 38.4, 54, g = { 1 }, lv = 50, pre = { 5050 }, n = "Two Halves Become One" }
W[5216] = { 1422, 43, 84.5, h = 1, lv = 50, f = "A", pre = { 5215 } }
W[5219] = { 1422, 43, 84.5, h = 1, lv = 50, f = "A", pre = { 5217 } }
W[5222] = { 1422, 43, 84.5, h = 1, lv = 50, f = "A", pre = { 5220 } }
W[5225] = { 1422, 43, 84.5, h = 1, lv = 50, f = "A", pre = { 5223 } }
W[5235] = { 1420, 83, 71.8, h = 1, lv = 50, f = "H", pre = { 5234 } }
W[5247] = { 1423, 46.4, 16, g = { 2 }, lv = 53, f = "A", pre = { 5246 }, n = "Fragments of the Past" }
W[5305] = { 1452, 61.2, 37.2, g = { 1 }, lv = 50, n = "Sweet Serenity" }
W[5307] = { 1452, 61.2, 37.2, g = { 1 }, lv = 50, n = "Corruption" }
W[5504] = { 1420, 83.2, 68.2, g = { 1 }, lv = 55, f = "H" }
W[5507] = { 1422, 42.8, 83.8, g = { 1 }, lv = 55, f = "A" }
W[5517] = { 1423, 71.8, 50.2, g = { 1 }, lv = 55, pre = { 5513 }, n = "Chromatic Mantle of the Dawn" }
W[5521] = { 1422, 42.8, 83.8, h = 1, g = { 1 }, lv = 55, f = "A", pre = { 5507 } }
W[5524] = { 1420, 83.2, 68.2, h = 1, g = { 1 }, lv = 55, f = "H", pre = { 5504 } }
W[5640] = { 1457, 39.6, 80.8, h = 1, lv = 10, f = "A", r = 4, c = 16, n = "Desperate Prayer" }
W[5678] = { 1457, 40, 80, h = 1, lv = 20, f = "A", r = 1, c = 16, n = "Arcane Feedback" }
W[5883] = { 1448, 54.2, 86.7, g = { 1 }, lv = 48, f = "A", pre = { 4101 }, n = "Salve via Mining" }
W[5884] = { 1448, 54.2, 86.7, g = { 1 }, lv = 48, f = "A", pre = { 4101 }, n = "Salve via Gathering" }
W[5885] = { 1448, 54.2, 86.7, g = { 1 }, lv = 48, f = "A", pre = { 4101 }, n = "Salve via Skinning" }
W[5888] = { 1448, 46.8, 83, g = { 1 }, lv = 48, f = "H", pre = { 4102 }, n = "Salve via Mining" }
W[5889] = { 1448, 46.8, 83, g = { 1 }, lv = 48, f = "H", pre = { 4102 }, n = "Salve via Gathering" }
W[5890] = { 1448, 46.8, 83, g = { 1 }, lv = 48, f = "H", pre = { 4102 }, n = "Salve via Skinning" }
W[5902] = { 1420, 83.2, 72.4, h = 1, lv = 48, f = "H", pre = { 5901 } }
W[5904] = { 1422, 43.4, 84.8, h = 1, lv = 48, f = "A", pre = { 5903 } }
W[5929] = { 1450, 56.2, 30.4, g = { 1 }, lv = 10, f = "A", c = 1024, any = { 5921, 94914 } }
W[5930] = { 1450, 56.2, 30.4, g = { 1 }, lv = 10, f = "H", c = 1024, any = { 5922, 94913 } }
W[6146] = { 1423, 22.3, 63.6, g = { 1 }, lv = 56, f = "H", pre = { 6145 }, n = "Nathanos' Ruse" }
W[6622] = { 1417, 68.5, 37.8, g = { 1 }, lv = 35, f = "H", pre = { 6623 }, n = "Triage" }
W[6624] = { 1445, 67.7, 48.9, g = { 1 }, lv = 35, f = "A", pre = { 6625 }, n = "Triage" }
W[6627] = { 1442, 78.8, 45.68, g = { 1 }, lv = 25, f = "H", pre = { 1154 }, n = "Test of Lore" }
W[6628] = { 1458, 57.75, 65.39, g = { 1 }, lv = 25, f = "H", pre = { 1160 }, n = "Test of Lore" }
W[7625] = { 1448, 36, 44.6, g = { 1 }, lv = 60, c = 256, pre = { 7624 }, n = "Xorothian Stardust" }
W[7642] = { 1453, 59.7, 33.8, g = { 1 }, lv = 60, f = "A", c = 2, pre = { 7641 }, n = "Collection of Goods" }
W[7643] = { 1453, 48.6, 50, h = 1, lv = 60, f = "A", c = 2, pre = { 7642 }, n = "Ancient Equine Spirit" }
W[8255] = { 1447, 42.2, 42.6, g = { 2 }, lv = 50, c = 16, pre = { 8254 }, n = "Of Coursers We Know" }
W[8307] = { 1451, 51.8, 39, h = 1, lv = 54, n = "Desert Recipe" }
W[8484] = { 1448, 65.2, 2.6, h = 1, lv = 45, f = "A" }
W[8485] = { 1448, 65.2, 2.6, h = 1, lv = 45, f = "H" }
W[65593] = { 1458, 85, 25.6, h = 1, lv = 20, f = "H", c = 256, pre = { 1472 }, n = "Hearts of the Lovers" }
W[65597] = { 1458, 85, 25.6, h = 1, lv = 20, f = "H", c = 256, pre = { 65593 }, n = "The Binding" }
W[78088] = { 1439, 56.2, 26.4, h = 1, lv = 22, f = "A", c = 2, n = "A Strange Artifact" }
W[78092] = { 1453, 26.2, 77.4, h = 1, lv = 22, f = "A", c = 2, pre = { 78091 }, n = "It Must Be Destroyed" }
W[78261] = { 1421, 47.1, 71.1, h = 1, g = { 1 }, c = 8, n = "The Horn of Xelthos" }
W[78270] = { 1442, 58.2, 51.6, g = { 1 }, lv = 20, c = 8, n = "Goblin Lockpicks" }
W[78307] = { 1421, 47.1, 71.1, h = 1, c = 8, pre = { 78261 }, n = "The Horn of Xelthos" }
W[78676] = { 1421, 47.1, 71.1, h = 1, g = { 1 }, lv = 25, c = 8, pre = { 78307 }, n = "The Eye of Bhossca" }
W[78699] = { 1421, 47.1, 71.1, h = 1, lv = 25, c = 8, pre = { 78676 }, n = "The Eye of Bhossca" }
W[79242] = { 1434, 27, 77.2, h = 1, g = { 2 }, lv = 30, pre = { 79236 }, n = "No Honor Among Thieves" }
W[80411] = { 1416, 84.4, 80.3, h = 1, g = { 1 }, lv = 45, c = 8, pre = { 80526 }, n = "The Talisman of Kazdor" }
W[80453] = { 1416, 84.4, 80.3, h = 1, lv = 45, c = 8, pre = { 80411 }, n = "Best Laid Plans" }
W[80454] = { 1416, 86, 80, h = 1, lv = 45, c = 8, pre = { 80453 }, n = "One Last Drop" }
W[81790] = { 1448, 44.6, 52, h = 1, g = { 2, 3 }, lv = 44, f = "A", c = 2, n = "Materials of Significance" }
W[81885] = { 1448, 45, 52, h = 1, lv = 44, f = "A", c = 2, pre = { 81790 }, n = "The Ritual" }
W[81944] = { 1424, 67.4, 14.8, h = 1, g = { 4 }, lv = 44, f = "A", c = 2, n = "A Newly Discovered Purpose..." }
W[82135] = { 1448, 45, 52, h = 1, lv = 44, f = "A", c = 2, pre = { 81885 }, n = "The Price of Hope" }
W[84124] = { 1428, 39.6, 28, h = 1, lv = 55, c = 1, n = "Legacy of Valor" }
W[84135] = { 1446, 59.2, 91.5, h = 1, lv = 55, n = "Beach Bot" }
W[84146] = { 1452, 61.2, 37, h = 1, lv = 55, pre = { 84138 }, n = "Red Bag Blues" }
W[84211] = { 1428, 53.1, 24.3, h = 1, lv = 58, pre = { 84146 }, n = "Poacher's Den" }
W[84212] = { 1452, 61.2, 37, h = 1, lv = 58, pre = { 84211 }, n = "Bookin' it Back" }
W[84332] = { 1423, 23, 73.5, h = 1, lv = 54, c = 2, pre = { 84414 }, n = "A Thane's Gratitude" }
W[84414] = { 1423, 23, 73.5, h = 1, lv = 54, c = 2, pre = { 84330 }, n = "Send Me On Me Way" }
W[86574] = { 1442, 48.6, 39.8, g = { 1 }, lv = 20, f = "A", n = "Stonetalon Supply Run" }
W[86615] = { 1425, 11.8, 46.8, g = { 1 }, lv = 40, f = "A", n = "Treaty Obligations" }
W[86792] = { 1447, 62.8, 21.6, g = { 1, 2 }, lv = 47, n = "Thinning Their Forces" }
W[86796] = { 1447, 65.8, 14.8, g = { 1 }, lv = 47, n = "Later, Satyr" }
W[86804] = { 1447, 41.6, 19.6, h = 1, lv = 47, pre = { 86799 }, n = "An Unlikely Source" }
W[86812] = { 1447, 41.6, 19.6, g = { 1 }, lv = 47, pre = { 86927 }, n = "Transmuted Tincture" }
W[86813] = { 1447, 41.6, 19.6, g = { 1 }, lv = 47, pre = { 86812 }, n = "Potential Panacea" }
W[86925] = { 1447, 57.7, 21, h = 1, lv = 47, pre = { 86804 }, n = "Toil and Trouble" }
W[86926] = { 1447, 57.7, 21, h = 1, lv = 47, pre = { 86925 }, n = "Felfire Burn, Cauldron Bubble" }
W[87295] = { 1419, 63.4, 16.8, g = { 1 }, lv = 46, n = "Deflective Surface" }
W[87318] = { 1437, 49.4, 11.4, h = 1, lv = 28, f = "A", n = "Hearts of the Lost" }
W[87760] = { 1439, 36.62, 45.59, g = { 1 }, lv = 15, f = "A", n = "Holy Diver" }
W[88757] = { 1437, 51.4, 9, h = 1, lv = 28, f = "A", pre = { 87318 }, n = "Accessories of the Lost" }
W[88758] = { 1437, 51.4, 9, h = 1, lv = 28, f = "A", pre = { 88757 }, n = "Sentiments of the Lost" }
W[89053] = { 1447, 50.4, 42.6, h = 1, lv = 47, f = "A", pre = { 89038 }, n = "Your Final Reward" }
W[90750] = { 2482, 15.6, 54.6, g = { 1 }, lv = 54, f = "A", n = "More Work?" }
W[90789] = { 1447, 29.2, 40.2, h = 1, lv = 60, c = 128, n = "Scalebeard" }
W[90854] = { 2482, 14, 54.8, h = 1, lv = 54, f = "H", n = "Leather for Inclement Weather" }
W[91548] = { 1454, 48.2, 45.6, g = { 1 }, lv = 44, f = "H", pre = { 91547 }, n = "Vek'zol" }
W[91696] = { 2482, 29, 58.4, g = { 1 }, lv = 54, pre = { 91698 }, n = "Open Season" }
W[91698] = { 2482, 29, 58.4, g = { 1 }, lv = 54, n = "Barkskin Breakout" }
W[91738] = { 1429, 24, 73, g = { 1 }, lv = 7, f = "A", pre = { 91736 }, n = "An Apple Treat" }
W[91753] = { 1429, 64.8, 70.6, g = { 1 }, lv = 5, f = "A", n = "An Enchanting Lesson" }
W[91860] = { 1421, 45.6, 41.8, h = 1, lv = 18, f = "H", r = 16, c = 2, pre = { 91859 }, n = "A Grim Fate" }
W[92015] = { 2482, 43.7, 36.2, g = { 1 }, lv = 54, f = "A", n = "Area Denial Skunks" }
W[92064] = { 2482, 25.2, 76, g = { 1 }, lv = 54, f = "A", pre = { 92702 }, n = "Tree Free" }
W[92094] = { 1452, 27.6, 44, h = 1, lv = 52, f = "A", n = "Rocket Gnomes" }
W[92101] = { 2482, 8.8, 46.4, h = 1, lv = 54, r = 170, sky = 1, pre = { 96550 }, n = "Lifted by Legacy" }
W[92102] = { 1441, 31.8, 24.4, h = 1, g = { 1 }, lv = 54, r = 170, sky = 1, pre = { 92101 }, n = "Praise" }
W[92433] = { 2482, 15.6, 50.2, g = { 1 }, lv = 54, f = "A", n = "Now We're Cooking" }
W[92754] = { 1443, 70.5, 70.4, h = 1, lv = 30, n = "A New Need for Shadow Protection" }
W[92818] = { 1443, 69.6, 78, h = 1, lv = 30, n = "Big, No, MASSIVE Iron Axes" }
W[92873] = { 2652, 35.6, 12, g = { 1 }, lv = 35, pre = { 92847 }, n = "Proof of Concept" }
W[92911] = { 1436, 51.6, 32.2, g = { 1 }, lv = 8, f = "A", pre = { 92910 }, n = "Harvesting the Harvesters" }
W[93030] = { 1420, 17.6, 67.4, g = { 1 }, lv = 50, f = "H", r = 16, c = 2, n = "The Knight of Mourning" }
W[93045] = { 1443, 36.2, 79.2, g = { 1 }, lv = 35, pre = { 93044 }, n = "Test Your Theory" }
W[93058] = { 2652, 20.8, 22.3, g = { 1 }, lv = 35, pre = { 93045 }, n = "Saving Our Own" }
W[93162] = { 1427, 66.3, 45.6, g = { 1, 2, 3, 4 }, lv = 40, n = "Head of the Obliterator" }
W[93383] = { 2482, 25.4, 74.4, g = { 1, 2 }, lv = 54, f = "A", pre = { 96559 }, n = "Contents Under Pressure" }
W[93510] = { 2482, 8.8, 46.4, h = 1, lv = 54, r = 85, sky = 1, pre = { 96550 }, n = "Wake Memories" }
W[93551] = { 1433, 30.4, 56.8, g = { 1 }, lv = 54, r = 85, sky = 1, pre = { 93510 }, n = "Praise" }
W[93567] = { 2482, 27.6, 50.8, g = { 1 }, lv = 56, pre = { 92102, 93551 }, n = "Ends Meet" }
W[93679] = { 1435, 26, 31.4, g = { 1 }, lv = 45, pre = { 93678 }, n = "Visions of Another" }
W[93684] = { 1435, 26, 31.4, h = 1, lv = 45, pre = { 93679 }, n = "The Found One" }
W[93685] = { 1419, 51.8, 35.4, h = 1, lv = 45, pre = { 93684 }, n = "To Serve Kum'isha" }
W[93830] = { 2482, 20.2, 78.2, g = { 1 }, lv = 54, n = "Water of Hyjal" }
W[93832] = { 2482, 21.4, 79, h = 1, lv = 54, n = "Shatter the Stonewatchers" }
W[93834] = { 2482, 21, 78.6, g = { 1 }, lv = 54, n = "Burrow Beetles" }
W[94497] = { 1437, 65.73, 76.43, g = { 1 }, lv = 20, f = "A", c = 64, pre = { 94495 }, n = "Call of Water" }
W[94499] = { 1437, 65.73, 76.43, g = { 1 }, lv = 20, f = "A", c = 64, pre = { 94497 }, n = "Call of Water" }
W[94500] = { 1437, 65.73, 76.43, g = { 1 }, lv = 20, f = "A", c = 64, pre = { 94499 }, n = "Call of Water" }
W[94502] = { 1432, 41.78, 18.9, h = 1, lv = 20, f = "A", c = 64, pre = { 94501 }, n = "Call of Water" }
W[94775] = { 1438, 55.4, 56.8, h = 1, lv = 10, f = "A", r = 1, c = 16, n = "Divine Grace" }
W[94777] = { 1453, 20.4, 50.4, h = 1, lv = 10, f = "A", r = 1, c = 16, n = "Divine Grace" }
W[94778] = { 1455, 23.6, 7, h = 1, lv = 10, f = "A", r = 1, c = 16, n = "Divine Grace" }
W[94817] = { 1455, 24.8, 9.4, h = 1, lv = 10, f = "A", r = 64, c = 16, n = "Confounding Flash" }
W[94818] = { 1455, 24.8, 9.4, h = 1, lv = 20, f = "A", r = 64, c = 16, n = "Contingency Plan" }
W[94822] = { 1429, 43.4, 65.6, h = 1, lv = 10, f = "A", r = 64, c = 16, n = "Confounding Flash" }
W[94823] = { 1438, 55.4, 56.8, h = 1, lv = 10, f = "A", r = 64, c = 16, n = "Confounding Flash" }
W[94858] = { 2548, 52.8, 42.4, g = { 2 }, lv = 36, f = "A", pre = { 94829 }, n = "All That's Left" }
W[95006] = { 1450, 41, 43.6, g = { 2, 3 }, lv = 54, pre = { 96209 }, n = "Stolen Power" }
W[95036] = { 1421, 43.2, 41, g = { 3 }, lv = 20, f = "H", r = 16, c = 2, pre = { 95034 }, n = "A Moon-Kissed Blade" }
W[95107] = { 2482, 21.4, 79, g = { 1, 2 }, lv = 54, n = "Deeproar Down" }
W[95108] = { 2482, 21.6, 79.2, g = { 1, 2, 3 }, lv = 54, n = "Mystic Mix" }
W[95140] = { 1421, 43.2, 41, g = { 2 }, lv = 20, f = "H", r = 16, c = 2, pre = { 95126 }, n = "Old Fire-Eye" }
W[95273] = { 2482, 20.2, 78.2, h = 1, g = { 1 }, lv = 54, n = "Water of Hyjal" }
W[95769] = { 2482, 13.6, 53, h = 1, lv = 54, f = "H", n = "Threading a Solution" }
W[95771] = { 1431, 4.4, 28.4, h = 1, lv = 6, f = "A", c = 2, n = "A Taste of Darkness" }
W[95818] = { 1455, 51.2, 42.4, h = 1, f = "A", pre = { 95817 }, n = "A Quick Craft" }
W[95821] = { 1454, 62.8, 44.6, h = 1, f = "H", pre = { 95820 }, n = "A Quick Craft" }
W[96067] = { 2548, 68.1, 48.7, g = { 1 }, lv = 36, pre = { 96063 }, n = "Rock 'em and Sock 'em" }
W[96126] = { 2548, 68.7, 12.6, g = { 1 }, lv = 38, f = "A", n = "An Ogre's Captive" }
W[96136] = { 1412, 33.4, 22.4, h = 1, lv = 30, f = "H", r = 0, sky = 1, c = 64, n = "Call of Air" }
W[96243] = { 1455, 47.2, 12.2, h = 1, lv = 4, f = "A", c = 64, n = "Call of Earth" }
W[96344] = { 2482, 71, 51.2, h = 1, lv = 60, pre = { 96351 }, n = "Friendly Advice" }
W[96351] = { 2482, 70.6, 51.2, h = 1, lv = 60, n = "Skill Issue" }
W[96366] = { 2482, 71, 51.2, h = 1, g = { 1 }, lv = 60, pre = { 96344 }, n = "Honorable Mentions" }
W[96404] = { 2482, 71, 51.2, h = 1, lv = 60, n = "A Useful Concoction" }
W[96414] = { 2482, 71, 51.2, h = 1, lv = 60, n = "Choice Ammunition" }
W[96415] = { 2482, 71, 51.2, h = 1, lv = 60, pre = { 96414 }, n = "Your Aim is Always True" }
W[96422] = { 2482, 71, 51.2, h = 1, lv = 60, n = "Dust to Dust" }
W[96438] = { 1453, 37.4, 32, h = 1, lv = 35, f = "A", c = 2, n = "Battle at the Mannoroc Coven" }
W[96449] = { 1437, 8, 58.4, g = { 1 }, lv = 35, f = "A", c = 2, n = "Aeonas's Secret Refuge" }
W[96558] = { 2482, 27.6, 50.8, h = 1, lv = 56, pre = { 93567 }, n = "Soldier's Solace" }
W[96561] = { 2482, 35.7, 45, h = 1, lv = 56, pre = { 96558 }, n = "Last Wishes" }
W[96603] = { 1416, 14.2, 60, g = { 1 }, lv = 48, f = "A", n = "Unstable Magic" }
W[96666] = { 2482, 21.6, 79.4, h = 1, lv = 54, n = "Burrow Bonding" }
W[96674] = { 2482, 15.8, 52.6, g = { 1 }, lv = 54, f = "A", n = "Ewe Wandered Off" }
W[96781] = { 1416, 85, 80.4, g = { 1 }, lv = 24, c = 8, n = "What's the Big Idea?" }
W[96782] = { 1416, 85, 80.4, g = { 1, 2 }, lv = 24, c = 8, pre = { 96781 }, n = "Covert Extraction" }
W[96783] = { 1416, 85, 80.4, h = 1, lv = 24, c = 8, n = "A Way In" }
W[96786] = { 1417, 26.8, 64.4, g = { 2 }, lv = 24, c = 8, n = "The Syndicate Sting" }
W[96799] = { 1419, 66, 19.4, g = { 1 }, lv = 45, f = "A", pre = { 96811 }, n = "A Heavy Responsibility" }
W[96800] = { 1416, 9.4, 62.6, g = { 1 }, lv = 30, f = "A", n = "Past Due" }
W[96811] = { 1419, 66.6, 31.4, g = { 1 }, lv = 45, f = "A", n = "Escaping the Shadows" }
W[96983] = { 2482, 49.3, 32.6, h = 1, lv = 56, pre = { 96959 }, n = "Yashiro's Windwalk" }
W[97000] = { 1458, 54.8, 38, h = 1, lv = 54, f = "H", n = "Grain of Memory" }
W[97029] = { 2521, 65.8, 74.4, g = { 1 }, f = "H", n = "Eluvi'ana" }
W[97119] = { 2482, 13, 52.8, g = { 1 }, lv = 54, f = "H", n = "Now We're Cooking" }
W[97168] = { 1455, 47.4, 13.6, h = 1, lv = 58, f = "A", c = 64, n = "Material Assistance" }
W[97175] = { 1420, 22, 44.6, h = 1, lv = 60, f = "H", r = 16, c = 2, pre = { 97174 }, n = "Due Sacrifice" }
W[97179] = { 1424, 60.4, 26, h = 1, g = { 1 }, lv = 60, f = "H", r = 16, c = 2, pre = { 97178 }, n = "Collection of Goods" }
W[97180] = { 1424, 60.4, 26, h = 1, lv = 60, f = "H", r = 16, c = 2, pre = { 97179 }, n = "Ott's Finest Work" }
W[97182] = { 1420, 22, 44.6, h = 1, g = { 1 }, lv = 60, f = "H", r = 16, c = 2, pre = { 97176, 97180 }, n = "An Offering of Vengeance" }
W[97184] = { 1420, 22, 44.6, h = 1, lv = 60, f = "H", r = 16, c = 2, pre = { 97183 }, n = "The Divination Scryer" }
W[97186] = { 1423, 22.2, 63.4, h = 1, n = "Manna-Enriched Horse Feed" }
W[97319] = { 1420, 83.2, 68.4, h = 1, lv = 55, f = "H", n = "A Cousin Abroad" }
W[97404] = { 1452, 58.2, 12.8, h = 1, lv = 55, f = "H", pre = { 97264, 97403 }, n = "Too Bad to Bear" }
W[97540] = { 1446, 41.2, 54.3, h = 1, lv = 40, n = "Oasis" }
W[97928] = { 1412, 46.2, 67.2, h = 1, lv = 4, f = "H", pre = { 96605 }, n = "Camping 101: Blacksmithing" }
W[97929] = { 1412, 46.2, 67.2, h = 1, lv = 4, f = "H", pre = { 96605 }, n = "Camping 101: Enchanting" }
W[97930] = { 1412, 46.2, 67.2, h = 1, lv = 4, f = "H", pre = { 96605 }, n = "Camping 101: Engineering" }
W[97937] = { 1412, 46.2, 67.2, h = 1, lv = 4, f = "H", pre = { 96605 }, n = "Camping 101: Tailoring" }
W[97939] = { 1438, 57.6, 56.6, h = 1, lv = 4, f = "A", pre = { 96606 }, n = "Camping 101: Blacksmithing" }
W[97940] = { 1438, 57.6, 56.6, h = 1, lv = 4, f = "A", pre = { 96606 }, n = "Camping 101: Enchanting" }
W[97941] = { 1438, 57.6, 56.6, h = 1, lv = 4, f = "A", pre = { 96606 }, n = "Camping 101: Engineering" }
W[97972] = { 2521, 41.6, 44.8, h = 1, lv = 4, f = "H", pre = { 96101 }, n = "Camping 101: Tailoring" }
W[98042] = { 1439, 38.54, 86.05, g = { 1 }, lv = 12, f = "A", n = "It's All Fun and Games Until..." }
W[98284] = { 2521, 41.6, 44.8, h = 1, lv = 4, f = "H", pre = { 96101 }, n = "Camping 101: Enchanting" }
W[98321] = { 1426, 45.3, 51.9, g = { 1 }, lv = 4, f = "A", n = "Flintfire's Shipment" }
W[98372] = { 1431, 23.6, 33.2, h = 1, n = "An Unfortunate End" }
W[98398] = { 1438, 38.2, 34.4, h = 1, lv = 6, f = "A", pre = { 98392 }, n = "The Oracle Tree" }
W[98447] = { 1431, 72.6, 47.6, h = 1, lv = 18, f = "A", pre = { 79362, 96137, 96138, 79363 }, n = "The Valor Family" }
W[98477] = { 1412, 33.4, 22.6, g = { 1 }, lv = 48, f = "H", n = "Unstable Magic" }
W[98517] = { 1456, 22.8, 19.4, h = 1, lv = 10, f = "H", r = 0, sky = 1, c = 64, n = "Call of Fire" }
W[99053] = { 1438, 44.6, 58.9, g = { 1 }, lv = 4, f = "A", n = "Escaping Ban'ethil" }
W[99159] = { 1426, 57.7, 44.9, g = { 1 }, lv = 5, f = "A", pre = { 99158 }, n = "Finding Warmth" }
W[99160] = { 1426, 57.7, 44.9, g = { 1 }, lv = 5, f = "A", pre = { 99159 }, n = "Rime's Wrath" }
W[99187] = { 1420, 17.6, 67.4, h = 1, g = { 1 }, lv = 50, f = "H", r = 16, c = 2, pre = { 93030 }, n = "The Reliquary of Tyr" }
W[99195] = { 1416, 11.6, 57.8, h = 1, lv = 50, f = "A", n = "Additional Runecloth" }
W[99198] = { 1412, 34.2, 22.4, h = 1, lv = 40, f = "H", n = "A Donation of Mageweave" }
W[99199] = { 1412, 34.2, 22.4, h = 1, lv = 50, f = "H", n = "A Donation of Runecloth" }
W[99201] = { 1411, 55.2, 75.4, h = 1, g = { 1 }, lv = 60, f = "H", r = 128, n = "Swift as the Wind" }
W[99202] = { 1412, 46.8, 61.8, h = 1, g = { 1 }, lv = 60, f = "H", r = 32, n = "Swift as the Wind" }
W[99203] = { 2521, 53.8, 81.2, g = { 1 }, lv = 60, f = "H", r = 0, sky = 1, n = "Swift as the Wind" }
W[99204] = { 1454, 69, 13.8, h = 1, g = { 1 }, lv = 60, f = "H", r = 2, n = "Swift as the Wind" }
W[99205] = { 1457, 38.4, 15.8, g = { 1 }, lv = 60, f = "A", r = 8, n = "Swift as the Wind" }
W[99206] = { 1429, 84.2, 65, h = 1, g = { 1 }, lv = 60, f = "A", r = 1, n = "Swift as the Wind" }
W[99207] = { 1426, 49.2, 48, h = 1, g = { 1 }, lv = 60, f = "A", r = 64, n = "Swift as the Wind" }
W[99208] = { 1420, 60, 52.4, h = 1, g = { 1 }, lv = 60, f = "H", r = 16, n = "Swift as the Wind" }
W[99209] = { 1426, 63.8, 50.2, h = 1, g = { 1 }, lv = 60, f = "A", r = 4, n = "Swift as the Wind" }
W[99435] = { 1453, 74, 90.4, g = { 1, 2 }, lv = 50, f = "A", n = "The Great Masquerade" }
