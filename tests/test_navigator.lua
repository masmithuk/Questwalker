-- Questwalker's own arrow: journey planning and directions.

local fixtures = require("fixtures")

local function w(x, y, c) return { continent = c or 1, x = x, y = y } end
local function place(name, x, y, c) return { name = name, world = w(x, y, c) } end

return {
    { "short trips are walked", function(T)
        local ns = T.fresh()
        local plan = ns.Travel.Plan(w(0, 0), place("Step", 300, 0), {})
        T.eq(#plan.legs, 1); T.eq(plan.legs[1].kind, "walk")
        T.truthy(math.abs(plan.seconds - 300 / ns.Travel.RUN_SPEED) < 1e-6)
    end },

    { "long trips use flight paths you know", function(T)
        local ns = T.fresh()
        local flights = { place("Here FM", 100, 0), place("There FM", 4900, 0) }
        local plan = ns.Travel.Plan(w(0, 0), place("Step", 5000, 0), { flights = flights })
        T.eq(plan.legs[1].kind, "walk"); T.eq(plan.legs[1].to.name, "Here FM")
        T.eq(plan.legs[2].kind, "fly"); T.eq(plan.legs[2].to.name, "There FM")
        T.eq(plan.legs[3].kind, "walk")
        local walkOnly = ns.Travel.Plan(w(0, 0), place("Step", 5000, 0), {})
        T.truthy(plan.seconds < walkOnly.seconds)
    end },

    { "a ready hearthstone near the step wins", function(T)
        local ns = T.fresh()
        local plan = ns.Travel.Plan(w(0, 0), place("Step", 6000, 0), { hearth = place("Inn", 5950, 0) })
        T.eq(plan.legs[1].kind, "hearth")
        T.eq(plan.legs[2].kind, "walk")
        local near = ns.Travel.Plan(w(0, 0), place("Step", 100, 0), { hearth = place("Inn", 5950, 0) })
        T.eq(near.legs[1].kind, "walk", "not for a short walk")
    end },

    { "other continents: the boat or zeppelin", function(T)
        local ns = T.fresh()
        local transports = { { ride = "zeppelin", a = place("Org tower", 500, 0, 1), b = place("Tirisfal tower", 0, 0, 0) } }
        local plan = ns.Travel.Plan(w(0, 0, 1), place("Step", 200, 0, 0), { transports = transports })
        T.eq(plan.legs[1].to.name, "Org tower")
        T.eq(plan.legs[2].kind, "ride"); T.eq(plan.legs[2].to.name, "Tirisfal tower")
        T.eq(plan.legs[3].kind, "walk")
        T.eq(ns.Travel.Plan(w(0, 0, 1), place("Step", 0, 0, 0), {}), nil, "no way across")
    end },

    { "sat-nav instructions", function(T)
        local ns = T.fresh()
        local L, deg = ns.L, math.pi / 180
        T.eq(ns.Navigator.Instruction(5 * deg, 300), L.NAV_STRAIGHT)
        T.eq(ns.Navigator.Instruction(-40 * deg, 300), L.NAV_BEAR_LEFT)
        T.eq(ns.Navigator.Instruction(90 * deg, 300), L.NAV_TURN_RIGHT)
        T.eq(ns.Navigator.Instruction(170 * deg, 300), L.NAV_TURN_AROUND)
        T.eq(ns.Navigator.Instruction(170 * deg, 20), L.NAV_ARRIVING)
        T.eq(ns.Navigator.Instruction(0, 5), L.NAV_ARRIVED)
        T.eq(ns.Navigator.Eta(33), "about 35 sec")
        T.eq(ns.Navigator.Eta(200), "about 3 min")
    end },

    { "guides you to the current step in game", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        mock.player.facing = math.pi / 2 -- west
        local state = fixtures.login(ns)
        T.truthy(ns.Navigator.IsShown(), "shown with no arrow addon")
        local view = ns.Navigator.view
        T.truthy(view and view.main ~= "", "an instruction")
        T.contains(view.distance, "yd")
        T.eq(view.detail, state.steps[1].title)
    end },

    { "remembers flight masters from the flight map", function(T)
        local ns, mock = T.fresh()
        local db = fixtures.durotar(mock)
        db.Npc[1010] = { name = "Doras", subName = "Wind Rider Master", friendlyToFaction = "H",
            spawns = { [14] = { { 45, 12 } } } }
        fixtures.login(ns)
        _G.UnitGUID = function(unit) return unit == "npc" and "Creature-0-1-1-1-1010-0" or "Player-1" end
        ns:FireEvent("TAXIMAP_OPENED")
        T.truthy(QuestwalkerCharDB.guide.flights[1010], "the one you talked to")
        local opts = ns.Navigator.Options()
        T.eq(#opts.flights, 1); T.eq(opts.flights[1].name, "Doras")
    end },

    { "journeys are planned at the speed you can travel: on foot or mounted", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        mock.skills = {}
        T.eq(ns.Navigator.Options().speed, ns.Travel.RUN_SPEED, "on foot")
        mock.skills = { { name = "Riding", skill = 75, max = 75 } }
        local opts = ns.Navigator.Options()
        T.eq(opts.speed, ns.Travel.RUN_SPEED * 1.6)
        T.eq(opts.speedSource, "mount")
    end },

    { "the tram is used to cross a continent when it's quicker", function(T)
        local ns = T.fresh()
        local tram = { ride = "tram", seconds = 75, a = place("Tinker Town tram", 100, 0), b = place("Dwarven District tram", 3000, 0) }
        local plan = ns.Travel.Plan(w(0, 0), place("Stormwind step", 3100, 0), { transports = { tram } })
        T.eq(plan.legs[1].to.name, "Tinker Town tram")
        T.eq(plan.legs[2].kind, "ride"); T.eq(plan.legs[2].ride, "tram")
        T.eq(plan.legs[3].kind, "walk")
    end },

    { "tram then boat beats a long walk to another harbour", function(T)
        local ns = T.fresh()
        local opts = { transports = {
            { ride = "tram", seconds = 75, a = place("IF tram", 50, 0), b = place("SW tram", 3000, 0) },
            { ride = "boat", seconds = 150, a = place("Stormwind Harbor", 2900, 100), b = place("Auberdine", 0, 0, 2) },
            { ride = "boat", seconds = 300, oneWay = true, a = place("Menethil", 0, 2500), b = place("Auberdine", 0, 0, 2) },
        } }
        local plan = ns.Travel.Plan(w(0, 0), place("Darkshore step", 100, 100, 2), opts)
        local names = {}
        for _, leg in ipairs(plan.legs) do names[#names + 1] = leg.kind .. ":" .. tostring(leg.to and leg.to.name) end
        T.eq(table.concat(names, " > "),
            "walk:IF tram > ride:SW tram > walk:Stormwind Harbor > ride:Auberdine > walk:Darkshore step")
    end },

    { "one-way boats only go one way", function(T)
        local ns = T.fresh()
        local oneWay = { ride = "boat", seconds = 150, oneWay = true, a = place("Auberdine", 0, 0, 2), b = place("Menethil", 0, 0) }
        T.eq(ns.Travel.Plan(w(0, 0), place("Darkshore", 10, 10, 2), { transports = { oneWay } }), nil, "can't ride it back")
        T.truthy(ns.Travel.Plan(w(5, 5, 2), place("Wetlands", 10, 10), { transports = { oneWay } }), "but can ride it out")
    end },

    { "real docks: each Auberdine boat leaves from its own pier", function(T)
        local ns = T.fresh()
        local transports = ns.Navigator.TransportsFor("Alliance")
        local function plan(fromWorld, to, island)
            return ns.Travel.Plan({ world = fromWorld }, { name = "there", world = to, island = island },
                { transports = transports })
        end
        local function rides(p)
            local out = {}
            for _, leg in ipairs(p.legs) do
                if leg.kind == "ride" then out[#out + 1] = leg.ride .. " from " .. leg.from.name end
            end
            return table.concat(out, "; ")
        end
        local auberdine = { continent = 1, x = 6500, y = 850 }
        -- Darnassus: the north pier's boat, then the portal.
        local p = plan(auberdine, { continent = 1, x = 9900, y = 2500 }, "Teldrassil")
        T.eq(rides(p), "boat from Auberdine, north pier (Rut'theran boat); portal from Rut'theran Village")
        -- Ironforge to Darkshore: tram, then Stormwind's boat.
        p = plan({ continent = 0, x = -4900, y = -1300 }, { continent = 1, x = 6500, y = 850 })
        T.eq(rides(p), "tram from the Deeprun Tram (Tinker Town); boat from Stormwind Harbor (Auberdine boat)")
        -- From Menethil Harbor to Darnassus: the Auberdine boat, not Theramore.
        p = plan({ continent = 0, x = -3750, y = -650 }, { continent = 1, x = 9900, y = 2500 }, "Teldrassil")
        T.eq(rides(p), "boat from Menethil Harbor (Auberdine boat); boat from Auberdine, north pier (Rut'theran boat); "
            .. "portal from Rut'theran Village")
    end },

    { "no walking across water to an island: the boat, or a flight you know", function(T)
        local ns = T.fresh()
        local function isle(name, x, y) local p = place(name, x, y); p.island = "Teldrassil"; return p end
        local auberdine = place("Auberdine docks", 0, 0)
        local boat = { ride = "boat", seconds = 120, a = isle("Rut'theran docks", 0, -900), b = auberdine }
        local darnassus = isle("Elanaria, Darnassus", -300, -1200)
        local plan = ns.Travel.Plan(w(10, 10), darnassus, { transports = { boat } })
        T.truthy(plan, "a way there")
        local kinds = {}
        for _, leg in ipairs(plan.legs) do kinds[#kinds + 1] = leg.kind end
        T.eq(table.concat(kinds, ","), "walk,ride,walk", "walk to the dock, boat, walk")
        T.eq(plan.legs[2].to.name, "Rut'theran docks")
        T.eq(ns.Travel.Plan(w(10, 10), darnassus, {}), nil, "no boat or flight: no way (not a swim)")
        -- With both flight paths known, fly.
        local flights = { place("Auberdine FM", 20, 0), isle("Rut'theran FM", 0, -950) }
        local flying = ns.Travel.Plan(w(10, 10), darnassus, { transports = { boat }, flights = flights })
        T.eq(flying.legs[2].kind, "fly")
        -- On the island already, walking is fine.
        T.eq(ns.Travel.Plan(w(-280, -1180), darnassus, { fromIsland = "Teldrassil" }).legs[1].kind, "walk")
    end },

    { "/qw arrow reports the plan", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        mock.player.facing = 0
        fixtures.login(ns)
        ns.Navigator.Draw()
        local report = table.concat(ns.Navigator.RouteReport(), "\n")
        T.contains(report, "you: ")
        T.contains(report, "to: ")
        T.contains(report, "1. walk to")
        ns.Commands.Handle("arrow")
        T.contains(mock.printed[#mock.printed], "arrow: ")
    end },

    { "trams, boats and flights are spelled out in the guide and on the arrow", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        mock.player.facing = 0
        fixtures.login(ns)
        ns.Navigator.Draw()
        local step = ns.Engine.state.steps[1]
        T.truthy(step and step.target, "a step with a place")
        -- A plan: walk to the tram, ride it, walk on.
        local dock = { name = "Deeprun Tram", world = step.target.world }
        local far = { name = "Stormwind side", world = step.target.world }
        ns.Navigator._SetPlanForTest({ seconds = 200, legs = {
            { kind = "walk", to = dock, seconds = 30, distance = 200 },
            { kind = "ride", ride = "tram", from = dock, to = far, seconds = 75 },
            { kind = "fly", from = far, to = { name = "Auberdine", world = step.target.world }, seconds = 90 },
        } })
        local lines = ns.Navigator.TravelLines()
        T.eq(lines[1], "Take the tram to Stormwind side (from Deeprun Tram)")
        T.eq(lines[2], "Fly to Auberdine from Stormwind side")
        local text = ns.GuideFrame.CurrentText(step)
        T.contains(text, "Travel: Take the tram to Stormwind side")
        T.contains(text, "then fly to Auberdine")
        ns.Navigator.Draw()
        T.contains(ns.Navigator.view.detail, "Take the tram to Stormwind side")
    end },

    { "Darnassus from Auberdine: boat to Rut'theran, then the portal", function(T)
        local ns = T.fresh()
        local function on(island, name, x, y) local p = place(name, x, y); p.island = island; return p end
        local auberdine = place("Auberdine docks", 0, 0)
        local boat = { ride = "boat", seconds = 120, a = on("Rut'theran", "Rut'theran docks", 0, -900), b = auberdine }
        local portal = { ride = "portal", seconds = 10,
            a = on("Rut'theran", "Rut'theran Village", 20, -880), b = on("Teldrassil", "Darnassus", -400, -1500) }
        local elanaria = on("Teldrassil", "Elanaria", -380, -1480)
        local plan = ns.Travel.Plan(w(10, 10), elanaria, { transports = { boat, portal } })
        T.truthy(plan, "a way there")
        local kinds = {}
        for _, leg in ipairs(plan.legs) do kinds[#kinds + 1] = leg.kind .. (leg.ride and (":" .. leg.ride) or "") end
        T.eq(table.concat(kinds, ","), "walk,ride:boat,walk,ride:portal,walk")
        T.eq(ns.Travel.Plan(w(10, 10), elanaria, { transports = { boat } }), nil, "no walking up from Rut'theran")
        T.eq(ns.Navigator.Describe(plan.legs[4]), "Take the portal to Darnassus")
    end },

    { "Rut'theran is its own island on the Teldrassil map", function(T)
        local ns = T.fresh()
        local real = ns.GameApi.GetMapName
        ns.GameApi.GetMapName = function(id) return id == 1438 and "Teldrassil" or real(id) end
        T.eq(ns.Navigator.IslandOf(1438, 0.56, 0.90), "Rut'theran")
        T.eq(ns.Navigator.IslandOf(1438, 0.55, 0.57), "Teldrassil", "Dolanaar")
        ns.GameApi.GetMapName = real
    end },
}
