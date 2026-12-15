local ADDON, GL = ...

-- Personal player book: ratings and auto-invite / auto-decline lists.
-- Stored only on this computer (never shared). Recent allies are noted automatically
-- when you group with someone.
--   db.players[key] = { key, class, level, where, at, rating = 0..3, list = nil|"invite"|"decline" }

local RECENT_DAYS, RECENT_MAX = 7, 150

function GL.PlayerDB()
    GL.db.players = GL.db.players or {}
    return GL.db.players
end

-- Exact key first, then ignoring upper/lower case (names typed by hand).
function GL.PlayerGet(key)
    local db = GL.db and GL.db.players
    if not db or not key then return nil end
    if db[key] then return db[key] end
    local lower = key:lower()
    for k, p in pairs(db) do
        if k:lower() == lower then return p end
    end
    -- The group knows "Lola", the guild and chat "Lola Moure": same player.
    local short = GL.Short(key):lower()
    for k, p in pairs(db) do
        local other = GL.Short(k):lower()
        if other ~= short then
            local a, b = (#other < #short) and other or short, (#other < #short) and short or other
            if b:sub(1, #a + 1) == a .. " " then return p end
        end
    end
end

-- Class of any player by name, from everything we know: add-on data, the player book, a whisper,
-- the guild roster, the current group. Remembered for a minute (the roster scan is not free).
local classCache = {}
function GL.ClassOf(name)
    if not name or name == "" or not GL.db then return nil end
    local short = GL.Short(name):lower()
    local c = classCache[short]
    if c and GetTime() - c.at < 60 then return c.class end
    local key = GL.Key(name)
    local class
    local m = GL.members[key]
    if m and m.class then class = m.class end
    if not class then
        local p = GL.PlayerGet(key)
        class = p and p.class
    end
    if not class then
        local w = GL.db.whispers and GL.db.whispers[key]
        class = w and w.class
    end
    if not class and IsInGuild() then
        for i = 1, (GetNumGuildMembers() or 0) do
            local gname, _, _, _, _, _, _, _, _, _, file = GetGuildRosterInfo(i)
            if gname and GL.Short(gname):lower() == short then class = file break end
        end
    end
    if not class then
        for _, g in ipairs(GL.GetGroupInfo()) do
            if GL.Short(g.key):lower() == short then class = g.class break end
        end
    end
    if class then classCache[short] = { class = class, at = GetTime() } end -- not "unknown": the roster may still be loading
    return class
end

-- Class and role of a listed player: from the add-on, the last group, a whisper or the guild roster.
function GL.PlayerInfo(p)
    local m = GL.members[p.key]
    local class = (m and m.class) or p.class
    local role = (m and m.role) or p.role
    if not class then
        local w = GL.db.whispers and GL.db.whispers[p.key]
        class = w and w.class
        if not class and IsInGuild() then
            local short = GL.Short(p.key):lower()
            for i = 1, (GetNumGuildMembers() or 0) do
                local name, _, _, _, _, _, _, _, _, _, file = GetGuildRosterInfo(i)
                if name and GL.Short(name):lower() == short then class = file break end
            end
        end
    end
    if class and class ~= p.class then p.class = class end
    return class, role
end

local function prune()
    local db = GL.PlayerDB()
    local now, recent = time(), {}
    for key, p in pairs(db) do
        if (p.rating or 0) == 0 and not p.list and not p.note and not (p.tags and next(p.tags)) then
            if p.at and now - p.at > RECENT_DAYS * 86400 then db[key] = nil
            else recent[#recent + 1] = key end
        end
    end
    if #recent > RECENT_MAX then
        table.sort(recent, function(a, b) return (db[a].at or 0) > (db[b].at or 0) end)
        for i = RECENT_MAX + 1, #recent do db[recent[i]] = nil end
    end
end

-- Note everyone in the current group as a recent ally.
function GL.RecordAllies()
    if not GL.db or not GL.me or not IsInGroup() then return end
    local db = GL.PlayerDB()
    local now = time()
    local where = GetInstanceInfo and select(1, GetInstanceInfo())
    local _, itype = IsInInstance()
    if not where or itype == "none" then
        where = (GetRealZoneText and GetRealZoneText()) or GetZoneText() or "?"
    end
    for _, unit in ipairs(GL.GroupUnits()) do
        if not UnitIsUnit(unit, "player") and UnitIsPlayer(unit) then
            local key = GL.UnitKey(unit)
            if key then
                local p = db[key] or { key = key }
                db[key] = p
                local _, class = UnitClass(unit)
                p.class = class or p.class
                p.level = UnitLevel(unit) or p.level
                local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
                p.role = ({ TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS" })[assigned or ""] or p.role
                p.at, p.where = now, where
            end
        end
    end
    prune()
    GL.RequestRefresh()
end

-- Tags you can put on a player (private, like the rest of the player book).
GL.PLAYER_TAGS = { "Good tank", "Good healer", "Good damage", "Reliable", "Late", "No-show", "Ninja looter", "Rude" }
GL.PLAYER_TAGS_BAD = { ["Late"] = true, ["No-show"] = true, ["Ninja looter"] = true, ["Rude"] = true }

-- "Good tank, Late" in green / red, in the preset order.
function GL.PlayerTagText(p)
    local parts = {}
    for _, tag in ipairs(GL.PLAYER_TAGS) do
        if p.tags and p.tags[tag] then
            parts[#parts + 1] = (GL.PLAYER_TAGS_BAD[tag] and "|cffff6060" or "|cff40ff40") .. tag .. "|r"
        end
    end
    return table.concat(parts, ", ")
end

-- Click a star: that many stars. Click the star you already have: back to none.
function GL.PlayerSetRating(key, n)
    local p = GL.PlayerGet(key)
    if not p then return end
    p.rating = ((p.rating or 0) == n) and 0 or n
    GL.RequestRefresh()
end

function GL.PlayerCycleRating(key)
    local p = GL.PlayerGet(key)
    if p then p.rating = ((p.rating or 0) + 1) % 4 end
    GL.RequestRefresh()
end

local NEXT_LIST = { [false] = "invite", invite = "decline", decline = false }
function GL.PlayerCycleList(key)
    local p = GL.PlayerGet(key)
    if not p then return end
    local nxt = NEXT_LIST[p.list or false]
    p.list = nxt or nil
    GL.RequestRefresh()
end

-- Add by name (not necessarily someone you grouped with).
function GL.PlayerAdd(name, list)
    name = strtrim(name or "")
    if name == "" then
        GL.Print("Type a player name first.")
        return false
    end
    local key = GL.Key(name) -- keeps the spelling you typed (names can have two parts)
    local db = GL.PlayerDB()
    local p = GL.PlayerGet(key) or { key = key }
    key = p.key
    db[key] = p
    p.list = list
    GL.Print(("%s added to the %s list."):format(GL.Short(key), list == "invite" and "auto-invite" or "auto-decline"))
    GL.RequestRefresh()
    return true
end

function GL.PlayerRemove(key)
    GL.PlayerDB()[key] = nil
    GL.RequestRefresh()
end

-- Group changes: remember who we played with.
local f = CreateFrame("Frame")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("PARTY_INVITE_REQUEST")
f:SetScript("OnEvent", function(_, event, inviter)
    if not GL.db or not GL.me then return end
    if event == "PARTY_INVITE_REQUEST" then
        -- Auto-decline invites from people on the decline list (only while Raid manager is ON).
        local p = inviter and GL.PlayerGet(GL.Key(inviter))
        if p and p.list == "decline" and GL.RaidDB().on then
            if DeclineGroup then DeclineGroup() end
            if StaticPopup_Hide then StaticPopup_Hide("PARTY_INVITE") end
            GL.Print("Declined a group invite from " .. GL.Short(inviter) .. " (auto-decline list).")
        end
        return
    end
    GL.Debounce("allies", 3, GL.RecordAllies)
end)

---------------------------------------------------------------------------
-- Export / import / share of the auto-invite and auto-decline lists
-- (only the lists; ratings stay private). Text format:
--   GLP1:I:Name-Realm,D:Other-Realm,...
---------------------------------------------------------------------------

local PREFIX_TAG = "GLP1:"
local MAX_ENTRIES = 500

local function listEntries()
    local out = {}
    for key, p in pairs(GL.PlayerDB()) do
        if p.list == "invite" then out[#out + 1] = "I:" .. key
        elseif p.list == "decline" then out[#out + 1] = "D:" .. key end
    end
    table.sort(out)
    return out
end

function GL.PlayerExport()
    local e = listEntries()
    local nI, nD = 0, 0
    for _, v in ipairs(e) do
        if v:sub(1, 1) == "I" then nI = nI + 1 else nD = nD + 1 end
    end
    return PREFIX_TAG .. table.concat(e, ","), nI, nD
end

-- text -> list of { type = "I"|"D", key } or nil, error
local function parse(text)
    text = (text or ""):gsub("%s", "")
    if text:sub(1, #PREFIX_TAG) ~= PREFIX_TAG then
        return nil, "That is not a Guild Lockouts list (it should start with GLP1:)."
    end
    local out = {}
    for item in text:sub(#PREFIX_TAG + 1):gmatch("[^,]+") do
        local kind, key = item:match("^([ID]):(.+)$")
        if kind and #key <= 40 and not key:find("[%c|:]") then
            out[#out + 1] = { type = kind, key = key }
            if #out >= MAX_ENTRIES then break end
        end
    end
    if #out == 0 then return nil, "The list is empty." end
    return out
end

-- Adds entries that have no list yet; yours are never overwritten.
local function merge(entries)
    local db = GL.PlayerDB()
    local added, same, conflict = 0, 0, 0
    for _, e in ipairs(entries) do
        local list = e.type == "I" and "invite" or "decline"
        local p = db[e.key]
        if not p then
            db[e.key] = { key = e.key, list = list }
            added = added + 1
        elseif not p.list then
            p.list = list
            added = added + 1
        elseif p.list == list then
            same = same + 1
        else
            conflict = conflict + 1
        end
    end
    GL.RequestRefresh()
    return added, same, conflict
end

function GL.PlayerImport(text)
    local entries, err = parse(text)
    if not entries then
        GL.Print(err)
        return false
    end
    local added, same, conflict = merge(entries)
    GL.Print(("List imported: %d added, %d already there, %d kept as you had them (different list)."):format(added, same, conflict))
    return true
end

-- Send the lists to guildmates / the group who run the add-on; they must confirm.
function GL.PlayerShare(channel)
    if channel == "GUILD" and not IsInGuild() then
        GL.Print("You are not in a guild.")
        return
    end
    if not channel then
        GL.Print("You are not in a group.")
        return
    end
    local e = listEntries()
    if #e == 0 then
        GL.Print("Your lists are empty, nothing to send.")
        return
    end
    local chunks, cur = {}, ""
    for _, v in ipairs(e) do
        if #cur > 0 and #cur + #v + 1 > 170 then
            chunks[#chunks + 1] = cur
            cur = ""
        end
        cur = (cur == "") and v or (cur .. "," .. v)
    end
    if cur ~= "" then chunks[#chunks + 1] = cur end
    local id = tostring(math.random(100000, 999999))
    for i, c in ipairs(chunks) do
        GL.Send(("PL|%s|%d|%d|%s"):format(id, i, #chunks, c), channel)
    end
    GL.Print(("Sent %d players to %s. They have to accept it first."):format(#e,
        channel == "GUILD" and "the guild" or "your group"))
end

local incoming = {} -- [sender .. id] = { total, got, parts, at }

StaticPopupDialogs["GUILDLOCKOUTS_LISTSHARE"] = {
    text = "%s",
    button1 = ACCEPT or "Accept",
    button2 = DECLINE or "Decline",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function()
        local pend = GL.pendingShare
        GL.pendingShare = nil
        if pend then
            local added, same, conflict = merge(pend.entries)
            GL.Print(("List from %s: %d added, %d already there, %d kept as you had them."):format(
                GL.Short(pend.sender), added, same, conflict))
        end
    end,
    OnCancel = function() GL.pendingShare = nil end,
}

-- PL|id|seq|total|entries
GL.handlers.PL = function(sender, t, channel)
    local id, seq, total, payload = t[2], tonumber(t[3]), tonumber(t[4]), t[5]
    if not id or not seq or not total or not payload or total < 1 or total > 60 or seq < 1 or seq > total then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" and channel ~= "WHISPER" then return end
    local slot = incoming[sender .. id]
    if not slot then
        slot = { total = total, got = 0, parts = {} }
        incoming[sender .. id] = slot
    end
    if not slot.parts[seq] then
        slot.parts[seq] = payload
        slot.got = slot.got + 1
    end
    if slot.got < slot.total then return end
    incoming[sender .. id] = nil
    if GL.pendingShare then return end -- one question at a time
    local entries = parse(PREFIX_TAG .. table.concat(slot.parts, ","))
    if not entries then return end
    local nI, nD = 0, 0
    for _, e in ipairs(entries) do
        if e.type == "I" then nI = nI + 1 else nD = nD + 1 end
    end
    GL.pendingShare = { sender = sender, entries = entries }
    StaticPopup_Show("GUILDLOCKOUTS_LISTSHARE", ("%s wants to share their auto-invite / auto-decline list with you: %d auto-invite, %d auto-decline.\n\nAdd these players to your lists? (Entries you already have are kept.)"):format(GL.Short(sender), nI, nD))
end
