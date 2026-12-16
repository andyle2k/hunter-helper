-- Hunter Helper: tracking bar.
--
-- One button per tracking spell you know (Track Beasts, Humanoids, Undead, ... plus
-- Find Herbs / Minerals / Treasure if you have them). Click to switch tracking, also
-- mid-fight. Green frame = tracking now; yellow glow = what your hostile target's
-- creature type needs. The bar itself is built by SpellBar.lua.

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

-- Bar order. Anything else the minimap tracking list offers as a known spell is added
-- after these.
local SPELLS = {
    1494,   -- Track Beasts
    19883,  -- Track Humanoids
    19884,  -- Track Undead
    19878,  -- Track Demons
    19880,  -- Track Elementals
    19882,  -- Track Giants
    19879,  -- Track Dragonkin
    19885,  -- Track Hidden
    2383,   -- Find Herbs (Herbalism)
    2580,   -- Find Minerals (Mining)
    2481,   -- Find Treasure (Dwarf)
}

local function Entries()
    local list, seen = {}, {}
    for _, id in ipairs(SPELLS) do
        seen[id] = true
        if ns.Knows(id) then list[#list + 1] = { ids = { id } } end
    end
    local num = Plain(Try(C_Minimap and C_Minimap.GetNumTrackingTypes)) or Plain(Try(GetNumTrackingTypes))
    local getInfo = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
    if type(num) == "number" and getInfo then
        for i = 1, num do
            local a, _, _, cat, _, f = Try(getInfo, i)
            local sid, kind
            if type(a) == "table" then sid, kind = a.spellID, a.type else sid, kind = f, cat end
            sid, kind = Plain(sid), Plain(kind)
            if type(sid) == "number" and not seen[sid] and (kind == nil or kind == "spell") and ns.Knows(sid) then
                seen[sid] = true
                list[#list + 1] = { ids = { sid } }
            end
        end
    end
    return list
end

-- From the minimap tracking API; when it can't tell, keep the last known.
local function ReadActive(entries)
    local anyKnown, found = false, nil
    for _, e in ipairs(entries) do
        local on, known = ns.IsTrackingActive(e.ids[1])
        if known then
            anyKnown = true
            if on then found = e.ids[1] end
        end
    end
    return found, anyKnown
end

-- Active tracking for other displays (the Tribute HUD), independent of the bar being shown.
-- From the minimap tracking list; when it can't tell, the last known one, kept current by
-- your own tracking casts (and bar clicks whose spell ID was hidden).
--   returns spellID, icon = tracking that; false = none; nil = unknown
local trackMemory, trackIcon = nil, nil
local IS_TRACK = {}
for _, id in ipairs(SPELLS) do IS_TRACK[id] = true end
function ns.ActiveTracking()
    local num = Plain(Try(C_Minimap and C_Minimap.GetNumTrackingTypes)) or Plain(Try(GetNumTrackingTypes))
    local getInfo = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
    if type(num) == "number" and getInfo then
        local readable, found, icon = false, false, nil
        for i = 1, num do
            local a, b, c, cat, _, f = Try(getInfo, i)
            local sid, kind, active, tex
            if type(a) == "table" then sid, kind, active, tex = a.spellID, a.type, a.active, a.texture
            else sid, kind, active, tex = f, cat, c, b end
            sid, kind, active, tex = Plain(sid), Plain(kind), Plain(active), Plain(tex)
            if type(sid) == "number" and (kind == nil or kind == "spell") and active ~= nil then
                readable = true
                if active and not found then found, icon = sid, tex end
            end
        end
        if readable then trackMemory, trackIcon = found, icon end
    end
    if trackMemory then return trackMemory, trackIcon or ns.SpellIcon(trackMemory) end
    return trackMemory
end
local function SetTrack(sid) trackMemory, trackIcon = sid, nil end
local trackEv = CreateFrame("Frame")
pcall(trackEv.RegisterUnitEvent, trackEv, "UNIT_SPELLCAST_SUCCEEDED", "player")
trackEv:SetScript("OnEvent", function(_, _, _, _, spellID)
    spellID = Plain(spellID)
    if type(spellID) ~= "number" then return end
    local name = ns.SpellName(spellID)
    if IS_TRACK[spellID] or (name and (name:find("^Track ") or name:find("^Find "))) then SetTrack(spellID) end
end)

ns.TrackingBar = ns.CreateSpellBar({
    key = "tracking",
    frameName = "HunterHelperTrackingBar",
    label = "Tracking bar",
    defaultPos = function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -345) end,
    entries = Entries,
    readActive = ReadActive,
    needed = function() return ns.TargetTrackSpell() end,
    onCast = function(key) SetTrack(key) end,
    hints = {
        active = "Tracking this now",
        needed = "Your target's creature type: click to track it",
        click = "Click to track",
    },
})
