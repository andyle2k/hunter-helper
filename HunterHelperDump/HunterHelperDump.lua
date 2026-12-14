-- Hunter Helper Dump: records what the WoW Forever API actually returns, so the main
-- addon can be tuned. Usage:
--   /hhdump [label]   take a snapshot (target something first for creature-type info)
--   /hhdump clear     wipe stored snapshots
-- A snapshot is also taken automatically ~1s after entering combat (max 3 kept).
-- Then /reload (or log out) so the game writes WTF\Account\<ACCOUNT>\SavedVariables\HunterHelperDump.lua

local ADDON = ...

local function Pack(...) return { n = select("#", ...), ... } end

local function Try(f, ...)
    if type(f) ~= "function" then return "<no function>" end
    local r = Pack(pcall(f, ...))
    if not r[1] then return "<error: " .. tostring(r[2]) .. ">" end
    return unpack(r, 2, r.n)
end

local function IsSecret(v) return type(issecretvalue) == "function" and issecretvalue(v) end

local function V(x, depth)
    depth = depth or 0
    if IsSecret(x) then return "<secret>" end
    local t = type(x)
    if t == "nil" then return "nil" end
    if t == "string" or t == "number" or t == "boolean" then return x end
    if t == "table" and depth < 3 then
        local o = {}
        for k, v in pairs(x) do o[tostring(k)] = V(v, depth + 1) end
        return o
    end
    return "<" .. t .. ">"
end

local function All(...)
    local p = Pack(Try(...))
    local o = {}
    for i = 1, p.n do o[i] = V(p[i]) end
    o.n = p.n
    return o
end

local function Get(path)
    local cur = _G
    for part in path:gmatch("[^%.]+") do
        if type(cur) ~= "table" then return nil end
        cur = cur[part]
    end
    return cur
end

local API_LIST = {
    "GetBuildInfo", "IsPlayerSpell", "IsSpellKnown", "C_SpellBook.IsSpellKnown", "GetSpellInfo",
    "C_Spell.GetSpellInfo", "C_Spell.GetSpellName", "C_Spell.GetSpellTexture", "GetSpellTexture",
    "CastSpellByName", "C_UnitAuras.GetPlayerAuraBySpellID", "C_UnitAuras.GetAuraDataByIndex",
    "C_UnitAuras.GetAuraDataBySpellName", "UnitBuff", "UnitAura", "AuraUtil.ForEachAura",
    "GetNumTalentTabs", "GetTalentTabInfo", "GetNumTalents", "GetTalentInfo",
    "C_Traits.GetConfigInfo", "C_ClassTalents.GetActiveConfigID", "C_SpecializationInfo.GetActiveSpecGroup",
    "C_SpecializationInfo.GetCombatConfigIDForSpecGroup", "C_SpecializationInfo.GetTalentInfo",
    "C_Minimap.GetNumTrackingTypes", "C_Minimap.GetTrackingInfo", "C_Minimap.SetTracking",
    "GetNumTrackingTypes", "GetTrackingInfo", "SetTracking", "GetTrackingTexture",
    "UnitCreatureType", "issecretvalue", "C_SpellBook.GetNumSpellBookSkillLines",
    "C_SpellBook.GetSpellBookSkillLineInfo", "C_SpellBook.GetSpellBookItemInfo",
    "GetNumSpellTabs", "GetSpellTabInfo", "GetSpellBookItemName", "GetSpellBookItemInfo",
}

local WATCH_IDS = {
    trueshot = { 19506, 20905, 20906, 1299346, 1299348 },
    improvedTracking = { 24293 },
    loneWolf = { 1310684, 415370 },  -- probe: is a known buff visible in combat?
    hawk = { 13165, 14318, 14319, 14320, 14321, 14322, 25296 },
    tracking = { 1494, 19878, 19879, 19880, 19882, 19883, 19884, 19885 },
}

local function SpellBook()
    local out = {}
    local SB = C_SpellBook
    if SB and SB.GetNumSpellBookSkillLines and SB.GetSpellBookSkillLineInfo and SB.GetSpellBookItemInfo then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        local lines = Try(SB.GetNumSpellBookSkillLines)
        if type(lines) == "number" then
            for l = 1, lines do
                local li = Try(SB.GetSpellBookSkillLineInfo, l)
                if type(li) == "table" then
                    for i = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
                        local it = Try(SB.GetSpellBookItemInfo, i, bank)
                        if type(it) == "table" then
                            out[#out + 1] = tostring(V(li.name)) .. " | " .. tostring(V(it.name)) .. " | " .. tostring(V(it.spellID or it.actionID))
                        end
                    end
                end
            end
            return "C_SpellBook", out
        end
    end
    if GetNumSpellTabs and GetSpellTabInfo then
        for t = 1, Try(GetNumSpellTabs) or 0 do
            local tabName, _, offset, num = Try(GetSpellTabInfo, t)
            for i = (offset or 0) + 1, (offset or 0) + (num or 0) do
                local name, rank = Try(GetSpellBookItemName or GetSpellName, i, BOOKTYPE_SPELL or "spell")
                local _, id = Try(GetSpellBookItemInfo, i, BOOKTYPE_SPELL or "spell")
                out[#out + 1] = tostring(V(tabName)) .. " | " .. tostring(V(name)) .. " " .. tostring(V(rank)) .. " | " .. tostring(V(id))
            end
        end
        return "legacy", out
    end
    return "none", out
end

local function LegacyTalents()
    local out = {}
    local tabs = Try(GetNumTalentTabs)
    if type(tabs) ~= "number" then return tostring(tabs) end
    for t = 1, tabs do
        out[t] = { info = All(GetTalentTabInfo, t), talents = {} }
        local n = Try(GetNumTalents, t)
        for i = 1, (type(n) == "number" and n or 0) do
            out[t].talents[i] = All(GetTalentInfo, t, i)
        end
    end
    return out
end

local function TraitTalents()
    local T = C_Traits
    if type(T) ~= "table" or not T.GetConfigInfo then return "no C_Traits" end
    local configID = Try(C_ClassTalents and C_ClassTalents.GetActiveConfigID)
    if type(configID) ~= "number" then
        local S = C_SpecializationInfo
        local g = S and Try(S.GetActiveSpecGroup)
        configID = (type(g) == "number") and Try(S.GetCombatConfigIDForSpecGroup, g) or configID
    end
    if type(configID) ~= "number" then return { configID = V(configID) } end
    local config = Try(T.GetConfigInfo, configID)
    local treeID = type(config) == "table" and config.treeIDs and config.treeIDs[1]
    local out = { configID = configID, treeID = V(treeID), nodes = {} }
    local nodes = treeID and Try(T.GetTreeNodes, treeID)
    if type(nodes) ~= "table" then return out end
    for _, nodeID in ipairs(nodes) do
        local info = Try(T.GetNodeInfo, configID, nodeID)
        if type(info) == "table" and type(info.entryIDs) == "table" then
            for _, entryID in ipairs(info.entryIDs) do
                local entry = Try(T.GetEntryInfo, configID, entryID)
                local def = type(entry) == "table" and entry.definitionID and Try(T.GetDefinitionInfo, entry.definitionID)
                local sid = type(def) == "table" and def.spellID
                local name = sid and Try(C_Spell and C_Spell.GetSpellName, sid)
                out.nodes[#out.nodes + 1] = ("%s | spell %s | rank %s/%s | activeEntry %s"):format(
                    tostring(V(name)), tostring(V(sid)), tostring(V(info.currentRank)), tostring(V(info.maxRanks)),
                    tostring(V(info.activeEntry and info.activeEntry.entryID == entryID)))
            end
        end
    end
    return out
end

local function Tracking()
    local out = {}
    local num = Try(C_Minimap and C_Minimap.GetNumTrackingTypes)
    out.C_Minimap_num = V(num)
    if type(num) == "number" then
        out.C_Minimap = {}
        for i = 1, num do out.C_Minimap[i] = All(C_Minimap.GetTrackingInfo, i) end
    end
    local gnum = Try(GetNumTrackingTypes)
    out.global_num = V(gnum)
    if type(gnum) == "number" then
        out.global = {}
        for i = 1, gnum do out.global[i] = All(GetTrackingInfo, i) end
    end
    out.GetTrackingTexture = All(GetTrackingTexture)
    return out
end

local function Auras()
    local out = {}
    local U = C_UnitAuras
    if U and U.GetAuraDataByIndex then
        for i = 1, 40 do
            local a = Try(U.GetAuraDataByIndex, "player", i, "HELPFUL")
            if type(a) ~= "table" then break end
            out[#out + 1] = ("%s | %s | icon %s"):format(tostring(V(a.name)), tostring(V(a.spellId)), tostring(V(a.icon)))
        end
        return out
    end
    if type(UnitBuff) ~= "function" then return "no aura API" end
    for i = 1, 40 do
        local p = All(UnitBuff, "player", i)
        if p[1] == "nil" or p[1] == nil then break end
        out[#out + 1] = p
    end
    return out
end

local function IdChecks()
    local out = {}
    for group, ids in pairs(WATCH_IDS) do
        out[group] = {}
        for _, id in ipairs(ids) do
            out[group][tostring(id)] = {
                name = V(Try(C_Spell and C_Spell.GetSpellName, id)),
                legacyName = V((Try(GetSpellInfo, id))),
                IsPlayerSpell = V(Try(IsPlayerSpell, id)),
                IsSpellKnown = V(Try(IsSpellKnown, id)),
                C_SpellBook_IsSpellKnown = V(Try(C_SpellBook and C_SpellBook.IsSpellKnown, id)),
                auraBySpellID = V(Try(C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID, id) and true or false),
                C_Spell_IsCurrentSpell = V(Try(C_Spell and C_Spell.IsCurrentSpell, id)),
                IsCurrentSpell = V(Try(IsCurrentSpell, id)),
                actionSlots = V(Try(C_ActionBar and C_ActionBar.FindSpellActionButtons, id)),
                icon = V(Try(C_Spell and C_Spell.GetSpellTexture, id)),
            }
        end
    end
    out.auraByName_TrueshotAura = V(Try(C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName, "player", "Trueshot Aura", "HELPFUL"))
    out.auraByName_LoneWolf = V(Try(C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName, "player", "Lone Wolf", "HELPFUL"))
    out.auraIndex1 = V(Try(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex, "player", 1, "HELPFUL"))
    out.byName_TrueshotAura = V(Try(C_Spell and C_Spell.GetSpellInfo, "Trueshot Aura"))
    out.byName_ImprovedTracking = V(Try(C_Spell and C_Spell.GetSpellInfo, "Improved Tracking"))
    return out
end

local function Target()
    if not UnitExists("target") then return "no target" end
    return {
        name = V((Try(UnitName, "target"))),
        creatureType = All(UnitCreatureType, "target"),
        canAttack = V(Try(UnitCanAttack, "player", "target")),
        classification = V(Try(UnitClassification, "target")),
        level = V(Try(UnitLevel, "target")),
    }
end

local function Snapshot(label)
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    local api = {}
    for _, p in ipairs(API_LIST) do api[p] = type(Get(p)) end
    local how, book = SpellBook()
    local snap = {
        label = label,
        time = date("%Y-%m-%d %H:%M:%S"),
        build = All(GetBuildInfo),
        project = V(WOW_PROJECT_ID),
        class = All(UnitClass, "player"),
        level = V(UnitLevel("player")),
        inCombat = V(InCombatLockdown()),
        locale = V(GetLocale()),
        keyDownCVar = V(Try(GetCVar, "ActionButtonUseKeyDown")),
        api = api,
        ids = IdChecks(),
        spellbookMethod = how,
        spellbook = book,
        legacyTalents = LegacyTalents(),
        traitTalents = TraitTalents(),
        tracking = Tracking(),
        auras = Auras(),
        target = Target(),
        ammo = {
            slotInfo = All(GetInventorySlotInfo, "AmmoSlot"),
            rangedSlotInfo = All(GetInventorySlotInfo, "RangedSlot"),
            INVSLOT_AMMO = V(INVSLOT_AMMO),
            INVSLOT_RANGED = V(INVSLOT_RANGED),
            slot0ItemID = V(Try(GetInventoryItemID, "player", 0)),
            slot0Count = V(Try(GetInventoryItemCount, "player", 0)),
            rangedItemID = V(Try(GetInventoryItemID, "player", INVSLOT_RANGED or 18)),
            rangedInfo = All(C_Item and C_Item.GetItemInfoInstant, Try(GetInventoryItemID, "player", INVSLOT_RANGED or 18) or 0),
            hawkByName = V(Try(C_Spell and C_Spell.GetSpellInfo, "Aspect of the Hawk")),
            trivialRange = V(Try(C_QuestLog and C_QuestLog.GetTrivialRange)),
        },
    }
    return snap
end

local function Store(label, combat)
    local ok, snap = pcall(Snapshot, label)
    if not ok then snap = { label = label, error = tostring(snap) } end
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    if combat then
        HunterHelperDumpDB.combat = HunterHelperDumpDB.combat or {}
        table.insert(HunterHelperDumpDB.combat, 1, snap)
        while #HunterHelperDumpDB.combat > 3 do table.remove(HunterHelperDumpDB.combat) end
    else
        HunterHelperDumpDB.snapshots = HunterHelperDumpDB.snapshots or {}
        table.insert(HunterHelperDumpDB.snapshots, snap)
    end
    return snap
end

local function Chat(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffHH Dump:|r " .. msg) end
local Log, CastProbe  -- defined below with the event log
local rec             -- the running fight recording (see the recorder at the end)

SLASH_HUNTERHELPERDUMP1 = "/hhdump"
SlashCmdList.HUNTERHELPERDUMP = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    if msg == "clear" then HunterHelperDumpDB = {} Chat("cleared.") return end
    if msg == "probe" then Log({ event = "manual probe", probe = CastProbe() }) Chat("probe logged.") return end
    local snap = Store(msg ~= "" and msg or "manual", false)
    if snap.error then Chat("|cffff4040error:|r " .. snap.error) return end
    Chat(("saved snapshot #%d '%s' (%d spellbook entries via %s). /reload to write it to disk."):format(
        #HunterHelperDumpDB.snapshots, snap.label, #snap.spellbook, snap.spellbookMethod))
    local t = snap.target
    if type(t) == "table" then
        Chat("target creature type: " .. tostring(t.creatureType[1]) .. " / id " .. tostring(t.creatureType[2]))
    end
end

-- Event log: what the client reports about the player's casts and auras, in and out of
-- combat (are spell IDs secret? does UNIT_AURA still fire? are action slots "current"?).
local LOG_MAX = 60
function Log(entry)
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    local log = HunterHelperDumpDB.eventLog or {}
    HunterHelperDumpDB.eventLog = log
    entry.time = date("%H:%M:%S")
    entry.inCombat = V(InCombatLockdown())
    table.insert(log, entry)
    while #log > LOG_MAX do table.remove(log, 1) end
end

local function ActionSlotStates(ids)
    local out = {}
    for _, id in ipairs(ids) do
        local slots = Try(C_ActionBar and C_ActionBar.FindSpellActionButtons, id)
        if type(slots) == "table" then
            for _, slot in ipairs(slots) do
                out[#out + 1] = ("spell %d slot %s: IsCurrentAction=%s C_ActionBar.IsCurrentAction=%s"):format(
                    id, tostring(slot), tostring(V(Try(IsCurrentAction, slot))),
                    tostring(V(Try(C_ActionBar and C_ActionBar.IsCurrentAction, slot))))
            end
        end
    end
    return out
end

function CastProbe()
    return {
        trueshotSlots = ActionSlotStates(WATCH_IDS.trueshot),
        hawkSlots = ActionSlotStates(WATCH_IDS.hawk),
    }
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
pcall(f.RegisterUnitEvent, f, "UNIT_AURA", "player")
f:SetScript("OnEvent", function(_, event, unit, a2, a3)
    if event == "PLAYER_REGEN_DISABLED" then
        C_Timer.After(1, function()
            -- skipped while recording: a full snapshot mid-fight would cause a hitch
            if InCombatLockdown() and not rec then
                Store("auto-combat", true)
                Chat("combat snapshot saved.")
            end
        end)
    elseif rec then
        return  -- the recorder logs casts and auras itself
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local spellID = a3
        local name = (not IsSecret(spellID)) and Try(C_Spell and C_Spell.GetSpellName, spellID) or nil
        Log({
            event = event,
            castGUIDSecret = V(IsSecret(a2)),
            spellID = V(spellID),
            spellIDSecret = V(IsSecret(spellID)),
            name = V(name),
        })
        -- re-check action slots a moment later, after the aura is applied
        C_Timer.After(0.5, function() Log({ event = "after-cast probe", probe = CastProbe() }) end)
    elseif event == "UNIT_AURA" then
        local info = a2
        local entry = { event = event, infoType = type(info), infoSecret = V(IsSecret(info)) }
        if type(info) == "table" and not IsSecret(info) then
            entry.isFullUpdate = V(info.isFullUpdate)
            if type(info.addedAuras) == "table" then
                entry.added = {}
                for i, a in ipairs(info.addedAuras) do
                    if i > 5 then break end
                    entry.added[i] = ("%s | %s"):format(tostring(V(a.name)), tostring(V(a.spellId)))
                end
            end
            entry.removedCount = type(info.removedAuraInstanceIDs) == "table" and #info.removedAuraInstanceIDs or 0
        end
        Log(entry)
    end
end)

---------------------------------------------------------------------------
-- Fight recorder: a timestamped timeline of one encounter attempt.
--   /hhrec start [label] | mark [text] | stop | status | clear | ui
-- Logs only changes, every 0.2s and on events:
--   * you: combat lockdown, feign death, mana, moving, possess (Eye of the Beast), map position
--   * pet: exists/health/combat, active stance + command (passive, stay, attack...)
--   * units: player, pet, target, focus, pettarget, targettarget, boss1-5: name, GUID
--     (NPC ID + spawn ID), health, combat, casting, threat of you AND of the pet
--     (on the threat table or not, tanking, %), Auto Shot / Arcane Shot range
--   * nameplates (no target needed): King Gordok, Cho'Rush, and any mob name you
--     logged with "Log my target" (e.g. the spirits) - same data as units
--   * events: casts (you, pet, watched mobs), damage taken (UNIT_COMBAT), threat
--     updates, combat start/end, boss yells/emotes, UI errors ("can't drink..."),
--     encounter start/end, pet summon/despawn, nameplates appearing/disappearing
--   * your markers, scenario begin/result, undo
-- Values the client hides in combat are stored as "<secret>" - that is data too.
---------------------------------------------------------------------------
local REC_MAX_EVENTS = 60000
local REC_KEEP = 5
local recLast = {}
local recTicker
local recFrame = CreateFrame("Frame")
local RecUIToggle  -- defined with the on-screen panel below
local TribKeyCommand, TribKeyState  -- defined with the tribute key at the end

local WATCH_UNITS = { "player", "pet", "target", "focus", "pettarget", "targettarget",
    "boss1", "boss2", "boss3", "boss4", "boss5" }
local IS_WATCH_UNIT = {}
for _, u in ipairs(WATCH_UNITS) do IS_WATCH_UNIT[u] = true end

-- Followed through nameplates. "Log my target" adds that mob's name.
local WATCH_NAMES = { ["King Gordok"] = true, ["Cho'Rush the Observer"] = true }
local plates = {}       -- nameplate unit token -> name (or "<secret>") while visible & watched
local plateNames = {}   -- every visible nameplate unit -> name, for removal logs

-- by name: a rank-1 spell ID may not count as known when a higher rank is learned
local RANGE_SPELLS = { autoShot = "Auto Shot", arcaneShot = "Arcane Shot" }

local function RecAdd(kind, fields)
    if not rec then return end
    if #rec.events >= REC_MAX_EVENTS then rec.truncated = true return end
    local entry = fields or {}
    entry.t = math.floor((GetTime() - rec.start) * 100 + 0.5) / 100
    entry.e = kind
    rec.events[#rec.events + 1] = entry
end

-- Collapse bursts of identical entries (e.g. 60 "Out of range" Auto Shot fails in 0.5s)
-- into the first one with a repeat count.
local burst = { key = nil, entry = nil, t = 0 }
local function RecAddBurst(kind, fields, key)
    if not rec then return end
    local now = GetTime()
    if burst.key == key and burst.entry and now - burst.t < 1.5 then
        burst.entry.repeats = (burst.entry.repeats or 1) + 1
        burst.t = now
        return
    end
    RecAdd(kind, fields)
    burst.key, burst.entry, burst.t = key, rec.events[#rec.events], now
end

-- true only when the client says plainly that unit u is `other`
local function IsUnit(u, other)
    local ok, same = pcall(UnitIsUnit, u, other)
    return ok and not IsSecret(same) and same == true
end

local function Changed(key, value)
    local s = tostring(value)
    if recLast[key] == s then return false end
    recLast[key] = s
    return true
end

local function Pct(cur, max)
    if IsSecret(cur) or IsSecret(max) then return "<secret>" end
    if type(cur) ~= "number" or type(max) ~= "number" or max == 0 then return nil end
    return math.floor(cur / max * 1000 + 0.5) / 10
end

local function Bucket(v, size)
    if type(v) == "number" then return math.floor(v / size + 0.5) * size end
    return v
end

-- Detailed threat of `who` on `u`: "off table" when not on its threat table at all.
local function Threat(who, u)
    if not UnitExists(who) then return nil end
    local ok, tank, status, scaled, raw, value = pcall(UnitDetailedThreatSituation, who, u)
    if not ok then return "<error>" end
    if tank == nil and status == nil then return "off table" end
    return { tank = V(tank), status = V(status), pct = V(scaled), raw = V(raw), value = V(value) }
end

local function ThreatKey(t)
    if type(t) ~= "table" then return tostring(t) end
    return tostring(t.tank) .. "/" .. tostring(t.status) .. "/" .. tostring(Bucket(t.pct, 10))
end

local function NameOf(u)
    local n = Try(UnitName, u)
    if IsSecret(n) then return "<secret>" end
    return n
end

local function UnitState(u)
    if not UnitExists(u) then return nil end
    local s = {
        name = V(NameOf(u)),
        hp = Pct(Try(UnitHealth, u), Try(UnitHealthMax, u)),
        dead = V(Try(UnitIsDeadOrGhost, u)),
        combat = V(Try(UnitAffectingCombat, u)),
    }
    if u ~= "player" and u ~= "pet" then
        -- GUID: Creature-0-server-instance-zone-NPCID-spawnUID; spawnUID tells spawns apart
        local guid = Try(UnitGUID, u)
        s.guid = V(guid)
        if type(guid) == "string" and not IsSecret(guid) then
            local npcID, spawn = guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-(%x+)$")
            s.npcID, s.spawn = npcID, spawn
        end
        s.level = V(Try(UnitLevel, u))
        s.reaction = V(Try(UnitReaction, u, "player"))
        s.class = V(Try(UnitClassification, u))          -- worldboss/elite/normal: tells boss from spirit?
        s.ctype = V((Try(UnitCreatureType, u)))
        s.isTarget = V(Try(UnitIsUnit, u, "target"))     -- can a nameplate be matched to target/focus?
        s.isFocus = V(Try(UnitIsUnit, u, "focus"))
        s.marker = V(Try(GetRaidTargetIndex, u))
        s.sitMe = V(Try(UnitThreatSituation, "player", u))  -- simple threat: readable where detailed isn't?
        s.sitPet = V(Try(UnitThreatSituation, "pet", u))
        s.casting = V((Try(UnitCastingInfo, u)))
        s.threatMe = Threat("player", u)
        s.threatPet = Threat("pet", u)
        s.range = {}
        for key, id in pairs(RANGE_SPELLS) do
            s.range[key] = V(Try(C_Spell and C_Spell.IsSpellInRange, id, u))
        end
    end
    return s
end

-- Change key: health to whole %, threat % in 10s, so ticking damage doesn't flood the log.
local function StateKey(s)
    if not s then return "none" end
    local r = s.range or {}
    return table.concat({ tostring(s.name), tostring(s.guid), tostring(Bucket(s.hp, 1)), tostring(s.dead),
        tostring(s.combat), tostring(s.casting), ThreatKey(s.threatMe), ThreatKey(s.threatPet),
        tostring(r.autoShot), tostring(r.arcaneShot), tostring(s.isTarget), tostring(s.isFocus),
        tostring(s.marker), tostring(s.sitMe), tostring(s.sitPet) }, "|")
end

local function PetCommand()
    if not UnitExists("pet") then return "no pet" end
    local active = {}
    for i = 1, (NUM_PET_ACTION_SLOTS or 10) do
        local name, _, _, isActive = Try(GetPetActionInfo, i)
        if IsSecret(name) or IsSecret(isActive) then
            active[#active + 1] = "<secret>"
        elseif type(name) == "string" and isActive == true then
            active[#active + 1] = name
        end
    end
    return #active > 0 and table.concat(active, ",") or "none active"
end

local function MapPos()
    local mapID = Try(C_Map and C_Map.GetBestMapForUnit, "player")
    if type(mapID) ~= "number" or IsSecret(mapID) then return V(mapID) end
    local pos = Try(C_Map.GetPlayerMapPosition, mapID, "player")
    if type(pos) ~= "table" then return V(pos) end
    local ok, x, y = pcall(pos.GetXY, pos)
    if not ok or IsSecret(x) or IsSecret(y) or type(x) ~= "number" then return "<unavailable>" end
    return ("%d:%.3f,%.3f"):format(mapID, x, y)
end

local lastPoll = 0
local function Poll()
    if not rec then return end
    local now = GetTime()
    if now - lastPoll < 0.05 then return end  -- UNIT_FLAGS/threat events can burst
    lastPoll = now
    for _, u in ipairs(WATCH_UNITS) do
        local s = UnitState(u)
        if Changed("unit:" .. u, StateKey(s)) then RecAdd("unit", { u = u, s = s or "gone" }) end
    end
    for unit in pairs(plates) do
        local s = UnitState(unit)
        if Changed("plate:" .. unit, StateKey(s)) then RecAdd("plate", { u = unit, s = s or "gone" }) end
    end
    local speed = Try(GetUnitSpeed, "player")
    local me = {
        combatLockdown = V(InCombatLockdown()),
        feign = V(Try(UnitIsFeignDeath, "player")),
        mana = Pct(Try(UnitPower, "player", 0), Try(UnitPowerMax, "player", 0)),
        moving = (type(speed) == "number" and not IsSecret(speed)) and speed > 0 or V(speed),
        possess = V(Try(IsPossessBarVisible)),
        -- what macro conditionals see; recording 2 showed [combat] firing 2s after combat dropped
        macroCombat = V(Try(SecureCmdOptionParse, "[combat] yes; no")),
        unitCombat = V(Try(UnitAffectingCombat, "player")),
    }
    if Changed("me", tostring(me.combatLockdown) .. tostring(me.feign) .. tostring(Bucket(me.mana, 5))
        .. tostring(me.moving) .. tostring(me.possess) .. tostring(me.macroCombat) .. tostring(me.unitCombat)) then
        RecAdd("me", me)
    end
    local pos = MapPos()
    if Changed("pos", pos) then RecAdd("pos", { p = pos }) end
    local pc = PetCommand()
    if Changed("petcmd", pc) then RecAdd("petcmd", { active = pc }) end
    -- latency (home/world ms), in 25ms steps
    local _, _, home, world = Try(GetNetStats)
    if type(home) == "number" and type(world) == "number" and not IsSecret(home) and not IsSecret(world) then
        if Changed("net", Bucket(home, 25) .. "/" .. Bucket(world, 25)) then
            RecAdd("net", { home = home, world = world })
        end
    end
end

local function WatchPlate(unit)
    local name = NameOf(unit)
    plateNames[unit] = name or "?"
    -- names may be hidden in combat: follow those too rather than miss a boss
    if name == "<secret>" or (name and WATCH_NAMES[name]) then plates[unit] = name end
end

local function RecEvent(_, event, ...)
    if not rec then return end
    local unit = ...
    if event == "UNIT_SPELLCAST_SENT" then
        -- the client sending your cast/item use to the server (before any server reply)
        local u, _, _, spellID = ...
        if u ~= "player" then return end
        local name = (not IsSecret(spellID)) and Try(C_Spell and C_Spell.GetSpellName, spellID) or nil
        RecAdd("cast", { ev = "SENT", u = u, id = V(spellID), name = V(name) })
        return
    elseif event:find("^UNIT_SPELLCAST_") then
        local u, _, spellID = ...
        if not (IS_WATCH_UNIT[u] or plates[u]) then return end
        -- targettarget/pettarget are often you or the pet: those casts are already logged
        if (u == "targettarget" or u == "pettarget") and (IsUnit(u, "player") or IsUnit(u, "pet")) then return end
        if u == "targettarget" then return end  -- secret identity: can't tell, skip the duplicates
        local name = (not IsSecret(spellID)) and Try(C_Spell and C_Spell.GetSpellName, spellID) or nil
        local ev = event:gsub("UNIT_SPELLCAST_", "")
        RecAddBurst("cast", { ev = ev, u = u, who = V(NameOf(u)), id = V(spellID), name = V(name) },
            u .. ev .. tostring(V(spellID)))
    elseif event == "UNIT_COMBAT" then
        local u, action, indicator, amount = ...
        if not (u == "player" or u == "pet" or plates[u] or u == "focus") then return end
        RecAdd("hit", { u = u, who = V(NameOf(u)), action = V(action), ind = V(indicator), amount = V(amount) })
        return
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        WatchPlate(unit)
        local s = UnitState(unit)
        RecAdd("plate+", { u = unit, name = V(plateNames[unit]), guid = s and s.guid, npcID = s and s.npcID,
            spawn = s and s.spawn, watched = plates[unit] ~= nil })
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        RecAdd("plate-", { u = unit, name = V(plateNames[unit]), watched = plates[unit] ~= nil })
        plates[unit], plateNames[unit] = nil, nil
        recLast["plate:" .. unit] = nil
        return
    elseif event == "CHAT_MSG_MONSTER_YELL" or event == "CHAT_MSG_MONSTER_SAY"
        or event == "CHAT_MSG_MONSTER_EMOTE" or event == "RAID_BOSS_EMOTE" then
        local text, sender = ...
        RecAdd("chat", { ev = event, who = V(sender), text = V(text) })
    elseif event == "UI_ERROR_MESSAGE" or event == "UI_INFO_MESSAGE" then
        local _, msg = ...
        RecAddBurst("ui", { ev = event, msg = V(msg) }, "ui" .. tostring(V(msg)))
    elseif event == "ENCOUNTER_START" or event == "ENCOUNTER_END" then
        local id, name, _, _, success = ...
        RecAdd("encounter", { ev = event, id = V(id), name = V(name), success = V(success) })
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local addon, func = ...
        RecAdd("blocked", { ev = event, addon = V(addon), func = V(func) })
    elseif event == "UNIT_PET" then
        RecAdd("pet", { exists = V(UnitExists("pet")), name = V(NameOf("pet")) })
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        RecAdd("combat", { ev = event })
    elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        RecAdd("life", { ev = event })
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then
        RecAdd("zone", { zone = V(GetRealZoneText()), sub = V(GetSubZoneText()) })
    elseif event == "UNIT_AURA" then
        local u, info = ...
        if u ~= "player" and u ~= "pet" then return end
        local entry = { u = u, secret = V(IsSecret(info)) }
        if type(info) == "table" and not IsSecret(info) then
            entry.full = V(info.isFullUpdate)
            if type(info.addedAuras) == "table" then
                entry.added = {}
                for i, a in ipairs(info.addedAuras) do
                    if i > 5 then break end
                    entry.added[i] = tostring(V(a.name)) .. " | " .. tostring(V(a.spellId))
                end
            end
            entry.removed = type(info.removedAuraInstanceIDs) == "table" and #info.removedAuraInstanceIDs or 0
        end
        RecAdd("aura", entry)
    end
    -- PET_BAR_UPDATE, UNIT_THREAT_*, UNIT_FLAGS and the above: catch state changes now
    Poll()
end
recFrame:SetScript("OnEvent", RecEvent)

local REC_EVENTS = {
    "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_FAILED_QUIET",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_FAILED",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_COMBAT", "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "UNIT_FLAGS",
    "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
    "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_EMOTE", "RAID_BOSS_EMOTE",
    "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE", "ENCOUNTER_START", "ENCOUNTER_END",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PET_BAR_UPDATE",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
}

local function RecStart(label)
    if rec then Chat("already recording '" .. rec.label .. "'. /hhrec stop first.") return end
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    local list = HunterHelperDumpDB.recordings or {}
    HunterHelperDumpDB.recordings = list
    local instName, instType = GetInstanceInfo()
    rec = {
        label = label ~= "" and label or "tribute",
        started = date("%Y-%m-%d %H:%M:%S"),
        start = GetTime(),
        instance = V(instName), instanceType = V(instType),
        zone = V(GetRealZoneText()), subzone = V(GetSubZoneText()),
        build = V((GetBuildInfo())),
        nameplatesEnemy = V(Try(GetCVar, "nameplateShowEnemies")),
        nameplateDistance = V(Try(GetCVar, "nameplateMaxDistance")),
        events = {},
    }
    table.insert(list, rec)
    while #list > REC_KEEP do table.remove(list, 1) end
    wipe(recLast); wipe(plates); wipe(plateNames)
    for _, ev in ipairs(REC_EVENTS) do pcall(recFrame.RegisterEvent, recFrame, ev) end
    pcall(recFrame.RegisterUnitEvent, recFrame, "UNIT_PET", "player")
    pcall(recFrame.RegisterUnitEvent, recFrame, "UNIT_AURA", "player", "pet")
    -- nameplates already on screen
    for i = 1, 40 do
        local u = "nameplate" .. i
        if UnitExists(u) then WatchPlate(u) end
    end
    recTicker = C_Timer.NewTicker(0.2, Poll)
    RecAdd("start", { label = rec.label })
    -- drink key internals (HunterHelper Tribute.lua): every press, arm attempt, state change,
    -- binding, combat-flag flip (frame-exact) and safety-line text, as "trib-*" entries
    local trib = HunterHelperTribute
    if trib and trib.SetLogger then
        local ok, snap = pcall(trib.Snapshot)
        RecAdd("trib-snapshot", ok and snap or { error = tostring(snap) })
        trib.SetLogger(function(kind, fields) RecAdd("trib-" .. kind, fields) end)
    else
        RecAdd("trib-snapshot", { error = "HunterHelper tribute API not found" })
    end
    Poll()
    if rec.nameplatesEnemy ~= "1" then
        Chat("|cffffd100Tip:|r enemy nameplates look off - press V so bosses are tracked without targeting.")
    end
    Chat("|cff40ff40recording|r '" .. rec.label .. "'. End with Stop (or /hhrec stop), then /reload.")
end

local function RecStop()
    if not rec then Chat("not recording.") return end
    local trib = HunterHelperTribute
    if trib and trib.SetLogger then
        local ok, snap = pcall(trib.Snapshot)
        RecAdd("trib-snapshot", ok and snap or { error = tostring(snap) })
        trib.SetLogger(nil)
    end
    RecAdd("stop", {})
    rec.duration = math.floor((GetTime() - rec.start) * 10 + 0.5) / 10
    rec.stopped = date("%Y-%m-%d %H:%M:%S")
    rec.watchNames = {}
    for n in pairs(WATCH_NAMES) do rec.watchNames[#rec.watchNames + 1] = n end
    if recTicker then recTicker:Cancel() recTicker = nil end
    recFrame:UnregisterAllEvents()
    Chat(("stopped '%s': %d events over %.0fs%s. /reload to save it to disk."):format(
        rec.label, #rec.events, rec.duration, rec.truncated and " (TRUNCATED)" or ""))
    rec = nil
end

SLASH_HUNTERHELPERREC1 = "/hhrec"
SlashCmdList.HUNTERHELPERREC = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "start" then
        RecStart(rest)
    elseif cmd == "stop" then
        RecStop()
    elseif cmd == "mark" then
        if not rec then Chat("not recording - marker ignored.") return end
        RecAdd("mark", { text = rest ~= "" and rest or "mark" })
        Poll()
        Chat("marker: " .. (rest ~= "" and rest or "mark"))
    elseif cmd == "status" then
        if rec then
            Chat(("recording '%s' for %.0fs, %d events."):format(rec.label, GetTime() - rec.start, #rec.events))
        else
            local n = HunterHelperDumpDB and HunterHelperDumpDB.recordings and #HunterHelperDumpDB.recordings or 0
            Chat("not recording. " .. n .. " saved recording(s).")
        end
    elseif cmd == "clear" then
        if rec then Chat("stop the recording first.") return end
        if HunterHelperDumpDB then HunterHelperDumpDB.recordings = {} end
        Chat("recordings cleared.")
    elseif cmd == "ui" then
        if RecUIToggle then RecUIToggle() end
    elseif cmd == "key" or cmd == "drink" then
        if TribKeyCommand then TribKeyCommand(cmd, rest) end
    else
        Chat("/hhrec start [label] | mark [text] | stop | status | clear | ui | key <KEY>|off | drink <item>")
    end
end

-- A /reload or disconnect mid-recording leaves it unfinished; flag it on load.
local recInit = CreateFrame("Frame")
recInit:RegisterEvent("ADDON_LOADED")
recInit:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterAllEvents()
    local list = HunterHelperDumpDB and HunterHelperDumpDB.recordings
    if type(list) == "table" then
        for _, r in ipairs(list) do
            if type(r) == "table" and not r.stopped then r.stopped = "interrupted (reload/logout)" end
        end
    end
end)

---------------------------------------------------------------------------
-- Recorder panel: guided scenarios + click-to-mark event buttons.
-- Shows by itself in Dire Maul; /hhrec ui toggles it anywhere. Drag the title to move.
-- Accidental clicks: Start/Stop need a second click within 3s, a repeat click on the
-- same button within 0.75s is ignored, "Undo last" cancels the last entry (30s).
-- Plain (non-secure) buttons, so everything works in combat.
---------------------------------------------------------------------------
local SCENARIOS = {
    { "Drink key timing (King fight)",
      "Start BEFORE the pull. Fight normally: FD macro, then mash the drink key. Each press, arm "
      .. "attempt and combat-flag flip is logged frame-exact, plus latency. Mark 'Bosses reset!' the "
      .. "moment they despawn, 'FD + drinking' when you see yourself drink. Stop + /reload after." },
    { "A. Macro lag (your 2 macros)",
      "Loop with your normal FD macro + drink macro. After FD, glance at the status line: "
      .. "'macro:in' in RED while 'OUT of combat' = the lag. Do 2-3 loops. Logged by itself." },
    { "B. Lag while mashing",
      "Once: FD macro, then mash your ONE-key macro (asda) after the drop. Likely resets: that's "
      .. "fine. Shows whether the lag ends when you stand up." },
    { "C. Drink key + pet cues",
      "/hhrec key <drink macro's key>. FD macro when it says 'FD OK', then MASH the drink key right "
      .. "away: it waits for the drop by itself. Worked = no reset." },
    { "Before the pull: IDs",
      "Start recording BEFORE stepping into the King's room (out of combat). Target a spirit from there "
      .. "and press 'Log my target'. Focus one spirit, the King once, then your spirit again. Press "
      .. "'Test marker' on a spirit (twice to clear)." },
    { "Normal pull",
      "Pull as usual: pet in the corner, Eye of the Beast, aggro the King + Cho'Rush. Mark: Pull, "
      .. "Pet despawned, Pet re-summoned." },
    { "Re-summoned pet on the table?",
      "Right after re-summoning: Begin. Before the pet touches a boss, wait a few seconds. Then let it hit "
      .. "ONE boss and mark 'Pet hit boss'. Threat data shows when it joins each table." },
    { "Baseline loop",
      "2-3 normal ping-pong cycles. Mark 'Bosses -> lower', 'heading back up', 'Shot before corner'. "
      .. "Begin at the start, Worked at the end." },
    { "Plain Feign Death",
      "Pet on the table, NOT passive. Cast plain Feign Death (not the macro). Wait 5s. Out of combat? "
      .. "Try to drink. Worked = combat dropped, Failed = stayed in combat. Recover as usual." },
    { "FD macro: drop time",
      "Use your full-drop FD macro. Don't drink. The moment you see you're out of combat, mark "
      .. "'FD + drinking'. Then re-engage normally. Repeat 2-3 times." },
    { "Passive timeout: maximum",
      "FD macro, then do NOTHING until the bosses reset or despawn. Mark 'Bosses reset!'. "
      .. "This measures the longest the pet can stay passive. (Costs a reset.)" },
    { "Passive timeout ladder",
      "Pet parked NEXT to the spirit. Begin. FD macro; watch the panel's 'OUT of combat' timer and send "
      .. "the pet at ~0.5s. Next attempts ~1.0s, ~1.5s. Worked = they stayed, Failed = reset. "
      .. "(Last run: reset 1.6s after combat dropped.)" },
    { "Pet behind the corner",
      "Park the pet behind the last pillar. Begin. FD macro, then the drink macro immediately. Mark "
      .. "'Pet hit boss' when the pet engages. Worked = no reset." },
    { "Pet near the spirit",
      "Same as the previous one, with the pet parked next to the focused spirit. Compare." },
    { "Drink with pet in combat",
      "Plain Feign Death with the pet still on the table, then try to drink anyway. The error is "
      .. "captured. Recover as usual." },
    { "Shooting range",
      "As they head back up, shoot as LATE as you safely can. Mark 'Shot before corner' each time, "
      .. "'Close call' if they nearly turned it. Range data is logged." },
    { "Pet death reset",
      "Feign, then let the pet die (or dismiss it). Mark 'Bosses reset!' when they reset. "
      .. "Measures the classic reset path." },
    { "The kill",
      "If there's time, finish normally. Mark 'Boss died' for each boss. Then Stop + /reload." },
}

local EVENT_BUTTONS = {
    "Pet parked in corner",    "Pull (Eye of the Beast)",
    "Pet despawned",           "Pet re-summoned",
    "Pet hit boss (on table)", "Bosses -> lower platform",
    "Bosses -> heading back up", "Shot before corner",
    "FD + drinking",           "Pet took a hit / charged",
    "Close call",              "Mistake",
    "Bosses reset!",           "Boss died",
}

local BTN_W, BTN_H, PAD = 150, 22, 6
local COLS = 2
local ROWS = math.ceil(#EVENT_BUTTONS / COLS)
local INNER_W = COLS * BTN_W + (COLS - 1) * PAD

local panel = CreateFrame("Frame", "HunterHelperRecPanel", UIParent)
panel:SetSize(INNER_W + 2 * PAD, 200)
panel:SetPoint("LEFT", UIParent, "LEFT", 40, 0)
panel:SetFrameStrata("MEDIUM")
panel:SetMovable(true)
panel:SetClampedToScreen(true)
panel:EnableMouse(true)
panel:Hide()

local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.7)

local title = CreateFrame("Frame", nil, panel)
title:SetPoint("TOPLEFT"); title:SetPoint("TOPRIGHT")
title:SetHeight(20)
title:EnableMouse(true)
title:RegisterForDrag("LeftButton")
title:SetScript("OnDragStart", function() panel:StartMoving() end)
title:SetScript("OnDragStop", function()
    panel:StopMovingOrSizing()
    local x, y = panel:GetCenter()
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    HunterHelperDumpDB.recPanel = { x = x, y = y }
end)
local titleText = title:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
titleText:SetPoint("LEFT", 8, 0)
titleText:SetText("Tribute recorder  |cff888888(drag)|r")

local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
close:SetSize(20, 20)
close:SetPoint("TOPRIGHT", 0, 0)

local status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
status:SetPoint("TOPLEFT", PAD + 2, -24)
status:SetJustifyH("LEFT")

local toast = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
toast:SetJustifyH("LEFT")
toast:SetWidth(INNER_W)
local toastUntil = 0
local function Toast(text, r, g, b)
    toast:SetText(text)
    toast:SetTextColor(r or 0.4, g or 1, b or 0.4)
    toastUntil = GetTime() + 4
end

local function MakeButton(label, width)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(width or BTN_W, BTN_H)
    b:SetText(label)
    b.label = label
    if b:GetFontString() then b:GetFontString():SetWordWrap(false) end
    return b
end

-- one repeat-click guard for every logging button
local function Guarded(fn)
    return function(self, ...)
        local now = GetTime()
        if self.lastClick and now - self.lastClick < 0.75 then return end
        self.lastClick = now
        fn(self, ...)
    end
end

-- Two-step click: the first click arms for 3s, the second runs the action.
local function Confirmable(b, action)
    b:SetScript("OnClick", function(self)
        if self.armedUntil and GetTime() < self.armedUntil then
            self.armedUntil = nil
            self:SetText(self.label)
            action()
        else
            self.armedUntil = GetTime() + 3
            self:SetText("|cffff6060Click again to confirm|r")
            C_Timer.After(3.05, function()
                if self.armedUntil and GetTime() >= self.armedUntil then
                    self.armedUntil = nil
                    self:SetText(self.label)
                end
            end)
        end
    end)
end

local lastEntry
local function LogEntry(kind, fields, label)
    if not rec then Toast("Not recording - press Start first.", 1, 0.4, 0.4) return end
    RecAdd(kind, fields)
    Poll()
    lastEntry = { label = label, t = GetTime() }
    Toast("Logged: " .. label)
end

---------------------------------------------------------------- scenarios
local function ScenarioIndex()
    local i = HunterHelperDumpDB and HunterHelperDumpDB.recScenario or 1
    if type(i) ~= "number" or i < 1 or i > #SCENARIOS then i = 1 end
    return i
end
local function SetScenario(i)
    HunterHelperDumpDB = HunterHelperDumpDB or {}
    HunterHelperDumpDB.recScenario = math.max(1, math.min(#SCENARIOS, i))
end

local scTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
scTitle:SetPoint("TOPLEFT", PAD + 2, -42)
scTitle:SetWidth(INNER_W)
scTitle:SetJustifyH("LEFT")
local scText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
scText:SetPoint("TOPLEFT", scTitle, "BOTTOMLEFT", 0, -4)
scText:SetWidth(INNER_W)
scText:SetHeight(68)
scText:SetJustifyH("LEFT")
scText:SetJustifyV("TOP")

local SC_W = math.floor((INNER_W - 4 * 4) / 5)
local scPrev = MakeButton("<", SC_W)
scPrev:SetPoint("TOPLEFT", PAD, -132)
local scNext = MakeButton(">", SC_W)
scNext:SetPoint("LEFT", scPrev, "RIGHT", 4, 0)
local scBegin = MakeButton("Begin", SC_W)
scBegin:SetPoint("LEFT", scNext, "RIGHT", 4, 0)
local scOK = MakeButton("Worked", SC_W)
scOK:SetPoint("LEFT", scBegin, "RIGHT", 4, 0)
local scFail = MakeButton("Failed", SC_W)
scFail:SetPoint("LEFT", scOK, "RIGHT", 4, 0)

local function PaintScenario()
    local i = ScenarioIndex()
    scTitle:SetText(("Scenario %d/%d: |cffffffff%s|r"):format(i, #SCENARIOS, SCENARIOS[i][1]))
    scText:SetText(SCENARIOS[i][2])
end
scPrev:SetScript("OnClick", function() SetScenario(ScenarioIndex() - 1) PaintScenario() end)
scNext:SetScript("OnClick", function() SetScenario(ScenarioIndex() + 1) PaintScenario() end)
local function ScenarioLog(result)
    local i = ScenarioIndex()
    LogEntry("scenario", { n = i, name = SCENARIOS[i][1], result = result },
        SCENARIOS[i][1] .. ": " .. result)
end
scBegin:SetScript("OnClick", Guarded(function() ScenarioLog("begin") end))
scOK:SetScript("OnClick", Guarded(function() ScenarioLog("worked") end))
scFail:SetScript("OnClick", Guarded(function() ScenarioLog("failed") end))

---------------------------------------------------------------- start + events
local TOP = -160

local startBtn = MakeButton("At the King: start recording", INNER_W)
startBtn:SetPoint("TOPLEFT", PAD, TOP)
Confirmable(startBtn, function() RecStart("tribute") end)

local eventButtons = {}
for i, label in ipairs(EVENT_BUTTONS) do
    local b = MakeButton(label)
    local col = (i - 1) % COLS
    local row = math.floor((i - 1) / COLS)
    b:SetPoint("TOPLEFT", PAD + col * (BTN_W + PAD), TOP - row * (BTN_H + 4))
    b:SetScript("OnClick", Guarded(function() LogEntry("mark", { text = label, via = "panel" }, label) end))
    eventButtons[i] = b
end

local gridBottom = TOP - ROWS * (BTN_H + 4)
local SMALL_W = math.floor((INNER_W - 3 * 4) / 4)

local targetBtn = MakeButton("Log my target", SMALL_W)
targetBtn:SetPoint("TOPLEFT", PAD, gridBottom - 4)
targetBtn:SetScript("OnClick", Guarded(function()
    if not UnitExists("target") then Toast("No target.", 1, 0.4, 0.4) return end
    local s = UnitState("target")
    -- follow every mob with this name through nameplates from now on (e.g. all spirits)
    local n = s and s.name
    if type(n) == "string" and n ~= "<secret>" then
        WATCH_NAMES[n] = true
        for i = 1, 40 do
            local u = "nameplate" .. i
            if UnitExists(u) then WatchPlate(u) end
        end
    end
    LogEntry("target-logged", { s = s },
        "target " .. tostring(n) .. (s and s.spawn and (" #" .. s.spawn:sub(-5)) or ""))
end))

-- Logs the target's marker. (It used to set one: addon SetRaidTarget is forbidden on this
-- client and pops the "blocked from an action" dialog; mark with HunterHelper's marker bar.)
local markerBtn = MakeButton("Log marker", SMALL_W)
markerBtn:SetPoint("LEFT", targetBtn, "RIGHT", 4, 0)
markerBtn:SetScript("OnClick", Guarded(function()
    if not UnitExists("target") then Toast("No target.", 1, 0.4, 0.4) return end
    local idx = Try(GetRaidTargetIndex, "target")
    LogEntry("marker-log", { marker = V(idx), inCombat = V(InCombatLockdown()) },
        "target marker: " .. tostring(V(idx)))
end))

local undoBtn = MakeButton("Undo last", SMALL_W)
undoBtn:SetPoint("LEFT", markerBtn, "RIGHT", 4, 0)
undoBtn:SetScript("OnClick", Guarded(function()
    if rec and lastEntry and GetTime() - lastEntry.t <= 30 then
        RecAdd("undo", { text = lastEntry.label })
        Toast("Undone: " .. lastEntry.label, 1, 0.8, 0.3)
        lastEntry = nil
    else
        Toast("Nothing to undo.", 1, 0.4, 0.4)
    end
end))

local stopBtn = MakeButton("Stop", SMALL_W)
stopBtn:SetPoint("LEFT", undoBtn, "RIGHT", 4, 0)
Confirmable(stopBtn, function() RecStop() Toast("Stopped. /reload to save.", 1, 0.8, 0.3) end)

local function Layout()
    local recording = rec ~= nil
    startBtn:SetShown(not recording)
    for _, b in ipairs(eventButtons) do b:SetShown(recording) end
    targetBtn:SetShown(recording); markerBtn:SetShown(recording)
    undoBtn:SetShown(recording); stopBtn:SetShown(recording)
    local bottom = recording and (gridBottom - 4 - BTN_H) or (TOP - BTN_H)
    toast:ClearAllPoints()
    toast:SetPoint("TOPLEFT", PAD + 2, bottom - 6)
    panel:SetHeight(-bottom + 30)
end

-- Live combat-drop timer: last run, the encounter ended ~1.6s after you stayed out of combat.
local dropAt
local elapsed = 0
panel:SetScript("OnUpdate", function(_, dt)
    local inCombat = InCombatLockdown()
    if inCombat then dropAt = nil elseif not dropAt then dropAt = GetTime() end
    elapsed = elapsed + dt
    if elapsed < 0.05 then return end
    elapsed = 0
    Layout()
    local ks = TribKeyState and TribKeyState()
    titleText:SetText("Tribute recorder  |cff888888(drag)|r" ..
        (ks and ("   key: |cffffd100" .. ks:upper() .. "|r") or ""))
    if rec then
        local secs = math.floor(GetTime() - rec.start)
        local combat
        if dropAt then
            combat = ("|cff40ff40OUT of combat %.1fs|r"):format(GetTime() - dropAt)
        else
            combat = "|cffff8040in combat|r"
        end
        -- what a [combat] macro condition sees right now; red when it disagrees with the real state
        local mc = Try(SecureCmdOptionParse, "[combat] in; out")
        if Changed("macroCombat", tostring(mc) .. tostring(dropAt == nil)) then
            RecAdd("macro-combat", { macro = V(mc), real = dropAt == nil and "in" or "out",
                feign = V(Try(UnitIsFeignDeath, "player")) })
        end
        if mc == "in" or mc == "out" then
            local agree = (mc == "in") == (dropAt == nil)
            combat = combat .. ("  macro:%s%s|r"):format(agree and "|cffaaaaaa" or "|cffff2020", mc)
        end
        status:SetText(("|cffff3030REC|r %d:%02d  %d ev   %s"):format(
            math.floor(secs / 60), secs % 60, #rec.events, combat))
    else
        status:SetText("|cffaaaaaaIdle.|r Read the scenario, then Start.")
    end
    if GetTime() > toastUntil then toast:SetText("") end
end)

local userClosed = false
close:SetScript("OnClick", function() userClosed = true panel:Hide() end)

local function PlacePanel()
    local p = HunterHelperDumpDB and HunterHelperDumpDB.recPanel
    if p and p.x then
        panel:ClearAllPoints()
        panel:SetPoint("CENTER", UIParent, "BOTTOMLEFT", p.x, p.y)
    end
end

local function ShowPanel()
    PlacePanel() PaintScenario() Layout() panel:Show()
end

function RecUIToggle()
    if panel:IsShown() then userClosed = true panel:Hide()
    else userClosed = false ShowPanel() end
end

-- Auto-show inside Dire Maul (until closed); stays up while recording.
local zoneWatch = CreateFrame("Frame")
zoneWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
zoneWatch:RegisterEvent("ZONE_CHANGED_NEW_AREA")
zoneWatch:SetScript("OnEvent", function()
    local inst = GetInstanceInfo()
    local inDM = type(inst) == "string" and not IsSecret(inst) and inst:find("Dire Maul") ~= nil
    if inDM and not userClosed then
        ShowPanel()
    elseif not inDM and not rec then
        userClosed = false
        panel:Hide()
    end
end)

---------------------------------------------------------------------------
-- The tribute assist (drink key + pet cues) lives in the HunterHelper addon
-- (Tribute.lua), which doesn't log anything. /hhrec key|drink set it from here.
---------------------------------------------------------------------------

TribKeyState = function()
    local t = HunterHelperTribute
    return t and t.State and t.State()
end
TribKeyCommand = function(cmd, rest)
    local t = HunterHelperTribute
    if not t then Chat("tribute assist needs the HunterHelper addon.") return end
    if cmd == "drink" then
        if rest ~= "" then t.SetDrink(rest) end
        Chat("drink key drinks: " .. t.GetDrink())
        return
    end
    local off = rest == "" or rest:lower() == "off"
    local ok, err = t.SetKey(not off and rest or nil)
    if not ok then Chat(tostring(err)) return end
    Chat(off and "drink key cleared." or ("drink key set to " .. rest:upper()
        .. " (also in /hh options)."))
end
