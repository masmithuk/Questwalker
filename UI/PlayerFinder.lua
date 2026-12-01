--[[
    Questwalker - UI/PlayerFinder.lua

    "Players" in the guide window: who's around your level in this zone,
    using the game's /who. From the list you can:

      Whisper   opens your chat box with a message ready to send (asking to
                group for your current quest, or for a layer swap): you
                press Enter, nothing is sent for you
      Invite    invites them to your group

    It also says whether the zone is busy (lots of players near your level:
    a layer swap may thin out the competition for mobs) or quiet (few:
    asking in chat or grouping may be the way to do group quests).

    A layer swap means being invited by someone on another layer and
    leaving their group once you've moved. /who can't tell which layer
    anyone is on, so asking a few people is the only way.

    The game only lets a /who search run from a click or key press, so the
    list is fetched when you open the window or press Search again, never
    in the background. Results come back through WHO_LIST_UPDATE (or, for
    three or fewer, the chat), so the list is read a moment after asking.

    Query, Classify and Messages are pure and tested.
]]

local _, ns = ...

local PlayerFinder = {}
ns.PlayerFinder = PlayerFinder

local L = ns.L

PlayerFinder.LEVEL_RANGE = 4   -- levels either side of yours
PlayerFinder.BUSY = 15         -- this many or more near your level: busy
PlayerFinder.QUIET = 2         -- this many or fewer: quiet
local MAX_ROWS = 12
local READ_DELAY = 1.5         -- seconds before reading results that came by chat

local frame
local results = {}
local mode = "group"           -- which message Whisper opens: "group" or "layer"
local hiddenFriends            -- whether the Friends window was shut before we asked

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------

--- The /who filter for players near your level in a zone.
function PlayerFinder.Query(zone, level, range)
    range = range or PlayerFinder.LEVEL_RANGE
    local low, high = math.max(1, level - range), math.min(60, level + range)
    local where = zone and zone ~= "" and ('z-"' .. zone .. '" ') or ""
    return ("%s%d-%d"):format(where, low, high)
end

--- "busy", "quiet" or "normal" for this many players (yourself not counted).
function PlayerFinder.Classify(count)
    if count >= PlayerFinder.BUSY then return "busy" end
    if count <= PlayerFinder.QUIET then return "quiet" end
    return "normal"
end

--- The messages Whisper can open: { group = ..., layer = ... }.
function PlayerFinder.Messages(step)
    local quest = step and (step.questTitle or (step.lines and step.lines[1]) or step.title)
    if quest then quest = quest:gsub("^Accept: ", ""):gsub("^%s+", "") end
    return {
        group = quest and L.FINDER_MSG_GROUP_FMT:format(quest) or L.FINDER_MSG_GROUP,
        layer = L.FINDER_MSG_LAYER,
    }
end

---------------------------------------------------------------------------
-- /who
---------------------------------------------------------------------------

local function myName()
    return ns.Util.SafeString(UnitName and UnitName("player"))
end

--- Read the /who results the game holds now.
function PlayerFinder.ReadResults()
    local out = {}
    local FL = C_FriendList
    if not (FL and FL.GetNumWhoResults and FL.GetWhoInfo) then return out end
    local me = myName()
    for i = 1, FL.GetNumWhoResults() or 0 do
        local info = FL.GetWhoInfo(i)
        local name = info and ns.Util.SafeString(info.fullName)
        if name and name ~= me then
            out[#out + 1] = { name = name, level = info.level, class = ns.Util.SafeString(info.classStr),
                area = ns.Util.SafeString(info.area), filename = info.filename }
        end
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return (a.level or 0) > (b.level or 0) end
        return a.name < b.name
    end)
    return out
end

local function shutFriendsWindow()
    -- The game opens the Friends window for /who results; put it away again
    -- if it wasn't open before we asked.
    local friends = _G.FriendsFrame
    if hiddenFriends and friends and friends:IsShown() then
        if HideUIPanel then HideUIPanel(friends) else friends:Hide() end
    end
    hiddenFriends = nil
end

local function gotResults()
    results = PlayerFinder.ReadResults()
    shutFriendsWindow()
    PlayerFinder.Refresh()
end

--- Ask the game who's around. Must run from a click or key press.
function PlayerFinder.Search()
    local FL = C_FriendList
    if not (FL and FL.SendWho) then return false end
    local zone = ns.GameApi.GetZoneNames()
    local level = ns.Character.Detect().level
    PlayerFinder.lastQuery = PlayerFinder.Query(zone, level)
    PlayerFinder.lastZone = zone
    local friends = _G.FriendsFrame
    hiddenFriends = not (friends and friends:IsShown())
    if FL.SetWhoToUi then pcall(FL.SetWhoToUi, false) end
    local ok = pcall(FL.SendWho, PlayerFinder.lastQuery)
    if not ok then return false end
    PlayerFinder.searching = true
    -- Three or fewer results arrive as chat lines, with no event: read later.
    if C_Timer and C_Timer.After then
        C_Timer.After(READ_DELAY, function()
            if PlayerFinder.searching then
                PlayerFinder.searching = false
                gotResults()
            end
        end)
    end
    PlayerFinder.Refresh()
    return true
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------

--- Open the chat box with a whisper to `name`, ready to send.
function PlayerFinder.Whisper(name)
    local step = ns.Engine.state.steps and ns.Engine.state.steps[1]
    local text = PlayerFinder.Messages(step)[mode]
    local line = ("/w %s %s"):format(name, text)
    if ChatFrame_OpenChat then
        ChatFrame_OpenChat(line)
    end
    PlayerFinder.lastWhisper = line
end

function PlayerFinder.Invite(name)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if invite then pcall(invite, name) end
    PlayerFinder.lastInvite = name
end

--- Ask the whole zone: General chat with the group message ready.
function PlayerFinder.AskInChat()
    local step = ns.Engine.state.steps and ns.Engine.state.steps[1]
    local line = "/1 " .. PlayerFinder.Messages(step)[mode]
    if ChatFrame_OpenChat then ChatFrame_OpenChat(line) end
    PlayerFinder.lastWhisper = line
end

function PlayerFinder.SetMode(m)
    mode = m == "layer" and "layer" or "group"
    PlayerFinder.Refresh()
end

function PlayerFinder.Mode() return mode end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function newButton(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function create()
    local f = CreateFrame("Frame", "QuestwalkerPlayerFinder", UIParent, "BackdropTemplate")
    f:SetSize(380, 120 + MAX_ROWS * 22)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(L.FINDER_TITLE)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.status:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.status:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    f.status:SetJustifyH("LEFT")

    f.modeGroup = newButton(f, L.FINDER_MODE_GROUP, 110, function() PlayerFinder.SetMode("group") end)
    f.modeGroup:SetPoint("TOPLEFT", f.status, "BOTTOMLEFT", 0, -6)
    f.modeLayer = newButton(f, L.FINDER_MODE_LAYER, 130, function() PlayerFinder.SetMode("layer") end)
    f.modeLayer:SetPoint("LEFT", f.modeGroup, "RIGHT", 4, 0)

    f.rows = {}
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(356, 20)
        row:SetPoint("TOPLEFT", f.modeGroup, "BOTTOMLEFT", 0, -6 - (i - 1) * 22)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 0, 0)
        row.text:SetWidth(220)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.invite = newButton(row, L.FINDER_INVITE, 60, function() PlayerFinder.Invite(row.name) end)
        row.invite:SetPoint("RIGHT", 0, 0)
        row.whisper = newButton(row, L.FINDER_WHISPER, 66, function() PlayerFinder.Whisper(row.name) end)
        row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)
        row:Hide()
        f.rows[i] = row
    end

    f.search = newButton(f, L.FINDER_SEARCH, 110, function() PlayerFinder.Search() end)
    f.search:SetPoint("BOTTOMLEFT", 12, 10)
    f.chat = newButton(f, L.FINDER_ASK_CHAT, 130, function() PlayerFinder.AskInChat() end)
    f.chat:SetPoint("LEFT", f.search, "RIGHT", 4, 0)
    f:Hide()
    return f
end

local function classColour(filename)
    local c = filename and RAID_CLASS_COLORS and RAID_CLASS_COLORS[filename]
    if c and c.colorStr then return "|c" .. c.colorStr end
    return "|cffffffff"
end

--- Redraw the window from the last results.
function PlayerFinder.Refresh()
    if not frame then return end
    local zone = PlayerFinder.lastZone or ""
    local status
    if PlayerFinder.searching then
        status = L.FINDER_SEARCHING
    else
        local kind = PlayerFinder.Classify(#results)
        status = L["FINDER_" .. kind:upper() .. "_FMT"]:format(#results, zone)
    end
    frame.status:SetText(status)
    frame.modeGroup:SetEnabled(mode ~= "group")
    frame.modeLayer:SetEnabled(mode ~= "layer")
    for i, row in ipairs(frame.rows) do
        local p = results[i]
        if p then
            row.name = p.name
            row.text:SetText(("%s%s|r  %d %s  |cff999999%s|r"):format(classColour(p.filename), p.name,
                p.level or 0, p.class or "", p.area or ""))
            row:Show()
        else
            row:Hide()
        end
    end
end

--- Open the window and search (call from a click).
function PlayerFinder.Open()
    frame = frame or create()
    frame:Show()
    PlayerFinder.Search()
    PlayerFinder.Refresh()
end

--- For tests: what the window shows.
function PlayerFinder.Shown()
    if not (frame and frame:IsShown()) then return nil end
    local rows = {}
    for _, row in ipairs(frame.rows) do
        if row:IsShown() then rows[#rows + 1] = row.name end
    end
    return { status = frame.status:GetText(), rows = rows }
end

function PlayerFinder.Init()
    ns:RegisterEvent("WHO_LIST_UPDATE", function()
        if PlayerFinder.searching then
            PlayerFinder.searching = false
            gotResults()
        end
    end)
end
