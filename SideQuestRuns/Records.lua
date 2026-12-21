local _, ns = ...
local finals = {
    scholo = 'Darkmaster Gandling', stratud = 'Baron Rivendare', stratlive = 'Balnazzar',
    brd = 'Emperor Dagran Thaurissan', ubrs = 'General Drakkisath', lbrs = 'Overlord Wyrmthalak',
    deadmines = 'Edwin VanCleef', dmn = 'King Gordok', dme = 'Alzzin the Wildshaper',
    st = 'Shade of Eranikus', lordaeron = "Rath'mael", wc = 'Mutanus the Devourer',
    gnomeregan = 'Mekgineer Thermaplugg', rfk = 'Charlga Razorflank', barrow = 'Umbrinoth',
}
local ring = { ['Gorosh the Dervish']=true, Grizzle=true, Eviscerator=true, ["Ok'thor the Breaker"]=true,
    ["Anub'shiah"]=true, ['Hedrum the Creeper']=true, Theldren=true }
local required, aliases, sources = {}, {}, {}
for _, d in ipairs(OneForAll and OneForAll.DUNGEONS or {}) do
    local names, must, items, last = {}, {}, {}, nil
    for _, b in ipairs(d.bosses or {}) do
        names[b.name] = b.name
        for _, a in ipairs(b.aliases or {}) do names[a] = b.name end
        if not b.rare and not b.optional and (not b.factionOnly or b.factionOnly == UnitFactionGroup('player')) then
            last = b.name
            must[d.key == 'brd' and ring[b.name] and 'Ring of Law' or b.name] = true
        end
        for _, it in ipairs(b.loot or {}) do
            local id = it.id or it[1]
            if id then
                if items[id] == nil then items[id] = b.name elseif items[id] ~= b.name then items[id] = false end
            end
        end
    end
    required[d.key], aliases[d.key], sources[d.key] = must, names, items
    finals[d.key] = finals[d.key] or last
end
local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end
local function add(t, key, n) t[key] = (t[key] or 0) + n end
local function merge(t, other)
    if other then for k, v in pairs(other) do t[k] = math.max(t[k] or 0, v) end end
end
local function bosses(r, row)
    if not row then return end
    local names = aliases[r.key] or {}
    for name, at in pairs(row.kills or {}) do
        local canonical = names[name] or name
        if not r.kills[canonical] then
            r.kills[canonical] = math.max(0, (row.clock or row.start) + at - (r.clock or r.start))
        end
    end
    for name, loot in pairs(row.bossLoot or {}) do
        local canonical = names[name] or name
        local bucket = r.bossLoot[canonical] or {}
        for id in pairs(loot) do bucket[id] = true end
        r.bossLoot[canonical] = bucket
    end
    for id in pairs(row.drops or {}) do r.drops[id] = true end
end
local function classify(r)
    local must, first, latest = required[r.key], nil, 0
    local full = must and next(must) ~= nil
    local arena
    for name, at in pairs(r.kills) do
        if ring[name] then arena = true end
        if not first or at < r.kills[first] then first = name end
        latest = math.max(latest, at)
    end
    if full then
        for name in pairs(must) do
            if not r.kills[name] and not (name == 'Ring of Law' and arena) then full = false; break end
        end
    end
    r.full = full or (r.ofa and r.ofa.done) or false
    local kill = r.kills[finals[r.key]]
    r.final = r.full or kill ~= nil or (r.fdj and r.fdj.done) or false
    r.elapsed = math.max(0, r.finish - (r.clock or r.start))
    if r.final then
        local t = r.full and latest or kill or latest
        r.clearTime = t > 0 and t or (r.elapsed > 0 and r.elapsed or nil)
    end
    -- Boss order is evidence of a shortcut, not a positional trace. Preserve
    -- the player's explicit answer through reimports and newly matched logs.
    if r.key == 'scholo' then
        local marks = SideQuestRunsDB.routes
        r.override = marks[r.id] or (r.fdj and marks['fdj:' .. r.fdj.id])
        r.likely = first == 'Rattlegore' and r.kills['Ras Frostwhisper'] ~= nil and kill ~= nil
            and not r.kills['Jandice Barov'] and not r.kills['Kirtonos the Herald']
        r.jump = r.override == 'jump' or (not r.override and r.likely)
    end
    r.label = r.jump and (r.override and 'Jump' or 'Jump?') or r.full and 'Full' or r.final and 'Final'
        or r.bossCount > 0 and 'Partial' or 'Visit'
end
function ns.Mark(r, value)
    local marks = SideQuestRunsDB.routes
    marks[r.id] = value
    if r.fdj then marks['fdj:' .. r.fdj.id] = value end
    classify(r)
end
function ns.Describe(r)
    local main, journal = r.ofa or {}, r.fdj or {}
    r.kills, r.drops, r.bossLoot, r.rep, r.items = {}, {}, {}, {}, {}
    bosses(r, r.ofa); bosses(r, r.fdj)
    r.bossCount = count(r.kills)
    if main.kills or journal.kills then r.recordedKills = r.bossCount end
    r.party = journal.party and next(journal.party) and journal.party or main.party or {}
    r.gold, r.deaths, r.trash = main.gold or journal.gold, main.deaths or journal.deaths, main.trash or journal.trash
    merge(r.rep, journal.rep); merge(r.rep, r.liveRep)
    local loot, coin = {}, 0
    for _, s in ipairs(r.sessions or {}) do
        for id, n in pairs(s.items or {}) do add(loot, id, n) end
        coin = coin + (s.gold or 0)
        for _, k in ipairs({'net','estimated','sales','expenses'}) do if s[k] then add(r, k, s[k]) end end
    end
    if r.sessions then r.gold = r.gold or coin end
    merge(r.items, loot); merge(r.items, main.items); merge(r.items, journal.items); merge(r.items, r.liveItems)
    r.catalogued = main.catalogued or r.sessions ~= nil
    -- Only associate unambiguous dungeon loot with a boss. An explicit journal
    -- assignment wins over the catalog. Never credit every roll to the player.
    local known = sources[r.key]
    if known and next(r.drops) then
        local assigned = {}
        for _, bucket in pairs(r.bossLoot) do
            for id in pairs(bucket) do assigned[id] = true end
        end
        for id in pairs(r.drops) do
            local name = known[id]
            if not assigned[id] and name and r.kills[name] then
                local bucket = r.bossLoot[name] or {}
                bucket[id], r.bossLoot[name] = true, bucket
            end
        end
    end
    classify(r)
end

ns.rewards = { [13920]='Healthy Dragon Scale', [12843]="Corruptor's Scourgestone",
    [12841]="Invader's Scourgestone", [12840]="Minion's Scourgestone" }
function ns.Potential(items)
    return 50 * ((items[13920] or 0) + (items[12843] or 0) + math.floor((items[12841] or 0) / 10)
        + math.floor((items[12840] or 0) / 20))
end
local function record(map, k)
    if not map[k] then map[k] = { name=k, n=0 } end
    return map[k]
end
local function totals(s, r)
    add(s, 'n', 1)
    if r.full then add(s, 'full', 1) end
    if r.final then add(s, 'final', 1) end
    if r.jump then add(s, 'jump', 1) end
    if r.clearTime then
        add(s, 'timed', 1); add(s, 'seconds', r.clearTime)
        s.best, s.worst = math.min(s.best or r.clearTime, r.clearTime), math.max(s.worst or 0, r.clearTime)
        s.avg = s.seconds / s.timed
    end
    if r.gold then
        add(s, 'gold', r.gold); add(s, 'paid', 1)
        s.perRun = s.gold / s.paid
        if r.elapsed > 0 then
            add(s, 'goldTime', r.elapsed); add(s, 'timedGold', r.gold)
            s.rate = s.timedGold * 3600 / s.goldTime
        end
    end
end
function ns.Summary(runs, key, filter)
    local s = { n=0, list={}, zones={}, bosses={}, mates={}, rep={}, items={}, loot={}, tracked=0 }
    for i = #runs, 1, -1 do
        local r = runs[i]
        if (not key or r.key == key) and (not filter or r[filter]) then
            s.list[#s.list + 1] = r
            totals(s, r); totals(record(s.zones, r.key), r)
            for name in pairs(r.party) do totals(record(s.mates, name), r) end
            for name, n in pairs(r.rep) do add(s.rep, name, n) end
            for name, at in pairs(r.kills) do
                local b = record(s.bosses, name)
                b.n = b.n + 1
                b.fastest = math.min(b.fastest or at, at)
                if not b.latest then b.latest = r.start end
                local observed = r.bossLoot[name]
                if observed then
                    add(b, 'samples', 1)
                    b.loot = b.loot or {}
                    for id in pairs(observed) do add(b.loot, id, 1) end
                end
            end
            if r.catalogued then s.tracked = s.tracked + 1 end
            for id, qty in pairs(r.items) do
                add(s.items, id, qty)
                local entry = record(s.loot, id)
                entry.n = entry.n + 1
                if r.catalogued then
                    add(entry, 'seen', 1)
                    add(entry, 'quantity', qty)
                end
            end
        end
    end
    -- DBM's untimed lifetime counters can overlap the journal. Keep them
    -- alongside recorded kills, never fabricate a run or sum the counters.
    if not filter then
        for name, entry in pairs(SideQuestRunsDB.dbm or {}) do
            if not key or key == entry.key then record(s.bosses, name).dbm = entry.kills end
        end
    end
    return s
end
