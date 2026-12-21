-- A stand-in for the WoW client, for running the plugins in plain Lua 5.1.
-- Frames, textures and font strings are tables that remember what was done to them (points, size, shown, text,
-- colours, values, scripts); any method a test doesn't care about is a harmless no-op that returns nothing.
-- Units are plain tables in stub.units; events are fired with stub.fire(event, ...).
--
-- Usage from a test:
--   local stub = dofile("tests/wow_stub.lua")
--   stub.load("SideQuestClasses", { "Loot.lua" })
--   stub.fire("PLAYER_LOGIN")

unpack = unpack or table.unpack -- WoW's Lua is 5.1; run the tests with luajit, or a newer lua with this shim.

local stub = { frames = {}, fontStrings = {}, events = {}, units = {}, plates = {}, time = 1000, cvars = {} }

local noop = function() end

local function object(kind, name, parent)
    local o = {
        kind = kind, name = name, parent = parent, points = {}, shown = true, scripts = {}, hooks = {},
        width = 0, height = 0, alpha = 1, children = {}, events = {}, regions = {},
    }
    if parent and parent.children then parent.children[#parent.children + 1] = o end
    return o
end

local Object = {}
-- Like the client: a missing method (WoW's are all Capitalized) is a harmless no-op here, but a missing field reads
-- as nil, so code that clears its own fields (bar.planeColor = nil) behaves as it would in the game.
local function __index(_, key)
    local method = Object[key]
    if method then return method end
    if type(key) == "string" and key:find("^%u") then return noop end
end
local meta = { __index = __index }

local function new(kind, name, parent)
    local o = setmetatable(object(kind, name, parent), meta)
    if name then _G[name] = o end
    return o
end

-- Region
-- Like the client: anchoring to a region whose own anchors already lead back here is refused ("Cannot anchor to a
-- region dependent on it"), so an anchor loop fails in the tests exactly where it would fail in game.
local function anchoredTo(region, target, seen)
    if region == target then return true end
    if type(region) ~= "table" or not rawget(region, "points") or seen[region] then return false end
    seen[region] = true
    for _, p in ipairs(region.points) do
        if anchoredTo(p[2], target, seen) then return true end
    end
    return false
end
function Object:SetPoint(point, rel, relPoint, x, y)
    if type(rel) == "number" then rel, relPoint, x, y = nil, nil, rel, relPoint end
    if type(rel) == "table" and anchoredTo(rel, self, {}) then
        error("Action[SetPoint] failed because[Cannot anchor to a region dependent on it]", 2)
    end
    -- As in the client: setting a point that's already set moves it rather than adding a second one.
    for i, p in ipairs(self.points) do
        if p[1] == point then
            self.points[i] = { point, rel, relPoint or point, x or 0, y or 0 }
            return
        end
    end
    self.points[#self.points + 1] = { point, rel, relPoint or point, x or 0, y or 0 }
end
function Object:ClearAllPoints() self.points = {} end
function Object:SetAllPoints(rel) self.points = { { "TOPLEFT", rel }, { "BOTTOMRIGHT", rel } } end
function Object:GetNumPoints() return #self.points end
function Object:GetPoint(i) local p = self.points[i or 1]; if p then return unpack(p) end end
function Object:SetSize(w, h) self.width, self.height = w, h end
function Object:SetHideCountdownNumbers(v) self.hideCountdown = v end
-- A Cooldown's own countdown string ("24m" across the icon), made on first ask.
function Object:GetCountdownFontString()
    if self.kind ~= "Cooldown" then return nil end
    self.countdownText = self.countdownText or self:CreateFontString(nil, "OVERLAY")
    return self.countdownText
end
function Object:SetWidth(w) self.width = w end
function Object:SetHeight(h) self.height = h end
function Object:GetWidth() return self.width end
function Object:GetHeight() return self.height end
function Object:GetSize() return self.width, self.height end
function Object:Show() self.shown = true end
function Object:Hide() self.shown = false end
function Object:SetShown(v) self.shown = not not v end
function Object:IsShown() return self.shown end
function Object:IsVisible() return self.shown and (not self.parent or not self.parent.IsVisible or self.parent:IsVisible()) end
function Object:SetAlpha(a) self.alpha = a end
function Object:SetFrameLevel(l) self.frameLevel = l end
function Object:SetShadowOffset(x, y) self.shadowX, self.shadowY = x, y end
function Object:GetShadowOffset() return self.shadowX or 0, self.shadowY or 0 end
function Object:GetFrameLevel() return self.frameLevel or 1 end
function Object:GetAlpha() return self.alpha end
-- The client picks between two alphas by a (possibly secret) boolean.
function Object:SetAlphaFromBoolean(flag, ifTrue, ifFalse) if flag then self.alpha = ifTrue else self.alpha = ifFalse end end
function Object:GetParent() return self.parent end
function Object:SetParent(p) self.parent = p end
function Object:GetName() return self.name end
function Object:GetScale() return self.scale or 1 end
function Object:SetScale(scale) self.scale = scale end
function Object:GetEffectiveScale()
    return self:GetScale() * (self.parent and self.parent:GetEffectiveScale() or 1)
end
function Object:GetObjectType() return self.kind end
function Object:IsObjectType(t) return self.kind == t end
function Object:IsForbidden() return false end

-- Textures
function Object:SetTexture(t) self.texture = t; self.flatColor = nil end
function Object:GetTexture() return self.texture end
function Object:SetColorTexture(r, g, b, a) self.color = { r, g, b, a or 1 }; self.flatColor = self.color end
function Object:SetVertexColor(r, g, b, a) self.color = { r, g, b, a or 1 } end
function Object:GetVertexColor() local c = self.color or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
-- Only set by SetColorTexture (a flat-fill texture), nil for SetTexture/SetVertexColor's vertex tint -- matches
-- the client's real distinction between a texture's own color and the vertex color multiplied over it.
function Object:GetColorTexture() local c = self.flatColor; if c then return c[1], c[2], c[3], c[4] end end
function Object:SetTexCoord(...) self.texcoord = { ... } end
function Object:GetDrawLayer() return self.layer, self.sublevel end

-- Font strings
function Object:SetFont(path, size, flags) self.font = { path, size, flags }; return true end
function Object:GetFont() local f = self.font or {}; return f[1], f[2], f[3] end
function Object:SetText(t) self.text = t end
function Object:SetFormattedText(fmt, ...) self.text = string.format(fmt, ...) end
function Object:GetText() return self.text end
function Object:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a or 1 } end
function Object:GetTextColor() local c = self.textColor or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
function Object:SetShadowColor(r, g, b, a) self.shadowColor = { r, g, b, a or 1 } end
function Object:SetFrameStrata(strata) self.strata = strata end
function Object:GetFrameStrata() return self.strata or "MEDIUM" end
function Object:GetShadowColor() local c = self.shadowColor or { 0, 0, 0, 0 }; return c[1], c[2], c[3], c[4] end
function Object:GetStringWidth() return #(tostring(self.text or "")) * 6 end
function Object:GetUnboundedStringWidth() return #(tostring(self.text or "")) * 6 end

-- Buttons: texture slots and a label, enough for skinning code to inspect and mute Blizzard's own button art.
function Object:SetNormalTexture(t) self.normalTexture = t end
function Object:GetNormalTexture() return self.normalTexture end
function Object:SetPushedTexture(t) self.pushedTexture = t end
function Object:GetPushedTexture() return self.pushedTexture end
function Object:SetHighlightTexture(t) self.highlightTexture = t end
function Object:GetHighlightTexture() return self.highlightTexture end
function Object:SetDisabledTexture(t) self.disabledTexture = t end
function Object:GetDisabledTexture() return self.disabledTexture end
function Object:SetFontString(fs) self.fontString = fs end
function Object:GetFontString() return self.fontString end
function Object:SetEnabled(v) self.enabled = v end
function Object:Enable() self.enabled = true end
function Object:Disable() self.enabled = false end
function Object:IsEnabled() return self.enabled ~= false end
-- Mouse: off unless enabled, as for a plain Frame in the client.
function Object:EnableMouse(v) self.mouse = v and true or false end
function Object:IsMouseEnabled() return self.mouse == true end

-- Frames
-- ScrollFrame: the one real API a module needs to reach a scroll child with no name of its own.
function Object:SetScrollChild(child) self.scrollChild = child; if child then child.parent = self end end
function Object:GetScrollChild() return self.scrollChild end
function Object:CreateTexture(name, layer, template, sublevel)
    local t = new("Texture", name, self); t.layer, t.sublevel = layer, sublevel
    self.regions[#self.regions + 1] = t
    return t
end
function Object:CreateLine(name, layer, template, sublevel)
    local line = new("Line", name, self); line.layer, line.sublevel = layer, sublevel
    self.regions[#self.regions + 1] = line
    return line
end
function Object:SetStartPoint(...) self.startPoint = { ... } end
function Object:SetEndPoint(...) self.endPoint = { ... } end
function Object:SetThickness(width) self.thickness = width end
function Object:CreateMaskTexture(name) return self:CreateTexture(name, "ARTWORK") end
-- Mask textures a texture wears right now; a module checks IsMasked below. Like the client, only textures take
-- one: a frame (the Minimap included) has no AddMaskTexture.
function Object:AddMaskTexture(mask)
    if self.kind ~= "Texture" then error(("AddMaskTexture on a %s: only textures take masks"):format(self.kind), 2) end
    self.maskTextures = self.maskTextures or {}
    self.maskTextures[mask] = true
end
function Object:RemoveMaskTexture(mask) if self.maskTextures then self.maskTextures[mask] = nil end end
function Object:IsMasked(mask) return self.maskTextures ~= nil and self.maskTextures[mask] == true end
function Object:CreateFontString(name, layer)
    local f = new("FontString", name, self); f.layer = layer
    stub.fontStrings[#stub.fontStrings + 1] = f
    self.regions[#self.regions + 1] = f
    return f
end
function Object:SetScript(event, fn) self.scripts[event] = fn end
function Object:GetScript(event) return self.scripts[event] end
function Object:HookScript(event, fn)
    self.hooks[event] = self.hooks[event] or {}
    table.insert(self.hooks[event], fn)
end
function Object:RegisterEvent(e) self.events[e] = true; stub.events[e] = stub.events[e] or {}; stub.events[e][self] = true end
function Object:UnregisterEvent(e) self.events[e] = nil; if stub.events[e] then stub.events[e][self] = nil end end
function Object:RegisterUnitEvent(e, ...) self:RegisterEvent(e); self.unitFilter = self.unitFilter or {}; self.unitFilter[e] = { ... } end
function Object:UnregisterAllEvents() for e in pairs(self.events) do self:UnregisterEvent(e) end end
function Object:IsEventRegistered(e) return self.events[e] == true end
function Object:SetAttribute(k, v)
    self.attributes = self.attributes or {}
    self.attributes[k] = v
    -- SecureHandlerAttributeTemplate: the frame's '_onattributechanged' snippet runs (restricted, here plain Lua).
    local snippet = k ~= "_onattributechanged" and self.attributes._onattributechanged
    if snippet then assert(loadstring("local self, name, value = ...\n" .. snippet))(self, k, v) end
end
function Object:GetAttribute(k) return self.attributes and self.attributes[k] end
function Object:GetFrameRef(name) return self.frameRefs and self.frameRefs[name] end
function Object:GetNumChildren() return #self.children end
function Object:GetNumRegions() return #self.regions end
function Object:GetChildren() return unpack(self.children) end
function Object:GetRegions() return unpack(self.regions) end
-- Pooled list rows (ScrollBox): a test sets `box._frames = { row1, row2, ... }` directly; this walks them the
-- way the client's own ForEachFrame does (one frame per call, no elementData).
function Object:ForEachFrame(fn)
    for _, f in ipairs(self._frames or {}) do fn(f) end
end

-- Status bars and cooldowns
function Object:SetMinMaxValues(lo, hi) self.min, self.max = lo, hi end
function Object:GetMinMaxValues() return self.min or 0, self.max or 1 end
function Object:SetValue(v) self.value = v end
function Object:GetValue() return self.value or 0 end
-- The fill texture, one per bar, so other regions can anchor to its moving edge; like the client's, it carries the
-- file SetStatusBarTexture set.
function Object:GetStatusBarTexture()
    if not self.fillTexture then self.fillTexture = self:CreateTexture(nil, "ARTWORK") end
    return self.fillTexture
end
function Object:SetStatusBarTexture(t) self.barTexture = t; self:GetStatusBarTexture().texture = t end
function Object:SetStatusBarColor(r, g, b, a) self.barColor = { r, g, b, a or 1 } end
function Object:GetStatusBarColor() local c = self.barColor or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
function Object:SetCooldown(start, duration) self.cooldown = { start, duration } end
function Object:Clear() self.cooldown = nil end
function Object:SetSwipeColor(r, g, b, a) self.swipeColor = { r, g, b, a } end
function Object:SetAtlas(atlas) self.atlas = atlas end

-- AuraContainer: minimal stand-in for CreateFrame("AuraContainer", ..., "CustomAuraContainerTemplate"). The
-- real engine parses and draws auras itself from data that can be SECRET in combat and never reaches Lua; this
-- records what a module configured (the unit it's bound to, each group's filter/cap/layout) and runs a group's
-- initializeFrame against freshly made stub buttons, the same way the engine runs it once per button it builds,
-- so region-wiring code gets exercised without the stub ever pretending to know real aura data.
function Object:SetUnit(unit) self.unit = unit end
function Object:AddAuraGroup(key, filter, opts)
    self.groups = self.groups or {}
    self.groups[key] = { filter = filter, layout = opts.layout, buttons = {},
        cand = opts.candidateFilters, initializeFrame = opts.initializeFrame }
    self:SetAuraGroupMaxFrameCount(key, opts.maxFrameCount or 1)
end
function Object:AddAuraSlot(key, filter, opts)
    self.slots = self.slots or {}
    local frame = new("Frame", nil, self)
    self.slots[key] = { frame = frame, filter = filter, cand = opts.candidateFilters }
    opts.initializeFrame(frame)
    return frame
end
function Object:SetAuraSlotFilterString(key, filter) self.slots[key].filter = filter end
function Object:SetAuraSlotCandidateFilters(key, filters) self.slots[key].cand = filters end
function Object:SetAuraGroupCandidateFilters(key, filters) self.groups[key].cand = filters end
function Object:HasAuraGroup(key) return self.groups and self.groups[key] ~= nil end
function Object:SetAuraGroupEnabled(key, enabled) self.groups[key].enabled = enabled end
function Object:SetAuraGroupMaxFrameCount(key, count)
    local group = self.groups[key]
    group.maxFrameCount = count
    for i = #group.buttons + 1, count do
        local button = new("Frame", nil, self)
        if group.initializeFrame then group.initializeFrame(button) end
        group.buttons[i] = button
    end
end
function Object:SetFlowLayoutAnchorPoint(p) self.anchorPoint = p end
function Object:SetFlowLayoutGrowthDirection(h, v) self.growthH, self.growthV = h, v end
function Object:SetFlowLayoutMaximumLineSize(w) self.rowWidth = w end
function Object:SetCancelAuraButtons(token) self.cancelButtons = token end
-- AuraContainer item enchantments (weapon buffs): a stand-in for container:AddItemEnchantment(slot, opts), run
-- the same way AddAuraGroup is above -- one stub button per declared slot, its initializeFrame run immediately.
function Object:AddItemEnchantment(slot, opts)
    self.enchants = self.enchants or {}
    local button = new("Frame", nil, self)
    if opts.initializeFrame then opts.initializeFrame(button) end
    self.enchants[slot] = { hidePermanent = opts.hidePermanent, button = button }
    return button
end

--- Run a script and its hooks, as the client does.
function stub.run(frame, event, ...)
    local fn = frame.scripts[event]
    if fn then fn(frame, ...) end
    for _, hook in ipairs(frame.hooks[event] or {}) do hook(frame, ...) end
end

function stub.fire(event, ...)
    for frame in pairs(stub.events[event] or {}) do
        local filter = frame.unitFilter and frame.unitFilter[event]
        local unit = ...
        local pass = not filter or #filter == 0
        if filter then for _, u in ipairs(filter) do if u == unit then pass = true end end end
        if pass then stub.run(frame, "OnEvent", event, ...) end
    end
end

-- The global API the kit and frames use. Tests set stub.units[unit] = { name, class, health, healthMax, ... }.
function CreateFrame(kind, name, parent, template)
    if kind == "AuraContainer" and stub.noAuraContainer then error("Unknown frame type: AuraContainer") end
    local f = new(kind, name, parent); f.template = template
    stub.frames[#stub.frames + 1] = f
    return f
end
UIParent = new("Frame", "UIParent")
UIParent.width, UIParent.height = 1600, 900
WorldFrame = new("Frame", "WorldFrame")
PixelUtil = { GetNearestPixelSize = function(size) return size end }
Minimap = new("Frame", "Minimap", UIParent)
AuraContainerItemEnchantmentSlot = { MainHand = 1, OffHand = 2, Ranged = 3 }

-- A minimal frame pool stand-in (Blizzard's CreateFramePool): pool:Acquire() hands out a new object of `kind`
-- and remembers it as active; pool:EnumerateActive() iterates them, like `for obj in pool:EnumerateActive() do`.
local Pool = {}
Pool.__index = Pool
function Pool:Acquire()
    local obj = new(self.kind, nil, self.parent)
    self.active[#self.active + 1] = obj
    return obj
end
function Pool:EnumerateActive()
    local list, i = self.active, 0
    return function()
        i = i + 1
        return list[i]
    end
end
function stub.newPool(parent, kind)
    return setmetatable({ parent = parent, kind = kind or "Button", active = {} }, Pool)
end

-- GameMenuFrame (the Esc menu): a Border child (DialogBorderTemplate) and a Header with a Text FontString
-- (DialogHeaderTemplate), a buttonPool for Blizzard's own pooled buttons, and InitButtons as a plain field so
-- hooksecurefunc(GameMenuFrame, "InitButtons", ...) below wraps it like the client does.
GameMenuFrame = new("Frame", "GameMenuFrame", UIParent)
GameMenuFrame.Border = new("Frame", nil, GameMenuFrame)
GameMenuFrame.Header = new("Frame", nil, GameMenuFrame)
GameMenuFrame.Header.Text = GameMenuFrame.Header:CreateFontString(nil, "OVERLAY")
GameMenuFrame.buttonPool = stub.newPool(GameMenuFrame, "Button")
function GetPhysicalScreenSize() return 2560, 1440 end
function GetTime() return stub.time end
time = os.time
function InCombatLockdown() return stub.combat == true end
function GetCVar(k) return stub.cvars[k] end
function GetCVarBool(k) return stub.cvars[k] == "1" end
function SetCVar(k, v) stub.cvars[k] = tostring(v) end
function hooksecurefunc(a, b, c)
    local t, name, fn = a, b, c
    if type(a) == "string" then t, name, fn = _G, a, b end
    local orig = t[name]
    local wrapper = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
    stub.secureHooks[wrapper] = true
    t[name] = wrapper
end
-- Every wrapper hooksecurefunc made: a method that is one of these (or the object's own) was never replaced by
-- addon code, so Blizzard calling it stays untainted.
stub.secureHooks = setmetatable({}, { __mode = "k" })
function RegisterUnitWatch(f) f.unitWatch = true end
function UnregisterUnitWatch(f) f.unitWatch = nil end
function RegisterStateDriver(f, k, v) f.stateDriver = f.stateDriver or {}; f.stateDriver[k] = v end
-- Minimal stand-ins for the Secure Handler frame-ref/wrap-script mechanism: good enough to really execute a
-- restricted snippet (it's plain Lua, so the string just compiles and runs) with the client's bindings: as in
-- SecureHandlers.lua's SecureHandler_Other_Execute, `self` is the frame whose script is wrapped and `owner` is the
-- header that wrapped it (and holds the frame refs).
function SecureHandlerSetFrameRef(header, name, frame)
    header.frameRefs = header.frameRefs or {}
    header.frameRefs[name] = frame
end
function SecureHandlerWrapScript(frame, scriptType, header, body)
    local chunk = assert(loadstring("local self, owner = ...\n" .. body))
    local existing = frame.scripts[scriptType]
    frame.scripts[scriptType] = function(f, ...)
        if existing then existing(f, ...) end
        chunk(f, header)
    end
end
-- The restricted environment's own helper.
function PlayerCanAttack(unit) return UnitCanAttack("player", unit) end
function issecretvalue() return false end
C_Timer = { After = function(_, fn) fn() end, NewTicker = function() return { Cancel = noop } end }
C_AddOns = {
    IsAddOnLoaded = function(n) return stub.loaded and stub.loaded[n] or false end,
    LoadAddOn = function(n) stub.loaded = stub.loaded or {}; stub.loaded[n] = true; return true end,
    GetAddOnEnableState = function(n) return stub.enabled and stub.enabled[n] and 2 or 0 end,
    EnableAddOn = function(n) stub.enabled = stub.enabled or {}; stub.enabled[n] = true end,
    DisableAddOn = function(n) stub.enabled = stub.enabled or {}; stub.enabled[n] = nil end,
}
function ReloadUI() stub.reloaded = true end
RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1 } end })

-- Mixin: Blizzard's own small utility, copies fields from one or more mixin tables onto an object.
function Mixin(object, ...)
    for i = 1, select("#", ...) do
        local mixin = select(i, ...)
        for k, v in pairs(mixin) do object[k] = v end
    end
    return object
end

-- The modern Menu system's style mixins (MenuStyle1Mixin for dropdown-style menus, MenuStyle2Mixin for
-- WowStyle2/context menus): minimal stand-ins with a no-op Generate, enough for
-- hooksecurefunc(..., "Generate", ...) to wrap the way the client copies it onto every menu frame via Mixin()
-- at open time. A test calls Mixin(frame, MenuStyle1Mixin); frame:Generate(...) to simulate that.
MenuStyle1Mixin = { Generate = function() end }
MenuStyle2Mixin = { Generate = function() end }

-- TooltipDataProcessor / Enum.TooltipDataType: minimal stand-in for the tooltip post-call registration system.
-- stub.fireTooltipPostCall(dataType, tooltip) replays a registered callback the way the client runs it right
-- after a tooltip's data is set (SetUnit, SetHyperlink, ...).
Enum = Enum or {}
Enum.TooltipDataType = { Unit = 1, Item = 2, Spell = 3, Currency = 4 }
Enum.ClubMemberPresence = { Unknown = 0, Online = 1, OnlineMobile = 2, Offline = 3, Away = 4, Busy = 5 }
-- CommunitiesFrame roster: tests set stub.classInfo[classID] = { classFile = "ROGUE" }.
C_CreatureInfo = { GetClassInfo = function(classID) return stub.classInfo and stub.classInfo[classID] end }
TooltipDataProcessor = { _callbacks = {} }
function TooltipDataProcessor.AddTooltipPostCall(dataType, fn)
    TooltipDataProcessor._callbacks[dataType] = TooltipDataProcessor._callbacks[dataType] or {}
    table.insert(TooltipDataProcessor._callbacks[dataType], fn)
end
function stub.fireTooltipPostCall(dataType, tooltip)
    for _, fn in ipairs(TooltipDataProcessor._callbacks[dataType] or {}) do fn(tooltip) end
end

-- GameTooltip and its shopping/item-ref siblings: an ordinary frame each, enough for Popups.lua's generic
-- region/child walk (tests add FontStrings with tt:CreateFontString(...) as content).
GameTooltip = new("GameTooltip", "GameTooltip", UIParent)
ItemRefTooltip = new("GameTooltip", "ItemRefTooltip", UIParent)
ShoppingTooltip1 = new("GameTooltip", "ShoppingTooltip1", UIParent)
ShoppingTooltip2 = new("GameTooltip", "ShoppingTooltip2", UIParent)
EmbeddedItemTooltip = new("GameTooltip", "EmbeddedItemTooltip", UIParent)

local function u(unit) return stub.units[unit] end
function UnitExists(unit) return u(unit) ~= nil end
function UnitName(unit) local x = u(unit); return x and x.name end
function UnitClass(unit) local x = u(unit); if x then return x.className or x.class, x.class end end
function UnitLevel(unit) local x = u(unit); return x and x.level or 0 end
function UnitEffectiveLevel(unit) return UnitLevel(unit) end
function UnitHealth(unit) local x = u(unit); return x and x.health or 0 end
function UnitHealthMax(unit) local x = u(unit); return x and x.healthMax or 1 end
function UnitHealthPercent(unit) local x = u(unit); return x and (x.health or 0) / (x.healthMax or 1) * 100 or 0 end
function UnitPower(unit) local x = u(unit); return x and x.power or 0 end
function UnitPowerMax(unit) local x = u(unit); return x and x.powerMax or 0 end
function UnitPowerType(unit) local x = u(unit); return x and x.powerType or 0, x and x.powerToken or "MANA" end
function UnitAffectingCombat(unit)
    local x = u(unit)
    if x and x.combat ~= nil then return x.combat end
    return unit == "player" and stub.combat == true
end
function UnitIsDeadOrGhost(unit) local x = u(unit); return x and x.dead or false end
function UnitIsConnected(unit) local x = u(unit); return x and x.connected ~= false end
function UnitIsPlayer(unit) local x = u(unit); return x and x.player or false end
function UnitIsUnit(a, b) return a == b or (u(a) ~= nil and u(a) == u(b)) end
function UnitIsFriend(_, unit) local x = u(unit); return x and x.friend or false end
function UnitIsEnemy(_, unit) local x = u(unit); return x and not x.friend or false end
function UnitCanAttack(_, unit) local x = u(unit); return x and not x.friend or false end
function UnitIsDead(unit) local x = u(unit); return x and x.dead or false end
function UnitReaction(_, unit) local x = u(unit); return x and (x.reaction or (x.friend and 5 or 2)) end
function UnitClassification(unit) local x = u(unit); return x and x.classification or "normal" end
function UnitCreatureType(unit) local x = u(unit); return x and x.creatureType end
-- UnitThreatSituation(member): that group member's aggro on anything (x.aggro); (you, mob): your threat on it.
function UnitThreatSituation(a, b)
    if b == nil then local x = u(a); return x and x.aggro end
    local x = u(b); return x and x.threat
end
-- UnitDetailedThreatSituation(you, it): isTanking, status, scaled percent (tests set x.threat and x.threatPct).
-- x.tankedBy names the group member holding the mob, for asking about anyone other than you.
function UnitDetailedThreatSituation(a, b)
    local x = u(b)
    if not x then return nil end
    if x.tankedBy ~= nil and a ~= "player" then return a == x.tankedBy, 0, 0 end
    if x.threat == nil then return nil end
    return x.threat >= 2, x.threat, x.threatPct or (x.threat >= 2 and 100 or 60)
end
function UnitPowerPercent(unit, _, _, curve)
    local x = u(unit)
    local fraction = x and (x.powerMax or 0) > 0 and (x.power or 0) / x.powerMax or 0
    if curve and curve.Evaluate then return curve:Evaluate(fraction) end
    return fraction * 100
end
-- Colours and the client's ColorCurve (step or linear), evaluated the way UnitPowerPercent does.
function CreateColor(r, g, b, a)
    return { r = r, g = g, b = b, a = a or 1, GetRGB = function(c) return c.r, c.g, c.b end }
end
C_CurveUtil = C_CurveUtil or {}
function C_CurveUtil.CreateColorCurve()
    local curve = { points = {} }
    function curve:SetType(kind) self.kind = kind end
    function curve:AddPoint(x, color)
        self.points[#self.points + 1] = { x = x, color = color }
        table.sort(self.points, function(p, q) return p.x < q.x end)
    end
    function curve:Evaluate(x)
        local chosen = self.points[1]
        for _, p in ipairs(self.points) do if p.x <= x then chosen = p end end
        return chosen and chosen.color
    end
    return curve
end
function C_CurveUtil.EvaluateColorValueFromBoolean(value, ifTrue, ifFalse)
    if value then return ifTrue end
    return ifFalse
end
function UnitGroupRolesAssigned(unit) local x = u(unit); return x and x.role or "NONE" end
function UnitHasIncomingResurrection(unit) local x = u(unit); return x and x.rezzing == true or false end
function GetReadyCheckStatus(unit) local x = u(unit); return x and x.ready end
function GetPartyAssignment(kind, unit) local x = u(unit); return x ~= nil and x.assignment == kind end
function UnitInRaid(unit) local x = u(unit); return x and x.raid end
function UnitInParty(unit) local x = u(unit); return x and x.party end
function UnitIsTapDenied(unit) local x = u(unit); return x and x.tapped or false end
-- A unit's raid marker (1 star .. 8 skull) from stub.units[unit].mark, nil when unmarked.
function GetRaidTargetIndex(unit) local x = u(unit); return x and x.mark end
function UnitGetIncomingHeals(unit) local x = u(unit); return x and x.incomingHeals end
function UnitCastingInfo(unit) local x = u(unit); local c = x and x.cast; if c then return c.name, c.name, c.icon, c.start, c["end"], false, c.id, c.notInterruptible, c.spellID end end
function UnitChannelInfo(unit) local x = u(unit); local c = x and x.channel; if c then return c.name, c.name, c.icon, c.start, c["end"], false, c.notInterruptible, c.spellID end end
function GetNumGroupMembers() return stub.groupSize or 0 end
function IsInGroup() return (stub.groupSize or 0) > 0 end
function IsInRaid() return stub.inRaid == true end
-- Leadership/assist: tests set stub.isLeader / stub.isAssist directly (both false by default, solo).
-- Another member leads or assists when stub.units[unit].leader / .assist says so.
function UnitIsGroupLeader(unit)
    if unit == "player" then return stub.isLeader == true end
    local x = u(unit); return x and x.leader == true or false
end
function UnitIsGroupAssistant(unit)
    if unit == "player" then return stub.isAssist == true end
    local x = u(unit); return x and x.assist == true or false
end
-- Raid target/world markers: tests read stub.raidTargetCalls/stub.worldMarkerCalls (each a list of
-- { unit, index } or { action, index }) to see what a secure button's dispatched action would have called,
-- without a real client's SECURE_ACTIONS taint dispatch (the test wires a button's own OnClick to call these
-- directly, the same shape CompactRaidFrameManager.lua's plain OnClick handlers use).
stub.raidTargetCalls, stub.worldMarkerCalls = {}, {}
function SetRaidTarget(unit, index) table.insert(stub.raidTargetCalls, { unit = unit, index = index }) end
function RemoveRaidTargets() table.insert(stub.raidTargetCalls, { unit = nil, index = 0, all = true }) end
function PlaceRaidMarker(index) table.insert(stub.worldMarkerCalls, { action = "set", index = index }) end
function ClearRaidMarker(index) table.insert(stub.worldMarkerCalls, { action = "clear", index = index }) end
function IsRaidMarkerActive(index) return stub.activeWorldMarkers and stub.activeWorldMarkers[index] or false end
function CanBeRaidTarget(unit) local x = u(unit); return x ~= nil end
C_PartyInfo = { DoReadyCheck = function() stub.readyChecks = (stub.readyChecks or 0) + 1 end,
    DoCountdown = function(seconds) stub.countdowns = stub.countdowns or {}; table.insert(stub.countdowns, seconds); return true end }
function GetRaidRosterInfo(i) local x = u("raid" .. i); if not x then return end; return x.name, x.rank or 0, x.subgroup or 1, x.level or 1, x.classFileName or x.class, x.className or x.class end
function IsShiftKeyDown() return stub.shiftDown == true end
-- Spells the player knows (stub.spells[id] = true) and their icons.
function IsPlayerSpell(id) return stub.spells ~= nil and stub.spells[id] == true end
C_Spell = { GetSpellTexture = function(id) return "spell:" .. tostring(id) end,
    -- In range unless the unit is marked `far` (nil when it doesn't exist).
    IsSpellInRange = function(_, unit) local x = u(unit); if x then return not x.far end end }
-- Group range: the same `far` mark.
function UnitInRange(unit) local x = u(unit); if x then return not x.far, true end return false, false end
C_UnitAuras = {
    GetAuraDataByIndex = function(unit, i, filter)
        local x = u(unit); local list = x and x.auras and x.auras[filter or "HELPFUL"]
        return list and list[i]
    end,
    -- The first aura of that name (the client matches every rank of a spell by its name).
    GetAuraDataBySpellName = function(unit, name, filter)
        local x = u(unit); local list = x and x.auras and x.auras[filter or "HELPFUL"]
        for _, a in ipairs(list or {}) do
            if a.name == name then return a end
        end
        return nil
    end,
}

-- True while stub.auraSecret is set: lets a test exercise Plane's "skip a button touch while auras are
-- restricted" paths (Auras.lua's paintIcon) without a real client. Under it, a spell's auras stay readable only
-- when stub.openAuras[id] is set (the client leaves some buffs readable in instances and battlegrounds).
C_Secrets = {
    ShouldAurasBeSecret = function() return stub.auraSecret == true end,
    ShouldSpellAuraBeSecret = function(id) return stub.auraSecret == true and not (stub.openAuras and stub.openAuras[id]) end,
}

-- Nameplates: stub.addPlate("nameplate1") makes a base plate the client would hand over with NAME_PLATE_UNIT_ADDED.
C_NamePlate = {
    GetNamePlateForUnit = function(unit) return stub.plates[unit] end,
    GetNamePlates = function() local t = {}; for _, p in pairs(stub.plates) do t[#t + 1] = p end; return t end,
}
function stub.addPlate(unit, base)
    local plate = base or new("Frame", nil, WorldFrame)
    plate.namePlateUnitToken = unit
    plate.UnitFrame = rawget(plate, "UnitFrame") or new("Frame", nil, plate)
    plate.width, plate.height = 140, 40
    stub.plates[unit] = plate
    return plate
end
function stub.removePlate(unit) stub.plates[unit] = nil end

-- Wall clock: tests set stub.now (an os.time() epoch) to pick the hour `date("*t")` reports; GetGameTime is the
-- fallback modules use when `date` isn't available to addon code.
stub.now = os.time({ year = 2024, month = 1, day = 1, hour = 12, min = 0, sec = 0 })
function date(fmt, t) return os.date(fmt, t or stub.now) end
function GetGameTime()
    local t = os.date("*t", stub.now)
    return t.hour, t.min
end

--- Load an addon's files into one shared namespace, as the client does: each file gets (addonName, ns) as `...`.
function stub.load(addon, files, dir)
    local ns = {}
    dir = dir or addon
    for _, file in ipairs(files) do
        local chunk = assert(loadfile(dir .. "/" .. file))
        chunk(addon, ns)
    end
    return ns
end

return stub
