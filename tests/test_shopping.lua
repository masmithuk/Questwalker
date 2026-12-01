-- Buying quest items at the Auction House when you're there, and quick
-- low-level quests picked up on the way.

local fixtures = require("fixtures")

local function itemInfo(map)
    _G.GetItemInfo = function(id)
        local e = map[id]
        if not e then return nil end
        return e.name, nil, 1, 1, 1, nil, nil, 20, "", nil, 1, e.class or 7, 0, e.bind or 0
    end
end

local function auctionStep(state)
    for _, s in ipairs(state.steps) do
        if s.key:find("^auction:") then return s end
    end
    return nil
end

local function shop(db, mock)
    db.Npc[1005] = { name = "Auctioneer Thathung", subName = "Auctioneer", friendlyToFaction = "AH",
        spawns = { [14] = { { 51, 50 } } } }
    db.Item[5001] = { name = "Chunk of Boar Meat", npcDrops = { 2001 } }
    db.Item[5003] = { name = "Scorpid Stinger", npcDrops = { 2001 } }
    db.Quest[101].objectives = { nil, nil, { { 5001, 10 } } }
    db.Quest[102].objectives = { nil, nil, { { 5003, 5 } } }
    itemInfo({ [5001] = { name = "Chunk of Boar Meat" }, [5003] = { name = "Scorpid Stinger" } })
    fixtures.addToLog(mock, 101, "Boar Meat", false, { "Chunk of Boar Meat: 4/10" })
    QuestwalkerCharDB.guide.trainedLevel = 60
end

return {
    { "at the Auction House: a shopping list for your quests, now and coming up", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        shop(db, mock)
        _G.GetItemCount = function(id) return id == 5003 and 2 or 0 end
        _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == 5001 and 150 or 40 end } } }
        local state = fixtures.login(ns)
        local step = auctionStep(state)
        T.truthy(step, "shopping step near the auctioneer")
        T.eq(step.kind, "BUY")
        T.contains(step.lines, "6 Chunk of Boar Meat - about 9s (Boar Meat)")
        T.contains(step.lines, "3 Scorpid Stinger - about 1s 20c (Lazy Peons)", "upcoming quest, less what's in your bags")
        _G.Auctionator, _G.GetItemCount = nil, nil
    end },

    { "vendor items and quest items aren't on the list; far away there's no list", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        shop(db, mock)
        db.Item[5001].vendors = { 1002 }
        itemInfo({ [5001] = { name = "Chunk of Boar Meat" }, [5003] = { name = "Scorpid Stinger", class = 12, bind = 4 } })
        local state = fixtures.login(ns)
        T.eq(auctionStep(state), nil, "nothing to buy here")
        db.Item[5001].vendors = nil
        itemInfo({ [5001] = { name = "Chunk of Boar Meat" } })
        mock.player.position = { mapID = 1411, x = 0.9, y = 0.9 }
        ns.Engine.Replan()
        T.eq(auctionStep(ns.Engine.state), nil, "not near an auctioneer")
    end },

    { "Done clears the list until it changes", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        shop(db, mock)
        local state = fixtures.login(ns)
        local step = auctionStep(state)
        T.truthy(step)
        ns.Engine.FocusStep(step.key)
        ns.Engine.MarkDone(step.key)
        T.eq(auctionStep(ns.Engine.state), nil)
    end },

    { "quick low-level quests with a reward are picked up in passing", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock, { level = 20 })
        db.Npc[1004] = { name = "Gornek", spawns = { [14] = { { 47, 50 } } } }
        db.Npc[1006] = { name = "Far Away", spawns = { [17] = { { 50, 50 } } } } -- The Barrens
        local function low(id, extra)
            db.Quest[id] = { name = "Low " .. id, startedBy = { { 1004 } }, finishedBy = { { 1001 } },
                requiredLevel = 1, questLevel = 3 }
            for k, v in pairs(extra or {}) do db.Quest[id][k] = v end
        end
        low(120)                                              -- a delivery: yes
        low(121, { objectives = { { { 2001, 5 } } } })        -- kill five: no
        low(122)                                              -- no reward: no
        low(123, { finishedBy = { { 1006 } } })               -- hand-in off the route: no
        _G.Questie = { started = true }
        _G.QuestieLoader = { ImportModule = function(_, name)
            if name == "QuestXP" then
                return { GetQuestLogRewardXP = function(_, id) return id == 122 and 0 or 45 end }
            end
            return nil
        end }
        fixtures.login(ns)
        local ctx = ns.Engine.BuildContext()
        local quick = {}
        for _, id in ipairs(ns.Sources.QuickLow(ctx)) do quick[id] = true end
        T.truthy(quick[120], "the delivery")
        T.truthy(not quick[121] and not quick[122] and not quick[123], "not kills, no reward or off route")
        local found
        for _, s in ipairs(ns.Sources.Collect(ctx)) do
            if s.key == "accept:120" then found = s end
        end
        T.truthy(found and found.passBy, "only when passing")
        T.contains(found.lines, "  Quick on the way: hand it in to Zureetha Fargaze for 45 XP.")
        -- Once picked up, it's handed in (a delivery has nothing to do, even
        -- when the game doesn't call it complete) and not dropped as too low.
        fixtures.addToLog(mock, 120, "Low 120", false)
        ns.Engine.Replan()
        local handIn
        for _, s in ipairs(ns.Engine.state.steps) do
            for _, id in ipairs(s.questIDs or {}) do
                if id == 120 and s.kind == "TURNIN" then handIn = s end
            end
        end
        T.truthy(handIn, "hand it in")
        for _, q in ipairs(ns.Engine.state.tooLow) do T.truthy(q.id ~= 120, "not too low") end
        _G.Questie, _G.QuestieLoader = nil, nil
    end },
}
