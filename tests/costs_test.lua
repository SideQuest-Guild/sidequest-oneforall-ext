-- Run with luajit tests/costs_test.lua
local stub = dofile("tests/wow_stub.lua")
local ah, vendor, scan, scanAge = {}, {}, {}, 60
local recipes = {
    [1] = { { itemID = 16204, count = 6, name = "Illusion Dust" }, { itemID = 38682, count = 1, name = "Vellum" } },
    [2] = { { itemID = 16204, count = 2, name = "Illusion Dust" }, { itemID = 12811, count = 1, name = "Righteous Orb" } },
    [3] = { { itemID = 12359, count = 6, name = "Thorium Bar" } },
    [4] = { { itemID = 12811, count = 1, name = "Righteous Orb" } },
}
local ui, sourceChanged = {}, nil
function ui.WishStar(parent)
    local star = CreateFrame("Button", nil, parent)
    function star:SetItem(id) self.id = id; self:SetShown(id ~= nil) end
    function star:SetKey(id) self.id = id; self:Show() end
    function star:Hide() self.shown = false end
    return star
end
OneForAll = {
    UI = ui,
    NewFS = function(owner, name, layer, template) return owner:CreateFontString(name, layer, template) end,
    SkillUp = {
        AHPrice = function(id) return ah[id] end,
        BuyPrice = function(id)
            if vendor[id] then return vendor[id], "vendor" end
            if ah[id] then return ah[id], "ah" end
            return 400, "guess"
        end,
        OnSourceChange = function(fn) sourceChanged = fn end,
    },
    AHScan = { Age = function() return scanAge end, Price = function(id) return scan[id] end },
}
OneForAll_API = { version = 1, GetRecipe = function(spell) return recipes[spell] and { reagents = recipes[spell] } end }
local binds = { [1000] = 2, [1001] = 1, [1002] = 2 }
C_Item = {
    GetItemNameByID = function(id) return id == 16204 and "Illusionsstaub" or nil end,
    GetItemInfo = function(id) return "Item", nil, 1, 1, 1, "", "", 1, "", 1, 0, 4, 1, binds[id] end,
}
BreakUpLargeNumbers = function(n) return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
stub.load("SideQuestCosts", { "Costs.lua" })

local function plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function row()
    local r = CreateFrame("Button", nil, UIParent)
    r.star = ui.WishStar(r)
    r.star:SetPoint("RIGHT", -10, 0)
    r.val = r:CreateFontString()
    r.val:SetPoint("RIGHT", r.star, "LEFT", -70, 0)
    r.sub = r:CreateFontString()
    r.sub:SetPoint("TOPLEFT", 44, -22)
    r.sub:SetPoint("RIGHT", r.val, "LEFT", -4, 0)
    r:SetScript("OnEnter", function() GameTooltip:Show() end)
    return r
end
local function shown(r)
    local label = r.sidequestCost
    return label and label:IsShown() and plain(label:GetText()) or nil
end
local function eq(got, want)
    if got ~= want then error(("got %s, want %s"):format(tostring(got), tostring(want)), 2) end
end
local r, g = row(), row()
local function enchant(o) r.o = o; r.star:SetKey("ench"); return shown(r) end
local function gear(e) g.e = e; g.star:SetItem(e.id); return shown(g) end

-- Materials from the auction house and a vendor. The gain and the grey line make room, then move back.
ah[16204], vendor[38682] = 5000, 100
eq(enchant({ s = 1 }), "3g 1s")
eq(select(5, r.val:GetPoint(1)), 8)
eq(select(2, r.sub:GetPoint(2)), r.sidequestCost)
eq(enchant({ s = 4 }), nil) -- OneForAll's rough guess isn't a price
eq(select(5, r.val:GetPoint(1)), 0)
eq(select(2, r.sub:GetPoint(2)), r.val)
eq(enchant({ s = 1, st = 0 }), nil) -- not in Forever yet

-- An unpriced material is left out, not free, and the tooltip says which. Names follow the client's language.
eq(enchant({ s = 2 }), "1g+")
local lines = {}
GameTooltip.AddLine = function() end
GameTooltip.AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. "=" .. plain(right) end
stub.run(r, "OnEnter")
eq(table.concat(lines, "; "), "Cost without the unpriced materials=1g; 2 x Illusionsstaub=1g; Righteous Orb=no price")

-- A finished kit when it's cheaper, else its bars. New prices repaint an open row.
ah[12359], ah[12645] = 20000, 90000
local spike = { s = 3, i = 12645, n = "Thorium Shield Spike" }
eq(enchant(spike), "9g")
ah[12645] = 150000
stub.fire("AUCTION_HOUSE_CLOSED")
eq(shown(r), "12g")
ah[12359] = 10000
sourceChanged()
eq(shown(r), "6g")

-- An Arcanum's quest: the Libram and diamond, without the bound drop.
ah[18334], ah[18335], ah[14344], ah[12735] = 100000, 200000, 50000, 1
eq(enchant({ i = 18331 }), "40g+")

-- A reused row for an enchant without a star keeps no old cost.
r.o = { e = 1, worn = true }
r.star:Hide()
eq(shown(r), nil)

-- Gear: Bind on Equip only, OneForAll's scan as a fallback until it's three days old, no second price in Cheap Upgrades.
ah[1000], ah[1001], scan[1002] = 12345678, 5, 777700
eq(gear({ id = 1000 }), "1,234g")
eq(gear({ id = 1001 }), nil)
eq(gear({ id = 1002 }), "77g 77s")
scanAge = 4 * 86400
eq(gear({ id = 1002 }), nil)
scanAge = nil
eq(gear({ id = 1002 }), nil)
eq(gear({ id = 1000, price = 5 }), nil)

-- Another addon's prices come first, and OneForAll's fill the gaps.
gear({ id = 1000 }); enchant({ s = 1 })
SideQuestCosts.SetSource({ Auction = function(id) return id == 1000 and 500000 or nil end,
    Material = function(id) return id == 16204 and 10000 or nil end })
eq(shown(g), "50g")
eq(shown(r), "6g 1s")

-- Stars outside the planner are left alone.
local other = CreateFrame("Button", nil, UIParent)
other.star = ui.WishStar(other)
other.star:SetItem(1000)
eq(other.sidequestCost, nil)

-- After an update without the parts it needs, it does nothing at all.
SideQuestCosts, OneForAll.NewFS = nil, nil
local before = ui.WishStar
stub.load("SideQuestCosts", { "Costs.lua" })
assert(ui.WishStar == before and SideQuestCosts == nil)
print("Upgrade Costs: materials, guesses, kits, Arcanums, gear, sources and reused rows passed")
