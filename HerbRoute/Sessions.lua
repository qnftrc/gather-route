local addonName, HR = ...

local MIN_SECONDS = 600
local KEEP_SECONDS = 7 * 86400
local ROW_H = 13
local VISIBLE = 15
local ROW_W = 228

local win
local view, filter, selected = "list", nil, nil

local LIST_COLS = {{2, 32, "LEFT"}, {36, 84, "LEFT"}, {122, 12, "LEFT"}, {136, 34, "RIGHT"}, {172, 54, "RIGHT"}}
local AVG_COLS = {{2, 94, "LEFT"}, {98, 24, "RIGHT"}, {124, 44, "RIGHT"}, {170, 56, "RIGHT"}}

local function settings()
    HR.db.sessionsWindow = HR.db.sessionsWindow or {}
    return HR.db.sessionsWindow
end

local function store()
    HR.db.sessions = HR.db.sessions or {}
    return HR.db.sessions
end

function HR.SessionEligible(snap)
    return snap ~= nil and (snap.duration or 0) >= MIN_SECONDS and (snap.gather or 0) + (snap.kills or 0) > 0
end

function HR:SessionsPurge()
    local keep, cutoff = {}, time() - KEEP_SECONDS
    for _, e in ipairs(store()) do
        if e.at >= cutoff then keep[#keep + 1] = e end
    end
    self.db.sessions = keep
end

local confirm

local function buildConfirm()
    confirm = CreateFrame("Frame", "HerbRouteSaveSessionFrame", UIParent, "BasicFrameTemplateWithInset")
    confirm:SetSize(230, 110)
    confirm:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    confirm:SetFrameStrata("DIALOG")
    confirm:SetClampedToScreen(true)
    if confirm.SetTitle then confirm:SetTitle("HerbRoute") elseif confirm.TitleText then confirm.TitleText:SetText("HerbRoute") end
    confirm.text = confirm:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    confirm.text:SetPoint("TOP", confirm, "TOP", 0, -34)
    confirm.text:SetText("Save this session?")
    confirm.detail = confirm:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    confirm.detail:SetPoint("TOP", confirm, "TOP", 0, -54)
    local function answer(text, x, save)
        local b = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
        b:SetSize(80, 22)
        b:SetPoint("BOTTOM", confirm, "BOTTOM", x, 14)
        b:SetText(text)
        b:SetScript("OnClick", function() HR:SessionsAnswer(save) end)
        return b
    end
    confirm.yes = answer("Yes", -45, true)
    confirm.no = answer("No", 45, false)
end

function HR.SessionsConfirm()
    return confirm
end

function HR:SessionsAnswer(save)
    local snap = self.db.pendingSession
    self.db.pendingSession = nil
    if confirm then confirm:Hide() end
    if save and snap then self:SessionsSave(snap) end
end

-- No answer (new route, reload): the session is kept.
function HR:SessionsFlush()
    if self.db.pendingSession then self:SessionsAnswer(true) end
end

function HR:SessionsAsk(snap)
    self:SessionsFlush()
    self.db.pendingSession = snap
    if not confirm then buildConfirm() end
    confirm.detail:SetText(("%s, %s, %s"):format(HR.RegionLabel(snap.region), HR.SessionMinutes(snap.duration), HR.SessionGold((snap.gather or 0) + (snap.kills or 0))))
    confirm:Show()
end

function HR:SessionsSave(snap)
    if not HR.SessionEligible(snap) then return false end
    local list = store()
    list[#list + 1] = snap
    self:SessionsPurge()
    self:UpdateSessions()
    return true
end

-- Sessions of the last 7 days, newest first, of one category (nil: both).
function HR.SessionsList(category)
    HR:SessionsPurge()
    local out = {}
    local list = store()
    for i = #list, 1, -1 do
        if not category or list[i].category == category then out[#out + 1] = list[i] end
    end
    return out
end

-- One entry per zone: sessions, mean duration, gold per hour (total gold over total time), best first.
function HR.SessionsAverage(category)
    local by, out = {}, {}
    for _, e in ipairs(HR.SessionsList(category)) do
        local a = by[e.region]
        if not a then
            a = {region = e.region, n = 0, time = 0, gold = 0, cats = {}}
            by[e.region] = a
            out[#out + 1] = a
        end
        a.n = a.n + 1
        a.time = a.time + e.duration
        a.gold = a.gold + (e.gather or 0) + (e.kills or 0)
        a.cats[e.category] = (a.cats[e.category] or 0) + e.duration
    end
    for _, a in ipairs(out) do
        a.avg = a.time / a.n
        a.perHour = a.gold / a.time * 3600
        a.category = "herbs"
        local best = -1
        for cat, secs in pairs(a.cats) do
            if secs > best or (secs == best and cat < a.category) then a.category, best = cat, secs end
        end
    end
    table.sort(out, function(x, y)
        if x.perHour ~= y.perHour then return x.perHour > y.perHour end
        return x.region < y.region
    end)
    return out
end

local function short(c)
    c = c or 0
    if c >= 10000 then return ("%dg"):format(math.floor(c / 10000 + 0.5)) end
    return ("%ds"):format(math.floor(c / 100 + 0.5))
end

local function minutes(sec)
    return ("%dm"):format(math.floor(sec / 60 + 0.5))
end

HR.SessionMinutes = minutes
HR.SessionGold = short

local function cells(i)
    local out
    if view == "list" then
        local rows = HR.SessionsList(filter)
        local e = rows[i]
        if not e then return nil end
        out = {date("%m/%d", e.at), HR.RegionLabel(e.region), e.category == "ores" and "O" or (e.category == "both" and "M" or "H"), minutes(e.duration), short((e.gather or 0) + (e.kills or 0))}
        local tip = {}
        for _, it in ipairs(e.items or {}) do tip[#tip + 1] = ("%s x%d"):format(it.name, it.count) end
        return out, e.region, e.category, table.concat(tip, ", "), e
    end
    local rows = HR.SessionsAverage(filter)
    local a = rows[i]
    if not a then return nil end
    return {HR.RegionLabel(a.region), tostring(a.n), minutes(a.avg), short(a.perHour) .. "/h"}, a.region, a.category
end

local function layout(row, cols)
    for i, fs in ipairs(row.cells) do
        local c = cols[i]
        fs:ClearAllPoints()
        if c then
            fs:SetPoint("LEFT", row, "LEFT", c[1], 0)
            fs:SetWidth(c[2])
            fs:SetJustifyH(c[3])
            fs:Show()
        else
            fs:Hide()
        end
    end
end

local function newRow(parent, kind)
    local row = CreateFrame(kind, nil, parent)
    row:SetSize(ROW_W, ROW_H)
    row.cells = {}
    for i = 1, 5 do
        local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        fs:SetWordWrap(false)
        row.cells[i] = fs
    end
    return row
end

local function counts(rows)
    return #rows == 1 and "1 session" or (#rows .. " sessions")
end

function HR.SessionsRowClick(row)
    if view == "list" and row.entry then HR.StatsView(row.entry) return end
    if view ~= "average" or not row.region then return end
    selected = {region = row.region, category = row.category}
    HR:UpdateSessions()
end

function HR:UpdateSessions()
    if not win or not win:IsShown() then return end
    local cols = view == "list" and LIST_COLS or AVG_COLS
    local head = view == "list" and {"Date", "Zone", "", "Time", "Gold"} or {"Zone", "#", "Avg", "Gold/h"}
    layout(win.header, cols)
    for i, fs in ipairs(win.header.cells) do fs:SetText(head[i] or "") end
    local total = view == "list" and #HR.SessionsList(filter) or #HR.SessionsAverage(filter)
    for i = 1, math.max(total, #win.rows) do
        local row = win.rows[i]
        if i <= total and not row then
            row = newRow(win.child, "Button")
            row:SetPoint("TOPLEFT", win.child, "TOPLEFT", 0, -(i - 1) * ROW_H)
            row.mark = row:CreateTexture(nil, "BACKGROUND")
            row.mark:SetAllPoints(row)
            row.mark:SetColorTexture(1, 0.82, 0, 0.25)
            row:SetScript("OnClick", function(self) HR.SessionsRowClick(self) end)
            row:SetScript("OnEnter", function(self)
                if self.tip and self.tip ~= "" and GameTooltip and GameTooltip.SetOwner then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(self.tip)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function() if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end end)
            win.rows[i] = row
        end
        if row then
            if i <= total then
                local c, region, category, tip, entry = cells(i)
                layout(row, cols)
                for k, fs in ipairs(row.cells) do fs:SetText(c[k] or "") end
                row.region, row.category, row.tip, row.entry = region, category, tip, entry
                row.mark:SetShown(view == "average" and selected ~= nil and selected.region == region and selected.category == category)
                row:Show()
            else
                row.region = nil
                row:Hide()
            end
        end
    end
    win.child:SetHeight(math.max(ROW_H * VISIBLE, ROW_H * total))
    win.empty:SetShown(total == 0)
    win.info:SetText(view == "list" and (counts(HR.SessionsList(filter)) .. ", click one for its stats") or "#: sessions in the zone, Avg: mean duration")
    win.useButton:SetShown(view == "average")
    win.useButton:SetEnabled(selected ~= nil)
    for name, b in pairs(win.viewButtons) do b:SetEnabled(name ~= view) end
    for name, b in pairs(win.filterButtons) do b:SetEnabled(not ((name == "all" and filter == nil) or name == filter)) end
end

local function setView(v)
    view = v
    settings().view = v
    HR:UpdateSessions()
end

local function setFilter(f)
    filter = f
    settings().filter = f or "all"
    selected = nil
    HR:UpdateSessions()
end

local function build()
    win = CreateFrame("Frame", "HerbRouteSessionsFrame", UIParent, "BasicFrameTemplateWithInset")
    win:SetSize(262, 354)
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
    win:SetScript("OnHide", function() settings().shown = false end)
    if win.SetTitle then win:SetTitle("HerbRoute Sessions") elseif win.TitleText then win.TitleText:SetText("HerbRoute Sessions") end
    local pos = settings().pos
    if pos then win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else win:SetPoint("CENTER", UIParent, "CENTER", 320, 0) end

    local function small(text, w, x, y, onClick)
        local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
        b:SetSize(w, 18)
        b:SetPoint("TOPLEFT", win, "TOPLEFT", x, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    win.viewButtons = {
        list = small("List", 60, 10, -28, function() setView("list") end),
        average = small("Average", 70, 74, -28, function() setView("average") end),
    }
    win.filterButtons = {
        all = small("All", 46, 10, -48, function() setFilter(nil) end),
        herbs = small("Herbs", 56, 60, -48, function() setFilter("herbs") end),
        ores = small("Ores", 50, 120, -48, function() setFilter("ores") end),
        both = small("Mixed", 56, 174, -48, function() setFilter("both") end),
    }
    win.header = newRow(win, "Frame")
    win.header:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -70)
    win.scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    win.scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -84)
    win.scroll:SetSize(ROW_W, ROW_H * VISIBLE)
    win.child = CreateFrame("Frame", nil, win.scroll)
    win.child:SetSize(ROW_W, ROW_H * VISIBLE)
    win.scroll:SetScrollChild(win.child)
    win.rows = {}
    win.empty = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.empty:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -90)
    win.empty:SetText("No session yet.")
    win.info = win:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    win.info:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -84 - ROW_H * VISIBLE - 8)
    win.useButton = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.useButton:SetSize(150, 20)
    win.useButton:SetPoint("BOTTOM", win, "BOTTOM", 0, 10)
    win.useButton:SetText("Use in main window")
    win.useButton:SetScript("OnClick", function()
        if selected then HR:UseZone(selected.region, selected.category) end
    end)
end

function HR:ToggleSessions(show)
    if not win then build() end
    if show == nil then show = not settings().shown end
    win:SetShown(show)
    settings().shown = show
    if show then self:UpdateSessions() end
end

function HR.SessionsWin()
    return win
end

function HR:InitSessions()
    local st = settings()
    view = st.view == "average" and "average" or "list"
    filter = (st.filter == "herbs" or st.filter == "ores" or st.filter == "both") and st.filter or nil
    self:SessionsFlush()
    self:SessionsPurge()
    if st.shown then self:ToggleSessions(true) end
end
