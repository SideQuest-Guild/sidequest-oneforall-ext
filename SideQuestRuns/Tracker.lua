local _, ns = ...
local events = CreateFrame('Frame')
local zone, pending
local function now() return GetServerTime and GetServerTime() or time() end
local function secret(v) return issecretvalue and issecretvalue(v) end

-- These DBM packs load on demand. Read their character counters when available,
-- without forcing the raid modules to load while the player is in town.
local encounters = {
    RestorationofAlaro='Elder Minderel', PriestessoftheEclipse='Anara Chillwind',
    SylvestrisandStormwraith='Sylvestris Dusksong', OnyxiaVanilla='Onyxia',
}
local function rememberDBM()
    local db = SideQuestRunsDB
    db.dbm = db.dbm or {}
    for _, name in ipairs({'Chillhowl', 'Torment of the Sayaad'}) do
        local stats = DBMRaidsForever_SavedStats
        local entry = stats and stats[name:gsub(' ', '')]
        if entry and entry.normalKills then db.dbm[name] = { key='barrow', kills=entry.normalKills } end
    end
    for _, d in ipairs(OneForAll and OneForAll.DUNGEONS or {}) do
        if d.key == 'hyjal' or d.key == 'barrow' or d.key == 'onyxia' then
            local stats = d.key == 'onyxia' and DBMRaidsVanilla_SavedStats or DBMRaidsForever_SavedStats
            for _, b in ipairs(d.bosses or {}) do
                local entry = stats and stats[b.name:gsub('[%s%p]', '')]
                if stats and not entry then
                    for mod, name in pairs(encounters) do if name == b.name then entry = stats[mod] end end
                end
                if entry and entry.normalKills then db.dbm[b.name] = { key=d.key, kills=entry.normalKills } end
            end
        end
    end
end

local function location()
    local name, kind = GetInstanceInfo()
    if secret(name) or secret(kind) or not name or (kind ~= 'party' and kind ~= 'raid') then return end
    return ns.Key(name)
end

-- Parse only the player's own loot. In particular, a party roll is not loot.
local function pattern(format)
    return '^' .. format:gsub('([%.%-%+%?%(%)%[%]%$%^%*])', '%%%1'):gsub('%%s', '(.+)'):gsub('%%d', '(%%d+)') .. '$'
end
local single = pattern(LOOT_ITEM_SELF or 'You receive loot: %s.')
local multiple = pattern(LOOT_ITEM_SELF_MULTIPLE or 'You receive loot: %sx%d.')
local faction = pattern(FACTION_STANDING_INCREASED or 'Reputation with %s increased by %d.')
local function capture(event, text)
    if not zone or secret(text) or type(text) ~= 'string' then return end
    local name, id, qty
    if event == 'CHAT_MSG_LOOT' then
        local link
        link, qty = text:match(multiple)
        link = link or text:match(single)
        id = link and tonumber(link:match('item:(%d+)'))
        if not ns.rewards[id] then return end
    else
        name, qty = text:match(faction)
        if not name then return end
    end
    local list = SideQuestRunsDB.events
    local at, last = now(), list[#list]
    if last and last.key == zone and last.faction == name and last.item == id and at - last.at < 15 then
        last.count = last.count + (tonumber(qty) or 1)
    else
        list[#list + 1] = { at=at, key=zone, faction=name, item=id, count=tonumber(qty) or 1 }
    end
end
function ns.Refresh()
    ns.Sync()
    rememberDBM()
end
local function flush()
    pending = false
    ns.Sync(now() - 12 * 3600)
    rememberDBM()
end
for _, event in ipairs({'PLAYER_LOGIN','PLAYER_LOGOUT','PLAYER_ENTERING_WORLD','ZONE_CHANGED_NEW_AREA',
    'ENCOUNTER_END','BOSS_KILL','CHAT_MSG_LOOT','CHAT_MSG_COMBAT_FACTION_CHANGE'}) do events:RegisterEvent(event) end
events:SetScript('OnEvent', function(_, event, arg)
    if event == 'PLAYER_LOGIN' then
        ns.Refresh()
        zone = location()
    elseif not SideQuestRunsDB then return
    elseif event == 'CHAT_MSG_LOOT' or event == 'CHAT_MSG_COMBAT_FACTION_CHANGE' then capture(event, arg)
    elseif event == 'PLAYER_LOGOUT' then ns.Refresh()
    else
        if event == 'PLAYER_ENTERING_WORLD' or event == 'ZONE_CHANGED_NEW_AREA' then zone = location() end
        if not pending then pending = true; C_Timer.After(2, flush) end
    end
end)
