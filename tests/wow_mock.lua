--[[
    Minimal stand-in for the WoW client (plus QuestieDB and TomTom) so the
    addon can run under plain Lua 5.1. Only what Questwalker touches is
    mocked.

    Usage (see tests/run.lua):
        local mock = require("wow_mock"); mock.install()

    Tests change `mock.player`, `mock.questLog`, `mock.completed`,
    `mock.db` etc. between cases.
]]

local mock = {}

---------------------------------------------------------------------------
-- A tiny fake world: two Kalimdor zones side by side and Tirisfal on
-- another continent. World position = (offset + x * 1000, y * 1000) yards.
---------------------------------------------------------------------------

mock.maps = {
    [1411] = { name = "Durotar",         areaID = 14, continent = 1, offset = 0 },
    [1413] = { name = "The Barrens",     areaID = 17, continent = 1, offset = 2000 },
    [1420] = { name = "Tirisfal Glades", areaID = 85, continent = 0, offset = 0 },
    [1414] = { name = "Kalimdor",        continent = 1, offset = 0, size = 3000, noZone = true },
}

local function areaName(areaID)
    if mock.areaNames and mock.areaNames[areaID] then return mock.areaNames[areaID] end
    for _, m in pairs(mock.maps) do
        if m.areaID == areaID then return m.name end
    end
    return nil
end

function mock.reset()
    mock.player = {
        race = { "Undead", "Scourge", 5 },
        class = { "Mage", "MAGE", 8 },
        faction = "Horde",
        level = 12,
        xp = 1000,
        xpMax = 4000,
        rested = 2000,
        resting = false,
        position = { mapID = 1411, x = 0.5, y = 0.5 },
    }
    mock.printed = {}
    mock.questLog = {}        -- list of { id, title, complete, objectives = { "text" } }
    mock.completed = {}       -- [questID] = true
    mock.questWaypoints = {}  -- [questID] = { mapID, x, y }
    mock.tradeskillTrainer = false
    mock.bindLocation = "Razor Hill"   -- where the hearthstone is set
    mock.zone, mock.subzone = "Durotar", "Valley of Trials"
    mock.skills = {}                   -- learned professions: { name, skill, max }
    mock.abandoned, mock.selectedQuest, mock.abandonQueued = nil, nil, nil
    mock.inCombat = false
    mock.areaNames = nil
    mock.keys = { shift = false, ctrl = false, alt = false }
    -- The NPC conversation currently on screen (see installQuestDialog).
    mock.dialog = {
        gossipActive = {}, gossipAvailable = {},       -- C_GossipInfo lists
        greetingActive = {}, greetingAvailable = {},   -- QUEST_GREETING lists
        questID = 0, completable = true, choices = 0, cost = 0,
        autoAccepted = false, sharedByPlayer = false,
    }
    mock.calls = {}                                    -- "AcceptQuest", "SelectActiveQuest:101", ...
    mock.tickers = {}
    mock.tomtom = nil         -- set by mock.installTomTom()
    mock.userWaypoint = nil
    mock.db = nil             -- set by mock.installQuestieDB()
end

---------------------------------------------------------------------------
-- Frames: every method is a no-op that records state where it matters.
---------------------------------------------------------------------------

local Frame = {}
Frame.__index = function(_, key)
    local method = rawget(Frame, key)
    if method then return method end
    -- Unknown methods are harmless no-ops (SetPoint, SetSize, ...).
    return function() end
end

function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function Frame:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
function Frame:IsShown() return self.shown end
function Frame:SetTexture(t) rawset(self, "texture", t) end
function Frame:GetTexture() return rawget(self, "texture") end
function Frame:SetChecked(v) rawset(self, "checked", v and true or false) end
function Frame:GetChecked() return rawget(self, "checked") == true end
function Frame:SetText(t) self.textValue = t end
function Frame:GetText() return self.textValue end
function Frame:GetStringHeight() return 100 end
function Frame:GetPoint() return "CENTER", nil, "CENTER", 10, 20 end
-- Sizes are remembered so resizing can be tested; unsized frames are 0.
function Frame:SetSize(w, h)
    rawset(self, "width", w); rawset(self, "height", h)
    local onSize = self.scripts and self.scripts.OnSizeChanged
    if onSize then onSize(self, w, h) end
end
function Frame:SetWidth(w) self:SetSize(w, rawget(self, "height") or 0) end
function Frame:SetHeight(h)
    rawset(self, "height", h)
end
function Frame:GetWidth() return rawget(self, "width") or 0 end
function Frame:GetHeight() return rawget(self, "height") or 0 end
function Frame:GetTop() return 500 end
function Frame:GetBottom() return 400 end
function Frame:CreateFontString() return mock.newFrame() end
function Frame:Enable() rawset(self, "disabled", false) end
function Frame:Disable() rawset(self, "disabled", true) end
function Frame:IsEnabled() return not rawget(self, "disabled") end
function Frame:CreateTexture() return mock.newFrame() end
function Frame:SetTexture(t) self.texture = t end
-- Scroll frames remember their offset and run OnVerticalScroll hooks.
function Frame:SetVerticalScroll(v)
    rawset(self, "vscroll", v)
    local hooks = rawget(self, "hooks")
    if hooks and hooks.OnVerticalScroll then hooks.OnVerticalScroll(self, v) end
end
function Frame:GetVerticalScroll() return rawget(self, "vscroll") or 0 end

function Frame:HookScript(name, fn)
    local hooks = rawget(self, "hooks") or {}
    hooks[name] = fn
    rawset(self, "hooks", hooks)
end
function Frame:SetAttribute(k, v)
    local attrs = rawget(self, "attrs") or {}
    attrs[k] = v
    rawset(self, "attrs", attrs)
end
function Frame:GetAttribute(k)
    local attrs = rawget(self, "attrs")
    return attrs and attrs[k]
end

function mock.newFrame()
    return setmetatable({ events = {}, scripts = {}, shown = true }, Frame)
end

mock.frames = {}

---------------------------------------------------------------------------
-- Optional addons
---------------------------------------------------------------------------

--- Fake TomTom recording waypoints.
function mock.installTomTom()
    local tt = { waypoints = {}, removed = {} }
    function tt:AddWaypoint(m, x, y, opts)
        local uid = { m, x, y, title = opts and opts.title }
        self.waypoints[#self.waypoints + 1] = uid
        return uid
    end
    function tt:RemoveWaypoint(uid)
        self.removed[#self.removed + 1] = uid
    end
    mock.tomtom = tt
    _G.TomTom = tt
    return tt
end

--- Fake LibQuestieDB backed by plain tables:
---   db.Quest[id] = { name=..., startedBy={{npcIds}}, ... }
---   db.Npc[id]   = { name=..., spawns={[areaID]={{x,y}}}, ... }
function mock.installQuestieDB(db, contractOk)
    db.Quest = db.Quest or {}
    db.Npc = db.Npc or {}
    db.Object = db.Object or {}
    db.Item = db.Item or {}
    mock.db = db

    local function entity(rows)
        return {
            Get = function(id, field)
                local row = rows[id]
                return row and row[field]
            end,
            GetAllIds = function()
                local ids = {}
                for id in pairs(rows) do ids[#ids + 1] = id end
                table.sort(ids)
                return ids
            end,
        }
    end

    _G.LibQuestieDB = {
        Quest = entity(db.Quest),
        Npc = entity(db.Npc),
        Object = entity(db.Object),
        Item = entity(db.Item),
        Enum = {
            -- Mirrors QuestieDB: race ID -> single-bit mask.
            raceMaskById = { [1] = 1, [2] = 2, [5] = 16, [8] = 128, [6] = 32 },
        },
        RequireContract = function(n) return contractOk ~= false and n <= 4 end,
    }
    return db
end

---------------------------------------------------------------------------
-- The quest dialog API, recording every action into mock.calls.
---------------------------------------------------------------------------

function mock.installQuestDialog()
    local d = function() return mock.dialog end
    local function record(name, arg)
        mock.calls[#mock.calls + 1] = arg ~= nil and (name .. ":" .. tostring(arg)) or name
    end
    _G.C_GossipInfo = {
        GetActiveQuests = function() return d().gossipActive end,
        GetAvailableQuests = function() return d().gossipAvailable end,
        SelectActiveQuest = function(id) record("SelectActiveQuest", id) end,
        SelectAvailableQuest = function(id) record("SelectAvailableQuest", id) end,
    }
    _G.GetNumActiveQuests = function() return #d().greetingActive end
    _G.GetActiveTitle = function(i) local q = d().greetingActive[i]; return q.title, q.isComplete end
    _G.GetActiveQuestID = function(i) return d().greetingActive[i].questID end
    _G.GetNumAvailableQuests = function() return #d().greetingAvailable end
    _G.GetAvailableQuestInfo = function(i)
        local q = d().greetingAvailable[i]
        return q.isTrivial, 1, q.repeatable, false, q.questID
    end
    _G.SelectActiveQuest = function(i) record("SelectActiveQuest#", i) end
    _G.SelectAvailableQuest = function(i) record("SelectAvailableQuest#", i) end
    _G.GetQuestID = function() return d().questID end
    _G.QuestGetAutoAccept = function() return d().autoAccepted end
    _G.AcknowledgeAutoAcceptQuest = function() record("AcknowledgeAutoAcceptQuest") end
    _G.UnitIsPlayer = function() return d().sharedByPlayer end
    _G.UnitGUID = function(unit)
        if unit == "npc" and d().npcID then return ("Creature-0-1465-0-2105-%d-0000ABCDEF"):format(d().npcID) end
        return nil
    end
    _G.strsplit = function(sep, s)
        local out = {}
        for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
        return unpack(out)
    end
    _G.AcceptQuest = function() record("AcceptQuest") end
    _G.IsQuestCompletable = function() return d().completable end
    _G.CompleteQuest = function() record("CompleteQuest") end
    _G.GetNumQuestChoices = function() return d().choices end
    _G.GetQuestMoneyToGet = function() return d().cost end
    _G.GetQuestReward = function(choice) record("GetQuestReward", choice) end
    _G.GossipFrame = mock.newFrame()
    _G.QuestFrame = mock.newFrame()
    _G.GossipFrame:Hide()
    _G.QuestFrame:Hide()
    _G.Questie = nil
end

---------------------------------------------------------------------------
-- Install globals
---------------------------------------------------------------------------

function mock.install()
    mock.reset()
    _G.QuestwalkerDB = nil
    _G.QuestwalkerCharDB = nil
    _G.QuestwalkerMainFrame = nil
    _G.QuestwalkerGuideFrame = nil
    _G.QuestwalkerMinimapButton = nil
    _G.QuestwalkerTargetButton = nil
    _G.ShortestPathForever = nil
    _G.TomTom = nil
    _G.LibQuestieDB = nil
    _G.QuestieLoader = nil
    _G.Questie = nil

    _G.CreateFrame = function(_, name)
        local f = mock.newFrame()
        mock.frames[#mock.frames + 1] = f
        if name then _G[name] = f end
        return f
    end
    _G.UIParent = mock.newFrame()
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.GameTooltip = mock.newFrame()
    _G.Minimap = mock.newFrame()
    _G.GetCursorPosition = function() return 0, 0 end
    _G.InCombatLockdown = function() return mock.inCombat end
    _G.IsShiftKeyDown = function() return mock.keys.shift end
    _G.IsControlKeyDown = function() return mock.keys.ctrl end
    _G.IsAltKeyDown = function() return mock.keys.alt end
    mock.cvars = {}
    _G.GetCVar = function(name) return mock.cvars[name] end
    _G.IsIndoors = function() return mock.indoors or false end
    _G.GetCVarBool = function(name) return name == "ActionButtonUseKeyDown" and mock.useKeyDown end
    mock.useKeyDown = false
    _G.SecureHandlerWrapScript = function(frame, script, _, preBody)
        rawset(frame, "wrapped", rawget(frame, "wrapped") or {})
        rawget(frame, "wrapped")[script] = preBody
    end
    mock.installQuestDialog()

    _G.UnitRace = function() return unpack(mock.player.race) end
    _G.UnitClass = function(unit)
        local member = unit and mock.party[unit]
        if member then return member.class, member.class end
        return unpack(mock.player.class)
    end
    mock.party = {}  -- [unit] = { name, class, position = { mapID, x, y } }
    _G.UnitExists = function(unit) return unit == "player" or mock.party[unit] ~= nil end
    _G.UnitName = function(unit)
        local member = mock.party[unit]
        return member and member.name or "Player"
    end
    _G.GetPlayerFacing = function() return mock.player.facing end
    _G.UnitLevel = function() return mock.player.level end
    _G.UnitFactionGroup = function() return mock.player.faction end
    _G.UnitXP = function() return mock.player.xp end
    _G.UnitXPMax = function() return mock.player.xpMax end
    _G.GetXPExhaustion = function() return mock.player.rested end
    _G.IsResting = function() return mock.player.resting end
    _G.IsTradeskillTrainer = function() return mock.tradeskillTrainer end
    _G.GetBindLocation = function() return mock.bindLocation end
    _G.GetZoneText = function() return mock.zone end
    _G.GetSubZoneText = function() return mock.subzone end
    _G.GetMinimapZoneText = function() return mock.minimapZone or mock.subzone end
    -- The Classic skill list (header rows are skipped by the addon).
    _G.GetNumSkillLines = function() return #mock.skills + 1 end
    _G.GetSkillLineInfo = function(i)
        if i == 1 then return "Professions", true end
        local s = mock.skills[i - 1]
        if s then return s.name, false, nil, s.skill, 0, 0, s.max end
    end
    _G.GetMoney = function() return 0 end
    _G.GetTime = function() return 0 end

    -- Timers run immediately; tickers are collected so tests can fire them.
    _G.C_Timer = {
        After = function(_, fn) fn() end,
        NewTicker = function(interval, fn)
            local t = { interval = interval, fn = fn }
            mock.tickers[#mock.tickers + 1] = t
            return t
        end,
    }

    _G.C_QuestLog = {
        GetNumQuestLogEntries = function() return #mock.questLog end,
        SetSelectedQuest = function(id) mock.selectedQuest = id end,
        SetAbandonQuest = function() mock.abandonQueued = mock.selectedQuest end,
        AbandonQuest = function()
            mock.abandoned = mock.abandoned or {}
            table.insert(mock.abandoned, mock.abandonQueued)
            for i, q in ipairs(mock.questLog) do
                if q.id == mock.abandonQueued then table.remove(mock.questLog, i); break end
            end
        end,
        GetInfo = function(i)
            local q = mock.questLog[i]
            return q and { questID = q.id, title = q.title, isHeader = false }
        end,
        ReadyForTurnIn = function(id)
            for _, q in ipairs(mock.questLog) do
                if q.id == id then return q.complete end
            end
            return false
        end,
        IsQuestFlaggedCompleted = function(id) return mock.completed[id] or false end,
        GetQuestObjectives = function(id)
            for _, q in ipairs(mock.questLog) do
                if q.id == id then
                    local out = {}
                    for _, o in ipairs(q.objectives or {}) do
                        if type(o) == "table" then
                            out[#out + 1] = { text = o.text, finished = o.finished and true or false }
                        else
                            out[#out + 1] = { text = o, finished = false }
                        end
                    end
                    return out
                end
            end
            return {}
        end,
        GetNextWaypoint = function(id)
            local w = mock.questWaypoints[id]
            if w then return w.mapID, w.x, w.y end
            return nil
        end,
    }

    local function vector(x, y)
        return { x = x, y = y, GetXY = function(self) return self.x, self.y end }
    end
    _G.CreateVector2D = vector
    _G.Enum = { UIMapType = { Zone = 3 } }
    _G.UiMapPoint = {
        CreateFromCoordinates = function(mapID, x, y) return { uiMapID = mapID, x = x, y = y } end,
    }

    _G.C_Map = {
        GetBestMapForUnit = function()
            return mock.player.position and mock.player.position.mapID
        end,
        GetPlayerMapPosition = function(_, unit)
            local member = unit and mock.party[unit]
            if member then return member.position and vector(member.position.x, member.position.y) end
            local p = mock.player.position
            return p and vector(p.x, p.y)
        end,
        GetWorldPosFromMapPos = function(mapID, v)
            local m = mock.maps[mapID]
            if not m then return nil end
            local size = m.size or 1000
            return m.continent, vector(m.offset + v.x * size, v.y * size)
        end,
        GetMapPosFromWorldPos = function(continent, v, mapID)
            local m = mock.maps[mapID]
            if not m or m.continent ~= continent then return nil end
            local size = m.size or 1000
            return mapID, vector((v.x - m.offset) / size, v.y / size)
        end,
        GetMapInfo = function(mapID)
            local m = mock.maps[mapID]
            return m and { mapID = mapID, name = m.name, parentMapID = m.parent }
        end,
        GetAreaInfo = function(areaID) return areaName(areaID) end,
        GetFallbackWorldMapID = function() return 947 end,
        GetMapChildrenInfo = function()
            local out = {}
            for id, m in pairs(mock.maps) do
                if not m.noZone then out[#out + 1] = { mapID = id, name = m.name } end
            end
            return out
        end,
        CanSetUserWaypointOnMap = function() return true end,
        SetUserWaypoint = function(point) mock.userWaypoint = point end,
        ClearUserWaypoint = function() mock.userWaypoint = nil end,
    }

    _G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        mock.printed[#mock.printed + 1] = table.concat(parts, " ")
    end
end

---------------------------------------------------------------------------
-- Pressing a secure button: runs its wrapped pre-click snippet the way the
-- game's restricted environment would, then the PostClick hook.
-- Returns the macro that would run, or nil if the snippet cancelled it.
---------------------------------------------------------------------------

function mock.press(frame, down, mouseButton)
    mouseButton = mouseButton or "LeftButton"
    local body = rawget(frame, "wrapped") and rawget(frame, "wrapped").OnClick
    if body then
        local fn = assert(loadstring("local self, button, down = ...\n" .. body))
        setfenv(fn, { IsShiftKeyDown = function() return mock.keys.shift end })
        if fn(frame, mouseButton, down) == false then return nil end
    end
    local macro = frame:GetAttribute("macrotext")
    local hooks = rawget(frame, "hooks")
    if hooks and hooks.PostClick then hooks.PostClick(frame, mouseButton, down) end
    return macro
end

--- A full mouse click: down then up. Returns the macros that ran.
function mock.click(frame, mouseButton)
    local ran = {}
    for _, down in ipairs({ true, false }) do
        local macro = mock.press(frame, down, mouseButton)
        if macro then ran[#ran + 1] = macro end
    end
    return ran
end

---------------------------------------------------------------------------
-- Load the addon in .toc order with a shared namespace.
---------------------------------------------------------------------------

function mock.loadAddon(root, addonName)
    local ns = {}
    local tocPath = root .. "/" .. addonName .. ".toc"
    for line in io.lines(tocPath) do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") then
            local path = root .. "/" .. line:gsub("\\", "/")
            local chunk = assert(loadfile(path))
            chunk(addonName, ns)
            mock.ns = ns
        end
    end
    return ns
end

return mock
