--[[
    Questwalker - Core/Character.lua

    Reads the player's race, class, faction and level and normalises them
    into a "profile" table the Advisor understands.

    All WoW API access goes through an injectable `api` table so the logic
    can be tested outside the game (see tests/).
]]

local _, ns = ...

local Character = {}
ns.Character = Character

--- Default API adapter: thin wrappers over the real game functions.
Character.defaultApi = {
    UnitRace = function() return UnitRace("player") end,
    UnitClass = function() return UnitClass("player") end,
    UnitLevel = function() return UnitLevel("player") end,
    UnitFactionGroup = function() return UnitFactionGroup("player") end,
}

local function normalise(token)
    -- Parenthesised: gsub also returns a match count we don't want.
    return ((token or ""):lower():gsub("[^%a]", ""))
end

--- Map a raceFile / localized race name to a key in ns.Data.Races.
--- Returns nil when the race is unknown.
function Character.ResolveRaceKey(raceFile, localizedName)
    local races = ns.Data.Races
    if raceFile and races[raceFile] then
        return raceFile
    end

    -- Fall back to fuzzy matching, which also catches the Skyborne
    -- sub-races whose tokens weren't documented at launch.
    local candidates = { normalise(raceFile), normalise(localizedName) }
    for key, race in pairs(races) do
        local names = { normalise(key), normalise(race.name) }
        for _, alias in ipairs(race.aliases or {}) do
            names[#names + 1] = alias
        end
        for _, candidate in ipairs(candidates) do
            if candidate ~= "" then
                for _, name in ipairs(names) do
                    if candidate == name or candidate:find(name, 1, true) then
                        return key
                    end
                end
            end
        end
    end
    return nil
end

--- Allowed classes for a race on a given faction.
function Character.GetRaceClasses(race, faction)
    if race.classes then
        return race.classes
    end
    if race.classesByFaction then
        return race.classesByFaction[faction] or {}
    end
    return {}
end

--- Build the player profile.
-- @param api optional adapter (defaults to the live game API)
-- @return table profile
function Character.Detect(api)
    api = api or Character.defaultApi
    local Util = ns.Util

    local localizedRace, raceFile, raceID = api.UnitRace()
    local localizedClass, classFile, classID = api.UnitClass()
    local faction = Util.SafeString(api.UnitFactionGroup())
    local level = Util.SafeNumber(api.UnitLevel()) or 1

    local raceKey = Character.ResolveRaceKey(raceFile, localizedRace)
    local race = raceKey and ns.Data.Races[raceKey] or nil
    local class = ns.Data.Classes[classFile]

    if faction ~= "Alliance" and faction ~= "Horde" then
        faction = "Neutral"
    end

    local isNewCombo = false
    if race and classFile then
        isNewCombo = Character.GetRaceClasses(race, faction)[classFile] == "new"
    end

    return {
        raceKey = raceKey,
        raceName = (race and race.name) or localizedRace or "Unknown",
        race = race,
        raceID = Util.SafeNumber(raceID),
        classFile = classFile,
        classID = Util.SafeNumber(classID),
        className = (class and class.name) or localizedClass or "Unknown",
        class = class,
        level = level,
        faction = faction,
        isNewCombo = isNewCombo,
    }
end

-- Mount speeds as a multiple of running speed, by riding skill needed.
Character.MOUNTS = {
    { skill = 150, speed = 2.0, source = "epic mount" },
    { skill = 75,  speed = 1.6, source = "mount" },
}

--- How fast you can get around out of combat, as a multiple of running
--- speed: your mount if you can ride, or your class's travel form or
--- aspect once you know it, whichever is faster.
-- @param profile { classFile, level }
-- @return { multiplier = n, source = "mount" / ability name / nil }
function Character.TravelSpeed(profile)
    local best = { multiplier = 1 }
    local riding = ns.GameApi.RidingSkill()
    for _, m in ipairs(Character.MOUNTS) do
        if riding >= m.skill then
            best = { multiplier = m.speed, source = m.source }
            break
        end
    end
    local class = profile and ns.Data.Classes[profile.classFile or ""]
    local t = class and class.travel
    if t and t.speed > best.multiplier and (profile.level or 0) >= t.level then
        local known = ns.GameApi.KnowsSpell(t.spell)
        if known ~= false then best = { multiplier = t.speed, source = t.name } end
    end
    return best
end
