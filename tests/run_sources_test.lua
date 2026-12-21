-- Sources.lua: normalizing OneForAllCharDB.runs, ForeverDungeonJournalCharacterDB.runLog.runs,
-- PolestarCharDB.instanceRuns and SideQuestPaceLog into ns.ReadSources(emit, since) rows.
-- Run from the repository root:  luajit tests/run_sources_test.lua
local stub = dofile("tests/wow_stub.lua")
local ns = stub.load("SideQuestRuns", { "Sources.lua" })

-- The real ns.Key() canonicalizes dungeon names/keys; a stand-in is enough here since
-- Sources.lua never inspects the result, only passes raw names through it.
function ns.Key(raw) return raw and ("k:" .. raw) or nil end

function UnitName() return "Mira", "Stone" end

local failed, checks = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then failed = failed + 1; print("FAIL " .. what) end
end

local function collect(since)
    local rows = {}
    ns.ReadSources(function(row) rows[#rows + 1] = row end, since)
    return rows
end

local function byID(rows, id)
    for _, row in ipairs(rows) do
        if row.id == id then return row end
    end
end

-------------------------------------------------------------------------------
-- OneForAll: a closed run with full loot/roll detail, a legacy run with a top-level
-- `done` flag and no `items` breakdown, and the open (still in progress) run.
-------------------------------------------------------------------------------

OneForAllCharDB = {
    runs = {
        {
            t0 = 1000, ts = 1030, last = 1500, t1 = 1500,
            key = "scholo",
            mates = "Ember,Rowan,Mira Stone,", -- self embedded in the raw string too
            gold = 500, deaths = 1, trash = 50,
            kills = { ["Ras Frostwhisper"] = 120, ["Darkmaster Gandling"] = 90 },
            items = { [14525] = 1, [12843] = 2 },
            itemsN = 3,
            rolls = { { id = 10138 }, { id = 10138 }, { id = 21525 } },
        },
        {
            -- legacy schema: no rolls, no items table, explicit `done`, mates "" (solo-ish raid).
            t0 = 2000, last = 2300, t1 = 2300,
            key = "onyxia",
            mates = "",
            gold = 300, deaths = 2, trash = 17,
            done = true,
            itemsN = 0,
        },
        {
            -- currently open run: no t1, has the `open` flag OFA only sets on the live run.
            t0 = 5000, last = 5200,
            key = "brd",
            mates = "Brooke",
            open = true, clk = true,
            kills = { ["Golem Lord Argelmach"] = 60 },
            uid = "57395:4687835",
        },
    },
}

local ofaRows = collect(nil)

local scholo = byID(ofaRows, "ofa:1000")
check(scholo ~= nil, "ofa scholo row emitted")
check(scholo.key == "k:scholo", "ofa key goes through ns.Key")
check(scholo.start == 1000, "ofa start = t0")
check(scholo.finish == 1500, "ofa finish = t1")
check(scholo.clock == 1030, "ofa clock starts before the first boss")
check(scholo.kills["Ras Frostwhisper"] == 120, "ofa kills pass through elapsed seconds")
check(scholo.party["Ember"] and scholo.party["Rowan"], "ofa party has non-self mates")
check(scholo.party["Mira Stone"] == nil, "ofa party excludes self even embedded in mates")
check(scholo.gold == 500 and scholo.deaths == 1 and scholo.trash == 50, "ofa scalars pass through")
check(scholo.items[14525] == 1 and scholo.items[12843] == 2, "ofa items table copied")
check(scholo.catalogued == true, "ofa catalogued true when items table present")
check(scholo.drops[10138] == true and scholo.drops[21525] == true, "ofa drops from rolls ids")
check(scholo.done == nil, "ofa done absent without explicit flag")
check(scholo.open == false, "ofa open false for archived run")

local onyxia = byID(ofaRows, "ofa:2000")
check(onyxia ~= nil, "ofa legacy onyxia row emitted")
check(onyxia.done == true, "ofa legacy done flag honored")
check(onyxia.items == nil and onyxia.catalogued == nil, "ofa legacy run has no items/catalogued")
check(onyxia.clock == 2000, "legacy timers use entry")
check(onyxia.party == nil, "ofa empty mates string yields no party")

local brd = byID(ofaRows, "ofa:5000")
check(brd ~= nil, "ofa open run row emitted")
check(brd.open == true, "ofa open run flagged open")
check(brd.finish == 5200, "ofa open run covers recorded activity")

-- Incremental sync: `since` must keep the open run (no finish) even though its t0 is old.
local sinceRows = collect(2301)
check(byID(sinceRows, "ofa:1000") == nil, "ofa since filter drops runs that finished before since")
check(byID(sinceRows, "ofa:2000") == nil, "ofa since filter drops the legacy run too")
check(byID(sinceRows, "ofa:5000") ~= nil, "ofa since filter keeps the still-open run")

-------------------------------------------------------------------------------
-- ForeverDungeonJournal: a boss-kill with loot (feeds kills/bossLoot/items/rep), a
-- trash-only tick, and a `created` timestamp 829s after the first kill.
-------------------------------------------------------------------------------

ForeverDungeonJournalCharacterDB = {
    runLog = {
        runs = {
            {
                id = 89,
                created = 1797463687, -- 829s *after* the actual first kill below
                firstKill = 1797462858,
                firstTrash = 1797462858,
                instanceName = "Scholomance",
                dungeon = "Scholomance",
                lastSeen = 1797465070,
                deaths = 2,
                deathTimes = { 1797464063, 1797464104 },
                money = 13182,
                rep = { ["Argent Dawn"] = 575 },
                closed = true,
                completed = true,
                party = { ["Mira-Stone"] = "PALADIN", ["Rowan-Vale"] = "MAGE" },
                needs = { { id = 14340 }, { id = 262890 } },
                kills = {
                    { a = 1, t = 1797462858 }, -- trash tick, no name
                    {
                        b = "Darkmaster Gandling", m = "Darkmaster Gandling", t = 1797462958,
                        loot = {
                            { id = 14340, w = "Mira" },      -- short-name self
                            { id = 999, w = "Rowan Vale" }, -- someone else's win
                        },
                    },
                    { a = 1, t = 1797462990 }, -- another trash tick
                },
            },
            {
                -- A run with no t.1/finish yet and no kills array (pruned/old schema): must
                -- still degrade gracefully with no kills/trash/items/bossLoot.
                id = 90,
                created = 1797470000,
                instanceName = "Blackrock Spire", dungeon = "Upper Blackrock Spire",
                closed = false,
            },
        },
    },
}

local fdjRows = collect(nil)

local scholoFdj = byID(fdjRows, "fdj:89")
check(scholoFdj ~= nil, "fdj scholo row emitted")
check(scholoFdj.key == "k:Scholomance", "fdj prefers instanceName over dungeon")
check(scholoFdj.clock == 1797462858, "fdj clock uses earliest kill, not the later `created`")
check(scholoFdj.start == scholoFdj.clock, "fdj start matches clock when created lags behind")
check(scholoFdj.finish == 1797465070, "fdj finish = lastSeen when no endedAt")
check(scholoFdj.done == true, "fdj completed maps to done")
check(scholoFdj.open == false, "fdj closed maps to open=false")
check(scholoFdj.deaths == 2, "fdj deaths scalar wins over #deathTimes")
check(scholoFdj.trash == 2, "fdj trash counts kills without a boss flag")
check(scholoFdj.kills["Darkmaster Gandling"] == 1797462958 - 1797462858, "fdj boss elapsed from clock")
check(scholoFdj.bossLoot["Darkmaster Gandling"][14340] == true, "fdj bossLoot keyed by boss then item")
check(scholoFdj.bossLoot["Darkmaster Gandling"][999] == true, "fdj bossLoot includes non-self wins too")
check(scholoFdj.items[14340] == 1, "fdj items only counts self (short-name) wins")
check(scholoFdj.items[999] == nil, "fdj items excludes other players' wins")
check(scholoFdj.drops[14340] == true and scholoFdj.drops[262890] == true, "fdj drops from needs ids")
check(scholoFdj.gold == 13182, "fdj gold = money")
check(scholoFdj.rep["Argent Dawn"] == 575, "fdj rep passed through")
check(scholoFdj.party["Rowan-Vale"] == true, "fdj party keeps non-self dash names")
check(scholoFdj.party["Mira-Stone"] == nil, "fdj party excludes self dash name")

local zf = byID(fdjRows, "fdj:90")
check(zf.key == "k:Upper Blackrock Spire", "journal knows the wing even if the zone does not")
check(zf.open == true, "fdj open run (closed=false) flagged open")
check(zf.kills == nil and zf.trash == nil and zf.bossLoot == nil, "fdj run with no kills array degrades gracefully")
check(zf.start == 1797470000, "fdj falls back to created when nothing earlier is known")

-------------------------------------------------------------------------------
-- Polestar: minimal enter/leave timing, no party/loot/gold.
-------------------------------------------------------------------------------

PolestarCharDB = {
    instanceRuns = {
        { id = 3052, name = "The Barrow Deeps", kind = "raid", entered = 100, left = 200, xp = 0 },
        { id = 289, name = "Scholomance", kind = "party", entered = 300 }, -- still inside
    },
}

local polestarRows = collect(nil)
local barrow = byID(polestarRows, "polestar:100")
check(barrow ~= nil, "polestar closed run row emitted")
check(barrow.key == "k:The Barrow Deeps", "polestar key from name")
check(barrow.finish == 200, "polestar finish = left")
check(barrow.open == false, "polestar closed run open=false")
check(barrow.gold == nil and barrow.kills == nil and barrow.party == nil, "polestar has no loot/kill/party data")

local scholoPolestar = byID(polestarRows, "polestar:300")
check(scholoPolestar ~= nil, "polestar open run row emitted")
check(scholoPolestar.open == true, "polestar run with no `left` is open")

-------------------------------------------------------------------------------
SideQuestPaceLog = {
    {mode="run", zone="zf", date=10, seconds=10, finish=48},
    {mode="solo", zone="Tanaris", date=20, seconds=100, finish=48},
}
local paceRows = {}
ns.ReadSources(function(row) if row.source == "pace" then paceRows[#paceRows + 1] = row end end, nil)
check(#paceRows == 1, "pace: only well-formed entries are emitted")
check(paceRows[1].key == "k:zf" and paceRows[1].start == 10 and paceRows[1].finish == 20, "pace: fields map through")

-------------------------------------------------------------------------------

print(string.format("run_sources_test: %d/%d checks passed", checks - failed, checks))
if failed > 0 then os.exit(1) end
