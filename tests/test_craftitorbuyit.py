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
lua, g = session(setup="OWN[2589] = { 2 }", after="Visit({ { 2320, 10, 1, -1 } })")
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
check("shopping list breaks the bolt into linen, minus the 2 you have (3 vests -> 6 linen - 2)",
      s is not None and s.name == "Craft It or Buy It" and strings == ['"Linen Cloth";;;;;;;;;;;;;;4'])
check("vendor thread named in chat, not put on the AH list",
      any("From a vendor: 3 Coarse Thread" in l for l in chat(g)))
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
check("junk settings repaired", d.staleDays == 2 and d.tab == "All" and d.sortKey == "verdict" and d.minimapAngle == 225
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

print()
if all_errors:
    print(f"{len(all_errors)} Lua error(s):")
    for err in dict.fromkeys(all_errors):
        print("  " + str(err))
print(f"{len(failures)} failed" if failures else "All checks passed.")
sys.exit(1 if failures or all_errors else 0)
