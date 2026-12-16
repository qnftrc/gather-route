local addonName, HR = ...

local GRACE = 8       -- seconds after the end of a gathering during which loot still counts
local GATHER_MAX = 30 -- safety: a gathering window never stays open longer than this
local LINE_H = 13
local VISIBLE = 18
local NAME_W = 135
local RATE_W = 108
local VALUE_W = 100
local ROW_W = NAME_W + VALUE_W + RATE_W
local TOP = 62
local LOOT_GRACE = 2 -- seconds after a creature loot window closes during which its messages still count
local GATHER_COLOR, KILL_COLOR = "|cffd9a066", "|cff7fcf7f"
local HERB_COLOR, ORE_COLOR = "|cffbf8cff", "|cffbfbfbf"

local ITEMS = {
    [2447] = "Peacebloom", [765] = "Silverleaf", [2449] = "Earthroot", [785] = "Mageroyal",
    [2450] = "Briarthorn", [3820] = "Stranglekelp", [2453] = "Bruiseweed", [3355] = "Wild Steelbloom",
    [3369] = "Grave Moss", [3356] = "Kingsblood", [3357] = "Liferoot", [3818] = "Fadeleaf",
    [3821] = "Goldthorn", [3358] = "Khadgar's Whisker", [3819] = "Wintersbite", [4625] = "Firebloom",
    [8831] = "Purple Lotus", [8836] = "Arthas' Tears", [8838] = "Sungrass", [8839] = "Blindweed",
    [8845] = "Ghost Mushroom", [8846] = "Gromsblood", [13464] = "Golden Sansam", [13463] = "Dreamfoil",
    [13465] = "Mountain Silversage", [13466] = "Plaguebloom", [13467] = "Icecap", [13468] = "Black Lotus",
    [2770] = "Copper Ore", [2771] = "Tin Ore", [2772] = "Iron Ore", [2775] = "Silver Ore",
    [2776] = "Gold Ore", [3858] = "Mithril Ore", [7911] = "Truesilver Ore", [10620] = "Thorium Ore",
    [11370] = "Dark Iron Ore", [3340] = "Incendicite Ore", [4278] = "Lesser Bloodstone Ore",
    [248821] = "Demonsage", [248823] = "Marefoil", [274979] = "Hyjal Silphium", [248815] = "Heavy Thorium Ore",
    [248822] = "Death Lotus",
}

local NODE_ITEM = {
    ["Copper Vein"] = 2770, ["Tin Vein"] = 2771, ["Iron Deposit"] = 2772, ["Silver Vein"] = 2775,
    ["Gold Vein"] = 2776, ["Mithril Deposit"] = 3858, ["Truesilver Deposit"] = 7911,
    ["Thorium Vein"] = 10620, ["Small Thorium Vein"] = 10620, ["Rich Thorium Vein"] = 10620, ["Dark Iron Deposit"] = 11370,
    ["Incendicite Mineral Vein"] = 3340, ["Lesser Bloodstone Deposit"] = 4278,
    ["Heavy Thorium Vein"] = 248815,
}
local OOZE = "Ooze Covered "

local CALLER = "HerbRoute"
local s          -- current statistics, nil before the first route
local gather     -- window of the gathering in progress: {open = bool, closeAt = time, snap = {id = count}}
local lootWin    -- window of the creature loot in progress: {open = bool, creature = bool, closeAt = time}
local ticking
local win
local viewing  -- saved session shown read-only in the window

local function settings()
    HR.db.statsWindow = HR.db.statsWindow or {}
    return HR.db.statsWindow
end

local function countLoot()
    return settings().countLoot ~= false
end

local function newSession(stoppedAt)
    return {startedAt = GetTime(), items = {}, gathers = 0, stoppedAt = stoppedAt,
        loot = {items = {}, copper = 0}, kills = 0, guids = {}}
end

local function isSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function itemInfo(id)
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not fn then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(fn, id)
    if not ok then return nil end
    if type(a) == "table" then return a.itemName or a.name, a.sellPrice or a.vendorPrice end
    return a, k
end

local function learned()
    HR.db.itemIds = HR.db.itemIds or {}
    return HR.db.itemIds
end

-- Names of the database (herbs and ore nodes) -> item ID; false when the ID is not known yet.
function HR.NodeItems()
    local out = {}
    local byName = {}
    for id, name in pairs(ITEMS) do byName[name] = id end
    for _, region in pairs(HerbRoute_Data or {}) do
        for herb in pairs(region) do out[herb] = byName[herb] or learned()[herb] or false end
    end
    for _, region in pairs(HerbRoute_OreData or {}) do
        for node in pairs(region) do
            local base = node:gsub("^" .. OOZE, "")
            out[node] = NODE_ITEM[base] or false
        end
    end
    return out
end

local function allItems()
    local all = {}
    for id, name in pairs(HR.db and HR.db.seen or {}) do all[id] = name end
    for id, name in pairs(ITEMS) do all[id] = name end
    for name, id in pairs(learned()) do all[id] = name end
    for name, id in pairs(HR.NodeItems()) do
        if id then all[id] = all[id] or name end
        if id == false then
            local _, link = (C_Item and C_Item.GetItemInfo or GetItemInfo or function() end)(name)
            local got = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)"))
            if got then learned()[name] = got; all[got] = name end
        end
    end
    return all
end

function HR.ItemName(id)
    return (itemInfo(id))
end

-- Nodes of `available` whose ore has the given normalized name (client language or English).
function HR.OreNodesNamed(available, w)
    local items, out = HR.NodeItems(), {}
    for _, node in ipairs(available) do
        local id = items[node]
        if id then
            local names = {ITEMS[id], HR.ItemName(id)}
            for _, nm in ipairs(names) do
                if nm and HR.normalize(nm) == w then out[#out + 1] = node break end
            end
        end
    end
    return out
end

local function auctionator()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetAuctionPriceByItemID then return api end
end

function HR:PriceMemory()
    self.db.prices = self.db.prices or {}
    return self.db.prices
end

local function readPrice(api, id)
    local ok, c = pcall(api.GetAuctionPriceByItemID, CALLER, id)
    if ok and type(c) == "number" and c > 0 then
        local mem = HR:PriceMemory()
        local old = mem[id]
        if not old or old.c ~= c then mem[id] = {c = c, at = time()} end
        return true
    end
end

-- Reads the Auctionator price of every herb and ore and keeps it. Returns the number read.
function HR:RefreshPrices()
    local api = auctionator()
    if not api then return 0 end
    local n = 0
    for id in pairs(allItems()) do
        if readPrice(api, id) then n = n + 1 end
    end
    return n
end

-- copper, "ah" | "vendor" | nil
function HR.ItemPrice(id)
    local m = HR.db and HR.db.prices and HR.db.prices[id]
    if m and m.c and m.c > 0 then return m.c, "ah", m.at end
    local _, vendor = itemInfo(id)
    if type(vendor) == "number" and vendor > 0 then return vendor, "vendor" end
    return 0, nil
end

function HR.AuctionByLink(link)
    local api = auctionator()
    if not (api and api.GetAuctionPriceByItemLink and type(link) == "string") then return nil end
    local ok, c = pcall(api.GetAuctionPriceByItemLink, CALLER, link)
    if ok and type(c) == "number" and not isSecret(c) and c > 0 then return c end
end

-- The better of the Auctionator price and the vendor price; gray items are worth their vendor price only.
function HR.LootPrice(id, linkPrice, quality)
    local _, vendor = itemInfo(id)
    if type(vendor) ~= "number" or isSecret(vendor) or vendor <= 0 then vendor = 0 end
    local ah = 0
    if (quality or 1) > 0 then
        local m = HR.db and HR.db.prices and HR.db.prices[id]
        ah = linkPrice or (m and m.c) or 0
    end
    local best = math.max(ah, vendor)
    return best > 0 and best or nil
end

local ICON = "|TInterface\\MoneyFrame\\UI-%sIcon:14:14:2:0|t"

function HR.Money(c, noCopper)
    c = math.floor((c or 0) + 0.5)
    if noCopper then c = math.floor(c / 100 + 0.5) * 100 end
    local neg = c < 0
    if neg then c = -c end
    local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. ICON:format("Gold") end
    if g > 0 or sv > 0 or noCopper then parts[#parts + 1] = sv .. ICON:format("Silver") end
    if not noCopper then parts[#parts + 1] = cp .. ICON:format("Copper") end
    return (neg and "-" or "") .. table.concat(parts, " ")
end
local function money(c) return HR.Money(c, true) end


local function clock(sec)
    sec = math.max(0, math.floor(sec))
    return ("%d:%02d:%02d"):format(math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

function HR.StatsElapsed()
    if not s then return 0 end
    return (s.stoppedAt or s.pausedAt or GetTime()) - s.startedAt - (s.pausedTotal or 0)
end

local function gatherTotal()
    local total, unpriced = 0, 0
    if not s then return 0, 0 end
    for id, e in pairs(s.items) do
        local p = HR.ItemPrice(id)
        if p > 0 then total = total + p * e.count else unpriced = unpriced + e.count end
    end
    return total, unpriced
end

local function lootTotal()
    local total, unpriced = 0, 0
    if not s then return 0, 0 end
    total = s.loot.copper
    for id, e in pairs(s.loot.items) do
        local p = HR.LootPrice(id, e.ah, e.q)
        if p and p > 0 then total = total + p * e.count else unpriced = unpriced + e.count end
    end
    return total, unpriced
end

local MINING_LOOT = {
    ["Bauxite"] = true, ["Black Vitriol"] = true, ["Aquamarine"] = true, ["Citrine"] = true, ["Jade"] = true,
    ["Malachite"] = true, ["Shadowgem"] = true, ["Moss Agate"] = true, ["Lesser Moonstone"] = true,
    ["Tigerseye"] = true, ["Star Ruby"] = true, ["Blue Sapphire"] = true, ["Large Opal"] = true,
    ["Huge Emerald"] = true, ["Azerothian Diamond"] = true, ["Iron Ore"] = true,
}

local function itemCategory(e)
    if s and s.category == "ores" then return "ores" end
    if s and s.category ~= "both" then return "herbs" end
    if e.cat then return e.cat end
    local name = e.name
    return (name:find(" Ore$") or name:find(" Stone$") or MINING_LOOT[name]) and "ores" or "herbs"
end

local function gatherSplit()
    local herbs, ores, nHerbs, nOres = 0, 0, 0, 0
    if not s then return herbs, ores, nHerbs, nOres end
    for id, e in pairs(s.items) do
        local v = HR.ItemPrice(id) * e.count
        if itemCategory(e) == "ores" then
            ores, nOres = ores + v, nOres + 1
        else
            herbs, nHerbs = herbs + v, nHerbs + 1
        end
    end
    return herbs, ores, nHerbs, nOres
end

local function perHourDetail(el)
    if not s then return "" end
    local herbs, ores, nHerbs, nOres = gatherSplit()
    local function rate(v) return el >= 60 and money(v / el * 3600) .. "/h" or "..." end
    local parts = {}
    if nHerbs > 0 then parts[#parts + 1] = HERB_COLOR .. "Herbs " .. rate(herbs) .. "|r" end
    if nOres > 0 then parts[#parts + 1] = ORE_COLOR .. "Ores " .. rate(ores) .. "|r" end
    if countLoot() then parts[#parts + 1] = KILL_COLOR .. "Kills " .. rate((lootTotal())) .. "|r" end
    return table.concat(parts, "  -  ")
end

function HR.StatsTotal()
    local total, unpriced = gatherTotal()
    if countLoot() then
        local lt, lu = lootTotal()
        total, unpriced = total + lt, unpriced + lu
    end
    return total, unpriced
end

function HR.StatsState()
    if not s then return "none" end
    if s.stoppedAt then return "stopped" end
    if s.pausedAt then return "paused" end
    return "running"
end

function HR:StatsStart(manual, region, category)
    if self.SessionsFlush then self:SessionsFlush() end
    s = newSession()
    if manual then
        s.region, s.category = region, category
    else
        s.region, s.category = self.route and self.route.region, self.route and self.route.category
    end
    gather, lootWin = nil, nil
    self:RefreshPrices()
    self:UpdateStats()
end

function HR.StatsSnapshot()
    if not s or not s.region then return nil end
    local list = {}
    for id, e in pairs(s.items) do
        list[#list + 1] = {name = e.name, count = e.count, v = HR.ItemPrice(id) * e.count}
    end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.name < b.name end)
    local top = {}
    for i = 1, math.min(3, #list) do top[i] = {name = list[i].name, count = list[i].count} end
    return {at = time(), region = s.region, category = s.category or "herbs", duration = HR.StatsElapsed(),
        gather = (gatherTotal()), kills = (lootTotal()), items = top, detail = HR.StatsLiveText()}
end

function HR.StatsPause()
    if HR.StatsState() ~= "running" then return false end
    s.pausedAt = GetTime()
    gather, lootWin = nil, nil
    HR:UpdateStats()
    return true
end

function HR.StatsResume()
    if HR.StatsState() ~= "paused" then return false end
    s.pausedTotal = (s.pausedTotal or 0) + (GetTime() - s.pausedAt)
    s.pausedAt = nil
    HR:UpdateStats()
    return true
end

function HR.StatsPauseToggle()
    if HR.StatsState() == "paused" then return HR.StatsResume() end
    return HR.StatsPause()
end

function HR.StatsStopClick()
    local state = HR.StatsState()
    if state ~= "running" and state ~= "paused" then return false end
    HR:StatsStop(true)
    return true
end

function HR:StatsStop(ask)
    if s and not s.stoppedAt then
        s.stoppedAt = s.pausedAt or GetTime()
        s.pausedAt = nil
        local snap = HR.StatsSnapshot()
        if ask and self.SessionsAsk and HR.SessionEligible and HR.SessionEligible(snap) then
            self:SessionsAsk(snap)
        elseif self.SessionsSave then
            self:SessionsSave(snap)
        end
    end
    gather, lootWin = nil, nil
    self:UpdateStats()
end

function HR.StatsReset()
    if not s then return end
    local live = not s.stoppedAt
    local region, category = s.region, s.category
    s = newSession((not live) and GetTime() or nil)
    s.region, s.category = region, category
    gather, lootWin = nil, nil
    HR:UpdateStats()
end

-- A running session long enough to be kept is reset at once; Sessions asks whether the part already done is saved.
function HR.StatsResetAsk()
    if not s then return true end
    local snap = (not s.stoppedAt) and HR.StatsSnapshot()
    HR.StatsReset()
    if snap and HR.SessionEligible and HR.SessionEligible(snap) and HR.SessionsAsk then HR:SessionsAsk(snap) end
    return true
end

local function add(id, link, n, kind)
    if not s or s.stoppedAt or s.pausedAt then return end
    local e = s.items[id]
    if not e then
        local name = type(link) == "string" and link:match("|h%[(.-)%]|h") or itemInfo(id) or ITEMS[id] or ("item " .. id)
        e = {count = 0, name = name, cat = kind}
        if HR.db and not ITEMS[id] then
            for n, known in pairs(HR.NodeItems()) do if known == false and n == name then learned()[name] = id end end
        end
        s.items[id] = e
        if HR.db then
            HR.db.seen = HR.db.seen or {}
            HR.db.seen[id] = name
            local api = auctionator()
            if api then readPrice(api, id) end
        end
    end
    e.count = e.count + n
end

local function bagCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return nil end
    local ok, c = pcall(fn, id)
    if ok and type(c) == "number" and not isSecret(c) then return c end
end

local function snapshot()
    local snap = {}
    for id in pairs(allItems()) do snap[id] = bagCount(id) end
    return snap
end

local function windowOpen()
    return gather and (gather.open or GetTime() < gather.closeAt)
end

-- Bag counts stand in for the loot messages of a window that read none, or unreadable ones.
local function settle(g)
    if not g.snap or (g.seen and not g.unreadable) then return end
    for id, before in pairs(g.snap) do
        local now = bagCount(id)
        local gain = now and (now - before - (g.counted[id] or 0)) or 0
        if gain > 0 then add(id, nil, gain, g.kind) end
    end
end

local function closeWindow(g)
    if gather ~= g then return end
    gather = nil
    settle(g)
    HR:UpdateStats()
end

function HR.StatsGatherStart(kind)
    if not s or s.stoppedAt or s.pausedAt then return end
    if gather then local prev = gather gather = nil settle(prev) end
    gather = {open = true, closeAt = GetTime() + GATHER_MAX, snap = snapshot(), counted = {}, kind = kind}
    local g = gather
    C_Timer.After(GATHER_MAX, function()
        if gather == g and g.open then g.open = false; g.closeAt = GetTime() + GRACE; C_Timer.After(GRACE, function() closeWindow(g) end) end
    end)
end

function HR.StatsGatherEnd(success)
    if success and s and not s.stoppedAt and not s.pausedAt then
        s.gathers = s.gathers + 1
        HR:UpdateStats()
    end
    local g = gather
    if not g or not g.open then return end
    g.open, g.closeAt = false, GetTime() + GRACE
    C_Timer.After(GRACE, function() closeWindow(g) end)
end

local function selfPatterns()
    local list = {}
    for _, name in ipairs({"LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF"}) do
        local g = _G[name]
        if type(g) == "string" then
            local p = g:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
            list[#list + 1] = {p, name:find("MULTIPLE", 1, true) ~= nil}
        end
    end
    return list
end

local function lootWindowOpen()
    return lootWin and lootWin.creature and (lootWin.open or GetTime() < lootWin.closeAt)
end

local function creatureSource()
    if not GetLootSourceInfo then return true, nil end
    local ok, guid = pcall(GetLootSourceInfo, 1)
    if not ok or type(guid) ~= "string" or isSecret(guid) then return true, nil end
    return guid:find("^Creature%-") ~= nil, guid
end

function HR.LootEvent(event)
    if not s or s.stoppedAt or s.pausedAt then return end
    if event == "LOOT_OPENED" then
        local creature, guid = creatureSource()
        lootWin = {open = true, creature = creature, closeAt = 0}
        if creature and guid and not s.guids[guid] then
            s.guids[guid] = true
            s.kills = s.kills + 1
        end
        HR:UpdateStats()
    elseif event == "LOOT_CLOSED" then
        if lootWin then lootWin.open, lootWin.closeAt = false, GetTime() + LOOT_GRACE end
    end
end

local QUALITY_COLORS = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7,
}

local function linkQuality(link, id)
    local color = type(link) == "string" and link:match("|cff(%x%x%x%x%x%x)")
    if color and QUALITY_COLORS[color:lower()] ~= nil then return QUALITY_COLORS[color:lower()] end
    if color then return 9 end
    local token = type(link) == "string" and link:match("|cnIQ(%d+):")
    if token then return tonumber(token) end
    local byId = C_Item and C_Item.GetItemQualityByID
    if byId then
        local ok, q = pcall(byId, id)
        if ok and type(q) == "number" and not isSecret(q) then return q end
    end
    if GetItemInfo then
        local ok, _, _, q = pcall(GetItemInfo, id)
        if ok and type(q) == "number" and not isSecret(q) then return q end
    end
end

local debugLog = {}

local function record(entry)
    debugLog[#debugLog + 1] = entry
    if #debugLog > 30 then table.remove(debugLog, 1) end
end

function HR.StatsDebug()
    local out = {}
    for i = math.max(1, #debugLog - 14), #debugLog do
        local e = debugLog[i]
        out[#out + 1] = ("%s -> id %s, quality %s, %s (%s)"):format(tostring(e.text), tostring(e.id), tostring(e.q), e.target, e.why)
    end
    if #out == 0 then out[1] = "No loot message seen yet in this session." end
    return out
end

local function addKillItem(id, link, n, q)
    if q == nil or q > 2 or not s or s.stoppedAt or s.pausedAt or not countLoot() then return false end
    local e = s.loot.items[id]
    if not e then
        local name = type(link) == "string" and link:match("|h%[(.-)%]|h") or ("item " .. id)
        e = {count = 0, name = name, q = q}
        s.loot.items[id] = e
    end
    e.count = e.count + n
    local ah = HR.AuctionByLink(link)
    if ah then e.ah = ah end
    return true
end

local function amountPattern(global, fallback)
    local g = _G[global]
    if type(g) ~= "string" then return fallback end
    return (g:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%d", "(%%d+)"))
end

function HR.StatsMoney(message)
    if not s or s.stoppedAt or s.pausedAt or not countLoot() or not lootWindowOpen() then return end
    if type(message) ~= "string" or isSecret(message) then return end
    local you = _G.YOU_LOOT_MONEY
    local mine
    if type(you) == "string" then
        mine = message:match("^" .. you:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$") ~= nil
    else
        mine = message:find("^You loot") ~= nil
    end
    if not mine then return end
    local gold = tonumber(message:match(amountPattern("GOLD_AMOUNT", "(%d+) Gold"))) or 0
    local silver = tonumber(message:match(amountPattern("SILVER_AMOUNT", "(%d+) Silver"))) or 0
    local copper = tonumber(message:match(amountPattern("COPPER_AMOUNT", "(%d+) Copper"))) or 0
    s.loot.copper = s.loot.copper + gold * 10000 + silver * 100 + copper
    HR:UpdateStats()
end

local function plainText(message)
    if type(message) ~= "string" or isSecret(message) then return "<unreadable message>" end
    return (message:gsub("|c%x+", ""):gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""))
end

local function dropped(message, why)
    if s and not s.stoppedAt and not s.pausedAt then record({text = plainText(message), target = "ignored", why = why}) end
end

function HR.StatsLoot(message)
    local gatherWin = windowOpen()
    local lootOpen = lootWindowOpen()
    if not gatherWin and not lootOpen then return dropped(message, "no gathering or creature loot window open") end
    if type(message) ~= "string" or isSecret(message) then
        if gatherWin then gather.unreadable = true end
        return dropped(message, "message unreadable (secret value)")
    end
    local mine
    local patterns = selfPatterns()
    if #patterns == 0 then
        mine = message:find("^You ") ~= nil
    else
        for _, pat in ipairs(patterns) do
            if message:match("^" .. pat[1] .. "$") then mine = true break end
        end
    end
    if not mine then return dropped(message, "not a message about your own loot") end
    local link = message:match("(|c%x+|Hitem:.-|h%[.-%]|h|r)") or message:match("(|cn[%w_]+:|Hitem:.-|h%[.-%]|h|r)") or message:match("(|Hitem:.-|h%[.-%]|h)")
    local id = link and tonumber(link:match("|Hitem:(%d+)"))
    if not id then
        if gatherWin then gather.unreadable = true end
        return dropped(message, "no item link readable")
    end
    local n = tonumber(message:match("|h|rx(%d+)") or message:match("|hx(%d+)")) or 1
    local q = linkQuality(link, id)
    local gatherItem = allItems()[id] ~= nil
    local target, why
    if lootOpen and countLoot() and not gatherItem then
        target, why = "kill", "creature loot, not a gathering item"
    elseif gatherWin then
        target, why = "gather", "during a gathering"
    else
        target, why = "ignored", lootOpen and (countLoot() and "gathering item taken from a creature" or "loot counting off") or "no window"
    end
    if target == "gather" then
        add(id, link, n, gather.kind)
        gather.seen = true
        gather.counted[id] = (gather.counted[id] or 0) + n
    elseif target == "kill" and not addKillItem(id, link, n, q) then
        target, why = "ignored", "quality " .. tostring(q) .. " not counted"
    end
    record({text = message:gsub("|c%x+", ""):gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""),
        id = id, q = q, target = target, why = why})
    HR:UpdateStats()
end

local function lines()
    local names, values, rates, body = {}, {}, {}, {}
    if not s then return {"Press Start to count a session."}, 0, {"Press Start to count a session."}, {""}, {""} end
    local el = HR.StatsElapsed()
    local function rate(v, color)
        local text = el >= 60 and money(v / el * 3600) .. "/h" or "..."
        return color and (color .. text .. "|r") or text
    end
    local function row(name, value, perHour)
        names[#names + 1] = name
        values[#values + 1] = value or ""
        rates[#rates + 1] = perHour or ""
    end
    row(GATHER_COLOR .. "Gathering|r", GATHER_COLOR .. money((gatherTotal())) .. "|r", rate((gatherTotal()), GATHER_COLOR))
    local list = {}
    for id, e in pairs(s.items) do
        local p, src = HR.ItemPrice(id)
        list[#list + 1] = {id = id, e = e, p = p, src = src, v = p * e.count}
    end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.e.name < b.e.name end)
    local function addItems(items)
        for _, it in ipairs(items) do
            local value = it.src and money(it.v) or "no price"
            body[#body + 1] = ("%s x%d  %s%s"):format(it.e.name, it.e.count, value, it.src == "vendor" and " (vendor)" or "")
            row(("%s x%d"):format(it.e.name, it.e.count), value .. (it.src == "vendor" and "*" or ""), it.src and rate(it.v) or "")
        end
    end
    if s.category == "both" and #list > 0 then
        local herbs, ores = {}, {}
        for _, it in ipairs(list) do
            local bucket = itemCategory(it.e) == "ores" and ores or herbs
            bucket[#bucket + 1] = it
        end
        local function section(label, color, items)
            if #items == 0 then return end
            if label == "Ores" and #herbs > 0 then row("") end
            local sum = 0
            for _, it in ipairs(items) do sum = sum + it.v end
            row(color .. "  " .. label .. "|r", color .. money(sum) .. "|r", rate(sum, color))
            addItems(items)
        end
        section("Herbs", HERB_COLOR, herbs)
        section("Ores", ORE_COLOR, ores)
    else
        addItems(list)
    end
    if #list == 0 then
        body[1] = "Nothing gathered yet."
        row(body[1])
    end

    if countLoot() then
        row("")
        row(KILL_COLOR .. "Kills (mob loot)|r", KILL_COLOR .. money((lootTotal())) .. "|r", rate((lootTotal()), KILL_COLOR))
        local shown = 0
        if s.loot.copper > 0 then
            row("Gold coins", money(s.loot.copper))
            shown = shown + 1
        end
        local rows, gray = {}, {count = 0, value = 0}
        for id, e in pairs(s.loot.items) do
            local p = HR.LootPrice(id, e.ah, e.q)
            if e.q == 0 then
                gray.count = gray.count + e.count
                if p then gray.value = gray.value + p * e.count end
            else
                rows[#rows + 1] = {e = e, p = p, v = (p or 0) * e.count}
            end
        end
        table.sort(rows, function(a, b)
            if a.v ~= b.v then return a.v > b.v end
            return a.e.name < b.e.name
        end)
        for _, r in ipairs(rows) do
            row(("%s x%d"):format(r.e.name, r.e.count), r.p and money(r.v) or "no price")
            shown = shown + 1
        end
        if gray.count > 0 then
            row(("Gray items x%d (vendor)"):format(gray.count), gray.value > 0 and (money(gray.value) .. "*") or "no price")
            shown = shown + 1
        end
        if shown == 0 then row("Nothing looted yet.") end
    end
    return body, #list, names, values, rates
end

function HR.StatsLiveText()
    local body, _, names, values, rates = lines()
    local total, unpriced = HR.StatsTotal()
    local el = HR.StatsElapsed()
    local perHour = el >= 60 and money(total / el * 3600) .. "/h" or "..."
    local duration = ("Route time: %s%s, %d gathered"):format(clock(el), s and s.stoppedAt and " (stopped)" or (s and s.pausedAt and " (paused)" or ""), s and s.gathers or 0)
    if countLoot() then duration = duration .. (", %d kills"):format(s and s.kills or 0) end
    if not s then duration = "Not started" end
    return {
        duration = duration,
        body = table.concat(body, "\n"),
        names = table.concat(names, "\n"),
        values = table.concat(values, "\n"),
        rates = table.concat(rates, "\n"),
        total = "Total: " .. money(total) .. (unpriced > 0 and (" (" .. unpriced .. " unpriced)") or ""),
        perHour = "Per hour: " .. perHour,
        perHourDetail = perHourDetail(el),
        count = math.max(1, #names),
    }
end

local function savedText(e)
    if e.detail then
        local d = {}
        for k, v in pairs(e.detail) do d[k] = v end
        d.duration = ("%s %s, %s"):format(date("%m/%d", e.at), HR.RegionLabel(e.region), (d.duration:gsub("^Route time: ", "Time ")))
        return d
    end
    local names, values = {}, {}
    for _, it in ipairs(e.items or {}) do
        names[#names + 1] = ("%s x%d"):format(it.name, it.count)
        values[#values + 1] = ""
    end
    names[#names + 1] = ""
    values[#values + 1] = ""
    names[#names + 1] = "No detail saved for this session."
    values[#values + 1] = ""
    return {
        duration = ("%s %s, %s"):format(date("%m/%d", e.at), HR.RegionLabel(e.region), "Time " .. clock(e.duration or 0)),
        body = table.concat(names, "\n"),
        names = table.concat(names, "\n"),
        values = table.concat(values, "\n"),
        total = "Total: " .. money((e.gather or 0) + (e.kills or 0)),
        perHourDetail = "",
        perHour = "Per hour: " .. ((e.duration or 0) >= 60 and money(((e.gather or 0) + (e.kills or 0)) / e.duration * 3600) .. "/h" or "..."),
        count = #names,
    }
end

function HR.StatsText()
    if viewing then return savedText(viewing) end
    return HR.StatsLiveText()
end

function HR.StatsViewing()
    return viewing
end

function HR.StatsView(entry)
    viewing = entry
    HR:ToggleStats(true)
    HR:UpdateStats()
end

function HR.StatsViewLive()
    viewing = nil
    HR:UpdateStats()
end

local function build()
    win = CreateFrame("Frame", "HerbRouteStatsFrame", UIParent, "BasicFrameTemplateWithInset")
    win:SetSize(ROW_W + 34, TOP + LINE_H * VISIBLE + 91)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        settings().pos = {point, relPoint, x, y}
    end)
    win:SetScript("OnHide", function() ticking = nil settings().shown = false end)
    if win.SetTitle then win:SetTitle("HerbRoute Stats") elseif win.TitleText then win.TitleText:SetText("HerbRoute Stats") end
    local pos = settings().pos
    if pos then win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else win:SetPoint("CENTER", UIParent, "CENTER", 320, 0) end

    win.duration = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.duration:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -31)
    win.duration:SetWidth(ROW_W + 10)
    win.duration:SetJustifyH("LEFT")
    win.duration:SetWordWrap(false)
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(44, 17)
    b:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 10)
    b:SetText("Reset")
    b:SetScript("OnClick", function() HR.StatsResetAsk() end)
    win.resetButton = b
    local back = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    back:SetSize(90, 17)
    back:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -10, 10)
    back:SetText("Back to live")
    back:SetScript("OnClick", function() HR.StatsViewLive() end)
    back:Hide()
    win.backButton = back
    local function small(text, x, onClick)
        local btn = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
        btn:SetSize(56, 17)
        btn:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", x, 10)
        btn:SetText(text)
        btn:SetScript("OnClick", onClick)
        return btn
    end
    win.startButton = small("Start", 10, function() HR.StatsStartClick() end)
    win.pauseButton = small("Pause", 70, function() HR.StatsPauseToggle() end)
    win.stopButton = small("Stop", 130, function() HR.StatsStopClick() end)
    win.scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    win.scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -TOP)
    win.scroll:SetSize(ROW_W, LINE_H * VISIBLE)
    win.child = CreateFrame("Frame", nil, win.scroll)
    win.child:SetSize(ROW_W, LINE_H * VISIBLE)
    win.scroll:SetScrollChild(win.child)
    win.rows = {}
    win.colValue = win:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    win.colValue:SetPoint("TOPRIGHT", win, "TOPLEFT", 10 + ROW_W - 2 - RATE_W, -TOP + 12)
    win.colValue:SetText("Value")
    win.colRate = win:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    win.colRate:SetPoint("TOPRIGHT", win, "TOPLEFT", 10 + ROW_W - 2, -TOP + 12)
    win.colRate:SetText("Per hour")
    win.total = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.lootCheck = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    win.lootCheck:SetSize(20, 20)
    win.lootCheck:SetPoint("TOPLEFT", win, "TOPLEFT", 6, -TOP - LINE_H * VISIBLE - 4)
    win.lootCheck.text = win.lootCheck:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.lootCheck.text:SetPoint("LEFT", win.lootCheck, "RIGHT", 2, 1)
    win.lootCheck.text:SetText("Count mob loot (gray, white, green)")
    win.lootCheck:SetScript("OnClick", function(self)
        settings().countLoot = self:GetChecked() and true or false
        HR:UpdateStats()
    end)
    win.total:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -TOP - LINE_H * VISIBLE - 26)
    win.perHour = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.perHour:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -TOP - LINE_H * VISIBLE - 39)
    win.perHourDetail = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.perHourDetail:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -TOP - LINE_H * VISIBLE - 52)
end

local dlg = {}
local dialog
local DIALOG_ROWS = 6

function HR.StatsDialogMatches(query)
    local q = HR.normalize(type(query) == "string" and query or "")
    local out = {}
    for _, region in ipairs(HR:GetRegions(dlg.category or "herbs")) do
        local hit = q == ""
        if not hit then
            for _, n in ipairs(HR.RegionNames(region)) do
                if HR.normalize(n):find(q, 1, true) then hit = true break end
            end
        end
        if hit then out[#out + 1] = region end
    end
    return out
end

function HR.StatsDialogState()
    return dlg
end

local function dialogRefresh()
    if not dialog then return end
    local name = dlg.region and HR.RegionLabel(dlg.region) or dlg.zoneName or "Unknown zone"
    dialog.zoneButton:SetText(name)
    dialog.here:SetText(dlg.region and dlg.region == dlg.here and "(you are here)" or "")
    for c, check in pairs(dialog.cats) do check:SetChecked(dlg.category == c) end
    dialog.note:SetText(dlg.region and "Counted from now on; saved in Sessions when it ends."
        or "No route data for this zone: stats are counted but the session is not saved in Sessions.")
    dlg.matches = HR.StatsDialogMatches(dialog.search:GetText())
    local first = (dlg.offset or 0) + 1
    for i = 1, DIALOG_ROWS do
        local region = dlg.matches[first + i - 1]
        local row = dialog.rows[i]
        row.region = region
        if region then
            row:SetText(HR.RegionLabel(region) .. (region == dlg.here and "  (you are here)" or ""))
            row:Show()
        else
            row:Hide()
        end
    end
end

function HR.StatsDialogSetRegion(region)
    dlg.region = region
    dlg.zoneName = nil
    dlg.offset = 0
    if dialog then dialog.popup:Hide() end
    dialogRefresh()
end

function HR.StatsDialogSetCategory(category)
    if not HR.categories[category] then return end
    dlg.category = category
    dialogRefresh()
end

function HR.StatsDialogConfirm()
    local region, category = dlg.region, dlg.category or "herbs"
    if dialog then dialog:Hide() end
    HR:StatsStart(true, region, category)
    return region, category
end

local function buildDialog()
    dialog = CreateFrame("Frame", "HerbRouteStatsStartFrame", win, "BackdropTemplate")
    dialog:SetFrameStrata("DIALOG")
    dialog:SetSize(317, 250)
    dialog:SetPoint("CENTER", win, "CENTER", 0, 10)
    dialog:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = {left = 3, right = 3, top = 3, bottom = 3},
    })
    dialog:SetBackdropColor(0.09, 0.07, 0.04, 0.98)
    dialog:EnableMouse(true)
    dialog:Hide()
    local title = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", dialog, "TOP", 0, -12)
    title:SetText("Start a session")
    local zone = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    zone:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -40)
    zone:SetText("Zone")
    dialog.here = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    dialog.here:SetPoint("LEFT", zone, "RIGHT", 6, 0)
    dialog.here:SetTextColor(0.5, 0.8, 0.5)
    dialog.zoneButton = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
    dialog.zoneButton:SetSize(285, 22)
    dialog.zoneButton:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -58)
    dialog.zoneButton:SetScript("OnClick", function() dialog.popup:SetShown(not dialog.popup:IsShown()) end)

    local cat = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    cat:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -92)
    cat:SetText("Category")
    dialog.cats = {}
    for i, c in ipairs({"herbs", "ores", "both"}) do
        local check = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
        check:SetSize(24, 24)
        check:SetPoint("TOPLEFT", dialog, "TOPLEFT", 12 + (i - 1) * 80, -108)
        local fs = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("LEFT", check, "RIGHT", 2, 1)
        fs:SetText(c == "herbs" and "Herbs" or c == "ores" and "Ores" or "Both")
        check:SetScript("OnClick", function() HR.StatsDialogSetCategory(c) end)
        dialog.cats[c] = check
    end
    dialog.note = dialog:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    dialog.note:SetPoint("TOPLEFT", dialog, "TOPLEFT", 16, -146)
    dialog.note:SetWidth(285)
    dialog.note:SetJustifyH("LEFT")

    local ok = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
    ok:SetSize(90, 22)
    ok:SetPoint("BOTTOMLEFT", dialog, "BOTTOMLEFT", 40, 14)
    ok:SetText("Start")
    ok:SetScript("OnClick", function() HR.StatsDialogConfirm() end)
    local cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
    cancel:SetSize(90, 22)
    cancel:SetPoint("BOTTOMRIGHT", dialog, "BOTTOMRIGHT", -40, 14)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick", function() dialog:Hide() end)

    local popup = CreateFrame("Frame", nil, dialog, "BackdropTemplate")
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetSize(285, 30 + DIALOG_ROWS * 18)
    popup:SetPoint("TOPLEFT", dialog.zoneButton, "BOTTOMLEFT", 0, -2)
    popup:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = {left = 3, right = 3, top = 3, bottom = 3},
    })
    popup:SetBackdropColor(0.05, 0.05, 0.05, 0.98)
    popup:EnableMouseWheel(true)
    popup:Hide()
    dialog.popup = popup
    local search = CreateFrame("EditBox", nil, popup, "InputBoxTemplate")
    search:SetSize(250, 20)
    search:SetPoint("TOPLEFT", 14, -6)
    search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function() dlg.offset = 0 dialogRefresh() end)
    search:SetScript("OnEnterPressed", function()
        if dlg.matches and dlg.matches[1] then HR.StatsDialogSetRegion(dlg.matches[1]) end
    end)
    search:SetScript("OnEscapePressed", function() popup:Hide() end)
    dialog.search = search
    popup:SetScript("OnMouseWheel", function(_, delta)
        local maxOffset = math.max(0, #(dlg.matches or {}) - DIALOG_ROWS)
        dlg.offset = math.max(0, math.min(maxOffset, (dlg.offset or 0) - delta))
        dialogRefresh()
    end)
    popup:SetScript("OnShow", function() search:SetText("") search:SetFocus() end)
    dialog.rows = {}
    for i = 1, DIALOG_ROWS do
        local row = CreateFrame("Button", nil, popup)
        row:SetSize(265, 18)
        row:SetPoint("TOPLEFT", popup, "TOPLEFT", 8, -28 - (i - 1) * 18)
        row:SetNormalFontObject("GameFontHighlightSmall")
        row:SetHighlightFontObject("GameFontNormalSmall")
        row:SetScript("OnClick", function(self) if self.region then HR.StatsDialogSetRegion(self.region) end end)
        dialog.rows[i] = row
    end
end

function HR.StatsDialogOpen()
    if not win then build() end
    if not dialog then buildDialog() end
    local region = HR:GetCurrentRegion()
    dlg.here = region
    dlg.region = region
    dlg.zoneName = nil
    if not region then
        local m = TomTom:GetCurrentPlayerPosition()
        local info = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
        dlg.zoneName = info and info.name or "Unknown zone"
    end
    dlg.category = HR.categories[HR.db.category] and HR.db.category or "herbs"
    dlg.offset = 0
    dialog.popup:Hide()
    dialog.search:SetText("")
    dialog:Show()
    dialogRefresh()
end

function HR.StatsStartClick()
    local state = HR.StatsState()
    if state == "running" or state == "paused" then return false end
    if HR.route then
        HR:StatsStart()
        return true
    end
    HR:ToggleStats(true)
    HR.StatsDialogOpen()
    return true
end

local function tick()
    if not win or not settings().shown or ticking then return end
    ticking = true
    local function loop()
        if not ticking or not settings().shown then ticking = nil return end
        HR:UpdateStats()
        C_Timer.After(1, loop)
    end
    C_Timer.After(1, loop)
end

function HR:UpdateStats()
    if not win or not settings().shown then return end
    local t = HR.StatsText()
    win.lootCheck:SetChecked(countLoot())
    win.lootCheck:SetShown(not viewing)
    win.resetButton:SetShown(not viewing)
    local state = HR.StatsState()
    for _, b in ipairs({win.startButton, win.pauseButton, win.stopButton}) do b:SetShown(viewing == nil) end
    win.startButton:SetEnabled(state == "none" or state == "stopped")
    win.pauseButton:SetText(state == "paused" and "Resume" or "Pause")
    win.pauseButton:SetEnabled(state == "running" or state == "paused")
    win.stopButton:SetEnabled(state == "running" or state == "paused")
    win.resetButton:SetEnabled(state ~= "none")
    win.backButton:SetShown(viewing ~= nil)
    win.duration:SetText(t.duration)
    win.total:SetText(t.total)
    win.perHour:SetText(t.perHour)
    win.perHourDetail:SetText(t.perHourDetail or "")
    win.child:SetHeight(math.max(LINE_H * VISIBLE, LINE_H * t.count))
    local names, values, rates = {}, {}, {}
    for r in ((t.rates or "") .. "\n"):gmatch("(.-)\n") do rates[#rates + 1] = r end
    for n in (t.names .. "\n"):gmatch("(.-)\n") do names[#names + 1] = n end
    for v in (t.values .. "\n"):gmatch("(.-)\n") do values[#values + 1] = v end
    for i = 1, math.max(#names, #win.rows) do
        local row = win.rows[i]
        if names[i] and not row then
            row = {
                name = win.child:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
                value = win.child:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
                rate = win.child:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
            }
            row.name:SetPoint("TOPLEFT", win.child, "TOPLEFT", 2, -(i - 1) * LINE_H)
            row.name:SetWidth(NAME_W)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.value:SetPoint("TOPRIGHT", win.child, "TOPRIGHT", -2 - RATE_W, -(i - 1) * LINE_H)
            row.value:SetJustifyH("RIGHT")
            row.value:SetWordWrap(false)
            row.rate:SetPoint("TOPRIGHT", win.child, "TOPRIGHT", -2, -(i - 1) * LINE_H)
            row.rate:SetJustifyH("RIGHT")
            row.rate:SetWordWrap(false)
            win.rows[i] = row
        end
        if row then
            if names[i] then
                row.name:SetText(names[i])
                row.value:SetText(values[i] or "")
                row.rate:SetText(rates[i] or "")
                row.name:Show()
                row.value:Show()
                row.rate:Show()
            else
                row.name:Hide()
                row.value:Hide()
                row.rate:Hide()
            end
        end
    end
end

function HR:ToggleStats(show)
    if not win then build() end
    if show == nil then show = not settings().shown end
    win:SetShown(show)
    settings().shown = show
    if show then self:UpdateStats() tick() end
end

function HR:StatsProbe()
    local api = auctionator()
    self:Say("Stats: Auctionator " .. (Auctionator and "found" or "not found") .. ", API v1 price function " .. (api and "present" or "missing") .. ".")
    if api then
        local ok, c = pcall(api.GetAuctionPriceByItemID, CALLER, 8839)
        self:Say(("Stats: Blindweed (8839) price from Auctionator: %s."):format(ok and (c and money(c) or "none (no scan yet?)") or ("error " .. tostring(c))))
        self:Say(("Stats: %d herbs and ores priced and remembered."):format(self:RefreshPrices()))
    end
    local n, bad, unknown, total = 0, 0, {}, 0
    local all = allItems()
    for id, name in pairs(all) do
        total = total + 1
        local got = itemInfo(id)
        if got then n = n + 1 if got ~= name and ITEMS[id] and ITEMS[id] ~= got and not (GetLocale and GetLocale():sub(1, 2) ~= "en") then bad = bad + 1 self:Say(("Stats: item %d is '%s', expected '%s'."):format(id, got, name)) end end
    end
    local nodes, missing, k = HR.NodeItems(), {}, 0
    for node, id in pairs(nodes) do
        k = k + 1
        if not id then missing[#missing + 1] = node end
    end
    table.sort(missing)
    self:Say(("Stats: %d herbs and ore nodes of the database, %d with a known item%s."):format(k, k - #missing,
        #missing > 0 and (" (missing: " .. table.concat(missing, ", ") .. "; learned from the first loot)") or ""))
    self:Say(("Stats: %d item IDs checked, %d read by the client, %d with another name."):format(total, n, bad))
    local mem = self:PriceMemory()
    local c = 0
    for _ in pairs(mem) do c = c + 1 end
    self:Say(("Stats: %d prices in memory. Loot messages: %s."):format(c, LOOT_ITEM_SELF and "pattern known" or "pattern missing (fallback: text starting with 'You ')"))
end

function HR:InitStats()
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_LOOT")
    f:RegisterEvent("AUCTION_HOUSE_CLOSED")
    pcall(f.RegisterEvent, f, "CHAT_MSG_MONEY")
    pcall(f.RegisterEvent, f, "LOOT_OPENED")
    pcall(f.RegisterEvent, f, "LOOT_CLOSED")
    f:SetScript("OnEvent", function(_, event, message)
        if event == "CHAT_MSG_LOOT" then HR.StatsLoot(message)
        elseif event == "CHAT_MSG_MONEY" then HR.StatsMoney(message)
        elseif event == "LOOT_OPENED" or event == "LOOT_CLOSED" then HR.LootEvent(event)
        else HR:RefreshPrices() end
    end)
    local api = auctionator()
    if api and api.RegisterForDBUpdate then
        pcall(api.RegisterForDBUpdate, CALLER, function() HR:RefreshPrices() end)
    end
    if settings().shown then self:ToggleStats(true) end
end

function HR.StatsWin()
    return win
end

-- Herbs or ore nodes of the category with the price of one unit, dearest first.
function HR:ValueItems(category)
    category = category or "herbs"
    local ids, list = HR.NodeItems(), {}
    for _, e in ipairs(self:GetAllItems(category)) do
        local id = ids[e.item]
        local price, src, at = 0, nil, nil
        if id then price, src, at = HR.ItemPrice(id) end
        list[#list + 1] = {item = e.item, total = e.total, price = price or 0, src = src, at = at}
    end
    table.sort(list, function(a, b)
        if a.price ~= b.price then return a.price > b.price end
        return a.item < b.item
    end)
    return list
end

-- Regions holding the items, most valuable first: price of each item times its points.
function HR:RankZones(category, items)
    category = category or "herbs"
    local ids, data, price, list = HR.NodeItems(), self:DataFor(category), {}, {}
    for _, item in ipairs(items) do
        local id = ids[item]
        price[item] = id and (HR.ItemPrice(id)) or 0
    end
    for _, region in ipairs(self:GetRegions(category)) do
        local value, points = 0, 0
        for _, item in ipairs(items) do
            local pts = data[region] and data[region][item]
            if pts then
                points = points + #pts
                value = value + #pts * price[item]
            end
        end
        if points > 0 then list[#list + 1] = {region = region, value = value, points = points} end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        if a.points ~= b.points then return a.points > b.points end
        return a.region < b.region
    end)
    return list
end

function HR.PriceLine()
    local newest
    for _, m in pairs(HR.db and HR.db.prices or {}) do
        if m.at and (not newest or m.at > newest) then newest = m.at end
    end
    if newest then
        return "Prices: Auctionator scan of " .. date("%Y-%m-%d %H:%M", newest) .. ", else vendor"
    end
    return "Prices: vendor only (no Auctionator scan seen yet)"
end
