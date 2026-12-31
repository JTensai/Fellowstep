-- Fellowstep: Matrix
-- The "Fellowstep" window. Left (collapsible): every chain the group is on, each with a
-- little progress bar per player. Right: the selected chain drawn as a tree, top to bottom,
-- with a small class icon (or portrait) on each quest showing who is on it.

local _, QM = ...
local UI = QM.UI
local S = QM.Chains.S

local Matrix = {}
QM.Matrix = Matrix

-- Sizes at normal text size. applyScale() grows them with Options > Accessibility > Text Scale.
local WIDTH, HEIGHT = 1000, 600
local MIN_W, MIN_H = 820, 460
local LIST_WIDTH = 250
local NODE_W, NODE_H = 196, 46
local GAP_X, GAP_Y = 26, 40
local PAD = 24
local HUD_TOP = 8     -- room for the "earlier quests" pill at the top of the scrolling tree
local HEAD = 46       -- header band above the panels: chain title, legend, collapse button
local HUD_BOTTOM = 28 -- fixed catch-up line over the bottom
local AVATAR = 22
local TOP = 62        -- panels start this far below the window's top edge
local FOOT = 34       -- and stop this far above its bottom edge (footer buttons go there)
local PILL_H = 26

local function applyScale()
    local px = UI.Px
    local s = UI.TextScale()
    LIST_WIDTH = px(250)
    NODE_W, NODE_H = px(196), px(46)
    GAP_X, GAP_Y = px(26), px(40)
    HEAD = px(46)
    HUD_BOTTOM = px(28)
    AVATAR = math.floor(22 * (1 + (s - 1) * 0.5) + 0.5)
    TOP = 40 + px(22)
    FOOT = 12 + px(22)
    PILL_H = px(26)
    -- the window grows with the text too, but never past the screen
    local sw, sh = UIParent:GetWidth() or 1920, UIParent:GetHeight() or 1080
    WIDTH = math.min(px(1000), math.floor(sw * 0.95))
    HEIGHT = math.min(px(600), math.floor(sh * 0.9))
    MIN_W, MIN_H = math.min(px(820), WIDTH), math.min(px(460), HEIGHT)
end

local OTHER_CLASS = "Not for your class"
local pinnedChain -- a chain opened from elsewhere that nobody in the group is on yet
local frame, list, tree, detail
local selectedKey
local chains = {}

---------------------------------------------------------------------------
-- Status presentation
---------------------------------------------------------------------------
local LOOK = {
    [S.DONE]      = { icon = "DONE",      label = "Completed" },
    [S.ACTIVE]    = { icon = "ACTIVE",    label = "In progress" },
    [S.READY]     = { icon = "READY",     label = "Ready to turn in" },
    [S.AVAILABLE] = { icon = "AVAILABLE", label = "Can pick it up" },
    [S.LEVEL]     = { icon = "LEVEL",     label = "Needs level %d" },
    [S.BLOCKED]   = { icon = "BLOCKED",   label = "Not unlocked yet" },
    [S.OTHER]     = { icon = nil,         label = "Took the other option" },
    [S.SKIPPED]   = { icon = nil,         label = "Skipped (optional)" },
    [S.CLASS]     = { icon = nil,         label = "For another class" },
    [S.UNKNOWN]   = { icon = "UNKNOWN",   label = "Unknown" },
}

local function statusLabel(status, info)
    local look = LOOK[status] or LOOK[S.UNKNOWN]
    if status == S.LEVEL then return look.label:format(info and info.level or 0) end
    if status == S.BLOCKED and info and info.missingName then return "Needs " .. info.missingName .. " first" end
    return look.label
end

local function objectiveSummary(quest)
    if not quest or not quest.objectives then return nil end
    local parts = {}
    for _, o in ipairs(quest.objectives) do
        if o.need and o.need > 0 then parts[#parts + 1] = o.have .. "/" .. o.need end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "  ")
end

local function isFinished(status)
    return status == S.DONE or status == S.SKIPPED or status == S.OTHER or status == S.CLASS
end

local function isOnIt(status)
    return status == S.ACTIVE or status == S.READY
end

local function memberName(m)
    return m.isPlayer and "You" or QM.ShortName(m.name)
end

local function classColor(m)
    local classFile = QM.Party:ClassFile(m)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function coloredName(m)
    local r, g, b = classColor(m)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, memberName(m))
end

---------------------------------------------------------------------------
-- Cursor helpers
---------------------------------------------------------------------------
local function cursor()
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    return x / scale, y / scale
end

---------------------------------------------------------------------------
-- Vertical list scroller (chain list)
---------------------------------------------------------------------------
local function makeListScroller(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    s.child = CreateFrame("Frame", nil, s)
    s.child:SetSize(10, 10)
    s:SetScrollChild(s.child)
    s.pos, s.target = 0, 0
    s.track = s:CreateTexture(nil, "OVERLAY")
    s.thumb = s:CreateTexture(nil, "OVERLAY", nil, 1)
    local tc = { 1, 0.82, 0, 0.45 }
    s.track:SetColorTexture(1, 1, 1, 0.06)
    s.thumb:SetColorTexture(tc[1], tc[2], tc[3], tc[4])
    s.track:SetPoint("TOPRIGHT", 6, 0)
    s.track:SetPoint("BOTTOMRIGHT", 6, 0)
    s.track:SetWidth(3)
    s.thumb:SetWidth(3)

    function s:Range() return math.max(0, self.child:GetHeight() - self:GetHeight()) end
    function s:Apply(value)
        local range = self:Range()
        value = math.max(0, math.min(range, value))
        self.pos = value
        self:SetVerticalScroll(value)
        local visible = self:GetHeight()
        if range <= 0 or visible <= 0 then self.track:Hide(); self.thumb:Hide() return end
        self.track:Show(); self.thumb:Show()
        local size = math.max(20, visible * visible / (visible + range))
        self.thumb:SetHeight(size)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOP", self.track, "TOP", 0, -(visible - size) * (value / range))
    end
    function s:ScrollTo(value, instant)
        self.target = math.max(0, math.min(self:Range(), value))
        if instant then self:Apply(self.target) end
    end
    function s:BeginDrag()
        local _, y = cursor()
        self.drag = { start = y, from = self.pos, moved = false }
    end
    function s:EndDrag()
        local moved = self.drag and self.drag.moved
        self.drag = nil
        return moved
    end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta) self:ScrollTo(self.target - delta * 60) end)
    s:EnableMouse(true)
    s:SetScript("OnMouseDown", function(self) self:BeginDrag() end)
    s:SetScript("OnMouseUp", function(self) self:EndDrag() end)
    s:SetScript("OnUpdate", function(self, elapsed)
        if self.drag then
            if not IsMouseButtonDown("LeftButton") then self.drag = nil return end
            local _, y = cursor()
            local delta = y - self.drag.start
            if math.abs(delta) > 4 then self.drag.moved = true end
            self.target = math.max(0, math.min(self:Range(), self.drag.from + delta))
            self:Apply(self.target)
        elseif math.abs(self.target - self.pos) > 0.5 then
            self:Apply(self.pos + (self.target - self.pos) * math.min(1, elapsed * 14))
        end
    end)
    return s
end

Matrix.MakeListScroller = makeListScroller

---------------------------------------------------------------------------
-- Two-axis panning viewport (the tree). Drag to pan, wheel scrolls down,
-- Shift + wheel scrolls sideways. Edges fade where there's more to see.
---------------------------------------------------------------------------
local function setGradient(tex, orientation, fromAlpha, toAlpha)
    tex:SetColorTexture(1, 1, 1, 1)
    local ok = CreateColor and pcall(tex.SetGradient, tex, orientation,
        CreateColor(0, 0, 0, fromAlpha), CreateColor(0, 0, 0, toAlpha))
    if not ok then
        tex:SetColorTexture(0, 0, 0, math.max(fromAlpha, toAlpha) * 0.5)
    end
end

local function makeViewport(parent)
    local v = CreateFrame("ScrollFrame", nil, parent)
    v.child = CreateFrame("Frame", nil, v)
    v.child:SetSize(10, 10)
    v:SetScrollChild(v.child)
    v.x, v.y, v.tx, v.ty = 0, 0, 0, 0
    if v.SetClipsChildren then v:SetClipsChildren(true) end

    -- fades sit in a frame above the content so they cover it
    local over = CreateFrame("Frame", nil, parent)
    over:SetAllPoints(v)
    over:SetFrameLevel(v:GetFrameLevel() + 20)
    v.over = over
    local F = 22
    v.fadeTop = over:CreateTexture(nil, "OVERLAY")
    v.fadeTop:SetPoint("TOPLEFT"); v.fadeTop:SetPoint("TOPRIGHT"); v.fadeTop:SetHeight(F)
    setGradient(v.fadeTop, "VERTICAL", 0, 0.75)
    v.fadeBottom = over:CreateTexture(nil, "OVERLAY")
    v.fadeBottom:SetPoint("BOTTOMLEFT"); v.fadeBottom:SetPoint("BOTTOMRIGHT"); v.fadeBottom:SetHeight(F)
    setGradient(v.fadeBottom, "VERTICAL", 0.75, 0)
    v.fadeLeft = over:CreateTexture(nil, "OVERLAY")
    v.fadeLeft:SetPoint("TOPLEFT"); v.fadeLeft:SetPoint("BOTTOMLEFT"); v.fadeLeft:SetWidth(F)
    setGradient(v.fadeLeft, "HORIZONTAL", 0.75, 0)
    v.fadeRight = over:CreateTexture(nil, "OVERLAY")
    v.fadeRight:SetPoint("TOPRIGHT"); v.fadeRight:SetPoint("BOTTOMRIGHT"); v.fadeRight:SetWidth(F)
    setGradient(v.fadeRight, "HORIZONTAL", 0, 0.75)

    function v:RangeX() return math.max(0, self.child:GetWidth() - self:GetWidth()) end
    function v:RangeY() return math.max(0, self.child:GetHeight() - self:GetHeight()) end
    function v:Apply(x, y)
        local rx, ry = self:RangeX(), self:RangeY()
        x = math.max(0, math.min(rx, x))
        y = math.max(0, math.min(ry, y))
        self.x, self.y = x, y
        self:SetHorizontalScroll(x)
        self:SetVerticalScroll(y)
        self.fadeLeft:SetShown(x > 1)
        self.fadeRight:SetShown(x < rx - 1)
        self.fadeTop:SetShown(y > 1)
        self.fadeBottom:SetShown(y < ry - 1)
        if self.OnMoved then self:OnMoved() end
    end
    function v:ScrollTo(x, y, instant)
        self.tx = math.max(0, math.min(self:RangeX(), x))
        self.ty = math.max(0, math.min(self:RangeY(), y))
        if instant then self:Apply(self.tx, self.ty) end
    end
    function v:BeginDrag()
        local cx, cy = cursor()
        self.drag = { cx = cx, cy = cy, x = self.x, y = self.y, moved = false }
    end
    function v:EndDrag()
        local moved = self.drag and self.drag.moved
        self.drag = nil
        return moved
    end
    v:EnableMouseWheel(true)
    v:SetScript("OnMouseWheel", function(self, delta)
        if self.OnWheel then self:OnWheel() end
        if IsShiftKeyDown() then
            self:ScrollTo(self.tx - delta * 90, self.ty)
        else
            self:ScrollTo(self.tx, self.ty - delta * 70)
        end
    end)
    v:EnableMouse(true)
    v:SetScript("OnMouseDown", function(self) self:BeginDrag() end)
    v:SetScript("OnMouseUp", function(self) self:EndDrag() end)
    v:SetScript("OnUpdate", function(self, elapsed)
        if self.drag then
            if not IsMouseButtonDown("LeftButton") then self.drag = nil return end
            local cx, cy = cursor()
            local dx, dy = cx - self.drag.cx, cy - self.drag.cy
            if math.abs(dx) + math.abs(dy) > 4 then self.drag.moved = true end
            self.tx = math.max(0, math.min(self:RangeX(), self.drag.x - dx))
            self.ty = math.max(0, math.min(self:RangeY(), self.drag.y + dy))
            self:Apply(self.tx, self.ty)
        elseif math.abs(self.tx - self.x) > 0.5 or math.abs(self.ty - self.y) > 0.5 then
            local k = math.min(1, elapsed * 14)
            self:Apply(self.x + (self.tx - self.x) * k, self.y + (self.ty - self.y) * k)
        end
    end)
    return v
end

---------------------------------------------------------------------------
-- Avatars: class icon (or portrait) in a status-colored ring
---------------------------------------------------------------------------
local RING = {
    ACTIVE = { 0.35, 0.66, 1.00 },
    READY = { 1.00, 0.82, 0.00 },
    NEXT = { 0.55, 0.55, 0.55 },
}

local function circleMask(frame, texture)
    if not frame.CreateMaskTexture then return end
    local mask = frame:CreateMaskTexture()
    mask:SetAllPoints(texture)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    texture:AddMaskTexture(mask)
end

-- What a member has to do on a quest, with their counts: "- Kobold Vermin slain   3/8".
-- quest is their copy of the quest (nil when they don't have it yet).
local hoveredAvatar
local function addObjectiveLines(m, questID, quest, known)
    local labels = QM.Objectives:Get(questID)
    local objectives = quest and known and quest.objectives
    if objectives and #objectives > 0 then
        GameTooltip:AddLine(" ")
        for i, o in ipairs(objectives) do
            local label = labels and labels[i] or ("Objective " .. i)
            local count = (o.need and o.need > 0) and (o.have .. "/" .. o.need) or (o.done and "Done" or "")
            if o.done then
                GameTooltip:AddDoubleLine("- " .. label, count, 0.6, 0.6, 0.6, 0.25, 0.75, 0.3)
            else
                GameTooltip:AddDoubleLine("- " .. label, count, 1, 1, 1, 1, 1, 1)
            end
        end
        if not labels and QM.Objectives:Ask(m, questID) then
            GameTooltip:AddLine("Getting objective names...", 0.6, 0.6, 0.6)
        end
        return
    end
    if quest and not known then
        GameTooltip:AddLine("Counts unknown (no Fellowstep)", 0.6, 0.6, 0.6)
        return
    end
    if quest then return end
    -- not picked up yet: what the quest asks for
    if labels then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("To do:", 1, 0.82, 0)
        for _, label in ipairs(labels) do GameTooltip:AddLine("- " .. label, 1, 1, 1, true) end
        return
    end
    local text = QM.Chains.ObjectivesText and QM.Chains:ObjectivesText(questID)
    if text and text ~= "" then
        if #text > 180 then text = text:sub(1, 177) .. "..." end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true)
    end
end

-- names arrived while the tooltip is up: redraw it
QM:On("QM_OBJECTIVES", function(_, questID)
    local a = hoveredAvatar
    if a and a.questID == questID and a:IsVisible() and GameTooltip:IsOwned(a) then
        a:GetScript("OnEnter")(a)
    end
end)

local function createAvatar(parent)
    local a = CreateFrame("Button", nil, parent)
    a:SetSize(AVATAR, AVATAR)
    a.ring = a:CreateTexture(nil, "ARTWORK")
    a.ring:SetAllPoints()
    a.ring:SetColorTexture(1, 1, 1, 1)
    circleMask(a, a.ring)
    a.icon = a:CreateTexture(nil, "ARTWORK", nil, 1)
    a.icon:SetPoint("TOPLEFT", 2, -2)
    a.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    circleMask(a, a.icon)
    a:SetScript("OnEnter", function(self)
        if not self.member then return end
        local m = self.member
        hoveredAvatar = self
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(m.isPlayer and (QM.ShortName(m.name) .. " (you)") or QM.ShortName(m.name), classColor(m))
        local level = QM.Party:Level(m)
        local extra = m.fake and " · pretend player" or (not QM.Party:HasAddon(m) and " · no Fellowstep" or "")
        GameTooltip:AddLine(("Level %d%s"):format(level, extra), 0.8, 0.8, 0.8)
        if self.questID then
            if self.questName then GameTooltip:AddLine(self.questName, 1, 0.82, 0, true) end
            GameTooltip:AddLine(self.status or "", 1, 1, 1, true)
            addObjectiveLines(m, self.questID, self.quest, self.known)
        else
            GameTooltip:AddLine(self.text or "", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    a:SetScript("OnLeave", function() hoveredAvatar = nil; GameTooltip:Hide() end)
    -- let clicks and drags fall through to the node
    a:SetScript("OnMouseDown", function(self) if self:GetParent().OnMouseDownPass then self:GetParent():OnMouseDownPass() end end)
    a:SetScript("OnClick", function(self) local n = self:GetParent(); if n.OnClickPass then n:OnClickPass() end end)
    return a
end

local function paintAvatar(a, m, kind)
    a.member = m
    local c = RING[kind] or RING.NEXT
    a.ring:SetVertexColor(c[1], c[2], c[3], 1)
    local unit = m.unit
    if QM.char.portraits and unit and not m.fake and UnitExists and UnitExists(unit) and SetPortraitTexture then
        SetPortraitTexture(a.icon, unit)
        a.icon:SetTexCoord(0, 1, 0, 1)
    else
        local classFile = QM.Party:ClassFile(m)
        local coords = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
        if coords then
            a.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            a.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        elseif classFile then
            a.icon:SetTexture("Interface\\Icons\\ClassIcon_" .. classFile:sub(1, 1) .. classFile:sub(2):lower())
            a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        else
            a.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
    end
    local faded = kind == "NEXT"
    a.icon:SetDesaturated(faded)
    a:SetAlpha(faded and 0.7 or 1)
end

---------------------------------------------------------------------------
-- Detail popup (opens when you click a quest)
---------------------------------------------------------------------------
local function buttonTip(button, title, text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tipTitle or title, 1, 1, 1)
        GameTooltip:AddLine(self.tipText or text, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function createDetail()
    detail = UI.Panel(frame, "FellowstepStepDetail")
    detail:SetSize(UI.Px(300), 200)
    detail:SetFrameStrata("DIALOG")
    detail:EnableMouse(true)
    detail.title = UI.Text(detail, "name")
    detail.title:SetPoint("TOPLEFT", 14, -14)
    detail.title:SetPoint("RIGHT", -32, 0)
    detail.meta = UI.Text(detail, "muted")
    detail.meta:SetPoint("TOPLEFT", detail.title, "BOTTOMLEFT", 0, -4)
    detail.meta:SetPoint("RIGHT", -14, 0)
    detail.body = UI.Text(detail, "small")
    detail.body:SetPoint("TOPLEFT", detail.meta, "BOTTOMLEFT", 0, -8)
    detail.body:SetPoint("RIGHT", -14, 0)
    detail.body:SetWordWrap(true)
    detail.body:SetJustifyV("TOP")
    detail.body:SetSpacing(3)

    detail.waypoint = UI.Button(detail, "Mark Quest Giver on Map", 272, 22, "primary")
    buttonTip(detail.waypoint, "Mark Quest Giver on Map",
        "Puts a map pin on the person who gives this quest and turns on the arrow that points you there.")
    detail.tell = UI.Button(detail, "Tell Party Where to Get It", 272, 22)
    buttonTip(detail.tell, "Tell Party Where to Get It",
        "Posts the quest giver's name and a clickable map pin in party chat.")
    detail.share = UI.Button(detail, "Share Quest with Party", 272, 22)
    buttonTip(detail.share, "Share Quest with Party",
        "Opens this quest in your quest log with its Share button highlighted. The game only lets you click that button yourself.")
    detail.text = UI.Button(detail, "Show Quest Text", 272, 22)
    buttonTip(detail.text, "Show Quest Text",
        "Opens the quest's description and objectives beside this window, from your quest log or a party member's. Ctrl-click a quest does the same.")
    detail.close = UI.CloseButton(detail)
    detail.close:SetPoint("TOPRIGHT", 0, 0)
    detail:Hide()

    -- close when you click anywhere else
    QM:RegisterEvent("GLOBAL_MOUSE_DOWN", function()
        if not detail:IsShown() then return end
        if detail:IsMouseOver() then return end
        if detail.anchor and detail.anchor:IsMouseOver() then return end
        detail:Hide()
    end)
end

---------------------------------------------------------------------------
-- Frame construction
---------------------------------------------------------------------------
local function applyCollapse()
    local collapsed = QM.char.listCollapsed
    list:SetShown(not collapsed)
    tree:ClearAllPoints()
    local top = -TOP
    -- the tree panel starts HEAD lower than the list, leaving room for its title row above it
    if collapsed then
        tree:SetPoint("TOPLEFT", 10, top - HEAD)
    else
        tree:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, -HEAD)
    end
    tree:SetPoint("BOTTOMRIGHT", -10, FOOT)
    tree.collapse:SetText(collapsed and ">>" or "<<")
end

---------------------------------------------------------------------------
-- Tabs under the window: Quest Chains / Catch Up
---------------------------------------------------------------------------
local TABS = { { key = "chains", text = "Quest Chains" }, { key = "catchup", text = "Catch Up" } }

local function currentTab()
    return QM.char.matrixTab == "catchup" and "catchup" or "chains"
end

local function applyTab()
    local catchup = currentTab() == "catchup"
    if frame.tabsNative and PanelTemplates_SetTab then
        pcall(PanelTemplates_SetTab, frame, catchup and 2 or 1)
    else
        for i, t in ipairs(frame.tabs) do
            if t.LockHighlight then
                if (i == 2) == catchup then t:LockHighlight() else t:UnlockHighlight() end
            end
        end
    end
    if catchup then
        list:Hide()
        tree:Hide()
        tree.collapse:Hide()
        frame.status:Hide()
        if detail then detail:Hide() end
        frame.hint:SetText("Click a quest for a waypoint  ·  Ctrl-click for quest text")
    else
        tree:Show()
        tree.collapse:Show()
        frame.status:Show()
        frame.hint:SetText(frame.chainHint)
        applyCollapse()
    end
    QM.CatchUp:SetShown(catchup)
end

local function createTabs()
    frame.tabs = {}
    for i, def in ipairs(TABS) do
        local t, template = UI.CreateFrame("Button", frame:GetName() .. "Tab" .. i, frame,
            { "PanelTabButtonTemplate", "CharacterFrameTabButtonTemplate", "UIPanelButtonTemplate" })
        frame.tabsNative = template ~= "UIPanelButtonTemplate"
        -- newer tab art sits a few pixels apart; the older art overlaps
        local modern = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("uiframe-tab-left") ~= nil
        t:SetID(i)
        t:SetText(def.text)
        if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, t, 0) end
        if (t:GetWidth() or 0) < 40 then t:SetSize(UI.Px(110), UI.Px(24)) end
        if i == 1 then
            t:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 2)
        else
            t:SetPoint("LEFT", frame.tabs[i - 1], "RIGHT", (modern and frame.tabsNative) and 3 or -16, 0)
        end
        t:SetScript("OnClick", function()
            QM.char.matrixTab = def.key
            if PlaySound and SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB then pcall(PlaySound, SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            applyTab()
            Matrix:Refresh(true)
        end)
        frame.tabs[i] = t
    end
    frame.Tabs = frame.tabs
    if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, frame, #TABS) end
end

local function createFrame()
    applyScale()
    frame = UI.Window("FellowstepFrame", "Fellowstep", WIDTH, HEIGHT, "Interface\\AddOns\\Fellowstep\\Media\\IconRound256")
    frame.OnMoved = function(self)
        local point, _, relPoint, x, y = self:GetPoint(1)
        QM.char.matrixPoint = { point, relPoint, x, y }
    end
    local p = QM.char.matrixPoint
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
    frame:SetScript("OnHide", function()
        if detail then detail:Hide() end
        QM.QuestText:Hide()
    end)

    local top = -TOP

    frame.gear = UI.IconButton(frame, "Interface\\Buttons\\UI-OptionsButton", 18, "Fellowstep settings")
    frame.gear:SetPoint("TOPRIGHT", -30, -3)
    frame.gear:SetFrameLevel(frame:GetFrameLevel() + 10)
    frame.gear:SetScript("OnClick", function() QM:Fire("QM_OPEN_SETTINGS") end)

    -- left: chain list
    list = UI.Inset(frame)
    list:SetPoint("TOPLEFT", 10, top)
    list:SetPoint("BOTTOMLEFT", 10, FOOT)
    list:SetWidth(LIST_WIDTH)
    list.label = UI.Text(list, "header")
    list.label:SetPoint("TOPLEFT", 12, -10)
    list.label:SetText("Party Quest Chains")
    list.label:SetTextColor(1, 0.82, 0)
    list.labelLine = list:CreateTexture(nil, "ARTWORK")
    list.labelLine:SetPoint("LEFT", list, "LEFT", 8, 0)
    list.labelLine:SetPoint("RIGHT", list, "RIGHT", -8, 0)
    list.labelLine:SetPoint("TOP", list.label, "BOTTOM", 0, -6)
    list.labelLine:SetHeight(1)
    list.labelLine:SetColorTexture(1, 0.82, 0, 0.3)
    -- search: filters the list by chain or quest name
    local ok, box = pcall(CreateFrame, "EditBox", "FellowstepSearchBox", list, "SearchBoxTemplate")
    if not ok then box = CreateFrame("EditBox", "FellowstepSearchBox", list, "InputBoxTemplate") end
    box:SetHeight(UI.Px(20))
    box:SetPoint("TOPLEFT", list.label, "BOTTOMLEFT", 4, -12)
    box:SetPoint("RIGHT", list, "RIGHT", -10, 0)
    box:SetAutoFocus(false)
    if type(box.Instructions) == "table" and box.Instructions.SetText then box.Instructions:SetText("Search quests") end
    box:HookScript("OnTextChanged", function(self)
        local text = (self:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        local filter = text ~= "" and text or nil
        if filter == list.filter then return end
        list.filter = filter
        if list.scroll then Matrix:Refresh() end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    list.search = box

    -- status filters: tick to show only those chains; none ticked shows all
    local filters = CreateFrame("Frame", nil, list)
    filters:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -2)
    filters:SetPoint("RIGHT", list, "RIGHT", -8, 0)
    filters:SetHeight(UI.Px(22))
    local FILTERS = {
        { key = "behind", label = "Behind", color = UI.C.red, tip = "Chains where you're behind someone in the group." },
        { key = "same", label = "Same", color = UI.C.green, tip = "Chains where everyone is on the same step." },
        { key = "ahead", label = "Ahead", color = UI.C.blue, tip = "Chains where someone else is behind you." },
    }
    local prev
    for _, f in ipairs(FILTERS) do
        local key = f.key
        local c = UI.Check(filters, f.label,
            function() return QM.char.listFilters and QM.char.listFilters[key] end,
            function(v)
                local t = QM.char.listFilters or {}
                t[key] = v or nil
                QM.char.listFilters = t
                Matrix:Refresh()
            end)
        c:SetSize(UI.Px(20), UI.Px(20))
        c.label:SetFontObject(UI.Font("small"))
        c.label:SetPoint("LEFT", c, "RIGHT", 1, 0)
        c.label:SetTextColor(f.color[1], f.color[2], f.color[3])
        c:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Show: " .. f.label, 1, 1, 1)
            GameTooltip:AddLine(f.tip, nil, nil, nil, true)
            GameTooltip:AddLine("Tick more than one to see either. Untick all to see every chain.", 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        if prev then
            c:SetPoint("LEFT", prev.label, "RIGHT", 10, 0)
        else
            c:SetPoint("LEFT", filters, "LEFT", 0, 0)
        end
        prev = c
    end
    list.filters = filters

    list.empty = UI.Text(list, "muted")
    list.empty:SetPoint("TOPLEFT", filters, "BOTTOMLEFT", 4, -8)
    list.empty:SetPoint("RIGHT", -14, 0)
    list.empty:SetWordWrap(true)
    list.empty:Hide()

    list.scroll = makeListScroller(list)
    list.scroll:SetPoint("TOPLEFT", filters, "BOTTOMLEFT", -4, -2)
    list.scroll:SetPoint("BOTTOMRIGHT", -12, 6)
    list.scroll.child:SetWidth(LIST_WIDTH - 18)
    list.rows, list.headers = {}, {}

    -- right: tree panel
    tree = frame.Inset

    -- The whole tree panel is the scrollable area. The chain title, legend and collapse button
    -- sit in the header band above it; the pills and catch-up line float on a layer over it.
    local edge = 4 -- keep scrolled nodes inside the panel's beveled edge
    tree.box = CreateFrame("Frame", nil, tree)
    tree.box:SetPoint("TOPLEFT", edge, -edge)
    tree.box:SetPoint("BOTTOMRIGHT", -edge, edge)

    tree.view = makeViewport(tree.box)
    tree.view:SetAllPoints(tree.box)
    tree.view.OnMoved = function()
        if detail and detail:IsShown() and tree.view.drag and tree.view.drag.moved then detail:Hide() end
    end
    tree.view.OnWheel = function() if detail then detail:Hide() end end
    tree.nodes, tree.lines = {}, {}

    local hud = CreateFrame("Frame", nil, tree)
    hud:SetAllPoints(tree.box)
    hud:SetFrameLevel(tree.view.over:GetFrameLevel() + 5)
    tree.hud = hud
    -- soft dark band behind the fixed catch-up line so it reads over nodes
    local bottomShade = hud:CreateTexture(nil, "BACKGROUND")
    bottomShade:SetPoint("BOTTOMLEFT"); bottomShade:SetPoint("BOTTOMRIGHT"); bottomShade:SetHeight(HUD_BOTTOM + 4)
    setGradient(bottomShade, "VERTICAL", 0.8, 0)

    -- the same red game button as the footer buttons, raised so nothing on the window sits over it
    tree.collapse = UI.Button(frame, "<<", 32, 22)
    tree.collapse:SetPoint("BOTTOMLEFT", tree, "TOPLEFT", 0, 11)
    tree.collapse:SetFrameLevel(tree:GetFrameLevel() + 30)
    tree.collapse:RegisterForClicks("LeftButtonUp")
    tree.collapse:SetScript("OnClick", function()
        QM.char.listCollapsed = not QM.char.listCollapsed
        applyCollapse()
        Matrix:Refresh()
    end)
    tree.collapse:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(QM.char.listCollapsed and "Show the chain list" or "Hide the chain list", 1, 1, 1)
        GameTooltip:AddLine("Gives the quest tree more room.", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    tree.collapse:SetScript("OnLeave", function() GameTooltip:Hide() end)

    tree.title = UI.Text(tree, "title")
    -- centred over the chain area; equal side margins leave room for the button and party icons
    tree.title:SetPoint("TOPLEFT", tree, "TOPLEFT", UI.Px(150), HEAD - 6)
    tree.title:SetPoint("TOPRIGHT", tree, "TOPRIGHT", -UI.Px(150), HEAD - 6)
    tree.title:SetJustifyH("CENTER")
    tree.title:SetWordWrap(false)
    tree.subtitle = UI.Text(tree, "muted")
    tree.subtitle:SetPoint("TOPLEFT", tree.title, "BOTTOMLEFT", 0, -4)
    tree.subtitle:SetPoint("TOPRIGHT", tree.title, "BOTTOMRIGHT", 0, -4)
    tree.subtitle:SetJustifyH("CENTER")

    -- party legend, top right: who's who
    tree.legend = CreateFrame("Frame", nil, tree)
    tree.legend:SetPoint("BOTTOMRIGHT", tree, "TOPRIGHT", -2, 10)
    tree.legend:SetSize(UI.Px(200), AVATAR)
    tree.legend.avatars = {}

    tree.message = UI.Text(hud, "body")
    tree.message:SetPoint("CENTER", tree.box, "CENTER")
    tree.message:SetWordWrap(true)
    tree.message:SetWidth(UI.Px(420))
    tree.message:SetJustifyH("CENTER")

    -- "N earlier / N more" notes at the top and bottom of a condensed chain
    local function makePill(point, y)
        local pill = UI.InsetBox("Frame", hud, { 1, 1, 1, 0.08 })
        pill:SetSize(UI.Px(280), PILL_H)
        pill:SetPoint(point, tree.box, point, 0, y)
        UI.InsideBevel(UI.Fill(pill, { 0, 0, 0, 0.7 }, "BACKGROUND", -1), 2)
        pill.text = UI.Text(pill, "small")
        pill.text:SetPoint("CENTER")
        pill:EnableMouse(true)
        pill:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Condensed chain", 1, 1, 1)
            GameTooltip:AddLine("Only the quests your group is working on are shown. Turn off \"Condense quest chains\" in settings to see the whole chain.", 1, 0.82, 0, true)
            GameTooltip:Show()
        end)
        pill:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pill:Hide()
        return pill
    end
    tree.pill = makePill("TOP", -HUD_TOP)
    tree.morePill = makePill("BOTTOM", 6)

    tree.catchup = UI.Text(hud, "small")
    tree.catchup:SetPoint("BOTTOMLEFT", 14 - edge, 10 - edge)
    tree.catchup:SetPoint("RIGHT", -14, 0)

    frame.status = UI.Button(frame, "Tell Party Status", 150, 22)
    frame.status:SetScript("OnClick", function() Matrix:TellStatus() end)
    buttonTip(frame.status, "Tell Party Status",
        "Posts how far each person is in this chain to party chat, for example \"Kel 3/6, Toma 4/6\".")

    frame.settings = UI.Button(frame, "Settings", 96, 22)
    -- footer row centred both ways: Settings in the middle of the band between the inset
    -- panels (bottom at 34) and the frame's bottom border, the other two either side of it
    frame.settings:SetPoint("BOTTOM", frame, "BOTTOM", -UI.Px(5), 9) -- -5: side buttons are 140 and 150 wide
    frame.status:SetPoint("LEFT", frame.settings, "RIGHT", 6, 0)
    frame.settings:SetScript("OnClick", function() QM:Fire("QM_OPEN_SETTINGS") end)
    buttonTip(frame.settings, "Settings",
        "Stick Together alerts, test mode, the minimap button and more.")

    -- switch to the new Trail view (and remember it, so /fs opens that next time)
    frame.trail = UI.Button(frame, "Trail View", 100, 22)
    frame.trail:SetPoint("LEFT", frame.status, "RIGHT", 6, 0)
    frame.trail:SetScript("OnClick", function()
        if not QM.Trail then return end
        QM.char.trailView = true
        frame:Hide()
        QM.Trail:Open()
        QM:Fire("QM_SETTINGS_CHANGED")
    end)
    buttonTip(frame.trail, "Trail View",
        "Switches to the new at-a-glance window: every chain as a trail with your party standing on it. It opens from /fs and the minimap button from then on.")

    frame.testToggle = UI.Button(frame, "Toggle Test Mode", 140, 22)
    frame.testToggle:SetPoint("RIGHT", frame.settings, "LEFT", -6, 0)
    frame.testToggle:SetScript("OnClick", function()
        QM.Test:SetOn(not QM.Test:IsOn())
        QM:Fire("QM_SETTINGS_CHANGED")
    end)
    buttonTip(frame.testToggle, "Toggle Test Mode",
        "Fills your group with pretend players built from your own quests, so you can try everything solo. Click again to remove them.")

    -- how-to line in the empty band under the title bar
    frame.hint = UI.Text(frame, "label")
    frame.hint:SetPoint("TOPLEFT", 70, -36)
    frame.hint:SetPoint("RIGHT", frame, "RIGHT", -60, 0)
    frame.chainHint = "Click a quest for options  ·  Ctrl-click for quest text  ·  Drag to pan  ·  Mouse wheel scrolls (Shift for sideways)"
    frame.hint:SetText(frame.chainHint)

    -- resize grip, bottom right
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H, math.max(1800, WIDTH), math.max(1200, HEIGHT))
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
    end
    local grip = CreateFrame("Button", "FellowstepResizeGrip", frame)
    grip:SetSize(20, 20)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameStrata("DIALOG")
    grip:EnableMouse(true)
    local function gripTexture(layer, file, alpha)
        local t = grip:CreateTexture(nil, layer)
        t:SetAllPoints()
        t:SetTexture(file)
        if not t:GetTexture() then
            -- art missing on this client: draw a small gold corner instead
            t:SetColorTexture(1, 0.82, 0, alpha)
        end
        return t
    end
    grip.normal = gripTexture("ARTWORK", "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up", 0.5)
    grip.highlight = gripTexture("HIGHLIGHT", "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight", 0.3)
    local function stopSizing()
        if not grip.sizing then return end
        grip.sizing = false
        grip:SetScript("OnUpdate", nil)
        frame:StopMovingOrSizing()
        QM.char.matrixSize = { frame:GetWidth(), frame:GetHeight() }
        frame.OnMoved(frame)
        Matrix:Refresh()
    end
    grip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        self.sizing = true
        frame:StartSizing("BOTTOMRIGHT")
        -- stop even if the button is released somewhere else
        self:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then stopSizing() end
        end)
    end)
    grip:SetScript("OnMouseUp", stopSizing)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to resize", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- re-lay the tree while resizing (a few times a second, not every frame)
    local pending = false
    frame:SetScript("OnSizeChanged", function()
        if pending or not frame:IsShown() then return end
        pending = true
        C_Timer.After(0.1, function()
            pending = false
            if frame:IsShown() and currentTab() == "chains" then Matrix:RefreshTree(false) end
        end)
    end)
    local size = QM.char.matrixSize
    if size and size[1] and size[2] then frame:SetSize(math.max(size[1], MIN_W), math.max(size[2], MIN_H)) end

    createDetail()
    applyCollapse()

    local catchup = QM.CatchUp:Create(frame)
    catchup:SetPoint("TOPLEFT", 10, -TOP)
    catchup:SetPoint("BOTTOMRIGHT", -10, FOOT)
    createTabs()
    applyTab()
end

---------------------------------------------------------------------------
-- Chain list
---------------------------------------------------------------------------
local function chainSummary(chain)
    local members = QM.Chains:MembersFor(chain)
    local playerOut = not QM.Chains:CanDo(chain, members[1])
    -- counts: finished quests. positions: finished quests plus a half for a quest in the
    -- log, so "has it" vs "hasn't picked it up" reads as out of sync, not both as zero.
    local statuses, counts, positions = {}, {}, {}
    local unknown = false
    for mi, m in ipairs(members) do
        statuses[mi] = {}
        local count, position = 0, 0
        for si, step in ipairs(chain.steps) do
            local status = QM.Chains:Status(chain, step, m)
            statuses[mi][si] = status
            if isFinished(status) then count = count + 1; position = position + 1 end
            if isOnIt(status) then position = position + 0.5 end
            if status == S.UNKNOWN then unknown = true end
        end
        counts[mi], positions[mi] = count, position
    end
    local top = 0
    for mi, c in ipairs(positions) do
        if not (playerOut and members[mi].isPlayer) then top = math.max(top, c) end
    end
    -- per-member detail for the hover preview
    local people, anyBehind = {}, false
    for mi, m in ipairs(members) do
        local p = { member = m, count = counts[mi], addon = QM.Party:HasAddon(m) }
        if playerOut and m.isPlayer then
            p.notForYou = true
        elseif positions[mi] < top and p.addon then
            p.behind = math.ceil(top - positions[mi]); anyBehind = true
        end
        for si, step in ipairs(chain.steps) do
            local st = statuses[mi][si]
            if isOnIt(st) then p.where = "On " .. (step.name or "?") break end
            if st == S.LEVEL and step.requiredLevel then
                p.where = ("Needs level %d for %s"):format(step.requiredLevel, step.name or "?")
                p.stuck, p.needLevel = true, step.requiredLevel
                break
            end
            if st == S.BLOCKED then
                p.where = "Needs an earlier quest for " .. (step.name or "?")
                p.stuck = true
                break
            end
            if not isFinished(st) then p.where = "Next: " .. (step.name or "?") break end
        end
        p.where = p.where or "Finished"
        people[mi] = p
    end
    -- Say what's actually going on. Someone who can't take the next quest yet (level,
    -- an earlier quest) isn't "behind" in a way they can fix right now, so say why instead.
    local flag, flagColor
    local grey = UI.C.muted or { 0.6, 0.6, 0.6 }
    local me = people[1]
    local behind, stuck = {}, {}
    for _, p in ipairs(people) do
        if p.behind then
            if p.stuck then stuck[#stuck + 1] = p else behind[#behind + 1] = p end
        end
    end
    if me and me.behind and me.stuck then
        flag, flagColor = me.needLevel and ("You need level %d"):format(me.needLevel) or "You need an earlier quest", grey
    elseif me and me.behind then
        flag, flagColor = "You're behind", UI.C.red
    elseif #behind > 0 then
        flag, flagColor = #behind == 1 and (QM.ShortName(behind[1].member.name) .. " is behind") or "Others are behind", UI.C.blue or { 0.35, 0.65, 1 }
    elseif #stuck > 0 then
        local p = stuck[1]
        local who = #stuck == 1 and QM.ShortName(p.member.name) or "Others"
        flag, flagColor = (#stuck == 1 and p.needLevel) and ("%s needs level %d"):format(who, p.needLevel) or (who .. " can't take it yet"), grey
    elseif unknown then
        flag, flagColor = "Checking...", grey
    elseif #members - (playerOut and 1 or 0) < 2 then
        flag = nil
    else
        flag, flagColor = "Same step", UI.C.green
    end
    -- Where you stand, for the list filters: by position alone, so "you need level 17"
    -- still counts as behind and "Bigbob can't take it yet" still counts as you ahead.
    local kind
    if unknown or not flag then
        kind = nil
    elseif me and me.behind then
        kind = "behind"
    elseif #behind > 0 or #stuck > 0 then
        kind = "ahead"
    else
        kind = "same"
    end
    return statuses, flag, flagColor, people, kind
end

-- Hover preview for a chain in the list: where everyone is, before you click it.
local function showChainTooltip(row)
    local chain, people = row.chain, row.people
    if not chain then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(chain.title, 1, 0.82, 0)
    local count = ("%d %s"):format(#chain.steps, #chain.steps == 1 and "quest" or "quests")
    GameTooltip:AddLine(chain.zoneName and (chain.zoneName .. " · " .. count) or count, 0.7, 0.7, 0.7)
    local first = chain.steps[1]
    if first and first.name and first.name ~= chain.title then
        GameTooltip:AddLine("Starts with " .. first.name, 0.7, 0.7, 0.7)
    end
    if people and #people > 0 then
        GameTooltip:AddLine(" ")
        for _, p in ipairs(people) do
            local right
            if p.notForYou then
                right = "|cff999999not for your class|r"
            elseif not p.addon and not p.member.isPlayer then
                right = "|cff999999no addon|r"
            else
                right = ("%d/%d · %s"):format(p.count, #chain.steps, p.where)
                if p.behind then right = right .. (" |cffff6655(-%d)|r"):format(p.behind) end
            end
            GameTooltip:AddDoubleLine(coloredName(p.member), right, 1, 1, 1, 1, 1, 1)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to show this chain", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function listRow(index)
    local row = list.rows[index]
    if row then return row end
    local content = list.scroll.child
    row = CreateFrame("Button", nil, content)
    row:SetWidth(LIST_WIDTH - 18)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    row.sel:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    row.sel:SetBlendMode("ADD")
    row.sel:SetVertexColor(1, 0.82, 0, 0.45)
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    -- compact: the name on one line (the hover shows it in full), then the per-player grid
    -- with the level range and sync note beside it
    row.name = UI.Text(row, "name")
    row.name:SetPoint("TOPLEFT", 8, -4)
    row.name:SetWidth(LIST_WIDTH - 18 - 16)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.grid = CreateFrame("Frame", nil, row)
    row.grid:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.grid:SetSize(10, 4)
    row.meta = UI.Text(row, "muted")
    row.meta:SetPoint("LEFT", row.grid, "RIGHT", 8, 0)
    row.meta:SetJustifyH("LEFT")
    -- the sync note sits against the right edge so every row's note lines up
    row.flag = UI.Text(row, "muted")
    row.flag:SetPoint("LEFT", row.meta, "RIGHT", 6, 0)
    row.flag:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.flag:SetJustifyH("RIGHT")
    row.segments = {}
    -- Share / Ask button for this chain (see shareInfo)
    row.action = UI.Button(row, "Share", 46, 18)
    row.action:SetPoint("TOPRIGHT", -4, -2)
    row.action:SetFrameLevel(row:GetFrameLevel() + 3)
    row.action:SetScript("OnClick", function(self)
        local a = self.info
        if not a then return end
        if a.give then
            UI.ShareQuest(a.give.id)
        elseif a.ask then
            QM.Comm:AskToShare(a.ask.holder.name, a.ask.id)
            QM:Print(("asked %s to share %s."):format(QM.ShortName(a.ask.holder.name), a.ask.name or "the quest"))
        end
        C_Timer.After(2, function() Matrix:Refresh() end)
    end)
    row.action:SetScript("OnEnter", function(self)
        local a = self.info
        if not a then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if a.give then
            local names = {}
            for _, m in ipairs(a.give.to) do names[#names + 1] = QM.ShortName(m.name) end
            GameTooltip:SetText("Share " .. (a.give.name or "quest"), 1, 0.82, 0)
            GameTooltip:AddLine("Can take it now: " .. table.concat(names, ", "), 1, 1, 1, true)
            if a.giveCount > 1 then GameTooltip:AddLine(("%d quests in this chain to share; click again for the next."):format(a.giveCount), 0.7, 0.7, 0.7, true) end
        else
            GameTooltip:SetText("Ask for " .. (a.ask.name or "quest"), 1, 0.82, 0)
            GameTooltip:AddLine(("%s has it and you can take it now. Pops up a Share button on their screen."):format(QM.ShortName(a.ask.holder.name)), 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    row.action:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.action:Hide()
    row:SetScript("OnMouseDown", function() list.scroll:BeginDrag() end)
    row:SetScript("OnEnter", showChainTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if list.scroll:EndDrag() then return end
        selectedKey = self.key
        if pinnedChain and pinnedChain.key ~= self.key then pinnedChain = nil end
        if detail then detail:Hide() end
        Matrix:Refresh(true)
    end)
    list.rows[index] = row
    return row
end

-- One thin bar per player, one segment per quest. Kept narrow so the level and sync note
-- fit beside it.
local GRID_MAX = 104
local function drawSegments(row, statuses, stepCount)
    for _, t in ipairs(row.segments) do t:Hide() end
    local width = UI.Px(GRID_MAX)
    local segW = math.max(2, math.min(UI.Px(10), math.floor((width - (stepCount - 1)) / math.max(1, stepCount))))
    local barH, gap = 3, 1
    local barsH = math.max(1, #statuses * (barH + gap) - gap)
    -- at least as tall as the note beside it, with the bars centred
    local gridH = math.max(barsH, math.ceil(row.meta:GetStringHeight() or 10), math.ceil(row.flag:GetStringHeight() or 10))
    local top = math.floor((gridH - barsH) / 2)
    row.grid:SetSize(stepCount * (segW + 1) - 1, gridH)
    local k = 0
    for mi, memberStatuses in ipairs(statuses) do
        for si = 1, stepCount do
            k = k + 1
            local t = row.segments[k]
            if not t then
                t = row:CreateTexture(nil, "ARTWORK")
                row.segments[k] = t
            end
            local c = UI.SegmentColor(memberStatuses[si])
            t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
            t:SetSize(segW, barH)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", row.grid, "TOPLEFT", (si - 1) * (segW + 1), -top - (mi - 1) * (barH + gap))
            t:Show()
        end
    end
end

-- Zone header in the chain list: click to fold that zone's chains away.
local function zoneHeader(index, content)
    local h = list.headers[index]
    if h then return h end
    h = CreateFrame("Button", nil, content)
    h:SetSize(LIST_WIDTH - 18, UI.Px(20))
    h.toggle = h:CreateTexture(nil, "ARTWORK")
    h.toggle:SetSize(14, 14)
    h.toggle:SetPoint("LEFT", 4, 0)
    h.text = UI.Text(h, "small")
    h.text:SetPoint("LEFT", h.toggle, "RIGHT", 4, 0)
    h.text:SetPoint("RIGHT", -6, 0)
    h.text:SetJustifyH("LEFT")
    h.text:SetTextColor(0.85, 0.85, 0.85) -- soft white, so it doesn't read as another yellow title
    local line = h:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT", 4, 0)
    line:SetPoint("BOTTOMRIGHT", -4, 0)
    line:SetHeight(1)
    line:SetColorTexture(0.55, 0.42, 0.24, 0.5)
    local hl = h:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    h:SetScript("OnMouseDown", function() list.scroll:BeginDrag() end)
    h:SetScript("OnClick", function(self)
        if list.scroll:EndDrag() then return end
        if self.zone == OTHER_CLASS then
            QM.char.showOtherClass = not QM.char.showOtherClass or nil
        else
            local closed = QM.char.collapsedZones
            closed[self.zone] = not closed[self.zone] or nil
        end
        Matrix:RefreshList()
    end)
    h:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.zone == OTHER_CLASS then
            GameTooltip:SetText("Class quests your character can't take", 1, 1, 1)
            GameTooltip:AddLine("Here so you can still see where the rest of the group is on them.", 0.8, 0.8, 0.8, true)
        else
            GameTooltip:SetText(QM.char.collapsedZones[self.zone] and "Click to show this zone's chains" or "Click to hide this zone's chains", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    list.headers[index] = h
    return h
end

--- What can be shared in this chain right now.
--- give: a quest you have that a party member can take now and doesn't have.
--- ask: a quest a party member has that you can take now.
local function shareInfo(chain)
    local members = QM.Chains:MembersFor(chain)
    local me = members[1]
    local gives, asks = {}, {}
    for _, step in ipairs(chain.steps) do
        local id = step.id
        if QM.Log.active[id] then
            local pushable = not C_QuestLog.IsPushableQuest or C_QuestLog.IsPushableQuest(id)
            if pushable then
                local to = {}
                for _, m in ipairs(members) do
                    if not m.isPlayer and QM.Chains:Status(chain, step, m) == S.AVAILABLE then to[#to + 1] = m end
                end
                if #to > 0 then gives[#gives + 1] = { id = id, name = step.name, to = to } end
            end
        elseif me and QM.Chains:Status(chain, step, me) == S.AVAILABLE then
            for _, m in ipairs(members) do
                if not m.isPlayer and not m.fake and QM.Party:HasAddon(m) and QM.Party:GetQuest(m, id) then
                    asks[#asks + 1] = { id = id, name = step.name, holder = m }
                    break
                end
            end
        end
    end
    if #gives == 0 and #asks == 0 then return nil end
    return { give = gives[1], ask = asks[1], giveCount = #gives, askCount = #asks }
end

--- Does a chain match the search text? Chain title or any quest in it.
local function matchesFilter(chain, filter)
    if not filter then return true end
    if (chain.title or ""):lower():find(filter, 1, true) then return true end
    for _, step in ipairs(chain.steps) do
        if (step.name or ""):lower():find(filter, 1, true) then return true end
    end
    return false
end

local function groupChains()
    local all = QM.Chains:ForGroup()
    if pinnedChain then
        local present = false
        for _, c in ipairs(all) do if c.key == pinnedChain.key then present = true end end
        if not present then table.insert(all, pinnedChain) end
    end
    for _, chain in ipairs(all) do QM.Chains:AskAbout(chain) end
    local filter = list and list.filter
    if not filter then return all end
    local out = {}
    for _, chain in ipairs(all) do
        if matchesFilter(chain, filter) then out[#out + 1] = chain end
    end
    return out
end

function Matrix:RefreshList()
    chains = groupChains()
    -- chains you can't do (another class's quests) go last, under their own folded header
    local mine, notMine = {}, {}
    local me = QM.Party:Members()[1]
    for _, chain in ipairs(chains) do
        chain.otherClass = (me and not QM.Chains:CanDo(chain, me)) or nil
        if chain.otherClass then notMine[#notMine + 1] = chain else mine[#mine + 1] = chain end
    end
    for _, chain in ipairs(notMine) do mine[#mine + 1] = chain end
    -- status filters (Behind / Same / Ahead): none ticked shows everything
    local want = QM.char.listFilters
    local filtering = want and (want.behind or want.same or want.ahead) or false
    local summaries, kept = {}, {}
    for _, chain in ipairs(mine) do
        local statuses, flag, flagColor, people, kind = chainSummary(chain)
        if not filtering or (kind and want[kind]) or (pinnedChain and chain.key == pinnedChain.key) then
            summaries[chain] = { statuses, flag, flagColor, people }
            kept[#kept + 1] = chain
        end
    end
    chains = kept
    local anyFilter = list.filter ~= nil or filtering
    if list.empty then
        local msg = ""
        if list.filter then
            msg = ("No party quests match \"%s\"."):format(list.filter)
        elseif filtering then
            msg = "No chains match the ticked filters."
        end
        list.empty:SetText(msg)
        list.empty:SetShown(anyFilter and #chains == 0)
    end
    local content = list.scroll.child
    for _, r in ipairs(list.rows) do r:Hide() end
    for _, h in ipairs(list.headers) do h:Hide() end

    local members = QM.Party:Members()
    local y, ri, hi = 0, 0, 0
    local lastZone
    local found = false
    QM.char.collapsedZones = QM.char.collapsedZones or {}
    local closed = QM.char.collapsedZones
    local zoneCount = {}
    local function zoneOf(chain) return chain.otherClass and OTHER_CLASS or (chain.zoneName or "?") end
    local zoneGive, zoneAsk, shares = {}, {}, {}
    for _, chain in ipairs(chains) do
        local z = zoneOf(chain)
        zoneCount[z] = (zoneCount[z] or 0) + 1
        local info = not chain.otherClass and shareInfo(chain) or nil
        shares[chain] = info
        if info then
            zoneGive[z] = (zoneGive[z] or 0) + info.giveCount
            zoneAsk[z] = (zoneAsk[z] or 0) + info.askCount
        end
        if chain.key == selectedKey then found = true end
    end
    for _, chain in ipairs(chains) do
        local zone = zoneOf(chain)
        if zone ~= lastZone then
            lastZone = zone
            hi = hi + 1
            local h = zoneHeader(hi, content)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y)
            h.zone = zone
            local extra = ""
            if (zoneGive[zone] or 0) > 0 then extra = extra .. ("  |cff40c040%d to share|r"):format(zoneGive[zone]) end
            if (zoneAsk[zone] or 0) > 0 then extra = extra .. ("  |cff59a6ff%d for you|r"):format(zoneAsk[zone]) end
            h.text:SetText(("%s (%d)%s"):format(zone, zoneCount[zone], extra))
            local isFolded = closed[zone]
            if zone == OTHER_CLASS then isFolded = not QM.char.showOtherClass end
            h.toggle:SetTexture(isFolded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
            h:Show()
            y = y + UI.Px(21)
        end
        local folded = closed[zone]
        if zone == OTHER_CLASS then folded = not QM.char.showOtherClass end
        if folded and not anyFilter then
            -- zone folded away: skip its chains
        else
        ri = ri + 1
        local row = listRow(ri)
        local s = summaries[chain]
        local statuses, flag, flagColor, people = s[1], s[2], s[3], s[4]
        row.key = chain.key
        row.chain, row.people = chain, people
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        local info = shares[chain]
        row.action.info = info
        if info then
            row.action:SetText(info.give and "Share" or "Ask")
            row.action:Show()
        else
            row.action:Hide()
        end
        -- leave room for the button so the name wraps rather than running under it
        row.name:SetWidth(LIST_WIDTH - 18 - 16 - (info and (row.action:GetWidth() + 4) or 0))
        row.name:SetText(chain.title)
        local title = UI.QuestTitleColor()
        row.name:SetTextColor(title[1], title[2], title[3])
        local levels = chain.minLevel and (chain.minLevel == chain.maxLevel and ("Lv %d"):format(chain.minLevel) or ("Lv %d-%d"):format(chain.minLevel, chain.maxLevel)) or nil
        row.meta:SetText(levels or "")
        row.flag:SetText(flag or "")
        if flag then row.flag:SetTextColor(flagColor[1], flagColor[2], flagColor[3]) end
        drawSegments(row, statuses, #chain.steps)
        local nameH = math.max(UI.Px(12), row.name:GetStringHeight() or 12)
        local besideH = row.grid:GetHeight()
        local thisHeight = 4 + nameH + 4 + besideH + 5
        row:SetHeight(thisHeight)
        row.sel:SetShown(chain.key == selectedKey)
        row:Show()
        y = y + thisHeight + 1
        end
    end
    content:SetHeight(math.max(10, y))
    list.scroll:Apply(list.scroll.pos)
    if not found then
        selectedKey = chains[1] and chains[1].key or nil
        for _, r in ipairs(list.rows) do r.sel:SetShown(r:IsShown() and r.key == selectedKey) end
        return true
    end
end

local function selectedChain()
    for _, c in ipairs(chains) do
        if c.key == selectedKey then return c end
    end
    return nil
end

---------------------------------------------------------------------------
-- Tree
---------------------------------------------------------------------------
local function createNode(canvas)
    local n = CreateFrame("Button", nil, canvas)
    n:SetSize(NODE_W, NODE_H)
    UI.CellBackground(n)
    local hl = UI.InsideBevel(n:CreateTexture(nil, "HIGHLIGHT"))
    hl:SetTexture("Interface\\Buttons\\UI-Listbox-Highlight")
    hl:SetBlendMode("ADD")
    n.icon = UI.StatusIcon(n, 18)
    n.icon:SetPoint("LEFT", 8, 0)
    n.name = UI.Text(n, "quest")
    n.name:SetPoint("TOPLEFT", 32, -8)
    n.name:SetPoint("RIGHT", -8, 0)
    n.meta = UI.Text(n, "muted")
    n.meta:SetPoint("TOPLEFT", n.name, "BOTTOMLEFT", 0, -3)
    n.meta:SetPoint("RIGHT", -8, 0)
    n.avatars = {}
    n:RegisterForClicks("LeftButtonUp")
    function n:OnMouseDownPass() tree.view:BeginDrag() end
    function n:OnClickPass()
        if tree.view:EndDrag() then return end -- that was a drag, not a click
        if IsControlKeyDown() and self.step then
            if detail then detail:Hide() end
            QM.QuestText:Toggle(self.step.id, self.step.name, frame)
            return
        end
        if self.external then
            Matrix:ShowChainFor(self.external)
            return
        end
        if detail:IsShown() and detail.anchor == self then detail:Hide() return end
        Matrix:ShowDetail(self)
    end
    n:SetScript("OnMouseDown", n.OnMouseDownPass)
    n:SetScript("OnClick", n.OnClickPass)
    n:SetScript("OnEnter", function(self)
        if not self.step then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.step.name, 1, 0.82, 0)
        for _, row in ipairs(self.rows or {}) do
            GameTooltip:AddDoubleLine(coloredName(row.member), row.text, 1, 1, 1, 1, 1, 1)
        end
        if self.external then
            GameTooltip:AddLine("Part of a different quest chain. It has to be done before the quest it points to.", 0.55, 0.75, 1, true)
            GameTooltip:AddLine("Click to open that chain", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine("Click for options", 0.6, 0.6, 0.6)
        end
        GameTooltip:AddLine("Ctrl-click to read the quest text", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    n:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return n
end

local function getLine(i, canvas)
    local l = tree.lines[i]
    if l == false then return nil end
    if not l then
        if not canvas.CreateLine then tree.lines[i] = false return nil end
        l = canvas:CreateLine(nil, "BACKGROUND")
        l:SetThickness(3)
        tree.lines[i] = l
    end
    return l
end

local function hideTree()
    for _, n in ipairs(tree.nodes) do n:Hide() end
    for _, l in ipairs(tree.lines) do if l then l:Hide() end end
    tree.pill:Hide()
    tree.morePill:Hide()
    tree.morePill:SetPoint("BOTTOM", tree.box, "BOTTOM", 0, 6) -- hugs the bottom unless a catch-up line needs the space
    tree.catchup:SetText("")
end

local function message(text)
    tree.title:SetText("")
    tree.subtitle:SetText("")
    tree.message:SetText(text)
    tree.view:Hide()
    for _, a in ipairs(tree.legend.avatars) do a:Hide() end
end

local function drawLegend(members)
    local x = 0
    for i = #members, 1, -1 do
        local m = members[i]
        local a = tree.legend.avatars[i]
        if not a then
            a = createAvatar(tree.legend)
            tree.legend.avatars[i] = a
        end
        a:SetSize(AVATAR + 4, AVATAR + 4)
        a:ClearAllPoints()
        a:SetPoint("TOPRIGHT", -x, 0)
        paintAvatar(a, m, "ACTIVE")
        a.ring:SetVertexColor(classColor(m))
        a.text = "Small icons on each quest show where this player is."
        a:Show()
        x = x + AVATAR + 8
    end
    for i = #members + 1, #tree.legend.avatars do tree.legend.avatars[i]:Hide() end
end

function Matrix:RefreshTree(jump)
    hideTree()
    tree.message:SetText("")
    if QM.Chains.failed then return message(QM.Chains.failed) end
    if not QM.Chains.ready then return message("Reading quest data. This takes a few seconds after logging in.") end
    local chain = selectedChain()
    if not chain then
        return message("No quests yet. Chains show up here as soon as anyone in your group picks up a quest.\n\nPlaying solo? Turn on test mode in settings to see it with pretend players.")
    end
    tree.view:Show()

    -- you, plus everyone who can do this chain (class quests leave the others out)
    local members = QM.Chains:MembersFor(chain)
    drawLegend(members)

    tree.title:SetText(chain.title)
    local title = UI.QuestTitleColor()
    tree.title:SetTextColor(title[1], title[2], title[3])
    local levels = ""
    if chain.minLevel then
        levels = chain.minLevel == chain.maxLevel and (" · Level %d"):format(chain.minLevel) or (" · Level %d-%d"):format(chain.minLevel, chain.maxLevel)
    end
    tree.subtitle:SetText(("%s · %d %s%s"):format(chain.zoneName, #chain.steps, #chain.steps == 1 and "quest" or "quests", levels))

    -- ask anyone with the addon what they've completed in this chain
    local ids = {}
    for _, step in ipairs(chain.steps) do
        ids[#ids + 1] = step.id
        for _, p in ipairs(step.preGroup) do ids[#ids + 1] = p end
        for _, p in ipairs(step.preSingle) do ids[#ids + 1] = p end
        for _, x in ipairs(step.exclusive) do ids[#ids + 1] = x end
    end
    QM.Party:RequestCompleted(ids)

    -- everyone's status on every step
    local grid = {}
    local reachedDepth = -1
    for _, step in ipairs(chain.steps) do
        local row = { all = true, any = false }
        for mi, m in ipairs(members) do
            local status, info = QM.Chains:Status(chain, step, m)
            row[mi] = { status = status, info = info }
            if not isFinished(status) then row.all = false end
            if isOnIt(status) or status == S.DONE then row.any = true end
        end
        grid[step.id] = row
        if row.any then reachedDepth = math.max(reachedDepth, step.depth or 0) end
    end

    -- which steps to draw
    local condense = QM.char.condense == true
    local hideSpoilers = QM.char.hideSpoilers ~= false
    local frontier = math.max(reachedDepth, 0)
    local visible, hiddenDone, hiddenAhead = {}, 0, 0
    local spoiler = {}
    for _, step in ipairs(chain.steps) do
        local row = grid[step.id]
        local ahead = (step.depth or 0) > frontier and not row.any
        local show = true
        if condense and row.all and #members > 0 then
            show = false
            hiddenDone = hiddenDone + 1
        elseif condense and ahead then
            show = false
            hiddenAhead = hiddenAhead + 1
        elseif ahead and hideSpoilers then
            spoiler[step.id] = true
        end
        if show then visible[#visible + 1] = step end
    end

    if hiddenDone > 0 then
        tree.pill.text:SetText(("%d earlier %s finished by everyone"):format(hiddenDone, hiddenDone == 1 and "quest" or "quests"))
        tree.pill:Show()
    end
    if hiddenAhead > 0 then
        tree.morePill.text:SetText(("%d more %s ahead"):format(hiddenAhead, hiddenAhead == 1 and "quest" or "quests"))
        tree.morePill:Show()
    end
    if #visible == 0 then
        tree.message:SetText(hiddenDone > 0 and "Everyone has finished this chain." or "Nothing to show yet.")
        tree.view.child:SetSize(10, 10)
        tree.view:Apply(0, 0)
        return
    end

    -- layout: one row per depth, rows packed so hidden depths leave no gaps
    local depths, byDepth = {}, {}
    for _, step in ipairs(visible) do
        local d = step.depth or 0
        if not byDepth[d] then byDepth[d] = {}; depths[#depths + 1] = d end
        table.insert(byDepth[d], step)
    end
    table.sort(depths)
    local pos = {}
    local widest = 0
    for _, d in ipairs(depths) do widest = math.max(widest, #byDepth[d]) end
    local viewW = tree.view:GetWidth()
    if not viewW or viewW < 100 then viewW = (frame:GetWidth() or WIDTH) - (QM.char.listCollapsed and 40 or LIST_WIDTH + 46) end
    local contentW = math.max(viewW, widest * (NODE_W + GAP_X) - GAP_X + PAD * 2)
    local topPad = HUD_TOP + (tree.pill:IsShown() and PAD + PILL_H + 4 or PAD)
    for r, d in ipairs(depths) do
        local rowSteps = byDepth[d]
        -- order by where their parents sit, so lines cross as little as possible
        for _, step in ipairs(rowSteps) do
            local sum, n = 0, 0
            for _, pid in ipairs(step.parents or {}) do
                if pos[pid] then sum = sum + pos[pid].x; n = n + 1 end
            end
            step.sortX = n > 0 and sum / n or step.id
        end
        table.sort(rowSteps, function(a, b)
            if a.sortX ~= b.sortX then return a.sortX < b.sortX end
            return a.id < b.id
        end)
        local rowW = #rowSteps * (NODE_W + GAP_X) - GAP_X
        local x0 = (contentW - rowW) / 2
        for i, step in ipairs(rowSteps) do
            pos[step.id] = { x = x0 + (i - 1) * (NODE_W + GAP_X), y = topPad + (r - 1) * (NODE_H + GAP_Y) }
        end
    end
    -- quests from other chains that a step here needs first: a row above, linked in blue
    local outside = {}
    for _, o in ipairs(QM.Chains:OutsidePrereqs(chain)) do
        if pos[o.child] then outside[#outside + 1] = o end
    end
    if #outside > 0 then
        for _, step in ipairs(visible) do pos[step.id].y = pos[step.id].y + NODE_H + GAP_Y end
        table.sort(outside, function(a, b) return pos[a.child].x < pos[b.child].x end)
        local rowW = #outside * (NODE_W + GAP_X) - GAP_X
        if rowW + PAD * 2 > contentW then contentW = rowW + PAD * 2 end
        local x0 = (contentW - rowW) / 2
        for i, o in ipairs(outside) do
            o.x, o.y = x0 + (i - 1) * (NODE_W + GAP_X), topPad
        end
    end
    local rowsH = (#depths + (#outside > 0 and 1 or 0)) * (NODE_H + GAP_Y) - GAP_Y
    local contentH = topPad + rowsH + PAD + HUD_BOTTOM + (tree.morePill:IsShown() and PILL_H + 4 or 0)
    local canvas = tree.view.child
    canvas:SetSize(contentW, contentH)

    -- nodes
    local focus
    local nodeFor = {}
    for i, step in ipairs(visible) do
        local n = tree.nodes[i]
        if not n then
            n = createNode(canvas)
            tree.nodes[i] = n
        end
        nodeFor[step.id] = n
        n.external = nil
        local p = pos[step.id]
        n:ClearAllPoints()
        n:SetPoint("TOPLEFT", canvas, "TOPLEFT", p.x, -p.y)
        local row = grid[step.id]
        n.step, n.chain = step, chain
        n:EnableMouse(not spoiler[step.id])
        if spoiler[step.id] then
            -- a future quest: the box is there, but nothing about it
            UI.PaintCell(n, "SPOILER")
            n.icon:Hide()
            n.name:SetText("?")
            local mc = UI.C.muted
            n.name:SetTextColor(mc[1], mc[2], mc[3])
            n.meta:SetText("Later in the chain")
            n.rows = nil
            for _, a in ipairs(n.avatars) do a:Hide() end
            n:Show()
        else
        local mine = row[1] and row[1].status or S.UNKNOWN
        UI.PaintCell(n, mine)
        local look = LOOK[mine] or LOOK[S.UNKNOWN]
        n.icon:SetKind(look.icon)
        n.name:SetText(step.name)
        local tc = isFinished(mine) and UI.C.muted or UI.QuestTitleColor()
        n.name:SetTextColor(tc[1], tc[2], tc[3])
        local tags = {}
        local lvText = QM.Chains.LevelText(step)
        if lvText then tags[#tags + 1] = lvText end
        if step.breadcrumbFor then tags[#tags + 1] = "Optional" end
        if step.pickOne then tags[#tags + 1] = "Pick one" end
        local dBefore, dInside = QM.Chains:DungeonInfo(step.id)
        if dInside then tags[#tags + 1] = "|cffc79bffDungeon|r"
        elseif dBefore then tags[#tags + 1] = "|cffc79bffDungeon prereq|r" end
        if mine == S.ACTIVE and row[1].info and row[1].info.quest then
            local o = objectiveSummary(row[1].info.quest)
            if o then tags[#tags + 1] = o end
        elseif mine ~= S.UNKNOWN then
            tags[#tags + 1] = statusLabel(mine, row[1].info)
        end
        n.meta:SetText(table.concat(tags, " · "))
        n.step, n.chain = step, chain

        -- avatars for everyone who is on this step, or could start it next
        n.rows = {}
        local shown = 0
        for mi, m in ipairs(members) do
            local cell = row[mi]
            local text = statusLabel(cell.status, cell.info)
            if isOnIt(cell.status) and cell.info and cell.info.quest then
                if cell.info.objectivesKnown then
                    local o = objectiveSummary(cell.info.quest)
                    if o then text = text .. " " .. o end
                else
                    text = text .. " (count unknown)"
                end
            end
            n.rows[#n.rows + 1] = { member = m, text = text }
            local kind
            if cell.status == S.READY then kind = "READY"
            elseif cell.status == S.ACTIVE then kind = "ACTIVE"
            elseif (cell.status == S.AVAILABLE or cell.status == S.LEVEL) then kind = "NEXT" end
            if kind then
                shown = shown + 1
                local a = n.avatars[shown]
                if not a then
                    a = createAvatar(n)
                    n.avatars[shown] = a
                end
                a:SetFrameLevel(n:GetFrameLevel() + 3)
                a:ClearAllPoints()
                a:SetPoint("CENTER", n, "BOTTOMRIGHT", -12 - (shown - 1) * (AVATAR - 4), 1)
                paintAvatar(a, m, kind)
                a.text = (kind == "NEXT" and "Next up: " or "") .. text
                a.questID, a.questName = step.id, step.name
                a.status = kind == "NEXT" and ("Next up: " .. statusLabel(cell.status, cell.info)) or statusLabel(cell.status, cell.info)
                a.quest = cell.info and cell.info.quest
                a.known = cell.info and cell.info.objectivesKnown
                a:Show()
            end
            if m.isPlayer and not focus and (isOnIt(cell.status) or cell.status == S.AVAILABLE) then focus = step.id end
        end
        for k = shown + 1, #n.avatars do n.avatars[k]:Hide() end
        n:Show()
        end
    end

    -- connecting lines
    local li = 0
    for _, step in ipairs(visible) do
        for _, pid in ipairs(step.parents or {}) do
            local from, to = nodeFor[pid], nodeFor[step.id]
            if from and to then
                li = li + 1
                local l = getLine(li, canvas)
                if l then
                    l:SetStartPoint("BOTTOM", from, 0, 0)
                    l:SetEndPoint("TOP", to, 0, 0)
                    local myChild = grid[step.id][1] and grid[step.id][1].status
                    local myParent = grid[pid][1] and grid[pid][1].status
                    if myChild and isFinished(myChild) then
                        l:SetColorTexture(0.25, 0.75, 0.30, 0.9)
                    elseif myParent and isFinished(myParent) then
                        l:SetColorTexture(1, 0.82, 0, 0.8)
                    else
                        l:SetColorTexture(0.5, 0.5, 0.5, 0.5)
                    end
                    l:Show()
                end
            end
        end
    end

    -- outside prerequisite nodes
    for oi, o in ipairs(outside) do
        local i = #visible + oi
        local n = tree.nodes[i]
        if not n then
            n = createNode(canvas)
            tree.nodes[i] = n
        end
        n:ClearAllPoints()
        n:SetPoint("TOPLEFT", canvas, "TOPLEFT", o.x, -o.y)
        n:EnableMouse(true)
        n.external, n.chain = o.id, nil
        n.step = { id = o.id, name = o.name }
        UI.PaintCell(n, "LINKED")
        local mineDone = QM.Party:IsCompleted(members[1], o.id)
        n.icon:SetKind(mineDone and "DONE" or (QM.Log.active[o.id] and "ACTIVE" or "BLOCKED"))
        n.name:SetText(o.name)
        local lc = UI.C.linked or { 0.55, 0.75, 1 }
        n.name:SetTextColor(lc[1], lc[2], lc[3])
        n.meta:SetText("From another chain · needed for this one")
        n.rows = {}
        local shown = 0
        for _, m in ipairs(members) do
            local done = QM.Party:IsCompleted(m, o.id)
            local q = QM.Party:GetQuest(m, o.id)
            local text = done and "Completed" or (q and "In progress") or (done == false and "Not done yet") or "Unknown"
            n.rows[#n.rows + 1] = { member = m, text = text }
            if q then
                shown = shown + 1
                local a = n.avatars[shown]
                if not a then a = createAvatar(n); n.avatars[shown] = a end
                a:SetFrameLevel(n:GetFrameLevel() + 3)
                a:ClearAllPoints()
                a:SetPoint("CENTER", n, "BOTTOMRIGHT", -12 - (shown - 1) * (AVATAR - 4), 1)
                paintAvatar(a, m, "ACTIVE")
                a.text = text
                local _, known = QM.Party:GetQuest(m, o.id)
                a.questID, a.questName, a.status, a.quest, a.known = o.id, o.name, text, q, known
                a:Show()
            end
        end
        for k = shown + 1, #n.avatars do n.avatars[k]:Hide() end
        n:Show()
        local to = nodeFor[o.child]
        if to then
            li = li + 1
            local l = getLine(li, canvas)
            if l then
                l:SetStartPoint("BOTTOM", n, 0, 0)
                l:SetEndPoint("TOP", to, 0, 0)
                l:SetColorTexture(lc[1], lc[2], lc[3], 0.7)
                l:Show()
            end
        end
    end

    if jump then
        local p = focus and pos[focus]
        local vw, vh = tree.view:GetWidth() or viewW, tree.view:GetHeight() or 300
        if p then
            -- center on your current quest; near either end it settles at the top or bottom
            tree.view:ScrollTo(p.x + NODE_W / 2 - vw / 2, p.y + NODE_H / 2 - vh / 2, true)
        else
            tree.view:ScrollTo((contentW - vw) / 2, 0, true)
        end
    else
        tree.view:Apply(tree.view.x, tree.view.y)
    end

    -- a nudge to help the person furthest behind
    for _, step in ipairs(chain.steps) do
        local row = grid[step.id]
        for mi, m in ipairs(members) do
            if not m.isPlayer and row[mi].status == S.AVAILABLE then
                local loc = QM.Chains:StarterLocation(step)
                local gold = UI.Hex(UI.C.gold)
                tree.catchup:SetText(("%sCatch %s up:|r pick up %s%s."):format(gold, QM.ShortName(m.name), step.name,
                    loc and loc.name and (" from " .. loc.name .. (loc.areaName and (" in " .. loc.areaName) or "")) or ""))
                tree.morePill:SetPoint("BOTTOM", tree.box, "BOTTOM", 0, HUD_BOTTOM)
                return
            end
        end
    end
end

function Matrix:Refresh(jump)
    if not frame or not frame:IsShown() then return end
    if currentTab() == "catchup" then
        QM.CatchUp:Refresh()
        return
    end
    local changedSelection
    if not QM.char.listCollapsed then
        changedSelection = self:RefreshList()
    else
        chains = groupChains()
        if not selectedChain() then selectedKey = chains[1] and chains[1].key; changedSelection = true end
    end
    self:RefreshTree(jump or changedSelection)
    frame.testToggle.tipText = QM.Test:IsOn()
        and "Test mode is on. Click to remove the pretend players and show only your real group."
        or "Fills your group with pretend players built from your own quests, so you can try everything solo."
end

---------------------------------------------------------------------------
-- Detail popup
---------------------------------------------------------------------------
function Matrix:ShowDetail(node)
    local step = node.step
    local loc = QM.Chains:StarterLocation(step)
    detail.anchor = node
    detail.title:SetText(step.name)
    local t = UI.QuestTitleColor()
    detail.title:SetTextColor(t[1], t[2], t[3])

    local meta = {}
    local lvText = QM.Chains.LevelText(step, true)
    if lvText then meta[#meta + 1] = lvText end
    if step.breadcrumbFor then meta[#meta + 1] = "Optional lead-in" end
    if step.pickOne then meta[#meta + 1] = "Pick one of the choices" end
    if loc and loc.name then
        meta[#meta + 1] = "From " .. loc.name .. (loc.areaName and (", " .. loc.areaName) or "")
    end
    local metaText = table.concat(meta, " · ")
    local dBefore, dInside = QM.Chains:DungeonInfo(step.id)
    if dInside then metaText = metaText .. "\n|cffc79bffDungeon quest: " .. dInside .. "|r"
    elseif dBefore then metaText = metaText .. "\n|cffc79bffMust do first for " .. table.concat(dBefore, ", ") .. " quests|r" end
    local rw = QM.Rewards:Text(step.id)
    metaText = metaText .. "\n" .. (rw and ("Rewards: " .. rw) or "Rewards: not seen yet")
    QM.Rewards:Ask({ step.id })
    detail.meta:SetText(metaText)
    detail.meta:SetWordWrap(true)

    local lines = {}
    local someoneNeeds = false
    for _, row in ipairs(node.rows or {}) do
        lines[#lines + 1] = coloredName(row.member) .. "  " .. row.text
    end
    detail.body:SetText(table.concat(lines, "\n"))
    for mi, m in ipairs(QM.Party:Members()) do
        if not m.isPlayer then
            local status = QM.Chains:Status(node.chain, step, m)
            if status == S.AVAILABLE or status == S.UNKNOWN then someoneNeeds = true end
        end
    end

    local giver = loc and loc.name or "the quest giver"
    detail.waypoint:SetText("Mark " .. (loc and loc.name or "Quest Giver") .. " on Map")
    detail.waypoint.tipText = loc and loc.uiMapID and
        ("Puts a map pin on %s%s and turns on the arrow that points you there."):format(giver, loc.areaName and (" in " .. loc.areaName) or "")
        or "We don't know where this quest starts, so there's nothing to mark."
    detail.waypoint:SetEnabled(loc ~= nil and loc.uiMapID ~= nil)
    detail.waypoint:SetScript("OnClick", function()
        UI.SetWaypoint(loc)
        detail:Hide()
    end)

    local tellText = ("%s starts with %s"):format(step.name, giver)
    detail.tell.tipText = ("Posts in party chat: \"%s\" with a clickable map pin."):format(tellText)
    detail.tell:SetScript("OnClick", function()
        UI.TellParty(tellText, loc)
        detail:Hide()
    end)

    local canShare = QM.Log.active[step.id] and someoneNeeds
    -- you don't have it but someone with the addon does: ask them to share it
    local holder
    -- only when you could take it right now: prerequisites done, level and class fit
    local me = QM.Party:Members()[1]
    if me and QM.Chains:Status(node.chain, step, me) == S.AVAILABLE then
        for _, m in ipairs(QM.Party:Members()) do
            if not m.isPlayer and QM.Party:HasAddon(m) and QM.Party:GetQuest(m, step.id) then holder = m break end
        end
    end
    if canShare then
        detail.share:SetText("Share Quest with Party")
        detail.share.tipTitle = "Share Quest with Party"
        detail.share.tipText = "Opens this quest in your quest log with its Share button highlighted. The game only lets you click that button yourself."
        detail.share:SetScript("OnClick", function()
            UI.ShareQuest(step.id)
            detail:Hide()
        end)
    elseif holder then
        local who = QM.ShortName(holder.name)
        detail.share:SetText("Ask " .. who .. " to Share")
        detail.share.tipTitle = "Ask " .. who .. " to Share"
        detail.share.tipText = ("Pops up a Share button on %s's screen for this quest."):format(who)
        detail.share:SetScript("OnClick", function()
            QM.Comm:AskToShare(holder.name, step.id)
            QM:Print(("asked %s to share %s."):format(who, step.name or "the quest"))
            detail:Hide()
        end)
    end
    canShare = (canShare or holder) and true or false
    detail.share:SetShown(canShare)

    detail.text:SetScript("OnClick", function()
        detail:Hide()
        QM.QuestText:Toggle(step.id, step.name, frame)
    end)

    -- size to fit
    detail:Show()
    local bodyH = (detail.body:GetStringHeight() or 14 * #lines)
    local metaH = detail.meta:GetStringHeight() or 12
    local shown = { detail.waypoint, detail.tell }
    if canShare then shown[#shown + 1] = detail.share end
    shown[#shown + 1] = detail.text
    local step_ = detail.waypoint:GetHeight() + 4
    local buttonsH = #shown * step_
    local titleH = detail.title:GetStringHeight() or 16
    detail:SetHeight(14 + titleH + 4 + metaH + 8 + bodyH + 12 + buttonsH + 10)
    for i, b in ipairs(shown) do
        b:ClearAllPoints()
        if i == 1 then
            b:SetPoint("BOTTOMLEFT", 14, 10 + (#shown - 1) * step_)
        else
            b:SetPoint("TOPLEFT", shown[i - 1], "BOTTOMLEFT", 0, -4)
        end
    end

    detail:ClearAllPoints()
    detail:SetPoint("TOPLEFT", node, "TOPRIGHT", 6, 0)
end

---------------------------------------------------------------------------
-- Party status line
---------------------------------------------------------------------------
function Matrix:TellStatus()
    local chain = selectedChain()
    if not chain then return end
    local parts = {}
    for _, m in ipairs(QM.Party:Members()) do
        local done = 0
        for _, step in ipairs(chain.steps) do
            if isFinished(QM.Chains:Status(chain, step, m)) then done = done + 1 end
        end
        parts[#parts + 1] = ("%s %d/%d"):format(QM.ShortName(m.name), done, #chain.steps)
    end
    UI.TellParty(chain.title .. ": " .. table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
function Matrix:Toggle()
    if QM:IsQuiet() then
        QM:Print("companion mode is on, so the UI is hidden. Type /fs quiet to turn it off.")
        return
    end
    if not frame then createFrame() end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        self:Refresh(true)
    end
end

--- Show the window (no toggle), e.g. from the Trail view's Tree view button.
function Matrix:Open()
    if QM:IsQuiet() then return end
    if not frame then createFrame() end
    if not frame:IsShown() then frame:Show(); self:Refresh(true) end
end

--- Open the window on the chain a quest belongs to (from the objective tracker).
function Matrix:ShowChainFor(questID)
    if QM:IsQuiet() then return end
    local chain = QM.Chains:ForQuest(questID)
    if not chain then
        QM:Print("that quest isn't part of a chain I know about.")
        return
    end
    if not frame then createFrame() end
    if list.filter then list.search:SetText("") end
    if currentTab() ~= "chains" then QM.char.matrixTab = "chains"; applyTab() end
    pinnedChain = chain
    if not QM.Chains:CanDo(chain, QM.Party:Members()[1]) then QM.char.showOtherClass = true end
    if QM.char.collapsedZones then QM.char.collapsedZones[chain.zoneName or "?"] = nil end
    selectedKey = chain.key
    if detail then detail:Hide() end
    frame:Show()
    self:Refresh(true)
end

-- with Trail view on in settings, /fs and the tracker open that window instead
local function trailOn() return QM.char and QM.char.trailView and QM.Trail end
QM:On("QM_TOGGLE_MATRIX", function()
    if trailOn() then QM.Trail:Toggle() else Matrix:Toggle() end
end)
QM:On("QM_SHOW_CHAIN", function(_, questID)
    if trailOn() then QM.Trail:ShowChainFor(questID) else Matrix:ShowChainFor(questID) end
end)
QM:On("QM_PARTY_CHANGED", function() Matrix:Refresh() end)
QM:On("QM_CHAINS_READY", function() Matrix:Refresh(true) end)
QM:On("QM_SETTINGS_CHANGED", function()
    if frame and QM:IsQuiet() then frame:Hide() end
    Matrix:Refresh()
end)
local function placeFrame()
    frame:ClearAllPoints()
    local size = QM.char.matrixSize
    if size and size[1] and size[2] then
        frame:SetSize(math.max(size[1], MIN_W), math.max(size[2], MIN_H))
    else
        frame:SetSize(WIDTH, HEIGHT)
    end
    local p = QM.char.matrixPoint
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
end

QM:On("QM_RESET_POSITIONS", function()
    QM.char.matrixSize = nil
    if frame then placeFrame() end
end)

-- another settings profile: its window spot, size and list state
QM:On("QM_PROFILE_CHANGED", function()
    if not frame then return end
    placeFrame()
    applyTab()
    Matrix:Refresh()
end)

-- Text Scale changed in the game's options: the window was laid out for the old size
local warnedScale = false
QM:On("QM_TEXT_SCALE_CHANGED", function()
    if not frame or warnedScale then return end
    warnedScale = true
    QM:Print("text size changed. Type /reload so Fellowstep can resize its windows to fit.")
end)
