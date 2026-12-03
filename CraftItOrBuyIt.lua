local ADDON_NAME, ns = ...
local ADDON_TITLE = "Craft It or Buy It"

-- Craft It or Buy It: for every recipe you know, is it cheaper to buy the ingredients and craft
-- the item, or to buy the finished item on the auction house?
--
-- Where the data comes from:
--   * Professions: your skill list (GetSkillLineInfo), so the tabs appear on their own.
--   * Recipes: the profession window. Classic-style clients only expose recipe details while
--     that window is open, so each profession is read when you open it and remembered per
--     character (account-wide file, keyed by character). Nothing is hard-coded, so Forever's
--     own recipes and materials work automatically.
--   * Prices: Auctionator's public API v1 (auction prices, ages, vendor prices), plus vendor
--     prices this addon records itself when you open a merchant.
--
-- What isn't compared: soulbound (BoP) or quest results (you can't buy them), enchants (no item
-- to buy), recipes that need a soulbound ingredient you don't have, and anything with a
-- missing price. Those rows say why instead of guessing.

-------------------------------------------------------------------------------
-- Style
-------------------------------------------------------------------------------
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\media\\"
local FLAT = "Interface\\Buttons\\WHITE8x8"
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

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

local C_ACCENT, C_DIM, C_GOOD, C_WARN, C_BAD = "|cffff7d0a", "|cff94949e", "|cff52dc6b", "|cffff9933", "|cffdf4040"

local DIFF_COLOR = {
    optimal = { 1.00, 0.50, 0.25 }, difficult = { 1.00, 0.50, 0.25 },
    medium = { 1.00, 1.00, 0.00 }, easy = { 0.25, 0.75, 0.25 }, trivial = { 0.50, 0.50, 0.50 },
}
local QUALITY_HEX = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee",
    [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff" }

-------------------------------------------------------------------------------
-- Saved variables (CraftItOrBuyItDB, account-wide; recipes are kept per character inside it)
-------------------------------------------------------------------------------
local DEFAULTS = {
    onlyCraftWins = false,   -- list filter: only recipes where crafting is cheaper
    hideTrivial = false,     -- list filter: hide grey recipes
    showCraftOnly = false,   -- list filter: show soulbound results and enchants (cost only)
    nested = true,           -- price an ingredient you can craft at the cheaper of buying or crafting it
    useOwned = false,        -- ingredients you already have count as free
    countBank = true,        -- ...including the bank
    supplyWarning = true,    -- "(only 2 seen)" when the last scan saw fewer than you'd buy
    staleDays = 2,           -- prices this many days old or more get an age warning
    showMinimap = true,
    minimapAngle = 225,
    sortKey = "verdict",
    sortReverse = false,
    tab = "All",
}
local BOOLEANS = { "onlyCraftWins", "hideTrivial", "showCraftOnly", "nested", "useOwned", "countBank",
    "supplyWarning", "showMinimap", "sortReverse" }
local LIMITS = { staleDays = { 1, 7 } }
local SORT_KEYS = { verdict = true, name = true, craft = true, buy = true }
local MAX_REAGENTS, MAX_RECIPES, MAX_VENDOR, MAX_FAVORITES = 12, 1500, 4000, 500
local DIFF_OK = { optimal = true, difficult = true, medium = true, easy = true, trivial = true }

local db

local function IsNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function SanitizePosition(p)
    if type(p) ~= "table" or type(p[1]) ~= "string" or not IsNumber(p[3]) or not IsNumber(p[4]) then
        return nil
    end
    return { p[1], type(p[2]) == "string" and p[2] or p[1], p[3], p[4] }
end

local function SanitizeRecipe(r)
    if type(r) ~= "table" or type(r.name) ~= "string" or type(r.reagents) ~= "table" then return nil end
    local out = { name = r.name:sub(1, 120) }
    if IsNumber(r.item) and r.item > 0 then out.item = math.floor(r.item) end
    if IsNumber(r.spell) and r.spell > 0 then out.spell = math.floor(r.spell) end
    out.min = (IsNumber(r.min) and r.min >= 1) and math.min(r.min, 1000) or 1
    out.max = (IsNumber(r.max) and r.max >= out.min) and math.min(r.max, 1000) or out.min
    if type(r.diff) == "string" and DIFF_OK[r.diff] then out.diff = r.diff end
    out.reagents = {}
    for _, g in ipairs(r.reagents) do
        if type(g) == "table" and IsNumber(g[1]) and g[1] > 0 and IsNumber(g[2]) and g[2] > 0
            and #out.reagents < MAX_REAGENTS then
            out.reagents[#out.reagents + 1] = { math.floor(g[1]), math.floor(g[2]), type(g[3]) == "string" and g[3]:sub(1, 120) or nil }
        end
    end
    if #out.reagents == 0 then return nil end
    return out
end

local function SanitizeChars(chars)
    local out = {}
    if type(chars) ~= "table" then return out end
    for who, c in pairs(chars) do
        if type(who) == "string" and type(c) == "table" then
            local profs = {}
            if type(c.profs) == "table" then
                for name, p in pairs(c.profs) do
                    if type(name) == "string" and type(p) == "table" then
                        local recipes, n = {}, 0
                        if type(p.recipes) == "table" then
                            for key, r in pairs(p.recipes) do
                                local clean = (type(key) == "number" or type(key) == "string") and SanitizeRecipe(r)
                                if clean and n < MAX_RECIPES then
                                    recipes[key] = clean
                                    n = n + 1
                                end
                            end
                        end
                        profs[name] = {
                            rank = IsNumber(p.rank) and p.rank or nil,
                            max = IsNumber(p.max) and p.max or nil,
                            scanned = IsNumber(p.scanned) and p.scanned or nil,
                            partial = p.partial == true or nil,
                            recipes = recipes,
                        }
                    end
                end
            end
            -- Favorites: "Profession/recipeKey" -> true
            local favorites, nf = {}, 0
            if type(c.favorites) == "table" then
                for k, v in pairs(c.favorites) do
                    if type(k) == "string" and v == true and nf < MAX_FAVORITES then
                        favorites[k:sub(1, 160)] = true
                        nf = nf + 1
                    end
                end
            end
            out[who] = { profs = profs, favorites = favorites }
        end
    end
    return out
end

local function SanitizeDB(d)
    for _, key in ipairs(BOOLEANS) do
        if type(d[key]) ~= "boolean" then d[key] = DEFAULTS[key] end
    end
    for key, r in pairs(LIMITS) do
        d[key] = IsNumber(d[key]) and math.floor(math.max(r[1], math.min(r[2], d[key])) + 0.5) or DEFAULTS[key]
    end
    d.minimapAngle = IsNumber(d.minimapAngle) and (d.minimapAngle % 360) or DEFAULTS.minimapAngle
    if not SORT_KEYS[d.sortKey] then d.sortKey = DEFAULTS.sortKey end
    if type(d.tab) ~= "string" then d.tab = DEFAULTS.tab end
    d.windowPosition = SanitizePosition(d.windowPosition)
    d.optionsPosition = SanitizePosition(d.optionsPosition)
    if type(d.hinted) ~= "boolean" then d.hinted = nil end
    d.chars = SanitizeChars(d.chars)
    local vendor, n = {}, 0
    if type(d.vendor) == "table" then
        for id, p in pairs(d.vendor) do
            if IsNumber(id) and IsNumber(p) and p > 0 and n < MAX_VENDOR then
                vendor[id] = p
                n = n + 1
            end
        end
    end
    d.vendor = vendor
    local facts = {}
    if type(d.facts) == "table" then
        for k, v in pairs(d.facts) do
            local t = type(v)
            if type(k) == "string" and (t == "string" or t == "boolean" or (t == "number" and IsNumber(v))) then
                facts[k] = (t == "string") and v:sub(1, 200) or v
            end
        end
    end
    d.facts = facts
end

local function LoadSaved()
    if type(CraftItOrBuyItDB) ~= "table" then CraftItOrBuyItDB = {} end
    db = CraftItOrBuyItDB
    SanitizeDB(db)
end

-------------------------------------------------------------------------------
-- Chat and errors
-------------------------------------------------------------------------------
local function Print(msg)
    print(C_ACCENT .. ADDON_TITLE .. "|r: " .. msg)
end

local reportedErrors = 0
local function ReportError(err)
    if reportedErrors >= 3 then return end
    reportedErrors = reportedErrors + 1
    Print("error (please report it): " .. tostring(err))
end

local function Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then ReportError(err) end
    return ok
end

local function Fact(key, value)
    if db then db.facts[key] = value end
end

-------------------------------------------------------------------------------
-- Reading the client safely
-------------------------------------------------------------------------------
local function IsSecret(v)
    if issecretvalue then
        local ok, s = pcall(issecretvalue, v)
        if ok and s == true then return true end
    end
    if issecrettable then
        local ok, s = pcall(issecrettable, v)
        if ok and s == true then return true end
    end
    return false
end

-- Calls fn and returns its results, or nothing when fn is missing or raises.
local function Pack(ok, ...)
    if ok then return ... end
end
local function Call(fn, ...)
    if type(fn) == "function" then return Pack(pcall(fn, ...)) end
end

-- t[key] as a plain value, or nil when t is secret, the read raises, or the value is secret.
local function Field(t, key)
    if type(t) ~= "table" or IsSecret(t) then return nil end
    local ok, v = pcall(function() return t[key] end)
    if not ok or IsSecret(v) then return nil end
    return v
end

local function Str(v)
    if type(v) == "string" and not IsSecret(v) then return v end
    return nil
end

local function InCombat()
    local v = Call(InCombatLockdown)
    return v == true or (v ~= nil and v ~= false and not IsSecret(v) and v == 1)
end

local function ShiftDown()
    return Call(IsShiftKeyDown) == true
end

local function Now()
    local t = Call(time)
    return IsNumber(t) and t or nil
end

local function PlayerKey()
    local name = Str(Call(UnitName, "player")) or "?"
    local realm = Str(Call(GetRealmName)) or ""
    return name .. "-" .. realm
end

local function CharData()
    local key = PlayerKey()
    local c = db.chars[key]
    if not c then
        c = { profs = {}, favorites = {} }
        db.chars[key] = c
    end
    return c
end

local function ItemIDFromLink(link)
    link = Str(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
end

local function SpellIDFromLink(link)
    link = Str(link)
    return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) or nil
end

local function RequestItem(id)
    local fn = C_Item and C_Item.RequestLoadItemDataByID
    if type(fn) == "function" then pcall(fn, id) end
end

-------------------------------------------------------------------------------
-- Item info (name, quality, icon, binding)
-------------------------------------------------------------------------------
local itemInfo = {}          -- [itemID] = { name, quality, icon, bind } once the client has it
local waitingForItems = false

local BIND_LINES -- tooltip text -> bind type, for clients whose GetItemInfo has no bindType
local function BindLines()
    if BIND_LINES then return BIND_LINES end
    BIND_LINES = {}
    local function add(s, v) if type(s) == "string" and s ~= "" then BIND_LINES[s] = v end end
    add(rawget(_G, "ITEM_BIND_ON_PICKUP") or "Binds when picked up", 1)
    add(rawget(_G, "ITEM_SOULBOUND") or "Soulbound", 1)
    add(rawget(_G, "ITEM_BIND_QUEST") or "Quest Item", 4)
    add(rawget(_G, "ITEM_BIND_ON_EQUIP") or "Binds when equipped", 2)
    add(rawget(_G, "ITEM_BIND_ON_USE") or "Binds when used", 3)
    return BIND_LINES
end

-- 0 none, 1 soulbound, 2 on equip, 3 on use, 4 quest; nil when the tooltip can't be read.
local function TooltipBind(id)
    local lines = BindLines()
    local info = C_TooltipInfo and C_TooltipInfo.GetItemByID
    if type(info) == "function" then
        local data = Call(info, id)
        local rows = Field(data, "lines")
        if type(rows) == "table" then
            for i = 1, math.min(#rows, 8) do
                local v = lines[Field(rows[i], "leftText") or ""]
                if v then return v end
            end
            return 0
        end
    end
    local name = "CraftItOrBuyItScanTooltip"
    local scan = _G[name]
    if not scan then
        local ok, f = pcall(CreateFrame, "GameTooltip", name, nil, "GameTooltipTemplate")
        if not ok or not f then return nil end
        scan = f
    end
    if not pcall(scan.SetOwner, scan, WorldFrame, "ANCHOR_NONE") then return nil end
    pcall(scan.ClearLines, scan)
    if not pcall(scan.SetItemByID, scan, id) then return nil end
    local n = (scan.NumLines and Call(scan.NumLines, scan)) or 0
    local found = (IsNumber(n) and n > 0) and 0 or nil
    for i = 1, math.min(IsNumber(n) and n or 0, 8) do
        local fs = _G[name .. "TextLeft" .. i]
        local t = fs and Str(Call(fs.GetText, fs))
        if t and lines[t] then found = lines[t]; break end
    end
    pcall(scan.Hide, scan)
    return found
end

local function GetInfo(id)
    if type(id) ~= "number" then return nil end
    local c = itemInfo[id]
    if c then return c end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality, _, _, _, _, _, _, icon, _, _, _, bind = Call(fn, id)
    name = Str(name)
    if not name or name == "" then
        RequestItem(id)
        waitingForItems = true
        return nil
    end
    c = { name = name, quality = IsNumber(quality) and quality or 1, icon = icon }
    if IsNumber(bind) then c.bind = bind else c.bind = TooltipBind(id) end
    itemInfo[id] = c
    return c
end

local function ItemName(id, fallback)
    local c = GetInfo(id)
    if c then return c.name end
    local fn = C_Item and C_Item.GetItemNameByID
    local n = Str(Call(fn, id))
    if n and n ~= "" then return n end
    return fallback or ("item " .. tostring(id))
end

local function ItemIcon(id)
    local c = GetInfo(id)
    if c and c.icon then return c.icon end
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local icon = Call(fn, id)
    if icon ~= nil and not IsSecret(icon) then return icon end
    return QUESTION_ICON
end

local function ColoredName(id, fallback)
    local c = GetInfo(id)
    local hex = QUALITY_HEX[c and c.quality or 1] or "ffffff"
    return "|cff" .. hex .. ItemName(id, fallback) .. "|r"
end

-- Bound items (soulbound or quest) can't be bought from other players.
local function IsBound(id)
    local c = GetInfo(id)
    return c ~= nil and (c.bind == 1 or c.bind == 4)
end

local function RawCount(id, bank)
    local fn = C_Item and C_Item.GetItemCount
    if type(fn) == "function" then
        local n = Call(fn, id, bank, false, bank, bank)
        if IsNumber(n) then return n end
    end
    local n = Call(GetItemCount, id, bank)
    return IsNumber(n) and n or 0
end

local function Owned(id)
    return RawCount(id, db.countBank)
end

local function ItemLink(id)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, link = Call(fn, id)
    return Str(link)
end

-------------------------------------------------------------------------------
-- Prices: Auctionator (public API v1; callerID is our addon name) and vendors
-------------------------------------------------------------------------------
local function AuctionatorAPI()
    local a = rawget(_G, "Auctionator")
    local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
    return nil
end

local function AHPrice(id)
    local api = AuctionatorAPI()
    if not api then return nil end
    local p = Call(api.GetAuctionPriceByItemID, ADDON_NAME, id)
    if IsNumber(p) and p > 0 then return p end
    return nil
end

-- Days since Auctionator last saw it on the AH; nil when unknown.
local function AHAge(id)
    local api = AuctionatorAPI()
    if not api then return nil end
    local a = Call(api.GetAuctionAgeByItemID, ADDON_NAME, id)
    if IsNumber(a) then return a end
    return nil
end

-- Most listed on the latest scan day. Not in the public API, so optional and guarded.
local function Supply(id)
    local a = rawget(_G, "Auctionator")
    local dbase = type(a) == "table" and a.Database
    if type(dbase) ~= "table" or type(dbase.GetPriceHistory) ~= "function" then return nil end
    local h = Call(dbase.GetPriceHistory, dbase, tostring(id))
    if type(h) == "table" and type(h[1]) == "table" and IsNumber(h[1].available) then return h[1].available end
    return nil
end

-- Seconds since Auctionator's last full scan, when it recorded one.
local function LastScanAge()
    local sv = rawget(_G, "AUCTIONATOR_SAVEDVARS")
    local t = type(sv) == "table" and sv.TimeOfLastBrowseScan
    local now = Now()
    if IsNumber(t) and t > 0 and now then return math.max(0, now - t) end
    return nil
end

-- What a vendor charges for one: our own record first, then Auctionator's.
local function VendorPrice(id)
    local p = db.vendor[id]
    if p then return p end
    local api = AuctionatorAPI()
    if api then
        local v = Call(api.GetVendorPriceByItemID, ADDON_NAME, id)
        if IsNumber(v) and v > 0 then return v end
    end
    return nil
end

-- Cheapest way to buy one: price and "vendor" or "ah"; nil when neither is known.
local function BuyOption(id)
    local v, a = VendorPrice(id), AHPrice(id)
    if v and (not a or v <= a) then return v, "vendor" end
    if a then return a, "ah" end
    return nil
end

local function RecordVendorPrices()
    local n = Call(GetMerchantNumItems)
    if not IsNumber(n) then return 0 end
    local count = 0
    for k in pairs(db.vendor) do count = count + 1 end
    local recorded = 0
    for i = 1, math.min(n, 200) do
        local price, qty, avail, extended
        local cmf = rawget(_G, "C_MerchantFrame")
        local t = type(cmf) == "table" and Call(cmf.GetItemInfo, i)
        if type(t) == "table" then
            price, qty, avail, extended = Field(t, "price"), Field(t, "stackCount"), Field(t, "numAvailable"), Field(t, "hasExtendedCost")
        else
            local _
            _, _, price, qty, avail, _, _, extended = Call(GetMerchantItemInfo, i)
        end
        local id = Call(GetMerchantItemID, i)
        if not IsNumber(id) then id = ItemIDFromLink(Call(GetMerchantItemLink, i)) end
        -- Unlimited stock, plain gold price only (no tokens, no limited supply).
        if IsNumber(id) and IsNumber(price) and price > 0 and IsNumber(qty) and qty > 0 and avail == -1 and not extended then
            local unit = price / qty
            if db.vendor[id] or count < MAX_VENDOR then
                if not db.vendor[id] then count = count + 1 end
                db.vendor[id] = unit
                recorded = recorded + 1
            end
        end
    end
    return recorded
end

-------------------------------------------------------------------------------
-- Formatting
-------------------------------------------------------------------------------
-- 12g 34s 5c; short drops copper above a gold, and silver above 100 gold.
local function Money(copper, short)
    copper = math.floor((copper or 0) + 0.5)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 and not (short and g >= 100) then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
    if (c > 0 and not (short and g > 0)) or #parts == 0 then parts[#parts + 1] = "|cffeda55f" .. c .. "c|r" end
    return table.concat(parts, " ")
end

local function Ago(seconds)
    if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. " h ago" end
    return math.floor(seconds / 86400) .. " d ago"
end

local function MadeText(r)
    if r.max > r.min then return "makes " .. r.min .. "-" .. r.max end
    return "makes " .. r.min
end

-------------------------------------------------------------------------------
-- Professions on this character
-------------------------------------------------------------------------------
local CRAFTING = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true,
    Leatherworking = true, Tailoring = true, Cooking = true, ["First Aid"] = true, Mining = true,
    Jewelcrafting = true, Inscription = true }
local WINDOW_ALIAS = { Smelting = "Mining" }        -- window title -> skill name
local OPEN_HINT = { Mining = "Smelting" }           -- what to click to open that window

-- [name] = { rank, max } from the skill list; nil until read; empty when the list shows none.
local detected

local function DetectProfessions()
    local found, read = {}, false
    local n = Call(GetNumSkillLines)
    if IsNumber(n) then
        read = true
        for i = 1, math.min(n, 100) do
            local name, header, _, rank, _, _, maxRank = Call(GetSkillLineInfo, i)
            name = Str(name)
            if name and not header and CRAFTING[name] then
                found[name] = { rank = IsNumber(rank) and rank or nil, max = IsNumber(maxRank) and maxRank or nil }
            end
        end
    end
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local slots = { Call(GetProfessions) }
        for i = 1, 6 do
            local slot = slots[i]
            if IsNumber(slot) then
                local name, _, rank, maxRank = Call(GetProfessionInfo, slot)
                name = Str(name)
                if name and CRAFTING[name] and not found[name] then
                    read = true
                    found[name] = { rank = IsNumber(rank) and rank or nil, max = IsNumber(maxRank) and maxRank or nil }
                end
            end
        end
    end
    if read then detected = found end
    return detected
end

-- Tabs: detected professions plus any we have recipes for (unless the skill list says it's gone).
local function ProfessionTabs()
    local profs = CharData().profs
    local list, seen = {}, {}
    local anyDetected = detected and next(detected) ~= nil
    for name, d in pairs(detected or {}) do
        local p = profs[name]
        list[#list + 1] = { name = name, rank = d.rank or (p and p.rank), max = d.max or (p and p.max), scanned = p ~= nil }
        seen[name] = true
    end
    for name, p in pairs(profs) do
        if not seen[name] and not (anyDetected and CRAFTING[name]) then
            list[#list + 1] = { name = name, rank = p.rank, max = p.max, scanned = true }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-------------------------------------------------------------------------------
-- Reading the open profession window
-------------------------------------------------------------------------------
-- False when the window shows someone else's recipes (a linked profession, a guild or NPC crafter).
local function OwnWindow()
    local T = rawget(_G, "C_TradeSkillUI")
    local checks = { rawget(_G, "IsTradeSkillLinked") or false }
    if type(T) == "table" then
        checks[#checks + 1] = T.IsTradeSkillLinked or false
        checks[#checks + 1] = T.IsTradeSkillGuild or false
        checks[#checks + 1] = T.IsNPCCrafting or false
    end
    for _, fn in ipairs(checks) do
        if fn then
            local v = Call(fn)
            if v == true or v == 1 then return false end
        end
    end
    return true
end

-- Enchanting's wands and oils come back without an item link on some clients; their recipe
-- name is the item's name, which finds the item once the client has seen it.
local function ItemByName(name)
    if type(name) ~= "string" or name:find("^Enchant ") then return nil end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, link = Call(fn, name)
    return ItemIDFromLink(link)
end

local function ReadReagents(numFn, infoFn, linkFn, i)
    local list, missing = {}, false
    local nr = Call(numFn, i)
    for j = 1, (IsNumber(nr) and math.min(nr, MAX_REAGENTS) or 0) do
        local gname, _, count = Call(infoFn, i, j)
        local id = ItemIDFromLink(Call(linkFn, i, j))
        if id and IsNumber(count) and count > 0 then
            list[#list + 1] = { id, count, Str(gname) }
        else
            missing = true
        end
    end
    return list, missing
end

-- The classic profession window (TradeSkillFrame).
local function ReadTradeSkillWindow()
    if type(GetNumTradeSkills) ~= "function" then return nil end
    local name, rank, maxRank = Call(GetTradeSkillLine)
    name = Str(name)
    if not name or name == "" or name == "UNKNOWN" then return nil end
    local n = Call(GetNumTradeSkills)
    if not IsNumber(n) then return nil end
    local out = { name = name, rank = rank, max = maxRank, recipes = {}, partial = false, missing = false, mode = "tradeskill" }
    for i = 1, math.min(n, MAX_RECIPES) do
        local rname, kind, _, expanded = Call(GetTradeSkillInfo, i)
        rname, kind = Str(rname), Str(kind)
        if rname and kind then
            if kind == "header" or kind == "subheader" then
                if not expanded then out.partial = true end
            else
                local spell = SpellIDFromLink(Call(GetTradeSkillRecipeLink, i))
                local outLink = Str(Call(GetTradeSkillItemLink, i))
                local item = ItemIDFromLink(outLink)
                if not item and not (outLink and outLink:find("enchant:")) then item = ItemByName(rname) end
                local lo, hi = Call(GetTradeSkillNumMade, i)
                local reagents, missing = ReadReagents(GetTradeSkillNumReagents, GetTradeSkillReagentInfo,
                    GetTradeSkillReagentItemLink, i)
                if missing then
                    out.missing = true
                elseif #reagents > 0 then
                    local r = { name = rname, item = item, spell = spell, min = lo, max = hi, diff = kind, reagents = reagents }
                    r = SanitizeRecipe(r)
                    if r then out.recipes[spell or ("n:" .. rname)] = r end
                end
            end
        end
    end
    local filter = rawget(_G, "TradeSkillFrameAvailableFilterCheckButton")
    if filter and Call(filter.GetChecked, filter) then out.partial = true end
    return out
end

-- The classic Enchanting window (CraftFrame). Beast Training uses it too, and is skipped.
local function ReadCraftWindow()
    if type(GetNumCrafts) ~= "function" then return nil end
    local name, rank, maxRank = Call(GetCraftDisplaySkillLine)
    name = Str(name)
    if not name or not CRAFTING[name] then return nil end
    local n = Call(GetNumCrafts)
    if not IsNumber(n) then return nil end
    local out = { name = name, rank = rank, max = maxRank, recipes = {}, partial = false, missing = false, mode = "craft" }
    for i = 1, math.min(n, MAX_RECIPES) do
        local rname, _, kind, _, expanded = Call(GetCraftInfo, i)
        rname, kind = Str(rname), Str(kind)
        if rname and kind then
            if kind == "header" or kind == "subheader" then
                if not expanded then out.partial = true end
            else
                local link = Str(Call(GetCraftItemLink, i))
                local item = ItemIDFromLink(link)
                local spell = SpellIDFromLink(Call(GetCraftRecipeLink, i)) or SpellIDFromLink(link)
                if not item then item = ItemByName(rname) end
                local reagents, missing = ReadReagents(GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink, i)
                if missing then
                    out.missing = true
                elseif #reagents > 0 then
                    local r = SanitizeRecipe({ name = rname, item = item, spell = spell, min = 1, max = 1, diff = kind, reagents = reagents })
                    if r then out.recipes[spell or ("n:" .. rname)] = r end
                end
            end
        end
    end
    return out
end

-- Newer clients (C_TradeSkillUI with recipe schematics), used only when the classic API is absent.
local MODERN_DIFF = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }
local function ReadModernWindow()
    local T = rawget(_G, "C_TradeSkillUI")
    if type(T) ~= "table" or type(T.GetAllRecipeIDs) ~= "function" or type(T.GetRecipeSchematic) ~= "function" then
        return nil
    end
    local name, rank, maxRank
    local info = Call(T.GetBaseProfessionInfo)
    name, rank, maxRank = Str(Field(info, "professionName")), Field(info, "skillLevel"), Field(info, "maxSkillLevel")
    if not name then
        name, rank, maxRank = Call(T.GetTradeSkillLine)
        name = Str(name)
    end
    if not name or name == "" then return nil end
    local ids = Call(T.GetAllRecipeIDs)
    if type(ids) ~= "table" then return nil end
    local out = { name = name, rank = rank, max = maxRank, recipes = {}, partial = false, missing = false, mode = "modern" }
    for i = 1, math.min(#ids, MAX_RECIPES) do
        local id = ids[i]
        local ri = IsNumber(id) and Call(T.GetRecipeInfo, id)
        if Field(ri, "learned") == true and Field(ri, "type") ~= "header" then
            local sch = Call(T.GetRecipeSchematic, id, false)
            local reagents, ok = {}, sch ~= nil
            local slots = Field(sch, "reagentSlotSchematics")
            if type(slots) == "table" then
                for _, slot in ipairs(slots) do
                    local qty, rtype = Field(slot, "quantityRequired"), Field(slot, "reagentType")
                    local first = Field(Field(slot, "reagents"), 1)
                    local itemID = Field(first, "itemID")
                    if rtype == nil or rtype == 1 then -- basic reagents only, not optional ones
                        if IsNumber(itemID) and IsNumber(qty) and qty > 0 then
                            reagents[#reagents + 1] = { itemID, qty }
                        else
                            ok = false
                        end
                    end
                end
            end
            if ok and #reagents > 0 then
                local r = SanitizeRecipe({ name = Str(Field(ri, "name")) or ("recipe " .. id), item = Field(sch, "outputItemID"),
                    spell = id, min = Field(sch, "quantityMin"), max = Field(sch, "quantityMax"),
                    diff = MODERN_DIFF[Field(ri, "relativeDifficulty")], reagents = reagents })
                if r then out.recipes[id] = r end
            elseif not ok then
                out.missing = true
            end
        end
    end
    return out
end

local RefreshWindow -- forward
local scanRetries = { trade = 0, craft = 0 }
local scanPending = {}
local QueueScan

local function StoreScan(s)
    local name = WINDOW_ALIAS[s.name] or s.name
    local profs = CharData().profs
    local p = profs[name]
    local isNew = p == nil
    if not p then
        p = { recipes = {} }
        profs[name] = p
    end
    local added, total = 0, 0
    for key, r in pairs(s.recipes) do
        if not p.recipes[key] then added = added + 1 end
        p.recipes[key] = r
    end
    for _ in pairs(p.recipes) do total = total + 1 end
    p.rank = IsNumber(s.rank) and s.rank or p.rank
    p.max = IsNumber(s.max) and s.max or p.max
    p.scanned = Now()
    p.partial = s.partial or nil
    return name, isNew, added, total
end

local announced = {}
local function ScanOpenWindow(which)
    if not OwnWindow() then return end
    local s
    if which == "craft" then
        s = ReadCraftWindow()
    else
        s = ReadTradeSkillWindow() or ReadModernWindow()
    end
    if not s then return end
    Fact("lastScanMode", s.mode)
    if next(s.recipes) == nil then
        if s.missing then QueueScan(which, 1.5, true) end
        return
    end
    local name, isNew, added, total = StoreScan(s)
    Fact("lastScan", name .. " " .. total .. " recipes (" .. s.mode .. ")")
    if isNew then
        Print("read " .. total .. " " .. name .. " recipes. Type /cibi to see which are cheaper to craft.")
        announced[name] = true
    elseif added > 0 and announced[name] then
        Print("added " .. added .. " " .. name .. (added == 1 and " recipe." or " recipes."))
    elseif added > 0 then
        Print("added " .. added .. " new " .. name .. (added == 1 and " recipe." or " recipes."))
        announced[name] = true
    end
    if s.missing then
        QueueScan(which, 1.5, true)
    else
        scanRetries[which] = 0
    end
    RefreshWindow()
end

QueueScan = function(which, delay, isRetry)
    if isRetry then
        if scanRetries[which] >= 3 then return end
        scanRetries[which] = scanRetries[which] + 1
    end
    if scanPending[which] then return end
    scanPending[which] = true
    C_Timer.After(delay, function()
        scanPending[which] = false
        Safe(ScanOpenWindow, which)
    end)
end

-------------------------------------------------------------------------------
-- Costing
-------------------------------------------------------------------------------
-- verdict kinds, in the order the default sort shows them
local KIND_ORDER = { craft = 1, notonah = 2, even = 3, buy = 4, unknown = 5, blocked = 6, craftonly = 7 }
local MAX_DEPTH = 3

local function AvgMade(r) return (r.min + r.max) / 2 end

-- Everything the current character can craft, by the item it makes.
local function Producers()
    local map = {}
    for _, p in pairs(CharData().profs) do
        for _, r in pairs(p.recipes) do
            if r.item then
                map[r.item] = map[r.item] or {}
                table.insert(map[r.item], r)
            end
        end
    end
    return map
end

local function NewContext()
    return { unit = {}, visiting = {}, owned = {}, producers = Producers() }
end

local function OwnedIn(c, id)
    local n = c.owned[id]
    if n == nil then
        n = Owned(id)
        c.owned[id] = n
    end
    return n
end

local EvaluateCraft -- forward

-- The cheapest way to get one of `id`: { unit, source = "vendor"|"ah"|"craft", recipe } or
-- { source = "bound" } (can't be bought) or { source = "none" } (no price anywhere).
local function ReagentUnit(id, c, depth)
    local memoKey = id * 8 + depth
    local m = c.unit[memoKey]
    if m then return m end
    local best
    local price, src = BuyOption(id)
    if price then best = { unit = price, source = src } end
    local list = c.producers[id]
    if db.nested and list and depth < MAX_DEPTH and not c.visiting[id] then
        c.visiting[id] = true
        for _, r in ipairs(list) do
            local e = EvaluateCraft(r, c, depth + 1)
            if e.complete and e.craftUnit and (not best or e.craftUnit < best.unit) then
                best = { unit = e.craftUnit, source = "craft", recipe = r }
            end
        end
        c.visiting[id] = nil
    end
    if not best then best = { source = IsBound(id) and "bound" or "none" } end
    c.unit[memoKey] = best
    return best
end

-- The crafting side of a recipe. Lines describe each ingredient; craftUnit is the cost of one
-- item made (nil when something can't be priced).
EvaluateCraft = function(r, c, depth)
    local e = { recipe = r, lines = {}, total = 0, complete = true, missing = {}, made = AvgMade(r) }
    for _, g in ipairs(r.reagents) do
        local id, n = g[1], g[2]
        local u = ReagentUnit(id, c, depth)
        local line = { id = id, n = n, name = g[3], source = u.source, unit = u.unit, recipe = u.recipe }
        if depth == 0 then
            line.have = OwnedIn(c, id)
            line.age = (u.source == "ah") and AHAge(id) or nil
        end
        if u.source == "bound" or u.source == "none" then
            if depth == 0 and line.have >= n then
                -- Can't buy it, but you have enough: it costs you nothing to use.
                line.source, line.cost = "yours", 0
            else
                e.complete = false
                e.missing[#e.missing + 1] = { id = id, name = g[3], bound = u.source == "bound" }
                if u.source == "bound" then e.blocked = true end
            end
        else
            local pay = n
            if db.useOwned and depth == 0 and line.have > 0 then
                pay = math.max(0, n - line.have)
                line.usedOwn = n - pay
            end
            line.cost = u.unit * pay
            e.total = e.total + line.cost
        end
        e.lines[#e.lines + 1] = line
    end
    e.craftUnit = e.complete and (e.total / e.made) or nil
    return e
end

-- Craft side plus buy side and a verdict.
local function Evaluate(r, c)
    local e = EvaluateCraft(r, c, 0)
    if not r.item then
        e.kind, e.reason = "craftonly", "An enchant: there's no item to buy."
        return e
    end
    local info = GetInfo(r.item)
    if info and (info.bind == 1 or info.bind == 4) then
        e.kind, e.reason = "craftonly", "Soulbound when made: it can't be bought."
        return e
    end
    e.buyUnit, e.buySource = BuyOption(r.item)
    if e.buySource == "ah" then
        e.buyAge = AHAge(r.item)
        e.supply = Supply(r.item)
    end
    if e.blocked then
        e.kind = "blocked"
    elseif not e.complete then
        e.kind = "unknown"
    elseif not e.buyUnit then
        e.kind = "notonah"
    else
        local diff = e.buyUnit - e.craftUnit
        if math.abs(diff) <= math.max(1, e.buyUnit * 0.02) then
            e.kind, e.savings = "even", math.abs(diff)
        elseif diff > 0 then
            e.kind, e.savings = "craft", diff
            e.pct = math.floor(diff / e.buyUnit * 100 + 0.5)
        else
            e.kind, e.savings = "buy", -diff
            e.pct = e.craftUnit > 0 and math.floor(-diff / e.craftUnit * 100 + 0.5) or nil
        end
    end
    return e
end

local function MissingText(e, maxNames)
    local names = {}
    for i, m in ipairs(e.missing) do
        if i > (maxNames or 2) then
            names[#names + 1] = "+" .. (#e.missing - i + 1) .. " more"
            break
        end
        names[#names + 1] = ItemName(m.id, m.name)
    end
    return table.concat(names, ", ")
end

local function VerdictShort(e)
    local k = e.kind
    if k == "craft" then return C_GOOD .. "Craft|r  +" .. Money(e.savings, true) end
    if k == "buy" then return C_WARN .. "Buy|r  +" .. Money(e.savings, true) end
    if k == "even" then return C_DIM .. "About even|r" end
    if k == "notonah" then return C_GOOD .. "Craft|r  " .. C_DIM .. "not on AH|r" end
    if k == "blocked" then return C_BAD .. "needs soulbound|r" end
    if k == "unknown" then return C_DIM .. "missing price|r" end
    return C_DIM .. "craft only|r"
end

local function VerdictLong(e)
    local k = e.kind
    local pct = e.pct and (" (" .. e.pct .. "%)") or ""
    if k == "craft" then return C_GOOD .. "Craft it|r: saves " .. Money(e.savings) .. " each" .. pct end
    if k == "buy" then return C_WARN .. "Buy it|r: saves " .. Money(e.savings) .. " each" .. pct end
    if k == "even" then return C_DIM .. "About even|r: within " .. Money(e.savings) .. " either way" end
    if k == "notonah" then return C_GOOD .. "Craft it|r: Auctionator has no price for the finished item" end
    if k == "blocked" then
        local names = {}
        for _, m in ipairs(e.missing) do
            if m.bound then names[#names + 1] = ItemName(m.id, m.name) end
        end
        return C_BAD .. "Needs " .. table.concat(names, ", ") .. "|r: soulbound, and you don't have enough"
    end
    if k == "unknown" then return C_DIM .. "Can't tell yet|r: no price for " .. MissingText(e, 3) end
    return C_DIM .. "Craft only|r: " .. (e.reason or "")
end

-------------------------------------------------------------------------------
-- Building the list
-------------------------------------------------------------------------------
-- A recipe's id in favorites and selection: "Tailoring/2385".
local function EntryID(e)
    return e.prof .. "/" .. tostring(e.key)
end

local function IsFavorite(e)
    return CharData().favorites[EntryID(e)] == true
end

local function ToggleFavorite(e)
    local favs, id = CharData().favorites, EntryID(e)
    if favs[id] then
        favs[id] = nil
        return false
    end
    local n = 0
    for _ in pairs(favs) do n = n + 1 end
    if n >= MAX_FAVORITES then
        Print("you already have " .. MAX_FAVORITES .. " favorites. Remove one first.")
        return false
    end
    favs[id] = true
    return true
end

-- Favorites skip the list filters (so they never disappear); search and tabs still apply.
local function Passes(e, search)
    local k = e.kind
    if not e.fav then
        if k == "craftonly" and not db.showCraftOnly then return false end
        if db.onlyCraftWins and k ~= "craft" and k ~= "notonah" then return false end
        if db.hideTrivial and e.recipe.diff == "trivial" then return false end
    end
    if search ~= "" then
        local name = (e.recipe.item and ItemName(e.recipe.item, e.recipe.name) or e.recipe.name):lower()
        if not name:find(search, 1, true) and not e.recipe.name:lower():find(search, 1, true) then return false end
    end
    return true
end

local function DisplayName(e)
    local r = e.recipe
    return r.item and ItemName(r.item, r.name) or r.name
end

local SORTERS = {
    verdict = function(a, b)
        local ka, kb = KIND_ORDER[a.kind], KIND_ORDER[b.kind]
        if ka ~= kb then return ka < kb end
        if a.kind == "craft" and a.savings ~= b.savings then return a.savings > b.savings end
        if a.kind == "buy" and a.savings ~= b.savings then return a.savings < b.savings end
        return a.sortName < b.sortName
    end,
    name = function(a, b)
        if a.sortName ~= b.sortName then return a.sortName < b.sortName end
        return (a.craftUnit or 0) < (b.craftUnit or 0)
    end,
    craft = function(a, b)
        if (a.craftUnit ~= nil) ~= (b.craftUnit ~= nil) then return a.craftUnit ~= nil end
        if a.craftUnit and a.craftUnit ~= b.craftUnit then return a.craftUnit < b.craftUnit end
        return a.sortName < b.sortName
    end,
    buy = function(a, b)
        if (a.buyUnit ~= nil) ~= (b.buyUnit ~= nil) then return a.buyUnit ~= nil end
        if a.buyUnit and a.buyUnit ~= b.buyUnit then return a.buyUnit < b.buyUnit end
        return a.sortName < b.sortName
    end,
}

-- Every recipe of `tab` ("All" or a profession), evaluated, filtered and sorted.
local function BuildRows(tab, search)
    local c = NewContext()
    local char = CharData()
    local rows, total = {}, 0
    for pname, p in pairs(char.profs) do
        if tab == "All" or tab == pname then
            for key, r in pairs(p.recipes) do
                total = total + 1
                local e = Evaluate(r, c)
                e.prof, e.key = pname, key
                e.fav = char.favorites[EntryID(e)] == true
                if Passes(e, search or "") then
                    e.sortName = DisplayName(e):lower()
                    rows[#rows + 1] = e
                end
            end
        end
    end
    -- Favorites always first, whatever the sort (and its direction); then the chosen sort.
    local sorter = SORTERS[db.sortKey] or SORTERS.verdict
    local reverse = db.sortReverse
    table.sort(rows, function(a, b)
        if a.fav ~= b.fav then return a.fav end
        if reverse then return sorter(b, a) end
        return sorter(a, b)
    end)
    return rows, total, c
end

-------------------------------------------------------------------------------
-- Shopping list (Auctionator)
-------------------------------------------------------------------------------
local SHOPPING_LIST_NAME = "Craft It or Buy It"

-- What to buy for `amount` of the selected recipe's item: the item itself when buying wins,
-- otherwise the ingredients (and the ingredients of ingredients you'd rather craft), minus
-- what you already have. Returns the auction house list, then what to buy from a vendor.
local function ShoppingNeeds(e, amount, c)
    local needs, order, vendorOrder, left = {}, {}, {}, {}
    local function add(id, n, name, fromVendor)
        if n <= 0 then return end
        if not needs[id] then
            needs[id] = { id = id, name = ItemName(id, name), need = 0 }
            local list = fromVendor and vendorOrder or order
            list[#list + 1] = needs[id]
        end
        needs[id].need = needs[id].need + n
    end
    local function take(id, n) -- use what you own first
        if left[id] == nil then left[id] = OwnedIn(c, id) end
        local used = math.min(left[id], n)
        left[id] = left[id] - used
        return n - used
    end
    local expand
    expand = function(r, crafts, depth)
        for _, g in ipairs(r.reagents) do
            local id = g[1]
            local need = take(id, g[2] * crafts)
            if need > 0 then
                local u = ReagentUnit(id, c, depth)
                if u.source == "craft" and u.recipe and depth < MAX_DEPTH then
                    expand(u.recipe, math.ceil(need / AvgMade(u.recipe)), depth + 1)
                elseif u.source ~= "bound" then
                    add(id, need, g[3], u.source == "vendor")
                end
            end
        end
    end
    if e.recipe.item and (e.kind == "buy" or e.kind == "even") then
        add(e.recipe.item, take(e.recipe.item, amount), e.recipe.name, e.buySource == "vendor")
        return order, vendorOrder, "item"
    end
    expand(e.recipe, math.ceil(amount / e.made), 0)
    return order, vendorOrder, "reagents"
end

local function MakeShoppingList(e, amount)
    local api = AuctionatorAPI()
    if not api or type(api.CreateShoppingList) ~= "function" or type(api.ConvertToSearchString) ~= "function" then
        Print("making a shopping list needs Auctionator.")
        return false
    end
    local order, vendorOrder = ShoppingNeeds(e, amount, NewContext())
    local vendorParts = {}
    for _, n in ipairs(vendorOrder) do vendorParts[#vendorParts + 1] = n.need .. " " .. n.name end
    local vendorText = #vendorParts > 0 and (" From a vendor: " .. table.concat(vendorParts, ", ") .. ".") or ""
    if #order == 0 then
        if #vendorParts > 0 then
            Print("nothing to buy on the auction house." .. vendorText)
        else
            Print("you already have everything for " .. amount .. " " .. DisplayName(e) .. ". Nothing to buy.")
        end
        return false
    end
    local strings, parts = {}, {}
    for _, n in ipairs(order) do
        local s = Call(api.ConvertToSearchString, ADDON_NAME, { searchString = n.name, isExact = true, quantity = n.need })
        if type(s) == "string" then
            strings[#strings + 1] = s
            parts[#parts + 1] = n.need .. " " .. n.name
        end
    end
    local ok, err = pcall(api.CreateShoppingList, ADDON_NAME, SHOPPING_LIST_NAME, strings)
    if not ok then
        Print("Auctionator refused the shopping list: " .. tostring(err))
        return false
    end
    Print("made the Auctionator shopping list \"" .. SHOPPING_LIST_NAME .. "\": " .. table.concat(parts, ", ") ..
        ". At the auction house, open Auctionator's Shopping tab." .. vendorText)
    return true
end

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
    text:SetText(label)
    b.label = text
    b:SetWidth(14 + 8 + math.ceil(text:GetStringWidth()) + 4)

    function b:Refresh() mark:SetShown(getter() and true or false) end
    b:SetScript("OnClick", function(self)
        setter(not getter())
        self:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        SetTexColor(border, ACCENT)
        ShowTooltip(self, tooltip)
    end)
    b:SetScript("OnLeave", function()
        SetTexColor(border, WIDGET_BORDER)
        GameTooltip:Hide()
    end)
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
        if v ~= getter() then setter(v) end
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

local function GetVersion()
    local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = Call(fn, ADDON_NAME, "Version")
    return Str(v)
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
    local link = itemID and ItemLink(itemID)
    if link and type(ChatEdit_InsertLink) == "function" then pcall(ChatEdit_InsertLink, link) end
end

-------------------------------------------------------------------------------
-- Main window
-------------------------------------------------------------------------------
local WIN_W, WIN_H = 820, 520
local LIST_X, LIST_TOP, LIST_W = 12, -126, 496
local ROW_H, NUM_ROWS = 22, 15
local DETAIL_X = LIST_X + LIST_W + 18
local DETAIL_W = WIN_W - DETAIL_X - 12
local MAX_DETAIL_LINES = 10

local mainWindow, options
local RefreshOptions, UpdateMinimapButton, OpenOptions

local STAR_TEXTURE = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local STAR_TIP = "Favorite: always listed at the top, even when a filter would hide it.\n" ..
    "Right-clicking a recipe does the same."

-- A star button: gold when on, a faint grey outline of itself when off.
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
        f.selected = EntryID(self.entry)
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
        return "No price: Auctionator hasn't seen it on the auction house, and no vendor price is known.\n" ..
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

    d.summary = CreateText(d, 11, TEXT_MAIN)
    d.summary:SetPoint("LEFT", d, "LEFT", 10, 0)
    d.summary:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    d.summary:SetSpacing(4)
    d.verdict = CreateText(d, 12, TEXT_MAIN)
    d.verdict:SetPoint("LEFT", d, "LEFT", 10, 0)
    d.verdict:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    d.verdict:SetSpacing(2)
    d.notes = CreateText(d, 10, TEXT_DIM)
    d.notes:SetPoint("LEFT", d, "LEFT", 10, 0)
    d.notes:SetPoint("RIGHT", d, "RIGHT", -10, 0)
    d.notes:SetSpacing(2)

    -- Amount and shopping list along the bottom of the pane.
    d.amountLabel = CreateText(d, 11, TEXT_DIM)
    d.amountLabel:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", 10, 15)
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
    d.shop = CreateFlatButton(d, "Shopping list", 104, 22)
    d.shop:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -10, 10)
    d.shop:SetScript("OnClick", function()
        if d.entry then Safe(MakeShoppingList, d.entry, f.amount or 1) end
    end)
    d.amountWidgets = { d.amountLabel, minus, d.amountText, plus, d.shop }

    d.empty = CreateText(d, 11, TEXT_DIM, "CENTER")
    d.empty:SetPoint("CENTER", d, "CENTER", 0, 20)
    d.empty:SetWidth(DETAIL_W - 30)
    d.empty:SetText("Click a recipe to see what goes into it, where each price comes from, " ..
        "and to make a shopping list.")

    function d:Show_(e, amount)
        self.entry = e
        local showing = e ~= nil
        self.empty:SetShown(not showing)
        for _, w in ipairs(self.amountWidgets) do w:SetShown(showing) end
        self.icon:SetShown(showing)
        self.star:SetShown(showing)
        self.title:SetShown(showing)
        self.sub:SetShown(showing)
        self.summary:SetShown(showing)
        self.verdict:SetShown(showing)
        self.notes:SetShown(showing)
        if not showing then
            for _, l in ipairs(self.lines) do l:Hide() end
            return
        end
        local r = e.recipe
        self.star:SetOn(e.fav)
        self.icon:SetTexture(r.item and ItemIcon(r.item) or QUESTION_ICON)
        self.title:SetText(r.item and ColoredName(r.item, r.name) or r.name)
        local sub = e.prof .. "  ·  " .. MadeText(r)
        if r.item and r.name ~= ItemName(r.item, r.name) then sub = sub .. "  ·  " .. r.name end
        self.sub:SetText(sub)

        local stale = false
        for i, l in ipairs(self.lines) do
            local line = e.lines[i]
            if line then
                l.id = line.id
                l.icon:SetTexture(ItemIcon(line.id))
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
        local shown = math.min(#e.lines, MAX_DETAIL_LINES)
        local y = -54 - shown * 19 - 8

        local s = {}
        local made = e.made ~= 1 and (C_DIM .. " (" .. string.format("%.1f", e.made):gsub("%.0$", "") .. " made per craft)|r") or ""
        s[#s + 1] = "Craft (each): " .. (e.craftUnit and Money(e.craftUnit) or (C_DIM .. "?|r")) .. made
        if r.item and e.kind ~= "craftonly" then
            local buy = e.buyUnit and Money(e.buyUnit) or (C_DIM .. "not on the AH|r")
            if e.buySource == "vendor" then buy = buy .. C_DIM .. " (vendor)|r" end
            if e.buyAge and e.buyAge >= db.staleDays then
                buy = buy .. C_WARN .. " (" .. e.buyAge .. "d old)|r"
            end
            s[#s + 1] = "Buy (each): " .. buy
        end
        self.summary:ClearAllPoints()
        self.summary:SetPoint("TOPLEFT", self, "TOPLEFT", 10, y)
        self.summary:SetPoint("RIGHT", self, "RIGHT", -10, 0)
        self.summary:SetText(table.concat(s, "\n"))
        y = y - #s * 16 - 8

        self.verdict:ClearAllPoints()
        self.verdict:SetPoint("TOPLEFT", self, "TOPLEFT", 10, y)
        self.verdict:SetPoint("RIGHT", self, "RIGHT", -10, 0)
        self.verdict:SetText(VerdictLong(e))
        y = y - 36

        local notes = {}
        if stale then notes[#notes + 1] = C_WARN .. "*|r price last seen " .. db.staleDays .. "+ days ago" end
        if db.supplyWarning and e.supply and e.supply < amount and (e.kind == "buy" or e.kind == "even") then
            notes[#notes + 1] = "Only " .. e.supply .. " were listed on the last scan."
        end
        if db.useOwned then notes[#notes + 1] = "Ingredients you have count as free (Options)." end
        self.notes:ClearAllPoints()
        self.notes:SetPoint("TOPLEFT", self, "TOPLEFT", 10, y)
        self.notes:SetPoint("RIGHT", self, "RIGHT", -10, 0)
        self.notes:SetText(table.concat(notes, "\n"))

        self.amountText:SetText(tostring(amount))
        local api = AuctionatorAPI()
        local canShop = api ~= nil and type(api.CreateShoppingList) == "function" and e.kind ~= "blocked"
        self.shop:SetUsable(canShop)
        if e.recipe.item and (e.kind == "buy" or e.kind == "even") then
            self.shop.tooltip = "Make an Auctionator shopping list called \"" .. SHOPPING_LIST_NAME .. "\" with " ..
                amount .. " " .. DisplayName(e) .. ", minus what you already have.\nIt replaces the list from last time."
        else
            self.shop.tooltip = "Make an Auctionator shopping list called \"" .. SHOPPING_LIST_NAME ..
                "\" with the ingredients for " .. amount .. " " .. DisplayName(e) ..
                ", minus what you already have.\nIngredients that are cheaper to craft are broken down into theirs." ..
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
    clear:SetScript("OnClick", function() box:SetText(""); box:ClearFocus() end)
    clear:Hide()
    local pending = 0
    box:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "" and not self:HasFocus())
        clear:SetShown(text ~= "")
        pending = pending + 1
        local mine = pending
        C_Timer.After(0.25, function() -- debounce: rebuild once typing pauses
            if mine == pending then
                f.search = (self:GetText() or ""):lower():match("^%s*(.-)%s*$")
                f.offset = 0
                Safe(f.Refresh, f)
            end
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
    s:SetHeight(NUM_ROWS * ROW_H - 2)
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

local COLUMNS = {
    { key = "name", label = "Item", x = 47, w = 130, justify = "LEFT",
        tip = "Sort by name.\nFavorites (gold star) always stay at the top." },
    { key = "craft", label = "Craft (each)", x = 188, w = 86, justify = "RIGHT",
        tip = "What one costs to make: ingredients at the cheapest price you can get them,\ndivided by how many one craft makes." },
    { key = "buy", label = "Buy (each)", x = 278, w = 86, justify = "RIGHT",
        tip = "The finished item's lowest price on the auction house (Auctionator's last scan),\nor a vendor's price when a vendor sells it for less." },
    { key = "verdict", label = "Verdict", x = 374, w = 116, justify = "LEFT",
        tip = "Which is cheaper and by how much per item.\nSorted: best to craft first, then about even, then buy." },
}

local function CreateMainWindow()
    local version = GetVersion()
    local f = CreateWindow("CraftItOrBuyItWindow", WIN_W, WIN_H, "windowPosition", 0, 40,
        version and ("v" .. version) or nil)
    f.offset, f.search, f.amount = 0, "", 1
    f.rowsData = {}

    -- Profession tabs
    f.tabs = {}
    local function TabButton(i)
        local b = f.tabs[i]
        if b then return b end
        b = CreateFlatButton(f, "", 80, 22)
        b:SetScript("OnClick", function(self)
            db.tab = self.tabName
            f.offset, f.selected = 0, nil
            Safe(f.Refresh, f)
        end)
        f.tabs[i] = b
        return b
    end

    -- Filters
    f.searchBox = CreateSearchBox(f)
    f.searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -72)
    local function Filter(label, key, tip)
        local cb = CreateCheckbox(f, label, function() return db[key] end, function(v)
            db[key] = v
            f.offset = 0
            Safe(f.Refresh, f)
            RefreshOptions()
        end, tip)
        return cb
    end
    f.filters = {
        Filter("Crafting wins only", "onlyCraftWins", "Only show recipes that are cheaper to craft than to buy."),
        Filter("Hide grey", "hideTrivial", "Hide recipes too easy to give you skill points."),
        Filter("Show craft-only", "showCraftOnly",
            "Also list things you can't buy: enchants and items that are soulbound when made.\nThey show their crafting cost only."),
    }
    local fx = 196
    for _, cb in ipairs(f.filters) do
        cb:SetPoint("LEFT", f.searchBox, "LEFT", fx - 12, 0)
        fx = fx + cb:GetWidth() + 16
    end

    -- Column headers
    f.headers = {}
    for _, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, f)
        h:SetSize(col.w, 18)
        h:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X + col.x, LIST_TOP + 22)
        h.text = CreateText(h, 10, TEXT_DIM, col.justify)
        h.text:SetAllPoints(h)
        h.col = col
        h:SetScript("OnClick", function()
            if db.sortKey == col.key then db.sortReverse = not db.sortReverse
            else db.sortKey, db.sortReverse = col.key, false end
            f.offset = 0
            Safe(f.Refresh, f)
        end)
        h:SetScript("OnEnter", function(self)
            self.text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
            ShowTooltip(self, col.tip .. "\n\nClick to sort; click again to reverse.")
        end)
        h:SetScript("OnLeave", function(self)
            local c = db.sortKey == col.key and TEXT_MAIN or TEXT_DIM
            self.text:SetTextColor(c[1], c[2], c[3])
            GameTooltip:Hide()
        end)
        f.headers[#f.headers + 1] = h
    end

    -- Rows, scroll bar, mouse wheel
    f.rows = {}
    for i = 1, NUM_ROWS do f.rows[i] = CreateRow(f, i) end
    f.scroll = CreateScrollBar(f, function(v)
        if v ~= f.offset then
            f.offset = v
            f:Draw()
        end
    end)
    local wheel = CreateFrame("Frame", nil, f)
    wheel:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_X, LIST_TOP)
    wheel:SetSize(LIST_W, NUM_ROWS * ROW_H)
    wheel:EnableMouseWheel(true)
    wheel:SetScript("OnMouseWheel", function(_, delta)
        local maxOffset = math.max(0, #f.rowsData - NUM_ROWS)
        local v = math.max(0, math.min(maxOffset, f.offset - delta * 3))
        f.scroll:SetValue(v)
    end)
    f.empty = CreateText(f, 12, TEXT_DIM, "CENTER")
    f.empty:SetPoint("TOP", f, "TOPLEFT", LIST_X + LIST_W / 2, LIST_TOP - 40)
    f.empty:SetWidth(LIST_W - 40)
    f.empty:SetSpacing(4)

    f.detail = CreateDetail(f)

    -- Footer
    local opts = CreateFlatButton(f, "Options", 80, 22)
    opts:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 12)
    opts.tooltip = "How costs are worked out, and the minimap button."
    opts:SetScript("OnClick", function() OpenOptions() end)
    local refresh = CreateFlatButton(f, "Refresh", 80, 22)
    refresh:SetPoint("LEFT", opts, "RIGHT", 8, 0)
    refresh.tooltip = "Reread prices and what's in your bags.\nRecipes update on their own when you open a profession window."
    refresh:SetScript("OnClick", function() Safe(f.Refresh, f) end)
    f.status = CreateText(f, 10, TEXT_DIM)
    f.status:SetPoint("LEFT", refresh, "RIGHT", 12, 0)
    f.status:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.status:SetWordWrap(false)

    local function SelectedEntry()
        if not f.selected then return nil end
        for _, e in ipairs(f.rowsData) do
            if EntryID(e) == f.selected then return e end
        end
        return nil
    end

    -- Star or unstar a recipe, then rebuild so it moves to (or out of) the top.
    function f:ToggleFavorite(e)
        ToggleFavorite(e)
        Safe(self.Refresh, self)
    end

    -- Draw what's already built (scrolling, selection) without recomputing prices.
    function f:Draw()
        local maxOffset = math.max(0, #self.rowsData - NUM_ROWS)
        self.offset = math.max(0, math.min(maxOffset, self.offset or 0))
        for i = 1, NUM_ROWS do
            local row, e = self.rows[i], self.rowsData[self.offset + i]
            if e then
                local r = e.recipe
                row.entry = e
                row.icon:SetTexture(r.item and ItemIcon(r.item) or QUESTION_ICON)
                row.name:SetText(r.item and ColoredName(r.item, r.name) or r.name)
                local dc = DIFF_COLOR[r.diff or ""]
                if dc then
                    SetTexColor(row.diff, dc)
                    row.diff:Show()
                else
                    row.diff:Hide()
                end
                row.craft:SetText(e.craftUnit and Money(e.craftUnit, true) or (C_DIM .. "?|r"))
                local buy
                if e.kind == "craftonly" then buy = C_DIM .. "-|r"
                elseif e.buyUnit then
                    buy = Money(e.buyUnit, true)
                    if e.buyAge and e.buyAge >= db.staleDays then buy = C_WARN .. "*|r" .. buy end
                else buy = C_DIM .. "none|r" end
                row.buy:SetText(buy)
                row.verdict:SetText(VerdictShort(e))
                row.star:SetOn(e.fav)
                row.selected = EntryID(e) == self.selected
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
        DetectProfessions()
        local tabs = ProfessionTabs()
        -- Tabs: All + each profession; unread ones are dimmed.
        local valid = { All = true }
        for _, t in ipairs(tabs) do valid[t.name] = true end
        if not valid[db.tab] then db.tab = "All" end
        local x = 12
        local all = TabButton(1)
        all.tabName = "All"
        all.label:SetText("All")
        all:SetWidth(50)
        all:ClearAllPoints()
        all:SetPoint("TOPLEFT", self, "TOPLEFT", x, -42)
        all:SetActive(db.tab == "All")
        all.tooltip = "Every profession together."
        all:Show()
        x = x + 50 + 6
        local tabInfo
        for i, t in ipairs(tabs) do
            local b = TabButton(i + 1)
            b.tabName = t.name
            local rank = t.rank and (C_DIM .. " " .. t.rank .. "|r") or ""
            b.label:SetText((t.scanned and t.name or (C_DIM .. t.name .. "|r")) .. rank)
            local w = math.max(70, math.ceil(b.label:GetStringWidth()) + 20)
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", self, "TOPLEFT", x, -42)
            b:SetActive(db.tab == t.name)
            b.tooltip = t.scanned and (t.name .. (t.rank and (" " .. t.rank .. (t.max and ("/" .. t.max) or "")) or ""))
                or (t.name .. ": not read yet. Open your " .. (OPEN_HINT[t.name] or t.name) .. " window once.")
            b:Show()
            x = x + w + 6
            if t.name == db.tab then tabInfo = t end
        end
        for i = #tabs + 2, #self.tabs do self.tabs[i]:Hide() end

        for _, cb in ipairs(self.filters) do cb:Refresh() end
        for _, h in ipairs(self.headers) do
            local arrow = ""
            if db.sortKey == h.col.key then arrow = db.sortReverse and " ^" or " v" end
            h.text:SetText(h.col.label .. arrow)
            local c = db.sortKey == h.col.key and TEXT_MAIN or TEXT_DIM
            h.text:SetTextColor(c[1], c[2], c[3])
        end

        waitingForItems = false
        local rows, total = BuildRows(db.tab, self.search)
        self.rowsData = rows

        -- Empty states
        local empty
        if #tabs == 0 then
            empty = "No crafting professions found on this character.\n\n" ..
                "Learn one from a trainer, or open a profession window you already have."
        elseif db.tab ~= "All" and tabInfo and not tabInfo.scanned then
            empty = "Open your " .. (OPEN_HINT[db.tab] or db.tab) .. " window once so " .. ADDON_TITLE ..
                " can read your recipes.\nIt remembers them after that."
        elseif total == 0 then
            local unread = {}
            for _, t in ipairs(tabs) do if not t.scanned then unread[#unread + 1] = OPEN_HINT[t.name] or t.name end end
            empty = "No recipes read yet. Open each profession window once (" .. table.concat(unread, ", ") ..
                ") so " .. ADDON_TITLE .. " can read your recipes."
        elseif #rows == 0 then
            empty = "Nothing matches these filters."
            if not db.showCraftOnly then empty = empty .. "\n\nEnchants and soulbound items are hidden: tick \"Show craft-only\"." end
        end
        self.empty:SetText(empty or "")
        self.empty:SetShown(empty ~= nil)

        -- Footer status
        local api = AuctionatorAPI()
        local parts = {}
        if not api then
            parts[#parts + 1] = C_BAD .. "Auctionator isn't loaded: no auction prices.|r"
        else
            local age = LastScanAge()
            parts[#parts + 1] = "Prices: Auctionator" .. (age and (", full scan " .. Ago(age)) or "")
        end
        local partial = {}
        for name, p in pairs(CharData().profs) do
            if p.partial and (db.tab == "All" or db.tab == name) then partial[#partial + 1] = name end
        end
        if #partial > 0 then
            table.sort(partial)
            parts[#parts + 1] = C_WARN .. table.concat(partial, ", ") ..
                ": some recipes were hidden by a collapsed category or filter; reopen it with everything shown.|r"
        end
        parts[#parts + 1] = #rows .. " of " .. total .. " recipes"
        self.status:SetText(table.concat(parts, "   ·   "))

        self:Draw()
        -- Item names and icons the client didn't have yet: try again once they arrive.
        if waitingForItems then Fact("waitingForItems", true) end
    end

    f:SetScript("OnShow", function(self) Safe(self.Refresh, self) end)
    return f
end

local function ShowWindow()
    if not mainWindow then mainWindow = CreateMainWindow() end
    mainWindow:Show()
end

local function ToggleWindow()
    if not mainWindow then mainWindow = CreateMainWindow() end
    mainWindow:SetShown(not mainWindow:IsShown())
end

RefreshWindow = function()
    if mainWindow and mainWindow:IsShown() then Safe(mainWindow.Refresh, mainWindow) end
end

-------------------------------------------------------------------------------
-- Options window and Settings page
-------------------------------------------------------------------------------
local function CreateOptions()
    local version = GetVersion()
    local f = CreateWindow("CraftItOrBuyItOptions", 440, 330, "optionsPosition", 300, 40,
        "Options" .. (version and ("   v" .. version) or ""))
    local controls = {}
    local function Track(c) controls[#controls + 1] = c; return c end
    local function DbCheck(label, key, x, y, tooltip, after)
        local cb = CreateCheckbox(f, label, function() return db[key] end, function(v)
            db[key] = v
            if after then after() end
            RefreshOptions()
            RefreshWindow()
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
        "Include your bank when counting what you have\n(for \"What I have is free\" and the shopping list).")
    DbCheck("Warn when supply is thin", "supplyWarning", 240, -86,
        "Auctionator's price is the cheapest single listing. When the last scan saw fewer than\n" ..
        "the amount you'd buy, the recipe says so: buying them all may cost more.")
    local stale = CreateSlider(f, "Price counts as old after", 1, 7, 1,
        function(v) return v .. (v == 1 and " day" or " days") end,
        function() return db.staleDays end, function(v) db.staleDays = v; RefreshWindow() end,
        "Prices Auctionator last saw this many days ago or more get an orange * in the list.")
    stale:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -114)
    Track(stale)
    local note = CreateText(f, 10, TEXT_DIM)
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -158)
    note:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    note:SetSpacing(2)
    note:SetText("Vendor prices are learned when you open a merchant, and from Auctionator.\n" ..
        "Recipes are read when you open each profession window.")

    CreateSectionHeader(f, "General", -196)
    DbCheck("Minimap button", "showMinimap", 16, -214,
        "Show the " .. ADDON_TITLE .. " button on the minimap.\nYou can also type /cibi minimap.",
        function() UpdateMinimapButton() end)

    local win = CreateFlatButton(f, "Main window", 100, 22)
    win:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -244)
    win.tooltip = "Every recipe you know, crafting cost against buying (/cibi)."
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

local function ToggleOptions()
    if not options then options = CreateOptions() end
    options:SetShown(not options:IsShown())
end

OpenOptions = function()
    if not options then options = CreateOptions() end
    options:Show()
end

local function RegisterSettingsPage()
    local panel = CreateFrame("Frame")
    panel.name = ADDON_TITLE
    local title = CreateText(panel, 16, ACCENT)
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
    title:SetText(ADDON_TITLE)
    local desc = CreateText(panel, 12, TEXT_MAIN)
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetText("For every recipe you know, compares buying the ingredients and crafting it\n" ..
        "with buying the finished item, using the auction house prices Auctionator has scanned.\n\n" ..
        "Open each profession window once so it can read your recipes. Type /cibi to open it.")
    local function CloseSettings()
        if not InCombat() and HideUIPanel then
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

-- The best few recipes to craft right now (for the minimap tooltip and /cibi list), and up to
-- `nFav` favorites.
local function TopCrafts(n, nFav)
    local rows = BuildRows("All", "")
    local crafts, favs = {}, {}
    for _, e in ipairs(rows) do
        if e.fav and #favs < (nFav or 0) then favs[#favs + 1] = e end
        if e.kind == "craft" then crafts[#crafts + 1] = e end
    end
    -- Biggest saving first, whatever order the window is sorted in.
    table.sort(crafts, function(a, b)
        if a.savings ~= b.savings then return a.savings > b.savings end
        return a.sortName < b.sortName
    end)
    local out = {}
    for i = 1, math.min(n, #crafts) do out[i] = crafts[i] end
    return out, favs
end

local function CreateMinimapButton()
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
        if button == "RightButton" then ToggleOptions() else ToggleWindow() end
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
        local ok, top, favs = pcall(TopCrafts, 3, 6)
        if ok then
            -- Don't list a favorite twice.
            local rest = {}
            for _, e in ipairs(top) do if not e.fav then rest[#rest + 1] = e end end
            top = rest
        end
        if ok and #favs > 0 then
            GameTooltip:AddLine("Favorites:", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
            for _, e in ipairs(favs) do
                GameTooltip:AddDoubleLine(DisplayName(e), VerdictShort(e), 1, 1, 1, 1, 1, 1)
            end
        end
        if ok and #top > 0 then
            GameTooltip:AddLine("Best to craft right now:", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3])
            for _, e in ipairs(top) do
                GameTooltip:AddDoubleLine(DisplayName(e), "+" .. Money(e.savings, true), 1, 1, 1, 1, 1, 1)
            end
        elseif ok and #favs == 0 then
            GameTooltip:AddLine("Nothing is cheaper to craft yet.", TEXT_DIM[1], TEXT_DIM[2], TEXT_DIM[3], true)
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

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
local initialized = false

local function Mark(v)
    if v == true then return C_GOOD .. "yes|r" end
    if v == false then return C_BAD .. "no|r" end
    return C_DIM .. tostring(v) .. "|r"
end

local SAMPLE_ITEMS = { { 2589, "Linen Cloth" }, { 2840, "Copper Bar" } }

local function PrintStatus()
    local build = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    Print("status (client " .. tostring(build) .. ", addon " .. tostring(GetVersion() or "?") .. ")")
    local api = AuctionatorAPI()
    Fact("auctionator", api ~= nil)
    print("  Auctionator API: " .. Mark(api ~= nil) ..
        (api and ("   shopping lists: " .. Mark(type(api.CreateShoppingList) == "function") ..
        "   vendor prices: " .. Mark(type(api.GetVendorPriceByItemID) == "function")) or ""))
    for _, s in ipairs(SAMPLE_ITEMS) do
        local p, a = AHPrice(s[1]), AHAge(s[1])
        print("  " .. s[2] .. ": " .. (p and (Money(p) .. "   age: " .. (a and (a .. " d") or "?")) or "no price"))
        Fact("price" .. s[1], p and (tostring(p) .. " age " .. tostring(a)) or "none")
    end
    local age = LastScanAge()
    print("  Last full scan: " .. (age and Ago(age) or (C_DIM .. "not recorded|r")))
    local hasLegacy = type(GetNumTradeSkills) == "function"
    local hasCraft = type(GetNumCrafts) == "function"
    local T = rawget(_G, "C_TradeSkillUI")
    local hasModern = type(T) == "table" and type(T.GetRecipeSchematic) == "function"
    print("  Profession API: classic window " .. Mark(hasLegacy) .. "   enchanting window " .. Mark(hasCraft) ..
        "   newer API " .. Mark(hasModern) .. "   last read with: " .. Mark(db.facts.lastScanMode or "nothing yet"))
    Fact("api", (hasLegacy and "L" or "-") .. (hasCraft and "C" or "-") .. (hasModern and "M" or "-"))
    DetectProfessions()
    local names = {}
    for _, t in ipairs(ProfessionTabs()) do
        local p = CharData().profs[t.name]
        local n = 0
        if p then for _ in pairs(p.recipes) do n = n + 1 end end
        names[#names + 1] = t.name .. " " .. (p and (n .. " recipes") or (C_WARN .. "not read|r"))
    end
    print("  Professions: " .. (#names > 0 and table.concat(names, ", ") or "none found"))
    Fact("professions", table.concat(names, ", "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    local v = 0
    for _ in pairs(db.vendor) do v = v + 1 end
    print("  Vendor prices recorded: " .. v)
end

local function PrintList()
    local top = TopCrafts(10)
    if #top == 0 then
        Print("nothing is cheaper to craft than to buy right now (or no recipes read yet: open a profession window).")
        return
    end
    Print("cheapest to craft right now:")
    for _, e in ipairs(top) do
        print("  " .. DisplayName(e) .. ": craft " .. Money(e.craftUnit) .. ", buy " .. Money(e.buyUnit) ..
            "  " .. C_GOOD .. "saves " .. Money(e.savings) .. "|r")
    end
end

local function Forget(arg)
    local profs = CharData().profs
    if arg == "all" then
        for k in pairs(profs) do profs[k] = nil end
        Print("forgot every profession on this character. Open each profession window to read them again.")
    else
        for name in pairs(profs) do
            if name:lower() == arg then
                profs[name] = nil
                Print("forgot " .. name .. ". Open its window to read it again.")
                RefreshWindow()
                return
            end
        end
        Print("type /cibi forget <profession> or /cibi forget all.")
        return
    end
    RefreshWindow()
end

local function PrintHelp()
    Print("commands:")
    print("  /cibi - open or close the window")
    print("  /cibi options - open the options window")
    print("  /cibi list - print the recipes most worth crafting")
    print("  /cibi status - what the addon can see on this client")
    print("  /cibi forget <profession|all> - forget recipes read on this character")
    print("  /cibi minimap - show or hide the minimap button")
    print("  /cibi reset - reset window positions")
    print("  Open each profession window once so the addon can read your recipes.")
end

SLASH_CRAFTITORBUYIT1 = "/cibi"
SLASH_CRAFTITORBUYIT2 = "/craftitorbuyit"
SlashCmdList.CRAFTITORBUYIT = function(msg)
    if not initialized then
        Print("still loading, try again in a moment.")
        return
    end
    local line = string.lower((msg or ""):match("^%s*(.-)%s*$"))
    local cmd, arg = line:match("^(%S*)%s*(.-)$")
    if cmd == "" then
        ToggleWindow()
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        OpenOptions()
    elseif cmd == "list" then
        PrintList()
    elseif cmd == "status" then
        PrintStatus()
    elseif cmd == "forget" then
        Forget(arg)
    elseif cmd == "minimap" then
        db.showMinimap = not db.showMinimap
        UpdateMinimapButton()
        RefreshOptions()
        Print(db.showMinimap and "minimap button shown." or "minimap button hidden. Type /cibi minimap to bring it back.")
    elseif cmd == "reset" then
        db.windowPosition, db.optionsPosition = nil, nil
        if mainWindow then ApplyFramePosition(mainWindow, "windowPosition", "CENTER", 0, 40) end
        if options then ApplyFramePosition(options, "optionsPosition", "CENTER", 300, 40) end
        Print("window positions reset.")
    else
        PrintHelp()
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local refreshPending = false

local function TryRegister(event)
    return (pcall(eventFrame.RegisterEvent, eventFrame, event))
end

local function QueueWindowRefresh(delay)
    if refreshPending or not (mainWindow and mainWindow:IsShown()) then return end
    refreshPending = true
    C_Timer.After(delay or 0.3, function()
        refreshPending = false
        RefreshWindow()
    end)
end

local function Initialize()
    LoadSaved()
    DetectProfessions()
    for _, e in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
        "CRAFT_SHOW", "CRAFT_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "GET_ITEM_INFO_RECEIVED",
        "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_CLOSED", "PLAYER_ENTERING_WORLD" }) do
        TryRegister(e)
    end
    Safe(RegisterSettingsPage)
    Safe(CreateMinimapButton)
    Safe(UpdateMinimapButton)
    initialized = true
end

local merchantPending = false
local handlers = {
    SKILL_LINES_CHANGED = function() DetectProfessions(); QueueWindowRefresh(0.5) end,
    TRADE_SKILL_SHOW = function() QueueScan("trade", 0.3) end,
    TRADE_SKILL_UPDATE = function() QueueScan("trade", 0.6) end,
    TRADE_SKILL_LIST_UPDATE = function() QueueScan("trade", 0.6) end,
    CRAFT_SHOW = function() QueueScan("craft", 0.3) end,
    CRAFT_UPDATE = function() QueueScan("craft", 0.6) end,
    MERCHANT_SHOW = function()
        if merchantPending then return end
        merchantPending = true
        C_Timer.After(0.5, function()
            merchantPending = false
            local ok, n = pcall(RecordVendorPrices)
            if ok and n and n > 0 then QueueWindowRefresh() end
        end)
    end,
    GET_ITEM_INFO_RECEIVED = function()
        if waitingForItems then QueueWindowRefresh(0.5) end
    end,
    BAG_UPDATE_DELAYED = function() QueueWindowRefresh(0.5) end,
    AUCTION_HOUSE_CLOSED = function() QueueWindowRefresh() end, -- a scan may have just finished
    PLAYER_ENTERING_WORLD = function()
        if not db.hinted then
            db.hinted = true
            C_Timer.After(5, function()
                Print("ready. Open each profession window once, then type /cibi to see what's cheaper to craft than to buy.")
            end)
        end
    end,
}
handlers.MERCHANT_UPDATE = handlers.MERCHANT_SHOW

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_LOGIN" then
        local ok, err = pcall(Initialize)
        if not ok then Print("failed to load: " .. tostring(err)) end
        return
    end
    if not initialized then return end
    local handler = handlers[event]
    if handler then Safe(handler, ...) end
end)

-- For the feature tests (not used by the addon itself).
ns.Evaluate, ns.NewContext, ns.BuildRows, ns.ShoppingNeeds, ns.Money = Evaluate, NewContext, BuildRows, ShoppingNeeds, Money
ns.ScanOpenWindow, ns.CharData, ns.RecordVendorPrices = ScanOpenWindow, CharData, RecordVendorPrices
ns.SanitizeDB = SanitizeDB
