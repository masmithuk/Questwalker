-- Guide engine end to end: events in, steps and waypoints out.

local fixtures = require("fixtures")

local function guideStatus()
    return QuestwalkerGuideFrame.status:GetText() or ""
end

local function hasKey(state, key)
    return fixtures.findStep(state, key) ~= nil
end

return {
    { "plans quest givers and the trainer in walking order", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        local state = fixtures.login(ns)
        local titles = fixtures.titles(state)
        T.eq(titles[1], "Talk to Foreman Thazz'ril", "nearest first (20 yd)")
        T.eq(titles[2], "Train at Mai'ah", "then trainer (level 8 training due)")
        T.eq(titles[3], "Talk to Zureetha Fargaze")
        T.eq(#state.steps, 3, "ineligible quests left out")
    end },

    { "sets the built-in map pin when TomTom is absent", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.eq(mock.userWaypoint.uiMapID, 1411)
        T.eq(mock.userWaypoint.y, 0.52)
    end },

    { "uses TomTom when installed and swaps waypoints between steps", function(T)
        local ns, mock = T.fresh()
        local tt = mock.installTomTom()
        fixtures.durotar(mock)
        mock.completed[108] = true -- Story mode would keep us at the Foreman for it
        fixtures.login(ns)
        T.eq(#tt.waypoints, 1)
        T.eq(tt.waypoints[1].title, "Talk to Foreman Thazz'ril")
        T.eq(mock.userWaypoint, nil, "no built-in pin too")

        -- Accept the Foreman's quest: that step goes, the arrow moves on.
        fixtures.addToLog(mock, 102, "Lazy Peons", false, { "Peons awoken: 0/5" })
        ns:FireEvent("QUEST_ACCEPTED", 102)
        T.eq(#tt.removed, 1, "old waypoint removed")
        T.eq(tt.waypoints[#tt.waypoints].title, "Train at Mai'ah")
    end },

    { "picking up a quest you skipped brings it back", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        QuestwalkerCharDB.guide.skipped[101] = true
        QuestwalkerCharDB.guide.skipped[102] = true
        fixtures.login(ns)
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 0/8" })
        ns:FireEvent("QUEST_ACCEPTED", 101)
        ns.Engine.Replan()
        T.eq(QuestwalkerCharDB.guide.skipped[101], nil, "no longer skipped")
        T.truthy(hasKey(ns.Engine.state, "complete:101"), "its objectives are a step")
        -- Classic clients send the quest log index first, then the quest ID.
        fixtures.addToLog(mock, 102, "Lazy Peons", false, { "Peons awoken: 0/5" })
        ns:FireEvent("QUEST_ACCEPTED", 2, 102)
        ns.Engine.Replan()
        T.eq(QuestwalkerCharDB.guide.skipped[102], nil, "two-argument form too")
        T.truthy(hasKey(ns.Engine.state, "complete:102"))
    end },

    { "accepted quests become objective steps with live progress", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 2/8" })
        local state = fixtures.login(ns)
        local step = fixtures.findStep(state, "complete:101")
        T.truthy(step, "objective step")
        T.eq(step.lines[2], "  Vile Familiar slain: 2/8")
        T.eq(step.target.x, 0.6, "nearest familiar spawn from QuestieDB")
    end },

    { "Blizzard's quest waypoint beats QuestieDB for objectives", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.addToLog(mock, 101, "Vile Familiars", false)
        mock.questWaypoints[101] = { mapID = 1411, x = 0.3, y = 0.3 }
        local state = fixtures.login(ns)
        T.eq(fixtures.findStep(state, "complete:101").target.x, 0.3)
    end },

    { "a go-somewhere objective in another zone: Questie's spot, not the game's route stop", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        -- Like Resupplying the Excavation: find Huldar on a road in another zone.
        db.Quest[106].requiredClasses = nil
        db.Quest[106].objectives = nil
        db.Quest[106].triggerEnd = { "Find Huldar, Miran, and Saean", { [17] = { { 56.4, 66.0 } } } }
        fixtures.addToLog(mock, 106, "Resupplying the Excavation", false, { "Find Huldar, Miran, and Saean" })
        mock.questWaypoints[106] = { mapID = 1411, x = 0.9, y = 0.5 } -- the game's route: out of this zone
        local state = fixtures.login(ns)
        local step = fixtures.findStep(state, "complete:106")
        T.truthy(step, "objective step")
        T.eq(step.target.mapID, 1413, "the road in the other zone")
        T.eq(step.target.x, 0.564)
    end },

    { "the game's marker still wins when it's on the same map as Questie's spot", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Quest[106].requiredClasses = nil
        db.Quest[106].objectives = nil
        db.Quest[106].triggerEnd = { "Find Huldar", { [17] = { { 56.4, 66.0 } } } }
        fixtures.addToLog(mock, 106, "Resupplying the Excavation", false, { "Find Huldar" })
        mock.questWaypoints[106] = { mapID = 1413, x = 0.56, y = 0.67 }
        local state = fixtures.login(ns)
        T.eq(fixtures.findStep(state, "complete:106").target.x, 0.56)
    end },

    { "turning in unlocks the follow-up quest", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.addToLog(mock, 101, "Vile Familiars", true)
        local state = fixtures.login(ns)
        T.truthy(hasKey(state, "turnin:npc:1001"), "turn-in step")
        T.truthy(not hasKey(state, "accept:npc:1001") or
            not fixtures.findStep(state, "accept:npc:1001").lines[1]:find("Medallion"), "follow-up not yet")

        fixtures.removeFromLog(mock, 101)
        ns:FireEvent("QUEST_TURNED_IN", 101) -- not yet flagged completed by the client
        state = ns.Engine.state
        local accept = fixtures.findStep(state, "accept:npc:1001")
        T.truthy(accept, "Zureetha has something new")
        T.contains(accept.lines, "Accept: Burning Blade Medallion")
    end },

    { "skip hides a quest until unskip", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        local state = fixtures.login(ns)
        local skipped = ns.Engine.SkipCurrent()
        T.eq(skipped.title, "Talk to Foreman Thazz'ril")
        T.truthy(not hasKey(ns.Engine.state, "accept:npc:1002"), "gone")
        T.eq(QuestwalkerCharDB.guide.skipped[102], true, "saved per character")
        ns.Engine.UnskipAll()
        T.truthy(hasKey(ns.Engine.state, "accept:npc:1002"), "back")
        T.truthy(state, "state")
    end },

    { "opening the class trainer clears the training step", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        mock.tradeskillTrainer = true
        ns:FireEvent("TRAINER_SHOW")
        T.truthy(hasKey(ns.Engine.state, "train:8"), "profession trainers don't count")
        mock.tradeskillTrainer = false
        ns:FireEvent("TRAINER_SHOW")
        T.truthy(not hasKey(ns.Engine.state, "train:8"), "trained")
        T.eq(QuestwalkerCharDB.guide.trainedLevel, 8)
    end },

    { "training is due again two levels later", function(T)
        local ns = T.fresh()
        T.eq(ns.Sources.DueTrainingLevel(3, 0), nil, "too early")
        T.eq(ns.Sources.DueTrainingLevel(9, 0), 8)
        T.eq(ns.Sources.DueTrainingLevel(9, 8), nil, "up to date")
        T.eq(ns.Sources.DueTrainingLevel(10, 8), 10)
    end },

    { "class training is a step only when the trainer is near", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        local state = fixtures.login(ns)
        T.truthy(hasKey(state, "train:8"), "Mai'ah is ~30 yards away")
        mock.player.position = { mapID = 1411, x = 0.05, y = 0.95 }
        ns.Engine.Replan()
        T.truthy(hasKey(ns.Engine.state, "train:8"), "same zone - still suggested")
        mock.player.position = { mapID = 1413, x = 0.5, y = 0.9 } -- another zone, far away
        ns.Engine.Replan()
        T.truthy(not hasKey(ns.Engine.state, "train:8"), "too far away - no step")
    end },

    { "set hearthstone when an innkeeper is near and it's bound elsewhere", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Npc[3002] = { name = "Innkeeper Grosk", subName = "Innkeeper", friendlyToFaction = "H",
                         spawns = { [14] = { { 49, 49 } } } }
        local state = fixtures.login(ns)
        local step = fixtures.findStep(state, "hearth:npc:3002")
        T.truthy(step, "hearth step")
        T.contains(step.lines[1], "Razor Hill")
        mock.bindLocation = "Valley of Trials"
        ns:FireEvent("HEARTHSTONE_BOUND")
        T.truthy(not hasKey(ns.Engine.state, "hearth:npc:3002"), "bound here - step gone")
    end },

    { "already bound here, though the inn has another name inside", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Npc[3002] = { name = "Innkeeper Farley", subName = "Innkeeper", friendlyToFaction = "AH",
                         spawns = { [14] = { { 49, 49 } } } }
        mock.bindLocation = "Goldshire"
        mock.subzone = "Goldshire" -- walking in
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "hearth:npc:3002"), "outside: Goldshire matches")
        mock.subzone = "Lion's Pride Inn" -- inside the inn
        ns.Engine.Replan()
        T.truthy(not hasKey(ns.Engine.state, "hearth:npc:3002"), "inside: still known to be Goldshire")
    end },

    { "bound where you set it, whatever the place is called", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Npc[3002] = { name = "Innkeeper Farley", subName = "Innkeeper", friendlyToFaction = "AH",
                         spawns = { [14] = { { 49, 49 } } } }
        mock.bindLocation = "Goldshire"
        mock.subzone = "Lion's Pride Inn"
        QuestwalkerCharDB.guide.bindPoint = { mapID = 1411, x = 0.492, y = 0.49 }
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "hearth:npc:3002"))
    end },

    { "bound somewhere else: still asked", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Npc[3002] = { name = "Innkeeper Farley", subName = "Innkeeper", friendlyToFaction = "AH",
                         spawns = { [14] = { { 49, 49 } } } }
        mock.bindLocation = "Stormwind"
        mock.subzone = "Lion's Pride Inn"
        local state = fixtures.login(ns)
        T.truthy(hasKey(state, "hearth:npc:3002"))
    end },

    { "the hearthstone goes to the inn nearest your quests, not the one you're at", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        -- Your quests are around (50,50); you've travelled to another inn at (10,10).
        db.Npc[3002] = { name = "Innkeeper Grosk", subName = "Innkeeper", friendlyToFaction = "H",
                         spawns = { [14] = { { 51, 51 } } } }
        db.Npc[3005] = { name = "Innkeeper Faraway", subName = "Innkeeper", friendlyToFaction = "H",
                         spawns = { [14] = { { 10, 10 } } } }
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 2/8" })
        mock.player.position = { mapID = 1411, x = 0.10, y = 0.10 }
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "hearth:npc:3005"), "not the inn you happen to be at")
        T.truthy(not hasKey(state, "hearth:npc:3002"), "the right inn is too far to suggest now")
        mock.player.position = { mapID = 1411, x = 0.51, y = 0.50 }
        ns.Engine.Replan()
        T.truthy(hasKey(ns.Engine.state, "hearth:npc:3002"), "suggested once you're at the right inn")
    end },

    { "the questing centre is the middle of your quest steps", function(T)
        local ns = T.fresh()
        local function at(kind, x, y) return { kind = kind, target = { world = { continent = 1, x = x, y = y } } } end
        local c = ns.Sources.QuestingCentre({ at("ACCEPT", 0, 0), at("COMPLETE", 100, 0), at("TURNIN", 50, 90),
            at("TRAIN", 9999, 9999), { kind = "COMPLETE", target = { world = { continent = 2, x = 5, y = 5 } } } }, 1)
        T.eq(c.x, 50)
        T.eq(c.y, 30)
        T.eq(ns.Sources.QuestingCentre({}, 1), nil)
    end },

    { "skipping an inn keeps it skipped, and Back brings it back", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        QuestwalkerCharDB.guide.trainedLevel = 60
        db.Npc[3002] = { name = "Innkeeper Grosk", subName = "Innkeeper", friendlyToFaction = "H",
                         spawns = { [14] = { { 50, 50 } } } }
        local state = fixtures.login(ns)
        T.eq(state.steps[1].key, "hearth:npc:3002", "standing next to the innkeeper")
        ns.Engine.SkipCurrent()
        T.truthy(not hasKey(ns.Engine.state, "hearth:npc:3002"))
        ns.Engine.Back()
        T.truthy(hasKey(ns.Engine.state, "hearth:npc:3002"))
    end },

    { "profession training follows the professions you've learned", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 12 })
        db.Npc[3003] = { name = "Miao'zan", subName = "Alchemy Trainer", friendlyToFaction = "H",
                         spawns = { [14] = { { 51, 51 } } } }
        db.Npc[3004] = { name = "Krunn", subName = "Mining Trainer", friendlyToFaction = "H",
                         spawns = { [14] = { { 51, 49 } } } }
        mock.skills = { { name = "Alchemy", skill = 70, max = 75 } }
        local state = fixtures.login(ns)
        T.truthy(hasKey(state, "profession:Alchemy:75"), "Alchemy 70/75, trainer nearby")
        T.truthy(not hasKey(state, "profession:Mining:75"), "you don't know Mining")
        mock.skills[1].max = 150
        ns:FireEvent("SKILL_LINES_CHANGED")
        T.truthy(not hasKey(ns.Engine.state, "profession:Alchemy:150"), "70/150 - not ready yet")
    end },

    { "profession rank rules", function(T)
        local ns = T.fresh()
        local need = ns.Sources.ProfessionNeedsTraining
        T.truthy(need({ skill = 50, max = 75 }, 10), "close to the cap")
        T.truthy(not need({ skill = 50, max = 75 }, 9), "Journeyman needs level 10")
        T.truthy(not need({ skill = 20, max = 75 }, 10), "far from the cap")
        T.truthy(not need({ skill = 140, max = 150 }, 19), "Expert needs level 20")
        T.truthy(need({ skill = 140, max = 150 }, 20))
        T.truthy(not need({ skill = 300, max = 300 }, 60), "maxed")
    end },

    { "without QuestieDB the guide still follows your quest log", function(T)
        local ns, mock = T.fresh()
        mock.player.level = 8
        fixtures.addToLog(mock, 900, "Something Old", false)
        mock.questWaypoints[900] = { mapID = 1411, x = 0.7, y = 0.7 }
        local state = fixtures.login(ns)
        T.eq(state.dataStatus, "missing")
        T.eq(state.steps[1].title, "Complete: Something Old")
        T.contains(ns.GuideFrame.StatusText(state.dataStatus, "auto"), "Install Questie")
    end },

    { "walking far re-orders the steps", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        ns.Engine.SetEnabled(true)
        -- Next to Zureetha now; the sticky current step is the Foreman,
        -- but skipping it should pick Zureetha, not the trainer.
        mock.player.position = { mapID = 1411, x = 0.44, y = 0.5 }
        mock.tickers[1].fn()
        ns.Engine.SkipCurrent()
        T.eq(ns.Engine.state.steps[1].title, "Talk to Zureetha Fargaze")
    end },

    { "turning the guide off clears the waypoint", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        SlashCmdList.QUESTWALKER("guide off")
        T.eq(mock.userWaypoint, nil)
        T.eq(#ns.Engine.state.steps, 0)
    end },

    { "waypoint command switches providers", function(T)
        local ns, mock = T.fresh()
        mock.installTomTom()
        fixtures.durotar(mock)
        fixtures.login(ns)
        SlashCmdList.QUESTWALKER("waypoints builtin")
        T.eq(QuestwalkerDB.guide.waypoints, "builtin")
        T.eq(mock.userWaypoint.uiMapID, 1411)
        SlashCmdList.QUESTWALKER("waypoints sideways")
        T.contains(mock.printed[#mock.printed], "auto, shortestpath, questwalker, tomtom, builtin, off")
    end },

    { "guide window renders the current step and distance", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        local state = fixtures.login(ns)
        T.contains(QuestwalkerGuideFrame.current:GetText(), "Talk to Foreman Thazz'ril")
        T.eq(ns.GuideFrame.FormatDistance(state.origin, state.steps[1]), "20 yd")
        T.contains(ns.GuideFrame.UpcomingText(state.steps), "2. Train at Mai'ah")
    end },

    { "objective progress doesn't redo the availability scan", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        local calls = 0
        local original = ns.QuestieData.IsDoable
        ns.QuestieData.IsDoable = function(...) calls = calls + 1; return original(...) end
        ns:FireEvent("QUEST_LOG_UPDATE")
        T.eq(calls, 0, "cached")
        ns:FireEvent("QUEST_ACCEPTED", 999)
        T.truthy(calls > 0, "recomputed after a real change")
    end },

    { "/qw done explains when nothing is manual", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock, { level = 3 })
        fixtures.login(ns)
        SlashCmdList.QUESTWALKER("done")
        T.contains(mock.printed[#mock.printed], "complete on their own")
    end },

    { "quests in the same area show up as one step in the guide", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        QuestwalkerCharDB.guide.trainedLevel = 60
        db.Npc[2003] = { name = "Mottled Boar", spawns = { [14] = { { 61, 61 } } } }
        db.Quest[113] = { name = "Cutting Teeth", startedBy = { { 1002 } }, objectives = { { { 2003 } } } }
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 2/8" })
        fixtures.addToLog(mock, 113, "Cutting Teeth", false, { "Mottled Boar slain: 0/8" })
        local state = fixtures.login(ns)
        local step
        for _, s in ipairs(state.steps) do if s.kind == "COMPLETE" then step = s end end
        T.contains(step.title, "Vile Familiars & Cutting Teeth")
        T.contains(step.lines, "  Mottled Boar slain: 0/8")
        T.contains(step.lines, "  Vile Familiar slain: 2/8")
        -- Finishing one keeps the guide on the other.
        ns.Engine.FocusQuest(101)
        mock.questLog[2].objectives = nil
        fixtures.removeFromLog(mock, 113)
        ns:FireEvent("QUEST_REMOVED", 113)
        T.eq(ns.Engine.state.steps[1].key, "complete:101")
    end },

    { "out-levelling your zone sends you on to the next one, and says so", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Orc", "Orc", 2 }
        fixtures.durotar(mock, { level = 11, mode = "efficient" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        local state = fixtures.login(ns)
        local step = state.steps[1]
        T.eq(step.title, "Talk to Barrens Scout", "Durotar's quests are grey now")
        T.eq(step.target.mapID, 1413)
        T.contains(step.lines, "You've out-levelled Durotar - head to The Barrens.")
        T.contains(table.concat(mock.printed, "\n"), "Time to move on to The Barrens")
        local count = #mock.printed
        ns.Engine.Replan()
        T.eq(#mock.printed, count, "announced once")
    end },

    { "no zone change while your zone is still in the guide", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Orc", "Orc", 2 }
        fixtures.durotar(mock, { level = 6, mode = "efficient" })
        local state = fixtures.login(ns)
        T.eq(state.steps[1].zoneChange, nil)
    end },

    { "a step in a zone well above your level warns you, once in chat", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock, { level = 6 })
        fixtures.login(ns)
        ns.Engine.ResetDangerSaid()
        local ctx = { profile = { level = 6 } }
        local step = { key = "turnin:1", title = "Turn in to Barrens Scout", lines = { "A quest" },
                       target = { mapID = 1413 } }
        local before = #mock.printed
        ns.Engine.AnnotateDangers(ctx, { step })
        T.eq(step.lines[1], "The Barrens is level 10-25 (you're 6) - stick to the road.")
        T.eq(step.danger.zone, "The Barrens")
        T.eq(#mock.printed, before + 1, "said in chat")
        T.contains(mock.printed[#mock.printed], "The Barrens is level 10-25")
        ns.Engine.AnnotateDangers(ctx, { step })
        T.eq(#step.lines, 2, "the line isn't added twice")
        T.eq(#mock.printed, before + 1, "said in chat once")
    end },

    { "the warning sits alongside the zone-change line without piling up", function(T)
        local ns = T.fresh()
        local ctx = { profile = { level = 6 } }
        local step = { key = "b", lines = { "You've out-levelled Durotar - head to The Barrens.", "A quest" },
                       target = { mapID = 1413 } }
        ns.Engine.AnnotateDangers(ctx, { step })
        ns.Engine.AnnotateDangers(ctx, { step })
        T.eq(#step.lines, 3, "one warning line, however often it's planned")
    end },

    { "a stop on the way doesn't hide the warning for the step you're heading for", function(T)
        local ns, mock = T.fresh()
        ns.Engine.ResetDangerSaid()
        local ctx = { profile = { level = 6 } }
        local stop = { key = "accept:1", title = "Talk to Gornek", lines = {}, target = { mapID = 1411 },
                       onTheWayTo = "turnin:2" }
        local dest = { key = "turnin:2", title = "Turn in to Barrens Scout", lines = {}, target = { mapID = 1413 } }
        local before = #mock.printed
        ns.Engine.AnnotateDangers(ctx, { stop, dest })
        T.eq(stop.danger, nil, "Durotar is fine")
        T.eq(dest.danger.zone, "The Barrens")
        T.eq(#mock.printed, before + 1, "said for the step you're heading for")
    end },

    { "Wetlands at 16: warns at 16 and 17, not at 18; caves use their zone", function(T)
        local ns, mock = T.fresh()
        mock.maps[1437] = { name = "Wetlands", continent = 0, offset = 5000, noZone = true }
        mock.maps[9001] = { name = "Some Cave", continent = 0, offset = 5000, noZone = true, parent = 1437 }
        local function at(level, mapID)
            return ns.Engine.ZoneAboveLevel({ profile = { level = level } }, { target = { mapID = mapID } })
        end
        T.eq(at(16, 1437).min, 20)
        T.truthy(at(17, 1437), "17")
        T.eq(at(18, 1437), nil, "18")
        T.eq(at(16, 9001).zone, "Wetlands", "a cave in the Wetlands")
        mock.maps[1437], mock.maps[9001] = nil, nil
    end },

    { "no danger warning for a zone near your level, or one with no known range", function(T)
        local ns = T.fresh()
        local function at(level, step) return ns.Engine.ZoneAboveLevel({ profile = { level = level } }, step) end
        T.eq(at(8, { target = { mapID = 1413 } }), nil, "Barrens at 8")
        T.eq(at(3, { target = { mapID = 1411 } }), nil, "Durotar at 3")
        T.eq(at(3, { target = { mapID = 1414 } }), nil, "Kalimdor")
        T.eq(at(3, { title = "no target" }), nil)
        T.truthy(at(7, { target = { mapID = 1413 } }), "Barrens at 7")
    end },

    { "a new character starts on its guide's first quest", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Orc", "Orc", 2 }
        local db = fixtures.durotar(mock, { level = 1, mode = "efficient" })
        db.Quest[4641] = { name = "Your Place In The World", startedBy = { { 10176 } }, requiredLevel = 1, questLevel = 2 }
        db.Npc[10176] = { name = "Kaltunk", friendlyToFaction = "H", spawns = { [14] = { { 43, 68 } } } }
        mock.player.position = { mapID = 1411, x = 0.43, y = 0.68 }
        local state = fixtures.login(ns)
        T.eq(ns.Engine.CurrentGuide().id, "speedrun-orc-troll")
        T.eq(state.steps[1].title, "Talk to Kaltunk")
    end },

    ---------------------------------------------------------------------
    -- Too hard for now
    ---------------------------------------------------------------------
    { "a quest in your log that's too high waits until you're close enough", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Dwarf", "Dwarf", 3 }
        local db = fixtures.durotar(mock, { level = 22, mode = "efficient" })
        db.Quest[101].questLevel, db.Quest[101].requiredLevel = 25, 18 -- like The Totem of Infliction
        fixtures.addToLog(mock, 101, "The Totem of Infliction", false, { "Ghoul Fang: 0/10" })
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "complete:101"), "not suggested at 22")
        T.eq(state.onHold[1].title, "The Totem of Infliction")
        T.eq(state.onHold[1].level, 23, "Speedrun takes quests up to 2 levels above you")
        T.contains(guideStatus(), "On hold until you're stronger: The Totem of Infliction (level 23)")
        mock.player.level = 23
        ns:FireEvent("PLAYER_LEVEL_UP", 23)
        ns.Engine.Replan()
        T.truthy(hasKey(ns.Engine.state, "complete:101"), "back at 23")
    end },

    { "creatures far above your level make a quest too hard too", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 8, mode = "efficient" })
        db.Npc[2001].minLevel = 15 -- the quest says 5, its mobs say otherwise
        local state = fixtures.login(ns)
        T.truthy(not fixtures.findStep(state, "accept:npc:1001") or
            not table.concat(fixtures.findStep(state, "accept:npc:1001").questIDs, ","):find("101"),
            "not offered")
        T.eq(ns.QuestieData.ObjectiveLevel(101), 15)
        T.eq(select(2, ns.QuestieData.TooHard(101, 8, { levelsAbove = 2 })), 12)
        T.eq(ns.QuestieData.TooHard(101, 12, { levelsAbove = 2 }), false)
    end },

    { "picking a held quest in the Steps list overrides the hold", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 8, mode = "efficient" })
        db.Quest[101].questLevel = 15
        fixtures.addToLog(mock, 101, "Vile Familiars", false)
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "complete:101"))
        ns.Engine.FocusQuest(101)
        T.eq(ns.Engine.state.steps[1].key, "complete:101", "you asked for it")
    end },

    { "an unfinished quest far below your level isn't suggested", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Dwarf", "Dwarf", 3 }
        local db = fixtures.durotar(mock, { level = 22, mode = "efficient" })
        db.Quest[101].questLevel = 8
        fixtures.addToLog(mock, 101, "Old Errand", false, { "Vile Familiar slain: 2/8" })
        local state = fixtures.login(ns)
        T.truthy(not hasKey(state, "complete:101"), "level 8 quest at 22")
        T.eq(state.tooLow[1].level, 8)
        T.contains(guideStatus(), "Too low to be worth it: Old Errand (level 8)")
        ns.Engine.FocusQuest(101)
        T.eq(ns.Engine.state.steps[1].key, "complete:101", "unless you pick it in the Steps list")
    end },

    { "a finished low quest is handed in only when it's on your way", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 20, mode = "efficient" })
        db.Quest[101].questLevel = 5
        fixtures.addToLog(mock, 101, "Vile Familiars", true)
        local state = fixtures.login(ns)
        T.truthy(hasKey(state, "turnin:npc:1001") or fixtures.findStep(state, "turnin:npc:1001"),
            "Zureetha is right here (your map)")
        mock.player.position = { mapID = 1413, x = 0.5, y = 0.5 } -- in The Barrens now
        ns.Engine.Replan()
        T.truthy(not fixtures.findStep(ns.Engine.state, "turnin:npc:1001"), "not worth the trip back")
    end },

    { "quests in your level window aren't too low", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.eq(ns.QuestieData.TooLow(101, 7, { greyGap = 2 }), false, "level 5 at 7")
        T.eq(select(2, ns.QuestieData.TooLow(101, 8, { greyGap = 2 })), 5, "level 5 at 8")
    end },

    ---------------------------------------------------------------------
    -- Group quests and dungeons
    ---------------------------------------------------------------------
    { "group quests can be left out of the steps", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        QuestwalkerCharDB.guide.trainedLevel = 60
        db.Npc[2001].rank = 1 -- Vile Familiars becomes an elite (group) quest
        local state = fixtures.login(ns)
        T.truthy(table.concat(fixtures.findStep(state, "accept:npc:1001").questIDs, ","):find("101"),
            "included by default")
        ns.MainFrame.ShowTab("settings")
        ns.SettingsTab.Click("SETTING_GROUP_QUESTS", false)
        local accept = fixtures.findStep(ns.Engine.state, "accept:npc:1001")
        T.truthy(not accept or not table.concat(accept.questIDs, ","):find("101"), "left out")
        fixtures.addToLog(mock, 101, "Vile Familiars", false, { "Vile Familiar slain: 0/8" })
        ns:FireEvent("QUEST_ACCEPTED", 101)
        ns.Engine.Replan()
        T.truthy(not hasKey(ns.Engine.state, "complete:101"), "not even from your log")
        T.contains(guideStatus(), "Group quests left out: Vile Familiars")
    end },

    { "Questie's group quest tag is used once Questie has started", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        _G.Questie = { started = true }
        _G.QuestieLoader = { ImportModule = function(_, name)
            if name == "QuestieDB" then return { IsGroupQuest = function(id) return id == 102 end } end
        end }
        T.eq(ns.QuestieData.IsGroupQuest(102), true)
        T.eq(ns.QuestieData.IsGroupQuest(101), false)
    end },

    { "dungeons for your level are suggested in the guide window", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock, { level = 18 })
        fixtures.login(ns)
        T.contains(guideStatus(), "Dungeons for your level: ")
        T.contains(guideStatus(), "Wailing Caverns")
        ns.MainFrame.ShowTab("settings")
        ns.SettingsTab.Click("SETTING_DUNGEONS", false)
        T.truthy(not guideStatus():find("Dungeons for your level"), "turned off")
    end },

    ---------------------------------------------------------------------
    -- Grinding the gap
    ---------------------------------------------------------------------
    { "no quests for your level: grind to where the next quests open", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Orc", "Orc", 2 }
        local db = fixtures.durotar(mock, { level = 12, mode = "efficient" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        -- Durotar's quests are grey at 12; the next ones open at 14.
        for _, id in ipairs({ 104 }) do db.Quest[id].requiredLevel, db.Quest[id].questLevel = 14, 16 end
        db.Npc[2020] = { name = "Dustwind Harpy", minLevel = 12, maxLevel = 13, spawns = { [14] = { { 55, 55 } } } }
        mock.player.xp, mock.player.xpMax, mock.player.rested = 2000, 11400, 0
        local state = fixtures.login(ns)
        local step = state.steps[1]
        T.eq(step.kind, "GRIND")
        T.eq(step.title, "Grind to level 14")
        T.contains(step.lines[1], "Kill Dustwind Harpy (level 12-13)")
        -- 9400 to 13 + 11400 to 14 = 20800 XP at 105 XP a kill.
        T.contains(step.lines[2], "About 199 kills to reach level 14")
        T.eq(ns.TargetButton.GetMacro(), "/targetexact Dustwind Harpy", "Target button points at the mobs")
    end },

    { "rested XP cuts the kills, and the step goes once quests open", function(T)
        local ns, mock = T.fresh()
        mock.player.race = { "Orc", "Orc", 2 }
        local db = fixtures.durotar(mock, { level = 12, mode = "efficient" })
        QuestwalkerCharDB.guide.trainedLevel = 60
        db.Quest[104].requiredLevel, db.Quest[104].questLevel = 14, 16
        db.Npc[2020] = { name = "Dustwind Harpy", minLevel = 12, maxLevel = 13, spawns = { [14] = { { 55, 55 } } } }
        mock.player.xp, mock.player.xpMax, mock.player.rested = 2000, 11400, 5000
        local state = fixtures.login(ns)
        -- 5000 rested XP: ~48 kills at double XP, then ~103 normal ones.
        T.contains(state.steps[1].lines[2], "About 151 kills")
        T.contains(state.steps[1].lines[3], "rested XP")
        mock.player.level = 14
        ns:FireEvent("PLAYER_LEVEL_UP", 14)
        ns.Engine.Replan()
        T.truthy(ns.Engine.state.steps[1].kind ~= "GRIND", "quests again at 14")
    end },

    { "no grind step while there are quests to do", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock, { level = 6 })
        local state = fixtures.login(ns)
        for _, s in ipairs(state.steps) do T.truthy(s.kind ~= "GRIND") end
    end },

    { "experience maths", function(T)
        local ns = T.fresh()
        local E = ns.Data.Experience
        T.eq(E.MobXP(12, 12), 105)
        T.eq(math.floor(E.MobXP(12, 14) * 10 + 0.5), 1155, "higher mobs give more")
        T.eq(E.MobXP(30, 10), 0, "grey mobs give nothing")
        T.eq(E.XPToReach(12, 14, 2000, 11400), 9400 + 11400)
        T.eq(E.KillsNeeded(1000, 100, 0), 10)
        T.eq(E.KillsNeeded(1000, 100, 1000), 5, "all rested: double XP")
        T.eq(E.KillsNeeded(1000, 100, 200), 8, "2 rested kills, then 6 normal")
    end },
}
