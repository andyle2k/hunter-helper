-- Hunter Helper: raid consumables bar.
--
-- When you're in a raid group, shows a movable bar of the Marksmanship raid consumables
-- recommended by Icy Veins (WoW Forever guide). Items you have in your bags are clickable;
-- ones you don't have are greyed out. Each button is a SecureActionButton (type "item"),
-- so a click uses the item. Secure buttons can only be shown/hidden/re-laid-out out of
-- combat; in combat only their look (grey, count, cooldown) changes.
--
-- Not included on purpose: ammo (goes in the ammo slot), Black Lotus (a herb) and
-- Blessing of Might (a paladin buff).

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

---------------------------------------------------------------------------
-- Item list, grouped into rows. IDs from the Icy Veins WoW Forever database
-- (250xxx / 260xxx are Forever-only items). slot = weapon slot the item is applied to.
---------------------------------------------------------------------------
local CATEGORIES = {
    { key = "flask", label = "Flasks", items = {
        { id = 13511, name = "Flask of Distilled Wisdom" },
        { id = 13510, name = "Flask of the Titans" },
    } },
    { key = "elixir", label = "Elixirs", items = {
        { id = 13452,  name = "Elixir of the Mongoose" },
        { id = 9187,   name = "Elixir of Greater Agility" },
        { id = 250350, name = "Elixir of Ferocity" },
        { id = 9179,   name = "Elixir of Greater Intellect" },
        { id = 250341, name = "Greater Mageblood Elixir" },
        { id = 250340, name = "Lesser Mageblood Elixir" },
        { id = 250329, name = "Elixir of the Phalanx" },
        { id = 250348, name = "Elixir of the Whale" },
        { id = 9206,   name = "Elixir of Greater Strength" },
    } },
    { key = "juju", label = "Juju and drinks", items = {
        { id = 12460,  name = "Juju Might" },
        { id = 12451,  name = "Juju Power" },
        { id = 12820,  name = "Winterfall Firewater" },
        { id = 246948, name = "Distilled Firewater" },
        { id = 18284,  name = "Kreeg's Stout Beatdown" },
        { id = 21151,  name = "Rumsey Rum Black Label" },
    } },
    { key = "blasted", label = "Blasted Lands buffs and scrolls", items = {
        { id = 8410,  name = "R.O.I.D.S." },
        { id = 8412,  name = "Ground Scorpok Assay" },
        { id = 8423,  name = "Cerebral Cortex Compound" },
        { id = 8411,  name = "Lung Juice Cocktail" },
        { id = 8424,  name = "Gizzard Gum" },
        { id = 10310, name = "Scroll of Strength IV" },
    } },
    -- ids = ranks, best first: the button uses the best one in your bags.
    { key = "weapon", label = "Weapon oils and stones", items = {
        { ids = { 20748, 20747, 20745 }, name = "Mana Oil (Brilliant / Lesser / Minor)", slot = 16 },
        { ids = { 12404, 7964, 2871, 2863, 2862 }, name = "Sharpening Stone (any rank)", slot = 16 },
        { ids = { 12643, 7965, 3241, 3240, 3239 }, name = "Weightstone (any rank, blunt weapons)", slot = 16 },
    } },
    { key = "food", label = "Food", items = {
        { id = 250072, name = "Swiftstrike Steak", buff = "Well Fed" },
        { id = 250069, name = "Flank au Poivre",   buff = "Well Fed" },
    } },
    -- use-on-demand items last: healing, potions, runes, explosives
    { key = "health", label = "Healing potions and healthstones", items = {
        { ids = { 13446, 3928, 1710, 929, 858, 118 }, name = "Healing Potion (best rank: Major ... Minor)" },
        { id = 18253, name = "Major Rejuvenation Potion" },
        { ids = { 19013, 19012, 9421, 19011, 19010, 5510, 19009, 19008, 5509, 19007, 19006, 5511, 19005, 19004, 5512 },
          name = "Healthstone (best rank)" },
    } },
    { key = "protection", label = "Protection potions", items = {
        { id = 13461, name = "Greater Arcane Protection Potion" },
        { id = 13457, name = "Greater Fire Protection Potion" },
        { id = 13456, name = "Greater Frost Protection Potion" },
        { id = 13458, name = "Greater Nature Protection Potion" },
        { id = 13459, name = "Greater Shadow Protection Potion" },
    } },
    { key = "potion", label = "Potions", items = {
        { id = 13444,  name = "Major Mana Potion" },
        { id = 6149,   name = "Greater Mana Potion" },
        { id = 250943, name = "Major Frenzy Potion" },
        { id = 250955, name = "Potion of Beast Slaying" },
        { id = 9224,   name = "Potion of Demon Slaying" },
    } },
    { key = "rune", label = "Runes", items = {
        { id = 12662, name = "Demonic Rune" },
        { id = 20520, name = "Dark Rune" },
    } },
    { key = "explosive", label = "Explosives", items = {
        { id = 10646,  name = "Goblin Sapper Charge" },
        { id = 18641,  name = "Dense Dynamite" },
        { id = 260814, name = "SAF-T Clever Dynamite" },
    } },
}

local BTN_SIZE, BTN_GAP, ROW_GAP = 34, 4, 6
local QUESTION_MARK = 134400

local function DB() return ns.DB and ns.DB() and ns.DB().consumables end
local function Locked() return ns.IsLocked("consumables") end

local function ItemCount(id)
    local n = Plain(Try(C_Item and C_Item.GetItemCount, id)) or Plain(Try(GetItemCount, id))
    return type(n) == "number" and n or 0
end

local function ItemIcon(id)
    return Plain(Try(C_Item and C_Item.GetItemIconByID, id)) or Plain(Try(GetItemIcon, id)) or QUESTION_MARK
end

local function ItemCooldown(id)
    local s, d, e = Try(C_Container and C_Container.GetItemCooldown, id)
    if s == nil then s, d, e = Try(GetItemCooldown, id) end
    return Plain(s), Plain(d), Plain(e)
end

---------------------------------------------------------------------------
-- Buff guard: is the item's effect already on you?
--   The buff is found by the item's "Use:" spell (its ID and name; for flasks,
--   elixirs, juju, scrolls etc. that is the aura they apply) plus an optional
--   extra aura name (food -> "Well Fed"). Weapon oils/stones check the main-hand
--   temporary enchant. Items with no lasting effect (mana potions, runes,
--   explosives) are never blocked.
--   Forever hides auras in combat, so this is decided out of combat only; any
--   doubt (aura API hidden, item not cached) means "not active": never block wrongly.
---------------------------------------------------------------------------
local GUARD_IN_COMBAT_MIN = 600   -- seconds left for a block to stay on through a pull

local function ItemUseSpell(id)
    local n, sid = Try(C_Item and C_Item.GetItemSpell, id)
    if not n then n, sid = Try(GetItemSpell, id) end
    return Plain(sid), Plain(n)
end

local function AuraExpiry(sid, name)
    local U = C_UnitAuras
    if not U then return nil end
    local a = sid and Try(U.GetPlayerAuraBySpellID, sid)
    if not a and name then a = Try(U.GetAuraDataBySpellName, "player", name, "HELPFUL") end
    a = Plain(a)
    if type(a) ~= "table" then return nil end
    local exp = Plain(a.expirationTime)
    if type(exp) ~= "number" or exp == 0 then return math.huge end
    return exp
end

-- Oils and stones put a temporary enchant on the weapon, not an aura on you.
-- Any temporary main-hand enchant blocks all of them: putting a stone over an oil
-- (or the other way round) would also waste the one already on.
local function WeaponEnchantExpiry()
    local has, msLeft = Try(GetWeaponEnchantInfo)
    if not Plain(has) then return nil end
    msLeft = Plain(msLeft)
    if type(msLeft) ~= "number" or msLeft <= 0 then return math.huge end
    return GetTime() + msLeft / 1000
end

-- absolute expiry time of the button's buff, or nil when not on you / unknown
local function BuffExpiry(b)
    if b.slot then return WeaponEnchantExpiry() end
    local sid, name = ItemUseSpell(b.itemID)
    local exp = (sid or name) and AuraExpiry(sid, name)
    if not exp and b.buff then exp = AuraExpiry(nil, b.buff) end
    if exp and exp ~= math.huge and exp <= GetTime() then return nil end
    return exp
end

local function FmtLeft(exp)
    if exp == math.huge then return "on" end
    local s = exp - GetTime()
    if s >= 3600 then return math.floor(s / 3600) .. "h" end
    if s >= 60 then return math.floor(s / 60) .. "m" end
    return math.max(0, math.floor(s)) .. "s"
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local bar = CreateFrame("Frame", "HunterHelperConsumableBar", UIParent)
bar:SetSize(BTN_SIZE, BTN_SIZE)
bar:Hide()
ns.MakeElement("consumables", bar, function(f) f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 220) end, true)
ns.MakeHandle(bar, "consumables")
ns.AddMoverLook(bar, "Raid consumables")

local buttons = {}       -- all buttons, in list order
local unlockedLook       -- last unlocked state applied to the buttons

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
    if not ok or GameTooltip:NumLines() == 0 then
        GameTooltip:AddLine(self.itemName)
    end
    local n = ItemCount(self.itemID)
    if self.guarded then
        GameTooltip:AddLine("Already active (" .. FmtLeft(self.buffExp) .. " left): click blocked", 0.3, 1, 0.3)
    elseif self.buffExp and self.buffExp > GetTime() then
        GameTooltip:AddLine("Active (" .. FmtLeft(self.buffExp) .. " left), clickable for this fight", 1, 0.8, 0.2)
    elseif n == 0 then
        GameTooltip:AddLine("Not in your bags", 1, 0.3, 0.3)
    elseif self.slot then
        GameTooltip:AddLine("Click to apply to your main-hand weapon", 0.4, 1, 0.4)
    else
        GameTooltip:AddLine("Click to use", 0.4, 1, 0.4)
    end
    if #self.ids > 1 then
        GameTooltip:AddLine(self.itemName .. ": uses the best rank in your bags", 0.7, 0.7, 0.7, true)
    end
    if not Locked() then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function MakeButton(item, cat)
    local b = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate")
    b:SetSize(BTN_SIZE, BTN_SIZE)
    b:Hide()
    b.ids = item.ids or { item.id }
    b.itemID, b.itemName, b.slot, b.cat, b.buff = b.ids[1], item.name, item.slot, cat, item.buff
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetPoint("TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", 1, -1)
    b.border:SetColorTexture(0, 0, 0, 0.8)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    -- "buff already on" look: green frame + time left
    b.activeBorder = b:CreateTexture(nil, "OVERLAY")
    b.activeBorder:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.activeBorder:SetBlendMode("ADD")
    b.activeBorder:SetPoint("CENTER")
    b.activeBorder:SetSize(BTN_SIZE * 1.8, BTN_SIZE * 1.8)
    b.activeBorder:SetVertexColor(0.2, 1, 0.2)
    b.activeBorder:Hide()
    b.left = b:CreateFontString(nil, "OVERLAY")
    b.left:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    b.left:SetPoint("TOP", 0, -2)
    b.left:SetTextColor(0.4, 1, 0.4)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    ns.MakeHandle(b, "consumables")
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[#buttons + 1] = b
    return b
end

for _, cat in ipairs(CATEGORIES) do
    for _, item in ipairs(cat.items) do MakeButton(item, cat.key) end
end

-- type attribute only while locked (dragging an unlocked bar must not eat a flask)
-- and while the item's buff isn't already on you. Out of combat only.
local function ApplyArm(b)
    if InCombatLockdown() then return end
    if Locked() and not b.guarded then
        b:SetAttribute("type", "item")
        b:SetAttribute("item", "item:" .. b.itemID)
        b:SetAttribute("target-slot", b.slot)
    else
        b:SetAttribute("type", nil)
    end
end

local function RegisterClicks()
    local down = Try(GetCVarBool, "ActionButtonUseKeyDown")
    for _, b in ipairs(buttons) do b:RegisterForClicks(down and "AnyDown" or "AnyUp") end
end

---------------------------------------------------------------------------
-- Painting (safe in combat) and layout (out of combat only)
---------------------------------------------------------------------------
local function Paint(b)
    local n = ItemCount(b.itemID)
    b.icon:SetTexture(ItemIcon(b.itemID))
    local have = n > 0
    local active = b.buffExp ~= nil and b.buffExp > GetTime()
    b.icon:SetDesaturated(not have)
    local v = (not have and 0.6) or (b.guarded and 0.55) or 1
    b.icon:SetVertexColor(v, v, v)
    b:SetAlpha((have or active) and 1 or 0.45)
    b.count:SetText(n > 1 and n or "")
    b.activeBorder:SetShown(active and b.guarded)
    b.left:SetText(active and FmtLeft(b.buffExp) or "")
    b.left:SetTextColor(b.guarded and 0.4 or 1, b.guarded and 1 or 0.8, b.guarded and 0.4 or 0.2)
    local s, d, e = ItemCooldown(b.itemID)
    if have and s and d and d > 0 and e ~= 0 then
        b.cd:SetCooldown(s, d)
    elseif b.cd.Clear then
        b.cd:Clear()
    else
        b.cd:SetCooldown(0, 0)
    end
end

local function PaintAll()
    for _, b in ipairs(buttons) do if b:IsShown() then Paint(b) end end
end

local function WantBar()
    local c = DB()
    if not c or not c.enabled then return false end
    if not Locked() then return true end             -- show while positioning
    if c.onlyRaid then return (Try(IsInRaid) and true) or false end
    return true
end

local pending = false

-- Re-read buffs and block/unblock buttons. Out of combat only. combatStart: a pull is
-- starting (PLAYER_REGEN_DISABLED, the last moment attributes can change), so unblock
-- buffs that could run out during the fight.
local function RefreshGuards(combatStart)
    if InCombatLockdown() then return end
    local on = DB() and DB().guard
    for _, b in ipairs(buttons) do
        -- at the pull, auras may already be hidden: use what was last read
        if not combatStart then b.buffExp = on and BuffExpiry(b) or nil end
        local g = on and b.buffExp ~= nil and b.buffExp > GetTime()
        if combatStart and g and b.buffExp - GetTime() < GUARD_IN_COMBAT_MIN then g = false end
        if g ~= (b.guarded or false) then
            b.guarded = g
            ApplyArm(b)
        end
    end
    PaintAll()
end

-- Best rank of the button's item that is in the bags (else the top rank, greyed).
local function PickRank(b)
    for _, id in ipairs(b.ids) do
        if ItemCount(id) > 0 then return id end
    end
    return b.ids[1]
end

local function Layout()
    local c = DB()
    if not c then return end
    if InCombatLockdown() then pending = true return end
    pending = false

    local locked = Locked()
    for _, b in ipairs(buttons) do
        local id = PickRank(b)
        if id ~= b.itemID then
            b.itemID = id
            ApplyArm(b)
        end
    end
    if unlockedLook ~= not locked then
        unlockedLook = not locked
        for _, b in ipairs(buttons) do
            ApplyArm(b)
            b:EnableMouseWheel(not locked)
        end
        bar:EnableMouse(not locked); bar:EnableMouseWheel(not locked)
        ns.ShowMoverLook(bar, not locked)
    end

    if not WantBar() then
        bar:Hide()
        return
    end

    local perRow = math.max(1, c.perRow or 10)
    local x, y, maxW, rowsInCat = 0, 0, BTN_SIZE, 0
    local currentCat, any = nil, false
    for _, b in ipairs(buttons) do
        local show = c.cats[b.cat] ~= false
        if show and c.hideMissing and locked and ItemCount(b.itemID) == 0 then show = false end
        if show then
            -- packed: one continuous grid; otherwise each category starts a new row
            if x >= perRow or (currentCat ~= b.cat and not c.pack) then
                if any then y = y + 1 end            -- next row
                x = 0
                currentCat = b.cat
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", bar, "TOPLEFT", x * (BTN_SIZE + BTN_GAP), -y * (BTN_SIZE + ROW_GAP))
            b:Show()
            x = x + 1
            any = true
            maxW = math.max(maxW, x * BTN_SIZE + (x - 1) * BTN_GAP)
        else
            b:Hide()
        end
    end
    local rows = any and (y + 1) or 1
    bar:SetSize(maxW, rows * BTN_SIZE + (rows - 1) * ROW_GAP)
    -- keep the saved centre: re-anchor after the size change
    ns.PlaceElement("consumables")
    bar:SetShown(any or not locked)
    RefreshGuards()
end

table.insert(ns.layoutHooks, function() Layout() end)

---------------------------------------------------------------------------
-- API for Options / slash
---------------------------------------------------------------------------
local API = {}
API.categories = CATEGORIES

function API.SetEnabled(v)
    DB().enabled = v and true or false
    Layout()
    if pending then ns.Print("The consumables bar will update after combat.") end
end
function API.Set(key, v) DB()[key] = v; Layout() end
function API.SetCategory(key, v) DB().cats[key] = v and true or false; Layout() end
API.Layout = Layout
ns.Consumables = API

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")

ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        if class ~= "HUNTER" then return end
        RegisterClicks()
        for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
            "BAG_UPDATE_DELAYED", "BAG_UPDATE", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN",
            "GET_ITEM_INFO_RECEIVED", "CVAR_UPDATE", "PLAYER_REGEN_DISABLED" }) do
            pcall(ev.RegisterEvent, ev, e)
        end
        pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
        pcall(ev.RegisterUnitEvent, ev, "UNIT_INVENTORY_CHANGED", "player")
        -- time-left text and expiry while out of combat
        C_Timer.NewTicker(5, function()
            if bar:IsShown() then
                if InCombatLockdown() then PaintAll() else RefreshGuards() end
            end
        end)
        Layout()
        return
    end
    if event == "UNIT_AURA" or event == "UNIT_INVENTORY_CHANGED" then   -- buffs / weapon enchant
        if not InCombatLockdown() and bar:IsShown() then RefreshGuards() end
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        RefreshGuards(true)   -- unblock buffs that could expire during the fight
        return
    end
    if event == "BAG_UPDATE" then return end   -- wait for BAG_UPDATE_DELAYED
    if event == "CVAR_UPDATE" then
        if not InCombatLockdown() then RegisterClicks() end
        return
    end
    if event == "BAG_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_COOLDOWN" or event == "GET_ITEM_INFO_RECEIVED" then
        PaintAll()
        return
    end
    if event == "BAG_UPDATE_DELAYED" then
        -- the rank each button uses (and, with "hide missing", which buttons show) can
        -- change; that needs a layout, which waits for the end of combat
        if InCombatLockdown() then PaintAll(); pending = true else Layout() end
        return
    end
    -- GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED
    if event == "PLAYER_REGEN_ENABLED" and not pending then
        RefreshGuards()
        return
    end
    Layout()
end)
ev:RegisterEvent("PLAYER_LOGIN")

---------------------------------------------------------------------------
-- Settings sub-page (Options > AddOns > Hunter Helper > Raid consumables)
---------------------------------------------------------------------------
function ns.CreateConsumableOptions(parentCategory)
    local p = CreateFrame("Frame", "HunterHelperConsumablesPanel")
    p.name = "Raid consumables"
    p.parent = "Hunter Helper"
    p:Hide()
    local refreshers = {}

    local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Raid consumables")
    local note = p:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 16, -38)
    note:SetWidth(620)
    note:SetJustifyH("LEFT")
    note:SetText("A bar of the Icy Veins Marksmanship raid consumables. Click a button to use the item; "
        .. "greyed-out ones aren't in your bags. Move or resize it with the Unlock option on the main page "
        .. "(or /hh unlock). The bar can only appear, hide or rearrange out of combat.")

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
    local y = -92
    Check("Show the consumables bar", L, y, function() return c().enabled end, function(v) API.SetEnabled(v) end); y = y - 26
    Check("Only in a raid group", L, y, function() return c().onlyRaid end, function(v) API.Set("onlyRaid", v) end,
        "Untick to show the bar everywhere (solo and in 5-man groups too)."); y = y - 26
    Check("Hide items I don't have (instead of greying them out)", L, y,
        function() return c().hideMissing end, function(v) API.Set("hideMissing", v) end); y = y - 26
    Check("Pack buttons into one grid", L, y, function() return c().pack end, function(v) API.Set("pack", v) end,
        "Fill rows left to right with no gaps, instead of starting a new row for each kind of "
        .. "consumable. Best with \"Hide items I don't have\"; wrap width is Buttons per row."); y = y - 26
    Check("Block items whose buff is already on you", L, y, function() return c().guard end,
        function(v) API.Set("guard", v) end,
        "Stops double-using flasks, elixirs, juju, scrolls, protection potions and food (Well Fed). "
        .. "Blocked buttons get a green frame and the time left. Decided out of combat (the game hides "
        .. "your buffs from addons in combat); when a pull starts, buffs with under 10 minutes left are "
        .. "unblocked so you can rebuff mid-fight. Weapon oils and stones are blocked while your main hand "
        .. "has any temporary enchant. Healing and mana potions, healthstones, runes and explosives "
        .. "are never blocked."); y = y - 40
    Slider("HunterHelperConsPerRow", "Buttons per row", L, y, 2, 20, 1,
        function() return c().perRow or 10 end, function(v) API.Set("perRow", v) end, tostring); y = y - 56
    Slider("HunterHelperConsScale", "Bar size", L, y, 0.5, 2.5, 0.05,
        function() return ns.DB().scale.consumables or 1 end, function(v) ns.SetElementScale("consumables", v) end,
        function(v) return math.floor(v * 100 + 0.5) .. "%" end)

    local hy = -92
    local h = p:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h:SetPoint("TOPLEFT", R, hy)
    h:SetText("Show these rows")
    hy = hy - 22
    for _, cat in ipairs(CATEGORIES) do
        local key = cat.key
        local names = {}
        for _, it in ipairs(cat.items) do names[#names + 1] = it.name end
        Check(cat.label, R, hy, function() return c().cats[key] ~= false end,
            function(v) API.SetCategory(key, v) end, table.concat(names, "\n"))
        hy = hy - 26
    end

    p:SetScript("OnShow", function() for _, f in ipairs(refreshers) do f() end end)

    if parentCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        Settings.RegisterCanvasLayoutSubcategory(parentCategory, p, p.name)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(p)
    end
end
