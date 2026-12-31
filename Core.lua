local ADDON_NAME, ns = ...

-- Craft It or Buy It: for every recipe you know, is it cheaper to buy the ingredients and craft
-- the item, or to buy the finished item on the auction house? Also: what sells for a profit,
-- and the cheapest recipes to level a profession with.
--
-- Files: Core.lua (saved data, reading the client, prices, reading profession windows),
-- Recipes.lua (which recipes exist), Catalog.lua (recipes for professions you don't have),
-- Engine.lua (costing, list building, shopping lists), UI.lua (windows, tooltips, buttons),
-- Main.lua (slash commands and events). They share one namespace table, `ns`.
--
-- Where the data comes from:
--   * Professions: your skill list, so the tabs appear on their own.
--   * Recipes: the profession window. Classic-style clients only expose recipe details while
--     that window is open, so each profession is read when you open it and remembered per
--     character. Recipes nobody on your account knows come from Catalog.lua.
--   * Prices: Auctionator's public API v1 (TSM as a fallback), plus vendor prices recorded
--     when you open a merchant.

local ADDON_TITLE = "Craft It or Buy It"
ns.ADDON_NAME, ns.ADDON_TITLE = ADDON_NAME, ADDON_TITLE
ns.C_ACCENT, ns.C_DIM, ns.C_GOOD, ns.C_WARN, ns.C_BAD = "|cffff7d0a", "|cff94949e", "|cff52dc6b", "|cffff9933", "|cffdf4040"
local C_ACCENT, C_DIM = ns.C_ACCENT, ns.C_DIM

-------------------------------------------------------------------------------
-- Saved variables (CraftItOrBuyItDB, account-wide; recipes are kept per character inside it)
-------------------------------------------------------------------------------
local MODES = { compare = true, profit = true, level = true }
local SORT_DEFAULTS = { compare = "verdict", profit = "profit", level = "perpoint" }
local SORT_KEYS = {
    compare = { verdict = true, name = true, craft = true, buy = true },
    profit = { profit = true, name = true, craft = true, sell = true },
    level = { perpoint = true, name = true, craft = true, chance = true },
}
ns.SORT_DEFAULTS = SORT_DEFAULTS

local DEFAULTS = {
    mode = "compare",        -- compare | profit | level
    onlyCraftWins = false,   -- Craft vs Buy: only recipes where crafting is cheaper
    onlyProfitable = false,  -- Profit: only recipes that make money
    hideGreen = false,       -- Leveling: only orange and yellow recipes
    hideTrivial = false,     -- hide grey recipes
    showCraftOnly = false,   -- show soulbound results and enchants (cost only)
    favoritesOnly = false,
    nested = true,           -- price an ingredient you can craft at the cheaper of buying or crafting it
    useOwned = false,        -- ingredients you already have count as free
    countBank = true,        -- ...including the bank
    supplyWarning = true,    -- "(only 2 seen)" when the last scan saw fewer than you'd buy
    staleDays = 2,           -- prices this many days old or more get an age warning
    tooltip = true,          -- craft/buy line on item tooltips
    tooltipAny = true,       -- ...also on items only another player could craft
    tooltipInCombat = false,
    profButton = true,       -- "Craft or Buy?" button on the profession window
    sharedFavorites = false, -- one favorites list for every character
    showMinimap = true,
    minimapAngle = 225,
    rows = 16,
    scale = 1,
    tab = "All",
}
local BOOLEANS = { "onlyCraftWins", "onlyProfitable", "hideGreen", "hideTrivial", "showCraftOnly", "favoritesOnly",
    "nested", "useOwned", "countBank", "supplyWarning", "tooltip", "tooltipAny", "tooltipInCombat", "profButton", "sharedFavorites",
    "showMinimap" }
local LIMITS = { staleDays = { 1, 7, 1 }, rows = { 12, 30, 1 }, scale = { 0.7, 1.3, 0.05 } }
local MAX_REAGENTS, MAX_RECIPES, MAX_VENDOR, MAX_FAVORITES, MAX_BASKET = 12, 1500, 4000, 500, 50
local DIFF_OK = { optimal = true, difficult = true, medium = true, easy = true, trivial = true }
ns.MAX_REAGENTS, ns.MAX_RECIPES, ns.MAX_FAVORITES, ns.MAX_BASKET = MAX_REAGENTS, MAX_RECIPES, MAX_FAVORITES, MAX_BASKET

-- One table for the whole session: every file keeps a reference to it. At login the saved
-- table's contents are copied in and the global is pointed at it, so the game saves it.
local db = {}
ns.db = db

local function IsNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end
ns.IsNumber = IsNumber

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
    if r.cd == true then out.cd = true end
    if IsNumber(r.cdUntil) and r.cdUntil > 0 then out.cdUntil = r.cdUntil end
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
ns.SanitizeRecipe = SanitizeRecipe

local function SanitizeFavorites(t)
    local out, n = {}, 0
    if type(t) == "table" then
        for k, v in pairs(t) do
            if type(k) == "string" and v == true and n < MAX_FAVORITES then
                out[k:sub(1, 160)] = true
                n = n + 1
            end
        end
    end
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
            out[who] = { profs = profs, favorites = SanitizeFavorites(c.favorites) }
        end
    end
    return out
end

local function SanitizeBasket(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for _, b in ipairs(list) do
        if type(b) == "table" and type(b.who) == "string" and type(b.prof) == "string"
            and (type(b.key) == "number" or type(b.key) == "string") and #out < MAX_BASKET then
            local amount = IsNumber(b.amount) and math.floor(math.max(1, math.min(200, b.amount))) or 1
            out[#out + 1] = { who = b.who, prof = b.prof, key = b.key, amount = amount }
        end
    end
    return out
end

local function SanitizeDB(d)
    for _, key in ipairs(BOOLEANS) do
        if type(d[key]) ~= "boolean" then d[key] = DEFAULTS[key] end
    end
    for key, r in pairs(LIMITS) do
        if IsNumber(d[key]) then
            local v = math.max(r[1], math.min(r[2], d[key]))
            d[key] = math.floor((v - r[1]) / r[3] + 0.5) * r[3] + r[1]
        else
            d[key] = DEFAULTS[key]
        end
    end
    d.minimapAngle = IsNumber(d.minimapAngle) and (d.minimapAngle % 360) or DEFAULTS.minimapAngle
    if not MODES[d.mode] then d.mode = DEFAULTS.mode end
    if type(d.tab) ~= "string" then d.tab = DEFAULTS.tab end
    -- Sort per mode: { key, reverse }. 0.1-0.2 kept one sort in sortKey/sortReverse.
    local sort = {}
    local old = type(d.sort) == "table" and d.sort or {}
    if type(d.sortKey) == "string" and type(old.compare) ~= "table" then
        old.compare = { key = d.sortKey, reverse = d.sortReverse == true }
    end
    d.sortKey, d.sortReverse = nil, nil
    for mode in pairs(MODES) do
        local s = old[mode]
        local key = type(s) == "table" and s.key
        sort[mode] = {
            key = SORT_KEYS[mode][key] and key or SORT_DEFAULTS[mode],
            reverse = type(s) == "table" and s.reverse == true or false,
        }
    end
    d.sort = sort
    d.windowPosition = SanitizePosition(d.windowPosition)
    d.optionsPosition = SanitizePosition(d.optionsPosition)
    if type(d.hinted) ~= "boolean" then d.hinted = nil end
    d.chars = SanitizeChars(d.chars)
    d.favorites = SanitizeFavorites(d.favorites)
    d.catalogFavorites = SanitizeFavorites(d.catalogFavorites) -- starred under "Any crafter"
    d.basket = SanitizeBasket(d.basket)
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
ns.SanitizeDB = SanitizeDB

function ns.LoadSaved()
    local saved = rawget(_G, "CraftItOrBuyItDB")
    for k in pairs(db) do db[k] = nil end
    if type(saved) == "table" then
        for k, v in pairs(saved) do db[k] = v end
    end
    CraftItOrBuyItDB = db
    SanitizeDB(db)
end

-------------------------------------------------------------------------------
-- Chat and errors
-------------------------------------------------------------------------------
local function Print(msg)
    print(C_ACCENT .. ADDON_TITLE .. "|r: " .. msg)
end
ns.Print = Print

local reportedErrors = 0
local function ReportError(err)
    if reportedErrors >= 3 then return end
    reportedErrors = reportedErrors + 1
    Print("error (please report it): " .. tostring(err))
end
ns.ReportError = ReportError

function ns.Safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then ReportError(err) end
    return ok
end
local Safe = ns.Safe

function ns.Fact(key, value)
    if db.facts then db.facts[key] = value end
end
local Fact = ns.Fact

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
ns.IsSecret = IsSecret

-- Calls fn and returns its results, or nothing when fn is missing or raises.
local function Pack(ok, ...)
    if ok then return ... end
end
local function Call(fn, ...)
    if type(fn) == "function" then return Pack(pcall(fn, ...)) end
end
ns.Call = Call

-- t[key] as a plain value, or nil when t is secret, the read raises, or the value is secret.
local function Field(t, key)
    if type(t) ~= "table" or IsSecret(t) then return nil end
    local ok, v = pcall(function() return t[key] end)
    if not ok or IsSecret(v) then return nil end
    return v
end
ns.Field = Field

local function Str(v)
    if type(v) == "string" and not IsSecret(v) then return v end
    return nil
end
ns.Str = Str

function ns.InCombat()
    local v = Call(InCombatLockdown)
    return v == true or v == 1
end

function ns.ShiftDown()
    return Call(IsShiftKeyDown) == true
end

local function Now()
    local t = Call(time)
    return IsNumber(t) and t or nil
end
ns.Now = Now

local function PlayerKey()
    local name = Str(Call(UnitName, "player")) or "?"
    local realm = Str(Call(GetRealmName)) or ""
    return name .. "-" .. realm
end
ns.PlayerKey = PlayerKey

-- Stands for "any crafter" wherever a character key is used (see Catalog.lua).
local ANY = "*"
ns.ANY = ANY

-- Data for a character (the logged-in one by default), created when missing.
local function CharData(who)
    who = who or PlayerKey()
    if who == ANY then return ns.CatalogData() end
    local c = db.chars[who]
    if not c then
        c = { profs = {}, favorites = {} }
        db.chars[who] = c
    end
    return c
end
ns.CharData = CharData

-- Whose recipes the window shows: nil means the logged-in character.
ns.viewKey = nil
function ns.ViewKey()
    if ns.viewKey == ANY or (ns.viewKey and db.chars[ns.viewKey]) then return ns.viewKey end
    ns.viewKey = nil
    return PlayerKey()
end
function ns.IsViewingSelf() return ns.ViewKey() == PlayerKey() end

-- "Name" for characters on your realm, "Name-Realm" otherwise.
function ns.ShortName(who)
    if who == ANY then return "Any crafter" end
    local mine = Str(Call(GetRealmName)) or ""
    local name, realm = who:match("^(.-)%-(.*)$")
    if name and realm == mine then return name end
    return who
end

-- Characters with recipes read, the logged-in one first.
function ns.CharacterList()
    local me, list = PlayerKey(), {}
    for who, c in pairs(db.chars) do
        if who ~= me and next(c.profs) then list[#list + 1] = who end
    end
    table.sort(list)
    table.insert(list, 1, me)
    return list
end

local function ItemIDFromLink(link)
    link = Str(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
end
ns.ItemIDFromLink = ItemIDFromLink

local function SpellIDFromLink(link)
    link = Str(link)
    return link and tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) or nil
end

-- Asks for an item a few times at most: one the server doesn't have would otherwise be asked
-- for again on every redraw.
local asked = {}
local MAX_ASKS = 5
local function RequestItem(id)
    if (asked[id] or 0) >= MAX_ASKS then return end
    asked[id] = (asked[id] or 0) + 1
    local fn = C_Item and C_Item.RequestLoadItemDataByID
    if type(fn) == "function" then pcall(fn, id) end
end
function ns.ItemMissing(id)
    if IsNumber(id) then asked[id] = MAX_ASKS end
end

-------------------------------------------------------------------------------
-- Item info (name, quality, icon, binding)
-------------------------------------------------------------------------------
local itemInfo = {}          -- [itemID] = { name, quality, icon, bind } once the client has it
ns.waitingForItems = false
local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
ns.QUESTION_ICON = QUESTION_ICON
local QUALITY_HEX = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee",
    [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff" }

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
        ns.waitingForItems = true
        return nil
    end
    c = { name = name, quality = IsNumber(quality) and quality or 1, icon = icon }
    if IsNumber(bind) then c.bind = bind else c.bind = TooltipBind(id) end
    itemInfo[id] = c
    return c
end
ns.GetInfo = GetInfo

local function ItemName(id, fallback)
    local c = GetInfo(id)
    if c then return c.name end
    local fn = C_Item and C_Item.GetItemNameByID
    local n = Str(Call(fn, id))
    if n and n ~= "" then return n end
    return fallback or ("item " .. tostring(id))
end
ns.ItemName = ItemName

function ns.ItemIcon(id)
    local c = GetInfo(id)
    if c and c.icon then return c.icon end
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local icon = Call(fn, id)
    if icon ~= nil and not IsSecret(icon) then return icon end
    return QUESTION_ICON
end

function ns.ColoredName(id, fallback)
    local c = GetInfo(id)
    local hex = QUALITY_HEX[c and c.quality or 1] or "ffffff"
    return "|cff" .. hex .. ItemName(id, fallback) .. "|r"
end

-- Bound items (soulbound or quest) can't be bought from other players.
function ns.IsBound(id)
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

-- bagsOnly: ignore the bank even when "Count my bank" is on (shopping lists: you shop with
-- what you carry, not what's in the bank).
function ns.Owned(id, bagsOnly)
    return RawCount(id, (not bagsOnly) and db.countBank or false)
end

-- How many are in the bank only (bags + bank, minus bags).
function ns.InBank(id)
    return math.max(0, RawCount(id, true) - RawCount(id, false))
end

function ns.ItemLink(id)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local _, link = Call(fn, id)
    return Str(link)
end

-------------------------------------------------------------------------------
-- Prices: Auctionator (public API v1; callerID is our addon name), TSM as a fallback, vendors
-------------------------------------------------------------------------------
local function AuctionatorAPI()
    local a = rawget(_G, "Auctionator")
    local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
    return nil
end
ns.AuctionatorAPI = AuctionatorAPI

local function TSMAPI()
    local api = rawget(_G, "TSM_API")
    if type(api) == "table" and type(api.GetCustomPriceValue) == "function" then return api end
    return nil
end

-- "Auctionator", "TSM" or nil: where auction prices come from.
function ns.PriceSourceName()
    if AuctionatorAPI() then return "Auctionator" end
    if TSMAPI() then return "TSM" end
    return nil
end

-- The finished item's (or an ingredient's) lowest auction price.
local function AHPrice(id)
    local api = AuctionatorAPI()
    if api then
        local p = Call(api.GetAuctionPriceByItemID, ADDON_NAME, id)
        if IsNumber(p) and p > 0 then return p end
    end
    local tsm = TSMAPI()
    if tsm then
        local p = Call(tsm.GetCustomPriceValue, "DBMinBuyout", "i:" .. id)
        if IsNumber(p) and p > 0 then return p end
    end
    return nil
end
ns.AHPrice = AHPrice

-- Days since Auctionator last saw it on the AH; nil when unknown.
function ns.AHAge(id)
    local api = AuctionatorAPI()
    if not api then return nil end
    local a = Call(api.GetAuctionAgeByItemID, ADDON_NAME, id)
    if IsNumber(a) then return a end
    return nil
end

-- Most listed on the latest scan day. Not in the public API, so optional and guarded.
function ns.Supply(id)
    local a = rawget(_G, "Auctionator")
    local dbase = type(a) == "table" and a.Database
    if type(dbase) ~= "table" or type(dbase.GetPriceHistory) ~= "function" then return nil end
    local h = Call(dbase.GetPriceHistory, dbase, tostring(id))
    if type(h) == "table" and type(h[1]) == "table" and IsNumber(h[1].available) then return h[1].available end
    return nil
end

-- Seconds since Auctionator's last full scan, when it recorded one.
function ns.LastScanAge()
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
ns.VendorPrice = VendorPrice

-- Cheapest way to buy one: price and "vendor" or "ah"; nil when neither is known.
function ns.BuyOption(id)
    local v, a = VendorPrice(id), AHPrice(id)
    if v and (not a or v <= a) then return v, "vendor" end
    if a then return a, "ah" end
    return nil
end

function ns.RecordVendorPrices()
    local n = Call(GetMerchantNumItems)
    if not IsNumber(n) then return 0 end
    local count = 0
    for _ in pairs(db.vendor) do count = count + 1 end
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
            if db.vendor[id] or count < MAX_VENDOR then
                if not db.vendor[id] then count = count + 1 end
                db.vendor[id] = price / qty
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
ns.Money = Money

-- +12s green or -3s red.
function ns.SignedMoney(copper, short)
    if copper >= 0 then return ns.C_GOOD .. "+|r" .. Money(copper, short) end
    return ns.C_BAD .. "-|r" .. Money(-copper, short)
end

function ns.Ago(seconds)
    if seconds < 3600 then return math.max(1, math.floor(seconds / 60)) .. " min ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. " h ago" end
    return math.floor(seconds / 86400) .. " d ago"
end

function ns.Duration(seconds)
    if seconds >= 86400 then return math.floor(seconds / 86400) .. " d " .. math.floor((seconds % 86400) / 3600) .. " h" end
    if seconds >= 3600 then return math.floor(seconds / 3600) .. " h " .. math.floor((seconds % 3600) / 60) .. " min" end
    return math.max(1, math.floor(seconds / 60)) .. " min"
end

function ns.MadeText(r)
    if r.max > r.min then return "makes " .. r.min .. "-" .. r.max end
    return "makes " .. r.min
end

-------------------------------------------------------------------------------
-- Professions on this character
-------------------------------------------------------------------------------
-- English names plus the client's own (from the profession spells), so other languages work.
local PROF_SPELLS = { Alchemy = 2259, Blacksmithing = 2018, Enchanting = 7411, Engineering = 4036,
    Leatherworking = 2108, Tailoring = 3908, Cooking = 2550, ["First Aid"] = 3273, Mining = 2575,
    Jewelcrafting = 25229, Inscription = 45357 }
local SMELTING_SPELL = 2656
local CRAFTING, WINDOW_ALIAS, OPEN_HINT -- name sets, built on first use

local function SpellName(id)
    local fn = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    return Str(Call(fn, id))
end
ns.SpellName = SpellName

-- A profession's name in the client's language.
function ns.LocalProfession(english)
    local name = PROF_SPELLS[english] and SpellName(PROF_SPELLS[english])
    return (name and name ~= "") and name or english
end

local function ProfessionNames()
    if CRAFTING then return CRAFTING end
    CRAFTING, WINDOW_ALIAS, OPEN_HINT = {}, {}, {}
    for name, spell in pairs(PROF_SPELLS) do
        CRAFTING[name] = true
        local local_ = SpellName(spell)
        if local_ and local_ ~= "" then CRAFTING[local_] = true end
    end
    local mining = SpellName(PROF_SPELLS.Mining) or "Mining"
    local smelting = SpellName(SMELTING_SPELL) or "Smelting"
    WINDOW_ALIAS.Smelting, WINDOW_ALIAS[smelting] = "Mining", mining
    OPEN_HINT.Mining, OPEN_HINT[mining] = smelting, smelting
    return CRAFTING
end
function ns.IsCraftingName(name) return ProfessionNames()[name] == true end
function ns.OpenHint(name)
    ProfessionNames()
    return OPEN_HINT[name] or name
end
function ns.CanonicalProfession(name)
    ProfessionNames()
    return WINDOW_ALIAS[name] or name
end

-- [name] = { rank, max } from the skill list; nil until read.
local detected

function ns.DetectProfessions()
    local crafting = ProfessionNames()
    local found, read = {}, false
    local n = Call(GetNumSkillLines)
    if IsNumber(n) then
        read = true
        for i = 1, math.min(n, 100) do
            local name, header, _, rank, _, _, maxRank = Call(GetSkillLineInfo, i)
            name = Str(name)
            if name and not header and crafting[name] then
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
                if name and crafting[name] and not found[name] then
                    read = true
                    found[name] = { rank = IsNumber(rank) and rank or nil, max = IsNumber(maxRank) and maxRank or nil }
                end
            end
        end
    end
    if read then detected = found end
    return detected
end

-- Tabs for `who` (default: whoever the window shows). For the logged-in character: detected
-- professions plus any with recipes (unless the skill list says it's gone). For an alt: what
-- was read on that alt.
function ns.ProfessionTabs(who)
    who = who or ns.ViewKey()
    local profs = CharData(who).profs
    local list, seen = {}, {}
    if who == PlayerKey() then
        local anyDetected = detected and next(detected) ~= nil
        for name, d in pairs(detected or {}) do
            local p = profs[name]
            list[#list + 1] = { name = name, rank = d.rank or (p and p.rank), max = d.max or (p and p.max), scanned = p ~= nil }
            seen[name] = true
        end
        for name, p in pairs(profs) do
            if not seen[name] and not (anyDetected and ProfessionNames()[name]) then
                list[#list + 1] = { name = name, rank = p.rank, max = p.max, scanned = true }
            end
        end
    else
        for name, p in pairs(profs) do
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
ns.OwnWindow = OwnWindow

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

-- Seconds left on a recipe's cooldown, or nil.
local function CooldownLeft(fn, i)
    local s = Call(fn, i)
    if IsNumber(s) and s > 0 then return s end
    return nil
end

-- The key a recipe is stored under: its spell id, or its name when there's no link.
local function RecipeKey(spell, name) return spell or ("n:" .. name) end
ns.RecipeKey = RecipeKey

-- The classic profession window (TradeSkillFrame).
local function ReadTradeSkillWindow()
    if type(GetNumTradeSkills) ~= "function" then return nil end
    local name, rank, maxRank = Call(GetTradeSkillLine)
    name = Str(name)
    if not name or name == "" or name == "UNKNOWN" then return nil end
    local n = Call(GetNumTradeSkills)
    if not IsNumber(n) then return nil end
    local now = Now()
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
                    local cd = CooldownLeft(GetTradeSkillCooldown, i)
                    local r = SanitizeRecipe({ name = rname, item = item, spell = spell, min = lo, max = hi, diff = kind,
                        reagents = reagents, cd = cd and true or nil, cdUntil = (cd and now) and (now + cd) or nil })
                    if r then out.recipes[RecipeKey(spell, rname)] = r end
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
    if not name or not ProfessionNames()[name] then return nil end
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
                    if r then out.recipes[RecipeKey(spell, rname)] = r end
                end
            end
        end
    end
    return out
end

-- A recipe's schematic, its ingredients, and whether all of them could be read. Works for any
-- recipe, known or not, with no window open.
function ns.ReadSchematic(id)
    local T = rawget(_G, "C_TradeSkillUI")
    local sch = type(T) == "table" and Call(T.GetRecipeSchematic, id, false) or nil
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
    return sch, reagents, ok
end

-- Newer clients (C_TradeSkillUI with recipe schematics), used only when the classic API is absent.
local MODERN_DIFF = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }
local function ReadModernWindow()
    local T = rawget(_G, "C_TradeSkillUI")
    if type(T) ~= "table" or type(T.GetAllRecipeIDs) ~= "function" or type(T.GetRecipeSchematic) ~= "function" then
        return nil
    end
    local info = Call(T.GetBaseProfessionInfo)
    local name, rank, maxRank = Str(Field(info, "professionName")), Field(info, "skillLevel"), Field(info, "maxSkillLevel")
    if not name then
        name, rank, maxRank = Call(T.GetTradeSkillLine)
        name = Str(name)
    end
    if not name or name == "" then return nil end
    local ids = Call(T.GetAllRecipeIDs)
    if type(ids) ~= "table" then return nil end
    local now = Now()
    local out = { name = name, rank = rank, max = maxRank, recipes = {}, partial = false, missing = false, mode = "modern" }
    for i = 1, math.min(#ids, MAX_RECIPES) do
        local id = ids[i]
        local ri = IsNumber(id) and Call(T.GetRecipeInfo, id)
        if Field(ri, "learned") == true and Field(ri, "type") ~= "header" then
            local sch, reagents, ok = ns.ReadSchematic(id)
            if ok and #reagents > 0 then
                local cd = CooldownLeft(T.GetRecipeCooldown, id)
                local r = SanitizeRecipe({ name = Str(Field(ri, "name")) or ("recipe " .. id), item = Field(sch, "outputItemID"),
                    spell = id, min = Field(sch, "quantityMin"), max = Field(sch, "quantityMax"),
                    diff = MODERN_DIFF[Field(ri, "relativeDifficulty")], reagents = reagents,
                    cd = cd and true or nil, cdUntil = (cd and now) and (now + cd) or nil })
                if r then out.recipes[id] = r end
            elseif not ok then
                out.missing = true
            end
        end
    end
    return out
end

ns.dataVersion = 0 -- goes up whenever recipes change, so cached costs are rebuilt
local scanRetries = { trade = 0, craft = 0 }
local scanPending = {}
local announced = {}

local function StoreScan(s)
    local name = ns.CanonicalProfession(s.name)
    local profs = CharData().profs
    local p = profs[name]
    local isNew = p == nil
    if not p then
        p = { recipes = {} }
        profs[name] = p
    end
    local added, total = 0, 0
    for key, r in pairs(s.recipes) do
        local old = p.recipes[key]
        if not old then added = added + 1 end
        if old and old.cd and not r.cd then r.cd = true end -- once seen with a cooldown, it has one
        p.recipes[key] = r
    end
    for _ in pairs(p.recipes) do total = total + 1 end
    p.rank = IsNumber(s.rank) and s.rank or p.rank
    p.max = IsNumber(s.max) and s.max or p.max
    p.scanned = Now()
    p.partial = s.partial or nil
    ns.dataVersion = ns.dataVersion + 1
    return name, isNew, added, total
end

local QueueScan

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
    elseif added > 0 then
        Print("added " .. added .. " new " .. name .. (added == 1 and " recipe." or " recipes."))
        announced[name] = true
    end
    if s.missing then
        QueueScan(which, 1.5, true)
    else
        scanRetries[which] = 0
    end
    if ns.RefreshWindow then ns.RefreshWindow() end
    if ns.RefreshProfessionButton then ns.RefreshProfessionButton() end
end
ns.ScanOpenWindow = ScanOpenWindow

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
ns.QueueScan = QueueScan

-- The newer profession window (ProfessionsFrame): the profession from C_TradeSkillUI, the
-- recipe from the window's recipe form. Recipe keys there are recipe IDs, as when reading it.
function ns.SelectedInModernWindow()
    local T = rawget(_G, "C_TradeSkillUI")
    if type(T) ~= "table" then return nil end
    local info = Call(T.GetBaseProfessionInfo)
    local name = Str(Field(info, "professionName"))
    if not name then name = Str(Call(T.GetTradeSkillLine)) end
    if not name or name == "" then return nil end
    local form = Field(Field(rawget(_G, "ProfessionsFrame"), "CraftingPage"), "SchematicForm")
    local ri = Field(form, "currentRecipeInfo")
    if ri == nil and type(Field(form, "GetRecipeInfo")) == "function" then ri = Call(form.GetRecipeInfo, form) end
    local id = Field(ri, "recipeID")
    return ns.CanonicalProfession(name), IsNumber(id) and id or nil
end

-- The profession and recipe key selected in the open profession window, when we can tell.
function ns.SelectedInWindow(which)
    if not OwnWindow() then return nil end
    if which == "craft" then
        local name = Str(Call(GetCraftDisplaySkillLine))
        local i = Call(GetCraftSelectionIndex)
        if not name or not IsNumber(i) or i < 1 then return name and ns.CanonicalProfession(name) end
        local rname = Str(Call(GetCraftInfo, i))
        local spell = SpellIDFromLink(Call(GetCraftRecipeLink, i)) or SpellIDFromLink(Call(GetCraftItemLink, i))
        return ns.CanonicalProfession(name), rname and RecipeKey(spell, rname)
    end
    local name = Str(Call(rawget(_G, "GetTradeSkillLine")))
    if not name or name == "UNKNOWN" then return ns.SelectedInModernWindow() end
    local i = Call(GetTradeSkillSelectionIndex)
    if not IsNumber(i) or i < 1 then return ns.CanonicalProfession(name) end
    local rname, kind = Call(GetTradeSkillInfo, i)
    if Str(kind) == "header" then return ns.CanonicalProfession(name) end
    local spell = SpellIDFromLink(Call(GetTradeSkillRecipeLink, i))
    rname = Str(rname)
    return ns.CanonicalProfession(name), rname and RecipeKey(spell, rname)
end
