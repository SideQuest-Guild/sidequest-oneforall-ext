local _, ns = ...

-- API v1 exposes rankings and OpenDungeon, but not loot tables or player values.
-- Keep the optional, version-dependent reads here. Never retarget the Gear Planner.
local ofa = OneForAll
function ns.Dungeons()
    return ofa and ofa.DUNGEONS or {}
end

local function playerValues()
    if not ofa or (ofa.Who and ofa.Who.Active and ofa.Who.Active()) then return end
    local gv = ofa.GearValue
    if gv and gv.SpecName then return gv end
end

function ns.PlayerSpec()
    local gv = playerValues()
    local name = gv and gv.SpecName()
    if name == "Feral (Bear)" then return "Feral Tank" end
    if name == "Feral (Cat)" then return "Feral DPS" end
    return name
end

local function eligible(q, class, faction, mine)
    if q.notInForever or (q.side and q.side ~= "Both" and q.side ~= "Neutral" and q.side ~= faction) then return false end
    if q.classes then
        local match = false
        for _, token in ipairs(q.classes) do if token == class then match = true; break end end
        if not match then return false end
    elseif q.class and q.class ~= class then return false end
    if mine then
        if q.races then
            local _, _, race = UnitRace("player")
            if race and math.floor(q.races / 2 ^ (race - 1)) % 2 == 0 then return false end
        end
        if q.id and not q.repeatable and C_QuestLog.IsQuestFlaggedCompleted(q.id) then return false end
        if q.profession and ofa.QuestProfOK and not ofa.QuestProfOK(q) then return false end
    end
    return true
end

local function priority(a, b)
    if a.owned ~= b.owned then return not a.owned end
    if a.upgrade ~= b.upgrade then return a.upgrade end
    if a.rank ~= b.rank then return (a.rank or math.huge) < (b.rank or math.huge) end
    if a.gain ~= b.gain then return a.gain > b.gain end
    if a.source ~= b.source then return a.source < b.source end
    return a.id < b.id
end

function ns.Targets(dungeon, slots, list, class, spec, mine)
    local faction = UnitFactionGroup("player")
    local values = mine and playerValues()
    if values and (not values.Change or not ofa.GEAR_LOC_SLOTS or not ofa.GEAR_SLOT_NAME
        or (values.Base and values.Base()) or ns.PlayerSpec() ~= spec) then values = nil end
    local worn, byID, rows, pending = {}, {}, {}, {}
    if mine then
        for slot = 1, 18 do
            local id = GetInventoryItemID("player", slot)
            if id then worn[id] = true end
        end
    end
    -- Keep the original rank across all sources. A ring may be ranked for both fingers.
    for _, slot in ipairs(slots) do
        for rank, id in ipairs(list[slot[1]] or {}) do
            local row = byID[id]
            if not row or rank < row.rank then byID[id] = { id = id, slot = slot[2], rank = rank } end
        end
    end
    local function add(items, source, from)
        for _, item in ipairs(items or {}) do
            local id = item.id
            if id then
                local row = byID[id]
                if row and row.source then
                    if not row.sources[source] then
                        row.source = row.source .. ", " .. source
                        row.sources[source] = true
                    end
                elseif row ~= false then
                    local kind, pct, slot
                    if values then
                        local loc = select(4, C_Item.GetItemInfoInstant(id))
                        local places = ofa.GEAR_LOC_SLOTS[loc]
                        if places then
                            slot = ofa.GEAR_SLOT_NAME[places[1]]
                            if C_Item.IsItemDataCachedByID(id) then
                                -- As in the tracker, one unavailable valuation must not hide ranked loot.
                                local ok, change, amount = pcall(values.Change, id)
                                if ok then kind, pct = change, amount end
                            else
                                pending[id] = true
                            end
                        end
                    end
                    local up = kind == "up" or kind == "new"
                    if row or up then
                        row = row or { id = id, slot = slot }
                        row.name, row.quality = item.name, item.quality
                        row.source, row.sources, row.from = source, { [source] = true }, from
                        row.owned = mine and (worn[id] or C_Item.GetItemCount(id, true) > 0) or false
                        row.upgrade, row.gain = up, up and pct or 0
                        if worn[id] then row.status = "Equipped"
                        elseif row.owned then row.status = "Owned"
                        elseif up then row.status = pct and ("+%.1f%%"):format(pct) or "Upgrade"
                        elseif kind == "down" then row.status = "Lower"
                        elseif kind == "same" then row.status = "Similar" end
                        rows[#rows + 1] = row
                    end
                    byID[id] = row or false
                end
            end
        end
    end
    for _, boss in ipairs(dungeon.bosses or {}) do
        if not boss.factionOnly or boss.factionOnly == faction then add(boss.loot, boss.name, { boss = boss.name }) end
    end
    add(dungeon.trashLoot, "Trash", { boss = "trash mobs" })
    for _, q in ipairs(dungeon.quests or {}) do
        if eligible(q, class, faction, mine) then
            local source, from = "Quest: " .. q.name, { quest = q.id, name = q.name }
            add(q.rewards, source, from)
            add(q.alsoRewards, source, from)
        end
    end
    table.sort(rows, priority)
    return rows, pending, not not values
end
