-- Hunter Helper: Dire Maul tribute marker bar.
--
-- 8 raid-marker icons + clear. Target a mob, click an icon to mark it (right-click any
-- icon or click the X to clear your target's marker). Secure buttons (/tm macro), so
-- they work in combat. Shown inside Dire Maul; move/resize it with /hh unlock like the
-- other bars. The icon on your current target has a gold frame; markers the addon sees
-- on living mobs are bright, free ones dimmed (a dead mob's marker counts as free).
-- No auto-marking: this client forbids addons from placing markers without a click
-- (SetRaidTarget raised the "blocked from an action" popup).

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

local BTN, GAP = 26, 3
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local BAR_ORDER = { 8, 7, 6, 5, 4, 3, 2, 1 }      -- skull first
local MARK_NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

local function T() local db = ns.DB and ns.DB() return db and db.tribute end
-- settings load after this file runs (ADDON_LOADED): treat "not loaded yet" as locked
local function Locked()
    return not ns.IsLocked or ns.IsLocked("markers")
end
local function MarkerName(i) return _G["RAID_TARGET_" .. i] or MARK_NAMES[i] end

local isHunter = false
local function InDireMaul()
    local name, _, _, _, _, _, _, instID = GetInstanceInfo()
    instID, name = Plain(instID), Plain(name)
    return instID == 429 or (type(name) == "string" and name:find("Dire Maul") ~= nil)
end

---------------------------------------------------------------------------- bar
local bar = CreateFrame("Frame", "HunterHelperMarkerBar", UIParent)
local COUNT = #BAR_ORDER + 1
bar:SetSize(COUNT * BTN + (COUNT - 1) * GAP, BTN)
bar:Hide()
ns.MakeElement("markers", bar, function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -430) end, true)
ns.MakeHandle(bar, "markers")
ns.AddMoverLook(bar, "Marker bar")

local buttons = {}
local function RegisterClicks(b)
    local down = Try(GetCVarBool, "ActionButtonUseKeyDown")
    b:RegisterForClicks(down and "AnyDown" or "AnyUp")
end

-- /tm needs a target; "/tm 0" clears. Falls back to the secure raidtarget action.
local HAS_TM = _G.SLASH_TARGET_MARKER1 ~= nil
local function ApplyArm(b)
    if InCombatLockdown() then return end
    if not Locked() then b:SetAttribute("type", nil) return end   -- dragging must not mark
    if HAS_TM then
        b:SetAttribute("type", "macro")
        b:SetAttribute("*macrotext1", "/tm " .. b.marker)
        b:SetAttribute("*macrotext2", "/tm 0")
    else
        b:SetAttribute("type", "raidtarget")
        b:SetAttribute("unit", "target")
        b:SetAttribute("*action1", b.marker == 0 and "clear" or "set")
        b:SetAttribute("*action2", "clear")
        b:SetAttribute("marker", b.marker)
    end
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.marker == 0 then
        GameTooltip:AddLine("Clear marker")
        GameTooltip:AddLine("Click: remove your target's marker", 1, 1, 1)
    else
        GameTooltip:AddLine(MarkerName(self.marker))
        GameTooltip:AddLine("Click: mark your target", 1, 1, 1)
        GameTooltip:AddLine("Right-click: clear your target's marker", 1, 1, 1)
    end
    if not Locked() then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

for i = 1, COUNT do
    local m = BAR_ORDER[i] or 0
    local b = CreateFrame("Button", "HunterHelperMarker" .. m, bar, "SecureActionButtonTemplate")
    b.marker = m
    b:SetSize(BTN, BTN)
    b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (BTN + GAP), 0)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.55)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    if m == 0 then
        b.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    else
        b.icon:SetTexture(ICON .. m)
    end
    -- gold frame: the marker on your target right now
    b.on = b:CreateTexture(nil, "OVERLAY")
    b.on:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.on:SetBlendMode("ADD")
    b.on:SetPoint("CENTER")
    b.on:SetSize(BTN * 1.8, BTN * 1.8)
    b.on:SetVertexColor(1, 0.85, 0.2)
    b.on:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    ns.MakeHandle(b, "markers")
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    RegisterClicks(b)        -- armed by Layout() once the settings are loaded
    buttons[i] = b
end

-- in-use markers are drawn bright, free ones dimmed (only what the addon can see)
local inUse = {}
local function PaintBar()
    if not bar:IsShown() then return end
    local tm = UnitExists("target") and Plain(Try(GetRaidTargetIndex, "target")) or nil
    for _, b in ipairs(buttons) do
        b.on:SetShown(b.marker ~= 0 and b.marker == tm)
        if b.marker ~= 0 then b.icon:SetAlpha(inUse[b.marker] and 1 or 0.55) end
    end
end

local pendingLayout = false
local unlockedLook
local function WantBar()
    local c = T()
    if not (isHunter and c and c.markBar) then return false end
    if not Locked() then return true end      -- show while positioning
    return InDireMaul()
end
local function Layout()
    if not T() then return end
    if InCombatLockdown() then pendingLayout = true return end
    pendingLayout = false
    local locked = Locked()
    if unlockedLook ~= not locked then
        unlockedLook = not locked
        for _, b in ipairs(buttons) do b:EnableMouseWheel(not locked) end
        bar:EnableMouse(not locked); bar:EnableMouseWheel(not locked)
        ns.ShowMoverLook(bar, not locked)
    end
    for _, b in ipairs(buttons) do ApplyArm(b) end
    ns.PlaceElement("markers")
    bar:SetShown(WantBar())
    PaintBar()
end
table.insert(ns.layoutHooks, function() Layout() end)

---------------------------------------------------------------------------- markers in use
-- claims[m] = { guid = guid or nil } for markers seen on living mobs (kept while they
-- are out of sight, freed when the mob is seen dead or seen without that marker)
local claims = {}

local function GuidOf(u)
    local g = Plain(Try(UnitGUID, u))
    return type(g) == "string" and g or nil
end
local function Same(a, b)
    local ok, same = pcall(UnitIsUnit, a, b)
    return ok and Plain(same) == true
end
local function FreeGuid(guid)
    if not guid then return end
    for m, c in pairs(claims) do
        if c.guid == guid then claims[m] = nil end
    end
end

local UNITS = { "target", "focus", "mouseover" }
for i = 1, 40 do UNITS[#UNITS + 1] = "nameplate" .. i end

local function Scan()
    local seen = {}
    for i = #UNITS, 1, -1 do       -- nameplates first, so target/focus/mouseover dedupe against them
        local u = UNITS[i]
        if UnitExists(u) then
            local dup = false
            if i <= 3 then
                for _, s in ipairs(seen) do if Same(u, s.u) then dup = true break end end
            end
            if not dup then
                local idx = Plain(Try(GetRaidTargetIndex, u))
                seen[#seen + 1] = { u = u, guid = GuidOf(u), idx = type(idx) == "number" and idx or nil,
                    dead = Plain(Try(UnitIsDeadOrGhost, u)) == true }
            end
        end
    end
    for _, s in ipairs(seen) do
        if s.guid then   -- this mob lost (or changed) its marker: drop its old claim
            for m, c in pairs(claims) do
                if c.guid == s.guid and m ~= s.idx then claims[m] = nil end
            end
        end
        if s.idx then
            if s.dead then claims[s.idx] = nil else claims[s.idx] = { guid = s.guid } end
        elseif s.dead then
            FreeGuid(s.guid)
        end
    end
    wipe(inUse)
    for m in pairs(claims) do inUse[m] = true end
end

---------------------------------------------------------------------------- events
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        isHunter = class == "HUNTER"
        if not isHunter then return end
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED",
            "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE", "NAME_PLATE_UNIT_REMOVED", "CVAR_UPDATE" }) do
            pcall(ev.RegisterEvent, ev, e)
        end
        Layout()
        return
    end
    if event == "NAME_PLATE_UNIT_REMOVED" then
        -- plates vanish on death: free the marker if that's why
        if Plain(Try(UnitIsDeadOrGhost, arg1)) == true then FreeGuid(GuidOf(arg1)) end
        return
    end
    if event == "CVAR_UPDATE" then
        if not InCombatLockdown() then for _, b in ipairs(buttons) do RegisterClicks(b) end end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        wipe(claims)
        Layout()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if pendingLayout then Layout() end
        return
    end
    -- PLAYER_TARGET_CHANGED, RAID_TARGET_UPDATE
    if bar:IsShown() then Scan() PaintBar() end
end)
ev:RegisterEvent("PLAYER_LOGIN")

local tick = 0
ev:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < 0.3 then return end
    tick = 0
    if bar:IsShown() then Scan() PaintBar() end
end)

---------------------------------------------------------------------------- API
local API = {}
function API.Set(k, v)
    local c = T()
    if not c then return end
    c[k] = v and true or false
    Layout()
    if pendingLayout then ns.Print("The marker bar will update after combat.") end
end
function API.Get(k) local c = T() return c and c[k] end
API.Layout = Layout
ns.Markers = API
