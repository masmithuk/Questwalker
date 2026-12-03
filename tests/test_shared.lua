-- Quests that share enemies are picked up together, before the killing.
-- Like The People's Militia (kill Defias) and Red Leather Bandanas
-- (bandanas drop from Defias).

local fixtures = require("fixtures")

local function bandanas(db)
    -- Quest 106 wants bandanas, which drop from 2001 (101's creature).
    db.Item[5002] = { name = "Red Leather Bandana", npcDrops = { 2001 } }
    db.Quest[106].objectives = { nil, nil, { { 5002, 15 } } }
    db.Quest[106].requiredClasses = nil
end

--- Quest 113: kill a boss (2003) standing at x, y in Durotar.
local function boss(db, x, y)
    db.Quest[113] = { name = "The Familiar's Master", startedBy = { { 1002 } }, finishedBy = { { 1002 } },
                      requiredLevel = 3, questLevel = 6, objectives = { { { 2003 } } } }
    db.Npc[2003] = { name = "Master of Familiars", spawns = { [14] = { { x, y } } } }
end

local function acceptOf(state, id)
    for i, s in ipairs(state.steps) do
        if s.kind == "ACCEPT" then
            for _, q in ipairs(s.questIDs or {}) do if q == id then return s, i end end
        end
    end
    return nil
end

return {
    { "spots quests that share enemies, through item drops too", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        bandanas(db)
        fixtures.login(ns)
        local ctx = ns.Engine.BuildContext()
        T.eq(table.concat(ns.Sources.SharedEnemies(ctx, 106, { 101, 102 }), ","), "101")
        T.eq(#ns.Sources.SharedEnemies(ctx, 102, { 101 }), 0)
    end },

    { "on the kill quest already: the bandanas come first", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        bandanas(db)
        fixtures.addToLog(mock, 101, "The People's Militia", false, { "Defias slain: 0/15" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        local state = fixtures.login(ns)
        local step, index = acceptOf(state, 106)
        T.truthy(step, "the bandana quest is planned")
        local killAt
        for i, s in ipairs(state.steps) do if s.key == "complete:101" then killAt = i end end
        T.truthy(killAt and index < killAt, "before the killing")
        T.contains(step.lines, "  Same enemies as The People's Militia: take it first and do them together.")
    end },

    { "even from far down the guide's list", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        bandanas(db)
        local quests = { { id = 102 } }
        for i = 1, 12 do quests[#quests + 1] = { step = "note", text = "Filler " .. i } end
        quests[#quests + 1] = { id = 106 }
        QuestwalkerDB.guides["custom-shared"] = {
            format = "Questwalker guide", version = 2, name = "Shared", basedOn = "efficient",
            rules = { maxAccept = 1 }, quests = quests,
            bands = { { levels = { 1, 60 }, zones = { "Durotar" } } },
        }
        ns.Library.Init()
        QuestwalkerCharDB.routeId = "custom-shared"
        QuestwalkerCharDB.guide.trainedLevel = 60
        fixtures.addToLog(mock, 101, "The People's Militia", false, { "Defias slain: 0/15" })
        local state = fixtures.login(ns)
        local step = acceptOf(state, 106)
        T.truthy(step and not step.passBy, "planned, not just if passing")
    end },

    { "already heading out to kill: a quest giver nearby with the same enemies comes first", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        bandanas(db)
        fixtures.addToLog(mock, 101, "The People's Militia", false, { "Defias slain: 0/15" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        fixtures.login(ns)
        ns.Engine.state.currentKey = "complete:101" -- the kill step is the one you're on
        ns.Engine.Replan()
        local state = ns.Engine.state
        local step, index = acceptOf(state, 106)
        local killAt
        for i, s in ipairs(state.steps) do if s.key == "complete:101" then killAt = i end end
        T.truthy(step and killAt and index < killAt, "the pick-up goes before the kills")
        T.eq(step.onTheWayTo, "complete:101")
    end },

    ---------------------------------------------------------------------
    -- The same place: a camp and its boss
    ---------------------------------------------------------------------
    { "a boss in the camp you're clearing is picked up first", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        boss(db, 61, 61) -- 14 yards from a Vile Familiar spawn at 60,60
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 0/8" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        local state = fixtures.login(ns)
        local step, index = acceptOf(state, 113)
        T.truthy(step, "the boss quest is planned")
        T.contains(step.lines, "  Same place as Vile Familiars: take it first and do them together.")
        local killAt
        for i, s in ipairs(state.steps) do
            for _, id in ipairs(s.questIDs or {}) do if id == 101 and s.kind == "COMPLETE" then killAt = i end end
        end
        T.truthy(killAt and index < killAt, "before the killing")
        local ctx = ns.Engine.BuildContext()
        T.eq(table.concat(ns.Sources.SameArea(ctx, 113, { 101, 102 }), ","), "101")
    end },

    { "Speedrun's detour limit doesn't apply to a boss where you're going anyway", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 8, mode = "efficient" })
        for _, g in ipairs(ns.Library.List()) do
            if g.builtin then g.rules.minRate, g.rules.rateBonus = 0, 0 end
        end
        db.Npc[2001].spawns[14][#db.Npc[2001].spawns[14] + 1] = { 94, 94 }
        boss(db, 95, 95) -- about 620 yards from the Foreman, who gives it
        QuestwalkerCharDB.guide.trainedLevel = 60
        local ctx0 = fixtures.login(ns) and ns.Engine.BuildContext()
        ns.Sources.DoableQuests(ctx0)
        T.contains(table.concat(ns.Sources.Explain(ctx0, 113), "\n"), "Out of the way", "on its own, too far")
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 0/8" })
        ns:FireEvent("QUEST_ACCEPTED", 101)
        ns.Engine.Replan()
        T.truthy(acceptOf(ns.Engine.state, 113), "offered with the camp quest under way")
    end },

    { "places far apart, or a quest found all over the zone, don't count", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        boss(db, 90, 10) -- nowhere near the familiars
        db.Quest[114] = { name = "Everywhere", startedBy = { { 1002 } }, requiredLevel = 1, questLevel = 5,
                          objectives = { { { 2004 } } } }
        db.Npc[2004] = { name = "Roaming Boar", spawns = { [14] = { { 5, 5 }, { 60, 61 }, { 99, 99 } } } }
        fixtures.login(ns)
        local ctx = ns.Engine.BuildContext()
        T.eq(#ns.Sources.SameArea(ctx, 113, { 101 }), 0, "too far apart")
        T.eq(#ns.Sources.SameArea(ctx, 114, { 101 }), 0, "spread over the whole zone")
    end },
}
