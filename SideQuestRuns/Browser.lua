local addon, ns = ...
local api, panelKey = OneForAll_API, 'sidequest_runs'
local open, window, registered, request
local function clock(t)
    if not t then return '—' end
    t = math.floor(t + 0.5)
    if t >= 3600 then return ('%d:%02d:%02d'):format(t / 3600, t / 60 % 60, t % 60) end
    return ('%d:%02d'):format(t / 60, t % 60)
end
local function money(n)
    if not n then return '—' end
    if math.abs(n) < 100 then return math.floor(n) .. 'c' end
    return ('%.2fg'):format(n / 10000)
end
local function item(id)
    local name = ns.rewards[id] or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
    if not name and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return name or ('Item #' .. id)
end
local function ranking(map, metric)
    local list = {}
    for _, v in pairs(map) do list[#list + 1] = v end
    table.sort(list, function(a, b)
        local x, y = a[metric or 'n'] or 0, b[metric or 'n'] or 0
        if x == y then return a.name < b.name end
        return x > y
    end)
    return list
end
local function rewardText(t)
    return ('Scales %d    Stones: %d Corruptor  /  %d Invader  /  %d Minion    ·    %d possible rep'):format(
        t[13920] or 0, t[12843] or 0, t[12841] or 0, t[12840] or 0, ns.Potential(t))
end
local function rate(n, total) return total > 0 and ('%.1f%%'):format(n * 100 / total) or '—' end
local function plainColor(name)
    if name == 'accentText' then return 1, 0.82, 0.32 end
    if name == 'green' then return 0.32, 0.8, 0.59 end
    if name == 'text2' then return 0.76, 0.76, 0.77 end
    return 0.96, 0.96, 0.96
end
local function create(panel)
    local plane = SideQuestPlane and SideQuestPlane.IsActive() and SideQuestPlane
    local color = plane and plane.Color or plainColor
    local view = CreateFrame('Frame', nil, panel)
    view:SetPoint('TOPLEFT'); view:SetWidth(800)
    local key, filter, detail, boss, summary, runs, pooled, page, pageSize
    local tab, data, rows, tabs, filters, labels = 'Dungeons', {}, {}, {}, {}, {}
    local draw, render, change, load, chart, returnPage
    local function text(parent, x, y, width, size, align, role)
        local f = parent:CreateFontString(nil, 'OVERLAY', size >= 16 and 'GameFontNormalLarge' or 'GameFontHighlight')
        if plane then f:SetFont(plane.Font(size >= 14 and 'semibold' or 'medium'), size, '') end
        f:SetPoint('TOPLEFT', x, -y); f:SetSize(width, size + 7); f:SetJustifyH(align or 'LEFT'); f:SetWordWrap(false)
        f.role = role or 'text'; f:SetTextColor(color(f.role)); labels[#labels + 1] = f
        return f
    end
    local function rule(parent, y, width)
        local line = parent:CreateTexture(nil, 'BACKGROUND')
        line:SetPoint('TOPLEFT', 0, -y); line:SetSize(width, 1); line:SetColorTexture(0.55, 0.55, 0.6, 0.24)
    end
    local function button(x, y, width, label, action, parent)
        local b = CreateFrame('Button', nil, parent or view)
        b:SetPoint('TOPLEFT', x, -y); b:SetSize(width, 27)
        local hover = b:CreateTexture(nil, 'HIGHLIGHT'); hover:SetAllPoints(); hover:SetColorTexture(0.6,0.6,0.7,0.14)
        if label then
            b.caption = text(b, 0, 4, width, 12, 'CENTER', 'text2'); b.caption:SetText(label)
            b.line = b:CreateTexture(nil, 'ARTWORK'); b.line:SetPoint('BOTTOMLEFT'); b.line:SetSize(width, 2); b.line:Hide()
        end
        b:SetScript('OnClick', action)
        return b
    end
    local function selectButton(b, on)
        b.caption:SetTextColor(color(on and 'accentText' or 'text2'))
        b.line:SetColorTexture(color('accentText')); b.line:SetShown(on)
    end
    local title = text(view, 8, 2, 350, 18)
    local subtitle = text(view, 8, 34, 785, 13)
    local metrics = text(view, 8, 57, 786, 12, 'LEFT', 'text2')
    local note = text(view, 8, 81, 788, 12, 'LEFT', 'accentText')
    local back = button(365, 0, 94, 'Back', function()
        if detail or boss then detail, boss, page = nil, nil, returnPage; render()
        else key, filter, tab = nil, nil, 'Dungeons'; change() end
    end)
    local refresh = button(719, 109, 74, 'Refresh', function() load(key, filter, tab) end)
    refresh.caption.role = 'accentText'
    for i, choice in ipairs({'All', 'Final kills', 'Full clears', 'Jumps'}) do
        local value = ({false,'final','full','jump'})[i]
        filters[i] = button(463 + (i-1)*83, 0, 82, choice, function()
            filter = value or nil
            if value == 'jump' then
                key = 'scholo'
                if tab ~= 'Charts' then tab = 'Runs' end
            end
            change()
        end)
    end
    for i, name in ipairs({'Dungeons','Runs','Bosses','Loot','Party','Reputation','Charts'}) do
        tabs[name] = button(4 + (i-1)*96, 109, 94, name, function()
            tab = name
            if name == 'Dungeons' then key, filter = nil, nil end
            change()
        end)
    end
    rule(view, 136, 798)
    local mark = button(577, 109, 138, 'Mark jump', function()
        if not detail then return end
        local value = not detail.override and (detail.jump and 'regular' or 'jump') or nil
        ns.Mark(detail, value)
        summary = ns.Summary(runs, key, filter); render()
    end)
    local empty = text(view, 8, 192, 780, 14, 'CENTER', 'text2')
    local hint = text(view, 8, 0, 555, 12, 'LEFT', 'text2')
    local pos = text(view, 630, 0, 85, 12, 'CENTER')
    local prev = button(558, 0, 71, 'Previous', function() page = page - 1; draw() end)
    local nextPage = button(720, 0, 75, 'Next', function() page = page + 1; draw() end)
    local widths = {238,99,107,112,115,125}
    local function cells(parent, y, size, role)
        local list, x = {}, 0
        for i, width in ipairs(widths) do
            list[i] = text(parent, x + 8, y, width - 16, size, i == 1 and 'LEFT' or 'RIGHT', role)
            x = x + width
        end
        return list
    end
    local headings = cells(view, 143, 12, 'text2')
    local function put(fields, values)
        for i, f in ipairs(fields) do f:SetText(values[i] or '') end
    end
    local function inspectRun(run)
        returnPage, detail, page = page, run, 1
        render()
    end
    local function inspect(b)
        local d = b.entry
        if not d then return end
        if d.zone then key = d.zone; tab = 'Runs'; change()
        elseif d.run then inspectRun(d.run)
        elseif d.boss then returnPage, boss, page = page, d.boss, 1; render() end
    end
    local function tooltip(b)
        local d = b.entry
        if not d then return end
        GameTooltip:SetOwner(b, 'ANCHOR_RIGHT')
        if d.id then GameTooltip:SetHyperlink('item:' .. d.id)
        else GameTooltip:SetText(d[1]); if d.help then GameTooltip:AddLine(d.help, 1,1,1,true) end end
        GameTooltip:Show()
    end
    local function add(values)
        data[#data + 1] = values
    end
    draw = function()
        local plotting = tab == 'Charts' and not detail
        if plotting and not chart then
            chart = ns.NewCharts(view, {text=text, color=color, button=button, select=selectButton,
                clock=clock, money=money, subtitle=subtitle, metrics=metrics, note=note, hint=hint,
                inspect=inspectRun, reset=function() page = 1; draw() end})
        end
        if chart then chart:SetShown(plotting) end
        for _, f in ipairs(headings) do f:SetShown(not plotting) end
        local pages = plotting and chart:Prepare(summary) or math.max(1, math.ceil(#data / pageSize))
        page = math.max(1, math.min(pages, page))
        pos:SetText(page .. ' / ' .. pages); prev:SetEnabled(page > 1); nextPage:SetEnabled(page < pages)
        prev:SetAlpha(page > 1 and 1 or 0.45); nextPage:SetAlpha(page < pages and 1 or 0.45)
        empty:SetShown(not plotting and #data == 0)
        if plotting then chart:Draw(page, view:GetHeight()) end
        for i, row in ipairs(rows) do
            local d = data[(page-1)*pageSize+i]
            row.entry = d
            row:SetShown(d ~= nil and i <= pageSize)
            if d and i <= pageSize then
                if d.id then d[1] = item(d.id) end
                put(row.cells, d)
                row.cells[1]:SetTextColor(color((d.zone or d.run or d.boss) and 'accentText' or 'text'))
            end
        end
    end
    local function layout()
        local scale = math.min(1, math.max(0.5, panel:GetWidth()/800))
        if panel:GetHeight() > 0 then scale = math.min(scale, panel:GetHeight()/396) end
        local h = math.max(396, panel:GetHeight()/scale)
        view:SetScale(scale); view:SetHeight(h)
        pageSize = math.max(1, math.floor((h-206)/27))
        for i = #rows+1, pageSize do
            local row = button(0, 169+(i-1)*27, 796, nil, inspect)
            row.cells = cells(row, 4, 12); rule(row, 26, 796)
            row:SetScript('OnEnter', tooltip); row:SetScript('OnLeave', function() GameTooltip:Hide() end)
            rows[i] = row
        end
        for f, x in pairs({[prev]=558, [nextPage]=720, [pos]=630, [hint]=8}) do
            f:SetPoint('TOPLEFT', view, 'TOPLEFT', x, -h+(f.caption and 29 or 25))
        end
        if page then draw() end
    end
    view:EnableMouseWheel(true)
    view:SetScript('OnMouseWheel', function(_, d) page = page + (d < 0 and 1 or -1); draw() end)
    view:RegisterEvent('ITEM_DATA_LOAD_RESULT')
    view:SetScript('OnEvent', function(_, _, id, success)
        if not success or not view:IsVisible() then return end
        for _, row in ipairs(rows) do
            if row.entry and row.entry.id == id then
                local name = C_Item.GetItemNameByID(id)
                if name then row.cells[1]:SetText(name) end
            end
        end
    end)
    panel:SetScript('OnSizeChanged', layout)
    local function header(cols, message)
        put(headings, cols); hint:SetText(message)
    end
    local function lootRows(entries, n)
        local sorted = {}
        for id, times in pairs(entries or {}) do sorted[#sorted+1] = {name=id, n=times} end
        for _, v in ipairs(ranking(sorted)) do add({'', v.n, n, rate(v.n, n), id=v.name}) end
    end
    render = function()
        wipe(data)
        local s = summary
        local selected = detail ~= nil or boss ~= nil
        title:SetText(detail and ns.Name(detail.key) or boss and boss.name or key and ns.Name(key) or 'Dungeon & raid history')
        back:SetShown(selected or key ~= nil)
        for name, b in pairs(tabs) do selectButton(b, not selected and name == tab) end
        for i, b in ipairs(filters) do selectButton(b, i == (filter=='final' and 2 or filter=='full' and 3 or filter=='jump' and 4 or 1)) end
        local editing = detail and detail.key == 'scholo' or false
        tabs.Charts:SetShown(not editing)
        mark:SetShown(editing)
        if not selected and tab == 'Charts' then draw(); return end
        empty:SetText('No matching history. Enable OneForAll or DungeonJournal and enter a dungeon.')
        subtitle:SetText(('%d logged    ·    %d final kills    ·    %d full clears    ·    %d Scholo jumps    ·    Best %s    Avg %s    Worst %s'):format(
            s.n, s.final or 0, s.full or 0, s.jump or 0, clock(s.best), clock(s.avg), clock(s.worst)))
        metrics:SetText(('Coin %s    ·    %s / run    ·    %s / hour    ·    %d runs with coin records'):format(
            money(s.gold), money(s.perRun), money(s.rate), s.paid or 0))
        note:SetText((not key or s.items[13920] or s.items[12843] or s.items[12841] or s.items[12840])
            and rewardText(s.items) or ('%d runs with personal loot records'):format(s.tracked))
        if detail then
            local r = detail
            mark.caption:SetText(r.override and 'Reset route' or r.jump and 'Not a jump' or 'Mark jump')
            subtitle:SetText(('%s    ·    %s    ·    %s    ·    %s bosses    ·    %s trash    ·    %s deaths'):format(
                date('%d %b %Y  %H:%M', r.start), r.label, clock(r.clearTime or r.elapsed), r.recordedKills or '—', r.trash or '—', r.deaths or '—'))
            if r.net then
                metrics:SetText(('Coin %s    ·    Sales %s    ·    Costs %s    ·    Net %s    ·    Est. %s'):format(
                    money(r.gold), money(r.sales), money(r.expenses), money(r.net), money(r.estimated)))
            else
                metrics:SetText(('Coin %s    ·    %s / hour'):format(money(r.gold), money(r.gold and r.elapsed > 0 and r.gold * 3600 / r.elapsed)))
            end
            note:SetText(r.rep['Argent Dawn'] and ('Argent Dawn  +%d    ·    '):format(r.rep['Argent Dawn']) .. rewardText(r.items)
                or next(r.items) and rewardText(r.items) or 'No personal drops recorded.')
            header({'Boss', 'Kill time', 'Rolls seen'}, r.likely and 'Jump? Rattlegore first, no Kirtonos or Jandice, then Ras and Gandling.' or 'Kill times are measured from the first kill. Scroll for loot and party.')
            local order = {}
            for name, t in pairs(r.kills) do order[#order+1] = {name=name, n=-t} end
            for _, v in ipairs(ranking(order)) do
                local count = 0
                for _ in pairs(r.bossLoot[v.name] or {}) do count = count + 1 end
                add({v.name, clock(-v.n), count > 0 and count or '—'})
            end
            for name, n in pairs(r.rep) do add({name, '+' .. n, 'Reputation'}) end
            for name in pairs(r.party) do add({name, 'Party'}) end
            for id, n in pairs(r.items) do add({'', '×' .. n, 'Looted', id=id}) end
            local logs = {}
            for _, pair in ipairs({{'ofa','OneForAll'}, {'fdj','Journal'}, {'polestar','Polestar'}, {'pace','Pace'}, {'sessions','Archive'}}) do
                if r[pair[1]] then logs[#logs+1] = pair[2] end
            end
            add({'Sources', unpack(logs)})
        elseif boss then
            header({'Observed item', 'Seen', 'Samples', 'Seen rate'}, 'Samples are kills with loot observations, not all kills. Hover for item details.')
            empty:SetText('No loot records linked to this boss.')
            subtitle:SetText(('%d recorded kills    ·    %s with loot observations    ·    DBM kills: %s'):format(boss.n, boss.samples or 0, boss.dbm or '—'))
            metrics:SetText('Group loot can include lost rolls. A missing record does not mean nothing dropped.')
            note:SetText(''); lootRows(boss.loot, boss.samples or 0)
        elseif tab == 'Dungeons' then
            header({'Dungeon or raid', 'Logged', 'Final kills', 'Full clears', 'Avg clear', 'Coin / run'}, 'Select a dungeon to see its runs. Final kills include shortcuts.')
            for _, v in ipairs(ranking(s.zones)) do
                add({ns.Name(v.name), v.n, v.final or 0, v.full or 0, clock(v.avg), money(v.perRun), zone=v.name,
                    help=('Best %s   Worst %s   Coin / hour %s'):format(clock(v.best), clock(v.worst), money(v.rate))})
            end
        elseif tab == 'Runs' then
            header({'Dungeon or raid', 'Date', 'Route', 'Time', 'Coin', 'Boss kills'}, 'Select a run for details. Jump? means the route was inferred.')
            for _, r in ipairs(s.list) do
                add({ns.Name(r.key), date('%d %b %H:%M',r.start), r.label, clock(r.clearTime or r.elapsed), money(r.gold), r.recordedKills or '—', run=r,
                    help=('%s elapsed · %s / hour'):format(clock(r.elapsed), money(r.gold and r.elapsed>0 and r.gold*3600/r.elapsed))})
            end
        elseif tab == 'Bosses' then
            header({'Boss', 'Kills', 'DBM', 'Fastest', 'Last kill', 'Loot samples'}, 'Select a boss for observed drops. DBM totals are separate, not added to kills.')
            for _, b in ipairs(ranking(s.bosses)) do
                add({b.name, b.n, b.dbm or '—', clock(b.fastest), b.latest and date('%d %b %Y',b.latest) or '—', b.samples or '—', boss=b})
            end
        elseif tab == 'Loot' then
            header({'Your loot', 'Quantity', 'Runs seen', 'Logged runs', 'Seen rate', 'Avg / log'}, 'Rates and averages use personal loot logs only. Select Bosses for group drops.')
            for _, v in ipairs(ranking(s.loot)) do
                add({'', s.items[v.name], v.n, s.tracked, rate(v.seen or 0,s.tracked),
                    s.tracked > 0 and ('%.2f'):format((v.quantity or 0)/s.tracked) or '—', id=v.name})
            end
        elseif tab == 'Party' then
            header({'Player', 'Together', 'Final kills', 'Full clears', 'Best', 'Avg clear'}, 'Each party member counts once per run. Older logs may only contain first names.')
            for _, v in ipairs(ranking(s.mates)) do add({v.name,v.n,v.final or 0,v.full or 0,clock(v.best),clock(v.avg)}) end
        else
            header({'Faction or item', 'Earned', 'Looted', 'Runs seen', 'Rep value', 'Avg / log'}, 'Item values assume complete turn-ins and using the tokens. Not added to earned rep.')
            for name, n in pairs(s.rep) do add({name, '+' .. n}) end
            for _, id in ipairs({13920,12843,12841,12840}) do
                local n = s.items[id] or 0
                local v = s.loot[id] or {}
                add({ns.rewards[id], '—', n, v.n or 0, ns.Potential({[id]=n}),
                    s.tracked > 0 and ('%.2f'):format((v.quantity or 0)/s.tracked) or '—', id=id})
            end
            metrics:SetText(('%d of %d runs have personal loot logs. Healthy Dragon Scales are worth 50 base rep each.'):format(s.tracked, s.n))
            note:SetText('Turn-in value is potential reputation, not proof of redemption.')
        end
        if #pooled > 0 and not key and tab == 'Dungeons' then
            hint:SetText(('%d archived sessions span resets. Their profit is excluded. Select a dungeon for runs.'):format(#pooled))
        end
        draw()
    end
    change = function()
        detail, boss, page = nil, nil, 1
        summary = ns.Summary(runs, key, filter); render()
    end
    load = function(zone, mode, chosen)
        ns.Refresh(); runs, pooled = ns.History()
        key, filter, tab = zone, mode, chosen or (zone and 'Runs' or 'Dungeons'); change()
    end
    layout()
    panel:SetScript('OnShow', function()
        if not request then load(key, filter, tab) end
    end)
    if plane then plane.OnThemeChanged(function()
        for _, f in ipairs(labels) do f:SetTextColor(color(f.role)) end
        if summary then render() end
    end) end
    open = load
    if not request then load() end
end
if api and api.RegisterPanel then
    registered = api.RegisterPanel({addon=addon, key=panelKey, label='Run Stats', icon='Interface\\Icons\\INV_Misc_PocketWatch_01',
        desc='Dungeon and raid history, clears, jump runs, bosses, loot, reputation and gold.', create=create})
end
local function standalone()
    if not window then
        window = CreateFrame('Frame', 'SideQuestRunsWindow', UIParent)
        window:SetSize(832,540); window:SetPoint('CENTER'); window:SetFrameStrata('DIALOG')
        window:SetClampedToScreen(true); window:SetMovable(true); window:EnableMouse(true); window:RegisterForDrag('LeftButton')
        window:SetScript('OnDragStart', window.StartMoving); window:SetScript('OnDragStop', window.StopMovingOrSizing)
        if SideQuestPlane and SideQuestPlane.IsActive() then SideQuestPlane.SkinCard(window)
        else local bg = window:CreateTexture(nil, 'BACKGROUND'); bg:SetAllPoints(); bg:SetColorTexture(0.08,0.08,0.09,0.98) end
        local x = CreateFrame('Button',nil,window,'UIPanelCloseButton'); x:SetPoint('TOPRIGHT')
        local content = CreateFrame('Frame',nil,window); content:SetSize(800,496); content:SetPoint('BOTTOM',0,12)
        create(content)
        UISpecialFrames[#UISpecialFrames+1] = 'SideQuestRunsWindow'
    end
    window:Show()
end
SLASH_SIDEQUESTRUNS1 = '/sqruns'
SlashCmdList.SIDEQUESTRUNS = function(msg)
    local query = msg:lower():match('^%s*(.-)%s*$')
    local charts = query == 'charts' or query:match('^charts%s+')
    if charts then query = query:gsub('^charts%s*', '') end
    local jumps = query == 'jump' or query == 'jumps'
    local target = jumps and 'scholo' or query ~= '' and ns.Key(query) or nil
    request = true
    if not registered or (not api.OpenPanel(panelKey) and not open) then standalone() end
    request = nil
    if open then open(target, jumps and 'jump' or nil, charts and 'Charts' or nil) end
end
