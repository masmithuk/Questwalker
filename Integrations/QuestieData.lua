--[[
    Questwalker - Integrations/QuestieData.lua

    Read-only adapter over QuestieDB's public library, `LibQuestieDB`.

    Only the documented, contract-versioned API is used (Quest/Npc/Object/
    Item `.Get`, `Quest.GetAllIds`, `Enum.raceMaskById`, `Enum.classKeys`,
    `RequireContract`). If QuestieDB is missing or its contract changes,
    every function here degrades to "no data" and the guide falls back to
    quests already in the player's log.

    When the full Questie addon is also loaded, its own availability check
    (QuestieDB.IsDoable, which knows about hidden and event quests) is
    preferred over ours. That module is internal to Questie, so it is only
    called through pcall.
]]

local _, ns = ...

local QuestieData = {}
ns.QuestieData = QuestieData

-- The LibQuestieDB contract this file was written against.
QuestieData.REQUIRED_CONTRACT = 4

-- Default level window when a mode doesn't set one: quests more than
-- GREY_LEVEL_GAP below you are grey, more than LEVELS_ABOVE above too hard.
local GREY_LEVEL_GAP = 6
local LEVELS_ABOVE = 2
-- Quests scanned per frame while building the index.
local SCAN_BATCH = 250

local state = {
    status = "unknown",   -- "unknown" | "missing" | "incompatible" | "indexing" | "ready"
    candidates = {},      -- list of { id, requiredLevel, questLevel }
    byTitle = {},         -- NPC title ("Mage Trainer", "Innkeeper"...) -> list of NpcIds
    classTitle = nil,     -- "<Class> Trainer" for this character
    leadsOn = {},         -- [questID] = true when another quest follows it
    mobsByLevel = {},     -- [minLevel] = { npcID, ... } normal hostile mobs, for grinding
}

---------------------------------------------------------------------------
-- Library access
---------------------------------------------------------------------------

local questArea -- defined with the index code below

local function lib()
    local l = _G.LibQuestieDB
    if type(l) == "table" and type(l.Quest) == "table" then return l end
    return nil
end

local function get(entity, id, field)
    local l = lib()
    if not l or not l[entity] or type(l[entity].Get) ~= "function" then return nil end
    local ok, value = pcall(l[entity].Get, id, field)
    if ok then return value end
    return nil
end

--- Questie's own availability check, if the full addon is loaded.
--- Has the full Questie addon finished starting up? Questie fills its
--- availability and zone tables during startup, which can finish a few
--- seconds after login - after Questwalker's first plan. Until then its
--- answers aren't reliable, so they're not used.
--- How many quests suit this character (for /qw debug).
function QuestieData.CandidateCount() return #state.candidates end

--- Does the quest suit this character (race, class and level cap), so it's
--- in the candidate index at all? (/qw why)
function QuestieData.IsCandidate(questID)
    for _, q in ipairs(state.candidates or {}) do
        if q.id == questID then return true end
    end
    return false
end

function QuestieData.QuestieStarted()
    local questie = _G.Questie
    return type(questie) == "table" and questie.started == true
end

local function questieIsDoable(questID)
    if not QuestieData.QuestieStarted() then return nil end
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
    if not ok or type(db) ~= "table" or type(db.IsDoable) ~= "function" then return nil end
    local ok2, doable = pcall(db.IsDoable, questID)
    if not ok2 then return nil end
    return doable and true or false
end

--- Check the library is present and speaks a contract we understand.
function QuestieData.Detect()
    if state.status == "ready" or state.status == "indexing" then
        return state.status
    end
    local l = lib()
    if not l then
        state.status = "missing"
    elseif type(l.RequireContract) == "function" then
        local ok, supported = pcall(l.RequireContract, QuestieData.REQUIRED_CONTRACT)
        state.status = (ok and supported) and "unknown" or "incompatible"
    else
        state.status = "unknown"
    end
    return state.status
end

function QuestieData.Status()
    return state.status
end

function QuestieData.IsReady()
    return state.status == "ready"
end

---------------------------------------------------------------------------
-- Eligibility
---------------------------------------------------------------------------

local function raceAllowed(mask, raceID)
    if not mask or mask == 0 then return true end
    local l = lib()
    local bitForRace = l and l.Enum and l.Enum.raceMaskById and l.Enum.raceMaskById[raceID]
    if not bitForRace then return true end -- unknown race: don't hide quests
    return ns.Util.HasFlag(mask, bitForRace)
end

local function classAllowed(mask, classID)
    if not mask or mask == 0 or not classID then return true end
    -- Same encoding Questie uses: class ID n is bit 2^(n-1).
    return ns.Util.HasFlag(mask, 2 ^ (classID - 1))
end

--- Static filters that never change for a character: race and class.
local function suitsCharacter(questID, profile)
    return raceAllowed(get("Quest", questID, "requiredRaces"), profile.raceID)
        and classAllowed(get("Quest", questID, "requiredClasses"), profile.classID)
end

local function anyDone(ids, ctx)
    if type(ids) ~= "table" then return false end
    for _, id in ipairs(ids) do
        if ctx.isCompleted(id) or ctx.log[id] then return true end
    end
    return false
end

-- Requirements we can't check reliably; quests with them are left out
-- rather than sending the player somewhere they can't pick anything up.
local UNCHECKED_REQUIREMENTS = {
    "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredSpell",
    "requiredSpecialization", "requiredSourceItems", "requiredRanks",
}

--- Can the character pick up this quest right now?
-- @param ctx { level, faction, log, isCompleted(id) }
--- Quests that can't be picked up at all: Questie's hidden list (where
--- Questie is running) and Data/Unavailable.lua.
function QuestieData.IsUnavailable(questID)
    if ns.Data.UnavailableQuests and ns.Data.UnavailableQuests[questID] then return true end
    local loader = _G.QuestieLoader
    if type(loader) == "table" and type(loader.ImportModule) == "function" then
        local ok, corrections = pcall(loader.ImportModule, loader, "QuestieCorrections")
        local hidden = ok and type(corrections) == "table" and corrections.hiddenQuests
        if type(hidden) == "table" and hidden[questID] then return true end
    end
    return false
end

function QuestieData.IsDoable(questID, ctx)
    if ctx.log[questID] or ctx.isCompleted(questID) then return false end
    if QuestieData.IsUnavailable(questID) then return false end

    local fromQuestie = questieIsDoable(questID)
    if fromQuestie ~= nil then return fromQuestie end

    local maxLevel = get("Quest", questID, "requiredMaxLevel")
    if maxLevel and maxLevel > 0 and ctx.level > maxLevel then return false end

    for _, field in ipairs(UNCHECKED_REQUIREMENTS) do
        local v = get("Quest", questID, field)
        if v ~= nil and v ~= 0 and not (type(v) == "table" and next(v) == nil) then
            return false
        end
    end

    -- Every quest in preQuestGroup must be done.
    local group = get("Quest", questID, "preQuestGroup")
    if type(group) == "table" then
        for _, id in ipairs(group) do
            if not ctx.isCompleted(id) then return false end
        end
    end
    -- At least one quest in preQuestSingle must be done.
    local single = get("Quest", questID, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        local found = false
        for _, id in ipairs(single) do
            if ctx.isCompleted(id) then found = true; break end
        end
        if not found then return false end
    end

    if anyDone(get("Quest", questID, "exclusiveTo"), ctx) then return false end

    local nextInChain = get("Quest", questID, "nextQuestInChain")
    if nextInChain and nextInChain ~= 0 and anyDone({ nextInChain }, ctx) then return false end

    local untilDone = get("Quest", questID, "availableUntilCompleted")
    if untilDone and ctx.isCompleted(untilDone) then return false end

    local startingWith = get("Quest", questID, "availableStartingWith")
    if startingWith and startingWith ~= 0 and not anyDone({ startingWith }, ctx) then return false end

    local disabledBy = get("Quest", questID, "disabledByQuest")
    if disabledBy and ctx.log[disabledBy] then return false end

    local breadcrumbTarget = get("Quest", questID, "breadcrumbForQuestId")
    if breadcrumbTarget and breadcrumbTarget ~= 0 and anyDone({ breadcrumbTarget }, ctx) then return false end

    return true
end

---------------------------------------------------------------------------
-- Locations
---------------------------------------------------------------------------

local FACTION_CODE = { Alliance = "A", Horde = "H" }

local function friendlyTo(npcID, faction)
    local friendly = get("Npc", npcID, "friendlyToFaction")
    local code = FACTION_CODE[faction]
    if not friendly or not code then return true end
    return friendly:find(code, 1, true) ~= nil
end

-- Spawn points are memoised so their world positions are only worked out
-- once per session (Sources caches them on the point tables).
local spawnCache = {}

--- Spawn points for an NPC or object as map points.
local function spawnsOf(entity, id)
    local cacheKey = entity .. ":" .. id
    if spawnCache[cacheKey] then return spawnCache[cacheKey] end
    local points = {}
    spawnCache[cacheKey] = points
    local spawns = get(entity, id, "spawns")
    if type(spawns) ~= "table" then return points end
    for areaID, coords in pairs(spawns) do
        for _, c in ipairs(coords) do
            local p = ns.ZoneMap.ToMapPoint(areaID, c[1], c[2])
            if p then points[#points + 1] = p end
        end
    end
    return points
end

--- Where a "go somewhere" objective is done (QuestieDB triggerEnd: find
--- someone, explore a place, reach a spot), as an actor with points, or nil.
function QuestieData.GetTriggerTarget(questID)
    local trigger = get("Quest", questID, "triggerEnd")
    if type(trigger) ~= "table" or type(trigger[2]) ~= "table" then return nil end
    local points = {}
    for areaID, coords in pairs(trigger[2]) do
        for _, c in ipairs(coords) do
            local p = ns.ZoneMap.ToMapPoint(areaID, c[1], c[2])
            if p then points[#points + 1] = p end
        end
    end
    if #points == 0 then return nil end
    return { kind = "area", id = questID, name = type(trigger[1]) == "string" and trigger[1] or nil, points = points }
end

--- People and objects that matter for a quest, each with its spawn points.
-- @param field "startedBy" | "finishedBy"
local function actors(questID, field, faction)
    local result = {}
    local value = get("Quest", questID, field)
    if type(value) ~= "table" then return result end

    for _, npcID in ipairs(value[1] or {}) do
        if friendlyTo(npcID, faction) then
            result[#result + 1] = {
                kind = "npc", id = npcID,
                name = get("Npc", npcID, "name") or ("NPC " .. npcID),
                points = spawnsOf("Npc", npcID),
            }
        end
    end
    for _, objectID in ipairs(value[2] or {}) do
        result[#result + 1] = {
            kind = "object", id = objectID,
            name = get("Object", objectID, "name") or ("Object " .. objectID),
            points = spawnsOf("Object", objectID),
        }
    end
    return result
end

--- The creatures a quest has you deal with: those to kill and those that
--- drop the items it needs, as a set { [npcID] = true }.
function QuestieData.ObjectiveCreatures(questID)
    local set = {}
    local objectives = get("Quest", questID, "objectives")
    if type(objectives) ~= "table" then return set end
    for _, creature in ipairs(objectives[1] or {}) do set[creature[1]] = true end
    for _, item in ipairs(objectives[3] or {}) do
        for _, npcID in ipairs(get("Item", item[1], "npcDrops") or {}) do set[npcID] = true end
    end
    return set
end

--- Where an NPC stands: its spawn points ({mapID, x, y}).
function QuestieData.GetNpcPoints(npcID)
    if not QuestieData.IsReady() then return {} end
    return spawnsOf("Npc", npcID)
end

--- The items a quest asks you to collect: { {id, name, count} }.
function QuestieData.ObjectiveItems(questID)
    local out = {}
    local objectives = get("Quest", questID, "objectives")
    if type(objectives) ~= "table" then return out end
    for _, item in ipairs(objectives[3] or {}) do
        out[#out + 1] = { id = item[1], name = get("Item", item[1], "name") or ("item " .. item[1]), count = item[2] }
    end
    return out
end

--- NPCs friendly to `faction` that sell an item, as actors with spawns.
function QuestieData.GetVendors(itemID, faction)
    local result = {}
    for _, npcID in ipairs(get("Item", itemID, "vendors") or {}) do
        if friendlyTo(npcID, faction) then
            result[#result + 1] = {
                kind = "npc", id = npcID,
                name = get("Npc", npcID, "name") or ("NPC " .. npcID),
                points = spawnsOf("Npc", npcID),
            }
        end
    end
    return result
end

function QuestieData.GetStarters(questID, faction)
    return actors(questID, "startedBy", faction)
end

function QuestieData.GetFinishers(questID, faction)
    return actors(questID, "finishedBy", faction)
end

--- Where to go for a quest's objectives: creatures to kill, objects to
--- use, and creatures that drop the items it needs.
--- How tough a quest's fights are: for each objective, the lowest
--- minimum level among the creatures that give it, and then the highest
--- of those. nil when no creature levels are known (e.g. only objects).
function QuestieData.ObjectiveLevel(questID)
    local objectives = get("Quest", questID, "objectives")
    if type(objectives) ~= "table" then return nil end
    local hardest
    local function consider(npcIDs)
        local easiest
        for _, npcID in ipairs(npcIDs) do
            local lvl = get("Npc", npcID, "minLevel")
            if type(lvl) == "number" and lvl > 0 and (not easiest or lvl < easiest) then easiest = lvl end
        end
        if easiest and (not hardest or easiest > hardest) then hardest = easiest end
    end
    for _, creature in ipairs(objectives[1] or {}) do consider({ creature[1] }) end
    for _, item in ipairs(objectives[3] or {}) do consider(get("Item", item[1], "npcDrops") or {}) end
    return hardest
end

--- Is a quest too hard for you yet? Its level is more than `levelsAbove`
--- over yours, or the creatures it needs are more than one level beyond
--- that. Returns true and the level to come back at, or false.
--- Is a quest too far below you to be worth doing (more than the guide's
--- greyGap levels under you)? Returns true and the quest's level, or false.
function QuestieData.TooLow(questID, level, rules)
    if QuestieData.IsClassQuest(questID) then return false end -- class quests are always worth it
    local gap = rules and rules.greyGap or GREY_LEVEL_GAP
    local qLevel = get("Quest", questID, "questLevel")
    if type(qLevel) == "number" and qLevel > 0 and qLevel < level - gap then return true, qLevel end
    return false
end

function QuestieData.TooHard(questID, level, rules)
    local above = rules and rules.levelsAbove or LEVELS_ABOVE
    local qLevel = get("Quest", questID, "questLevel")
    local mobLevel = QuestieData.ObjectiveLevel(questID)
    local needed = 0
    if type(qLevel) == "number" and qLevel > level + above then needed = qLevel - above end
    if mobLevel and mobLevel > level + above + 1 then needed = math.max(needed, mobLevel - above - 1) end
    if needed > 0 then return true, needed end
    return false
end

function QuestieData.GetObjectiveTargets(questID)
    local result = {}
    local objectives = get("Quest", questID, "objectives")
    if type(objectives) ~= "table" then return result end

    local function add(kind, entity, id, forItem)
        result[#result + 1] = {
            kind = kind, id = id,
            name = get(entity, id, "name") or "",
            points = spawnsOf(entity, id),
            forItem = forItem, -- item name when this drops a quest item
        }
    end
    for _, creature in ipairs(objectives[1] or {}) do
        add("npc", "Npc", creature[1])
    end
    for _, object in ipairs(objectives[2] or {}) do
        add("object", "Object", object[1])
    end
    for _, item in ipairs(objectives[3] or {}) do
        local itemName = get("Item", item[1], "name")
        for _, npcID in ipairs(get("Item", item[1], "npcDrops") or {}) do
            add("npc", "Npc", npcID, itemName)
        end
        for _, objectID in ipairs(get("Item", item[1], "objectDrops") or {}) do
            add("object", "Object", objectID, itemName)
        end
    end
    return result
end

function QuestieData.GetQuestName(questID)
    return get("Quest", questID, "name")
end

--- True when the quest continues a chain (it has prerequisite quests).
function QuestieData.IsFollowUp(questID)
    for _, field in ipairs({ "preQuestSingle", "preQuestGroup" }) do
        local list = get("Quest", questID, field)
        if type(list) == "table" and #list > 0 then return true end
    end
    return false
end

--- The uiMapID of the zone a quest belongs to (its zone, or where its
--- quest giver stands), or nil.
function QuestieData.QuestMapID(questID)
    local areaID = questArea(questID)
    return areaID and ns.ZoneMap.ToUiMap(areaID) or nil
end

--- Read one field of a QuestieDB entity ("Quest", "Npc", "Item", "Object").
function QuestieData.Field(entity, id, field)
    return get(entity, id, field)
end

-- Guards are indexed under this pseudo-title (see BuildIndex).
QuestieData.GUARD_TITLE = "@guard"
local GUARD_WORDS = { "Guard", "Sentinel", "Grunt", "Deathguard", "Bluffwatcher", "Protector", "Footman" }

--- Does an NPC name look like a town guard ("Stormwind City Guard",
--- "Orgrimmar Grunt", "Darnassus Sentinel", "Deathguard Burgess")?
function QuestieData.IsGuardName(name)
    for _, word in ipairs(GUARD_WORDS) do
        if name:find("%f[%a]" .. word .. "%f[%A]") then return true end
    end
    return false
end

--- XP this quest gives you now, from Questie's XP table (once Questie has
--- started), or nil when it isn't known.
function QuestieData.QuestXP(questID)
    if not QuestieData.QuestieStarted() then return nil end
    local loader = _G.QuestieLoader
    local ok, xpModule = pcall(loader.ImportModule, loader, "QuestXP")
    if not ok or type(xpModule) ~= "table" or type(xpModule.GetQuestLogRewardXP) ~= "function" then return nil end
    local ok2, xp = pcall(xpModule.GetQuestLogRewardXP, xpModule, questID)
    if ok2 and type(xp) == "number" and xp > 0 then return xp end
    return nil
end

--- Normal hostile mobs from `low` to `high` level with spawns on the given
--- maps (uiMapID set), as actors { kind, id, name, minLevel, maxLevel, points }.
function QuestieData.GrindMobs(low, high, maps)
    local out = {}
    for level = math.max(1, low), high do
        for _, id in ipairs(state.mobsByLevel[level] or {}) do
            local points = {}
            for _, p in ipairs(spawnsOf("Npc", id)) do
                if not maps or maps[p.mapID] then points[#points + 1] = p end
            end
            if #points > 0 then
                out[#out + 1] = { kind = "npc", id = id, name = get("Npc", id, "name") or ("Mob " .. id),
                                  minLevel = level, maxLevel = get("Npc", id, "maxLevel") or level, points = points }
            end
        end
    end
    return out
end

--- The lowest level above `level` at which a quest opens on the given maps
--- (uiMapID set), or nil.
function QuestieData.NextQuestLevel(level, maps)
    local best
    for _, q in ipairs(state.candidates) do
        local req = q.requiredLevel or 1
        if req > level and (not best or req < best) then
            local mapID = q.areaID and ns.ZoneMap.ToUiMap(q.areaID)
            if mapID and (not maps or maps[mapID]) then best = req end
        end
    end
    return best
end

--- Is it a group (elite) quest? Questie's quest tags once Questie has
--- started; before that (or without Questie), a quest whose objectives
--- are elite creatures counts as one. Dungeon and raid quests aren't
--- included here - they have their own steps.
local ESCORT_WORDS = { "escort", "protect", "accompany", "lead .- to safety", "guide .- to", "safely to", "safely back" }
local STAY_ALIVE, PARTY_ACCEPT = 1, 2

--- Escort quests: you walk with an NPC (and keep them alive) until the
--- quest completes. Known by their text, or by the "stay alive"/"party
--- accept" flags together with an event to finish.
function QuestieData.IsEscort(questID)
    if not QuestieData.IsReady() then return false end
    local texts = {}
    local objectives = get("Quest", questID, "objectivesText")
    if type(objectives) == "table" then
        for _, t in ipairs(objectives) do texts[#texts + 1] = tostring(t) end
    elseif type(objectives) == "string" then
        texts[1] = objectives
    end
    local trigger = get("Quest", questID, "triggerEnd")
    if type(trigger) == "table" and type(trigger[1]) == "string" then texts[#texts + 1] = trigger[1] end
    local text = table.concat(texts, " "):lower()
    for _, word in ipairs(ESCORT_WORDS) do
        if text:find(word) then return true end
    end
    local flags = tonumber(get("Quest", questID, "questFlags")) or 0
    local escortFlag = flags % 2 == STAY_ALIVE or math.floor(flags / PARTY_ACCEPT) % 2 == 1
    return escortFlag and type(trigger) == "table"
end

function QuestieData.IsGroupQuest(questID)
    if QuestieData.QuestieStarted() then
        local loader = _G.QuestieLoader
        local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
        if ok and type(db) == "table" and type(db.IsGroupQuest) == "function" then
            local ok2, result = pcall(db.IsGroupQuest, questID)
            if ok2 and result then return true end
        end
    end
    return #ns.QuestValue.Elites(questID) > 0
end

--- Is it a class quest (only some classes can take it)?
function QuestieData.IsClassQuest(questID)
    local classes = get("Quest", questID, "requiredClasses")
    return type(classes) == "number" and classes > 0
end

--- Is the quest part of a chain - a follow-up, or one that leads on to
--- another quest? Stand-alone side quests aren't. (Story mode uses this.)
function QuestieData.IsChainQuest(questID)
    if QuestieData.IsFollowUp(questID) or state.leadsOn[questID] then return true end
    local nextInChain = get("Quest", questID, "nextQuestInChain")
    return type(nextInChain) == "number" and nextInChain > 0
end

---------------------------------------------------------------------------
-- Candidate index
---------------------------------------------------------------------------

--- Is the character high enough to pick the quest up? (true if unknown)
function QuestieData.MeetsLevel(questID, level)
    local required = get("Quest", questID, "requiredLevel")
    return not required or required <= level
end

--- Is a quest inside a mode's level window? nil when QuestieDB doesn't know it.
function QuestieData.InLevelWindow(questID, level, rules)
    local qLevel = get("Quest", questID, "questLevel") or get("Quest", questID, "requiredLevel")
    if not qLevel or qLevel <= 0 then return nil end
    local greyGap = rules and rules.greyGap or GREY_LEVEL_GAP
    local above = rules and rules.levelsAbove or LEVELS_ABOVE
    if QuestieData.IsClassQuest(questID) then return qLevel <= level + above end -- never too low
    return qLevel >= level - greyGap and qLevel <= level + above
end

--- Quests in the level window that pass the static race/class filter.
-- @param rules optional mode rules ({ greyGap, levelsAbove })
function QuestieData.GetCandidates(level, rules)
    local greyGap = rules and rules.greyGap or GREY_LEVEL_GAP
    local above = rules and rules.levelsAbove or LEVELS_ABOVE
    local result = {}
    for _, q in ipairs(state.candidates) do
        local qLevel = q.questLevel or q.requiredLevel or 1
        if (q.requiredLevel or 1) <= level
            and qLevel <= level + above
            and (qLevel >= level - greyGap or q.classQuest) then
            result[#result + 1] = q.id
        end
    end
    return result
end

--- A quest with nothing to kill, collect or explore: carry something to
--- someone, or just talk to them. Quick to do on the way at any level.
function QuestieData.IsQuick(questID)
    if get("Quest", questID, "triggerEnd") then return false end -- go somewhere, escort...
    local objectives = get("Quest", questID, "objectives")
    if type(objectives) == "table" then
        -- creatures, objects, items, reputation, kill credit, spell
        for _, kind in ipairs({ 1, 2, 3, 4, 5, 6 }) do
            local list = objectives[kind]
            if type(list) == "table" and next(list) ~= nil then return false end
        end
    end
    return true
end

--- A delivery: nothing to do (QuestieData.IsQuick) and handed in to someone
--- other than whoever gave it, so having it means it's ready to hand in.
--- (A quest handed back to its giver with nothing to count, like searching
--- a farmhouse, still asks for something first.)
function QuestieData.IsDelivery(questID)
    if not QuestieData.IsQuick(questID) then return false end
    local function ids(field)
        local set, any = {}, false
        local list = get("Quest", questID, field)
        for kind = 1, 3 do -- creatures, objects, items
            for _, id in ipairs(type(list) == "table" and type(list[kind]) == "table" and list[kind] or {}) do
                set[kind .. ":" .. id], any = true, true
            end
        end
        return set, any
    end
    local starters = ids("startedBy")
    local finishers, anyFinisher = ids("finishedBy")
    if not anyFinisher then return false end
    for key in pairs(finishers) do
        if starters[key] then return false end
    end
    return true
end

--- Does a quest give anything at all: XP (Questie's calculation, so only
--- once Questie has started) or reputation.
function QuestieData.HasReward(questID)
    local xp = QuestieData.QuestXP(questID)
    if xp and xp > 0 then return true end
    local rep = get("Quest", questID, "reputationReward")
    return type(rep) == "table" and next(rep) ~= nil
end

--- Quests below the guide's level window that are quick (QuestieData.IsQuick):
--- candidates for picking up and handing in as you pass. (Whether they
--- still give anything is checked by the caller, after cheaper checks.)
function QuestieData.GetQuickLowCandidates(level, rules)
    local greyGap = rules and rules.greyGap or GREY_LEVEL_GAP
    local result = {}
    for _, q in ipairs(state.candidates) do
        local qLevel = q.questLevel or q.requiredLevel or 1
        if (q.requiredLevel or 1) <= level and qLevel < level - greyGap and not q.classQuest
            and QuestieData.IsQuick(q.id) then
            result[#result + 1] = q.id
        end
    end
    return result
end

--- Class quests the character can take at this level (any level below,
--- up to the window's top). They're never too low to be worth doing.
function QuestieData.GetClassCandidates(level, rules)
    local above = rules and rules.levelsAbove or LEVELS_ABOVE
    local result = {}
    for _, q in ipairs(state.classQuests or {}) do
        local qLevel = q.questLevel or q.requiredLevel or 1
        if (q.requiredLevel or 1) <= level and qLevel <= level + above then result[#result + 1] = q.id end
    end
    return result
end

--- NPCs with a given title (QuestieDB "subName"), friendly to `faction`,
--- as actors with spawn points. Titles are indexed at login: your class
--- trainer, innkeepers and every profession trainer.
function QuestieData.GetNpcsByTitle(title, faction)
    local result = {}
    for _, npcID in ipairs(state.byTitle[title] or {}) do
        if friendlyTo(npcID, faction) then
            result[#result + 1] = {
                kind = "npc", id = npcID,
                name = get("Npc", npcID, "name") or title,
                points = spawnsOf("Npc", npcID),
            }
        end
    end
    return result
end

--- Flight masters friendly to `faction`, as actors with spawn points.
function QuestieData.GetFlightMasters(faction)
    local result = {}
    for _, title in ipairs(ns.Data.Services.flightMasterTitles or {}) do
        for _, actor in ipairs(QuestieData.GetNpcsByTitle(title, faction)) do
            result[#result + 1] = actor
        end
    end
    return result
end

--- "<Class> Trainer" for this character (set when the index is built).
function QuestieData.ClassTrainerTitle()
    return state.classTitle
end

--- Class trainers for the player's class.
function QuestieData.GetTrainers(faction)
    return state.classTitle and QuestieData.GetNpcsByTitle(state.classTitle, faction) or {}
end

--- The zone a quest belongs to: its zoneOrSort when that's a real area,
--- otherwise where its first quest giver stands.
questArea = function(questID)
    local zoneOrSort = get("Quest", questID, "zoneOrSort")
    if type(zoneOrSort) == "number" and zoneOrSort > 0 then
        return zoneOrSort
    end
    local startedBy = get("Quest", questID, "startedBy")
    if type(startedBy) ~= "table" then return nil end
    for index, entity in ipairs({ "Npc", "Object" }) do
        for _, id in ipairs(startedBy[index] or {}) do
            local spawns = get(entity, id, "spawns")
            if type(spawns) == "table" then
                local areaID = next(spawns)
                if areaID then return areaID end
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Dungeons
---------------------------------------------------------------------------

local function normaliseName(name)
    return (name or ""):lower():gsub("^the%s+", ""):gsub("[^%a]", "")
end

local dungeonByArea = {} -- areaID -> Data.Dungeons entry, or false

--- The dungeon (from Data/Dungeons.lua) an area ID belongs to, matched by
--- the area's name ("The Deadmines" and "Deadmines" both match).
function QuestieData.DungeonForArea(areaID)
    if not areaID then return nil end
    local cached = dungeonByArea[areaID]
    if cached ~= nil then return cached or nil end
    local wanted = normaliseName(ns.GameApi.GetAreaName(areaID))
    local found = false
    if wanted ~= "" then
        for _, d in ipairs(ns.Data.Dungeons) do
            if normaliseName(d.name) == wanted then found = d; break end
        end
    end
    dungeonByArea[areaID] = found
    return found or nil
end

--- The dungeon a quest takes place in, or nil.
function QuestieData.DungeonOf(questID)
    local zoneOrSort = get("Quest", questID, "zoneOrSort")
    if type(zoneOrSort) == "number" and zoneOrSort > 0 then
        return QuestieData.DungeonForArea(zoneOrSort)
    end
    return nil
end

--- Every indexed quest for this character whose zone is `mapID`,
--- regardless of level. Used by the guide browser's quest overview.
function QuestieData.GetQuestsForMap(mapID)
    local result = {}
    for _, q in ipairs(state.candidates) do
        if q.areaID and ns.ZoneMap.ToUiMap(q.areaID) == mapID then
            result[#result + 1] = q
        end
    end
    return result
end

local function allIds(entity)
    local l = lib()
    local e = l and l[entity]
    if not e or type(e.GetAllIds) ~= "function" then return {} end
    local ok, ids = pcall(e.GetAllIds)
    return (ok and type(ids) == "table") and ids or {}
end

--- Build the candidate and trainer index in small batches so the game
--- doesn't stall. Calls onDone() when finished.
-- @param profile from Character.Detect plus raceID
-- @param schedule fn(callback) that runs callback on a later frame
function QuestieData.BuildIndex(profile, schedule, onDone)
    if QuestieData.Detect() ~= "unknown" then
        if onDone then onDone(state.status) end
        return
    end
    state.status = "indexing"
    state.candidates, state.byTitle, state.leadsOn, state.mobsByLevel = {}, {}, {}, {}
    state.classQuests = {}

    -- NPC titles worth indexing: class trainer, innkeepers, profession trainers.
    local services = ns.Data.Services
    local titles = { [services.innkeeperTitle] = true }
    if services.auctioneerTitle then titles[services.auctioneerTitle] = true end
    state.classTitle = profile.class and (profile.class.name .. " Trainer") or nil
    if state.classTitle then titles[state.classTitle] = true end
    for _, p in ipairs(services.professions) do titles[p .. " Trainer"] = true end
    for _, t in ipairs(services.flightMasterTitles or {}) do titles[t] = true end
    local work = coroutine.create(function()
        local count = 0
        for _, id in ipairs(allIds("Quest")) do
            if suitsCharacter(id, profile) then
                local reqLevel = get("Quest", id, "requiredLevel")
                -- Remember which quests lead on to this one.
                for _, field in ipairs({ "preQuestSingle", "preQuestGroup" }) do
                    local pre = get("Quest", id, field)
                    if type(pre) == "table" then
                        for _, preID in ipairs(pre) do state.leadsOn[preID] = true end
                    end
                end
                if (reqLevel or 1) <= ns.Util.MAX_LEVEL then
                    local entry = {
                        id = id,
                        requiredLevel = reqLevel,
                        questLevel = get("Quest", id, "questLevel"),
                        areaID = questArea(id),
                        classQuest = QuestieData.IsClassQuest(id),
                    }
                    state.candidates[#state.candidates + 1] = entry
                    if entry.classQuest then state.classQuests[#state.classQuests + 1] = entry end
                end
            end
            count = count + 1
            if count % SCAN_BATCH == 0 then coroutine.yield() end
        end
        for _, id in ipairs(allIds("Npc")) do
            local title = get("Npc", id, "subName")
            -- Titles are matched loosely ("Shaman Trainer", "Shaman trainer ").
            if type(title) == "string" then
                local tidy = title:gsub("^%s+", ""):gsub("%s+$", "")
                if not titles[tidy] then
                    for t in pairs(titles) do
                        if t:lower() == tidy:lower() then tidy = t; break end
                    end
                end
                title = tidy
            end
            if title and titles[title] then
                state.byTitle[title] = state.byTitle[title] or {}
                table.insert(state.byTitle[title], id)
            end
            -- Normal hostile mobs by level (for the Grind step).
            local minLevel, rank = get("Npc", id, "minLevel"), get("Npc", id, "rank")
            local friendly = get("Npc", id, "friendlyToFaction")
            if type(minLevel) == "number" and minLevel >= 1 and minLevel <= 63 and (rank or 0) == 0
                and (friendly == nil or friendly == "") then
                state.mobsByLevel[minLevel] = state.mobsByLevel[minLevel] or {}
                table.insert(state.mobsByLevel[minLevel], id)
            end
            -- Town guards (for "pull the elite to the guards" tips).
            local name = get("Npc", id, "name")
            if type(name) == "string" and QuestieData.IsGuardName(name) then
                state.byTitle[QuestieData.GUARD_TITLE] = state.byTitle[QuestieData.GUARD_TITLE] or {}
                table.insert(state.byTitle[QuestieData.GUARD_TITLE], id)
            end
            count = count + 1
            if count % SCAN_BATCH == 0 then coroutine.yield() end
        end
    end)

    local function step()
        local ok, err = coroutine.resume(work)
        if not ok then
            state.status = "incompatible"
            ns.Util.Print("QuestieDB scan failed: " .. tostring(err))
            if onDone then onDone(state.status) end
        elseif coroutine.status(work) == "dead" then
            state.status = "ready"
            if onDone then onDone(state.status) end
        else
            schedule(step)
        end
    end
    step()
end

---------------------------------------------------------------------------
-- Search (guide editor)
---------------------------------------------------------------------------

local searchIndex -- list of { id, name, lower } for every quest in QuestieDB

local function buildSearchIndex()
    searchIndex = {}
    for _, id in ipairs(allIds("Quest")) do
        local name = get("Quest", id, "name")
        if type(name) == "string" and name ~= "" then
            searchIndex[#searchIndex + 1] = { id = id, name = name, lower = name:lower() }
        end
    end
end

--- What QuestieDB knows about a quest: { id, name, level, requiredLevel,
--- zone }. Works for unknown quests too (name "Quest <id>", level 0).
local SKILL_NAMES = {
    [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy",
    [182] = "Herbalism", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring", [202] = "Engineering",
    [333] = "Enchanting", [356] = "Fishing", [393] = "Skinning", [633] = "Lockpicking", [762] = "Riding",
}
local STANDINGS = { { 42000, "Exalted" }, { 21000, "Revered" }, { 9000, "Honored" }, { 3000, "Friendly" }, { 0, "Neutral" } }
local SEASONAL_SORT = -22

local function standingName(value)
    for _, s in ipairs(STANDINGS) do
        if value >= s[1] then return s[2] end
    end
    return "Neutral"
end

--- Your rank in a profession or skill, or nil if you don't have it.
local function skillRank(skillName)
    if not (GetNumSkillLines and GetSkillLineInfo) then return nil end
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank = GetSkillLineInfo(i)
        if not isHeader and name == skillName then return rank or 0 end
    end
    return nil
end

local function questNames(ids)
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = QuestieData.GetQuestName(id) or ("quest " .. id) end
    return table.concat(names, ", ")
end

--- What a quest needs before its giver will offer it, as short lines for
--- the player ("Finish Wanted: Lieutenant Fangore first", "Needs Cooking
--- 50"). Only requirements that aren't met, or can't be checked, are
--- listed. Empty when there's nothing known.
-- @param ctx { isCompleted(id), log } (as for IsDoable)
-- @return lines, and { quests = {unfinished earlier quests}, oneOf = bool
--         (any one of them will do), blocked = bool (something other than
--         quests is missing) }
function QuestieData.Requirements(questID, ctx)
    local out = {}
    local info = { quests = {}, oneOf = false, blocked = false }
    if not QuestieData.IsReady() then return out, info end
    local L = ns.L
    local done = ctx and ctx.isCompleted or ns.GameApi.IsQuestCompleted
    local log = ctx and ctx.log or {}

    local group = get("Quest", questID, "preQuestGroup")
    if type(group) == "table" then
        local missing = {}
        for _, id in ipairs(group) do if not done(id) then missing[#missing + 1] = id end end
        if #missing > 0 then
            out[#out + 1] = L.NEEDS_QUESTS_FMT:format(questNames(missing))
            for _, id in ipairs(missing) do info.quests[#info.quests + 1] = id end
        end
    end
    local single = get("Quest", questID, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        local any = false
        for _, id in ipairs(single) do if done(id) then any = true; break end end
        if not any then
            out[#out + 1] = (#single == 1 and L.NEEDS_QUESTS_FMT or L.NEEDS_ONE_OF_FMT):format(questNames(single))
            for _, id in ipairs(single) do info.quests[#info.quests + 1] = id end
            info.oneOf = #single > 1 and #info.quests == #single
        end
    end

    local skill = get("Quest", questID, "requiredSkill")
    if type(skill) == "table" and skill[1] then
        local name = SKILL_NAMES[skill[1]] or ("skill " .. skill[1])
        local need = skill[2] or 1
        local have = skillRank(name)
        if not have or have < need then
            out[#out + 1] = L.NEEDS_SKILL_FMT:format(name, need)
            info.blocked = true
        end
    end

    local rep = get("Quest", questID, "requiredMinRep")
    if type(rep) == "table" and rep[1] then
        local name, value = nil, nil
        if GetFactionInfoByID then
            local fname, _, _, _, _, barValue = GetFactionInfoByID(rep[1])
            name, value = fname, barValue
        end
        if not value or value < (rep[2] or 0) then
            out[#out + 1] = L.NEEDS_REP_FMT:format(standingName(rep[2] or 0), name or ("faction " .. rep[1]))
            info.blocked = true
        end
    end

    local spell = get("Quest", questID, "requiredSpell")
    if type(spell) == "number" and spell > 0 then
        local known = (IsPlayerSpell and IsPlayerSpell(spell)) or (IsSpellKnown and IsSpellKnown(spell))
        if not known then
            local name = GetSpellInfo and GetSpellInfo(spell)
            out[#out + 1] = L.NEEDS_SPELL_FMT:format(name or ("spell " .. spell))
            info.blocked = true
        end
    end

    local items = get("Quest", questID, "requiredSourceItems")
    if type(items) == "table" then
        for _, item in ipairs(items) do
            if not (GetItemCount and GetItemCount(item) > 0) then
                out[#out + 1] = L.NEEDS_ITEM_FMT:format(get("Item", item, "name") or ("item " .. item))
                info.blocked = true
            end
        end
    end

    local exclusive = get("Quest", questID, "exclusiveTo")
    if type(exclusive) == "table" then
        local blocking = {}
        for _, id in ipairs(exclusive) do
            if log[id] or done(id) then blocking[#blocking + 1] = id end
        end
        if #blocking > 0 then
            out[#out + 1] = L.NEEDS_NOT_WITH_FMT:format(questNames(blocking))
            info.blocked = true
        end
    end

    if get("Quest", questID, "zoneOrSort") == SEASONAL_SORT then
        out[#out + 1] = L.NEEDS_HOLIDAY
        info.blocked = true
    end
    return out, info
end

--- The quest's own "what to do" text (its objectives summary), or nil.
function QuestieData.ObjectiveText(questID)
    if not QuestieData.IsReady() then return nil end
    local text = get("Quest", questID, "objectivesText")
    if type(text) == "table" then
        local parts = {}
        for _, t in ipairs(text) do
            if type(t) == "string" and t ~= "" then parts[#parts + 1] = t end
        end
        text = table.concat(parts, " ")
    end
    if type(text) ~= "string" or text == "" then return nil end
    return text
end

function QuestieData.Describe(id, name)
    local zoneOrSort = get("Quest", id, "zoneOrSort")
    local zone = type(zoneOrSort) == "number" and zoneOrSort > 0
        and ns.GameApi.GetAreaName(zoneOrSort) or nil
    return {
        id = id,
        name = name or get("Quest", id, "name") or ("Quest " .. id),
        level = get("Quest", id, "questLevel") or 0,
        requiredLevel = get("Quest", id, "requiredLevel") or 0,
        zone = zone,
    }
end

--- Find quests by part of their name, or by quest ID. Searches every quest
--- in QuestieDB (any race, class or faction) so guides can be written for
--- other characters too.
-- @return list of { id, name, level, requiredLevel, zone } (at most `limit`)
function QuestieData.Search(query, limit)
    limit = limit or 50
    local results = {}
    if not lib() then return results end
    query = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if query == "" then return results end
    if not searchIndex then buildSearchIndex() end

    local describe = QuestieData.Describe

    -- An exact quest ID comes first.
    local asNumber = tonumber(query)
    if asNumber then
        local name = get("Quest", asNumber, "name")
        if name then results[1] = describe(asNumber, name) end
    end

    -- Names starting with the text, then names containing it.
    local starts, contains = {}, {}
    for _, q in ipairs(searchIndex) do
        if q.id ~= asNumber then
            local at = q.lower:find(query, 1, true)
            if at == 1 then starts[#starts + 1] = q
            elseif at then contains[#contains + 1] = q end
        end
    end
    local byName = function(a, b)
        if a.lower ~= b.lower then return a.lower < b.lower end
        return a.id < b.id
    end
    table.sort(starts, byName)
    table.sort(contains, byName)
    for _, list in ipairs({ starts, contains }) do
        for _, q in ipairs(list) do
            if #results >= limit then return results end
            results[#results + 1] = describe(q.id, q.name)
        end
    end
    return results
end

--- Forget everything (tests, or after a level-up changes the race/class view).
--- Forget converted spawn points (after map lookups get better, e.g. when
--- Questie finishes starting up).
function QuestieData.ResetSpawns()
    spawnCache = {}
end

function QuestieData.Reset()
    if ns.StepList then ns.StepList.ResetCache() end
    state.status = "unknown"
    state.candidates, state.byTitle, state.classTitle, state.leadsOn = {}, {}, nil, {}
    state.mobsByLevel = {}
    spawnCache = {}
    dungeonByArea = {}
    searchIndex = nil
end
