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
Travel.NEAREST = 3            -- flight masters tried at each end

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

--- The `count` places nearest `point` on its continent.
local function nearest(places, point, count)
    local list = {}
    for _, p in ipairs(places or {}) do
        local d = dist(point, p.world)
        if d then list[#list + 1] = { place = p, d = d } end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    local out = {}
    for i = 1, math.min(count, #list) do out[i] = list[i].place end
    return out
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

local function consider(best, legs)
    if not legs then return best end
    local s = total(legs)
    if not best or s + Travel.WORTH_IT < best.seconds then return { legs = legs, seconds = s } end
    return best
end

--- Best way across one continent: walk, fly between known paths, or ride
--- something that stays on this continent (the Deeprun Tram, the boat to
--- Teldrassil). Both are places. nil when there's no way.
local function sameContinent(from, target, opts, speed)
    local best
    local walk = walkLeg(from, target, speed)
    if walk then best = { legs = { walk }, seconds = walk.seconds } end
    for _, t in ipairs(opts.transports or {}) do
        for _, ends in ipairs(directions(t)) do
            local dock, other = ends[1], ends[2]
            if dock.world.continent == from.world.continent and other.world.continent == from.world.continent then
                local toDock, fromDock = walkLeg(from, dock, speed), walkLeg(other, target, speed)
                if toDock and fromDock then
                    best = consider(best, { toDock, rideLeg(t, dock, other), fromDock })
                end
            end
        end
    end
    for _, a in ipairs(nearest(opts.flights, from.world, Travel.NEAREST)) do
        for _, b in ipairs(nearest(opts.flights, target.world, Travel.NEAREST)) do
            if a ~= b then
                local toA = walkLeg(from, a, speed)
                local hop = dist(a.world, b.world)
                local fromB = walkLeg(b, target, speed)
                if toA and hop and fromB then
                    local fly = { kind = "fly", from = a, to = b,
                        seconds = Travel.FLY_OVERHEAD + hop * Travel.FLY_DETOUR / Travel.FLY_SPEED }
                    best = consider(best, { toA, fly, fromB })
                end
            end
        end
    end
    return best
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
