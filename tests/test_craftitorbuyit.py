"""Feature tests for Craft It or Buy It on the fake WoW client.

Needs lupa (pip install lupa) and the wow-addon skill harness (or set WOW_HARNESS).
Run: python tests/test_craftitorbuyit.py
Passing means the logic works against a fake API (fake profession windows, fake item data,
a fake Auctionator); it does not prove the real client or the real Auctionator behave the same.
"""
import os
import re
import sys

from lupa import lua51

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HARNESS = os.environ.get("WOW_HARNESS", os.path.expanduser("~/.claude/skills/wow-addon/scripts/wow_harness.lua"))
TOC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "CraftItOrBuyIt.toc")
failures = []
all_errors = []

# Fake client pieces the generic harness doesn't have: item info with binding, the classic
# profession and enchanting windows, the skill list, merchants, and Auctionator.
FAKES = r"""
NOW = 1796000000
time = function() return NOW end
OWN, PRICES, AGES, SUPPLY, VENDOR_AN = {}, {}, {}, {}, {}
SHOPPING, SHIFT, LINKED, HIDE_LINK, UNLOADED = nil, false, false, nil, {}
INSERTED = {}
IsShiftKeyDown = function() return SHIFT end
ChatEdit_InsertLink = function(l) INSERTED[#INSERTED + 1] = l end
C_Item.GetItemCount = function(id, bank)
    local o = OWN[id]
    if not o then return 0 end
    return (o[1] or 0) + (bank and (o[2] or 0) or 0)
end
C_Item.RequestLoadItemDataByID = function() end

-- [id] = { name, quality, bindType }
ITEMDB = {
    [2589] = { "Linen Cloth", 1, 0 }, [2996] = { "Bolt of Linen Cloth", 1, 0 },
    [2320] = { "Coarse Thread", 1, 0 }, [2568] = { "Brown Linen Vest", 1, 2 },
    [99001] = { "Soulbound Robe", 3, 1 }, [99002] = { "Bound Essence", 2, 1 },
    [99003] = { "Glow Wand", 2, 2 }, [99004] = { "Mystery Dust", 1, 0 },
    [99005] = { "Cheap Shirt", 1, 2 }, [99006] = { "Rare Cloak", 3, 2 },
    [99007] = { "Linen Bandage Pack", 1, 0 }, [99008] = { "Mystery Gloves", 2, 2 },
    [99009] = { "Copper Buckle Belt", 2, 2 }, [99010] = { "Plain Cap", 1, 2 },
    [2840] = { "Copper Bar", 1, 0 }, [2770] = { "Copper Ore", 1, 0 },
    [10940] = { "Strange Dust", 1, 0 }, [4470] = { "Simple Wood", 1, 0 },
    [11287] = { "Lesser Magic Wand", 2, 2 },
}
function ILink(id) return "|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[" .. (ITEMDB[id] and ITEMDB[id][1] or "?") .. "]|h|r" end
GetItemInfo = function(x)
    local id = tonumber(x)
    if not id and type(x) == "string" then
        for k, v in pairs(ITEMDB) do if v[1] == x then id = k end end
    end
    local it = id and ITEMDB[id]
    if not it or UNLOADED[id] then return nil end
    return it[1], ILink(id), it[2], 10, 1, "Trade Goods", "Cloth", 20, "", 134000 + id % 100, 1, 7, 5, it[3]
end

-- Skill list: { name, isHeader, rank, max }
SKILLS = { { "Professions", true }, { "Tailoring", false, 75, 150 }, { "Mining", false, 50, 75 },
    { "Enchanting", false, 1, 75 }, { "Secondary Skills", true }, { "Cooking", false, 1, 75 } }
GetNumSkillLines = function() return #SKILLS end
GetSkillLineInfo = function(i)
    local s = SKILLS[i]
    return s[1], s[2], true, s[3] or 0, 0, 0, s[4] or 0
end

-- The classic profession window. TS = { line = { name, rank, max }, list = { recipe... } }
TS = nil
local function rec(i) return TS.list[i] end
GetTradeSkillLine = function() if TS then return TS.line[1], TS.line[2], TS.line[3] end return "UNKNOWN", 0, 0 end
GetNumTradeSkills = function() return TS and #TS.list or 0 end
GetTradeSkillInfo = function(i) local r = rec(i); return r.name, r.kind or "optimal", 0, r.expanded end
GetTradeSkillRecipeLink = function(i) local r = rec(i); return r.spell and ("|cffffd000|Henchant:" .. r.spell .. "|h[" .. r.name .. "]|h|r") end
GetTradeSkillItemLink = function(i)
    local r = rec(i)
    if r.item then return ILink(r.item) end
    if r.spell then return "|cffffd000|Henchant:" .. r.spell .. "|h[" .. r.name .. "]|h|r" end
end
GetTradeSkillNumMade = function(i) local r = rec(i); return r.min or 1, r.max or r.min or 1 end
GetTradeSkillNumReagents = function(i) return #(rec(i).reagents or {}) end
GetTradeSkillReagentInfo = function(i, j) local g = rec(i).reagents[j]; return g[3] or "?", 1, g[2], 0 end
GetTradeSkillReagentItemLink = function(i, j)
    local g = rec(i).reagents[j]
    if HIDE_LINK and HIDE_LINK[g[1]] then return nil end
    return ILink(g[1])
end
IsTradeSkillLinked = function() return LINKED end
GetTradeSkillCooldown = function(i) return rec(i).cd end
SEL = 0
GetTradeSkillSelectionIndex = function() return SEL end
TradeSkillFrame = CreateFrame("Frame", "TradeSkillFrame", UIParent)
TradeSkillFrame:Show()

-- Tooltip lines, so the craft/buy line and button tooltips can be checked.
TIPLINES = {}
GameTooltip.AddLine = function(self, l) TIPLINES[#TIPLINES + 1] = tostring(l) end
GameTooltip.AddDoubleLine = function(self, l, r) TIPLINES[#TIPLINES + 1] = tostring(l) .. " || " .. tostring(r) end
function TipText() return table.concat(TIPLINES, " ## ") end

-- The classic enchanting window. CR = { line = {...}, list = {...} }
CR = nil
GetCraftDisplaySkillLine = function() if CR then return CR.line[1], CR.line[2], CR.line[3] end end
GetNumCrafts = function() return CR and #CR.list or 0 end
GetCraftInfo = function(i) local r = CR.list[i]; return r.name, "", r.kind or "optimal", 0, r.expanded end
GetCraftItemLink = function(i) local r = CR.list[i]; return "|cffffd000|Henchant:" .. r.spell .. "|h[" .. r.name .. "]|h|r" end
GetCraftRecipeLink = nil
GetCraftNumReagents = function(i) return #CR.list[i].reagents end
GetCraftReagentInfo = function(i, j) local g = CR.list[i].reagents[j]; return g[3] or "?", 1, g[2], 0 end
GetCraftReagentItemLink = function(i, j) return ILink(CR.list[i].reagents[j][1]) end

-- Merchants: { id, price, qty, available }
MERCHANT = {}
GetMerchantNumItems = function() return #MERCHANT end
GetMerchantItemInfo = function(i) local m = MERCHANT[i]; return "x", 1, m[2], m[3], m[4], true, true, m[5] end
GetMerchantItemID = function(i) return MERCHANT[i][1] end

function MakeAuctionator()
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id) assert(type(caller) == "string" and caller ~= ""); return PRICES[id] end,
        GetAuctionAgeByItemID = function(caller, id) return AGES[id] end,
        GetVendorPriceByItemID = function(caller, id) return VENDOR_AN[id] end,
        ConvertToSearchString = function(caller, term) return '"' .. term.searchString .. '";;;;;;;;;;;;;;' .. tostring(term.quantity) end,
        CreateShoppingList = function(caller, name, strings) SHOPPING = { name = name, strings = strings } end,
    } }, Database = { GetPriceHistory = function(self, key)
        local n = SUPPLY[tonumber(key)]
        if n then return { { available = n } } end
        return {}
    end } }
    AUCTIONATOR_SAVEDVARS = { TimeOfLastBrowseScan = NOW - 3 * 3600 }
end
MakeAuctionator()

TAILORING = { line = { "Tailoring", 75, 150 }, list = {
    { name = "Cloth", kind = "header", expanded = true },
    { name = "Bolt of Linen Cloth", item = 2996, spell = 2963, kind = "trivial", reagents = { { 2589, 2, "Linen Cloth" } } },
    { name = "Brown Linen Vest", item = 2568, spell = 2385, kind = "easy", reagents = { { 2996, 1, "Bolt of Linen Cloth" }, { 2320, 1, "Coarse Thread" } } },
    { name = "Soulbound Robe", item = 99001, spell = 90001, reagents = { { 2589, 3 } } },
    { name = "Glow Wand", item = 99003, spell = 90003, reagents = { { 99002, 1, "Bound Essence" }, { 2589, 1 } } },
    { name = "Mystery Gloves", item = 99008, spell = 90008, reagents = { { 99004, 1, "Mystery Dust" } } },
    { name = "Cheap Shirt", item = 99005, spell = 90005, reagents = { { 2996, 2 } } },
    { name = "Rare Cloak", item = 99006, spell = 90006, reagents = { { 2589, 1 } } },
    { name = "Linen Bandage Pack", item = 99007, spell = 90007, min = 1, max = 3, reagents = { { 2589, 4 } } },
    { name = "Copper Buckle Belt", item = 99009, spell = 90009, reagents = { { 2840, 2, "Copper Bar" } } },
    { name = "Plain Cap", item = 99010, spell = 90010, reagents = { { 2589, 5 } } },
} }
SMELTING = { line = { "Smelting", 50, 75 }, list = {
    { name = "Smelt Copper", item = 2840, spell = 2657, reagents = { { 2770, 1, "Copper Ore" } } },
} }
ENCHANTING = { line = { "Enchanting", 1, 75 }, list = {
    { name = "Enchant Bracer - Minor Health", spell = 7418, reagents = { { 10940, 1, "Strange Dust" } } },
    { name = "Lesser Magic Wand", spell = 14293, reagents = { { 10940, 1 }, { 4470, 1, "Simple Wood" } } },
} }
PRICES[2589] = 10; PRICES[2996] = 50; PRICES[2568] = 200; PRICES[99005] = 15; PRICES[99007] = 30
PRICES[2840] = 30; PRICES[2770] = 10; PRICES[99009] = 100; PRICES[99001] = 500; PRICES[99003] = 300
PRICES[99008] = 100; PRICES[99010] = 51; PRICES[10940] = 20; PRICES[4470] = 5; PRICES[11287] = 500

function OpenTS(t) TS = t; Fire("TRADE_SKILL_SHOW"); FlushTimers() end
function OpenCraft(t) CR = t; Fire("CRAFT_SHOW"); FlushTimers() end
function Visit(list) MERCHANT = list; Fire("MERCHANT_SHOW"); FlushTimers() end

-- Evaluate one stored recipe by spell id (with a fresh context).
function Eval(spell)
    local ns = ADDON_NS
    for _, p in pairs(ns.CharData().profs) do
        local r = p.recipes[spell]
        if r then return ns.Evaluate(r, ns.NewContext()) end
    end
end
function Kind(spell) local e = Eval(spell); return e and e.kind end
"""


def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        failures.append(name)


def L(t):
    return [t[i] for i in range(1, len(t) + 1)] if t is not None else []


def strip(s):
    return re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", str(s))


def session(saved="", setup="", login=True, after="", player="{ player = { name = 'Weaver', realm = 'Earthwind' } }"):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    sc = lua.execute("return " + player)
    lua.eval("function(h, t, s) local f = assert(loadfile(h)); f(t, s) end")(HARNESS, TOC, sc)
    lua.execute(FAKES)
    if saved:
        lua.execute(saved)
    if setup:
        lua.execute(setup)
    g = lua.globals()
    if login:
        g.Login()
        g.FlushTimers()
        if after:
            lua.execute(after)
    return lua, g


def done(g):
    all_errors.extend(L(g.ERRORS))


def chat(g):
    return [strip(line) for line in L(g.Chat())]


def window(g):
    return g.CraftItOrBuyItWindow


def row_names(g):
    w = window(g)
    return [strip(e.recipe.name) for e in L(w.rowsData)]


def visible_texts(g, pattern):
    return [strip(fs._text) for fs in L(g.FindText(pattern))]


# 1. Fresh character: tabs come from the skill list, nothing read yet
lua, g = session()
g.RunSlash("/cibi")
w = window(g)
check("window opens with /cibi", w is not None and w.IsShown(w))
check("tabs for Tailoring, Mining, Enchanting, Cooking (from the skill list)",
      all(g.FindButton(n) is not None for n in ["All", "Tailoring 75", "Mining 50", "Enchanting 1", "Cooking 1"]))
check("empty state asks to open the windows, naming Smelting for Mining",
      any("No recipes read yet" in t and "Smelting" in t for t in visible_texts(g, "No recipes")))
g.Click(g.FindButton("Tailoring 75"))
check("unread profession tab says to open its window",
      any("Open your Tailoring window once" in t for t in visible_texts(g, "Open your")))
done(g)

# 2. Reading the profession windows
lua, g = session()
g.OpenTS(g.TAILORING)
c = chat(g)
check("first read announced with the recipe count", any("read 10 Tailoring recipes" in l for l in c))
g.OpenTS(g.SMELTING)
profs = g.ADDON_NS.CharData().profs
check("Smelting window stored as Mining", profs["Mining"] is not None and profs["Smelting"] is None)
check("headers are not recipes", profs["Tailoring"].recipes["n:Cloth"] is None)
r = profs["Tailoring"].recipes[2385]
check("recipe keeps item, reagents and difficulty",
      r.item == 2568 and r.diff == "easy" and r.reagents[1][1] == 2996 and r.reagents[2][2] == 1)
check("made-per-craft range stored", profs["Tailoring"].recipes[90007].min == 1 and profs["Tailoring"].recipes[90007].max == 3)
g.OpenTS(g.TAILORING)
check("reopening doesn't announce again", sum(1 for l in chat(g) if "Tailoring recipes" in l) == 1)
done(g)

# 3. Verdicts
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.OpenTS(g.SMELTING)
e = g.Eval(2963)
check("bolt: 2 linen (20c) vs 50c -> craft saves 30c (60%)", e.kind == "craft" and e.craftUnit == 20 and e.savings == 30 and e.pct == 60)
e = g.Eval(2385)
check("vest: bolt priced at the cheaper craft (20c) + vendor thread (10c) vs 200c",
      e.kind == "craft" and e.craftUnit == 30 and e.savings == 170)
check("vest lines: bolt from craft, thread from vendor",
      e.lines[1].source == "craft" and e.lines[2].source == "vendor")
check("soulbound result is craft-only", g.Kind(90001) == "craftonly")
check("soulbound ingredient you don't have blocks it", g.Kind(90003) == "blocked")
check("ingredient with no price -> unknown", g.Kind(90008) == "unknown")
e = g.Eval(90005)
check("cheap shirt: 2 bolts (40c) vs 15c -> buy saves 25c", e.kind == "buy" and e.savings == 25 and e.pct == 63)
check("no AH price for the result -> craft (not on AH)", g.Kind(90006) == "notonah")
e = g.Eval(90007)
check("makes 1-3: cost per item uses the average (40c / 2)", e.craftUnit == 20 and e.kind == "craft" and e.savings == 10)
e = g.Eval(90009)
check("ingredient from another profession (copper bar from ore) counts", e.craftUnit == 20 and e.savings == 80)
check("within 2% -> about even", g.Kind(90010) == "even")
done(g)

# 4. Vendor prices: missing until a merchant is seen; Auctionator's vendor price works too
lua, g = session()
g.OpenTS(g.TAILORING)
check("thread without a vendor price -> vest unknown", g.Kind(2385) == "unknown")
g.Visit([None] if False else lua.eval("{ { 2320, 10, 1, -1 }, { 4470, 50, 1, 3 }, { 2589, 7, 5, -1, true } }"))
check("unlimited merchant item recorded per unit", g.CraftItOrBuyItDB.vendor[2320] == 10)
check("limited-stock and token-cost items not recorded",
      g.CraftItOrBuyItDB.vendor[4470] is None and g.CraftItOrBuyItDB.vendor[2589] is None)
check("vest priced after the merchant visit", g.Kind(2385) == "craft")
done(g)
lua, g = session(setup="VENDOR_AN[2320] = 12")
g.OpenTS(g.TAILORING)
check("Auctionator's vendor price used when we haven't seen the merchant", g.Eval(2385).craftUnit == 32)
done(g)

# 5. Options change the math
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })", saved="CraftItOrBuyItDB = { nested = false }")
g.OpenTS(g.TAILORING)
check("nested off: bolt priced to buy (50c + 10c)", g.Eval(2385).craftUnit == 60)
done(g)
lua, g = session(setup="OWN[2996] = { 1 }", after="Visit({ { 2320, 10, 1, -1 } })", saved="CraftItOrBuyItDB = { useOwned = true }")
g.OpenTS(g.TAILORING)
e = g.Eval(2385)
check("what I have is free: owned bolt costs nothing", e.craftUnit == 10 and e.lines[1].usedOwn == 1)
done(g)
lua, g = session(setup="OWN[99002] = { 1 }")
g.OpenTS(g.TAILORING)
e = g.Eval(90003)
check("soulbound ingredient you have: usable at no cost", e.kind == "craft" and e.lines[1].source == "yours" and e.craftUnit == 10)
done(g)

# 6. The list: default filters, sorting, filters, search
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.OpenTS(g.SMELTING)
g.RunSlash("/cibi")
names = row_names(g)
check("craft-only hidden by default", "Soulbound Robe" not in names)
check("default sort: biggest craft saving first", names[0] == "Brown Linen Vest")
check("craft rows before even, buy, unknown, blocked",
      names.index("Plain Cap") > names.index("Rare Cloak") and names.index("Cheap Shirt") > names.index("Plain Cap")
      and names.index("Mystery Gloves") > names.index("Cheap Shirt") and names.index("Glow Wand") > names.index("Mystery Gloves"))
w = window(g)
check("row shows craft and buy prices and the verdict",
      strip(w.rows[1].verdict._text).startswith("Craft") and "1s 70c" in strip(w.rows[1].verdict._text))
g.Click(g.FindButton("Show craft-only"))
check("Show craft-only adds soulbound results", "Soulbound Robe" in row_names(g))
g.Click(g.FindButton("Crafting wins only"))
names = row_names(g)
check("Crafting wins only", "Cheap Shirt" not in names and "Plain Cap" not in names and "Brown Linen Vest" in names
      and "Soulbound Robe" not in names)
g.Click(g.FindButton("Crafting wins only"))
g.Click(g.FindButton("Hide grey"))
check("Hide grey hides trivial recipes", "Bolt of Linen Cloth" not in row_names(g))
g.Click(g.FindButton("Hide grey"))
g.Type(w.searchBox, "linen")
g.FlushTimers()
names = row_names(g)
check("search filters by name", set(names) == {"Bolt of Linen Cloth", "Brown Linen Vest", "Linen Bandage Pack"})
g.Type(w.searchBox, "")
g.FlushTimers()
g.Click(g.FindButton("Item"))
names = [e.sortName for e in L(window(g).rowsData)]
check("sort by name", names == sorted(names))
g.Click(g.FindButton("Item v"))
check("click again reverses", [e.sortName for e in L(window(g).rowsData)] == sorted(names, reverse=True))
g.Click(g.FindButton("Mining 50"))
check("profession tab shows only its recipes", row_names(g) == ["Smelt Copper"])
g.Click(g.FindButton("All"))
done(g)

# 7. Detail pane and shopping lists
lua, g = session(setup="OWN[2589] = { 2 }; OWN[2320] = { 0, 5 }", after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
w = window(g)
vest_row = [r for r in L(w.rows) if r.entry is not None and r.entry.recipe.name == "Brown Linen Vest"][0]
g.Click(vest_row)
d = w.detail
check("detail shows the recipe", strip(d.title._text) == "Brown Linen Vest" and "Tailoring" in strip(d.sub._text))
check("detail lists ingredients with sources",
      "craft" in strip(d.lines[1].cost._text) and "vendor" in strip(d.lines[2].cost._text))
check("detail verdict", strip(d.verdict._text).startswith("Craft it: saves 1s 70c each"))
g.Click(g.FindButton("+"))
g.Click(g.FindButton("+"))
check("amount stepper", strip(d.amountText._text) == "3")
g.Click(d.shop)
s = g.SHOPPING
strings = L(s.strings) if s else []
check("shopping list breaks the bolt into linen, minus the 2 you have (3 vests -> 6 linen - 2), plus vendor thread",
      s is not None and s.name == "Craft It or Buy It"
      and strings == ['"Linen Cloth";;;;;;;;;;;;;;4', '"Coarse Thread";;;;;;;;;;;;;;3'])
check("shopping list ignores the 5 thread in the bank (Count my bank is on)",
      g.CraftItOrBuyItDB.countBank == True and '"Coarse Thread";;;;;;;;;;;;;;3' in strings)
check("chat names the thread waiting in the bank",
      any("in your bank" in l and "5 Coarse Thread" in l for l in chat(g)))
check("vendor thread also named in chat as cheaper from a vendor",
      any("Cheaper from a vendor: 3 Coarse Thread" in l for l in chat(g)))
shirt_row = [r for r in L(w.rows) if r.entry is not None and r.entry.recipe.name == "Cheap Shirt"][0]
g.Click(shirt_row)
g.Click(d.shop)
check("buy wins: shopping list has the finished item", L(g.SHOPPING.strings) == ['"Cheap Shirt";;;;;;;;;;;;;;1'])
g.SHIFT = True
g.Click(shirt_row)
g.SHIFT = False
check("Shift-click a row links the item in chat", len(L(g.INSERTED)) == 1 and "Cheap Shirt" in L(g.INSERTED)[0])
done(g)

# 8. Enchanting window: enchants are craft-only, wands found by name; Beast Training skipped
lua, g = session()
g.OpenCraft(g.ENCHANTING)
profs = g.ADDON_NS.CharData().profs
check("enchanting read", profs["Enchanting"] is not None)
check("enchant has no item -> craft-only", g.Kind(7418) == "craftonly")
e = g.Eval(14293)
check("wand matched to its item by name and compared", e.recipe.item == 11287 and e.kind == "craft")
g.OpenCraft(lua.eval("{ line = { 'Beast Training', 1, 1 }, list = {} }"))
check("Beast Training ignored", profs["Beast Training"] is None)
done(g)

# 9. Windows we shouldn't read, partial reads, item links not loaded yet
lua, g = session(setup="LINKED = true")
g.OpenTS(g.TAILORING)
check("someone else's linked profession isn't stored", g.ADDON_NS.CharData().profs["Tailoring"] is None)
done(g)
lua, g = session()
lua.execute("TAILORING.list[1].expanded = false")
g.OpenTS(g.TAILORING)
check("collapsed category marks the read as partial", g.ADDON_NS.CharData().profs["Tailoring"].partial is True)
g.RunSlash("/cibi")
check("partial read explained in the footer", any("collapsed category" in t for t in visible_texts(g, "collapsed")))
done(g)
lua, g = session(setup="HIDE_LINK = { [2320] = true }")
g.TS = g.TAILORING
g.Fire("TRADE_SKILL_SHOW")
g.Tick(5)
check("recipe with an unloaded ingredient link is skipped, not stored half-read",
      g.ADDON_NS.CharData().profs["Tailoring"].recipes[2385] is None)
g.HIDE_LINK = None
g.FlushTimers()
check("...and picked up on the automatic retry", g.ADDON_NS.CharData().profs["Tailoring"].recipes[2385] is not None)
done(g)

# 10. Unlearned profession, saved data, second character, junk settings
lua, g = session()
g.OpenTS(g.TAILORING)
saved = g.SaveVariables()
check("recipes saved per character", "Weaver-Earthwind" in saved)
lua, g = session(saved=saved)
check("recipes survive a reload", g.ADDON_NS.CharData().profs["Tailoring"].recipes[2385] is not None)
lua.execute("SKILLS = { { 'Professions', true }, { 'Mining', false, 50, 75 } }")
g.RunSlash("/cibi")
check("unlearned profession's tab disappears", g.FindButton("Tailoring 75") is None and g.FindButton("Mining 50") is not None)
done(g)
lua, g = session(saved=saved, player="{ player = { name = 'Alt', realm = 'Earthwind' } }")
check("another character starts empty", next(iter(dict(g.ADDON_NS.CharData().profs)), None) is None)
done(g)
junk = ("CraftItOrBuyItDB = { staleDays = 'x', tab = 5, sortKey = 'nope', minimapAngle = 1/0, vendor = { [5] = -1, x = 3 },"
        " chars = { ['A-B'] = { profs = { Tailoring = { recipes = { [1] = { name = 'x', reagents = {} },"
        " [2] = { name = 'ok', reagents = { { 2589, 2 } }, min = -5 }, [3] = 'junk' } }, Bad = 7 } }, [4] = 'x' },"
        " windowPosition = { 'TOPLEFT' } }")
lua, g = session(saved=junk)
d = g.CraftItOrBuyItDB
check("junk settings repaired", d.staleDays == 2 and d.tab == "All" and d.sort.compare.key == "verdict" and d.minimapAngle == 225
      and d.windowPosition is None and d.vendor[5] is None)
rec = d.chars["A-B"].profs["Tailoring"].recipes
check("junk recipes dropped, good ones kept and clamped", rec[1] is None and rec[3] is None and rec[2].min == 1)
g.RunSlash("/cibi")
done(g)

# 11. No Auctionator; items the client hasn't loaded; combat; slash commands
lua, g = session(setup="Auctionator = nil; AUCTIONATOR_SAVEDVARS = nil")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
check("no Auctionator: footer says so", any("Auctionator isn't loaded" in t for t in visible_texts(g, "Auctionator")))
check("no Auctionator: recipes show as unknown, no crash", g.Kind(2385) == "unknown")
done(g)
lua, g = session(setup="UNLOADED[2568] = true")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
check("item not loaded yet: row still listed under its recipe name", "Brown Linen Vest" in row_names(g))
g.UNLOADED = lua.eval("{}")
g.Fire("GET_ITEM_INFO_RECEIVED", 2568, True)
g.FlushTimers()
done(g)
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.EnterCombat()
g.RunSlash("/cibi")
g.Tick(10)
g.LeaveCombat()
check("window works in combat", window(g).IsShown(window(g)))
g.RunSlash("/cibi list")
check("/cibi list prints the best crafts", any("Brown Linen Vest: craft" in l and "saves 1s 70c" in l for l in chat(g)))
g.RunSlash("/cibi status")
check("/cibi status reports API and professions",
      any("Profession API: classic window yes" in l for l in chat(g)) and any("Tailoring 10 recipes" in l for l in chat(g)))
g.RunSlash("/cibi forget tailoring")
check("/cibi forget removes a profession", g.ADDON_NS.CharData().profs["Tailoring"] is None)
g.RunSlash("/cibi minimap")
check("/cibi minimap hides the button", not g.CraftItOrBuyItMinimapButton.IsShown(g.CraftItOrBuyItMinimapButton))
g.RunSlash("/cibi options")
check("options window opens", g.CraftItOrBuyItOptions.IsShown(g.CraftItOrBuyItOptions))
g.Click(g.FindButton("What I have is free"))
check("options checkbox changes the setting", g.CraftItOrBuyItDB.useOwned is True)
g.Hover(g.CraftItOrBuyItMinimapButton)
done(g)

# 12. Favorites
def row_by_name(g, name):
    return [r for r in L(window(g).rows) if r.entry is not None and strip(r.entry.recipe.name) == name][0]


lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
check("Cheap Shirt (buy wins) is not near the top before starring", row_names(g).index("Cheap Shirt") > 3)
shirt = row_by_name(g, "Cheap Shirt")
check("star starts off", shirt.star.on is False)
g.Click(shirt.star)
check("clicking the star makes it a favorite at the very top", row_names(g)[0] == "Cheap Shirt")
check("its star is on", window(g).rows[1].star.on is True)
check("stored per character", g.ADDON_NS.CharData().favorites["Tailoring/90005"] is True)
g.Click(row_by_name(g, "Mystery Gloves"), "RightButton")
names = row_names(g)
check("right-click also favorites; favorites keep the normal order among themselves",
      names[:2] == ["Cheap Shirt", "Mystery Gloves"])
g.Click(g.FindButton("Item"))
names = row_names(g)
check("favorites stay on top when sorted by name", names[:2] == ["Cheap Shirt", "Mystery Gloves"])
g.Click(g.FindButton("Item v"))
names = row_names(g)
check("...and when the sort is reversed (reversed among themselves)", names[:2] == ["Mystery Gloves", "Cheap Shirt"])
g.Click(g.FindButton("Item ^"))
g.Click(g.FindButton("Verdict"))
g.Click(g.FindButton("Crafting wins only"))
names = row_names(g)
check("favorites ignore Crafting wins only", "Cheap Shirt" in names and "Plain Cap" not in names)
g.Click(g.FindButton("Crafting wins only"))
lua.execute("ADDON_NS.CharData().favorites['Tailoring/90001'] = true")
g.Click(g.FindButton("Refresh"))
check("a favorited craft-only recipe shows even with Show craft-only off", "Soulbound Robe" in row_names(g))
g.Type(window(g).searchBox, "vest")
g.FlushTimers()
check("search still applies to favorites", row_names(g) == ["Brown Linen Vest"])
g.Type(window(g).searchBox, "")
g.FlushTimers()
g.Click(row_by_name(g, "Cheap Shirt"))
d = window(g).detail
check("detail pane star shows the favorite", d.star.on is True)
g.Click(d.star)
check("detail star removes it", g.ADDON_NS.CharData().favorites["Tailoring/90005"] is None
      and row_names(g)[0] != "Cheap Shirt" and d.star.on is False)
g.Hover(g.CraftItOrBuyItMinimapButton)
g.RunSlash("/cibi list")
c = chat(g)
check("/cibi list is by saving, not by favorites or window sort", any("Brown Linen Vest: craft" in l for l in c))
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved)
g.RunSlash("/cibi")
check("favorites survive a reload", row_names(g)[0] in ("Mystery Gloves", "Soulbound Robe")
      and g.ADDON_NS.CharData().favorites["Tailoring/90008"] is True)
done(g)
lua, g = session(saved=saved, player="{ player = { name = 'Alt', realm = 'Earthwind' } }")
check("another character has its own favorites", next(iter(dict(g.ADDON_NS.CharData().favorites)), None) is None)
done(g)
lua, g = session(saved="CraftItOrBuyItDB = { chars = { ['Weaver-Earthwind'] = { profs = {}, favorites = { [1] = true, x = 'yes', ['Tailoring/5'] = true } } } }")
f = g.ADDON_NS.CharData().favorites
check("junk favorites dropped, good ones kept", f[1] is None and f["x"] is None and f["Tailoring/5"] is True)
g.RunSlash("/cibi")
done(g)

# 13. Profit mode
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
vest = g.Eval(2385)
check("profit = AH price after the 5% cut minus craft cost", vest.sellUnit == 190 and vest.profit == 160)
check("profit % of craft cost", vest.profitPct == 533)
g.Click(g.FindButton("Profit"))
names = row_names(g)
check("Profit mode sorts by profit, best first",
      names[:4] == ["Brown Linen Vest", "Copper Buckle Belt", "Bolt of Linen Cloth", "Linen Bandage Pack"])
check("Profit mode never lists things you can't sell", "Soulbound Robe" not in names)
check("Profit mode headers", g.FindButton("Profit (each) v") is not None and g.FindButton("Sells for") is not None)
check("profit column text", "+1s 60c" in strip(window(g).rows[1].verdict._text))
g.Click(g.FindButton("Profitable only"))
names = row_names(g)
check("Profitable only hides losses and unknowns", "Cheap Shirt" not in names and "Plain Cap" not in names
      and "Rare Cloak" not in names and len(names) == 4)
check("Show craft-only can't be used in Profit mode", g.FindButton("Show craft-only") is None)
g.Click(g.FindButton("Sells for"))
check("sort by sale price", row_names(g)[0] == "Brown Linen Vest" and g.CraftItOrBuyItDB.sort.profit.key == "sell")
g.Click(row_by_name(g, "Brown Linen Vest"))
check("detail pane shows the sale line", any("Sells for" in t for t in visible_texts(g, "Sells for")))
g.RunSlash("/cibi profit")
check("/cibi profit prints the most profitable", any("Brown Linen Vest: craft" in l and "profit 1s 60c" in l for l in chat(g)))
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved)
g.RunSlash("/cibi")
check("the mode is remembered", g.CraftItOrBuyItDB.mode == "profit" and g.FindButton("Profitable only") is not None)
done(g)

# 14. Leveling mode
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
g.Click(g.FindButton("Leveling"))
names = row_names(g)
check("Leveling skips grey recipes", "Bolt of Linen Cloth" not in names)
check("Leveling sorts by cost per point (soulbound items still level)",
      names[:7] == ["Rare Cloak", "Soulbound Robe", "Cheap Shirt", "Linen Bandage Pack", "Plain Cap", "Copper Buckle Belt", "Brown Linen Vest"])
check("green costs 4x per point", g.Eval(2385).perPoint == 120)
check("Hide grey can't be used in Leveling", g.FindButton("Hide grey") is None)
check("Leveling headers", g.FindButton("Per point v") is not None and g.FindButton("Skill-up") is not None)
check("rows show the chance", "25%" in strip(row_by_name(g, "Brown Linen Vest").buy._text))
g.Click(g.FindButton("Skip green"))
check("Skip green hides green recipes", "Brown Linen Vest" not in row_names(g))
g.RunSlash("/cibi level")
check("/cibi level prints the cheapest points", any("Rare Cloak (Tailoring)" in l and "per point" in l for l in chat(g)))
done(g)

# 15. Cooldowns and "enough for"
lua, g = session(setup="OWN[2589] = { 12, 0 }", after="Visit({ { 2320, 10, 1, -1 } })")
lua.execute("TAILORING.list[8].cd = 3600")  # Rare Cloak
g.OpenTS(g.TAILORING)
r = g.ADDON_NS.CharData().profs["Tailoring"].recipes[90006]
check("cooldown recorded", r.cd is True and r.cdUntil is not None)
cloak = g.Eval(90006)
check("cooldown left worked out", cloak.cdLeft is not None and 3500 < cloak.cdLeft <= 3600)
check("can-make count from your bags", g.Eval(90010).canMake == 2 and cloak.canMake == 12)
g.RunSlash("/cibi")
g.Click(row_by_name(g, "Rare Cloak"))
check("detail shows the cooldown and the count",
      any("On cooldown" in t and "enough for 12" in t for t in visible_texts(g, "On cooldown")))
lua.execute("NOW = NOW + 4000")
check("cooldown gone after it runs out", g.Eval(90006).cdLeft is None)
lua.execute("TAILORING.list[8].cd = nil")
g.OpenTS(g.TAILORING)
check("cooldown flag kept when a later read doesn't see it", g.ADDON_NS.CharData().profs["Tailoring"].recipes[90006].cd is True)
done(g)

# 16. Item tooltip line
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
check("tooltip hook installed", g.ADDON_NS.hookMode in ("OnTooltipSetItem", "TooltipDataProcessor"))
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2568)
tip = strip(g.TipText())
check("tooltip line: craft cost, buy price, verdict", "Craft" in tip and "buy" in tip and "+1s 70c" in tip)
lua.execute("TIPLINES = {}")
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2589)
check("no line for things nobody can craft", strip(g.TipText()) == "")
g.EnterCombat()
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2568)
check("no line in combat by default", strip(g.TipText()) == "")
g.CraftItOrBuyItDB.tooltipInCombat = True
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2568)
check("...unless asked for", "Craft" in strip(g.TipText()))
g.LeaveCombat()
lua.execute("TIPLINES = {}")
g.CraftItOrBuyItDB.tooltip = False
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2568)
check("tooltip option off: no line", strip(g.TipText()) == "")
g.CraftItOrBuyItDB.tooltip = True
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved, player="{ player = { name = 'Alt', realm = 'Earthwind' } }")
g.ADDON_NS.AddTooltipLine(g.GameTooltip, 2568)
check("an alt's recipe shows on the tooltip with its name", "(Weaver)" in strip(g.TipText()))
done(g)

# 17. The button on the profession window
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
lua.execute("SEL = 3")  # Brown Linen Vest
g.OpenTS(g.TAILORING)
b = g.FindButton("Craft or Buy?")
check("Craft or Buy? button on the profession window", b is not None)
lua.execute("TIPLINES = {}")
g.Hover(b)
check("its tooltip gives the selected recipe's verdict", "Craft it" in strip(g.TipText()))
g.Click(b)
w = window(g)
check("it opens the window on that recipe", w.IsShown(w) and g.CraftItOrBuyItDB.tab == "Tailoring"
      and w.selected == "Tailoring/2385" and strip(w.detail.title._text) == "Brown Linen Vest")
g.Click(g.FindButton("Crafting wins only"))
lua.execute("SEL = 7")  # Cheap Shirt: buying wins, so the filter hides it
g.Click(b)
check("a recipe hidden by filters is still shown when opened from the button",
      "Cheap Shirt" in row_names(g) and strip(w.detail.title._text) == "Cheap Shirt")
g.CraftItOrBuyItDB.profButton = False
g.ADDON_NS.UpdateProfessionButtons()
check("button can be turned off", g.FindButton("Craft or Buy?") is None)
lua.execute("""TS = nil
C_TradeSkillUI = { GetBaseProfessionInfo = function() return { professionName = "Tailoring" } end }
ProfessionsFrame = { CraftingPage = { SchematicForm = { currentRecipeInfo = { recipeID = 2385 } } } }""")
prof, key = g.ADDON_NS.SelectedInWindow("trade")
check("newer profession window: selected recipe found", prof == "Tailoring" and key == 2385)
done(g)

# 18. Basket
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi basket")
check("/cibi basket when empty says so", any("basket is empty" in l for l in chat(g)))
g.RunSlash("/cibi")
w = window(g)
g.Click(row_by_name(g, "Brown Linen Vest"))
g.Click(g.FindButton("+"))
g.Click(g.FindButton("+"))
g.Click(g.FindButton("Add to basket"))
g.Click(g.FindButton("Add to basket"))
check("adding the same recipe again adds to its amount", len(L(g.CraftItOrBuyItDB.basket)) == 1
      and g.CraftItOrBuyItDB.basket[1].amount == 6)
g.Click(row_by_name(g, "Cheap Shirt"))
g.Click(g.FindButton("Add to basket"))
check("basket button counts recipes", g.FindButton("Basket (2)") is not None)
g.Click(g.FindButton("Basket (2)"))
check("basket panel lists them", w.basketPanel.IsShown(w.basketPanel)
      and strip(w.basketPanel.rows[1].text._text).startswith("6x Brown Linen Vest"))
g.Click(w.basketPanel.shop)
sl = [str(x) for x in L(g.SHOPPING.strings)] if g.SHOPPING else []
check("one shopping list for the whole basket", any('"Linen Cloth"' in x and x.endswith(";12") for x in sl)
      and any('"Cheap Shirt"' in x and x.endswith(";1") for x in sl)
      and any('"Coarse Thread"' in x and x.endswith(";6") for x in sl) and len(sl) == 3)
check("vendor items for the basket named in chat", any("Cheaper from a vendor: 6 Coarse Thread" in l for l in chat(g)))
g.Click(w.basketPanel.rows[1].remove)
check("x removes one", len(L(g.CraftItOrBuyItDB.basket)) == 1 and g.FindButton("Basket (1)") is not None)
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved)
check("basket survives a reload", len(L(g.CraftItOrBuyItDB.basket)) == 1)
g.RunSlash("/cibi")
g.Click(g.FindButton("Basket (1)"))
g.Click(g.FindButton("Clear"))
check("Clear empties it", len(L(g.CraftItOrBuyItDB.basket)) == 0 and g.FindButton("Basket") is not None)
done(g)

# 19. Alts
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved, player="{ player = { name = 'Alt', realm = 'Earthwind' } }")
g.RunSlash("/cibi")
w = window(g)
check("character button names you", g.FindButton("Character: Alt") is not None)
g.Click(g.FindButton("Character: Alt"))
btn = [b for b in L(w.charMenu.buttons) if b.who == "Weaver-Earthwind"]
check("the picker lists the other character", len(btn) == 1)
g.Click(btn[0])
check("viewing the alt shows its recipes", g.ADDON_NS.viewKey == "Weaver-Earthwind" and "Brown Linen Vest" in row_names(g)
      and g.FindButton("Viewing: Weaver") is not None)
check("can-make counts only for yourself", g.ADDON_NS.EntryFor("Weaver-Earthwind", "Tailoring", 2385).canMake is None)
g.Click(g.FindButton("Tailoring 75"))
check("an alt's profession tab", g.CraftItOrBuyItDB.tab == "Tailoring" and len(row_names(g)) > 0)
g.Click(g.FindButton("Viewing: Weaver"))
me = [b for b in L(w.charMenu.buttons) if b.who == "Alt-Earthwind"]
g.Click(me[0])
check("back to yourself", g.ADDON_NS.viewKey is None and g.FindButton("Character: Alt") is not None)
g.OpenTS(g.TAILORING)
g.Click(row_by_name(g, "Brown Linen Vest"))
check("'Also made by' names the other character", any("Also made by: Weaver" in t for t in visible_texts(g, "Also made by")))
g.RunSlash("/cibi status")
check("/cibi status counts other characters", any("Other characters with recipes: 1" in l for l in chat(g)))
done(g)

# 20. Shared favorites, Favorites only
lua, g = session(after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
g.Click(row_by_name(g, "Cheap Shirt"), "RightButton")
g.Click(g.FindButton("Favorites only"))
check("Favorites only", row_names(g) == ["Cheap Shirt"])
g.Click(g.FindButton("Favorites only"))
g.RunSlash("/cibi options")
g.Click(g.FindButton("Same favorites on every character"))
check("shared favorites start from this character's", g.CraftItOrBuyItDB.sharedFavorites is True
      and g.CraftItOrBuyItDB.favorites["Tailoring/90005"] is True)
saved = g.SaveVariables()
done(g)
lua, g = session(saved=saved, player="{ player = { name = 'Alt', realm = 'Earthwind' } }")
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi")
check("another character sees the shared favorites", row_names(g)[0] == "Cheap Shirt")
done(g)

# 21. TSM fallback, rows and scale, junk new settings
lua, g = session(setup="Auctionator = nil; AUCTIONATOR_SAVEDVARS = nil; TSM_API = { GetCustomPriceValue = "
                       "function(s, item) return PRICES[tonumber(item:match('i:(%d+)'))] end }",
                 after="Visit({ { 2320, 10, 1, -1 } })")
g.OpenTS(g.TAILORING)
check("TSM prices when Auctionator is missing", g.ADDON_NS.PriceSourceName() == "TSM" and g.Kind(2385) == "craft")
g.RunSlash("/cibi")
check("footer names TSM", any("Prices: TSM" in t for t in visible_texts(g, "Prices")))
w = window(g)
check("default 16 rows", w.numRows == 16 and w.GetHeight(w) == 190 + 16 * 22)
g.CraftItOrBuyItDB.rows = 24
g.Click(g.FindButton("Refresh"))
check("more rows makes the window taller", w.numRows == 24 and len(L(w.rows)) >= 24 and w.GetHeight(w) == 190 + 24 * 22)
g.RunSlash("/cibi options")
done(g)
lua, g = session(saved="CraftItOrBuyItDB = { rows = 99, scale = 5, mode = 'nope', sort = { profit = { key = 'zzz' } }, "
                       "basket = { { who = 1 }, 'x' }, sharedFavorites = 'y' }")
d = g.CraftItOrBuyItDB
check("junk new settings repaired", 12 <= d.rows <= 30 and 0.7 <= d.scale <= 1.3 and d.mode == "compare"
      and d.sort.profit.key == "profit" and len(L(d.basket)) == 0 and d.sharedFavorites is False)
g.RunSlash("/cibi")
g.Click(g.FindButton("Profit"))
g.Click(g.FindButton("Leveling"))
done(g)

# 22. Any crafter: recipes for professions nobody on the account has. Real recipe IDs from
# Recipes.lua; the fake client describes a few of them, as the real one does for any recipe.
ANY = """
for id, n in pairs({ [2454] = "Elixir of Lion's Strength", [2449] = "Earthroot", [765] = "Silverleaf", [3371] = "Empty Vial",
    [2862] = "Rough Sharpening Stone", [2835] = "Rough Stone", [2851] = "Copper Chain Belt", [4365] = "Coarse Dynamite" }) do
    ITEMDB[id] = { n, 1, 0 }
end
PRICES[2454] = 500; PRICES[2449] = 20; PRICES[765] = 10; PRICES[2851] = 100
PRICES[2862] = 12; PRICES[2835] = 10; PRICES[4365] = 40
VENDOR_AN[3371] = 4
SCHEM = {
    [2329] = { "Elixir of Lion's Strength", 2454, { { 2449, 1 }, { 765, 1 }, { 3371, 1 } } },
    [2660] = { "Rough Sharpening Stone", 2862, { { 2835, 1 } } },
    [2661] = { "Copper Chain Belt", 2851, { { 2840, 6 } } },
    [2657] = { "Smelt Copper", 2840, { { 2770, 1 } } },
    [7418] = { "Enchant Bracer - Minor Health", nil, { { 10940, 1 } } },
    [2963] = { "Bolt of Linen Cloth", 2996, { { 2589, 2 } } },
}
C_TradeSkillUI = { GetRecipeSchematic = function(id)
    local s = SCHEM[id]
    if not s then return nil end
    local slots = {}
    for i, g in ipairs(s[3]) do slots[i] = { quantityRequired = g[2], reagentType = 1, reagents = { { itemID = g[1] } } } end
    return { name = s[1], outputItemID = s[2], quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots }
end }
"""
lua, g = session(setup=ANY)
ns = g.ADDON_NS
check("recipe list covers the nine crafting professions", 1900 < ns.CatalogCount() < 2200
      and len(list(ns.CatalogData().profs.keys())) == 9)
g.RunSlash("/cibi")
w = window(g)
g.Click(g.FindButton("+ Any crafter"))
check("a tab for every profession, no All tab", all(g.FindButton(n) is not None for n in
      ["Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Leatherworking", "Mining", "Tailoring"])
      and g.FindButton("All") is None and g.FindButton("+ Any crafter") is None)
tabs = [b for b in L(w.tabs) if b.IsShown(b)]
check("the tabs fit in the window", sum(b.GetWidth(b) + 6 for b in tabs) + 12 <= w.GetWidth(w))
g.FlushTimers()
check("starts on Alchemy and lists what the client describes", g.CraftItOrBuyItDB.tab == "Alchemy"
      and row_names(g) == ["Elixir of Lion's Strength"])
e = ns.EntryFor(ns.ANY, "Alchemy", 2329)
check("elixir you can't make: 34c of materials vs 5s -> craft", e.kind == "craft" and e.craftUnit == 34 and e.savings == 466)
g.Click(row_by_name(g, "Elixir of Lion's Strength"))
check("details name the skill the crafter needs", any("For a crafter with Alchemy 15" in t for t in visible_texts(g, "For a crafter")))
check("no skill-up line for someone else's recipe", "Skill%-up" not in w.detail.summary._text and "Skill-up" not in w.detail.summary._text)
g.Click(w.detail.shop)
sl = [str(x) for x in L(g.SHOPPING.strings)] if g.SHOPPING else []
check("shopping list of materials to send", len(sl) == 3 and any("Earthroot" in x for x in sl))
g.Click(g.FindButton("Add to basket"))
g.Click(row_by_name(g, "Elixir of Lion's Strength"), "RightButton")
g.Click(g.FindButton("Leveling"))
check("leveling explains it's for your own recipes", any("Leveling is for your own" in t for t in visible_texts(g, "Leveling is")))
g.Click(g.FindButton("Profit"))
check("profit works for any crafter", row_names(g) == ["Elixir of Lion's Strength"])
g.Click(g.FindButton("Craft vs Buy"))
e = ns.EntryFor(ns.ANY, "Blacksmithing", 2661)
check("ingredients another stranger could make are priced to buy (6 bars, 30c)", e.craftUnit == 180 and e.kind == "buy")
check("a recipe the client can't describe yet is left out", ns.CatalogRecipe("Engineering", 3931) is None)
lua.execute("SCHEM[3931] = { 'Coarse Dynamite', 4365, { { 2835, 2 } } }")
check("a recipe the client describes later is picked up", ns.CatalogRecipe("Engineering", 3931).item == 4365)
g.Click(g.FindButton("Enchanting"))
check("enchants hidden until Show craft-only", row_names(g) == [])
g.Click(g.FindButton("Show craft-only"))
check("...then show their material cost", row_names(g) == ["Enchant Bracer - Minor Health"])
g.Click(g.FindButton("Show craft-only"))
g.OpenTS(g.SMELTING)
e = ns.EntryFor(ns.ANY, "Blacksmithing", 2661)
check("...but at your own crafting cost when you can make them (6 ore, 10c)", e.craftUnit == 60 and e.kind == "craft")
g.Click(g.FindButton("Viewing: Any crafter"))
g.Click([b for b in L(w.charMenu.buttons) if b.who == "Weaver-Earthwind"][0])
check("back to your own recipes", g.FindButton("Character: Weaver") is not None and "Copper Bar" not in row_names(g)
      and "Smelt Copper" in row_names(g))
g.RunSlash("/cibi any black")
check("/cibi any <profession> opens on it", g.CraftItOrBuyItDB.tab == "Blacksmithing" and ns.viewKey == "*"
      and "Rough Sharpening Stone" in row_names(g))
g.RunSlash("/cibi any zzz")
check("an unknown profession says so", any("no crafting profession starts with" in l for l in chat(g)))
g.RunSlash("/cibi status")
check("status says whether ingredients are readable", any("ingredients readable: yes" in l for l in chat(g)))
lua.execute("TIPLINES = {}")
ns.AddTooltipLine(g.GameTooltip, 2454)
check("tooltip on an item only others can craft names the profession", "(Alchemy)" in strip(g.TipText())
      and "Craft 34c" in strip(g.TipText()))
g.CraftItOrBuyItDB.tooltipAny = False
lua.execute("TIPLINES = {}; ADDON_NS.dataVersion = ADDON_NS.dataVersion + 1")
ns.AddTooltipLine(g.GameTooltip, 2454)
check("...and can be turned off", strip(g.TipText()) == "")
saved = g.SaveVariables()
check("the list isn't written to saved data", g.CraftItOrBuyItDB.chars["*"] is None)
done(g)
lua, g = session(saved=saved, setup=ANY)
ns = g.ADDON_NS
check("basket and favorites for any crafter survive a reload", len(L(ns.BasketEntries())) == 1
      and ns.EntryFor(ns.ANY, "Alchemy", 2329).fav is True)
done(g)
lua, g = session(saved=saved)  # a client that can't describe recipes
g.RunSlash("/cibi any alchemy")
g.FlushTimers()
check("unreadable ingredients: says so, and keeps the basket", len(L(g.ADDON_NS.BasketEntries())) == 0
      and len(L(g.CraftItOrBuyItDB.basket)) == 1 and any("hasn't given the ingredients" in t for t in visible_texts(g, "hasn't given")))
done(g)
lua, g = session()
g.OpenTS(g.TAILORING)
g.RunSlash("/cibi any tailoring")
r = g.ADDON_NS.CatalogRecipe("Tailoring", 2385)
check("recipes your characters know fill in, without their color", "Brown Linen Vest" in row_names(g) and r.diff is None)
check("detail says who makes it", [x.who for x in L(g.ADDON_NS.OtherCrafters(g.ADDON_NS.EntryFor("*", "Tailoring", 2385), "*"))] == ["Weaver-Earthwind"])
done(g)
lua, g = session(setup=ANY + "SCHEM[2329][3][1][1] = 99002; OWN[99002] = { 5 }")
e = g.ADDON_NS.EntryFor("*", "Alchemy", 2329)
check("your soulbound ingredient can't be sent to a crafter", e.kind == "blocked")
n = lua.eval("(function() local n = 0; C_Item.RequestLoadItemDataByID = function(id) if id == 424242 then n = n + 1 end end; "
             "for i = 1, 20 do ADDON_NS.GetInfo(424242) end; return n end)()")
check("an item the server doesn't have isn't asked for forever", n == 5)
done(g)

print()
if all_errors:
    print(f"{len(all_errors)} Lua error(s):")
    for err in dict.fromkeys(all_errors):
        print("  " + str(err))
print(f"{len(failures)} failed" if failures else "All checks passed.")
sys.exit(1 if failures or all_errors else 0)
