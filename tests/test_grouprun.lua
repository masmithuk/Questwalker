-- Group quests in the same zone are done with the same group, and may be
-- a few levels higher than solo quests. Like A Dark Threat Looms,
-- Mercenaries and WANTED: Chok'sul in Loch Modan.

local fixtures = require("fixtures")

local function acceptOf(state, id)
    for _, s in ipairs(state.steps) do
        if s.kind == "ACCEPT" then
            for _, q in ipairs(s.questIDs or {}) do if q == id then return s end end
        end
    end
    return nil
end

--- Speedrun at level 8, with three Durotar quests near the Foreman:
---   130 elite, level 9    (the one you have a group for)
---   131 elite, level 12   (4 above you: past Speedrun's +2, within a group's +5)
---   132 solo,  level 12   (still too high on your own)
local function setup(T)
    local ns, mock = T.fresh()
    local db = fixtures.durotar(mock, { level = 8, mode = "efficient" })
    for _, g in ipairs(ns.Library.List()) do
        if g.builtin then g.rules.minRate, g.rules.rateBonus = 0, 0 end
    end
    QuestwalkerCharDB.guide.trainedLevel = 60
    db.Npc[2010] = { name = "Dam Saboteur", rank = 1, minLevel = 9, maxLevel = 9, spawns = { [14] = { { 52, 55 } } } }
    -- The chief is ~190 yd from the Foreman and ~220 from the saboteurs: not "the same place".
    db.Npc[2011] = { name = "Ogre Chief", rank = 1, minLevel = 12, maxLevel = 12, spawns = { [14] = { { 35, 40 } } } }
    db.Npc[2012] = { name = "Big Boar", minLevel = 12, maxLevel = 12, spawns = { [14] = { { 51, 56 } } } }
    db.Quest[130] = { name = "A Dark Threat", startedBy = { { 1002 } }, finishedBy = { { 1002 } },
                      requiredLevel = 6, questLevel = 9, objectives = { { { 2010 } } } }
    db.Quest[131] = { name = "WANTED: Ogre Chief", startedBy = { { 1002 } }, finishedBy = { { 1002 } },
                      requiredLevel = 7, questLevel = 12, objectives = { { { 2011 } } } }
    db.Quest[132] = { name = "Big Boar", startedBy = { { 1002 } }, finishedBy = { { 1002 } },
                      requiredLevel = 7, questLevel = 12, objectives = { { { 2012 } } } }
    return ns, mock, db
end

return {
    { "on one group quest: the zone's other group quests come with it", function(T)
        local ns, mock = setup(T)
        fixtures.addToLog(mock, 130, "A Dark Threat", false, { "Dam Saboteur slain: 0/1" })
        local state = fixtures.login(ns)
        local step = acceptOf(state, 131)
        T.truthy(step, "the level 12 group quest is offered at 8")
        T.contains(step.lines, "  Group quest in the same zone as A Dark Threat: do them with the same group.")
        T.truthy(not acceptOf(state, 132), "a level 12 solo quest is still too high")
    end },

    { "group quests get a few extra levels, solo quests don't", function(T)
        local ns = setup(T)
        fixtures.login(ns)
        local ctx = ns.Engine.BuildContext()
        T.eq(ns.Sources.LevelRules(ctx, 131).levelsAbove, 2 + ns.Sources.GROUP_LEVELS_EXTRA)
        T.eq(ns.Sources.LevelRules(ctx, 132).levelsAbove, 2)
        T.eq(table.concat(ns.Sources.SameGroupRun(ctx, 131, { 130, 132, 101 }), ","), "130")
    end },

    { "a group quest in your log isn't held back for the solo limit", function(T)
        local ns, mock = setup(T)
        fixtures.addToLog(mock, 131, "WANTED: Ogre Chief", false, { "Ogre Chief slain: 0/1" })
        local state = fixtures.login(ns)
        local held = false
        for _, h in ipairs(state.onHold) do if h.title == "WANTED: Ogre Chief" then held = true end end
        T.truthy(not held, "doable with a group now")
    end },

    { "with group quests turned off, none of it applies", function(T)
        local ns, mock = setup(T)
        ns.Settings.account.guide.groupQuests = false
        fixtures.addToLog(mock, 130, "A Dark Threat", false, { "Dam Saboteur slain: 0/1" })
        local state = fixtures.login(ns)
        T.truthy(not acceptOf(state, 131))
        local ctx = ns.Engine.BuildContext()
        T.eq(#ns.Sources.SameGroupRun(ctx, 131, { 130 }), 0)
    end },
}
