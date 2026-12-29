-- Hunter Helper: instance counter (hourly dungeon limit) and reset button.
--
-- The game lets the account into 5 new dungeon copies an hour. This panel lists each copy
-- entered lately, the time spent inside it, and when it stops counting:
--   Instances 3/5                 [Reset]
--   Dire Maul      24:10   frees 41m
-- Works for every class (the limit is per account), so the list is saved account-wide in
-- HunterHelperAccountDB, 24 hours back.
--
-- Rules (the approach follows ForeverSimpleInstanceTracker by Adrian, MIT licence):
--   * a copy's hour starts when you leave it; going back in and out moves that later
--   * only dungeons count; raids are listed but not counted
--   * going back into the same map is the same copy, unless the instances were reset, your
--     group (leader) changed, or it stood empty for 30 minutes
--   * creature GUIDs carry the copy's id: when one is readable it overrules that guess
--   * when it can't tell, it's a new copy: counting one too many only costs a wait
--   * when the game itself refuses you ("too many instances"), it shows as full

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

local LIMIT, HOUR = 5, 3600
local EMPTY_RESET = 30 * 60
local KEEP = 24 * 3600

local db              -- HunterHelperAccountDB
local me              -- this character's key
local current         -- the entry you're inside now
local resumed = false -- the entry left open by the last session was dealt with
local loginMode       -- "reload" | "login": how this session started
local uidSeen = false -- copy id already read on this visit
local groupSig        -- last readable group signature
local Paint           -- forward

local function Now() return GetServerTime() end
local function Opt() local d = ns.DB and ns.DB() return d and d.instances end

---------------------------------------------------------------------------- entries
-- { char, name, map, kind = "party" | "raid", group,
--   inAt = time you went in (nil when outside), leave = last time you came out,
--   seen = logout time while inside, seconds = finished time inside, visits,
--   uid = copy id from GUIDs, reset = true when going back in means a new copy }

local function LastSeen(e)
    return math.max(e.leave or 0, e.seen or 0, e.inAt or 0)
end

local function Prune(now)
    for i = #db.entries, 1, -1 do
        local e = db.entries[i]
        local last = type(e) == "table" and e.char and e.name and LastSeen(e)
        if not last or (e ~= current and (last < now - KEEP or last > now + KEEP)) then
            table.remove(db.entries, i)
        end
    end
end

local function InsideSeconds(e, now)
    local s = e.seconds or 0
    if e.inAt then s = s + math.max(0, (e == current and now or e.seen or e.inAt) - e.inAt) end
    return s
end

local function Close(e, at)
    at = math.max(at, e.inAt)
    e.seconds = (e.seconds or 0) + (at - e.inAt)
    e.leave = math.max(at, e.leave or 0)
    e.inAt, e.seen = nil, nil
    if current == e then current = nil end
end

local function NewEntry(info, at)
    local e = { char = me, name = info.name, map = info.map, kind = info.kind, group = info.group,
        inAt = at, seconds = 0, visits = 1 }
    db.entries[#db.entries + 1] = e
    if e.kind == "party" then db.refusedAt = nil end   -- the game let us into a new one
    return e
end

-- The whole hourly picture: rows still counting (or recent raids), used, left, nextAt.
local function State(now)
    local rows, used, times = {}, 0, {}
    for _, e in ipairs(db.entries) do
        local inside = e == current
        local freeAt = not inside and LastSeen(e) + HOUR or nil
        if inside or freeAt > now then
            rows[#rows + 1] = { e = e, inside = inside, freeAt = freeAt }
            if e.kind == "party" then
                used = used + 1
                if freeAt then times[#times + 1] = freeAt end
            end
        end
    end
    -- frees first at the top, the one you're in last
    table.sort(rows, function(a, b) return (a.freeAt or math.huge) < (b.freeAt or math.huge) end)
    table.sort(times)
    local st = { rows = rows, used = used, left = math.max(0, LIMIT - used) }
    if st.left == 0 then
        st.nextAt = times[used - LIMIT + 1]
    elseif db.refusedAt and now < db.refusedAt + HOUR then
        st.refused, st.left, st.nextAt = true, 0, db.refusedAt + HOUR
    end
    return st
end

---------------------------------------------------------------------------- where am I
-- returns info | nil, and true when the zone couldn't be read
local function CurrentInstance()
    local ok, name, kind, _, _, _, _, _, map = pcall(GetInstanceInfo)
    if not ok then return nil, true end
    name, kind, map = Plain(name), Plain(kind), Plain(map)
    if type(kind) ~= "string" then return nil, true end
    if kind ~= "party" and kind ~= "raid" then return nil end
    if type(map) ~= "number" then return nil, true end
    return { name = type(name) == "string" and name or ("Instance " .. map), kind = kind, map = map }
end

-- An instance copy belongs to the group's leader: "solo", "lead:<name>", nil = can't tell.
local function GroupSignature()
    if not Plain(Try(IsInGroup)) then return "solo" end
    if Plain(Try(UnitIsGroupLeader, "player")) then return "lead:" .. me end
    local raid = Plain(Try(IsInRaid))
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        if Plain(Try(UnitIsGroupLeader, unit)) then
            local name = Plain(Try(UnitName, unit))
            return name and ("lead:" .. name) or nil
        end
    end
    return nil
end

local function SameCopy(e, info, now)
    if not e or e.reset then return false end
    if e.kind == "party" and now - LastSeen(e) >= EMPTY_RESET then return false end
    return info.group ~= nil and info.group == e.group
end

local function Arrive(info, now)
    info.group = GroupSignature() or groupSig
    uidSeen = false
    local prev                     -- the last copy of this map
    for _, e in ipairs(db.entries) do
        if e.char == me and e.map == info.map and (not prev or LastSeen(e) >= LastSeen(prev)) then prev = e end
    end
    if SameCopy(prev, info, now) then
        prev.inAt = now
        prev.visits = (prev.visits or 1) + 1
        current = prev
    else
        current = NewEntry(info, now)
    end
end

-- The entry a logout or /reload left open.
local function Resume(info, now)
    resumed = true
    local reload = loginMode == "reload"
    for _, e in ipairs(db.entries) do
        if e.char == me and e.inAt then
            local since = e.seen or e.inAt
            if info and info.map == e.map and not current and (reload or now - since < EMPTY_RESET) then
                if not reload then     -- time logged out isn't time inside
                    e.seconds = (e.seconds or 0) + math.max(0, since - e.inAt)
                    e.inAt = now
                end
                e.seen = nil
                current = e
            else
                Close(e, since)
                -- logged out inside, came back outside: that copy is gone
                if not info and not reload and e.kind == "party" then e.reset = true end
            end
        end
    end
end

local function Evaluate()
    if not me then return end
    local info, unreadable = CurrentInstance()
    if unreadable then return end
    local now = Now()
    if not resumed then Resume(info, now) end
    if current and not (info and info.map == current.map) then Close(current, now) end
    if info and not current then Arrive(info, now) end
    Prune(now)
    Paint()
end

---------------------------------------------------------------------------- copy id
-- "Creature-0-<server>-<map>-<copy>-<npc>-<spawn>"
local function CheckUnit(unit)
    local e = current
    if uidSeen or not e then return end
    local guid = Plain(Try(UnitGUID, unit))
    if type(guid) ~= "string" then return end
    local kind, _, _, map, uid = strsplit("-", guid)
    if (kind ~= "Creature" and kind ~= "Vehicle") or tonumber(map) ~= e.map or not uid or uid == "" then return end
    uidSeen = true
    if e.uid == uid then return end
    local match
    for _, o in ipairs(db.entries) do
        if o ~= e and o.char == me and o.map == e.map and o.uid == uid then match = o end
    end
    -- this visit isn't the copy we took it for: give the visit an entry of its own
    if e.uid or (match and e.visits > 1) then
        local at = e.inAt
        e.inAt, e.visits = nil, math.max(1, e.visits - 1)
        e.leave = e.leave or at
        e = NewEntry(e, at)
    end
    if match then                  -- back in a copy we know: fold this visit into it
        match.inAt, match.leave = e.inAt, math.max(match.leave or 0, e.leave or 0)
        match.seconds = (match.seconds or 0) + (e.seconds or 0)
        match.visits = (match.visits or 1) + 1
        match.group, match.reset = e.group, nil
        for i, o in ipairs(db.entries) do if o == e then table.remove(db.entries, i) break end end
        e = match
    end
    e.uid = uid
    current = e
    Paint()
end

---------------------------------------------------------------------------- resets and refusals
-- "Cannot reset %s." -> "Cannot reset (.+)%."
local function ToPattern(text)
    if type(text) ~= "string" or text == "" then return nil end
    text = text:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
    text = text:gsub("%%%%%d*%%?%$?s", "(.+)"):gsub("%%%%%d*%%?%$?d", "%%d+")
    return text
end
local RESET_OK = ToPattern(INSTANCE_RESET_SUCCESS or "%s has been reset.")
local RESET_FAILED = {}
for _, k in ipairs({ "INSTANCE_RESET_FAILED", "INSTANCE_RESET_FAILED_OFFLINE", "INSTANCE_RESET_FAILED_ZONING" }) do
    RESET_FAILED[#RESET_FAILED + 1] = ToPattern(_G[k])
end
local REFUSED = ToPattern(TRANSFER_ABORT_TOO_MANY_INSTANCES)

-- name nil = all of them; on = false takes a failed reset back
local function MarkReset(name, on)
    for _, e in ipairs(db.entries) do
        if e.char == me and e ~= current and (not name or e.name == name) then e.reset = on or nil end
    end
end

local function OnText(text)
    text = Plain(text)
    if type(text) ~= "string" or not me then return end
    for _, p in ipairs(RESET_FAILED) do
        local name = text:match("^" .. p .. "$")
        if name then MarkReset(name, false) return end
    end
    local name = text:match("^" .. RESET_OK .. "$")
    if name then MarkReset(name, true) return end
    if REFUSED and text:find(REFUSED) then
        db.refusedAt = Now()
        Paint()
    end
end

-- nil = can reset, else why not
local function ResetBlocked()
    if type(ResetInstances) ~= "function" then return "This client has no instance reset." end
    if Plain(Try(IsInInstance)) then return "Leave the instance first." end
    if Plain(Try(IsInGroup)) and not Plain(Try(UnitIsGroupLeader, "player")) then
        return "Only the group leader can reset instances."
    end
end

-- The game reports each instance itself ("Dire Maul has been reset.").
local function Reset()
    local why = ResetBlocked()
    if why then ns.Print(why) return end
    ns.Print("Resetting instances.")
    ResetInstances()
end

---------------------------------------------------------------------------- panel
-- The movable element is the header; the list hangs below it, so it only grows downwards.
local W, HEAD, ROW, MAX_ROWS = 250, 26, 15, 10
local panel = CreateFrame("Frame", "HunterHelperInstances", UIParent)
panel:SetSize(W, HEAD)
panel:SetFrameStrata("MEDIUM")
panel:Hide()
ns.MakeElement("instances", panel, function(f) f:SetPoint("LEFT", UIParent, "LEFT", 30, -80) end)
ns.MakeHandle(panel, "instances")
ns.AddMoverLook(panel, "Instance counter")

local bg = panel:CreateTexture(nil, "BACKGROUND")
bg:SetPoint("TOPLEFT")
bg:SetPoint("TOPRIGHT")
bg:SetColorTexture(0, 0, 0, 0.55)

local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", 8, 0)

local resetBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
resetBtn:SetSize(60, 20)
resetBtn:SetPoint("RIGHT", -4, 0)
resetBtn:SetText("Reset")
resetBtn:SetScript("OnClick", Reset)
if resetBtn.SetMotionScriptsWhileDisabled then resetBtn:SetMotionScriptsWhileDisabled(true) end
resetBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Reset all instances")
    GameTooltip:AddLine(ResetBlocked() or "One click, no confirmation. A reset doesn't free a place in the "
        .. "hourly limit: the next copy you enter counts as a new one.", 1, 1, 1, true)
    GameTooltip:Show()
end)
resetBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

local rows = {}
local function Cell(justify, x, width, y)
    local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetSize(width, ROW)
    fs:SetJustifyH(justify)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end
for i = 1, MAX_ROWS do
    local y = -HEAD - (i - 1) * ROW
    rows[i] = { name = Cell("LEFT", 8, 116, y), time = Cell("RIGHT", 126, 48, y), free = Cell("RIGHT", 176, 66, y) }
end
local note = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
note:SetWidth(W - 16)
note:SetJustifyH("LEFT")

local function Clock(sec)
    sec = math.max(0, math.floor(sec))
    if sec >= 3600 then
        return ("%d:%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
    end
    return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
end

Paint = function()
    local o = Opt()
    if not (o and db and me and (o.enabled or not ns.IsLocked("instances"))) then panel:Hide() return end
    panel:Show()
    local now = Now()
    local st = State(now)
    local color = st.left == 0 and "ffff4040" or st.left == 1 and "ffff9040" or "ff40ff40"
    title:SetText(("Instances |c%s%d/%d|r"):format(color, st.used, LIMIT))
    resetBtn:SetEnabled(ResetBlocked() == nil)

    -- more than fit: the newest ones stay
    local skip = math.max(0, #st.rows - MAX_ROWS)
    local n = #st.rows - skip
    for i, cells in ipairs(rows) do
        local r = i <= n and st.rows[i + skip]
        if r then
            local e = r.e
            local alt = e.char ~= me and (" |cff909090(" .. (e.char:match("^[^-]+") or e.char) .. ")|r") or ""
            cells.name:SetText(e.name .. alt)
            cells.time:SetText(Clock(InsideSeconds(e, now)))
            if e.kind == "raid" then cells.free:SetText("|cff909090raid|r")
            elseif r.inside then cells.free:SetText("|cff40ff40inside|r")
            else cells.free:SetText(("|cffaaaaaafrees %dm|r"):format(math.ceil((r.freeAt - now) / 60))) end
        end
        for _, fs in pairs(cells) do fs:SetShown(r and true or false) end
    end

    local text
    if st.refused then
        text = "|cffff4040The game says you're at the limit.|r Free in " .. Clock(st.nextAt - now) .. " at most"
    elseif st.left == 0 then
        text = st.nextAt and ("|cffff4040Limit reached.|r Next free in " .. Clock(st.nextAt - now))
            or "|cffff4040Limit reached.|r Next free 1h after you leave"
    end
    note:SetText(text or "")
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", 8, -HEAD - n * ROW - 2)
    note:SetShown(text ~= nil)
    bg:SetHeight(HEAD + n * ROW + (text and note:GetStringHeight() + 4 or 0) + (n > 0 and 4 or 0))
end

local acc = 0
panel:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.5 then return end
    acc = 0
    Paint()
end)

local function Layout()
    if not Opt() then return end
    local unlocked = not ns.IsLocked("instances")
    ns.PlaceElement("instances")
    panel:EnableMouse(unlocked)
    panel:EnableMouseWheel(unlocked)
    ns.ShowMoverLook(panel, unlocked)
    Paint()
end
table.insert(ns.layoutHooks, Layout)

---------------------------------------------------------------------------- events
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "PLAYER_LOGIN" then
        if type(HunterHelperAccountDB) ~= "table" then HunterHelperAccountDB = {} end
        db = HunterHelperAccountDB
        if type(db.entries) ~= "table" then db.entries = {} end
        if type(db.refusedAt) ~= "number" or db.refusedAt > Now() then db.refusedAt = nil end
        local name, second = UnitFullName("player")
        if not name then return end
        me = name .. ((second and second ~= "") and ("-" .. second) or "")
        groupSig = GroupSignature()
        if type(ResetInstances) == "function" then
            -- also catches the game's own "Reset all instances"
            hooksecurefunc("ResetInstances", function() MarkReset(nil, true) end)
        end
        Layout()
    elseif not me then
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        loginMode = loginMode or (arg2 and "reload" or "login")
        Evaluate()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if loginMode then Evaluate() end
    elseif event == "PLAYER_LOGOUT" then
        if current then current.seen = Now() end
    elseif event == "CHAT_MSG_SYSTEM" then
        OnText(arg1)
    elseif event == "UI_ERROR_MESSAGE" then
        OnText(arg2)
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
        groupSig = GroupSignature()
        Paint()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CheckUnit(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        CheckUnit("mouseover")
    end
end)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_LOGOUT",
    "CHAT_MSG_SYSTEM", "UI_ERROR_MESSAGE", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED",
    "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do
    pcall(ev.RegisterEvent, ev, e)
end

---------------------------------------------------------------------------- API
ns.Instances = {
    IsEnabled = function() return Opt().enabled end,
    SetEnabled = function(on) Opt().enabled = on and true or false Paint() end,
    Reset = Reset,
}
