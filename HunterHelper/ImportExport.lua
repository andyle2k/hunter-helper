-- Hunter Helper: import / export settings as a copy-paste string.
--
--   Layout   - positions and sizes of every bar / element, and the minimap button angle.
--              Applies at once, no reload.
--   All      - every setting (layout included). Applies, then reloads the UI so every bar
--              rebuilds from the new settings.
--
-- String format: "HH1:" .. base64(serialized table). The table is written in a small typed
-- format of our own and parsed back by hand: an imported string is never run as Lua code.
-- Lock state (locked / unlocked) is never exported or imported.

local ADDON, ns = ...

local PREFIX = "HH1:"
local MAX_DEPTH = 12
local SKIP_ALL = { locked = true, unlocked = true }   -- per-session, not worth sharing

---------------------------------------------------------------------------
-- Serializer: tables "{" key value ... "}", strings s<len>:<bytes>, numbers n<num>;,
-- booleans t / f. Keys are strings or numbers; anything else is skipped.
---------------------------------------------------------------------------
local function Serialize(v, out, depth)
    local t = type(v)
    if t == "table" then
        if depth > MAX_DEPTH then return false end
        out[#out + 1] = "{"
        for k, val in pairs(v) do
            local tk, tv = type(k), type(val)
            if (tk == "string" or tk == "number")
                and (tv == "table" or tv == "string" or tv == "number" or tv == "boolean") then
                local mark = #out
                if not (Serialize(k, out, depth + 1) and Serialize(val, out, depth + 1)) then
                    for i = #out, mark + 1, -1 do out[i] = nil end   -- drop the half-written pair
                end
            end
        end
        out[#out + 1] = "}"
    elseif t == "string" then
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return false end
        out[#out + 1] = "n" .. string.format("%.10g", v) .. ";"
    elseif t == "boolean" then
        out[#out + 1] = v and "t" or "f"
    else
        return false
    end
    return true
end

-- returns value, nextPos  or  nil, errorText
local function Parse(s, pos, depth)
    local c = s:sub(pos, pos)
    if c == "{" then
        if depth > MAX_DEPTH then return nil, "nested too deep" end
        local tbl = {}
        pos = pos + 1
        while true do
            if pos > #s then return nil, "unexpected end" end
            if s:sub(pos, pos) == "}" then return tbl, pos + 1 end
            local k, v
            k, pos = Parse(s, pos, depth + 1)
            if k == nil then return nil, pos end
            if type(k) ~= "string" and type(k) ~= "number" then return nil, "bad key" end
            v, pos = Parse(s, pos, depth + 1)
            if v == nil then return nil, pos end
            tbl[k] = v
        end
    elseif c == "s" then
        local len, colon = s:match("^(%d+)():", pos + 1)
        if not len then return nil, "bad string" end
        len = tonumber(len)
        local first = colon + 1
        if first + len - 1 > #s then return nil, "string runs past the end" end
        return s:sub(first, first + len - 1), first + len
    elseif c == "n" then
        local num, after = s:match("^([%d%.eE%+%-]+);()", pos + 1)
        num = num and tonumber(num)
        if not num then return nil, "bad number" end
        return num, after
    elseif c == "t" then
        return true, pos + 1
    elseif c == "f" then
        return false, pos + 1
    end
    return nil, "unexpected '" .. c .. "'"
end

---------------------------------------------------------------------------
-- Base64 (so the string has no "|" or line breaks for the chat/edit boxes to mangle)
---------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_INDEX = {}
for i = 1, 64 do B64_INDEX[B64:byte(i)] = i - 1 end

local function Encode(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = data:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
            .. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
    end
    return table.concat(out)
end

local function Decode(text)
    text = text:gsub("[^%w%+/=]", "")
    if #text % 4 ~= 0 then return nil end
    local out = {}
    for i = 1, #text, 4 do
        local n, pad = 0, 0
        for j = 0, 3 do
            local byte = text:byte(i + j)
            local v = B64_INDEX[byte]
            if byte == 61 then pad = pad + 1; v = 0       -- "="
            elseif v == nil or pad > 0 then return nil end
            n = n * 64 + v
        end
        local a, b, c = math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
        if pad == 0 then out[#out + 1] = string.char(a, b, c)
        elseif pad == 1 then out[#out + 1] = string.char(a, b)
        elseif pad == 2 then out[#out + 1] = string.char(a)
        else return nil end
    end
    return table.concat(out)
end

---------------------------------------------------------------------------
-- Build / read the payload
---------------------------------------------------------------------------
local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, val in pairs(v) do t[k] = Copy(val) end
    return t
end

local function LayoutData(db)
    return { pos = Copy(db.pos), scale = Copy(db.scale), minimapAngle = db.minimap.angle }
end

-- scope: "layout" | "all"
function ns.ExportSettings(scope)
    local db = ns.DB()
    local payload = { v = 1, scope = scope }
    if scope == "all" then
        local data = {}
        for k, v in pairs(db) do
            if ns.DEFAULTS[k] ~= nil and not SKIP_ALL[k] then data[k] = Copy(v) end
        end
        payload.data = data
    else
        payload.scope = "layout"
        payload.data = LayoutData(db)
    end
    local out = {}
    Serialize(payload, out, 0)
    return PREFIX .. Encode(table.concat(out))
end

-- returns payload  or  nil, errorText
local function Read(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "Paste an export string first." end
    if text:sub(1, #PREFIX) ~= PREFIX then return nil, "Not a Hunter Helper export string." end
    local raw = Decode(text:sub(#PREFIX + 1))
    if not raw then return nil, "The string is damaged (bad characters or cut off)." end
    local p, err = Parse(raw, 1, 0)
    if p == nil then return nil, "The string is damaged (" .. tostring(err) .. ")." end
    if type(p) ~= "table" or type(p.data) ~= "table" then return nil, "The string holds no settings." end
    if p.v ~= 1 then return nil, "Made by a newer Hunter Helper: update the addon first." end
    if p.scope ~= "layout" and p.scope ~= "all" then return nil, "Unknown export type." end
    return p
end

-- Only element keys this addon has, with numeric values; scales clamped like the sliders.
local function CleanLayout(data)
    local pos, scale = {}, {}
    if type(data.pos) == "table" then
        for k, p in pairs(data.pos) do
            if ns.IsElement(k) and type(p) == "table" and type(p[1]) == "number" and type(p[2]) == "number" then
                pos[k] = { p[1], p[2] }
            end
        end
    end
    if type(data.scale) == "table" then
        for k, s in pairs(data.scale) do
            if type(k) == "string" and type(s) == "number" then
                scale[k] = math.max(ns.MIN_SCALE, math.min(ns.MAX_SCALE, s))
            end
        end
    end
    local angle = type(data.minimapAngle) == "number" and (data.minimapAngle % 360) or nil
    return pos, scale, angle
end

-- Keep the imported value only where its type matches the default's; sub-tables merge key
-- by key, so a setting added in a later version keeps its default.
local function MergeTyped(dst, src, def)
    for k, v in pairs(src) do
        local d = def and def[k]
        if d == nil then
            dst[k] = Copy(v)   -- not in the defaults (e.g. tribute key / drink): take it as is
        elseif type(d) == "table" then
            if type(v) == "table" then
                if type(dst[k]) ~= "table" then dst[k] = {} end
                -- tables keyed by the user (positions, slots, categories) are replaced whole
                if next(d) == nil then dst[k] = Copy(v) else MergeTyped(dst[k], v, d) end
            end
        elseif type(v) == type(d) then
            dst[k] = v
        end
    end
end

local function ApplyLayoutData(pos, scale, angle)
    local db = ns.DB()
    db.pos = pos
    for k, s in pairs(scale) do db.scale[k] = s end
    if angle then db.minimap.angle = angle end
    ns.ApplyLayout()
    ns.Evaluate()
    if ns.PlaceMinimapButton then ns.PlaceMinimapButton() end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

local function ApplyAll(data)
    local db = ns.DB()
    for k, v in pairs(data) do
        local d = ns.DEFAULTS[k]
        if d ~= nil and not SKIP_ALL[k] then
            if type(d) == "table" then
                if type(v) == "table" then
                    if next(d) == nil then db[k] = Copy(v)         -- pos
                    else
                        if type(db[k]) ~= "table" then db[k] = {} end
                        MergeTyped(db[k], v, d)
                    end
                end
            elseif type(v) == type(d) then
                db[k] = v
            end
        end
    end
    -- positions / sizes still go through the checks above
    local pos, scale = CleanLayout({ pos = db.pos, scale = db.scale })
    db.pos, db.scale = pos, scale
    ReloadUI()
end

---------------------------------------------------------------------------
-- Confirm popup
---------------------------------------------------------------------------
StaticPopupDialogs["HUNTERHELPER_IMPORT"] = {
    text = "%s",
    button1 = ACCEPT or "Accept",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, payload)
        if InCombatLockdown() then ns.Print("Can't import in combat.") return end
        if payload.scope == "all" then
            ApplyAll(payload.data)
        else
            ApplyLayoutData(CleanLayout(payload.data))
            ns.Print("Layout imported.")
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- returns true when the confirm popup was shown
function ns.ImportSettings(text)
    if InCombatLockdown() then return false, "Can't import in combat." end
    local p, err = Read(text)
    if not p then return false, err end
    local msg
    if p.scope == "all" then
        msg = "Hunter Helper: import ALL settings?\n\nThis replaces your current settings, "
            .. "positions and custom bar, then reloads the UI."
    else
        local n = 0
        for _ in pairs(CleanLayout(p.data)) do n = n + 1 end
        msg = "Hunter Helper: import the layout?\n\nThis moves and resizes your bars and "
            .. "elements (" .. n .. " saved positions). Other settings stay as they are."
    end
    local dlg = StaticPopup_Show("HUNTERHELPER_IMPORT", msg, nil, p)
    return dlg ~= nil, dlg and nil or "Couldn't open the confirm dialog."
end

---------------------------------------------------------------------------
-- Dialog: one big edit box. Export fills it and selects the text (Ctrl+C to copy);
-- paste a string and press Import.
---------------------------------------------------------------------------
local dialog

local function CreateDialog()
    local ok, f = pcall(CreateFrame, "Frame", "HunterHelperImportExport", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", "HunterHelperImportExport", UIParent)
        local fbg = f:CreateTexture(nil, "BACKGROUND")
        fbg:SetAllPoints()
        fbg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
        local x = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        x:SetPoint("TOPRIGHT", 2, 2)
    end
    f:SetSize(520, 340)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()
    tinsert(UISpecialFrames, "HunterHelperImportExport")   -- Esc closes it

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Hunter Helper - import / export settings")

    local help = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", 14, -32)
    help:SetWidth(490)
    help:SetJustifyH("LEFT")
    help:SetText("Export: press a button, then Ctrl+C to copy the text. "
        .. "Import: paste a string (Ctrl+V) and press Import.")

    local scroll = CreateFrame("ScrollFrame", "HunterHelperImportExportScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -54)
    scroll:SetPoint("BOTTOMRIGHT", -34, 66)
    local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", scroll, -4, 4)
    bg:SetPoint("BOTTOMRIGHT", scroll, 24, -4)
    bg:SetColorTexture(0, 0, 0, 0.5)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(460)
    edit:SetHeight(200)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    edit:SetScript("OnTextChanged", function(self, user) if user then f.status:SetText("") end end)
    scroll:SetScrollChild(edit)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() edit:SetFocus() end)
    f.edit = edit

    local status = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    status:SetPoint("BOTTOMLEFT", 16, 44)
    status:SetWidth(490)
    status:SetJustifyH("LEFT")
    f.status = status

    local function Btn(label, x, width, onClick, tip)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetPoint("BOTTOMLEFT", x, 14)
        b:SetText(label)
        b:SetScript("OnClick", onClick)
        if tip then
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(label)
                GameTooltip:AddLine(tip, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        return b
    end
    Btn("Export layout", 14, 120, function() ns.ShowImportExport("layout") end,
        "Positions and sizes of all bars and elements, and the minimap button's place.")
    Btn("Export all", 140, 120, function() ns.ShowImportExport("all") end,
        "Every setting: warnings, bars, custom bar slots, tribute key and drink, layout.")
    Btn("Import", 266, 120, function()
        local ok, err = ns.ImportSettings(edit:GetText())
        if ok then
            status:SetText("")
        else
            status:SetText("|cffff6060" .. tostring(err) .. "|r")
        end
    end, "Import the pasted string. You get a confirm first; importing everything reloads the UI.")
    Btn("Close", 392, 110, function() f:Hide() end)
    return f
end

-- mode: "layout" | "all" -> fill with that export; nil / "import" -> empty box for pasting
function ns.ShowImportExport(mode)
    if not ns.DB() then return end
    dialog = dialog or CreateDialog()
    dialog:Show()
    local edit = dialog.edit
    if mode == "layout" or mode == "all" then
        edit:SetText(ns.ExportSettings(mode))
        dialog.status:SetText(mode == "all" and "|cff80ff80All settings exported.|r Ctrl+C to copy."
            or "|cff80ff80Layout exported.|r Ctrl+C to copy.")
        edit:SetFocus()
        edit:HighlightText()
    else
        edit:SetText("")
        dialog.status:SetText("Paste an export string (Ctrl+V), then press Import.")
        edit:SetFocus()
    end
end
