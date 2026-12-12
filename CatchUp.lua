-- Fellowstep: Catch Up
-- The "Catch Up" tab of the Fellowstep window: where the group could quest so everyone
-- ends up together. It looks at every quest QuestieDB knows for the level of the
-- lowest-level member, asks the group which of them they've done, and ranks zones by
--   together: quests nobody has done that everyone can take (or will be able to after an
--             earlier quest in the same batch)
--   for <name>: quests only the lowest member still needs; the others can tag along
-- Left: the best zones. Right: the quests in the chosen zone. Click a quest for a waypoint
-- to its quest giver, ctrl-click for its text.

local _, QM = ...
local UI = QM.UI

local CatchUp = {}
QM.CatchUp = CatchUp

local BELOW, ABOVE = 2, 3   -- quest levels around the lowest member's level
local MAX_ZONES = 8
local BEHIND_GAP = 2        -- levels apart before someone counts as behind

---------------------------------------------------------------------------
-- Quest index: every quest with a zone and a level, by zone (built once, in slices)
---------------------------------------------------------------------------
local index, building
local byId = {}

local function buildIndex(onDone)
    if index then return onDone() end
    if building then return end
    building = true
    local Chains = QM.Chains
    local ids = Chains:AllQuestIds()
    local out = {}
    local i, total = 1, #ids
    local ticker
    ticker = C_Timer.NewTicker(0, function()
        local stop = math.min(i + 250, total)
        for k = i, stop do
            local id = ids[k]
            local ql = Chains:Field(id, "questLevel")
            local zone = Chains:Field(id, "zoneOrSort")
            if type(ql) == "number" and ql > 0 and type(zone) == "number" and zone > 0 then
                local classes = Chains:Field(id, "requiredClasses") or 0
                local flags = Chains:Field(id, "specialFlags") or 0
                local repeatable = type(flags) == "number" and flags % 2 == 1
                if classes == 0 and not repeatable and Chains:ForMe(id) then
                    local q = { id = id, ql = ql, rl = Chains:Field(id, "requiredLevel") or 0, zone = zone }
                    out[zone] = out[zone] or {}
                    table.insert(out[zone], q)
                    byId[id] = q
                end
            end
        end
        i = stop + 1
        if i > total then
            ticker:Cancel()
            index, building = out, false
            onDone()
        end
    end)
end

---------------------------------------------------------------------------
-- Working it out
---------------------------------------------------------------------------

--- Highest quest level that gives no XP at this character level (Classic rules).
local function grayLevel(level)
    if level <= 5 then return 0 end
    if level <= 39 then return level - 5 - math.floor(level / 10) end
    if level <= 59 then return level - 1 - math.floor(level / 5) end
    return level - 9
end
CatchUp.GrayLevel = grayLevel

local function idList(value)
    local out = {}
    if type(value) == "table" then
        for _, p in ipairs(value) do if type(p) == "number" then out[#out + 1] = math.abs(p) end end
    end
    return out
end

local function prereqs(q)
    if not q.pre then
        q.preGroup = idList(QM.Chains:Field(q.id, "preQuestGroup"))
        q.preSingle = idList(QM.Chains:Field(q.id, "preQuestSingle"))
        q.exclusive = idList(QM.Chains:Field(q.id, "exclusiveTo"))
        q.pre = true
    end
    return q
end

--- Can the member get to this quest: each earlier quest is done, or is itself in this
--- batch and reachable by them (checked all the way up). memo is per member.
local function reachable(q, m, inBatch, memo, level)
    local Party = QM.Party
    if memo[q.id] ~= nil then return memo[q.id] end
    memo[q.id] = false -- guards against loops in the data
    local function ok(p)
        if Party:IsCompleted(m, p) then return true end
        local pq = inBatch[p]
        return pq and pq.rl <= level and reachable(pq, m, inBatch, memo, level) or false
    end
    for _, x in ipairs(q.exclusive) do
        if Party:IsCompleted(m, x) then return false end
    end
    for _, p in ipairs(q.preGroup) do
        if not ok(p) then return false end
    end
    if #q.preSingle > 0 then
        local any = false
        for _, p in ipairs(q.preSingle) do
            if ok(p) then any = true break end
        end
        if not any then return false end
    end
    memo[q.id] = true
    return true
end

--- Returns a result table, or nil plus a reason it can't be worked out.
function CatchUp:Compute()
    local Chains, Party = QM.Chains, QM.Party
    if Chains.failed then return nil, Chains.failed end
    if not Chains.ready then return nil, "Reading quest data. This takes a few seconds after logging in." end
    if Chains:Source() ~= "questie" then return nil, "Catch Up needs QuestieDB, which knows every quest's zone and level." end
    if not index then
        buildIndex(function() QM:Fire("QM_CATCHUP_READY") end)
        return nil, "Looking through quests..."
    end

    local members, noAddon = {}, {}
    for _, m in ipairs(Party:Members()) do
        if m.isPlayer or m.fake or Party:HasAddon(m) then members[#members + 1] = m else noAddon[#noAddon + 1] = m end
    end
    local low, high, lowMember
    for _, m in ipairs(members) do
        local level = Party:Level(m)
        if not low or level < low then low, lowMember = level, m end
        high = math.max(high or level, level)
    end
    local behind = (#members > 1 and high - low >= BEHIND_GAP) and lowMember or nil

    -- every quest in the level window
    local minQL, maxQL = low - BELOW, low + ABOVE
    local batch, inBatch, ask = {}, {}, {}
    for _, list in pairs(index) do
        for _, q in ipairs(list) do
            if q.ql >= minQL and q.ql <= maxQL and q.rl <= low + 1 then
                batch[#batch + 1] = prereqs(q)
                inBatch[q.id] = q
            end
        end
    end
    for _, q in ipairs(batch) do
        ask[#ask + 1] = q.id
        for _, p in ipairs(q.preGroup) do ask[#ask + 1] = p end
        for _, p in ipairs(q.preSingle) do ask[#ask + 1] = p end
        for _, x in ipairs(q.exclusive) do ask[#ask + 1] = x end
    end
    Party:RequestCompleted(ask)

    local memos = {}
    for _, m in ipairs(members) do memos[m] = {} end
    local zones, pending = {}, false
    local gray = grayLevel(high)
    for _, q in ipairs(batch) do
        local together, needsIt, othersDone = true, true, true
        for _, m in ipairs(members) do
            local done = Party:IsCompleted(m, q.id)
            if done == nil then pending = true end
            local level = Party:Level(m)
            local can = not done and q.rl <= level and reachable(q, m, inBatch, memos[m], level)
            if not can then together = false end
            if behind and m == behind then
                needsIt = can
            elseif done ~= true then
                othersDone = false
            end
        end
        local kind
        if together then kind = "together"
        elseif behind and needsIt and othersDone then kind = "help" end
        if kind then
            local z = zones[q.zone]
            if not z then
                z = { zone = q.zone, name = Chains:ZoneName(q.zone) or ("Zone " .. q.zone), quests = {}, together = 0, help = 0, xp = 0 }
                zones[q.zone] = z
            end
            z.quests[#z.quests + 1] = { q = q, kind = kind }
            z[kind] = z[kind] + 1
            if kind == "together" and q.ql > gray then z.xp = z.xp + 1 end
            z.minQL = math.min(z.minQL or q.ql, q.ql)
            z.maxQL = math.max(z.maxQL or q.ql, q.ql)
        end
    end

    local ranked = {}
    for _, z in pairs(zones) do
        -- quests that still give the highest member XP count a little extra
        z.score = z.together * 2 + z.help + z.xp * 0.5
        table.sort(z.quests, function(a, b)
            if a.kind ~= b.kind then return a.kind == "together" end
            if a.q.ql ~= b.q.ql then return a.q.ql < b.q.ql end
            return a.q.id < b.q.id
        end)
        ranked[#ranked + 1] = z
    end
    table.sort(ranked, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.name < b.name
    end)
    for k = #ranked, MAX_ZONES + 1, -1 do ranked[k] = nil end

    return {
        members = members, noAddon = noAddon, behind = behind,
        low = low, high = high, minQL = minQL, maxQL = maxQL,
        zones = ranked, pending = pending, tooFar = maxQL <= gray,
    }
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local panel, selectedZone

local function difficultyColor(ql, level)
    local d = ql - level
    if d >= 5 then return 1, 0.1, 0.1 end
    if d >= 3 then return 1, 0.5, 0.25 end
    if d >= -2 then return 1, 1, 0 end
    if ql > grayLevel(level) then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

local function shortName(m)
    return m.isPlayer and "You" or QM.ShortName(m.name)
end

local function memberStatus(q, m)
    local Party = QM.Party
    local done = Party:IsCompleted(m, q.id)
    if done then return "Done", 0.5, 0.5, 0.5 end
    if Party:GetQuest(m, q.id) then return "On it", 1, 0.82, 0 end
    if done == nil then return "Checking...", 0.6, 0.6, 0.6 end
    if q.rl > Party:Level(m) then return ("Needs level %d"):format(q.rl), 1, 0.5, 0.25 end
    return "Can take it", 0.25, 0.75, 0.3
end

local function questTooltip(row)
    local q = row.q
    if not q then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(QM.Chains:QuestName(q.id), 1, 0.82, 0)
    local lv = ("Level %d"):format(q.ql)
    if q.rl and q.rl > 0 then lv = lv .. (" · needs %d"):format(q.rl) end
    GameTooltip:AddLine(lv, 0.8, 0.8, 0.8)
    if not row.start then row.start = QM.Chains:QuestStart(q.id) or false end
    if row.start and row.start.name then GameTooltip:AddLine("From " .. row.start.name, 0.8, 0.8, 0.8) end
    GameTooltip:AddLine(" ")
    for _, m in ipairs(panel.result and panel.result.members or {}) do
        local text, r, g, b = memberStatus(q, m)
        GameTooltip:AddDoubleLine(shortName(m), text, 1, 1, 1, r, g, b)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click for a waypoint to the quest giver", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Ctrl-click to read the quest text", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function questRow(i)
    local row = panel.quests.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, panel.quests.scroll.child)
    row:SetHeight(UI.Px(18))
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    row.level = UI.Text(row, "small")
    row.level:SetPoint("LEFT", 6, 0)
    row.level:SetWidth(UI.Px(30))
    row.name = UI.Text(row, "body")
    row.name:SetPoint("LEFT", row.level, "RIGHT", 4, 0)
    row.who = UI.Text(row, "small")
    row.who:SetPoint("RIGHT", -8, 0)
    row.who:SetJustifyH("RIGHT")
    row.name:SetPoint("RIGHT", row.who, "LEFT", -8, 0)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnEnter", questTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        local q = self.q
        if not q then return end
        local name = QM.Chains:QuestName(q.id)
        if IsControlKeyDown() then
            QM.QuestText:Toggle(q.id, name, panel:GetParent())
            return
        end
        if UI.SetWaypoint(QM.Chains:QuestStart(q.id)) then
            QM:Print("waypoint set for " .. name .. ".")
        end
    end)
    panel.quests.rows[i] = row
    return row
end

local function zoneRow(i)
    local row = panel.zones.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, panel.zones.scroll.child)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    row.sel:SetBlendMode("ADD")
    row.sel:SetVertexColor(1, 0.82, 0, 0.45)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    row.name = UI.Text(row, "name")
    row.name:SetPoint("TOPLEFT", 8, -4)
    row.name:SetPoint("RIGHT", -8, 0)
    row.meta = UI.Text(row, "small")
    row.meta:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.meta:SetPoint("RIGHT", -8, 0)
    row:SetScript("OnClick", function(self)
        selectedZone = self.zone
        CatchUp:Refresh()
    end)
    panel.zones.rows[i] = row
    return row
end

local function scroller(parent)
    local s = QM.Matrix.MakeListScroller(parent)
    s.rows = {}
    return s
end

function CatchUp:Create(window)
    if panel then return panel end
    panel = CreateFrame("Frame", nil, window)
    panel:Hide()

    panel.title = UI.Text(panel, "title")
    panel.title:SetPoint("TOPLEFT", 6, -2)
    panel.title:SetPoint("RIGHT", -6, 0)
    panel.sub = UI.Text(panel, "muted")
    panel.sub:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -4)
    panel.sub:SetPoint("RIGHT", -6, 0)
    panel.sub:SetWordWrap(true)

    local listWidth = UI.Px(250)
    local zones = UI.Inset(panel)
    zones:SetPoint("TOPLEFT", 0, -UI.Px(46))
    zones:SetPoint("BOTTOMLEFT", 0, 0)
    zones:SetWidth(listWidth)
    zones.label = UI.Text(zones, "header")
    zones.label:SetPoint("TOPLEFT", 12, -10)
    zones.label:SetText("Where to Quest")
    zones.label:SetTextColor(1, 0.82, 0)
    zones.scroll = scroller(zones)
    zones.scroll:SetPoint("TOPLEFT", zones.label, "BOTTOMLEFT", -10, -8)
    zones.scroll:SetPoint("BOTTOMRIGHT", -12, 6)
    zones.scroll.child:SetWidth(listWidth - 18)
    zones.rows = {}
    panel.zones = zones

    local quests = UI.Inset(panel)
    quests:SetPoint("TOPLEFT", zones, "TOPRIGHT", 6, 0)
    quests:SetPoint("BOTTOMRIGHT", 0, 0)
    quests.label = UI.Text(quests, "header")
    quests.label:SetPoint("TOPLEFT", 12, -10)
    quests.label:SetPoint("RIGHT", -12, 0)
    quests.label:SetTextColor(1, 0.82, 0)
    quests.scroll = scroller(quests)
    quests.scroll:SetPoint("TOPLEFT", quests.label, "BOTTOMLEFT", -10, -8)
    quests.scroll:SetPoint("BOTTOMRIGHT", -12, 6)
    quests.rows = {}
    panel.quests = quests

    panel.message = UI.Text(panel, "body")
    panel.message:SetPoint("CENTER", quests, "CENTER")
    panel.message:SetWidth(UI.Px(380))
    panel.message:SetWordWrap(true)
    panel.message:SetJustifyH("CENTER")
    return panel
end

local function clearRows()
    for _, r in ipairs(panel.zones.rows) do r:Hide() end
    for _, r in ipairs(panel.quests.rows) do r:Hide() end
end

function CatchUp:Refresh()
    if not panel or not panel:IsShown() then return end
    clearRows()
    panel.message:SetText("")
    panel.quests.label:SetText("")
    local result, reason = self:Compute()
    panel.result = result
    if not result then
        panel.title:SetText("Catch Up")
        panel.sub:SetText("")
        panel.message:SetText(reason or "")
        return
    end

    local behind = result.behind
    local name = behind and shortName(behind)
    if #result.members < 2 then
        panel.title:SetText("Best zones for your level")
        panel.sub:SetText("Group up to find quests you can all do together.")
    elseif behind then
        local gap = result.high - result.low
        local you = behind.isPlayer
        panel.title:SetText(you and ("You're %d %s behind (Lv %d)"):format(gap, gap == 1 and "level" or "levels", result.low)
            or ("%s is %d %s behind (Lv %d)"):format(name, gap, gap == 1 and "level" or "levels", result.low))
        if result.tooFar then
            panel.sub:SetText(("Too far apart for quests that give everyone XP. These suit %s."):format(you and "you" or name))
        else
            panel.sub:SetText(("Quests at %s level you can all do, plus ones only %s still needs."):format(you and "your" or (name .. "'s"), you and "you" or name))
        end
    else
        panel.title:SetText(("Everyone is close (Lv %d-%d)"):format(result.low, result.high))
        panel.sub:SetText("Zones with the most quests none of you have done.")
    end
    if #result.noAddon > 0 then
        local names = {}
        for _, m in ipairs(result.noAddon) do names[#names + 1] = QM.ShortName(m.name) end
        panel.sub:SetText(panel.sub:GetText() .. " Not counting " .. table.concat(names, ", ") .. " (no Fellowstep).")
    end

    -- zones
    local zones = result.zones
    local found = false
    for _, z in ipairs(zones) do if z.zone == selectedZone then found = true end end
    if not found then selectedZone = zones[1] and zones[1].zone end
    local y = 0
    local width = panel.zones.scroll.child:GetWidth()
    for i, z in ipairs(zones) do
        local row = zoneRow(i)
        row:SetWidth(width)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row.zone = z.zone
        row.name:SetText(z.name)
        local parts = { z.minQL == z.maxQL and ("Lv %d"):format(z.minQL) or ("Lv %d-%d"):format(z.minQL, z.maxQL) }
        if z.together > 0 then parts[#parts + 1] = ("|cff40c040%d together|r"):format(z.together) end
        if z.help > 0 then parts[#parts + 1] = ("|cff59a6ff%d for %s|r"):format(z.help, behind.isPlayer and "you" or name) end
        row.meta:SetText(table.concat(parts, " · "))
        local h = 4 + (row.name:GetStringHeight() or 12) + 3 + (row.meta:GetStringHeight() or 10) + 5
        row:SetHeight(h)
        row.sel:SetShown(z.zone == selectedZone)
        row:Show()
        y = y + h + 1
    end
    panel.zones.scroll.child:SetHeight(math.max(10, y))
    panel.zones.scroll:Apply(panel.zones.scroll.pos)

    if #zones == 0 then
        panel.message:SetText(result.pending and "Checking which quests everyone has done..."
            or ("No quests found between level %d and %d that fit everyone."):format(math.max(1, result.minQL), result.maxQL))
        return
    end

    -- quests in the chosen zone
    local zone
    for _, z in ipairs(zones) do if z.zone == selectedZone then zone = z end end
    panel.quests.label:SetText(zone.name .. (result.pending and "  |cff999999checking...|r" or ""))
    local qwidth = math.max(100, (panel.quests:GetWidth() or 0) - 22)
    panel.quests.scroll.child:SetWidth(qwidth)
    y = 0
    for i, entry in ipairs(zone.quests) do
        local q = entry.q
        local row = questRow(i)
        row:SetWidth(qwidth)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row.q, row.start = q, nil
        row.level:SetText(("[%d]"):format(q.ql))
        row.level:SetTextColor(difficultyColor(q.ql, result.low))
        row.name:SetText(QM.Chains:QuestName(q.id))
        if entry.kind == "together" then
            row.who:SetText("|cff40c040Everyone|r")
        else
            row.who:SetText(("|cff59a6ff%s|r"):format(behind.isPlayer and "You" or name))
        end
        row:Show()
        y = y + row:GetHeight()
    end
    panel.quests.scroll.child:SetHeight(math.max(10, y))
    panel.quests.scroll:Apply(panel.quests.scroll.pos)
end

function CatchUp:SetShown(shown)
    if not panel then return end
    panel:SetShown(shown)
    if shown then self:Refresh() end
end

QM:On("QM_CATCHUP_READY", function() CatchUp:Refresh() end)
QM:On("QM_PARTY_CHANGED", function()
    -- answers about completed quests arrive one member at a time; redraw once they settle
    if not panel or not panel:IsShown() or CatchUp.pendingRedraw then return end
    CatchUp.pendingRedraw = true
    C_Timer.After(0.5, function()
        CatchUp.pendingRedraw = false
        CatchUp:Refresh()
    end)
end)
