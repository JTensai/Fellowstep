-- Fellowstep: Objectives
-- The names of a quest's objectives ("Kobold Vermin slain"), so a party member's counts can
-- be shown with what they're counting. Counts travel in every quest update already; the
-- names come from your own quest log, else names saved earlier, else a party member who
-- has the quest (asked once, over the addon channel).
--
-- Messages (protocol 4):
--   O;questID                  please send me this quest's objective names (directed)
--   L;questID;name;name...     the names, in objective order (";" and "|" escaped)

local _, QM = ...

local Obj = {}
QM.Objectives = Obj

local CACHE_MAX = 600
local ASK_AGAIN = 20

local function store()
    if not QM.db then return {} end
    QM.db.objLabels = QM.db.objLabels or {}
    return QM.db.objLabels
end

--- "Kobold Vermin slain: 3/8" or "3/8 Kobold Vermin slain" -> "Kobold Vermin slain"
function Obj.Strip(text)
    if type(text) ~= "string" then return nil end
    local t = text:gsub("^%s+", ""):gsub("%s+$", "")
    t = t:gsub("^%d+%s*/%s*%d+%s+", "")
    t = t:gsub("%s*:%s*%d+%s*/%s*%d+$", "")
    t = t:gsub("%s*%(?%d+%%%)?$", "")
    t = t:gsub("^%d+%%%s+", "")
    t = t:gsub("%s*:$", "")
    if t == "" then return nil end
    return t
end

local function remember(questID, labels)
    if not labels or #labels == 0 then return end
    local s = store()
    s[questID] = { l = labels, t = time() }
    local count, oldestID, oldestT = 0, nil, nil
    for id, e in pairs(s) do
        count = count + 1
        if not oldestT or (e.t or 0) < oldestT then oldestID, oldestT = id, e.t or 0 end
    end
    if count > CACHE_MAX and oldestID then s[oldestID] = nil end
end

local function fromObjectives(objectives)
    if type(objectives) ~= "table" or #objectives == 0 then return nil end
    local labels = {}
    for i, o in ipairs(objectives) do
        local label = Obj.Strip(o.text)
        if not label then return nil end
        labels[i] = label
    end
    return labels
end

--- Objective names in order, or nil when we don't know them.
function Obj:Get(questID)
    local q = QM.Log.active[questID]
    local labels = q and fromObjectives(q.objectives)
    if labels then return labels end
    local e = store()[questID]
    if e and e.l then return e.l end
    -- the client sometimes knows a quest's objectives without it being in the log
    if C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, questID)
        if ok then
            labels = fromObjectives(list)
            if labels then return labels end
        end
    end
    return nil
end

-- Save names of quests as they come into the log, so they're there to send later.
QM:On("QM_LOG_CHANGED", function(_, changed)
    for _, id in ipairs(changed) do
        local q = QM.Log.active[id]
        local labels = q and fromObjectives(q.objectives)
        if labels then remember(id, labels) end
    end
end)

---------------------------------------------------------------------------
-- Asking the group
---------------------------------------------------------------------------
local function escape(text)
    return (text:gsub("\\", "\\\\"):gsub(";", "\\s"):gsub("|", "\\p"))
end

local function unescape(text)
    return (text:gsub("\\(.)", function(c)
        if c == "s" then return ";" elseif c == "p" then return "|" end
        return c
    end))
end

local asked = {} -- [questID] = time

--- Ask a member who has the quest for its objective names. Returns true if asked.
function Obj:Ask(member, questID)
    if not member or member.isPlayer or member.fake or not IsInGroup() then return false end
    local p = QM.Party.peers[member.name]
    if not p or not p.hasAddon or (p.proto or 1) < 4 then return false end
    if asked[questID] and GetTime() - asked[questID] < ASK_AGAIN then return true end
    asked[questID] = GetTime()
    QM.Comm:SendRaw(("O;%d"):format(questID), "WHISPER", member.name)
    return true
end

function Obj:IsAsking(questID)
    return asked[questID] and GetTime() - asked[questID] < ASK_AGAIN or false
end

QM.Comm.handlers.O = function(sender, f)
    local questID = tonumber(f[2])
    if not questID then return end
    local labels = Obj:Get(questID)
    if not labels then return end
    local text = "L;" .. questID
    for _, label in ipairs(labels) do
        local piece = escape(label:sub(1, 70))
        if #text + 1 + #piece > 180 then break end
        text = text .. ";" .. piece
    end
    QM.Comm:SendRaw(text, "WHISPER", sender)
end

QM.Comm.handlers.L = function(_, f)
    local questID = tonumber(f[2])
    if not questID then return end
    local labels = {}
    for k = 3, #f do labels[#labels + 1] = unescape(f[k]) end
    if #labels == 0 then return end
    -- our own log knows best; only keep what we couldn't read ourselves
    if not (QM.Log.active[questID] and fromObjectives(QM.Log.active[questID].objectives)) then
        remember(questID, labels)
    end
    asked[questID] = nil
    QM:Fire("QM_OBJECTIVES", questID)
end
