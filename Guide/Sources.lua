--[[
    Questwalker - Guide/Sources.lua

    Turns the live game state into candidate steps for the Planner:

      * quests in your log that are ready  -> TURNIN at the quest ender
      * quests in your log still in progress -> COMPLETE at the objectives
      * quests you can pick up nearby       -> ACCEPT at the quest giver
      * suggestions and class training       -> TRAIN / BUY / NOTE / HEARTH

    Locations come from Blizzard's own quest waypoints first, then from
    QuestieDB. Available quests are limited to the zones of your current
    route band plus the zone you're standing in, so the guide keeps you on
    the route you picked in the main window.
]]

local _, ns = ...

local Sources = {}
ns.Sources = Sources

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

--- Give a map point world coordinates (cached per point table).
local function withWorld(point)
    if point and point.world == nil then
        point.world = ns.GameApi.GetWorldPosition(point.mapID, point.x, point.y) or false
    end
    return point
end

local function worldOf(point)
    return point and point.world or nil
end

--- Nearest point among a list of actors; returns actor, point.
local function nearestActor(origin, actors, allowedMaps)
    local bestActor, bestPoint, bestDist
    for _, actor in ipairs(actors) do
        local usable = {}
        for _, p in ipairs(actor.points) do
            if not allowedMaps or allowedMaps[p.mapID] then
                usable[#usable + 1] = withWorld(p)
            end
        end
        local point, dist = ns.Planner.Nearest(origin, usable)
        if point and (not bestDist or dist < bestDist) then
            bestActor, bestPoint, bestDist = actor, point, dist
        end
    end
    return bestActor, bestPoint, bestDist
end

local function target(point, label)
    if not point then return nil end
    return { mapID = point.mapID, x = point.x, y = point.y, world = worldOf(point) or nil, label = label }
end

--- Maps the guide may send you to for new quests: the guide's zones for
--- your level. Where you happen to be doesn't count (a level 2 human in
--- Stormwind is sent back to Northshire, not given Stormwind's quests);
--- only when the guide names no zones at all is your own map used.
function Sources.AllowedMaps(plan, playerMapID)
    local allowed, any = {}, false
    if plan and plan.current then
        for _, zone in ipairs(plan.current.zones) do
            local mapID = ns.ZoneMap.MapIdByName(zone)
            if mapID then
                allowed[mapID] = true
                any = true
            end
        end
    end
    if not any and playerMapID then allowed[playerMapID] = true end
    return allowed
end

---------------------------------------------------------------------------
-- Mode helpers
---------------------------------------------------------------------------

local DEFAULT_MAX_ACCEPT = 15

local function rulesOf(ctx)
    return ctx.rules or {}
end

-- A guide's quest list: the next few available quests, in list order, are
-- treated as this many yards closer (1st, 2nd, 3rd...), so the route
-- follows the list while hand-ins and objectives still fit in by distance.
local LIST_BONUSES = { 1500, 1200, 900 }
-- Class quests (spells, totems, forms, pets) come first: their pick-up,
-- objectives and hand-in are treated as this many yards closer.
local CLASS_BONUS = 5000
local SHARED_BONUS = 900   -- yards: how much a quest sharing enemies with one you're doing is preferred

--- Quests the chosen guide never picks up (its "skip quests" list), or
--- that you skipped in the step guide.
local function isClass(questID)
    return ns.QuestieData.IsReady() and ns.QuestieData.IsClassQuest(questID)
end

--- A quest's name for a step, marked "(Class)" for class quests, so it's
--- clear why the guide goes out of its way for it.
function Sources.QuestLabel(questID, name)
    if isClass(questID) then return name .. " " .. ns.L.CLASS_MARK end
    return name
end

local function isSkipped(ctx, questID)
    if ctx.skipped[questID] then return true end
    if ctx.notOffered and ctx.notOffered[questID] then return true end
    if isClass(questID) then return false end -- class quests are never skipped by a guide
    return ctx.guide ~= nil and ctx.guide.skipSet ~= nil and ctx.guide.skipSet[questID] == true
end

--- Position of a quest in the guide's own quest list, or nil.
local function listRank(ctx, questID)
    return ctx.guide ~= nil and ctx.guide.questRank ~= nil and ctx.guide.questRank[questID] or nil
end

--- maxDetour of 0 (or unset) means "no limit".
local function detourLimit(rules)
    local limit = rules.maxDetour
    if limit and limit > 0 then return limit end
    return nil
end

-- Group (elite) quests are meant to be done above your level with a
-- group: they may be this many more levels above you than solo quests.
Sources.GROUP_LEVELS_EXTRA = 3

--- The guide's rules with the group quests' extra levels.
local function groupRules(ctx)
    if ctx.groupRules then return ctx.groupRules end
    local rules, out = rulesOf(ctx), {}
    for k, v in pairs(rules) do out[k] = v end
    out.levelsAbove = (rules.levelsAbove or 2) + Sources.GROUP_LEVELS_EXTRA
    ctx.groupRules = out
    return out
end

--- The level rules for a quest: the guide's, or with the extra levels for
--- a group quest (when group quests are on).
function Sources.LevelRules(ctx, questID)
    local rules = rulesOf(ctx)
    if ctx.includeGroupQuests == false or not ns.QuestieData.IsReady() then return rules end
    local data = ns.QuestieData
    if data.InLevelWindow(questID, ctx.profile.level, rules) ~= false
        and not data.TooHard(questID, ctx.profile.level, rules) then
        return rules -- no need to ask the (slower) group question
    end
    if data.IsGroupQuest(questID) then return groupRules(ctx) end
    return rules
end

--- Is a quest the right level for you: in the guide's window and not too
--- hard, allowing group quests their extra levels?
local function levelOK(ctx, questID)
    local data, level = ns.QuestieData, ctx.profile.level
    local rules = Sources.LevelRules(ctx, questID)
    return data.InLevelWindow(questID, level, rules) ~= false and not data.TooHard(questID, level, rules)
end

--- Candidate quests for your level, wide enough for group quests' extra levels.
local function levelCandidates(ctx)
    local rules = ctx.includeGroupQuests == false and rulesOf(ctx) or groupRules(ctx)
    return ns.QuestieData.GetCandidates(ctx.profile.level, rules)
end

---------------------------------------------------------------------------
-- Quest log
---------------------------------------------------------------------------

local function turnInStep(ctx, questID, quest)
    local actor, point = nearestActor(ctx.origin,
        ns.QuestieData.GetFinishers(questID, ctx.profile.faction))
    local title = actor and ("Turn in to " .. actor.name) or ("Turn in " .. quest.title)
    local lines = { Sources.QuestLabel(questID, quest.title) }
    if not actor then
        -- No quest data (Questie missing or still loading): the game's own
        -- quest marker usually points at the hand-in for a finished quest.
        point = withWorld(ns.GameApi.GetQuestWaypoint(questID))
        lines = { ns.L.STEP_TURNIN_UNKNOWN }
    end
    return {
        key = "turnin:" .. questID,
        kind = "TURNIN",
        title = title,
        lines = lines,
        questIDs = { questID },
        actor = actor and (actor.kind .. ":" .. actor.id) or nil,
        target = target(point, actor and actor.name),
        bonus = rulesOf(ctx).turninBonus,
    }
end

--- One "Run <dungeon>" step per dungeon, collecting its quests. Blizzard's
--- quest waypoint for a dungeon quest usually leads to the entrance.
local function dungeonStep(ctx, questID, quest, dungeon)
    local point = withWorld(ns.GameApi.GetQuestWaypoint(questID))
    local lines = { Sources.QuestLabel(questID, quest.title) }
    if not point then
        lines[#lines + 1] = "  Entrance: " .. dungeon.zone
    end
    return {
        key = "dungeon:" .. questID,
        kind = "DUNGEON",
        title = "Run " .. dungeon.name,
        lines = lines,
        questIDs = { questID },
        actor = "dungeon:" .. dungeon.name,
        target = target(point, dungeon.name),
        bonus = rulesOf(ctx).turninBonus,
    }
end

-- Escorts come first and keep the arrow still: wandering off fails them.
local ESCORT_BONUS = 2e6

local function starterName(ctx, questID)
    local starters = ns.QuestieData.GetStarters(questID, ctx.profile.faction)
    return starters[1] and starters[1].name
end

--- An escort under way: stay with the NPC until the quest completes.
local function escortStep(ctx, questID, quest)
    local who = starterName(ctx, questID)
    local lines = { Sources.QuestLabel(questID, quest.title) }
    for _, objective in ipairs(ns.GameApi.GetOpenObjectives(questID)) do
        lines[#lines + 1] = "  " .. objective
    end
    lines[#lines + 1] = ns.L.STEP_ESCORT_HINT
    return {
        key = "escort:" .. questID,
        kind = "ESCORT",
        title = who and ns.L.STEP_ESCORT_FMT:format(who) or ns.L.STEP_ESCORT,
        lines = lines,
        questIDs = { questID },
        bonus = ESCORT_BONUS,
        noArrow = true,
    }
end

--- A failed quest (escort died, timer ran out): drop it and take it again.
local function failedStep(ctx, questID, quest)
    local actor, point = nearestActor(ctx.origin, ns.QuestieData.GetStarters(questID, ctx.profile.faction))
    return {
        key = "failed:" .. questID,
        kind = "FAILED",
        title = ns.L.STEP_FAILED_FMT:format(Sources.QuestLabel(questID, quest.title)),
        lines = { actor and ns.L.STEP_FAILED_AGAIN_FMT:format(actor.name) or ns.L.STEP_FAILED_AGAIN },
        questIDs = { questID },
        target = target(point, actor and actor.name),
        bonus = ESCORT_BONUS / 2,
    }
end

local SPOT_VISITED = 12      -- yards: you've been to a spot
local SPOT_SAME = 25         -- yards: two spots this close are one
local FEW_SPAWNS = 8         -- objects with this many spawns or fewer: show them all
local MAX_AREA_POINTS = 300  -- spawn points kept for a hunting area

local function visitedSpots(questID)
    local g = ns.Settings.char.guide
    g.visitedSpots = g.visitedSpots or {}
    g.visitedSpots[questID] = g.visitedSpots[questID] or {}
    return g.visitedSpots[questID]
end

local function spotKey(p)
    return ("%d:%.3f:%.3f"):format(p.mapID or 0, p.x or 0, p.y or 0)
end

--- Every place you still need to go for a quest's objectives, nearest
--- first. Objectives already finished are left out (matched by name), and
--- so are spots you've been to while others remain. Creatures give their
--- nearest spawn; objects and quest items with only a few spawns (bodies,
--- crates, rifles) give each one.
-- @return list of { point, label, dist, once }, and the creatures' spawn
--         points ({mapID, x, y}) as the area to hunt in
function Sources.ObjectiveSpots(ctx, questID)
    local finished = {}
    for _, text in ipairs(ns.GameApi.GetFinishedObjectives(questID)) do finished[#finished + 1] = text:lower() end
    local function done(name)
        if not name or name == "" then return false end
        name = name:lower()
        for _, text in ipairs(finished) do
            if text:find(name, 1, true) then return true end
        end
        return false
    end
    local spots, area = {}, {}
    local function add(p, label, once)
        local point = withWorld(p)
        local _, dist = ns.Planner.Nearest(ctx.origin, { point })
        for _, s in ipairs(spots) do
            if s.point.world and point.world and ns.Util.Distance(s.point.world, point.world) < SPOT_SAME then return end
        end
        spots[#spots + 1] = { point = point, label = label, dist = dist or math.huge, once = once }
    end
    for _, actor in ipairs(ns.QuestieData.GetObjectiveTargets(questID)) do
        if not done(actor.forItem) and not done(actor.name) then
            if actor.kind == "object" and #actor.points <= FEW_SPAWNS then
                for _, p in ipairs(actor.points) do add(p, actor.name, true) end
            else
                local _, point = nearestActor(ctx.origin, { actor })
                if point then add(point, actor.name) end
                if actor.kind == "npc" then
                    for _, p in ipairs(actor.points) do
                        if #area < MAX_AREA_POINTS then
                            area[#area + 1] = { mapID = p.mapID, x = p.x, y = p.y, label = actor.name,
                                world = withWorld(p).world or nil }
                        end
                    end
                end
            end
        end
    end

    -- Objects you loot once (bodies, crates) count as done when you've
    -- been to them. Creatures don't: you may need more of them.
    local visited = visitedSpots(questID)
    for _, s in ipairs(spots) do
        if s.once and s.dist <= SPOT_VISITED then visited[spotKey(s.point)] = true end
    end
    local fresh = {}
    for _, s in ipairs(spots) do
        if not (s.once and visited[spotKey(s.point)]) then fresh[#fresh + 1] = s end
    end
    if #fresh > 0 then spots = fresh end
    table.sort(spots, function(a, b) return a.dist < b.dist end)
    return spots, area
end

--- Forget visited spots for quests that have left your log.
local function pruneVisited(ctx)
    local g = ns.Settings.char.guide
    for questID in pairs(g.visitedSpots or {}) do
        if not ctx.log[questID] then g.visitedSpots[questID] = nil end
    end
end

local function objectiveStep(ctx, questID, quest)
    local point, label, targets
    local spots, area = {}, {}
    if ns.QuestieData.IsReady() then spots, area = Sources.ObjectiveSpots(ctx, questID) end
    if #spots >= 2 then
        -- Several places to go: head for the nearest, show them all.
        point, label = spots[1].point, spots[1].label
        targets = {}
        for _, s in ipairs(spots) do
            local t = target(s.point, s.label)
            t.once = s.once
            targets[#targets + 1] = t
        end
    else
        -- Questie's places first: the creatures, objects or items, or for a
        -- "go somewhere" objective the spot where it's done.
        local candidates = ns.QuestieData.IsReady() and ns.QuestieData.GetObjectiveTargets(questID) or {}
        local trigger = ns.QuestieData.IsReady() and ns.QuestieData.GetTriggerTarget(questID)
        if trigger then candidates[#candidates + 1] = trigger end
        local actor
        actor, point = nearestActor(ctx.origin, candidates)
        label = actor and actor.name
        -- The game's own marker is the most precise when it's the quest's
        -- spot, so it wins on the same map as Questie's. On another map
        -- it's a stop on the game's own route (a city exit, a harbour), not
        -- the quest, so Questie's place is used instead. With nothing from
        -- Questie, it's all there is.
        local waypoint = ns.GameApi.GetQuestWaypoint(questID)
        if waypoint and (not point or waypoint.mapID == point.mapID) then
            point, label = withWorld(waypoint), nil
        end
    end
    local lines = { Sources.QuestLabel(questID, quest.title) }
    local open = ns.GameApi.GetOpenObjectives(questID)
    for _, objective in ipairs(open) do
        lines[#lines + 1] = "  " .. objective
    end
    -- Items you could buy instead of farming.
    for _, tip in ipairs(ns.Market.Tips(ctx, questID, open)) do lines[#lines + 1] = "  " .. tip end
    if #open == 0 then
        -- No counters to show (go somewhere, find someone, use an item):
        -- say what the quest asks instead.
        local text = ns.QuestieData.ObjectiveText(questID)
        lines[#lines + 1] = "  " .. (text or ns.L.STEP_SEE_QUEST_LOG)
    end
    -- Elites: how to solo them (pull to nearby guards) or to group up.
    if ns.QuestieData.IsReady() then
        for _, elite in ipairs(ns.QuestValue.Elites(questID)) do
            lines[#lines + 1] = "  " .. ns.QuestValue.EliteTip(elite, ctx.profile.faction, ctx.origin)
        end
        if ns.QuestieData.IsGroupQuest(questID) then lines[#lines + 1] = "  " .. ns.L.STEP_GROUP_HINT end
    end
    return {
        key = "complete:" .. questID,
        kind = "COMPLETE",
        title = "Complete: " .. quest.title,
        questTitle = quest.title,
        lines = lines,
        questIDs = { questID },
        target = target(point, label or quest.title),
        targets = targets, -- every spot still to visit (when there's more than one)
        areas = #area > 0 and area or nil, -- where the creatures are: drawn as an area on the map
    }
end

--- A quest in your log that's still too hard waits until you're close
--- enough in level (the quest picked in the Steps list is never held).
-- @return the level to come back at, or nil
function Sources.OnHoldUntil(ctx, questID)
    if ctx.focusQuest == questID or not ns.QuestieData.IsReady() then return nil end
    local tooHard, level = ns.QuestieData.TooHard(questID, ctx.profile.level, Sources.LevelRules(ctx, questID))
    return tooHard and level or nil
end

--- A quest in your log that's too far below you to bother with: not
--- finished, or finished but handed in somewhere off your route. (The
--- quest picked in the Steps list always counts.)
-- @param turnIn the hand-in step, for finished quests
-- @return the quest's level, or nil
function Sources.TooLowLevel(ctx, questID, quest, turnIn)
    if ctx.focusQuest == questID or not ns.QuestieData.IsReady() then return nil end
    local tooLow, qLevel = ns.QuestieData.TooLow(questID, ctx.profile.level, rulesOf(ctx))
    if not tooLow then return nil end
    if quest.complete then
        local mapID = turnIn and turnIn.target and turnIn.target.mapID
        if mapID and (not ctx.allowedMaps or ctx.allowedMaps[mapID] or mapID == ctx.playerMapID) then
            return nil -- on the way (your guide's zones, or the map you're on)
        end
    end
    return qLevel
end

--- Group quests are left out when the "group quests" setting is off
--- (the quest picked in the Steps list always counts).
function Sources.HideGroupQuest(ctx, questID)
    if ctx.includeGroupQuests ~= false or ctx.focusQuest == questID then return false end
    if isClass(questID) then return false end -- class quests always count
    return ns.QuestieData.IsReady() and ns.QuestieData.IsGroupQuest(questID)
end

local function questLogSteps(ctx, out)
    ctx.onHold, ctx.tooLow, ctx.groupHidden = {}, {}, {}
    pruneVisited(ctx)
    for questID, quest in pairs(ctx.log) do
        -- A delivery (nothing to do, handed in to someone else) is ready to
        -- hand in as soon as you have it, whatever the game says.
        if not quest.complete and not quest.failed and quest.noObjectives and ns.QuestieData.IsReady()
            and ns.QuestieData.IsDelivery(questID) then
            quest.complete = true
        end
        -- Left out, in this order: group quests (setting off), too hard
        -- for now, too low to bother. Otherwise it's a step.
        local hideGroup = not quest.complete and Sources.HideGroupQuest(ctx, questID)
        local holdUntil = not hideGroup and not quest.complete and Sources.OnHoldUntil(ctx, questID)
        local turnIn = quest.complete and not ctx.skipped[questID] and turnInStep(ctx, questID, quest)
        local lowLevel = not hideGroup and not holdUntil and Sources.TooLowLevel(ctx, questID, quest, turnIn)
        if hideGroup then
            ctx.groupHidden[#ctx.groupHidden + 1] = { id = questID, title = quest.title }
        elseif holdUntil then
            ctx.onHold[#ctx.onHold + 1] = { id = questID, title = quest.title, level = holdUntil }
        elseif lowLevel then
            ctx.tooLow[#ctx.tooLow + 1] = { id = questID, title = quest.title, level = lowLevel }
        elseif not ctx.skipped[questID] then -- quests already taken are always shown
            local step
            if quest.failed then
                step = failedStep(ctx, questID, quest)
            elseif not quest.complete and ns.QuestieData.IsEscort(questID) then
                step = escortStep(ctx, questID, quest)
            elseif quest.complete then
                step = turnIn
            else
                local dungeon = ns.QuestieData.DungeonOf(questID)
                if dungeon then
                    step = dungeonStep(ctx, questID, quest, dungeon)
                else
                    step = objectiveStep(ctx, questID, quest)
                end
            end
            if step and isClass(questID) then step.bonus = (step.bonus or 0) + CLASS_BONUS end
            out[#out + 1] = step
        end
    end
end

---------------------------------------------------------------------------
-- Available quests
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Quests done together: the same enemies or the same place
---------------------------------------------------------------------------

Sources.SAME_AREA_RADIUS = 150     -- yards between objectives that count as one place
Sources.SAME_AREA_MAX_SPREAD = 900 -- yards: quests spread wider than this are "anywhere", not a place
local AREA_SAMPLE = 24             -- objective spawns compared per quest (this runs on every replan)

--- A quest's objective spawns with world positions (sampled), and how far
--- they spread. Cached on ctx.
local function objectiveArea(ctx, questID)
    ctx.areaCache = ctx.areaCache or {}
    local area = ctx.areaCache[questID]
    if area then return area end
    local all = {}
    for _, t in ipairs(ns.QuestieData.GetObjectiveTargets(questID)) do
        for _, p in ipairs(t.points or {}) do all[#all + 1] = p end
    end
    local every = math.max(1, math.floor(#all / AREA_SAMPLE))
    local points, minX, minY, maxX, maxY, continent = {}, nil, nil, nil, nil, nil
    for i = 1, #all, every do
        local w = worldOf(withWorld(all[i]))
        if w and (not continent or w.continent == continent) then
            continent = w.continent
            points[#points + 1] = w
            minX, maxX = math.min(minX or w.x, w.x), math.max(maxX or w.x, w.x)
            minY, maxY = math.min(minY or w.y, w.y), math.max(maxY or w.y, w.y)
        end
    end
    local spread = minX and math.sqrt((maxX - minX) ^ 2 + (maxY - minY) ^ 2) or 0
    area = { points = points, spread = spread, continent = continent,
             box = minX and { minX, minY, maxX, maxY } or nil }
    ctx.areaCache[questID] = area
    return area
end

--- Quests done in the same place: for a quest you could pick up, the
--- quests (in `others`) with objectives within SAME_AREA_RADIUS of its
--- own, like a murloc camp and the murloc boss who lives in it. A quest
--- whose creatures are all over the zone isn't tied to any one place, so
--- it never counts.
-- @return list of quest IDs it shares a place with
function Sources.SameArea(ctx, questID, others)
    local mine = objectiveArea(ctx, questID)
    if #mine.points == 0 or mine.spread > Sources.SAME_AREA_MAX_SPREAD then return {} end
    local radius = Sources.SAME_AREA_RADIUS
    local out = {}
    for _, other in ipairs(others) do
        if other ~= questID then
            local theirs = objectiveArea(ctx, other)
            local close = false
            -- Cheap test first: do the two areas' boxes (plus the radius) overlap?
            local a, b = mine.box, theirs.box
            local apart = not b or mine.continent ~= theirs.continent
                or a[1] - radius > b[3] or b[1] - radius > a[3]
                or a[2] - radius > b[4] or b[2] - radius > a[4]
            for _, p in ipairs(apart and {} or mine.points) do
                for _, q in ipairs(theirs.points) do
                    if p.continent == q.continent and ns.Util.Distance(p, q) <= radius then close = true; break end
                end
                if close then break end
            end
            if close then out[#out + 1] = other end
        end
    end
    return out
end

--- Group quests in the same zone: once you have a group for one (A Dark
--- Threat Looms), do the zone's others with it (Mercenaries, WANTED:
--- Chok'sul). Only when group quests are on.
-- @return list of quest IDs
function Sources.SameGroupRun(ctx, questID, others)
    local data = ns.QuestieData
    if ctx.includeGroupQuests == false or not data.IsReady() then return {} end
    ctx.groupCache = ctx.groupCache or {}
    local function group(id)
        local v = ctx.groupCache[id]
        if v == nil then
            v = data.IsGroupQuest(id) and (data.QuestMapID(id) or false) or false
            ctx.groupCache[id] = v
        end
        return v
    end
    local map = group(questID)
    if not map then return {} end
    local out = {}
    for _, other in ipairs(others) do
        if other ~= questID and group(other) == map then out[#out + 1] = other end
    end
    return out
end

--- Quests worth doing together with this one: the same enemies, the same
--- place, or group quests in the same zone.
-- @return list of quest IDs, and why: "enemies", "place" or "group"
--         (the strongest reason any of them has)
function Sources.DoneTogether(ctx, questID, others)
    local out, seen, why = {}, {}, nil
    local function add(list, reason)
        for _, id in ipairs(list) do
            if not seen[id] then
                out[#out + 1] = id
                seen[id] = true
                why = why or reason
            end
        end
    end
    add(Sources.SharedEnemies(ctx, questID, others), "enemies")
    add(Sources.SameArea(ctx, questID, others), "place")
    add(Sources.SameGroupRun(ctx, questID, others), "group")
    return out, why
end

--- Unfinished quests in your log (the ones whose killing is under way).
local function workingQuests(ctx)
    local working = {}
    for id, q in pairs(ctx.log) do
        if not q.complete then working[#working + 1] = id end
    end
    table.sort(working)
    return working
end

--- Does a quest go with one you're already on (same enemies or place)?
--- Then the trip is happening anyway: the detour and XP-per-minute
--- limits don't apply to it.
function Sources.GoesWithLog(ctx, questID)
    ctx.withLog = ctx.withLog or {}
    local cached = ctx.withLog[questID]
    if cached == nil then
        cached = #Sources.DoneTogether(ctx, questID, workingQuests(ctx)) > 0
        ctx.withLog[questID] = cached
    end
    return cached
end

--- Quest IDs the character can pick up right now, within the mode's level
--- window. This is the expensive part of planning, so the Engine caches it
--- between quest-state changes.
-- Guides with a quest list: listed quests that can be picked up now, in
-- list order. The author chose them, so the mode's level window doesn't
-- apply - only the quest's own required level and prerequisites.
local function doableListed(ctx)
    local data = ns.QuestieData
    local listed = {}
    for _, q in ipairs(ctx.guide and ctx.guide.quests or {}) do
        local id = q.id
        if id and not ctx.log[id] and not ctx.isCompleted(id) and not ctx.skipped[id]
            and not (ctx.notOffered and ctx.notOffered[id])
            and data.MeetsLevel(id, ctx.profile.level) and data.IsDoable(id, ctx) then
            listed[#listed + 1] = id
        end
    end
    return listed
end

--- Quest IDs the character can pick up right now. For a guide with a
--- quest list, the listed ones (in order) while any are available;
--- otherwise every quest in the guide's level window. This is the
--- expensive part of planning, so the Engine caches it between
--- quest-state changes.
-- @return list of quest IDs, and whether they came from the quest list
local PREREQ_DEPTH = 4 -- how far back a chain of earlier quests is followed

--- Low-level quests that are quick (a delivery, a word with someone) and
--- still give something, with both ends on the guide's maps or where you
--- are: picked up and handed in on the way, never a trip of their own.
function Sources.QuickLow(ctx)
    local data = ns.QuestieData
    local out = {}
    if not data.QuestieStarted() then return out end -- rewards need Questie
    local level, rules = ctx.profile.level, rulesOf(ctx)
    local function onRoute(actors)
        for _, a in ipairs(actors) do
            for _, p in ipairs(a.points or {}) do
                if ctx.allowedMaps[p.mapID] or p.mapID == ctx.playerMapID then return true end
            end
        end
        return false
    end
    for _, id in ipairs(data.GetQuickLowCandidates(level, rules)) do
        -- Cheapest checks first: there are a lot of quests below your level.
        if not ctx.log[id] and not isSkipped(ctx, id)
            and onRoute(data.GetStarters(id, ctx.profile.faction))
            and onRoute(data.GetFinishers(id, ctx.profile.faction))
            and data.HasReward(id) and data.IsDoable(id, ctx) then
            out[#out + 1] = id
        end
    end
    return out
end

--- The first quests you can pick up now that lead to `questID` (its
--- unfinished earlier quests, followed back up to PREREQ_DEPTH steps).
-- @return list of quest IDs ({} when none can be taken now)
function Sources.PrereqsToDo(ctx, questID, depth, seen)
    depth, seen = depth or 0, seen or {}
    local data = ns.QuestieData
    local _, info = data.Requirements(questID, ctx)
    local level, rules = ctx.profile.level, rulesOf(ctx)
    local out = {}
    for _, id in ipairs(info.quests) do
        if not seen[id] then
            seen[id] = true
            if ctx.log[id] then
                -- Already on it: finishing it is enough.
                if info.oneOf then return {} end
            elseif data.IsDoable(id, ctx) and not data.TooHard(id, level, rules) then
                out[#out + 1] = id
                if info.oneOf then return out end -- any one of them will do
            elseif depth < PREREQ_DEPTH then
                for _, earlier in ipairs(Sources.PrereqsToDo(ctx, id, depth + 1, seen)) do
                    out[#out + 1] = earlier
                end
            end
        end
    end
    return out
end

--- Hold back quests that need something first, so you aren't sent to a
--- quest giver with nothing to give. When it's earlier quests that are
--- missing, the first of them you can take now go in its place (and are
--- weighed like any other quest); anything else missing (a profession,
--- reputation, an item, a holiday) waits. Fills ctx.needsFirst[id] =
--- { lines, via = {quest IDs put in its place} }.
function Sources.ResolveNeeds(ctx, list)
    ctx.needsFirst = {}
    local out, seen = {}, {}
    local function add(id)
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    for _, id in ipairs(list) do
        local lines, info = ns.QuestieData.Requirements(id, ctx)
        if #lines == 0 then
            add(id)
        else
            local via = {}
            if not info.blocked then
                via = Sources.PrereqsToDo(ctx, id)
                for _, earlier in ipairs(via) do add(earlier) end
            end
            ctx.needsFirst[id] = { lines = lines, via = via }
        end
    end
    return out
end

function Sources.DoableQuests(ctx)
    local data = ns.QuestieData
    if not data.IsReady() then return {}, false end

    local listed = doableListed(ctx)
    if #listed > 0 then
        -- Quests off the list that share enemies or a place with one
        -- you're on are worth taking too: you're going there anyway.
        local working = workingQuests(ctx)
        if #working > 0 then
            local have = {}
            for _, id in ipairs(listed) do have[id] = true end
            for _, id in ipairs(levelCandidates(ctx)) do
                if not have[id] and not ctx.log[id] and not isSkipped(ctx, id)
                    and #Sources.DoneTogether(ctx, id, working) > 0
                    and levelOK(ctx, id) and not Sources.HideGroupQuest(ctx, id)
                    and data.IsDoable(id, ctx) then
                    listed[#listed + 1] = id
                    have[id] = true
                end
            end
        end
        ctx.quickLow = Sources.QuickLow(ctx)
        return Sources.ResolveNeeds(ctx, listed), true
    end

    local doable = {}
    for _, questID in ipairs(levelCandidates(ctx)) do
        -- Its own level is in range (a little higher for group quests);
        -- its creatures must be too.
        if levelOK(ctx, questID) and not Sources.HideGroupQuest(ctx, questID)
            and data.IsDoable(questID, ctx) then
            doable[#doable + 1] = questID
        end
    end
    ctx.quickLow = Sources.QuickLow(ctx)
    -- Earlier quests go in first, so the XP-per-minute filter weighs them too.
    local resolved = Sources.ResolveNeeds(ctx, doable)
    return Sources.FilterByRate(resolved, ctx), false
end

--- Speedrun: XP per minute for each quest (QuestValue), and drop quests
--- paying less than `minRate` percent of the typical (median) rate on
--- offer. Fills ctx.rates / ctx.rateMedian for the ordering bonus.
-- @return the quests kept
function Sources.FilterByRate(doable, ctx)
    local rules = rulesOf(ctx)
    ctx.rates, ctx.rateMedian = {}, nil
    if (rules.minRate or 0) <= 0 and (rules.rateBonus or 0) <= 0 then return doable end
    local values = {}
    -- A mount or travel form makes quests with long walks worth more.
    -- So do flight paths and boats, where they beat the run.
    local speed = ns.Character.TravelSpeed(ctx.profile).multiplier
    local journey = ns.Navigator and ns.Navigator.JourneyTimer(false)
    for _, id in ipairs(doable) do
        local rate = ns.QuestValue.Rate(id, ctx.profile.level, ctx.profile.faction, speed, journey)
        if rate then
            ctx.rates[id] = rate
            values[#values + 1] = rate
        end
    end
    ctx.rateMedian = ns.QuestValue.Median(values)
    if not ctx.rateMedian or (rules.minRate or 0) <= 0 or #values < 3 then return doable end
    local floor = ctx.rateMedian * rules.minRate / 100
    local kept = {}
    for _, id in ipairs(doable) do
        local rate = ctx.rates[id]
        if not rate or rate >= floor or isClass(id) or Sources.GoesWithLog(ctx, id) then kept[#kept + 1] = id end
    end
    return kept
end

--- Is the quest's nearest objective too far from its giver (Efficient)?
local function isDetour(questID, giverPoint, maxDetour)
    if not maxDetour or not giverPoint or not giverPoint.world then return false end
    if isClass(questID) then return false end -- class quests are worth the trip
    local _, _, dist = nearestActor(giverPoint.world, ns.QuestieData.GetObjectiveTargets(questID))
    return dist ~= nil and dist > maxDetour
end

--- Would the current guide pick this quest up? Used by auto-accept.
--- A quest an NPC offers is clearly available, so prerequisites aren't
--- re-checked - only what the guide itself filters on.
-- @param onList false when the quest isn't among the guide's available
--               quests (Engine.WantsQuest): only class quests and quests
--               QuestieDB doesn't know are taken then
function Sources.WantsQuest(ctx, questID, onList)
    if isSkipped(ctx, questID) then return false end
    if listRank(ctx, questID) then return true end
    local data = ns.QuestieData
    if not data.IsReady() then return true end
    if data.IsClassQuest(questID) then return true end

    local rules = rulesOf(ctx)
    if data.InLevelWindow(questID, ctx.profile.level, rules) == nil then return true end -- unknown to QuestieDB: allow
    if onList == false then return false end
    if not levelOK(ctx, questID) then return false end

    local limit = detourLimit(rules)
    if limit then
        local _, point = nearestActor(ctx.origin, data.GetStarters(questID, ctx.profile.faction))
        if isDetour(questID, point, limit) then return false end
    end
    return true
end

--- Quests that share enemies: for a quest you could pick up, the quests
--- (in your log and unfinished, or about to be picked up) whose creatures
--- overlap with its own. Doing them together means one lot of killing.
-- @param others list of quest IDs to compare with
-- @return list of quest IDs it overlaps with
function Sources.SharedEnemies(ctx, questID, others)
    local data = ns.QuestieData
    ctx.creatureCache = ctx.creatureCache or {}
    local function creatures(id)
        local set = ctx.creatureCache[id]
        if not set then
            set = data.ObjectiveCreatures(id)
            ctx.creatureCache[id] = set
        end
        return set
    end
    local mine = creatures(questID)
    if next(mine) == nil then return {} end
    local out = {}
    for _, other in ipairs(others) do
        if other ~= questID then
            for npcID in pairs(creatures(other)) do
                if mine[npcID] then out[#out + 1] = other; break end
            end
        end
    end
    return out
end

local function acceptBonus(ctx, questID, listPosition)
    local rules = rulesOf(ctx)
    local bonus = listPosition and LIST_BONUSES[listPosition] or 0
    -- Same enemies as a quest you're on or about to take: get it first.
    if ctx.sharedWith and ctx.sharedWith[questID] then bonus = bonus + SHARED_BONUS end
    if (rules.chainBonus or 0) > 0 and ns.QuestieData.IsFollowUp(questID) then
        bonus = bonus + rules.chainBonus
    end
    -- Speedrun: quests that pay well for their time come first (ordering
    -- by time already weighs this, so it's not counted twice).
    local rate = ctx.rates and ctx.rates[questID]
    if not ctx.timing and (rules.rateBonus or 0) > 0 and rate and ctx.rateMedian and ctx.rateMedian > 0 then
        local edge = (rate / ctx.rateMedian - 1) * rules.rateBonus
        bonus = bonus + math.max(-rules.rateBonus, math.min(rules.rateBonus, edge))
    end
    -- Story: stand-alone side quests only when they're on the way.
    if isClass(questID) then return bonus + CLASS_BONUS end
    if (rules.sidePenalty or 0) > 0 and not listPosition and not ns.QuestieData.IsChainQuest(questID) then
        bonus = bonus - rules.sidePenalty
    end
    return bonus
end

--- Class quests you can pick up now (not taken, done or skipped by you,
--- and not too hard yet). Cached with the other doable quests.
function Sources.ClassQuests(ctx)
    if ctx.classDoable then return ctx.classDoable end
    local data = ns.QuestieData
    local list = {}
    if data.IsReady() and data.GetClassCandidates then
        local level, rules = ctx.profile.level, rulesOf(ctx)
        for _, id in ipairs(data.GetClassCandidates(level, rules)) do
            if not ctx.log[id] and not ctx.isCompleted(id) and not isSkipped(ctx, id)
                and not data.TooHard(id, level, rules) and data.IsDoable(id, ctx) then
                list[#list + 1] = id
            end
        end
    end
    ctx.classDoable = list
    return list
end

local PASS_BY_RANGE = 2000 -- yards: later quests whose giver is this close may be passed on the way

local function availableSteps(ctx, out)
    local data = ns.QuestieData
    local rules = rulesOf(ctx)
    local found = {}

    local doable, fromList = ctx.doable, ctx.doableFromList
    if not doable then doable, fromList = Sources.DoableQuests(ctx) end

    for _, questID in ipairs(doable) do
        if not isSkipped(ctx, questID) and not ctx.log[questID] then
            -- Listed quests are fetched wherever their giver stands and in
            -- the list's order; zone quests stay inside the guide's zones.
            local maps = (not fromList) and ctx.allowedMaps or nil
            local actor, point, dist = nearestActor(ctx.origin,
                data.GetStarters(questID, ctx.profile.faction), maps)
            if actor and (fromList or not isDetour(questID, point, detourLimit(rules))
                    or Sources.GoesWithLog(ctx, questID)) then
                found[#found + 1] = { questID = questID, actor = actor, point = point, dist = dist }
            end
        end
    end

    -- The list keeps its order; zone quests are taken nearest first.
    if not fromList then
        table.sort(found, function(a, b) return a.dist < b.dist end)
    end

    -- A quest chosen with "Go to this step" is offered wherever its giver
    -- stands, ahead of everything else.
    local focus = ctx.focusQuest
    if focus and not ctx.log[focus] and not ctx.isCompleted(focus) then
        for i = #found, 1, -1 do
            if found[i].questID == focus then table.remove(found, i) end
        end
        if data.MeetsLevel(focus, ctx.profile.level) and data.IsDoable(focus, ctx) then
            local actor, point, dist = nearestActor(ctx.origin, data.GetStarters(focus, ctx.profile.faction))
            if actor then
                table.insert(found, 1, { questID = focus, actor = actor, point = point, dist = dist })
            end
        end
    end
    local count = math.min(#found, rules.maxAccept or DEFAULT_MAX_ACCEPT)
    -- Class quests are always offered, wherever their giver is and even
    -- when the guide's list or zones don't include them.
    local seen = {}
    for i = 1, count do seen[found[i].questID] = true end
    for _, questID in ipairs(Sources.ClassQuests(ctx)) do
        if not seen[questID] then
            local actor, point, dist = nearestActor(ctx.origin, data.GetStarters(questID, ctx.profile.faction))
            if actor then
                count = count + 1
                table.insert(found, count, { questID = questID, actor = actor, point = point, dist = dist })
                seen[questID] = true
            end
        end
    end
    -- Quests sharing enemies or a place with one in your log (unfinished)
    -- or one being picked up now are taken together, wherever they are in
    -- the list.
    local working = workingQuests(ctx)
    for i = 1, count do working[#working + 1] = found[i].questID end
    ctx.sharedWith, ctx.sharedWhy = {}, {}
    for i, f in ipairs(found) do
        local shared, why = Sources.DoneTogether(ctx, f.questID, working)
        if #shared > 0 then
            ctx.sharedWith[f.questID] = shared
            ctx.sharedWhy[f.questID] = why
            if i > count then
                -- Move it up into the quests being picked up.
                table.remove(found, i)
                count = count + 1
                table.insert(found, count, f)
            end
        end
    end

    -- The rest (later in the guide's list, or past the pick-up limit) only
    -- if you walk past their quest giver: picked up on the way, never a
    -- trip of their own (see Planner.AddOnTheWay).
    local last = count
    for i = count + 1, #found do
        if found[i].dist and found[i].dist <= PASS_BY_RANGE then last = i end
    end
    for i = 1, last do
        local f = found[i]
        local passBy = i > count
        if passBy and not (f.dist and f.dist <= PASS_BY_RANGE) then f = nil end
        if f then
            local name = data.GetQuestName(f.questID) or ("quest " .. f.questID)
            local lines = { "Accept: " .. Sources.QuestLabel(f.questID, name) }
            local shared = ctx.sharedWith and ctx.sharedWith[f.questID]
            if shared then
                local names = {}
                for _, id in ipairs(shared) do
                    names[#names + 1] = (ctx.log[id] and ctx.log[id].title) or data.GetQuestName(id) or ("quest " .. id)
                end
                local formats = { enemies = ns.L.STEP_SHARED_FMT, place = ns.L.STEP_SAME_PLACE_FMT,
                                  group = ns.L.STEP_SAME_GROUP_FMT }
                local fmt = formats[ctx.sharedWhy[f.questID]] or ns.L.STEP_SHARED_FMT
                lines[#lines + 1] = "  " .. fmt:format(table.concat(names, ", "))
            end
            -- Picked up to unlock a quest further on.
            for unlocked, entry in pairs(ctx.needsFirst or {}) do
                for _, via in ipairs(entry.via) do
                    if via == f.questID then
                        lines[#lines + 1] = "  " .. ns.L.STEP_UNLOCKS_FMT:format(
                            data.GetQuestName(unlocked) or ("quest " .. unlocked))
                    end
                end
            end
            out[#out + 1] = {
                key = "accept:" .. f.questID,
                kind = "ACCEPT",
                title = "Talk to " .. f.actor.name,
                lines = lines,
                questIDs = { f.questID },
                actor = f.actor.kind .. ":" .. f.actor.id,
                target = target(f.point, f.actor.name),
                bonus = acceptBonus(ctx, f.questID, fromList and listRank(ctx, f.questID) and i or nil),
                passBy = passBy or nil,
                sharedWith = shared, -- quest IDs it shares enemies or a place with
            }
        end
    end
    -- Quick low-level quests (a delivery, a word with someone) that still
    -- give something: only picked up when you pass their giver.
    for _, questID in ipairs(ctx.quickLow or {}) do
        local actor, point, dist = nearestActor(ctx.origin, data.GetStarters(questID, ctx.profile.faction))
        if actor and dist and dist <= PASS_BY_RANGE then
            local finisher = nearestActor(point and point.world or ctx.origin,
                data.GetFinishers(questID, ctx.profile.faction))
            local xp = data.QuestXP(questID)
            out[#out + 1] = {
                key = "accept:" .. questID,
                kind = "ACCEPT",
                title = "Talk to " .. actor.name,
                lines = { "Accept: " .. (data.GetQuestName(questID) or ("quest " .. questID)),
                    "  " .. ns.L.STEP_QUICK_FMT:format(finisher and finisher.name or "?",
                        xp and (xp .. " XP") or ns.L.STEP_QUICK_REWARD) },
                questIDs = { questID },
                actor = actor.kind .. ":" .. actor.id,
                target = target(point, actor.name),
                passBy = true,
            }
        end
    end
end

---------------------------------------------------------------------------
-- Why isn't a quest offered? (/qw why)
---------------------------------------------------------------------------

--- Walk a quest through the same checks the planner makes, in the same
--- order, and say where it stops. Run Sources.DoableQuests(ctx) first so
--- ctx.rates and ctx.rateMedian are filled (the XP-per-minute check).
-- @param steps optional: the planned steps, to say where the quest is in them
-- @return list of lines for chat
function Sources.Explain(ctx, questID, steps)
    local L, data = ns.L, ns.QuestieData
    local rules, level = rulesOf(ctx), ctx.profile.level
    local out = {}
    local function say(fmt, ...) out[#out + 1] = fmt:format(...) end
    local name = data.GetQuestName(questID)
    if not name then
        say(L.WHY_UNKNOWN_FMT, questID)
        return out
    end
    local qLevel = data.Field("Quest", questID, "questLevel") or 0
    say(L.WHY_HEADER_FMT, name, questID, qLevel, data.Field("Quest", questID, "requiredLevel") or 0)

    -- Already in the log: it's planned as a quest step, unless skipped or
    -- held back (the same checks, in the same order, as questLogSteps).
    if ctx.log[questID] then
        if ctx.skipped[questID] then say(L.WHY_SKIPPED); return out end
        local hold = Sources.OnHoldUntil(ctx, questID)
        local low = Sources.TooLowLevel(ctx, questID, ctx.log[questID], nil)
        if hold then say(L.WHY_LOG_HOLD_FMT, hold)
        elseif low then say(L.WHY_LOG_LOW_FMT, rules.greyGap or 0)
        else say(L.WHY_IN_LOG) end
        return out
    end
    if ctx.isCompleted(questID) then say(L.WHY_DONE); return out end
    if ctx.skipped[questID] then say(L.WHY_SKIPPED); return out end
    if ctx.notOffered and ctx.notOffered[questID] then say(L.WHY_NOT_OFFERED); return out end
    if isSkipped(ctx, questID) then say(L.WHY_GUIDE_SKIP); return out end
    if data.IsUnavailable(questID) then say(L.WHY_UNAVAILABLE); return out end
    if not data.IsCandidate(questID) then say(L.WHY_NOT_FOR_YOU); return out end
    if not data.MeetsLevel(questID, level) then
        say(L.WHY_LEVEL_REQ_FMT, data.Field("Quest", questID, "requiredLevel")); return out
    end

    local listed = listRank(ctx, questID) ~= nil
    if not listed and not isClass(questID) then
        local levelRules = Sources.LevelRules(ctx, questID)
        if data.InLevelWindow(questID, level, levelRules) == false then
            local gap, above = levelRules.greyGap or 0, levelRules.levelsAbove or 0
            if qLevel < level - gap then
                say(L.WHY_TOO_LOW_FMT, qLevel, gap, level - gap)
            else
                say(L.WHY_TOO_HIGH_FMT, qLevel, above, qLevel - above)
            end
            return out
        end
        local tooHard, at = data.TooHard(questID, level, levelRules)
        if tooHard then say(L.WHY_MOBS_FMT, at); return out end
        if Sources.HideGroupQuest(ctx, questID) then say(L.WHY_GROUP); return out end
    end

    local needs = data.Requirements(questID, ctx)
    if #needs > 0 then
        for _, line in ipairs(needs) do say("%s", line) end
        return out
    end
    if not data.IsDoable(questID, ctx) then say(L.WHY_NOT_DOABLE); return out end

    local rate = ctx.rates and ctx.rates[questID]
    local goesWith = Sources.GoesWithLog(ctx, questID)
    if not listed and not goesWith and rate and ctx.rateMedian and (rules.minRate or 0) > 0
        and not isClass(questID) then
        local floor = ctx.rateMedian * rules.minRate / 100
        if rate < floor then
            say(L.WHY_RATE_FMT, math.floor(rate + 0.5), rules.minRate, math.floor(floor + 0.5),
                math.floor(ctx.rateMedian + 0.5))
            return out
        end
    end

    local maps = (not listed) and ctx.allowedMaps or nil
    local actor, point = nearestActor(ctx.origin, data.GetStarters(questID, ctx.profile.faction), maps)
    if not actor then
        -- Map IDs as well as names, so a zone name that resolves to the
        -- wrong map shows up in a bug report.
        local givers, zones = {}, {}
        for _, a in ipairs(data.GetStarters(questID, ctx.profile.faction)) do
            local p = a.points and a.points[1]
            givers[#givers + 1] = ("%s, map %s"):format(a.name, p and tostring(p.mapID) or "?")
        end
        for _, zone in ipairs(ctx.route and ctx.route.current and ctx.route.current.zones or {}) do
            zones[#zones + 1] = ("%s (map %s)"):format(zone, tostring(ns.ZoneMap.MapIdByName(zone)))
        end
        say(L.WHY_OFF_ROUTE_FMT, #givers > 0 and table.concat(givers, "; ") or "none known",
            table.concat(zones, ", "))
        return out
    end
    local limit = detourLimit(rules)
    if not listed and not goesWith and limit and isDetour(questID, point, limit) then
        local _, _, dist = nearestActor(point.world, data.GetObjectiveTargets(questID))
        say(L.WHY_DETOUR_FMT, math.floor(dist + 0.5), limit)
        return out
    end

    for i, step in ipairs(steps or {}) do
        for _, id in ipairs(step.questIDs or {}) do
            if id == questID then say(L.WHY_PLANNED_FMT, i, step.title); return out end
        end
    end
    say(L.WHY_WAITING_FMT, actor.name, rules.maxAccept or DEFAULT_MAX_ACCEPT)
    return out
end

---------------------------------------------------------------------------
-- Service steps: trainers and innkeepers, only when due and nearby
---------------------------------------------------------------------------

--- The class training level currently owed, or nil if you're up to date.
function Sources.DueTrainingLevel(level, trainedLevel)
    local t = ns.Data.Services.training
    if level < t.from then return nil end
    local due = t.from + math.floor((level - t.from) / t.every) * t.every
    if (trainedLevel or 0) >= due then return nil end
    return due
end

--- Is a profession ready for its next rank at this level?
function Sources.ProfessionNeedsTraining(p, level)
    local services = ns.Data.Services
    if p.max >= services.skillCap then return false end
    if p.skill < p.max - services.rankGap then return false end
    return level >= (services.nextRankLevel[p.max] or 0)
end

--- The nearest NPC with this title, if it's within reach: within
--- `distance` yards (default nearDistance), or - with `sameMap` - anywhere
--- on the map you're on.
local function nearby(ctx, title, distance, sameMap)
    if not title or not ctx.origin then return nil end
    local actor, point, dist = nearestActor(ctx.origin, ns.QuestieData.GetNpcsByTitle(title, ctx.profile.faction))
    if not (actor and point and point.world) then return nil end
    if dist <= (distance or ns.Data.Services.nearDistance) then return actor, point end
    if sameMap and ctx.playerMapID and point.mapID == ctx.playerMapID then return actor, point end
    return nil
end

local function serviceStep(key, kind, title, line, actor, point)
    return {
        key = key, kind = kind, title = title, lines = { line }, questIDs = {},
        serviceKey = key, target = target(point, actor.name),
    }
end

--- Class training. A guide's own "train" steps can make it due earlier.
local function trainingStep(ctx, out)
    local profile, char = ctx.profile, ctx.char
    local due = Sources.DueTrainingLevel(profile.level, char.trainedLevel)
    for _, s in ipairs(ctx.guide and ctx.guide.steps or {}) do
        if s.kind == "TRAIN" and s.level <= profile.level and s.level > (char.trainedLevel or 0) then
            due = math.max(due or 0, s.level)
        end
    end
    if not due then return end
    local actor, point = nearby(ctx, ns.QuestieData.ClassTrainerTitle(), ns.Data.Services.trainerDistance, true)
    if not actor then return end
    local step = serviceStep("train:" .. due, "TRAIN", "Train at " .. actor.name,
        "New class abilities are waiting (level " .. due .. ").", actor, point)
    step.serviceKey = nil -- class training is tracked by level instead
    step.trainingLevel = due
    out[#out + 1] = step
end

--- Set your hearthstone when you're at an inn and it's bound elsewhere.
--- The middle of where you're questing: the average position of the quest
--- steps (pick-ups, objectives, hand-ins) on your continent, or nil.
function Sources.QuestingCentre(steps, continent)
    local x, y, n = 0, 0, 0
    for _, step in ipairs(steps) do
        local w = step.target and step.target.world
        if w and w.continent == continent
            and (step.kind == "ACCEPT" or step.kind == "COMPLETE" or step.kind == "TURNIN") then
            x, y, n = x + w.x, y + w.y, n + 1
        end
    end
    if n == 0 then return nil end
    return { continent = continent, x = x / n, y = y / n }
end

--- Set your hearthstone at the inn nearest to where you're questing -
--- only while you're at that inn and it's bound somewhere else. (Another
--- inn you pass on the way isn't suggested.)
local INN_AREA = 80        -- yards: place names seen this close to an innkeeper are its town
local BIND_NEAR = 150      -- yards: a recorded bind point this close to an inn is that inn

--- Is your hearthstone already set at this innkeeper's inn? The game only
--- gives the bind's place name ("Goldshire"), and inside the inn the place
--- is called something else ("Lion's Pride Inn"), so this checks:
---   - where you set it, when Questwalker saw you do it (the arrow keeps it)
---   - the place names seen around this innkeeper (remembered as you pass)
---   - the place you're standing in now
function Sources.BoundAt(ctx, actor, point)
    local bind = ns.GameApi.GetBindLocation()
    local g = ctx.char
    local bindPoint = g.bindPoint
    if bindPoint and point.world then
        local w = ns.GameApi.GetWorldPosition(bindPoint.mapID, bindPoint.x, bindPoint.y)
        if w and w.continent == point.world.continent and ns.Util.Distance(w, point.world) <= BIND_NEAR then
            return true
        end
    end
    if not bind then return false end
    -- Remember what the places around this inn are called.
    g.innAreas = g.innAreas or {}
    local names = g.innAreas[actor.id] or {}
    g.innAreas[actor.id] = names
    local here = ctx.origin and point.world and ctx.origin.continent == point.world.continent
        and ns.Util.Distance(ctx.origin, point.world) <= INN_AREA
    if here then
        for _, name in ipairs({ ns.GameApi.GetZoneNames() }) do
            if name and name ~= "" then names[name] = true end
        end
    end
    if names[bind] then return true end
    if here then
        local zone, subzone, minimap = ns.GameApi.GetZoneNames()
        if bind == zone or bind == subzone or bind == minimap then return true end
    end
    return false
end

local function hearthStep(ctx, out)
    if not ctx.origin then return end
    local centre = Sources.QuestingCentre(out, ctx.origin.continent)
    if not centre then return end
    local inns = ns.QuestieData.GetNpcsByTitle(ns.Data.Services.innkeeperTitle, ctx.profile.faction)
    local actor, point = nearestActor(centre, inns)
    if not actor or not point or not point.world then return end
    if ns.Util.Distance(ctx.origin, point.world) > ns.Data.Services.nearDistance then return end
    if Sources.BoundAt(ctx, actor, point) then return end
    local bind = ns.GameApi.GetBindLocation()
    local key = "hearth:npc:" .. actor.id
    if ctx.char.skippedSteps[key] then return end
    out[#out + 1] = serviceStep(key, "HEARTH", "Set your hearthstone at " .. actor.name,
        bind and ("It's bound to " .. bind .. ".") or "Your hearthstone isn't bound nearby.", actor, point)
end

--- At an auction house: buy what your quests (now and coming up) need,
--- instead of farming it. Gone once you have it all, or when skipped.
local function auctionStep(ctx, out)
    local services = ns.Data.Services
    local actor, point = nearby(ctx, services.auctioneerTitle, services.auctionDistance)
    if not actor then return end
    local list = ns.Market.ShoppingList(ctx)
    if #list == 0 then return end
    local lines, ids, total, priced = {}, {}, 0, true
    for _, e in ipairs(list) do
        ids[#ids + 1] = e.id .. "x" .. e.count
        local cost = e.price and (" - about " .. ns.Market.Money(e.price * e.count)) or ""
        lines[#lines + 1] = ("%d %s%s (%s)"):format(e.count, e.name, cost, table.concat(e.quests, ", "))
        if e.price then total = total + e.price * e.count else priced = false end
    end
    if priced and total > 0 then
        lines[#lines + 1] = ns.L.AUCTION_TOTAL_FMT:format(ns.Market.Money(total), list[1].source or "")
    end
    local key = "auction:" .. table.concat(ids, ",")
    if ctx.char.skippedSteps[key] or ctx.char.done[key] then return end
    local step = serviceStep(key, "BUY", ns.L.AUCTION_TITLE_FMT:format(actor.name), lines[1], actor, point)
    step.lines = lines
    out[#out + 1] = step
end

--- Profession training for professions you know, when a trainer is near.
local function professionSteps(ctx, out)
    local known = {}
    for _, name in ipairs(ns.Data.Services.professions) do known[name] = true end
    for _, p in ipairs(ns.GameApi.GetProfessions()) do
        if known[p.name] and Sources.ProfessionNeedsTraining(p, ctx.profile.level) then
            local key = ("profession:%s:%d"):format(p.name, p.max)
            local actor, point = nearby(ctx, p.name .. " Trainer")
            if actor and not ctx.char.skippedSteps[key] then
                out[#out + 1] = serviceStep(key, "TRAIN", ("Train %s at %s"):format(p.name, actor.name),
                    ("%s %d/%d - ready for the next rank."):format(p.name, p.skill, p.max), actor, point)
            end
        end
    end
end

--- A guide's own "note" and "buy" steps (no map location; click Done).
local function guideNoteSteps(ctx, out)
    local guide = ctx.guide
    for _, s in ipairs(guide and guide.steps or {}) do
        if (s.kind == "NOTE" or s.kind == "BUY" or s.kind == "HEARTH") and ctx.profile.level >= s.level then
            local id = ("guide:%s:%d:%s:%s"):format(guide.id or "?", s.level, s.kind, s.text)
            if not ctx.char.done[id] then
                out[#out + 1] = {
                    key = id, kind = s.kind == "HEARTH" and "NOTE" or s.kind, title = s.text,
                    lines = {}, questIDs = {}, suggestionID = id, manual = true,
                }
            end
        end
    end
end

---------------------------------------------------------------------------
-- Steps in a guide's quest list (not quests: notes, buy, train, ...)
---------------------------------------------------------------------------

Sources.LIST_STEP_BONUS = 2e6 -- a step the guide has reached goes first, wherever it is
Sources.ARRIVE_RADIUS = 20       -- yards: a "go to" step is done on arrival

--- A stable key for a list step, built from its content (so reordering
--- other entries keeps what you've ticked off). Duplicates get "#n".
function Sources.ListStepKey(guideId, entry, occurrence)
    local key = ("list:%s:%s:%s:%s:%s:%s"):format(guideId or "?", entry.step, entry.text or "",
        entry.zone or "", entry.x or "", entry.y or "")
    if occurrence and occurrence > 1 then key = key .. "#" .. occurrence end
    return key
end

--- Every step in the guide's quest list, with whether it's done and
--- whether the guide has reached it. A step is reached once everything
--- before it is dealt with: earlier steps done, and no earlier listed
--- quest still waiting to be picked up. Quests you can't do yet don't
--- hold it back. A step chosen in the Steps list counts as reached.
-- @return list of { index, entry, key, done, reached }
function Sources.ListSteps(ctx)
    local guide = ctx.guide
    local out = {}
    if not guide or not guide.quests then return out end
    local waiting = {}
    if ctx.doableFromList then
        for _, id in ipairs(ctx.doable or {}) do waiting[id] = true end
    end
    local seen, blocked = {}, false
    for i, entry in ipairs(guide.quests) do
        if entry.step then
            local base = Sources.ListStepKey(guide.id, entry)
            seen[base] = (seen[base] or 0) + 1
            local key = Sources.ListStepKey(guide.id, entry, seen[base])
            local done = ctx.char.done[key] == true
            local focused = ctx.char.focusStep == key
            out[#out + 1] = { index = i, entry = entry, key = key, done = done,
                              reached = not done and (focused or not blocked) }
            if not done then blocked = true end
        elseif waiting[entry.id] then
            blocked = true
        end
    end
    return out
end

local LIST_TITLES = { NOTE = "Note", BUY = "Buy", TRAIN = "Train", HEARTH = "Hearthstone", GOTO = "Go to" }

--- "Durotar 52.0, 41.5"
function Sources.LocationText(entry)
    if not entry.zone then return nil end
    return ("%s %.1f, %.1f"):format(entry.zone, entry.x, entry.y)
end

local function listStepTarget(ctx, entry)
    if entry.zone then
        local mapID = ns.ZoneMap.MapIdByName(entry.zone)
        if not mapID then return nil end
        local point = withWorld({ mapID = mapID, x = entry.x / 100, y = entry.y / 100 })
        return target(point, entry.text or LIST_TITLES[entry.step])
    end
    -- No location: train and hearth point to the nearest trainer / inn.
    local title
    if entry.step == "TRAIN" then title = ns.QuestieData.ClassTrainerTitle() end
    if entry.step == "HEARTH" then title = ns.Data.Services.innkeeperTitle end
    if not title then return nil end
    local actor, point = nearestActor(ctx.origin, ns.QuestieData.GetNpcsByTitle(title, ctx.profile.faction))
    if not actor then return nil end
    return target(point, actor.name), actor.name
end

--- The route step for one list step.
function Sources.ListStepToStep(ctx, item)
    local entry = item.entry
    local tgt, npc = listStepTarget(ctx, entry)
    local title = entry.text
    if not title then
        if entry.step == "TRAIN" then
            title = npc and ("Train at " .. npc) or "Visit your class trainer"
        elseif entry.step == "HEARTH" then
            title = npc and ("Set your hearthstone at " .. npc) or "Set your hearthstone"
        else
            title = "Go to " .. (Sources.LocationText(entry) or "?")
        end
    end
    local lines = {}
    local where = Sources.LocationText(entry)
    if where and entry.text then lines[1] = where end
    return {
        key = item.key, kind = entry.step, title = title, lines = lines, questIDs = {},
        target = tgt, bonus = Sources.LIST_STEP_BONUS, manual = true,
        suggestionID = item.key, listKind = entry.step, listIndex = item.index,
        arriveRadius = entry.step == "GOTO" and Sources.ARRIVE_RADIUS or nil,
    }
end

local function listSteps(ctx, out)
    for _, item in ipairs(Sources.ListSteps(ctx)) do
        if item.reached then out[#out + 1] = Sources.ListStepToStep(ctx, item) end
    end
end

---------------------------------------------------------------------------
-- Grinding: when no quests are left for your level
---------------------------------------------------------------------------

local QUEST_KINDS = { ACCEPT = true, COMPLETE = true, TURNIN = true, DUNGEON = true }

--- Maps of the guide's zones for this band and the next, plus where you are.
local function guideMaps(ctx)
    local maps = {}
    for mapID in pairs(ctx.allowedMaps or {}) do maps[mapID] = true end
    for _, entry in ipairs({ ctx.route and ctx.route.current, ctx.route and ctx.route.next }) do
        for _, zone in ipairs(entry and entry.zones or {}) do
            local mapID = ns.ZoneMap.MapIdByName(zone)
            if mapID then maps[mapID] = true end
        end
    end
    return maps
end

--- No quests to do at your level: grind to the level where the guide's
--- next quests open (or the next level band, or simply the next level),
--- on mobs around your level nearby.
local function grindStep(ctx, out)
    for _, s in ipairs(out) do
        if QUEST_KINDS[s.kind] then return end
    end
    local data, Experience = ns.QuestieData, ns.Data.Experience
    local level = ctx.profile.level
    if level >= ns.Util.MAX_LEVEL or not data.IsReady() then return end

    local goal = data.NextQuestLevel(level, guideMaps(ctx))
        or (ctx.route and ctx.route.next and ctx.route.next.band.min) or (level + 1)
    if goal <= level then goal = level + 1 end
    goal = math.min(goal, ns.Util.MAX_LEVEL)

    -- Grind in the guide's zones or right where you are.
    local grindMaps = {}
    for mapID in pairs(ctx.allowedMaps or {}) do grindMaps[mapID] = true end
    if ctx.playerMapID then grindMaps[ctx.playerMapID] = true end
    local mobs = data.GrindMobs(level - 1, level + 2, grindMaps)
    local actor, point = nearestActor(ctx.origin, mobs)
    local xp = ns.Advisor.GetXpInfo(level)
    local need = Experience.XPToReach(level, goal, xp.xp, xp.xpMax)
    local mobLevel = actor and actor.minLevel or level
    local kills = Experience.KillsNeeded(need, Experience.MobXP(level, mobLevel), xp.rested)

    local L = ns.L
    local lines = {}
    if actor then
        lines[#lines + 1] = L.GRIND_KILL_FMT:format(actor.name, actor.minLevel, actor.maxLevel)
    else
        lines[#lines + 1] = L.GRIND_ANY_FMT:format(level, level + 2)
    end
    if kills then lines[#lines + 1] = L.GRIND_KILLS_FMT:format(kills, goal) end
    if (xp.rested or 0) > 0 then lines[#lines + 1] = L.GRIND_RESTED end

    -- The Target button cycles through the nearest few mob types.
    local names, seen, dist = {}, {}, {}
    for _, m in ipairs(mobs) do
        local _, d = ns.Planner.Nearest(ctx.origin, m.points)
        dist[m] = d or math.huge
    end
    table.sort(mobs, function(a, b) return dist[a] < dist[b] end)
    for _, m in ipairs(mobs) do
        if not seen[m.name] and #names < 3 then seen[m.name] = true; names[#names + 1] = m.name end
    end

    out[#out + 1] = {
        key = "grind:" .. goal, kind = "GRIND", title = L.GRIND_TITLE_FMT:format(goal),
        lines = lines, questIDs = {}, grindLevel = goal, grindNames = names,
        target = actor and target(point, actor.name) or nil,
    }
end
Sources.GrindStep = grindStep

---------------------------------------------------------------------------
-- Entry point
---------------------------------------------------------------------------

--- Collect every candidate step.
-- @param ctx {
--     profile, log, isCompleted(id), origin (world pos or nil),
--     allowedMaps, skipped = { [questID] = true },
--     doable = optional cached result of Sources.DoableQuests(ctx),
--     rules = the guide's rules, guide = the guide (quest list, skips, steps),
--     focusQuest = quest chosen in the Steps list, or nil,
--     char = { done = {}, trainedLevel = n, skippedSteps = {} } }
-- @return list of candidate steps
function Sources.Collect(ctx)
    local steps = {}
    questLogSteps(ctx, steps)
    availableSteps(ctx, steps)
    trainingStep(ctx, steps)
    hearthStep(ctx, steps)
    auctionStep(ctx, steps)
    professionSteps(ctx, steps)
    guideNoteSteps(ctx, steps)
    listSteps(ctx, steps)
    grindStep(ctx, steps)
    return steps
end
