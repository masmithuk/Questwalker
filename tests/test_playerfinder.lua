-- "Players": who's around your level, to group up or ask for a layer swap.

local fixtures = require("fixtures")

local function fakeWho(players)
    local sent = {}
    _G.C_FriendList = {
        SendWho = function(q) sent[#sent + 1] = q end,
        SetWhoToUi = function() end,
        GetNumWhoResults = function() return #players end,
        GetWhoInfo = function(i) return players[i] end,
    }
    return sent
end

local function player(name, level, class)
    return { fullName = name, level = level, classStr = class or "Warrior", filename = "WARRIOR", area = "Durotar" }
end

return {
    { "the /who search: your zone, a few levels either side", function(T)
        local ns = T.fresh()
        T.eq(ns.PlayerFinder.Query("Elwynn Forest", 12), 'z-"Elwynn Forest" 8-16')
        T.eq(ns.PlayerFinder.Query("Durotar", 2), 'z-"Durotar" 1-6')
        T.eq(ns.PlayerFinder.Query(nil, 59), "55-60")
    end },

    { "busy, quiet or in between", function(T)
        local ns = T.fresh()
        T.eq(ns.PlayerFinder.Classify(20), "busy")
        T.eq(ns.PlayerFinder.Classify(1), "quiet")
        T.eq(ns.PlayerFinder.Classify(6), "normal")
    end },

    { "messages name the quest you're on", function(T)
        local ns = T.fresh()
        local m = ns.PlayerFinder.Messages({ title = "Talk to Gornek", lines = { "Accept: Cutting Teeth" } })
        T.eq(m.group, "Hi! I'm doing Cutting Teeth nearby. Want to group up?")
        T.contains(m.layer, "swap layers")
        T.eq(ns.PlayerFinder.Messages({ questTitle = "Vile Familiars" }).group,
            "Hi! I'm doing Vile Familiars nearby. Want to group up?")
    end },

    { "opening it searches, lists players and says how busy it is", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        mock.zone = "Durotar"
        fixtures.login(ns)
        local list = {}
        for i = 1, 16 do list[i] = player("Orc" .. i, 6 + i % 4) end
        list[#list + 1] = player("Player", 8) -- you: left out
        local sent = fakeWho(list)
        ns.PlayerFinder.Open()
        T.eq(sent[1], 'z-"Durotar" 4-12')
        ns:FireEvent("WHO_LIST_UPDATE")
        local shown = ns.PlayerFinder.Shown()
        T.contains(shown.status, "Busy: 16 players")
        T.eq(#shown.rows, 12, "the window shows the first 12")
        for _, name in ipairs(shown.rows) do T.truthy(name ~= "Player", "not you") end
        _G.C_FriendList = nil
    end },

    { "Whisper opens a ready message (you send it); Invite invites", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        local opened, invited
        _G.ChatFrame_OpenChat = function(text) opened = text end
        _G.C_PartyInfo = { InviteUnit = function(name) invited = name end }
        ns.PlayerFinder.Whisper("Thrall")
        T.contains(opened, "/w Thrall Hi! I'm doing")
        ns.PlayerFinder.SetMode("layer")
        ns.PlayerFinder.Whisper("Thrall")
        T.eq(opened, "/w Thrall " .. ns.L.FINDER_MSG_LAYER)
        ns.PlayerFinder.Invite("Thrall")
        T.eq(invited, "Thrall")
        ns.PlayerFinder.SetMode("group")
        _G.ChatFrame_OpenChat, _G.C_PartyInfo = nil, nil
    end },

    { "the guide window has a Players button; group quests point to it", function(T)
        local ns, mock = T.fresh()
        fixtures.durotar(mock)
        fixtures.login(ns)
        T.truthy(QuestwalkerGuideFrame.players, "button")
        local sent = fakeWho({})
        QuestwalkerGuideFrame.players:GetScript("OnClick")()
        T.eq(#sent, 1, "clicking searches")
        _G.C_FriendList = nil
    end },
}
