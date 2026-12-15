local ADDON, GL = ...

-- Event = { id, owner, instance, resetAt, when, roster = { [playerKey] = {role, status} } }
-- status: "signed" (player asked), "accepted" / "standby" / "declined" (organizer decides)
-- Only the organizer's client is authoritative for status; signups come from the player.

local VALID_STATUS = { signed = true, accepted = true, standby = true, declined = true, withdrawn = true }
local VALID_ROLE = { TANK = true, HEALER = true, DPS = true }

local function sendEvent(ev)
    GL.Send(table.concat({ "E", ev.id, ev.instance, ev.resetAt, ev.when, ev.manual and "M" or "L", ev.startAt or "" }, "|"))
    for player, r in pairs(ev.roster) do
        GL.Send(table.concat({ "R", ev.id, player, r.role, r.status }, "|"))
    end
end

-- startAt: real epoch time the event starts. resetAt: the lockout reset it is tied to,
-- or nil for a manual event, which is dropped 6 hours after it starts.
function GL.CreateEvent(instance, resetAt, whenText, startAt)
    local id = string.format("%d%03d", time(), math.random(0, 999))
    local manual = (resetAt == nil)
    if manual then resetAt = (startAt or time()) + 6 * 3600 end
    local ev = {
        id = id,
        owner = GL.me,
        instance = GL.Clean(instance),
        resetAt = resetAt,
        manual = manual,
        startAt = startAt,
        when = GL.Clean(whenText),
        roster = {},
    }
    ev.roster[GL.me] = { role = GL.MyRole(), status = "accepted" }
    GL.events[id] = ev
    sendEvent(ev)
    GL.RequestRefresh()
    return ev
end

function GL.CancelEvent(ev)
    if ev.owner ~= GL.me then return end
    GL.events[ev.id] = nil
    GL.Send("X|" .. ev.id)
    GL.RequestRefresh()
end

-- The roster key that is us, whichever way it was spelled when somebody sent it ("Lola" / "Lola Moure").
function GL.MyRosterKey(ev)
    if ev.roster[GL.me] then return GL.me end
    for k in pairs(ev.roster) do
        if GL.IsMe(k) then return k end
    end
end

local function findKey(roster, name)
    if roster[name] then return name end
    for k in pairs(roster) do
        if GL.SameName(k, name) then return k end
    end
end

function GL.SignUp(ev, role)
    if not VALID_ROLE[role] then return end
    local key = GL.MyRosterKey(ev) or GL.me
    local cur = ev.roster[key]
    local status = (ev.owner == GL.me) and "accepted" or (cur and cur.status) or "signed"
    ev.roster[key] = { role = role, status = status }
    GL.Send(table.concat({ "R", ev.id, GL.me, role, status }, "|"))
    GL.RequestRefresh()
end

function GL.Withdraw(ev)
    ev.roster[GL.MyRosterKey(ev) or GL.me] = nil
    GL.Send(table.concat({ "R", ev.id, GL.me, "DPS", "withdrawn" }, "|"))
    GL.RequestRefresh()
end

-- Organizer only.
function GL.SetStatus(ev, player, status)
    if ev.owner ~= GL.me or not VALID_STATUS[status] then return end
    local cur = ev.roster[player]
    if not cur then return end
    cur.status = status
    GL.Send(table.concat({ "R", ev.id, player, cur.role, status }, "|"))
    GL.RequestRefresh()
end

-- Is this name us? The guild roster may spell our name differently from our own key
-- (e.g. "Quigeil Realm"), so also accept our plain name followed by a space or hyphen.
function GL.IsMe(key)
    if not key then return false end
    if key == GL.me then return true end
    local name = UnitName("player")
    if not name then return false end
    if key == name then return true end
    if key:sub(1, #name) == name then
        local nextChar = key:sub(#name + 1, #name + 1)
        return nextChar == "-" or nextChar == " "
    end
    return false
end

-- Invite one player to our group, with a friendly message if we're not allowed to.
function GL.InvitePlayer(key)
    if not key or GL.IsMe(key) then return end
    if IsInGroup() then
        local canInvite = UnitIsGroupLeader("player") or (IsInRaid() and UnitIsGroupAssistant("player"))
        if not canInvite then
            GL.Print("Only the group leader can invite players.")
            return
        end
    end
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    invite(key)
    GL.Print("Invited " .. GL.Short(key) .. ".")
end

function GL.InviteAccepted(ev)
    if ev.owner ~= GL.me then return end
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    local n = 0
    for player, r in pairs(ev.roster) do
        if r.status == "accepted" and player ~= GL.me then
            invite(player)
            n = n + 1
        end
    end
    GL.Print(("Invited %d accepted players."):format(n))
end

-- E|id|instance|resetAt|when   (sender is the organizer)
GL.handlers.E = function(sender, t)
    local id, resetAt = t[2], tonumber(t[4])
    if not id or not resetAt then return end
    local ev = GL.events[id]
    if ev and ev.owner ~= sender then return end -- only the organizer may edit
    local isNew = not ev
    if not ev then
        ev = { id = id, owner = sender, roster = {} }
        GL.events[id] = ev
    end
    ev.instance = t[3] or "?"
    ev.resetAt = resetAt
    ev.when = t[5] or ""
    ev.manual = (t[6] == "M")
    ev.startAt = tonumber(t[7])
    if isNew and sender ~= GL.me and GL.OnNewEvent then GL.OnNewEvent(ev) end
end

-- R|id|player|role|status
GL.handlers.R = function(sender, t)
    local ev = GL.events[t[2]]
    local player, role, status = t[3], t[4], t[5]
    if not ev or not player or not VALID_STATUS[status] then return end
    if not VALID_ROLE[role] then role = "DPS" end

    -- A player is named by his own client ("Lola") but arrives under the name the add-on channel
    -- gives ("Lola Moure"): recognise both as the same entry, and keep one entry per player.
    local key = findKey(ev.roster, player) or player
    local senderIsPlayer = GL.SameName(sender, player)
    if status == "withdrawn" then
        if senderIsPlayer or sender == ev.owner then ev.roster[key] = nil end
    elseif sender == ev.owner then
        ev.roster[key] = { role = role, status = status }
    elseif senderIsPlayer and status == "signed" then
        local k = findKey(ev.roster, sender) or findKey(ev.roster, player) or sender
        local cur = ev.roster[k]
        ev.roster[k] = { role = role, status = cur and cur.status or "signed" }
    end
end

-- X|id  (organizer cancels)
GL.handlers.X = function(sender, t)
    local ev = GL.events[t[2]]
    if ev and ev.owner == sender then GL.events[t[2]] = nil end
end

-- EQ: organizers re-broadcast the events they own (for people who just logged in).
GL.handlers.EQ = function()
    C_Timer.After(0.5 + math.random() * 3.5, function()
        for _, ev in pairs(GL.events) do
            if ev.owner == GL.me then sendEvent(ev) end
        end
    end)
end
