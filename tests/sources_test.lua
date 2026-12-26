-- Run with luajit tests/sources_test.lua
local stub = dofile("tests/wow_stub.lua")
local faction, opened = "Alliance", {}
function UnitFactionGroup() return faction end
C_Map = {
    GetMapInfo = function(id) return id == 1455 and { name = "Ironforge" } or nil end,
    GetAreaInfo = function(id) return ({ [616] = "Mount Hyjal", [17] = "The Barrens" })[id] end,
}
local ubrs = { name = "Upper Blackrock Spire" }
local byID = {
    [1] = { id = 1, src = "UBRS - The Beast", d = ubrs, boss = "The Beast" },
    [2] = { id = 2, src = "Quest: Blood of the Dragon", d = ubrs, dq = true, qid = 500 },
    [3] = { id = 3, src = "Tailoring 290", prof = "Tailoring" },
    [4] = { id = 4, src = "World drop", world = true },
    [5] = { id = 5, src = "Undermine Trader", rep = true },
    [6] = { id = 6, src = "Quest: Saving the Best for Last" },
}
local function set(sub, class, id, slot, src) return { sub = sub, cls = { class }, i = { { id, "x", slot, 4, 0, { src } } } } end
OneForAll = {
    GearIndex = function() return {}, byID end,
    QuestInfo = function(id) return id == 500 and { name = "Blood of the Dragon" } or nil end,
    QuestStart = function(id) if id == 500 then return { mapID = 1455, x = 43.6, y = 52.7, label = "Deliana - Ironforge" } end end,
    PROFESSION_RECIPES = { Tailoring = { { i = 3, s = 23663, req = 290 } } },
    Reals = { Faction = function()
        return { n = "Undermine Trader", reals = true, v = { { 90, "Pix Xizzix", 1434, 28.5, 75.9, "Stranglethorn Vale" } },
            i = { { 5, "x", "Trinket", 3, 0, 5, "gear", { 90 } } } }
    end },
    ARMORY_REPUTATION = {
        { n = "Frostwolf Clan", side = "H", v = { { 91, "Grunnda", 1459, 1, 2, "Alterac Valley" }, { 92, "Jekyll", 1416, 62.8, 59.3, "Alterac Mountains" } },
            i = { { 7, "x", "Back", 3, 0, 7, "gear", { 92 }, { 8 } }, { 12, "x", "Off hand", 3, 0, 7, "gear", { 92 } } } },
        { n = "Stormpike Guard", side = "A", v = { { 95, "Gaelden", 1459, 44.3, 18.2, "Alterac Valley" } },
            i = { { 12, "x", "Off hand", 3, 0, 7, "gear", { 95 } } } },
    },
    ARMORY_SETS = {
        set("Dungeon Set 2", "MAGE", 6, "Head", "Quest: Saving the Best for Last"),
        set("Dungeon Set 2", "SHAMAN", 61, "Head", "Quest: Saving the Best for Last"),
        set("Dungeon Set 2", "PALADIN", 62, "Head", "Quest: An Earnest Proposition"),
        set("Forever Tier 1", "MAGE", 9, "Head"),
        set("Forever Tier 1", "PRIEST", 10, "Legs"),
        set("PvP", "MAGE", 11, "Head", "PvP: Rank 12-13 (epic)"),
    },
    UI = {},
    -- As in OneForAll: OpenDungeon only exists once its page was built.
    OpenPanel = function(self, key)
        if key == "dungeons" then self.UI.OpenDungeon = function(...) opened = { "dungeon", ... } end end
    end,
    ShowRecipeInProfessions = function(...) opened = { "recipe", ... } end,
    ShowOnMap = function(_, spot) opened = { "map", spot } end,
}
local ns = stub.load("SideQuestClasses", { "Sources.lua" })
local function click(id) opened = {}; local go = ns.SourceAction(ns.Source(id)); if go then go() end; return opened end

-- Without Questie: OneForAll's own pages and map.
assert(ns.Source(1).text == "UBRS - The Beast" and click(1)[2] == ubrs and opened[3] == "The Beast")
local s = ns.Source(2)
assert(s.text == "Quest: Blood of the Dragon" and s.zone == "Ironforge" and s.place == "Deliana - Ironforge (43.6, 52.7)")
assert(click(2)[4] == "quests" and opened[5] == 500, "a dungeon quest opens in the dungeon's quest list")
assert(ns.Source(3).text == "Crafted: Tailoring 290" and click(3)[1] == "recipe" and opened[3] == 23663)
assert(ns.Source(4).text == "World drop or auction house" and not click(4)[1], "nowhere to go without Questie")
assert(ns.Source(5).text == "Undermine Trader (5 Reals)", "a price in Reals isn't a reputation rank")
s = ns.Source(8)
assert(s.text == "Frostwolf Clan (Exalted)" and s.note == "Horde only" and s.zone == "Alterac Mountains", "a variant uses its own vendor")
assert(ns.Source(12).text == "Stormpike Guard (Exalted)" and not ns.Source(12).note, "both sides sell it: show yours")
assert(click(8)[1] == "map" and opened[2].x == 62.8)
assert(ns.Source(11).text == "PvP: Rank 12-13 (epic)" and not ns.Source(99), "an unknown item has no source")

-- Set quests: one per class and faction.
assert(ns.Source(6).quest == 84197 and ns.Source(61).quest == 97450 and ns.Source(62).quest == 84150)
assert(ns.Source(9).quest == 98970 and ns.Source(10).quest == 99030 and ns.Source(10).text == "Quest: A Kingly Tribute")

assert(ns.Source(6).place == "Deliana, Ironforge" and ns.Source(9).zone == "Mount Hyjal", "set quests name their giver")

-- With Questie: quests and vendors open there, and it fills the gaps.
local names = { quest = { [500] = "Blood of the Dragon", [84197] = "Saving the Best for Last", [84205] = "Saving the Best for Last", [7] = "Rare Reward" },
    npc = { [92] = "Jekyll", [93] = "Kelm Hargunth", [94] = "Trash", [230319] = "Deliana" }, item = { [4] = "Belt", [21] = "Ring" } }
local data = {
    item = { [20] = { vendors = { 93 } }, [21] = { npcDrops = { 1, 2, 3, 4 } }, [22] = { questRewards = { 7 } }, [23] = { npcDrops = { 94 } } },
    npc = { [93] = { spawns = { [17] = { { 46.5, 8.4 } } } }, [94] = { spawns = { [616] = { { -1, -1 } } } } },
    quest = { [7] = { startedBy = { { 93 } } } },
}
local function query(kind)
    return function(id, field)
        if field == "name" then return names[kind][id] end
        return data[kind] and data[kind][id] and data[kind][id][field]
    end
end
local combat = false
local modules = {
    QuestieDB = { QueryItemSingle = query("item"), QueryQuestSingle = query("quest"), QueryNPCSingle = query("npc") },
    QuestieJourney = { OpenTab = function() return not combat end,
        private = { quests = { Open = function(kind, id) opened = { "questie", kind, id } end } } },
}
QuestieLoader = { ImportModule = function(_, name) return modules[name] end }
Questie = { started = false }
assert(not ns.Source(20), "Questie is still loading")
Questie.started = true
s = ns.Source(20)
assert(s.text == "Sold by Kelm Hargunth" and s.place == "Kelm Hargunth, The Barrens (46.5, 8.4)")
assert(ns.Source(21).text == "World drop" and click(21)[2] == "item")
assert(ns.Source(22).text == "Quest: Rare Reward" and ns.Source(22).zone == "The Barrens")
assert(ns.Source(23).place == "Trash, Mount Hyjal", "no coordinates inside a dungeon")
assert(click(2)[1] == "questie" and opened[2] == "quest" and opened[3] == 500)
assert(click(6)[3] == 84197 and click(8)[2] == "npc" and opened[3] == 92 and click(1)[1] == "dungeon")
combat = true
assert(not click(2)[1], "Questie can't open in combat")
faction = "Horde"
Questie.started = false; ns.Source(6); Questie.started = true
assert(ns.Source(6).quest == 84205)

-- A OneForAll update that changes its data must not break the list.
OneForAll.GearIndex = function() error("changed") end
assert(ns.Source(13) == nil)
print("Item sources: dungeons, quests, recipes, vendors, set quests, Questie links and fallbacks passed")
