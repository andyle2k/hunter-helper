-- Hunter Helper settings panel (Esc > Options > AddOns > Hunter Helper, or /hh).
-- Canvas layout like the other WoW Forever addons; the panel is about 665 x 600 px.

local ADDON, ns = ...

local panel, category
local content          -- scroll child of the panel: every control is parented here
local refreshers = {}
local refreshing = false
local sliderCount = 0

local LEFT, RIGHT = 16, 350

local function Refresh()
    refreshing = true
    for _, f in ipairs(refreshers) do f() end
    refreshing = false
end
ns.RefreshOptions = function() if panel and panel:IsVisible() then Refresh() end end

local function Changed()
    ns.Evaluate()
end

local function Header(text, x, y)
    local fs = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    local line = content:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.25)
    line:SetSize(290, 1)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    return fs
end

local function Note(text, x, y, width)
    local fs = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(width or 290)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
end

-- get/set work on the db table returned by ns.DB()
local function Check(label, x, y, get, set, tooltip)
    local cb = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", x - 4, y)
    cb:SetSize(26, 26)
    local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    text:SetJustifyH("LEFT")
    text:SetText(label)
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        Changed()
    end)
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
    return cb
end

local function Slider(label, x, y, minV, maxV, step, get, set, fmt)
    sliderCount = sliderCount + 1
    local name = "HunterHelperOptionSlider" .. sliderCount
    local s = CreateFrame("Slider", name, content,"OptionsSliderTemplate")
    s:SetPoint("TOPLEFT", x + 4, y - 18)
    s:SetWidth(260)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    fmt = fmt or function(v) return tostring(v) end
    if _G[name .. "Low"] then _G[name .. "Low"]:SetText(fmt(minV)) end
    if _G[name .. "High"] then _G[name .. "High"]:SetText(fmt(maxV)) end
    local text = _G[name .. "Text"]
    if not text then
        text = s:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        text:SetPoint("BOTTOM", s, "TOP", 0, 2)
    end
    local function Paint(v) text:SetText(label .. ": |cffffffff" .. fmt(v) .. "|r") end
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Paint(v)
        if not refreshing then set(v) end
    end)
    refreshers[#refreshers + 1] = function() local v = get(); s:SetValue(v); Paint(v) end
    return s
end

local function Button(label, x, y, width, onClick)
    local b = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    b:SetSize(width or 200, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function Pct(v) return math.floor(v * 100 + 0.5) .. "%" end

-- Blizzard objective tracker options (any class); returns the next free y.
local function QuestTrackerSection(x, y)
    local db = ns.DB
    Header("Quest tracker (All Objectives)", x, y); y = y - 22
    Check("Hide the objective tracker", x, y, function() return db().quests.hide end,
        function(v) ns.SetTrackerOption("hide", v) end,
        "Hides Blizzard's quest / objective tracker, and keeps it hidden through /reload and when "
        .. "the game shows it again. In combat it turns invisible at once and is fully hidden when "
        .. "combat ends. /hh quests toggles it."); y = y - 26
    Check("Start it collapsed (login and /reload)", x, y, function() return db().quests.startCollapsed end,
        function(v) ns.SetTrackerOption("startCollapsed", v) end,
        "Collapses the tracker a moment after you log in or /reload (after combat if you are "
        .. "fighting). Expand it with its + button whenever you like. /hh quests collapse toggles it."); y = y - 30
    return y
end

-- Instance counter options (any class: the limit is per account); returns the next free y.
local function InstanceSection(x, y)
    Header("Instance counter", x, y); y = y - 22
    Check("Show the instance counter", x, y, function() return ns.Instances.IsEnabled() end,
        function(v) ns.Instances.SetEnabled(v) end,
        "Dungeons entered in the last hour out of the 5 the game allows, the time spent in each and "
        .. "when each stops counting, plus a button that resets all instances. All your characters "
        .. "count together. /hh instances toggles it."); y = y - 30
    Slider("Instance counter size", x, y, 0.5, 2.5, 0.05, function() return ns.DB().scale.instances or 1 end,
        function(v) ns.SetElementScale("instances", v) end, Pct); y = y - 56
    return y
end

local IMP_LABEL = { auto = "Auto-detect", on = "Always on", off = "Always off" }
local IMP_NEXT = { auto = "on", on = "off", off = "auto" }

---------------------------------------------------------------------------
-- "Dire Maul tribute" sub-page: tribute assist (drink key + cues) and the marker bar.
-- Built with the same helpers by pointing `content` at this page while it's made.
---------------------------------------------------------------------------
local function CreateTributeOptions(parentCategory)
    local trib, mk = ns.Tribute, ns.Markers
    if not trib then return end
    local p = CreateFrame("Frame", "HunterHelperTributePanel")
    p.name = "Dire Maul tribute"
    p.parent = "Hunter Helper"
    p:Hide()
    local mainContent = content
    content = p
    local db = ns.DB

    local title = p:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", LEFT, -16)
    title:SetText("Dire Maul tribute")
    Note("Solo King Gordok + Cho'Rush with a pet: drink key and Feign Death cues, plus a raid-marker bar "
        .. "for marking the guards on the way. Everything here only runs inside Dire Maul.", LEFT, -38, 620)

    -------------------------------------------------------------- left: assist
    local y = -78
    Header("Drink key and cues", LEFT, y); y = y - 22
    Check("Tribute assist (tribute runs, at King Gordok)", LEFT, y,
        function() return trib.IsEnabled() end,
        function(v) trib.SetEnabled(v) end,
        "Drink key and Feign Death cues for the King Gordok fight. Only active as a hunter "
        .. "inside Dire Maul on a tribute run (Yes on the run panel; unanswered = not in a "
        .. "group); the texts only show at the King."); y = y - 30
    local keyLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    keyLabel:SetPoint("TOPLEFT", LEFT, y - 4)
    keyLabel:SetText("Drink key:")

    local MODS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true,
        LALT = true, RALT = true, LMETA = true, RMETA = true }
    local keyBtn, listening
    local function PaintKey()
        if listening then
            keyBtn:SetText("|cffffd100Press a key...|r")
        else
            keyBtn:SetText(trib.GetKey() or "|cff9d9d9dNot set|r")
        end
    end
    local function StopListening()
        listening = false
        keyBtn:EnableKeyboard(false)
        keyBtn:EnableMouseWheel(false)
        PaintKey()
    end
    local function Capture(key)
        local combo = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
            .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
        local ok, err = trib.SetKey(combo)
        if not ok then print("|cffabd473Hunter Helper:|r " .. tostring(err)) end
        StopListening()
    end
    keyBtn = Button("", LEFT + 66, y, 110, function(self)
        if InCombatLockdown() then
            print("|cffabd473Hunter Helper:|r can't change the drink key in combat.")
            return
        end
        listening = not listening
        self:EnableKeyboard(listening)
        self:EnableMouseWheel(listening)
        PaintKey()
    end)
    keyBtn:SetScript("OnKeyDown", function(self, key)
        if not listening then return end
        if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
        if MODS[key] then return end                     -- wait for the real key
        if key == "ESCAPE" then StopListening() return end
        Capture(key)
    end)
    -- mouse wheel: one notch = one press, so scrolling spams much faster than tapping a key
    keyBtn:SetScript("OnMouseWheel", function(_, delta)
        if not listening then return end
        Capture(delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN")
    end)
    keyBtn:SetScript("OnHide", function() if listening then StopListening() end end)
    keyBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Drink key")
        GameTooltip:AddLine("Click, then press the key or scroll the mouse wheel (Esc cancels). "
            .. "Mouse wheel spams fastest: best on high latency. It takes over that key "
            .. "only as a solo hunter in Dire Maul; elsewhere the key works as normal. "
            .. "Mash it after your drink Feign Death.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    keyBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Button("Clear", LEFT + 182, y, 60, function()
        local ok, err = trib.SetKey(nil)
        if not ok then print("|cffabd473Hunter Helper:|r " .. tostring(err)) end
        PaintKey()
    end)
    refreshers[#refreshers + 1] = function() if not listening then PaintKey() end end
    y = y - 30

    -- What the key drinks: an item slot. Drag the drink from your bags onto it (or pick it
    -- up and click the slot). Shows icon, name and how many you carry (red when none).
    local drinkLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    drinkLabel:SetPoint("TOPLEFT", LEFT, y - 12)
    drinkLabel:SetText("Drinks:")
    local slot = CreateFrame("Button", nil, content)
    slot:SetSize(36, 36)
    slot:SetPoint("TOPLEFT", LEFT + 66, y)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:RegisterForDrag("LeftButton")
    local slotBg = slot:CreateTexture(nil, "BACKGROUND")
    slotBg:SetPoint("TOPLEFT", -2, 2) slotBg:SetPoint("BOTTOMRIGHT", 2, -2)
    local slotIcon = slot:CreateTexture(nil, "ARTWORK")
    slotIcon:SetAllPoints()
    slotIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slot:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local slotCount = slot:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    slotCount:SetPoint("BOTTOMRIGHT", -2, 2)
    local drinkName = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    drinkName:SetPoint("TOPLEFT", slot, "TOPRIGHT", 8, -2)
    drinkName:SetWidth(170) drinkName:SetJustifyH("LEFT")
    local drinkInfo = content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    drinkInfo:SetPoint("TOPLEFT", drinkName, "BOTTOMLEFT", 0, -3)
    drinkInfo:SetWidth(170) drinkInfo:SetJustifyH("LEFT")

    local GetInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local GetCount = C_Item and C_Item.GetItemCount or GetItemCount
    local function ItemIcon(name)
        local ok, icon = pcall(function() return select(10, GetInfo(name)) end)
        return ok and icon or nil
    end
    local function PaintDrink()
        local name = trib.GetDrink()
        local ok, count = pcall(GetCount, name)
        count = ok and count or 0
        if issecretvalue and issecretvalue(count) then count = nil end
        slotIcon:SetTexture(ItemIcon(name) or "Interface\\Icons\\INV_Misc_QuestionMark")
        slotCount:SetText(count and count > 0 and count or "")
        drinkName:SetText(name)
        if count == 0 then
            slotBg:SetColorTexture(1, 0.15, 0.15, 0.9)
            drinkName:SetTextColor(1, 0.3, 0.3)
            drinkInfo:SetText("|cffff6060none in your bags - the key won't drink|r")
        else
            slotBg:SetColorTexture(0.4, 0.4, 0.4, 0.9)
            drinkName:SetTextColor(1, 1, 1)
            drinkInfo:SetText("Drag a drink here to change it")
        end
    end
    local function TakeCursorItem()
        local kind, itemID, link = GetCursorInfo()
        if kind ~= "item" then return false end
        local name = GetInfo(link or itemID)
        ClearCursor()
        if not name then
            print("|cffabd473Hunter Helper:|r couldn't read that item's name, try again.")
            return true
        end
        local ok, err = trib.SetDrink(name)
        if not ok then print("|cffabd473Hunter Helper:|r " .. tostring(err)) end
        PaintDrink()
        return true
    end
    slot:SetScript("OnReceiveDrag", TakeCursorItem)
    slot:SetScript("OnClick", function(_, button)
        if TakeCursorItem() then return end
        if button == "RightButton" then
            trib.SetDrink("reset")
            PaintDrink()
        end
    end)
    slot:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("What the drink key drinks")
        GameTooltip:AddLine("Drag a drink from your bags onto this slot (or pick it up and click "
            .. "the slot). Right-click resets to Morning Glory Dew. Saved per character; "
            .. "/hh drink <item name> does the same.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- keep the count current while the page is open
    slot:RegisterEvent("BAG_UPDATE_DELAYED")
    slot:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    slot:SetScript("OnEvent", function() if p:IsVisible() then PaintDrink() end end)
    refreshers[#refreshers + 1] = PaintDrink
    y = y - 46

    Note("The drink key and drink are saved per character. The DRINK + PET text shows even "
        .. "without a key (e.g. with your own macro).", LEFT, y, 290); y = y - 32

    -- no mana threshold / no-drink modifier: the game hides your mana in Dire Maul, and
    -- modifiers read as "not held" in the key's click. Your two FD macros decide instead.
    Note("Two FD macros: the drink FD (/petpassive + /click HHTributeFD, then mash the key) "
        .. "and a plain FD (pet keeps fighting, don't use the key). Text in "
        .. "notes/DM-North-Tribute.md.", LEFT, y, 290)
    y = y - 44

    -- reset guard: no combat drop after N presses since your FD macro -> pet attacks anyway
    Slider("No drop after N presses: send pet", LEFT, y, 6, 30, 1,
        function() return trib.GetFallbackPresses() end,
        function(v) trib.SetFallbackPresses(v) end)
    y = y - 50
    Note("Needs \"/click HHTributeFD\" in your FD macro (it starts the count). You mash ~7 "
        .. "presses a second; combat has dropped as late as press 11 (1.6s). 8 fired before "
        .. "the drop in 4 of 13 loops; 13 leaves room.", LEFT, y, 290)
    y = y - 44

    -------------------------------------------------------------- right: markers
    y = -78
    Header("Raid markers", RIGHT, y); y = y - 22
    if mk then
        Check("Show the marker bar in Dire Maul", RIGHT, y,
            function() return mk.Get("markBar") end, function(v) mk.Set("markBar", v) end,
            "Target a mob, click an icon to mark it; right-click or X clears. Works in combat. "
            .. "Move / resize it with Unlock on the main page (or /hh unlock)."); y = y - 26
        Slider("Marker bar size", RIGHT, y, 0.5, 2.5, 0.05, function() return db().scale.markers or 1 end,
            function(v) ns.SetElementScale("markers", v) end, Pct); y = y - 60
    end

    Header("Big FD / combat indicators", RIGHT, y); y = y - 22
    Check("Show them in Dire Maul (tribute runs)", RIGHT, y,
        function() return db().tribute.hud end, function(v) db().tribute.hud = v end,
        "Your active aspect and tracking, a big Feign Death icon (cooldown spiral + seconds left) and an IN COMBAT / OUT OF "
        .. "COMBAT badge just below your character, anywhere in Dire Maul as a solo hunter. "
        .. "Move / resize it with Unlock on the main page (or /hh unlock)."); y = y - 26
    Slider("Indicator size", RIGHT, y, 0.5, 2.5, 0.05, function() return db().scale.tributeHud or 1 end,
        function(v) ns.SetElementScale("tributeHud", v) end, Pct); y = y - 60

    Header("Run timer and log", RIGHT, y); y = y - 22
    Check("Show the run panel in Dire Maul", RIGHT, y,
        function() return db().tribute.runPanel end,
        function(v) db().tribute.runPanel = v if ns.TributeRuns then ns.TributeRuns.Paint() end end,
        "Solo, the timer starts by itself when you zone in, and stops when the King dies, you die or "
        .. "Dire Maul is reset. Tribute run? Yes/No for this instance, At King / Dogs dead "
        .. "checkpoints; King engaged / despawned / dead are logged by themselves. "
        .. "/hh run start|end|king|dogs work from macros."); y = y - 26
    Slider("Run panel size", RIGHT, y, 0.5, 2.5, 0.05, function() return db().scale.tributeRun or 1 end,
        function(v) ns.SetElementScale("tributeRun", v) end, Pct); y = y - 56
    Check("King fight log (timeline in each run)", RIGHT, y,
        function() return db().tribute.fightLog end, function(v) db().tribute.fightLog = v end,
        "While the King is pulled: your casts (FD, drinks, potions), FD resisted / broke, drinks lost, "
        .. "combat drops, the King's aggro on you, your pet's boss tables / attack state / death, "
        .. "King casts. Enemy spells and HP are hidden from addons in Dire Maul. See it with Log > Details."); y = y - 26
    Check("Turn on the game's combat log during runs", RIGHT, y,
        function() return db().tribute.combatLog end, function(v) db().tribute.combatLog = v end,
        "Runs /combatlog from Start run (or the King pull) to the end of the run. The file "
        .. "(Logs\\WoWCombatLog*.txt) has everything: every spell, damage and HP. Untested on "
        .. "Forever: if the game shows a \"blocked\" popup, turn this off and type /combatlog yourself."); y = y - 30
    if ns.TributeRuns then
        Button("Open run log", RIGHT, y, 140, function() ns.TributeRuns.ShowLog() end); y = y - 30
    end

    content = mainContent
    p:SetScript("OnShow", Refresh)
    if parentCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        Settings.RegisterCanvasLayoutSubcategory(parentCategory, p, p.name)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(p)
    end
end

function ns.CreateOptions(isHunter)
    if panel then return end
    panel = CreateFrame("Frame", "HunterHelperOptionsPanel")
    panel.name = "Hunter Helper"
    panel:Hide()

    -- The settings canvas is shorter than the page, so put everything in a scroll frame.
    local scroll = CreateFrame("ScrollFrame", "HunterHelperOptionsScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -28, 4)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(640, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(_, w)
        if w and w > 0 then content:SetWidth(w) end
    end)
    local contentBottom = -110    -- lowest y used by any control; sets the scroll height

    local title = content:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", LEFT, -16)
    title:SetText("Hunter Helper")
    Note("Reminders for Trueshot Aura, Aspect of the Hawk, tracking and ammo. Addons can't cast for you: "
        .. "press the glowing fix buttons or their keybinds (Key Bindings > AddOns). "
        .. "Raid consumables bar and your own custom action bar: see their pages under Hunter Helper.", LEFT, -38, 620)

    if not isHunter then
        Note("This character is not a hunter, so Hunter Helper is idle (only the quest tracker "
            .. "and instance counter options below apply).", LEFT, -80, 620)
        contentBottom = math.min(contentBottom, InstanceSection(LEFT, QuestTrackerSection(LEFT, -110) - 8))
    else
        local db = ns.DB

        -------------------------------------------------------------- left column
        local y = -78
        Header("Warnings", LEFT, y); y = y - 22
        Check("Trueshot Aura is off", LEFT, y, function() return db().aura end, function(v) db().aura = v end); y = y - 26
        Check("Aspect of the Hawk is off", LEFT, y, function() return db().hawk end, function(v) db().hawk = v end,
            "In combat, or when targeting a mob worth fighting (see the target filter below)."); y = y - 26
        Check("Not tracking the target's creature type", LEFT, y, function() return db().track end, function(v) db().track = v end); y = y - 26
        Check("   ...only with Improved Tracking talent", LEFT, y, function() return db().requireTalent end,
            function(v) db().requireTalent = v end,
            "Untick to get tracking reminders even without the talent."); y = y - 26
        Check("Low ammo", LEFT, y, function() return db().ammoWarn end, function(v) db().ammoWarn = v end); y = y - 26
        Check("Play a sound for warnings in combat", LEFT, y, function() return db().sound end, function(v) db().sound = v end); y = y - 32

        local impLabel = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        impLabel:SetPoint("TOPLEFT", LEFT, y - 4)
        impLabel:SetText("Improved Tracking talent:")
        local impBtn = Button("", LEFT + 150, y, 130, function()
            db().impTrack = IMP_NEXT[db().impTrack] or "auto"
            ns.RefreshKnowledge()
            Refresh()
        end)
        refreshers[#refreshers + 1] = function() impBtn:SetText(IMP_LABEL[db().impTrack] or "Auto-detect") end
        y = y - 40

        Header("Only nag about targets that are", LEFT, y); y = y - 18
        Note("Applies to the tracking and Aspect of the Hawk reminders.", LEFT, y); y = y - 18
        local function Con(key, label, x, yy)
            Check(label, x, yy, function() return db().con[key] end, function(v) db().con[key] = v end)
        end
        Con("grey", "|cff9d9d9dGrey|r", LEFT, y); Con("green", "|cff40ff40Green|r", LEFT + 150, y); y = y - 26
        Con("yellow", "|cffffff00Yellow|r", LEFT, y); Con("orange", "|cffff8000Orange|r", LEFT + 150, y); y = y - 26
        Con("red", "|cffff2020Red / skull|r", LEFT, y); y = y - 30
        Note("...and always nag on these, whatever their level:", LEFT, y); y = y - 18
        local function Always(key, label, x, yy)
            Check(label, x, yy, function() return db().always[key] end, function(v) db().always[key] = v end)
        end
        Always("elite", "Elites", LEFT, y); Always("rare", "Rares", LEFT + 150, y); y = y - 26
        Always("boss", "Bosses", LEFT, y); y = y - 36

        Header("Minimap", LEFT, y); y = y - 22
        Check("Show minimap button", LEFT, y, function() return db().minimap.show end,
            function(v) db().minimap.show = v; ns.UpdateMinimapButton() end,
            "Left-click opens these settings, right-click opens a menu to lock/unlock everything or "
            .. "single elements. Drag it around the minimap. "
            .. "/hh minimap brings it back if hidden."); y = y - 34

        Header("Tracking bar", LEFT, y); y = y - 22
        local tb = ns.TrackingBar            -- Tracking.lua
        if tb then
            Check("Show the tracking bar", LEFT, y, function() return db().tracking.enabled end,
                function(v) tb.SetEnabled(v) end,
                "One button per tracking spell you know; click to switch tracking, also mid-fight. "
                .. "Green frame = tracking now, yellow glow = what your target needs. /hh trackbar toggles it."); y = y - 26
            Check("   ...only in combat", LEFT, y, function() return db().tracking.onlyCombat end,
                function(v) tb.Set("onlyCombat", v) end,
                "Show the bar when a fight starts and hide it when it ends."); y = y - 30
        end

        Header("Aspects bar", LEFT, y); y = y - 22
        local ab = ns.AspectsBar             -- Aspects.lua
        if ab then
            Check("Show the aspects bar", LEFT, y, function() return db().aspects.enabled end,
                function(v) ab.SetEnabled(v) end,
                "One button per aspect you know (highest rank); click to switch aspect, also mid-fight. "
                .. "Green frame = aspect on now, yellow glow = the Hawk reminder. /hh aspectbar toggles it."); y = y - 26
            Check("   ...only in combat", LEFT, y, function() return db().aspects.onlyCombat end,
                function(v) ab.Set("onlyCombat", v) end,
                "Show the bar when a fight starts and hide it when it ends."); y = y - 26
        end
        y = y - 8
        y = QuestTrackerSection(LEFT, y)
        contentBottom = math.min(contentBottom, y)

        -------------------------------------------------------------- right column
        y = -78
        Header("Display", RIGHT, y); y = y - 22
        Check("Show fix buttons", RIGHT, y, function() return db().button end, function(v) db().button = v end); y = y - 26
        Check("Show ammo counter", RIGHT, y, function() return db().ammoShow end, function(v) db().ammoShow = v end); y = y - 30
        Slider("Low ammo below", RIGHT, y, 0, 1000, 25, function() return db().ammoLow end,
            function(v) db().ammoLow = v; Changed() end, function(v) return v == 0 and "off" or tostring(v) end)
        y = y - 56

        Header("Position and size", RIGHT, y); y = y - 22
        Check("Unlock: drag to move, mouse wheel to resize", RIGHT, y, function() return ns.AnyUnlocked() end,
            function(v) if not ns.SetLocked(not v) then Refresh() end end,
            "Unlocks everything. To unlock single elements, right-click the minimap button."); y = y - 34
        local function Scale(key, label)
            Slider(label, RIGHT, y, 0.5, 2.5, 0.05, function() return db().scale[key] or 1 end,
                function(v) ns.SetElementScale(key, v) end, Pct)
            y = y - 52
        end
        Scale("alert", "Alert text size")
        Scale("buttons", "Fix button size")
        Scale("ammo", "Ammo counter size")
        Scale("tracking", "Tracking bar size")
        Scale("aspects", "Aspects bar size")
        Scale("custom", "Custom bar size")
        Button("Reset positions and sizes", RIGHT, y, 220, function() ns.ResetLayout(); Refresh() end)
        y = y - 30
        Button("Show sample alert", RIGHT, y, 220, function() SlashCmdList.HUNTERHELPER("test") end)
        y = y - 38

        y = InstanceSection(RIGHT, y)
        Header("Import / export", RIGHT, y); y = y - 22
        Note("Copy your layout (positions and sizes) or every setting as text, to keep as a "
            .. "backup or load on another character. /hh export, /hh import.", RIGHT, y, 290); y = y - 34
        Button("Export layout", RIGHT, y, 108, function() ns.ShowImportExport("layout") end)
        Button("Export all", RIGHT + 112, y, 108, function() ns.ShowImportExport("all") end)
        y = y - 26
        Button("Import...", RIGHT, y, 220, function() ns.ShowImportExport("import") end)
        y = y - 38

        Note("Dire Maul tribute assist and marker bar: see the \"Dire Maul tribute\" "
            .. "page under Hunter Helper.", RIGHT, y, 290); y = y - 30
        contentBottom = math.min(contentBottom, y)
    end

    content:SetHeight(-contentBottom + 16)
    panel:SetScript("OnShow", Refresh)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
    if isHunter then CreateTributeOptions(category) end
    if isHunter and ns.CreateConsumableOptions then ns.CreateConsumableOptions(category) end
    if isHunter and ns.CreateCustomBarOptions then ns.CreateCustomBarOptions(category) end
    if isHunter then
        ns.CreateMinimapButton()
        ns.UpdateMinimapButton()
    end
end

---------------------------------------------------------------------------
-- Minimap button: left-click opens settings, right-click opens a lock/unlock
-- menu (all, or one element at a time), drag moves it around the minimap edge.
---------------------------------------------------------------------------
local mmBtn

-- on: is the element turned on at all (unlocking a hidden bar shows it while unlocked)
local LOCK_ELEMENTS = {
    { key = "alert",       label = "Alert text" },
    { key = "buttons",     label = "Fix buttons" },
    { key = "ammo",        label = "Ammo counter" },
    { key = "custom",      label = "Custom action bar",    on = function(d) return d.custom.enabled end },
    { key = "consumables", label = "Raid consumables bar", on = function(d) return d.consumables.enabled end },
    { key = "tracking",    label = "Tracking bar",         on = function(d) return d.tracking.enabled end },
    { key = "aspects",     label = "Aspects bar",          on = function(d) return d.aspects.enabled end },
    { key = "instances",   label = "Instance counter",     on = function(d) return d.instances.enabled end },
    { key = "markers",     label = "Dire Maul marker bar", on = function(d) return d.tribute.markBar end },
    { key = "tributeHud",  label = "Dire Maul FD / combat", on = function(d) return d.tribute.hud end },
    { key = "tributeRun",  label = "Dire Maul run timer",  on = function(d) return d.tribute.runPanel end },
}

local function ElementLabel(e)
    local d = ns.DB()
    if e.on and not e.on(d) then return e.label .. " |cff808080(turned off)|r" end
    return e.label
end

local function LockAll(locked)
    if ns.SetLocked(locked) then
        ns.Print(locked and "Everything locked." or "Everything unlocked: drag to move, mouse wheel to resize.")
        ns.RefreshOptions()
    end
end

local function ToggleElement(key)
    ns.SetElementLocked(key, not ns.IsLocked(key))
end

-- Lock / unlock popup: our own frame, NOT Blizzard's Menu (MenuUtil) or UIDropDownMenu.
-- Opening those from addon code taints their shared frames, and Blizzard's later menus
-- then error on secret values: the target frame's right-click menu (Set Focus) broke with
-- "numeric conversion on a secret number value (execution tainted by 'HunterHelper')".
local ROW_H, MENU_W = 18, 210
local lockMenu, menuRows = nil, {}

local function CloseLockMenu() if lockMenu then lockMenu:Hide() end end

local function MenuRow(i)
    local r = menuRows[i]
    if r then return r end
    r = CreateFrame("Button", nil, lockMenu)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 8, -8 - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", -8, 0)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints() r.hl:SetColorTexture(1, 1, 1, 0.12)
    r.check = r:CreateTexture(nil, "ARTWORK")
    r.check:SetSize(14, 14) r.check:SetPoint("LEFT", 2, 0)
    r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    r.box = r:CreateTexture(nil, "BACKGROUND")
    r.box:SetSize(12, 12) r.box:SetPoint("CENTER", r.check)
    r.box:SetColorTexture(0, 0, 0, 0.6)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.line = r:CreateTexture(nil, "ARTWORK")
    r.line:SetHeight(1) r.line:SetPoint("LEFT", 2, 0) r.line:SetPoint("RIGHT", -2, 0)
    r.line:SetColorTexture(1, 1, 1, 0.2)
    r:SetScript("OnClick", function(self)
        if not self.func then return end
        self.func()
        if self.keepOpen then ns.ShowLockMenuRefresh() else CloseLockMenu() end
    end)
    menuRows[i] = r
    return r
end

local function LockMenuItems()
    local items = { { kind = "title", text = "Hunter Helper" } }
    local function Add(t) items[#items + 1] = t end
    if ns.DB().locked ~= false then Add({ text = "Unlock all", func = function() LockAll(false) end }) end
    if ns.AnyUnlocked() then Add({ text = "Lock all", func = function() LockAll(true) end }) end
    Add({ kind = "divider" })
    Add({ kind = "title", text = "Unlocked (move / resize)" })
    for _, e in ipairs(LOCK_ELEMENTS) do
        Add({ kind = "check", text = ElementLabel(e), checked = not ns.IsLocked(e.key), keepOpen = true,
              func = function() ToggleElement(e.key) end })
    end
    Add({ kind = "divider" })
    Add({ text = "Open settings", func = function() ns.OpenOptions() end })
    Add({ text = "Import / export...", func = function() ns.ShowImportExport("layout") end })
    return items
end

local function PaintLockMenu()
    local items = LockMenuItems()
    for i, it in ipairs(items) do
        local r = MenuRow(i)
        r.func, r.keepOpen = it.func, it.keepOpen
        r:EnableMouse(it.func ~= nil)
        r.hl:SetShown(it.func ~= nil)
        r.line:SetShown(it.kind == "divider")
        r.box:SetShown(it.kind == "check")
        r.check:SetShown(it.kind == "check" and it.checked)
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", it.kind == "check" and 20 or 4, 0)
        r.text:SetText(it.text or "")
        if it.kind == "title" then r.text:SetTextColor(1, 0.82, 0) else r.text:SetTextColor(1, 1, 1) end
        r:Show()
    end
    for i = #items + 1, #menuRows do menuRows[i]:Hide() end
    lockMenu:SetSize(MENU_W, #items * ROW_H + 16)
end
function ns.ShowLockMenuRefresh() if lockMenu and lockMenu:IsShown() then PaintLockMenu() end end

local function ShowLockMenu(owner)
    if not lockMenu then
        lockMenu = CreateFrame("Frame", "HunterHelperLockMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        lockMenu:SetFrameStrata("DIALOG")
        lockMenu:SetClampedToScreen(true)
        lockMenu:EnableMouse(true)
        if lockMenu.SetBackdrop then
            lockMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            lockMenu:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
            lockMenu:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.9)
        end
        -- click anywhere else closes it
        lockMenu:SetScript("OnEvent", function(self)
            if self:IsShown() and not self:IsMouseOver() and not (owner and owner:IsMouseOver()) then self:Hide() end
        end)
        lockMenu:SetScript("OnShow", function(self) pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN") end)
        lockMenu:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
        lockMenu:Hide()
    end
    if lockMenu:IsShown() then lockMenu:Hide() return end
    PaintLockMenu()
    lockMenu:ClearAllPoints()
    lockMenu:SetPoint("TOPRIGHT", owner, "BOTTOMLEFT", 0, 0)
    lockMenu:Show()
end

local function PlaceMinimapButton()
    local a = math.rad(ns.DB().minimap.angle or 225)
    local r = (Minimap:GetWidth() / 2) + 5
    mmBtn:ClearAllPoints()
    mmBtn:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function UpdateMinimapDrag(self)
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    local atan2 = math.atan2 or math.atan
    ns.DB().minimap.angle = math.deg(atan2(cy / s - my, cx / s - mx)) % 360
    PlaceMinimapButton()
end

function ns.PlaceMinimapButton()
    if mmBtn then PlaceMinimapButton() end
end

function ns.CreateMinimapButton()
    if mmBtn or not Minimap then return end
    mmBtn = CreateFrame("Button", "HunterHelperMinimapButton", Minimap)
    mmBtn:SetSize(31, 31)
    mmBtn:SetFrameStrata("MEDIUM")
    mmBtn:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    mmBtn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = mmBtn:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = mmBtn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\Ability_TrueShot")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = mmBtn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    mmBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mmBtn:RegisterForDrag("LeftButton")
    mmBtn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", UpdateMinimapDrag)
    end)
    mmBtn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    mmBtn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GameTooltip:Hide()
            ShowLockMenu(mmBtn)
        elseif panel and panel:IsVisible() and SettingsPanel and SettingsPanel:IsShown() then
            ns.CloseOptions()
        else
            ns.OpenOptions()
        end
    end)
    mmBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Hunter Helper")
        GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
        GameTooltip:AddLine("Right-click: lock / unlock elements", 1, 1, 1)
        if ns.AnyUnlocked() then
            GameTooltip:AddLine(ns.DB().locked == false and "Everything is unlocked" or "Some elements are unlocked",
                1, 0.82, 0)
        end
        GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    mmBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceMinimapButton()
end

function ns.UpdateMinimapButton()
    if not mmBtn then return end
    mmBtn:SetShown(ns.DB().minimap.show)
end

-- Blizzard's settings window reopens the game menu whenever it's closed with its X or
-- Escape (SettingsPanel:Close -> TransitionBackOpeningPanel -> ToggleGameMenu), even when
-- it wasn't opened from there. When WE opened it (minimap / slash), hide the game menu
-- it pops up on close. Opened from the game menu yourself: left alone.
local openedByUs, closeHooked = false, false
local function OnSettingsHidden()
    if not openedByUs then return end
    openedByUs = false
    C_Timer.After(0, function()   -- the game menu is toggled right after the hide
        if GameMenuFrame and GameMenuFrame:IsShown() and not InCombatLockdown() then
            HideUIPanel(GameMenuFrame)
        end
    end)
end
local function HookSettingsClose()
    if closeHooked or not SettingsPanel then return end
    closeHooked = true
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("SettingsPanel.OnHide", OnSettingsHidden, ns)
    else
        SettingsPanel:HookScript("OnHide", OnSettingsHidden)
    end
end

function ns.CloseOptions()
    if SettingsPanel and SettingsPanel.Close then
        openedByUs = false
        SettingsPanel:Close(true)   -- true: don't go back to the game menu
    elseif SettingsPanel then
        HideUIPanel(SettingsPanel)
    end
end

function ns.OpenOptions()
    if category and Settings and Settings.OpenToCategory then
        local fromMenu = GameMenuFrame and GameMenuFrame:IsShown()
        Settings.OpenToCategory(category:GetID())
        HookSettingsClose()
        openedByUs = not fromMenu
        return true
    elseif panel and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
        return true
    end
    return false
end
