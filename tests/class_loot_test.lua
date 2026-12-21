-- Run with luajit tests/class_loot_test.lua
local stub = dofile("tests/wow_stub.lua")
local alt, base, cold = false, nil, true
OneForAll = {
    Who = { Active = function() return alt end },
    GEAR_LOC_SLOTS = { INVTYPE_HEAD = { 1 } }, GEAR_SLOT_NAME = { "Head" },
    GearValue = {
        SpecName = function() return "Protection" end,
        Base = function() return base end,
        Change = function(id)
            if id == 10 then return "up", 2.5 end
            return "down", 1
        end,
    },
}
function UnitFactionGroup() return "Alliance" end
function GetInventoryItemID(_, slot) if slot == 11 then return 1 end end
C_Item = {
    GetItemCount = function(id) return id == 2 and 1 or 0 end,
    GetItemInfoInstant = function(id) return id, nil, nil, "INVTYPE_HEAD" end,
    IsItemDataCachedByID = function(id) return id ~= 10 or not cold end,
}
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 101 end }
local ns = stub.load("SideQuestClasses", { "Loot.lua" })
local dungeon = {
    bosses = {
        { name = "First", loot = { { id = 1 }, { id = 10 } } },
        { name = "Second", loot = { { id = 1 }, { id = 1 } } },
        { name = "Other side", factionOnly = "Horde", loot = { { id = 3 } } },
    },
    trashLoot = { { id = 2 } },
    quests = {
        { name = "Finished", id = 101, rewards = { { id = 4 } } },
        { name = "Wrong class", class = "MAGE", rewards = { { id = 5 } } },
        { name = "Trial", side = "Alliance", alsoRewards = { { id = 6 } } },
    },
}
local slots = { { "finger1", "Ring 1" }, { "finger2", "Ring 2" }, { "head", "Head" } }
local list = { finger1 = { 7, 8, 1 }, finger2 = { 1, 2 }, head = { 9, 3, 4, 5, 6 } }
local function get(mine, spec)
    return ns.Targets(dungeon, slots, list, "PALADIN", spec or "Protection", mine)
end
local rows, pending = get(true)
assert(pending[10] and #rows == 3 and rows[1].id == 6 and rows[1].rank == 5 and rows[1].source == "Quest: Trial")
assert(rows[2].source == "First, Second" and rows[2].rank == 1 and rows[2].status == "Equipped")
assert(rows[3].status == "Owned" and rows[3].source == "Trash")
cold = false
rows = get(true)
assert(#rows == 4 and rows[1].id == 10 and not rows[1].rank and rows[1].status == "+2.5%")
rows = get(false)
assert(#rows == 4 and rows[1].id == 1 and not rows[1].status and rows[3].id == 4)
assert(#get(true, "Holy") == 3, "do not mix gear values across specs")
base = "Raid set"
assert(#get(true) == 3, "a saved set isn't worn gear")
base, alt = nil, true
assert(#get(true) == 3, "never use an alt's comparisons")
print("Dungeon loot: source merging, eligibility, ownership, caching and comparison isolation passed")
