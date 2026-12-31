local ADDON_NAME, ns = ...

-- "Any crafter": every recipe in the game, for professions none of your characters has. Is it
-- better to send a guildie the materials, or to buy the finished item?
--
-- Recipes.lua lists which recipes exist. The ingredients come from the client, which can
-- describe any recipe without its profession window (the same call recipe tracking uses). They're
-- read when first needed and never saved. To the rest of the addon this is one more
-- "character", ns.ANY, whose professions are all of them.

local IsNumber, Call, Field, Str = ns.IsNumber, ns.Call, ns.Field, ns.Str

local ANY = ns.ANY
local STRIDE = 5 -- numbers per recipe in Recipes.lua

local index    -- [profession] = { count, recipes = { [spell] = { item, skill, min, max } } }
local byItem   -- [itemID] = { { prof, key }, ... }
local profs = {} -- [profession] = { recipes = { [key] = recipe } }, filled as recipes are read

local function Index()
    if index then return index end
    index, byItem = {}, {}
    for english, list in pairs(ns.RECIPES or {}) do
        local prof = ns.LocalProfession(english)
        local p = { count = 0, recipes = {} }
        for i = 1, #list, STRIDE do
            local spell, item = list[i], list[i + 1]
            if item == 0 then item = nil end
            p.recipes[spell] = { item = item, skill = list[i + 2], min = list[i + 3], max = list[i + 4] }
            p.count = p.count + 1
            if item then
                byItem[item] = byItem[item] or {}
                table.insert(byItem[item], { prof = prof, key = spell })
            end
        end
        index[prof] = p
        profs[prof] = { recipes = {} }
    end
    return index
end

-- The stand-in for a character's saved data.
function ns.CatalogData()
    Index()
    return { profs = profs, favorites = ns.db.catalogFavorites }
end

function ns.CatalogCount()
    local n = 0
    for _, p in pairs(Index()) do n = n + p.count end
    return n
end

local function ReadFromClient(spell, known)
    local sch, reagents, ok = ns.ReadSchematic(spell)
    if not ok or #reagents == 0 then return nil end
    local item, lo, hi = Field(sch, "outputItemID"), Field(sch, "quantityMin"), Field(sch, "quantityMax")
    if not IsNumber(item) or item <= 0 then item = known.item end
    if not IsNumber(lo) or lo < 1 then lo, hi = known.min, known.max end
    local name = Str(Field(sch, "name"))
    if not name or name == "" then name = ns.SpellName(spell) end
    if not name or name == "" then name = item and ns.ItemName(item) or ("recipe " .. spell) end
    return ns.SanitizeRecipe({ name = name, item = item, spell = spell, min = lo, max = hi, reagents = reagents })
end

-- The recipe as one of your characters knows it, without what's personal (color, cooldown).
local function ReadFromCharacters(prof, key)
    for _, c in pairs(ns.db.chars) do
        local r = c.profs[prof] and c.profs[prof].recipes[key]
        if r then
            return { name = r.name, item = r.item, spell = r.spell, min = r.min, max = r.max, reagents = r.reagents }
        end
    end
    return nil
end

-- One recipe, read now if it hasn't been. nil when it can't be read (yet).
function ns.CatalogRecipe(prof, key)
    local list = Index()[prof]
    if not list then return nil end
    local r = profs[prof].recipes[key]
    if r then return r end
    local known = list.recipes[key]
    r = (known and ReadFromClient(key, known)) or ReadFromCharacters(prof, key)
    if r then
        r.skill = known and known.skill
        profs[prof].recipes[key] = r
    end
    return r
end

-- Read a whole profession; returns how many recipes couldn't be read.
function ns.LoadCatalog(prof)
    local list = Index()[prof]
    if not list then return 0 end
    local unread = 0
    for spell in pairs(list.recipes) do
        if not ns.CatalogRecipe(prof, spell) then unread = unread + 1 end
    end
    -- Anything your characters know that the list is missing.
    for _, c in pairs(ns.db.chars) do
        if c.profs[prof] then
            for key in pairs(c.profs[prof].recipes) do ns.CatalogRecipe(prof, key) end
        end
    end
    return unread
end

-- { { prof, key }, ... } for the recipes that make an item, or nil.
function ns.CatalogMakers(itemID)
    Index()
    return byItem[itemID]
end

-- Who makes what, for a crafter of `prof`: that profession's recipes, plus what you can make
-- yourself and send along. Looked up item by item, so nothing is read that isn't needed.
function ns.CatalogProducers(prof)
    local mine = ns.Producers(ns.PlayerKey())
    return setmetatable({}, { __index = function(t, id)
        local out, complete = {}, true
        for _, r in ipairs(mine[id] or {}) do out[#out + 1] = r end
        for _, m in ipairs(ns.CatalogMakers(id) or {}) do
            if m.prof == prof then
                local r = ns.CatalogRecipe(m.prof, m.key)
                if r then out[#out + 1] = r else complete = false end
            end
        end
        if complete then rawset(t, id, out) end
        return out
    end })
end

-- The profession whose name starts with `text` (any case), or nil.
function ns.CatalogProfession(text)
    text = (text or ""):lower()
    if text == "" then return nil end
    for prof in pairs(Index()) do
        if prof:lower():sub(1, #text) == text then return prof end
    end
    return nil
end

-- For /cibi status: can this client describe a recipe you don't know?
function ns.CatalogWorks()
    local _, reagents, ok = ns.ReadSchematic(2329) -- Elixir of Lion's Strength
    return ok == true and #reagents > 0
end
