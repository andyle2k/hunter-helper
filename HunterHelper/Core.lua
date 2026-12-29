-- Hunter Helper for WoW Forever (Interface 16001) - core logic and on-screen elements.
--
-- Warns when Trueshot Aura is off, when Aspect of the Hawk is not up, when you aren't
-- tracking the creature type you're fighting (Improved Tracking), and when ammo runs low.
-- Blizzard does not allow addons to cast on their own (CastSpellByName is protected), so
-- fixes are SecureActionButtons that we arm out of combat and YOU press (click or keybind).

local ADDON, ns = ...
local HH = CreateFrame("Frame", "HunterHelperFrame")

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local DEFAULTS = {
    -- warnings
    aura = true,            -- Trueshot Aura reminder
    hawk = true,            -- Aspect of the Hawk reminder
    track = true,           -- tracking reminder
    ammoWarn = true,        -- low ammo warning
    sound = true,           -- sound when a warning appears in combat
    requireTalent = true,   -- tracking reminder only with Improved Tracking
    impTrack = "auto",      -- "auto" | "on" | "off": override talent detection
    -- which targets are worth nagging about (tracking + Hawk)
    con = { grey = false, green = true, yellow = true, orange = true, red = true },
    always = { elite = true, rare = true, boss = true },
    -- display
    button = true,          -- show fix buttons
    ammoShow = true,        -- show ammo counter
    ammoLow = 200,          -- low ammo threshold (0 = never warn)
    locked = true,          -- false = everything unlocked
    unlocked = {},          -- element key -> true: unlocked on its own while the rest is locked
    scale = { alert = 1, buttons = 1, ammo = 1, consumables = 1, tracking = 1, aspects = 1, custom = 1 },
    pos = {},               -- element key -> { x, y } centre in UIParent units
    -- Dire Maul tribute assist (Tribute.lua); key/drink are nil until set.
    -- markBar: marker bar (Markers.lua)
    -- drinkBelow: the drink key only drinks below this mana % (100 = always drink)
    -- fallbackPresses: presses after FD with no combat drop before the key sends the pet anyway
    -- hud: big FD cooldown + in/out of combat indicators near the screen centre
    -- runPanel: Dire Maul run timer / checkpoints panel (TributeRuns.lua); the run log itself
    -- is db.tributeRuns (not a default, so "export all" leaves it out)
    -- fightLog: King fight timeline in each run; combatLog: switch on the game's /combatlog during runs
    tribute = { enabled = true, markBar = true, drinkBelow = 100, fallbackPresses = 14, hud = true, runPanel = true,
        fightLog = true, combatLog = false },
    -- raid consumables bar (Consumables.lua); cats[key] = false hides a category
    consumables = { enabled = true, onlyRaid = true, pack = false, guard = true, perRow = 10, cats = {} },
    -- tracking bar (Tracking.lua): one button per known tracking spell
    tracking = { enabled = true, onlyCombat = false },
    -- aspects bar (Aspects.lua): one button per known aspect
    aspects = { enabled = true, onlyCombat = false },
    -- custom action bar (CustomBar.lua): a rows x cols grid; slots[i] = { kind, id, name }
    custom = { enabled = true, rows = 1, cols = 6, showEmpty = true, onlyCombat = false, slots = {} },
    -- instance counter (Instances.lua); the list itself is account-wide: HunterHelperAccountDB
    instances = { enabled = true },
    -- minimap button (Options.lua); angle in degrees around the minimap
    minimap = { show = true, angle = 225 },
    -- Blizzard objective tracker ("All Objectives" / "Quests"): hide it, or collapse it on login / reload
    quests = { hide = false, startCollapsed = false },
}
local db

local function FillDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            FillDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

---------------------------------------------------------------------------
-- Spell data. IDs verified against a WoW Forever dump (2026-12); names are resolved
-- at runtime so other locales work.
---------------------------------------------------------------------------
-- Trueshot Aura: spellbook ranks 19506/20905/20906, talent node 1299346 (+1299348).
local TRUESHOT_IDS = { 19506, 20905, 20906, 1299346, 1299348, 27066 }
-- Improved Tracking: trait-tree spell 24293 on Forever. Wrath IDs kept as fallback.
local IMP_TRACKING_IDS = { 24293, 52783, 52785, 52786, 52787, 52788 }
local IMP_TRACKING_EN = "Improved Tracking"
-- Aspect of the Hawk ranks (Classic IDs; name lookup covers any Forever changes).
local HAWK_IDS = { 13165, 14318, 14319, 14320, 14321, 14322, 25296 }

-- creatureTypeID (2nd return of UnitCreatureType) -> tracking spell ID
local TRACK_BY_TYPE = {
    [1] = 1494,   -- Beast      -> Track Beasts
    [2] = 19879,  -- Dragonkin  -> Track Dragonkin
    [3] = 19878,  -- Demon      -> Track Demons
    [4] = 19880,  -- Elemental  -> Track Elementals
    [5] = 19882,  -- Giant      -> Track Giants
    [6] = 19884,  -- Undead     -> Track Undead
    [7] = 19883,  -- Humanoid   -> Track Humanoids
}
local TYPE_ID_BY_EN = { Beast = 1, Dragonkin = 2, Demon = 3, Elemental = 4, Giant = 5, Undead = 6, Humanoid = 7 }

---------------------------------------------------------------------------
-- Defensive API helpers
---------------------------------------------------------------------------
local function Try(f, ...)
    if type(f) ~= "function" then return end
    return (function(ok, ...) if ok then return ... end end)(pcall(f, ...))
end

local function IsSecret(v)
    return type(issecretvalue) == "function" and issecretvalue(v) or false
end

local function Plain(v)
    if v == nil or IsSecret(v) then return nil end
    return v
end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffabd473Hunter Helper:|r " .. tostring(msg))
end

local function InCombat()
    return InCombatLockdown() or Try(UnitAffectingCombat, "player") or false
end

local function SpellName(id)
    local n = Try(C_Spell and C_Spell.GetSpellName, id)
    if not n then n = Try(GetSpellInfo, id) end
    return Plain(n)
end

local function SpellIcon(id)
    local t = Try(C_Spell and C_Spell.GetSpellTexture, id)
    if not t then t = Try(GetSpellTexture, id) end
    return Plain(t)
end

local function Knows(id)
    if Try(IsPlayerSpell, id) then return true end
    if Try(C_SpellBook and C_SpellBook.IsSpellKnown, id) then return true end
    if Try(IsSpellKnown, id) then return true end
    return false
end

-- Spellbook lookup by name (resolves only spells the player has)
local function KnowsByName(name)
    if not name then return false end
    local info = Try(C_Spell and C_Spell.GetSpellInfo, name)
    if type(info) == "table" and info.spellID then return true, info.spellID end
    local n, _, _, _, _, _, sid = Try(GetSpellInfo, name)
    if n then return true, sid end
    return false
end

local function KnowsAny(ids, name)
    for _, id in ipairs(ids) do if Knows(id) then return true, "id " .. id end end
    local ok, sid = KnowsByName(name)
    if ok then return true, "name" .. (sid and (" (id " .. sid .. ")") or "") end
    return false
end

local function PlayerHasAura(ids, name)
    local U = C_UnitAuras
    if U and U.GetPlayerAuraBySpellID then
        for _, id in ipairs(ids) do
            if Try(U.GetPlayerAuraBySpellID, id) then return true end
        end
    end
    if name and U and U.GetAuraDataBySpellName then
        if Try(U.GetAuraDataBySpellName, "player", name, "HELPFUL") then return true end
    end
    if U and U.GetAuraDataByIndex then
        for i = 1, 40 do
            local a = Try(U.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not a then break end
            local sid, n = Plain(a.spellId), Plain(a.name)
            if name and n == name then return true end
            if sid then for _, id in ipairs(ids) do if id == sid then return true end end end
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local n, _, _, _, _, _, _, _, _, sid = Try(UnitBuff, "player", i)
            if not n then break end
            if Plain(n) == name then return true end
            sid = Plain(sid)
            if sid then for _, id in ipairs(ids) do if id == sid then return true end end end
        end
    end
    return false
end

-- WoW Forever hides auras from addons while restrictions apply: the read errors with
-- "Auras cannot be accessed when secret while tainted". This is NOT tied to the combat
-- flag: after Feign Death drops combat (e.g. at an encounter) auras can stay hidden.
-- So test the API itself: an error or a secret value means blind; a clean nil just
-- means "no buffs".
local function AurasHidden()
    local U = C_UnitAuras
    if not (U and U.GetAuraDataByIndex) then return false end
    local ok, a = pcall(U.GetAuraDataByIndex, "player", 1, "HELPFUL")
    if not ok then return true end
    if a ~= nil and (IsSecret(a) or (type(a) == "table" and (IsSecret(a.spellId) or IsSecret(a.name)))) then
        return true
    end
    return false
end
local function AuraListReadable() return not AurasHidden() end

-- While auras are hidden (and no UNIT_AURA arrives) the state is the last one actually
-- seen, updated by the player's own casts (OnPlayerCast).
-- (IsCurrentAction/IsCurrentSpell were tested and stay false for aspects/auras.)
local buffMemory = {}
local function BuffActive(key, ids, name)
    if PlayerHasAura(ids, name) then buffMemory[key] = true return true end
    if AurasHidden() then
        -- can't see: keep the last known state; with nothing known, don't nag
        if buffMemory[key] == nil then return true end
        return buffMemory[key]
    end
    buffMemory[key] = false
    return false
end

---------------------------------------------------------------------------
-- Detection
---------------------------------------------------------------------------
local function TrueshotName() return SpellName(TRUESHOT_IDS[1]) or "Trueshot Aura" end
local function HawkName() return SpellName(HAWK_IDS[1]) or "Aspect of the Hawk" end

-- WoW Forever hides the player's buff list in combat (verified by dump: aura reads error
-- with "secret while tainted"). UNIT_SPELLCAST_SUCCEEDED still reports the player's own
-- casts with readable spell IDs (verified), so they keep the remembered state current.
local OTHER_ASPECT_IDS = { 13163, 5118, 13159, 13161, 20043, 20190, 34074, 61846 }
local function IdIn(ids, id)
    for _, v in ipairs(ids) do if v == id then return true end end
    return false
end

-- Set by PostClick on our secure buttons: which buff the click was meant to apply.
-- In combat the cast event's spell ID can be a secret value, so a successful cast right
-- after one of our clicks is taken as that buff going up.
local lastClick = nil
local CLICK_WINDOW = 1.0

local function NoteClick(kind)
    if kind then lastClick = { kind = kind, t = GetTime() } end
end

local function OnPlayerCast(spellID)
    spellID = Plain(spellID)
    if type(spellID) ~= "number" then
        if lastClick and GetTime() - lastClick.t <= CLICK_WINDOW then
            buffMemory[lastClick.kind] = true
        end
        lastClick = nil
        return
    end
    lastClick = nil
    local name = SpellName(spellID)
    if IdIn(TRUESHOT_IDS, spellID) or (name and name == TrueshotName()) then
        buffMemory.trueshot = true
    elseif IdIn(HAWK_IDS, spellID) or (name and name == HawkName()) then
        buffMemory.hawk = true
    elseif IdIn(OTHER_ASPECT_IDS, spellID) or (name and name:find("^Aspect of the ")) then
        buffMemory.hawk = false  -- aspects replace each other
    end
end

local function ImpTrackingNames()
    local set = { [IMP_TRACKING_EN] = true }
    for _, id in ipairs(IMP_TRACKING_IDS) do
        local n = SpellName(id); if n then set[n] = true end
    end
    return set
end

local function LegacyTalentHas(names)
    local tabs = Plain(Try(GetNumTalentTabs))
    if type(tabs) ~= "number" or not GetTalentInfo then return nil end
    for tab = 1, tabs do
        local count = Plain(Try(GetNumTalents, tab)) or 0
        for i = 1, count do
            local a, _, _, _, rank = Try(GetTalentInfo, tab, i)
            local name
            if type(a) == "table" then name, rank = a.name, a.rank else name = a end
            name, rank = Plain(name), Plain(rank)
            if name and names[name] then return (rank or 0) > 0 end
        end
    end
    return nil
end

local function TraitTalentHas(names)
    local T = C_Traits
    if type(T) ~= "table" or not T.GetConfigInfo or not T.GetTreeNodes or not T.GetNodeInfo then return nil end
    local configID = Plain(Try(C_ClassTalents and C_ClassTalents.GetActiveConfigID))
    local S = C_SpecializationInfo
    if not configID and S and S.GetActiveSpecGroup and S.GetCombatConfigIDForSpecGroup then
        local g = Plain(Try(S.GetActiveSpecGroup))
        if g then configID = Plain(Try(S.GetCombatConfigIDForSpecGroup, g)) end
    end
    if not configID then return nil end
    local config = Try(T.GetConfigInfo, configID)
    local treeID = type(config) == "table" and type(config.treeIDs) == "table" and config.treeIDs[1]
    if not treeID then return nil end
    local nodes = Try(T.GetTreeNodes, treeID)
    if type(nodes) ~= "table" then return nil end
    local found = nil
    for _, nodeID in ipairs(nodes) do
        local info = Try(T.GetNodeInfo, configID, nodeID)
        if type(info) == "table" and type(info.entryIDs) == "table" then
            for _, entryID in ipairs(info.entryIDs) do
                local entry = Try(T.GetEntryInfo, configID, entryID)
                local def = entry and entry.definitionID and Try(T.GetDefinitionInfo, entry.definitionID)
                local sid = def and Plain(def.spellID)
                local n = def and (Plain(def.overrideName) or (sid and SpellName(sid)))
                if n and names[n] then
                    local active = info.activeEntry and info.activeEntry.entryID == entryID
                    local rank = Plain(info.activeRank) or Plain(info.currentRank) or 0
                    if active and rank > 0 then return true end
                    found = false
                end
            end
        end
    end
    return found
end

local function HasImprovedTracking()
    if db.impTrack == "on" then return true, "forced on" end
    if db.impTrack == "off" then return false, "forced off" end
    for _, id in ipairs(IMP_TRACKING_IDS) do if Knows(id) then return true, "spell id " .. id end end
    local names = ImpTrackingNames()
    local r = LegacyTalentHas(names)
    if r ~= nil then return r, "legacy talent tree" end
    r = TraitTalentHas(names)
    if r ~= nil then return r, "trait talent tree" end
    return false, "not found in talents"
end

-- returns active(bool), determinable(bool)
local function IsTrackingActive(spellID)
    local name = SpellName(spellID)
    local num = Plain(Try(C_Minimap and C_Minimap.GetNumTrackingTypes)) or Plain(Try(GetNumTrackingTypes))
    local getInfo = (C_Minimap and C_Minimap.GetTrackingInfo) or GetTrackingInfo
    if type(num) == "number" and getInfo then
        for i = 1, num do
            local a, _, c, _, _, f = Try(getInfo, i)
            local n, active, sid
            if type(a) == "table" then n, active, sid = a.name, a.active, a.spellID
            else n, active, sid = a, c, f end
            n, sid = Plain(n), Plain(sid)
            if (sid and sid == spellID) or (n and name and n == name) then
                if IsSecret(active) then return false, false end
                return active and true or false, true
            end
        end
    end
    local tex = Plain(Try(GetTrackingTexture))
    if tex then return tex == SpellIcon(spellID), true end
    if PlayerHasAura({ spellID }, name) then return true, true end
    return false, false
end

local function HostileTarget()
    return UnitExists("target") and Try(UnitCanAttack, "player", "target")
        and not Try(UnitIsDeadOrGhost, "target")
end

local function TargetTrackSpell()
    if not HostileTarget() then return nil end
    local tname, tid = Try(UnitCreatureType, "target")
    tid = Plain(tid)
    if not tid then tid = TYPE_ID_BY_EN[Plain(tname) or ""] end
    local sid = tid and TRACK_BY_TYPE[tid]
    if sid and Knows(sid) then return sid end
    return nil
end

-- Level colour of the target: "grey" | "green" | "yellow" | "orange" | "red"
local function TargetCon()
    local lvl = Plain(Try(UnitLevel, "target"))
    local pl = Plain(Try(UnitLevel, "player"))
    if type(lvl) ~= "number" or type(pl) ~= "number" then return nil end
    if lvl < 0 then return "red" end  -- skull
    local diff = lvl - pl
    if diff >= 5 then return "red" end
    if diff >= 3 then return "orange" end
    if diff >= -2 then return "yellow" end
    -- Forever: C_QuestLog.GetTrivialRange(); other clients: GetQuestGreenRange()
    local range = Plain(Try(C_QuestLog and C_QuestLog.GetTrivialRange)) or Plain(Try(GetQuestGreenRange))
    if type(range) ~= "number" then
        -- Classic grey-level formula as a last resort
        local grey = (pl <= 5) and 0 or (pl <= 39 and (pl - 5 - math.floor(pl / 10)) or (pl - 1 - math.floor(pl / 5)))
        range = pl - grey - 1
    end
    return (-diff <= range) and "green" or "grey"
end

local function TargetKind()
    local c = Plain(Try(UnitClassification, "target")) or "normal"
    local lvl = Plain(Try(UnitLevel, "target"))
    local boss = c == "worldboss" or (lvl == -1 and (c == "elite" or c == "rareelite"))
    local elite = c == "elite" or c == "rareelite" or c == "worldboss"
    local rare = c == "rare" or c == "rareelite"
    return boss, elite, rare
end

-- Is the current hostile target worth a nag? (level colour, or always-on categories)
local function TargetWorthIt()
    local boss, elite, rare = TargetKind()
    if boss and db.always.boss then return true end
    if elite and db.always.elite then return true end
    if rare and db.always.rare then return true end
    local con = TargetCon()
    return con ~= nil and db.con[con] == true
end

---------------------------------------------------------------------------
-- Ammo
---------------------------------------------------------------------------
local ammoSlot
local AMMO_WEAPON_SUBCLASS = { [2] = true, [3] = true, [18] = true }  -- bow, gun, crossbow

local function AmmoSlot()
    if ammoSlot == nil then
        ammoSlot = Plain(Try(GetInventorySlotInfo, "AmmoSlot")) or false
    end
    return ammoSlot
end

-- returns count (nil = ammo not applicable), icon
local function AmmoInfo()
    local slot = AmmoSlot()
    if not slot then return nil end
    local rangedSlot = INVSLOT_RANGED or 18
    local rangedID = Plain(Try(GetInventoryItemID, "player", rangedSlot))
    if not rangedID then return nil end
    local _, _, _, _, _, classID, subClassID = Try(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, rangedID)
    if classID and subClassID and not (classID == 2 and AMMO_WEAPON_SUBCLASS[subClassID]) then
        return nil  -- thrown or no ranged weapon that uses ammo
    end
    local id = Plain(Try(GetInventoryItemID, "player", slot))
    if not id then return 0, nil end
    local count = Plain(Try(GetInventoryItemCount, "player", slot))
    if type(count) ~= "number" or count <= 1 then
        local c2 = Plain(Try(C_Item and C_Item.GetItemCount, id)) or Plain(Try(GetItemCount, id))
        if type(c2) == "number" then count = c2 end
    end
    local icon = Plain(Try(GetInventoryItemTexture, "player", slot))
    return count or 0, icon
end

---------------------------------------------------------------------------
-- Movable / scalable elements
--   Unlocked: drag to move, mouse wheel to resize. Positions are saved as the
--   element's centre in UIParent units, so resizing keeps it in place.
---------------------------------------------------------------------------
local MIN_SCALE, MAX_SCALE = 0.5, 2.5
local elements = {}   -- key -> { frame, default = function(frame), secure = bool }
ns.layoutHooks = {}   -- other files: function(anyUnlocked) run at the end of ApplyLayout

-- An element is unlocked when everything is (db.locked == false) or it was unlocked on
-- its own (db.unlocked[key], from the minimap menu). Before settings load: locked.
local function IsLocked(key)
    if not db then return true end
    if db.locked == false then return false end
    return not (key and db.unlocked[key])
end

local function AnyUnlocked()
    return db ~= nil and (db.locked == false or next(db.unlocked) ~= nil)
end

local function SavePos(key)
    local f = elements[key].frame
    local x, y = f:GetCenter()
    if not x then return end
    local s = f:GetScale()
    db.pos[key] = { x * s, y * s }
end

local function PlaceElement(key)
    local e = elements[key]
    if e.secure and InCombatLockdown() then return false end
    local f = e.frame
    f:SetScale(db.scale[key] or 1)
    f:ClearAllPoints()
    local p = db.pos[key]
    if p then
        local s = f:GetScale()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", p[1] / s, p[2] / s)
    else
        e.default(f)
    end
    return true
end

local function SetElementScale(key, scale)
    scale = math.max(MIN_SCALE, math.min(MAX_SCALE, math.floor(scale * 20 + 0.5) / 20))
    if elements[key].secure and InCombatLockdown() then return end
    if not db.pos[key] then SavePos(key) end  -- pin the centre before rescaling
    db.scale[key] = scale
    PlaceElement(key)
    if ns.RefreshOptions then ns.RefreshOptions() end
end

local function MakeElement(key, frame, default, secure)
    elements[key] = { frame = frame, default = default, secure = secure }
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
end

-- Wire drag + wheel on a handle (the element itself or one of its children).
local function MakeHandle(handle, key)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        local e = elements[key]
        if IsLocked(key) or (e.secure and InCombatLockdown()) then return end
        e.frame:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        local f = elements[key].frame
        f:StopMovingOrSizing()
        SavePos(key)
        PlaceElement(key)
    end)
    handle:SetScript("OnMouseWheel", function(_, delta)
        if IsLocked(key) then return end
        SetElementScale(key, (db.scale[key] or 1) + delta * 0.05)
    end)
end

-- Shared "unlocked" look: dark backdrop + label
local function AddMoverLook(frame, label)
    frame.moverBg = frame:CreateTexture(nil, "BACKGROUND")
    frame.moverBg:SetPoint("TOPLEFT", -4, 4)
    frame.moverBg:SetPoint("BOTTOMRIGHT", 4, -4)
    frame.moverBg:SetColorTexture(0.1, 0.3, 0.1, 0.45)
    frame.moverLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.moverLabel:SetPoint("BOTTOM", frame, "TOP", 0, 6)
    frame.moverLabel:SetText(label .. "  |cffaaaaaa(drag / wheel)|r")
    frame.moverBg:Hide(); frame.moverLabel:Hide()
end

local function ShowMoverLook(frame, on)
    frame.moverBg:SetShown(on); frame.moverLabel:SetShown(on)
end

---------------------------------------------------------------------------
-- UI: alert text
---------------------------------------------------------------------------
local ALERT_LINES = 4
local alert = CreateFrame("Frame", "HunterHelperAlert", UIParent)
alert:SetSize(440, 30)
alert:SetFrameStrata("HIGH")
MakeElement("alert", alert, function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -170) end)
MakeHandle(alert, "alert")
AddMoverLook(alert, "Hunter Helper alerts")
alert.lines = {}
for i = 1, ALERT_LINES do
    local fs = alert:CreateFontString(nil, "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT, 24, "OUTLINE")
    if i == 1 then fs:SetPoint("TOP", 0, 0) else fs:SetPoint("TOP", alert.lines[i - 1], "BOTTOM", 0, -4) end
    alert.lines[i] = fs
end
local pulse = alert:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(1); fade:SetToAlpha(0.25); fade:SetDuration(0.45)
alert:Hide()

local function SetAlertLines(list)
    for i = 1, ALERT_LINES do alert.lines[i]:SetText(list[i] or "") end
    local n = math.max(1, #list)
    alert:SetHeight(n * 28)
end

---------------------------------------------------------------------------
-- UI: ammo counter
---------------------------------------------------------------------------
local ammo = CreateFrame("Frame", "HunterHelperAmmo", UIParent)
ammo:SetSize(90, 28)
MakeElement("ammo", ammo, function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, -160) end)
MakeHandle(ammo, "ammo")
AddMoverLook(ammo, "Ammo")
ammo.icon = ammo:CreateTexture(nil, "ARTWORK")
ammo.icon:SetSize(26, 26)
ammo.icon:SetPoint("LEFT")
ammo.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
ammo.text = ammo:CreateFontString(nil, "OVERLAY")
ammo.text:SetFont(STANDARD_TEXT_FONT, 18, "OUTLINE")
ammo.text:SetPoint("LEFT", ammo.icon, "RIGHT", 6, 0)
ammo:Hide()

---------------------------------------------------------------------------
-- UI: secure fix buttons, on a bar that moves/scales as one element
--   HunterHelperAuraButton  - Trueshot Aura
--   HunterHelperHawkButton  - Aspect of the Hawk
--   HunterHelperTrackButton - the tracking your target needs
--   HunterHelperFixButton   - invisible "smart" keybind target
-- Secure buttons (and the bar that holds them) can only change out of combat.
---------------------------------------------------------------------------
local BTN_SIZE, BTN_GAP = 44, 8

local bar = CreateFrame("Frame", "HunterHelperButtonBar", UIParent)
bar:SetSize(BTN_SIZE, BTN_SIZE)
MakeElement("buttons", bar, function(f) f:SetPoint("TOP", UIParent, "TOP", 0, -290) end, true)
MakeHandle(bar, "buttons")
AddMoverLook(bar, "Fix buttons")

local function MakeButton(name, title)
    local b = CreateFrame("Button", name, bar, "SecureActionButtonTemplate")
    b:Hide()
    b:SetSize(BTN_SIZE, BTN_SIZE)
    b:SetPoint("CENTER")
    b.title = title
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.glow:SetPoint("CENTER")
    b.glow:SetSize(BTN_SIZE * 1.8, BTN_SIZE * 1.8)
    b.glow:SetVertexColor(1, 0.85, 0.2)
    b.key = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
    b.key:SetPoint("TOPRIGHT", -2, -2)
    b.glowAnim = b:CreateAnimationGroup()
    b.glowAnim:SetLooping("BOUNCE")
    local a = b.glowAnim:CreateAnimation("Alpha")
    a:SetTarget(b.glow); a:SetFromAlpha(1); a:SetToAlpha(0.2); a:SetDuration(0.5)
    MakeHandle(b, "buttons")
    b:SetScript("OnEnter", function(self)
        if self:GetAlpha() == 0 then return end  -- faded out in combat: stay invisible
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Hunter Helper: " .. self.title)
        GameTooltip:AddLine(self.armed and ("Click to cast: " .. self.armed) or "Nothing to fix", 1, 1, 1)
        GameTooltip:AddLine("Key Bindings > AddOns > Hunter Helper", 0.7, 0.7, 0.7)
        if not IsLocked("buttons") then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local auraBtn = MakeButton("HunterHelperAuraButton", "Trueshot Aura")
local hawkBtn = MakeButton("HunterHelperHawkButton", "Aspect of the Hawk")
local trackBtn = MakeButton("HunterHelperTrackButton", "Tracking")
local VISIBLE_BUTTONS = { auraBtn, hawkBtn, trackBtn }

-- Keybind-only button: never visible, but Click() from a binding still works.
local smartBtn = CreateFrame("Button", "HunterHelperFixButton", bar, "SecureActionButtonTemplate")
smartBtn:SetSize(1, 1)
smartBtn:SetPoint("CENTER")
smartBtn:SetAlpha(0)
smartBtn:EnableMouse(false)

local ALL_BUTTONS = { auraBtn, hawkBtn, trackBtn, smartBtn }

-- PostClick runs after the secure cast (also for keybinds); it is not protected.
for _, b in ipairs(ALL_BUTTONS) do
    b:SetScript("PostClick", function(self) if self.armed then NoteClick(self.armedKind) end end)
end

local function RegisterClicks()
    local down = Try(GetCVarBool, "ActionButtonUseKeyDown")
    for _, b in ipairs(ALL_BUTTONS) do b:RegisterForClicks(down and "AnyDown" or "AnyUp") end
end

-- kind: "trueshot" | "hawk" | nil - which remembered buff a successful click turns on
local function Arm(b, spellName, spellID, kind)  -- out of combat only
    if InCombatLockdown() then return end
    b.armedID = spellName and spellID or nil
    b.armedKind = spellName and kind or nil
    b.armed = spellName
    b:SetAttribute("type", spellName and "spell" or nil)
    b:SetAttribute("spell", spellName)
end

-- Out of combat: show buttons that have work to do, side by side, centred on the bar.
local function LayoutButtons(wantShown)
    if InCombatLockdown() then return end
    local shown = {}
    for _, b in ipairs(VISIBLE_BUTTONS) do
        if db.button and (wantShown[b] or not IsLocked("buttons")) then shown[#shown + 1] = b else b:Hide() end
    end
    local n = math.max(1, #shown)
    bar:SetWidth(n * BTN_SIZE + (n - 1) * BTN_GAP)
    for i, b in ipairs(shown) do
        b:ClearAllPoints()
        b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (BTN_SIZE + BTN_GAP), 0)
        b:Show()
    end
end

local function BindingLabel(name)
    local key = Try(GetBindingKey, "CLICK " .. name .. ":LeftButton")
    if not key then return "" end
    return Try(GetBindingText, key, "KEY_", true) or key
end

-- Look of one visible button; also runs in combat (alpha and textures are not protected).
local function Paint(b, wanted)
    b.icon:SetTexture(b.armedID and SpellIcon(b.armedID) or 134400)
    local ready = b.armed ~= nil and b.armed == wanted
    -- Secure buttons can't be hidden in combat, but alpha is free: a fixed (or no longer
    -- matching) button turns fully transparent until combat ends and it can be hidden.
    b:SetAlpha((ready or not IsLocked("buttons")) and 1 or 0)
    if ready then
        b.glow:Show(); if not b.glowAnim:IsPlaying() then b.glowAnim:Play() end
    else
        b.glowAnim:Stop(); b.glow:Hide()
    end
    local k = BindingLabel(b:GetName())
    if k == "" then k = BindingLabel("HunterHelperFixButton") end
    b.key:SetText(k)
end

---------------------------------------------------------------------------
-- Lock / layout
---------------------------------------------------------------------------
local pendingLayout = false

local function ApplyLayout()
    if not db then return end
    pendingLayout = false
    for key in pairs(elements) do
        if not PlaceElement(key) then pendingLayout = true end
    end
    local alertU, ammoU, barU = not IsLocked("alert"), not IsLocked("ammo"), not IsLocked("buttons")
    alert:EnableMouse(alertU); alert:EnableMouseWheel(alertU)
    ammo:EnableMouse(ammoU); ammo:EnableMouseWheel(ammoU)
    ShowMoverLook(alert, alertU)
    ShowMoverLook(ammo, ammoU)
    if InCombatLockdown() then
        pendingLayout = true
    else
        bar:EnableMouse(barU); bar:EnableMouseWheel(barU)
        for _, b in ipairs(VISIBLE_BUTTONS) do b:EnableMouseWheel(barU) end
        ShowMoverLook(bar, barU)
    end
    for _, hook in ipairs(ns.layoutHooks) do hook(AnyUnlocked()) end
end

---------------------------------------------------------------------------
-- Core evaluation
---------------------------------------------------------------------------
local isHunter = false
local cache = { knowsTrueshot = false, knowsHawk = false, impTrack = false }
local lastWarnKey, lastSoundAt = nil, 0

local function RefreshKnowledge()
    cache.knowsTrueshot, cache.trueshotHow = KnowsAny(TRUESHOT_IDS, TrueshotName())
    cache.knowsHawk, cache.hawkHow = KnowsAny(HAWK_IDS, HawkName())
    cache.impTrack, cache.impTrackHow = HasImprovedTracking()
end

local state = {}

local function Evaluate()
    if not isHunter or not db then return end
    local inCombat = InCombat()
    local blocked = Try(UnitIsDeadOrGhost, "player") or Try(UnitOnTaxi, "player")
    local hostile = HostileTarget()
    local worth = hostile and TargetWorthIt()

    -- Trueshot Aura: always wanted when known
    local needAura = db.aura and cache.knowsTrueshot and not blocked
        and not BuffActive("trueshot", TRUESHOT_IDS, TrueshotName())

    -- Aspect of the Hawk: in combat (unless the target isn't worth it), or out of
    -- combat while targeting something worth fighting.
    local hawkOff = cache.knowsHawk and not BuffActive("hawk", HAWK_IDS, HawkName())
    local needHawk = false
    if db.hawk and hawkOff and not blocked then
        if inCombat then needHawk = (not hostile) or worth
        else needHawk = worth and not Try(IsMounted) end
    end

    -- Tracking
    local trackSpell
    if db.track and not blocked and worth and (cache.impTrack or not db.requireTalent) then
        local sid = TargetTrackSpell()
        if sid then
            local active, known = IsTrackingActive(sid)
            if known and not active then trackSpell = sid end
        end
    end

    -- Ammo
    local ammoCount, ammoIcon = AmmoInfo()
    local lowAmmo = db.ammoWarn and ammoCount ~= nil and db.ammoLow > 0 and ammoCount < db.ammoLow and not blocked

    state.needAura, state.needHawk, state.trackSpell, state.ammo = needAura, needHawk, trackSpell, ammoCount

    -- Alert text
    local lines = {}
    if needAura then lines[#lines + 1] = "|cffffd100" .. TrueshotName():upper() .. " IS OFF|r" end
    if needHawk then lines[#lines + 1] = "|cff40c0ff" .. HawkName():upper() .. "!|r" end
    if trackSpell then lines[#lines + 1] = "|cffff7f00" .. (SpellName(trackSpell) or "Track"):upper() .. "!|r" end
    if lowAmmo then
        lines[#lines + 1] = (ammoCount == 0 and "|cffff2020NO AMMO!|r") or ("|cffff4040LOW AMMO: " .. ammoCount .. "|r")
    end
    if #lines > 0 then
        SetAlertLines(lines)
        alert:Show()
        if inCombat then
            if not pulse:IsPlaying() then pulse:Play() end
            local key = table.concat(lines, "|")
            if db.sound and key ~= lastWarnKey and GetTime() - lastSoundAt > 3 then
                lastSoundAt = GetTime()
                PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
            end
            lastWarnKey = key
        else
            pulse:Stop(); alert:SetAlpha(1); lastWarnKey = nil
        end
    elseif IsLocked("alert") then
        pulse:Stop(); alert:Hide(); lastWarnKey = nil
    else
        pulse:Stop(); alert:SetAlpha(1)
        SetAlertLines({ "|cffaaaaaaAlert text appears here|r" })
        alert:Show()
    end

    -- Ammo counter
    if (db.ammoShow and ammoCount ~= nil) or not IsLocked("ammo") then
        local c = ammoCount or 0
        ammo.icon:SetTexture(ammoIcon or 132382)
        ammo.text:SetText(ammoCount and tostring(c) or "-")
        if ammoCount == nil then ammo.text:SetTextColor(0.7, 0.7, 0.7)
        elseif db.ammoLow > 0 and c < db.ammoLow / 4 then ammo.text:SetTextColor(1, 0.15, 0.15)
        elseif db.ammoLow > 0 and c < db.ammoLow then ammo.text:SetTextColor(1, 0.6, 0.1)
        else ammo.text:SetTextColor(1, 1, 1) end
        ammo:SetWidth(32 + ammo.text:GetStringWidth())
        ammo:Show()
    else
        ammo:Hide()
    end

    -- Fix buttons. Out of combat, Aura and Hawk are armed whenever their buff is off so
    -- their keybinds still work if a fight starts; they are only shown when warned about.
    local auraName = needAura and TrueshotName() or nil
    local hawkName = needHawk and HawkName() or nil
    local trackName = trackSpell and SpellName(trackSpell) or nil
    if not InCombatLockdown() then
        local auraArm = cache.knowsTrueshot and db.aura and not BuffActive("trueshot", TRUESHOT_IDS, TrueshotName())
        local hawkArm = db.hawk and hawkOff
        Arm(auraBtn, auraArm and TrueshotName() or nil, TRUESHOT_IDS[1], "trueshot")
        Arm(hawkBtn, hawkArm and HawkName() or nil, HAWK_IDS[1], "hawk")
        Arm(trackBtn, trackName, trackSpell)
        if auraArm then Arm(smartBtn, TrueshotName(), TRUESHOT_IDS[1], "trueshot")
        elseif trackName then Arm(smartBtn, trackName, trackSpell)
        elseif hawkArm then Arm(smartBtn, HawkName(), HAWK_IDS[1], "hawk")
        else Arm(smartBtn, nil) end
        LayoutButtons({ [auraBtn] = auraName ~= nil, [hawkBtn] = hawkName ~= nil, [trackBtn] = trackName ~= nil })
    end
    Paint(auraBtn, auraName)
    Paint(hawkBtn, hawkName)
    Paint(trackBtn, trackName)
end

---------------------------------------------------------------------------
-- API for Options.lua and slash commands
---------------------------------------------------------------------------
ns.Print = Print
ns.DB = function() return db end
ns.Try, ns.Plain = Try, Plain
-- spell / tracking helpers for Tracking.lua
ns.SpellName, ns.SpellIcon, ns.Knows = SpellName, SpellIcon, Knows
ns.IsTrackingActive, ns.TargetTrackSpell = IsTrackingActive, TargetTrackSpell
-- aspect helpers for Aspects.lua
ns.HAWK_IDS, ns.KnowsByName = HAWK_IDS, KnowsByName
ns.PlayerHasAura, ns.AurasHidden = PlayerHasAura, AurasHidden
ns.NeedHawk = function() return state.needHawk and true or false end
function ns.SetHawkMemory(on)   -- an aspects-bar click switched aspect while auras were hidden
    buffMemory.hawk = on and true or false
    Evaluate()
end
-- movable-element helpers for the other files
ns.MakeElement, ns.MakeHandle = MakeElement, MakeHandle
ns.AddMoverLook, ns.ShowMoverLook = AddMoverLook, ShowMoverLook
ns.PlaceElement = PlaceElement
ns.Evaluate = Evaluate
ns.ApplyLayout = ApplyLayout
ns.SetElementScale = SetElementScale
ns.RefreshKnowledge = function() RefreshKnowledge(); Evaluate() end

ns.IsLocked, ns.AnyUnlocked = IsLocked, AnyUnlocked
-- for ImportExport.lua
ns.DEFAULTS = DEFAULTS
ns.IsElement = function(key) return elements[key] ~= nil end
ns.MIN_SCALE, ns.MAX_SCALE = MIN_SCALE, MAX_SCALE

-- Lock or unlock everything (clears single-element unlocks).
function ns.SetLocked(locked)
    if InCombatLockdown() then Print("Can't lock/unlock in combat.") return false end
    db.locked = locked
    wipe(db.unlocked)
    ApplyLayout()
    Evaluate()
    return true
end

-- Lock or unlock one element; the others keep their state.
function ns.SetElementLocked(key, locked)
    if InCombatLockdown() then Print("Can't lock/unlock in combat.") return false end
    if db.locked == false then
        -- "all unlocked" -> per-element: keep the others unlocked
        db.locked = true
        for k in pairs(elements) do db.unlocked[k] = true end
    end
    db.unlocked[key] = (not locked) or nil
    ApplyLayout()
    Evaluate()
    if ns.RefreshOptions then ns.RefreshOptions() end
    return true
end

function ns.ResetLayout()
    if InCombatLockdown() then Print("Can't reset positions in combat.") return false end
    db.pos = {}
    db.scale = { alert = 1, buttons = 1, ammo = 1, consumables = 1, tracking = 1, aspects = 1, custom = 1 }
    ApplyLayout()
    Evaluate()
    return true
end

---------------------------------------------------------------------------
-- Blizzard objective tracker ("All Objectives" / "Quests"): hide it, or start it collapsed.
-- Works for every class (not only hunters). Forever's tracker can be a protected frame and
-- Blizzard shows it again on its own, also in combat, so (same approach as Questie):
--   * alpha is never protected: it goes to 0 at once, in or out of combat
--   * Hide()/Show() of a protected tracker waits for PLAYER_REGEN_ENABLED
--   * we never call its Update()/layout and never write its fields (that would taint it)
--   * unhiding only undoes a hide we did, so another addon's hide (e.g. Questie) stays
-- The collapse runs once per login / reload, out of combat, a moment after the UI is up;
-- expanding it by hand afterwards is left alone until the next reload.
---------------------------------------------------------------------------
local trackerHooked, trackerHiddenByUs = false, false
local trackerPending = false      -- a protected Hide/Show waits for combat to end
local collapseWanted = false      -- a login/reload collapse still to do

local function TrackerFrame()
    return ObjectiveTrackerFrame or WatchFrame or QuestWatchFrame
end

local function EditModeActive()
    local m = EditModeManagerFrame
    return (m and m.IsEditModeActive and Try(m.IsEditModeActive, m)) and true or false
end

-- In combat, Hide/Show of a protected frame is blocked: wait (also when we can't tell).
local function TrackerMustWait(f)
    if not InCombatLockdown() then return false end
    local ok, prot = pcall(f.IsProtected, f)
    return (not ok) or (prot and true or false)
end

local ApplyTracker

local function HookTracker()
    local f = TrackerFrame()
    if trackerHooked or not f or not f.HookScript then return end
    trackerHooked = true
    f:HookScript("OnShow", function()
        if db and db.quests.hide and not EditModeActive() then ApplyTracker() end
    end)
end

ApplyTracker = function()
    local f = TrackerFrame()
    if not f or not db then return end
    HookTracker()
    trackerPending = false
    if db.quests.hide and not EditModeActive() then
        f:SetAlpha(0)
        trackerHiddenByUs = true
        if f:IsShown() then
            if TrackerMustWait(f) then trackerPending = true else f:Hide() end
        end
    elseif trackerHiddenByUs then
        if TrackerMustWait(f) then trackerPending = true return end
        trackerHiddenByUs = false
        f:SetAlpha(1)
        if not f:IsShown() then f:Show() end
    end
end

-- nil = can't tell
local function TrackerCollapsed(f)
    if f.isCollapsed ~= nil then return f.isCollapsed and true or false end  -- 11.x container
    if f.collapsed ~= nil then return f.collapsed and true or false end      -- 10.x, Wrath WatchFrame
    return nil
end

local function CollapseTracker()
    local f = TrackerFrame()
    if not f then return end
    if TrackerCollapsed(f) then return end
    if type(f.SetCollapsed) == "function" then
        pcall(f.SetCollapsed, f, true)
    elseif type(ObjectiveTracker_Collapse) == "function" then
        pcall(ObjectiveTracker_Collapse)
    elseif type(WatchFrame_Collapse) == "function" then
        pcall(WatchFrame_Collapse, f)
    else
        local h = f.Header or f.HeaderMenu
        local b = h and h.MinimizeButton
        if b and b.Click then pcall(b.Click, b) end
    end
end

local function RunCollapse()
    if not collapseWanted or not db then return end
    if not db.quests.startCollapsed or db.quests.hide then collapseWanted = false return end
    if InCombatLockdown() then return end   -- PLAYER_REGEN_ENABLED retries
    collapseWanted = false
    CollapseTracker()
end

-- key: "hide" | "startCollapsed"
function ns.SetTrackerOption(key, on)
    db.quests[key] = on and true or false
    if key == "startCollapsed" and on then
        collapseWanted = true
        RunCollapse()
    end
    ApplyTracker()
    if ns.RefreshOptions then ns.RefreshOptions() end
end

local trackerEvents = CreateFrame("Frame")
trackerEvents:SetScript("OnEvent", function(_, event, a1, a2)
    if not db then return end
    if event == "ADDON_LOADED" then
        if a1 == "Blizzard_ObjectiveTracker" then ApplyTracker() end
    elseif event == "PLAYER_LOGIN" then
        ApplyTracker()
        local reg = EventRegistry
        if reg and reg.RegisterCallback then
            pcall(reg.RegisterCallback, reg, "EditMode.Enter", function() ApplyTracker() end, trackerEvents)
            pcall(reg.RegisterCallback, reg, "EditMode.Exit", function() ApplyTracker() end, trackerEvents)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if a1 or a2 then   -- initial login or /reload, not a zone change
            collapseWanted = true
            C_Timer.After(2, RunCollapse)
        end
        ApplyTracker()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if trackerPending then ApplyTracker() end
        if collapseWanted then RunCollapse() end
    end
end)
for _, ev in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
    trackerEvents:RegisterEvent(ev)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff4040off|r" end

local function Status()
    RefreshKnowledge()
    Print("Trueshot Aura known: " .. OnOff(cache.knowsTrueshot) .. (cache.trueshotHow and (" via " .. cache.trueshotHow) or "")
        .. ", active: " .. OnOff(PlayerHasAura(TRUESHOT_IDS, TrueshotName())))
    Print("Aspect of the Hawk known: " .. OnOff(cache.knowsHawk) .. (cache.hawkHow and (" via " .. cache.hawkHow) or "")
        .. ", active: " .. OnOff(PlayerHasAura(HAWK_IDS, HawkName())))
    Print("Improved Tracking: " .. OnOff(cache.impTrack) .. " (" .. tostring(cache.impTrackHow) .. ")")
    if UnitExists("target") then
        local tn, tid = Try(UnitCreatureType, "target")
        local sid = TargetTrackSpell()
        local active, known
        if sid then active, known = IsTrackingActive(sid) end
        local boss, elite, rare = TargetKind()
        Print(("Target: %s (id %s), colour %s%s%s%s, worth nagging: %s"):format(
            tostring(Plain(tn)), tostring(Plain(tid)), tostring(TargetCon()),
            boss and ", boss" or "", elite and ", elite" or "", rare and ", rare" or "",
            OnOff(HostileTarget() and TargetWorthIt())))
        if sid then
            Print("  needs " .. (SpellName(sid) or sid) .. ", active: " .. OnOff(active)
                .. ((not known) and " |cffff4040(could not read tracking state)|r" or ""))
        end
    end
    local count = AmmoInfo()
    Print("Ammo: " .. (count and tostring(count) or ("n/a (ammo slot " .. tostring(AmmoSlot()) .. ")")))
    Print("Buff list readable right now: " .. OnOff(AuraListReadable()))
end

local function Help()
    Print("/hh config - open settings    /hh status - detection report")
    Print("/hh unlock | lock - move (drag) and resize (mouse wheel) everything")
    Print("/hh reset - reset positions and sizes    /hh test - sample alert")
    Print("/hh drink <item> - what the Dire Maul tribute drink key drinks")
    Print("/hh markers - toggle the Dire Maul marker bar")
    Print("/hh runs - Dire Maul run log    /hh run start | end | king | dogs | new - run panel from macros")
    Print("/hh instances - toggle the instance counter    /hh instances reset - reset all instances")
    Print("/hh cons - toggle the raid consumables bar    /hh minimap - toggle the minimap button")
    Print("/hh trackbar - toggle the tracking bar    /hh aspectbar - toggle the aspects bar")
    Print("/hh custom - toggle your custom action bar    /hh grid <rows> <cols> - its size")
    Print("/hh quests - hide/show the objective tracker    /hh quests collapse - start it collapsed")
    Print("/hh export - share your layout (positions, sizes)    /hh export all - every setting")
    Print("/hh import - paste a string from /hh export")
    Print("/hh keytest - check the tribute drink key and its modifier bindings (in Dire Maul)")
    Print("Right-click the minimap button to lock/unlock single elements.")
end

SLASH_HUNTERHELPER1 = "/hh"
SLASH_HUNTERHELPER2 = "/hunterhelper"
SlashCmdList.HUNTERHELPER = function(msg)
    if not db then return end
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if cmd == "drink" and ns.Tribute then
        local name = (msg or ""):match("^%s*%S+%s*(.-)%s*$") or ""   -- keep the item's capitals
        if name ~= "" then
            local ok, err = ns.Tribute.SetDrink(name)
            if not ok then Print("|cffff6060" .. tostring(err) .. "|r - drink not changed") end
        end
        Print("Tribute drink key drinks: " .. ns.Tribute.GetDrink()
            .. "  (/hh drink <item name>, /hh drink reset)")
        return
    end
    if (cmd == "run" or cmd == "runs") and ns.TributeRuns then
        ns.TributeRuns.Slash(cmd, arg)
        return
    end
    if cmd == "keytest" and ns.Tribute then
        ns.Tribute.KeyTest()
        return
    end
    if (cmd == "markers" or cmd == "marks") and ns.Markers then
        local on = not ns.Markers.Get("markBar")
        ns.Markers.Set("markBar", on)
        Print("Dire Maul marker bar: " .. OnOff(on))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if (cmd == "instances" or cmd == "instance") and ns.Instances then
        if arg == "reset" then ns.Instances.Reset() return end
        ns.Instances.SetEnabled(not db.instances.enabled)
        Print("Instance counter: " .. OnOff(db.instances.enabled))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if (cmd == "cons" or cmd == "consumables") and ns.Consumables then
        ns.Consumables.SetEnabled(not db.consumables.enabled)
        Print("Raid consumables bar: " .. OnOff(db.consumables.enabled))
        return
    end
    if (cmd == "trackbar" or cmd == "tracking") and ns.TrackingBar then
        ns.TrackingBar.SetEnabled(not db.tracking.enabled)
        Print("Tracking bar: " .. OnOff(db.tracking.enabled))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if (cmd == "aspectbar" or cmd == "aspects") and ns.AspectsBar then
        ns.AspectsBar.SetEnabled(not db.aspects.enabled)
        Print("Aspects bar: " .. OnOff(db.aspects.enabled))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if (cmd == "custom" or cmd == "custombar") and ns.CustomBar then
        ns.CustomBar.SetEnabled(not db.custom.enabled)
        Print("Custom action bar: " .. OnOff(db.custom.enabled))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if cmd == "grid" and ns.CustomBar then
        local r, c = (msg or ""):match("^%s*%S+%s+(%d+)%s*[x%s]%s*(%d+)")
        if r then ns.CustomBar.SetGrid(tonumber(r), tonumber(c)) end
        Print(("Custom bar grid: %d rows x %d columns"):format(db.custom.rows, db.custom.cols))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if cmd == "quests" or cmd == "tracker" then
        if arg == "collapse" or arg == "collapsed" then
            ns.SetTrackerOption("startCollapsed", not db.quests.startCollapsed)
            Print("Objective tracker starts collapsed on login / reload: " .. OnOff(db.quests.startCollapsed))
        else
            ns.SetTrackerOption("hide", not db.quests.hide)
            Print("Objective tracker hidden: " .. OnOff(db.quests.hide)
                .. ((db.quests.hide and InCombatLockdown()) and " (fully hidden when combat ends)" or ""))
        end
        return
    end
    if cmd == "export" and ns.ShowImportExport then
        if InCombatLockdown() then Print("Can't export in combat.") return end
        ns.ShowImportExport(arg == "all" and "all" or "layout")
        return
    end
    if cmd == "import" and ns.ShowImportExport then
        if InCombatLockdown() then Print("Can't import in combat.") return end
        ns.ShowImportExport("import")
        return
    end
    if cmd == "minimap" then
        db.minimap.show = not db.minimap.show
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        Print("Minimap button: " .. OnOff(db.minimap.show))
        if ns.RefreshOptions then ns.RefreshOptions() end
        return
    end
    if cmd == "" or cmd == "config" or cmd == "options" then
        if ns.OpenOptions and ns.OpenOptions() then return end
        Status(); Help(); return
    elseif cmd == "status" then
        Status(); return
    elseif cmd == "imptrack" and (arg == "auto" or arg == "on" or arg == "off") then
        db.impTrack = arg
        RefreshKnowledge()
        Print("Improved Tracking override: " .. arg .. " -> " .. OnOff(cache.impTrack))
    elseif cmd == "unlock" or cmd == "lock" then
        if ns.SetLocked(cmd == "lock") then
            Print(db.locked and "Locked." or "Unlocked: drag to move, mouse wheel to resize. /hh lock when done.")
        end
    elseif cmd == "reset" then
        if ns.ResetLayout() then Print("Positions and sizes reset.") end
    elseif cmd == "test" then
        SetAlertLines({
            "|cffffd100" .. TrueshotName():upper() .. " IS OFF|r",
            "|cff40c0ff" .. HawkName():upper() .. "!|r",
            "|cffff7f00" .. (SpellName(1494) or "Track Beasts"):upper() .. "!|r",
            "|cffff4040LOW AMMO: 42|r",
        })
        alert:Show(); pulse:Play()
        C_Timer.After(4, function() pulse:Stop(); alert:SetAlpha(1); Evaluate() end)
        return
    else
        Help(); return
    end
    if ns.RefreshOptions then ns.RefreshOptions() end
    Evaluate()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
BINDING_HEADER_HUNTERHELPER = "Hunter Helper"
_G["BINDING_NAME_CLICK HunterHelperFixButton:LeftButton"] = "Smart fix (aura, tracking, then Hawk)"
_G["BINDING_NAME_CLICK HunterHelperAuraButton:LeftButton"] = "Cast Trueshot Aura (when off)"
_G["BINDING_NAME_CLICK HunterHelperHawkButton:LeftButton"] = "Cast Aspect of the Hawk (when off)"
_G["BINDING_NAME_CLICK HunterHelperTrackButton:LeftButton"] = "Track target's creature type"

local function SafeRegister(ev) pcall(HH.RegisterEvent, HH, ev) end

HH:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HunterHelperDB = HunterHelperDB or {}
        db = HunterHelperDB
        db.alertPos, db.buttonPos = nil, nil  -- pre-1.1 position format
        FillDefaults(db, DEFAULTS)
        return
    end
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        isHunter = (class == "HUNTER")
        if ns.CreateOptions then ns.CreateOptions(isHunter) end
        if not isHunter then return end
        RegisterClicks()
        ApplyLayout()
        RefreshKnowledge()
        for _, ev in ipairs({
            "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
            "MINIMAP_UPDATE_TRACKING", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "CHARACTER_POINTS_CHANGED",
            "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED", "UNIT_FLAGS",
            "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "UPDATE_BINDINGS", "CVAR_UPDATE",
            "BAG_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "UNIT_INVENTORY_CHANGED", "PLAYER_LEVEL_UP",
        }) do SafeRegister(ev) end
        pcall(HH.RegisterUnitEvent, HH, "UNIT_AURA", "player")
        pcall(HH.RegisterUnitEvent, HH, "UNIT_SPELLCAST_SUCCEEDED", "player")
        C_Timer.NewTicker(1, Evaluate)  -- safety net; cheap
        Print("loaded. /hh opens settings.")
        Evaluate()
        return
    end
    if event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" or event == "CHARACTER_POINTS_CHANGED"
        or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
        RefreshKnowledge()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        OnPlayerCast(arg3)  -- unit, castGUID, spellID
    elseif event == "CVAR_UPDATE" then
        if not InCombatLockdown() then RegisterClicks() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingLayout then ApplyLayout() end
    end
    Evaluate()
end)
HH:RegisterEvent("ADDON_LOADED")
HH:RegisterEvent("PLAYER_LOGIN")
