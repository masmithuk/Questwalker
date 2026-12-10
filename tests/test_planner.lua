-- Pure planner tests: merging and ordering without any game state.

local function step(key, kind, wx, wy, extra)
    local s = {
        key = key, kind = kind, title = key, lines = { key }, questIDs = { key },
        target = wx and { mapID = 1, x = 0, y = 0, world = { continent = 1, x = wx, y = wy } } or nil,
    }
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

local function keys(list)
    local out = {}
    for i, s in ipairs(list) do out[i] = s.key end
    return table.concat(out, ",")
end

return {
    { "by time: a nearby kill quest beats a long run to a delivery on foot", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local kill = step("kill", "COMPLETE", 200, 0, { xp = 900, secondsLeft = 300 })
        local fedex = step("fedex", "TURNIN", 4000, 0, { xp = 1350, secondsLeft = 15 })
        local onFoot = { speed = 7, xpPerSecond = 6.7 }
        T.eq(keys(ns.Planner.Order(origin, { fedex, kill }, nil, nil, onFoot)), "kill,fedex")
    end },

    { "by time: with a mount the long run to the delivery is quicker for the XP", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local kill = step("kill", "COMPLETE", 200, 0, { xp = 900, secondsLeft = 300 })
        local fedex = step("fedex", "TURNIN", 4000, 0, { xp = 1350, secondsLeft = 15 })
        local mounted = { speed = 7 * 1.6, xpPerSecond = 6.7 }
        T.eq(keys(ns.Planner.Order(origin, { kill, fedex }, nil, nil, mounted)), "fedex,kill")
    end },

    { "by time: a quick flight to a far step beats a long run to a nearer one", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local near = step("near", "TRAIN", 1000, 0)                           -- ~143s on foot
        local flown = step("flown", "TRAIN", 3000, 0, { journeySeconds = 90 }) -- a flight path
        local timing = { speed = 7, xpPerSecond = 5 }
        T.eq(keys(ns.Planner.Order(origin, { near, flown }, nil, nil, timing)), "flown,near")
        T.eq(keys(ns.Planner.Order(origin, { near, flown })), "near,flown", "by distance it's the near one")
    end },

    { "by time: a step on another continent counts when there's a way there", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local far = step("far", "TRAIN", 9000, 0)
        local boat = step("boat", "TRAIN", 100, 0, { journeySeconds = 400 })
        boat.target.world.continent = 0
        local timing = { speed = 7, xpPerSecond = 5 }
        T.eq(keys(ns.Planner.Order(origin, { far, boat }, nil, nil, timing)), "boat,far")
    end },

    { "by time: journeys count from where you are, not between later steps", function(T)
        local ns = T.fresh()
        local from = { continent = 1, x = 0, y = 0 }
        local timing = { speed = 10, xpPerSecond = 5 }
        local s = step("s", "TRAIN", 1000, 0, { journeySeconds = 30 })
        T.eq(ns.Planner.Cost(from, s, timing, true), 30)
        T.eq(ns.Planner.Cost(from, s, timing, false), 100)
    end },

    { "by time: steps with no XP are timed by the walk alone, bonuses still count", function(T)
        local ns = T.fresh()
        local from = { continent = 1, x = 0, y = 0 }
        local timing = { speed = 10, xpPerSecond = 5 }
        T.eq(ns.Planner.Cost(from, step("t", "TRAIN", 100, 0), timing), 10)
        T.eq(ns.Planner.Cost(from, step("t", "TRAIN", 100, 0, { bonus = 50 }), timing), 5)
        T.eq(ns.Planner.Cost(from, step("q", "TURNIN", 100, 0, { xp = 100, secondsLeft = 15 }), timing), 10 + 15 - 20)
        T.eq(ns.Planner.Cost(from, step("t", "TRAIN", 100, 0, { bonus = 50 })), 50, "yards without timing")
    end },

    { "accepts at the same NPC merge into one step", function(T)
        local ns = T.fresh()
        local merged = ns.Planner.Merge({
            step("a", "ACCEPT", 0, 0, { actor = "npc:1" }),
            step("b", "ACCEPT", 0, 0, { actor = "npc:1" }),
            step("c", "ACCEPT", 0, 0, { actor = "npc:2" }),
            step("d", "TURNIN", 0, 0, { actor = "npc:1" }),
        })
        T.eq(#merged, 3, "three steps")
        T.eq(#merged[1].questIDs, 2, "both quests kept")
        T.eq(merged[1].lines[2], "b", "lines kept")
    end },

    { "merging doesn't modify the input steps", function(T)
        local ns = T.fresh()
        local a = step("a", "ACCEPT", 0, 0, { actor = "npc:1" })
        ns.Planner.Merge({ a, step("b", "ACCEPT", 0, 0, { actor = "npc:1" }) })
        T.eq(#a.questIDs, 1)
    end },

    { "orders by walking to the nearest remaining step", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local ordered = ns.Planner.Order(origin, {
            step("far", "ACCEPT", 100, 0),
            step("near", "ACCEPT", 10, 0),
            step("middle", "ACCEPT", 50, 0),
        })
        T.eq(keys(ordered), "near,middle,far")
    end },

    { "the pinned step stays first", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local ordered = ns.Planner.Order(origin, {
            step("far", "ACCEPT", 100, 0),
            step("near", "ACCEPT", 10, 0),
        }, "far")
        T.eq(keys(ordered), "far,near")
    end },

    { "turn-ins win close calls, other continents go last", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local ordered = ns.Planner.Order(origin, {
            step("elsewhere", "ACCEPT", 1, 0, { target = { mapID = 2, x = 0, y = 0,
                world = { continent = 0, x = 1, y = 0 } } }),
            step("accept", "ACCEPT", 30, 0),
            step("turnin", "TURNIN", 60, 0, { bonus = 60 }),
            step("unknown", "COMPLETE"),
        })
        T.eq(ordered[1].key, "turnin", "turn-in bonus")
        T.eq(ordered[#ordered].key, "elsewhere", "other continent last")
    end },

    { "same spot ties break by kind: turn in before accepting", function(T)
        local ns = T.fresh()
        local ordered = ns.Planner.Order({ continent = 1, x = 0, y = 0 }, {
            step("z-accept", "ACCEPT", 100, 0),
            step("a-complete", "COMPLETE", 100, 0),
            step("m-turnin", "TURNIN", 160, 0, { bonus = 60 }),
        })
        T.eq(keys(ordered), "m-turnin,z-accept,a-complete")
    end },

    { "limit caps the number of steps", function(T)
        local ns = T.fresh()
        local list = {}
        for i = 1, 10 do list[i] = step("s" .. i, "ACCEPT", i, 0) end
        T.eq(#ns.Planner.Order({ continent = 1, x = 0, y = 0 }, list, nil, 4), 4)
    end },

    { "nearest point picks the closest spawn", function(T)
        local ns = T.fresh()
        local best = ns.Planner.Nearest({ continent = 1, x = 0, y = 0 }, {
            { world = { continent = 1, x = 50, y = 0 } },
            { world = { continent = 1, x = 5, y = 0 }, id = "close" },
        })
        T.eq(best.id, "close")
    end },

    { "flag check works above 32 bits (Skyborne race masks)", function(T)
        local ns = T.fresh()
        T.eq(ns.Util.HasFlag(8589934592, 8589934592), true, "2^33 set")
        T.eq(ns.Util.HasFlag(8589934592 + 16, 16), true, "low bit with high bit")
        T.eq(ns.Util.HasFlag(8589934592, 16), false, "unset")
        T.eq(ns.Util.HasFlag(nil, 16), false, "nil mask")
    end },

    ---------------------------------------------------------------------
    -- Objectives in the same area are one step
    ---------------------------------------------------------------------
    { "objectives close together are grouped into one step", function(T)
        local ns = T.fresh()
        local function complete(id, name, x, y)
            return { key = "complete:" .. id, kind = "COMPLETE", title = "Complete: " .. name, questTitle = name,
                     lines = { name, "  objective" }, questIDs = { id },
                     target = { world = { continent = 1, x = x, y = y } } }
        end
        local out = ns.Planner.GroupObjectives({
            complete(788, "Cutting Teeth", 0, 0),
            complete(97279, "Wayward Weapons", 100, 0),
            complete(790, "Sarkoth", 1000, 0),
            { key = "accept:npc:1", kind = "ACCEPT", title = "Talk to X", lines = {}, questIDs = { 5 },
              target = { world = { continent = 1, x = 0, y = 0 } } },
        }, 150, { continent = 1, x = 90, y = 0 })
        T.eq(#out, 3)
        local grouped
        for _, s in ipairs(out) do if s.grouped then grouped = s end end
        T.eq(grouped.title, "Complete: Cutting Teeth & Wayward Weapons")
        T.eq(#grouped.questIDs, 2)
        T.eq(#grouped.lines, 4, "every quest's objectives listed")
        T.eq(grouped.target.world.x, 100, "points at the member nearest to you")
    end },

    { "groups chain through neighbours, and names read naturally", function(T)
        local ns = T.fresh()
        T.eq(ns.Planner.JoinNames({ "A" }), "A")
        T.eq(ns.Planner.JoinNames({ "A", "B", "C" }), "A, B & C")
        local function c(id, x)
            return { key = "complete:" .. id, kind = "COMPLETE", title = "Complete: Q" .. id, questTitle = "Q" .. id,
                     lines = {}, questIDs = { id }, target = { world = { continent = 1, x = x, y = 0 } } }
        end
        local out = ns.Planner.GroupObjectives({ c(1, 0), c(2, 140), c(3, 280), c(4, 0) }, 150)
        T.eq(#out, 1)
        T.eq(out[1].title, "Complete: Q1, Q2, Q3 & Q4")
        local other = ns.Planner.GroupObjectives({ c(1, 0), { key = "complete:9", kind = "COMPLETE",
            title = "x", lines = {}, questIDs = { 9 }, target = { world = { continent = 2, x = 0, y = 0 } } } }, 150)
        T.eq(#other, 2, "other continent stays apart")
    end },
    { "staying in a zone: a quest elsewhere waits while this zone still has quests", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local timing = { speed = 7, xpPerSecond = 5 }
        local here = {}
        for i = 1, 3 do
            here[i] = step("here" .. i, "COMPLETE", 1500, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 215 })
        end
        local away = step("away", "COMPLETE", 6000, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 150 })
        away.target.mapID = 2
        local all = { away, here[1], here[2], here[3] }
        T.eq(ns.Planner.Order(origin, all, nil, 1, timing)[1].key, "away", "without the rule the flight wins")
        T.eq(ns.Planner.Order(origin, all, nil, 1, timing, 1)[1].key, "here1", "with it you finish here first")
    end },

    { "staying in a zone: move on when this zone is nearly done and the next has enough", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local timing = { speed = 7, xpPerSecond = 5 }
        local last = step("last", "COMPLETE", 1500, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 215 })
        local all = { last }
        for i = 1, 3 do
            local s = step("away" .. i, "COMPLETE", 6000, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 150 })
            s.target.mapID = 2
            all[#all + 1] = s
        end
        T.eq(ns.Planner.Order(origin, all, nil, 1, timing, 1)[1].key, "away1")
        T.eq(all[2].returnTrip, nil, "no return trip counted")
    end },

    { "staying in a zone: no trip for a quest or two even when this zone is done", function(T)
        local ns = T.fresh()
        local origin = { continent = 1, x = 0, y = 0 }
        local timing = { speed = 7, xpPerSecond = 5 }
        local last = step("last", "COMPLETE", 1500, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 215 })
        local lone = step("lone", "COMPLETE", 6000, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 150 })
        lone.target.mapID = 2
        local rich = {}
        for i = 1, 3 do
            rich[i] = step("rich" .. i, "COMPLETE", 7000, 0, { xp = 1000, secondsLeft = 200, journeySeconds = 180 })
            rich[i].target.mapID = 3
        end
        local all = { last, lone, rich[1], rich[2], rich[3] }
        ns.Planner.Order(origin, all, nil, 1, timing, 1)
        T.eq(lone.returnTrip, true, "the lone quest's trip counts twice")
        T.eq(rich[1].returnTrip, nil, "the zone with plenty doesn't")
        T.eq(last.returnTrip, nil, "nor does this zone")
    end },

    { "staying in a zone: training elsewhere isn't held back", function(T)
        local ns = T.fresh()
        local timing = { speed = 7, xpPerSecond = 5 }
        local here = {}
        for i = 1, 3 do here[i] = step("here" .. i, "COMPLETE", 1500, 0) end
        local train = step("train", "TRAIN", 6000, 0, { journeySeconds = 150 })
        train.target.mapID = 2
        ns.Planner.Order({ continent = 1, x = 0, y = 0 }, { train, here[1], here[2], here[3] }, nil, 1, timing, 1)
        T.eq(train.returnTrip, nil)
    end },

    { "staying in a zone: by distance the trip counts twice too", function(T)
        local ns = T.fresh()
        local from = { continent = 1, x = 0, y = 0 }
        local s = step("away", "COMPLETE", 100, 0)
        s.returnTrip = true
        T.eq(ns.Planner.Cost(from, s, nil, true), 200)
        T.eq(ns.Planner.Cost(from, s, nil, false), 100, "only from where you are")
    end },
}
