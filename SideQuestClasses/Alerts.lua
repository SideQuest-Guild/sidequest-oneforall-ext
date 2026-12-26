local _, ns = ...

-- A loud alert when your pre-raid best in slot drops: in a loot window, on a group roll, or linked in a raid
-- warning (how a master looter shows it). Only you see and hear it. Nothing is said in chat for others.
local api = OneForAll_API
if not (api and api.GetBisRank and api.GetBisSpecs) then return end

local REPEAT = 300 -- seconds: the roll, the loot window and the raid warning for one drop are one alert
local SLOT = {
    head = { "Head", 1 }, neck = { "Neck", 2 }, shoulder = { "Shoulders", 3 }, back = { "Back", 15 },
    chest = { "Chest", 5 }, wrist = { "Wrists", 9 }, hands = { "Hands", 10 }, waist = { "Waist", 6 },
    legs = { "Legs", 7 }, feet = { "Feet", 8 }, finger = { "Ring", 11, 12 }, trinket = { "Trinket", 13, 14 },
    weapon = { "Weapon", 16 }, offhand = { "Off hand", 17 }, ranged = { "Ranged", 18 },
}
local seen = {}

local function plain(v)
    if issecretvalue and issecretvalue(v) then return end
    return type(v) == "string" and v or nil
end

function ns.AlertsOn() return not (SideQuestClassesDB and SideQuestClassesDB.quiet) end
function ns.SetAlerts(on)
    SideQuestClassesDB = SideQuestClassesDB or {}
    SideQuestClassesDB.quiet = not on or nil
    if ns.AlertsChanged then ns.AlertsChanged() end
end

-- The lists that are yours. With custom or Pawn weights OneForAll reports no real spec, so all your class's count.
local function specs(class)
    local mine, all = {}, {}
    local spec = ns.PlayerSpec()
    for _, name in ipairs(api.GetBisSpecs(class) or {}) do
        all[name] = true
        if name == spec or (spec == "Feral Combat" and name:find("^Feral")) then mine[name] = true end
    end
    return next(mine) and mine or all
end

local function bestRank(id, list, class, spec, slot)
    for _, e in ipairs(api.GetBisRank(id, list)) do -- best rank first
        if e.class == class and e.spec == spec and e.slot:gsub("%d", "") == slot then return e.rank end
    end
    return math.huge
end

-- Raid gear in that slot already beats it, by OneForAll's Tier 1 list.
local function outgrown(id, class, spec, slot)
    local rank = bestRank(id, "t1", class, spec, slot)
    for i = 2, #SLOT[slot] do
        local worn = GetInventoryItemID("player", SLOT[slot][i])
        if not worn or bestRank(worn, "t1", class, spec, slot) >= rank then return false end
    end
    return true
end

local function preRaidBis(id)
    if C_Item.GetItemCount(id, true) > 0 then return end
    local class = select(2, UnitClass("player"))
    local mine = specs(class)
    for _, e in ipairs(api.GetBisRank(id, "preraid")) do
        if e.rank > 1 then return end
        local slot = e.slot:gsub("%d", "")
        if e.class == class and mine[e.spec] and SLOT[slot] and not outgrown(id, class, e.spec, slot) then
            return SLOT[slot][1], e.spec
        end
    end
end

-- Our own frame, not Blizzard's RaidWarningFrame: the client may not have loaded that, and writing to it from
-- an addon can make real raid warnings fail later.
local banner
local function show(text)
    if not banner then
        banner = CreateFrame("MessageFrame", nil, UIParent)
        banner:SetPoint("TOP", 0, -170)
        banner:SetSize(1000, 120)
        banner:SetFrameStrata("HIGH")
        banner:SetFont(GameFontNormal:GetFont(), 30, "OUTLINE")
        banner:SetJustifyH("CENTER")
        banner:SetInsertMode("TOP")
        banner:SetFading(true)
        banner:SetTimeVisible(6)
        banner:SetFadeDuration(1.5)
    end
    banner:AddMessage(text, 1, 0.82, 0)
end

local function shout(link, slot, spec)
    local text = ("BiS DROP: %s (%s, %s)"):format(link, spec, slot)
    show(text)
    PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    if FlashClientIcon then FlashClientIcon() end
    print(text .. "  /sqbis off stops these alerts.")
end

local function check(link)
    link = plain(link)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id or (seen[id] and GetTime() - seen[id] < REPEAT) then return end
    local slot, spec = preRaidBis(id)
    if not slot then return end
    seen[id] = GetTime()
    shout(link, slot, spec)
end

local events = CreateFrame("Frame")
-- Auto loot can empty the window before LOOT_OPENED, and links can be missing at LOOT_READY, so read it at both.
for _, event in ipairs({ "START_LOOT_ROLL", "LOOT_READY", "LOOT_OPENED", "CHAT_MSG_RAID_WARNING" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg)
    if not ns.AlertsOn() then return end
    if event == "START_LOOT_ROLL" then
        local link = GetLootRollItemLink(arg)
        if link then check(link) else C_Timer.After(0.5, function() check(GetLootRollItemLink(arg)) end) end
    elseif event == "CHAT_MSG_RAID_WARNING" then
        for link in (plain(arg) or ""):gmatch("|c[^|]*|Hitem:[^|]*|h[^|]*|h|r") do check(link) end
    else
        for i = 1, GetNumLootItems() do check(GetLootSlotLink(i)) end
    end
end)

SLASH_SIDEQUESTBIS1 = "/sqbis"
SlashCmdList.SIDEQUESTBIS = function(msg)
    msg = msg:lower():match("^%s*(.-)%s*$")
    if msg == "test" then
        shout("|cffa335ee[Test Item]|r", "Head", ns.PlayerSpec() or "your spec")
        return
    end
    if msg == "on" or msg == "off" then ns.SetAlerts(msg == "on") end
    print("BiS drop alerts are " .. (ns.AlertsOn() and "on" or "off") .. ". Use /sqbis on, /sqbis off or /sqbis test.")
end
