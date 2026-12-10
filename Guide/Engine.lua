--[[
    Questwalker - Guide/Engine.lua

    Keeps the step list current. It replans when something relevant
    happens (a quest is accepted, progressed, turned in or abandoned, you
    level, change zone, visit a trainer or bind your hearthstone) and when
    you have walked far enough that a different step may now be closer.

    The current step is "sticky": once shown it stays first until it is
    finished or skipped, even if you walk past something else, so the
    arrow doesn't flick between targets.
]]

local _, ns = ...

local Engine = {}
ns.Engine = Engine

local REPLAN_DELAY = 0.3          -- seconds; coalesces bursts of quest events
local TICK_INTERVAL = 3           -- seconds between position checks
local REPLAN_DISTANCE = 150       -- yards walked before re-ordering steps
local ON_THE_WAY_DEFAULT = 80     -- yards out of your way for a pick-up or hand-in

Engine.state = {
    steps = {},
    currentKey = nil,
    origin = nil,       -- world position the plan was made from
    dataStatus = "unknown",
}

local turnedInThisSession = {}
local replanPending = false
local ticker

-- Which quests you can pick up only changes when quests are accepted,
-- turned in or abandoned, or you level or change zone - not on every
-- QUEST_LOG_UPDATE (which fires for each kill and loot). Cache it.
local doableCache = nil
local questieStarted = nil -- was Questie ready when the last plan was made?
local function invalidateDoable() doableCache = nil end

---------------------------------------------------------------------------
-- Settings shortcuts
---------------------------------------------------------------------------

local function guideSettings() return ns.Settings.account.guide end
local function charGuide() return ns.Settings.char.guide end

local function isCompleted(questID)
    return turnedInThisSession[questID] or ns.GameApi.IsQuestCompleted(questID)
end

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

local function currentOrigin()
    local pos = ns.GameApi.GetPlayerPosition()
    if not pos then return nil, nil end
    return ns.GameApi.GetWorldPosition(pos.mapID, pos.x, pos.y), pos.mapID
end

--- Maps where the guide may suggest new quests: your guide's zones for
--- your level (where you stand only if it names none).
local function allowedMaps(plan, playerMapID)
    return ns.Sources.AllowedMaps(plan, playerMapID)
end

--- The guide this character is following.
function Engine.CurrentGuide()
    local profile = ns.Character.Detect()
    return ns.Library.Get(ns.Advisor.ResolveRouteId(profile, ns.Settings.char.routeId))
end

--- Everything a planning pass (or the guide browser) needs to know about
--- the character right now.
function Engine.BuildContext()
    local profile = ns.Character.Detect()
    local route = ns.Advisor.BuildPlan(profile, ns.Settings.char.routeId)
    local origin, mapID = currentOrigin()
    local char = charGuide()
    return {
        profile = profile,
        level = profile.level,
        route = route,
        guide = route.route,
        rules = route.route.rules,
        log = ns.GameApi.GetQuestLog(),
        isCompleted = isCompleted,
        origin = origin,
        playerMapID = mapID,
        allowedMaps = allowedMaps(route, mapID),
        skipped = char.skipped,
        notOffered = char.notOffered,
        includeGroupQuests = guideSettings().groupQuests ~= false,
        char = char,
        focusQuest = char.focus,
        -- Last planning pass's available quests (the Steps list uses them
        -- to tell where guide steps come up). Replan refreshes them.
        doable = doableCache and doableCache.list,
        doableFromList = doableCache and doableCache.fromList,
        needsFirst = doableCache and doableCache.needsFirst or {},
        quickLow = doableCache and doableCache.quickLow or {},
    }
end

--- Recompute the step list now.
function Engine.Replan()
    replanPending = false
    if not guideSettings().enabled then return end

    questieStarted = ns.QuestieData.QuestieStarted()
    local ctx = Engine.BuildContext()
    local origin = ctx.origin
    local char = charGuide()

    -- A quest chosen in the Steps list stays the focus until it's handed in.
    if char.focus and isCompleted(char.focus) then
        char.focus = nil
        ctx.focusQuest = nil
    end

    local questsChanged = false
    if not doableCache and ns.QuestieData.IsReady() then
        local list, fromList = ns.Sources.DoableQuests(ctx)
        doableCache = { list = list, fromList = fromList, rates = ctx.rates, rateMedian = ctx.rateMedian,
            needsFirst = ctx.needsFirst, quickLow = ctx.quickLow }
        questsChanged = true
    end
    ctx.doable = doableCache and doableCache.list
    ctx.rates = doableCache and doableCache.rates
    ctx.rateMedian = doableCache and doableCache.rateMedian
    ctx.doableFromList = doableCache and doableCache.fromList
    ctx.needsFirst = doableCache and doableCache.needsFirst or {}
    ctx.quickLow = doableCache and doableCache.quickLow or {}

    -- So is a step chosen there, until it's ticked off.
    if char.focusStep and char.done[char.focusStep] then char.focusStep = nil end

    ctx.timing = Engine.Timing(ctx)
    local candidates = ns.Sources.Collect(ctx)
    local state = Engine.state
    local merged = ns.Planner.GroupObjectives(ns.Planner.Merge(candidates), nil, origin)
    local pinned = state.currentKey
    -- Keep following the same quests when a group grows or shrinks (its
    -- key changes as quests join or finish).
    local previous = state.steps[1]
    local pinnedFound = false
    for _, step in ipairs(merged) do if step.key == pinned then pinnedFound = true end end
    if pinned and not pinnedFound and previous and previous.kind == "COMPLETE" then
        local wanted = {}
        for _, id in ipairs(previous.questIDs or {}) do wanted[id] = true end
        for _, step in ipairs(merged) do
            if step.kind == "COMPLETE" and not pinnedFound then
                for _, id in ipairs(step.questIDs or {}) do
                    if wanted[id] then pinned, pinnedFound = step.key, true; break end
                end
            end
        end
    end
    for _, step in ipairs(merged) do
        if char.focusStep and step.key == char.focusStep then pinned = step.key end
    end
    if ctx.focusQuest then
        for _, step in ipairs(merged) do
            for _, id in ipairs(step.questIDs or {}) do
                if id == ctx.focusQuest then pinned = step.key end
            end
        end
    end
    -- "Pass by" pick-ups are only for doing on the way, not trips of their own.
    local route = {}
    for _, step in ipairs(merged) do
        if not step.passBy or step.key == pinned then route[#route + 1] = step end
    end
    if ctx.timing then
        Engine.TimeSteps(ctx, route)
        Engine.TimeJourneys(origin, route, ctx.timing)
    end
    state.steps = ns.Planner.Order(origin, route, pinned, guideSettings().maxSteps, ctx.timing,
        ctx.playerMapID)
    -- Quest givers and hand-ins you pass on the way are done as you go
    -- (not when you've picked the step yourself).
    local chosen = (char.focusStep and pinned == char.focusStep) or ctx.focusQuest
    if not chosen then
        state.steps = ns.Planner.AddOnTheWay(origin, state.steps, merged,
            ctx.rules and ctx.rules.onTheWay or ON_THE_WAY_DEFAULT, guideSettings().maxSteps)
    end
    state.origin = origin
    state.timing = ctx.timing
    state.log = ctx.log
    state.onHold = ctx.onHold or {}
    state.tooLow = ctx.tooLow or {}
    state.groupHidden = ctx.groupHidden or {}
    state.dungeons = ctx.route and ctx.route.dungeons or {}
    state.dataStatus = ns.QuestieData.Status()

    local first = state.steps[1]
    -- Already standing on a "go to" spot: tick it off (which plans again).
    if Engine.Arrived(first, origin) and Engine.MarkDone(first.key) then return end
    Engine.AnnotateZoneChange(ctx, first)
    Engine.AnnotateDangers(ctx, state.steps)
    -- A stop on the way keeps the step you're heading for as the current one.
    state.currentKey = first and (first.onTheWayTo or first.key) or nil
    ns.Waypoints.Set(state.steps, guideSettings().waypoints)

    if ns.GuideFrame then ns.GuideFrame.Update(state) end
    if ns.TargetButton then ns.TargetButton.Update(state, origin) end
    if ns.MapPins then ns.MapPins.Update(state.steps) end
    if ns.Compass then ns.Compass.Update(state.steps) end
    -- Quest statuses in the Zones and Steps tabs only change with quest state.
    if questsChanged and ns.MainFrame then
        ns.MainFrame.RefreshIf("zones")
        ns.MainFrame.RefreshIf("steps")
    end
end

--- Ordering by time (the guide's `timeOrder` rule): your travel speed and
--- the typical XP per second on offer, or nil when it's off or there are
--- no quest rates to compare against.
function Engine.Timing(ctx)
    local rules = ctx.rules or {}
    if (rules.timeOrder or 0) ~= 1 or not ctx.rateMedian or ctx.rateMedian <= 0 then return nil end
    local travel = ns.Character.TravelSpeed(ctx.profile)
    return { speed = ns.Travel.RUN_SPEED * travel.multiplier, multiplier = travel.multiplier,
             source = travel.source, xpPerSecond = ctx.rateMedian / 60,
             -- Quest trips (giver -> objective -> hand-in) by flight or boat
             -- where quicker; no Hearthstone, as it may not be ready then.
             questJourney = ns.Navigator and ns.Navigator.JourneyTimer(false) }
end

local TIMED_KINDS = { ACCEPT = true, COMPLETE = true, TURNIN = true }

--- How much of a quest's objectives you've done (0..1).
local function doneFraction(questID)
    local objectives = ns.GameApi.GetObjectives(questID)
    if #objectives == 0 then return 0 end
    local done = 0
    for _, o in ipairs(objectives) do if o.finished then done = done + 1 end end
    return done / #objectives
end

--- Give each quest step its XP and the seconds left to finish its quests,
--- for Planner.Cost. Steps whose XP or time isn't known keep neither.
function Engine.TimeSteps(ctx, steps)
    local level, faction = ctx.profile.level, ctx.profile.faction
    local speed = ctx.timing.multiplier
    for _, step in ipairs(steps) do
        step.xp, step.secondsLeft = nil, nil
        if TIMED_KINDS[step.kind] and step.questIDs and #step.questIDs > 0 then
            local xp, left = 0, 0
            for _, id in ipairs(step.questIDs) do
                local x = ns.QuestValue.XP(id, level)
                local s = ns.QuestValue.SecondsLeft(id, step.kind, faction, speed,
                    step.kind == "COMPLETE" and doneFraction(id) or 0, ctx.timing.questJourney)
                if not (x and s) then xp = nil; break end
                xp, left = xp + x, left + s
            end
            if xp then step.xp, step.secondsLeft = xp, left end
        end
    end
end

--- Seconds to get to each step from where you are, the way the arrow
--- would take you (flights, boats, Hearthstone), for Planner.Cost.
function Engine.TimeJourneys(origin, steps, timing)
    local journey = timing.journey or (ns.Navigator and ns.Navigator.JourneyTimer(true))
    -- Your map position, so the plan knows if you're on an island.
    local pos = ns.GameApi.GetPlayerPosition()
    local from = pos and pos.mapID and pos or origin
    for _, step in ipairs(steps) do
        step.journeySeconds = nil
        local t = step.target
        if journey and from and t and t.mapID and t.world then
            step.journeySeconds = journey(from, t)
        end
    end
end

--- Ask for a replan soon; many events arrive in bursts.
function Engine.RequestReplan()
    if replanPending then return end
    replanPending = true
    C_Timer.After(REPLAN_DELAY, Engine.Replan)
end

--- You've out-levelled the zone you're in: the guide's zones for your
--- level don't include it, and the next step is in one of them. Returns
--- { from = zone name, to = zone name } or nil.
function Engine.ZoneChange(ctx, step)
    local target = step and step.target
    local here = ctx.playerMapID
    if not target or not target.mapID or not here or target.mapID == here then return nil end
    local bandMaps = {}
    for _, zone in ipairs(ctx.route.current and ctx.route.current.zones or {}) do
        local mapID = ns.ZoneMap.MapIdByName(zone)
        if mapID then bandMaps[mapID] = zone end
    end
    if bandMaps[here] or not bandMaps[target.mapID] then return nil end
    return { from = ns.GameApi.GetMapName(here) or "?", to = bandMaps[target.mapID] }
end

--- Tell the player on the step (and once in chat) when it takes them to a
--- new zone because they've out-levelled this one.
function Engine.AnnotateZoneChange(ctx, step)
    local change = Engine.ZoneChange(ctx, step)
    if not change then return end
    local line = ns.L.ZONE_CHANGE_FMT:format(change.from, change.to)
    step.lines = step.lines or {}
    if step.lines[1] ~= line then table.insert(step.lines, 1, line) end
    step.zoneChange = change
    local char = charGuide()
    if char.zoneHint ~= change.to then
        char.zoneHint = change.to
        ns.Util.Print(ns.L.ZONE_CHANGE_CHAT_FMT:format(change.from, change.to, step.title))
    end
end

--- Warn when a step's zone starts this many levels or more above you.
Engine.DANGER_GAP = 3

local dangerSaid = {} -- zone name -> true once said in chat this session

--- Level range of the zone a map is in: the map's own, or that of the
--- zone it sits inside (a cave, a sub-zone). Returns name, range or nil.
local function zoneRange(mapID)
    for _ = 1, 3 do
        if not mapID then return nil end
        local name = ns.GameApi.GetMapName(mapID)
        local range = name and ns.Data.Zones[name]
        if range then return name, range end
        mapID = ns.GameApi.GetParentMapID(mapID)
    end
    return nil
end

--- The zone a step leads into, when it starts well above your level.
--- Returns { zone = name, min = n, max = n } or nil (also for zones with
--- no known range).
function Engine.ZoneAboveLevel(ctx, step)
    local target = step and step.target
    local level = ctx and ctx.profile and ctx.profile.level
    if not target or not target.mapID or not level then return nil end
    local name, range = zoneRange(target.mapID)
    if not range or range.min < level + Engine.DANGER_GAP then return nil end
    return { zone = name, min = range.min, max = range.max }
end

--- Put the warning line on every step that leads somewhere dangerous for
--- your level, and say it once per zone per session in chat for the step
--- you're heading for (past any stops on the way).
function Engine.AnnotateDangers(ctx, steps)
    local first = steps and steps[1]
    local headingFor = first and (first.onTheWayTo or first.key)
    for _, step in ipairs(steps or {}) do
        local danger = Engine.ZoneAboveLevel(ctx, step)
        if danger then
            local level = ctx.profile.level
            local line = ns.L.DANGER_FMT:format(danger.zone, danger.min, danger.max, level)
            step.lines = step.lines or {}
            local present = false
            for _, l in ipairs(step.lines) do if l == line then present = true end end
            if not present then table.insert(step.lines, 1, line) end
            step.danger = danger
            if step.key == headingFor and not dangerSaid[danger.zone] then
                dangerSaid[danger.zone] = true
                ns.Util.Print(ns.L.DANGER_CHAT_FMT:format(danger.zone, danger.min, danger.max, level, step.title or "?"))
            end
        end
    end
end

--- Forget which zones have been warned about (tests).
function Engine.ResetDangerSaid() dangerSaid = {} end

--- Has the player arrived at a "go to" step's spot?
function Engine.Arrived(step, origin)
    local to = step and step.arriveRadius and step.target and step.target.world
    if not to or not origin or origin.continent ~= to.continent then return false end
    return ns.Util.Distance(origin, to) <= step.arriveRadius
end

--- When Questie finishes starting up, its availability and zone data
--- become usable: drop everything worked out without it and plan again.
--- (questieStarted is recorded by each Replan.)
local function checkQuestieStarted()
    local started = ns.QuestieData.QuestieStarted()
    if started and questieStarted == false then
        questieStarted = true
        ns.ZoneMap.Reset()
        ns.QuestieData.ResetSpawns()
        ns.StepList.ResetCache()
        invalidateDoable()
        Engine.state.currentKey = nil
        Engine.Replan()
        return true
    end
    questieStarted = started
    return false
end
Engine._checkQuestieStarted = checkQuestieStarted

local function onTick()
    if not guideSettings().enabled then return end
    if checkQuestieStarted() then return end
    local origin = currentOrigin()
    local current = Engine.state.steps[1]
    if Engine.Arrived(current, origin) then
        Engine.MarkDone(current.key)
        return
    end
    local last = Engine.state.origin
    if origin and (not last or origin.continent ~= last.continent
        or ns.Util.Distance(origin, last) > REPLAN_DISTANCE) then
        Engine.RequestReplan()
    else
        if ns.GuideFrame then ns.GuideFrame.UpdateDistance(origin) end
        -- The nearest objective creature changes as you walk.
        if ns.TargetButton then ns.TargetButton.Update(Engine.state, origin) end
    end
end

---------------------------------------------------------------------------
-- Completing and skipping steps
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- History: every skip and every hand-ticked step is recorded, so Back
-- can undo them one at a time (newest first). Saved per character.
---------------------------------------------------------------------------

local MAX_HISTORY = 50

local function history()
    local char = charGuide()
    char.history = char.history or {}
    return char.history
end

--- Record a step as dealt with (a guide note ticked off, training done,
--- an inn or profession trainer passed) and note what changed in `entry`
--- so Back can undo it.
local function markSuggestion(step, entry)
    local char = charGuide()
    if step.suggestionID and not char.done[step.suggestionID] then
        char.done[step.suggestionID] = true
        entry.suggestionID = step.suggestionID
    end
    if step.trainingLevel and (char.trainedLevel or 0) < step.trainingLevel then
        entry.trainedLevelBefore = char.trainedLevel or 0
        char.trainedLevel = step.trainingLevel
    end
    if step.serviceKey and not char.skippedSteps[step.serviceKey] then
        char.skippedSteps[step.serviceKey] = true
        entry.serviceKey = step.serviceKey
    end
end

local function record(entry)
    local list = history()
    list[#list + 1] = entry
    while #list > MAX_HISTORY do table.remove(list, 1) end
end

--- Tick off the guide's reached list steps of one kind ("TRAIN" when you
--- open your class trainer, "HEARTH" when you set your hearthstone).
function Engine.CompleteListSteps(kind)
    local char = charGuide()
    for _, step in ipairs(Engine.state.steps) do
        if step.listKind == kind and not char.done[step.key] then
            local entry = { action = "done", key = step.key, title = step.title, questIDs = {} }
            markSuggestion(step, entry)
            record(entry)
        end
    end
end

--- Skip one of the guide's list steps (Steps list). Back can undo it.
function Engine.SkipListStep(key, title)
    local char = charGuide()
    if char.done[key] then return false end
    char.done[key] = true
    record({ action = "skip", key = key, title = title or key, questIDs = {}, suggestionID = key })
    if char.focusStep == key then char.focusStep = nil end
    Engine.Replan()
    return true
end

--- Make one of the guide's list steps the current step (Steps list).
function Engine.FocusStep(key)
    local char = charGuide()
    char.done[key] = nil
    char.focusStep = key
    char.focus = nil
    Engine.state.currentKey = nil
    Engine.Replan()
    return true
end

--- Mark a step as done by hand (a guide's note/buy steps, which the game
--- can't detect).
function Engine.MarkDone(key)
    for _, step in ipairs(Engine.state.steps) do
        if step.key == key then
            local entry = { action = "done", key = step.key, title = step.title, questIDs = {} }
            markSuggestion(step, entry)
            record(entry)
            Engine.Replan()
            return true
        end
    end
    return false
end

--- Skip the current step. Quests it covers stay hidden until Back (or
--- "Bring back skipped quests").
function Engine.SkipCurrent()
    local step = Engine.state.steps[1]
    if not step then return nil end
    local char = charGuide()
    local entry = { action = "skip", key = step.key, title = step.title, questIDs = {} }
    for _, questID in ipairs(step.questIDs or {}) do
        if not char.skipped[questID] then
            char.skipped[questID] = true
            entry.questIDs[#entry.questIDs + 1] = questID
        end
    end
    markSuggestion(step, entry)
    record(entry)
    for _, questID in ipairs(step.questIDs or {}) do
        if char.focus == questID then char.focus = nil end
    end
    invalidateDoable()
    Engine.state.currentKey = nil
    Engine.Replan()
    return step
end

--- "I'm lost": forget the step you chose in the Steps list and the step
--- the guide was holding on to, and pick the best one from where you're
--- standing right now. Skipped quests stay skipped.
-- @return the new current step, or nil
function Engine.BestStep()
    charGuide().focus = nil
    charGuide().focusStep = nil
    invalidateDoable()
    Engine.state.currentKey = nil
    Engine.state.origin = nil -- force a fresh position and a full re-sort
    Engine.Replan()
    return Engine.state.steps[1]
end

---------------------------------------------------------------------------
-- Working with one quest (the Steps list)
---------------------------------------------------------------------------

--- Make the step guide take you through one quest next: pick it up, do
--- it, hand it in. A skipped quest is unskipped.
-- @return true, or false and a reason ("done" | "level" | "locked"), level
function Engine.FocusQuest(questID)
    local ctx = Engine.BuildContext()
    local info = ns.QuestieData.Describe(questID)
    local status = ns.Catalog.QuestStatus({ id = questID, requiredLevel = info.requiredLevel }, ctx)
    if status == "done" or status == "level" or status == "locked" then
        return false, status, info.requiredLevel
    end
    local char = charGuide()
    char.skipped[questID] = nil
    char.notOffered[questID] = nil
    if char.notOfferedTimes then char.notOfferedTimes[questID] = nil end
    char.focus = questID
    char.focusStep = nil
    invalidateDoable()
    Engine.state.currentKey = nil
    Engine.Replan()
    return true
end

--- The quest chosen in the Steps list, if any.
function Engine.FocusedQuest()
    return charGuide().focus
end

--- Skip one quest (from the Steps list). Back can undo it.
function Engine.SkipQuest(questID, title)
    local char = charGuide()
    if char.skipped[questID] then return false end
    char.skipped[questID] = true
    record({ action = "skip", key = "accept:" .. questID, title = title or ("Quest " .. questID),
             questIDs = { questID } })
    if char.focus == questID then char.focus = nil end
    invalidateDoable()
    Engine.Replan()
    return true
end

--- Bring one skipped quest back (from the Steps list).
function Engine.UnskipQuest(questID)
    local char = charGuide()
    if not char.skipped[questID] then return false end
    char.skipped[questID] = nil
    invalidateDoable()
    Engine.Replan()
    return true
end

--- The step Back would bring back, or nil.
function Engine.LastSkipped()
    local list = history()
    return list[#list]
end

--- Undo the most recent skip or hand-ticked step, and make that step
--- the current one again. Can be pressed repeatedly.
-- @return the history entry that was undone, or nil
function Engine.Back()
    local list = history()
    local entry = table.remove(list)
    if not entry then return nil end
    local char = charGuide()
    for _, questID in ipairs(entry.questIDs or {}) do
        char.skipped[questID] = nil
    end
    if entry.suggestionID then char.done[entry.suggestionID] = nil end
    if entry.trainedLevelBefore then char.trainedLevel = entry.trainedLevelBefore end
    if entry.serviceKey then char.skippedSteps[entry.serviceKey] = nil end
    invalidateDoable()
    -- Pin it so it comes back as the current step (if it still applies).
    Engine.state.currentKey = entry.key
    Engine.Replan()
    return entry
end

--- Would the current mode pick this quest up? (for auto-accept)
--- Is the guide taking you to pick this quest up (an accept step)?
function Engine.IsPlannedAccept(questID)
    for _, step in ipairs(Engine.state.steps or {}) do
        if step.kind == "ACCEPT" then
            for _, id in ipairs(step.questIDs or {}) do
                if id == questID then return true end
            end
        end
    end
    return false
end

--- Is this quest anywhere on your guide's list? For auto accept: a quest
--- the guide is taking you to now, one it will send you to later (its
--- available quests), or a quick low-level one it picks up on the way.
--- Class quests, and quests QuestieDB doesn't know, always count.
function Engine.WantsQuest(questID)
    if Engine.IsPlannedAccept(questID) then return true end
    local ctx = Engine.BuildContext()
    if not doableCache then return ns.Sources.WantsQuest(ctx, questID) end -- not planned yet
    for _, id in ipairs(doableCache.quickLow or {}) do
        if id == questID then return true end
    end
    local onList = false
    for _, id in ipairs(doableCache.list or {}) do
        if id == questID then onList = true; break end
    end
    return ns.Sources.WantsQuest(ctx, questID, onList)
end

--- The guide changed: different zones and rules, so rebuild everything.
function Engine.OnModeChanged()
    Engine.state.currentKey = nil
    invalidateDoable()
    Engine.RequestReplan()
end

--- The guide being followed was edited: same guide, new zones/rules.
function Engine.OnGuideEdited()
    Engine.state.currentKey = nil
    invalidateDoable()
    Engine.RequestReplan()
end

--- Quests in your log that aren't part of your guide. A quest is part of
--- it when it's on the guide's quest list or in one of the guide's zones
--- for your level or the next band - and not too far below your level. Kept anyway: quests ready to hand
--- in, class quests, and quests whose zone QuestieDB doesn't know.
-- @return list of { id, title }, sorted by title
function Engine.UnrelatedQuests()
    local ctx = Engine.BuildContext()
    local data = ns.QuestieData
    local listed = ctx.guide.questRank or {}
    local guideMaps = {}
    for _, entry in ipairs({ ctx.route.current, ctx.route.next }) do
        for _, zone in ipairs(entry and entry.zones or {}) do
            local mapID = ns.ZoneMap.MapIdByName(zone)
            if mapID then guideMaps[mapID] = true end
        end
    end
    local out = {}
    for id, quest in pairs(ctx.log) do
        local known = data.IsReady() and data.Describe(id).level > 0
        local mapID = known and data.QuestMapID(id)
        local tooLow = not quest.complete and data.TooLow(id, ctx.profile.level, ctx.rules)
        local related = not known or not mapID or quest.complete or listed[id]
            or data.IsClassQuest(id) or (guideMaps[mapID] and not tooLow)
        if not related then
            out[#out + 1] = { id = id, title = quest.title }
        end
    end
    table.sort(out, function(a, b) return a.title < b.title end)
    return out
end

--- Abandon every unrelated quest. @return how many were abandoned
function Engine.AbandonUnrelated()
    local n = 0
    for _, q in ipairs(Engine.UnrelatedQuests()) do
        if ns.GameApi.AbandonQuest(q.id) then n = n + 1 end
    end
    invalidateDoable()
    Engine.RequestReplan()
    return n
end

--- After a level up, bring back quests that weren't offered, in case they
--- needed the level. Each time a quest isn't offered, it waits a level
--- longer before it's tried again (one level, then two); after
--- Engine.NOT_OFFERED_TRIES times it stays off until you bring it back on
--- the Steps screen, so you aren't sent to a giver with nothing to give
--- every level.
Engine.NOT_OFFERED_TRIES = 3
function Engine.RecheckNotOffered(level)
    local char = charGuide()
    level = tonumber(level) or ns.Character.Detect().level
    local times = char.notOfferedTimes or {}
    for id, noted in pairs(char.notOffered) do
        local tries = times[id] or 1
        if tries < Engine.NOT_OFFERED_TRIES and level >= (tonumber(noted) or 0) + tries then
            char.notOffered[id] = nil
        end
    end
end

function Engine.UnskipAll()
    local char = charGuide()
    char.skipped = {}
    char.skippedSteps = {}
    char.notOffered = {}
    char.notOfferedTimes = {}
    -- Skips are all undone; keep only hand-ticked steps in the history.
    local kept = {}
    for _, e in ipairs(history()) do
        if e.action == "done" then
            e.questIDs = {}
            kept[#kept + 1] = e
        end
    end
    char.history = kept
    invalidateDoable()
    Engine.Replan()
end

---------------------------------------------------------------------------
-- Game events
---------------------------------------------------------------------------

--- Visiting your class trainer counts as training for your level.
--- Profession trainers and hearthstone binding change game state the
--- service steps read directly, so a replan is enough for those.
local function onTrainerShow()
    if not ns.GameApi.IsTradeskillTrainer() then
        local char = charGuide()
        char.trainedLevel = math.max(char.trainedLevel or 0, ns.Character.Detect().level)
        Engine.CompleteListSteps("TRAIN")
    end
    Engine.RequestReplan()
end

local function onHearthBound()
    Engine.CompleteListSteps("HEARTH")
    Engine.RequestReplan()
end

local function buildIndex()
    local profile = ns.Character.Detect()
    ns.QuestieData.BuildIndex(profile, function(fn) C_Timer.After(0, fn) end, function()
        invalidateDoable()
        Engine.RequestReplan()
    end)
end

--- A guide setting changed that affects which quests count: plan afresh.
function Engine.OnRulesChanged()
    invalidateDoable()
    Engine.state.currentKey = nil
    Engine.Replan()
end

--- Is a quest too hard for you yet (quest or creature level)? For auto accept.
function Engine.TooHard(questID)
    if not ns.QuestieData.IsReady() then return false end
    local ctx = Engine.BuildContext()
    return (ns.QuestieData.TooHard(questID, ctx.profile.level, ctx.rules))
end

--- You're talking to an NPC: if the guide sent you here for quests it
--- doesn't offer (they need an item, reputation or something QuestieDB
--- doesn't know about), note them so the guide moves on. They're checked
--- again after you level up.
-- @param npcID     the NPC's creature ID
-- @param offered   { [questID] = true } for every quest it lists
-- @return list of quest IDs that weren't offered
function Engine.NoteOffered(npcID, offered)
    if not npcID then return {} end
    local char = charGuide()
    local log = Engine.state.log or {}
    local actor = "npc:" .. npcID
    local missing, names, needs = {}, {}, {}
    for _, step in ipairs(Engine.state.steps) do
        if step.actor == actor and step.kind == "ACCEPT" then
            for _, id in ipairs(step.questIDs or {}) do
                if not log[id] and not offered[id] and not char.notOffered[id]
                    and not ns.GameApi.IsQuestCompleted(id) then
                    missing[#missing + 1] = id
                    names[#names + 1] = ns.QuestieData.GetQuestName(id) or ("quest " .. id)
                    for _, need in ipairs(ns.QuestieData.Requirements(id, { log = log })) do
                        needs[#needs + 1] = need
                    end
                end
            end
        end
    end
    if #missing == 0 then return missing end
    local level = ns.Character.Detect().level
    char.notOfferedTimes = char.notOfferedTimes or {}
    local givenUp = {}
    for i, id in ipairs(missing) do
        char.notOffered[id] = level
        char.notOfferedTimes[id] = (char.notOfferedTimes[id] or 0) + 1
        if char.notOfferedTimes[id] >= Engine.NOT_OFFERED_TRIES then givenUp[#givenUp + 1] = names[i] end
    end
    if #givenUp > 0 then
        ns.Util.Print(ns.L.NOT_OFFERED_GIVE_UP_FMT:format(table.concat(givenUp, ", ")))
    elseif #needs > 0 then
        ns.Util.Print(ns.L.NOT_OFFERED_NEEDS_FMT:format(table.concat(names, ", "), table.concat(needs, "; ")))
    else
        ns.Util.Print(ns.L.NOT_OFFERED_FMT:format(table.concat(names, ", ")))
    end
    invalidateDoable()
    Engine.state.currentKey = nil
    Engine.RequestReplan()
    return missing
end

-- Standing at a quest giver who has nothing to say opens no window at all,
-- so the guide can't see the quest isn't there. If you're next to the
-- step's quest giver, with them targeted, and nothing opens for a while,
-- the quests are treated as not offered yet.
local SILENT_RANGE = 8      -- yards
local SILENT_SECONDS = 8
local silent = { npc = nil, seconds = 0 }

--- Called about once a second (and from tests).
function Engine.CheckSilentGiver(dt)
    -- No quest givers to wait on in dungeons, and the game hides targets there.
    if ns.GameApi.InInstance() then
        silent.npc, silent.seconds = nil, 0
        return
    end
    local step = Engine.state.steps and Engine.state.steps[1]
    local npc = ns.GameApi.GetNpcID("target")
    local here = ns.GameApi.GetPlayerPosition()
    local world = here and ns.GameApi.GetWorldPosition(here.mapID, here.x, here.y)
    local at = step and step.kind == "ACCEPT" and step.actor == ("npc:" .. tostring(npc))
        and step.target and step.target.world and world
        and ns.Util.Distance(world, step.target.world) <= SILENT_RANGE
    if not at then
        silent.npc, silent.seconds = nil, 0
        return
    end
    if silent.npc ~= npc then silent.npc, silent.seconds = npc, 0 end
    silent.seconds = silent.seconds + (dt or 1)
    if silent.seconds >= SILENT_SECONDS then
        silent.npc, silent.seconds = nil, 0
        Engine.NoteOffered(npc, {})
    end
end

--- A window opened with the NPC: they're talking, so start again.
local function heard()
    silent.npc, silent.seconds = nil, 0
end

local function onQuestList(kind)
    return function()
        heard()
        local activeList, availableList = ns.AutoQuest.ReadOffers(kind)
        local offered = {}
        for _, q in ipairs(activeList) do if q.questID then offered[q.questID] = true end end
        for _, q in ipairs(availableList) do if q.questID then offered[q.questID] = true end end
        Engine.NoteOffered(ns.GameApi.GetDialogNpcID(), offered)
    end
end

function Engine.Start()
    -- What an NPC really offers (its full list; a lone quest's text isn't
    -- enough to tell, as more may follow).
    ns:RegisterEvent("GOSSIP_SHOW", onQuestList("gossip"))
    ns:RegisterEvent("QUEST_GREETING", onQuestList("greeting"))
    ns:RegisterEvent("QUEST_DETAIL", heard)
    ns:RegisterEvent("MERCHANT_SHOW", heard)
    -- Quest givers who say nothing at all.
    local silentWatch = CreateFrame("Frame")
    local elapsed = 0
    local check = ns.Util.Protect("silent quest giver check", Engine.CheckSilentGiver)
    silentWatch:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed < 1 then return end
        local spent = elapsed
        elapsed = 0 -- reset first, so a failure can't repeat every frame
        check(spent)
    end)
    -- A new level can make those quests available.
    ns:RegisterEvent("PLAYER_LEVEL_UP", function(_, level) Engine.RecheckNotOffered(level) end)
    ns:RegisterEvent("QUEST_TURNED_IN", function(_, questID)
        if ns.Util.SafeNumber(questID) then turnedInThisSession[questID] = true end
        invalidateDoable()
        Engine.RequestReplan()
    end)
    -- Picking up a quest you skipped means you want it after all: show it
    -- again. Classic clients send (log index, quest ID), newer ones the ID.
    ns:RegisterEvent("QUEST_ACCEPTED", function(_, a, b)
        local questID = ns.Util.SafeNumber(b) or ns.Util.SafeNumber(a)
        local char = charGuide()
        if questID and char.skipped[questID] then char.skipped[questID] = nil end
    end)
    -- Events that change which quests are available.
    for _, event in ipairs({
        "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP",
        "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
    }) do
        ns:RegisterEvent(event, function()
            invalidateDoable()
            Engine.RequestReplan()
        end)
    end
    -- Objective progress: only the log steps change.
    ns:RegisterEvent("QUEST_LOG_UPDATE", Engine.RequestReplan)
    ns:RegisterEvent("TRAINER_SHOW", onTrainerShow)
    -- Waypoint addons refuse new routes in combat; try again after it.
    ns:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if ns.TargetButton then ns.TargetButton.OnCombatEnded() end
        Engine.RequestReplan()
    end)
    ns:RegisterEvent("HEARTHSTONE_BOUND", onHearthBound)
    ns:RegisterEvent("SKILL_LINES_CHANGED", Engine.RequestReplan)
    -- The Grind step's kill count follows your XP bar.
    ns:RegisterEvent("PLAYER_XP_UPDATE", function()
        local current = Engine.state.steps[1]
        if current and current.kind == "GRIND" then Engine.RequestReplan() end
    end)

    invalidateDoable()
    buildIndex()
    if not ticker and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(TICK_INTERVAL, ns.Util.Protect("guide", onTick))
    end
    Engine.RequestReplan()
end

--- Turn the guide on or off (clears the waypoint when off).
function Engine.SetEnabled(enabled)
    guideSettings().enabled = enabled and true or false
    if enabled then
        Engine.Replan()
    else
        ns.Waypoints.Clear()
        Engine.state.steps, Engine.state.log = {}, {}
        if ns.GuideFrame then ns.GuideFrame.Update(Engine.state) end
        if ns.TargetButton then ns.TargetButton.Update(Engine.state, nil) end
    end
end

-- Exposed for tests.
Engine._onTick = onTick
Engine._reset = function()
    turnedInThisSession = {}
    doableCache = nil
    replanPending = false
    ticker = nil
    Engine.state = { steps = {}, dataStatus = "unknown" }
end
