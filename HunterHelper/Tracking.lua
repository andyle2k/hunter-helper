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

ns.TrackingBar = ns.CreateSpellBar({
    key = "tracking",
    frameName = "HunterHelperTrackingBar",
    label = "Tracking bar",
    defaultPos = function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -345) end,
    entries = Entries,
    readActive = ReadActive,
    needed = function() return ns.TargetTrackSpell() end,
    hints = {
        active = "Tracking this now",
        needed = "Your target's creature type: click to track it",
        click = "Click to track",
    },
})
