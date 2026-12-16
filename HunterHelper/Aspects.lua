-- Hunter Helper: aspects bar.
--
-- One button per aspect you know. Click to switch aspect, also mid-fight. Green frame =
-- the aspect that's on; yellow glow on Aspect of the Hawk when the Hawk reminder fires.
-- Buttons cast by name, so they always use your highest rank. The bar itself is built
-- by SpellBar.lua.

local ADDON, ns = ...

-- Bar order; ids = all ranks (Classic IDs, later-expansion ones kept in case Forever has
-- them). Unknown aspects are left off the bar.
local ASPECTS = {
    { ids = ns.HAWK_IDS },                       -- Aspect of the Hawk
    { ids = { 13163 } },                         -- Aspect of the Monkey
    { ids = { 5118 } },                          -- Aspect of the Cheetah
    { ids = { 13159 } },                         -- Aspect of the Pack
    { ids = { 20043, 20190, 27045, 49071 } },    -- Aspect of the Wild
    { ids = { 13161 } },                         -- Aspect of the Beast
    { ids = { 34074 } },                         -- Aspect of the Viper
    { ids = { 61846, 61847 } },                  -- Aspect of the Dragonhawk
}

local function KnowsEntry(e)
    for _, id in ipairs(e.ids) do if ns.Knows(id) then return true end end
    return ns.KnowsByName(ns.SpellName(e.ids[1])) and true or false   -- Forever may renumber
end

local function Entries()
    local list = {}
    for _, e in ipairs(ASPECTS) do
        if KnowsEntry(e) then list[#list + 1] = e end
    end
    return list
end

-- From your buffs; while the game hides them, keep the last known.
local function ReadActive(entries)
    if ns.AurasHidden() then return nil, false end
    for _, e in ipairs(entries) do
        if ns.PlayerHasAura(e.ids, ns.SpellName(e.ids[1])) then return e.ids[1], true end
    end
    return nil, true
end

local HAWK_KEY = ns.HAWK_IDS[1]

-- Active aspect for other displays (the Tribute HUD), independent of the bar being shown.
-- Read from your buffs; while the game hides them, the last known one, kept current by
-- your own aspect casts (and bar clicks whose spell ID was hidden).
--   returns key (entry.ids[1]) = that aspect is on, false = no aspect, nil = unknown
local aspectMemory = nil
local function EntryFor(spellID)
    local name = ns.SpellName(spellID)
    for _, e in ipairs(ASPECTS) do
        for _, id in ipairs(e.ids) do if id == spellID then return e.ids[1] end end
        if name and name == ns.SpellName(e.ids[1]) then return e.ids[1] end
    end
end
function ns.ActiveAspect()
    if not ns.AurasHidden() then
        aspectMemory = false
        for _, e in ipairs(ASPECTS) do
            if ns.PlayerHasAura(e.ids, ns.SpellName(e.ids[1])) then aspectMemory = e.ids[1] break end
        end
    end
    return aspectMemory
end
local aspectEv = CreateFrame("Frame")
pcall(aspectEv.RegisterUnitEvent, aspectEv, "UNIT_SPELLCAST_SUCCEEDED", "player")
aspectEv:SetScript("OnEvent", function(_, _, _, _, spellID)
    spellID = ns.Plain(spellID)
    if type(spellID) ~= "number" then return end
    local key = EntryFor(spellID)
    if key then aspectMemory = key end
end)

ns.AspectsBar = ns.CreateSpellBar({
    key = "aspects",
    frameName = "HunterHelperAspectsBar",
    label = "Aspects bar",
    defaultPos = function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -385) end,
    entries = Entries,
    readActive = ReadActive,
    needed = function() return ns.NeedHawk() and HAWK_KEY or nil end,
    events = { "UNIT_AURA" },
    -- keep the Hawk reminder in step when a click here switched aspect in combat
    onCast = function(key) aspectMemory = key ns.SetHawkMemory(key == HAWK_KEY) end,
    hints = {
        active = "Aspect on now",
        needed = "Aspect of the Hawk is off: click to cast",
        click = "Click to cast",
    },
})
