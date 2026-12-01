--[[
    Questwalker - Data/Transports.lua

    WoW Forever's boats, zeppelins, tram and portals, for the navigator.
    Each entry runs both ways between its two ends unless `oneWay` (then only
    a -> b). `seconds` is half the boat's loop (the average wait) plus the
    crossing; `kind` names it for the player ("Take the boat to ...").

    Ends are world positions (yards; x north, y west, as the game's
    C_Map.GetWorldPosFromMapPos gives them) on a continent: 0 Eastern
    Kingdoms, 1 Kalimdor, 2991 Zephras Isle. Each is the dry spot you board
    from on the right pier: Auberdine has three (Rut'theran to the north,
    Stormwind, and Menethil/Southshore to the south). `faction` is who can
    use it (nil: anyone).

    Positions and timings are the game's own data (transport paths from
    wago.tools DB2 build 1.60.1.70862, CMaNGOS classic-db spawns and area
    triggers), as collected by Shortest Path Forever.
]]

local _, ns = ...
ns.Data = ns.Data or {}

local function at(continent, x, y, name, island)
    return { name = name, world = { continent = continent, x = x, y = y }, island = island }
end

local AUBERDINE_RUTTHERAN = at(1, 6579.1, 760.2, "Auberdine, north pier (Rut'theran boat)")
local AUBERDINE_STORMWIND = at(1, 6547.3, 927.4, "Auberdine (Stormwind boat)")
local AUBERDINE_MENETHIL = at(1, 6419.9, 815.9, "Auberdine, south pier (Menethil boat)")
local RUTTHERAN = at(1, 8553.2, 1022.9, "Rut'theran Village docks", "Rut'theran")
local STORMWIND = at(0, -8640.8, 1333.3, "Stormwind Harbor (Auberdine boat)")
local MENETHIL_AUBERDINE = at(0, -3721.4, -585.1, "Menethil Harbor (Auberdine boat)")
local MENETHIL_THERAMORE = at(0, -3904.5, -601.0, "Menethil Harbor (Theramore boat)")
local SOUTHSHORE = at(0, -1086.6, -553.2, "Southshore docks")
local THERAMORE = at(1, -4008.0, -4732.3, "Theramore docks")

-- Islands: places you can't walk to or from the rest of the world, only
-- by boat, portal or flight. Map name -> island.
ns.Data.Islands = {
    ["Teldrassil"] = "Teldrassil",
    ["Darnassus"] = "Teldrassil",
    ["Rut'theran Village"] = "Rut'theran",
    ["Zephras Isle"] = "Zephras Isle",
}
-- Parts of a map that are an island of their own (0-1 map coordinates):
-- Rut'theran Village, at the foot of Teldrassil, is only joined to the rest
-- of it by the portal to Darnassus.
ns.Data.IslandAreas = {
    { map = "Teldrassil", island = "Rut'theran", minY = 0.84, minX = 0.45, maxX = 0.70 },
}

ns.Data.Transports = {
    -- Alliance
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 183, a = STORMWIND, b = AUBERDINE_STORMWIND },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 191, a = AUBERDINE_STORMWIND, b = STORMWIND },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 250, a = AUBERDINE_RUTTHERAN, b = RUTTHERAN },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 262, a = RUTTHERAN, b = AUBERDINE_RUTTHERAN },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 227, a = AUBERDINE_MENETHIL, b = MENETHIL_AUBERDINE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 244, a = MENETHIL_AUBERDINE, b = AUBERDINE_MENETHIL },
    -- The one-way loop Menethil -> Southshore -> Auberdine -> Menethil,
    -- from the same piers as the Menethil boat.
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 385, a = MENETHIL_AUBERDINE, b = SOUTHSHORE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 328, a = SOUTHSHORE, b = AUBERDINE_MENETHIL },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 467, a = SOUTHSHORE, b = MENETHIL_AUBERDINE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 525, a = AUBERDINE_MENETHIL, b = SOUTHSHORE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 268, a = MENETHIL_THERAMORE, b = THERAMORE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 270, a = THERAMORE, b = MENETHIL_THERAMORE },
    { kind = "boat", faction = "Alliance", seconds = 257,
      a = at(1, -4214.9, 3283.6, "Feathermoon Stronghold docks"), b = at(1, -4350.2, 2423.9, "the Forgotten Coast docks") },
    { kind = "tram", faction = "Alliance", seconds = 75,
      a = at(0, -4840.3, -1330.5, "the Deeprun Tram (Tinker Town)"),
      b = at(0, -8346.5, 514.0, "the Deeprun Tram (Dwarven District)") },
    { kind = "zeppelin", faction = "Alliance", seconds = 300,
      a = at(0, 537.3, 417.9, "the Dalaran skyship"), b = at(2991, 1858.7, 569.2, "Zephras Isle (Alliance skyship)", "Zephras Isle") },

    -- Horde
    { kind = "zeppelin", faction = "Horde", seconds = 245,
      a = at(1, 1405.0, -4605.0, "Orgrimmar zeppelin tower (Grom'gol)"), b = at(0, -12464.0, 231.6, "Grom'gol zeppelin tower") },
    { kind = "zeppelin", faction = "Horde", seconds = 296,
      a = at(1, 1318.1, -4658.0, "Orgrimmar zeppelin tower (Undercity)"), b = at(0, 2062.4, 293.0, "Tirisfal zeppelin tower (Orgrimmar)") },
    { kind = "zeppelin", faction = "Horde", seconds = 273,
      a = at(0, -12406.9, 211.8, "Grom'gol zeppelin tower (Undercity)"), b = at(0, 2062.6, 235.3, "Tirisfal zeppelin tower (Grom'gol)") },
    { kind = "zeppelin", faction = "Horde", seconds = 275,
      a = at(1, -792.0, 370.1, "Skywatcher Plateau skyship"),
      b = at(2991, 1962.2, 1014.9, "Zephras Isle (Horde skyship)", "Zephras Isle") },

    -- Anyone
    { kind = "boat", seconds = 290,
      a = at(1, -1007.0, -3824.9, "Ratchet docks"), b = at(0, -14284.6, 561.2, "Booty Bay docks") },
    { kind = "boat", seconds = 211,
      a = at(1, -6929.4, -4931.3, "Steamwheedle Port docks"), b = at(0, -8226.9, -5783.1, "Powderfuse Port docks") },
    -- The portal between Rut'theran Village and Darnassus (both ways).
    { kind = "portal", seconds = 10,
      a = at(1, 8799.4, 969.8, "Rut'theran Village", "Rut'theran"),
      b = at(1, 9947.5, 2630.0, "Darnassus", "Teldrassil") },
}
