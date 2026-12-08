local addonName, HR = ...

local alert
local looping

local function hbdLib()
    return LibStub and LibStub("HereBeDragons-2.0", true)
end

local function yardsTo(r, p)
    local hbd = hbdLib()
    if not hbd then return nil end
    local px, py, pinst = hbd:GetPlayerWorldPosition()
    local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(p.x / 100, p.y / 100, r.mapID)
    if not px or not wx or inst ~= pinst then return nil end
    local dx, dy = px - wx, py - wy
    return math.sqrt(dx * dx + dy * dy)
end

local function build()
    local f = CreateFrame("Button", "HerbRouteSwitchAlert", UIParent)
    f:SetSize(430, 86)
    f:SetFrameStrata("DIALOG")
    local h = UIParent.GetHeight and UIParent:GetHeight()
    f:SetPoint("CENTER", UIParent, "TOP", 0, -(type(h) == "number" and h or 768) * 0.20)
    f:RegisterForClicks("LeftButtonUp")
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetColorTexture(0, 0, 0, 0.7)
    f.edges = {}
    for i = 1, 4 do
        local t = f:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1, 0.82, 0, 1)
        f.edges[i] = t
    end
    f.edges[1]:SetPoint("TOPLEFT"); f.edges[1]:SetPoint("TOPRIGHT"); f.edges[1]:SetHeight(2)
    f.edges[2]:SetPoint("BOTTOMLEFT"); f.edges[2]:SetPoint("BOTTOMRIGHT"); f.edges[2]:SetHeight(2)
    f.edges[3]:SetPoint("TOPLEFT"); f.edges[3]:SetPoint("BOTTOMLEFT"); f.edges[3]:SetWidth(2)
    f.edges[4]:SetPoint("TOPRIGHT"); f.edges[4]:SetPoint("BOTTOMRIGHT"); f.edges[4]:SetWidth(2)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.title:SetPoint("TOP", f, "TOP", 0, -10)
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.sub:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetPoint("BOTTOM", f, "BOTTOM", 0, 8)
    f.hint:SetText("Left-click to switch")
    f:SetScript("OnEnter", function(self) self.bg:SetColorTexture(0.28, 0.21, 0, 0.85) end)
    f:SetScript("OnLeave", function(self) self.bg:SetColorTexture(0, 0, 0, 0.7) end)
    f:SetScript("OnClick", function(self)
        if self.category then HR:SwitchTracking(self.category) end
        HR:MixedUpdate()
    end)
    f:Hide()
    return f
end

function HR.MixedAlert()
    return alert
end

local function showAlert(r, cat, p, d)
    if not alert then alert = build() end
    alert.category = cat
    alert.title:SetText("SWITCH TRACKING: " .. (cat == "ores" and "ORES" or "HERBS"))
    alert.sub:SetText(("%s  |  next point: %s%s"):format(HR:TrackingName(cat), p.herb, d and (", %d yd"):format(math.floor(d + 0.5)) or ""))
    alert:Show()
end

local function hideAlert()
    if alert and alert:IsShown() then alert:Hide() end
end

function HR:MixedUpdate()
    local r = self.route
    if not r or r.category ~= "both" or r.mode ~= "follow" or self.db.switchAuto then return hideAlert() end
    local p = r.points[r.index]
    if not p or not p.cat then return hideAlert() end
    if self:TrackingActive(p.cat) ~= false then return hideAlert() end
    local d = yardsTo(r, p)
    if d and d > (self.db.alertDist or 60) then return hideAlert() end
    showAlert(r, p.cat, p, d)
end

local function loop()
    if looping then return end
    looping = true
    local function tick()
        local r = HR.route
        if not r or r.category ~= "both" then looping = nil hideAlert() return end
        HR:MixedUpdate()
        C_Timer.After(1, tick)
    end
    C_Timer.After(1, tick)
end

-- The target changed: switch the tracking at once when it is automatic, else the alert follows the distance.
function HR:MixedPoint()
    local r = self.route
    if not r or r.category ~= "both" then return end
    local p = r.points[r.index]
    if self.db.switchAuto and p and p.cat and self:TrackingActive(p.cat) == false then
        self:SwitchTracking(p.cat)
    end
    loop()
    self:MixedUpdate()
end
