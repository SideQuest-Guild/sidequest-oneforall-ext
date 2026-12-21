local _, ns = ...
local names, keys, families = {}, {}, {}
local function slug(name)
    return (name:lower():gsub('^the ', ''):gsub('[%s%p]', ''))
end
local function register(key, name, family)
    names[key], keys[slug(name)], keys[slug(key)] = name, key, key
    families[key] = family or key
end
-- A journal and a farming meter can use the instance name instead of the wing.
register('scholo', 'Scholomance')
register('strat', 'Stratholme')
register('stratud', 'Stratholme: Undead', 'strat')
register('stratlive', 'Stratholme: Living', 'strat')
register('brs', 'Blackrock Spire')
register('ubrs', 'Upper Blackrock Spire', 'brs')
register('lbrs', 'Lower Blackrock Spire', 'brs')
register('dm', 'Dire Maul')
register('dme', 'Dire Maul: East', 'dm')
register('dmn', 'Dire Maul: North', 'dm')
register('dmw', 'Dire Maul: West', 'dm')
register('sm', 'Scarlet Monastery')
register('brd', 'Blackrock Depths')
register('st', 'Sunken Temple')
keys.templeofatalhakkar = 'st'
register('shapers', "Shaper's Terrace")
register('barrow', 'Barrow Deeps')
register('hyjal', 'Hyjal Summit')
for _, d in ipairs(OneForAll and OneForAll.DUNGEONS or {}) do
    local family = families[d.key]
    if d.name:find('Dire Maul:') then family = 'dm' end
    if d.name:find('Scarlet Monastery:') then family = 'sm' end
    register(d.key, d.name, family)
    if d.short then keys[slug(d.short)] = d.key end
end
function ns.Key(name) return keys[slug(name)] or name end
function ns.Name(key) return names[key] or key end
local function family(key) return families[key] or key end

-- A later journal update can complete a run without creating another visit.
local function save(row)
    local db = SideQuestRunsDB
    local log = db.logs[row.source]
    if not log then log = {}; db.logs[row.source] = log end
    log[row.id] = row
end
function ns.Sync(since)
    SideQuestRunsDB = SideQuestRunsDB or { logs = {}, routes = {}, events = {} }
    ns.ReadSources(save, since)
end

local function byStart(a, b)
    if a.start == b.start then return tostring(a.id) < tostring(b.id) end
    return a.start < b.start
end
local function collect(log)
    local rows = {}
    for _, row in pairs(log) do rows[#rows + 1] = row end
    table.sort(rows, byStart)
    return rows
end
local function elapsedStart(r) return r.clock or r.start end
local function endTime(r) return math.max(r.finish or r.start, elapsedStart(r)) end
local function overlap(a, b)
    return math.min(endTime(a), endTime(b)) - math.max(a.start, b.start)
end
local function fresh(row)
    return { key = row.key, start = row.start, clock = row.clock, finish = endTime(row),
        id = row.source .. ':' .. row.id, [row.source] = row }
end

-- Pair the two boss logs one-to-one. Boss timestamps distinguish consecutive
-- resets even when a tracker didn't close its previous run until the next pull.
local function score(a, b)
    local distance = math.abs(elapsedStart(a) - elapsedStart(b))
    if distance <= 10 then return distance end
    local shared = false
    for boss, at in pairs(a.kills or {}) do
        local other = b.kills and b.kills[boss]
        if other then
            shared = true
            if math.abs(elapsedStart(a) + at - elapsedStart(b) - other) <= 12 then return 15 end
        end
    end
    local both = overlap(a, b)
    if both < 0 or (not shared and next(a.kills or {}) and next(b.kills or {})) then return end
    if distance <= 90 or both >= 0.5 * math.max(1, endTime(a) - a.start, endTime(b) - b.start) then
        return 100 + distance
    end
end
local function joinBosses(group, journals)
    table.sort(group, byStart)
    local edges, first = {}, 1
    for _, b in ipairs(journals) do
        while group[first] and group[first].finish < b.start - 15 do first = first + 1 end
        for j = first, #group do
            local a = group[j]
            if a.start > endTime(b) + 15 then break end
            if a.key == b.key then
                local cost = score(a.ofa, b)
                if cost then edges[#edges + 1] = { cost, a, b } end
            end
        end
    end
    table.sort(edges, function(x, y)
        if x[1] ~= y[1] then return x[1] < y[1] end
        if x[2] ~= y[2] then return byStart(x[2], y[2]) end
        return byStart(x[3], y[3])
    end)
    local used = {}
    for _, edge in ipairs(edges) do
        local a, b = edge[2], edge[3]
        if not a.fdj and not used[b] then
            a.fdj, used[b] = b, true
            a.start, a.finish = math.min(a.start, b.start), math.max(a.finish, endTime(b))
            a.clock = a.clock or b.clock
        end
    end
    for _, b in ipairs(journals) do if not used[b] then group[#group + 1] = fresh(b) end end
end

local function compatible(a, b)
    return a == b or a == family(b) or b == family(a)
end
-- Older archives can contain farm sessions ('bs'). Keep their receipts and
-- loot, but never charge a session spanning several resets to a single run.
local function attach(group, rows, unmatched)
    table.sort(group, byStart)
    local first, extras = 1, {}
    for _, row in ipairs(rows) do
        local stop = endTime(row)
        local best, weight, covered = nil, -6, 0
        while group[first] and group[first].finish < row.start - 5 do first = first + 1 end
        for j = first, #group do
            local r = group[j]
            if r.start > stop + 5 then break end
            if compatible(r.key, row.key) then
                local seconds = overlap(r, row)
                if seconds >= -5 then
                    if seconds > weight then best, weight = r, seconds end
                    if seconds >= 60 and seconds >= (r.finish - r.start) * 0.5 then covered = covered + 1 end
                end
            end
        end
        if best and row.source == 'bs' and covered > 1 then
            unmatched[#unmatched + 1] = row
        elseif best then
            if row.source == 'bs' then
                best.sessions = best.sessions or {}
                best.sessions[#best.sessions + 1] = row
            else
                best[row.source] = row
            end
        elseif stop - row.start >= 60 then
            local r = fresh(row)
            if row.source == 'bs' then r.sessions = { row } end
            extras[#extras + 1] = r
        end
    end
    for _, r in ipairs(extras) do group[#group + 1] = r end
end

function ns.History()
    local groups, runs, unmatched = {}, {}, {}
    for source, log in pairs(SideQuestRunsDB.logs) do
        for _, row in ipairs(collect(log)) do
            local k = family(row.key)
            local g = groups[k]
            if not g then g = { ofa = {}, fdj = {}, polestar = {}, pace = {}, bs = {} }; groups[k] = g end
            local bucket = g[source]
            bucket[#bucket + 1] = source == 'ofa' and fresh(row) or row
        end
    end
    for _, g in pairs(groups) do
        local group = g.ofa
        joinBosses(group, g.fdj)
        attach(group, g.polestar, unmatched)
        attach(group, g.pace, unmatched)
        attach(group, g.bs, unmatched)
        for _, run in ipairs(group) do runs[#runs + 1] = run end
    end
    table.sort(runs, byStart)
    local first = 1
    for _, event in ipairs(SideQuestRunsDB.events) do
        while runs[first] and runs[first].finish < event.at - 5 do first = first + 1 end
        local match
        for j = first, #runs do
            local r = runs[j]
            if r.start > event.at + 5 then break end
            if compatible(r.key, event.key) and r.finish >= event.at - 5 then match = r end
        end
        if match then
            local field = event.item and 'liveItems' or 'liveRep'
            local k = event.item or event.faction
            local bucket = match[field] or {}
            bucket[k] = (bucket[k] or 0) + event.count
            match[field] = bucket
        end
    end
    for _, r in ipairs(runs) do ns.Describe(r) end
    return runs, unmatched
end
