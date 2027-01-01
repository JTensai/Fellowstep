-- Fellowstep: Core
-- Namespace, event dispatch, small utilities, settings and slash commands.

local ADDON_NAME, QM = ...
_G.Fellowstep = QM

-- the packager stamps the git tag into the TOC; an unpackaged copy still says @project-version@
do
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = getMeta and getMeta(ADDON_NAME, "Version")
    QM.version = (v and not v:find("@", 1, true)) and v or "dev"
end
QM.protocolVersion = 4 -- 2: group completion queries (K/B); 3: quest text (W/Y); 4: objective names (O/L)

---------------------------------------------------------------------------
-- Messages between our own modules (not network)
---------------------------------------------------------------------------
local listeners = {}

--- Subscribe to an internal message. Handlers get (message, ...).
function QM:On(message, handler)
    listeners[message] = listeners[message] or {}
    table.insert(listeners[message], handler)
end

function QM:Fire(message, ...)
    local list = listeners[message]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], message, ...)
        if not ok then QM:Debug("handler error for", message, err) end
    end
end

---------------------------------------------------------------------------
-- Game events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

function QM:RegisterEvent(event, handler)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
        if not ok then QM:Debug("could not register event", event) end
    end
    table.insert(eventHandlers[event], handler)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then QM:Debug("event error", event, err) end
    end
end)

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local CHAT_PREFIX = "|cffffd100Fellowstep|r: "

function QM:Print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    DEFAULT_CHAT_FRAME:AddMessage(CHAT_PREFIX .. table.concat(parts, " "))
end

function QM:Debug(...)
    if FellowstepDB and FellowstepDB.debug then
        QM:Print("|cff888888[debug]|r", ...)
    end
end

---------------------------------------------------------------------------
-- Player names
---------------------------------------------------------------------------

-- Realm names can arrive with or without spaces/dashes ("Some Realm" vs "SomeRealm")
-- depending on where they come from, so every key is built the same way.
local function canon(name, realm)
    if not realm or realm == "" then realm = GetNormalizedRealmName and GetNormalizedRealmName() end
    if not realm or realm == "" then return name end
    return name .. "-" .. (realm:gsub("[%s%-]", ""))
end

--- "Name-Realm" for a unit, always with realm, so it matches CHAT_MSG_ADDON senders.
function QM.FullName(unit)
    local ok, name, realm = pcall(UnitFullName, unit)
    if not ok or not name then return nil end
    return canon(name, realm)
end

function QM.NormalizeSender(sender)
    if not sender then return nil end
    local name, realm = sender:match("^([^%-]+)%-(.+)$")
    if name then return canon(name, realm) end
    return canon(sender, nil)
end

--- Do two names belong to the same character? Forever names have two parts
--- ("Clawdia Owlmighty"), but unit APIs can return only the first part while chat
--- senders carry both, so fall back to the short name and then its first word.
function QM.SameName(a, b)
    if not a or not b then return false end
    if QM.NormalizeSender(a) == QM.NormalizeSender(b) then return true end
    local sa, sb = QM.ShortName(a), QM.ShortName(b)
    if sa == sb then return true end
    local fa, fb = sa:match("^(%S+)"), sb:match("^(%S+)")
    return fa ~= nil and fa == fb
end

--- The chat channel that reaches the whole group, or nil when solo.
--- Careful: if the instance-category constant is missing, IsInGroup(nil) means
--- "in any group" and every message would go to INSTANCE_CHAT, which nobody gets.
local INSTANCE_CATEGORY = LE_PARTY_CATEGORY_INSTANCE
    or (Enum and Enum.PartyCategory and Enum.PartyCategory.Instance) or 2
local HOME_CATEGORY = LE_PARTY_CATEGORY_HOME
    or (Enum and Enum.PartyCategory and Enum.PartyCategory.Home) or 1
function QM.GroupChannel()
    if not IsInGroup() then return nil end
    if IsInGroup(INSTANCE_CATEGORY) and not IsInGroup(HOME_CATEGORY) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    return "PARTY"
end

--- Short display name (drops the realm).
function QM.ShortName(full)
    if not full then return "?" end
    return (full:match("^([^%-]+)")) or full
end

---------------------------------------------------------------------------
-- Settings and profiles
-- Settings live in profiles shared by the whole account. Every character uses
-- "Default" unless it picks another one, so alts get your settings for free.
-- A few things stay with the character no matter the profile: companion mode
-- (it marks a kid's character, not a taste) and test mode.
---------------------------------------------------------------------------
local ACCOUNT_DEFAULTS = {
    debug = false,
}

local CHAR_ONLY = {
    quiet = true,           -- companion mode: no UI at all on this character, still shares its quests
    testMode = true,        -- fill the group with pretend players
    profileMigrated = true,
    fullChainDefault = true, -- pre-profile migration flag, kept so old data reads right
}

local CHAR_DEFAULTS = {
    quiet = false,
    testMode = false,
}

local PROFILE_DEFAULTS = {
    syncEnabled = false,    -- "Stick Together" panel and alerts (off until you turn it on)
    alerts = true,
    alertSound = true,
    farDistance = 150,      -- yards before Stick Together warns that someone is far away
    shareGrace = 20,        -- seconds after you accept a quest before warning that the partner lacks it
    syncPoint = nil,
    matrixPoint = nil,
    testSize = 5,           -- group size test mode fills up to (2-5)
    minimapHidden = false,
    minimapAngle = 120,     -- degrees around the minimap (120 = the 11 o'clock spot)
    condense = false,       -- tree: only the quests the party is on (finished and unreached ones tucked away)
    hideSpoilers = true,    -- tree, when not condensed: future quests show as blank boxes
    portraits = false,      -- tree: character portraits instead of class icons
    listCollapsed = false,  -- chain list on the left hidden
    trailView = false,      -- /fs opens the Trail view instead of the tree window
    trailSource = "party",  -- Trail view shows your party or your guild
    trailLevelOnly = false, -- Trail view: only chains that suit your level now
    guildShare = true,      -- share quests with guildmates and keep what they last shared
}

local DEFAULT_PROFILE = "Default"

local function applyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then target[k] = v end
    end
end

local function copyTable(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copyTable(v) end
    return out
end

local charStore, profileStore

local Profiles = {}
QM.Profiles = Profiles
Profiles.DEFAULT = DEFAULT_PROFILE

--- "Name - Realm", the key profiles are remembered under.
function Profiles.CharKey()
    local name = UnitName and UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or ""
    return realm ~= "" and (name .. " - " .. realm) or name
end

function Profiles:Current()
    return FellowstepDB.profileKeys[self.CharKey()] or DEFAULT_PROFILE
end

function Profiles:List()
    local names = {}
    for name in pairs(FellowstepDB.profiles) do names[#names + 1] = name end
    table.sort(names, function(a, b)
        if a == DEFAULT_PROFILE then return true end
        if b == DEFAULT_PROFILE then return false end
        return a:lower() < b:lower()
    end)
    return names
end

function Profiles:Exists(name)
    return FellowstepDB.profiles[name] ~= nil
end

local function activate(name)
    local profiles = FellowstepDB.profiles
    if not profiles[name] then profiles[name] = {} end
    applyDefaults(profiles[name], PROFILE_DEFAULTS)
    if profiles[name].minimapAngle == 200 then profiles[name].minimapAngle = 120 end -- old default spot
    profileStore = profiles[name]
end

local function changedProfile()
    QM:Fire("QM_PROFILE_CHANGED")
    QM:Fire("QM_MINIMAP_CHANGED")
    QM:Fire("QM_SETTINGS_CHANGED")
end

--- Switch this character to a profile, making it (with default settings) if it's new.
function Profiles:Use(name)
    name = name and strtrim(name) or ""
    if name == "" then return end
    FellowstepDB.profileKeys[self.CharKey()] = (name ~= DEFAULT_PROFILE) and name or nil
    activate(name)
    changedProfile()
end

--- Make a new profile as a copy of the current one and switch to it.
function Profiles:CreateFromCurrent(name)
    name = name and strtrim(name) or ""
    if name == "" or self:Exists(name) then return false end
    FellowstepDB.profiles[name] = copyTable(profileStore)
    self:Use(name)
    return true
end

--- Overwrite the current profile with a copy of another one.
function Profiles:CopyFrom(name)
    local source = FellowstepDB.profiles[name]
    if not source or name == self:Current() then return end
    wipe(profileStore)
    for k, v in pairs(source) do profileStore[k] = copyTable(v) end
    applyDefaults(profileStore, PROFILE_DEFAULTS)
    changedProfile()
end

function Profiles:Reset()
    wipe(profileStore)
    applyDefaults(profileStore, PROFILE_DEFAULTS)
    changedProfile()
end

--- Delete a profile. Characters using it go back to Default.
function Profiles:Delete(name)
    if name == DEFAULT_PROFILE or not self:Exists(name) then return end
    local wasCurrent = name == self:Current()
    FellowstepDB.profiles[name] = nil
    for key, profile in pairs(FellowstepDB.profileKeys) do
        if profile == name then FellowstepDB.profileKeys[key] = nil end
    end
    if wasCurrent then
        activate(DEFAULT_PROFILE)
        changedProfile()
    end
end

-- Before 0.6 everything was saved per character. The first character to log in
-- seeds Default with its settings; any other character whose settings differ keeps
-- them as a profile named after it, so nothing is lost, but still starts on Default.
local function same(x, y)
    if type(x) ~= "table" or type(y) ~= "table" then return x == y end
    for k, v in pairs(x) do if not same(v, y[k]) then return false end end
    for k in pairs(y) do if x[k] == nil then return false end end
    return true
end

-- every saved setting counts, window spots and folded zones too
local function differs(legacy, profile)
    for k, v in pairs(legacy) do
        local default = PROFILE_DEFAULTS[k]
        local theirs = profile[k]
        if theirs == nil then theirs = default end
        if not same(v, theirs) and not (v == default and profile[k] == nil) then return true end
    end
    return false
end

local function migrateCharacter(db, char)
    if char.profileMigrated then return end
    char.profileMigrated = true
    local legacy = {}
    for k, v in pairs(char) do
        if not CHAR_ONLY[k] then legacy[k] = v end
    end
    for k in pairs(legacy) do char[k] = nil end
    if not next(legacy) then return end
    -- 0.5 made the full chain the default; settings from before that never moved over
    if not char.fullChainDefault then legacy.condense = false end
    if not db.profiles[DEFAULT_PROFILE] then
        db.profiles[DEFAULT_PROFILE] = legacy
    elseif differs(legacy, db.profiles[DEFAULT_PROFILE]) then
        local key = Profiles.CharKey()
        if not db.profiles[key] then db.profiles[key] = legacy end
    end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
QM:RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= ADDON_NAME then return end
    FellowstepDB = FellowstepDB or {}
    FellowstepCharDB = FellowstepCharDB or {}
    local db, char = FellowstepDB, FellowstepCharDB
    applyDefaults(db, ACCOUNT_DEFAULTS)
    db.profiles = db.profiles or {}
    db.profileKeys = db.profileKeys or {}
    migrateCharacter(db, char)
    char.fullChainDefault = true
    applyDefaults(char, CHAR_DEFAULTS)
    charStore = char
    local current = Profiles:Current()
    if not db.profiles[current] then current = DEFAULT_PROFILE; db.profileKeys[Profiles.CharKey()] = nil end
    activate(current)
    QM.db = db
    -- QM.char reads and writes the active profile, except the few per-character keys
    QM.char = setmetatable({}, {
        __index = function(_, k)
            if CHAR_ONLY[k] then return charStore[k] end
            return profileStore[k]
        end,
        __newindex = function(_, k, v)
            if CHAR_ONLY[k] then charStore[k] = v else profileStore[k] = v end
        end,
    })
    QM:Fire("QM_LOADED")
end)

-- after QM_LOADED, so UI files can read saved settings when they build
QM:RegisterEvent("PLAYER_LOGIN", function()
    QM.playerName = QM.FullName("player")
    -- remember this account's characters (the guild list leaves your alts out)
    QM.db.myChars = QM.db.myChars or {}
    if QM.playerName then QM.db.myChars[QM.playerName] = true end
    QM:Fire("QM_LOGIN")
end)

function QM:IsQuiet()
    return QM.char and QM.char.quiet
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function printHelp()
    QM:Print("commands:")
    QM:Print("  /fs  - open or close the Fellowstep window")
    QM:Print("  /fs settings  - open settings")
    QM:Print("  /fs trail  - switch between the Trail view and the tree window")
    QM:Print("  /fs guild  - turn Guild mode on or off (see guildmates' quests, even offline)")
    QM:Print("  /fs test  - pretend players fill your group, to try every screen solo")
    QM:Print("  /fs together  - turn Stick Together on or off (panel + alerts when the group is out of step)")
    QM:Print("  /fs quiet  - companion mode: hide all Fellowstep UI on this character (the group still sees its quests)")
    QM:Print("  /fs profile [name]  - show or switch the settings profile (shared by all characters unless you pick one)")
    QM:Print("  /fs alerts  - turn Stick Together alerts on or off")
    QM:Print("  /fs reset  - reset window positions")
    QM:Print("  /fs status  - show who in your group has Fellowstep")
    QM:Print("  /fs debug  - toggle debug output")
end

SLASH_FELLOWSTEP1 = "/fs"
SLASH_FELLOWSTEP2 = "/fellowstep"
SlashCmdList.FELLOWSTEP = function(msg)
    local cmd = strtrim((msg or ""):lower())
    if cmd == "" then
        if QM:IsQuiet() then
            QM:Print("companion mode is on, so the UI is hidden. Type /fs quiet to turn it off.")
            return
        end
        QM:Fire("QM_TOGGLE_MATRIX")
    elseif cmd == "trail" or cmd == "tree" then
        if cmd == "tree" then QM.char.trailView = false else QM.char.trailView = not QM.char.trailView end
        QM:Print(QM.char.trailView and "Trail view on: /fs opens the new window" or "Trail view off: /fs opens the tree window")
        QM:Fire("QM_SETTINGS_CHANGED")
    elseif cmd == "guild" then
        QM.char.guildShare = QM.char.guildShare == false
        QM:Print(QM.char.guildShare and "sharing with your guild: guildmates with Fellowstep see your quests, and the Trail view has a Guild tab"
            or "not sharing with your guild: guildmates won't see your quests and the Guild tab is hidden")
        QM:Fire("QM_SETTINGS_CHANGED")
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        QM:Fire("QM_OPEN_SETTINGS")
    elseif cmd == "test" then
        QM.Test:SetOn(not QM.Test:IsOn())
        QM:Fire("QM_SETTINGS_CHANGED")
    elseif cmd == "together" or cmd == "sync" or cmd == "duo" then
        QM.char.syncEnabled = not QM.char.syncEnabled
        QM:Print("Stick Together " .. (QM.char.syncEnabled and "on" or "off"))
        QM:Fire("QM_SETTINGS_CHANGED")
    elseif cmd == "quiet" then
        QM.char.quiet = not QM.char.quiet
        QM:Print("companion mode " .. (QM.char.quiet and "on: this character shows no UI, but the group still sees its quests" or "off"))
        QM:Fire("QM_SETTINGS_CHANGED")
    elseif cmd == "alerts" then
        QM.char.alerts = not QM.char.alerts
        QM:Print("Stick Together alerts " .. (QM.char.alerts and "on" or "off"))
    elseif cmd == "reset" then
        QM.char.syncPoint = nil
        QM.char.minimapAngle = 120
        QM:Fire("QM_MINIMAP_CHANGED")
        QM.char.matrixPoint = nil
        QM:Fire("QM_RESET_POSITIONS")
        QM:Print("window positions reset")
    elseif cmd == "profile" or cmd:find("^profile ") then
        local name = strtrim(strtrim(msg or ""):sub(9))
        if name == "" then
            QM:Print("profile: |cffffd100" .. QM.Profiles:Current() .. "|r (all: " .. table.concat(QM.Profiles:List(), ", ") .. ")")
        else
            -- match an existing profile regardless of case
            for _, existing in ipairs(QM.Profiles:List()) do
                if existing:lower() == name:lower() then name = existing end
            end
            local fresh = not QM.Profiles:Exists(name)
            if fresh then QM.Profiles:CreateFromCurrent(name) else QM.Profiles:Use(name) end
            QM:Print((fresh and "made profile " or "switched to profile ") .. "|cffffd100" .. name .. "|r")
        end
    elseif cmd == "status" then
        QM:Fire("QM_PRINT_STATUS")
    elseif cmd == "debug" then
        QM.db.debug = not QM.db.debug
        QM:Print("debug " .. (QM.db.debug and "on" or "off"))
    else
        printHelp()
    end
end

-- Addon compartment (the addon list button by the minimap)
function Fellowstep_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then QM:Fire("QM_OPEN_SETTINGS") return end
    if QM:IsQuiet() then
        QM:Print("companion mode is on. Type /fs quiet to turn it off.")
        return
    end
    QM:Fire("QM_TOGGLE_MATRIX")
end
