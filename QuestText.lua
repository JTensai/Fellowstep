-- Fellowstep: Quest text
-- Ctrl-click a quest in the Fellowstep window (or use "Show Quest Text" in its popup) to read
-- the quest's description and objectives in a panel beside the window, without opening the
-- quest log. The text comes from your own quest log, else from a party member who has the
-- quest (asked over the addon channel), else from text saved earlier, else just the
-- objectives from QuestieDB.
--
-- Messages (protocol 3):
--   W;req;questID              please send me this quest's text (directed, or to the group)
--   Y;req;questID;i;n;chunk    chunk i of n of the answer; the chunks joined are
--                              escape(description) .. "\o" .. escape(objectives)

local _, QM = ...
local UI = QM.UI

local QuestText = {}
QM.QuestText = QuestText

local CACHE_MAX = 400
local CHUNK = 160
local ASK_TIMEOUT = 8

---------------------------------------------------------------------------
-- Reading and remembering text
---------------------------------------------------------------------------
local function cache()
    if not QM.db then return {} end
    QM.db.questText = QM.db.questText or {}
    return QM.db.questText
end

local function remember(questID, description, objectives)
    if not description or description == "" then return end
    local c = cache()
    c[questID] = { d = description, o = objectives or "", t = time() }
    -- keep the store small: drop the oldest when it grows past the cap
    local count, oldestID, oldestT = 0, nil, nil
    for id, e in pairs(c) do
        count = count + 1
        if not oldestT or (e.t or 0) < oldestT then oldestID, oldestT = id, e.t or 0 end
    end
    if count > CACHE_MAX and oldestID then c[oldestID] = nil end
end

--- Description and objectives text from your own quest log, or nil.
local function readOwn(questID)
    if not QM.Log.active[questID] or not GetQuestLogQuestText then return nil end
    local description, objectives
    local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(questID)
    if index then
        local ok, d, o = pcall(GetQuestLogQuestText, index)
        if ok then description, objectives = d, o end
    end
    if (not description or description == "") and C_QuestLog.SetSelectedQuest then
        -- older form: reads the selected quest, so select it and put the selection back
        local before = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
        C_QuestLog.SetSelectedQuest(questID)
        local ok, d, o = pcall(GetQuestLogQuestText)
        if ok then description, objectives = d, o end
        if before and before ~= 0 and before ~= questID then C_QuestLog.SetSelectedQuest(before) end
    end
    if not description or description == "" then return nil end
    remember(questID, description, objectives)
    return description, objectives
end

--- Text we have without asking anyone: own log first, then saved text.
function QuestText:Get(questID)
    local d, o = readOwn(questID)
    if d then return d, o, "log" end
    local e = cache()[questID]
    if e then return e.d, e.o, "saved" end
    return nil
end

-- Save the text of quests as they come into the log, so it's still there to read (and to
-- send to the group) after you turn them in.
QM:On("QM_LOG_CHANGED", function(_, changed)
    C_Timer.After(1, function()
        for _, id in ipairs(changed) do
            if not cache()[id] then readOwn(id) end
        end
    end)
end)
QM:On("QM_LOGIN", function()
    C_Timer.After(6, function()
        for id in pairs(QM.Log.active) do
            if not cache()[id] then readOwn(id) end
        end
    end)
end)

---------------------------------------------------------------------------
-- Asking the group
---------------------------------------------------------------------------
local function escape(text)
    return ((text or ""):gsub("\r", ""):gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("|", "\\p"))
end

local function unescape(text)
    return (text:gsub("\\(.)", function(c)
        if c == "n" then return "\n" elseif c == "p" then return "|" end
        return c
    end))
end

--- Split escaped text into chunks, never inside an escape or a multi-byte character.
local function chunks(text)
    local out, current = {}, {}
    local size = 0
    local i = 1
    while i <= #text do
        local piece
        if text:sub(i, i) == "\\" then
            piece = text:sub(i, i + 1)
        else
            piece = text:match("^[%z\1-\127\194-\244][\128-\191]*", i) or text:sub(i, i)
        end
        if size + #piece > CHUNK and size > 0 then
            out[#out + 1] = table.concat(current)
            current, size = {}, 0
        end
        current[#current + 1] = piece
        size = size + #piece
        i = i + #piece
    end
    if size > 0 then out[#out + 1] = table.concat(current) end
    return out
end

local nextReq = 0
local asking = {}    -- [req] = { questID, n, parts, got }
local waiting = {}   -- [questID] = { req, from, since }

local function finish(questID, description, objectives, from)
    remember(questID, description, objectives)
    waiting[questID] = nil
    QM:Fire("QM_QUEST_TEXT", questID, from)
end

--- Ask party members who have the quest (or the whole group) for its text.
--- Returns the name of the first person asked, or nil when no one could be.
function QuestText:Ask(questID)
    if not IsInGroup() then return nil end
    local holders = {}
    for _, m in ipairs(QM.Party:Members()) do
        if not m.isPlayer and not m.fake and QM.Party:HasAddon(m) and QM.Party:GetQuest(m, questID) then
            local p = QM.Party.peers[m.name]
            if not p or (p.proto or 1) >= 3 then holders[#holders + 1] = m end
        end
    end
    nextReq = (nextReq % 9999) + 1
    asking[nextReq] = { questID = questID, parts = {}, got = 0 }
    waiting[questID] = { req = nextReq, since = GetTime(), from = holders[1] and holders[1].name }
    if #holders > 0 then
        for _, m in ipairs(holders) do
            QM.Comm:SendRaw(("W;%d;%d"):format(nextReq, questID), "WHISPER", m.name)
        end
        return holders[1].name
    end
    -- nobody has it in their log: someone may still have its text saved
    QM.Comm:SendRaw(("W;%d;%d"):format(nextReq, questID), "GROUP")
    return nil
end

function QuestText:IsWaiting(questID)
    local w = waiting[questID]
    return w and (GetTime() - w.since) < ASK_TIMEOUT, w and w.from
end

local answered = {}
QM.Comm.handlers.W = function(sender, f)
    local req, questID = tonumber(f[2]), tonumber(f[3])
    if not req or not questID then return end
    local key = sender .. ":" .. questID
    if answered[key] and GetTime() - answered[key] < 10 then return end
    local d, o = QuestText:Get(questID)
    if not d then return end
    answered[key] = GetTime()
    if #d > 2400 then d = d:sub(1, 2400) .. "..." end
    local parts = chunks(escape(d) .. "\\o" .. escape(o or ""))
    for i, part in ipairs(parts) do
        QM.Comm:SendRaw(("Y;%d;%d;%d;%d;%s"):format(req, questID, i, #parts, part), "WHISPER", sender)
    end
end

QM.Comm.handlers.Y = function(sender, _, _, text)
    local req, questID, i, n, part = (text or ""):match("^Y;(%d+);(%d+);(%d+);(%d+);(.*)$")
    req, questID, i, n = tonumber(req), tonumber(questID), tonumber(i), tonumber(n)
    local a = req and asking[req]
    if not a or a.questID ~= questID or not i or not n then return end
    -- the first person to answer is the one we listen to
    a.from = a.from or sender
    if a.from ~= sender then return end
    if not a.parts[i] then a.got = a.got + 1 end
    a.parts[i] = part
    a.n = n
    if a.got < n then return end
    asking[req] = nil
    local joined = table.concat(a.parts)
    local d, o = joined:match("^(.-)\\o(.*)$")
    if not d then d, o = joined, "" end
    finish(questID, unescape(d), unescape(o), sender)
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local panel

local function createPanel(parent)
    panel = UI.Panel(parent, "FellowstepQuestText")
    panel:SetFrameStrata("HIGH")
    panel:SetFrameLevel(parent:GetFrameLevel() + 20)
    panel:EnableMouse(true)
    panel:SetClampedToScreen(true)
    panel:SetSize(UI.Px(340), 400)

    panel.title = UI.Text(panel, "title")
    panel.title:SetPoint("TOPLEFT", 14, -14)
    panel.title:SetPoint("RIGHT", -30, 0)
    panel.title:SetWordWrap(true)
    panel.source = UI.Text(panel, "muted")
    panel.source:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -4)
    panel.source:SetPoint("RIGHT", -14, 0)
    panel.source:SetWordWrap(true)

    panel.close = UI.CloseButton(panel)
    panel.close:SetPoint("TOPRIGHT", 0, 0)

    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", panel.source, "BOTTOMLEFT", 0, -10)
    scroll:SetPoint("BOTTOMRIGHT", -14, 14)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(10, 10)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, content:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40)))
    end)
    panel.scroll, panel.content = scroll, content

    local function block(role)
        local fs = UI.Text(content, role)
        fs:SetWordWrap(true)
        fs:SetJustifyV("TOP")
        return fs
    end
    panel.descHeader = block("header")
    panel.descHeader:SetText("Description")
    panel.desc = block("body")
    panel.desc:SetSpacing(2)
    panel.objHeader = block("header")
    panel.objHeader:SetText("Quest Objectives")
    panel.obj = block("body")
    panel.obj:SetSpacing(2)
    panel.progress = block("small")
    panel.progress:SetSpacing(3)

    if panel:GetName() then tinsert(UISpecialFrames, panel:GetName()) end
    panel:Hide()
end

local function layout()
    local width = panel:GetWidth() - 28
    local y = 0
    local function put(fs, gap)
        if not fs:IsShown() then return end
        fs:ClearAllPoints()
        fs:SetWidth(width)
        fs:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -y)
        y = y + (fs:GetStringHeight() or 12) + (gap or 0)
    end
    put(panel.descHeader, 6)
    put(panel.desc, 14)
    put(panel.objHeader, 6)
    put(panel.obj, 10)
    put(panel.progress, 0)
    panel.content:SetSize(width, math.max(10, y))
    panel.scroll:SetVerticalScroll(0)

    -- as tall as the text needs, up to the height of the window it sits beside
    local parent = panel:GetParent()
    local top = 14 + (panel.title:GetStringHeight() or 16) + 4 + (panel.source:GetStringHeight() or 12) + 10
    local maxH = math.max(200, (parent and parent:GetHeight() or 500))
    panel:SetHeight(math.min(maxH, top + y + 18))
end

local function place(parent)
    panel:ClearAllPoints()
    local width = panel:GetWidth() + 4
    local right = parent:GetRight() or 0
    local left = parent:GetLeft() or 0
    local screen = UIParent:GetRight() or 1920
    if right + width <= screen then
        panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, -24)
    elseif left >= width then
        panel:SetPoint("TOPRIGHT", parent, "TOPLEFT", -2, -24)
    else
        -- no room either side: lay it over the window's right edge
        panel:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -24)
    end
end

local function objectiveLines(questID)
    local q = QM.Log.active[questID]
    if not q or #q.objectives == 0 then return "" end
    local lines = {}
    for _, o in ipairs(q.objectives) do
        if o.text and o.text ~= "" then
            local color = o.done and "|cff808080" or "|cffffffff"
            lines[#lines + 1] = color .. "- " .. o.text .. "|r"
        end
    end
    if #lines == 0 then return "" end
    return "|cffffd100Your progress|r\n" .. table.concat(lines, "\n")
end

local current -- { questID, name }

local function render()
    if not panel or not current then return end
    local questID = current.questID
    panel.title:SetText(current.name or QM.Chains:QuestName(questID))
    local t = UI.QuestTitleColor()
    panel.title:SetTextColor(t[1], t[2], t[3])

    local d, o, where = QuestText:Get(questID)
    local source
    local isWaiting, from = QuestText:IsWaiting(questID)
    if where == "log" then
        source = "From your quest log"
    elseif current.from and d then
        source = "From " .. QM.ShortName(current.from) .. "'s quest log"
    elseif where == "saved" then
        source = "Saved from earlier"
    elseif isWaiting then
        source = from and ("Asking " .. QM.ShortName(from) .. " for the quest text...") or "Asking your group for the quest text..."
    end

    if d then
        panel.descHeader:Show(); panel.desc:Show()
        panel.desc:SetText(d)
        local hasObj = o and o ~= ""
        panel.objHeader:SetShown(hasObj); panel.obj:SetShown(hasObj)
        panel.obj:SetText(o or "")
    else
        -- no text: show the objectives QuestieDB knows, if any
        panel.descHeader:Hide()
        local fallback = QM.Chains.ObjectivesText and QM.Chains:ObjectivesText(questID)
        if fallback and fallback ~= "" then
            panel.objHeader:Show(); panel.obj:Show()
            panel.obj:SetText(fallback)
        else
            panel.objHeader:Hide(); panel.obj:Hide()
        end
        if not isWaiting then
            source = "Nobody in your group has this quest in their log, so its full text isn't available."
        end
        panel.desc:SetShown(false)
    end
    panel.source:SetText(source or "")
    local progress = objectiveLines(questID)
    panel.progress:SetShown(progress ~= "")
    panel.progress:SetText(progress)
    layout()
end

--- Show (or hide, if it's already showing) the quest text panel beside a window.
function QuestText:Toggle(questID, name, parent)
    if not panel then createPanel(parent) end
    if panel:IsShown() and current and current.questID == questID then
        panel:Hide()
        return
    end
    current = { questID = questID, name = name }
    if panel:GetParent() ~= parent then panel:SetParent(parent) end
    if not QuestText:Get(questID) then
        if QM.Test and QM.Test:IsOn() and not IsInGroup() then
            -- solo test mode: pretend players can't answer
        else
            QuestText:Ask(questID)
            C_Timer.After(ASK_TIMEOUT + 0.1, function()
                if panel:IsShown() and current and current.questID == questID then render() end
            end)
        end
    end
    place(parent)
    panel:Show()
    render()
end

function QuestText:Hide()
    if panel then panel:Hide() end
end

QM:On("QM_QUEST_TEXT", function(_, questID, from)
    if panel and panel:IsShown() and current and current.questID == questID then
        current.from = from
        render()
    end
end)

QM:On("QM_LOG_CHANGED", function()
    if panel and panel:IsShown() then render() end
end)
