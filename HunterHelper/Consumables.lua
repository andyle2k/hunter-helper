-- Hunter Helper: raid consumables bar.
--
-- When you're in a raid group, shows a movable bar of the consumables in your bags. There
-- is no item list: every item is sorted by its item class and "Use:" text (Classify), so
-- new items show up by themselves. Each button is a SecureActionButton (type "item"), so a
-- click uses the item. Secure buttons can only be shown/hidden/re-laid-out out of combat;
-- in combat only their look (grey, count, cooldown) changes.

local ADDON, ns = ...
local Try, Plain = ns.Try, ns.Plain

---------------------------------------------------------------------------
-- Categories, one row each, in bar order. tip = what lands in it (settings page).
---------------------------------------------------------------------------
local CATEGORIES = {
    { key = "flask",  label = "Flasks", tip = "Every flask in your bags." },
    { key = "elixir", label = "Elixirs", tip = "Every elixir in your bags, and drinks the game files as elixirs (Winterfall Firewater)." },
    { key = "buff",   label = "Scrolls, juju and other buffs",
      tip = "Scrolls, and other items that raise a stat for minutes: juju, Blasted Lands buffs (R.O.I.D.S. etc.)." },
    { key = "weapon", label = "Weapon oils and stones",
      tip = "Mana and wizard oils, sharpening stones, weightstones. Applied to your main hand. Not rogue poisons or fishing lures." },
    { key = "food",   label = "Buff food and drinks",
      tip = "Food and drinks that give a buff (Well Fed, Stamina from rum...). Plain food and water are left out." },
    -- use-on-demand items last
    { key = "health", label = "Healing potions and healthstones", tip = "Healing and rejuvenation potions, healthstones." },
    { key = "protection", label = "Protection potions", tip = "Potions that absorb damage." },
    { key = "potion", label = "Other potions", tip = "Every other potion: mana, frenzy, slaying, free action..." },
    { key = "rune",   label = "Runes", tip = "Items that restore mana at the cost of life: Demonic Rune, Dark Rune." },
    { key = "explosive", label = "Explosives", tip = "Dynamite, bombs, grenades, sapper charges." },
}
local CAT_ORDER = {}
for i, cat in ipairs(CATEGORIES) do CAT_ORDER[cat.key] = i end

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

local function ItemUseSpell(id)
    local n, sid = Try(C_Item and C_Item.GetItemSpell, id)
    if not n then n, sid = Try(GetItemSpell, id) end
    return Plain(sid), Plain(n)
end

---------------------------------------------------------------------------
-- What kind of consumable is an item?
--   Item subclasses (checked against the Forever 1.60.1 item data) settle flasks,
--   elixirs, scrolls and potions in any language. Oils, stones, healthstones and Blasted
--   Lands buffs are all "Other", juju are quest items and runes (and some oils) are trade
--   goods, so those are told apart by their "Use:" text, which needs an English client.
---------------------------------------------------------------------------
local CLASS_CONSUMABLE, CLASS_TRADE, CLASS_QUEST = 0, 7, 12
local SUB_EXPLOSIVE, SUB_POTION, SUB_ELIXIR, SUB_FLASK, SUB_SCROLL, SUB_FOOD = 0, 1, 2, 3, 4, 5

-- text: the "Use:" text in lower case ("" = none). Returns a category key or nil, and
-- the extra aura to look for in the buff guard.
local function Classify(classID, sub, text)
    local function has(p) return text:find(p) ~= nil end
    if classID == CLASS_CONSUMABLE then
        if sub == SUB_FLASK then return "flask" end
        if sub == SUB_ELIXIR then return "elixir" end
        if sub == SUB_SCROLL then return "buff" end
        if sub == SUB_POTION then
            if has("absorbs") then return "protection" end
            if has("restores") and has("health") then return "health" end
            return "potion"
        end
        if sub == SUB_EXPLOSIVE then
            return (has("damage") or has("explo")) and "explosive" or nil
        end
    elseif classID ~= CLASS_TRADE and classID ~= CLASS_QUEST then
        return nil
    end

    local lasting = has("%d+ min") or has("%d+ hour") or has("%d+ hr")
    if has("well fed") then return "food", "Well Fed" end
    if (classID == CLASS_CONSUMABLE and sub == SUB_FOOD) or has("while eating") or has("while drinking") then
        return lasting and "food" or nil
    end
    if has("to target weapon") or has("to the target weapon") or has("to a melee weapon")
        or has("sharp weapon") or has("blunt weapon") or has("on a melee weapon") then
        return "weapon"
    end
    if has("mana at the cost of") then return "rune" end
    if has("^instantly restores [%d,%.]+ life") then return "health" end
    if lasting and has("^increases") and not has("skill") then return "buff" end
    return nil
end

local kinds = {}        -- itemID -> { cat, buff } once its data is loaded; cat nil = not for the bar
local requested = {}    -- itemIDs whose data / spell text was already asked for
local waiting = false   -- a bag item couldn't be sorted for certain yet

local function ItemKind(id)
    local k = kinds[id]
    if k then return k end
    local _, _, _, _, _, classID, sub = Try(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, id)
    if classID ~= CLASS_CONSUMABLE and classID ~= CLASS_TRADE and classID ~= CLASS_QUEST then
        k = {}
        if classID then kinds[id] = k end
        return k
    end
    local loaded = Try(C_Item and C_Item.IsItemDataCachedByID, id) ~= false
    local sid = ItemUseSpell(id)
    local text = sid and (Plain(Try(C_Spell and C_Spell.GetSpellDescription, sid)) or Plain(Try(GetSpellDescription, sid))) or ""
    k = {}
    k.cat, k.buff = Classify(classID, sub, text:lower())
    if loaded and (text ~= "" or not sid) then
        kinds[id] = k
    else
        waiting = true
        if not requested[id] then
            Try(C_Item and C_Item.RequestLoadItemDataByID, id)
            if sid then
                requested[id] = true
                Try(C_Spell and C_Spell.RequestLoadSpellData, sid)
            end
        end
    end
    return k
end

local function ItemLevel(id)
    local _, _, _, lvl = Try(C_Item and C_Item.GetItemInfo or GetItemInfo, id)
    return Plain(lvl) or 0
end

-- Consumables in your bags, one entry per item: by category, best item level first.
local function ScanBags()
    waiting = false
    local list, seen = {}, {}
    local Slots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    local ItemID = C_Container and C_Container.GetContainerItemID or GetContainerItemID
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
        for slot = 1, Plain(Try(Slots, bag)) or 0 do
            local id = Plain(Try(ItemID, bag, slot))
            if id and not seen[id] then
                seen[id] = true
                local k = ItemKind(id)
                if k.cat then
                    list[#list + 1] = { id = id, cat = k.cat, buff = k.buff, lvl = ItemLevel(id) }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.cat ~= b.cat then return CAT_ORDER[a.cat] < CAT_ORDER[b.cat] end
        if a.lvl ~= b.lvl then return a.lvl > b.lvl end
        return a.id > b.id
    end)
    return list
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

local buttons = {}       -- button pool; the first #items in your bags are in use
local unlockedLook       -- last unlocked state applied to the buttons

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
    if not ok or GameTooltip:NumLines() == 0 then
        GameTooltip:AddLine(Plain(Try(C_Item and C_Item.GetItemNameByID, self.itemID)) or "?")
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
    if not Locked() then GameTooltip:AddLine("Unlocked: drag to move, mouse wheel to resize", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function MakeButton()
    local b = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate")
    b:SetSize(BTN_SIZE, BTN_SIZE)
    b:Hide()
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
    b:RegisterForClicks(Try(GetCVarBool, "ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
    b:EnableMouseWheel(not Locked())
    buttons[#buttons + 1] = b
    return b
end

-- type attribute only while locked (dragging an unlocked bar must not eat a flask)
-- and while the item's buff isn't already on you. Out of combat only.
local function ApplyArm(b)
    if InCombatLockdown() then return end
    if b.itemID and Locked() and not b.guarded then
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
    for _, b in ipairs(buttons) do if b.itemID then
        -- at the pull, auras may already be hidden: use what was last read
        if not combatStart then b.buffExp = on and BuffExpiry(b) or nil end
        local g = on and b.buffExp ~= nil and b.buffExp > GetTime()
        if combatStart and g and b.buffExp - GetTime() < GUARD_IN_COMBAT_MIN then g = false end
        if g ~= (b.guarded or false) then
            b.guarded = g
            ApplyArm(b)
        end
    end end
    PaintAll()
end

-- Point a pooled button at an item (nil = unused). Out of combat only.
local function AssignButton(b, item)
    local id = item and item.id
    b.cat, b.buff = item and item.cat, item and item.buff
    b.slot = b.cat == "weapon" and 16 or nil
    if b.itemID ~= id then
        b.itemID, b.buffExp, b.guarded = id, nil, false
        ApplyArm(b)
    end
end

local function Layout()
    local c = DB()
    if not c then return end
    if InCombatLockdown() then pending = true return end
    pending = false

    local locked = Locked()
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

    local items = {}
    for _, item in ipairs(ScanBags()) do
        if c.cats[item.cat] ~= false then items[#items + 1] = item end
    end
    for i = 1, math.max(#items, #buttons) do
        AssignButton(buttons[i] or MakeButton(), items[i])
    end

    local perRow = math.max(1, c.perRow or 10)
    local x, y, maxW, rowsInCat = 0, 0, BTN_SIZE, 0
    local currentCat, any = nil, false
    for _, b in ipairs(buttons) do
        if b.itemID then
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

-- Item data or "Use:" text arrived: sort the bags again if something was waiting for it.
local resortQueued = false
local function QueueResort()
    if not waiting or resortQueued then return end
    resortQueued = true
    C_Timer.After(0.5, function() resortQueued = false; Layout() end)
end

ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local _, class = UnitClass("player")
        if class ~= "HUNTER" then return end
        RegisterClicks()
        for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
            "BAG_UPDATE_DELAYED", "BAG_UPDATE", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_COOLDOWN",
            "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT",
            "SPELL_TEXT_UPDATE", "CVAR_UPDATE", "PLAYER_REGEN_DISABLED" }) do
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
    if event == "ITEM_DATA_LOAD_RESULT" or event == "SPELL_DATA_LOAD_RESULT" or event == "SPELL_TEXT_UPDATE" then
        QueueResort()
        return
    end
    if event == "BAG_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_COOLDOWN" or event == "GET_ITEM_INFO_RECEIVED" then
        PaintAll()
        if event == "GET_ITEM_INFO_RECEIVED" then QueueResort() end
        return
    end
    if event == "BAG_UPDATE_DELAYED" then
        -- which items are on the bar can change; that needs a layout, which waits for the
        -- end of combat (an item used up in combat stays, greyed out, until then)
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
    note:SetText("A bar of the consumables in your bags, sorted by type: anything new you pick up is added "
        .. "by itself. Click a button to use the item. Move or resize it with the Unlock option on the main page "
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
    Check("Pack buttons into one grid", L, y, function() return c().pack end, function(v) API.Set("pack", v) end,
        "Fill rows left to right with no gaps, instead of starting a new row for each kind of "
        .. "consumable. Wrap width is Buttons per row."); y = y - 26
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
        Check(cat.label, R, hy, function() return c().cats[key] ~= false end,
            function(v) API.SetCategory(key, v) end, cat.tip)
        hy = hy - 26
    end

    p:SetScript("OnShow", function() for _, f in ipairs(refreshers) do f() end end)

    if parentCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        Settings.RegisterCanvasLayoutSubcategory(parentCategory, p, p.name)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(p)
    end
end
