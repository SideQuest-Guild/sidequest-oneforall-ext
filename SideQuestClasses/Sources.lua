local _, ns = ...

-- Where an item comes from and how to get there. OneForAll's API has no item sources, so this reads the
-- Gear Planner's index and set data, with Questie filling the gaps. Both are private and may change:
-- ns.Source fences the lookup, and an item it can't place just shows no source.
local ofa = OneForAll

local FACTION = { A = "Alliance", H = "Horde" }

-- OneForAll names the Dungeon Set 2 quests but not their IDs, and lists no source for Forever's Tier 1.
-- Set 2 quests come in blocks of 16, one per class and faction, plus two classes each side added later.
local SET2 = {
    ["An Earnest Proposition"] = 0, ["Just Compensation"] = 1,
    ["Anthion's Parting Words"] = 2, ["Saving the Best for Last"] = 3,
}
local SET2_CLASS = {
    Alliance = { DRUID = 0, HUNTER = 1, MAGE = 2, PALADIN = 3, PRIEST = 4, ROGUE = 5, WARLOCK = 6, WARRIOR = 7 },
    Horde = { DRUID = 8, HUNTER = 9, MAGE = 10, PRIEST = 11, ROGUE = 12, SHAMAN = 13, WARLOCK = 14, WARRIOR = 15 },
}
local function set2Quest(name, class, faction)
    local step = SET2[name]
    if not step then return end
    if faction == "Alliance" and class == "SHAMAN" then return 97447 + step end
    if faction == "Horde" and class == "PALADIN" then return 97411 + step end
    local offset = SET2_CLASS[faction] and SET2_CLASS[faction][class]
    return offset and 84147 + step * 16 + offset
end

-- Tier 1 quests from Loren Ravenlock in Mount Hyjal: one per slot for each group of three classes.
local TIER1_GROUP = {
    WARRIOR = 1, SHAMAN = 1, WARLOCK = 1, HUNTER = 2, MAGE = 2, DRUID = 2, PALADIN = 3, ROGUE = 3, PRIEST = 3,
}
local TIER1 = {
    Head = { "The Eyes of the Spire", 98969, 98970, 98974 },
    Shoulder = { "The Weight of the World", 98981, 99004, 98979 },
    Chest = { "Heart of Flesh, Heart of Stone", 99019, 99020, 99025 },
    Hands = { "Blood Pact", 99015, 99008, 99010 },
    Legs = { "A Kingly Tribute", 99027, 99033, 99030 },
    Feet = { "The Path of Frost", 99036, 99042, 99039 },
}

-- Questie ---------------------------------------------------------------------------
local function questieDB()
    if not (QuestieLoader and Questie and Questie.started) then return end
    local db = QuestieLoader:ImportModule("QuestieDB")
    return db.QueryItemSingle and db.QueryQuestSingle and db.QueryNPCSingle and db
end

local QUERY = { quest = "QueryQuestSingle", npc = "QueryNPCSingle", item = "QueryItemSingle" }
local function questieJourney(kind, id)
    local db = id and questieDB()
    if not (db and db[QUERY[kind]](id, "name")) then return end
    local journey = QuestieLoader:ImportModule("QuestieJourney")
    local quests = journey.private and journey.private.quests
    return journey.OpenTab and quests and quests.Open and journey, quests
end

local function openQuestie(kind, id)
    local journey, quests = questieJourney(kind, id)
    -- OpenTab says why itself when it can't open, such as in combat.
    if journey.OpenTab("quests") then quests.Open(kind, id) end
end

local function zoneName(area) return area and C_Map.GetAreaInfo(area) end

-- "Deliana, Ironforge (43.6, 52.7)"
local function npcPlace(db, id)
    local name = db.QueryNPCSingle(id, "name")
    if not name then return end
    local zone, x, y
    for area, points in pairs(db.QueryNPCSingle(id, "spawns") or {}) do
        local p = points[1]
        -- Questie marks a spawn inside a dungeon as -1, -1.
        if not zone then zone, x, y = zoneName(area), p and p[1] or -1, p and p[2] or -1 end
    end
    zone = zone or zoneName(db.QueryNPCSingle(id, "zoneID"))
    if not zone then return name, name end
    return x and x >= 0 and ("%s, %s (%.1f, %.1f)"):format(name, zone, x, y) or (name .. ", " .. zone), name, zone
end

-- Sources ---------------------------------------------------------------------------
-- A source is { text, zone?, place?, note? } plus where a click goes: quest / npc / item for Questie,
-- dungeon + boss, recipe, or spot (a map position) for OneForAll.
function ns.QuestSource(id, name, dungeon, giver, zone)
    local s = { text = "Quest: " .. name, quest = id, dungeon = dungeon }
    local start = id and ofa.QuestStart and ofa.QuestStart(id)
    if start and start.mapID and start.x then
        s.spot = start
        local info = C_Map.GetMapInfo(start.mapID)
        s.zone = info and info.name
        s.place = ("%s (%.1f, %.1f)"):format(start.label or start.name or s.zone or name, start.x, start.y)
    end
    local db = not s.place and id and questieDB()
    local starts = db and db.QueryQuestSingle(id, "startedBy")
    local npc = starts and starts[1] and starts[1][1]
    if npc then
        local where, _, area = npcPlace(db, npc)
        s.place, s.zone = where, area
    end
    if not s.place and giver then s.place, s.zone = giver .. ", " .. zone, zone end
    return s
end

function ns.DropSource(dungeon, boss, text)
    return { text = text, dungeon = dungeon, boss = boss, place = dungeon.name }
end

local function recipe(id, prof)
    for name, list in pairs(ofa.PROFESSION_RECIPES or {}) do
        if not prof or name == prof then
            for _, r in ipairs(list) do if r.i == id then return name, r.s, r.req or r.y end end
        end
    end
end

local function craftSource(prof, spell, skill)
    return { text = "Crafted: " .. prof .. (skill and (" " .. skill) or ""), prof = prof, spell = spell }
end

local RANK = { [4] = "Friendly", [5] = "Honored", [6] = "Revered", [7] = "Exalted" }
local reps
local function repSource(id)
    if not reps then
        reps = {}
        local factions = { unpack(ofa.ARMORY_REPUTATION or {}) }
        if ofa.Reals and ofa.Reals.Faction then factions[#factions + 1] = ofa.Reals.Faction() end
        -- Both sides of a battleground sell some of the same items: the player's own side wins.
        local mine = UnitFactionGroup("player")
        local function learn(item, f, it)
            if not reps[item] or FACTION[f.side] == mine then reps[item] = { f, it } end
        end
        for _, f in ipairs(factions) do
            for _, it in ipairs(f.i or {}) do
                learn(it[1], f, it)
                for _, other in ipairs(it[9] or {}) do learn(other, f, it) end
            end
        end
    end
    local hit = reps[id]
    if not hit then return end
    local f, it = hit[1], hit[2]
    -- The Undermine trader's items hold a price in Reals where factions hold a rank.
    local need = f.reals and ((it[6] or 0) > 0 and it[6] .. " Reals") or not f.reals and RANK[it[6]]
    local s = { text = f.n .. (need and (" (" .. need .. ")") or "") }
    if FACTION[f.side] and FACTION[f.side] ~= UnitFactionGroup("player") then s.note = FACTION[f.side] .. " only" end
    local wanted = it[8] and it[8][1]
    for _, v in ipairs(f.v or {}) do
        if v[1] == wanted or not wanted then
            s.npc, s.zone = v[1], v[6]
            s.place = v[6] and ("%s, %s (%.1f, %.1f)"):format(v[2], v[6], v[4], v[5]) or v[2]
            if v[3] then s.spot = { mapID = v[3], x = v[4], y = v[5], label = v[2], name = v[2] } end
            break
        end
    end
    return s
end

local sets
local function setSource(id)
    if not sets then
        sets = {}
        for _, set in ipairs(ofa.ARMORY_SETS or {}) do
            for _, it in ipairs(set.i or {}) do sets[it[1]] = sets[it[1]] or { set, it } end
        end
    end
    local hit = sets[id]
    if not hit then return end
    local set, it = hit[1], hit[2]
    local class = set.cls and set.cls[1]
    if set.sub == "Forever Tier 1" then
        local quest = TIER1[it[3]]
        return quest and TIER1_GROUP[class] and ns.QuestSource(quest[TIER1_GROUP[class] + 1], quest[1], nil,
            "Loren Ravenlock", "Mount Hyjal")
    end
    local src = type(it[6]) == "table" and it[6][1]
    if not src then return end
    local quest = src:match("^Quest: (.+)$")
    if quest then
        local faction = UnitFactionGroup("player")
        local giver, zone = "Deliana", "Ironforge"
        if faction == "Horde" then giver, zone = "Mokvar", "Orgrimmar" end
        if quest == "Anthion's Parting Words" then giver, zone = "Anthion Harmon", "Eastern Plaguelands" end
        if not SET2[quest] then giver = nil end
        return ns.QuestSource(set2Quest(quest, class, faction), quest, nil, giver, zone)
    end
    local prof = src:match("^Crafted: (.+)$")
    if prof then
        local _, spell, skill = recipe(id, prof)
        return craftSource(prof, spell, skill)
    end
    return { text = src }
end

-- Items OneForAll can't place, from Questie: quest rewards, vendors, then named drops.
local function questieSource(id)
    local db = questieDB()
    if not db then return end
    local quests = db.QueryItemSingle(id, "questRewards")
    local name = quests and quests[1] and db.QueryQuestSingle(quests[1], "name")
    if name then return ns.QuestSource(quests[1], name) end
    for _, field in ipairs({ "vendors", "npcDrops" }) do
        local npcs = db.QueryItemSingle(id, field)
        if npcs and #npcs > 3 and field == "npcDrops" then return { text = "World drop", item = id } end
        if npcs and npcs[1] then
            local place, who, zone = npcPlace(db, npcs[1])
            if place then
                return { text = (field == "vendors" and "Sold by " or "Drops from ") .. who, place = place, zone = zone,
                    npc = npcs[1] }
            end
        end
    end
end

local function find(id)
    local e = ofa.GearIndex and select(2, ofa.GearIndex())[id]
    if e then
        if e.qid then
            local info = ofa.QuestInfo and ofa.QuestInfo(e.qid)
            return ns.QuestSource(e.qid, info and info.name or e.src:gsub("^Quest: ", ""), e.dq and e.d or nil)
        elseif e.d then return ns.DropSource(e.d, e.boss, e.src)
        elseif e.prof then return craftSource(recipe(id, e.prof))
        elseif e.world then return { text = "World drop or auction house", item = id }
        elseif e.rep then return repSource(id) or { text = e.src } end
    end
    return setSource(id) or repSource(id) or questieSource(id) or (e and { text = e.src })
end

local cache, cachedWith = {}, nil
function ns.Source(id)
    -- Questie finishes loading after login; look again once it can fill the gaps.
    local ready = questieDB() ~= nil
    if ready ~= cachedWith then cache, cachedWith = {}, ready end
    if cache[id] == nil then
        local ok, s = pcall(find, id)
        cache[id] = ok and s or false
    end
    return cache[id] or nil
end

-- What a click does: the function and its hint, or nil when there's nowhere to go.
function ns.SourceAction(s)
    for _, kind in ipairs({ "quest", "npc" }) do
        if questieJourney(kind, s[kind]) then
            return function() openQuestie(kind, s[kind]) end, "Click to open in Questie."
        end
    end
    local ui = ofa.UI or {}
    if s.dungeon and ofa.OpenPanel then
        return function()
            ofa:OpenPanel("dungeons")
            -- OneForAll adds OpenDungeon when its page is first built, so it may only exist now.
            if not ui.OpenDungeon then return end
            if s.quest then ui.OpenDungeon(s.dungeon, nil, "quests", s.quest) else ui.OpenDungeon(s.dungeon, s.boss) end
        end, "Click to open in Dungeons & Raids."
    elseif s.prof and s.spell and ofa.OpenPanel then
        return function()
            ofa:OpenPanel("professions")
            if ui.EnsurePanel then ui.EnsurePanel("professions") end
            if ofa.ShowRecipeInProfessions then ofa.ShowRecipeInProfessions(s.prof, s.spell) end
        end, "Click to open the recipe."
    elseif s.spot and ofa.ShowOnMap then
        return function() ofa:ShowOnMap(s.spot) end, "Click to show on the map."
    elseif questieJourney("item", s.item) then
        return function() openQuestie("item", s.item) end, "Click to see what drops it in Questie."
    end
end
