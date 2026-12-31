local ADDON_NAME, ns = ...

-- Slash commands and events: what starts everything and keeps it current.

local db = ns.db
local C_DIM, C_GOOD, C_WARN, C_BAD = ns.C_DIM, ns.C_GOOD, ns.C_WARN, ns.C_BAD
local Print, Safe, Money = ns.Print, ns.Safe, ns.Money

local initialized = false

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
local function Mark(v)
    if v == true then return C_GOOD .. "yes|r" end
    if v == false then return C_BAD .. "no|r" end
    return C_DIM .. tostring(v) .. "|r"
end

local SAMPLE_ITEMS = { { 2589, "Linen Cloth" }, { 2840, "Copper Bar" } }

local function PrintStatus()
    local build = GetBuildInfo and select(1, GetBuildInfo()) or "?"
    Print("status (client " .. tostring(build) .. ", addon " .. tostring(ns.GetVersion() or "?") .. ")")
    local api = ns.AuctionatorAPI()
    ns.Fact("auctionator", api ~= nil)
    print("  Auctionator API: " .. Mark(api ~= nil) ..
        (api and ("   shopping lists: " .. Mark(type(api.CreateShoppingList) == "function") ..
        "   vendor prices: " .. Mark(type(api.GetVendorPriceByItemID) == "function")) or ""))
    local tsm = rawget(_G, "TSM_API")
    print("  TradeSkillMaster: " .. Mark(type(tsm) == "table" and type(tsm.GetCustomPriceValue) == "function") ..
        "   prices from: " .. Mark(ns.PriceSourceName() or "nothing"))
    for _, s in ipairs(SAMPLE_ITEMS) do
        local p, a = ns.AHPrice(s[1]), ns.AHAge(s[1])
        print("  " .. s[2] .. ": " .. (p and (Money(p) .. "   age: " .. (a and (a .. " d") or "?")) or "no price"))
        ns.Fact("price" .. s[1], p and (tostring(p) .. " age " .. tostring(a)) or "none")
    end
    local age = ns.LastScanAge()
    print("  Last full scan: " .. (age and ns.Ago(age) or (C_DIM .. "not recorded|r")))
    local hasLegacy = type(rawget(_G, "GetNumTradeSkills")) == "function"
    local hasCraft = type(rawget(_G, "GetNumCrafts")) == "function"
    local T = rawget(_G, "C_TradeSkillUI")
    local hasModern = type(T) == "table" and type(T.GetRecipeSchematic) == "function"
    print("  Profession API: classic window " .. Mark(hasLegacy) .. "   enchanting window " .. Mark(hasCraft) ..
        "   newer API " .. Mark(hasModern) .. "   last read with: " .. Mark(db.facts.lastScanMode or "nothing yet"))
    ns.Fact("api", (hasLegacy and "L" or "-") .. (hasCraft and "C" or "-") .. (hasModern and "M" or "-"))
    ns.DetectProfessions()
    local names = {}
    for _, t in ipairs(ns.ProfessionTabs(ns.PlayerKey())) do
        local p = ns.CharData().profs[t.name]
        local n = 0
        if p then for _ in pairs(p.recipes) do n = n + 1 end end
        names[#names + 1] = t.name .. " " .. (p and (n .. " recipes") or (C_WARN .. "not read|r"))
    end
    print("  Professions: " .. (#names > 0 and table.concat(names, ", ") or "none found"))
    ns.Fact("professions", (table.concat(names, ", "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
    local works = ns.CatalogWorks()
    ns.Fact("anyCrafter", works)
    print("  Any crafter: " .. ns.CatalogCount() .. " recipes listed   ingredients readable: " .. Mark(works))
    local others = #ns.CharacterList() - 1
    if others > 0 then print("  Other characters with recipes: " .. others) end
    local v = 0
    for _ in pairs(db.vendor) do v = v + 1 end
    print("  Vendor prices recorded: " .. v .. "   tooltip hook: " .. Mark(ns.hookMode))
end

local TOP_HEADERS = {
    craft = "cheapest to craft right now:",
    profit = "most profit when sold right now (after the 5% cut):",
    level = "cheapest skill points right now:",
}
local TOP_EMPTY = {
    craft = "nothing is cheaper to craft than to buy right now (or no recipes read yet: open a profession window).",
    profit = "nothing sells for more than it costs to craft right now (or no recipes read yet).",
    level = "no recipes that still give skill points have a full price (colors update when you open the profession window).",
}

local function PrintTop(measure)
    local top = ns.Top(measure, 10, 0)
    if #top == 0 then
        Print(TOP_EMPTY[measure])
        return
    end
    Print(TOP_HEADERS[measure])
    for _, e in ipairs(top) do
        local name = ns.DisplayName(e)
        if measure == "craft" then
            print("  " .. name .. ": craft " .. Money(e.craftUnit) .. ", buy " .. Money(e.buyUnit) ..
                "  " .. C_GOOD .. "saves " .. Money(e.savings) .. "|r")
        elseif measure == "profit" then
            print("  " .. name .. ": craft " .. Money(e.craftUnit) .. ", sells for " .. Money(e.sellUnit) ..
                "  " .. C_GOOD .. "profit " .. Money(e.profit) .. "|r")
        else
            print("  " .. e.recipe.name .. " (" .. e.prof .. "): " .. ns.ChanceText(e) .. ", " ..
                Money(e.total) .. " a craft  " .. C_GOOD .. Money(e.perPoint) .. " per point|r")
        end
    end
end

local function Forget(arg)
    local profs = ns.CharData().profs
    if arg == "all" then
        for k in pairs(profs) do profs[k] = nil end
        ns.dataVersion = ns.dataVersion + 1
        Print("forgot every profession on this character. Open each profession window to read them again.")
        ns.RefreshWindow()
        return
    end
    for name in pairs(profs) do
        if arg ~= "" and name:lower() == arg then
            profs[name] = nil
            ns.dataVersion = ns.dataVersion + 1
            Print("forgot " .. name .. ". Open its window to read it again.")
            ns.RefreshWindow()
            return
        end
    end
    Print("type /cibi forget <profession> or /cibi forget all.")
end

local function PrintHelp()
    Print("commands:")
    print("  /cibi - open or close the window")
    print("  /cibi options - open the options window")
    print("  /cibi list - the recipes most worth crafting instead of buying")
    print("  /cibi profit - the recipes that make the most when sold")
    print("  /cibi level - the cheapest skill points")
    print("  /cibi basket - make the shopping list for everything in the basket")
    print("  /cibi any [profession] - recipes for professions you don't have (would a guildie make it for less?)")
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
        ns.ToggleWindow()
    elseif cmd == "options" or cmd == "config" or cmd == "settings" then
        ns.OpenOptions()
    elseif cmd == "list" then
        PrintTop("craft")
    elseif cmd == "profit" then
        PrintTop("profit")
    elseif cmd == "level" or cmd == "leveling" then
        PrintTop("level")
    elseif cmd == "basket" then
        ns.ShopBasket()
    elseif cmd == "any" or cmd == "guildie" then
        ns.OpenAnyCrafter(arg)
    elseif cmd == "status" then
        PrintStatus()
    elseif cmd == "forget" then
        Forget(arg)
    elseif cmd == "minimap" then
        db.showMinimap = not db.showMinimap
        ns.UpdateMinimapButton()
        ns.RefreshOptions()
        Print(db.showMinimap and "minimap button shown." or "minimap button hidden. Type /cibi minimap to bring it back.")
    elseif cmd == "reset" then
        ns.ResetPositions()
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
    if refreshPending or not ns.WindowShown() then return end
    refreshPending = true
    C_Timer.After(delay or 0.3, function()
        refreshPending = false
        ns.RefreshWindow()
    end)
end
ns.QueueWindowRefresh = QueueWindowRefresh

local function Initialize()
    ns.LoadSaved()
    ns.DetectProfessions()
    for _, e in ipairs({ "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
        "CRAFT_SHOW", "CRAFT_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "GET_ITEM_INFO_RECEIVED",
        "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_CLOSED", "PLAYER_ENTERING_WORLD" }) do
        TryRegister(e)
    end
    Safe(ns.HookTooltips)
    Safe(ns.RegisterSettingsPage)
    Safe(ns.CreateMinimapButton)
    Safe(ns.UpdateMinimapButton)
    initialized = true
end

local merchantPending = false
local handlers = {
    SKILL_LINES_CHANGED = function() ns.DetectProfessions(); QueueWindowRefresh(0.5) end,
    TRADE_SKILL_SHOW = function()
        ns.QueueScan("trade", 0.3)
        ns.AttachProfessionButton("trade")
    end,
    TRADE_SKILL_UPDATE = function() ns.QueueScan("trade", 0.6) end,
    TRADE_SKILL_LIST_UPDATE = function() ns.QueueScan("trade", 0.6) end,
    CRAFT_SHOW = function()
        ns.QueueScan("craft", 0.3)
        ns.AttachProfessionButton("craft")
    end,
    CRAFT_UPDATE = function() ns.QueueScan("craft", 0.6) end,
    MERCHANT_SHOW = function()
        if merchantPending then return end
        merchantPending = true
        C_Timer.After(0.5, function()
            merchantPending = false
            local ok, n = pcall(ns.RecordVendorPrices)
            if ok and n and n > 0 then QueueWindowRefresh() end
        end)
    end,
    GET_ITEM_INFO_RECEIVED = function(id, success)
        if success == false then ns.ItemMissing(id) return end
        if ns.waitingForItems then QueueWindowRefresh(0.5) end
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
