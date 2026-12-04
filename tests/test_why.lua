-- /qw why: which check keeps a quest out of the plan.

local fixtures = require("fixtures")

local function why(ns, id)
    local ctx = ns.Engine.BuildContext()
    ns.Sources.DoableQuests(ctx)
    return table.concat(ns.Sources.Explain(ctx, id, ns.Engine.state.steps), "\n")
end

local function speedrun(T, level)
    local ns, mock = T.fresh()
    local db = fixtures.durotar(mock, { level = level or 8, mode = "efficient" })
    QuestwalkerCharDB.guide.trainedLevel = 60
    return ns, mock, db
end

return {
    { "a planned quest says which step it's in", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.contains(why(ns, 102), "It's planned: step")
    end },

    { "quests QuestieDB doesn't know", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.contains(why(ns, 99999), "isn't in QuestieDB")
    end },

    { "too far below the guide's window", function(T)
        local ns = speedrun(T, 7)
        fixtures.login(ns)
        T.contains(why(ns, 108), "Too low: level 1, and your guide skips quests more than 5 levels below you")
    end },

    { "too high, and not your level yet", function(T)
        local ns, _, db = speedrun(T, 8)
        db.Quest[104].requiredLevel, db.Quest[104].questLevel = 8, 12
        fixtures.login(ns)
        T.contains(why(ns, 104), "Too high: level 12")
        T.contains(why(ns, 109), "You need to be level 30")
    end },

    { "not for your race, already done, skipped", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        mock.completed[102] = true
        QuestwalkerCharDB.guide.skipped[101] = true
        fixtures.login(ns)
        T.contains(why(ns, 105), "isn't for your race")
        T.contains(why(ns, 102), "already done")
        T.contains(why(ns, 101), "You skipped it")
    end },

    { "an earlier quest is needed first", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.contains(why(ns, 103), "Needs: finish Vile Familiars first")
    end },

    { "quest giver outside the guide's zones names the maps", function(T)
        local ns, _, db = speedrun(T, 8) -- Speedrun's zone at 8 is Durotar
        db.Quest[104].requiredLevel, db.Quest[104].questLevel = 6, 9
        fixtures.login(ns)
        local text = why(ns, 104)
        T.contains(text, "Its quest giver (Barrens Scout, map 1413) isn't in your guide's zones")
        T.contains(text, "Durotar (map 1411)")
    end },

    { "objectives too far from the giver (Speedrun's detour limit)", function(T)
        local ns, _, db = speedrun(T, 8)
        db.Quest[112] = { name = "Long Walk", startedBy = { { 1002 } }, requiredLevel = 4, questLevel = 6,
                          objectives = { { { 2002 } } } }
        db.Npc[2002] = { name = "Distant Boar", spawns = { [14] = { { 95, 95 } } } }
        for _, g in ipairs(ns.Library.List()) do
            if g.builtin then g.rules.minRate = 0 end
        end
        fixtures.login(ns)
        T.contains(why(ns, 112), "Out of the way: its nearest objective is")
    end },

    { "in your log: planned, unless held back", function(T)
        local ns, mock, db = speedrun(T, 8)
        db.Quest[101].questLevel = 15
        fixtures.addToLog(mock, 101, "Vile Familiars", false)
        fixtures.login(ns)
        T.contains(why(ns, 101), "on hold until level 13")
    end },

    { "in your log but skipped says so, not planned", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.addToLog(mock, 101, "Vile Familiars", false)
        QuestwalkerCharDB.guide.skipped[101] = true
        fixtures.login(ns)
        T.contains(why(ns, 101), "You skipped it")
    end },

    { "/qw why picks the quest you're on when several share a name", function(T)
        local ns, mock, db = speedrun(T, 8)
        mock.completed[102] = true
        db.Quest[114] = { name = "Lazy Peons", startedBy = { { 1001 } }, requiredLevel = 1, questLevel = 6,
                          objectives = { { { 2001 } } } }
        db.Quest[115] = { name = "Lazy Peons", startedBy = { { 1001 } }, requiredLevel = 1, questLevel = 7,
                          objectives = { { { 2001 } } } }
        fixtures.addToLog(mock, 115, "Lazy Peons", false)
        fixtures.login(ns)
        ns.Commands.Handle("why lazy peons")
        local text = table.concat(mock.printed, "\n")
        T.contains(text, "why: Lazy Peons (115)")
        T.contains(text, "Also matching: Lazy Peons (114), Lazy Peons (102)")
    end },

    { "/qw why takes a name or an ID and prints to chat", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        ns.Commands.Handle("why 102")
        T.contains(mock.printed[#mock.printed], "why: It's planned")
        ns.Commands.Handle("why lazy peons")
        T.contains(mock.printed[#mock.printed], "why: It's planned")
        ns.Commands.Handle("why no such quest at all")
        T.contains(mock.printed[#mock.printed], "No quest called")
        ns.Commands.Handle("why")
        T.contains(mock.printed[#mock.printed], "Usage: /qw why")
    end },
}
