-- Costs in the Gear Planner: an enchant's materials, or a Bind on Equip item's auction price.
-- OneForAll's API has no hook for planner rows. It paints a whole row, then sets its wishlist star, so the star is
-- where a finished row is known. Every private read is checked: after an update that renames one, rows stay as
-- OneForAll drew them.
local ofa, api = OneForAll, OneForAll_API
local ui = ofa and ofa.UI
if not (ui and ui.WishStar and ofa.NewFS and api and api.GetRecipe) then return end

local BIND_ON_EQUIP = 2
local SCAN_MAX_AGE = 3 * 86400 -- OneForAll drops its own scan after this too
local stars, source = {}, nil

-- What the quest for an Arcanum takes: item, count, name, and true for what the auction house can't sell.
local ARCANUMS = {
    [18329] = { { 18332, 1, "Libram of Rapidity" }, { 18335, 1, "Pristine Black Diamond" }, { 14344, 2, "Large Brilliant Shard" }, { 12938, 2, "Blood of Heroes", true } },
    [18330] = { { 18333, 1, "Libram of Focus" }, { 18335, 1, "Pristine Black Diamond" }, { 14344, 4, "Large Brilliant Shard" }, { 12753, 2, "Skin of Shadow", true } },
    [18331] = { { 18334, 1, "Libram of Protection" }, { 18335, 1, "Pristine Black Diamond" }, { 14344, 2, "Large Brilliant Shard" }, { 12735, 1, "Frayed Abomination Stitching", true } },
    [11622] = { { 11732, 1, "Libram of Rumination" }, { 11754, 1, "Black Diamond" }, { 11752, 1, "Black Blood of the Tormented", true }, { 8424, 1, "Gizzard Gum", true } },
    [11642] = { { 11733, 1, "Libram of Constitution" }, { 11754, 1, "Black Diamond" }, { 8411, 1, "Lung Juice Cocktail", true }, { 11952, 4, "Night Dragon's Breath", true } },
    [11643] = { { 11734, 1, "Libram of Tenacity" }, { 11754, 1, "Black Diamond" }, { 11564, 4, "Crystal Ward" }, { 11753, 1, "Eye of Kajal", true } },
    [11644] = { { 11736, 1, "Libram of Resilience" }, { 11754, 1, "Black Diamond" }, { 11567, 4, "Crystal Spire" }, { 11751, 1, "Burning Essence", true } },
    [11645] = { { 11737, 1, "Libram of Voracity" }, { 11754, 1, "Black Diamond" }, { 11951, 4, "Whipper Root Tuber", true }, { 11563, 4, "Crystal Force" } },
}
for id = 11646, 11649 do ARCANUMS[id] = ARCANUMS[11645] end -- Voracity: five stats, one Libram

---------------------------------------------------------------------------
-- Prices: copper for one, or nil
---------------------------------------------------------------------------

-- The auction prices OneForAll uses (Auctionator or TSM, as set there), else its own Cheap Upgrade Scan.
local function auction(id)
    local price = source and source.Auction(id)
    if price then return price end
    local skill, scan = ofa.SkillUp, ofa.AHScan
    price = skill and skill.AHPrice and skill.AHPrice(id)
    if not price and scan and scan.Age and scan.Price then
        local age = scan.Age()
        price = age and age < SCAN_MAX_AGE and scan.Price(id)
    end
    return price or nil
end

local function material(id)
    local price = source and source.Material(id)
    if price then return price end
    local skill = ofa.SkillUp
    if not (skill and skill.BuyPrice) then return auction(id) end
    local from
    price, from = skill.BuyPrice(id)
    return (from == "vendor" or from == "ah") and price or auction(id) -- never OneForAll's rough guess
end

---------------------------------------------------------------------------
-- What a row costs
---------------------------------------------------------------------------

local materials = {} -- enchant option -> its material list, or false
local function materialsFor(o)
    local mats = materials[o]
    if mats == nil then
        mats = o.i and ARCANUMS[o.i] or false
        local recipe = o.s and api.GetRecipe(o.s)
        if recipe and #recipe.reagents > 0 then
            mats = {}
            for i, r in ipairs(recipe.reagents) do mats[i] = { r.itemID, r.count, r.name } end
        end
        materials[o] = mats
    end
    return mats
end

-- Copper, whether that leaves something out, and the lines behind it. Nil without any price.
local function enchantCost(o)
    if o.st == 0 then return end -- not in the game yet
    local rows, total, missing = {}, 0, 0
    for i, mat in ipairs(materialsFor(o) or rows) do
        local id, count, name, bound = unpack(mat)
        local unit = not bound and material(id)
        if unit then total = total + unit * count else missing = missing + 1 end
        rows[i] = { name = C_Item.GetItemNameByID(id) or name, count = count, cost = unit and unit * count }
    end
    -- An armor kit, spike or counterweight can also be bought finished.
    local made = o.i and auction(o.i)
    if made and (missing > 0 or #rows == 0 or made < total) then
        return made, false, { { name = C_Item.GetItemNameByID(o.i) or o.n, count = 1, cost = made } }
    end
    if missing < #rows then return total, missing > 0, rows end
end

local function gearCost(e)
    if e.price then return end -- Cheap Upgrades already shows one
    if select(14, C_Item.GetItemInfo(e.id)) == BIND_ON_EQUIP then return auction(e.id) end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

-- "1,234g", "259g", "7g 96s", "96s 12c": the two units that matter, to fit the row.
local function short(copper)
    copper = math.floor(copper + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local gold, silver = "|cffffd700%sg|r", "|cffc7c7cf%ds|r"
    if g >= 100 then return gold:format(BreakUpLargeNumbers(g)) end
    if g > 0 then return gold:format(g) .. (s > 0 and " " .. silver:format(s) or "") end
    local text = s > 0 and silver:format(s) or ""
    if c > 0 or s == 0 then text = text .. (s > 0 and " " or "") .. ("|cffeda55f%dc|r"):format(c) end
    return text
end

local function tooltip(r)
    if not r.o or not GameTooltip:IsShown() then return end
    local cost, partial, rows = enchantCost(r.o)
    if not cost then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(partial and "Cost without the unpriced materials" or "Cost", short(cost), 1, 0.82, 0, 1, 1, 1)
    for _, row in ipairs(rows) do
        GameTooltip:AddDoubleLine((row.count > 1 and row.count .. " x " or "") .. row.name,
            row.cost and short(row.cost) or "no price", 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end

local function paint(star)
    local r = star:GetParent()
    if r.star ~= star or not (r.val and r.sub and (r.o or r.e)) then return end
    local cost, partial
    if star:IsShown() then
        if r.o then cost, partial = enchantCost(r.o) else cost = gearCost(r.e) end
    end
    local label = r.sidequestCost
    if not label then
        if not cost then return end
        label = ofa.NewFS(r, nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetJustifyH("RIGHT")
        label:SetPoint("RIGHT", r.val, "RIGHT", 0, -16)
        r.sidequestCost = label
        r:HookScript("OnEnter", tooltip)
    end
    label:SetText(cost and short(cost) .. (partial and "+" or "") or "")
    label:SetShown(cost ~= nil)
    -- The gain moves up beside the name, the cost sits under it, and the grey line stops before the cost.
    local point, to, toPoint, x = r.val:GetPoint(1)
    r.val:SetPoint(point, to, toPoint, x, cost and 8 or 0)
    r.sub:SetPoint("RIGHT", cost and label or r.val, "LEFT", -4, 0)
end

local function refresh()
    for star in pairs(stars) do
        if star:IsVisible() then paint(star) end
    end
end

-- The planner is built when first opened, so its rows all come through here.
local make = ui.WishStar
function ui.WishStar(parent)
    local star = make(parent)
    stars[star] = true
    hooksecurefunc(star, "SetItem", paint)
    hooksecurefunc(star, "SetKey", paint)
    hooksecurefunc(star, "Hide", paint) -- a reused row whose enchant has no star
    return star
end
if ofa.SkillUp and ofa.SkillUp.OnSourceChange then ofa.SkillUp.OnSourceChange(refresh) end
local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_CLOSED") -- a scan may have brought new prices
events:SetScript("OnEvent", refresh)

-- For other addons with prices of their own. `source.Auction(itemID)` and `source.Material(itemID)` return copper
-- for one, or nil to use OneForAll's price. Call Refresh when they change.
SideQuestCosts = { Refresh = refresh }
function SideQuestCosts.SetSource(new)
    source = new
    refresh()
end
