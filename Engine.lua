local ADDON_NAME, ns = ...

-- Costing (craft against buy, profit when sold, cost per skill point), building the list for
-- the window, favorites, the shopping basket, and Auctionator shopping lists.

local db = ns.db
local C_DIM, C_GOOD, C_WARN, C_BAD = ns.C_DIM, ns.C_GOOD, ns.C_WARN, ns.C_BAD
local IsNumber, Print, Call = ns.IsNumber, ns.Print, ns.Call
local Money, ItemName, BuyOption, AHPrice = ns.Money, ns.ItemName, ns.BuyOption, ns.AHPrice

local AH_CUT = 0.95  -- what you keep of an auction sale
local MAX_DEPTH = 3  -- how deep "craft the ingredient yourself" goes
ns.AH_CUT = AH_CUT

-- Chance a recipe gives a skill point, by its color. Orange always does; yellow and green are
-- the usual estimates (the game's real odds also depend on your exact skill).
local CHANCE = { optimal = 1, difficult = 1, medium = 0.75, easy = 0.25 }
local CHANCE_WORD = { optimal = "orange", difficult = "orange", medium = "yellow", easy = "green", trivial = "grey" }
ns.CHANCE, ns.CHANCE_WORD = CHANCE, CHANCE_WORD

-------------------------------------------------------------------------------
-- Costing
-------------------------------------------------------------------------------
-- verdict kinds, in the order the default sort shows them
local KIND_ORDER = { craft = 1, notonah = 2, even = 3, buy = 4, unknown = 5, blocked = 6, craftonly = 7 }

local function AvgMade(r) return (r.min + r.max) / 2 end
ns.AvgMade = AvgMade

-- Everything `who` can craft, by the item it makes (cached until recipes change).
local producerCache = {}
local function Producers(who, prof)
    local cacheKey = who == ns.ANY and (who .. (prof or "")) or who
    local cached = producerCache[cacheKey]
    if cached and cached.version == ns.dataVersion then return cached.map end
    if who == ns.ANY then
        local map = ns.CatalogProducers(prof)
        producerCache[cacheKey] = { version = ns.dataVersion, map = map }
        return map
    end
    local map = {}
    for _, p in pairs(ns.CharData(who).profs) do
        for _, r in pairs(p.recipes) do
            if r.item then
                map[r.item] = map[r.item] or {}
                table.insert(map[r.item], r)
            end
        end
    end
    producerCache[who] = { version = ns.dataVersion, map = map }
    return map
end
ns.Producers = Producers

-- A costing context: memoized ingredient prices and bag counts for one pass. For "any crafter"
-- it's also tied to a profession: a crafter makes their own ingredients, not everyone else's.
local function NewContext(who, prof)
    who = who or ns.ViewKey()
    return { who = who, unit = {}, visiting = {}, owned = {}, producers = Producers(who, prof) }
end
ns.NewContext = NewContext

local function OwnedIn(c, id)
    local n = c.owned[id]
    if n == nil then
        n = ns.Owned(id)
        c.owned[id] = n
    end
    return n
end
ns.OwnedIn = OwnedIn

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
    if not best then best = { source = ns.IsBound(id) and "bound" or "none" } end
    c.unit[memoKey] = best
    return best
end
ns.ReagentUnit = ReagentUnit

-- The crafting side of a recipe. Lines describe each ingredient; total is one craft;
-- craftUnit is one item made (nil when something can't be priced).
EvaluateCraft = function(r, c, depth)
    local e = { recipe = r, lines = {}, total = 0, complete = true, missing = {}, made = AvgMade(r) }
    for _, g in ipairs(r.reagents) do
        local id, n = g[1], g[2]
        local u = ReagentUnit(id, c, depth)
        local line = { id = id, n = n, name = g[3], source = u.source, unit = u.unit, recipe = u.recipe }
        if depth == 0 then
            line.have = OwnedIn(c, id)
            line.age = (u.source == "ah") and ns.AHAge(id) or nil
        end
        if u.source == "bound" or u.source == "none" then
            -- (A soulbound one can't be sent to another crafter, though.)
            if depth == 0 and line.have >= n and not (u.source == "bound" and c.who == ns.ANY) then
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

-- How many you could craft right now from what you have (ignores ingredients you'd buy).
local function CanMake(e, c)
    local n
    for _, g in ipairs(e.recipe.reagents) do
        local k = math.floor(OwnedIn(c, g[1]) / g[2])
        if not n or k < n then n = k end
    end
    return n or 0
end

-- Craft side, buy side, profit when sold, cost per skill point, and the craft/buy verdict.
local function Evaluate(r, c)
    c = c or NewContext()
    local e = EvaluateCraft(r, c, 0)
    e.chance = CHANCE[r.diff or ""]
    if e.chance and e.complete then e.perPoint = e.total / e.chance end
    e.any = c.who == ns.ANY or nil
    if c.who == ns.PlayerKey() or (e.any and not e.blocked) then e.canMake = CanMake(e, c) end
    if r.cdUntil then
        local now = ns.Now()
        if now and r.cdUntil > now then e.cdLeft = r.cdUntil - now end
    end
    if not r.item then
        e.kind, e.reason = "craftonly", "An enchant: there's no item to buy."
        return e
    end
    local info = ns.GetInfo(r.item)
    if info and (info.bind == 1 or info.bind == 4) then
        e.kind, e.reason = "craftonly", "Soulbound when made: it can't be bought."
        return e
    end
    e.buyUnit, e.buySource = BuyOption(r.item)
    e.ahUnit = AHPrice(r.item)
    if e.ahUnit then
        e.buyAge = ns.AHAge(r.item)
        e.supply = ns.Supply(r.item)
        e.sellUnit = e.ahUnit * AH_CUT
        if e.craftUnit then
            e.profit = e.sellUnit - e.craftUnit
            e.profitPct = e.craftUnit > 0 and math.floor(e.profit / e.craftUnit * 100 + 0.5) or nil
        end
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
ns.Evaluate = Evaluate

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

function ns.VerdictShort(e)
    local k = e.kind
    if k == "craft" then return C_GOOD .. "Craft|r  +" .. Money(e.savings, true) end
    if k == "buy" then return C_WARN .. "Buy|r  +" .. Money(e.savings, true) end
    if k == "even" then return C_DIM .. "About even|r" end
    if k == "notonah" then return C_GOOD .. "Craft|r  " .. C_DIM .. "not on AH|r" end
    if k == "blocked" then return C_BAD .. "needs soulbound|r" end
    if k == "unknown" then return C_DIM .. "missing price|r" end
    return C_DIM .. "craft only|r"
end

function ns.VerdictLong(e)
    local k = e.kind
    local pct = e.pct and (" (" .. e.pct .. "%)") or ""
    if k == "craft" then return C_GOOD .. "Craft it|r: saves " .. Money(e.savings) .. " each" .. pct end
    if k == "buy" then return C_WARN .. "Buy it|r: saves " .. Money(e.savings) .. " each" .. pct end
    if k == "even" then return C_DIM .. "About even|r: within " .. Money(e.savings) .. " either way" end
    if k == "notonah" then return C_GOOD .. "Craft it|r: there's no auction price for the finished item" end
    if k == "blocked" then
        local names = {}
        for _, m in ipairs(e.missing) do
            if m.bound then names[#names + 1] = ItemName(m.id, m.name) end
        end
        return C_BAD .. "Needs " .. table.concat(names, ", ") .. "|r: soulbound, " ..
            (e.any and "so the crafter needs their own" or "and you don't have enough")
    end
    if k == "unknown" then return C_DIM .. "Can't tell yet|r: no price for " .. MissingText(e, 3) end
    return C_DIM .. "Craft only|r: " .. (e.reason or "")
end

-- Profit column text.
function ns.ProfitShort(e)
    if e.profit then
        local pct = e.profitPct and (C_DIM .. " " .. e.profitPct .. "%|r") or ""
        return ns.SignedMoney(e.profit, true) .. pct
    end
    if e.kind == "craftonly" then return C_DIM .. "can't sell|r" end
    if not e.ahUnit then return C_DIM .. "no AH price|r" end
    return C_DIM .. "missing price|r"
end

function ns.ChanceText(e)
    local d = e.recipe.diff
    local word = CHANCE_WORD[d or ""]
    if not word then return C_DIM .. "?|r" end
    local color = (d == "optimal" or d == "difficult") and "|cffff8040" or d == "medium" and "|cffffff00"
        or d == "easy" and "|cff40c040" or "|cff808080"
    local pct = CHANCE[d] and (" " .. math.floor(CHANCE[d] * 100) .. "%") or ""
    return color .. word .. "|r" .. C_DIM .. pct .. "|r"
end

-------------------------------------------------------------------------------
-- Favorites
-------------------------------------------------------------------------------
-- A recipe's id in favorites, selection and the basket: "Tailoring/2385".
local function EntryID(e)
    return e.prof .. "/" .. tostring(e.key)
end
ns.EntryID = EntryID

-- The favorites table in use: shared by all characters, or the one of `who`.
local function Favorites(who)
    if db.sharedFavorites then return db.favorites end
    return ns.CharData(who or ns.ViewKey()).favorites
end
ns.Favorites = Favorites

function ns.ToggleFavorite(e)
    local favs, id = Favorites(), EntryID(e)
    if favs[id] then
        favs[id] = nil
        return false
    end
    local n = 0
    for _ in pairs(favs) do n = n + 1 end
    if n >= ns.MAX_FAVORITES then
        Print("you already have " .. ns.MAX_FAVORITES .. " favorites. Remove one first.")
        return false
    end
    favs[id] = true
    return true
end

-- Turning shared favorites on starts the shared list from this character's favorites.
function ns.SetSharedFavorites(on)
    if on and not db.sharedFavorites then
        for id in pairs(ns.CharData().favorites) do db.favorites[id] = true end
    end
    db.sharedFavorites = on
end

-------------------------------------------------------------------------------
-- Building the list
-------------------------------------------------------------------------------
local function DisplayName(e)
    local r = e.recipe
    return r.item and ItemName(r.item, r.name) or r.name
end
ns.DisplayName = DisplayName

-- Filters by mode. Favorites skip them (so they never disappear); search, tabs and
-- "Favorites only" still apply. `force` (an entry id) is let through like a favorite.
local function Passes(e, search, mode, force)
    local k = e.kind
    local pass = e.fav or (force ~= nil and EntryID(e) == force)
    if db.favoritesOnly and not pass then return false end
    if not pass then
        if mode == "compare" then
            if k == "craftonly" and not db.showCraftOnly then return false end
            if db.onlyCraftWins and k ~= "craft" and k ~= "notonah" then return false end
            if db.hideTrivial and e.recipe.diff == "trivial" then return false end
        elseif mode == "profit" then
            if k == "craftonly" then return false end
            if db.onlyProfitable and not (e.profit and e.profit > 0) then return false end
            if db.hideTrivial and e.recipe.diff == "trivial" then return false end
        else -- level: only recipes that can still give a skill point
            if not e.chance then return false end
            if db.hideGreen and e.recipe.diff == "easy" then return false end
        end
    end
    if search ~= "" then
        local name = DisplayName(e):lower()
        if not name:find(search, 1, true) and not e.recipe.name:lower():find(search, 1, true) then return false end
    end
    return true
end

local function ByName(a, b) return a.sortName < b.sortName end
-- nil values sort last; then ascending (or descending) by `field`.
local function ByField(field, descending)
    return function(a, b)
        local x, y = a[field], b[field]
        if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
        if x and x ~= y then
            if descending then return x > y end
            return x < y
        end
        return a.sortName < b.sortName
    end
end

local SORTERS = {
    compare = {
        verdict = function(a, b)
            local ka, kb = KIND_ORDER[a.kind], KIND_ORDER[b.kind]
            if ka ~= kb then return ka < kb end
            if a.kind == "craft" and a.savings ~= b.savings then return a.savings > b.savings end
            if a.kind == "buy" and a.savings ~= b.savings then return a.savings < b.savings end
            return a.sortName < b.sortName
        end,
        name = ByName,
        craft = ByField("craftUnit"),
        buy = ByField("buyUnit"),
    },
    profit = {
        profit = ByField("profit", true),
        name = ByName,
        craft = ByField("craftUnit"),
        sell = ByField("sellUnit", true),
    },
    level = {
        perpoint = ByField("perPoint"),
        name = ByName,
        craft = ByField("total"),
        chance = ByField("chance", true),
    },
}

-- Every recipe of `tab` ("All" or a profession) of `who`, evaluated, filtered and sorted.
-- Favorites always come first, whatever the sort and its direction. `raw` skips the filters.
function ns.BuildRows(tab, search, mode, who, force, raw)
    mode = mode or db.mode
    who = who or ns.ViewKey()
    local c = NewContext(who, tab)
    local favs = Favorites(who)
    local rows, total = {}, 0
    for pname, p in pairs(ns.CharData(who).profs) do
        if tab == "All" or tab == pname then
            for key, r in pairs(p.recipes) do
                total = total + 1
                local e = Evaluate(r, c)
                e.prof, e.key = pname, key
                e.fav = favs[EntryID(e)] == true
                if raw or Passes(e, search or "", mode, force) then
                    e.sortName = DisplayName(e):lower()
                    rows[#rows + 1] = e
                end
            end
        end
    end
    local s = db.sort[mode]
    local sorter = SORTERS[mode][s.key] or SORTERS[mode][ns.SORT_DEFAULTS[mode]]
    local reverse = s.reverse
    table.sort(rows, function(a, b)
        if a.fav ~= b.fav then return a.fav end
        if reverse then return sorter(b, a) end
        return sorter(a, b)
    end)
    return rows, total, c
end

-- Best few recipes by a measure, for chat and the minimap tooltip: "craft" (biggest saving),
-- "profit" (most profit), "level" (cheapest per point). Also up to `nFav` favorites.
function ns.Top(measure, n, nFav)
    local rows = ns.BuildRows("All", "", measure == "craft" and "compare" or measure, ns.PlayerKey(), nil, true)
    local picked, favs = {}, {}
    for _, e in ipairs(rows) do
        if e.fav and #favs < (nFav or 0) then favs[#favs + 1] = e end
        if measure == "craft" and e.kind == "craft" then picked[#picked + 1] = e
        elseif measure == "profit" and e.profit and e.profit > 0 then picked[#picked + 1] = e
        elseif measure == "level" and e.perPoint then picked[#picked + 1] = e end
    end
    table.sort(picked, function(a, b)
        local x, y
        if measure == "craft" then x, y = -a.savings, -b.savings
        elseif measure == "profit" then x, y = -a.profit, -b.profit
        else x, y = a.perPoint, b.perPoint end
        if x ~= y then return x < y end
        return a.sortName < b.sortName
    end)
    local out = {}
    for i = 1, math.min(n, #picked) do out[i] = picked[i] end
    return out, favs
end

-- Other characters who know the same recipe: { { who, prof, rank } }.
function ns.OtherCrafters(e, who)
    who = who or ns.ViewKey()
    local out = {}
    for other, c in pairs(db.chars) do
        if other ~= who then
            for pname, p in pairs(c.profs) do
                if p.recipes[e.key] then out[#out + 1] = { who = other, prof = pname, rank = p.rank } end
            end
        end
    end
    table.sort(out, function(a, b) return a.who < b.who end)
    return out
end

-- An evaluated entry for a stored recipe, or nil when it's gone.
local function EntryFor(who, prof, key, c)
    local r
    if who == ns.ANY then
        r = ns.CatalogRecipe(prof, key)
    else
        local p = db.chars[who] and db.chars[who].profs[prof]
        r = p and p.recipes[key]
    end
    if not r then return nil end
    local e = Evaluate(r, c or NewContext(who, prof))
    e.prof, e.key = prof, key
    e.fav = Favorites(who)[EntryID(e)] == true
    e.sortName = DisplayName(e):lower()
    return e
end
ns.EntryFor = EntryFor

-------------------------------------------------------------------------------
-- Item tooltips: who can craft this, and is it worth it
-------------------------------------------------------------------------------
-- Cached per item for a few seconds; rebuilt when recipes change.
local tipCache, tipVersion, tipTime = {}, -1, 0
function ns.TooltipEntry(itemID)
    local now = GetTime and GetTime() or 0
    if tipVersion ~= ns.dataVersion or now - tipTime > 10 then
        tipCache, tipVersion, tipTime = {}, ns.dataVersion, now
    end
    local hit = tipCache[itemID]
    if hit ~= nil then return hit or nil end
    local found = false
    for _, who in ipairs(ns.CharacterList()) do
        local list = Producers(who)[itemID]
        if list then
            local c = NewContext(who)
            local best
            for _, r in ipairs(list) do
                local e = Evaluate(r, c)
                if not best or (e.craftUnit and (not best.craftUnit or e.craftUnit < best.craftUnit)) then best = e end
            end
            best.who = who
            found = best
            break
        end
    end
    -- Nobody on this account makes it: what would it cost to have it made?
    if not found and db.tooltipAny then
        for _, m in ipairs(ns.CatalogMakers(itemID) or {}) do
            local e = EntryFor(ns.ANY, m.prof, m.key)
            if e and e.craftUnit and e.kind ~= "craftonly" and (not found or e.craftUnit < found.craftUnit) then
                e.who = ns.ANY
                found = e
            end
        end
    end
    tipCache[itemID] = found
    return found or nil
end

-------------------------------------------------------------------------------
-- Shopping lists (Auctionator) and the basket
-------------------------------------------------------------------------------
local SHOPPING_LIST_NAME = "Craft It or Buy It"
ns.SHOPPING_LIST_NAME = SHOPPING_LIST_NAME

-- What to buy for a list of { e, amount, c }: the item itself when buying wins, otherwise the
-- ingredients (and the ingredients of ingredients you'd rather craft), minus what's in your bags.
-- What you have is shared out across the whole list. Returns the auction house list, then
-- what to buy from a vendor.
local function ShoppingNeeds(items)
    local needs, order, vendorOrder, left = {}, {}, {}, {}
    local function add(id, n, name, fromVendor)
        if n <= 0 then return end
        if not needs[id] then
            needs[id] = { id = id, name = ItemName(id, name), need = 0, bank = ns.InBank(id) }
            local list = fromVendor and vendorOrder or order
            list[#list + 1] = needs[id]
        end
        needs[id].need = needs[id].need + n
    end
    local function take(id, n) -- use what's in your bags first (never the bank)
        if left[id] == nil then left[id] = ns.Owned(id, true) end
        local used = math.min(left[id], n)
        left[id] = left[id] - used
        return n - used
    end
    local function expand(r, crafts, depth, c)
        for _, g in ipairs(r.reagents) do
            local id = g[1]
            local need = take(id, g[2] * crafts)
            if need > 0 then
                local u = ReagentUnit(id, c, depth)
                if u.source == "craft" and u.recipe and depth < MAX_DEPTH then
                    expand(u.recipe, math.ceil(need / AvgMade(u.recipe)), depth + 1, c)
                elseif u.source ~= "bound" then
                    add(id, need, g[3], u.source == "vendor")
                end
            end
        end
    end
    for _, it in ipairs(items) do
        local e, amount = it.e, it.amount
        if e.recipe.item and (e.kind == "buy" or e.kind == "even") then
            add(e.recipe.item, take(e.recipe.item, amount), e.recipe.name, e.buySource == "vendor")
        elseif e.kind ~= "blocked" then
            expand(e.recipe, math.ceil(amount / e.made), 0, it.c or NewContext())
        end
    end
    return order, vendorOrder
end
ns.ShoppingNeeds = ShoppingNeeds

local function MakeShoppingList(items, what)
    local api = ns.AuctionatorAPI()
    if not api or type(api.CreateShoppingList) ~= "function" or type(api.ConvertToSearchString) ~= "function" then
        Print("making a shopping list needs Auctionator.")
        return false
    end
    -- Vendor items (vials, thread, flux...) go on the list too, after the auction house items,
    -- so the list is everything you need; chat says which ones a vendor sells for less.
    local order, vendorOrder = ShoppingNeeds(items)
    if #order == 0 and #vendorOrder == 0 then
        Print("you already have everything for " .. what .. ". Nothing to buy.")
        return false
    end
    local strings, parts, vendorParts, bankParts = {}, {}, {}, {}
    local function put(list, into)
        for _, n in ipairs(list) do
            local s = Call(api.ConvertToSearchString, ADDON_NAME, { searchString = n.name, isExact = true, quantity = n.need })
            if type(s) == "string" then
                strings[#strings + 1] = s
                into[#into + 1] = n.need .. " " .. n.name
                if n.bank > 0 then bankParts[#bankParts + 1] = n.bank .. " " .. n.name end
            end
        end
    end
    put(order, parts)
    put(vendorOrder, vendorParts)
    if #strings == 0 then
        Print("Auctionator couldn't make search terms for the shopping list.")
        return false
    end
    local ok, err = pcall(api.CreateShoppingList, ADDON_NAME, SHOPPING_LIST_NAME, strings)
    if not ok then
        Print("Auctionator refused the shopping list: " .. tostring(err))
        return false
    end
    local all = {}
    for _, p in ipairs(parts) do all[#all + 1] = p end
    for _, p in ipairs(vendorParts) do all[#all + 1] = p end
    local vendorText = #vendorParts > 0
        and (" Cheaper from a vendor: " .. table.concat(vendorParts, ", ") .. ".") or ""
    Print("made the Auctionator shopping list \"" .. SHOPPING_LIST_NAME .. "\": " .. table.concat(all, ", ") ..
        ". At the auction house, open Auctionator's Shopping tab." .. vendorText)
    if #bankParts > 0 then
        Print("in your bank (not taken off the list, since only your bags count): " ..
            table.concat(bankParts, ", ") .. ".")
    end
    return true
end

function ns.ShopFor(e, amount)
    return MakeShoppingList({ { e = e, amount = amount, c = NewContext(ns.ViewKey(), e.prof) } },
        amount .. " " .. DisplayName(e))
end

-- Basket entries: { who, prof, key, amount }. Adding the same recipe again adds to its amount.
function ns.BasketAdd(e, amount)
    local who = ns.ViewKey()
    for _, b in ipairs(db.basket) do
        if b.who == who and b.prof == e.prof and b.key == e.key then
            b.amount = math.min(200, b.amount + amount)
            return true
        end
    end
    if #db.basket >= ns.MAX_BASKET then
        Print("the basket is full (" .. ns.MAX_BASKET .. " recipes). Make its shopping list or clear it.")
        return false
    end
    db.basket[#db.basket + 1] = { who = who, prof = e.prof, key = e.key, amount = amount }
    return true
end

function ns.BasketRemove(i) table.remove(db.basket, i) end
function ns.BasketClear() for i = #db.basket, 1, -1 do db.basket[i] = nil end end

-- The basket as evaluated entries; `index` is the place in db.basket. A character's recipe that
-- no longer exists is dropped; an "any crafter" one the client can't describe yet is only left out.
function ns.BasketEntries()
    local out, contexts = {}, {}
    local function context(b)
        local id = b.who .. "/" .. (b.who == ns.ANY and b.prof or "")
        contexts[id] = contexts[id] or NewContext(b.who, b.prof)
        return contexts[id]
    end
    for i = #db.basket, 1, -1 do
        local b = db.basket[i]
        if b.who ~= ns.ANY and not EntryFor(b.who, b.prof, b.key, context(b)) then table.remove(db.basket, i) end
    end
    for i, b in ipairs(db.basket) do
        local e = EntryFor(b.who, b.prof, b.key, context(b))
        if e then out[#out + 1] = { e = e, amount = b.amount, c = context(b), who = b.who, index = i } end
    end
    return out
end

function ns.ShopBasket()
    local items = ns.BasketEntries()
    if #items == 0 then
        Print("the basket is empty. Pick a recipe and click \"Add to basket\".")
        return false
    end
    return MakeShoppingList(items, "the basket")
end
