local _, ns = ...

-- Summary.list is newest first. Only include observations with a meaningful
-- denominator: a missing loot or boss log isn't a zero.
local metrics = {
    { 'Clear time', 'time', function(r) return r.clearTime end, 'Finish a run with a recorded final boss to chart clear times.' },
    { 'Coin', 'gold', function(r) return r.gold end, 'No coin records for this selection.' },
    { 'Coin / hr', 'gold', function(r) if r.gold and r.elapsed > 0 then return r.gold * 3600 / r.elapsed end end,
        'Hourly rates need both coin and elapsed time.' },
    { 'Boss kills', 'count', function(r) return r.recordedKills end, 'No boss records for this selection.' },
    { 'Deaths', 'count', function(r) return r.deaths end, 'No death counts for this selection.' },
    { 'Argent Dawn', 'count', function(r) return r.rep['Argent Dawn'] end, 'No recorded Argent Dawn gains. Try Scholomance or Stratholme.' },
    { 'Stones', 'count', function(r)
        if r.catalogued then return (r.items[12843] or 0) + (r.items[12841] or 0) + (r.items[12840] or 0) end
    end, 'Scourgestones need personal loot records.' },
    { 'Scales', 'count', function(r) if r.catalogued then return r.items[13920] or 0 end end,
        'Healthy Dragon Scales need personal loot records. Try Scholomance.' },
}
local window, capacity = 5, 32

function ns.Trend(list, metric)
    local spec = metrics[metric]
    local points, sorted, total, rolling = {}, {}, 0, 0
    for i = #list, 1, -1 do
        local run = list[i]
        local value = spec[3](run)
        if value then
            local n = #points + 1
            total, rolling = total + value, rolling + value
            if n > window then rolling = rolling - points[n-window].value end
            points[n] = {run=run, value=value, mean=n >= window and rolling / window or nil}
            sorted[n] = value
        end
    end
    local n = #points
    local series = {points=points, pages=math.max(1, math.ceil(n / capacity)), total=total}
    if n == 0 then return series end
    table.sort(sorted)
    local function percentile(p)
        local index = 1 + p * (n-1)
        local lower = math.floor(index)
        return sorted[lower] + (sorted[math.ceil(index)] - sorted[lower]) * (index-lower)
    end
    series.low, series.high, series.avg = sorted[1], sorted[n], total / n
    series.q1, series.median, series.q3, series.p90 = percentile(0.25), percentile(0.5), percentile(0.75), percentile(0.9)
    -- Align the histogram with the trend's Y axis. Centre small integer counts
    -- within their own bins; continuous metrics have six equal-width ranges.
    local discrete = spec[2] == 'count' and series.high - series.low < 6
    local bins = discrete and series.high - series.low + 1 or 6
    local unit = spec[2] == 'gold' and 100 or 1
    local step = math.max(1, math.ceil((series.high-series.low) / (bins*unit))) * unit
    local floor = discrete and series.low - 0.5 or series.low
    if not discrete and series.high == series.low then
        floor = series.low - 3 * step
        if series.low >= 0 then floor = math.max(0, floor) end
    end
    series.floor, series.step, series.bins, series.peak = floor, step, {}, 0
    for i = 1, bins do series.bins[i] = 0 end
    for _, point in ipairs(points) do
        local bin = math.min(bins, math.floor((point.value - floor) / step) + 1)
        point.bin = bin
        series.bins[bin] = series.bins[bin] + 1
        series.peak = math.max(series.peak, series.bins[bin])
    end
    series.discrete = discrete
    return series
end

-- The plot is a fixed pool of up to 32 interactive columns. Changing pages
-- never changes the scale, restarts the moving average or creates more frames.
function ns.NewCharts(view, ui)
    local chart = CreateFrame('Frame', nil, view)
    chart:SetPoint('TOPLEFT'); chart:SetWidth(800)
    local plot = CreateFrame('Frame', nil, chart)
    plot:SetPoint('TOPLEFT', 0, -207); plot:SetWidth(800)
    local left, width, right = 83, 520, 627
    local text, color = ui.text, ui.color
    local selectors, columns, bars, labels, guides = {}, {}, {}, {}, {}
    local metric, series, summary = 1
    local function fmt(value)
        if metric == 1 then return ui.clock(value) end
        if metrics[metric][2] == 'gold' then return ui.money(value) end
        return (('%.2f'):format(value):gsub('0+$', ''):gsub('%.$', ''))
    end
    local function box(texture, x, y, w, h, role, alpha)
        local r, g, b = color(role)
        texture:SetColorTexture(r, g, b, alpha or 1)
        texture:SetPoint('TOPLEFT', plot, 'TOPLEFT', x, -y)
        texture:SetSize(w, h); texture:Show()
    end
    local function segment(line, x1, y1, x2, y2, role, thickness)
        line:SetColorTexture(color(role)); line:SetThickness(thickness)
        line:SetStartPoint('TOPLEFT', plot, x1, -y1); line:SetEndPoint('TOPLEFT', plot, x2, -y2); line:Show()
    end
    local band = plot:CreateTexture(nil, 'BACKGROUND')
    local cursor = plot:CreateTexture(nil, 'ARTWORK')
    local median = plot:CreateTexture(nil, 'BORDER')
    local first = text(plot, left, 0, 180, 12, 'LEFT', 'text2')
    local last = text(plot, left+width-180, 0, 180, 12, 'RIGHT', 'text2')
    local middle = text(plot, left+180, 0, width-360, 12, 'CENTER', 'text2')
    local legend = text(plot, left, -34, 150, 12, 'LEFT', 'accentText')
    local average = text(plot, left+150, -34, 154, 12, 'LEFT', 'green')
    local spread = text(plot, left+304, -34, 220, 12, 'RIGHT', 'text2')
    local profile = text(plot, right, -34, 165, 12, 'LEFT', 'text2')
    profile:SetText('Runs by range')
    local missing = text(chart, 6, 195, 788, 13, 'CENTER', 'text2')
    for i = 1, 7 do
        labels[i] = text(plot, 0, 0, left-12, 12, 'RIGHT', 'text2')
        guides[i] = plot:CreateTexture(nil, 'BACKGROUND')
        if i <= 6 then
            bars[i] = {fill=plot:CreateTexture(nil, 'ARTWORK'), label=text(plot, right+125, 0, 39, 12, 'RIGHT')}
        end
    end
    local function highlight(bin, matchRuns)
        for i = 1, #series.bins do bars[i].fill:SetAlpha(i == bin and 1 or 0.48) end
        for _, c in ipairs(columns) do
            if c:IsShown() then
                local match = matchRuns and c.point.bin == bin
                c.dot:SetAlpha((not matchRuns or match) and 1 or 0.25)
                c.line:SetAlpha(matchRuns and 0.28 or 1)
                c.mean:SetAlpha(matchRuns and 0.28 or 1)
                c.marker:SetShown(match)
            end
        end
    end
    local function focus(point, hover)
        if not point then return end
        local r = point.run
        local label = ('%s   ·   %s   ·   %s   ·   %s %s'):format(date('%d %b %Y  %H:%M', r.start),
            ns.Name(r.key), r.label, metrics[metric][1], fmt(point.value))
        if point.mean then label = label .. '   ·   5-run avg ' .. fmt(point.mean) end
        if metric == 7 then
            label = label .. ('   ·   %d Corruptor / %d Invader / %d Minion'):format(r.items[12843] or 0, r.items[12841] or 0, r.items[12840] or 0)
        elseif metric == 8 then label = label .. '   ·   ' .. point.value * 50 .. ' potential rep' end
        ui.note:SetText(label)
        highlight(point.bin, false)
        cursor:SetShown(hover)
    end
    local function restore()
        if chart:IsVisible() then focus(chart.latest, false) end
    end
    for i, bar in ipairs(bars) do
        bar.hit = CreateFrame('Frame', nil, plot)
        bar.hit:EnableMouse(true)
        bar.hit:SetScript('OnLeave', restore)
        bar.hit:SetScript('OnEnter', function()
            local qty, n = series.bins[i], #series.points
            local low = series.floor + (i-1)*series.step
            local range
            if series.discrete then range = fmt(low+0.5)
            elseif i == #series.bins then range = fmt(low) .. ' to ' .. fmt(low+series.step)
            else range = fmt(low) .. ' to under ' .. fmt(low+series.step) end
            ui.note:SetText(('%s: %s   ·   %d of %d runs (%.1f%%)   ·   Matching runs highlighted on this page'):format(
                metrics[metric][1], range, qty, n, qty*100/n))
            highlight(i, true)
        end)
    end
    local function column(i)
        local c = CreateFrame('Button', nil, plot)
        c.line, c.mean = plot:CreateLine(nil, 'ARTWORK'), plot:CreateLine(nil, 'OVERLAY')
        c.dot = plot:CreateTexture(nil, 'OVERLAY')
        c.marker = plot:CreateTexture(nil, 'ARTWORK')
        c:SetScript('OnEnter', function()
            box(cursor, c.x, 0, 1, plot:GetHeight(), 'text2', 0.75)
            focus(c.point, true)
        end)
        c:SetScript('OnLeave', restore)
        c:SetScript('OnClick', function() ui.inspect(c.point.run) end)
        columns[i] = c
        return c
    end
    for i, spec in ipairs(metrics) do
        selectors[i] = ui.button(4+(i-1)*99, 141, 97, spec[1], function()
            if metric ~= i then metric = i; ui.reset() end
        end, chart)
    end
    function chart:Prepare(s)
        if summary ~= s or self.metric ~= metric then
            summary, self.metric = s, metric
            series = ns.Trend(s.list, metric)
        end
        return series.pages
    end
    function chart:Draw(page, height)
        self:SetHeight(height)
        local spec, points = metrics[metric], series.points
        local n = #points
        for i, b in ipairs(selectors) do ui.select(b, i == metric) end
        plot:SetShown(n > 0); missing:SetShown(n == 0)
        if n == 0 then
            ui.subtitle:SetText(('%s    ·    No observations in %d runs'):format(spec[1], summary.n))
            self.latest = nil
            missing:SetText(spec[4]); ui.metrics:SetText(''); ui.note:SetText(''); ui.hint:SetText('Try another metric or change the run filter.')
            return
        end
        local h = height - 274
        plot:SetHeight(h)
        local stop = n - (page-1) * capacity
        local start = math.max(1, stop-capacity+1)
        local count, bins = stop-start+1, #series.bins
        local dx, dy = width / count, h / bins
        local function y(v) return h - (v-series.floor) / series.step * dy end
        local function stamp(p) return date('%d %b %Y', p.run.start) end
        ui.subtitle:SetText(('%s    ·    %d of %d runs recorded    ·    Mean %s    ·    Median %s    ·    P90 %s'):format(
            spec[1], n, summary.n, fmt(series.avg), fmt(series.median), fmt(series.p90)))
        ui.metrics:SetText(('Low %s    ·    High %s    ·    Middle 50%%   %s – %s    ·    %s'):format(
            fmt(series.low), fmt(series.high), fmt(series.q1), fmt(series.q3), metric == 3 and 'Rates use elapsed time' or 'Total ' .. fmt(series.total)))
        ui.hint:SetText('Hover a bar to find matching runs. Click a point for splits and loot.' ..
            (series.pages > 1 and ' Scroll to page.' or ''))
        legend:SetText('Individual runs'); average:SetText(stop > math.max(start, window) and '5-run average' or '')
        spread:SetText('Shaded: middle 50%')
        first:SetPoint('TOPLEFT', left, -h-10); first:SetText(stamp(points[start]))
        middle:SetPoint('TOPLEFT', left+180, -h-10); middle:SetText(('Runs %d–%d of %d'):format(start, stop, n))
        last:SetPoint('TOPLEFT', left+width-180, -h-10); last:SetText(count > 1 and stamp(points[stop]) or '')
        box(band, left, y(series.q3), width, math.max(1, y(series.q1)-y(series.q3)), 'accentText', 0.12)
        box(median, left, y(series.median), width, 1, 'accentText', 0.5)
        for i, label in ipairs(labels) do
            local shown = i <= bins + (series.discrete and 0 or 1)
            local offset = i-1 + (series.discrete and 0.5 or 0)
            local top = h - offset*dy
            local tick = shown and (dy >= 20 or i%2 == 1)
            label:SetShown(tick); guides[i]:SetShown(shown)
            if shown then
                label:SetPoint('TOPLEFT', 0, -top+9); label:SetText(fmt(series.floor + offset*series.step))
                box(guides[i], left, top, width, 1, 'text2', 0.2)
            end
        end
        for i, bar in ipairs(bars) do
            local qty = series.bins[i]
            bar.label:SetShown(qty ~= nil); bar.hit:SetShown(qty ~= nil); bar.fill:Hide()
            if qty then
                local centre = h - (i-0.5)*dy
                bar.hit:SetPoint('TOPLEFT', right, -centre+dy/2); bar.hit:SetSize(165, dy)
                local bh = math.min(34, dy*0.7)
                if qty > 0 then box(bar.fill, right, centre-bh/2, 122*qty/series.peak, bh, 'accentText') end
                bar.label:SetPoint('TOPLEFT', right+125, -centre+9); bar.label:SetText(qty)
            end
        end
        for i = 1, math.max(#columns, count) do
            local c = columns[i] or column(i)
            c:Hide(); c.line:Hide(); c.dot:Hide(); c.mean:Hide(); c.marker:Hide()
            if i <= count then
                local point = points[start+i-1]
                local x, top = left+(i-0.5)*dx, y(point.value)
                c.point, c.x = point, x
                c:SetPoint('TOPLEFT', x-dx/2, 6); c:SetSize(dx, h+12); c:Show()
                local size = i == count and 8 or 5
                box(c.dot, x-size/2, top-size/2, size, size, 'accentText')
                box(c.marker, x-6, top-6, 12, 12, 'accentText', 0.38)
                if i > 1 then
                    local prev = points[start+i-2]
                    segment(c.line, x-dx, y(prev.value), x, top, 'accentText', 1.6)
                    if prev.mean then segment(c.mean, x-dx, y(prev.mean), x, y(point.mean), 'green', 2.5) end
                end
            end
        end
        self.latest = points[stop]
        focus(self.latest, false)
    end
    return chart
end
