-- Hunter Helper: Dire Maul North tribute assist (solo King Gordok + Cho'Rush with a pet).
--
-- Drink key + pet cues: the "after the drop" half of the Feign Death loop, safe to mash.
-- Set the key and the on/off toggle in the options (/hh > Dire Maul tribute assist).
--   /hh drink <item name>     what the key drinks (default Morning Glory Dew)
-- Only a hunter on a tribute run (run panel Yes/No; unanswered = solo) in Dire Maul gets the key; it arms on any drop of your own combat
-- (anywhere in Dire Maul). The texts only show at the King (his level-62 plate visible, or
-- the King Gordok encounter running).
-- Feign Death stays on your own FD macro: the [combat] macro check reads "in" for the
-- whole encounter, so one key can't safely switch back to Feign Death.
-- Key states (the button's macro text):
--   drink    : <KEY> = drink (under the mana threshold) + pet attacks focus; armed the
--              instant combat REALLY drops
--   sent     : <KEY> = pet attacks focus (after the drop's press). One exception: if no
--              drink landed 0.5s after that press and you're still out of combat, the key
--              re-arms once (the server sometimes swallows the drink)
--   wait     : <KEY> = nothing while waiting for the drop (spam-safe)
--   fallback : no drop after N presses since "/click HHTributeFD" (in your FD macro):
--              <KEY> = try drink + pet attacks focus, so the pet isn't left passive
--   No modifier combos. Two FD macros instead (notes/DM-North-Tribute.md): the drink FD
--   (/petpassive + /click HHTributeFD, then mash <KEY>) and the plain FD (pet keeps
--   fighting; don't use <KEY>), e.g. on the ramp where a sent pet can't reach in time.
-- Warnings above the cue: "KING IS ON YOU" (you top his threat table) and "FD RESISTED".
-- Addons can't give pet orders by themselves, so recall/FD timing is shown as cues:
--   centre: "DRINK + PET"  ->  "PET -> SPIRIT ..."  (cleared on the pet's first hit; no
--           recall cue: the pet must keep attacking or the bosses despawn on the next FD)
--   below:  "FD OK - Pet On Threat Table King/Cho/King + Cho" (green: on a boss table AND
--           the pet's Attack is active; on the table while passive still despawns them)
--           "Pet attacking focused spirit - not on King/Cho table yet" (yellow)
--           "DON'T FD - Pet ... passive/hiding" (red)
-- Big indicators (anywhere in Dire Maul on a tribute run, option "hud"): FD icon with
-- cooldown spiral + seconds, and an IN COMBAT / OUT OF COMBAT badge below the character.
-- The texts show even with no key set (key and settings are per character); only the
-- drink arming needs the key.

local ADDON, ns = ...

local DEFAULT_DRINK = "Morning Glory Dew"
local KING_ENCOUNTER = 368          -- King Gordok
local KING_LEVEL, KING_GRACE = 62, 8

local function Try(f, ...)
    if type(f) ~= "function" then return end
    return (function(ok, ...) if ok then return ... end end)(pcall(f, ...))
end
local function IsSecret(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end
local function Plain(v) if v == nil or IsSecret(v) then return nil end return v end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffabd473Hunter Helper:|r " .. tostring(msg)) end

-- Debug log: the HunterHelperDump recorder sets a logger while recording (API.SetLogger).
-- The run tracker's King fight log (TributeRuns.lua) listens too (API.AddListener).
local logger
local listeners = {}
local function Log(kind, fields)
    if logger then pcall(logger, kind, fields or {}) end
    for i = 1, #listeners do pcall(listeners[i], kind, fields or {}) end
end
-- your combat flags as the client sees them right now (all readable during the fight)
local function Flags()
    return {
        lockdown = InCombatLockdown(),
        unitCombat = Plain(Try(UnitAffectingCombat, "player")),
        feign = Plain(Try(UnitIsFeignDeath, "player")),
        macroCombat = Plain(Try(SecureCmdOptionParse, "[combat] in; out")),
        petCombat = Plain(Try(UnitAffectingCombat, "pet")),
    }
end

-- settings live in HunterHelperDB.tribute (defaults filled by Core.lua)
local function T()
    local db = ns.DB and ns.DB()
    return db and db.tribute
end

-- Run tracker state (TributeRuns.lua) lives in HunterHelperDB.tributeRuns: not in the
-- defaults, so "/hh export all" never carries your run log.
local function RunStore()
    local db = ns.DB and ns.DB()
    if not db then return nil end
    if type(db.tributeRuns) ~= "table" then db.tributeRuns = {} end
    local s = db.tributeRuns
    if type(s.runs) ~= "table" then s.runs = {} end
    return s
end
-- Is this Dire Maul visit a tribute run? Your answer on the run panel (true / false) for
-- this instance; with no answer yet: yes when you're not in a group (the old rule).
local function TributeRunChoice()
    local s = RunStore()
    if not s or s.tributeRun == nil then return nil end
    return s.tributeRun and true or false
end
local function IsTributeRun()
    local c = TributeRunChoice()
    if c ~= nil then return c end
    return not (IsInGroup() or IsInRaid())
end

local function DrinkName()
    local t = T()
    local d = t and t.drink
    return (type(d) == "string" and d ~= "") and d or DEFAULT_DRINK
end
-- No modifier combos (2026-12-12): "don't drink this time" is your other FD macro (no
-- /petpassive, no /click HHTributeFD), so the key is just <KEY>. Note for the future: on
-- Forever a binding-driven secure click reads every modifier as "not held".
local WAIT_TEXT = ""                        -- waiting for the drop: the key does nothing
local SENT_TEXT = "/petattack [@focus]"     -- the drink line goes in front of it

local key = CreateFrame("Button", "HHTributeKey", UIParent, "SecureActionButtonTemplate")
key:SetSize(1, 1)
key:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)  -- off screen; used by key binding only
-- Only the click the macro actually runs on: the template runs the macro on key-down when
-- the ActionButtonUseKeyDown CVar is on, else on key-up. Registering both was a bug
-- (recording 2026-12-12): the other half of a press reached the secure snippet, flipped the
-- key to "wait" and ran nothing, so the drop's one drink+pet press was lost. Re-read at
-- login, on entering the world and when the CVar changes (RegisterClicks below).
key:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
key:SetAttribute("type", "macro")
key:SetAttribute("macrotext", WAIT_TEXT)
key:SetAttribute("waittext", WAIT_TEXT)
key:SetAttribute("hhstate", "wait")

---------------------------------------------------------------------------- cues
local cue = UIParent:CreateFontString(nil, "OVERLAY")
cue:SetFont(STANDARD_TEXT_FONT, 40, "THICKOUTLINE")
cue:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
cue:Hide()
local safe = UIParent:CreateFontString(nil, "OVERLAY")
safe:SetFont(STANDARD_TEXT_FONT, 22, "THICKOUTLINE")
safe:SetPoint("TOP", cue, "BOTTOM", 0, -8)
safe:Hide()
local warn = UIParent:CreateFontString(nil, "OVERLAY")    -- King aggro / FD resisted
warn:SetFont(STANDARD_TEXT_FONT, 30, "THICKOUTLINE")
warn:SetPoint("BOTTOM", cue, "TOP", 0, 10)
warn:SetTextColor(1, 0.15, 0.15)
warn:Hide()
local fdcd = UIParent:CreateFontString(nil, "OVERLAY")    -- Feign Death cooldown
fdcd:SetFont(STANDARD_TEXT_FONT, 18, "THICKOUTLINE")
fdcd:SetPoint("TOP", safe, "BOTTOM", 0, -6)
fdcd:Hide()
local press = UIParent:CreateFontString(nil, "OVERLAY")   -- what the last key press did
press:SetFont(STANDARD_TEXT_FONT, 16, "THICKOUTLINE")
press:SetPoint("TOP", fdcd, "BOTTOM", 0, -6)
press:Hide()
local pressUntil = 0
local function ShowPress(text, r, g, b)
    press:SetText(text) press:SetTextColor(r, g, b) press:Show()
    pressUntil = GetTime() + 0.8
end

---------------------------------------------------------------------------- where it's active
-- Inside Dire Maul the subzone is empty and the map position is nil, so the King's courtyard
-- is read from the King himself: his level-62 plate (names are secret, levels aren't;
-- nothing else in Dire Maul is above 61) or the King Gordok encounter.
--   setup gate (key bound): toggle on, hunter, inside Dire Maul, a tribute run (the run
--   panel's Yes/No; unanswered = not in a group)
--   cue gate (texts): setup gate + at the King; arming the key also needs a key set
local inEncounter = false
local kingSeenAt = -100

local function SetupGate()
    local t = T()
    if not t or not t.enabled then return false end
    local _, class = UnitClass("player")
    if class ~= "HUNTER" then return false end
    if not IsTributeRun() then return false end
    local name, _, _, _, _, _, _, instID = GetInstanceInfo()
    instID, name = Plain(instID), Plain(name)
    return instID == 429 or (type(name) == "string" and name:find("Dire Maul") ~= nil)
end

local function IsKing(u)
    if not UnitExists(u) then return false end
    if Plain(Try(UnitLevel, u)) ~= KING_LEVEL then return false end
    if Plain(Try(UnitIsDeadOrGhost, u)) == true then return false end
    local r = Plain(Try(UnitReaction, u, "player"))
    return type(r) ~= "number" or r <= 4
end
local function ScanKing()
    if IsKing("target") or IsKing("focus") then kingSeenAt = GetTime() return end
    for i = 1, 40 do
        if IsKing("nameplate" .. i) then kingSeenAt = GetTime() return end
    end
end
local function AtKing()
    return inEncounter or (GetTime() - kingSeenAt) <= KING_GRACE
end
local function CueGate()
    return AtKing() and SetupGate()
end

local cueState                  -- "drink" | "sent" | nil
local cueUntil = 0
local function Cue(state, seconds)
    if state and not CueGate() then state = nil end
    if state == cueState then return end
    cueState = state
    cueUntil = seconds and (GetTime() + seconds) or 0
    if state == "drink" then
        cue:SetText("DRINK + PET") cue:SetTextColor(0.3, 1, 0.3) cue:Show()
    elseif state == "sent" then
        cue:SetText("PET -> SPIRIT ...") cue:SetTextColor(1, 0.85, 0.2) cue:Show()
    else
        cue:Hide()
    end
end

-- Which boss tables is the pet on? Names are secret, so bosses are told apart by level:
-- the King is the only level 62; Cho'Rush is a level-60 elite like the spirits, so any
-- level-60 elite that isn't your focus counts as Cho. Pet threat reads fine on nameplates.
local function PetBossTables()
    local king, cho = false, false
    local function check(u)
        if not UnitExists(u) or Plain(Try(UnitIsDeadOrGhost, u)) == true then return end
        if Plain(Try(UnitThreatSituation, "pet", u)) == nil then return end
        local lvl = Plain(Try(UnitLevel, u))
        if lvl == KING_LEVEL then
            king = true
        elseif lvl == 60 and Plain(Try(UnitClassification, u)) == "elite"
            and Plain(Try(UnitIsUnit, u, "focus")) == false then
            cho = true
        end
    end
    check("target")
    check("focus")
    for i = 1, 40 do check("nameplate" .. i) end
    return king, cho
end
-- Is the pet's Attack command active? Readable in combat (pet action bar state). Being on a
-- boss table isn't enough: the bosses still despawn after FD unless the pet is attacking.
local function PetAttacking()
    for i = 1, (NUM_PET_ACTION_SLOTS or 10) do
        local name, _, _, isActive = Try(GetPetActionInfo, i)
        if Plain(name) == "PET_ACTION_ATTACK" and Plain(isActive) == true then return true end
    end
    return false
end
-- Feign Death cooldown: seconds left (0 = ready), or nil when the client hides it.
-- Pressing the FD macro early still runs its /petpassive (recording 7, 135.2s), hence the line.
-- The cooldown API is hidden in combat here (recording 8), so it falls back to timing your
-- own FD casts (UNIT_SPELLCAST_SUCCEEDED is readable).
-- The real cooldown ends 6-7s later than "cast + 30s" (seen in game 2026-12-12: the
-- countdown jumped down when the pet's attack put you back in combat). So:
--   1. the last cooldown the API showed (after the drop) is kept and used once it's hidden
--      again, as long as it belongs to your latest cast: no jump;
--   2. with no API reading for this cast yet, cast time + the learned "cast to ready" time
--      (measured the last time the API was readable after a cast; 30s until then).
local FEIGN_DEATH = 5384
local FD_COOLDOWN = 30
local fdCastAt
local apiStart, apiDuration      -- the last on-cooldown reading the API gave
local function LearnedCooldown()
    local t = T()
    local v = t and tonumber(t.fdCooldownLearned)
    return v or FD_COOLDOWN
end
-- start, duration (0, 0 = ready), source; nil when the client hides it and no own cast is known
local function FDCooldown()
    local start, duration
    local info = C_Spell and C_Spell.GetSpellCooldown and Try(C_Spell.GetSpellCooldown, FEIGN_DEATH)
    if type(info) == "table" then
        start, duration = Plain(info.startTime), Plain(info.duration)
    elseif GetSpellCooldown then
        start, duration = Try(GetSpellCooldown, FEIGN_DEATH)
        start, duration = Plain(start), Plain(duration)
    end
    if type(start) == "number" and type(duration) == "number" then
        if start == 0 or duration <= 1.5 then         -- ready (or only the GCD)
            if start == 0 then apiStart, apiDuration = nil, nil end
            return 0, 0, "api"
        end
        if start ~= apiStart or duration ~= apiDuration then
            apiStart, apiDuration = start, duration
            if fdCastAt and start >= fdCastAt - 1 then   -- this cast's cooldown: learn its length
                local t = T()
                local v = start + duration - fdCastAt
                if t and v >= 20 and v <= 90 then t.fdCooldownLearned = math.floor(v * 10 + 0.5) / 10 end
            end
        end
        return start, duration, "api"
    end
    -- hidden: the API's last reading, if it belongs to your latest cast
    if apiStart and (not fdCastAt or apiStart >= fdCastAt - 1) then
        return apiStart, apiDuration, "last api"
    end
    if fdCastAt then return fdCastAt, LearnedCooldown(), "own cast" end
    return nil
end
local function FDCooldownLeft()
    local start, duration, src = FDCooldown()
    if not start then return nil end
    if duration == 0 then return 0, src end
    return math.max(0, start + duration - GetTime()), src
end
local lastCD
local function PaintFDCooldown()
    local left, src = FDCooldownLeft()
    local s = left == nil and "hidden" or ((left > 0 and "cd" or "ready") .. " via " .. src)
    if s ~= lastCD then lastCD = s Log("fd-cooldown", { state = s, left = left }) end
    local t = T()
    if left == nil or (t and t.hud ~= false) then   -- the big indicator shows it instead
        fdcd:Hide()
    elseif left > 0 then
        fdcd:SetText(("FD on cooldown %ds - don't press"):format(math.ceil(left)))
        fdcd:SetTextColor(1, 0.55, 0.1) fdcd:Show()
    else
        fdcd:SetText("FD ready") fdcd:SetTextColor(0.3, 1, 0.3) fdcd:Show()
    end
end

-- Your threat situation on the King (level 62, the only one): 0-3, nil when not on his table.
-- Readable in combat (recording 9: status 3 = he's on you, from your shots at 233-235s
-- until he killed you at 258s; the pet's attacks on the spirit never out-threat you).
local function PlayerKingThreat()
    local best
    local function check(u)
        if not UnitExists(u) or Plain(Try(UnitLevel, u)) ~= KING_LEVEL then return end
        if Plain(Try(UnitIsDeadOrGhost, u)) == true then return end
        local s = Plain(Try(UnitThreatSituation, "player", u))
        if type(s) == "number" and (not best or s > best) then best = s end
    end
    check("target") check("focus")
    for i = 1, 40 do check("nameplate" .. i) end
    return best
end

-- FD resisted: your FD cast succeeded but you never went feigned (recording 9, 255.65s:
-- "Resisted", and the FD macro's /petpassive parked the pet anyway). Shown the moment
-- the "Resisted" error comes with the cast (MarkResist, below); the feign check 0.4s
-- after is the backup in case that message is missed.
-- Recording 16, 468.48s: feigned at 468.64, standing again at 468.75, no "Resisted"
-- message: that's an FD that broke early, not a resist, so it gets its own text.
local resistMarkedFor, resistCheckFor, resistedUntil = nil, nil, 0
local resistMsgAt, feignSeenFor, resistText = 0, nil, nil
local function MarkResist(how)
    if resistMarkedFor == fdCastAt then return end
    resistMarkedFor = fdCastAt
    resistedUntil = GetTime() + 6
    if how == "broke early" then
        resistText = "FD BROKE - you stood up, not feigned"
        Log("fd-broke", Flags())
    else
        resistText = "FD RESISTED - King still on you"
        local f = Flags() f.how = how
        Log("fd-resisted", f)
    end
end
local function CheckResist()
    if fdCastAt and resistCheckFor ~= fdCastAt and GetTime() - fdCastAt >= 0.4 then
        resistCheckFor = fdCastAt
        if GetTime() - fdCastAt >= 3 then return end
        local feigned = Plain(Try(UnitIsFeignDeath, "player"))
        if feigned == false then
            MarkResist(feignSeenFor == fdCastAt and "broke early" or "not feigned")
        elseif feigned == true and resistMarkedFor == fdCastAt and GetTime() < resistedUntil then
            resistedUntil = 0              -- that "Resisted" was some other spell's
            Log("fd-resist-cleared", { feign = true })
        end
    end
end

local lastWarn
local function PaintWarn()
    CheckResist()
    local text
    if GetTime() < resistedUntil then
        text = resistText or "FD RESISTED - King still on you"
    else
        local s = PlayerKingThreat()
        if s == 3 then
            text = "KING IS ON YOU - you have his aggro"
        elseif s == 2 then
            text = "KING TURNING TO YOU - stop hitting him"
        end
    end
    if text then warn:SetText(text) warn:Show() else warn:Hide() end
    if text ~= lastWarn then lastWarn = text Log("warn", { text = text or "(none)" }) end
end

local function PaintSafety()
    if not CueGate() then
        safe:Hide() fdcd:Hide() warn:Hide()
        if cueState then Cue(nil) end
        return
    end
    if not inEncounter then            -- at the King but not pulled: no FD warning yet
        safe:Hide() fdcd:Hide() warn:Hide()
        return
    end
    PaintFDCooldown()
    PaintWarn()
    if not UnitExists("pet") then
        safe:SetText("No pet - DON'T FD") safe:SetTextColor(1, 0.25, 0.25)
    elseif Plain(Try(UnitIsDeadOrGhost, "pet")) == true then
        safe:SetText("Pet dead - DON'T FD") safe:SetTextColor(1, 0.25, 0.25)
    else
        local king, cho = PetBossTables()
        local attacking = PetAttacking()
        local onFocus = UnitExists("focus") and Plain(Try(UnitIsUnit, "pettarget", "focus")) == true
        local who = (king and cho) and "King + Cho" or (king and "King" or "Cho")
        if (king or cho) and attacking then
            safe:SetText("FD OK - Pet On Threat Table " .. who) safe:SetTextColor(0.3, 1, 0.3)
        elseif king or cho then
            safe:SetText("DON'T FD - Pet On Threat Table " .. who .. " but passive/hiding")
            safe:SetTextColor(1, 0.25, 0.25)
        elseif attacking and onFocus then
            safe:SetText("Pet attacking focused spirit - not on King/Cho table yet")
            safe:SetTextColor(1, 0.85, 0.2)
        elseif attacking then
            safe:SetText("Pet attacking (not your focus) - not on King/Cho table")
            safe:SetTextColor(1, 0.85, 0.2)
        else
            safe:SetText("DON'T FD - Pet passive/hiding") safe:SetTextColor(1, 0.25, 0.25)
        end
    end
    safe:Show()
end

---------------------------------------------------------------------------- big FD / combat HUD
-- Two big indicators just below your character, so you don't have to watch the FD button
-- and your nameplate: [active aspect] [tracking] [FD icon: cooldown spiral + seconds] [IN COMBAT / OUT OF COMBAT].
-- Shown on a tribute run anywhere in Dire Maul (the setup gate), not only at the King.
-- Non-secure, so it updates in combat. Move / resize with /hh unlock (or the minimap menu).
local HUD_H, BADGE_W = 60, 230
local ICON_GAP, BADGE_GAP = 28, 18   -- room between icons for their labels
local hud = CreateFrame("Frame", "HunterHelperTributeHUD", UIParent)
hud:SetSize(3 * HUD_H + 2 * ICON_GAP + BADGE_GAP + BADGE_W, HUD_H)
hud:SetFrameStrata("HIGH")
hud:Hide()
ns.MakeElement("tributeHud", hud, function(f) f:SetPoint("CENTER", UIParent, "CENTER", 0, -100) end)
ns.MakeHandle(hud, "tributeHud")
ns.AddMoverLook(hud, "Tribute FD / combat")

local function Flash(parent, r, g, b)
    local glow = parent:CreateTexture(nil, "OVERLAY")
    glow:SetPoint("TOPLEFT", -10, 10) glow:SetPoint("BOTTOMRIGHT", 10, -10)
    glow:SetColorTexture(r, g, b, 0.6)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0)
    local ag = glow:CreateAnimationGroup()
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1) a:SetToAlpha(0) a:SetDuration(0.7)
    return function() ag:Stop() glow:SetAlpha(0) ag:Play() end
end

-- A label under an icon, capped to the icon's slot (icon + gap) so it never runs into the
-- next icon's label; anything longer is cut with "...".
local function SlotLabel(parent, box)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT, 11, "THICKOUTLINE")
    fs:SetPoint("TOP", box, "BOTTOM", 0, -5)
    fs:SetWidth(HUD_H + ICON_GAP - 4)
    fs:SetWordWrap(false)
    return fs
end

-- A status icon: border, icon, big centre text, label underneath.
local function StatusIcon(anchor)
    local box = CreateFrame("Frame", nil, hud)
    box:SetSize(HUD_H, HUD_H)
    if anchor then box:SetPoint("LEFT", anchor, "RIGHT", ICON_GAP, 0) else box:SetPoint("LEFT") end
    local border = box:CreateTexture(nil, "BACKGROUND")
    border:SetPoint("TOPLEFT", -3, 3) border:SetPoint("BOTTOMRIGHT", 3, -3)
    local tex = box:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local num = box:CreateFontString(nil, "OVERLAY")
    num:SetFont(STANDARD_TEXT_FONT, 32, "THICKOUTLINE")
    num:SetPoint("CENTER")
    return { box = box, border = border, tex = tex, num = num, label = SlotLabel(box, box) }
end

-- Paint a status icon: icon = texture (on), false = none, nil = unknown.
local function PaintStatus(s, icon, text, r, g, b, noneText)
    if icon then
        s.tex:SetTexture(icon) s.tex:SetVertexColor(1, 1, 1)
        s.border:SetColorTexture(r, g, b, 0.95)
        s.num:SetText("")
        s.label:SetText(text) s.label:SetTextColor(r, g, b)
    else
        s.tex:SetColorTexture(0.12, 0.12, 0.12, 0.9)
        if icon == false then
            s.border:SetColorTexture(1, 0.15, 0.15, 0.95)
            s.num:SetText("!") s.num:SetTextColor(1, 0.3, 0.3)
            s.label:SetText(noneText) s.label:SetTextColor(1, 0.3, 0.3)
        else
            s.border:SetColorTexture(0.5, 0.5, 0.5, 0.9)
            s.num:SetText("?") s.num:SetTextColor(1, 1, 1)
            s.label:SetText("unknown") s.label:SetTextColor(0.7, 0.7, 0.7)
        end
    end
end

-- active aspect (Aspects.lua) and tracking (Tracking.lua)
local asp = StatusIcon(nil)
local trk = StatusIcon(asp.box)

-- FD icon
local fdBox = CreateFrame("Frame", nil, hud)
fdBox:SetSize(HUD_H, HUD_H)
fdBox:SetPoint("LEFT", trk.box, "RIGHT", ICON_GAP, 0)
local fdBorder = fdBox:CreateTexture(nil, "BACKGROUND")
fdBorder:SetPoint("TOPLEFT", -3, 3) fdBorder:SetPoint("BOTTOMRIGHT", 3, -3)
local fdTex = fdBox:CreateTexture(nil, "ARTWORK")
fdTex:SetAllPoints()
fdTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
fdTex:SetTexture((C_Spell and C_Spell.GetSpellTexture and Try(C_Spell.GetSpellTexture, FEIGN_DEATH))
    or (GetSpellTexture and Try(GetSpellTexture, FEIGN_DEATH))
    or "Interface\\Icons\\Ability_Rogue_FeignDeath")
local fdSpiral = CreateFrame("Cooldown", nil, fdBox, "CooldownFrameTemplate")
fdSpiral:SetAllPoints()
if fdSpiral.SetHideCountdownNumbers then fdSpiral:SetHideCountdownNumbers(true) end
local fdTop = CreateFrame("Frame", nil, fdBox)        -- text above the spiral
fdTop:SetAllPoints()
fdTop:SetFrameLevel(fdSpiral:GetFrameLevel() + 2)
local fdNum = fdTop:CreateFontString(nil, "OVERLAY")
fdNum:SetFont(STANDARD_TEXT_FONT, 32, "THICKOUTLINE")
fdNum:SetPoint("CENTER")
local fdLabel = SlotLabel(fdTop, fdBox)
local FlashFD = Flash(fdTop, 0.3, 1, 0.3)

-- combat badge
local badge = CreateFrame("Frame", nil, hud)
badge:SetSize(BADGE_W, HUD_H)
badge:SetPoint("LEFT", fdBox, "RIGHT", BADGE_GAP, 0)
local badgeBg = badge:CreateTexture(nil, "BACKGROUND")
badgeBg:SetAllPoints()
local badgeText = badge:CreateFontString(nil, "OVERLAY")
badgeText:SetFont(STANDARD_TEXT_FONT, 26, "THICKOUTLINE")
local badgeSub = badge:CreateFontString(nil, "OVERLAY")
badgeSub:SetFont(STANDARD_TEXT_FONT, 13, "OUTLINE")
badgeSub:SetPoint("BOTTOM", 0, 5)
local FlashBadge = Flash(badge, 0.3, 1, 0.3)


local function ClearSpiral()
    if fdSpiral.Clear then fdSpiral:Clear() else fdSpiral:SetCooldown(0, 0) end
end

local function HUDWanted()
    local t = T()
    if not t then return false end
    if select(2, UnitClass("player")) ~= "HUNTER" then return false end
    if not ns.IsLocked("tributeHud") then return true end   -- show while positioning
    return t.hud ~= false and SetupGate()
end

local spiralStart, wasReady, wasCombat
local function PaintHUD()
    if not HUDWanted() then
        if hud:IsShown() then hud:Hide() end
        wasReady, wasCombat = nil, nil
        return
    end
    hud:Show()

    -- active aspect / tracking: spell = on, false = none, nil = unknown (hidden, nothing seen yet)
    local a = ns.ActiveAspect and ns.ActiveAspect()
    local aIcon = a and ns.SpellIcon(a)
    if a and not aIcon then a = nil end
    PaintStatus(asp, aIcon or a, a and (ns.SpellName(a) or ""):gsub("^Aspect of the ", ""):upper(),
        1, 0.82, 0.1, "NO ASPECT")
    local t, tIcon = nil, nil
    if ns.ActiveTracking then t, tIcon = ns.ActiveTracking() end
    if t and not tIcon then t = nil end
    PaintStatus(trk, tIcon or t, t and (ns.SpellName(t) or ""):gsub("^Track ", ""):gsub("^Find ", ""):upper(),
        0.35, 0.75, 1, "NO TRACKING")

    -- Feign Death
    local start, duration = FDCooldown()
    local left = FDCooldownLeft()
    if left == nil then                       -- hidden by the client, no cast of yours seen yet
        if spiralStart then ClearSpiral() spiralStart = nil end
        fdTex:SetDesaturated(false) fdTex:SetVertexColor(0.6, 0.6, 0.6)
        fdBorder:SetColorTexture(0.5, 0.5, 0.5, 0.9)
        fdNum:SetText("?") fdNum:SetTextColor(1, 1, 1)
        fdLabel:SetText("FD unknown") fdLabel:SetTextColor(0.7, 0.7, 0.7)
    elseif left > 0 then
        if start ~= spiralStart then spiralStart = start fdSpiral:SetCooldown(start, duration) end
        fdTex:SetDesaturated(true) fdTex:SetVertexColor(1, 1, 1)
        fdBorder:SetColorTexture(1, 0.45, 0.05, 0.95)
        fdNum:SetText(math.ceil(left)) fdNum:SetTextColor(1, 0.7, 0.2)
        fdLabel:SetText("FD COOLDOWN") fdLabel:SetTextColor(1, 0.55, 0.1)
    else
        if spiralStart then ClearSpiral() spiralStart = nil end
        fdTex:SetDesaturated(false) fdTex:SetVertexColor(1, 1, 1)
        fdBorder:SetColorTexture(0.2, 1, 0.2, 0.95)
        fdNum:SetText("")
        fdLabel:SetText("FD READY") fdLabel:SetTextColor(0.3, 1, 0.3)
    end
    local ready = left == 0
    if ready and wasReady == false then FlashFD() end
    wasReady = ready

    -- combat (the same flag your nameplate shows)
    local combat = Plain(Try(UnitAffectingCombat, "player"))
    if combat == nil then combat = InCombatLockdown() end
    combat = combat and true or false
    local feign = Plain(Try(UnitIsFeignDeath, "player")) == true
    if combat then
        badgeBg:SetColorTexture(0.65, 0.05, 0.05, 0.8)
        badgeText:SetText("IN COMBAT") badgeText:SetTextColor(1, 0.9, 0.9)
    else
        badgeBg:SetColorTexture(0.05, 0.5, 0.05, 0.8)
        badgeText:SetText("OUT OF COMBAT") badgeText:SetTextColor(0.9, 1, 0.9)
    end
    badgeText:ClearAllPoints()
    if feign then
        badgeSub:SetText(combat and "feigned - waiting for the drop" or "feigned")
        badgeSub:Show()
        badgeText:SetPoint("CENTER", 0, 7)
    else
        badgeSub:Hide()
        badgeText:SetPoint("CENTER")
    end
    if wasCombat and not combat then FlashBadge() end
    wasCombat = combat
end

table.insert(ns.layoutHooks, function()
    if not T() then return end
    local unlocked = not ns.IsLocked("tributeHud")
    hud:EnableMouse(unlocked) hud:EnableMouseWheel(unlocked)
    ns.ShowMoverLook(hud, unlocked)
    PaintHUD()
end)

---------------------------------------------------------------------------- mana
-- Mana % for the drink threshold, or nil when the client hides it. Recording 8: UnitPower
-- read as secret all through Dire Maul, even out of combat, so every source is tried and
-- the max is remembered from wherever it was last readable. Unknown mana = drink (safe side).
local function ManaPct()
    local t = T() or {}
    local cur = Plain(Try(UnitPower, "player", 0))
    local max = Plain(Try(UnitPowerMax, "player", 0))
    if type(max) == "number" and max > 0 then t.manaMax = max else max = t.manaMax end
    if type(cur) == "number" and type(max) == "number" and max > 0 then
        return math.min(100, cur / max * 100), "UnitPower"
    end
    local p = Plain(Try(UnitPowerPercent, "player", 0))
    if type(p) == "number" then return (p <= 1 and p * 100 or p), "UnitPowerPercent" end
    return nil
end
-- Threshold retired (recording 9): current mana is secret all through Dire Maul, so a
-- saved threshold could only ever fall back to "drink". Always 100 now; modifier+key skips the
-- drink by hand. ManaPct stays for the debug snapshot.
local function DrinkBelow()
    return 100
end
-- Should a drop's press drink? true/false, plus the mana % (nil = hidden) and its source.
local function WantDrink()
    local below = DrinkBelow()
    if below >= 100 then return true, nil, "always" end
    local pct, src = ManaPct()
    if pct == nil then return true, nil, "mana hidden" end
    return pct < below, pct, src
end

---------------------------------------------------------------------------- key states
-- Spammable: from Feign Death on you can mash the key. Boss safety beats drinking.
--   wait     : in combat, waiting for the drop: nothing (a pet sent now keeps you in combat
--              and the drop never comes). Counts presses since your FD macro's
--              "/click HHTributeFD"; after N presses with no drop it goes to "fallback".
--   fallback : no drop came: every press = try the drink (fails harmlessly in combat) +
--              pet attacks focus, so the pet isn't left passive long enough to reset them.
--   drink    : armed the instant combat REALLY drops: one press = drink (if mana is under
--              the threshold) + pet attacks focus, then "sent"
--   sent     : after that press: pet attacks focus again (never a second drink)
-- Switches in combat happen in secure snippets (the key's own wrap and HHTributeFD);
-- everything else out of combat. Combat starting (PLAYER_REGEN_DISABLED) puts it to "wait".
local function FallbackPresses()
    local t = T()
    local v = t and tonumber(t.fallbackPresses)
    return (v and v >= 1) and math.floor(v) or 14
end
-- Rebuild the macro texts the secure snippets switch between (out of combat only).
local lastWant
local function RefreshTexts(why)
    if InCombatLockdown() then return false end
    local want, pct, src = WantDrink()
    local drinkLine = want and ("/use " .. DrinkName() .. "\n") or ""
    key:SetAttribute("drinktext", drinkLine .. SENT_TEXT)
    key:SetAttribute("fallbacktext", drinkLine .. SENT_TEXT)
    key:SetAttribute("senttext", SENT_TEXT)
    key:SetAttribute("waittext", WAIT_TEXT)
    key:SetAttribute("hhdrinks", want)
    key:SetAttribute("hhlimit", FallbackPresses())
    local s = tostring(want) .. tostring(src)
    if s ~= lastWant then
        lastWant = s
        Log("drink-decision", { drink = want, mana = pct and math.floor(pct + 0.5), source = src,
            below = DrinkBelow(), why = why })
    end
    return true
end

-- load-time defaults (same moment as the key's other attributes), so the secure snippets
-- always have texts to switch to, even after a /reload mid-fight: drink always
do
    local d = "/use " .. DEFAULT_DRINK .. "\n" .. SENT_TEXT
    key:SetAttribute("drinktext", d)
    key:SetAttribute("fallbacktext", d)
    key:SetAttribute("senttext", SENT_TEXT)
    key:SetAttribute("hhdrinks", true)
    key:SetAttribute("hhlimit", 14)
end
local TEXT_FOR = { drink = "drinktext", sent = "senttext", fallback = "fallbacktext", wait = "waittext" }
local function SetState(state, why, quiet)
    if InCombatLockdown() then
        if not quiet then
            Log("state-fail", { want = state, why = why, reason = "combat lockdown", flags = Flags() })
        end
        return false
    end
    if not TEXT_FOR[state] then state = "wait" end
    RefreshTexts(why)
    key:SetAttribute("macrotext", key:GetAttribute(TEXT_FOR[state]))
    local was = key:GetAttribute("hhstate")
    key:SetAttribute("hhstate", state)
    if was ~= state then Log("state", { from = was, to = state, why = why }) end
    return true
end

-- Arming after a drop: set on PLAYER_REGEN_ENABLED and retried every frame until it works
-- (attributes can't change while the client still reports combat lockdown). Cancelled when
-- combat comes back.
local armPending = false
local armSince = 0
local function TryArm(why, retry)
    local t = T()
    if not (t and t.key and SetupGate()) then
        if not retry then Log("arm-skip", { why = why, key = t and t.key, gate = SetupGate() }) end
        armPending = false
        return
    end
    if SetState("drink", why, retry) then
        if armPending then
            Log("armed", { why = why, after = math.floor((GetTime() - armSince) * 1000) .. "ms" })
        end
        armPending = false
    end
end

-- A separate secure header frame owns the wrap. Pre-body runs BEFORE the macro, so a
-- macrotext set there is what this very press runs. The post-body only runs when the
-- pre-body returns a message (2nd value): "flip" = this press was the drop's armed one,
-- switch to "sent" afterwards. Wrapped in pcall so a failure can't stop the file loading.
local secureFlip = false
local wrapOK, wrapErr = pcall(function()
    local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(key, "OnClick", header, [[
        local st = self:GetAttribute("hhstate")
        if st == "drink" then return nil, "flip" end
        if st == "wait" then
            local n = self:GetAttribute("hhcount")
            if n then
                n = n + 1
                self:SetAttribute("hhcount", n)
                if n >= (self:GetAttribute("hhlimit") or 14) then
                    self:SetAttribute("hhstate", "fallback")
                    self:SetAttribute("macrotext", self:GetAttribute("fallbacktext"))
                end
            end
        end
    ]], [[
        if message == "flip" then
            self:SetAttribute("macrotext", self:GetAttribute("senttext"))
            self:SetAttribute("hhstate", "sent")
        end
    ]])
end)
secureFlip = wrapOK

-- HHTributeFD: add "/click HHTributeFD" to your FD macro. It restarts the press count (and
-- puts the key back to "wait" unless it's armed), so the fallback measures presses since
-- THIS Feign Death. Without it the fallback never triggers. Registered for down and up:
-- /click may send either, and resetting twice is harmless.
local fdReset = CreateFrame("Button", "HHTributeFD", UIParent, "SecureHandlerClickTemplate")
fdReset:RegisterForClicks("AnyDown", "AnyUp")
local refOK, refErr = pcall(SecureHandlerSetFrameRef, fdReset, "key", key)
if not refOK then
    C_Timer.After(5, function() Print("|cffff6060HHTributeFD unavailable|r (" .. tostring(refErr) .. ")") end)
end
fdReset:SetAttribute("_onclick", [[
    local k = self:GetFrameRef("key")
    if k:GetAttribute("hhstate") ~= "drink" then
        k:SetAttribute("hhstate", "wait")
        k:SetAttribute("macrotext", k:GetAttribute("waittext"))
    end
    k:SetAttribute("hhcount", 0)
]])
local fdClickAt
fdReset:HookScript("OnClick", function()
    fdClickAt = GetTime()
    Log("fd-click", { state = key:GetAttribute("hhstate") })
end)
if not wrapOK then
    C_Timer.After(5, function()
        Print("|cffff6060drink key: in-combat switch unavailable|r (" .. tostring(wrapErr)
            .. "). Using the out-of-combat switch instead.")
    end)
end

-- Drink retry (recording 11): 3 of 11 armed presses ran the right macro but the server
-- swallowed the drink (no cast, no FAILED, no error). If no drink lands DRINK_RETRY_AFTER
-- after the armed press and you're still out of combat, re-arm once: the next press drinks.
local keyTestUntil = 0     -- /hh keytest: echo key presses to chat for 20s
local DRINK_RETRY_AFTER = 0.5
local drinkTryAt, drinkRetried = nil, false
local function IsDrinkSpell(spellID)
    if not spellID then return false end
    local ok, _, id = pcall(C_Item and C_Item.GetItemSpell or GetItemSpell, DrinkName())
    if ok and Plain(id) == spellID then return true end
    local name = C_Spell and C_Spell.GetSpellName and Plain(Try(C_Spell.GetSpellName, spellID))
        or Plain(Try(GetSpellInfo, spellID))
    return name == "Drink"
end

local clickState
local lastDownAt = 0
key:SetScript("PreClick", function(self, button, down)
    clickState = self:GetAttribute("hhstate")
    local f = Flags()
    f.state, f.button, f.down = clickState, button, down
    f.shift, f.ctrl, f.alt = IsShiftKeyDown(), IsControlKeyDown(), IsAltKeyDown()
    f.armPending = armPending
    f.macro = self:GetAttribute("macrotext")
    Log("press", f)
    if GetTime() < keyTestUntil then
        Print(("keytest: drink key clicked (state %s)"):format(tostring(clickState)))
    end
end)
key:SetScript("PostClick", function(self, button, down)
    local after = self:GetAttribute("hhstate")
    Log("press-done", { stateAfter = after, count = self:GetAttribute("hhcount"), button = button })
    -- the release right after a key-down press: nothing happened, keep the press text
    local isRelease = (down == false) and (GetTime() - lastDownAt) < 1.5
    if down then lastDownAt = GetTime() end
    -- fallback when the secure snippet isn't available: flip out of combat only
    if not secureFlip and clickState == "drink" then SetState("sent") end
    local drinks = self:GetAttribute("hhdrinks")
    if clickState == "drink" and drinks and not isRelease then
        drinkTryAt = GetTime()        -- watch for the drink landing (retry below)
    end
    if clickState == "drink" then
        Cue("sent", 6)
        if drinks then
            ShowPress(drinkRetried and "key: DRINK RETRY + PET ATTACK sent"
                or "key: DRINK + PET ATTACK sent", 0.3, 1, 0.3)
        else
            ShowPress("key: PET ATTACK sent (mana above threshold - no drink)", 0.3, 1, 0.3)
        end
    elseif after == "fallback" then
        ShowPress("key: NO DROP - PET ATTACK" .. (drinks and " + trying drink" or ""), 1, 0.55, 0.1)
    elseif clickState == "sent" then
        ShowPress("key: PET ATTACK (already used this drop)", 0.7, 0.7, 0.7)
    elseif not isRelease then
        local n, lim = self:GetAttribute("hhcount"), self:GetAttribute("hhlimit")
        if n and lim then
            ShowPress(("key: waiting for combat to drop (%d/%d)"):format(n, lim), 0.7, 0.7, 0.7)
        else
            ShowPress("key: waiting for combat to drop (no /click HHTributeFD: no fallback)",
                0.7, 0.7, 0.7)
        end
    end
end)

---------------------------------------------------------------------------- binding + events
local ev = CreateFrame("Frame")
local bindPending = false
-- The key only takes over <KEY> while the setup gate holds (hunter, tribute run, in Dire Maul);
-- anywhere else your normal binding for that key works. Not possible in combat: retried
-- at the first moment out of combat.
local clicksOn = nil   -- "down" | "up": which half of a press the key acts on
local function RegisterClicks()
    if InCombatLockdown() then return end
    local kd = GetCVarBool("ActionButtonUseKeyDown") and true or false
    key:RegisterForClicks(kd and "AnyDown" or "AnyUp")
    local now = kd and "down" or "up"
    if now ~= clicksOn then clicksOn = now Log("clicks", { on = now }) end
end

-- { combo, button name } pairs: just the key itself now (no modifier combos)
local function KeyCombos(k)
    return { { k, "LeftButton" } }
end
local function ExpectedAction(b) return "CLICK HHTributeKey:" .. b end
-- what the client says each combo runs right now (override bindings included), and
-- whether that is the right button
local function BindCheck()
    local t = T()
    if not (t and t.key) then return nil end
    local out = {}
    for _, cb in ipairs(KeyCombos(t.key)) do
        local a = Plain(Try(GetBindingAction, cb[1], true)) or "(none)"
        out[cb[1]] = { action = a, ok = (a == ExpectedAction(cb[2])) }
    end
    return out
end

-- No keyboard-capturing frame: the old key sniffer (a keyboard frame passing keys on) was
-- removed after movement keys stopped working; presses are still logged by PreClick.

local bindWarned
local function BindKeys()
    if InCombatLockdown() then bindPending = true return end
    bindPending = false
    ClearOverrideBindings(ev)
    local t = T()
    local k = t and t.key
    if not k or not SetupGate() then
        SetState("wait", "unbound")
        Log("bind", { key = k, gate = SetupGate(), bound = false })
        return
    end
    for _, cb in ipairs(KeyCombos(k)) do SetOverrideBindingClick(ev, true, cb[1], "HHTributeKey", cb[2]) end
    -- read back: every combo must now click the key with its button
    local check, bad = BindCheck(), nil
    for c, r in pairs(check or {}) do
        if not r.ok then bad = (bad and bad .. ", " or "") .. c .. " -> " .. tostring(r.action) end
    end
    Log("bind", { key = k, gate = true, bound = true, check = check,
        bad = bad })
    if bad and bad ~= bindWarned then
        bindWarned = bad
        Print("|cffff6060drink key binding not taking:|r " .. bad)
    end
end

for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
    "PLAYER_ENTERING_WORLD", "ENCOUNTER_START", "ENCOUNTER_END", "UNIT_PET",
    "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA", "CVAR_UPDATE" }) do ev:RegisterEvent(e) end
ev:RegisterUnitEvent("UNIT_COMBAT", "focus")  -- the spirit taking the pet's hit
local castWatch = CreateFrame("Frame")          -- your own FD casts, for the cooldown line
castWatch:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castWatch:SetScript("OnEvent", function(_, _, _, _, spellID)
    spellID = Plain(spellID)
    if spellID == FEIGN_DEATH then
        fdCastAt = GetTime()
        if fdCastAt - resistMsgAt < 0.3 then   -- "Resisted" arrived just before the cast
            MarkResist("message") PaintSafety()
        end
    elseif drinkTryAt and IsDrinkSpell(spellID) then
        Log("drink-landed", { after = math.floor((GetTime() - drinkTryAt) * 1000) .. "ms",
            retried = drinkRetried })
        drinkTryAt = nil
    end
end)
-- The "Resisted" error comes in the same frame as the FD cast (recording 15: 213.98s,
-- 0.5s before the old feign check caught it). Either order is handled.
castWatch:RegisterEvent("UI_ERROR_MESSAGE")
local castOnEvent = castWatch:GetScript("OnEvent")
castWatch:SetScript("OnEvent", function(self, event, ...)
    if event ~= "UI_ERROR_MESSAGE" then return castOnEvent(self, event, ...) end
    local _, msg = ...
    msg = Plain(msg)
    if msg ~= "Resisted" and msg ~= RESIST then return end
    resistMsgAt = GetTime()
    if fdCastAt and resistMsgAt - fdCastAt < 0.3 then
        MarkResist("message") PaintSafety()
    end
end)
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then RegisterClicks() return end
    if event == "CVAR_UPDATE" then
        if arg1 == "ActionButtonUseKeyDown" or arg1 == "ACTION_BUTTON_USE_KEY_DOWN" then RegisterClicks() end
        return
    end
    if not T() then return end
    if event == "PLAYER_REGEN_ENABLED" then
        -- your own combat dropped: arm the key (it's only bound on a tribute run in Dire
        -- Maul). No King / feign check: being out of combat is all the drink needs.
        Log("regen-enabled", Flags())
        armPending, armSince = true, GetTime()
        drinkTryAt, drinkRetried = nil, false   -- new drop: one retry available again
        TryArm("combat dropped")
        Cue("drink")                   -- the big text still only shows at the King
        if bindPending then BindKeys() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        Log("regen-disabled", { armPending = armPending, state = key:GetAttribute("hhstate") })
        armPending = false
        if drinkTryAt then
            Log("drink-lost", { after = math.floor((GetTime() - drinkTryAt) * 1000) .. "ms",
                retried = drinkRetried })
            drinkTryAt = nil
        end
        -- disarm: a press while in combat would fail the drink AND send the pet, which keeps
        -- you in combat through the next FD (recording 2026-12-12, FD at 99.1s). This event
        -- fires just before combat lockdown, so the attribute change is still allowed.
        SetState("wait", "combat started")
        if cueState == "drink" then Cue(nil) end   -- combat came back before the drink
    elseif event == "ENCOUNTER_START" then
        if arg1 == KING_ENCOUNTER then inEncounter = true; T().inKing = true end
    elseif event == "ENCOUNTER_END" then
        if arg1 == KING_ENCOUNTER then
            inEncounter = false; T().inKing = nil
            Cue(nil)
        end
    elseif event == "UNIT_PET" then
        PaintSafety()
    elseif event == "UNIT_COMBAT" then
        -- the focused spirit got hit (or dodged/parried): the pet's attack landed
        -- (no recall cue: a passive pet lets the bosses despawn on the next FD; keep it attacking)
        if cueState == "sent" and (arg2 == "WOUND" or arg2 == "DODGE" or arg2 == "PARRY"
            or arg2 == "MISS" or arg2 == "BLOCK") then
            Cue(nil)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- a /reload mid-fight misses ENCOUNTER_START: ask the client, and use the saved
        -- flag to know the running encounter is the King's
        inEncounter = (Plain(Try(IsEncounterInProgress)) == true and T().inKing == true)
        if not inEncounter then T().inKing = nil end
        RegisterClicks()
        BindKeys()
        -- the key drinks by name: say so when you carry none of it (wrong name, or ran out)
        if T().key and SetupGate() then
            local n = Plain(Try(C_Item and C_Item.GetItemCount or GetItemCount, DrinkName())) or 0
            if n == 0 then
                C_Timer.After(3, function()
                    Print("|cffff6060drink key: you carry no \"" .. DrinkName() .. "\"|r - the key won't drink."
                        .. " Set it with /hh drink <item name> (or /hh drink reset).")
                end)
            end
        end
        -- out of combat after a /reload or zoning in: ready to drink on the first press
        if not UnitAffectingCombat("player") then TryArm("reload/zone in") end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "ZONE_CHANGED_NEW_AREA" then
        BindKeys()
    end
end)

local tick = 0
local refreshIn
local lastFlags, lastSafe = "", nil
ev:SetScript("OnUpdate", function(_, dt)
    -- every frame: finish a pending arm the moment lockdown clears
    if armPending then
        if Plain(Try(UnitAffectingCombat, "player")) == true and GetTime() - armSince > 3 then
            Log("arm-gave-up", Flags())   -- 3s after the drop and you're in combat again
            armPending = false
        else
            TryArm("combat dropped (retry)", true)
        end
    end
    -- every frame: the armed press's drink never landed and you're still out of combat
    if drinkTryAt and GetTime() - drinkTryAt > DRINK_RETRY_AFTER then
        local waited = math.floor((GetTime() - drinkTryAt) * 1000) .. "ms"
        drinkTryAt = nil
        if not drinkRetried and key:GetAttribute("hhstate") == "sent" and not InCombatLockdown()
            and Plain(Try(UnitAffectingCombat, "player")) ~= true then
            drinkRetried = true
            if SetState("drink", "drink retry (no drink after " .. waited .. ")") then
                Log("drink-retry", { waited = waited })
                Cue("drink")
            end
        else
            Log("drink-no-retry", { waited = waited, retried = drinkRetried,
                state = key:GetAttribute("hhstate") })
        end
    end
    -- every frame for 0.4s after an FD: did you go feigned at all (resist vs. broke early)
    if fdCastAt and feignSeenFor ~= fdCastAt and GetTime() - fdCastAt < 0.4
        and Plain(Try(UnitIsFeignDeath, "player")) == true then
        feignSeenFor = fdCastAt
    end
    -- every frame while logging: your combat flags flipping, frame-exact
    if logger then
        local f = Flags()
        local s = tostring(f.lockdown) .. tostring(f.unitCombat) .. tostring(f.feign) .. tostring(f.petCombat)
        if s ~= lastFlags then lastFlags = s Log("flags", f) end
    end
    tick = tick + dt
    if tick < 0.1 then return end
    tick = 0
    if not T() then return end
    -- out of combat, once a second: keep the drink/no-drink macro texts current with mana
    refreshIn = (refreshIn or 0) - 0.1
    if refreshIn <= 0 and not InCombatLockdown() then
        refreshIn = 1
        SetState(key:GetAttribute("hhstate"), "refresh", true)
    end
    if SetupGate() then ScanKing() end
    PaintSafety()
    PaintHUD()
    if logger then
        local txt = safe:IsShown() and safe:GetText() or "(hidden)"
        if txt ~= lastSafe then lastSafe = txt Log("safety", { text = txt }) end
    end
    if cueState and cueUntil > 0 and GetTime() > cueUntil then Cue(nil) end
    if press:IsShown() and GetTime() > pressUntil then press:Hide() end
end)

---------------------------------------------------------------------------- API
-- Used by the options panel and /hh drink (also read by the HunterHelperDump debug addon).
local API = {
    IsEnabled = function() local t = T() return t and t.enabled and true or false end,
    SetEnabled = function(on)
        local t = T()
        if not t then return false end
        t.enabled = on and true or false
        if not on then Cue(nil) end
        BindKeys()   -- in combat this waits for the next moment out of combat
        return true
    end,
    GetKey = function() local t = T() return t and t.key end,
    -- k = "C", "SHIFT-5", ... or nil to clear. Bindings can't change in combat.
    SetKey = function(k)
        if InCombatLockdown() then return false, "can't change the drink key in combat" end
        local t = T()
        if not t then return false, "settings not loaded yet" end
        t.key = (k and k ~= "") and k:upper() or nil
        Cue(nil)
        SetState("wait")
        BindKeys()
        if not UnitAffectingCombat("player") then TryArm("key set") end
        return true
    end,
    GetDrink = DrinkName,
    -- Only an item you carry (or the client knows by that name) is accepted: "/hh drink c"
    -- (meant as "key C") once saved "c" and the key ran "/use c" (2026-12-13, Harry).
    -- "reset" goes back to the default. Returns ok, error text.
    SetDrink = function(name)
        local t = T()
        if not t then return false, "settings not loaded yet" end
        name = name and name:match("^%s*(.-)%s*$") or ""
        if name == "" or name:lower() == "reset" then
            t.drink = nil
        else
            local count = Plain(Try(C_Item and C_Item.GetItemCount or GetItemCount, name)) or 0
            local known = Plain(Try(C_Item and C_Item.GetItemInfo or GetItemInfo, name))
            if count == 0 and not known then
                return false, "no item called \"" .. name .. "\" in your bags"
            end
            t.drink = name
        end
        RefreshTexts("drink changed")
        if key:GetAttribute("hhstate") ~= "wait" then SetState(key:GetAttribute("hhstate"), "drink changed", true) end
        return true
    end,
    State = function()       -- "drink" | "wait", or nil when no key is set
        local t = T()
        if not (t and t.key) then return nil end
        return key:GetAttribute("hhstate")
    end,
    IsActiveHere = function() return SetupGate() end,
    -- run tracker (TributeRuns.lua): its saved state, and the per-instance tribute choice
    Store = RunStore,
    AddListener = function(fn) listeners[#listeners + 1] = fn end,
    PlayerKingThreat = function() return PlayerKingThreat() end,   -- 0-3, nil = off his table
    PetBossTables = function() return PetBossTables() end,         -- onKing, onCho
    PetAttacking = function() return PetAttacking() end,
    IsTributeRun = IsTributeRun,
    GetTributeRunChoice = TributeRunChoice,     -- true / false, nil = unanswered (auto)
    SetTributeRun = function(v)                 -- true / false / nil (back to auto)
        local s = RunStore()
        if not s then return false end
        if v == nil then s.tributeRun = nil else s.tributeRun = v and true or false end
        if not IsTributeRun() then Cue(nil) end
        BindKeys()   -- in combat this waits for the next moment out of combat
        if IsTributeRun() and not UnitAffectingCombat("player") then TryArm("tribute run on") end
        return true
    end,
    -- drink only below this mana % (100 = always); takes effect out of combat within 1s
    GetDrinkBelow = DrinkBelow,
    SetDrinkBelow = function(v)
        local t = T()
        if not t then return false end
        t.drinkBelow = math.max(0, math.min(100, math.floor(tonumber(v) or 100)))
        RefreshTexts("option changed")
        return true
    end,
    -- /hh keytest: print what each combo is bound to, then echo presses for 20s
    KeyTest = function()
        local t = T()
        if not (t and t.key) then Print("keytest: no drink key set") return end
        if not SetupGate() then
            Print("keytest: the drink key only takes over " .. t.key .. " on a tribute run in Dire Maul (run panel: Tribute run? Yes)")
            return
        end
        if not InCombatLockdown() then BindKeys() end
        for c, r in pairs(BindCheck() or {}) do
            Print("keytest: " .. c .. " -> " .. tostring(r.action)
                .. (r.ok and " |cff40ff40ok|r" or " |cffff6060wrong|r"))
        end
        Print("keytest: press your key for 20s (out of combat it drinks).")
        keyTestUntil = GetTime() + 20
    end,
    GetFallbackPresses = FallbackPresses,
    SetFallbackPresses = function(v)
        local t = T()
        if not t then return false end
        t.fallbackPresses = math.max(1, math.floor(tonumber(v) or 14))
        RefreshTexts("option changed")
        return true
    end,
    -- mana % and where it came from, or nil (hidden by the client right now)
    Mana = ManaPct,
    -- debug: fn(kind, fields) receives the drink key's internals while set (nil = off)
    SetLogger = function(fn)
        logger = fn
        lastFlags, lastSafe, lastCD = "", nil, nil
    end,
    -- debug: one-shot picture of the key, for the start of a recording
    Snapshot = function()
        local t = T() or {}
        local k = t.key
        return {
            enabled = t.enabled, key = k, drink = DrinkName(), setupGate = SetupGate(),
            atKing = AtKing(), inEncounter = inEncounter,
            state = key:GetAttribute("hhstate"), macro = key:GetAttribute("macrotext"),
            secureFlip = secureFlip, wrapErr = wrapErr and tostring(wrapErr) or nil,
            bindPending = bindPending, armPending = armPending,
            boundTo = k and Plain(Try(GetBindingAction, k, true)) or nil,
            keyDownCVar = Plain(Try(GetCVar, "ActionButtonUseKeyDown")), clicksOn = clicksOn,
            drinkCount = Plain(Try(GetItemCount, DrinkName())),
            fdCooldownLeft = FDCooldownLeft(),
            drinkBelow = DrinkBelow(), fallbackPresses = FallbackPresses(),
            binds = BindCheck(),
            hhcount = key:GetAttribute("hhcount"), hhdrinks = key:GetAttribute("hhdrinks"),
            mana = (function() local p, s = ManaPct() return { pct = p, source = s,
                curSecret = IsSecret(Try(UnitPower, "player", 0)),
                maxSecret = IsSecret(Try(UnitPowerMax, "player", 0)),
                pctSecret = IsSecret(Try(UnitPowerPercent, "player", 0)),
                cachedMax = t.manaMax } end)(),
            flags = Flags(),
        }
    end,
}
ns.Tribute = API
HunterHelperTribute = API
