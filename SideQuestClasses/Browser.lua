local addon, ns = ...
local api, key = OneForAll_API, "sidequest_classes"
if not (api and api.RegisterPanel and api.GetBisSpecs and api.GetBisList) then
    print("OneForAll Extensions: Class Browser: update OneForAll to enable gear lists.")
    return
end

local classes = { "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior" }
local slots = {
    { "head", "Head" }, { "neck", "Neck" }, { "shoulder", "Shoulders" }, { "back", "Back" },
    { "chest", "Chest" }, { "wrist", "Wrists" }, { "hands", "Hands" }, { "waist", "Waist" },
    { "legs", "Legs" }, { "feet", "Feet" }, { "finger1", "Ring 1" }, { "finger2", "Ring 2" },
    { "trinket1", "Trinket 1" }, { "trinket2", "Trinket 2" }, { "weapon", "Weapon" },
    { "offhand", "Off hand" }, { "ranged", "Ranged" },
}
local itemInfo = C_Item.GetItemInfo or GetItemInfo
local class, selectClass, dungeon, picking
local mine = true
local pageSize = 16

local function create(panel)
    local plane = SideQuestPlane and SideQuestPlane.IsActive() and SideQuestPlane
    local spec, tier, slot = nil, "preraid", 1
    local list, tabs, specs, best, ranked = {}, {}, {}, {}, {}
    local choices, drops, targets, pending, page = {}, {}, {}, {}, 1
    local refresh
    local failed = {}

    local function text(parent, label, x, y, template)
        local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        fs:SetText(label)
        return fs
    end

    local function button(x, y, width, height)
        local b = CreateFrame("Button", nil, panel)
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(width, height)
        local hover = b:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(0.65, 0.65, 0.75, 0.16)
        b.selection = b:CreateTexture(nil, "BACKGROUND")
        b.selection:SetAllPoints()
        b.selection:Hide()
        return b
    end

    local function tab(label, x, y, width, click)
        local b = button(x, y, width, 28)
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.label:SetPoint("CENTER")
        b.label:SetText(label)
        b:SetScript("OnClick", click)
        tabs[#tabs + 1] = b
        return b
    end

    local function selectButton(b, selected)
        local r, g, blue = 1, 0.82, 0.2
        if plane then r, g, blue = plane.Color("accentText") end
        b.selection:SetColorTexture(r, g, blue, 0.18)
        b.selection:SetShown(selected)
        if selected then b.label:SetTextColor(r, g, blue)
        elseif plane then b.label:SetTextColor(plane.Color("text"))
        else b.label:SetTextColor(0.94, 0.92, 0.87) end
    end

    local function sourceLines(s)
        GameTooltip:AddLine(s.text, 1, 0.82, 0.2, true)
        if s.place then GameTooltip:AddLine(s.place, 1, 1, 1, true) end
        if s.note then GameTooltip:AddLine(s.note, 1, 0.4, 0.4, true) end
    end

    local function tooltip(b)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. b.id)
        if b.drop then GameTooltip:AddLine(b.drop.source, 1, 0.82, 0.2, true)
        elseif b.source and b.source.from then sourceLines(b.source.from) end
        GameTooltip:Show()
    end

    local function itemRow(x, y, width, label, inset, height)
        local b = button(x, y, width, height or 24)
        b.label = text(b, label, 6, height and -10 or -5, "GameFontHighlightSmall")
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("LEFT", inset, 0)
        b.icon:SetSize(20, 20)
        b.name = text(b, "", inset + 26, height and -3 or -5)
        b.name:SetWidth(width - inset - 32)
        b:SetScript("OnEnter", tooltip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end

    -- Where the item comes from, on the row: a link when a click can open the quest, boss, recipe or map.
    local function paintSource(b, hover)
        local r, g, blue = 0.62, 0.62, 0.66
        if hover then r, g, blue = 1, 1, 1
        elseif b.go then
            r, g, blue = 1, 0.82, 0.2
            if plane then r, g, blue = plane.Color("accentText") end
        end
        b.text:SetTextColor(r, g, blue)
    end
    local function sourceLink(row, x, y, width)
        local b = CreateFrame("Button", nil, row)
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(width, 15)
        b.text = text(b, "", 0, -1, "GameFontHighlightSmall")
        b.text:SetWidth(width)
        b:SetScript("OnClick", function()
            if IsModifiedClick() or not b.go then row:Click() else b.go() end
        end)
        b:SetScript("OnEnter", function()
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
            sourceLines(b.from)
            if b.go then
                paintSource(b, true)
                GameTooltip:AddLine(b.hint, 0.4, 1, 0.4)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() paintSource(b); GameTooltip:Hide() end)
        row.source = b
    end
    local function setSource(row, source, label)
        local b = row.source
        b.from, b.go, b.hint = source, nil, nil
        b:SetShown(source ~= nil)
        if not source then return end
        b.go, b.hint = ns.SourceAction(source)
        b.text:SetText(label or source.text)
        paintSource(b)
    end

    local function paintItem(b)
        local name, link, quality, _, _, _, _, _, _, icon = itemInfo(b.id)
        b.link = link
        b.name:SetText(name or (b.drop and b.drop.name) or ("Item #" .. b.id))
        b.icon:SetTexture(icon or C_Item.GetItemIconByID(b.id) or 134400)
        local c = ITEM_QUALITY_COLORS[quality or (b.drop and b.drop.quality)] or ITEM_QUALITY_COLORS[1]
        if plane then b.name:SetTextColor(plane.Readable(c.r, c.g, c.b))
        else b.name:SetTextColor(c.r, c.g, c.b) end
    end

    local function setItem(b, id)
        b.id = id
        b:SetShown(id ~= nil)
        if not id then return end
        paintItem(b)
        if not b.link and not pending[id] and not failed[id] then C_Item.RequestLoadItemDataByID(id) end
    end

    local queued
    local function updateSoon()
        if queued or not panel:IsVisible() or not dungeon or picking or not mine then return end
        queued = true
        C_Timer.After(0.15, function()
            queued = nil
            if panel:IsVisible() and dungeon and not picking and mine then refresh() end
        end)
    end
    panel:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    panel:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    panel:RegisterEvent("BAG_UPDATE_DELAYED")
    panel:RegisterEvent("QUEST_TURNED_IN")
    panel:RegisterEvent("TRAIT_CONFIG_UPDATED")
    panel:SetScript("OnEvent", function(_, event, id, success)
        if event ~= "GET_ITEM_INFO_RECEIVED" then updateSoon(); return end
        if success then failed[id] = nil end
        if pending[id] then
            pending[id] = nil
            if not success then failed[id] = true end
            if success or not next(pending) then updateSoon() end
        end
        if not success then return end
        for _, b in ipairs(best) do if b.id == id and not b.link then paintItem(b) end end
        for _, b in ipairs(ranked) do if b.id == id and not b.link then paintItem(b) end end
        for _, b in ipairs(drops) do if b.id == id and not b.link then paintItem(b) end end
    end)

    local function action(label, x, y, width, click)
        local b = button(x, y, width, 26)
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        b.label:SetPoint("CENTER")
        b.label:SetWidth(width - 6)
        b.label:SetWordWrap(false)
        b.label:SetText(label)
        b:SetScript("OnClick", click)
        return b
    end
    local picker = action("", 4, -67, 280, function()
        picking = not picking
        refresh()
    end)
    local journal = action("Open journal", 692, -67, 112, function() api.OpenDungeon(dungeon.name) end)
    local alerts
    if ns.SetAlerts then
        alerts = action("", 634, -506, 170, function() ns.SetAlerts(not ns.AlertsOn()) end)
        function ns.AlertsChanged()
            alerts.label:SetText("BiS drop alerts: " .. (ns.AlertsOn() and "On" or "Off"))
            selectButton(alerts, ns.AlertsOn())
        end
        alerts:SetScript("OnEnter", function()
            GameTooltip:SetOwner(alerts, "ANCHOR_TOP")
            GameTooltip:AddLine("A big warning and sound when the top pre-raid item for your spec drops and you don't have it.",
                1, 1, 1, true)
            GameTooltip:AddLine("Only you see and hear it. /sqbis test plays one.", 0.62, 0.62, 0.66, true)
            GameTooltip:Show()
        end)
        alerts:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    local title = text(panel, "", 298, -74, "GameFontNormal")
    local heading = text(panel, "", 522, -74, "GameFontNormal")
    local hint = text(panel, "", 10, -513, "GameFontHighlightSmall")
    local empty = text(panel, "", 10, -130)
    local function choose(b)
        dungeon, picking, page = b.dungeon, false, 1
        refresh()
    end
    local function populatePicker()
        if #choices > 0 then return end
        local all = ns.Dungeons()
        local height = math.min(30, math.floor(402 / math.ceil((#all + 1) / 3)))
        for i = 0, #all do
            local d = all[i]
            local label = d and ((d.raid and "Raid" or d.level) .. "   " .. d.name) or "All sources"
            local b = action(label, 4 + (i % 3) * 268, -98 - math.floor(i / 3) * height, 264, choose)
            b.label:SetJustifyH("LEFT")
            b:SetHeight(height - 2)
            b.dungeon = d
            choices[#choices + 1] = b
        end
    end

    local showSlot
    local function clickItem(b)
        if IsModifiedClick() then
            if b.link then HandleModifiedItemClick(b.link) end
        elseif b.slot and b.slot ~= slot then
            slot = b.slot
            showSlot()
        end
    end

    showSlot = function()
        local ids = list[slots[slot][1]]
        heading:SetText(ids and (slots[slot][2] .. "  /  Ranked choices") or "")
        for i, b in ipairs(best) do selectButton(b, slot == i) end
        for i = 1, math.max(#ranked, ids and #ids or 0) do
            if not ranked[i] then
                -- Two lines each: OneForAll ranks up to 12 items per slot, which just fits.
                local b = itemRow(500, -96 - (i - 1) * 34, 304, i == 1 and "BiS" or tostring(i), 36, 33)
                sourceLink(b, 62, -17, 238)
                b:SetScript("OnClick", clickItem)
                ranked[i] = b
            end
            local id = ids and ids[i]
            setItem(ranked[i], id)
            local s = id and ns.Source(id)
            setSource(ranked[i], s, s and s.zone and (s.text .. " - " .. s.zone))
        end
    end

    for i, entry in ipairs(slots) do
        local b = itemRow(4, -96 - (i - 1) * 24, 484, entry[2], 78)
        b.name:SetWidth(190)
        sourceLink(b, 300, -5, 180)
        b.slot = i
        b:SetScript("OnClick", clickItem)
        best[i] = b
    end

    local previous, nextPage, counter
    local columns = {
        text(panel, "Rank", 10, -100), text(panel, "Item", 64, -100),
        text(panel, "Slot", 366, -100), text(panel, "Source", 454, -100), text(panel, "My gear", 716, -100),
    }
    local function drawPage()
        local pages = math.max(1, math.ceil(#targets / pageSize))
        page = math.min(page, pages)
        previous:SetShown(page > 1)
        nextPage:SetShown(page < pages)
        counter:SetShown(pages > 1)
        counter:SetText(page .. " / " .. pages)
        for i = 1, pageSize do
            local row = targets[(page - 1) * pageSize + i]
            local b = drops[i]
            if row then
                if not b then
                    b = itemRow(4, -118 - (i - 1) * 24, 800, "", 60)
                    b.name:SetWidth(268)
                    sourceLink(b, 450, -5, 254)
                    b.place = text(b, "", 362, -5, "GameFontHighlightSmall")
                    b.place:SetWidth(84)
                    b.status = text(b, "", 712, -5, "GameFontHighlightSmall")
                    b:SetScript("OnClick", clickItem)
                    drops[i] = b
                end
                b.drop = row
                b.label:SetText(row.rank == 1 and "BiS" or (row.rank and ("#" .. row.rank) or "—"))
                b.place:SetText(row.slot)
                local from = row.from
                setSource(b, from.name and ns.QuestSource(from.quest, from.name, dungeon)
                    or ns.DropSource(dungeon, from.boss, row.source), row.source)
                b.status:SetText(row.status or "")
                selectButton(b, row.rank == 1 and not row.owned)
                b:SetAlpha(row.owned and 0.65 or 1)
                setItem(b, row.id)
            elseif b then
                setItem(b, nil)
            end
        end
    end
    previous = action("Previous", 590, -506, 80, function() page = page - 1; drawPage() end)
    nextPage = action("Next", 744, -506, 60, function() page = page + 1; drawPage() end)
    counter = text(panel, "", 686, -513)

    refresh = function()
        for _, b in ipairs(tabs) do
            if b:IsShown() then selectButton(b, b.value == (mine and "mine" or class) or b.value == spec or b.value == tier) end
        end
        local filtered = dungeon and not picking
        picker.label:SetText(picking and "Cancel" or ("Dungeon: " .. (dungeon and dungeon.name or "All sources")))
        selectButton(picker, true)
        journal:SetShown(not not filtered)
        if alerts then
            -- The dungeon view needs that corner for its page buttons.
            alerts:SetShown(not dungeon and not picking)
            ns.AlertsChanged()
        end
        heading:SetShown(not dungeon and not picking)
        empty:Hide()
        hint:Show()
        if picking then populatePicker() end
        for _, b in ipairs(choices) do
            b:SetShown(not not picking)
            if picking then selectButton(b, b.dungeon == dungeon) end
        end
        for i, label in ipairs(columns) do label:SetShown(filtered and (i ~= 5 or mine) or false) end
        if not filtered then
            previous:Hide(); nextPage:Hide(); counter:Hide()
            for _, b in ipairs(drops) do setItem(b, nil) end
        end
        if picking or dungeon then
            for _, b in ipairs(best) do setItem(b, nil) end
            for _, b in ipairs(ranked) do setItem(b, nil) end
            if picking then
                title:SetText("Choose a dungeon or raid")
                hint:SetText(#ns.Dungeons() > 0 and "Choose All sources to return to the full gear list." or "Dungeon data unavailable. Update OneForAll.")
                return
            end
            local old, compare = pending
            targets, pending, compare = ns.Targets(dungeon, slots, list, class, spec, mine)
            for id in pairs(pending) do
                if failed[id] then pending[id] = nil
                elseif not old[id] then C_Item.RequestLoadItemDataByID(id) end
            end
            local who = mine and UnitName("player") or (class:sub(1, 1) .. class:sub(2):lower())
            title:SetText(who .. "  /  " .. (spec or "No spec") .. "  /  " .. #targets .. " items")
            if #targets == 0 then
                empty:SetText(next(pending) and "Checking gear…" or "No matches for this spec and tier. Open the journal for all loot.")
                empty:Show()
            end
            hint:SetText(compare and "Rank across all sources. % compares total gear value with what you wear."
                or "Rank across all sources. Hover for details. Shift-click to link.")
            drawPage()
            return
        end
        local first
        for i, entry in ipairs(slots) do
            local ids = list[entry[1]]
            if ids and ids[1] and not first then first = i end
            local id = ids and ids[1]
            setItem(best[i], id)
            setSource(best[i], id and ns.Source(id))
        end
        if not best[slot].id then slot = first or 1 end
        title:SetText((mine and UnitName("player") or class:sub(1, 1) .. class:sub(2):lower()) .. "  /  Best in slot")
        empty:SetText("No gear list for this selection. Try another spec or tier.")
        hint:SetText("Click a slot for alternatives, or a source to go there. Shift-click an item to link it in chat.")
        empty:SetShown(not first)
        hint:SetShown(first ~= nil)
        showSlot()
    end

    local function loadList()
        page = 1
        list = spec and api.GetBisList(class, spec, tier) or {}
        refresh()
    end

    local function pickSpec(b)
        spec = b.value
        loadList()
    end
    selectClass = function(token)
        mine = token == "mine"
        class = mine and select(2, UnitClass("player")) or token
        local names = api.GetBisSpecs(class) or {}
        local wanted = mine and ns.PlayerSpec()
        spec = names[1]
        for i = 1, math.max(#names, #specs) do
            local b = specs[i] or tab("", 4 + (i - 1) * 144, -36, 142, pickSpec)
            specs[i], b.value = b, names[i]
            b.label:SetText(names[i] or "")
            b:SetShown(names[i] ~= nil)
            if names[i] and names[i] == wanted then spec = wanted end
        end
        loadList()
    end
    local function switch(b) selectClass(b.value) end
    tab("My gear", 4, -2, 78, switch).value = "mine"
    for i, name in ipairs(classes) do
        local b = tab(name, 4 + i * 80, -2, 78, switch)
        b.value = name:upper()
    end
    local function pickTier(b)
        tier = b.value
        loadList()
    end
    tab("Pre-raid", 612, -36, 94, pickTier).value = "preraid"
    tab("Tier 1", 710, -36, 94, pickTier).value = "t1"
    if plane then plane.OnThemeChanged(refresh) end
    panel:SetScript("OnShow", function()
        wipe(failed)
        if not picking and (mine or not dungeon) then refresh() end
    end)
    selectClass(mine and "mine" or class)
end

local ok, err = api.RegisterPanel({
    addon = addon, key = key, label = "Class Browser", icon = "Interface\\Icons\\INV_Helmet_74",
    desc = "Find dungeon loot for your character or browse ranked gear for every class.", create = create,
})
if not ok then print("OneForAll Extensions: Class Browser: " .. err); return end
SLASH_SIDEQUESTCLASSES1 = "/sqclasses"
SlashCmdList.SIDEQUESTCLASSES = function(msg)
    local token = msg:match("^%s*(.-)%s*$"):upper()
    if token ~= "" and (mine or token ~= class) then
        local known = false
        for _, name in ipairs(classes) do
            if name:upper() == token then known = true; break end
        end
        if not known then print("/sqclasses: " .. table.concat(classes, ", ")); return end
        if selectClass then selectClass(token) else class, mine = token, false end
    end
    api.OpenPanel(key)
end

SLASH_SIDEQUESTLOOT1 = "/sqloot"
SlashCmdList.SIDEQUESTLOOT = function(msg)
    local query = msg:match("^%s*(.-)%s*$"):lower()
    local match
    if query ~= "" then
        for _, d in ipairs(ns.Dungeons()) do
            if query == d.key or query == d.name:lower() or (d.short and query == d.short:lower()) then
                match = d
                break
            end
        end
        if not match then print("Choose the dungeon from the list, or use its full name.") end
    end
    picking = not match
    if match then dungeon = match end
    if selectClass then selectClass("mine") else mine = true end
    api.OpenPanel(key)
end
