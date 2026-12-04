--[[
    Questwalker - Core/Commands.lua

    Slash commands (/qw, /questwalker) and the Addon Compartment callback.
]]

local _, ns = ...

local Commands = {}
ns.Commands = Commands

local L = ns.L
local Util = ns.Util

--- "speedrun, story" (your race's guides) and your own guides' ids.
local function routeIds()
    local ids = { "speedrun", "story" }
    for _, g in ipairs(ns.Library.List()) do
        if not g.builtin then ids[#ids + 1] = g.id end
    end
    return Util.Join(ids, ", ")
end

--- A guide by id or by name (case-insensitive), or nil.
local function findGuide(text)
    if not text then return nil end
    local id = ns.Data.LegacyRouteIds[text:lower()] or text
    local guide = ns.Library.Get(id) or ns.Library.Get(id:lower())
    if guide then return guide end
    for _, g in ipairs(ns.Library.List()) do
        if g.name:lower() == text:lower() then return g end
    end
    return nil
end

local function printHelp()
    for _, line in ipairs(L.HELP) do
        Util.Print(line)
    end
end

local function printNext()
    local profile = ns.Character.Detect()
    local plan = ns.Advisor.BuildPlan(profile, ns.Settings.char.routeId)
    Util.Print(plan.route.name .. " - " .. L.NOW .. ": " .. ns.Text.Summary(plan))
    if plan.next then
        Util.Print(L.NEXT .. " (" .. plan.next.band.min .. "+): " .. Util.Join(plan.next.zones))
    end
end

local subcommands = {
    [""] = function() ns.MainFrame.Toggle() end,
    show = function() ns.MainFrame.Show() end,
    hide = function() ns.MainFrame.Hide() end,
    help = printHelp,
    next = printNext,
    reset = function()
        ns.Settings.ResetFramePosition()
        ns.MainFrame.ResetPosition()
        ns.GuideFrame.ResetPosition()
        Util.Print(L.POSITION_RESET)
    end,
    guide = function(arg)
        if arg == "on" or arg == "off" then
            ns.Engine.SetEnabled(arg == "on")
            Util.Print(arg == "on" and L.GUIDE_ON or L.GUIDE_OFF)
        else
            ns.GuideFrame.Toggle()
        end
    end,
    skip = function()
        local step = ns.Engine.SkipCurrent()
        Util.Print(step and L.GUIDE_SKIPPED_FMT:format(step.title) or L.GUIDE_NOTHING_TO_SKIP)
    end,
    done = function()
        -- Only a guide's note/buy steps are ticked off by hand; everything
        -- else completes itself from game events.
        local current = ns.Engine.state.steps[1]
        local target = current and current.manual and current or nil
        if target then
            ns.Engine.MarkDone(target.key)
        else
            Util.Print(L.GUIDE_NOTHING_TO_MARK)
        end
    end,
    back = function()
        local entry = ns.Engine.Back()
        Util.Print(entry and L.GUIDE_RESTORED_FMT:format(entry.title) or L.GUIDE_BACK_NONE)
    end,
    debug = function()
        local ctx = ns.Engine.BuildContext()
        local pos = ns.GameApi.GetPlayerPosition()
        local doable, fromList = ns.Sources.DoableQuests(ctx)
        local p = ctx.profile
        Util.Print(("debug: %s %s level %d (%s), guide %s"):format(
            tostring(p.race and p.race.name), tostring(p.classFile), p.level, tostring(p.faction),
            tostring(ctx.guide.id)))
        Util.Print(("debug: QuestieDB %s, %d quests indexed, Questie started: %s"):format(
            ns.QuestieData.Status(), ns.QuestieData.CandidateCount(), tostring(ns.QuestieData.QuestieStarted())))
        Util.Print(("debug: map %s (%s) at %.1f, %.1f; zones: %s"):format(
            tostring(pos and pos.mapID), tostring(pos and ns.GameApi.GetMapName(pos.mapID)),
            pos and pos.x * 100 or -1, pos and pos.y * 100 or -1,
            table.concat(ctx.route.current and ctx.route.current.zones or {}, ", ")))
        local maps = {}
        for mapID in pairs(ctx.allowedMaps or {}) do maps[#maps + 1] = mapID end
        table.sort(maps)
        Util.Print("debug: guide maps " .. table.concat(maps, ", "))
        Util.Print("debug: " .. ns.AutoQuest.Describe())
        Util.Print("debug: " .. ns.TargetButton.Describe(ns.Engine.state))
        Util.Print(("debug: %d quests available now%s, %d steps planned"):format(
            #doable, fromList and " (from the guide's list)" or "", #ns.Engine.state.steps))
        for i = 1, math.min(5, #doable) do
            local id = doable[i]
            local givers = ns.QuestieData.GetStarters(id, p.faction)
            local pt = givers[1] and givers[1].points[1]
            Util.Print(("debug:   %d %s - %s, %s"):format(id, ns.QuestieData.Describe(id).name,
                tostring(givers[1] and givers[1].name), pt and ("map " .. pt.mapID) or "no location"))
        end
        -- Your quest log: what the game says about each quest, and who takes it in.
        local QL = C_QuestLog
        local shown = 0
        for id, q in pairs(ctx.log) do
            shown = shown + 1
            if shown > 8 then break end
            local ready = QL and QL.ReadyForTurnIn and QL.ReadyForTurnIn(id)
            local open = #ns.GameApi.GetOpenObjectives(id)
            local finishers = ns.QuestieData.GetFinishers(id, p.faction)
            local wp = ns.GameApi.GetQuestWaypoint(id)
            Util.Print(("debug:   log %d %s - ready %s (game says %s), %d objectives open, hand in to %s, marker %s"):format(
                id, q.title, tostring(q.complete), tostring(ready), open,
                tostring(finishers[1] and finishers[1].name), wp and ("map " .. wp.mapID) or "none"))
        end
        local timing = ns.Engine.state.timing
        Util.Print("debug: " .. (timing and ("ordering by time: %.1f yd/s (%s), typical %d XP/min"):format(
            timing.speed, timing.source or "on foot", math.floor(timing.xpPerSecond * 60 + 0.5)) or "ordering by distance"))
        local first = ns.Engine.state.steps[1]
        Util.Print("debug: step 1: " .. (first and (first.kind .. " " .. tostring(first.title)
            .. (first.secondsLeft and (" (%d XP, %ds to finish)"):format(
                math.floor(first.xp + 0.5), math.floor(first.secondsLeft + 0.5)) or "")
            .. (first.journeySeconds and (" (%ds to get there)"):format(math.floor(first.journeySeconds + 0.5)) or "")
            .. (first.target and "" or " (no location)")) or "none"))
    end,
    why = function(arg)
        if not arg then Util.Print(L.WHY_USAGE); return end
        local id = tonumber(arg)
        if not id then
            -- Exact names first; among those (a chain of quests can share a
            -- name), the one in your log, then ones you haven't done, then
            -- ones that suit you.
            local matches = ns.QuestieData.Search(arg, 20)
            local log = ns.Engine.BuildContext().log or {}
            local scores = {}
            local function score(q)
                if not scores[q.id] then
                    scores[q.id] = (q.name:lower() == arg:lower() and 8 or 0) + (log[q.id] and 4 or 0)
                        + (ns.GameApi.IsQuestCompleted(q.id) and 0 or 2) + (ns.QuestieData.IsCandidate(q.id) and 1 or 0)
                end
                return scores[q.id]
            end
            table.sort(matches, function(a, b)
                if score(a) ~= score(b) then return score(a) > score(b) end
                return a.id < b.id
            end)
            if not matches[1] then Util.Print(L.WHY_NO_MATCH_FMT:format(arg)); return end
            id = matches[1].id
            local others = {}
            for i = 2, math.min(4, #matches) do
                others[#others + 1] = ("%s (%d)"):format(matches[i].name, matches[i].id)
            end
            if #others > 0 then Util.Print(L.WHY_OTHERS_FMT:format(table.concat(others, ", "))) end
        end
        local ctx = ns.Engine.BuildContext()
        ns.Sources.DoableQuests(ctx) -- fills the XP-per-minute figures
        for _, line in ipairs(ns.Sources.Explain(ctx, id, ns.Engine.state.steps)) do
            Util.Print("why: " .. line)
        end
    end,
    best = function() ns.GuideFrame.BestStep() end,
    players = function() ns.PlayerFinder.Open() end,
    arrow = function()
        for _, line in ipairs(ns.Navigator.RouteReport()) do Util.Print("arrow: " .. line) end
    end,
    who = function() ns.PlayerFinder.Open() end,
    lost = function() ns.GuideFrame.BestStep() end,
    unskip = function()
        ns.Engine.UnskipAll()
        Util.Print(L.GUIDE_UNSKIPPED)
    end,
    waypoints = function(arg)
        local setting = arg and arg:lower()
        local valid = false
        for _, p in ipairs(ns.Waypoints.PROVIDERS) do
            if p == setting then valid = true end
        end
        if not valid then
            Util.Print(L.WAYPOINTS_UNKNOWN)
            return
        end
        ns.Settings.account.guide.waypoints = setting
        ns.Waypoints.Clear()
        ns.Engine.Replan()
        Util.Print(L.WAYPOINTS_SET_FMT:format(setting, ns.Waypoints.Resolve(setting)))
    end,
    route = function(arg)
        local guide = findGuide(arg)
        if not guide then
            Util.Print(L.ROUTE_UNKNOWN:format(routeIds()))
            return
        end
        ns.MainFrame.SetRoute(guide.id)
        Util.Print(L.ROUTE_SET_FMT:format(guide.name))
    end,
}

--- Parse and run a slash command line. Exposed for tests.
function Commands.Handle(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local command, rest = msg:match("^(%S*)%s*(.-)$")
    command = (command or ""):lower()

    local handler = subcommands[command]
    if handler then
        handler(rest ~= "" and rest or nil)
    else
        printHelp()
    end
end

function Commands.Register()
    SLASH_QUESTWALKER1 = "/qw"
    SLASH_QUESTWALKER2 = "/questwalker"
    SlashCmdList.QUESTWALKER = Commands.Handle
end

-- Called by the minimap Addon Compartment (declared in the .toc).
-- Must be a global because the TOC references it by name.
function Questwalker_OnAddonCompartmentClick()
    ns.MainFrame.Toggle()
end

