local _, ns = ...

-- Take snapshots, not references into another addon's SavedVariables. Each
-- tracker can edit, trim or delete its records between our imports.
local function copy(t)
    if not t then return end
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end
local function rolls(list)
    local seen
    for _, roll in ipairs(list or {}) do
        if roll.id then seen = seen or {}; seen[roll.id] = true end
    end
    return seen
end
local function party(run, self)
    local members = {}
    local function add(name)
        if not self[name] then members[name] = true end
    end
    if run.mates then
        for name in run.mates:gmatch('[^,]+') do add(name) end
    elseif type(run.party) == 'table' then
        for name in pairs(run.party) do add(name) end
    end
    return next(members) and members or nil
end
local function oneForAll(emit, since, self)
    for _, run in ipairs(OneForAllCharDB and OneForAllCharDB.runs or {}) do
        local finish = run.t1 or run.last
        if run.key and run.t0 and (not since or not finish or finish >= since or run.open) then
            -- RT.Duration uses the first mob (ts), or entry for legacy logs.
            -- The first *boss* can be many minutes later.
            emit({source='ofa', id='ofa:' .. run.t0, key=ns.Key(run.key), start=run.t0,
                clock=run.ts or run.t0, finish=finish, done=run.done, open=run.open == true,
                kills=copy(run.kills), party=party(run, self), gold=run.gold, deaths=run.deaths,
                trash=run.trash, items=copy(run.items), catalogued=run.items and true or nil,
                drops=rolls(run.rolls)})
        end
    end
end
local function journal(emit, since, self)
    local log = ForeverDungeonJournalCharacterDB and ForeverDungeonJournalCharacterDB.runLog
    for _, run in ipairs(log and log.runs or {}) do
        -- The instance name cannot distinguish Upper and Lower Blackrock Spire.
        local name = run.dungeon or run.instanceName
        local finish = run.endedAt or run.lastSeen
        local first = run.kills and run.kills[1]
        local clock = run.firstKill or run.firstTrash or (first and first.t) or run.created
        if run.id and clock and name and (not since or not finish or finish >= since) then
            -- Some resets are only noticed *after* kills have been recorded.
            clock = math.min(clock, run.firstTrash or clock, first and first.t or clock)
            local row = {source='fdj', id='fdj:' .. run.id, key=ns.Key(name), clock=clock,
                start=math.min(run.created or clock, clock), finish=finish, done=run.completed,
                open=not run.closed, party=party(run, self), gold=run.money, rep=copy(run.rep),
                deaths=run.deaths or (run.deathTimes and #run.deathTimes), drops=rolls(run.needs)}
            for _, kill in ipairs(run.kills or {}) do
                local boss = kill.b
                if boss and kill.t then
                    row.kills = row.kills or {}
                    row.kills[boss] = kill.t - clock
                elseif not boss then row.trash = (row.trash or 0) + 1 end
                for _, loot in ipairs(kill.loot or {}) do
                    if boss and loot.id then
                        row.bossLoot = row.bossLoot or {}
                        local bucket = row.bossLoot[boss] or {}
                        bucket[loot.id], row.bossLoot[boss] = true, bucket
                    end
                    -- A winner is evidence of a pickup, not a complete personal loot log.
                    if loot.id and self[loot.w] then
                        row.items = row.items or {}
                        row.items[loot.id] = (row.items[loot.id] or 0) + 1
                    end
                end
            end
            emit(row)
        end
    end
end
function ns.ReadSources(emit, since)
    local name, surname = UnitName('player')
    local self = {}
    if name then
        local full = surname and surname ~= '' and name .. ' ' .. surname or name
        self[name], self[full], self[full:gsub(' ', '-')], self[name:match('^%S+')] = true, true, true, true
    end
    oneForAll(emit, since, self)
    journal(emit, since, self)
    for _, r in ipairs(PolestarCharDB and PolestarCharDB.instanceRuns or {}) do
        if (r.kind == 'party' or r.kind == 'raid') and r.entered and r.name and (not since or not r.left or r.left >= since) then
            emit({source='polestar', id='polestar:' .. r.entered, key=ns.Key(r.name),
                start=r.entered, finish=r.left, open=not r.left})
        end
    end
    -- Pace's `finish` is a character level, not a timestamp.
    for _, r in ipairs(SideQuestPaceLog or {}) do
        if r.mode == 'run' and r.zone and r.date and r.seconds and (not since or r.date + r.seconds >= since) then
            emit({source='pace', id='pace:' .. r.date, key=ns.Key(r.zone), start=r.date, finish=r.date + r.seconds})
        end
    end
end
