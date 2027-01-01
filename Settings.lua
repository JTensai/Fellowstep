-- Fellowstep: Settings
-- A page in the game's own Options window (Esc > Options > AddOns > Fellowstep).
-- Falls back to a standalone window if the client has no Settings API.

local _, QM = ...
local UI = QM.UI

local SettingsPage = {}
QM.SettingsPage = SettingsPage

local page, category, fallbackWindow

local function changed()
    QM:Fire("QM_SETTINGS_CHANGED")
end

---------------------------------------------------------------------------
-- Building the page
---------------------------------------------------------------------------
local function sectionHeader(parent, text, anchor, gap)
    local fs = UI.Text(parent, "header")
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(gap or 18))
    fs:SetText(text)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
    line:SetSize(UI.Px(560), 1)
    line:SetColorTexture(1, 0.82, 0, 0.25)
    return line
end

local function place(widget, anchor, x, y)
    widget:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x or 0, y or -8)
    return widget
end

local function buildPage(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()

    local title = UI.Text(f, "title")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Fellowstep")
    local version = UI.Text(f, "muted")
    version:SetPoint("LEFT", title, "RIGHT", 8, -1)
    version:SetText("v" .. QM.version)
    local intro = UI.Text(f, "small")
    intro:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    intro:SetText("Shows where everyone in your group is in each quest chain.")

    -- Profile
    local h0 = sectionHeader(f, "Profile", intro, 16)
    local profileLabel = UI.Text(f, "body")
    profileLabel:SetPoint("TOPLEFT", h0, "BOTTOMLEFT", 0, -14)
    profileLabel:SetText("Settings profile:")
    local profileButton = UI.Button(f, QM.Profiles:Current(), 200, 22)
    profileButton:SetPoint("LEFT", profileLabel, "RIGHT", 10, 0)
    profileButton:SetScript("OnClick", function(self) SettingsPage.ProfileMenu(self) end)
    profileButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Settings profile", 1, 1, 1)
        GameTooltip:AddLine("Pick a profile, make a new one, copy settings from another, or keep separate settings for just this character.", 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    profileButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local profileHelp = UI.Text(f, "small")
    profileHelp:SetPoint("TOPLEFT", profileLabel, "BOTTOMLEFT", 0, -12)
    profileHelp:SetWidth(UI.Px(560))
    profileHelp:SetWordWrap(true)
    profileHelp:SetText("Every character shares the Default profile unless you pick another one. Companion mode and test mode always stay with each character.")

    -- General
    local h3 = sectionHeader(f, "General", profileHelp, 16)
    local mini = place(UI.Check(f, "Minimap button",
        function() return not QM.char.minimapHidden end,
        function(v) QM.char.minimapHidden = not v; QM:Fire("QM_MINIMAP_CHANGED") end,
        "Left-click opens Fellowstep, right-click opens these settings, drag to move it."), h3, -4, -8)
    local trail = place(UI.Check(f, "Trail view: open the new at-a-glance window (preview)",
        function() return QM.char.trailView end,
        function(v) QM.char.trailView = v; changed() end,
        "Every chain is a trail with a dot per quest, and each player stands on the quest they're on. Shows which chains to catch up on, the best zone to quest in together, and what to do next. The tree window is still one click away."), mini, 0, -4)
    local guild = place(UI.Check(f, "Share quests with my guild (see guildmates on the Trail view's Guild tab)",
        function() return QM.char.guildShare ~= false end,
        function(v) QM.char.guildShare = v; changed() end,
        "On by default. Sends your quest progress to guildmates who have Fellowstep and keeps what they last sent, so the Trail view's Guild tab shows where they are even when they're offline or not in your group. Pick who to compare with from the Guildmates button on that tab."), trail, 0, -4)
    local quiet = place(UI.Check(f, "Companion mode on this character (no windows, the group still sees its quests)",
        function() return QM.char.quiet end,
        function(v) QM.char.quiet = v; changed(); QM:Fire("QM_MINIMAP_CHANGED") end,
        "For a kid's character: the group still sees their quests, but nothing pops up for them."), guild, 0, -4)
    local spoilers
    local condense = place(UI.Check(f, "Condense quest chains to the quests your party is on",
        function() return QM.char.condense ~= false end,
        function(v) QM.char.condense = v; spoilers:SetAlpha(v and 0.45 or 1); changed() end,
        "Hides quests everyone has already finished and quests nobody has reached yet. The chain says how many are tucked away above and below."), quiet, 0, -4)
    spoilers = place(UI.Check(f, "Hide spoilers (future quests show as blank boxes)",
        function() return QM.char.hideSpoilers ~= false end,
        function(v) QM.char.hideSpoilers = v; changed() end,
        "When the chain isn't condensed, quests nobody has reached yet show as empty boxes: no name, no details, and they can't be clicked."), condense, 24, -4)
    spoilers:SetAlpha((QM.char.condense ~= false) and 0.45 or 1)
    local portraits = place(UI.Check(f, "Quest tree: character portraits instead of class icons",
        function() return QM.char.portraits end,
        function(v) QM.char.portraits = v; changed() end,
        "Pretend players and anyone out of range still show their class icon."), spoilers, -24, -4)

    -- Stick Together
    local h2 = sectionHeader(f, "Stick Together", portraits, 14)
    local about = UI.Text(f, "small")
    about:SetPoint("TOPLEFT", h2, "BOTTOMLEFT", 0, -8)
    about:SetWidth(UI.Px(560))
    about:SetWordWrap(true)
    about:SetText("For groups that want to do every quest together. A small panel next to your quest tracker lists only what's out of step: a quest someone is missing, someone ready to turn in before the others, or someone who wandered off. Alerts point it out as it happens.")
    local subOptions = {}
    local function dimSubOptions()
        for _, w in ipairs(subOptions) do w:SetAlpha(QM.char.syncEnabled and 1 or 0.45) end
    end
    local duo = place(UI.Check(f, "Turn on Stick Together",
        function() return QM.char.syncEnabled end,
        function(v) QM.char.syncEnabled = v; dimSubOptions(); changed() end), about, -4, -8)
    local alerts = place(UI.Check(f, "Pop-up alerts when someone is missing a quest or far away",
        function() return QM.char.alerts end,
        function(v) QM.char.alerts = v; changed() end), duo, 0, -4)
    local sound = place(UI.Check(f, "Play a sound with alerts",
        function() return QM.char.alertSound end,
        function(v) QM.char.alertSound = v end), alerts, 0, -4)
    local far = place(UI.Stepper(f, "Far away after",
        function() return QM.char.farDistance end,
        function(v) QM.char.farDistance = v; changed() end, 50, 400, 25, "%d yards"), sound, 4, -8)
    local grace = place(UI.Stepper(f, "Missing-quest alert after",
        function() return QM.char.shareGrace end,
        function(v) QM.char.shareGrace = v end, 5, 60, 5, "%d sec"), far, 0, -6)
    subOptions = { alerts, sound, far, grace }
    dimSubOptions()

    -- Test mode
    local h4 = sectionHeader(f, "Test mode", grace, 14)
    local test = place(UI.Check(f, "Fill my group with pretend players",
        function() return QM.Test:IsOn() end,
        function(v) QM.Test:SetOn(v); changed() end,
        "Adds made-up party members based on your own quests: one behind, one in step, one ahead, one off doing something else."), h4, -4, -8)
    local size = place(UI.Stepper(f, "Group size",
        function() return QM.char.testSize or 5 end,
        function(v) QM.char.testSize = v; QM:Fire("QM_TEST_CHANGED") end, 2, 5, 1, "%d players"), test, 8, -6)

    -- Buttons
    local open = UI.Button(f, "Open Fellowstep", 150, 22)
    open:SetPoint("TOPLEFT", size, "BOTTOMLEFT", -4, -20)
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        if fallbackWindow then fallbackWindow:Hide() end
        QM:Fire("QM_TOGGLE_MATRIX")
    end)
    local reset = UI.Button(f, "Reset Window Positions", 170, 22)
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    reset:SetScript("OnClick", function()
        QM.char.syncPoint, QM.char.matrixPoint = nil, nil
        QM:Fire("QM_RESET_POSITIONS")
    end)

    f:SetScript("OnShow", function()
        dimSubOptions()
        spoilers:SetAlpha((QM.char.condense ~= false) and 0.45 or 1)
        profileButton:SetText(QM.Profiles:Current())
    end)
    -- another profile: show its values (children re-read on show)
    QM:On("QM_PROFILE_CHANGED", function()
        if f:IsVisible() then f:Hide(); f:Show() else profileButton:SetText(QM.Profiles:Current()) end
    end)
    return f
end

local function build(parent)
    -- scrollable, so the page never runs off the bottom of the Options window
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", 0, 0)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(UI.Px(640), UI.Px(980))
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, (content:GetHeight() or 0) - (self:GetHeight() or 0))
        self:SetVerticalScroll(math.max(0, math.min(range, (self:GetVerticalScroll() or 0) - delta * 50)))
    end)
    return buildPage(content)
end

---------------------------------------------------------------------------
-- Profile menu
---------------------------------------------------------------------------
local function popupEditBox(popup)
    return popup.editBox or popup.EditBox or (popup.GetEditBox and popup:GetEditBox())
end

local function createNamed(popup)
    local box = popupEditBox(popup)
    local name = box and strtrim(box:GetText() or "") or ""
    if name == "" then return end
    if QM.Profiles:Exists(name) then
        QM.Profiles:Use(name)
        QM:Print("switched to profile |cffffd100" .. name .. "|r")
    else
        QM.Profiles:CreateFromCurrent(name)
        QM:Print("made profile |cffffd100" .. name .. "|r")
    end
end

StaticPopupDialogs["FELLOWSTEP_NEW_PROFILE"] = {
    text = "Name the new profile. It starts as a copy of your current settings.",
    button1 = "Create",
    button2 = CANCEL or "Cancel",
    hasEditBox = true,
    maxLetters = 40,
    OnShow = function(self)
        local box = popupEditBox(self)
        if box then box:SetText(""); box:SetFocus() end
    end,
    OnAccept = function(self) createNamed(self) end,
    EditBoxOnEnterPressed = function(self)
        local popup = self:GetParent()
        createNamed(popup)
        popup:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["FELLOWSTEP_DELETE_PROFILE"] = {
    text = "Delete the profile |cffffd100%s|r?\nCharacters using it go back to Default.",
    button1 = DELETE or "Delete",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data) if data then QM.Profiles:Delete(data) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["FELLOWSTEP_RESET_PROFILE"] = {
    text = "Reset every setting in |cffffd100%s|r to its default?",
    button1 = RESET or "Reset",
    button2 = CANCEL or "Cancel",
    OnAccept = function() QM.Profiles:Reset() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function confirm(which, name)
    local popup = StaticPopup_Show(which, name)
    if popup then popup.data = name end
end

function SettingsPage.ProfileMenu(owner)
    local P = QM.Profiles
    local current = P:Current()
    local mine = P.CharKey()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        -- no menu system on this client: cycle through the profiles
        local list = P:List()
        local nextName = list[1]
        for i, name in ipairs(list) do
            if name == current then nextName = list[i % #list + 1] end
        end
        P:Use(nextName)
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Settings profile")
        for _, name in ipairs(P:List()) do
            root:CreateRadio(name, function() return name == P:Current() end, function() P:Use(name) end)
        end
        root:CreateDivider()
        root:CreateButton("New profile...", function() StaticPopup_Show("FELLOWSTEP_NEW_PROFILE") end)
        if current ~= mine then
            root:CreateButton("Separate settings for this character", function()
                if P:Exists(mine) then P:Use(mine) else P:CreateFromCurrent(mine) end
            end)
        end
        local others = {}
        for _, name in ipairs(P:List()) do
            if name ~= current then others[#others + 1] = name end
        end
        if #others > 0 then
            local copy = root:CreateButton("Copy settings from")
            for _, name in ipairs(others) do
                copy:CreateButton(name, function() P:CopyFrom(name) end)
            end
        end
        root:CreateButton("Reset " .. current .. " to defaults", function() confirm("FELLOWSTEP_RESET_PROFILE", current) end)
        if current ~= P.DEFAULT then
            root:CreateButton("Delete " .. current, function() confirm("FELLOWSTEP_DELETE_PROFILE", current) end)
        end
    end)
end

---------------------------------------------------------------------------
-- Registering and opening
---------------------------------------------------------------------------
local function register()
    if category or fallbackWindow then return end
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        page = CreateFrame("Frame")
        page.name = "Fellowstep"
        build(page)
        local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, page, "Fellowstep")
        if ok and cat then
            category = cat
            Settings.RegisterAddOnCategory(category)
            return
        end
    end
    -- fallback: our own window
    fallbackWindow = UI.Window("FellowstepSettingsFrame", "Fellowstep Settings", 620, 640)
    fallbackWindow:SetPoint("CENTER")
    build(fallbackWindow.Inset)
end

function SettingsPage:Open()
    register()
    if category then
        if InCombatLockdown() then
            QM:Print("settings open after combat.")
            if not SettingsPage.hooked then
                SettingsPage.hooked = true
                QM:RegisterEvent("PLAYER_REGEN_ENABLED", function()
                    if SettingsPage.waiting then SettingsPage.waiting = false; SettingsPage:Open() end
                end)
            end
            SettingsPage.waiting = true
            return
        end
        local id = category.GetID and category:GetID() or category.ID
        Settings.OpenToCategory(id)
    elseif fallbackWindow then
        fallbackWindow:SetShown(not fallbackWindow:IsShown())
    end
end

QM:On("QM_LOGIN", register)
QM:On("QM_OPEN_SETTINGS", function() SettingsPage:Open() end)
