local addonName, HR = ...
_G.HerbRoute = HR

local defaults = {
    region = nil,
    herbs = {},
    ores = {},
    category = "herbs",
    switchCost = 3,
    switchAuto = false,
    alertDist = 60,
    radius = 15,
    guide = true,
    showMap = true,
    showMinimap = true,
    isolateTracking = true,
    verify = "report",
    verifyAhead = true,
    mergeDuplicates = true,
    reroute = false,
    revive = true,
    nearest = true,
    ambiguity = true,
    verifyCombat = false,
    gatherDebug = false,
    ambiguityMarks = true,
    chat = false,
    optionsShown = false,
    browse = "region",
    browseItems = {},
    skipButton = {shown = false},
    prices = {},
    statsWindow = {},
    sessions = {},
    sessionsWindow = {},
    overrides = {},
}

BINDING_HEADER_HERBROUTE = "HerbRoute"
BINDING_NAME_HERBROUTE_SKIP = "Skip the current point"
BINDING_NAME_HERBROUTE_STOP = "Stop the route"
BINDING_NAME_HERBROUTE_WINDOW = "Open or close the window"

-- Say always prints: replies to a command and the diagnostics you started.
function HR:Say(msg)
    print("|cff33ff99HerbRoute|r: " .. tostring(msg))
end

-- Print is for what the addon says by itself (route events, verification,
-- gathering...): it is silent when the chat messages are switched off.
function HR:Print(msg)
    if HR.db and HR.db.chat == false and not HR.replying then return end
    HR:Say(msg)
end

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

local ACCENTS = {
    ["à"] = "a", ["â"] = "a", ["ä"] = "a", ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e",
    ["î"] = "i", ["ï"] = "i", ["ô"] = "o", ["ö"] = "o", ["ù"] = "u", ["û"] = "u", ["ü"] = "u", ["ç"] = "c",
    ["À"] = "a", ["Â"] = "a", ["Ä"] = "a", ["É"] = "e", ["È"] = "e", ["Ê"] = "e", ["Ë"] = "e",
    ["Î"] = "i", ["Ï"] = "i", ["Ô"] = "o", ["Ö"] = "o", ["Ù"] = "u", ["Û"] = "u", ["Ü"] = "u", ["Ç"] = "c",
}

local function normalize(s)
    s = s:gsub("[\195][\128-\191]", function(c) return ACCENTS[c] or "" end)
    return (s:lower():gsub("[^%w]", ""))
end
HR.normalize = normalize

-- Splits "a, b ,c" into a list of trimmed names.
local function splitList(s)
    local out = {}
    for raw in s:gmatch("[^,]+") do
        local token = raw:match("^%s*(.-)%s*$")
        if token ~= "" then out[#out + 1] = token end
    end
    return out
end

local function findRegion(name, category)
    local n = normalize(name)
    local regions = category and HR:GetRegions(category) or HR.regionNames
    for _, region in ipairs(regions) do
        for _, name in ipairs(HR.RegionNames(region)) do
            if normalize(name) == n then return region end
        end
    end
    local hit
    for _, region in ipairs(regions) do
        for _, name in ipairs(HR.RegionNames(region)) do
            if normalize(name):find(n, 1, true) then
                if hit and hit ~= region then return nil, "ambiguous" end
                hit = region
                break
            end
        end
    end
    return hit
end

local function findHerbs(region, names, category)
    local available = HR:GetHerbs(region, category)
    local picked, missing = {}, {}
    for _, wanted in ipairs(names) do
        local w = normalize(wanted)
        local hit
        for _, herb in ipairs(available) do
            if normalize(herb) == w then hit = herb break end
        end
        local alias
        if not hit and category == "ores" and HR.OreNodesNamed then
            local found = HR.OreNodesNamed(available, w)
            if #found > 0 then alias = found end
        end
        if not hit and not alias then
            for _, herb in ipairs(available) do
                if normalize(herb):find(w, 1, true) then hit = herb break end
            end
        end
        if hit then
            picked[#picked + 1] = hit
        elseif alias then
            for _, node in ipairs(alias) do picked[#picked + 1] = node end
        else
            missing[#missing + 1] = wanted
        end
    end
    local seen, unique = {}, {}
    for _, h in ipairs(picked) do
        if not seen[h] then seen[h] = true unique[#unique + 1] = h end
    end
    return unique, missing
end

local function usage()
    HR:Print("/hr - open the window")
    HR:Print("/hr <herb>[, <herb>] - route in the current region (or 'all')")
    HR:Print("/hr <region>: <herb>[, <herb>] - route in another region")
    HR:Print("/hr ores <ore>[, <ore>] or /hr ores <region>: <ore>[, <ore>] - same for ores (or 'all')")
    HR:Print("/hr chat [on|off] - show or hide the messages HerbRoute writes by itself (replies to commands and diagnostics are always shown)")
    HR:Print("/hr stats [start|pause|resume|stop|reset|probe|debug] - show or hide the stats window (start opens a window to choose the zone and category; a route starts the session by itself): route time, what you gathered, mob loot, gold estimate (Auctionator prices are remembered); debug lists how the last loot messages were classified")
    HR:Print("/hr sessions - show or hide the sessions window: routes of 10 minutes or more kept for 7 days, with the number of sessions, the mean duration and the gold per hour of each zone")
    HR:Print("/hr gather [debug on|off] - a gathering starts: every point that may have respawned is probed again, during the channel (debug prints the spell events)")
    HR:Print("/hr ambiguity [on|off|marks on|marks off] - tell apart a positive read that comes from a neighbouring point; the spots still in doubt are marked in red on the map and the minimap (both on by default)")
    HR:Print("/hr switchcost <0-20> | alertdist <10-150> | switchauto [on|off] - mixed route (herbs and ores): cost of a tracking switch in the route calculation, distance of the alert, automatic switch instead of the alert")
    HR:Print("/hr nearest [on|off] - the filled point nearest to you becomes the target, the route is recomputed on arrival (on by default)")
    HR:Print("/hr revive [on|off] - put points of the database that are no longer ahead in the route (reached, skipped, removed) back when they reappear on the minimap (on by default)")
    HR:Print("/hr reroute [on|off|now] - reorder the points ahead after points are removed (off by default)")
    HR:Print("/hr merge [on|off] - merge points closer than 1% of the map (the data files stay untouched)")
    HR:Print("/hr button - show or hide a movable Skip button (keys: Game Menu > Options > Key Bindings > AddOns > HerbRoute)")
    HR:Print("/hr stop | skip | debug | map (test of the world map overlay)")
    HR:Print("/hr tracking [on|off|status|restore] - keep only Find Herbs during a route")
    HR:Print("/hr verify [off|report|remove|status|ahead [on|off]|combat [on|off]|probe|scan|calibrate [ores]|arming [ores]] - check the next point on the minimap")
    HR:Print("/hr probe [minimap|watch|blink world [hidden]|copy] - test minimap reading")
    HR:Print("/hr setmap <region>: <mapID> - force the map ID of a region")
end

local function handleSlash(msg)
    msg = msg or ""
    local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" then
        HR:ToggleUI()
    elseif cmd == "help" or cmd == "?" then
        usage()
    elseif cmd == "stop" then
        HR:StopRoute()
    elseif cmd == "skip" then
        HR:SkipPoint()
    elseif cmd == "reroute" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.reroute = arg == "on" end
        if arg == "now" then return HR:Reroute() end
        HR:Print("Reroute after removals: " .. (HR.db.reroute == true and "on" or "off") .. " (/hr reroute on|off|now): reorders the points ahead from the current one; the database is never changed.")
    elseif cmd == "chat" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.chat = arg == "on" end
        HR:Print("HerbRoute messages in the chat: " .. (HR.db.chat == false and "off" or "on") .. " (/hr chat on|off, or the box of the window). Replies to commands and diagnostics are always shown.")
    elseif cmd == "stats" then
        local arg = rest:lower()
        if arg == "start" then HR.StatsStartClick()
        elseif arg == "pause" then if not HR.StatsPause() then HR:Print("Stats: nothing to pause.") end
        elseif arg == "resume" then if not HR.StatsResume() then HR:Print("Stats: not paused.") end
        elseif arg == "stop" then if not HR.StatsStopClick() then HR:Print("Stats: no session to stop.") end
        elseif arg == "reset" then if HR.StatsResetAsk() then HR:Print("Stats reset.") end
        elseif arg == "probe" then HR:StatsProbe()
        elseif arg == "debug" then for _, l in ipairs(HR.StatsDebug()) do HR:Say(l) end
        else HR:ToggleStats() end
    elseif cmd == "guide" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.guide = arg == "on" end
        HR:Print("TomTom guide for the next routes: " .. (HR.db.guide == false and "off (points only, drawn on the maps)" or "on") .. " (/hr guide on|off, or the box of the window).")
    elseif cmd == "sessions" then
        HR:ToggleSessions()
    elseif cmd == "gather" then
        local arg = rest:lower()
        local val = arg:match("^debug%s+(%a+)$")
        if val == "on" or val == "off" then HR.db.gatherDebug = val == "on" end
        HR:Print(("Gathering: every start of a gathering probes again the points of your route that may have respawned, during the channel. Debug %s (/hr gather debug on|off). Events watched: %s."):format(
            HR.db.gatherDebug == true and "on" or "off", HR.gatherEvents and #HR.gatherEvents > 0 and table.concat(HR.gatherEvents, ", ") or "none"))
    elseif cmd == "ambiguity" then
        local arg = rest:lower()
        local marks = arg:match("^marks%s+(%a+)$")
        if marks == "on" or marks == "off" then
            HR.db.ambiguityMarks = marks == "on"
            HR:RouteChanged()
        elseif arg == "on" or arg == "off" then
            HR.db.ambiguity = arg == "on"
        end
        local half, source = HR.ZoneHalf and HR.ZoneHalf()
        HR:Print(("Ambiguous positives: %s (/hr ambiguity on|off), red marks %s (/hr ambiguity marks on|off), zone half-width %s, margin %.1f units; the route's own category only, the database is never changed. /hr probe zone measures the zone."):format(
            HR.db.ambiguity == false and "off" or "on", HR.db.ambiguityMarks == false and "off" or "on",
            half and ("%.1f units (%s)"):format(half, source) or "unknown", HR.AMB_MARGIN or 0))
    elseif cmd == "switchcost" or cmd == "alertdist" then
        local n = tonumber(rest)
        local key, lo, hi = cmd == "switchcost" and "switchCost" or "alertDist", cmd == "switchcost" and 0 or 10, cmd == "switchcost" and 20 or 150
        if n then HR.db[key] = math.max(lo, math.min(hi, math.floor(n + 0.5))) end
        HR:Print(("%s: %d (%d to %d)."):format(cmd == "switchcost" and "Tracking switch cost of a mixed route (applies to the next route)" or "Tracking alert distance in yards", HR.db[key], lo, hi))
    elseif cmd == "switchauto" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.switchAuto = arg == "on" end
        HR:Print("Tracking switch on a mixed route: " .. (HR.db.switchAuto and "automatic" or "alert (click to switch)") .. " (/hr switchauto on|off).")
    elseif cmd == "nearest" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.nearest = arg == "on" end
        HR:Print("Nearest filled point as target: " .. (HR.db.nearest == false and "off" or "on") .. " (/hr nearest on|off): the route is recomputed from your position once that waypoint is reached; the database is never changed.")
    elseif cmd == "revive" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.revive = arg == "on" end
        local r = HR.route
        HR:Print(("Revive points outside the route: %s (/hr revive on|off), %d candidate(s) from the database, %d put back this route; the database is never changed."):format(
            HR.db.revive == false and "off" or "on", r and HR.ReviveCount(r) or 0, r and r.revivedCount or 0))
    elseif cmd == "merge" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then HR.db.mergeDuplicates = arg == "on" end
        local function total(cat)
            local n = 0
            for _, region in ipairs(HR:GetRegions(cat)) do
                for _, item in ipairs(HR:GetHerbs(region, cat)) do n = n + HR:CountPoints(region, item, cat) end
            end
            return n
        end
        HR:Print(("Merge of neighbouring points (within %.1f%% of the map): %s. Points now: %d herbs, %d ores. The data files are never changed."):format(
            HR.MERGE_TOL, HR.db.mergeDuplicates == true and "on" or "off", total("herbs"), total("ores")))
    elseif cmd == "button" then
        HR:ToggleSkipButton()
    elseif cmd == "map" then
        HR:OverlayTest()
    elseif cmd == "debug" then
        HR:DebugRegions()
        HR:OverlayStatus()
    elseif cmd == "tracking" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then
            HR.db.isolateTracking = arg == "on"
            if arg == "off" then HR:RestoreTracking() elseif HR.route then HR:IsolateTracking() end
            HR:TrackingStatus()
        elseif arg == "restore" then
            HR:RestoreTracking()
        else
            HR:TrackingStatus()
        end
    elseif cmd == "verify" then
        local arg = rest:lower()
        if arg == "probe" then return HR:VerifyProbeNow() end
        if arg == "scan" then return HR:VerifyScan() end
        local word, cat = arg:match("^(%a+)%s*(%a*)$")
        if word == "calibrate" then return HR:VerifyCalibrate(cat) end
        if word == "arming" then return HR:VerifyArming(cat) end
        if arg == "ahead" or arg:match("^ahead%s+%a+$") then return HR:VerifyAhead(arg:match("^ahead%s+(%a+)$")) end
        local opt, val = arg:match("^(%a+)%s*(%a*)$")
        if opt == "combat" then return HR:VerifyOption(opt, val) end
        if arg == "off" or arg == "report" or arg == "remove" then HR.db.verify = arg end
        HR:VerifyStatus()
    elseif cmd == "probe" then
        HR.Probe:Run(rest)
    elseif cmd == "setmap" then
        local region, id = rest:match("^(.-)%s*:%s*#?(%d+)$")
        local real = region and findRegion(region)
        if not real then
            HR:Print("Usage: /hr setmap <region>: <mapID>")
            return
        end
        HR.db.overrides[real] = tonumber(id)
        HR:BuildMaps()
        HR:Print(real .. " -> map " .. id)
    else
        local category = "herbs"
        local word, tail = msg:match("^%s*(%a+)%s+(.-)%s*$")
        if not word then word, tail = msg:match("^%s*(%a+)%s*$"), "" end
        word = word and word:lower()
        if word == "ores" or word == "ore" or word == "minerals" then
            category, msg = "ores", tail
        elseif word == "herbs" or word == "herb" then
            msg = tail
        end
        local what = category == "ores" and "ore" or "herb"
        local regionPart, herbPart = msg:match("^%s*(.-)%s*:%s*(.-)%s*$")
        if not regionPart then herbPart = msg end
        local region
        if regionPart and regionPart ~= "" and regionPart:lower() ~= "here" then
            local err
            region, err = findRegion(regionPart, category)
            if not region then
                HR:Print(err == "ambiguous" and ("Several regions match '" .. regionPart .. "'.") or ("Unknown region '" .. regionPart .. "'."))
                return
            end
        else
            region = HR:GetCurrentRegion()
            if not region then
                HR:Print(("Your current zone has no %s data. Use /hr %s<region>: <%ss>."):format(what, category == "ores" and "ores " or "", what))
                return
            end
        end
        local herbs, missing
        if herbPart:lower() == "all" then
            herbs, missing = HR:GetHerbs(region, category), {}
        else
            herbs, missing = findHerbs(region, splitList(herbPart), category)
        end
        if #missing > 0 then
            HR:Print("Not found in " .. HR.RegionLabel(region) .. ": " .. table.concat(missing, ", "))
        end
        if #herbs == 0 then return end
        HR:GenerateRoute(region, herbs, nil, category)
    end
end

SLASH_HERBROUTE1 = "/herbroute"
SLASH_HERBROUTE2 = "/hr"
SlashCmdList["HERBROUTE"] = function(msg)
    HR.replying = true
    local ok, err = pcall(handleSlash, msg)
    HR.replying = false
    if not ok then error(err, 0) end
end

function HR.MigrateDB(db)
    if not db.chatOffMigrated then
        db.chat = false
        db.chatOffMigrated = true
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, name)
    if name ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    HerbRouteDB = HerbRouteDB or {}
    for k, v in pairs(defaults) do
        if HerbRouteDB[k] == nil then HerbRouteDB[k] = copy(v) end
    end
    HR.db = HerbRouteDB
    HR.MigrateDB(HR.db)
    HR:OnLoaded()
end)

function HR:OnLoaded()
    self:InitRunner()
    self:InitOverlay()
    self:InitSkipButton()
    self:InitGather()
    self:InitStats()
    self:InitSessions()
end
