-- Fellowstep: Guild mode
-- Quest progress shared with guildmates over the hidden guild addon channel, so you can
-- see where they are without being in a group, and even while they're offline.
--
-- Each copy keeps a "card" per guildmate: level, class, zone, their quest log and which
-- chain quests they've finished, stamped with the server time it was true. Cards live in
-- saved variables, so an offline guildmate still shows where they were. Copies also pass
-- cards along: when you log in, others who heard from someone more recently than you did
-- send you their copy of that card.
--
-- Messages (prefix "FellowstepG", GUILD channel, fields separated by ";"):
--   C;who;t;level;class;zone      card header for who, true at server time t (base 36)
--   U;who;t;i;n;entry;entry...    who's quest log at t, chunk i of n (entries as in Comm)
--   F;who;ids;bits                which of these quests who has finished (ids as in Comm)
--   I;who:t,who:t,...             the cards I hold and how new each is
--   Z;req;who;ids                 who, which of these have you finished? (answered with F)
-- Only copies with Guild mode on send or listen.

local _, QM = ...

local Guild = {}
QM.Guild = Guild

local PREFIX = "FellowstepG"
local MAX_PAYLOAD = 230
local STALE = 300  -- seconds without hearing from someone before they count as offline

local function now() return (GetServerTime and GetServerTime()) or time() end

local function b36(n) n = math.floor(n or 0); local s = ""; repeat local d = n % 36; s = ("0123456789abcdefghijklmnopqrstuvwxyz"):sub(d + 1, d + 1) .. s; n = math.floor(n / 36) until n == 0; return s end

function Guild:IsOn()
    -- on for everyone in a guild unless they turn sharing off; showing it is a separate choice
    return QM.char and QM.char.guildShare ~= false and IsInGuild and IsInGuild() or false
end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
local function guildKey()
    local name, _, _, realm = GetGuildInfo and GetGuildInfo("player")
    if not name then return nil end
    return name .. "-" .. (realm or (GetRealmName and GetRealmName()) or "")
end

local function store()
    local key = guildKey()
    if not key or not QM.db then return nil end
    QM.db.guilds = QM.db.guilds or {}
    local g = QM.db.guilds[key]
    if not g then g = { cards = {} }; QM.db.guilds[key] = g end
    return g
end

local function card(name, create)
    local g = store()
    if not g then return nil end
    local c = g.cards[name]
    if not c and create then
        c = { name = name, t = 0, qt = 0, quests = {}, done = {} }
        g.cards[name] = c
    end
    return c
end
Guild.Card = function(_, name) return card(name) end

local heard = {}   -- [name] = GetTime() of the last message they sent themselves
local onlineRoster = {} -- [name] = true for guildmates the guild roster says are online

local changePending = false
local function changed()
    if changePending then return end
    changePending = true
    C_Timer.After(0.3, function()
        changePending = false
        QM:Fire("QM_GUILD_CHANGED")
    end)
end

---------------------------------------------------------------------------
-- Sending (own small queue: the guild channel gets its own slow budget)
---------------------------------------------------------------------------
local queue = {}
local function pump()
    if #queue == 0 then return end
    local text = table.remove(queue, 1)
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, "GUILD")
    if ok and type(result) == "number" and Enum and Enum.SendAddonMessageResult then
        local R = Enum.SendAddonMessageResult
        if result == R.AddonMessageThrottle or result == R.ChannelThrottle then table.insert(queue, 1, text) end
    end
    QM:Debug("guild send", text:sub(1, 40))
end
C_Timer.NewTicker(0.7, pump)

local function send(text)
    if not Guild:IsOn() or #text > 250 then return end
    for _, q in ipairs(queue) do if q == text then return end end
    queue[#queue + 1] = text
end

local function clean(s) return (tostring(s or ""):gsub("[;|,:]", " ")) end

local function sendHeader(c)
    send(("C;%s;%s;%d;%s;%s"):format(c.name, b36(c.t), c.level or 0, c.classFile or "", clean(c.zone)))
end

local function sendQuests(c, entries)
    local chunks, current, size = {}, {}, 0
    local head = 30 + #c.name
    for _, e in ipairs(entries) do
        if size + #e + 1 > MAX_PAYLOAD - head and #current > 0 then
            chunks[#chunks + 1] = current
            current, size = {}, 0
        end
        current[#current + 1] = e
        size = size + #e + 1
    end
    chunks[#chunks + 1] = current
    for i, chunk in ipairs(chunks) do
        local text = ("U;%s;%s;%d;%d"):format(c.name, b36(c.qt), i, #chunks)
        if #chunk > 0 then text = text .. ";" .. table.concat(chunk, ";") end
        send(text)
    end
end

local function encodeQuest(q, id)
    local parts = {}
    for _, o in ipairs(q.objectives or {}) do parts[#parts + 1] = (o.have or 0) .. "/" .. (o.need or 0) end
    return ("%d:%d:%s"):format(id, q.state or 0, table.concat(parts, "."))
end

local function sendDone(name, done)
    local ids = {}
    for id in pairs(done) do ids[#ids + 1] = id end
    table.sort(ids)
    local batch = {}
    local function flush()
        if #batch == 0 then return end
        local bits = {}
        for i, id in ipairs(batch) do bits[i] = done[id] and true or false end
        send(("F;%s;%s;%s"):format(name, QM.Comm.EncodeIds(batch), QM.Comm.EncodeBits(bits, #batch)))
        batch = {}
    end
    for _, id in ipairs(ids) do
        batch[#batch + 1] = id
        if #batch >= 36 then flush() end
    end
    flush()
end

local function sendCard(c)
    sendHeader(c)
    local entries = {}
    for id, q in pairs(c.quests) do entries[#entries + 1] = encodeQuest(q, id) end
    sendQuests(c, entries)
    sendDone(c.name, c.done)
end

---------------------------------------------------------------------------
-- My own card
---------------------------------------------------------------------------
local function myZone()
    local mapID = C_Map.GetBestMapForUnit("player")
    local info = mapID and C_Map.GetMapInfo(mapID)
    return info and info.name or nil
end

--- Every quest id in the chains I'm on, with whether I finished it.
local function myChainFacts(extra)
    local facts = {}
    local function addChain(chain)
        if not chain then return end
        for _, id in ipairs(QM.Chains:AllIds(chain)) do facts[id] = QM.Log:IsCompleted(id) and true or false end
    end
    for id in pairs(QM.Log.active) do addChain(QM.Chains:ForQuest(id)) end
    for _, id in ipairs(extra or {}) do addChain(QM.Chains:ForQuest(id)) end
    return facts
end

local function refreshMine(extraIds)
    local me = QM.playerName
    if not me then return nil end
    local c = card(me, true)
    if not c then return nil end
    c.t = now()
    c.qt = c.t
    c.level = UnitLevel("player")
    local _, classFile, classID = UnitClass("player")
    c.classFile, c.classID = classFile, classID
    c.zone = myZone()
    c.quests = {}
    for id, q in pairs(QM.Log.active) do c.quests[id] = { state = q.state, objectives = q.objectives } end
    for id, done in pairs(myChainFacts(extraIds)) do c.done[id] = done end
    return c
end

local sendPending = false
local turnedIn = {}
--- Tell the guild what changed, at most every few seconds.
local function publishSoon(delay)
    if sendPending or not Guild:IsOn() then return end
    sendPending = true
    C_Timer.After(delay or 8, function()
        sendPending = false
        if not Guild:IsOn() then return end
        local extra = turnedIn
        turnedIn = {}
        local c = refreshMine(extra)
        if c then sendCard(c) end
    end)
end

---------------------------------------------------------------------------
-- Digest and passing cards along
---------------------------------------------------------------------------
local pushTimers = {}

local function sendDigest()
    local g = store()
    if not g then return end
    local parts = {}
    for name, c in pairs(g.cards) do
        if (c.t or 0) > 0 then parts[#parts + 1] = clean(name) .. ":" .. b36(c.t) end
    end
    local current = "I"
    for _, p in ipairs(parts) do
        if #current + #p + 1 > MAX_PAYLOAD then send(current); current = "I" end
        current = current .. (current == "I" and ";" or ",") .. p
    end
    send(current)
end

local lastDigestReply = 0
local function onDigest(sender, text)
    local g = store()
    if not g then return end
    local theirs = {}
    for name, t in (text or ""):gmatch("([^:,]+):([0-9a-z]+)") do theirs[name] = tonumber(t, 36) or 0 end
    local theyHaveNewer = false
    for name, t in pairs(theirs) do
        local mine = g.cards[name]
        if not mine or (mine.t or 0) < t then theyHaveNewer = true end
    end
    for name, c in pairs(g.cards) do
        local t = theirs[name]
        if (c.t or 0) > 0 and (not t or t < c.t) and not QM.SameName(name, sender) and not pushTimers[name] then
            -- someone else may answer first; wait a moment and only push if nobody did
            local mine, asked = c.t, GetTime()
            pushTimers[name] = true
            C_Timer.After(1 + math.random() * 5, function()
                pushTimers[name] = nil
                local cur = card(name)
                -- skip it if someone else sent this card (or a newer one) meanwhile
                if cur and cur.t == mine and (cur.heardAt or 0) < asked then sendCard(cur) end
            end)
        end
    end
    if theyHaveNewer and GetTime() - lastDigestReply > 60 then
        lastDigestReply = GetTime()
        C_Timer.After(1, sendDigest)
    end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local partial = {} -- [who] = { t, n, got, quests }
local nextReq = 0

local handlers = {}
Guild.handlers = handlers -- other files add message types (Rewards.lua)
Guild.Send = function(text) send(text) end

handlers.C = function(sender, f)
    local who, t = f[2], tonumber(f[3] or "", 36)
    if not who or not t or Guild.IsMe(who) then return end
    local c = card(who, true)
    if not c then return end
    if t < (c.t or 0) then return end
    c.heardAt = GetTime() -- someone just sent this card: a push of ours can wait
    c.t = t
    c.level = tonumber(f[4]) or c.level
    c.classFile = (f[5] and f[5] ~= "") and f[5] or c.classFile
    c.zone = (f[6] and f[6] ~= "") and f[6] or c.zone
    changed()
end

handlers.U = function(sender, f)
    local who, t, i, n = f[2], tonumber(f[3] or "", 36), tonumber(f[4]), tonumber(f[5])
    if not (who and t and i and n) or Guild.IsMe(who) then return end
    local c = card(who, true)
    if not c or t < (c.qt or 0) then return end
    local p = partial[who]
    if not p or p.t ~= t then p = { t = t, n = n, got = 0, quests = {} }; partial[who] = p end
    for k = 6, #f do
        local id, q = QM.Comm.DecodeEntry(f[k])
        if id then p.quests[id] = q end
    end
    p.got = p.got + 1
    if p.got >= p.n then
        partial[who] = nil
        c.qt = t
        c.quests = p.quests
        changed()
    end
end

handlers.F = function(sender, f)
    local who = f[2]
    if not who or Guild.IsMe(who) then return end
    local c = card(who, true)
    if not c then return end
    local ids = QM.Comm.DecodeIds(f[3])
    local bits = QM.Comm.DecodeBits(f[4], #ids)
    for i, id in ipairs(ids) do
        -- finishing a quest can't be undone, so "done" always sticks
        if bits[i] then c.done[id] = true elseif c.done[id] == nil then c.done[id] = false end
    end
    changed()
end

handlers.I = function(sender, f, text)
    onDigest(sender, text:sub(3))
end

handlers.Z = function(sender, f)
    local who = f[3]
    if not who or not Guild.IsMe(who) then return end
    local ids = QM.Comm.DecodeIds(f[4])
    local done = {}
    for _, id in ipairs(ids) do done[id] = QM.Log:IsCompleted(id) and true or false end
    local c = card(QM.playerName, true)
    if c then for id, v in pairs(done) do c.done[id] = v end end
    sendDone(QM.playerName, done)
end

function Guild.IsMe(name)
    return QM.playerName and QM.SameName(name, QM.playerName)
end

local function split(text)
    local out = {}
    for piece in (text .. ";"):gmatch("([^;]*);") do out[#out + 1] = piece end
    return out
end

QM:RegisterEvent("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    if prefix ~= PREFIX or channel ~= "GUILD" or type(text) ~= "string" then return end
    if not Guild:IsOn() then return end
    sender = QM.NormalizeSender(sender)
    if Guild.IsMe(sender) then return end
    local f = split(text)
    -- someone talking about themselves is online right now
    if f[2] and QM.SameName(f[2], sender) then heard[f[2]] = GetTime() end
    heard[sender] = GetTime()
    local handler = handlers[f[1]]
    if handler then handler(sender, f, text) end
end)

---------------------------------------------------------------------------
-- Asking online guildmates about quests we don't know yet
---------------------------------------------------------------------------
local asked = {} -- [name] = { [id] = GetTime() }
function Guild:Ask(member, ids)
    if not self:IsOn() or not member.guild or not self:IsOnline(member.name) then return end
    local c = card(member.name)
    asked[member.name] = asked[member.name] or {}
    local mine = asked[member.name]
    local want = {}
    for _, id in ipairs(ids) do
        if (not c or c.done[id] == nil) and (not mine[id] or GetTime() - mine[id] > 60) then
            mine[id] = GetTime()
            want[#want + 1] = id
        end
    end
    table.sort(want)
    local batch = {}
    local function flush()
        if #batch == 0 then return end
        nextReq = (nextReq % 9999) + 1
        send(("Z;%d;%s;%s"):format(nextReq, member.name, QM.Comm.EncodeIds(batch)))
        batch = {}
    end
    for _, id in ipairs(want) do
        batch[#batch + 1] = id
        if #batch >= 40 then flush() end
    end
    flush()
end

---------------------------------------------------------------------------
-- Who to show
---------------------------------------------------------------------------
function Guild:IsOnline(name)
    if onlineRoster[name] then return true end
    for n in pairs(onlineRoster) do if QM.SameName(n, name) then return true end end
    local h = heard[name]
    return h and GetTime() - h < STALE or false
end

--- Every guildmate we have a card for, newest first.
function Guild:Known()
    local g = store()
    local out = {}
    if not g then return out end
    for name, c in pairs(g.cards) do
        local alt = false
        for mine in pairs(QM.db and QM.db.myChars or {}) do
            if QM.SameName(name, mine) then alt = true break end
        end
        if not self.IsMe(name) and not alt and (c.t or 0) > 0 then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
    return out
end

--- You first, then the guildmates you picked (or the 4 most recent if you picked none).
function Guild:Members()
    local list = { { name = QM.playerName or QM.FullName("player"), unit = "player", isPlayer = true } }
    local picked = QM.char.guildFellows
    local any = picked and next(picked) ~= nil
    for _, c in ipairs(self:Known()) do
        if #list < 5 and ((any and picked[c.name]) or not any) then -- you + at most 4
            list[#list + 1] = { name = c.name, guild = true, card = c, online = self:IsOnline(c.name) }
        end
    end
    return list
end

function Guild:Age(member)
    local c = member.card
    if not c or not c.t or c.t == 0 then return nil end
    return math.max(0, now() - c.t)
end

function Guild.AgeText(seconds)
    if not seconds then return "unknown" end
    if seconds < 90 then return "just now" end
    if seconds < 3600 then return ("%d min ago"):format(seconds / 60) end
    if seconds < 86400 * 2 then
        local h = math.floor(seconds / 3600 + 0.5)
        return h == 1 and "1 hour ago" or ("%d hours ago"):format(h)
    end
    return ("%d days ago"):format(math.floor(seconds / 86400))
end

---------------------------------------------------------------------------
-- Answers for Party's questions about a guild member
---------------------------------------------------------------------------
function Guild:GetQuest(member, id)
    local c = member.card
    return c and c.quests[id] or false, true
end

function Guild:IsCompleted(member, id)
    local c = member.card
    if not c then return nil end
    local v = c.done[id]
    if v ~= nil then return v end
    -- online: we'll ask; offline: we only know what they shared
    if member.online then return nil end
    return false
end

---------------------------------------------------------------------------
-- When to talk
---------------------------------------------------------------------------
local function refreshRoster()
    wipe(onlineRoster)
    if not (IsInGuild and IsInGuild()) or not GetNumGuildMembers then return end
    local total = GetNumGuildMembers() or 0
    for i = 1, total do
        local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if name and online then onlineRoster[QM.NormalizeSender(name)] = true end
    end
end

local function start()
    if not Guild:IsOn() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
    local c = refreshMine()
    if c then sendCard(c) end
    C_Timer.After(3, sendDigest)
end

QM:On("QM_LOADED", function()
    pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
end)
QM:On("QM_LOGIN", function() C_Timer.After(12, start) end)
QM:On("QM_LOG_CHANGED", function() publishSoon(8) end)
QM:On("QM_QUEST_TURNED_IN", function(_, questID)
    turnedIn[#turnedIn + 1] = questID
    publishSoon(4)
end)
QM:RegisterEvent("PLAYER_LEVEL_UP", function() publishSoon(4) end)
QM:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() publishSoon(20) end)
QM:RegisterEvent("GUILD_ROSTER_UPDATE", function() refreshRoster(); changed() end)

-- turning Guild mode on starts talking right away
local wasOn
QM:On("QM_SETTINGS_CHANGED", function()
    local on = Guild:IsOn()
    if on and not wasOn then start() end
    wasOn = on
end)
QM:On("QM_LOGIN", function() wasOn = Guild:IsOn() end)
