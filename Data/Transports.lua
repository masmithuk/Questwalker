--[[
    Questwalker - Data/Transports.lua

    WoW Forever's boats, zeppelins, tram and portals, for the navigator. Each entry
    runs both ways between its two ends unless `oneWay` (then only a -> b).
    `seconds` is roughly the wait plus the ride; `kind` names it for the
    player ("Take the boat to ...").

    An end is a place on a zone map (0-100 coordinates). Where an NPC
    stands at the dock (`npc`), its position from QuestieDB is used instead,
    which is exact; the coordinates are the fallback. `faction` is who can
    use it (nil: anyone).

    Sources: WoW Forever's route list (Stormwind Harbor is new, and the
    Auberdine - Menethil - Southshore boat is a one-way loop).
]]

local _, ns = ...
ns.Data = ns.Data or {}

local AUBERDINE = { name = "Auberdine docks", mapID = 1439, x = 32.4, y = 43.8 }
local MENETHIL = { name = "Menethil Harbor docks", mapID = 1437, x = 4.9, y = 63.5 }
local SOUTHSHORE = { name = "Southshore docks", mapID = 1424, x = 49.0, y = 64.0 }
local LOOP = 150 -- one hop of the Auberdine - Menethil - Southshore loop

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
    { kind = "boat", faction = "Alliance", seconds = 150,
      a = { name = "Stormwind Harbor (Auberdine boat)", npc = 276318, mapID = 1453, x = 22.0, y = 31.0 },
      b = AUBERDINE },
    { kind = "tram", faction = "Alliance", seconds = 75,
      a = { name = "the Deeprun Tram (Tinker Town)", mapID = 1455, x = 76.28, y = 51.31 },
      b = { name = "the Deeprun Tram (Dwarven District)", mapID = 1453, x = 66.4, y = 35.0 } },
    { kind = "boat", faction = "Alliance", seconds = 150,
      a = { name = "Menethil Harbor docks", mapID = 1437, x = 4.6, y = 57.0 },
      b = { name = "Theramore docks", mapID = 1445, x = 71.5, y = 56.4 } },
    { kind = "boat", faction = "Alliance", seconds = 120,
      a = { name = "Rut'theran Village docks", mapID = 1438, x = 54.9, y = 96.8 },
      b = AUBERDINE },
    -- The portal between Rut'theran Village and Darnassus (both ways).
    { kind = "portal", seconds = 10,
      a = { name = "Rut'theran Village", mapID = 1438, x = 55.9, y = 89.6 },
      b = { name = "Darnassus", mapID = 1457, x = 30.0, y = 41.4 } },
    -- The one-way loop Auberdine -> Menethil -> Southshore -> Auberdine.
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = LOOP, a = AUBERDINE, b = MENETHIL },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = LOOP, a = MENETHIL, b = SOUTHSHORE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = LOOP, a = SOUTHSHORE, b = AUBERDINE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 2 * LOOP, a = AUBERDINE, b = SOUTHSHORE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 2 * LOOP, a = MENETHIL, b = AUBERDINE },
    { kind = "boat", faction = "Alliance", oneWay = true, seconds = 2 * LOOP, a = SOUTHSHORE, b = MENETHIL },

    -- Horde
    { kind = "zeppelin", faction = "Horde", seconds = 150,
      a = { name = "Orgrimmar zeppelin tower", mapID = 1411, x = 50.8, y = 13.6 },
      b = { name = "Tirisfal zeppelin tower", mapID = 1420, x = 60.7, y = 58.8 } },
    { kind = "zeppelin", faction = "Horde", seconds = 150,
      a = { name = "Orgrimmar zeppelin tower", mapID = 1411, x = 50.6, y = 12.6 },
      b = { name = "Grom'gol zeppelin tower", mapID = 1434, x = 31.4, y = 29.8 } },
    { kind = "zeppelin", faction = "Horde", seconds = 150,
      a = { name = "Tirisfal zeppelin tower (Grom'gol)", mapID = 1420, x = 61.9, y = 59.2 },
      b = { name = "Grom'gol zeppelin tower", mapID = 1434, x = 31.6, y = 29.2 } },

    -- Anyone
    { kind = "boat", seconds = 150,
      a = { name = "Booty Bay docks", mapID = 1434, x = 25.9, y = 73.1 },
      b = { name = "Ratchet docks", mapID = 1413, x = 63.7, y = 38.6 } },
}
