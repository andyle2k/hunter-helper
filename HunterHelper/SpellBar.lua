-- Hunter Helper: shared builder for clickable spell bars (tracking bar, aspects bar).
--
-- A bar is a movable element with one SecureActionButton per known spell. Buttons are
-- armed out of combat, so they keep working through combat lockdown.
--   green frame  = the spell that's on now (tracking type / aspect)
--   yellow glow  = the one the addon suggests (spec.needed)
-- Secure buttons can only appear, hide or move out of combat; in combat only their look
-- (frame, glow, cooldown) changes.
--
-- ns.CreateSpellBar(spec), spec fields:
--   key          element key (position/scale) and the db sub-table name: db[key]
--   frameName    global name of the bar frame
--   label        mover label and chat name ("Tracking bar")
--   defaultPos   function(frame) placing the bar when it has no saved position
--   entries      function() -> list of { ids = { best rank first... } } the player knows
--   readActive   function(entries) -> activeKey, determinable. activeKey = entry.ids[1]
--   needed       function() -> key of the entry to glow, or nil
--   events       extra events that only need a repaint (e.g. UNIT_AURA)
--   onCast       optional function(key): a click on this bar cast while the game hid the
--                cast's spell ID (so other code that tracks casts by ID missed it)
--   hints        { active = "...", needed = "...", click = "..." } tooltip lines

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

local BTN_SIZE, BTN_GAP = 32, 4
local QUESTION_MARK = 134400
local CLICK_WINDOW = 1.0

local function SpellCooldown(id)
    local info = Try(C_Spell and C_Spell.GetSpellCooldown, id)
    if type(info) == "table" then return Plain(info.startTime), Plain(info.duration) end
    local s, d = Try(GetSpellCooldown, id)
    return Plain(s), Plain(d)
end

-- The rank the player has (for icon / tooltip), else the first.
local function KnownRank(ids)
    for _, id in ipairs(ids) do if ns.Knows(id) then return id end end
    return ids[1]
end

function ns.CreateSpellBar(spec)
    local function DB() return ns.DB and ns.DB() and ns.DB()[spec.key] end
    local function Locked() return ns.IsLocked(spec.key) end
    local hints = spec.hints or {}

    local activeKey = nil   -- last known "on now" entry; kept while the game hides it
    local lastClick = nil   -- { key, t } from PostClick, for casts whose spell ID is hidden

    local bar = CreateFrame("Frame", spec.frameName, UIParent)
    bar:SetSize(BTN_SIZE, BTN_SIZE)
    bar:Hide()
    ns.MakeElement(spec.key, bar, spec.defaultPos, true)
    ns.MakeHandle(bar, spec.key)
    ns.AddMoverLook(bar, spec.label)

    local pool = {}       -- entry key -> button
    local shown = {}      -- buttons on the bar, in order
    local shownEntries = {}
    local unlockedLook

    local function ShowTooltip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)
        if not ok or GameTooltip:NumLines() == 0 then
            GameTooltip:AddLine(ns.SpellName(self.spellID) or ("Spell " .. self.spellID))
        end
        if self.key == activeKey then
            GameTooltip:AddLine(hints.active or "On now", 0.3, 1, 0.3)
        elseif spec.needed and self.key == spec.needed() then
            GameTooltip:AddLine(hints.needed or "Suggested: click to cast", 1, 0.85, 0.2)
        else
            GameTooltip:AddLine(hints.click or "Click to cast", 0.4, 1, 0.4)
        end
        if not Locked() then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end

    local function ApplyArm(b)
        if InCombatLockdown() then return end
        if Locked() then
            b:SetAttribute("type", "spell")
            -- by name: casts the highest rank you know
            b:SetAttribute("spell", ns.SpellName(b.key) or ns.SpellName(b.spellID) or b.spellID)
        else
            b:SetAttribute("type", nil)   -- dragging an unlocked bar must not cast
        end
    end

    local function RegisterClicks(b)
        local down = Try(GetCVarBool, "ActionButtonUseKeyDown")
        b:RegisterForClicks(down and "AnyDown" or "AnyUp")
    end

    local function GetButton(key)   -- out of combat only (creates a secure frame)
        if pool[key] then return pool[key] end
        local b = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate")
        b:SetSize(BTN_SIZE, BTN_SIZE)
        b:Hide()
        b.key, b.spellID = key, key
        b.border = b:CreateTexture(nil, "BACKGROUND")
        b.border:SetPoint("TOPLEFT", -1, 1)
        b.border:SetPoint("BOTTOMRIGHT", 1, -1)
        b.border:SetColorTexture(0, 0, 0, 0.8)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
        b.cd:SetAllPoints()
        -- "on now": steady green frame
        b.activeBorder = b:CreateTexture(nil, "OVERLAY")
        b.activeBorder:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        b.activeBorder:SetBlendMode("ADD")
        b.activeBorder:SetPoint("CENTER")
        b.activeBorder:SetSize(BTN_SIZE * 1.8, BTN_SIZE * 1.8)
        b.activeBorder:SetVertexColor(0.2, 1, 0.2)
        b.activeBorder:Hide()
        -- "suggested": pulsing yellow glow
        b.glow = b:CreateTexture(nil, "OVERLAY")
        b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        b.glow:SetBlendMode("ADD")
        b.glow:SetPoint("CENTER")
        b.glow:SetSize(BTN_SIZE * 1.8, BTN_SIZE * 1.8)
        b.glow:SetVertexColor(1, 0.85, 0.2)
        b.glow:Hide()
        b.glowAnim = b:CreateAnimationGroup()
        b.glowAnim:SetLooping("BOUNCE")
        local a = b.glowAnim:CreateAnimation("Alpha")
        a:SetTarget(b.glow); a:SetFromAlpha(1); a:SetToAlpha(0.2); a:SetDuration(0.5)
        b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
        ns.MakeHandle(b, spec.key)
        b:SetScript("OnEnter", ShowTooltip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("PostClick", function(self)
            if Locked() then lastClick = { key = self.key, t = GetTime() } end
        end)
        RegisterClicks(b)
        b:EnableMouseWheel(not Locked())
        pool[key] = b
        return b
    end

    -------------------------------------------------------------------------
    -- State + painting (safe in combat)
    -------------------------------------------------------------------------
    local function Paint(b, needed)
        b.icon:SetTexture(ns.SpellIcon(b.spellID) or QUESTION_MARK)
        local on = b.key == activeKey
        b.activeBorder:SetShown(on)
        if needed == b.key and not on then
            b.glow:Show(); if not b.glowAnim:IsPlaying() then b.glowAnim:Play() end
        else
            b.glowAnim:Stop(); b.glow:Hide()
        end
        local s, d = SpellCooldown(b.spellID)
        if s and d and d > 0 then
            b.cd:SetCooldown(s, d)
        elseif b.cd.Clear then
            b.cd:Clear()
        else
            b.cd:SetCooldown(0, 0)
        end
    end

    local function PaintAll()
        if not bar:IsShown() then return end
        local key, known = spec.readActive(shownEntries)
        if known then activeKey = key end
        local needed = spec.needed and spec.needed() or nil
        for _, b in ipairs(shown) do Paint(b, needed) end
    end

    -------------------------------------------------------------------------
    -- Layout (out of combat only)
    -------------------------------------------------------------------------
    local pending = false

    local function WantBar(combatStart)
        local c = DB()
        if not c or not c.enabled then return false end
        if not Locked() then return true end                -- show while positioning
        if c.onlyCombat then return combatStart or false end
        return true
    end

    local function Layout(combatStart)
        if not DB() then return end
        if InCombatLockdown() then pending = true return end
        pending = false

        local locked = Locked()
        if unlockedLook ~= not locked then
            unlockedLook = not locked
            for _, b in pairs(pool) do b:EnableMouseWheel(not locked) end
            bar:EnableMouse(not locked); bar:EnableMouseWheel(not locked)
            ns.ShowMoverLook(bar, not locked)
        end

        for _, b in pairs(pool) do b:Hide() end
        shown, shownEntries = {}, {}
        if not WantBar(combatStart) then
            bar:Hide()
            return
        end
        for i, e in ipairs(spec.entries()) do
            local b = GetButton(e.ids[1])
            b.ids = e.ids
            b.spellID = KnownRank(e.ids)
            ApplyArm(b)   -- also picks up lock state and newly learnt ranks
            b:ClearAllPoints()
            b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (BTN_SIZE + BTN_GAP), 0)
            b:Show()
            shown[#shown + 1] = b
            shownEntries[#shownEntries + 1] = e
        end
        local n = math.max(1, #shown)
        bar:SetSize(n * BTN_SIZE + (n - 1) * BTN_GAP, BTN_SIZE)
        ns.PlaceElement(spec.key)   -- keep the saved centre after the size change
        bar:SetShown(#shown > 0 or not locked)
        PaintAll()
    end

    table.insert(ns.layoutHooks, function() Layout() end)

    -- Which shown entry a cast belongs to (by any rank's ID, or by name).
    local function EntryForSpell(spellID)
        local name = ns.SpellName(spellID)
        for _, b in ipairs(shown) do
            for _, id in ipairs(b.ids) do if id == spellID then return b.key end end
            if name and name == ns.SpellName(b.key) then return b.key end
        end
    end

    local function OnCast(spellID)
        spellID = Plain(spellID)
        if type(spellID) == "number" then
            local key = EntryForSpell(spellID)
            if key then activeKey = key end
        elseif lastClick and GetTime() - lastClick.t <= CLICK_WINDOW then
            activeKey = lastClick.key   -- ID hidden in combat: trust the click just made
            if spec.onCast then spec.onCast(activeKey) end
        end
        lastClick = nil
        PaintAll()
    end

    -------------------------------------------------------------------------
    -- API for Options / slash
    -------------------------------------------------------------------------
    local API = {}
    local function Changed()
        Layout()
        if pending then ns.Print("The " .. spec.label:lower() .. " will update after combat.") end
    end
    function API.SetEnabled(v) DB().enabled = v and true or false; Changed() end
    function API.Set(k, v) DB()[k] = v; Changed() end
    function API.IsEnabled() return DB().enabled end
    API.Layout = Layout

    -------------------------------------------------------------------------
    -- Events
    -------------------------------------------------------------------------
    local repaint = { MINIMAP_UPDATE_TRACKING = true, PLAYER_TARGET_CHANGED = true, SPELL_UPDATE_COOLDOWN = true }
    for _, e in ipairs(spec.events or {}) do repaint[e] = true end

    local ev = CreateFrame("Frame")
    ev:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
        if event == "PLAYER_LOGIN" then
            local _, class = UnitClass("player")
            if class ~= "HUNTER" then return end
            for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
                "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "CVAR_UPDATE" }) do
                pcall(ev.RegisterEvent, ev, e)
            end
            for e in pairs(repaint) do
                if e == "UNIT_AURA" then pcall(ev.RegisterUnitEvent, ev, e, "player")
                else pcall(ev.RegisterEvent, ev, e) end
            end
            pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
            C_Timer.NewTicker(1, PaintAll)   -- safety net; cheap
            Layout()
            return
        end
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            OnCast(arg3)   -- unit, castGUID, spellID
            return
        end
        if repaint[event] then PaintAll() return end
        if event == "CVAR_UPDATE" then
            if not InCombatLockdown() then for _, b in pairs(pool) do RegisterClicks(b) end end
            return
        end
        if event == "PLAYER_REGEN_DISABLED" then
            -- last moment before lockdown: "only in combat" shows the bar now
            local c = DB()
            if c and c.enabled and c.onlyCombat and Locked() then Layout(true) end
            return
        end
        if event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
            if InCombatLockdown() then pending = true else Layout() end
            return
        end
        -- PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED
        local c = DB()
        if event == "PLAYER_REGEN_ENABLED" and not pending and not (c and c.onlyCombat) then
            PaintAll()
            return
        end
        Layout()
    end)
    ev:RegisterEvent("PLAYER_LOGIN")

    return API
end
