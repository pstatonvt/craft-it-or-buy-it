local ADDON_NAME, ns = ...

-- Windows and everything you see: the main window (three modes), the detail pane, basket and
-- character pickers, options, the Settings page, the minimap button, the line on item
-- tooltips, and the button on the profession window.

local db = ns.db
local ADDON_TITLE = ns.ADDON_TITLE
local C_ACCENT, C_DIM, C_GOOD, C_WARN, C_BAD = ns.C_ACCENT, ns.C_DIM, ns.C_GOOD, ns.C_WARN, ns.C_BAD
local IsNumber, Call, Str, Safe, Print = ns.IsNumber, ns.Call, ns.Str, ns.Safe, ns.Print
local Money, ItemName, ShiftDown = ns.Money, ns.ItemName, ns.ShiftDown

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\media\\"
local FLAT = "Interface\\Buttons\\WHITE8x8"
local QUESTION_ICON = ns.QUESTION_ICON

local ACCENT = { 1.00, 0.49, 0.04 }
local DANGER = { 0.85, 0.25, 0.25 }
local PANEL_BG = { 0.06, 0.06, 0.07, 0.97 }
local PANEL_BORDER = { 0, 0, 0, 1 }
local HEADER_BG = { 0.10, 0.10, 0.12, 1 }
local WIDGET_BG = { 0.13, 0.13, 0.15, 1 }
local WIDGET_BORDER = { 0.30, 0.30, 0.32, 1 }
local ROW_BG = { 0.09, 0.09, 0.10, 1 }
local TEXT_MAIN = { 0.92, 0.92, 0.92 }
local TEXT_DIM = { 0.58, 0.58, 0.62 }

local DIFF_COLOR = {
    optimal = { 1.00, 0.50, 0.25 }, difficult = { 1.00, 0.50, 0.25 },
    medium = { 1.00, 1.00, 0.00 }, easy = { 0.25, 0.75, 0.25 }, trivial = { 0.50, 0.50, 0.50 },
}

-------------------------------------------------------------------------------
-- UI helpers (the house style, shared with Waylaid Crate Costs)
-------------------------------------------------------------------------------
local function SetTexColor(tex, c, a)
    tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end

local function AddBackdrop(frame, bgColor, borderColor)
    local border = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    border:SetAllPoints(frame)
    SetTexColor(border, borderColor)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    SetTexColor(bg, bgColor)
    return bg, border
end

local function CreateText(parent, size, color, justify, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, flags or "")
    fs:SetTextColor(color[1], color[2], color[3])
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function ShowTooltip(owner, text)
    if not text then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function CreateFlatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.bgTex, b.borderTex = AddBackdrop(b, WIDGET_BG, PANEL_BORDER)
    b.label = CreateText(b, 11, TEXT_MAIN, "CENTER")
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.label:SetText(text)
    b.hoverColor = ACCENT
    b.restColor = PANEL_BORDER
    b:SetScript("OnEnter", function(self)
        if self:IsEnabled() then SetTexColor(self.borderTex, self.hoverColor) end
        ShowTooltip(self, self.tooltip)
    end)
    b:SetScript("OnLeave", function(self)
        SetTexColor(self.borderTex, self.restColor)
        GameTooltip:Hide()
    end)
    b:SetScript("OnMouseDown", function(self)
        if self:IsEnabled() then self.label:SetPoint("CENTER", self, "CENTER", 1, -1) end
    end)
    b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", self, "CENTER", 0, 0) end)
    function b:SetActive(on)
        self.restColor = on and ACCENT or PANEL_BORDER
        SetTexColor(self.borderTex, self.restColor)
        SetTexColor(self.bgTex, on and HEADER_BG or WIDGET_BG)
    end
    function b:SetUsable(on)
        self:SetEnabled(on)
        local c = on and TEXT_MAIN or TEXT_DIM
        self.label:SetTextColor(c[1], c[2], c[3])
    end
    return b
end

local function CreateSectionHeader(parent, text, y)
    local fs = CreateText(parent, 10, ACCENT)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, y)
    fs:SetText(string.upper(text))
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
    line:SetColorTexture(1, 1, 1, 0.08)
    return fs
end

-- A flat checkbox. Its label, tooltip (self.tooltip) and whether it can be used can change.
local function CreateCheckbox(parent, label, getter, setter, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(120, 18)
    local box = CreateFrame("Frame", nil, b)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", b, "LEFT", 0, 0)
    local _, border = AddBackdrop(box, WIDGET_BG, WIDGET_BORDER)
    local mark = box:CreateTexture(nil, "ARTWORK")
    mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    SetTexColor(mark, ACCENT)
    local text = CreateText(b, 11, TEXT_MAIN)
    text:SetPoint("LEFT", box, "RIGHT", 8, 0)
    b.label = text
    b.tooltip = tooltip
    b.getter, b.setter = getter, setter
    function b:SetLabel(t)
        text:SetText(t)
        self:SetWidth(14 + 8 + math.ceil(text:GetStringWidth()) + 4)
    end
    function b:SetUsable(on)
        self:SetEnabled(on)
        local c = on and TEXT_MAIN or TEXT_DIM
        text:SetTextColor(c[1], c[2], c[3])
        mark:SetAlpha(on and 1 or 0.35)
    end
    function b:Refresh() mark:SetShown(self.getter() and true or false) end
    b:SetScript("OnClick", function(self)
        self.setter(not self.getter())
        self:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        SetTexColor(border, ACCENT)
        ShowTooltip(self, self.tooltip)
    end)
    b:SetScript("OnLeave", function()
        SetTexColor(border, WIDGET_BORDER)
        GameTooltip:Hide()
    end)
    b:SetLabel(label)
    b:Refresh()
    return b
end

local function CreateSlider(parent, label, minV, maxV, step, formatter, getter, setter, tooltip)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(190, 34)
    holder:EnableMouse(true)
    holder:SetScript("OnEnter", function(self) ShowTooltip(self, tooltip) end)
    holder:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local title = CreateText(holder, 11, TEXT_DIM)
    title:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    title:SetText(label)
    local valueText = CreateText(holder, 11, TEXT_MAIN, "RIGHT")
    valueText:SetPoint("TOPRIGHT", holder, "TOPRIGHT", 0, 0)

    local s = CreateFrame("Slider", nil, holder)
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(14)
    s:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
    s:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 0, 0)
    s:SetHitRectInsets(0, 0, -4, -4)

    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetHeight(4)
    track:SetPoint("LEFT", s, "LEFT", 0, 0)
    track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
    track:SetColorTexture(0.20, 0.20, 0.22, 1)

    s:SetThumbTexture(FLAT)
    local thumb = s:GetThumbTexture()
    thumb:SetSize(8, 14)
    thumb:SetVertexColor(0.95, 0.95, 0.95, 1)
    thumb:SetDrawLayer("OVERLAY")

    local fill = s:CreateTexture(nil, "ARTWORK")
    fill:SetHeight(4)
    fill:SetPoint("LEFT", track, "LEFT", 0, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    SetTexColor(fill, ACCENT)

    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end

    local function Snap(v)
        return math.floor((v - minV) / step + 0.5) * step + minV
    end

    s:SetScript("OnValueChanged", function(_, v)
        if not IsNumber(v) then return end
        v = Snap(v)
        valueText:SetText(formatter(v))
        if math.abs(v - getter()) > step / 10 then setter(v) end
    end)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(math.min(maxV, math.max(minV, self:GetValue() + delta * step)))
    end)
    holder.slider = s

    function holder:Refresh()
        s:SetValue(getter())
        valueText:SetText(formatter(getter()))
    end
    holder:Refresh()
    return holder
end

-- Positions are stored as { point, relativePoint, x, y } against UIParent.
local function ApplyFramePosition(frame, key, point, x, y)
    frame:ClearAllPoints()
    local p = db[key]
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint(point, UIParent, point, x, y)
    end
end

local function SaveFramePosition(frame, key)
    local x, y = frame:GetLeft(), frame:GetTop()
    if not x or not y then return end
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    db[key] = { "TOPLEFT", "BOTTOMLEFT", x * scale, y * scale }
end

-- A dark window with a title bar that drags it; Esc closes it.
local function CreateWindow(name, w, h, positionKey, defaultX, defaultY, subtitleText)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(w, h)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    f:EnableMouse(true)
    f:Hide()
    AddBackdrop(f, PANEL_BG, PANEL_BORDER)
    if UISpecialFrames then table.insert(UISpecialFrames, name) end
    ApplyFramePosition(f, positionKey, "CENTER", defaultX, defaultY)

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    bar:SetHeight(32)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        SaveFramePosition(f, positionKey)
        ApplyFramePosition(f, positionKey, "CENTER", defaultX, defaultY)
    end)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints(bar)
    SetTexColor(barBg, HEADER_BG)
    local line = bar:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    SetTexColor(line, ACCENT, 0.8)

    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(MEDIA .. "icon")
    logo:SetSize(20, 20)
    logo:SetPoint("LEFT", bar, "LEFT", 8, 0)
    local title = CreateText(bar, 14, ACCENT)
    title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    title:SetText(ADDON_TITLE)
    if subtitleText then
        local sub = CreateText(bar, 11, TEXT_DIM)
        sub:SetPoint("LEFT", title, "RIGHT", 6, -1)
        sub:SetText(subtitleText)
    end

    local close = CreateFlatButton(bar, "X", 20, 20)
    close:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    close.hoverColor = DANGER
    close:SetScript("OnClick", function() f:Hide() end)
    f.closeButton = close
    f.titleBar = bar
    return f
end

function ns.GetVersion()
    local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return Str(Call(fn, ADDON_NAME, "Version"))
end

-- Item (or enchant spell) tooltip for a recipe or ingredient.
local function ShowItemTooltip(owner, itemID, spellID)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = false
    if itemID then ok = pcall(GameTooltip.SetItemByID, GameTooltip, itemID) end
    if not ok and spellID then ok = pcall(GameTooltip.SetSpellByID, GameTooltip, spellID) end
    if ok then GameTooltip:Show() else GameTooltip:Hide() end
end

local function InsertLink(itemID)
    local link = itemID and ns.ItemLink(itemID)
    if link and type(ChatEdit_InsertLink) == "function" then pcall(ChatEdit_InsertLink, link) end
end

local STAR_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local STAR_TIP = "Favorite: always listed at the top, even when a filter would hide it.\n" ..
    "Right-clicking a recipe does the same."

-- A star button: gold when on, a faint grey copy of itself when off.
local function CreateStar(parent, size, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints(b)
    b.tex:SetTexture(STAR_TEXTURE)
    function b:SetOn(on)
        self.on = on and true or false
        if self.tex.SetDesaturated then self.tex:SetDesaturated(not self.on) end
        self.tex:SetAlpha(self.on and 1 or (self.hover and 0.6 or 0.18))
    end
    b:SetScript("OnClick", function(self) onClick(self) end)
    b:SetScript("OnEnter", function(self)
        self.hover = true
        self:SetOn(self.on)
        ShowTooltip(self, (self.on and "Remove from favorites.\n\n" or "Add to favorites.\n\n") .. STAR_TIP)
    end)
    b:SetScript("OnLeave", function(self)
        self.hover = false
        self:SetOn(self.on)
        GameTooltip:Hide()
    end)
    b:SetOn(false)
    return b
end

-- A small list that pops up above `anchor`, closed by clicking the anchor again.
local function CreatePopup(parent, width)
    local p = CreateFrame("Frame", nil, parent)
    p:SetWidth(width)
    p:SetFrameLevel(parent:GetFrameLevel() + 30)
    p:EnableMouse(true)
    AddBackdrop(p, PANEL_BG, WIDGET_BORDER)
    p:Hide()
    return p
end

-------------------------------------------------------------------------------
-- Main window
-------------------------------------------------------------------------------
local WIN_W = 820
local LIST_X, LIST_TOP, LIST_W = 12, -126, 496
local ROW_H = 22
local DETAIL_X = LIST_X + LIST_W + 18
local DETAIL_W = WIN_W - DETAIL_X - 12
local MAX_DETAIL_LINES = 8
local function WindowHeight(rows) return 190 + rows * ROW_H end

local MODE_NAMES = { compare = "Craft vs Buy", profit = "Profit", level = "Leveling" }
local MODE_TIPS = {
    compare = "Is it cheaper to buy the ingredients and craft it, or to buy it finished?",
    profit = "What you'd make selling it on the auction house (after the 5% cut) minus what it costs to craft.\nDeposits aren't counted.",
    level = "Recipes that still give skill points, cheapest per point first.\n" ..
        "Orange always gives a point; yellow (about 75%) and green (about 25%) are estimates.",
}

-- Columns per mode: key (sort), label, x, width, justify, tooltip.
local COLUMNS = {
    compare = {
        { key = "name", label = "Item", tip = "Sort by name." },
        { key = "craft", label = "Craft (each)", tip = "What one costs to make: ingredients at the cheapest price you can get them,\ndivided by how many one craft makes." },
        { key = "buy", label = "Buy (each)", tip = "The finished item's lowest auction price, or a vendor's price when a vendor sells it for less." },
        { key = "verdict", label = "Verdict", tip = "Which is cheaper and by how much per item.\nSorted: best to craft first, then about even, then buy." },
    },
    profit = {
        { key = "name", label = "Item", tip = "Sort by name." },
        { key = "craft", label = "Craft (each)", tip = "What one costs to make." },
        { key = "sell", label = "Sells for", tip = "The lowest auction price, minus the auction house's 5% cut." },
        { key = "profit", label = "Profit (each)", tip = "Sells for minus craft cost, and as a % of the craft cost.\nDeposits aren't counted." },
    },
    level = {
        { key = "name", label = "Recipe", tip = "Sort by name." },
        { key = "craft", label = "Per craft", tip = "What one craft costs (all its ingredients)." },
        { key = "chance", label = "Skill-up", tip = "The recipe's color the last time you opened the profession window,\nand the usual chance of a point: orange 100%, yellow about 75%, green about 25%." },
        { key = "perpoint", label = "Per point", tip = "Cost per craft divided by the chance of a point: what a skill point costs on average." },
    },
}
local COLUMN_POS = {
    { x = 47, w = 130, justify = "LEFT" }, { x = 188, w = 86, justify = "RIGHT" },
    { x = 278, w = 86, justify = "RIGHT" }, { x = 374, w = 116, justify = "LEFT" },
}

local mainWindow, options
local RefreshOptions, UpdateMinimapButton, OpenOptions, ShowWindow

local function CreateRow(f, i)
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(ROW_H - 2)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X, LIST_TOP - (i - 1) * ROW_H)
    r:SetWidth(LIST_W)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.bg, r.border = AddBackdrop(r, ROW_BG, PANEL_BORDER)
    r.diff = r:CreateTexture(nil, "ARTWORK")
    r.diff:SetPoint("TOPLEFT", r, "TOPLEFT", 1, -1)
    r.diff:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 1, 1)
    r.diff:SetWidth(3)
    r.star = CreateStar(r, 14, function()
        if r.entry then f:ToggleFavorite(r.entry) end
    end)
    r.star:SetPoint("LEFT", r, "LEFT", 7, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", r, "LEFT", 25, 0)
    r.name = CreateText(r, 11, TEXT_MAIN)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetWidth(140)
    r.name:SetWordWrap(false)
    -- Columns 2-4 (named for Craft vs Buy; other modes put their own values in them).
    r.craft = CreateText(r, 11, TEXT_MAIN, "RIGHT")
    r.craft:SetPoint("RIGHT", r, "LEFT", 274, 0)
    r.craft:SetWidth(86)
    r.buy = CreateText(r, 11, TEXT_MAIN, "RIGHT")
    r.buy:SetPoint("RIGHT", r, "LEFT", 364, 0)
    r.buy:SetWidth(86)
    r.verdict = CreateText(r, 11, TEXT_MAIN)
    r.verdict:SetPoint("LEFT", r, "LEFT", 374, 0)
    r.verdict:SetWidth(LIST_W - 378)
    r.verdict:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        SetTexColor(self.border, ACCENT)
        if self.entry then ShowItemTooltip(self, self.entry.recipe.item, self.entry.recipe.spell) end
    end)
    r:SetScript("OnLeave", function(self)
        SetTexColor(self.border, self.selected and ACCENT or PANEL_BORDER)
        GameTooltip:Hide()
    end)
    r:SetScript("OnClick", function(self, button)
        if not self.entry then return end
        if button == "RightButton" then
            f:ToggleFavorite(self.entry)
            return
        end
        if ShiftDown() then
            InsertLink(self.entry.recipe.item)
            return
        end
        f.selected = ns.EntryID(self.entry)
        f.force = nil
        f.amount = 1
        f:Draw()
    end)
    r:Hide()
    return r
end

local function CreateDetailLine(parent, i)
    local l = CreateFrame("Button", nil, parent)
    l:SetHeight(18)
    l:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -54 - (i - 1) * 19)
    l:SetPoint("RIGHT", parent, "RIGHT", -10, 0)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(14, 14)
    l.icon:SetPoint("LEFT", l, "LEFT", 0, 0)
    l.text = CreateText(l, 11, TEXT_MAIN)
    l.text:SetPoint("LEFT", l.icon, "RIGHT", 5, 0)
    l.text:SetWidth(DETAIL_W - 120)
    l.text:SetWordWrap(false)
    l.cost = CreateText(l, 11, TEXT_MAIN, "RIGHT")
    l.cost:SetPoint("RIGHT", l, "RIGHT", 0, 0)
    l.cost:SetWidth(96)
    l:SetScript("OnEnter", function(self)
        if not self.id then return end
        ShowItemTooltip(self, self.id)
        if self.note then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(self.note, ACCENT[1], ACCENT[2], ACCENT[3], true)
            GameTooltip:Show()
        end
    end)
    l:SetScript("OnLeave", function() GameTooltip:Hide() end)
    l:SetScript("OnClick", function(self) if ShiftDown() then InsertLink(self.id) end end)
    l:Hide()
    return l
end

local SOURCE_TAG = {
    ah = C_DIM .. "AH|r", vendor = C_DIM .. "vendor|r", craft = C_GOOD .. "craft|r", yours = C_GOOD .. "yours|r",
}

local function SourceNote(line)
    if line.source == "craft" and line.recipe then
        return "Cheaper to make yourself (" .. line.recipe.name .. ") than to buy."
    elseif line.source == "yours" then
        return "Can't be bought, but you have enough."
    elseif line.source == "bound" then
        return "Soulbound or quest item: it can't be bought."
    elseif line.source == "none" then
        return "No price: it hasn't been seen on the auction house, and no vendor price is known.\n" ..
            "If a vendor sells it, open that vendor once."
    elseif line.source == "vendor" then
        return "Bought from a vendor."
    end
    return nil
end

local function CreateDetail(f)
    local d = CreateFrame("Frame", nil, f)
    d:SetPoint("TOPLEFT", f, "TOPLEFT", DETAIL_X, LIST_TOP + 22)
    d:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 46)
    AddBackdrop(d, ROW_BG, PANEL_BORDER)

    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(32, 32)
    d.icon:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -10)
    local iconBtn = CreateFrame("Button", nil, d)
    iconBtn:SetAllPoints(d.icon)
    iconBtn:SetScript("OnEnter", function(self)
        if d.entry then ShowItemTooltip(self, d.entry.recipe.item, d.entry.recipe.spell) end
    end)
    iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    iconBtn:SetScript("OnClick", function() if d.entry and ShiftDown() then InsertLink(d.entry.recipe.item) end end)
    d.star = CreateStar(d, 18, function()
        if d.entry then f:ToggleFavorite(d.entry) end
    end)
    d.star:SetPoint("TOPRIGHT", d, "TOPRIGHT", -10, -10)
    d.title = CreateText(d, 13, TEXT_MAIN)
    d.title:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 8, -1)
    d.title:SetPoint("RIGHT", d.star, "LEFT", -6, 0)
    d.title:SetWordWrap(false)
    d.sub = CreateText(d, 10, TEXT_DIM)
    d.sub:SetPoint("BOTTOMLEFT", d.icon, "BOTTOMRIGHT", 8, 1)
    d.sub:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    d.sub:SetWordWrap(false)

    d.lines = {}
    for i = 1, MAX_DETAIL_LINES do d.lines[i] = CreateDetailLine(d, i) end
    d.more = CreateText(d, 10, TEXT_DIM)

    d.summary = CreateText(d, 11, TEXT_MAIN)
    d.summary:SetSpacing(4)
    d.verdict = CreateText(d, 12, TEXT_MAIN)
    d.verdict:SetSpacing(2)
    d.notes = CreateText(d, 10, TEXT_DIM)
    d.notes:SetSpacing(3)
    d.notes:SetJustifyV("TOP")

    -- Amount, basket and shopping list along the bottom of the pane.
    d.amountLabel = CreateText(d, 11, TEXT_DIM)
    d.amountLabel:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 10, 43)
    d.amountLabel:SetText("Amount")
    local minus = CreateFlatButton(d, "-", 20, 20)
    minus:SetPoint("LEFT", d.amountLabel, "RIGHT", 8, 0)
    minus.tooltip = "Fewer (Shift: 10 fewer)."
    d.amountText = CreateText(d, 12, TEXT_MAIN, "CENTER")
    d.amountText:SetPoint("LEFT", minus, "RIGHT", 2, 0)
    d.amountText:SetWidth(30)
    local plus = CreateFlatButton(d, "+", 20, 20)
    plus:SetPoint("LEFT", d.amountText, "RIGHT", 2, 0)
    plus.tooltip = "More (Shift: 10 more)."
    local function Step(delta)
        f.amount = math.max(1, math.min(200, (f.amount or 1) + delta * (ShiftDown() and 10 or 1)))
        f:Draw()
    end
    minus:SetScript("OnClick", function() Step(-1) end)
    plus:SetScript("OnClick", function() Step(1) end)
    d.basket = CreateFlatButton(d, "Add to basket", 112, 22)
    d.basket:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 10, 10)
    d.basket:SetScript("OnClick", function()
        if d.entry and ns.BasketAdd(d.entry, f.amount or 1) then
            Print("added " .. (f.amount or 1) .. " " .. ns.DisplayName(d.entry) .. " to the basket (" .. #db.basket ..
                (#db.basket == 1 and " recipe)." or " recipes)."))
            f:RefreshBasket()
        end
    end)
    d.shop = CreateFlatButton(d, "Shopping list", 104, 22)
    d.shop:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -10, 10)
    d.shop:SetScript("OnClick", function()
        if d.entry then Safe(ns.ShopFor, d.entry, f.amount or 1) end
    end)
    d.amountWidgets = { d.amountLabel, minus, d.amountText, plus, d.shop, d.basket }

    d.empty = CreateText(d, 11, TEXT_DIM, "CENTER")
    d.empty:SetPoint("CENTER", d, "CENTER", 0, 20)
    d.empty:SetWidth(DETAIL_W - 30)
    d.empty:SetText("Click a recipe to see what goes into it, where each price comes from, " ..
        "and to make a shopping list.\n\nClick the star (or right-click a recipe) to keep it at the top.")

    local function Place(fs, y)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", d, "TOPLEFT", 10, y)
        fs:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    end

    function d:Show_(e, amount)
        self.entry = e
        local showing = e ~= nil
        self.empty:SetShown(not showing)
        for _, w in ipairs(self.amountWidgets) do w:SetShown(showing) end
        for _, w in ipairs({ self.icon, self.star, self.title, self.sub, self.summary, self.verdict, self.notes }) do
            w:SetShown(showing)
        end
        if not showing then
            for _, l in ipairs(self.lines) do l:Hide() end
            self.more:Hide()
            return
        end
        local r = e.recipe
        local self_ = ns.IsViewingSelf()
        self.star:SetOn(e.fav)
        self.icon:SetTexture(r.item and ns.ItemIcon(r.item) or QUESTION_ICON)
        self.title:SetText(r.item and ns.ColoredName(r.item, r.name) or r.name)
        local sub = e.prof .. "  ·  " .. ns.MadeText(r)
        if r.item and r.name ~= ItemName(r.item, r.name) then sub = sub .. "  ·  " .. r.name end
        self.sub:SetText(sub)

        -- Ingredients
        local stale = false
        local shown = math.min(#e.lines, MAX_DETAIL_LINES)
        if #e.lines > MAX_DETAIL_LINES then shown = MAX_DETAIL_LINES - 1 end
        for i, l in ipairs(self.lines) do
            local line = i <= shown and e.lines[i]
            if line then
                l.id = line.id
                l.icon:SetTexture(ns.ItemIcon(line.id))
                local text = line.n .. "x " .. ItemName(line.id, line.name)
                if line.usedOwn and line.usedOwn > 0 then text = text .. C_DIM .. "  (have " .. line.usedOwn .. ")|r" end
                l.text:SetText(text)
                local cost
                if line.cost then
                    cost = Money(line.cost, true) .. " " .. (SOURCE_TAG[line.source] or "")
                elseif line.source == "bound" then
                    cost = C_BAD .. "soulbound|r"
                else
                    cost = C_DIM .. "no price|r"
                end
                if line.age and line.age >= db.staleDays then
                    cost = C_WARN .. "*|r" .. cost
                    stale = true
                end
                l.cost:SetText(cost)
                l.note = SourceNote(line)
                l:Show()
            else
                l.id, l.note = nil, nil
                l:Hide()
            end
        end
        local y = -54 - shown * 19
        if #e.lines > shown then
            Place(self.more, y - 2)
            self.more:SetText("+" .. (#e.lines - shown) .. " more ingredients (counted in the cost)")
            self.more:Show()
            y = y - 19
        else
            self.more:Hide()
        end
        y = y - 8

        -- Costs
        local s = {}
        local made = e.made ~= 1 and (C_DIM .. " (" .. string.format("%.1f", e.made):gsub("%.0$", "") .. " made per craft)|r") or ""
        s[#s + 1] = "Craft (each): " .. (e.craftUnit and Money(e.craftUnit) or (C_DIM .. "?|r")) .. made
        if r.item and e.kind ~= "craftonly" then
            local buy = e.buyUnit and Money(e.buyUnit) or (C_DIM .. "not on the AH|r")
            if e.buySource == "vendor" then buy = buy .. C_DIM .. " (vendor)|r" end
            if e.buyAge and e.buyAge >= db.staleDays then buy = buy .. C_WARN .. " (" .. e.buyAge .. "d old)|r" end
            s[#s + 1] = "Buy (each): " .. buy
            if e.sellUnit then
                s[#s + 1] = "Sells for: " .. Money(e.sellUnit) .. C_DIM .. " after the cut|r" ..
                    (e.profit and ("   " .. ns.SignedMoney(e.profit)) or "")
            end
        end
        if e.chance then
            s[#s + 1] = "Skill-up: " .. ns.ChanceText(e) ..
                (e.perPoint and ("   " .. Money(e.perPoint) .. C_DIM .. " per point|r") or "")
        end
        Place(self.summary, y)
        self.summary:SetText(table.concat(s, "\n"))
        y = y - #s * 16 - 6

        Place(self.verdict, y)
        self.verdict:SetText(ns.VerdictLong(e))
        y = y - 34

        -- Notes
        local notes = {}
        if e.cdLeft then
            notes[#notes + 1] = C_WARN .. "On cooldown: " .. ns.Duration(e.cdLeft) .. " left.|r"
        elseif r.cd then
            notes[#notes + 1] = "Has a cooldown."
        end
        if e.canMake and e.canMake > 0 then
            notes[#notes + 1] = C_GOOD .. "You have enough for " .. e.canMake .. ".|r"
        end
        local others = ns.OtherCrafters(e)
        if #others > 0 then
            local names = {}
            for i, o in ipairs(others) do
                if i > 3 then names[#names + 1] = "+" .. (#others - 3); break end
                names[#names + 1] = (o.who == ns.PlayerKey() and "you" or ns.ShortName(o.who)) ..
                    (o.rank and (" (" .. o.rank .. ")") or "")
            end
            notes[#notes + 1] = (e.any and "Made by: " or "Also made by: ") .. table.concat(names, ", ")
        end
        if e.any then
            notes[#notes + 1] = "For a crafter with " .. e.prof .. ((r.skill or 0) > 0 and (" " .. r.skill) or "") ..
                ". Postage and tips aren't counted."
        end
        if not self_ then notes[#notes + 1] = "\"You have\" counts are this character's bags." end
        if stale then notes[#notes + 1] = C_WARN .. "*|r price last seen " .. db.staleDays .. "+ days ago" end
        if db.supplyWarning and e.supply and e.supply < amount and (e.kind == "buy" or e.kind == "even") then
            notes[#notes + 1] = "Only " .. e.supply .. " were listed on the last scan."
        end
        if db.useOwned then notes[#notes + 1] = "Ingredients you have count as free (Options)." end
        self.notes:ClearAllPoints()
        self.notes:SetPoint("TOPLEFT", self, "TOPLEFT", 10, y)
        self.notes:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -10, 70)
        self.notes:SetText(table.concat(notes, "\n"))

        self.amountText:SetText(tostring(amount))
        local api = ns.AuctionatorAPI()
        local canShop = api ~= nil and type(api.CreateShoppingList) == "function" and e.kind ~= "blocked"
        self.shop:SetUsable(canShop)
        self.basket:SetUsable(e.kind ~= "blocked")
        self.basket.tooltip = "Add " .. amount .. " " .. ns.DisplayName(e) .. " to the basket.\n" ..
            "The basket makes one shopping list for several recipes (button at the bottom of the window)."
        local name = ns.DisplayName(e)
        if r.item and (e.kind == "buy" or e.kind == "even") then
            self.shop.tooltip = "Make an Auctionator shopping list called \"" .. ns.SHOPPING_LIST_NAME .. "\" with " ..
                amount .. " " .. name .. ", minus what's in your bags.\nIt replaces the list from last time."
        else
            self.shop.tooltip = "Make an Auctionator shopping list called \"" .. ns.SHOPPING_LIST_NAME ..
                "\" with the ingredients for " .. amount .. " " .. name ..
                ", minus what's in your bags.\nIngredients that are cheaper to craft are broken down into theirs." ..
                "\nIt replaces the list from last time."
        end
        if not api then self.shop.tooltip = "Needs Auctionator." end
    end
    d:Show_(nil)
    return d
end

local function CreateSearchBox(f)
    local box = CreateFrame("EditBox", nil, f)
    box:SetSize(170, 22)
    box:SetAutoFocus(false)
    box:SetFont(FONT, 11, "")
    box:SetTextColor(TEXT_MAIN[1], TEXT_MAIN[2], TEXT_MAIN[3])
    box:SetTextInsets(8, 20, 0, 0)
    box:SetMaxLetters(40)
    local _, border = AddBackdrop(box, WIDGET_BG, WIDGET_BORDER)
    local hint = CreateText(box, 11, TEXT_DIM)
    hint:SetPoint("LEFT", box, "LEFT", 8, 0)
    hint:SetText("Search")
    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(16, 16)
    clear:SetPoint("RIGHT", box, "RIGHT", -3, 0)
    local x = CreateText(clear, 11, TEXT_DIM, "CENTER")
    x:SetPoint("CENTER", clear, "CENTER", 0, 0)
    x:SetText("x")
    local pending = 0
    local function Apply()
        f.search = (box:GetText() or ""):lower():match("^%s*(.-)%s*$")
        f.offset = 0
        Safe(f.Refresh, f)
    end
    clear:SetScript("OnClick", function() box:SetText(""); box:ClearFocus(); Apply() end)
    clear:Hide()
    box:SetScript("OnTextChanged", function(self, userInput)
        local text = self:GetText() or ""
        hint:SetShown(text == "" and not self:HasFocus())
        clear:SetShown(text ~= "")
        if not userInput then return end
        pending = pending + 1
        local mine = pending
        C_Timer.After(0.25, function() -- debounce: rebuild once typing pauses
            if mine == pending then Apply() end
        end)
    end)
    box:SetScript("OnEditFocusGained", function() hint:Hide(); SetTexColor(border, ACCENT) end)
    box:SetScript("OnEditFocusLost", function(self)
        hint:SetShown((self:GetText() or "") == "")
        SetTexColor(border, WIDGET_BORDER)
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return box
end

local function CreateScrollBar(f, onScroll)
    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("VERTICAL")
    s:SetWidth(6)
    s:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X + LIST_W + 4, LIST_TOP)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(s)
    track:SetColorTexture(1, 1, 1, 0.05)
    s:SetThumbTexture(FLAT)
    local thumb = s:GetThumbTexture()
    thumb:SetSize(6, 30)
    thumb:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    s:SetMinMaxValues(0, 0)
    s:SetValueStep(1)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:SetValue(0)
    s:SetScript("OnValueChanged", function(_, v)
        if IsNumber(v) then onScroll(math.floor(v + 0.5)) end
    end)
    return s
end

-- Footer popup: pick whose recipes to show.
local function CreateCharacterMenu(f, anchor)
    local p = CreatePopup(f, 220)
    p:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
    p.buttons = {}
    function p:Refresh()
        local list = ns.CharacterList()
        list[#list + 1] = ns.ANY
        for i, who in ipairs(list) do
            local b = self.buttons[i]
            if not b then
                b = CreateFlatButton(self, "", 204, 20)
                b:SetPoint("TOPLEFT", self, "TOPLEFT", 8, -8 - (i - 1) * 22)
                b.label:ClearAllPoints()
                b.label:SetPoint("LEFT", b, "LEFT", 8, 0)
                b:SetScript("OnClick", function(btn)
                    ns.viewKey = (btn.who ~= ns.PlayerKey()) and btn.who or nil
                    db.tab = "All"
                    f.selected, f.force, f.offset = nil, nil, 0
                    self:Hide()
                    Safe(f.Refresh, f)
                end)
                self.buttons[i] = b
            end
            local n = 0
            if who == ns.ANY then
                n = ns.CatalogCount()
            else
                for _, prof in pairs(ns.CharData(who).profs) do
                    for _ in pairs(prof.recipes) do n = n + 1 end
                end
            end
            b.who = who
            b.label:SetText(ns.ShortName(who) .. (who == ns.PlayerKey() and (C_DIM .. "  (you)|r") or "") ..
                C_DIM .. "  " .. n .. " recipes|r")
            b:SetActive(who == ns.ViewKey())
            b:Show()
        end
        for i = #list + 1, #self.buttons do self.buttons[i]:Hide() end
        self:SetHeight(16 + #list * 22)
    end
    return p
end

-- Footer popup: the basket.
local BASKET_ROWS = 12
local function CreateBasketPanel(f, anchor)
    local p = CreatePopup(f, 330)
    p:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 4)
    local title = CreateText(p, 11, ACCENT)
    title:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    title:SetText("BASKET")
    p.empty = CreateText(p, 11, TEXT_DIM)
    p.empty:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    p.empty:SetWidth(310)
    p.empty:SetText("Empty. Pick a recipe and click \"Add to basket\"; then make one shopping list for all of them.")
    p.rows = {}
    for i = 1, BASKET_ROWS do
        local r = CreateFrame("Frame", nil, p)
        r:SetSize(310, 18)
        r:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -30 - (i - 1) * 20)
        r.text = CreateText(r, 11, TEXT_MAIN)
        r.text:SetPoint("LEFT", r, "LEFT", 0, 0)
        r.text:SetWidth(280)
        r.text:SetWordWrap(false)
        r.remove = CreateFlatButton(r, "x", 18, 18)
        r.remove:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        r.remove.hoverColor = DANGER
        r.remove.tooltip = "Remove from the basket."
        r.remove:SetScript("OnClick", function()
            if r.index then
                ns.BasketRemove(r.index)
                f:RefreshBasket()
            end
        end)
        r:Hide()
        p.rows[i] = r
    end
    p.more = CreateText(p, 10, TEXT_DIM)
    p.shop = CreateFlatButton(p, "Shopping list", 110, 22)
    p.shop:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 10, 10)
    p.shop.tooltip = "One Auctionator shopping list for everything in the basket, minus what's in your bags.\n" ..
        "Vendor ingredients (like vials) are included; chat says which a vendor sells for less.\nThe basket is kept until you clear it."
    p.shop:SetScript("OnClick", function() Safe(ns.ShopBasket) end)
    p.clear = CreateFlatButton(p, "Clear", 70, 22)
    p.clear:SetPoint("LEFT", p.shop, "RIGHT", 8, 0)
    p.clear.hoverColor = DANGER
    p.clear.tooltip = "Empty the basket."
    p.clear:SetScript("OnClick", function()
        ns.BasketClear()
        f:RefreshBasket()
    end)
    function p:Refresh()
        local items = ns.BasketEntries()
        local shown = math.min(#items, BASKET_ROWS)
        for i, r in ipairs(self.rows) do
            local it = items[i]
            if i <= shown and it then
                r.index = it.index
                local who = it.who ~= ns.PlayerKey() and (C_DIM .. "  (" .. ns.ShortName(it.who) .. ")|r") or ""
                r.text:SetText(it.amount .. "x " .. ns.DisplayName(it.e) .. who)
                r:Show()
            else
                r.index = nil
                r:Hide()
            end
        end
        self.empty:SetShown(#items == 0)
        local y = -30 - math.max(1, shown) * 20
        self.more:ClearAllPoints()
        self.more:SetPoint("TOPLEFT", self, "TOPLEFT", 10, y - 2)
        self.more:SetText(#items > shown and ("+" .. (#items - shown) .. " more") or "")
        local api = ns.AuctionatorAPI()
        self.shop:SetUsable(#items > 0 and api ~= nil)
        self.clear:SetUsable(#items > 0)
        self:SetHeight(-y + (#items > shown and 18 or 6) + 42 + (#items == 0 and 20 or 0))
    end
    return p
end

local function CreateMainWindow()
    local version = ns.GetVersion()
    local f = CreateWindow("CraftItOrBuyItWindow", WIN_W, WindowHeight(db.rows), "windowPosition", 0, 40,
        version and ("v" .. version) or nil)
    f.offset, f.search, f.amount, f.numRows = 0, "", 1, 0
    f.rowsData = {}

    -- Mode switch in the title bar
    f.modeButtons = {}
    local anchor, anchorPoint = f.closeButton, "LEFT"
    for _, mode in ipairs({ "level", "profit", "compare" }) do
        local b = CreateFlatButton(f.titleBar, MODE_NAMES[mode], mode == "compare" and 92 or (mode == "profit" and 60 or 72), 20)
        b:SetPoint("RIGHT", anchor, anchorPoint, mode == "level" and -14 or -4, 0)
        b.tooltip = MODE_TIPS[mode]
        b:SetScript("OnClick", function()
            db.mode = mode
            f.offset = 0
            Safe(f.Refresh, f)
        end)
        f.modeButtons[mode] = b
        anchor, anchorPoint = b, "LEFT"
    end

    -- Profession tabs
    f.tabs = {}
    local function TabButton(i)
        local b = f.tabs[i]
        if b then return b end
        b = CreateFlatButton(f, "", 80, 22)
        b:SetScript("OnClick", function(self)
            db.tab = self.tabName
            f.offset, f.selected, f.force = 0, nil, nil
            Safe(f.Refresh, f)
        end)
        f.tabs[i] = b
        return b
    end

    -- After your own tabs: the way to recipes you don't have.
    f.anyButton = CreateFlatButton(f, "+ Any crafter", 96, 22)
    f.anyButton.tooltip = "Recipes for every profession, including ones you don't have:\n" ..
        "is it cheaper to have a guildie craft it, or to buy it?"
    f.anyButton:SetScript("OnClick", function() ns.OpenAnyCrafter() end)

    -- Filters. The first one depends on the mode.
    f.searchBox = CreateSearchBox(f)
    f.searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -72)
    local function OnFilter()
        f.offset = 0
        Safe(f.Refresh, f)
        RefreshOptions()
    end
    local FIRST_FILTER = {
        compare = { "Crafting wins only", "onlyCraftWins", "Only show recipes that are cheaper to craft than to buy." },
        profit = { "Profitable only", "onlyProfitable", "Only show recipes that make money when sold." },
        level = { "Skip green", "hideGreen", "Only orange and yellow recipes: they give a point (nearly) every time." },
    }
    local first = CreateCheckbox(f, "", function() return db[FIRST_FILTER[db.mode][2]] end,
        function(v) db[FIRST_FILTER[db.mode][2]] = v; OnFilter() end)
    local function DbFilter(label, key, tip)
        return CreateCheckbox(f, label, function() return db[key] end, function(v) db[key] = v; OnFilter() end, tip)
    end
    f.filters = {
        first,
        DbFilter("Hide grey", "hideTrivial", "Hide recipes too easy to give you skill points."),
        DbFilter("Show craft-only", "showCraftOnly",
            "Also list things you can't buy: enchants and items that are soulbound when made.\nThey show their crafting cost only."),
        DbFilter("Favorites only", "favoritesOnly", "Only show your starred recipes."),
    }
    local function LayoutFilters()
        local spec = FIRST_FILTER[db.mode]
        first:SetLabel(spec[1])
        first.tooltip = spec[3]
        f.filters[2]:SetUsable(db.mode ~= "level" and ns.ViewKey() ~= ns.ANY)
        f.filters[2].tooltip = db.mode == "level" and "Leveling never shows grey recipes."
            or ns.ViewKey() == ns.ANY and "Only for your own recipes: colors depend on the crafter's skill." or
            "Hide recipes too easy to give you skill points."
        f.filters[3]:SetUsable(db.mode == "compare")
        f.filters[3].tooltip = db.mode == "compare" and
            "Also list things you can't buy: enchants and items that are soulbound when made.\nThey show their crafting cost only."
            or "Only used in Craft vs Buy. Profit never lists things you can't sell; Leveling lists everything that gives points."
        local x = 196
        for _, cb in ipairs(f.filters) do
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", f.searchBox, "LEFT", x - 12, 0)
            x = x + cb:GetWidth() + 16
            cb:Refresh()
        end
    end

    -- Column headers
    f.headers = {}
    for i, pos in ipairs(COLUMN_POS) do
        local h = CreateFrame("Button", nil, f)
        h:SetSize(pos.w, 18)
        h:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X + pos.x, LIST_TOP + 22)
        h.text = CreateText(h, 10, TEXT_DIM, pos.justify)
        h.text:SetAllPoints(h)
        h.index = i
        h:SetScript("OnClick", function(self)
            local col = COLUMNS[db.mode][self.index]
            local s = db.sort[db.mode]
            if s.key == col.key then s.reverse = not s.reverse
            else s.key, s.reverse = col.key, false end
            f.offset = 0
            Safe(f.Refresh, f)
        end)
        h:SetScript("OnEnter", function(self)
            self.text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
            local col = COLUMNS[db.mode][self.index]
            ShowTooltip(self, col.tip .. "\n\nClick to sort; click again to reverse.\nFavorites always stay at the top.")
        end)
        h:SetScript("OnLeave", function(self)
            local c = db.sort[db.mode].key == COLUMNS[db.mode][self.index].key and TEXT_MAIN or TEXT_DIM
            self.text:SetTextColor(c[1], c[2], c[3])
            GameTooltip:Hide()
        end)
        f.headers[i] = h
    end

    -- Rows, scroll bar, mouse wheel (rows are created as the window grows)
    f.rows = {}
    f.scroll = CreateScrollBar(f, function(v)
        if v ~= f.offset then
            f.offset = v
            f:Draw()
        end
    end)
    f.wheel = CreateFrame("Frame", nil, f)
    f.wheel:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X, LIST_TOP)
    f.wheel:SetWidth(LIST_W)
    f.wheel:EnableMouseWheel(true)
    f.wheel:SetScript("OnMouseWheel", function(_, delta)
        local maxOffset = math.max(0, #f.rowsData - f.numRows)
        local v = math.max(0, math.min(maxOffset, f.offset - delta * 3))
        f.scroll:SetValue(v)
    end)
    f.empty = CreateText(f, 12, TEXT_DIM, "CENTER")
    f.empty:SetPoint("TOP", f, "TOPLEFT", LIST_X + LIST_W / 2, LIST_TOP - 40)
    f.empty:SetWidth(LIST_W - 40)
    f.empty:SetSpacing(4)

    f.detail = CreateDetail(f)

    -- Footer
    local opts = CreateFlatButton(f, "Options", 70, 22)
    opts:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    opts.tooltip = "How costs are worked out, tooltips, favorites, window size."
    opts:SetScript("OnClick", function() OpenOptions() end)
    local refresh = CreateFlatButton(f, "Refresh", 70, 22)
    refresh:SetPoint("LEFT", opts, "RIGHT", 6, 0)
    refresh.tooltip = "Reread prices and what's in your bags.\nRecipes update on their own when you open a profession window."
    refresh:SetScript("OnClick", function() Safe(f.Refresh, f) end)
    f.charButton = CreateFlatButton(f, "", 130, 22)
    f.charButton:SetPoint("LEFT", refresh, "RIGHT", 6, 0)
    f.charButton.tooltip = "Show another character's recipes (any character you've opened profession windows on),\n" ..
        "or \"Any crafter\" for every profession.\n" ..
        "Prices are the same; \"you have\" counts are this character's bags."
    f.charMenu = CreateCharacterMenu(f, f.charButton)
    f.charButton:SetScript("OnClick", function()
        f.basketPanel:Hide()
        if f.charMenu:IsShown() then f.charMenu:Hide() else f.charMenu:Refresh(); f.charMenu:Show() end
    end)
    f.basketButton = CreateFlatButton(f, "", 90, 22)
    f.basketButton:SetPoint("LEFT", f.charButton, "RIGHT", 6, 0)
    f.basketButton.tooltip = "Recipes you've added, for one shopping list covering all of them."
    f.basketPanel = CreateBasketPanel(f, f.basketButton)
    f.basketButton:SetScript("OnClick", function()
        f.charMenu:Hide()
        if f.basketPanel:IsShown() then f.basketPanel:Hide() else f.basketPanel:Refresh(); f.basketPanel:Show() end
    end)
    f.status = CreateText(f, 10, TEXT_DIM)
    f.status:SetPoint("LEFT", f.basketButton, "RIGHT", 12, 0)
    f.status:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.status:SetWordWrap(false)
    f.statusHover = CreateFrame("Frame", nil, f)
    f.statusHover:SetAllPoints(f.status)
    f.statusHover:EnableMouse(true)
    f.statusHover:SetScript("OnEnter", function(self) ShowTooltip(self, f.statusFull) end)
    f.statusHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    function f:RefreshBasket()
        local n = #db.basket
        self.basketButton.label:SetText("Basket" .. (n > 0 and (" (" .. n .. ")") or ""))
        if self.basketPanel:IsShown() then self.basketPanel:Refresh() end
    end

    -- Size and scale from the options.
    function f:ApplyLayout()
        self:SetScale(db.scale)
        self:SetHeight(WindowHeight(db.rows))
        for i = #self.rows + 1, db.rows do self.rows[i] = CreateRow(self, i) end
        self.numRows = db.rows
        for i = db.rows + 1, #self.rows do self.rows[i]:Hide() end
        self.scroll:SetHeight(db.rows * ROW_H - 2)
        self.wheel:SetHeight(db.rows * ROW_H)
    end

    local function SelectedEntry()
        if not f.selected then return nil end
        for _, e in ipairs(f.rowsData) do
            if ns.EntryID(e) == f.selected then return e end
        end
        return nil
    end

    -- Star or unstar a recipe, then rebuild so it moves to (or out of) the top.
    function f:ToggleFavorite(e)
        ns.ToggleFavorite(e)
        Safe(self.Refresh, self)
    end

    local function StaleMark(e, text)
        if e.buyAge and e.buyAge >= db.staleDays then return C_WARN .. "*|r" .. text end
        return text
    end

    local function FillRow(row, e)
        local mode = db.mode
        if mode == "compare" then
            row.craft:SetText(e.craftUnit and Money(e.craftUnit, true) or (C_DIM .. "?|r"))
            local buy
            if e.kind == "craftonly" then buy = C_DIM .. "-|r"
            elseif e.buyUnit then buy = StaleMark(e, Money(e.buyUnit, true))
            else buy = C_DIM .. "none|r" end
            row.buy:SetText(buy)
            row.verdict:SetText(ns.VerdictShort(e))
        elseif mode == "profit" then
            row.craft:SetText(e.craftUnit and Money(e.craftUnit, true) or (C_DIM .. "?|r"))
            row.buy:SetText(e.sellUnit and StaleMark(e, Money(e.sellUnit, true)) or (C_DIM .. "none|r"))
            row.verdict:SetText(ns.ProfitShort(e))
        else
            row.craft:SetText(e.complete and Money(e.total, true) or (C_DIM .. "?|r"))
            row.buy:SetText(ns.ChanceText(e))
            row.verdict:SetText(e.perPoint and Money(e.perPoint, true) or (C_DIM .. "missing price|r"))
        end
    end

    -- Draw what's already built (scrolling, selection) without recomputing prices.
    function f:Draw()
        local n = self.numRows
        local maxOffset = math.max(0, #self.rowsData - n)
        self.offset = math.max(0, math.min(maxOffset, self.offset or 0))
        for i = 1, n do
            local row, e = self.rows[i], self.rowsData[self.offset + i]
            if e then
                local r = e.recipe
                row.entry = e
                row.icon:SetTexture(r.item and ns.ItemIcon(r.item) or QUESTION_ICON)
                local label = (db.mode == "level") and r.name or (r.item and ItemName(r.item, r.name) or r.name)
                if r.item then
                    local c = ns.GetInfo(r.item)
                    local hex = ({ [0] = "9d9d9d", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000" })[c and c.quality or 1]
                    if hex then label = "|cff" .. hex .. label .. "|r" end
                end
                row.name:SetText(label)
                local dc = DIFF_COLOR[r.diff or ""]
                if dc then
                    SetTexColor(row.diff, dc)
                    row.diff:Show()
                else
                    row.diff:Hide()
                end
                FillRow(row, e)
                row.star:SetOn(e.fav)
                row.selected = ns.EntryID(e) == self.selected
                SetTexColor(row.border, row.selected and ACCENT or PANEL_BORDER)
                SetTexColor(row.bg, row.selected and HEADER_BG or ROW_BG)
                row:Show()
            else
                row.entry = nil
                row:Hide()
            end
        end
        self.scroll:SetMinMaxValues(0, maxOffset)
        self.scroll:SetShown(maxOffset > 0)
        if self.scroll:GetValue() ~= self.offset then self.scroll:SetValue(self.offset) end
        self.detail:Show_(SelectedEntry(), self.amount or 1)
    end

    function f:Refresh()
        self:ApplyLayout()
        ns.DetectProfessions()
        local who = ns.ViewKey()
        local viewingSelf = who == ns.PlayerKey()
        local viewingAny = who == ns.ANY
        local tabs = ns.ProfessionTabs(who)
        for mode, b in pairs(self.modeButtons) do b:SetActive(db.mode == mode) end

        -- Tabs: All + each profession; unread ones are dimmed.
        -- "Any crafter" has no All tab: that would be some 2,000 recipes at once.
        local valid = { All = not viewingAny }
        for _, t in ipairs(tabs) do valid[t.name] = true end
        if viewingAny then
            if not valid[db.tab] then db.tab = self.anyTab or (tabs[1] and tabs[1].name) or "All" end
            self.anyTab = db.tab
        elseif not valid[db.tab] then
            db.tab = "All"
        end
        local x = 12
        local all = TabButton(1)
        all.tabName = "All"
        all.label:SetText("All")
        all:SetWidth(50)
        all:ClearAllPoints()
        all:SetPoint("TOPLEFT", self, "TOPLEFT", x, -42)
        all:SetActive(db.tab == "All")
        all.tooltip = "Every profession together."
        all:SetShown(not viewingAny)
        if not viewingAny then x = x + 50 + 6 end
        local tabInfo
        for i, t in ipairs(tabs) do
            local b = TabButton(i + 1)
            b.tabName = t.name
            local rank = t.rank and (C_DIM .. " " .. t.rank .. "|r") or ""
            b.label:SetText((t.scanned and t.name or (C_DIM .. t.name .. "|r")) .. rank)
            local w = math.max(viewingAny and 56 or 70, math.ceil(b.label:GetStringWidth()) + (viewingAny and 16 or 20))
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self, "TOPLEFT", x, -42)
            b:SetActive(db.tab == t.name)
            b.tooltip = t.scanned and (t.name .. (t.rank and (" " .. t.rank .. (t.max and ("/" .. t.max) or "")) or ""))
                or (t.name .. ": not read yet. Open your " .. ns.OpenHint(t.name) .. " window once.")
            b:Show()
            x = x + w + 6
            if t.name == db.tab then tabInfo = t end
        end
        for i = #tabs + 2, #self.tabs do self.tabs[i]:Hide() end
        self.anyButton:ClearAllPoints()
        self.anyButton:SetPoint("TOPLEFT", self, "TOPLEFT", x, -42)
        self.anyButton:SetShown(not viewingAny)

        LayoutFilters()
        for i, h in ipairs(self.headers) do
            local col = COLUMNS[db.mode][i]
            local s = db.sort[db.mode]
            local arrow = ""
            if s.key == col.key then arrow = s.reverse and " ^" or " v" end
            h.text:SetText(col.label .. arrow)
            local c = s.key == col.key and TEXT_MAIN or TEXT_DIM
            h.text:SetTextColor(c[1], c[2], c[3])
        end

        ns.waitingForItems = false
        if viewingAny then
            local unread = ns.LoadCatalog(db.tab)
            self.anyRetries = self.anyRetries or {}
            local tries = self.anyRetries[db.tab] or 0
            if unread > 0 and tries < 3 then -- the client may still be loading them
                self.anyRetries[db.tab] = tries + 1
                ns.QueueWindowRefresh(1.5)
            end
        end
        local rows, total = ns.BuildRows(db.tab, self.search, db.mode, who, self.force)
        self.rowsData = rows

        -- Opened for a particular recipe (profession window button): scroll it into view.
        if self.scrollTo then
            for i, e in ipairs(rows) do
                if ns.EntryID(e) == self.scrollTo then
                    self.offset = math.max(0, i - 3)
                    break
                end
            end
            self.scrollTo = nil
        end

        -- Empty states
        local empty
        if viewingAny and db.mode == "level" then
            empty = "Leveling is for your own recipes.\n\nUse Craft vs Buy or Profit here, or pick a character below."
        elseif viewingAny and total == 0 then
            empty = "The game hasn't given the ingredients for these recipes. Click Refresh in a moment."
        elseif #tabs == 0 then
            empty = "No crafting professions found on this character.\n\n" ..
                "Learn one from a trainer, or click \"+ Any crafter\" to see what others could make for you."
        elseif db.tab ~= "All" and tabInfo and not tabInfo.scanned then
            empty = "Open your " .. ns.OpenHint(db.tab) .. " window once so " .. ADDON_TITLE ..
                " can read your recipes.\nIt remembers them after that."
        elseif total == 0 then
            local unread = {}
            for _, t in ipairs(tabs) do if not t.scanned then unread[#unread + 1] = ns.OpenHint(t.name) end end
            empty = "No recipes read yet. Open each profession window once (" .. table.concat(unread, ", ") ..
                ") so " .. ADDON_TITLE .. " can read your recipes."
        elseif #rows == 0 then
            empty = "Nothing matches these filters."
            if db.mode == "compare" and not db.showCraftOnly then
                empty = empty .. "\n\nEnchants and soulbound items are hidden: tick \"Show craft-only\"."
            elseif db.mode == "level" then
                empty = "No recipes that still give skill points" .. (db.hideGreen and " (green ones are skipped)" or "") ..
                    ".\n\nColors update when you open the profession window."
            end
        end
        self.empty:SetText(empty or "")
        self.empty:SetShown(empty ~= nil)

        -- Footer
        self.charButton.label:SetText((viewingSelf and "Character: " or (C_WARN .. "Viewing:|r ")) .. ns.ShortName(who))
        self:RefreshBasket()
        if self.charMenu:IsShown() then self.charMenu:Refresh() end
        local source = ns.PriceSourceName()
        local parts = {}
        if not source then
            parts[#parts + 1] = C_BAD .. "Auctionator isn't loaded: no auction prices.|r"
        else
            local age = source == "Auctionator" and ns.LastScanAge()
            parts[#parts + 1] = "Prices: " .. source .. (age and (", full scan " .. ns.Ago(age)) or "")
        end
        local partial = {}
        for name, p in pairs(ns.CharData(who).profs) do
            if p.partial and (db.tab == "All" or db.tab == name) then partial[#partial + 1] = name end
        end
        if #partial > 0 then
            table.sort(partial)
            parts[#parts + 1] = C_WARN .. table.concat(partial, ", ") ..
                ": some recipes were hidden by a collapsed category or filter; reopen it with everything shown.|r"
        end
        if db.mode == "level" and not viewingAny then parts[#parts + 1] = "colors as of the last time you opened each window" end
        parts[#parts + 1] = #rows .. " of " .. total .. " recipes"
        self.status:SetText(table.concat(parts, "   ·   "))
        self.statusFull = (table.concat(parts, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))

        self:Draw()
    end

    f:SetScript("OnShow", function(self) Safe(self.Refresh, self) end)
    f:SetScript("OnHide", function(self)
        self.charMenu:Hide()
        self.basketPanel:Hide()
    end)
    f:ApplyLayout()
    return f
end

ShowWindow = function()
    if not mainWindow then mainWindow = CreateMainWindow() end
    mainWindow:Show()
end
ns.ShowWindow = ShowWindow

function ns.ToggleWindow()
    if not mainWindow then mainWindow = CreateMainWindow() end
    mainWindow:SetShown(not mainWindow:IsShown())
end

function ns.RefreshWindow()
    if mainWindow and mainWindow:IsShown() then Safe(mainWindow.Refresh, mainWindow) end
end

function ns.WindowShown() return mainWindow ~= nil and mainWindow:IsShown() end

-- Open the window on a profession, with one recipe selected and scrolled into view.
function ns.OpenForRecipe(prof, key)
    if not mainWindow then mainWindow = CreateMainWindow() end
    local f = mainWindow
    ns.viewKey = nil
    if prof then db.tab = prof end
    f.search = ""
    f.searchBox:SetText("")
    f.amount = 1
    if prof and key then
        f.selected = prof .. "/" .. tostring(key)
        f.force, f.scrollTo = f.selected, f.selected
    end
    if f:IsShown() then Safe(f.Refresh, f) else f:Show() end
end

-- Open the window on "Any crafter", on `text`'s profession when it names one.
function ns.OpenAnyCrafter(text)
    if not mainWindow then mainWindow = CreateMainWindow() end
    local f = mainWindow
    local prof = ns.CatalogProfession(text)
    if text and text ~= "" and not prof then
        Print("no crafting profession starts with \"" .. text .. "\".")
    end
    ns.viewKey = ns.ANY
    if prof then db.tab = prof end
    f.selected, f.force, f.offset = nil, nil, 0
    if f:IsShown() then Safe(f.Refresh, f) else f:Show() end
end

function ns.ResetPositions()
    db.windowPosition, db.optionsPosition = nil, nil
    if mainWindow then ApplyFramePosition(mainWindow, "windowPosition", "CENTER", 0, 40) end
    if options then ApplyFramePosition(options, "optionsPosition", "CENTER", 300, 40) end
end

-------------------------------------------------------------------------------
-- Options window and Settings page
-------------------------------------------------------------------------------
local function CreateOptions()
    local version = ns.GetVersion()
    local f = CreateWindow("CraftItOrBuyItOptions", 440, 470, "optionsPosition", 300, 40,
        "Options" .. (version and ("   v" .. version) or ""))
    local controls = {}
    local function Track(c) controls[#controls + 1] = c; return c end
    local function DbCheck(label, key, x, y, tooltip, after)
        local cb = CreateCheckbox(f, label, function() return db[key] end, function(v)
            db[key] = v
            if after then after(v) end
            RefreshOptions()
            ns.RefreshWindow()
        end, tooltip)
        cb:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        return Track(cb)
    end

    CreateSectionHeader(f, "Working out the cost", -46)
    DbCheck("Craft ingredients when cheaper", "nested", 16, -64,
        "When you can make an ingredient yourself (bars, bolts of cloth, leather), price it at\n" ..
        "the cheaper of buying it or making it. Off: ingredients are always priced to buy.")
    DbCheck("What I have is free", "useOwned", 240, -64,
        "Ingredients already in your bags cost nothing.\n" ..
        "Off (default): they're priced like anything else, because using them means not selling them.")
    DbCheck("Count my bank", "countBank", 16, -86,
        "Include your bank when counting what you have\n(for \"What I have is free\" and \"enough for\").\nShopping lists only count your bags,\nand chat names anything on the list that's in your bank.")
    DbCheck("Warn when supply is thin", "supplyWarning", 240, -86,
        "The price is the cheapest single listing. When the last scan saw fewer than\n" ..
        "the amount you'd buy, the recipe says so: buying them all may cost more.")
    Track(CreateSlider(f, "Price counts as old after", 1, 7, 1,
        function(v) return v .. (v == 1 and " day" or " days") end,
        function() return db.staleDays end, function(v) db.staleDays = v; ns.RefreshWindow() end,
        "Prices last seen this many days ago or more get an orange * in the list.")):SetPoint("TOPLEFT", f, "TOPLEFT", 16, -112)
    local note = CreateText(f, 10, TEXT_DIM)
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 234, -116)
    note:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    note:SetSpacing(2)
    note:SetText("Vendor prices are learned when you open a merchant. Recipes are read when you open each profession window.")

    CreateSectionHeader(f, "Tooltips and buttons", -160)
    DbCheck("Craft or buy on item tooltips", "tooltip", 16, -178,
        "Hovering an item you (or an alt) can craft adds a line: its crafting cost, its price, and which is cheaper.")
    DbCheck("Also in combat", "tooltipInCombat", 240, -178,
        "Off: the tooltip line is left out while you're in combat.")
    DbCheck("Also for other crafters", "tooltipAny", 240, -200,
        "Adds the line to items none of your characters can craft too:\n" ..
        "what the ingredients cost if you have someone else make it.")
    DbCheck("Button on profession windows", "profButton", 16, -200,
        "A \"Craft or Buy?\" button next to the profession window's close button.\n" ..
        "It opens this window on the recipe you have selected there.",
        function() if ns.UpdateProfessionButtons then ns.UpdateProfessionButtons() end end)

    CreateSectionHeader(f, "Favorites", -228)
    local shared = CreateCheckbox(f, "Same favorites on every character", function() return db.sharedFavorites end,
        function(v)
            ns.SetSharedFavorites(v)
            RefreshOptions()
            ns.RefreshWindow()
        end,
        "On: one list of favorites for all your characters (starting from this character's).\n" ..
        "Off: each character keeps its own.")
    shared:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -246)
    Track(shared)

    CreateSectionHeader(f, "Window", -274)
    Track(CreateSlider(f, "Rows in the list", 12, 30, 1, function(v) return tostring(v) end,
        function() return db.rows end, function(v) db.rows = v; ns.RefreshWindow() end,
        "How many recipes the list shows at once (the window grows with it).")):SetPoint("TOPLEFT", f, "TOPLEFT", 16, -292)
    Track(CreateSlider(f, "Window scale", 0.7, 1.3, 0.05, function(v) return math.floor(v * 100 + 0.5) .. "%" end,
        function() return db.scale end, function(v) db.scale = v; ns.RefreshWindow() end,
        "Make the main window smaller or larger.")):SetPoint("TOPLEFT", f, "TOPLEFT", 234, -292)
    DbCheck("Minimap button", "showMinimap", 16, -338,
        "Show the " .. ADDON_TITLE .. " button on the minimap.\nYou can also type /cibi minimap.",
        function() UpdateMinimapButton() end)

    local win = CreateFlatButton(f, "Main window", 100, 22)
    win:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -372)
    win.tooltip = "Every recipe you know (or anyone could make): craft against buy, profit, leveling (/cibi)."
    win:SetScript("OnClick", ShowWindow)
    local status = CreateFlatButton(f, "Status", 80, 22)
    status:SetPoint("LEFT", win, "RIGHT", 8, 0)
    status.tooltip = "Print what the addon can see on this client, in chat (/cibi status)."
    status:SetScript("OnClick", function() SlashCmdList.CRAFTITORBUYIT("status") end)
    local reset = CreateFlatButton(f, "Reset positions", 110, 22)
    reset:SetPoint("LEFT", status, "RIGHT", 8, 0)
    reset.tooltip = "Put both windows back in their starting places."
    reset:SetScript("OnClick", function() SlashCmdList.CRAFTITORBUYIT("reset") end)

    f.footer = CreateText(f, 10, TEXT_DIM)
    f.footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 12)
    f.footer:SetText("/cibi help for commands   ·   prices come from Auctionator's scans")

    function f:Refresh()
        for _, c in ipairs(controls) do c:Refresh() end
    end
    f:SetScript("OnShow", function(self) self:Refresh() end)
    return f
end

RefreshOptions = function()
    if options and options:IsShown() then options:Refresh() end
end
ns.RefreshOptions = function() RefreshOptions() end

local function ToggleOptions()
    if not options then options = CreateOptions() end
    options:SetShown(not options:IsShown())
end

OpenOptions = function()
    if not options then options = CreateOptions() end
    options:Show()
end
ns.OpenOptions = function() OpenOptions() end

function ns.RegisterSettingsPage()
    local panel = CreateFrame("Frame")
    panel.name = ADDON_TITLE
    local title = CreateText(panel, 16, ACCENT)
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(ADDON_TITLE)
    local desc = CreateText(panel, 12, TEXT_MAIN)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetText("For every recipe you know, or a guildie could make: is it cheaper to craft it or to buy it, what sells for a profit,\n" ..
        "and the cheapest way to level, using the auction house prices Auctionator has scanned.\n\n" ..
        "Open each profession window once so it can read your recipes. Type /cibi to open it.")
    local function CloseSettings()
        if not ns.InCombat() and HideUIPanel then
            if SettingsPanel and SettingsPanel:IsShown() then
                pcall(HideUIPanel, SettingsPanel)
            elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
                pcall(HideUIPanel, InterfaceOptionsFrame)
            end
        end
    end
    local open = CreateFlatButton(panel, "Open Options", 120, 24)
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
    open:SetScript("OnClick", function() CloseSettings(); OpenOptions() end)
    local win = CreateFlatButton(panel, "Main window", 120, 24)
    win:SetPoint("LEFT", open, "RIGHT", 8, 0)
    win:SetScript("OnClick", function() CloseSettings(); ShowWindow() end)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, ADDON_TITLE))
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

-------------------------------------------------------------------------------
-- Minimap button (Keyring and other collectors pick up *MinimapButton with .icon)
-------------------------------------------------------------------------------
local minimapButton

local function PositionMinimapButton()
    local angle = math.rad(db.minimapAngle)
    local radius = (Minimap:GetWidth() or 140) / 2 + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function ns.CreateMinimapButton()
    if not Minimap or minimapButton then return end
    local b = CreateFrame("Button", "CraftItOrBuyItMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "icon")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 7, -6)
    b.icon = icon -- button collectors (Keyring, MBB...) read .icon
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ToggleOptions() else ns.ToggleWindow() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            if mx and cx then
                db.minimapAngle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
                PositionMinimapButton()
            end
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ADDON_TITLE, ACCENT[1], ACCENT[2], ACCENT[3])
        local ok, top, favs = pcall(ns.Top, "craft", 3, 6)
        if ok and #favs > 0 then
            GameTooltip:AddLine("Favorites:", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
            for _, e in ipairs(favs) do
                GameTooltip:AddDoubleLine(ns.DisplayName(e), ns.VerdictShort(e), 1, 1, 1, 1, 1, 1)
            end
        end
        if ok then
            local rest = {}
            for _, e in ipairs(top) do if not e.fav then rest[#rest + 1] = e end end
            if #rest > 0 then
                GameTooltip:AddLine("Best to craft right now:", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
                for _, e in ipairs(rest) do
                    GameTooltip:AddDoubleLine(ns.DisplayName(e), "+" .. Money(e.savings, true), 1, 1, 1, 1, 1, 1)
                end
            elseif #favs == 0 then
                GameTooltip:AddLine("Nothing is cheaper to craft yet.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], true)
            end
        end
        if #db.basket > 0 then
            GameTooltip:AddLine("Basket: " .. #db.basket .. (#db.basket == 1 and " recipe" or " recipes"),
                TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: open the window", 1, 1, 1)
        GameTooltip:AddLine("Right-click: options", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this button", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    minimapButton = b
end

UpdateMinimapButton = function()
    if not minimapButton then return end
    if db.showMinimap then
        PositionMinimapButton()
        minimapButton:Show()
    else
        minimapButton:Hide()
    end
end
ns.UpdateMinimapButton = function() UpdateMinimapButton() end

-------------------------------------------------------------------------------
-- Item tooltips: a craft/buy line on anything you (or an alt) can craft
-------------------------------------------------------------------------------
ns.hookMode = "none"

local function IsOurTooltip(tt)
    if tt ~= GameTooltip and tt ~= ItemRefTooltip then return false end
    if tt.IsForbidden then
        local ok, forbidden = pcall(tt.IsForbidden, tt)
        if ok and forbidden then return false end
    end
    return true
end

local function AddTooltipLine(tt, id)
    if type(id) ~= "number" or ns.IsSecret(id) or not IsOurTooltip(tt) then return end
    if not db.tooltip or (ns.InCombat() and not db.tooltipInCombat) then return end
    local e = ns.TooltipEntry(id)
    if not e then return end
    local left = C_ACCENT .. "Craft|r " .. (e.craftUnit and Money(e.craftUnit, true) or (C_DIM .. "?|r"))
    if e.kind ~= "craftonly" then
        left = left .. C_DIM .. "  ·  buy|r " .. (e.buyUnit and Money(e.buyUnit, true) or (C_DIM .. "none|r"))
    end
    if e.who ~= ns.PlayerKey() then
        left = left .. C_DIM .. "  (" .. (e.who == ns.ANY and e.prof or ns.ShortName(e.who)) .. ")|r"
    end
    tt:AddDoubleLine(left, ns.VerdictShort(e), 1, 1, 1, 1, 1, 1)
    if tt.IsShown and tt:IsShown() then tt:Show() end -- resize to fit
end
ns.AddTooltipLine = AddTooltipLine

local function LinkItemID(link)
    link = Str(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
end

function ns.HookTooltips()
    local tdp = rawget(_G, "TooltipDataProcessor")
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function" and itemType ~= nil then
        local ok = pcall(tdp.AddTooltipPostCall, itemType, function(tt, data)
            local okRun, err = pcall(AddTooltipLine, tt, ns.Field(data, "id"))
            if not okRun then ns.ReportError(err) end
        end)
        if ok then
            ns.hookMode = "TooltipDataProcessor"
            return
        end
    end
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt and tt.HookScript then
            pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self)
                local okRun, err = pcall(function()
                    local _, link = self:GetItem()
                    AddTooltipLine(self, LinkItemID(link))
                end)
                if not okRun then ns.ReportError(err) end
            end)
            ns.hookMode = "OnTooltipSetItem"
        end
    end
end

-------------------------------------------------------------------------------
-- "Craft or Buy?" button on the profession window
-------------------------------------------------------------------------------
local profButtons = {}
-- The classic windows, then the newer one (Forever reads recipes through the newer API).
local PROF_FRAMES = { trade = { "TradeSkillFrame", "ProfessionsFrame" }, craft = { "CraftFrame" } }

local function ProfessionFrame(which)
    local fallback
    for _, name in ipairs(PROF_FRAMES[which] or {}) do
        local f = rawget(_G, name)
        if type(f) == "table" and type(f.CreateTexture) == "function" then
            local ok, shown = pcall(f.IsShown, f)
            if ok and shown then return f, name end
            fallback = fallback or f
        end
    end
    return fallback
end

local function ProfButtonTooltip(self)
    local prof, key = ns.SelectedInWindow(self.which)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ADDON_TITLE, ACCENT[1], ACCENT[2], ACCENT[3])
    local e = prof and key and ns.EntryFor(ns.PlayerKey(), prof, key)
    if e then
        GameTooltip:AddLine(ns.DisplayName(e), 1, 1, 1)
        GameTooltip:AddLine(ns.VerdictLong(e), 1, 1, 1, true)
        if e.profit then GameTooltip:AddLine("Sold: " .. ns.SignedMoney(e.profit) .. " each", 1, 1, 1) end
    end
    GameTooltip:AddLine("Click to open it on this recipe.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
    GameTooltip:Show()
end

function ns.AttachProfessionButton(which)
    local frame, frameName = ProfessionFrame(which)
    if not frame then return end
    local b = profButtons[frameName or which]
    if not b then
        b = CreateFlatButton(frame, "Craft or Buy?", 92, 20)
        b.which = which
        b:SetFrameLevel((frame:GetFrameLevel() or 1) + 10)
        local name = frame.GetName and frame:GetName()
        local close = frame.CloseButton or (name and rawget(_G, name .. "CloseButton"))
        if type(close) == "table" and close.GetObjectType then
            b:SetPoint("LEFT", close, "RIGHT", 2, 0)
        else
            b:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, -14)
        end
        b:SetScript("OnClick", function(self)
            local prof, key = ns.SelectedInWindow(self.which)
            ns.OpenForRecipe(prof, key)
        end)
        b:SetScript("OnEnter", function(self)
            SetTexColor(self.borderTex, ACCENT)
            local ok = pcall(ProfButtonTooltip, self)
            if not ok then GameTooltip:Hide() end
        end)
        profButtons[frameName or which] = b
    end
    b:SetShown(db.profButton)
end

function ns.UpdateProfessionButtons()
    for _, b in pairs(profButtons) do b:SetShown(db.profButton) end
end
