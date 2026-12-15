local ADDON, GL = ...
_G.GuildLockouts = GL

GL.PREFIX = "GLKS"
GL.VERSION = "0.4.5"
GL.handlers = {}
GL.members = {}
GL.events = {}
GL.loginTime = time()

function GL.Print(...)
    print("|cff33ff99GuildLockouts:|r", ...)
end

-- "Name" -> "Name-Realm"
function GL.Key(name)
    if not name then return nil end
    if not name:find("-", 1, true) then
        local realm = GetNormalizedRealmName and GetNormalizedRealmName()
        if (not realm or realm == "") and GetRealmName then
            realm = (GetRealmName() or ""):gsub("[%s%-]", "") -- "Some Realm" -> "SomeRealm"
        end
        if realm and realm ~= "" then name = name .. "-" .. realm end
    end
    -- Our own character can be spelled several ways ("Name", "Name-Realm", "Name Realm").
    -- Always use the one key, otherwise we show up twice.
    if GL.me and name ~= GL.me and GL.IsMe and GL.IsMe(name) then return GL.me end
    return name
end

-- Two-part character names ("Lola Moure") appear in the guild list and in add-on messages, while
-- the game gives our own client only the first part ("Lola"). Same character, different spelling:
-- equal names, or one is the first name of the other.
function GL.SameName(a, b)
    if not a or not b then return false end
    if a == b then return true end
    local x, y = (a:match("^[^-]+") or a):lower(), (b:match("^[^-]+") or b):lower()
    if x == y then return true end
    local s, l = x, y
    if #x > #y then s, l = y, x end
    return l:sub(1, #s + 1) == s .. " "
end

-- The add-on data of a player, whichever way his name is spelled.
function GL.FindMember(key)
    if not key then return nil end
    local m = GL.members[key]
    if m then return m end
    for k, v in pairs(GL.members) do
        if GL.SameName(k, key) then return v end
    end
end

function GL.Short(key)
    return key and (key:match("^[^-]+") or key) or "?"
end

-- Strip the protocol separator and control chars from user text.
function GL.Clean(s)
    s = tostring(s or "")
    s = s:gsub("|", "/")
    s = s:gsub("%c", " ")
    s = strtrim(s)
    return s:sub(1, 60)
end

local pending = {}
function GL.Debounce(key, delay, fn)
    if pending[key] then return end
    pending[key] = true
    C_Timer.After(delay, function()
        pending[key] = nil
        fn()
    end)
end

function GL.RequestRefresh() end -- replaced by UI.lua

function GL.PurgeExpired()
    local now = time()
    for _, m in pairs(GL.members) do
        local keep = {}
        for _, l in ipairs(m.lockouts or {}) do
            if l.resetAt > now then keep[#keep + 1] = l end
        end
        m.lockouts = keep
    end
    for id, ev in pairs(GL.events) do
        if ev.resetAt and ev.resetAt < now then GL.events[id] = nil end
    end
end

local f = CreateFrame("Frame")
GL.frame = f
f:RegisterEvent("ADDON_LOADED")

local onEvent = {}
local prevGroupSize -- assigned below; declared here so PLAYER_LOGIN can set it

function onEvent.ADDON_LOADED(name)
    if name ~= ADDON then return end
    GuildLockoutsDB = GuildLockoutsDB or {}
    local db = GuildLockoutsDB
    db.members = db.members or {}
    db.events = db.events or {}
    GL.db = db
    GL.members = db.members
    GL.events = db.events
    GL.PurgeExpired()
    f:UnregisterEvent("ADDON_LOADED")
    f:RegisterEvent("PLAYER_LOGIN")
end

function onEvent.PLAYER_LOGIN()
    GL.me = GL.Key(UnitName("player"))
    -- Drop copies of ourselves cached under another spelling by older versions.
    for key in pairs(GL.members) do
        if key ~= GL.me and GL.IsMe(key) then GL.members[key] = nil end
    end
    for _, ev in pairs(GL.events) do
        for key in pairs(ev.roster or {}) do
            if key ~= GL.me and GL.IsMe(key) then
                ev.roster[GL.me] = ev.roster[GL.me] or ev.roster[key]
                ev.roster[key] = nil
            end
        end
        if ev.owner ~= GL.me and GL.IsMe(ev.owner) then ev.owner = GL.me end
    end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(GL.PREFIX)
    elseif RegisterAddonMessagePrefix then
        RegisterAddonMessagePrefix(GL.PREFIX)
    end
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("UPDATE_INSTANCE_INFO")
    f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:RegisterEvent("GUILD_ROSTER_UPDATE")
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("QUEST_TURNED_IN")
    f:RegisterEvent("PLAYER_LEVEL_UP")
    f:RegisterEvent("INSPECT_READY")
    f:RegisterEvent("SKILL_LINES_CHANGED")
    prevGroupSize = GetNumGroupMembers and GetNumGroupMembers() or 0
    if RequestRaidInfo then RequestRaidInfo() end
    GL.RefreshSelf()
    -- What is already done at login is only noted, never announced (item and quest data load a bit late).
    GL.attuneQuietUntil = GetTime() + 20
    if GL.CheckAttuneAnnounce then GL.CheckAttuneAnnounce() end
    C_Timer.After(21, function() if GL.CheckAttuneAnnounce then GL.CheckAttuneAnnounce() end end)
    C_Timer.After(6, GL.Hello)
end

function onEvent.UPDATE_INSTANCE_INFO()
    GL.Debounce("self", 2, function()
        GL.RefreshSelf()
        GL.BroadcastSelf()
    end)
end

function onEvent.PLAYER_EQUIPMENT_CHANGED()
    GL.Debounce("self", 5, function()
        GL.RefreshSelf()
        GL.BroadcastSelf()
    end)
end

prevGroupSize = 0

function onEvent.GROUP_ROSTER_UPDATE()
    GL.Debounce("selfgroup", 5, function()
        GL.RefreshSelf()
    end)
    if GL.CheckMinGS then GL.Debounce("mings", 4, GL.CheckMinGS) end

    -- Just joined (or formed) a group: introduce ourselves and ask for everyone's data.
    -- Existing members don't re-send on every roster change; that would flood a raid.
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local joined = prevGroupSize <= 1 and n > 1
    prevGroupSize = n
    if joined then
        C_Timer.After(2, function()
            local ch = GL.GroupChannel()
            if ch then
                GL.RefreshSelf()
                GL.BroadcastSelf(ch)
                GL.Send("Q", ch)
            end
        end)
    end
    GL.RequestRefresh()
end

function onEvent.INSPECT_READY(guid)
    if GL.OnInspectReady then GL.OnInspectReady(guid) end
end

-- Attunement (amulet in bags / quest turned in) or level changed: re-check, tell the guild.
local function recheckSelf()
    GL.Debounce("attune", 5, function()
        local old = GL.members[GL.me]
        local oldAttune, oldLevel = old and old.attune, old and old.level
        local oldProfs = old and GL.ProfsString(old.profs)
        GL.RefreshSelf()
        local new = GL.members[GL.me]
        if new and (new.attune ~= oldAttune or new.level ~= oldLevel
            or GL.ProfsString(new.profs) ~= oldProfs) then
            GL.BroadcastSelf()
        end
        if GL.CheckAttuneAnnounce then GL.CheckAttuneAnnounce() end
    end)
end
-- Skill level-ups (and learning/dropping a profession). Ignore the echo of our own
-- expand/collapse of the skill headers while reading them.
function onEvent.SKILL_LINES_CHANGED()
    if GetTime() - (GL.profsReadAt or 0) < 3 then return end
    recheckSelf()
end
onEvent.BAG_UPDATE_DELAYED = recheckSelf
onEvent.QUEST_TURNED_IN = recheckSelf
onEvent.PLAYER_LEVEL_UP = recheckSelf

function onEvent.GUILD_ROSTER_UPDATE()
    GL.RequestRefresh()
end

function GL.RequestGuildRoster()
    if not IsInGuild() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

function onEvent.CHAT_MSG_ADDON(prefix, text, channel, sender)
    GL.OnAddonMsg(prefix, text, channel, sender)
end

f:SetScript("OnEvent", function(_, event, ...)
    local fn = onEvent[event]
    if fn then fn(...) end
end)

function GL.Hello()
    GL.RefreshSelf()
    GL.BroadcastSelf()
    GL.Send("Q")  -- everyone: send me your snapshot
    GL.Send("EQ") -- organizers: send me your events
    local ch = GL.GroupChannel()
    if ch then GL.Send("Q", ch) end -- same question to the party/raid
end
