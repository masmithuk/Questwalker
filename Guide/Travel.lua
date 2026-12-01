--[[
    Questwalker - Guide/Travel.lua

    Plans how to get from where you are to a step, like a sat-nav picking
    a route: walk straight there, or

      fly      walk to a flight master you know, fly to the one you know
               nearest the step, walk the rest
      hearth   your Hearthstone is ready and you're bound near the step
      ride     the step is on another continent: walk (or fly) to a boat
               or zeppelin, ride it, then carry on from the other dock

    The quickest wins, with every option timed in seconds. Only flight
    masters you've used are counted (Questwalker remembers them when you
    open a flight map), because you can only fly between paths you've
    discovered.

    Pure: positions in, legs out. The Navigator calls this about once a
    second and shows the first leg.

    A plan is { seconds, legs = { leg, ... } } where a leg is one of
      { kind = "walk", to = place, seconds }
      { kind = "fly", from = place, to = place, seconds }
      { kind = "hearth", to = place, seconds }
      { kind = "ride", ride = "boat"|"zeppelin", from = place, to = place, seconds }
    and a place is { world = {continent, x, y}, name, mapID?, x?, y? }.
]]

local _, ns = ...

local Travel = {}
ns.Travel = Travel

Travel.RUN_SPEED = 7          -- yards a second on foot
Travel.MOUNT_SPEED = 11       -- 60% mount
Travel.FLY_SPEED = 30         -- flight paths
Travel.FLY_DETOUR = 1.3       -- flight paths aren't straight lines
Travel.FLY_OVERHEAD = 25      -- talking to the flight master, take-off, landing
Travel.HEARTH_OVERHEAD = 12   -- the cast and the loading screen
Travel.RIDE_SECONDS = 150     -- average wait plus the crossing
Travel.WORTH_IT = 30          -- an option must save this many seconds to beat walking

local function dist(a, b)
    if not (a and b) or a.continent ~= b.continent then return nil end
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end
Travel.Distance = dist

--- A world position or a place, as a place ({ world, island? }).
local function asPlace(p, island)
    if p and p.world then return p end
    return p and { world = p, island = island } or nil
end

--- Can you walk between two places? Not between an island (Teldrassil,
--- Zephras Isle...) and anywhere off it: that takes a boat or a flight.
local function walkable(a, b)
    return (a.island or false) == (b.island or false)
end
Travel.Walkable = walkable

local function walkLeg(from, place, speed)
    if not walkable(from, place) then return nil end
    local d = dist(from.world, place.world)
    if not d then return nil end
    return { kind = "walk", to = place, seconds = d / speed, distance = d }
end

local function total(legs)
    local s = 0
    for _, leg in ipairs(legs) do s = s + leg.seconds end
    return s
end

--- The ways a transport can be ridden: { from, to } pairs (one, or both
--- for a two-way route).
local function directions(t)
    if t.oneWay then return { { t.a, t.b } } end
    return { { t.a, t.b }, { t.b, t.a } }
end

local function rideLeg(t, from, to)
    return { kind = "ride", ride = t.ride, from = from, to = to, seconds = t.seconds or Travel.RIDE_SECONDS }
end

--- Best way across one continent: a shortest-path search over walking,
--- flights between known paths and rides that stay on this continent (the
--- Deeprun Tram, the Teldrassil boat, the Darnassus portal), so a journey
--- can chain them (boat to Rut'theran, then the portal). Every ride or
--- flight must save Travel.WORTH_IT seconds to be chosen over walking.
--- Both are places. nil when there's no way.
local function sameContinent(from, target, opts, speed)
    local continent = from.world.continent
    if target.world.continent ~= continent then return nil end
    local nodes, index = { from, target }, {}
    local function add(p)
        if p and p.world and p.world.continent == continent and not index[p] then
            nodes[#nodes + 1] = p
            index[p] = #nodes
        end
    end
    index[from], index[target] = 1, 2
    local rides = {} -- node -> list of { t, to }
    for _, t in ipairs(opts.transports or {}) do
        for _, ends in ipairs(directions(t)) do
            local dock, other = ends[1], ends[2]
            if dock.world.continent == continent and other.world.continent == continent then
                add(dock); add(other)
                rides[dock] = rides[dock] or {}
                table.insert(rides[dock], { t = t, to = other })
            end
        end
    end
    local flights = {}
    for _, f in ipairs(opts.flights or {}) do
        if f.world and f.world.continent == continent then add(f); flights[f] = true end
    end

    -- Dijkstra (few nodes, so a plain scan for the next one is fine).
    local cost, leg, prev, done = { [1] = 0 }, {}, {}, {}
    while true do
        local u, best
        for i = 1, #nodes do
            if not done[i] and cost[i] and (not best or cost[i] < best) then u, best = i, cost[i] end
        end
        if not u or u == 2 then break end
        done[u] = true
        local here = nodes[u]
        local function relax(v, l, penalty)
            local c = best + l.seconds + (penalty or 0)
            if not done[v] and (not cost[v] or c < cost[v]) then cost[v], leg[v], prev[v] = c, l, u end
        end
        for v = 2, #nodes do
            if v ~= u then
                local w = walkLeg(here, nodes[v], speed)
                if w then relax(v, w) end
            end
        end
        for _, r in ipairs(rides[here] or {}) do
            relax(index[r.to], rideLeg(r.t, here, r.to), Travel.WORTH_IT)
        end
        if flights[here] then
            for other in pairs(flights) do
                local hop = other ~= here and dist(here.world, other.world)
                if hop then
                    relax(index[other], { kind = "fly", from = here, to = other,
                        seconds = Travel.FLY_OVERHEAD + hop * Travel.FLY_DETOUR / Travel.FLY_SPEED }, Travel.WORTH_IT)
                end
            end
        end
    end
    if not cost[2] then return nil end
    local legs, v = {}, 2
    while v ~= 1 do
        table.insert(legs, 1, leg[v])
        v = prev[v]
    end
    -- Walks of no distance (off one boat, onto the next) aren't steps.
    for i = #legs, 1, -1 do
        if #legs > 1 and legs[i].kind == "walk" and (legs[i].distance or 0) < 1 then table.remove(legs, i) end
    end
    return { legs = legs, seconds = total(legs) }
end

--- Plan a journey.
-- @param from world position {continent, x, y}, or a place { world, island? }
-- @param target place ({ world, island?, name, mapID?, x?, y? })
-- @param opts { flights = {place}, hearth = place|nil (only when ready),
--               transports = { {ride, a = place, b = place, seconds?, oneWay?} },
--               mounted = bool, fromIsland = name of the island you're on }
-- @return plan or nil when there's no way there
function Travel.Plan(from, target, opts)
    opts = opts or {}
    from = asPlace(from, opts.fromIsland)
    if not (from and target and target.world) then return nil end
    local speed = opts.speed or (opts.mounted and Travel.MOUNT_SPEED or Travel.RUN_SPEED)
    local candidates = {}

    if from.world.continent == target.world.continent then
        candidates[#candidates + 1] = sameContinent(from, target, opts, speed)
    else
        -- Boats and zeppelins between continents.
        for _, t in ipairs(opts.transports or {}) do
            for _, ends in ipairs(directions(t)) do
                local dock, other = ends[1], ends[2]
                if dock.world.continent == from.world.continent and other.world.continent == target.world.continent then
                    local before = sameContinent(from, dock, opts, speed)
                    local after = sameContinent(other, target, opts, speed)
                    if before and after then
                        local legs = {}
                        for _, l in ipairs(before.legs) do legs[#legs + 1] = l end
                        legs[#legs + 1] = rideLeg(t, dock, other)
                        for _, l in ipairs(after.legs) do legs[#legs + 1] = l end
                        candidates[#candidates + 1] = { legs = legs, seconds = total(legs) }
                    end
                end
            end
        end
    end

    -- Hearthstone: from anywhere, if you're bound on the step's continent.
    local hearth = opts.hearth
    if hearth and hearth.world and hearth.world.continent == target.world.continent then
        local after = sameContinent(hearth, target, opts, speed)
        if after then
            local legs = { { kind = "hearth", to = hearth, seconds = Travel.HEARTH_OVERHEAD } }
            for _, l in ipairs(after.legs) do legs[#legs + 1] = l end
            local s = total(legs)
            candidates[#candidates + 1] = { legs = legs, seconds = s + Travel.WORTH_IT, real = s }
        end
    end

    local best
    for _, c in ipairs(candidates) do
        if not best or c.seconds < best.seconds then best = c end
    end
    if best and best.real then best.seconds, best.real = best.real, nil end
    return best
end
