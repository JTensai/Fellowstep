-- Fellowstep: Trail view
-- A second Fellowstep window, picked in settings ("Trail view"). Every quest chain the
-- group is on is a trail: one dot per quest, and each player's class token stands on the
-- quest they're on, so who is ahead or behind reads at a glance. Chains are grouped by
-- zone, best zone first, with the ones to catch up on at the top of each. The right side names the best zone to quest
-- in together and lists the next things to do (share this, turn that in, someone is far).
-- Click a chain to open it: its quests as cards, with map, share and quest text buttons.

local _, QM = ...
local UI = QM.UI
local S = QM.Chains.S

local Trail = {}
QM.Trail = Trail

---------------------------------------------------------------------------
-- Look
---------------------------------------------------------------------------
local P = {
    top     = { 0.075, 0.106, 0.192 },
    bottom  = { 0.043, 0.067, 0.129 },
    header  = { 0.090, 0.125, 0.215 },
    side    = { 0.035, 0.055, 0.105 },
    line    = { 0.150, 0.192, 0.294 },
    edge    = { 0.227, 0.271, 0.376 },
    card    = { 0.094, 0.133, 0.231 },
    dark    = { 0.059, 0.090, 0.169 },
    track   = { 0.165, 0.208, 0.314 },
    gold    = { 0.949, 0.757, 0.306 },
    goldDim = { 0.725, 0.541, 0.173 },
    ink     = { 0.953, 0.918, 0.839 },
    text    = { 0.875, 0.894, 0.933 },
    muted   = { 0.604, 0.651, 0.749 },
    faint   = { 0.498, 0.541, 0.639 },
    green   = { 0.561, 0.878, 0.678 },
    greenBg = { 0.122, 0.231, 0.173 },
    lime    = { 0.839, 0.949, 0.541 },
    limeBg  = { 0.200, 0.259, 0.102 },
    blue    = { 0.420, 0.700, 1.000 },
    red     = { 0.957, 0.490, 0.420 },
    greyBg  = { 0.165, 0.184, 0.267 },
}

local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local CLASS_CIRCLES = "Interface\\TargetingFrame\\UI-Classes-Circles"

local BODY_FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local TITLE_FONT = BODY_FONT
do
    -- the storybook title font only has Latin letters
    local locale = GetLocale and GetLocale() or "enUS"
    if not (locale == "koKR" or locale == "zhCN" or locale == "zhTW" or locale == "ruRU") then
        TITLE_FONT = "Fonts\\MORPHEUS.TTF"
    end
end

-- sizes at normal text size; layout() grows them with the game's Text Scale
local W, H, MIN_W, MIN_H
local HEADER, FOOTER, SIDE_W, NAME_W, VERDICT_W, LANE_H, TOKEN, PIP, CHIP_H, BTN_H

local function layout()
    local px = UI.Px
    local sw, sh = UIParent:GetWidth() or 1920, UIParent:GetHeight() or 1080
    W = math.min(px(1060), math.floor(sw * 0.95))
    H = math.min(px(640), math.floor(sh * 0.9))
    MIN_W, MIN_H = math.min(px(860), W), math.min(px(460), H)
    HEADER = px(78)
    FOOTER = px(28)
    SIDE_W = px(300)
    NAME_W = px(210)
    VERDICT_W = px(150)
    LANE_H = px(54)
    TOKEN = px(22)
    PIP = px(12)
    CHIP_H = px(36)
    BTN_H = px(24)
end

local function text(parent, size, color, font, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(font or BODY_FONT, UI.Px(size), "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.85)
    local c = color or P.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function setColor(fs, c) fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end

local function fill(frame, c, layer, sub, alpha)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetAllPoints()
    t:SetColorTexture(c[1], c[2], c[3], alpha or c[4] or 1)
    return t
end

local function gradient(tex, orientation, from, to, fromAlpha, toAlpha)
    tex:SetColorTexture(1, 1, 1, 1)
    local ok = CreateColor and pcall(tex.SetGradient, tex, orientation,
        CreateColor(from[1], from[2], from[3], fromAlpha or 1), CreateColor(to[1], to[2], to[3], toAlpha or 1))
    if not ok then tex:SetColorTexture(to[1], to[2], to[3], toAlpha or 1) end
end

local function disc(parent, size, c, layer, sub, alpha)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetTexture(DISC)
    t:SetSize(size, size)
    t:SetVertexColor(c[1], c[2], c[3], alpha or 1)
    return t
end

local function line(parent, c, alpha, layer)
    local t = parent:CreateTexture(nil, layer or "BORDER")
    t:SetColorTexture(c[1], c[2], c[3], alpha or 1)
    return t
end

local function tip(owner, title, body, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if body then GameTooltip:AddLine(body, 1, 0.82, 0, true) end
    GameTooltip:Show()
end

local function hideTip() GameTooltip:Hide() end

--- A flat button: gold (primary) or outlined.
local function flatButton(parent, label, primary, width)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(BTN_H)
    b.bg = fill(b, primary and P.gold or P.card, "BACKGROUND")
    b.edge = UI.Border(b, primary and { P.gold[1], P.gold[2], P.gold[3], 1 } or { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
    b.hl = fill(b, { 1, 1, 1 }, "HIGHLIGHT", 0, primary and 0.18 or 0.07)
    b.label = text(b, 12, primary and { 0.10, 0.075, 0.024 } or P.text)
    b.label:SetPoint("CENTER")
    function b:SetLabel(t)
        self.label:SetText(t)
        self:SetWidth(math.max(width or 0, math.ceil((self.label:GetStringWidth() or 40) + UI.Px(22))))
    end
    function b:SetPrimary(on)
        local c = on and P.gold or P.card
        self.bg:SetColorTexture(c[1], c[2], c[3], 1)
        local e = on and P.gold or P.edge
        if self.edge and self.edge.SetColor then self.edge:SetColor({ e[1], e[2], e[3], 1 }) end
        setColor(self.label, on and { 0.10, 0.075, 0.024 } or P.text)
    end
    b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    b:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
    b:SetLabel(label)
    return b
end

---------------------------------------------------------------------------
-- Reading a chain
---------------------------------------------------------------------------
local function finished(st)
    return st == S.DONE or st == S.SKIPPED or st == S.OTHER or st == S.CLASS
end

local function onIt(st) return st == S.ACTIVE or st == S.READY end

local function short(m) return QM.ShortName(m.name) end

--- Party (your group) or Guild (guildmates, online or not).
local function guildView()
    return QM.char.trailSource == "guild" and QM.Guild and QM.Guild:IsOn() or false
end

local function roster()
    if guildView() then return QM.Guild:Members() end
    return QM.Party:Members()
end

local function membersFor(chain)
    local out = {}
    for _, m in ipairs(roster()) do
        if m.isPlayer or QM.Chains:CanDo(chain, m) then out[#out + 1] = m end
    end
    return out
end

local function offline(m) return m.guild and not m.online end

local function classRGB(m)
    local classFile = QM.Party:ClassFile(m)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return { c.r, c.g, c.b } end
    return { 1, 1, 1 }
end

local function colored(m, label)
    local c = classRGB(m)
    return ("|cff%02x%02x%02x%s|r"):format(c[1] * 255, c[2] * 255, c[3] * 255, label or short(m))
end

--- Where everyone stands in one chain, and what that means.
-- kind: "catchup" (someone behind who can catch up now), "together" (all on the same
-- step), "waiting" (someone behind who can't take the next quest yet), "checking"
-- (waiting to hear what someone finished), "solo" (nobody to compare with).
local function analyze(chain)
    local Chains, Party = QM.Chains, QM.Party
    local members = membersFor(chain)
    local me = members[1]
    local n = #chain.steps
    local a = { chain = chain, n = n, rows = {}, members = members }
    a.otherClass = me and not Chains:CanDo(chain, me) or false
    local unknown = false
    for mi, m in ipairs(members) do
        local r = { member = m, statuses = {}, infos = {}, count = 0, pos = 0, addon = Party:HasAddon(m) }
        for si, step in ipairs(chain.steps) do
            local st, info = Chains:Status(chain, step, m)
            r.statuses[si], r.infos[si] = st, info
            if finished(st) then r.count = r.count + 1; r.pos = r.pos + 1 end
            if onIt(st) then
                r.pos = r.pos + 0.5
                if not r.spot then
                    r.spot, r.kind = si, (st == S.READY and "READY" or "ACTIVE")
                    r.quest, r.known = info and info.quest, info and info.objectivesKnown
                end
            end
            if st == S.UNKNOWN and r.addon then r.unknown = true; unknown = true end
        end
        if not r.spot then
            for si, step in ipairs(chain.steps) do
                local st = r.statuses[si]
                if not finished(st) then
                    r.spot, r.kind = si, "NEXT"
                    if st == S.LEVEL then
                        r.stuck, r.needLevel = true, step.requiredLevel
                    elseif st == S.BLOCKED then
                        r.stuck = true
                    end
                    break
                end
            end
        end
        if not r.spot then r.spot, r.kind = math.max(1, n), "DONE" end
        if m.isPlayer and a.otherClass then r.out = true end
        a.rows[mi] = r
    end

    -- compare everyone who has the addon (and can do the chain)
    local top, low, considered = nil, nil, {}
    for _, r in ipairs(a.rows) do
        if r.addon and not r.out then
            considered[#considered + 1] = r
            top = math.max(top or r.pos, r.pos)
            low = math.min(low or r.pos, r.pos)
        end
    end
    a.considered = considered
    a.gap = (top and low) and (top - low) or 0
    local catch, stuck = {}, {}
    for _, r in ipairs(considered) do
        if r.pos < top then
            -- whole quests behind: having a quest vs not picking it up yet is still one
            r.behind = math.max(1, math.floor(top - r.pos))
            if r.stuck then stuck[#stuck + 1] = r else catch[#catch + 1] = r end
        end
    end
    a.catch, a.stuck = catch, stuck
    local mine = a.rows[1]

    if #considered < 2 then
        a.kind = "solo"
    elseif unknown then
        a.kind = "checking"
    elseif #catch > 0 then
        a.kind = "catchup"
    elseif #stuck > 0 then
        a.kind = "waiting"
    else
        a.kind = "together"
    end

    -- the words on the right of the trail
    if a.kind == "solo" then
        if mine.kind == "READY" then a.verdict, a.tone = "Ready to turn in", "lime"
        elseif mine.kind == "ACTIVE" then a.verdict, a.tone = ("Quest %d of %d"):format(mine.spot, n), "grey"
        elseif mine.kind == "DONE" then a.verdict, a.tone = "Finished", "green"
        else a.verdict, a.tone = ("Next: quest %d of %d"):format(mine.spot, n), "grey" end
    elseif a.kind == "checking" then
        a.verdict, a.tone = "Checking...", "grey"
    elseif a.kind == "catchup" then
        if mine.behind and not mine.stuck then
            a.verdict = ("You're %d behind"):format(mine.behind)
        elseif #catch == 1 then
            a.verdict = ("%s is %d behind"):format(short(catch[1].member), catch[1].behind)
        else
            a.verdict = ("%d are behind"):format(#catch)
        end
        a.tone = "gold"
    elseif a.kind == "waiting" then
        local r = stuck[1]
        local who = r.member.isPlayer and "You" or short(r.member)
        if r.needLevel then
            a.verdict = (r.member.isPlayer and "You need Lv %d" or (who .. " needs Lv %d")):format(r.needLevel)
        else
            a.verdict = r.member.isPlayer and "You need a quest first" or (who .. " needs a quest first")
        end
        a.tone = "grey"
    else
        local allReady, allDone, spot = true, true, nil
        for _, r in ipairs(considered) do
            if r.kind ~= "READY" then allReady = false end
            if r.kind ~= "DONE" then allDone = false end
            if spot and r.spot ~= spot then allReady = false end
            spot = r.spot
        end
        if allDone then a.verdict, a.tone = "Finished", "green"
        elseif allReady then a.verdict, a.tone, a.ready = "Turn in together", "lime", true
        else a.verdict, a.tone = "In step", "green" end
    end

    -- each quest: everyone finished it / someone on it / someone finished it
    a.pips = {}
    for si in ipairs(chain.steps) do
        local all, some, here, reached = #considered > 0, false, false, false
        for _, r in ipairs(a.rows) do
            local st = r.statuses[si]
            local counts = r.addon and not r.out
            if finished(st) then some = true; reached = true elseif counts then all = false end
            if onIt(st) then here = true; reached = true end
            if r.spot == si then reached = true end
        end
        if #considered == 0 then all = false end
        a.pips[si] = { all = all, some = some, here = here, reached = reached }
    end
    a.doneTo = 0
    for si = 1, n do
        if a.pips[si].all then a.doneTo = si else break end
    end
    return a
end

-- order of chains inside a zone: the ones to act on first
local KIND_RANK = { catchup = 1, together = 2, waiting = 3, checking = 4, solo = 5 }
local OTHER_CLASSES = "Other classes"

local TONES = {
    gold  = { bg = P.gold,    ink = { 0.10, 0.075, 0.024 } },
    green = { bg = P.greenBg, ink = P.green },
    lime  = { bg = P.limeBg,  ink = P.lime },
    grey  = { bg = P.greyBg,  ink = { 0.667, 0.706, 0.800 } },
}

local RING = { ACTIVE = P.blue, READY = P.gold, NEXT = { 0.45, 0.48, 0.56 }, DONE = P.green }

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local frame, scroll, side
local lanes, headers = {}, {}
local analyses = {}
local openKey, pinned
local picked = {}      -- [chain key] = step index picked in the open chain
local moving = {}      -- tokens gliding to a new spot

local function savePoint()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    QM.char.trailPoint = { point, relPoint, x, y }
end

local function place()
    frame:ClearAllPoints()
    local size = QM.char.trailSize
    if size and size[1] and size[2] then
        frame:SetSize(math.max(size[1], MIN_W), math.max(size[2], MIN_H))
    else
        frame:SetSize(W, H)
    end
    local p = QM.char.trailPoint
    if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
end

-- smooth scrolling list
local function makeScroll(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    s.child = CreateFrame("Frame", nil, s)
    s.child:SetSize(10, 10)
    s:SetScrollChild(s.child)
    s.pos, s.goal = 0, 0
    s.thumb = s:CreateTexture(nil, "OVERLAY")
    s.thumb:SetColorTexture(P.edge[1], P.edge[2], P.edge[3], 0.9)
    s.thumb:SetWidth(3)
    function s:Range() return math.max(0, self.child:GetHeight() - self:GetHeight()) end
    function s:Apply(v)
        self.pos = math.max(0, math.min(self:Range(), v))
        self:SetVerticalScroll(self.pos)
        local range, h = self:Range(), self:GetHeight()
        if range <= 0 or h <= 0 then self.thumb:Hide() return end
        local th = math.max(24, h * h / (h + range))
        self.thumb:SetHeight(th)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, -(h - th) * (self.pos / range))
        self.thumb:Show()
    end
    function s:To(v, instant)
        self.goal = math.max(0, math.min(self:Range(), v))
        if instant then self:Apply(self.goal) end
    end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta) self:To(self.goal - delta * UI.Px(70)) end)
    s:SetScript("OnUpdate", function(self, elapsed)
        if math.abs(self.goal - self.pos) > 0.5 then
            self:Apply(self.pos + (self.goal - self.pos) * math.min(1, elapsed * 14))
        end
    end)
    return s
end

---------------------------------------------------------------------------
-- Tokens (a player standing on a quest)
---------------------------------------------------------------------------
local hoveredToken

local function tokenTooltip(t)
    local r, a = t.row, t.lane and t.lane.a
    if not r or not a then return end
    local m = r.member
    hoveredToken = t
    GameTooltip:SetOwner(t, "ANCHOR_TOP")
    local c = classRGB(m)
    GameTooltip:SetText(short(m) .. (m.isPlayer and " (you)" or ""), c[1], c[2], c[3])
    local extra = m.fake and " · pretend player" or (not r.addon and " · no Fellowstep" or "")
    GameTooltip:AddLine(("Level %d%s"):format(QM.Party:Level(m), extra), 0.8, 0.8, 0.8)
    if offline(m) then
        GameTooltip:AddLine("Offline · as of " .. QM.Guild.AgeText(QM.Guild:Age(m)), 0.6, 0.6, 0.6)
    end
    local step = a.chain.steps[r.spot]
    if r.out then
        GameTooltip:AddLine("This chain isn't for your class.", 1, 1, 1, true)
    elseif not r.addon and not m.isPlayer then
        GameTooltip:AddLine("Without Fellowstep we only see whether they have a quest.", 1, 1, 1, true)
    elseif r.kind == "DONE" then
        GameTooltip:AddLine("Finished the whole chain", 0.56, 0.88, 0.68)
    elseif step then
        GameTooltip:AddLine(step.name or "?", 1, 0.82, 0, true)
        if r.kind == "READY" then
            GameTooltip:AddLine("Ready to turn in", 1, 1, 1)
        elseif r.kind == "ACTIVE" then
            GameTooltip:AddLine(("On it · quest %d of %d"):format(r.spot, a.n), 1, 1, 1)
        elseif r.needLevel then
            GameTooltip:AddLine(("Needs level %d to pick it up"):format(r.needLevel), 1, 1, 1)
        elseif r.stuck then
            GameTooltip:AddLine("Needs an earlier quest first", 1, 1, 1)
        else
            GameTooltip:AddLine("Hasn't picked it up yet", 1, 1, 1)
        end
        local labels = QM.Objectives and QM.Objectives:Get(step.id)
        local objectives = r.quest and r.known and r.quest.objectives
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
            if not labels and QM.Objectives then QM.Objectives:Ask(m, step.id) end
        end
    end
    if r.behind then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("%d behind the furthest player"):format(r.behind), 0.96, 0.49, 0.42)
    end
    GameTooltip:Show()
end

QM:On("QM_OBJECTIVES", function(_, questID)
    local t = hoveredToken
    if t and t:IsVisible() and GameTooltip:IsOwned(t) then tokenTooltip(t) end
end)

local function createToken(lane)
    local t = CreateFrame("Button", nil, lane.trackFrame)
    t:SetSize(TOKEN, TOKEN)
    t:SetFrameLevel(lane.trackFrame:GetFrameLevel() + 3)
    t.glow = disc(t, TOKEN * 1.9, P.gold, "BACKGROUND", 0, 0.55)
    t.glow:SetPoint("CENTER")
    t.glow:Hide()
    t.pulse = t.glow:CreateAnimationGroup()
    t.pulse:SetLooping("BOUNCE")
    local fade = t.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.15)
    fade:SetToAlpha(0.75)
    fade:SetDuration(0.8)
    t.shadow = disc(t, TOKEN + 4, { 0.03, 0.05, 0.10 }, "BORDER")
    t.shadow:SetPoint("CENTER")
    t.ring = disc(t, TOKEN, P.blue, "ARTWORK", 0)
    t.ring:SetPoint("CENTER")
    t.icon = t:CreateTexture(nil, "ARTWORK", nil, 2)
    t.icon:SetPoint("TOPLEFT", 2, -2)
    t.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    if t.CreateMaskTexture then
        local mask = t:CreateMaskTexture()
        mask:SetAllPoints(t.icon)
        mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        t.icon:AddMaskTexture(mask)
    end
    t.lane = lane
    t:SetScript("OnEnter", tokenTooltip)
    t:SetScript("OnLeave", function() hoveredToken = nil; hideTip() end)
    t:SetScript("OnClick", function(self) self.lane:Click() end)
    return t
end

local function paintToken(t, r)
    t.row = r
    local m = r.member
    local ring = RING[r.kind] or RING.NEXT
    if r.out or (not r.addon and not m.isPlayer) then ring = { 0.35, 0.37, 0.43 } end
    t.ring:SetVertexColor(ring[1], ring[2], ring[3], 1)
    local classFile = QM.Party:ClassFile(m)
    local coords = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
    if QM.char.portraits and m.unit and not m.fake and UnitExists and UnitExists(m.unit) and SetPortraitTexture then
        SetPortraitTexture(t.icon, m.unit)
        t.icon:SetTexCoord(0, 1, 0, 1)
    elseif coords then
        t.icon:SetTexture(CLASS_CIRCLES)
        t.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    else
        t.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    local waiting = r.kind == "NEXT" or r.kind == "DONE"
    t.icon:SetDesaturated(r.kind == "NEXT")
    t:SetAlpha(offline(m) and 0.55 or (waiting and 0.8 or 1))
    if r.kind == "READY" then
        t.glow:Show()
        if not t.pulse:IsPlaying() then t.pulse:Play() end
    else
        t.pulse:Stop()
        t.glow:Hide()
    end
end

local function moveToken(t, x, y)
    t.goalX, t.goalY = x, y
    if not t.x or not t:IsShown() then
        t.x, t.y = x, y
    else
        moving[t] = true
    end
    t:ClearAllPoints()
    t:SetPoint("CENTER", t:GetParent(), "LEFT", t.x, t.y)
end

---------------------------------------------------------------------------
-- Lanes
---------------------------------------------------------------------------
-- "Needed for Wailing Caverns" / "Dungeon quest: Wailing Caverns" for a quest, or nil
local function dungeonLine(step)
    local before, inside = QM.Chains:DungeonInfo(step.id)
    if inside then return "|cffc79bffDungeon quest: " .. inside .. "|r" end
    if before then return "|cffc79bffMust do first for " .. table.concat(before, ", ") .. " quests|r" end
    return nil
end

local function pipTooltip(p)
    local lane = p.lane
    local a = lane.a
    local step = a and a.chain.steps[p.index]
    if not step then return end
    GameTooltip:SetOwner(p, "ANCHOR_TOP")
    local hidden = QM.char.hideSpoilers ~= false and not a.pips[p.index].reached
    if hidden then
        GameTooltip:SetText(("Quest %d of %d"):format(p.index, a.n), 1, 0.82, 0)
        GameTooltip:AddLine("Nobody has reached this one yet.", 0.8, 0.8, 0.8)
    else
        GameTooltip:SetText(step.name or "?", 1, 0.82, 0)
        local meta = ("Quest %d of %d"):format(p.index, a.n)
        local lvText = QM.Chains.LevelText(step, true)
        if lvText then meta = meta .. " · " .. lvText end
        GameTooltip:AddLine(meta, 0.7, 0.7, 0.7)
        local dl = dungeonLine(step)
        if dl then GameTooltip:AddLine(dl, 1, 1, 1, true) end
        GameTooltip:AddLine(" ")
        for _, r in ipairs(a.rows) do
            local st = r.statuses[p.index]
            local right
            if finished(st) then right = "|cff8fe0adDone|r"
            elseif st == S.READY then right = "|cfff2c14eReady to turn in|r"
            elseif st == S.ACTIVE then right = "|cff6bb3ffOn it|r"
            elseif st == S.LEVEL then right = ("Needs level %d"):format(step.requiredLevel or 0)
            elseif st == S.BLOCKED then right = "Needs an earlier quest"
            elseif st == S.AVAILABLE then right = "Can pick it up"
            else right = "|cff999999?|r" end
            GameTooltip:AddDoubleLine(colored(r.member), right, 1, 1, 1, 1, 1, 1)
        end
    end
    if step then
        local rw = QM.Rewards:Text(step.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(rw and ("Rewards: " .. rw) or "Rewards not seen yet", 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to open this chain", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function createPip(lane)
    local p = CreateFrame("Button", nil, lane.trackFrame)
    p:SetSize(PIP + 6, PIP + 14)
    p:SetFrameLevel(lane.trackFrame:GetFrameLevel() + 2)
    p.edge = disc(p, PIP, P.edge, "ARTWORK", 0)
    p.edge:SetPoint("CENTER")
    p.core = disc(p, PIP - 4, P.dark, "ARTWORK", 1)
    p.core:SetPoint("CENTER")
    -- small purple dot above: a must-do step toward a dungeon (or a dungeon quest)
    p.key = disc(p, UI.Px(6), { 0.78, 0.61, 1 }, "OVERLAY", 2)
    p.key:SetPoint("BOTTOM", p.edge, "TOP", 0, 1)
    p.lane = lane
    p:SetScript("OnEnter", pipTooltip)
    p:SetScript("OnLeave", hideTip)
    p:SetScript("OnClick", function(self)
        picked[self.lane.a.chain.key] = self.index
        if openKey ~= self.lane.a.chain.key then self.lane:Click() else Trail:Refresh() end
    end)
    return p
end

local function paintPip(p, state, big)
    local size = big and PIP + 2 or PIP
    p.edge:SetSize(size, size)
    p.core:SetSize(size - 4, size - 4)
    if state.all then
        p.edge:SetVertexColor(P.gold[1], P.gold[2], P.gold[3])
        p.core:SetVertexColor(P.gold[1], P.gold[2], P.gold[3])
    elseif state.here then
        p.edge:SetVertexColor(P.gold[1], P.gold[2], P.gold[3])
        p.core:SetVertexColor(P.dark[1], P.dark[2], P.dark[3])
    elseif state.some then
        p.edge:SetVertexColor(P.goldDim[1], P.goldDim[2], P.goldDim[3])
        p.core:SetVertexColor(0.30, 0.24, 0.10)
    else
        p.edge:SetVertexColor(P.edge[1], P.edge[2], P.edge[3])
        p.core:SetVertexColor(P.dark[1], P.dark[2], P.dark[3])
    end
end

-- quest cards in an open chain
local function chipLook(chip, look)
    local bg, edge, ink = P.card, P.edge, P.muted
    if look == "done" then bg, edge, ink = { 0.114, 0.165, 0.122 }, { 0.212, 0.353, 0.235 }, { 0.663, 0.847, 0.698 }
    elseif look == "here" then bg, edge, ink = { 0.169, 0.141, 0.071 }, { 0.541, 0.424, 0.149 }, { 0.984, 0.902, 0.651 }
    elseif look == "need" then bg, edge, ink = { 0.110, 0.137, 0.220 }, { 0.420, 0.560, 0.820 }, P.text end
    chip.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
    if chip.border and chip.border.SetColor then chip.border:SetColor({ edge[1], edge[2], edge[3], 1 }) end
    setColor(chip.name, ink)
end

local function createChip(lane)
    local c = CreateFrame("Button", nil, lane.open)
    c:SetHeight(CHIP_H)
    c.bg = fill(c, P.card, "BACKGROUND")
    c.border = UI.Border(c, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
    c.sel = c:CreateTexture(nil, "BORDER")
    c.sel:SetPoint("BOTTOMLEFT", 1, 1)
    c.sel:SetPoint("BOTTOMRIGHT", -1, 1)
    c.sel:SetHeight(2)
    c.sel:SetColorTexture(P.gold[1], P.gold[2], P.gold[3], 1)
    fill(c, { 1, 1, 1 }, "HIGHLIGHT", 0, 0.06)
    c.name = text(c, 12)
    c.name:SetPoint("TOPLEFT", 8, -5)
    c.who = text(c, 10.5, P.muted)
    c.who:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -2)
    c.lane = lane
    c:SetScript("OnClick", function(self)
        picked[self.lane.a.chain.key] = self.index
        Trail:Refresh()
    end)
    c:SetScript("OnEnter", function(self) pipTooltip(self) end)
    c:SetScript("OnLeave", hideTip)
    return c
end

local function laneHeader(i, parent)
    local h = headers[i]
    if h then return h end
    h = CreateFrame("Button", nil, parent)
    h:SetHeight(UI.Px(26))
    fill(h, { 1, 1, 1 }, "HIGHLIGHT", 0, 0.04)
    h.fold = text(h, 12, P.faint)
    h.fold:SetPoint("RIGHT", h, "RIGHT", -6, 0)
    h.dot = disc(h, UI.Px(8), P.gold)
    h.dot:SetPoint("LEFT", 2, -1)
    h.title = text(h, 14, P.gold, TITLE_FONT)
    h.title:SetPoint("LEFT", h.dot, "RIGHT", 8, 0)
    h.note = text(h, 11, P.faint)
    h.note:SetPoint("LEFT", h.title, "RIGHT", 10, 0)
    h.rule = line(h, P.line, 1)
    h.rule:SetHeight(1)
    h.rule:SetPoint("LEFT", h.note, "RIGHT", 10, 0)
    h.rule:SetPoint("RIGHT", h.fold, "LEFT", -8, 0)
    h:SetScript("OnClick", function(self)
        QM.char.trailFolded = QM.char.trailFolded or {}
        QM.char.trailFolded[self.zone] = not QM.char.trailFolded[self.zone] or nil
        Trail:Refresh()
    end)
    headers[i] = h
    return h
end

local function createLane(parent)
    local lane = CreateFrame("Button", nil, parent)
    lane:SetHeight(LANE_H)
    lane.hl = lane:CreateTexture(nil, "BACKGROUND")
    lane.hl:SetPoint("TOPLEFT")
    lane.hl:SetPoint("TOPRIGHT")
    lane.hl:SetHeight(LANE_H)
    lane.hl:SetColorTexture(P.gold[1], P.gold[2], P.gold[3], 0.06)
    lane.hl:Hide()
    lane.openBg = lane:CreateTexture(nil, "BACKGROUND", nil, -1)
    lane.openBg:SetAllPoints()
    lane.openBg:SetColorTexture(1, 1, 1, 0.025)
    lane.title = text(lane, 13.5, P.ink)
    lane.title:SetPoint("TOPLEFT", 8, -UI.Px(11))
    lane.meta = text(lane, 11, P.faint)
    lane.meta:SetPoint("TOPLEFT", lane.title, "BOTTOMLEFT", 0, -3)

    lane.trackFrame = CreateFrame("Frame", nil, lane)
    lane.trackFrame:SetHeight(LANE_H)
    lane.trackFrame:SetPoint("TOPLEFT", NAME_W + UI.Px(14), 0)
    lane.trackFrame:SetPoint("TOPRIGHT", -(VERDICT_W + UI.Px(12)), 0)
    lane.rail = line(lane.trackFrame, P.track, 1, "BORDER")
    lane.rail:SetHeight(3)
    lane.done = lane.trackFrame:CreateTexture(nil, "BORDER", nil, 1)
    lane.done:SetHeight(3)
    gradient(lane.done, "HORIZONTAL", P.goldDim, P.gold)
    lane.pips, lane.tokens = {}, {}

    lane.pill = CreateFrame("Frame", nil, lane)
    lane.pill:SetHeight(UI.Px(20))
    lane.pill:SetPoint("RIGHT", lane, "TOPRIGHT", -8, -LANE_H / 2)
    lane.pill.bg = fill(lane.pill, P.greyBg, "ARTWORK")
    lane.pill.text = text(lane.pill, 11.5, P.text)
    lane.pill.text:SetPoint("CENTER")

    -- the open part: quest cards and buttons
    lane.open = CreateFrame("Frame", nil, lane)
    lane.open:EnableMouse(true) -- clicks between the cards don't close the chain
    lane.open:SetPoint("TOPLEFT", NAME_W + UI.Px(6), -(LANE_H - 4))
    lane.open:SetPoint("RIGHT", lane, "RIGHT", -8, 0)
    lane.open.bg = fill(lane.open, { 0.043, 0.071, 0.133 }, "BACKGROUND")
    lane.open.border = UI.Border(lane.open, { P.line[1], P.line[2], P.line[3], 1 }, 1)
    lane.open.fade = lane.open:CreateAnimationGroup()
    local fa = lane.open.fade:CreateAnimation("Alpha")
    fa:SetFromAlpha(0)
    fa:SetToAlpha(1)
    fa:SetDuration(0.18)
    lane.chips = {}
    lane.actions = {}
    lane.pickName = text(lane.open, 12.5, P.ink)
    lane.pickName:SetWordWrap(false)

    lane:SetScript("OnEnter", function(self) self.hl:Show() end)
    lane:SetScript("OnLeave", function(self) self.hl:Hide() end)
    lane:SetScript("OnClick", function(self)
        local key = self.a and self.a.chain.key
        if not key then return end
        openKey = (openKey == key) and nil or key
        Trail:Refresh()
    end)
    return lane
end

local function stepLook(a, si)
    local pip = a.pips[si]
    if pip.all then return "done" end
    if pip.here then return "here" end
    for _, r in ipairs(a.rows) do
        if r.spot == si and r.kind == "NEXT" and not r.stuck and not r.out then return "need" end
    end
    return pip.some and "done" or "later"
end

local function stepWho(a, si)
    local pip = a.pips[si]
    if pip.all then return "everyone done" end
    local on, need, wait = {}, {}, {}
    for _, r in ipairs(a.rows) do
        local st = r.statuses[si]
        local name = r.member.isPlayer and "you" or short(r.member)
        if onIt(st) then on[#on + 1] = name
        elseif r.spot == si and r.kind == "NEXT" and not r.out then
            if r.stuck then wait[#wait + 1] = name else need[#need + 1] = name end
        end
    end
    if #on > 0 then return table.concat(on, ", ") .. " on it" end
    if #need > 0 then return table.concat(need, ", ") .. " can take it" end
    if #wait > 0 then return table.concat(wait, ", ") .. " can't yet" end
    if pip.some then return "some done" end
    return "later"
end

--- Share / ask for one step of an open chain.
local function shareAction(a, si)
    if guildView() then return nil end
    local step = a.chain.steps[si]
    local id = step.id
    if QM.Log.active[id] then
        local pushable = not C_QuestLog.IsPushableQuest or C_QuestLog.IsPushableQuest(id)
        if pushable then
            for _, r in ipairs(a.rows) do
                if not r.member.isPlayer and r.statuses[si] == S.AVAILABLE then
                    return "Share with " .. short(r.member), function() UI.ShareQuest(id) end
                end
            end
        end
    elseif a.rows[1] and a.rows[1].statuses[si] == S.AVAILABLE then
        for _, r in ipairs(a.rows) do
            local m = r.member
            if not m.isPlayer and not m.fake and r.addon and QM.Party:GetQuest(m, id) then
                return "Ask " .. short(m) .. " to share", function()
                    QM.Comm:AskToShare(m.name, id)
                    QM:Print(("asked %s to share %s."):format(short(m), step.name or "the quest"))
                end
            end
        end
    end
    return nil
end

local function drawOpen(lane, a, width)
    local chain = a.chain
    local key = chain.key
    if not picked[key] or picked[key] > a.n then picked[key] = a.rows[1] and a.rows[1].spot or 1 end
    local hideSpoilers = QM.char.hideSpoilers ~= false
    local ids = {}
    for _, st in ipairs(chain.steps) do ids[#ids + 1] = st.id end
    QM.Rewards:Ask(ids)
    local pad, gap = UI.Px(8), UI.Px(6)
    local x, y = pad, pad
    local maxChip = UI.Px(220)
    for _, c in ipairs(lane.chips) do c:Hide() end
    for si, step in ipairs(chain.steps) do
        local c = lane.chips[si] or createChip(lane)
        lane.chips[si] = c
        c.index = si
        local hidden = hideSpoilers and not a.pips[si].reached
        c.name:SetText(hidden and "?" or (step.name or "?"))
        c.who:SetText(hidden and "later" or stepWho(a, si))
        chipLook(c, hidden and "later" or stepLook(a, si))
        c.sel:SetShown(picked[key] == si)
        local w = math.min(maxChip, math.max(c.name:GetStringWidth() or 20, c.who:GetStringWidth() or 20) + UI.Px(18))
        c.name:SetWidth(w - UI.Px(16))
        c.who:SetWidth(w - UI.Px(16))
        c:SetWidth(w)
        if x + w > width - pad and x > pad then
            x = pad
            y = y + CHIP_H + gap
        end
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", lane.open, "TOPLEFT", x, -y)
        c:Show()
        x = x + w + gap
    end
    y = y + CHIP_H + UI.Px(10)

    -- buttons for the picked quest
    local si = picked[key]
    local step = chain.steps[si]
    local hidden = hideSpoilers and not a.pips[si].reached
    lane.pickName:ClearAllPoints()
    lane.pickName:SetPoint("TOPLEFT", lane.open, "TOPLEFT", pad, -y - UI.Px(5))
    lane.pickName:SetText(hidden and ("Quest %d"):format(si) or (step.name or "?"))
    for _, b in ipairs(lane.actions) do b:Hide() end
    local function action(i, label, primary, fn, tipTitle, tipText)
        local b = lane.actions[i]
        if not b then
            b = flatButton(lane.open, label, primary)
            lane.actions[i] = b
        end
        b:SetPrimary(primary)
        b:SetLabel(label)
        b:SetScript("OnClick", fn)
        b:SetScript("OnEnter", tipTitle and function(self) tip(self, tipTitle, tipText) end or nil)
        b:SetScript("OnLeave", hideTip)
        b:Enable()
        b:Show()
        return b
    end
    local buttons = {}
    local shareLabel, shareFn
    if not hidden then shareLabel, shareFn = shareAction(a, si) end
    if shareLabel then buttons[#buttons + 1] = action(1, shareLabel, true, shareFn) end
    local loc = not hidden and QM.Chains:StarterLocation(step) or nil
    local mapB = action(2, "Map", not shareLabel, function() UI.SetWaypoint(loc) end,
        "Mark on map", loc and loc.name and ("Puts a map pin on %s and turns on the arrow."):format(loc.name)
        or "We don't know where this quest starts.")
    mapB:SetEnabled(loc ~= nil and loc.uiMapID ~= nil)
    buttons[#buttons + 1] = mapB
    if not hidden then
        local giver = loc and loc.name or "the quest giver"
        buttons[#buttons + 1] = action(3, "Tell party", false, function()
            UI.TellParty(("%s starts with %s"):format(step.name or "?", giver), loc)
        end, "Tell party", "Posts where this quest starts in party chat, with a map pin.")
        buttons[#buttons + 1] = action(4, "Quest text", false, function()
            QM.QuestText:Toggle(step.id, step.name, frame)
        end, "Quest text", "Shows the quest's story and objectives beside this window.")
    end
    buttons[#buttons + 1] = action(5, "Tree", false, function() QM.Matrix:ShowChainFor(step.id) end,
        "Open in the tree", "Shows this chain in the classic Fellowstep window, drawn as a tree with branches.")
    local bx = width - pad
    for i = #buttons, 1, -1 do
        local b = buttons[i]
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", lane.open, "TOPLEFT", bx, -y)
        bx = bx - b:GetWidth() - gap
    end
    lane.pickName:SetWidth(math.max(20, bx - pad - gap))
    y = y + BTN_H + UI.Px(6)

    -- what the picked quest gives, whether it leads to a dungeon, and the whole chain's rewards
    if not lane.rewardText then
        lane.rewardText = text(lane.open, 11.5, P.text)
        lane.rewardText:SetJustifyH("LEFT")
        lane.rewardText:SetWordWrap(true)
        lane.chainText = text(lane.open, 11, P.muted)
        lane.chainText:SetJustifyH("LEFT")
        lane.chainText:SetWordWrap(true)
    end
    local lines = {}
    local rw = QM.Rewards:Text(step.id)
    lines[#lines + 1] = rw and ("|cffe8c97aRewards:|r " .. rw) or "|cffe8c97aRewards:|r |cff888888not seen yet. They fill in once anyone with Fellowstep opens this quest at its giver.|r"
    local dl = dungeonLine(step)
    if dl then lines[#lines + 1] = dl end
    lane.rewardText:ClearAllPoints()
    lane.rewardText:SetPoint("TOPLEFT", lane.open, "TOPLEFT", pad, -y)
    lane.rewardText:SetWidth(width - pad * 2)
    lane.rewardText:SetText(table.concat(lines, "\n"))
    lane.rewardText:Show()
    y = y + (lane.rewardText:GetStringHeight() or 14) + UI.Px(4)
    lane.chainText:ClearAllPoints()
    lane.chainText:SetPoint("TOPLEFT", lane.open, "TOPLEFT", pad, -y)
    lane.chainText:SetWidth(width - pad * 2)
    lane.chainText:SetText(QM.Rewards:ChainText(chain))
    lane.chainText:Show()
    y = y + (lane.chainText:GetStringHeight() or 13) + pad
    return y
end

local function drawLane(lane, a, width)
    lane.a = a
    local chain = a.chain
    lane:SetWidth(width)
    lane.title:SetText(chain.title or "?")
    lane.title:SetWidth(NAME_W - 10)
    local parts = {}
    if chain.zoneName then parts[#parts + 1] = chain.zoneName end
    if chain.minLevel then
        parts[#parts + 1] = chain.minLevel == chain.maxLevel and ("Lv %d"):format(chain.minLevel)
            or ("Lv %d-%d"):format(chain.minLevel, chain.maxLevel or chain.minLevel)
    end
    parts[#parts + 1] = a.n == 1 and "1 quest" or (a.n .. " quests")
    -- at a glance: leads to a dungeon, and the best item it gives
    local dungeons = {}
    for _, step in ipairs(chain.steps) do
        local before, inside = QM.Chains:DungeonInfo(step.id)
        for _, n in ipairs(before or {}) do dungeons[n] = true end
        if inside then dungeons[inside] = true end
    end
    local dn = {}
    for n in pairs(dungeons) do dn[#dn + 1] = n end
    table.sort(dn)
    if #dn > 0 then parts[#parts + 1] = "|cffc79bff" .. (#dn == 1 and dn[1] or "Dungeons") .. "|r" end
    local sum = QM.Rewards:ChainSummary(chain)
    if QM.Rewards.QualityWord[sum.best] then parts[#parts + 1] = QM.Rewards.QualityWord[sum.best] .. " reward" end
    lane.meta:SetText(table.concat(parts, " · "))
    lane.meta:SetWidth(NAME_W - 10)
    if a.otherClass then lane.title:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    else lane.title:SetTextColor(P.ink[1], P.ink[2], P.ink[3]) end

    -- the verdict pill
    local tone = TONES[a.tone] or TONES.grey
    lane.pill.bg:SetColorTexture(tone.bg[1], tone.bg[2], tone.bg[3], 1)
    lane.pill.text:SetText(a.verdict or "")
    setColor(lane.pill.text, tone.ink)
    lane.pill:SetWidth((lane.pill.text:GetStringWidth() or 40) + UI.Px(18))
    lane.pill:SetShown(a.verdict ~= nil)

    -- the trail
    local trackW = width - NAME_W - UI.Px(14) - VERDICT_W - UI.Px(12)
    local inset = PIP
    local span = math.max(1, trackW - inset * 2)
    local railY = -UI.Px(10)
    local function xAt(i)
        if a.n <= 1 then return inset + span / 2 end
        return inset + span * (i - 1) / (a.n - 1)
    end
    lane.rail:ClearAllPoints()
    lane.rail:SetPoint("LEFT", lane.trackFrame, "LEFT", inset, railY)
    lane.rail:SetPoint("RIGHT", lane.trackFrame, "RIGHT", -inset, railY)
    if a.doneTo >= 2 then
        lane.done:ClearAllPoints()
        lane.done:SetPoint("LEFT", lane.trackFrame, "LEFT", inset, railY)
        lane.done:SetWidth(math.max(1, xAt(a.doneTo) - inset))
        lane.done:Show()
    else
        lane.done:Hide()
    end
    for _, p in ipairs(lane.pips) do p:Hide() end
    for si = 1, a.n do
        local p = lane.pips[si] or createPip(lane)
        lane.pips[si] = p
        p.index = si
        local open = openKey == chain.key and picked[chain.key] == si
        paintPip(p, a.pips[si], open)
        local before, inside = QM.Chains:DungeonInfo(chain.steps[si].id)
        p.key:SetShown(before ~= nil or inside ~= nil)
        p:ClearAllPoints()
        p:SetPoint("CENTER", lane.trackFrame, "LEFT", xAt(si), railY)
        p:Show()
    end

    -- tokens: everyone standing on their quest, side by side when they share one
    local groups, order = {}, {}
    for _, r in ipairs(a.rows) do
        local g = groups[r.spot]
        if not g then g = {}; groups[r.spot] = g; order[#order + 1] = r.spot end
        g[#g + 1] = r
    end
    local ti = 0
    local spread = TOKEN - UI.Px(3)
    local tokenY = railY + UI.Px(17)
    for _, spot in ipairs(order) do
        local g = groups[spot]
        for j, r in ipairs(g) do
            ti = ti + 1
            local t = lane.tokens[ti] or createToken(lane)
            lane.tokens[ti] = t
            paintToken(t, r)
            local x = xAt(spot) + (j - (#g + 1) / 2) * spread
            x = math.max(TOKEN / 2, math.min(trackW - TOKEN / 2, x))
            moveToken(t, x, tokenY)
            t:SetFrameLevel(lane.trackFrame:GetFrameLevel() + 3 + j)
            t:Show()
        end
    end
    for i = ti + 1, #lane.tokens do
        local t = lane.tokens[i]
        t:Hide(); t.x = nil; moving[t] = nil
    end

    -- open?
    local height = LANE_H
    if openKey == chain.key then
        if not lane.open:IsShown() then lane.open:Show(); lane.open.fade:Play() end
        local openW = width - NAME_W - UI.Px(6) - 8
        local h = drawOpen(lane, a, openW)
        lane.open:SetHeight(h)
        lane.openBg:Show()
        height = LANE_H + h + UI.Px(6)
    else
        lane.open:Hide()
        lane.openBg:Hide()
    end
    lane:SetHeight(height)
    return height
end

---------------------------------------------------------------------------
-- Right side: best zone, zones, next steps
---------------------------------------------------------------------------
local function sideRow(i)
    local rows = side.rows
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, side)
    r:SetHeight(UI.Px(34))
    fill(r, { 1, 1, 1 }, "HIGHLIGHT", 0, 0.05)
    r.iconBg = r:CreateTexture(nil, "ARTWORK")
    r.iconBg:SetSize(UI.Px(26), UI.Px(26))
    r.iconBg:SetPoint("TOPLEFT", 0, -2)
    r.iconBg:SetColorTexture(0.1, 0.1, 0.1, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.icon:SetPoint("TOPLEFT", r.iconBg, "TOPLEFT", 2, -2)
    r.icon:SetPoint("BOTTOMRIGHT", r.iconBg, "BOTTOMRIGHT", -2, 2)
    r.text = text(r, 12, P.text)
    r.text:SetPoint("TOPLEFT", r.iconBg, "TOPRIGHT", 9, -2)
    r.text:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.text:SetWordWrap(true)
    r.text:SetJustifyV("TOP")
    r:SetScript("OnLeave", hideTip)
    rows[i] = r
    return r
end

local function zoneRow(i)
    local zr = side.zoneRows[i]
    if zr then return zr end
    zr = CreateFrame("Frame", nil, side)
    zr:SetHeight(UI.Px(18))
    zr.name = text(zr, 11.5, P.text)
    zr.name:SetPoint("LEFT")
    zr.name:SetWidth(UI.Px(96))
    zr.count = text(zr, 11.5, P.muted)
    zr.count:SetPoint("RIGHT")
    zr.count:SetJustifyH("RIGHT")
    zr.count:SetWidth(UI.Px(24))
    zr.track = line(zr, { 0.118, 0.157, 0.251 }, 1, "ARTWORK")
    zr.track:SetHeight(UI.Px(7))
    zr.track:SetPoint("LEFT", zr.name, "RIGHT", 6, 0)
    zr.track:SetPoint("RIGHT", zr.count, "LEFT", -6, 0)
    zr.bar = zr:CreateTexture(nil, "ARTWORK", nil, 1)
    zr.bar:SetHeight(UI.Px(7))
    zr.bar:SetPoint("LEFT", zr.track, "LEFT")
    side.zoneRows[i] = zr
    return zr
end

local ICON = {
    share = "Interface\\Icons\\INV_Letter_15",
    ask   = "Interface\\Icons\\INV_Letter_15",
    ready = "Interface\\Icons\\Achievement_Quests_Completed_01",
    far   = "Interface\\Icons\\INV_Misc_Map_01",
    wait  = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    addon = "Interface\\Icons\\INV_Misc_QuestionMark",
    catch = "Interface\\Icons\\Ability_Rogue_Sprint",
}
local ICON_BG = {
    share = P.gold, ask = P.blue, ready = P.lime, far = P.blue, wait = P.muted, addon = P.muted, catch = P.gold,
}

--- The next few useful things to do, most useful first.
local function nextSteps(list)
    local out, seen, shared = {}, {}, {}
    local function add(kind, msg, onClick, tipText)
        if seen[msg] or #out >= 6 then return end
        seen[msg] = true
        out[#out + 1] = { kind = kind, text = msg, onClick = onClick, tip = tipText }
    end
    -- shares and asks first: they fix being out of step right away
    for _, a in ipairs(list) do
        if not a.otherClass then
            for si = 1, a.n do
                local label, fn = shareAction(a, si)
                if label then
                    shared[a.chain.steps[si].id] = true
                    local name = a.chain.steps[si].name or "?"
                    if label:find("^Ask") then
                        add("ask", ("%s \"%s\""):format(label, name), fn, "Pops up a Share button on their screen.")
                    else
                        add("share", ("%s: \"%s\""):format(label, name), fn, "Opens the quest log with its Share button lit up.")
                    end
                end
            end
        end
    end
    -- someone behind who has to go pick up a quest
    for _, a in ipairs(list) do
        if a.kind == "catchup" then
            for _, r in ipairs(a.catch) do
                local step = a.chain.steps[r.spot]
                if step and r.kind == "NEXT" and not shared[step.id] then
                    local who = r.member.isPlayer and "You need" or (short(r.member) .. " needs")
                    local loc = QM.Chains:StarterLocation(step)
                    add("catch", ("%s \"%s\"%s"):format(who, step.name or "?", loc and loc.name and (" from " .. loc.name) or ""),
                        loc and loc.uiMapID and function() UI.SetWaypoint(loc) end or nil,
                        loc and loc.uiMapID and "Click to mark the quest giver on your map." or nil)
                elseif step and r.kind == "ACTIVE" then
                    local who = r.member.isPlayer and "Finish" or (short(r.member) .. " is still on")
                    add("catch", ("%s \"%s\""):format(who, step.name or "?"))
                end
            end
        end
    end
    -- turn-ins
    for _, a in ipairs(list) do
        if a.ready then
            local step = a.chain.steps[a.rows[1].spot]
            add("ready", ("Turn in \"%s\" together"):format(step and step.name or "?"))
        elseif a.kind ~= "solo" then
            for _, r in ipairs(a.rows) do
                if r.kind == "READY" then
                    local step = a.chain.steps[r.spot]
                    local who = r.member.isPlayer and "You can" or (short(r.member) .. " can")
                    add("ready", ("%s turn in \"%s\""):format(who, step and step.name or "?"))
                end
            end
        end
    end
    -- people far away (or, in the guild view, offline)
    local members = roster()
    local far = QM.char.farDistance or 150
    for _, m in ipairs(members) do
        if offline(m) then
            add("wait", ("%s is offline. Showing where they were %s"):format(colored(m), QM.Guild.AgeText(QM.Guild:Age(m))))
        elseif not m.isPlayer and not m.guild then
            local d = QM.Party:Distance(m)
            if d and d > far then
                add("far", ("%s is %d yards away"):format(colored(m), d))
            elseif not d then
                local zone = QM.Party:ZoneName(m)
                local mine = QM.Party:ZoneName(members[1])
                if zone and mine and zone ~= mine then add("far", ("%s is in %s"):format(colored(m), zone)) end
            end
        end
    end
    -- waiting on levels
    for _, a in ipairs(list) do
        for _, r in ipairs(a.stuck or {}) do
            local step = a.chain.steps[r.spot]
            if r.needLevel and step then
                local who = r.member.isPlayer and "You need" or (short(r.member) .. " needs")
                add("wait", ("%s level %d for \"%s\""):format(who, r.needLevel, step.name or "?"))
            end
        end
    end
    for _, m in ipairs(members) do
        if not m.isPlayer and not QM.Party:HasAddon(m) then
            add("addon", ("%s doesn't have Fellowstep, so we only see their quest log"):format(colored(m)))
        end
    end
    return out
end

--- Which zone has the most the whole group can do together.
local function bestZone(list)
    local zones, order = {}, {}
    for _, a in ipairs(list) do
        if not a.otherClass then
            local name = a.chain.zoneName or "Somewhere"
            local z = zones[name]
            if not z then z = { name = name, chains = 0, all = 0, catch = 0 }; zones[name] = z; order[#order + 1] = z end
            z.chains = z.chains + 1
            -- counts as "everyone can do" only when every party member is in it
            local everyone = #a.considered >= #roster()
            if everyone and a.kind ~= "waiting" then z.all = z.all + 1 end
            if a.kind == "catchup" then
                z.catch = z.catch + 1
                if not z.target then
                    for _, r in ipairs(a.catch) do
                        if r.kind == "NEXT" then z.target = a.chain.steps[r.spot] break end
                    end
                end
            end
        end
    end
    local members = roster()
    for _, z in ipairs(order) do
        z.here = 0
        for _, m in ipairs(members) do
            if QM.Party:ZoneName(m) == z.name then z.here = z.here + 1 end
        end
        z.score = z.all * 2 + z.catch * 2 + z.chains + z.here * 0.5
    end
    table.sort(order, function(x, y)
        if x.score ~= y.score then return x.score > y.score end
        return x.name < y.name
    end)
    return order
end

local function drawSide(list)
    local zones = bestZone(list)
    local members = roster()
    local solo = #members < 2
    local best = zones[1]
    local card = side.card
    if best then
        card.zone:SetText(best.name)
        local words
        if solo then
            words = ("%d %s here"):format(best.chains, best.chains == 1 and "chain" or "chains")
        else
            local who = #members == 2 and "both of you" or ("all %d of you"):format(#members)
            words = ("%d %s %s can do"):format(best.all, best.all == 1 and "chain" or "chains", who)
            if best.catch > 0 then words = words .. (", %d to catch up on"):format(best.catch) end
        end
        card.words:SetText(words)
        card.label:SetText(solo and "Most of your chains are in" or "Best place to quest together")
        for i, d in ipairs(card.dots) do d:Hide(); d.ring:Hide() end
        local di = 0
        for _, m in ipairs(members) do
            if di < 5 and QM.Party:ZoneName(m) == best.name then
                di = di + 1
                local d = card.dots[di]
                local c = classRGB(m)
                d:SetVertexColor(c[1], c[2], c[3])
                d:Show()
                d.ring:Show()
            end
        end
        card.dotsNote:ClearAllPoints()
        if di > 0 then
            card.dotsNote:SetPoint("LEFT", card.dots[di], "RIGHT", 6, 0)
        else
            card.dotsNote:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 14)
        end
        card.dotsNote:SetText(di == 0 and "Nobody is there yet" or (di == #members and "Everyone is here" or "here now"))
        local target = best.target
        local loc = target and QM.Chains:StarterLocation(target)
        if loc and loc.uiMapID then
            card.go:SetLabel("Mark next quest")
            card.go:SetScript("OnClick", function() UI.SetWaypoint(loc) end)
            card.go:SetScript("OnEnter", function(self)
                tip(self, target.name or "Next quest", ("Marks %s on your map, where the player who is behind picks it up."):format(loc.name or "the quest giver"))
            end)
            card.go:Show()
        else
            card.go:Hide()
        end
        card:Show()
    else
        card:Hide()
    end

    -- zone bars
    local top = zones[1] and zones[1].chains or 1
    local shown = 0
    for i, z in ipairs(zones) do
        if i > 4 then break end
        shown = i
        local zr = zoneRow(i)
        zr.name:SetText(z.name)
        zr.count:SetText(z.chains)
        local c = i == 1 and P.gold or { 0.498, 0.553, 0.690 }
        zr.bar:SetColorTexture(c[1], c[2], c[3], 1)
        zr:ClearAllPoints()
        zr:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -UI.Px(12) - (i - 1) * UI.Px(21))
        zr:SetPoint("RIGHT", side, "RIGHT", -UI.Px(18), 0)
        zr:Show()
        local trackW = SIDE_W - UI.Px(32) - UI.Px(96) - UI.Px(24) - 12
        zr.bar:SetWidth(math.max(2, trackW * z.chains / top))
    end
    for i = shown + 1, #side.zoneRows do side.zoneRows[i]:Hide() end

    -- next steps
    local anchorY = UI.Px(14) + shown * UI.Px(21)
    side.nextTitle:ClearAllPoints()
    side.nextTitle:SetPoint("TOPLEFT", best and card or side, best and "BOTTOMLEFT" or "TOPLEFT", best and 0 or UI.Px(18), -anchorY - UI.Px(8))
    local steps = nextSteps(list)
    side.nextTitle:SetShown(#steps > 0 or not solo)
    local y = 0
    for _, r in ipairs(side.rows) do r:Hide() end
    for i, s in ipairs(steps) do
        local r = sideRow(i)
        r.icon:SetTexture(ICON[s.kind] or ICON.addon)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local c = ICON_BG[s.kind] or P.muted
        r.iconBg:SetColorTexture(c[1], c[2], c[3], 1)
        r.text:SetText(s.text)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", side.nextTitle, "BOTTOMLEFT", 0, -UI.Px(8) - y)
        r:SetPoint("RIGHT", side, "RIGHT", -UI.Px(16), 0)
        local h = math.max(UI.Px(30), (r.text:GetStringHeight() or 14) + UI.Px(8))
        r:SetHeight(h)
        r:SetScript("OnClick", s.onClick)
        r:SetScript("OnEnter", s.tip and function(self) tip(self, "Next step", s.tip, "ANCHOR_LEFT") end or nil)
        r:Show()
        y = y + h + UI.Px(4)
    end
    if #steps == 0 and not solo then
        local r = sideRow(1)
        r.icon:SetTexture("Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend")
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.iconBg:SetColorTexture(P.green[1], P.green[2], P.green[3], 1)
        r.text:SetText("Nothing to fix. You're all in step.")
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", side.nextTitle, "BOTTOMLEFT", 0, -UI.Px(8))
        r:SetPoint("RIGHT", side, "RIGHT", -UI.Px(16), 0)
        r:SetHeight(UI.Px(30))
        r:SetScript("OnClick", nil)
        r:SetScript("OnEnter", nil)
        r:Show()
    end
end

---------------------------------------------------------------------------
-- Header: the in-step ring and the party
---------------------------------------------------------------------------
local RING_DOTS = 18

local function drawHeader(list)
    local inStep, total = 0, 0
    for _, a in ipairs(list) do
        if not a.otherClass and a.kind ~= "solo" then
            total = total + 1
            if a.kind == "together" then inStep = inStep + 1 end
        end
    end
    local hd = frame.head
    local solo = total == 0
    local lit = solo and RING_DOTS or (total > 0 and math.floor(RING_DOTS * inStep / total + 0.5) or 0)
    for i, d in ipairs(hd.ringDots) do
        local c = i <= lit and P.gold or P.track
        d:SetVertexColor(c[1], c[2], c[3])
    end
    if solo then
        hd.big:SetText(#list)
        hd.small:SetText(#list == 1 and "chain" or "chains")
        if guildView() then
            hd.sub:SetText(#roster() < 2 and "No guildmates have shared yet" or "Waiting for their quest data")
        else
            hd.sub:SetText(#roster() < 2 and "You're solo. Invite someone to compare."
                or "Waiting for your group's quest data")
        end
    else
        hd.big:SetText(("%d/%d"):format(inStep, total))
        hd.small:SetText("in step")
        if inStep == total then
            hd.sub:SetText(guildView() and "You're in step on every chain" or "Your party is in step on every chain")
        else
            hd.sub:SetText(("In step on %d of %d chains"):format(inStep, total))
        end
    end

    -- party cards
    local members = roster()
    for _, c in ipairs(hd.cards) do c:Hide() end
    local guildOn = QM.Guild:IsOn()
    hd.sub:SetShown(not guildOn)
    local blockW = hd.title:GetStringWidth() or UI.Px(140)
    if guildOn then
        local row = frame.partyTab:GetWidth() + 2 + frame.guildTab:GetWidth()
        if guildView() then row = row + 8 + frame.fellows:GetWidth() end
        blockW = math.max(blockW, row)
    else
        blockW = math.max(blockW, math.min(hd.sub:GetStringWidth() or 0, UI.Px(240)))
    end
    local left = UI.Px(16) + hd.ringBox:GetWidth() + 12 + blockW + UI.Px(20)
    local right = UI.Px(14) + hd.close:GetWidth() + hd.gear:GetWidth() + hd.classic:GetWidth() + 12 + UI.Px(16)
    hd.cardsBox:ClearAllPoints()
    hd.cardsBox:SetPoint("LEFT", hd, "LEFT", left, 0)
    local avail = (frame:GetWidth() or W) - left - right
    local gap = 6
    local cardW = math.min(UI.Px(170), math.floor((avail - (#members - 1) * gap) / math.max(1, #members)))
    local iconOnly = cardW < UI.Px(96) -- too narrow for names: just the class icons (hover for details)
    if iconOnly then cardW = UI.Px(46) end
    local x = 0
    for i, m in ipairs(members) do
        local c = hd.cards[i]
        if not c then
            c = CreateFrame("Button", nil, hd.cardsBox)
            c:SetHeight(UI.Px(44))
            c.bg = fill(c, P.card, "BACKGROUND")
            c.border = UI.Border(c, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
            c.ring = disc(c, UI.Px(36), P.gold, "ARTWORK", 0)
            c.ring:SetPoint("LEFT", 5, 0)
            c.icon = c:CreateTexture(nil, "ARTWORK", nil, 1)
            c.icon:SetSize(UI.Px(32), UI.Px(32))
            c.icon:SetPoint("CENTER", c.ring, "CENTER")
            c.name = text(c, 12.5)
            c.name:SetPoint("TOPLEFT", c.ring, "TOPRIGHT", 7, -2)
            c.meta = text(c, 10.5, P.muted)
            c.meta:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3)
            c:SetScript("OnLeave", hideTip)
            hd.cards[i] = c
        end
        c:SetWidth(cardW)
        c:ClearAllPoints()
        c:SetPoint("LEFT", hd.cardsBox, "LEFT", x, 0)
        x = x + cardW + gap
        c.name:SetShown(not iconOnly)
        c.meta:SetShown(not iconOnly)
        local rgb = classRGB(m)
        c.name:SetText(short(m))
        c.name:SetTextColor(rgb[1], rgb[2], rgb[3])
        c.name:SetWidth(cardW - UI.Px(52))
        local zone = QM.Party:ZoneName(m) or "?"
        if offline(m) then
            c.meta:SetText(("Lv %d · %s"):format(QM.Party:Level(m), QM.Guild.AgeText(QM.Guild:Age(m))))
        else
            c.meta:SetText(("Lv %d · %s"):format(QM.Party:Level(m), zone))
        end
        c:SetAlpha(offline(m) and 0.6 or 1)
        c.meta:SetWidth(cardW - UI.Px(52))
        local ringC = m.isPlayer and P.gold or (QM.Party:HasAddon(m) and P.edge or { 0.3, 0.3, 0.3 })
        c.ring:SetVertexColor(ringC[1], ringC[2], ringC[3])
        local classFile = QM.Party:ClassFile(m)
        local coords = classFile and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
        if coords then
            c.icon:SetTexture(CLASS_CIRCLES)
            c.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        else
            c.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        c:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(short(m) .. (m.isPlayer and " (you)" or ""), rgb[1], rgb[2], rgb[3])
            GameTooltip:AddLine(("Level %d · %s"):format(QM.Party:Level(m), zone), 0.8, 0.8, 0.8)
            if offline(m) then GameTooltip:AddLine("Offline · as of " .. QM.Guild.AgeText(QM.Guild:Age(m)), 0.6, 0.6, 0.6) end
            if m.fake then GameTooltip:AddLine("Pretend player (test mode)", 0.6, 0.6, 0.6) end
            if not m.isPlayer and not QM.Party:HasAddon(m) then
                GameTooltip:AddLine("Doesn't have Fellowstep", 1, 0.5, 0.4)
            end
            local d = not m.isPlayer and QM.Party:Distance(m)
            if d then GameTooltip:AddLine(("%d yards away"):format(d), 1, 1, 1) end
            GameTooltip:Show()
        end)
        c:Show()
    end
    hd.cardsBox:SetWidth(math.max(10, x - gap))
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------
local function createFrame()
    layout()
    frame = CreateFrame("Frame", "FellowstepTrailFrame", UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H, math.max(1900, W), math.max(1200, H))
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
    end
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePoint() end)
    frame:Hide()
    tinsert(UISpecialFrames, "FellowstepTrailFrame")
    place()

    -- ground: soft shadow, night gradient, thin frame
    local shadow = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetPoint("TOPLEFT", -14, 14)
    shadow:SetPoint("BOTTOMRIGHT", 14, -14)
    shadow:SetTexture("Interface\\Buttons\\WHITE8X8")
    shadow:SetVertexColor(0, 0, 0, 0.35)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetAllPoints()
    gradient(bg, "VERTICAL", P.bottom, P.top)
    local edges = CreateFrame("Frame", nil, frame)
    edges:SetAllPoints()
    edges:SetFrameLevel(frame:GetFrameLevel() + 30)
    UI.Border(edges, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)

    -- open with a quick fade
    frame.fadeIn = frame:CreateAnimationGroup()
    local fa = frame.fadeIn:CreateAnimation("Alpha")
    fa:SetFromAlpha(0)
    fa:SetToAlpha(1)
    fa:SetDuration(0.14)

    -- header
    local hd = CreateFrame("Frame", nil, frame)
    frame.head = hd
    hd:SetPoint("TOPLEFT")
    hd:SetPoint("TOPRIGHT")
    hd:SetHeight(HEADER)
    local hbg = hd:CreateTexture(nil, "BACKGROUND", nil, -5)
    hbg:SetAllPoints()
    gradient(hbg, "HORIZONTAL", P.gold, P.top, 0.12, 0)
    local hline = line(hd, P.line, 1)
    hline:SetHeight(1)
    hline:SetPoint("BOTTOMLEFT")
    hline:SetPoint("BOTTOMRIGHT")

    -- in-step ring: a circle of dots, gold for each share of chains in step
    local ringBox = CreateFrame("Frame", nil, hd)
    local R = UI.Px(26)
    ringBox:SetSize(R * 2 + 10, R * 2 + 10)
    ringBox:SetPoint("LEFT", UI.Px(16), 0)
    hd.ringDots = {}
    for i = 1, RING_DOTS do
        local angle = math.pi / 2 - (i - 1) * 2 * math.pi / RING_DOTS
        local d = disc(ringBox, UI.Px(6), P.track)
        d:SetPoint("CENTER", ringBox, "CENTER", math.cos(angle) * R, math.sin(angle) * R)
        hd.ringDots[i] = d
    end
    hd.big = text(ringBox, 16, P.gold, TITLE_FONT)
    hd.big:SetPoint("CENTER", 0, 4)
    hd.small = text(ringBox, 9.5, P.muted)
    hd.small:SetPoint("TOP", hd.big, "BOTTOM", 0, -1)

    local title = text(hd, 22, { 0.965, 0.906, 0.749 }, TITLE_FONT)
    title:SetPoint("TOPLEFT", ringBox, "TOPRIGHT", 12, -UI.Px(8))
    title:SetText("Fellowstep")
    hd.title = title
    hd.ringBox = ringBox
    hd.sub = text(hd, 12, P.muted)
    hd.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    hd.sub:SetWidth(UI.Px(240))
    -- the ring repeats the sub line on hover (the sub line makes room for the Party / Guild row)
    ringBox:EnableMouse(true)
    ringBox:SetScript("OnEnter", function(self) tip(self, "In step", hd.sub:GetText(), "ANCHOR_BOTTOMRIGHT") end)
    ringBox:SetScript("OnLeave", hideTip)

    hd.cardsBox = CreateFrame("Frame", nil, hd)
    hd.cardsBox:SetHeight(UI.Px(44))
    hd.cardsBox:SetPoint("LEFT", ringBox, "RIGHT", UI.Px(260), 0)
    hd.cards = {}

    local close = flatButton(hd, "X", false, BTN_H)
    close:SetPoint("RIGHT", -UI.Px(14), 0)
    close:SetScript("OnClick", function() frame:Hide() end)
    local gear = flatButton(hd, "Settings", false)
    gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
    gear:SetScript("OnClick", function() QM:Fire("QM_OPEN_SETTINGS") end)
    local classic = flatButton(hd, "Tree view", false)
    classic:SetPoint("RIGHT", gear, "LEFT", -6, 0)
    classic:SetScript("OnClick", function()
        QM.char.trailView = false
        frame:Hide()
        QM.Matrix:Open()
        QM:Fire("QM_SETTINGS_CHANGED")
    end)
    classic:SetScript("OnEnter", function(self) tip(self, "Tree view", "Switches back to the classic Fellowstep window, with each chain drawn as a tree. Its Trail View button brings you back here.") end)
    classic:SetScript("OnLeave", hideTip)

    -- Party / Guild switch (with Guild mode on in settings)
    local function pickSource(src)
        QM.char.trailSource = src
        openKey = nil
        Trail:Refresh()
    end
    frame.partyTab = flatButton(hd, "Party", true, UI.Px(56))
    frame.partyTab:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
    frame.partyTab:SetHeight(UI.Px(20))
    frame.partyTab:SetScript("OnClick", function() pickSource("party") end)
    frame.guildTab = flatButton(hd, "Guild", false, UI.Px(56))
    frame.guildTab:SetPoint("LEFT", frame.partyTab, "RIGHT", 2, 0)
    frame.guildTab:SetHeight(UI.Px(20))
    frame.guildTab:SetScript("OnClick", function() pickSource("guild") end)
    frame.guildTab:SetScript("OnEnter", function(self)
        tip(self, "Guild", "Guildmates with Fellowstep, even when they're offline or not in your group. Offline players show where they were when they last played.")
    end)
    frame.guildTab:SetScript("OnLeave", hideTip)
    -- who the Guild tab compares you with
    frame.fellows = flatButton(hd, "Guildmates", false, UI.Px(120))
    frame.fellows:SetPoint("LEFT", frame.guildTab, "RIGHT", 8, 0)
    frame.fellows:SetHeight(UI.Px(20))
    frame.fellows:SetScript("OnClick", function(self) Trail:FellowsMenu(self) end)
    frame.fellows:SetScript("OnEnter", function(self)
        tip(self, "Choose guildmates", "Pick up to 4 guildmates to show next to you. With nobody picked it shows the 4 who shared most recently.")
    end)
    hd.classic, hd.gear, hd.close = classic, gear, close
    frame.fellows:SetScript("OnLeave", hideTip)

    -- right side
    side = CreateFrame("Frame", nil, frame)
    side:SetPoint("TOPRIGHT", 0, -HEADER)
    side:SetPoint("BOTTOMRIGHT", 0, FOOTER)
    side:SetWidth(SIDE_W)
    fill(side, P.side, "BACKGROUND", -4, 0.45)
    local sline = line(side, P.line, 1)
    sline:SetWidth(1)
    sline:SetPoint("TOPLEFT")
    sline:SetPoint("BOTTOMLEFT")
    side.rows, side.zoneRows = {}, {}

    local card = CreateFrame("Frame", nil, side)
    side.card = card
    card:SetPoint("TOPLEFT", UI.Px(16), -UI.Px(16))
    card:SetPoint("TOPRIGHT", -UI.Px(16), -UI.Px(16))
    card:SetHeight(UI.Px(118))
    local cbg = card:CreateTexture(nil, "BACKGROUND")
    cbg:SetAllPoints()
    gradient(cbg, "VERTICAL", { 0.082, 0.102, 0.165 }, { 0.165, 0.141, 0.071 })
    UI.Border(card, { 0.361, 0.290, 0.110, 1 }, 1)
    card.label = text(card, 11.5, { 0.851, 0.722, 0.400 })
    card.label:SetPoint("TOPLEFT", 12, -10)
    card.zone = text(card, 24, { 0.984, 0.902, 0.651 }, TITLE_FONT)
    card.zone:SetPoint("TOPLEFT", card.label, "BOTTOMLEFT", 0, -5)
    card.zone:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    card.words = text(card, 12, { 0.847, 0.800, 0.690 })
    card.words:SetPoint("TOPLEFT", card.zone, "BOTTOMLEFT", 0, -4)
    card.words:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    card.words:SetWordWrap(true)
    card.dots = {}
    for i = 1, 5 do
        local d = disc(card, UI.Px(14), P.text, "ARTWORK", 1)
        d.ring = disc(card, UI.Px(18), { 0.08, 0.10, 0.17 }, "ARTWORK", 0)
        d:SetPoint("BOTTOMLEFT", 12 + (i - 1) * UI.Px(18), 12)
        d.ring:SetPoint("CENTER", d, "CENTER")
        card.dots[i] = d
    end
    card.dotsNote = text(card, 10.5, P.muted)
    card.go = flatButton(card, "Mark next quest", true)
    card.go:SetHeight(UI.Px(20))
    card.go:SetPoint("BOTTOMRIGHT", -10, 9)
    card.go:SetScript("OnLeave", hideTip)

    side.nextTitle = text(side, 14, { 0.965, 0.906, 0.749 }, TITLE_FONT)
    side.nextTitle:SetText("Next steps")

    -- the trails
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 0, -HEADER)
    body:SetPoint("BOTTOMRIGHT", -SIDE_W, FOOTER)
    scroll = makeScroll(body)
    scroll:SetPoint("TOPLEFT", UI.Px(14), -UI.Px(8))
    scroll:SetPoint("BOTTOMRIGHT", -UI.Px(8), UI.Px(4))
    frame.empty = text(body, 13, P.muted)
    frame.empty:SetPoint("TOP", 0, -UI.Px(80))
    frame.empty:SetWidth(UI.Px(440))
    frame.empty:SetWordWrap(true)
    frame.empty:SetJustifyH("CENTER")

    -- footer
    local foot = CreateFrame("Frame", nil, frame)
    foot:SetPoint("BOTTOMLEFT")
    foot:SetPoint("BOTTOMRIGHT")
    foot:SetHeight(FOOTER)
    fill(foot, { 0.039, 0.063, 0.125 }, "BACKGROUND", -4)
    local fline = line(foot, P.line, 1)
    fline:SetHeight(1)
    fline:SetPoint("TOPLEFT")
    fline:SetPoint("TOPRIGHT")
    frame.footLeft = text(foot, 11, P.faint)
    frame.footLeft:SetPoint("LEFT", UI.Px(16), 0)
    frame.levelOnly = flatButton(foot, "My level only", false)
    frame.levelOnly:SetPoint("LEFT", frame.footLeft, "RIGHT", UI.Px(12), 0)
    frame.levelOnly:SetHeight(UI.Px(19))
    frame.levelOnly:SetScript("OnClick", function()
        QM.char.trailLevelOnly = not QM.char.trailLevelOnly
        Trail:Refresh()
    end)
    frame.levelOnly:SetScript("OnEnter", function(self)
        tip(self, "My level only", "Only show chains where the quest you're on (or next) suits your level: you can pick it up within 2 levels and it isn't 7 or more levels below you. Finished chains are hidden too.", "ANCHOR_TOP")
    end)
    frame.levelOnly:SetScript("OnLeave", hideTip)
    frame.footRight = text(foot, 11, P.faint)
    frame.footRight:SetPoint("RIGHT", -UI.Px(30), 0)
    frame.footRight:SetText("Hover a player for their objectives · click a chain to open it")

    -- resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        QM.char.trailSize = { math.floor(frame:GetWidth()), math.floor(frame:GetHeight()) }
        savePoint()
        Trail:Refresh()
    end)
    frame:SetScript("OnSizeChanged", function() if frame:IsShown() then Trail:Refresh() end end)

    -- tokens glide to their new quest; the list updates every few seconds for distances
    local tick = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        for t in pairs(moving) do
            if not t.x or not t.goalX then moving[t] = nil break end
            local k = math.min(1, elapsed * 10)
            t.x = t.x + (t.goalX - t.x) * k
            t.y = t.y + (t.goalY - t.y) * k
            if math.abs(t.goalX - t.x) < 0.3 and math.abs(t.goalY - t.y) < 0.3 then
                t.x, t.y = t.goalX, t.goalY
                moving[t] = nil
            end
            t:ClearAllPoints()
            t:SetPoint("CENTER", t:GetParent(), "LEFT", t.x, t.y)
        end
        tick = tick + elapsed
        if tick > 4 then tick = 0; Trail:Refresh() end
    end)
    frame:SetScript("OnHide", function()
        QM.QuestText:Hide()
        wipe(moving)
    end)
end

---------------------------------------------------------------------------
-- Drawing everything
---------------------------------------------------------------------------
local function guildChains()
    local ids = {}
    for id in pairs(QM.Log.active) do ids[id] = true end
    for _, m in ipairs(roster()) do
        if m.guild and m.card then for id in pairs(m.card.quests) do ids[id] = true end end
    end
    local list, seen = {}, {}
    for id in pairs(ids) do
        local chain = QM.Chains:ForQuest(id)
        if chain and not seen[chain.key] then seen[chain.key] = true; list[#list + 1] = chain end
    end
    return list
end

local function groupChains()
    local guild = guildView()
    local all = guild and guildChains() or QM.Chains:ForGroup()
    if pinned then
        local present = false
        for _, c in ipairs(all) do if c.key == pinned.key then present = true end end
        if not present then table.insert(all, pinned) end
    end
    for _, chain in ipairs(all) do
        if guild then
            for _, m in ipairs(roster()) do
                if m.guild then QM.Guild:Ask(m, QM.Chains:AllIds(chain)) end
            end
        else
            QM.Chains:AskAbout(chain)
        end
    end
    return all
end

-- "My level only": the quest you're on (or next) in this chain suits your level now:
-- you can pick it up within 2 levels, and it isn't 7+ levels below you. Finished chains drop out.
local function fitsMyLevel(a)
    local r = a.rows[1]
    if not r or r.kind == "DONE" then return false end
    local step = a.chain.steps[r.spot]
    if not step then return true end
    local lvl = QM.Party:Level(r.member) or 0
    if (step.requiredLevel or 0) > lvl + 2 then return false end
    local ql = step.questLevel
    if ql and ql > 0 and ql < lvl - 6 then return false end
    return true
end

local hiddenByLevel = 0
local function draw()
    if not frame or not frame:IsShown() then return end
    local chains = groupChains()
    wipe(analyses)
    hiddenByLevel = 0
    for _, chain in ipairs(chains) do
        local a = analyze(chain)
        if QM.char.trailLevelOnly and not fitsMyLevel(a) then
            hiddenByLevel = hiddenByLevel + 1
        else
            analyses[#analyses + 1] = a
        end
    end
    drawHeader(analyses)
    drawSide(analyses)

    local content = scroll.child
    local width = math.max(200, scroll:GetWidth() - UI.Px(8))
    content:SetWidth(width)
    for _, l in ipairs(lanes) do l:Hide() end
    for _, h in ipairs(headers) do h:Hide() end
    local y, li, hi = 0, 0, 0
    local openFound = false
    -- one group per zone, the best zone to quest in together first; other classes last
    local groups, byZone = {}, {}
    local function groupFor(name)
        local g = byZone[name]
        if not g then g = { zone = name, list = {} }; byZone[name] = g; groups[#groups + 1] = g end
        return g
    end
    local zoneOrder = bestZone(analyses)
    for _, z in ipairs(zoneOrder) do groupFor(z.name) end
    for _, a in ipairs(analyses) do
        local g = a.otherClass and groupFor(OTHER_CLASSES) or groupFor(a.chain.zoneName or "Somewhere")
        table.insert(g.list, a)
    end
    local best = zoneOrder[1] and zoneOrder[1].name
    local folded = QM.char.trailFolded or {}
    for _, g in ipairs(groups) do
        local list = g.list
        if #list > 0 then
            table.sort(list, function(x, y)
                local rx, ry = KIND_RANK[x.kind] or 9, KIND_RANK[y.kind] or 9
                if rx ~= ry then return rx < ry end
                if x.kind == "catchup" and x.gap ~= y.gap then return x.gap > y.gap end
                return (x.chain.title or "") < (y.chain.title or "")
            end)
            -- what's going on in this zone, in a few words
            local count = {}
            for _, a in ipairs(list) do count[a.kind] = (count[a.kind] or 0) + 1 end
            local words = {}
            if g.zone == best and #groups > 1 and g.zone ~= OTHER_CLASSES then words[#words + 1] = "best spot" end
            if count.catchup then words[#words + 1] = count.catchup .. " to catch up" end
            if count.together then words[#words + 1] = count.together .. " in step" end
            if count.waiting then words[#words + 1] = count.waiting .. " waiting" end
            if count.checking then words[#words + 1] = count.checking .. " checking" end
            if count.solo then words[#words + 1] = count.solo .. (count.solo == 1 and " chain" or " chains") end
            local color = P.muted
            if g.zone == OTHER_CLASSES then color = P.faint
            elseif count.catchup then color = P.gold
            elseif count.together and not count.waiting and not count.checking then color = P.green
            elseif count.solo then color = P.gold end
            hi = hi + 1
            local h = laneHeader(hi, content)
            h.zone = g.zone
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y)
            h:SetWidth(width)
            h.title:SetText(g.zone)
            setColor(h.title, g.zone == OTHER_CLASSES and P.faint or P.ink)
            h.dot:SetVertexColor(color[1], color[2], color[3])
            h.note:SetText(table.concat(words, " · "))
            local isFolded = folded[g.zone]
            h.fold:SetText(isFolded and ("+ " .. #list) or "-")
            h:Show()
            y = y + UI.Px(28)
            if not isFolded then
                for _, a in ipairs(list) do
                    li = li + 1
                    local lane = lanes[li]
                    if not lane then lane = createLane(content); lanes[li] = lane end
                    -- a lane showing a different chain than last time: don't glide tokens across
                    if lane.key ~= a.chain.key then
                        for _, t in ipairs(lane.tokens) do t.x = nil; moving[t] = nil end
                        lane.open:Hide()
                        lane.key = a.chain.key
                    end
                    if a.chain.key == openKey then openFound = true end
                    lane:ClearAllPoints()
                    lane:SetPoint("TOPLEFT", 0, -y)
                    lane:Show()
                    local lh = drawLane(lane, a, width)
                    y = y + lh + UI.Px(2)
                end
            end
            y = y + UI.Px(6)
        end
    end
    if openKey and not openFound then openKey = nil end
    content:SetHeight(math.max(10, y))
    scroll:Apply(scroll.pos)
    scroll.goal = math.min(scroll.goal, scroll:Range())

    if #chains == 0 then
        if not QM.Chains:Source() then
            frame.empty:SetText("Quest chain data is missing. Install QuestieDB on WoW: Forever, or Grail on retail, then /reload.")
        else
            frame.empty:SetText(hiddenByLevel > 0 and "Every chain is hidden by My level only (bottom left). Click it to show them all." or guildView() and "No quest chains yet. Guildmates show up here once they share their quests: they need this version of Fellowstep."
                or "No quest chains yet. When anyone in your group picks up a quest that's part of a chain, its trail shows up here.")
        end
        frame.empty:Show()
    else
        frame.empty:Hide()
    end
    frame.partyTab:SetPrimary(not guildView())
    frame.guildTab:SetPrimary(guildView())
    frame.partyTab:SetShown(QM.Guild:IsOn())
    frame.guildTab:SetShown(QM.Guild:IsOn())
    frame.fellows:SetShown(guildView())
    frame.levelOnly:SetPrimary(QM.char.trailLevelOnly)
    frame.levelOnly:SetLabel(QM.char.trailLevelOnly and hiddenByLevel > 0
        and ("My level only  (%d hidden)"):format(hiddenByLevel) or "My level only")
    if guildView() then
        local n = 0
        for _ in pairs(QM.char.guildFellows or {}) do n = n + 1 end
        frame.fellows:SetLabel(n > 0 and ("Guildmates  %d/4"):format(math.min(n, 4)) or "Guildmates  (recent)")
    end
    if guildView() then
        local on = 0
        for _, m in ipairs(roster()) do if m.guild and m.online then on = on + 1 end end
        frame.footLeft:SetText(("Guild: %d shown, %d online now"):format(#roster() - 1, on))
    elseif QM.Test and QM.Test:IsOn() then
        frame.footLeft:SetText("|cfff2c14eTest mode:|r pretend players fill your group")
    else
        local n = #roster()
        frame.footLeft:SetText(n < 2 and "Solo" or ("%d in your group"):format(n))
    end
end

--- Pick which guildmates the guild view shows: a panel with a search box and up to 4 ticks
--- (none picked: the 4 heard from most recently).
local MAX_FELLOWS = 4
local picker
local function pickedCount()
    local n = 0
    for _ in pairs(QM.char.guildFellows or {}) do n = n + 1 end
    return n
end

local function fillPicker()
    local picked = QM.char.guildFellows
    local query = (picker.search:GetText() or ""):lower()
    local nowT = (GetServerTime and GetServerTime()) or time()
    local list = {}
    for _, c in ipairs(QM.Guild:Known()) do
        if query == "" or QM.ShortName(c.name):lower():find(query, 1, true) then list[#list + 1] = c end
    end
    -- picked first, then online, then most recent
    table.sort(list, function(a, b)
        local pa, pb = picked[a.name] and 1 or 0, picked[b.name] and 1 or 0
        if pa ~= pb then return pa > pb end
        local oa, ob = QM.Guild:IsOnline(a.name) and 1 or 0, QM.Guild:IsOnline(b.name) and 1 or 0
        if oa ~= ob then return oa > ob end
        return (a.t or 0) > (b.t or 0)
    end)
    local n = pickedCount()
    local full = n >= MAX_FELLOWS
    local rowH = UI.Px(26)
    for _, r in ipairs(picker.rows) do r:Hide() end
    for i, c in ipairs(list) do
        local r = picker.rows[i]
        if not r then
            r = CreateFrame("Button", nil, picker.content)
            r:SetHeight(rowH)
            r.hl = fill(r, { 1, 1, 1 }, "HIGHLIGHT", 0, 0.06)
            r.box = CreateFrame("Frame", nil, r)
            r.box:SetSize(UI.Px(14), UI.Px(14))
            r.box:SetPoint("LEFT", UI.Px(8), 0)
            r.boxBg = fill(r.box, P.track, "BACKGROUND")
            UI.Border(r.box, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
            r.tick = r.box:CreateTexture(nil, "ARTWORK")
            r.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            r.tick:SetPoint("CENTER")
            r.tick:SetSize(UI.Px(18), UI.Px(18))
            r.name = text(r, 12.5)
            r.name:SetPoint("LEFT", r.box, "RIGHT", UI.Px(8), 0)
            r.meta = text(r, 10.5, P.muted)
            r.meta:SetPoint("RIGHT", -UI.Px(8), 0)
            picker.rows[i] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:SetPoint("RIGHT", picker.content, "RIGHT")
        local on = picked[c.name] == true
        local rgb = classRGB({ guild = true, card = c, name = c.name })
        r.name:SetText(QM.ShortName(c.name))
        r.name:SetTextColor(rgb[1], rgb[2], rgb[3])
        local online = QM.Guild:IsOnline(c.name)
        r.meta:SetText(("Lv %s · %s"):format(c.level or "?",
            online and "|cff7fdc8aonline|r" or QM.Guild.AgeText(math.max(0, nowT - (c.t or 0)))))
        r.tick:SetShown(on)
        local locked = full and not on
        r:SetAlpha(locked and 0.4 or 1)
        r:SetScript("OnClick", function()
            if on then picked[c.name] = nil
            elseif not full then picked[c.name] = true end
            fillPicker()
            Trail:Refresh()
        end)
        r:Show()
    end
    picker.content:SetHeight(math.max(1, #list * rowH))
    picker.count:SetText(("%d of %d picked"):format(math.min(n, MAX_FELLOWS), MAX_FELLOWS))
    if #list == 0 then
        picker.none:SetText(query ~= "" and "Nobody by that name has shared yet."
            or "No guildmates have shared their quests yet. They need Fellowstep 0.7.1 or newer.")
        picker.none:Show()
    else
        picker.none:Hide()
    end
end

local function createPicker()
    picker = CreateFrame("Frame", "FellowstepGuildPicker", frame)
    picker:SetFrameStrata("DIALOG")
    picker:SetSize(UI.Px(300), UI.Px(340))
    picker:EnableMouse(true)
    fill(picker, P.side, "BACKGROUND", -6, 0.98)
    UI.Border(picker, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
    picker.rows = {}

    local head = text(picker, 13, P.gold)
    head:SetPoint("TOPLEFT", UI.Px(12), -UI.Px(10))
    head:SetText("Compare me with")
    picker.count = text(picker, 11, P.muted)
    picker.count:SetPoint("TOPRIGHT", -UI.Px(12), -UI.Px(12))

    -- search box
    local sb = CreateFrame("EditBox", nil, picker)
    picker.search = sb
    sb:SetHeight(UI.Px(24))
    sb:SetPoint("TOPLEFT", UI.Px(12), -UI.Px(32))
    sb:SetPoint("TOPRIGHT", -UI.Px(12), -UI.Px(32))
    sb:SetAutoFocus(false)
    sb:SetFontObject(ChatFontNormal or GameFontHighlight)
    sb:SetTextInsets(UI.Px(8), UI.Px(8), 0, 0)
    fill(sb, P.track, "BACKGROUND")
    UI.Border(sb, { P.edge[1], P.edge[2], P.edge[3], 1 }, 1)
    local hint = text(sb, 11.5, P.faint)
    hint:SetPoint("LEFT", UI.Px(8), 0)
    hint:SetText("Search guildmates")
    sb:SetScript("OnTextChanged", function(self)
        hint:SetShown((self:GetText() or "") == "")
        fillPicker()
    end)
    sb:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then self:SetText("") else picker:Hide() end
    end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    -- scrolling list
    local scroll = CreateFrame("ScrollFrame", nil, picker)
    scroll:SetPoint("TOPLEFT", UI.Px(6), -UI.Px(64))
    scroll:SetPoint("BOTTOMRIGHT", -UI.Px(6), UI.Px(40))
    picker.content = CreateFrame("Frame", nil, scroll)
    picker.content:SetSize(UI.Px(288), 1)
    scroll:SetScrollChild(picker.content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxS = math.max(0, picker.content:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.min(maxS, math.max(0, self:GetVerticalScroll() - delta * UI.Px(52))))
    end)
    scroll:SetScript("OnSizeChanged", function(self, w) picker.content:SetWidth(w) end)
    picker.none = text(picker, 11.5, P.muted)
    picker.none:SetPoint("TOPLEFT", scroll, "TOPLEFT", UI.Px(8), -UI.Px(8))
    picker.none:SetPoint("RIGHT", scroll, "RIGHT", -UI.Px(8), 0)
    picker.none:SetJustifyH("LEFT")

    -- bottom row
    local clear = flatButton(picker, "Clear", false, UI.Px(70))
    clear:SetPoint("BOTTOMLEFT", UI.Px(12), UI.Px(10))
    clear:SetScript("OnClick", function() wipe(QM.char.guildFellows); fillPicker(); Trail:Refresh() end)
    clear:SetScript("OnEnter", function(self) tip(self, "Clear", "Untick everyone. The chart then shows the 4 guildmates who shared most recently.") end)
    clear:SetScript("OnLeave", hideTip)
    local done = flatButton(picker, "Done", true, UI.Px(70))
    done:SetPoint("BOTTOMRIGHT", -UI.Px(12), UI.Px(10))
    done:SetScript("OnClick", function() picker:Hide() end)
    local note = text(picker, 10.5, P.faint)
    note:SetPoint("LEFT", clear, "RIGHT", UI.Px(10), 0)
    note:SetPoint("RIGHT", done, "LEFT", -UI.Px(10), 0)
    note:SetText("You're always shown")

    picker:SetScript("OnHide", function() picker.search:ClearFocus() end)
    table.insert(UISpecialFrames, "FellowstepGuildPicker") -- Esc closes it
    picker:Hide() -- new frames start shown
end

function Trail:FellowsMenu(owner)
    QM.char.guildFellows = QM.char.guildFellows or {}
    if not picker then createPicker() end
    if picker:IsShown() then picker:Hide() return end
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -UI.Px(4))
    picker.search:SetText("")
    fillPicker()
    picker:Show()
end

local pending = false
function Trail:Refresh()
    if not frame or not frame:IsShown() or pending then return end
    pending = true
    C_Timer.After(0.05, function()
        pending = false
        draw()
    end)
end

--- Show the window (no toggle), e.g. from the tree window's Trail View button.
function Trail:Open()
    if not frame or not frame:IsShown() then Trail:Toggle() end
end

function Trail:Toggle()
    if QM:IsQuiet() then
        QM:Print("companion mode is on, so the UI is hidden. Type /fs quiet to turn it off.")
        return
    end
    if not frame then createFrame() end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        frame.fadeIn:Play()
        draw()
        Trail:Refresh() -- again once the window has its real size
    end
end

function Trail:IsShown() return frame and frame:IsShown() or false end
function Trail:Hide() if frame then frame:Hide() end end

--- Open the window with a quest's chain open (from the objective tracker).
function Trail:ShowChainFor(questID)
    if QM:IsQuiet() then return end
    local chain = QM.Chains:ForQuest(questID)
    if not chain then
        QM:Print("that quest isn't part of a chain I know about.")
        return
    end
    if not frame then createFrame() end
    pinned = chain
    openKey = chain.key
    if QM.char.trailFolded then QM.char.trailFolded[chain.zoneName or "Somewhere"] = nil end
    for si, step in ipairs(chain.steps) do
        if step.id == questID then picked[chain.key] = si end
    end
    if not frame:IsShown() then
        frame:Show()
        frame.fadeIn:Play()
    end
    draw()
    -- bring the open chain into view
    for _, lane in ipairs(lanes) do
        if lane:IsShown() and lane.a and lane.a.chain.key == chain.key then
            local top = scroll.child:GetTop() or 0
            local laneTop = lane:GetTop() or top
            scroll:To(top - laneTop - UI.Px(30))
            break
        end
    end
end

QM:On("QM_PARTY_CHANGED", function() Trail:Refresh() end)
QM:On("QM_CHAINS_READY", function() Trail:Refresh() end)
QM:On("QM_GUILD_CHANGED", function() Trail:Refresh() end)
QM:On("QM_REWARDS_CHANGED", function() Trail:Refresh() end)
QM:On("QM_SETTINGS_CHANGED", function()
    if frame and (QM:IsQuiet() or not QM.char.trailView) then frame:Hide() end
    Trail:Refresh()
end)
QM:On("QM_RESET_POSITIONS", function()
    QM.char.trailPoint, QM.char.trailSize = nil, nil
    if frame then place() end
end)
QM:On("QM_PROFILE_CHANGED", function()
    if not frame then return end
    place()
    Trail:Refresh()
end)
