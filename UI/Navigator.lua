--[[
    Questwalker - UI/Navigator.lua

    The built-in arrow: sat-nav style directions to the current step,
    without any other addon.

        [arrow]  Turn left
                 240 yd - about 35 sec
                 Talk to Zureetha Fargaze

    The arrow turns as you do and goes from green (ahead) to red (behind
    you). The big line is the instruction: Go straight, Bear left, Turn
    right, Turn around, Arriving, You've arrived. For long trips it plans
    the journey (Guide/Travel.lua) and guides you one leg at a time: "Go to
    the flight master", "Fly to Camp Taurajo", "Use your Hearthstone",
    "Take the zeppelin to Grom'gol". The route is drawn as dots on the
    world map.

    It remembers what it needs as you play: the flight masters you've
    opened a flight map at (only discovered paths are used) and where you
    set your hearthstone.

    Chosen with Settings > Waypoint arrow > "Questwalker arrow"; it's the
    automatic choice unless Shortest Path Forever is installed. Shift-drag
    to move it.
]]

local _, ns = ...

local Navigator = {}
ns.Navigator = Navigator

local L = ns.L
local Travel = ns.Travel

local HEARTHSTONE = 6948
local ARRIVED = 8          -- yards
local ARRIVING = 35
local LEG_DONE = 12        -- close enough to a flight master or dock
local REPLAN_EVERY = 1     -- seconds
local DRAW_EVERY = 0.05
local NODE_MATCH_YARDS = 120 -- a flight master this close to a flight map node is that node
local ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"

local frame
local target        -- the current step's stop { map, x, y, title }
local plan          -- the journey (Travel.Plan)
local planKind      -- signature of the plan's shape, for hysteresis
local arrivedFor    -- target signature we've played the arrival sound for
local sinceReplan = math.huge
local pending = 0

local function charGuide() return ns.Settings.char.guide end

---------------------------------------------------------------------------
-- What the navigator remembers
---------------------------------------------------------------------------

--- Remember flight masters: the one you're talking to, and those whose
--- zone matches a discovered node on the flight map.
function Navigator.OnTaxiMap()
    local known = charGuide().flights or {}
    charGuide().flights = known
    local npc = ns.GameApi.GetNpcID("npc")
    if npc then known[npc] = true end
    local masters = ns.QuestieData.IsReady() and ns.QuestieData.GetFlightMasters(ns.Character.Detect().faction) or {}
    -- Each discovered node on the flight map, matched to the flight master
    -- standing there: by position where the game gives it, else by name.
    local matched = false
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID then
        local okId, taxiMap = pcall(GetTaxiMapID)
        local okNodes, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, okId and taxiMap or nil)
        if okNodes and type(nodes) == "table" then
            for _, node in ipairs(nodes) do
                local state = node.state
                local discovered = state == 0 or state == 1
                    or (Enum and Enum.FlightPathState and (state == Enum.FlightPathState.Current
                        or state == Enum.FlightPathState.Reachable))
                local pos = node.position
                if discovered and pos and taxiMap then
                    local x, y = pos.x, pos.y
                    if pos.GetXY then x, y = pos:GetXY() end
                    local world = x and ns.GameApi.GetWorldPosition(taxiMap, x, y)
                    local best, bestD = nil, NODE_MATCH_YARDS
                    for _, m in ipairs(masters) do
                        local p = m.points and m.points[1]
                        local mw = p and ns.GameApi.GetWorldPosition(p.mapID, p.x, p.y)
                        local d = world and mw and Travel.Distance(world, mw)
                        if d and d < bestD then best, bestD = m, d end
                    end
                    if best then
                        known[best.id] = true
                        matched = true
                    end
                end
            end
        end
    end
    if matched or not (NumTaxiNodes and TaxiNodeName and TaxiNodeGetType) then return end

    -- By name: "Lakeshire, Redridge" is in "Redridge Mountains". A zone with
    -- one flight master is a sure match; with several, the town name must
    -- appear in the master's spawn zone (it rarely does), so it's skipped.
    local byZone = {}
    for _, m in ipairs(masters) do
        local p = m.points and m.points[1]
        local zoneName = p and ns.GameApi.GetMapName(p.mapID)
        if zoneName then
            byZone[zoneName] = byZone[zoneName] or {}
            table.insert(byZone[zoneName], m)
        end
    end
    for i = 1, NumTaxiNodes() do
        local kind = TaxiNodeGetType(i)
        if kind == "REACHABLE" or kind == "CURRENT" then
            local node = TaxiNodeName(i) or ""
            local town, zone = node:match("^(.-),%s*(.+)$")
            town, zone = town or node, zone or node
            for zoneName, inZone in pairs(byZone) do
                local fits = zoneName == zone or zoneName:find(zone, 1, true) == 1
                    or zoneName == town or zoneName:find(town, 1, true) == 1
                if fits and #inZone == 1 then known[inZone[1].id] = true end
            end
        end
    end
end

--- Remember where you set your hearthstone.
function Navigator.OnHearthBound()
    local pos = ns.GameApi.GetPlayerPosition()
    if not pos then return end
    charGuide().bindPoint = { mapID = pos.mapID, x = pos.x, y = pos.y,
        name = ns.GameApi.GetBindLocation and ns.GameApi.GetBindLocation() or nil }
end

--- The island a map point is on (Teldrassil, Rut'theran...), or nil for
--- the mainland. x, y are 0-1 map coordinates.
function Navigator.IslandOf(mapID, x, y)
    local name = mapID and ns.GameApi.GetMapName(mapID)
    if not name then return nil end
    for _, area in ipairs(ns.Data.IslandAreas or {}) do
        if area.map == name and x and y and y >= (area.minY or 0) and y <= (area.maxY or 1)
            and x >= (area.minX or 0) and x <= (area.maxX or 1) then
            return area.island
        end
    end
    return ns.Data.Islands and ns.Data.Islands[name] or nil
end

local function place(mapID, x, y, name)
    local world = mapID and ns.GameApi.GetWorldPosition(mapID, x, y)
    if not world then return nil end
    return { world = world, mapID = mapID, x = x, y = y, name = name, island = Navigator.IslandOf(mapID, x, y) }
end

local function hearthReady()
    local count = GetItemCount and GetItemCount(HEARTHSTONE) or 0
    if count < 1 then return false end
    local cooldown = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not cooldown then return true end
    local start, duration = cooldown(HEARTHSTONE)
    return not start or start == 0 or duration == 0
end

--- The boats, trams, zeppelins and portals a faction can use, as
--- Travel.Plan wants them. Docks are world positions (Data/Transports.lua);
--- a pier shared by two routes is one place.
function Navigator.TransportsFor(faction)
    local out, docks = {}, {}
    local function dock(e)
        docks[e] = docks[e] or { world = e.world, name = e.name, island = e.island }
        return docks[e]
    end
    for _, t in ipairs(ns.Data.Transports or {}) do
        if not t.faction or t.faction == faction then
            out[#out + 1] = { ride = t.kind, a = dock(t.a), b = dock(t.b), seconds = t.seconds, oneWay = t.oneWay }
        end
    end
    return out
end

--- Everything Travel.Plan needs about this character.
function Navigator.Options()
    local profile = ns.Character.Detect()
    local faction = profile.faction
    local opts = { flights = {}, transports = {} }
    local known = charGuide().flights or {}
    if ns.QuestieData.IsReady() then
        for _, m in ipairs(ns.QuestieData.GetFlightMasters(faction)) do
            local p = known[m.id] and m.points and m.points[1]
            local pl = p and place(p.mapID, p.x, p.y, m.name)
            if pl then
                pl.zone = ns.GameApi.GetMapName(p.mapID)
                opts.flights[#opts.flights + 1] = pl
            end
        end
    end
    opts.transports = Navigator.TransportsFor(faction)
    local bind = charGuide().bindPoint
    if bind and hearthReady() then
        opts.hearth = place(bind.mapID, bind.x, bind.y, bind.name)
    end
    opts.mounted = IsMounted and IsMounted() or false
    -- You'll mount up (or shift) for the trip: weigh walking legs against
    -- flights and boats at the speed you can actually travel.
    local travel = ns.Character.TravelSpeed(profile)
    opts.speed = math.max(opts.mounted and ns.Travel.MOUNT_SPEED or ns.Travel.RUN_SPEED,
        ns.Travel.RUN_SPEED * travel.multiplier)
    opts.speedSource = travel.source
    return opts
end

---------------------------------------------------------------------------
-- Directions (pure)
---------------------------------------------------------------------------

--- The instruction for walking somewhere `rel` radians off your facing
--- (negative: to the left) and `distance` yards away.
function Navigator.Instruction(rel, distance)
    if distance <= ARRIVED then return L.NAV_ARRIVED end
    if distance <= ARRIVING then return L.NAV_ARRIVING end
    local deg = math.abs(rel) * 180 / math.pi
    local side = rel < 0 and "LEFT" or "RIGHT"
    if deg <= 20 then return L.NAV_STRAIGHT end
    if deg <= 60 then return L["NAV_BEAR_" .. side] end
    if deg <= 140 then return L["NAV_TURN_" .. side] end
    return L.NAV_TURN_AROUND
end

--- "about 35 sec" / "about 4 min".
function Navigator.Eta(seconds)
    if not seconds then return "" end
    if seconds < 60 then return L.NAV_ETA_SEC:format(math.max(5, math.floor(seconds / 5 + 0.5) * 5)) end
    return L.NAV_ETA_MIN:format(math.floor(seconds / 60 + 0.5))
end

--- What a leg asks you to do, as { main, detail, point (place to head for) }.
function Navigator.Describe(leg, stepTitle)
    if leg.kind == "walk" then
        return nil, stepTitle, leg.to
    elseif leg.kind == "fly" then
        return L.NAV_FLY_FMT:format(leg.to.zone or leg.to.name or "?"), L.NAV_FLY_FROM_FMT:format(leg.from.name or "?"), leg.from
    elseif leg.kind == "hearth" then
        return L.NAV_HEARTH, L.NAV_HEARTH_TO_FMT:format(leg.to.name or ns.GameApi.GetMapName(leg.to.mapID) or "?"), nil
    elseif leg.kind == "ride" then
        local fmt = (leg.ride == "zeppelin" and L.NAV_ZEPPELIN_FMT) or (leg.ride == "tram" and L.NAV_TRAM_FMT)
            or (leg.ride == "portal" and L.NAV_PORTAL_FMT) or L.NAV_BOAT_FMT
        local main = fmt:format(leg.to.name or "?")
        return main, leg.from.name, leg.from
    end
    return nil, stepTitle, nil
end

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

local function shape(p)
    if not p then return "" end
    local parts = {}
    for _, leg in ipairs(p.legs) do
        parts[#parts + 1] = leg.kind .. ":" .. tostring(leg.to and leg.to.name)
    end
    return table.concat(parts, ">")
end

--- A function timing journeys the way the arrow plans them (flights you
--- know, boats, zeppelins, trams, portals, at your travel speed):
--- fn(from, to) -> seconds, or nil when there's no way there. `from` is a
--- world position or a map point ({ mapID, x, y, world }), `to` a map
--- point. Built once and reused for many journeys.
-- @param withHearth also consider your Hearthstone when it's ready (a
--                   trip from where you are now, not one planned for later)
function Navigator.JourneyTimer(withHearth)
    local opts = Navigator.Options()
    if not withHearth then opts.hearth = nil end
    local function asPlace(p)
        if p and p.mapID and p.x then return place(p.mapID, p.x, p.y) end
        return p and p.continent and { world = p } or nil
    end
    return function(from, to)
        local a, b = asPlace(from), asPlace(to)
        if not (a and b) then return nil end
        local journey = Travel.Plan(a, b, opts)
        return journey and journey.seconds or nil
    end
end

--- Work out (or keep) the journey from where you are.
function Navigator.Replan(world, mapID, x, y)
    sinceReplan = 0
    if not (target and world) then plan = nil; return end
    local dest = place(target.map, target.x, target.y, target.title)
    if not dest then plan = nil; return end
    local opts = Navigator.Options()
    opts.fromIsland = Navigator.IslandOf(mapID, x, y)
    local fresh = Travel.Plan(world, dest, opts)
    Navigator.lastPlan, Navigator.lastFrom, Navigator.lastDest = fresh, world, dest
    if not fresh then plan = nil; return end
    -- Drop legs already done (you're at the flight master or dock).
    while #fresh.legs > 1 and fresh.legs[1].kind == "walk" and (fresh.legs[1].distance or 0) <= LEG_DONE do
        table.remove(fresh.legs, 1)
    end
    local newShape = shape(fresh)
    local progressed = planKind and #newShape < #planKind and planKind:sub(-#newShape) == newShape
    if plan and planKind ~= newShape and not progressed then
        -- Only change route once the new one has been better for a few
        -- seconds, so the arrow doesn't flip between two close options.
        pending = (pending or 0) + 1
        if pending < 3 then return end
    end
    pending = 0
    local changed = planKind ~= newShape
    plan, planKind = fresh, newShape
    -- The guide window says how to travel too: refresh it when that changes.
    if changed and ns.GuideFrame and ns.Engine and ns.Engine.state then
        ns.Util.Protect("guide travel", function() ns.GuideFrame.Update(ns.Engine.state) end)
    end
end

--- Tests only: use this plan, and stop replanning.
function Navigator._SetPlanForTest(p)
    plan, planKind, sinceReplan = p, shape(p), -math.huge
end

--- The journey in words, one line per tram/boat/zeppelin/flight/hearth
--- (walking is left to the arrow). Empty when it's just a walk.
function Navigator.TravelLines()
    local lines = {}
    if not (plan and target) then return lines end
    for _, leg in ipairs(plan.legs) do
        if leg.kind ~= "walk" then
            local main, from = Navigator.Describe(leg, target.title)
            if leg.kind == "ride" then
                lines[#lines + 1] = from and from ~= "" and L.NAV_STEP_FROM_FMT:format(main, from) or main
            else
                lines[#lines + 1] = main .. (from and (" " .. from) or "")
            end
        end
    end
    return lines
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function savePosition(f)
    local point, _, relativePoint, x, y = f:GetPoint(1)
    ns.Settings.account.navigator = { point = point, relativePoint = relativePoint, x = x, y = y }
end

local function create()
    local f = CreateFrame("Frame", "QuestwalkerNavigator", UIParent)
    f:SetSize(250, 64)
    local saved = ns.Settings.account.navigator
    if type(saved) == "table" and saved.point then
        f:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -70)
    end
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function()
        if IsShiftKeyDown() and not ns.GameApi.InCombat() then f:StartMoving() end
    end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        savePosition(f)
    end)
    f:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L.NAV_TITLE, 1, 0.82, 0)
        GameTooltip:AddLine(L.NAV_HINT, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0, 0, 0, 0.45)
    f.arrow = f:CreateTexture(nil, "ARTWORK")
    f.arrow:SetSize(52, 52)
    f.arrow:SetPoint("LEFT", f, "LEFT", 6, 0)
    f.arrow:SetTexture(ARROW_TEXTURE)
    f.main = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.main:SetPoint("TOPLEFT", f, "TOPLEFT", 64, -7)
    f.main:SetPoint("RIGHT", f, "RIGHT", -6, 0)
    f.main:SetJustifyH("LEFT")
    f.distance = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.distance:SetPoint("TOPLEFT", f.main, "BOTTOMLEFT", 0, -3)
    f.distance:SetPoint("RIGHT", f, "RIGHT", -6, 0)
    f.distance:SetJustifyH("LEFT")
    f.detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.detail:SetPoint("TOPLEFT", f.distance, "BOTTOMLEFT", 0, -3)
    f.detail:SetPoint("RIGHT", f, "RIGHT", -6, 0)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetTextColor(0.8, 0.8, 0.8)

    local draw = ns.Util.Protect("Questwalker arrow", function() Navigator.Draw() end)
    f:SetScript("OnUpdate", function(_, dt)
        f.elapsed = (f.elapsed or 0) + (dt or 0)
        sinceReplan = sinceReplan + (dt or 0)
        if f.elapsed < DRAW_EVERY then return end
        f.elapsed = 0
        draw()
    end)
    return f
end

--- Arrow colour for an angle off your facing: green ahead, red behind.
local function arrowColour(rel)
    local t = math.min(1, math.abs(rel) / math.pi)
    if t < 0.5 then return t * 2, 1, 0.1 end
    return 1, 1 - (t - 0.5) * 2, 0.1
end

--- Everything shown, for tests: { main, distance, detail, rel }.
Navigator.view = nil

--- Redraw for where you are now.
function Navigator.Draw()
    if not frame or not target then return end
    local player, facing = ns.Compass.PlayerNow()
    if player and (sinceReplan >= REPLAN_EVERY or not plan) then Navigator.Replan(player.world, player.mapID, player.x, player.y) end

    local view = { main = "", distance = "", detail = target.title or "" }
    if UnitOnTaxi and UnitOnTaxi("player") then
        view.main, view.detail = L.NAV_ON_FLIGHT, target.title or ""
        frame.arrow:Hide()
        if ns.MinimapRoute then ns.MinimapRoute.Clear() end
    elseif not player or not plan or not plan.legs[1] then
        view.main = L.NAV_NO_POSITION
        frame.arrow:Hide()
    else
        local leg = plan.legs[1]
        local main, detail, point = Navigator.Describe(leg, target.title)
        local d = point and Travel.Distance(player.world, point.world)
        local rel
        if point and facing then
            local axes = ns.Compass.Axes(player.mapID)
            local bearing = axes and ns.Compass.Bearing(player.world, point.world, axes)
            rel = bearing and ns.Compass.Relative(bearing, facing)
        end
        if leg.kind == "walk" then
            main = d and rel and Navigator.Instruction(rel, d) or ""
            -- Walking to a dock or flight master: say what it's for.
            local nextLeg = plan.legs[2]
            if nextLeg and nextLeg.kind ~= "walk" and nextLeg.kind ~= "hearth" then
                local nextMain, nextFrom = Navigator.Describe(nextLeg, target.title)
                detail = nextMain .. (nextFrom and nextFrom ~= "" and (" - " .. nextFrom) or "")
            end
        elseif d and d > LEG_DONE and rel then
            -- On your way to the flight master or dock: say what's next.
            detail = (main or "") .. (detail and (" - " .. detail) or "")
            main = Navigator.Instruction(rel, d)
        end
        view.main, view.detail, view.rel = main or "", detail or "", rel
        if d then
            view.distance = ("%d yd - %s"):format(math.floor(d + 0.5), Navigator.Eta(plan.seconds))
        else
            view.distance = Navigator.Eta(plan.seconds)
        end
        if rel then
            frame.arrow:SetRotation(-rel)
            frame.arrow:SetVertexColor(arrowColour(rel))
            frame.arrow:Show()
        else
            frame.arrow:Hide()
        end
        if leg.kind == "walk" and #plan.legs == 1 and d and d <= ARRIVED then
            local sig = ("%s:%.4f:%.4f"):format(tostring(target.map), target.x, target.y)
            if arrivedFor ~= sig then
                arrivedFor = sig
                if PlaySound and SOUNDKIT and SOUNDKIT.MAP_PING then pcall(PlaySound, SOUNDKIT.MAP_PING) end
            end
        end
        if ns.MapPins and ns.MapPins.SetRoute and point then
            ns.MapPins.SetRoute(player, point)
        end
        if ns.MinimapRoute then ns.MinimapRoute.Update(player, point, facing) end
    end
    frame.main:SetText(view.main)
    frame.distance:SetText(view.distance)
    frame.detail:SetText(view.detail)
    Navigator.view = view
end

--- Point the navigator at a stop (the current step), or nil to hide it.
function Navigator.SetTarget(stop)
    target = stop
    plan, planKind = nil, nil
    sinceReplan = math.huge
    if not stop then
        if frame then frame:Hide() end
        Navigator.view = nil
        if ns.MapPins and ns.MapPins.SetRoute then ns.MapPins.SetRoute(nil) end
        if ns.MinimapRoute then ns.MinimapRoute.Clear() end
        return
    end
    frame = frame or create()
    frame:Show()
    Navigator.Draw()
end

--- What the arrow is doing, as lines for /qw arrow: where you are, where
--- it's heading, and each part of the planned journey.
function Navigator.RouteReport()
    local lines = {}
    local function where(p)
        if not p then return "?" end
        local w = p.world or p
        local map = p.mapID and ns.GameApi.GetMapName(p.mapID) or "?"
        return ("%s (map %s %s, continent %s%s)"):format(p.name or "", tostring(p.mapID), map,
            tostring(w.continent), p.island and (", island " .. p.island) or "")
    end
    local player = ns.Compass.PlayerNow()
    if player then
        lines[#lines + 1] = "you: " .. where({ world = player.world, mapID = player.mapID,
            island = Navigator.IslandOf(player.mapID, player.x, player.y) })
    end
    if not target then
        lines[#lines + 1] = "no destination (arrow in use: "
            .. tostring(ns.Waypoints.Resolve(ns.Settings.account.guide.waypoints)) .. ")"
        return lines
    end
    lines[#lines + 1] = "to: " .. where(Navigator.lastDest or { name = target.title, mapID = target.map })
    local known = 0
    for _ in pairs(charGuide().flights or {}) do known = known + 1 end
    local opts = Navigator.Options()
    lines[#lines + 1] = ("flight paths known: %d; transports: %d; travel speed: %.1f yd/s (%s)"):format(
        known, #opts.transports, opts.speed, opts.speedSource or "on foot")
    local p = Navigator.lastPlan
    if not p then
        lines[#lines + 1] = "no way there found"
        return lines
    end
    for i, leg in ipairs(p.legs) do
        local extra = leg.kind == "ride" and (" " .. tostring(leg.ride) .. " from " .. where(leg.from)) or ""
        lines[#lines + 1] = ("%d. %s to %s%s, %ds"):format(i, leg.kind, where(leg.to), extra, math.floor(leg.seconds or 0))
    end
    return lines
end

function Navigator.IsShown()
    return frame ~= nil and frame:IsShown() and target ~= nil
end

function Navigator.Init()
    ns:RegisterEvent("TAXIMAP_OPENED", function() Navigator.OnTaxiMap() end)
    ns:RegisterEvent("HEARTHSTONE_BOUND", function() Navigator.OnHearthBound() end)
end
