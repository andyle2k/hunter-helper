-- Hunter Helper: custom action bar.
--
-- A movable grid (rows x columns, set in the options or with /hh grid) of buttons you fill
-- yourself: drag a spell (spellbook), item (bags), macro (macro window) or mount onto a slot.
--   Dropping on a filled slot swaps: the old action goes onto your cursor.
--   Shift-drag a filled slot (bar locked) takes it off the bar.
--   Bar unlocked: right-click clears a slot; drag moves the bar, mouse wheel resizes it.
-- Each slot is a SecureActionButton, so it works in combat; but slots can only be filled,
-- cleared, shown or moved out of combat. Slots stay saved when the grid shrinks.
-- Slots 1-12 have keybinds: Key Bindings > AddOns > Hunter Helper.

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

local MAX_ROWS, MAX_COLS = 6, 12
local MAX_SLOTS = MAX_ROWS * MAX_COLS
local BIND_SLOTS = 12
local BTN_SIZE, BTN_GAP = 36, 4
local QUESTION_MARK = 134400
local ASSIGN_GUARD = 0.25   -- s: the click that drops an action must not also use it

local function DB() return ns.DB and ns.DB() and ns.DB().custom end
local function Locked() return ns.IsLocked("custom") end

---------------------------------------------------------------------------
-- Action data: slot = { kind = "spell" | "item" | "macro", id = number, name = string }
---------------------------------------------------------------------------
local function ItemCount(id)
    local n = Plain(Try(C_Item and C_Item.GetItemCount, id)) or Plain(Try(GetItemCount, id))
    return type(n) == "number" and n or 0
end

local function ItemIcon(id)
    return Plain(Try(C_Item and C_Item.GetItemIconByID, id)) or Plain(Try(GetItemIcon, id))
end

local function ItemName(id)
    return Plain(Try(C_Item and C_Item.GetItemNameByID, id)) or Plain(Try(GetItemInfo, id))
end

local function MacroIndex(name)
    local i = name and Plain(Try(GetMacroIndexByName, name))
    return (type(i) == "number" and i > 0) and i or nil
end

local function SpellCooldown(id)
    local info = Try(C_Spell and C_Spell.GetSpellCooldown, id)
    if type(info) == "table" then return Plain(info.startTime), Plain(info.duration) end
    local s, d = Try(GetSpellCooldown, id)
    return Plain(s), Plain(d)
end

local function ItemCooldown(id)
    local s, d = Try(C_Container and C_Container.GetItemCooldown, id)
    if s == nil then s, d = Try(GetItemCooldown, id) end
    return Plain(s), Plain(d)
end

-- usable, noMana
local function SpellUsable(id)
    local f = (C_Spell and C_Spell.IsSpellUsable) or IsUsableSpell
    if not f then return true, false end
    local ok, usable, noMana = pcall(f, id)
    if not ok then return true, false end
    usable, noMana = Plain(usable), Plain(noMana)
    if usable == nil and noMana == nil then return true, false end   -- unreadable: don't grey out
    return usable and true or false, noMana and true or false
end

-- What the cursor holds, as slot data (nil if nothing usable on a bar).
local function CursorAction()
    local kind, a, b, c = GetCursorInfo()
    if kind == "spell" then
        local id = Plain(c)   -- modern: "spell", slot, bookType, spellID
        if type(id) ~= "number" then
            local info = Try(C_SpellBook and C_SpellBook.GetSpellBookItemInfo, a, b)
            if type(info) == "table" then id = Plain(info.spellID) or Plain(info.actionID) end
            if not id then local _, sid = Try(GetSpellBookItemInfo, a, b); id = Plain(sid) end
        end
        if type(id) == "number" then return { kind = "spell", id = id, name = ns.SpellName(id) } end
    elseif kind == "item" then
        local id = Plain(a)
        if type(id) == "number" then return { kind = "item", id = id, name = ItemName(id) } end
    elseif kind == "macro" then
        local name = Plain(Try(GetMacroInfo, a))
        if name then return { kind = "macro", name = name } end
    elseif kind == "mount" then
        local spellID = select(2, Try(C_MountJournal and C_MountJournal.GetMountInfoByID, a))
        spellID = Plain(spellID)
        if type(spellID) == "number" then return { kind = "spell", id = spellID, name = ns.SpellName(spellID) } end
    end
    return nil, kind
end

local function PickupAction(s)
    if not s then return end
    if s.kind == "spell" then
        if C_Spell and C_Spell.PickupSpell then Try(C_Spell.PickupSpell, s.id) else Try(PickupSpell, s.id) end
    elseif s.kind == "item" then
        if C_Item and C_Item.PickupItem then Try(C_Item.PickupItem, s.id) else Try(PickupItem, s.id) end
    elseif s.kind == "macro" then
        local i = MacroIndex(s.name)
        if i then Try(PickupMacro, i) end
    end
end

local function ActionIcon(s)
    if s.kind == "spell" then return ns.SpellIcon(s.id) end
    if s.kind == "item" then return ItemIcon(s.id) end
    if s.kind == "macro" then
        local i = MacroIndex(s.name)
        return i and Plain(select(2, Try(GetMacroInfo, i)))
    end
end

local function ActionLabel(s)
    if s.kind == "spell" then return ns.SpellName(s.id) or s.name or ("Spell " .. s.id) end
    if s.kind == "item" then return ItemName(s.id) or s.name or ("Item " .. s.id) end
    return (s.name or "?") .. " (macro)"
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local bar = CreateFrame("Frame", "HunterHelperCustomBar", UIParent)
bar:SetSize(BTN_SIZE, BTN_SIZE)
bar:Hide()
ns.MakeElement("custom", bar, function(f) f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 300) end, true)
ns.MakeHandle(bar, "custom")
ns.AddMoverLook(bar, "Custom action bar")

local buttons = {}
local cursorFull = false     -- something is on the cursor: show empty slots as drop targets
local lastAssign = 0
local pending = false
local Layout, PaintAll, Assign

local function Slot(b) local c = DB(); return c and c.slots[b.index] end

-- Secure action for the slot's content; only while locked (dragging an unlocked bar must
-- not cast). Out of combat only.
local function ApplyArm(b)
    if InCombatLockdown() then return end
    local s = Slot(b)
    if not (s and Locked()) then
        b:SetAttribute("type", nil)
        return
    end
    if s.kind == "spell" then
        b:SetAttribute("type", "spell")
        b:SetAttribute("spell", ns.SpellName(s.id) or s.name or s.id)   -- by name: highest rank
    elseif s.kind == "item" then
        b:SetAttribute("type", "item")
        b:SetAttribute("item", "item:" .. s.id)
    elseif s.kind == "macro" and MacroIndex(s.name) then
        b:SetAttribute("type", "macro")
        b:SetAttribute("macro", MacroIndex(s.name))
    else
        b:SetAttribute("type", nil)
    end
end

local function BindingLabel(b)
    if b.index > BIND_SLOTS then return "" end
    local key = Try(GetBindingKey, "CLICK " .. b:GetName() .. ":LeftButton")
    if not key then return "" end
    return Try(GetBindingText, key, "KEY_", true) or key
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local s = Slot(self)
    if not s then
        GameTooltip:AddLine("Custom bar: empty slot " .. self.index)
        GameTooltip:AddLine("Drag a spell, item, macro or mount here", 1, 1, 1)
    else
        local ok = false
        if s.kind == "spell" then ok = pcall(GameTooltip.SetSpellByID, GameTooltip, s.id)
        elseif s.kind == "item" then ok = pcall(GameTooltip.SetItemByID, GameTooltip, s.id) end
        if not ok or GameTooltip:NumLines() == 0 then GameTooltip:AddLine(ActionLabel(s)) end
        if s.kind == "macro" and not MacroIndex(s.name) then
            GameTooltip:AddLine("Macro not found (deleted or renamed?)", 1, 0.3, 0.3)
        end
        if Locked() then
            GameTooltip:AddLine("Shift-drag: take it off the bar", 0.7, 0.7, 0.7)
        else
            GameTooltip:AddLine("Right-click: clear this slot", 0.7, 0.7, 0.7)
        end
    end
    if not Locked() then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function TryAssign(b)
    if not GetCursorInfo() then return false end
    if InCombatLockdown() then
        ns.Print("Can't change the custom bar in combat.")
        return false
    end
    local new, kind = CursorAction()
    if not new then
        ns.Print("Can't put that (" .. tostring(kind) .. ") on the custom bar.")
        ClearCursor()
        return false
    end
    Assign(b, new)
    return true
end

local function MakeButton(i)
    local b = CreateFrame("Button", "HunterHelperCustomButton" .. i, bar, "SecureActionButtonTemplate")
    b.index = i
    b:SetSize(BTN_SIZE, BTN_SIZE)
    b:Hide()
    b.slotBg = b:CreateTexture(nil, "BACKGROUND")
    b.slotBg:SetPoint("TOPLEFT", -1, 1)
    b.slotBg:SetPoint("BOTTOMRIGHT", 1, -1)
    b.slotBg:SetColorTexture(0, 0, 0, 0.55)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.key = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
    b.key:SetPoint("TOPRIGHT", -2, -2)
    b.plus = b:CreateFontString(nil, "OVERLAY", "GameFontDisableLarge")
    b.plus:SetPoint("CENTER")
    b.plus:SetText("+")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

    ns.MakeHandle(b, "custom")
    local moveStart = b:GetScript("OnDragStart")
    b:SetScript("OnDragStart", function(self)
        if not Locked() then return moveStart(self) end
        -- locked: shift-drag takes the action off the bar
        if not IsShiftKeyDown() or InCombatLockdown() then return end
        local s = Slot(self)
        if not s then return end
        DB().slots[self.index] = nil
        lastAssign = GetTime()
        ApplyArm(self)
        PickupAction(s)
        Layout()
    end)
    b:SetScript("OnReceiveDrag", function(self) TryAssign(self) end)
    -- Clicking with something on the cursor drops it here instead of using the slot.
    -- Out of combat the insecure PreClick may clear "type" so the click does nothing;
    -- PostClick re-arms.
    b:SetScript("PreClick", function(self, button)
        if InCombatLockdown() then return end
        if GetTime() - lastAssign < ASSIGN_GUARD or TryAssign(self) then
            self:SetAttribute("type", nil)
            self.suppressed = true
        end
    end)
    b:SetScript("PostClick", function(self, button)
        if InCombatLockdown() then return end
        if self.suppressed then self.suppressed = nil; ApplyArm(self) return end
        if button == "RightButton" and not Locked() and Slot(self) then
            DB().slots[self.index] = nil
            ApplyArm(self)
            Layout()
            ShowTooltip(self)
        end
    end)
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[i] = b
    return b
end

for i = 1, MAX_SLOTS do MakeButton(i) end

function Assign(b, new)
    local c = DB()
    local old = c.slots[b.index]
    c.slots[b.index] = new
    lastAssign = GetTime()
    ClearCursor()
    ApplyArm(b)
    if old then PickupAction(old) end   -- swap: the old action goes onto the cursor
    Layout()
end

local function RegisterClicks()
    local down = Try(GetCVarBool, "ActionButtonUseKeyDown")
    for _, b in ipairs(buttons) do b:RegisterForClicks(down and "AnyDown" or "AnyUp") end
end

---------------------------------------------------------------------------
-- Painting (safe in combat) and layout (out of combat only)
---------------------------------------------------------------------------
local function SetCooldown(b, s, d)
    if s and d and d > 0 then
        b.cd:SetCooldown(s, d)
    elseif b.cd.Clear then
        b.cd:Clear()
    else
        b.cd:SetCooldown(0, 0)
    end
end

local function Paint(b)
    local c = DB()
    local s = Slot(b)
    b.key:SetText(BindingLabel(b))
    if not s then
        b.icon:SetTexture(nil)
        b.count:SetText("")
        SetCooldown(b, nil, nil)
        local visible = not Locked() or c.showEmpty or cursorFull
        b.plus:SetShown(visible)
        b:SetAlpha(visible and (cursorFull and 1 or 0.6) or 0)
        return
    end
    b.plus:Hide()
    b:SetAlpha(1)
    b.icon:SetTexture(ActionIcon(s) or QUESTION_MARK)
    local r, g, bl, desat = 1, 1, 1, false
    if s.kind == "spell" then
        b.count:SetText("")
        SetCooldown(b, SpellCooldown(s.id))
        local usable, noMana = SpellUsable(s.id)
        if noMana then r, g, bl = 0.5, 0.5, 1
        elseif not usable then r, g, bl = 0.45, 0.45, 0.45 end
    elseif s.kind == "item" then
        local n = ItemCount(s.id)
        b.count:SetText(n > 1 and n or "")
        if n == 0 then desat, r, g, bl = true, 0.6, 0.6, 0.6 end
        SetCooldown(b, ItemCooldown(s.id))
    else   -- macro: show the cooldown of the spell it casts, if the game says
        b.count:SetText("")
        local i = MacroIndex(s.name)
        local sid = i and Plain(Try(GetMacroSpell, i))
        if type(sid) == "number" then SetCooldown(b, SpellCooldown(sid)) else SetCooldown(b, nil, nil) end
        if not i then desat = true end
    end
    b.icon:SetDesaturated(desat)
    b.icon:SetVertexColor(r, g, bl)
end

function PaintAll()
    if not bar:IsShown() then return end
    for _, b in ipairs(buttons) do if b:IsShown() then Paint(b) end end
end

local function WantBar(combatStart)
    local c = DB()
    if not c or not c.enabled then return false end
    if not Locked() then return true end            -- show while positioning
    if c.onlyCombat then return combatStart or false end
    return true
end

-- Empty slots take the mouse only when they can be seen (else they'd block world clicks).
local function UpdateEmptyMouse()
    if InCombatLockdown() then return end
    local c = DB()
    local locked = Locked()
    for _, b in ipairs(buttons) do
        if b:IsShown() then
            b:EnableMouse(Slot(b) ~= nil or not locked or c.showEmpty or cursorFull)
        end
    end
end

function Layout(combatStart)
    local c = DB()
    if not c then return end
    if InCombatLockdown() then pending = true return end
    pending = false

    local locked = Locked()
    c.rows = math.max(1, math.min(MAX_ROWS, math.floor(c.rows or 1)))
    c.cols = math.max(1, math.min(MAX_COLS, math.floor(c.cols or 6)))
    bar:EnableMouse(not locked); bar:EnableMouseWheel(not locked)
    ns.ShowMoverLook(bar, not locked)

    if not WantBar(combatStart) then
        for _, b in ipairs(buttons) do b:SetAttribute("type", nil); b:Hide() end
        bar:Hide()
        return
    end
    local n = c.rows * c.cols
    for i, b in ipairs(buttons) do
        if i <= n then
            local row, col = math.floor((i - 1) / c.cols), (i - 1) % c.cols
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", bar, "TOPLEFT", col * (BTN_SIZE + BTN_GAP), -row * (BTN_SIZE + BTN_GAP))
            b:EnableMouseWheel(not locked)
            ApplyArm(b)
            b:Show()
        else
            b:SetAttribute("type", nil)   -- outside the grid: its keybind must do nothing
            b:Hide()
        end
    end
    bar:SetSize(c.cols * BTN_SIZE + (c.cols - 1) * BTN_GAP, c.rows * BTN_SIZE + (c.rows - 1) * BTN_GAP)
    ns.PlaceElement("custom")   -- keep the saved centre after the size change
    bar:Show()
    UpdateEmptyMouse()
    PaintAll()
end

table.insert(ns.layoutHooks, function() Layout() end)

---------------------------------------------------------------------------
-- API for Options / slash
---------------------------------------------------------------------------
local API = {}
API.MAX_ROWS, API.MAX_COLS = MAX_ROWS, MAX_COLS
local function Changed()
    Layout()
    if pending then ns.Print("The custom bar will update after combat.") end
end
function API.SetEnabled(v) DB().enabled = v and true or false; Changed() end
function API.Set(k, v) DB()[k] = v; Changed() end
function API.SetGrid(rows, cols)
    local c = DB()
    if rows then c.rows = rows end
    if cols then c.cols = cols end
    Changed()
end
function API.ClearAll()
    if InCombatLockdown() then ns.Print("Can't change the custom bar in combat.") return end
    wipe(DB().slots)
    Changed()
end
function API.UsedSlots()
    local n = 0
    for _ in pairs(DB().slots) do n = n + 1 end
    return n
end
API.Layout = Layout
ns.CustomBar = API

---------------------------------------------------------------------------
-- Keybinds (slots 1-12)
---------------------------------------------------------------------------
for i = 1, BIND_SLOTS do
    _G["BINDING_NAME_CLICK HunterHelperCustomButton" .. i .. ":LeftButton"] = "Custom bar slot " .. i
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        if class ~= "HUNTER" then return end
        RegisterClicks()
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED",
            "SPELLS_CHANGED", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN",
            "SPELL_UPDATE_USABLE", "UPDATE_MACROS", "UPDATE_BINDINGS",
            "GET_ITEM_INFO_RECEIVED", "CVAR_UPDATE", "CURSOR_CHANGED", "ACTIONBAR_SHOWGRID",
            "ACTIONBAR_HIDEGRID" }) do
            pcall(ev.RegisterEvent, ev, e)
        end
        pcall(ev.RegisterUnitEvent, ev, "UNIT_POWER_UPDATE", "player")   -- mana: usable tint
        C_Timer.NewTicker(1, PaintAll)   -- safety net; cheap
        Layout()
        return
    end
    if event == "CURSOR_CHANGED" or event == "ACTIONBAR_SHOWGRID" or event == "ACTIONBAR_HIDEGRID" then
        local full = GetCursorInfo() ~= nil
        if full ~= cursorFull then
            cursorFull = full
            UpdateEmptyMouse()
            PaintAll()
        end
        return
    end
    if event == "CVAR_UPDATE" then
        if not InCombatLockdown() then RegisterClicks() end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- last moment before lockdown: "only in combat" shows the bar now
        local c = DB()
        if c and c.enabled and c.onlyCombat and Locked() then Layout(true) end
        return
    end
    if event == "UPDATE_MACROS" or event == "SPELLS_CHANGED" then
        -- macro indexes / spell ranks can change: re-arm
        if InCombatLockdown() then pending = true; PaintAll() else Layout() end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
        local c = DB()
        if pending or event == "PLAYER_ENTERING_WORLD" or (c and c.onlyCombat) then Layout() else PaintAll() end
        return
    end
    PaintAll()
end)
ev:RegisterEvent("PLAYER_LOGIN")

---------------------------------------------------------------------------
-- Settings sub-page (Options > AddOns > Hunter Helper > Custom action bar)
---------------------------------------------------------------------------
StaticPopupDialogs["HUNTERHELPER_CLEAR_CUSTOM"] = {
    text = "Clear every slot of the Hunter Helper custom bar?",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function() API.ClearAll() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

function ns.CreateCustomBarOptions(parentCategory)
    local p = CreateFrame("Frame", "HunterHelperCustomBarPanel")
    p.name = "Custom action bar"
    p.parent = "Hunter Helper"
    p:Hide()
    local refreshers = {}

    local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Custom action bar")
    local note = p:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 16, -38)
    note:SetWidth(620)
    note:SetJustifyH("LEFT")
    note:SetText("A grid of buttons you fill yourself: drag a spell, item, macro or mount onto a slot "
        .. "(dropping on a filled slot swaps). Shift-drag a slot to take it off. While the bar is unlocked, "
        .. "right-click clears a slot, drag moves the bar and the mouse wheel resizes it. Slots 1-12 can be "
        .. "keybound (Key Bindings > AddOns > Hunter Helper). Changes only apply out of combat; slots outside "
        .. "a smaller grid are kept for when you grow it again.")

    local function Check(label, x, y, get, set, tooltip)
        local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", x - 4, y)
        cb:SetSize(26, 26)
        local t = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        t:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        t:SetText(label)
        cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        if tooltip then
            cb:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(label)
                GameTooltip:AddLine(tooltip, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        refreshers[#refreshers + 1] = function() cb:SetChecked(get() and true or false) end
    end

    local function Slider(name, label, x, y, minV, maxV, step, get, set, fmt)
        local s = CreateFrame("Slider", name, p, "OptionsSliderTemplate")
        s:SetPoint("TOPLEFT", x + 4, y - 18)
        s:SetWidth(260)
        s:SetMinMaxValues(minV, maxV)
        s:SetValueStep(step)
        if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
        if _G[name .. "Low"] then _G[name .. "Low"]:SetText(fmt(minV)) end
        if _G[name .. "High"] then _G[name .. "High"]:SetText(fmt(maxV)) end
        local text = _G[name .. "Text"]
        if not text then
            text = s:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
            text:SetPoint("BOTTOM", s, "TOP", 0, 2)
        end
        local busy = false
        local function PaintS(v) text:SetText(label .. ": |cffffffff" .. fmt(v) .. "|r") end
        s:SetScript("OnValueChanged", function(_, v)
            v = math.floor(v / step + 0.5) * step
            PaintS(v)
            if not busy then set(v) end
        end)
        refreshers[#refreshers + 1] = function() busy = true; local v = get(); s:SetValue(v); PaintS(v); busy = false end
    end

    local c = DB
    local L, R = 16, 350
    local y = -112
    Check("Show the custom bar", L, y, function() return c().enabled end, function(v) API.SetEnabled(v) end,
        "/hh custom toggles it."); y = y - 26
    Check("   ...only in combat", L, y, function() return c().onlyCombat end, function(v) API.Set("onlyCombat", v) end,
        "Show the bar when a fight starts and hide it when it ends."); y = y - 26
    Check("Show empty slots", L, y, function() return c().showEmpty end, function(v) API.Set("showEmpty", v) end,
        "Untick to hide empty slots while the bar is locked. They still appear while you carry a spell "
        .. "or item on the cursor, so you can drop it on them."); y = y - 40

    local ry = -112
    Slider("HunterHelperCustomRows", "Rows", R, ry, 1, MAX_ROWS, 1,
        function() return c().rows end, function(v) API.SetGrid(v, nil) end, tostring); ry = ry - 56
    Slider("HunterHelperCustomCols", "Columns", R, ry, 1, MAX_COLS, 1,
        function() return c().cols end, function(v) API.SetGrid(nil, v) end, tostring); ry = ry - 56
    Slider("HunterHelperCustomScale", "Bar size", R, ry, 0.5, 2.5, 0.05,
        function() return ns.DB().scale.custom or 1 end, function(v) ns.SetElementScale("custom", v) end,
        function(v) return math.floor(v * 100 + 0.5) .. "%" end); ry = ry - 56

    local clear = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    clear:SetSize(200, 22)
    clear:SetPoint("TOPLEFT", L, y)
    clear:SetText("Clear all slots")
    clear:SetScript("OnClick", function() StaticPopup_Show("HUNTERHELPER_CLEAR_CUSTOM") end)
    local used = p:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    used:SetPoint("LEFT", clear, "RIGHT", 10, 0)
    refreshers[#refreshers + 1] = function() used:SetText(API.UsedSlots() .. " slot(s) filled") end

    p:SetScript("OnShow", function() for _, f in ipairs(refreshers) do f() end end)

    if parentCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        Settings.RegisterCanvasLayoutSubcategory(parentCategory, p, p.name)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(p)
    end
end
