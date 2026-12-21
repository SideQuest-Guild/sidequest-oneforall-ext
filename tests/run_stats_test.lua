-- Run with luajit tests/run_stats_test.lua
local stub = dofile('tests/wow_stub.lua')
local panel = CreateFrame('Frame', nil, UIParent)
panel:SetSize(810, 490)
local plugin
function wipe(t) for k in pairs(t) do t[k] = nil end end
SlashCmdList, UISpecialFrames = {}, {}
OneForAll_API = {
    RegisterPanel = function(p) plugin = p; return true end,
    OpenPanel = function() if #panel.children == 0 then plugin.create(panel) end end,
}
local names = {'Kirtonos the Herald','Jandice Barov','Rattlegore','Ras Frostwhisper','Darkmaster Gandling'}
local bosses = {}
for i, name in ipairs(names) do bosses[i] = {name=name} end
bosses[3].loot = {{id=16711}}
OneForAll = {DUNGEONS={{key='scholo',name='Scholomance',bosses=bosses}}}
local zone = 'Scholomance'
function GetInstanceInfo() return zone, 'party' end
function GetServerTime() return 1500 end
function UnitFactionGroup() return 'Alliance' end
local ns = stub.load('SideQuestRuns', {'Archive.lua','Records.lua','Tracker.lua','Charts.lua','Browser.lua'})
local observations = {
    {source='ofa', key='scholo',id='a',start=990,clock=1000,finish=2120,gold=30000,items={[13920]=2,[12843]=3},catalogued=true,
        kills={Rattlegore=100, [names[4]]=500,[names[5]]=800},party={Heal=true},drops={[16711]=true}},
    {source='ofa',key='scholo',id='b',start=1980,clock=2000,finish=3000,gold=60000,kills={},catalogued=true},
    {source='fdj',key='scholo',id='2',start=2001,finish=3000,done=true,kills={[names[5]]=999},rep={['Argent Dawn']=325}},
    {source='fdj',key='scholo',id='1',start=1001,finish=1980,gold=30000,party={['Heal Well']=true},rep={['Argent Dawn']=225},
        kills={Rattlegore=99,[names[5]]=799},bossLoot={Rattlegore={[16711]=true}}},
    {source='polestar',key='scholo',id='p',start=990,finish=3000},
}
for i, name in ipairs(names) do observations[2].kills[name] = 200*i end
local sessions = {
    {source='bs',key='scholo',id='1',start=1000,finish=1300,net=20000,items={[13920]=1}},
    {source='bs',key='scholo',id='2',start=1305,finish=1820,net=3000,items={[13920]=1}},
    {source='bs',key='scholo',id='3',start=1000,finish=3000,net=500000,items={[13920]=2}},
}
function ns.ReadSources(emit) for _, row in ipairs(observations) do emit(row) end end
SideQuestRunsDB = {logs={bs=sessions}, routes={}, events={}}
stub.fire('PLAYER_LOGIN')
stub.fire('CHAT_MSG_COMBAT_FACTION_CHANGE','Reputation with Argent Dawn increased by 25.')
stub.fire('CHAT_MSG_COMBAT_FACTION_CHANGE','Reputation with Other increased by 10.')
stub.fire('CHAT_MSG_LOOT','You receive loot: |Hitem:13920:0|h[Healthy Dragon Scale]|hx2.')
stub.fire('CHAT_MSG_LOOT','Other receives loot: |Hitem:13920:0|h[Healthy Dragon Scale]|h.')
stub.fire('CHAT_MSG_LOOT',"You receive loot: |Hitem:12841:0|h[Invader's Scourgestone]|h.")
stub.fire('PLAYER_LOGOUT')
local runs, pooled = ns.History()
assert(#runs == 2 and #pooled == 1 and runs[1].net == 23000 and not runs[2].net, 'resets and shared sales')
assert(runs[1].jump and runs[1].final and not runs[1].full and runs[2].full and not runs[2].jump, 'route classification')
local s = ns.Summary(runs)
assert(s.final == 2 and s.jump == 1 and s.full == 1 and s.best == 800 and s.avg == 900 and s.worst == 1000)
assert(s.items[13920] == 2 and s.items[12841] == 1 and ns.Potential(s.items) == 250)
assert(ns.Potential({[13920]=6,[12843]=3,[12841]=19,[12840]=41}) == 600)
assert(s.rep['Argent Dawn'] == 550 and s.rep.Other == 10 and s.gold == 90000 and s.perRun == 45000)
assert(s.bosses.Rattlegore.n == 2 and s.bosses.Rattlegore.loot[16711] == 1 and s.mates['Heal Well'].n == 1)
assert(ns.Summary(runs,'scholo','jump').n == 1)
ns.Mark(runs[1],'regular'); assert(not ns.History()[1].jump)
ns.Mark(runs[1],nil); assert(ns.History()[1].jump)
ns.Sync(); assert(ns.History()[1].net == 23000, 'sync preserves archived receipts')
local function click(label)
    for _, b in ipairs(panel.children[1].children) do
        if b:IsShown() and b.caption and b.caption:GetText() == label then stub.run(b,'OnClick'); return end
    end
    error('not found: '..label)
end
local function entry(label)
    for _, b in ipairs(panel.children[1].children) do
        if b:IsShown() and b.entry and b.entry[1] == label then return b end
    end
    error('missing row: '..label)
end
SlashCmdList.SIDEQUESTRUNS('jumps')
local row = entry('Scholomance')
assert(row.entry[3] == 'Jump?'); stub.run(row,'OnClick'); click('Not a jump'); click('Back'); click('All')
click('Reputation'); assert(entry('Healthy Dragon Scale').entry[5] == 100 and entry('Healthy Dragon Scale').entry[6] == '1.00')
click('Bosses'); stub.run(entry('Rattlegore'),'OnClick'); assert(entry('Item #16711').entry[4] == '100.0%')
click('Back'); click('Party'); assert(entry('Heal Well').entry[2] == 1)
click('Dungeons'); stub.run(entry('Scholomance'),'OnClick'); click('Full clears'); assert(entry('Scholomance').entry[3] == 'Full')
panel:SetSize(730,360); stub.run(panel,'OnSizeChanged'); click('Refresh')
observations = {}
for i=1,160 do observations[i]={source='ofa',id='r'..i,key='brd',start=5000+i*400,finish=5200+i*400,gold=i*500} end
ns.Sync(); observations = {}; ns.Sync(); assert(#ns.History() == 162, 'source retention cannot delete history')
SlashCmdList.SIDEQUESTRUNS('brd'); local newest = entry('Blackrock Depths').entry.run.start
click('Next'); assert(entry('Blackrock Depths').entry.run.start < newest)
local samples = {}
for n=36,1,-1 do samples[#samples+1] = {clearTime=n, items={}, rep={}, catalogued=true} end
local t = ns.Trend(samples, 1)
assert(t.pages == 2 and t.points[4].mean == nil and t.points[5].mean == 3 and t.points[36].mean == 34)
assert(t.median == 18.5 and t.q1 == 9.75 and t.q3 == 27.25 and t.p90 == 32.5)
assert(t.bins[1] == 6 and t.bins[6] == 6 and t.total == 666)
local allRuns = ns.History()
local kills = ns.Trend(ns.Summary(allRuns).list, 4)
assert(#kills.points == 2 and kills.low == 3 and kills.high == 5, 'timing-only visits do not count as zero kills')
samples[1].catalogued = false
samples[2].items[13920] = 2
local scales = ns.Trend(samples, 8)
assert(#scales.points == 35 and scales.bins[1] == 34 and scales.bins[2] == 0 and scales.bins[3] == 1)
local flat = ns.Trend(samples, 7)
assert(#flat.bins == 1 and flat.bins[1] == 35 and flat.points[5].mean == 0)
assert(#ns.Trend(samples, 6).points == 0)
local view = panel.children[1]
local function find(parent, predicate)
    for _, child in ipairs(parent.children) do
        if child:IsShown() then
            if predicate(child) then return child end
            local match = find(child, predicate)
            if match then return match end
        end
    end
end
local function choose(label)
    local b = find(view, function(c) return c.caption and c.caption:GetText() == label end)
    stub.run(assert(b, label), 'OnClick')
end
local function point()
    return find(view, function(c) return c.kind == 'Button' and c.point ~= nil end)
end
SlashCmdList.SIDEQUESTRUNS('charts scholo')
assert(point().point.value == 800)
choose('Scales')
assert(point().point.value == 2)
stub.run(point(), 'OnEnter')
assert(find(view, function(c) return c.text and c.text:find('100 potential rep') end))
stub.run(point(), 'OnLeave')
local zero = find(view, function(c) return c.kind == 'Frame' and c:IsMouseEnabled() and c:GetScript('OnEnter') end)
stub.run(assert(zero), 'OnEnter')
assert(find(view, function(c) return c.text and c.text:find('Scales: 0   ·   1 of 2 runs (50.0%)',1,true) end))
assert(not point().marker:IsShown() and find(view, function(c) return c.marker and c.marker:IsShown() and c.point.value == 0 end))
stub.run(zero, 'OnLeave'); assert(point().dot:GetAlpha() == 1)
stub.run(point(), 'OnClick'); assert(entry('Rattlegore').entry[2] == '1:40')
click('Back'); assert(point().point.value == 2)
choose('Jumps'); assert(not point(), 'corrected jump must stay excluded')
choose('All'); choose('Boss kills'); assert(point().point.value == 3)
choose('Dungeons'); assert(not point() and entry('Scholomance').entry[2] == 2)
SlashCmdList.SIDEQUESTRUNS('charts brd'); choose('Coin')
assert(point().point.run.start == 5000 + 129*400)
click('Next'); assert(point().point.run.start == 5000 + 97*400)
stub.run(point(), 'OnClick'); click('Back'); assert(point().point.run.start == 5000 + 97*400)
stub.run(view, 'OnMouseWheel', 1); assert(point().point.run.start == 5000 + 129*400)
print('Run Stats: reconciliation, retention, routes, loot, rep, earnings and plugin navigation passed')
