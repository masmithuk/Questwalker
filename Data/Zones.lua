--[[
    Questwalker - Data/Zones.lua

    Level range of each outdoor zone, by the zone's map name, used to warn
    when a step takes you into a zone well above your level. These are
    the usual Classic ranges (as on the Warcraft Wiki); update a zone here
    if Forever re-levels it. A zone missing here (cities, zones new in
    Forever) simply gets no warning, and a cave or sub-zone map uses the
    zone it's in. Data/Routes.lua's level bands are the guide's choice of
    where to quest, not zone ranges, so the two are kept separately.
]]

local _, ns = ...

ns.Data.Zones = {
    -- Starting zones
    ["Elwynn Forest"]        = { min = 1,  max = 10 },
    ["Dun Morogh"]           = { min = 1,  max = 10 },
    ["Teldrassil"]           = { min = 1,  max = 10 },
    ["Durotar"]              = { min = 1,  max = 10 },
    ["Mulgore"]              = { min = 1,  max = 10 },
    ["Tirisfal Glades"]      = { min = 1,  max = 10 },

    ["Westfall"]             = { min = 10, max = 20 },
    ["Loch Modan"]           = { min = 10, max = 20 },
    ["Darkshore"]            = { min = 10, max = 20 },
    ["Silverpine Forest"]    = { min = 10, max = 20 },
    ["The Barrens"]          = { min = 10, max = 25 },
    ["Redridge Mountains"]   = { min = 15, max = 25 },
    ["Stonetalon Mountains"] = { min = 15, max = 27 },
    ["Ashenvale"]            = { min = 18, max = 30 },
    ["Duskwood"]             = { min = 18, max = 30 },
    ["Hillsbrad Foothills"]  = { min = 20, max = 30 },
    ["Wetlands"]             = { min = 20, max = 30 },
    ["Thousand Needles"]     = { min = 25, max = 35 },
    ["Alterac Mountains"]    = { min = 30, max = 40 },
    ["Arathi Highlands"]     = { min = 30, max = 40 },
    ["Desolace"]             = { min = 30, max = 40 },
    ["Stranglethorn Vale"]   = { min = 30, max = 45 },
    ["Dustwallow Marsh"]     = { min = 35, max = 45 },
    ["Badlands"]             = { min = 35, max = 45 },
    ["Swamp of Sorrows"]     = { min = 35, max = 45 },
    ["Feralas"]              = { min = 40, max = 50 },
    ["The Hinterlands"]      = { min = 40, max = 50 },
    ["Tanaris"]              = { min = 40, max = 50 },
    ["Searing Gorge"]        = { min = 43, max = 50 },
    ["Azshara"]              = { min = 45, max = 55 },
    ["Blasted Lands"]        = { min = 45, max = 55 },
    ["Un'Goro Crater"]       = { min = 48, max = 55 },
    ["Felwood"]              = { min = 48, max = 55 },
    ["Burning Steppes"]      = { min = 50, max = 58 },
    ["Western Plaguelands"]  = { min = 51, max = 58 },
    ["Eastern Plaguelands"]  = { min = 53, max = 60 },
    ["Winterspring"]         = { min = 53, max = 60 },
    ["Deadwind Pass"]        = { min = 55, max = 60 },
    ["Silithus"]             = { min = 55, max = 60 },
}
