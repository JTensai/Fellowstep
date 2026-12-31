-- Quest rewards for quests you haven't picked up yet.
--
-- QuestieDB has no item, XP or money rewards (only reputation), and the game only gives
-- reward data for quests in your log or open at a quest giver. So Fellowstep learns them:
-- whenever anyone with Fellowstep reads a quest at its giver (or has it in their log), the
-- rewards are saved account-wide and passed to the party and guild. Opening a chain asks
-- the group and guild for any rewards in it that we don't know yet.
local QM = Fellowstep
local Rewards = {}
QM.Rewards = Rewards

local CACHE_MAX = 4000
local ASK_AGAIN = 120 -- seconds before asking about the same quest again

local function store()
    if not QM.db then return {} end
    QM.db.rewards = QM.db.rewards or {}
    return QM.db.rewards
end

local function itemID(link)
    return link and tonumber(link:match("item:(%d+)"))
end

local function now() return (GetServerTime and GetServerTime()) or time() end

-- giver data is complete; quest log data on Forever can miss the fixed rewards
local RANK = { giver = 2, log = 1, heard = 1 }

local function save(questID, rec, src)
    if not questID or questID <= 0 then return false end
    local has = (rec.x or 0) > 0 or (rec.m or 0) > 0 or #rec.i > 0 or #rec.c > 0
    if not has then return false end
    local db = store()
    local old = db[questID]
    if old and (RANK[old.s] or 0) > (RANK[src] or 0) then return false end
    -- same as what we had: nothing new to tell anyone
    local function same(a, b)
        if #a ~= #b then return false end
        for k = 1, #a do if a[k][1] ~= b[k][1] or a[k][2] ~= b[k][2] then return false end end
        return true
    end
    if old and old.x == rec.x and old.m == rec.m and same(old.i, rec.i) and same(old.c, rec.c) then
        old.t = now()
        return false
    end
    rec.s, rec.t = src, now()
    db[questID] = rec
    local count, oldestID, oldestT = 0, nil, nil
    for id, e in pairs(db) do
        count = count + 1
        if not oldestT or (e.t or 0) < oldestT then oldestID, oldestT = id, e.t or 0 end
    end
    if count > CACHE_MAX and oldestID then db[oldestID] = nil end
    QM:Fire("QM_REWARDS_CHANGED", questID)
    return true
end

---------------------------------------------------------------------------
-- Sharing: "R;questID;xp;money;id:count,...;id:count,...;src"
---------------------------------------------------------------------------
local function encode(questID, rec)
    local function list(l)
        local out = {}
        for _, it in ipairs(l) do out[#out + 1] = it[1] .. ":" .. (it[2] or 1) end
        return table.concat(out, ",")
    end
    return ("R;%d;%d;%d;%s;%s;%s"):format(questID, rec.x or 0, rec.m or 0, list(rec.i), list(rec.c),
        rec.s == "giver" and "g" or "l")
end

local function decodeList(text)
    local out = {}
    for id, c in (text or ""):gmatch("(%d+):(%d+)") do out[#out + 1] = { tonumber(id), tonumber(c) } end
    return out
end

local recentlyHeard = {} -- questID -> GetTime(), so only one person answers an ask

local function broadcast(questID, rec)
    local msg = encode(questID, rec)
    if #msg > 250 then return end
    if IsInGroup() then QM.Comm:SendRaw(msg, "GROUP") end
    if QM.Guild and QM.Guild.Send then QM.Guild.Send(msg) end
end

local function learned(questID, rec, src)
    if save(questID, rec, src) then broadcast(questID, store()[questID]) end
end

local function onR(f)
    local questID = tonumber(f[2])
    if not questID then return end
    recentlyHeard[questID] = GetTime()
    local rec = { x = tonumber(f[3]) or 0, m = tonumber(f[4]) or 0, i = decodeList(f[5]), c = decodeList(f[6]) }
    -- keep the sender's quality of source, but never let a heard copy beat our own giver read
    save(questID, rec, f[7] == "g" and "giver" or "heard")
end

-- "RQ;ids": does anyone know these rewards? Answer after a short random wait, unless
-- someone else answers first.
local function onRQ(f)
    local ids = QM.Comm.DecodeIds(f[2] or "")
    local db = store()
    local mine = {}
    for _, id in ipairs(ids) do if db[id] then mine[#mine + 1] = id end end
    if #mine == 0 then return end
    local asked = GetTime()
    C_Timer.After(0.5 + math.random() * 3, function()
        for _, id in ipairs(mine) do
            if (recentlyHeard[id] or 0) < asked and db[id] then
                broadcast(id, db[id])
                recentlyHeard[id] = GetTime()
            end
        end
    end)
end

QM.Comm.handlers.R = function(_, f) onR(f) end
QM.Comm.handlers.RQ = function(_, f) onRQ(f) end
if QM.Guild and QM.Guild.handlers then
    QM.Guild.handlers.R = function(_, f) onR(f) end
    QM.Guild.handlers.RQ = function(_, f) onRQ(f) end
end

local askedAt = {}
--- Ask the group and guild about any of these quests whose rewards we don't know.
function Rewards:Ask(ids)
    local db, want = store(), {}
    for _, id in ipairs(ids or {}) do
        if not db[id] and (not askedAt[id] or GetTime() - askedAt[id] > ASK_AGAIN) then
            askedAt[id] = GetTime()
            want[#want + 1] = id
        end
    end
    if #want == 0 then return end
    for start = 1, #want, 30 do
        local part = {}
        for k = start, math.min(#want, start + 29) do part[#part + 1] = want[k] end
        local msg = "RQ;" .. QM.Comm.EncodeIds(part)
        if IsInGroup() then QM.Comm:SendRaw(msg, "GROUP") end
        if QM.Guild and QM.Guild.Send then QM.Guild.Send(msg) end
    end
end

---------------------------------------------------------------------------
-- Reading rewards from the game
---------------------------------------------------------------------------
-- At the quest giver (accept or turn-in window): complete reward data.
local function readGiver()
    local questID = GetQuestID and GetQuestID()
    if not questID or questID == 0 then return end
    local rec = { x = 0, m = 0, i = {}, c = {} }
    local okx, xp = pcall(GetRewardXP)
    if okx and type(xp) == "number" then rec.x = xp end
    local okm, money = pcall(GetRewardMoney)
    if okm and type(money) == "number" then rec.m = money end
    local function read(kind, count, out)
        for k = 1, count or 0 do
            local okL, link = pcall(GetQuestItemLink, kind, k)
            local _, _, n = GetQuestItemInfo(kind, k)
            local id = okL and itemID(link)
            if id then out[#out + 1] = { id, n or 1 } end
        end
    end
    read("reward", GetNumQuestRewards and GetNumQuestRewards() or 0, rec.i)
    read("choice", GetNumQuestChoices and GetNumQuestChoices() or 0, rec.c)
    learned(questID, rec, "giver")
end

-- From your own quest log.
local function readLog(questID)
    if not GetNumQuestLogRewards then return end
    local rec = { x = 0, m = 0, i = {}, c = {} }
    local okx, xp = pcall(GetQuestLogRewardXP, questID)
    if okx and type(xp) == "number" then rec.x = xp end
    local okm, money = pcall(GetQuestLogRewardMoney, questID)
    if okm and type(money) == "number" then rec.m = money end
    local function read(kind, count, out)
        for k = 1, count or 0 do
            local okL, link = pcall(GetQuestLogItemLink, kind, k, questID)
            -- name, texture, count, quality, usable, itemID
            local okI, _, _, n, _, _, iid = pcall(kind == "reward" and GetQuestLogRewardInfo or GetQuestLogChoiceInfo, k, questID)
            local id = (okL and itemID(link)) or (okI and iid)
            if id then out[#out + 1] = { id, (okI and n) or 1 } end
        end
    end
    local okR, nr = pcall(GetNumQuestLogRewards, questID)
    local okC, nc = pcall(GetNumQuestLogChoices, questID, true)
    read("reward", okR and nr or 0, rec.i)
    read("choice", okC and nc or 0, rec.c)
    learned(questID, rec, "log")
end

QM:RegisterEvent("QUEST_DETAIL", function() C_Timer.After(0.2, readGiver) end)
QM:RegisterEvent("QUEST_COMPLETE", function() C_Timer.After(0.2, readGiver) end)
QM:On("QM_LOG_CHANGED", function()
    C_Timer.After(1, function()
        for id in pairs(QM.Log.active or {}) do
            local rec = store()[id]
            if not rec or rec.s ~= "giver" then pcall(readLog, id) end
        end
    end)
end)

---------------------------------------------------------------------------
-- Showing them
---------------------------------------------------------------------------
QM:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
    if Rewards.waitingItems then
        Rewards.waitingItems = nil
        C_Timer.After(0.3, function() QM:Fire("QM_REWARDS_CHANGED") end)
    end
end)

local function itemInfo(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality = getInfo(id)
    if not name then
        Rewards.waitingItems = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil, nil, nil
    end
    return name, link, quality
end

local function moneyText(c)
    if not c or c <= 0 then return nil end
    local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
    if cp > 0 and g == 0 then parts[#parts + 1] = "|cffeda55f" .. cp .. "c|r" end
    return table.concat(parts, " ")
end
Rewards.MoneyText = moneyText

local function itemText(it)
    local _, link = itemInfo(it[1])
    local s = link or ("item " .. it[1])
    if (it[2] or 1) > 1 then s = s .. " x" .. it[2] end
    return s
end

local function repText(questID)
    local reps = QM.Chains:Field(questID, "reputationReward")
    if type(reps) ~= "table" then return nil end
    local out = {}
    for _, pair in ipairs(reps) do
        local faction, value = pair[1], pair[2]
        if faction and value and value > 0 then
            local name
            if C_Reputation and C_Reputation.GetFactionDataByID then
                local ok, data = pcall(C_Reputation.GetFactionDataByID, faction)
                name = ok and data and data.name
            end
            if not name and GetFactionInfoByID then
                local ok, n = pcall(GetFactionInfoByID, faction)
                name = ok and n
            end
            out[#out + 1] = ("+%d %s"):format(value, name or "reputation")
        end
    end
    return #out > 0 and table.concat(out, ", ") or nil
end

function Rewards:Get(questID) return store()[questID] end

--- One line describing a quest's rewards, or nil when we know nothing.
function Rewards:Text(questID)
    local rec = store()[questID]
    local parts = {}
    if rec then
        for _, it in ipairs(rec.i) do parts[#parts + 1] = itemText(it) end
        if #rec.c > 0 then
            local opts = {}
            for _, it in ipairs(rec.c) do opts[#opts + 1] = itemText(it) end
            parts[#parts + 1] = "choose one: " .. table.concat(opts, " / ")
        end
        if (rec.x or 0) > 0 then parts[#parts + 1] = ("|cffd7b8ff%s XP|r"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(rec.x) or rec.x) end
        local m = moneyText(rec.m)
        if m then parts[#parts + 1] = m end
    end
    local rep = repText(questID)
    if rep then parts[#parts + 1] = "|cff8fd0ff" .. rep .. "|r" end
    if #parts == 0 then return nil end
    return table.concat(parts, "  ·  ")
end

--- Totals over a chain: xp, money, best item quality, items, how many quests are known.
function Rewards:ChainSummary(chain)
    local db = store()
    local s = { xp = 0, money = 0, items = 0, best = -1, known = 0, total = #chain.steps }
    for _, step in ipairs(chain.steps) do
        local rec = db[step.id]
        if rec then
            s.known = s.known + 1
            s.xp = s.xp + (rec.x or 0)
            s.money = s.money + (rec.m or 0)
            local function look(l)
                for _, it in ipairs(l) do
                    s.items = s.items + 1
                    local _, _, q = itemInfo(it[1])
                    if q and q > s.best then s.best = q end
                end
            end
            look(rec.i)
            look(rec.c)
        end
    end
    return s
end

local QUALITY = { [2] = "|cff1eff00uncommon|r", [3] = "|cff0070ddrare|r", [4] = "|cffa335eeepic|r", [5] = "|cffff8000legendary|r" }
Rewards.QualityWord = QUALITY

--- "Whole chain: 5,400 XP · 1g 20s · best item rare · rewards known for 3 of 7 quests"
function Rewards:ChainText(chain)
    local s = self:ChainSummary(chain)
    if s.known == 0 then return "Rewards: nobody with Fellowstep has seen this chain's rewards yet" end
    local parts = {}
    if s.xp > 0 then parts[#parts + 1] = ("%s XP"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(s.xp) or s.xp) end
    local m = moneyText(s.money)
    if m then parts[#parts + 1] = m end
    if QUALITY[s.best] then parts[#parts + 1] = "best item " .. QUALITY[s.best]
    elseif s.items > 0 then parts[#parts + 1] = s.items .. (s.items == 1 and " item" or " items") end
    local head = "Whole chain: "
    if s.known < s.total then
        parts[#parts + 1] = ("|cff888888rewards known for %d of %d quests|r"):format(s.known, s.total)
    end
    return head .. table.concat(parts, "  ·  ")
end
