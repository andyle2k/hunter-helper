-- Hunter Helper: Dire Maul run tracker (run panel + local run log).
--
-- A small panel shown inside Dire Maul (and anywhere while a run's clock is running):
--   Tribute run?  [Yes] [No]      per instance; drives the tribute assist (Tribute.lua).
--                                 Unanswered = yes when you're not in a group.
--   [Start run] / [End run] / [New run]   and a run timer
--   [At King] [Dogs dead]         checkpoints you click (right-click clears one)
--   automatic: King engaged (#n), King despawned (#n), King dead, your deaths
--   King fight sub-timer: from "At King" (or the first engage) to the kill
-- King events come from ENCOUNTER_START / ENCOUNTER_END for King Gordok (368):
-- success 1 = dead, 0 = reset/despawn. No combat log (forbidden for addons on Forever).
-- Solo in Dire Maul: a run starts by itself when you zone in (marked "auto"), unless the last
-- run was a kill in this same instance (going back in to loot). Pulling the King with no run
-- going starts one too, also in a group.
-- A run ends by itself when the King dies, when Dire Maul is reset, and when you really die:
-- a ghost, outside the instance. PLAYER_DEAD isn't used: Feign Death can fire it.
--
-- New instance: creature GUIDs carry the instance copy's id (Creature-0-srv-429-<copy>-...).
-- When a readable GUID in Dire Maul shows a different copy than last time, it's a new
-- instance: an unfinished run is closed as "new instance" and the tribute question resets.
-- The "Dire Maul has been reset." system message ends the run at once and does the rest on
-- your next zone-in.
-- (GUIDs read as secret in the King's courtyard, so this works from the trash on the way.)
--
-- Cho'Rush type (Priest / Shaman / Mage): picked on the panel (asked when the King is
-- pulled). Can't be auto-detected in the addon: enemy spell IDs/names read as secret here.
-- King fight log (option "fightLog", on by default): while the King encounter runs, a
-- timeline of what IS readable: your casts (FD, drinks, potions, others; Auto Shot only
-- counted), FD resisted / broke, drinks lost, combat drops, the King's aggro on you, the
-- pet's boss tables / attack state / death, and that the King started a cast (not which).
-- HP and mana are secret in Dire Maul, so they aren't in it. For the full picture
-- (every spell, damage, HP) there's the game's own combat log: option "combatLog" turns
-- /combatlog on for each run (Logs\WoWCombatLog*.txt).
--
-- Runs are saved per character in HunterHelperDB.tributeRuns.runs (SavedVariables, written
-- on logout / reload). /hh runs opens the log; /hh run start|end|king|dogs for macros.

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

local KING_ENCOUNTER = 368
local DM_MAP = 429
local MAX_RUNS = 500
local MAX_LINES = 12

local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffabd473Hunter Helper:|r " .. tostring(msg)) end
local function Opt() local db = ns.DB and ns.DB() return db and db.tribute end
local function Store() return ns.Tribute and ns.Tribute.Store and ns.Tribute.Store() end
local function IsHunter() return select(2, UnitClass("player")) == "HUNTER" end

local function InDireMaul()
    local name, _, _, _, _, _, _, instID = GetInstanceInfo()
    instID, name = Plain(instID), Plain(name)
    return instID == DM_MAP or (type(name) == "string" and name:find("Dire Maul") ~= nil)
end

local function Clock(sec)
    if type(sec) ~= "number" then return "-" end
    sec = math.max(0, math.floor(sec + 0.5))
    local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
end

---------------------------------------------------------------------------- run state
-- s.current: the run on the panel (running, or finished and still shown)
--   { start = time(), startUp = GetTime(), date, char, instance, tribute, auto,
--     marks = { { key, label, t }, ... }, engages, despawns, deaths,
--     result = nil | "kill" | "died" | "reset" | "ended" | "new instance", total, king }
--   instance = nil until a GUID was read on this visit
-- s.runs: finished runs, oldest first.  s.instance: the last instance copy seen.
local function Current()
    local s = Store()
    return s and s.current
end
local function Running()
    local r = Current()
    return r and not r.result and r or nil
end

-- Seconds since the run started: GetTime() for sub-second accuracy, time() when the game
-- was restarted since (GetTime() starts over then).
local function Elapsed(r)
    if r.startUp then
        local up = GetTime() - r.startUp
        if up >= 0 and math.abs(up - (time() - r.start)) < 3 then return up end
    end
    return time() - r.start
end

local function FindMark(r, key)
    for i, m in ipairs(r.marks) do if m.key == key then return m, i end end
end

-- King fight: from "At King" (else the first engage) to the kill (else now).
local function KingTime(r)
    local from = FindMark(r, "king") or FindMark(r, "engage")
    if not from then return nil end
    local to = FindMark(r, "kill")
    local now = to and to.t or (r.result and r.total) or Elapsed(r)
    return math.max(0, now - from.t)
end

local Paint   -- forward

-- the game's /combatlog for the run (option combatLog); s.combatLogByUs survives /reload
local function CombatLogOn()
    local t, s = Opt(), Store()
    if not (t and t.combatLog and s) or type(LoggingCombat) ~= "function" then return end
    if Try(LoggingCombat) then return end
    if pcall(LoggingCombat, true) and Try(LoggingCombat) then
        s.combatLogByUs = true
        Print("Combat log on (Logs\\WoWCombatLog*.txt).")
    end
end
local function CombatLogOff()
    local s = Store()
    if not (s and s.combatLogByUs) then return end
    s.combatLogByUs = nil
    if type(LoggingCombat) == "function" and Try(LoggingCombat) then
        pcall(LoggingCombat, false)
        Print("Combat log off.")
    end
end

-- a finished run's copy in the log (cho type can still be set after the kill)
local function LoggedCopy(r)
    local s = Store()
    if not (s and r and r.result) then return nil end
    for i = #s.runs, 1, -1 do
        local x = s.runs[i]
        if x.start == r.start and x.char == r.char then return x end
    end
end

local function Mark(key, label)
    local r = Running()
    if not r then return nil end
    local m = { key = key, label = label, t = Elapsed(r) }
    r.marks[#r.marks + 1] = m
    if Paint then Paint() end
    return m
end

-- this visit to Dire Maul: when you zoned in, whether a run was started / finished in it
-- already (no second automatic start), and whether its instance copy was read
local visit = { start = nil, up = nil, done = false }
local seenThisVisit = false

-- auto = nil (by hand) | "King pulled" | "solo"; from = { start, up }: count from then
local function StartRun(auto, from)
    local s = Store()
    if not s then return end
    if Running() then return end
    local name, realm = UnitFullName("player")
    s.current = {
        start = from and from.start or time(), startUp = from and from.up or GetTime(),
        date = date("%Y-%m-%d %H:%M"),
        char = (name or "?") .. ((realm and realm ~= "") and ("-" .. realm) or ""),
        instance = seenThisVisit and s.instance or nil, auto = auto and true or nil,
        marks = {}, engages = 0, despawns = 0, deaths = 0,
    }
    visit.done = true
    s.current.marks[1] = { key = "start", label = auto and ("Started (" .. auto .. ")") or "Started", t = 0 }
    CombatLogOn()
    Print("Dire Maul run started" .. (auto and (" (" .. auto .. ").") or "."))
    if Paint then Paint() end
end

local function Solo() return not (IsInGroup() or IsInRaid()) end
-- Solo in Dire Maul with no run going: start one, once per visit.
local function AutoStart(from)
    if visit.done or Running() or not Solo() or not InDireMaul() then return end
    StartRun("solo", from)
end

local function FinishRun(result)
    local s, r = Store(), Running()
    if not (s and r) then return end
    if result == "kill" and not FindMark(r, "kill") then Mark("kill", "King dead") end
    visit.done = true
    r.total = Elapsed(r)
    r.result = result
    r.king = KingTime(r)
    r.ended = time()
    r.tribute = ns.Tribute and ns.Tribute.IsTributeRun and ns.Tribute.IsTributeRun() or nil
    r.startUp = nil
    r.inKing = nil
    CombatLogOff()
    -- the log keeps its own copy; the panel keeps showing s.current until a new run
    local copy = {}
    for k, v in pairs(r) do copy[k] = v end
    copy.marks = {}
    for i, m in ipairs(r.marks) do copy.marks[i] = { key = m.key, label = m.label, t = m.t } end
    if r.fight then   -- the panel never shows the timeline: only the log keeps it
        copy.fight = r.fight
        r.fight = nil
    end
    s.runs[#s.runs + 1] = copy
    while #s.runs > MAX_RUNS do table.remove(s.runs, 1) end
    Print(("Dire Maul run %s: %s%s"):format(result == "kill" and "done" or result, Clock(r.total),
        r.king and (" (King fight " .. Clock(r.king) .. ")") or ""))
    if Paint then Paint() end
end

-- A different instance copy: close an unfinished run, clear the panel and the tribute answer.
local function NewInstance(why)
    local s = Store()
    if not s then return end
    if Running() then FinishRun("new instance") end
    s.current = nil
    s.tributeRun = nil
    s.instance = nil
    s.resetPending = nil
    if ns.Tribute and ns.Tribute.SetTributeRun then ns.Tribute.SetTributeRun(nil) end
    visit.done = false
    Print("New Dire Maul instance (" .. why .. ").")
    if Paint then Paint() end
end

-- Instance copy from a unit's GUID: "Creature-0-<server>-429-<copy>-<npc>-<spawn>".
local function InstanceFromUnit(unit)
    if not UnitExists(unit) then return nil end
    local g = Plain(Try(UnitGUID, unit))
    if type(g) ~= "string" then return nil end
    local kind, _, _, map, copy = strsplit("-", g)
    if (kind == "Creature" or kind == "Vehicle" or kind == "GameObject")
        and tonumber(map) == DM_MAP and copy and copy ~= "" then
        return copy
    end
    return nil
end

local function CheckInstance(unit)
    if seenThisVisit or not InDireMaul() then return end
    local copy = InstanceFromUnit(unit)
    if not copy then return end
    seenThisVisit = true
    local s = Store()
    if not s then return end
    local r = Running()
    if s.instance and s.instance ~= copy then
        if r and not r.instance then      -- started on this visit: it is this new copy's run
            ns.Tribute.SetTributeRun(nil)
        else
            NewInstance("different instance")
            AutoStart(visit.start and visit)   -- you were in it since you zoned in
        end
    end
    s.instance = copy
    r = Running()
    if r and not r.instance then r.instance = copy end
end

-- Really dead: a ghost, outside. Only right after leaving Dire Maul, so dying elsewhere
-- with a run still going doesn't count.
local leftUntil = 0
local function CheckDeath()
    local r = Running()
    if not r or GetTime() > leftUntil or InDireMaul() then return end
    if Plain(Try(UnitIsGhost, "player")) ~= true then return end
    r.deaths = r.deaths + 1
    Mark("death", "You died")
    FinishRun("died")
end

---------------------------------------------------------------------------- King fight log
-- r.fight = { ev = { { t, k, x }, ... }, n = { kind = count }, spells = { name = n },
--             pet = { name = n }, aggroSec }
local FIGHT_MAX = 3000
local FEIGN_DEATH, AUTO_SHOT = 5384, 75
local function FightOn() local t = Opt() return t and t.fightLog ~= false end
local function Recording()
    local r = Running()
    return (r and r.inKing and FightOn()) and r or nil
end
local function FightOf(r)
    if type(r.fight) ~= "table" then r.fight = { ev = {}, n = {}, spells = {}, pet = {}, aggroSec = 0 } end
    return r.fight
end
-- count a kind; text = also a timeline line
local function Note(kind, text)
    local r = Recording()
    if not r then return end
    local f = FightOf(r)
    f.n[kind] = (f.n[kind] or 0) + 1
    if text and #f.ev < FIGHT_MAX then
        f.ev[#f.ev + 1] = { t = math.floor(Elapsed(r) * 10 + 0.5) / 10, k = kind, x = text }
    end
end

local function IsDrinkName(name)
    return name == "Drink"
end
local function IsPotionName(name)
    return type(name) == "string" and (name:find("Potion") or name:find("Healthstone")
        or name == "Restore Mana" or name == "Rejuvenation" or name == "Fel Mana") and true or false
end
local function OwnCast(spellID, name)
    local r = Recording()
    if not r then return end
    local f = FightOf(r)
    name = name or ("spell " .. tostring(spellID))
    f.spells[name] = (f.spells[name] or 0) + 1
    if spellID == FEIGN_DEATH then Note("fd", "Feign Death")
    elseif IsDrinkName(name) then Note("drink", "Drink")
    elseif IsPotionName(name) then Note("potion", name)
    elseif spellID == AUTO_SHOT or name == "Auto Shot" then Note("autoshot")
    else Note("cast", name) end
end

local TRIBUTE_NOTES = {
    ["fd-resisted"] = { "resist", "FD RESISTED" },
    ["fd-broke"] = { "broke", "FD broke early (stood up)" },
    ["drink-lost"] = { "drinklost", "Drink lost (combat came back)" },
    ["drink-retry"] = { "drinkretry", "Drink retry armed" },
    ["drink-landed"] = { "drinkok" },
}
if ns.Tribute and ns.Tribute.AddListener then
    ns.Tribute.AddListener(function(kind)
        local n = TRIBUTE_NOTES[kind]
        if n then Note(n[1], n[2]) end
    end)
end

-- polled state, logged when it changes
local last = {}
local function PetState()
    if not UnitExists("pet") then return "no pet" end
    if Plain(Try(UnitIsDeadOrGhost, "pet")) == true then return "dead" end
    local king, cho = ns.Tribute.PetBossTables()
    local atk = ns.Tribute.PetAttacking()
    local on = (king and cho) and "King + Cho" or (king and "King") or (cho and "Cho") or "no boss table"
    return on .. (atk and ", attacking" or ", passive")
end
local function ThreatText(st)
    if st == 3 then return "KING ON YOU" end
    if st == 2 then return "King turning to you" end
    if st then return "on King's table" end
    return "off King's table"
end
local function PollFight(dt)
    local r = Recording()
    if not r then wipe(last) return end
    local f = FightOf(r)
    local st = ns.Tribute.PlayerKingThreat()
    if st == 3 then f.aggroSec = (f.aggroSec or 0) + dt end
    local tt = ThreatText(st)
    if tt ~= last.threat then
        if last.threat ~= nil or st then Note(st == 3 and "aggro" or "threat", "You: " .. tt) end
        last.threat = tt
    end
    local ps = PetState()
    if ps ~= last.pet then
        Note(ps == "dead" and "petdead" or "pet", "Pet: " .. ps)
        last.pet = ps
    end
    -- HP: only when the client shows it (secret in Dire Maul so far)
    local hp, mx = Plain(Try(UnitHealth, "player")), Plain(Try(UnitHealthMax, "player"))
    if type(hp) == "number" and type(mx) == "number" and mx > 0 then
        local band = math.floor(hp / mx * 10)
        if band ~= last.hp then
            if last.hp then Note("hp", ("Your HP %d%%"):format(math.floor(hp / mx * 100 + 0.5))) end
            last.hp = band
        end
    end
end

---------------------------------------------------------------------------- panel
local W = 236
local panel = CreateFrame("Frame", "HunterHelperRunPanel", UIParent)
panel:SetSize(W, 150)
panel:SetFrameStrata("MEDIUM")
panel:EnableMouse(true)
panel:Hide()
ns.MakeElement("tributeRun", panel, function(f) f:SetPoint("LEFT", UIParent, "LEFT", 30, 120) end)
ns.MakeHandle(panel, "tributeRun")
ns.AddMoverLook(panel, "Dire Maul run timer")

local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.55)

local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOPLEFT", 8, -7)
title:SetText("Dire Maul run")
local timer = panel:CreateFontString(nil, "OVERLAY")
timer:SetFont(STANDARD_TEXT_FONT, 20, "OUTLINE")
timer:SetPoint("TOPRIGHT", -8, -4)
local kingTimer = panel:CreateFontString(nil, "OVERLAY")
kingTimer:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
kingTimer:SetPoint("TOPRIGHT", timer, "BOTTOMRIGHT", 0, -2)

local function Btn(label, width, onClick)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(label)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", onClick)
    local fs = b:GetFontString()
    if fs then fs:SetFont(STANDARD_TEXT_FONT, 11, "") end
    return b
end
local function Tip(b, text)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Tribute run? [Yes] [No]
local q = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
q:SetPoint("TOPLEFT", 8, -32)
q:SetText("Tribute run?")
-- left click answers, right click goes back to auto (nil)
local function Answer(v)
    return function(_, button)
        if button == "RightButton" then ns.Tribute.SetTributeRun(nil) else ns.Tribute.SetTributeRun(v) end
        Paint()
    end
end
local yesBtn = Btn("Yes", 44, Answer(true))
yesBtn:SetPoint("LEFT", q, "RIGHT", 6, 0)
local noBtn = Btn("No", 44, Answer(false))
noBtn:SetPoint("LEFT", yesBtn, "RIGHT", 2, 0)
local auto = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
auto:SetPoint("LEFT", noBtn, "RIGHT", 4, 0)
Tip(yesBtn, "Tribute run: the drink key, FD cues and the big indicators are on in this instance.\n"
    .. "Right-click: back to auto (on when you're not in a group).")
Tip(noBtn, "Not a tribute run: the tribute assist stays off in this instance.\n"
    .. "Right-click: back to auto (on when you're not in a group).")

-- main button: Start run / End run (click twice) / New run
local endArmedUntil = 0
local mainBtn = Btn("Start run", 106, function()
    local r = Current()
    if not r or r.result then
        StartRun()
    elseif GetTime() < endArmedUntil then
        endArmedUntil = 0
        FinishRun("ended")
    else
        endArmedUntil = GetTime() + 3
    end
    Paint()
end)
mainBtn:SetPoint("TOPLEFT", 6, -52)
Tip(mainBtn, "Start the clock (solo, it starts by itself when you zone in). While running: click "
    .. "twice to end the run by hand. It ends by itself when the King dies, you die or Dire Maul is reset.")
local logBtn = Btn("Log", 50, function() ns.TributeRuns.ShowLog() end)
logBtn:SetPoint("LEFT", mainBtn, "RIGHT", 4, 0)
Tip(logBtn, "Your saved Dire Maul runs (/hh runs).")

-- checkpoints you click
local function Checkpoint(key, label)
    return function(_, button)
        local r = Running()
        if not r then return end
        local m, i = FindMark(r, key)
        if button == "RightButton" then
            if i then table.remove(r.marks, i) end
        elseif not m then
            Mark(key, label)
        end
        Paint()
    end
end
local kingBtn = Btn("At King", 72, Checkpoint("king", "At King"))
kingBtn:SetPoint("TOPLEFT", mainBtn, "BOTTOMLEFT", 0, -4)
local dogsBtn = Btn("Dogs dead", 82, Checkpoint("dogs", "Dogs dead"))
dogsBtn:SetPoint("LEFT", kingBtn, "RIGHT", 4, 0)
Tip(kingBtn, "You reached the King: starts the King fight timer. Right-click clears it.")
Tip(dogsBtn, "The dogs are dead. Right-click clears it.")

-- Cho'Rush type: left click picks, again (or right click) clears. Settable after the kill too.
local CHO_TYPES = { "Priest", "Shaman", "Mage" }
local choLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
choLabel:SetPoint("TOPLEFT", kingBtn, "BOTTOMLEFT", 2, -9)
choLabel:SetText("Cho'Rush:")
local choBtns = {}
for i, ty in ipairs(CHO_TYPES) do
    local b = Btn(ty, 52, function(_, button)
        local r = Current()
        if not r then return end
        if button == "RightButton" or r.cho == ty then r.cho = nil else r.cho = ty end
        local copy = LoggedCopy(r)
        if copy then copy.cho = r.cho end
        Paint()
    end)
    b:SetPoint("LEFT", i == 1 and choLabel or choBtns[i - 1], "RIGHT", i == 1 and 4 or 2, 0)
    Tip(b, "Cho'Rush is a " .. ty .. " this run (priest: shields, shaman: totem, mage: "
        .. "haste buff + Fireball). Click again or right-click to clear.")
    choBtns[i] = b
end

local lines = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lines:SetPoint("TOPLEFT", choLabel, "BOTTOMLEFT", 0, -9)
lines:SetWidth(W - 16)
lines:SetJustifyH("LEFT")
lines:SetJustifyV("TOP")
lines:SetSpacing(2)

local function Wanted()
    local t = Opt()
    if not t or not IsHunter() then return false end
    if not ns.IsLocked("tributeRun") then return true end   -- show while positioning
    if t.runPanel == false then return false end
    return InDireMaul() or Running() ~= nil
end

local MARK_COLOR = {
    start = "ffffffff", king = "ffffd100", dogs = "ffffd100", engage = "ffff9040",
    despawn = "ffff4040", kill = "ff40ff40", death = "ffff4040",
}
Paint = function()
    if not Wanted() then panel:Hide() return end
    panel:Show()
    local r = Current()
    local running = r and not r.result

    -- tribute question
    local choice = ns.Tribute.GetTributeRunChoice()
    local on = ns.Tribute.IsTributeRun()
    yesBtn:SetAlpha(on and 1 or 0.45)
    noBtn:SetAlpha(on and 0.45 or 1)
    if choice == nil then
        auto:SetText(on and "(auto: solo)" or "(auto: group)")
    else
        auto:SetText("")
    end

    -- timers
    if r then
        local total = r.result and r.total or Elapsed(r)
        timer:SetText(Clock(total))
        if r.result == "kill" then timer:SetTextColor(0.3, 1, 0.3)
        elseif r.result then timer:SetTextColor(0.7, 0.7, 0.7)
        else timer:SetTextColor(1, 1, 1) end
        local k = r.result and r.king or KingTime(r)
        kingTimer:SetText(k and ("King " .. Clock(k)) or "")
        kingTimer:SetTextColor(1, 0.82, 0.1)
    else
        timer:SetText("0:00") timer:SetTextColor(0.6, 0.6, 0.6)
        kingTimer:SetText("")
    end

    -- buttons
    if not r or r.result then
        mainBtn:SetText(r and "New run" or "Start run")
    elseif GetTime() < endArmedUntil then
        mainBtn:SetText("Click to end")
    else
        mainBtn:SetText("End run")
    end
    kingBtn:SetEnabled(running and true or false)
    dogsBtn:SetEnabled(running and true or false)
    kingBtn:SetAlpha((r and FindMark(r, "king")) and 0.5 or 1)
    for i, b in ipairs(choBtns) do
        b:SetEnabled(r and true or false)
        b:SetAlpha((r and r.cho and r.cho ~= CHO_TYPES[i]) and 0.4 or 1)
    end
    if r and not r.cho and r.engages > 0 then
        choLabel:SetText("|cffff6060Cho'Rush?|r")
    else
        choLabel:SetText("Cho'Rush:")
    end
    dogsBtn:SetAlpha((r and FindMark(r, "dogs")) and 0.5 or 1)

    -- checkpoints
    local out = {}
    if r then
        local first = math.max(1, #r.marks - MAX_LINES + 1)
        for i = first, #r.marks do
            local m = r.marks[i]
            out[#out + 1] = ("|c%s%6s  %s|r"):format(MARK_COLOR[m.key] or "ffffffff", Clock(m.t), m.label)
        end
        if r.result and r.result ~= "kill" then
            out[#out + 1] = "|cffaaaaaa" .. Clock(r.total) .. "  Run " .. r.result .. "|r"
        end
        if r.engages > 0 or r.deaths > 0 then
            out[#out + 1] = ("|cffaaaaaaEngages %d   Despawns %d   Deaths %d|r"):format(r.engages, r.despawns, r.deaths)
        end
    else
        out[1] = "|cffaaaaaaStarts by itself when solo; else press Start run.|r"
    end
    lines:SetText(table.concat(out, "\n"))
    panel:SetHeight(130 + math.max(1, #out) * 14)
end

local acc = 0
panel:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.2 then return end
    acc = 0
    if Running() or GetTime() < endArmedUntil + 0.3 then Paint() end
end)

table.insert(ns.layoutHooks, function()
    if not Opt() then return end
    local unlocked = not ns.IsLocked("tributeRun")
    panel:EnableMouseWheel(unlocked)
    ns.ShowMoverLook(panel, unlocked)
    Paint()
end)

---------------------------------------------------------------------------- log window
local logFrame, logText
local function RunLine(i, r)
    local kind = r.tribute and "|cffffd100tribute|r" or "|cffaaaaaanormal|r"
    local res = r.result == "kill" and "|cff40ff40KILL|r" or ("|cffff6060" .. tostring(r.result) .. "|r")
    local head = ("|cffffffff#%d|r  %s  %s  %s  %s  total |cffffffff%s|r  King |cffffffff%s|r  Cho %s"):format(
        i, r.date or "?", r.char or "?", kind, res, Clock(r.total), Clock(r.king),
        r.cho and ("|cffffffff" .. r.cho .. "|r") or "|cffaaaaaa?|r")
    local extra = ("     engages %d, despawns %d, deaths %d%s"):format(
        r.engages or 0, r.despawns or 0, r.deaths or 0, r.auto and ", auto-started" or "")
    local marks = {}
    for _, m in ipairs(r.marks or {}) do
        if m.key ~= "start" then marks[#marks + 1] = m.label .. " " .. Clock(m.t) end
    end
    local splits = #marks > 0 and ("\n     |cffaaaaaa" .. table.concat(marks, ", ") .. "|r") or ""
    local fight = ""
    local f = r.fight
    if type(f) == "table" and f.n then
        local n = f.n
        fight = ("\n     |cff80c0ffFight:|r FD %d (resisted %d, broke %d), drinks %d (lost %d), potions %d, "
            .. "combat drops %d, King on you %d (%ds), pet deaths %d, King casts %d"):format(
            n.fd or 0, n.resist or 0, n.broke or 0, n.drink or 0, n.drinklost or 0, n.potion or 0,
            n.drop or 0, n.aggro or 0, math.floor((f.aggroSec or 0) + 0.5), n.petdead or 0, n.kingcast or 0)
    end
    return head .. "\n" .. extra .. splits .. fight
end

local function ClockT(t)
    if type(t) ~= "number" then return "-" end
    return ("%d:%04.1f"):format(math.floor(t / 60), t % 60)
end
local function Sorted(map)
    local list = {}
    for k, v in pairs(map or {}) do list[#list + 1] = { k, v } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local out = {}
    for _, e in ipairs(list) do out[#out + 1] = e[1] .. " " .. e[2] end
    return table.concat(out, ", ")
end
local EV_COLOR = {
    fd = "ff80c0ff", drink = "ff40ff40", potion = "ff40ffc0", resist = "ffff4040", broke = "ffff4040",
    drinklost = "ffff9040", aggro = "ffff4040", petdead = "ffff4040", death = "ffff4040",
    kill = "ff40ff40", despawn = "ffff4040", engage = "ffffd100", drop = "ffaaaaaa", combat = "ffaaaaaa",
    kingcast = "ffff9040",
}
-- one run's King fight timeline
local function DetailText(i, r)
    local out = { RunLine(i, r), "" }
    local f = r.fight
    if type(f) ~= "table" or not f.ev then
        out[#out + 1] = "No King fight log for this run (option off, or the King was never pulled)."
        return table.concat(out, "\n")
    end
    out[#out + 1] = "|cffffd100Your casts:|r " .. Sorted(f.spells)
    out[#out + 1] = "|cffffd100Pet casts:|r " .. Sorted(f.pet)
    out[#out + 1] = ("|cffffd100Elite casts (Cho / spirits, spell hidden):|r %d"):format(f.n and f.n.elitecast or 0)
    out[#out + 1] = ""
    for _, e in ipairs(f.ev) do
        out[#out + 1] = ("|c%s%8s  %s|r"):format(EV_COLOR[e.k] or "ffffffff", ClockT(e.t), e.x)
    end
    if #f.ev >= FIGHT_MAX then out[#out + 1] = "(timeline full: later lines not kept)" end
    return table.concat(out, "\n")
end

-- tribute kills per Cho'Rush type
local function ByCho(runs)
    local per = {}
    for _, r in ipairs(runs) do
        if r.result == "kill" and r.tribute and r.cho then
            local p = per[r.cho] or { n = 0, sum = 0, despawns = 0 }
            p.n, p.sum, p.despawns = p.n + 1, p.sum + (r.king or 0), p.despawns + (r.despawns or 0)
            per[r.cho] = p
        end
    end
    local out = {}
    for _, ty in ipairs({ "Priest", "Shaman", "Mage" }) do
        local p = per[ty]
        if p then
            out[#out + 1] = ("%s: %d kills, avg King fight %s, avg despawns %.1f"):format(
                ty, p.n, Clock(p.sum / p.n), p.despawns / p.n)
        end
    end
    return #out > 0 and ("\nBy Cho'Rush: " .. table.concat(out, "   ")) or ""
end

local function Summary(runs)
    local kills, best, bestKing, sum, n = 0, nil, nil, 0, 0
    for _, r in ipairs(runs) do
        if r.result == "kill" then
            kills = kills + 1
            if r.tribute then
                n = n + 1
                sum = sum + (r.total or 0)
                if not best or r.total < best then best = r.total end
                if r.king and (not bestKing or r.king < bestKing) then bestKing = r.king end
            end
        end
    end
    return ("%d runs, %d kills.  Tribute kills: %d, best %s, average %s, best King fight %s"):format(
        #runs, kills, n, Clock(best), n > 0 and Clock(sum / n) or "-", Clock(bestKing))
        .. ByCho(runs)
end

local detailFor   -- run index shown in detail, nil = the list
local function FillLog()
    local s = Store()
    if not (s and logText) then return end
    if detailFor and s.runs[detailFor] then
        logText:SetText(DetailText(detailFor, s.runs[detailFor]))
        logText:GetParent():SetHeight(math.max(40, logText:GetStringHeight() + 10))
        return
    end
    detailFor = nil
    local out = { Summary(s.runs), "|cffaaaaaaType a run number below and press Details for its King fight timeline.|r", "" }
    for i = #s.runs, 1, -1 do out[#out + 1] = RunLine(i, s.runs[i]) .. "\n" end
    if #s.runs == 0 then out[#out + 1] = "No runs yet." end
    logText:SetText(table.concat(out, "\n"))
    logText:GetParent():SetHeight(math.max(40, logText:GetStringHeight() + 10))
end

local function CreateLog()
    local ok, f = pcall(CreateFrame, "Frame", "HunterHelperRunLog", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", "HunterHelperRunLog", UIParent)
        local fbg = f:CreateTexture(nil, "BACKGROUND")
        fbg:SetAllPoints()
        fbg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
        local x = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        x:SetPoint("TOPRIGHT", 2, 2)
    end
    f:SetSize(640, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()
    tinsert(UISpecialFrames, "HunterHelperRunLog")   -- Esc closes it

    local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("TOP", 0, -5)
    t:SetText("Hunter Helper - Dire Maul runs")

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -30)
    scroll:SetPoint("BOTTOMRIGHT", -32, 40)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(590, 40)
    scroll:SetScrollChild(child)
    logText = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    logText:SetPoint("TOPLEFT", 2, -2)
    logText:SetWidth(584)
    logText:SetJustifyH("LEFT")
    logText:SetJustifyV("TOP")
    logText:SetSpacing(2)

    local delArmed = 0
    local del = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    del:SetSize(130, 22)
    del:SetPoint("BOTTOMLEFT", 12, 10)
    del:SetText("Delete last run")
    del:SetScript("OnClick", function(self)
        local s = Store()
        if not (s and #s.runs > 0) then return end
        if GetTime() < delArmed then
            delArmed = 0
            table.remove(s.runs)
            self:SetText("Delete last run")
            FillLog()
        else
            delArmed = GetTime() + 3
            self:SetText("Click to confirm")
            C_Timer.After(3, function() if GetTime() >= delArmed then self:SetText("Delete last run") end end)
        end
    end)
    -- run # box + Details / All runs
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(46, 20)
    box:SetPoint("LEFT", del, "RIGHT", 16, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(4)
    local det = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    det:SetSize(80, 22)
    det:SetPoint("LEFT", box, "RIGHT", 4, 0)
    det:SetText("Details")
    local function ShowDetail()
        local s = Store()
        local i = tonumber(box:GetText()) or (s and #s.runs)
        if s and s.runs[i] then detailFor = i box:SetText(tostring(i)) end
        box:ClearFocus()
        FillLog()
    end
    det:SetScript("OnClick", ShowDetail)
    box:SetScript("OnEnterPressed", ShowDetail)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local all = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    all:SetSize(80, 22)
    all:SetPoint("LEFT", det, "RIGHT", 4, 0)
    all:SetText("All runs")
    all:SetScript("OnClick", function() detailFor = nil FillLog() end)
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("LEFT", all, "RIGHT", 10, 0)
    note:SetText("Saved per character (SavedVariables) on logout / reload.")
    f:SetScript("OnShow", FillLog)
    logFrame = f
end

---------------------------------------------------------------------------- events
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL",
    "PLAYER_ALIVE", "CHAT_MSG_SYSTEM", "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED",
    "UPDATE_MOUSEOVER_UNIT", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START" }) do
    pcall(ev.RegisterEvent, ev, e)
end
-- your casts and your pet's (spell IDs and names are readable for these)
local casts = CreateFrame("Frame")
pcall(casts.RegisterUnitEvent, casts, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
casts:SetScript("OnEvent", function(_, _, unit, _, spellID)
    if not Recording() then return end
    spellID = Plain(spellID)
    local name = spellID and (C_Spell and C_Spell.GetSpellName and Plain(Try(C_Spell.GetSpellName, spellID))
        or Plain(Try(GetSpellInfo, spellID)))
    if unit == "player" then
        OwnCast(spellID, name)
    elseif unit == "pet" then
        local f = FightOf(Recording())
        name = name or ("spell " .. tostring(spellID))
        f.pet[name] = (f.pet[name] or 0) + 1
    end
end)
-- the fight log's polled state (aggro, pet), every 0.25s; runs with the panel hidden too
local pollAcc = 0
ev:SetScript("OnUpdate", function(_, dt)
    pollAcc = pollAcc + dt
    if pollAcc < 0.25 then return end
    PollFight(pollAcc)
    pollAcc = 0
end)

-- "%s has been reset." -> pattern
local RESET_PATTERN = type(INSTANCE_RESET_SUCCESS) == "string"
    and ("^" .. INSTANCE_RESET_SUCCESS:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)") .. "$")
    or "^(.+) has been reset%.$"

local wasInDM = false
ev:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
    if not Store() or not IsHunter() then return end
    local s = Store()
    if event == "PLAYER_ENTERING_WORLD" then
        local inDM = InDireMaul()
        if inDM and not wasInDM then
            seenThisVisit = false
            if arg1 or arg2 then          -- login / reload inside: not a fresh visit
                visit.start, visit.up, visit.done = nil, nil, s.current ~= nil
                -- the group isn't always known yet at login
                C_Timer.After(3, function() AutoStart() end)
            else
                visit.start, visit.up = time(), GetTime()
                if s.resetPending then NewInstance("instance was reset") end
                -- back in after a kill: looting, not a new run (another copy's GUID starts one)
                visit.done = s.current ~= nil and s.current.result == "kill"
                AutoStart()
            end
        elseif s.inDM and not inDM then   -- s.inDM is saved: also a relog as a ghost
            leftUntil = GetTime() + 5
            CheckDeath()
            C_Timer.After(1, CheckDeath)
            C_Timer.After(4, CheckDeath)
        end
        s.inDM = inDM or nil
        -- a /reload or relog during the King fight: still on only if the encounter is
        local r = Running()
        if r and r.inKing and Plain(Try(IsEncounterInProgress)) ~= true then r.inKing = nil end
        wasInDM = inDM
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CheckInstance(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckInstance("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        CheckInstance("mouseover")
    elseif event == "CHAT_MSG_SYSTEM" then
        local msg = Plain(arg1)
        local what = type(msg) == "string" and msg:match(RESET_PATTERN)
        if what and what:find("Dire Maul") then
            s.resetPending = true
            FinishRun("reset")
        end
    elseif event == "PLAYER_ALIVE" then
        CheckDeath()
    elseif event == "GROUP_ROSTER_UPDATE" then
        AutoStart()                       -- left the group inside
    elseif event == "ENCOUNTER_START" then
        if Plain(arg1) ~= KING_ENCOUNTER then return end
        if not Running() then StartRun("King pulled") end
        local r = Running()
        r.engages = r.engages + 1
        r.inKing = true
        CombatLogOn()
        Mark("engage", r.engages > 1 and ("King engaged #" .. r.engages) or "King engaged")
        Note("engage", r.engages > 1 and ("King engaged #" .. r.engages) or "King engaged")
        if not r.cho and r.engages == 1 then Print("Cho'Rush type? Pick it on the run panel.") end
    elseif event == "ENCOUNTER_END" then
        if Plain(arg1) ~= KING_ENCOUNTER then return end
        local r = Running()
        if not r then return end
        if Plain(arg5) == 1 then
            Note("kill", "King dead")
            FinishRun("kill")
        else
            Note("despawn", "King despawned")
            r.inKing = nil
            r.despawns = r.despawns + 1
            Mark("despawn", r.despawns > 1 and ("King despawned #" .. r.despawns) or "King despawned")
        end
    elseif event == "BOSS_KILL" then
        if Plain(arg1) == KING_ENCOUNTER and Running() then
            Note("kill", "King dead")
            FinishRun("kill")
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        Note("drop", "Combat dropped")
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        Note("combat", "In combat")
        return
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        -- enemy casts: which spell is secret, but that the King / a level-60 elite casts isn't
        if not Recording() or type(arg1) ~= "string" or not arg1:find("^nameplate") then return end
        local lvl = Plain(Try(UnitLevel, arg1))
        if lvl == 62 then
            Note("kingcast", "King casting (spell hidden)")
        elseif lvl == 60 and Plain(Try(UnitClassification, arg1)) == "elite" then
            Note("elitecast")   -- Cho'Rush or a spirit: counted only
        end
        return
    end
    Paint()
end)

---------------------------------------------------------------------------- API
ns.TributeRuns = {
    ShowLog = function()
        if not logFrame then CreateLog() end
        if logFrame:IsShown() then FillLog() else logFrame:Show() end
    end,
    Paint = function() Paint() end,
    -- /hh run <start|end|king|dogs>, /hh runs
    Slash = function(cmd, arg)
        if cmd == "runs" or arg == "" or arg == "log" then ns.TributeRuns.ShowLog() return end
        if arg == "start" then
            if Running() then Print("A run is already going (" .. Clock(Elapsed(Running())) .. ").")
            else
                local r = Current()
                if r and r.result then Store().current = nil end
                StartRun()
            end
        elseif arg == "end" or arg == "stop" then
            if Running() then FinishRun("ended") else Print("No run going.") end
        elseif arg == "king" then
            if Running() and not FindMark(Running(), "king") then Mark("king", "At King") end
        elseif arg == "dogs" then
            if Running() and not FindMark(Running(), "dogs") then Mark("dogs", "Dogs dead") end
        elseif arg == "new" then
            NewInstance("by hand")
            AutoStart()
        else
            Print("/hh runs - run log    /hh run start | end | king | dogs | new")
        end
        Paint()
    end,
}
