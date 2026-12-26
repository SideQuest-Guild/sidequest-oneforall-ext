-- Run with luajit tests/alerts_test.lua
local stub = dofile("tests/wow_stub.lua")
local spec, owned, worn, notices, sounds, timers = "Protection", {}, {}, {}, 0, {}
local ranks = {
    preraid = {
        [1] = { { class = "MAGE", spec = "Fire", slot = "head", rank = 1 }, { class = "PALADIN", spec = "Protection", slot = "head", rank = 1 } },
        [2] = { { class = "PALADIN", spec = "Protection", slot = "head", rank = 2 } },
        [3] = { { class = "MAGE", spec = "Fire", slot = "head", rank = 1 } },
        [4] = { { class = "PALADIN", spec = "Protection", slot = "finger2", rank = 1 } },
        [5] = { { class = "PALADIN", spec = "Holy", slot = "trinket1", rank = 1 } },
    },
    t1 = {
        [4] = { { class = "PALADIN", spec = "Protection", slot = "finger1", rank = 3 } },
        [90] = { { class = "PALADIN", spec = "Protection", slot = "finger1", rank = 1 } },
        [91] = { { class = "PALADIN", spec = "Protection", slot = "finger2", rank = 2 } },
    },
}
OneForAll_API = {
    GetBisRank = function(id, list) return ranks[list][id] or {} end,
    GetBisSpecs = function() return { "Holy", "Protection" } end,
}
function UnitClass() return "Paladin", "PALADIN" end
function GetInventoryItemID(_, slot) return worn[slot] end
C_Item = { GetItemCount = function(id, bank) assert(bank); return owned[id] or 0 end }
C_Timer.After = function(_, fn) timers[#timers + 1] = fn end
SlashCmdList = {}
GameFontNormal = { GetFont = function() return "font.ttf", 12, "" end }
-- Blizzard's raid warning frame stays untouched: it may be missing, and addon writes to it break later warnings.
RaidWarningFrame = setmetatable({}, { __index = function() error("don't touch RaidWarningFrame") end })
local create, banners = CreateFrame, 0
function CreateFrame(kind, ...)
    local f = create(kind, ...)
    if kind == "MessageFrame" then
        banners = banners + 1
        f.AddMessage = function(self, text)
            assert(self.font[1] == "font.ttf" and self.font[2] == 30)
            notices[#notices + 1] = text
        end
    end
    return f
end
function PlaySound(id, channel) assert(id == 8959 and channel == "Master"); sounds = sounds + 1 end
print = function() end
local loot, rolls = {}, {}
function GetNumLootItems() return #loot end
function GetLootSlotLink(i) return loot[i] or nil end
function GetLootRollItemLink(id) return rolls[id] end
local function link(id) return ("|cffa335ee|Hitem:%d::::|h[Item %d]|h|r"):format(id, id) end
local ns = stub.load("SideQuestClasses", { "Alerts.lua" })
ns.PlayerSpec = function() return spec end
local function alerted(event, arg, wait)
    notices = {}
    stub.time = stub.time + (wait or 1000)
    stub.fire(event, arg)
    return #notices
end

-- A roll and the loot window for the same drop: one alert.
rolls[7] = link(1)
assert(alerted("START_LOOT_ROLL", 7) == 1 and sounds == 1)
assert(notices[1]:find("Item 1", 1, true) and notices[1]:find("Protection, Head", 1, true))
loot = { false, link(1) } -- coins have no link
assert(alerted("LOOT_READY", nil, 5) == 0 and alerted("LOOT_OPENED", nil, 5) == 0, "one drop, one alert")
assert(alerted("LOOT_OPENED") == 1, "a later drop alerts again")
assert(alerted("CHAT_MSG_RAID_WARNING", "Roll on " .. link(2) .. link(1) .. " now") == 1, "every link in a raid warning")

-- A roll whose link isn't there yet.
assert(alerted("START_LOOT_ROLL", 8) == 0 and #timers == 1)
rolls[8] = link(1); timers[1]()
assert(#notices == 1)

-- Not yours, not the best, or already yours: silence.
loot = { link(2), link(3), link(5), link(99) }
assert(alerted("LOOT_OPENED") == 0, "second best, another class, another spec, unlisted")
loot, owned[1] = { link(1) }, 1
assert(alerted("LOOT_OPENED") == 0, "already in your bags or bank")
owned[1] = nil

-- Raid gear that beats it in every matching slot.
loot, worn[11] = { link(4) }, 90
assert(alerted("LOOT_OPENED") == 1, "the other ring slot can still use it")
worn[12] = 91
assert(alerted("LOOT_OPENED") == 0, "both rings already beat it")

-- Custom weights hide the spec: count all of the class's lists and say which.
spec, loot = "Custom", { link(5) }
assert(alerted("LOOT_OPENED") == 1 and notices[1]:find("Holy, Trinket", 1, true))
spec = "Protection"

-- Secret chat text can't be read.
issecretvalue = function() return true end
assert(alerted("CHAT_MSG_RAID_WARNING", link(1)) == 0)
issecretvalue = nil

-- The switch: silent for rolls, loot and raid warnings, and saved.
local shown = 0
ns.AlertsChanged = function() shown = shown + 1 end
SlashCmdList.SIDEQUESTBIS(" OFF ")
loot = { link(1) }
assert(SideQuestClassesDB.quiet and shown == 1)
assert(alerted("LOOT_OPENED") == 0 and alerted("START_LOOT_ROLL", 7) == 0 and alerted("CHAT_MSG_RAID_WARNING", link(1)) == 0)
SlashCmdList.SIDEQUESTBIS("")
assert(not ns.AlertsOn(), "asking for the status must not switch it back on")
SlashCmdList.SIDEQUESTBIS("on")
assert(ns.AlertsOn() and alerted("LOOT_OPENED") == 1)
notices = {}; SlashCmdList.SIDEQUESTBIS("test"); assert(#notices == 1 and banners == 1)
io.write("BiS alerts: rolls, loot, raid warnings, repeats, ownership, outgrown gear, specs and the switch passed\n")
