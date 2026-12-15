local ADDON, GL = ...

-- Raid manager: plan raid groups, loot rules, auto-reply to whispers, templates.
-- Everything here is local to this player; only the sub-group moves and the loot
-- announcement are visible to others.

GL.RAID_SIZES = { "Auto", 10, 20, 25, 40 }

local DEFAULTS = {
    on = false,
    msos = true, sr = false, hr = false, lc = false,
    size = "Auto",
    tanks5 = 0.5, heal5 = 1, -- wanted tanks / healers per 5 players, set by the user
    minGS = 0,               -- players below this gear score get flagged (0 = off)
    reply = "Need %wanted%. Loot: %loot_rules%",
    closedReply = "Sorry, %class% spots are filled right now.",
    declineReply = "Sorry, no spot for you this time. Thanks for asking!",
}

GL.RAID_CLASSES = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }
GL.RAID_ROLES = { "TANK", "HEALER", "DPS" }
local ROLE_NAME = { TANK = "Tank", HEALER = "Healer", DPS = "DPS" }

function GL.ClassName(file)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file]) or (file:sub(1, 1) .. file:sub(2):lower())
end

function GL.RaidDB()
    local db = GL.db
    db.raid = db.raid or {}
    local r = db.raid
    for k, v in pairs(DEFAULTS) do
        if r[k] == nil then r[k] = v end
    end
    r.plan = r.plan or {}        -- [slot 1..40] = player key
    r.templates = r.templates or {}
    r.closed = r.closed or {}           -- [CLASS] = true: spots for that class are filled
    r.closedRoles = r.closedRoles or {} -- [TANK|HEALER|DPS] = true
    return r
end

---------------------------------------------------------------------------
-- Who is in the group right now
---------------------------------------------------------------------------

function GL.RaidMembers()
    local out, byKey = {}, {}
    local inRaid = IsInRaid()
    for _, g in ipairs(GL.GetGroupInfo()) do
        local idx = inRaid and tonumber((g.unit or ""):match("^raid(%d+)$")) or nil
        local sub = 1
        if idx and GetRaidRosterInfo then
            local _, _, s = GetRaidRosterInfo(idx)
            sub = s or 1
        end
        local m = { key = g.key, unit = g.unit, index = idx, subgroup = sub,
            class = g.class, role = g.role or "DPS", online = g.online, ilvl = g.ilvl, gs = g.gs, gsApprox = g.gsApprox }
        out[#out + 1] = m
        byKey[m.key] = m
    end
    return out, byKey
end

function GL.RaidCanManage()
    return IsInRaid() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) and true or false
end

---------------------------------------------------------------------------
-- Layout plan: [slot] = key, slot = (group - 1) * 5 + position
---------------------------------------------------------------------------

function GL.RaidSyncPlan()
    local r = GL.RaidDB()
    local ms, by = GL.RaidMembers()
    local plan, placed = r.plan, {}
    for slot, key in pairs(plan) do
        if placed[key] or slot < 1 or slot > 40 then
            plan[slot] = nil
        elseif by[key] or r.fromTemplate then
            placed[key] = slot
        else
            plan[slot] = nil
        end
    end
    for _, m in ipairs(ms) do
        if not placed[m.key] then
            local slot
            local base = (m.subgroup - 1) * 5
            for i = 1, 5 do
                if not plan[base + i] then slot = base + i break end
            end
            if not slot then
                for i = 1, 40 do
                    if not plan[i] then slot = i break end
                end
            end
            if slot then plan[slot] = m.key; placed[m.key] = slot end
        end
    end
    return ms, by
end

-- Take over the groups as they are in the game right now.
function GL.RaidResetPlan()
    local r = GL.RaidDB()
    wipe(r.plan)
    r.fromTemplate = false
    GL.RaidSyncPlan()
    GL.RequestRefresh()
end

function GL.RaidSwap(a, b)
    local plan = GL.RaidDB().plan
    plan[a], plan[b] = plan[b], plan[a]
end

local function targetSize(r, n)
    if type(r.size) == "number" then return r.size end
    for _, s in ipairs({ 10, 20, 25, 40 }) do
        if n <= s then return s end
    end
    return 40
end

-- Tanks and healers we'd like for a raid of this size (user-set ratios per 5 players).
function GL.RaidTargets(size)
    local r = GL.RaidDB()
    local groups = size / 5
    local tanks = math.floor(groups * r.tanks5 + 0.5)
    if r.tanks5 > 0 then tanks = math.max(1, tanks) end
    return tanks, math.floor(groups * r.heal5 + 0.5)
end

function GL.RaidTargetSize(n)
    return targetSize(GL.RaidDB(), n)
end

-- Tanks together in group 1, healers spread over all groups, damage fills the rest.
function GL.RaidAutoFill()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    if #ms == 0 then return end
    local tanks, healers, dps = {}, {}, {}
    for _, m in ipairs(ms) do
        if m.role == "TANK" then tanks[#tanks + 1] = m.key
        elseif m.role == "HEALER" then healers[#healers + 1] = m.key
        else dps[#dps + 1] = m.key end
    end
    local groups = math.max(math.ceil(#ms / 5), math.floor(targetSize(r, #ms) / 5))
    groups = math.min(groups, 8)
    local g = {}
    for i = 1, 8 do g[i] = {} end
    local function put(key, from)
        for step = 0, 7 do
            local i = (from - 1 + step) % groups + 1
            if #g[i] < 5 then g[i][#g[i] + 1] = key return i end
        end
        for i = groups + 1, 8 do
            if #g[i] < 5 then g[i][#g[i] + 1] = key return i end
        end
    end
    for _, k in ipairs(tanks) do put(k, 1) end
    local nextG = 1
    for _, k in ipairs(healers) do
        put(k, nextG)
        nextG = nextG % groups + 1
    end
    for _, k in ipairs(dps) do put(k, 1) end

    wipe(r.plan)
    r.fromTemplate = false
    for i = 1, 8 do
        for pos, key in ipairs(g[i]) do r.plan[(i - 1) * 5 + pos] = key end
    end
    GL.Print(("Auto-filled %d players: tanks %d, healers %d, damage %d."):format(#ms, #tanks, #healers, #dps))
    GL.RequestRefresh()
end

---------------------------------------------------------------------------
-- Apply the plan: move players between sub-groups, one step at a time
---------------------------------------------------------------------------

local applying = false

function GL.RaidMismatches()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    local want = {}
    for slot, key in pairs(r.plan) do want[key] = math.ceil(slot / 5) end
    local n = 0
    for _, m in ipairs(ms) do
        if want[m.key] and want[m.key] ~= m.subgroup then n = n + 1 end
    end
    return n
end

function GL.RaidApply()
    if not IsInRaid() then
        GL.Print("You are not in a raid. Convert the party to a raid first.")
        return
    end
    if not GL.RaidCanManage() then
        GL.Print("Only the raid leader or an assistant can move players between groups.")
        return
    end
    if applying then return end
    applying = true
    local steps, lastSig, stall = 0, nil, 0
    local r = GL.RaidDB()

    local function finish(msg)
        applying = false
        r.fromTemplate = false
        GL.RaidSyncPlan()
        GL.RequestRefresh()
        GL.Print(msg)
    end

    local function step()
        if not IsInRaid() then return finish("Groups not applied: you left the raid.") end
        steps = steps + 1
        local ms = GL.RaidMembers()
        local want = {}
        for slot, key in pairs(r.plan) do want[key] = math.ceil(slot / 5) end
        local count, sigParts = {}, {}
        for _, m in ipairs(ms) do
            count[m.subgroup] = (count[m.subgroup] or 0) + 1
            sigParts[#sigParts + 1] = m.key .. m.subgroup
        end
        local sig = table.concat(sigParts, ",")
        if sig == lastSig then stall = stall + 1 else stall = 0 end
        lastSig = sig
        if stall >= 3 then return finish("Stopped: the game did not move players. Check you are leader or assist.") end

        local bad
        for _, m in ipairs(ms) do
            if want[m.key] and want[m.key] ~= m.subgroup then bad = m break end
        end
        if not bad then return finish("Raid groups applied.") end
        if steps > 80 then return finish("Stopped after too many steps. Press Apply again to continue.") end

        local w = want[bad.key]
        if (count[w] or 0) < 5 then
            SetRaidSubgroup(bad.index, w)
        else
            local cand
            for _, o in ipairs(ms) do
                if o.subgroup == w and want[o.key] ~= w then
                    if want[o.key] == bad.subgroup then cand = o break end
                    cand = cand or o
                end
            end
            if not cand then return finish("Group " .. w .. " is full of players meant to stay there.") end
            SwapRaidSubgroup(bad.index, cand.index)
        end
        C_Timer.After(0.5, step)
    end
    step()
end

---------------------------------------------------------------------------
-- Loot rules
---------------------------------------------------------------------------

function GL.RaidLootText()
    local r = GL.RaidDB()
    local parts = {}
    if r.msos then parts[#parts + 1] = "MS>OS" end
    if r.sr then parts[#parts + 1] = "Soft reserve" end
    if r.hr then parts[#parts + 1] = "Hard reserve" end
    if r.lc then parts[#parts + 1] = "Loot council" end
    if #parts == 0 then return "ask the raid leader" end
    return table.concat(parts, ", ")
end

function GL.RaidSendLoot()
    local ch = GL.GroupChannel()
    if not ch then
        GL.Print("You are not in a group.")
        return
    end
    SendChatMessage("Loot rules: " .. GL.RaidLootText(), ch)

    if UnitIsGroupLeader("player") then
        local r = GL.RaidDB()
        local method = (r.sr or r.hr or r.lc) and "master" or "group"
        local set = (C_PartyInfo and C_PartyInfo.SetLootMethod) or SetLootMethod
        if set then
            local ok = pcall(set, method, UnitName("player"))
            if ok then
                GL.Print(("Loot method set to %s."):format(method == "master" and "master looter (you)" or "group loot"))
            end
        end
    end
end

---------------------------------------------------------------------------
-- Who we still need, and the auto-reply
---------------------------------------------------------------------------

function GL.RaidWanted()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    local size = targetSize(r, #ms)
    local tanks, healers = 0, 0
    for _, m in ipairs(ms) do
        if m.role == "TANK" then tanks = tanks + 1 elseif m.role == "HEALER" then healers = healers + 1 end
    end
    local wantT, wantH = GL.RaidTargets(size)
    local total = size - #ms
    if total <= 0 then return "nobody, the raid is full" end
    local parts = {}
    local needT, needH = math.max(0, wantT - tanks), math.max(0, wantH - healers)
    if needT > 0 then parts[#parts + 1] = needT .. " tank" .. (needT > 1 and "s" or "") end
    if needH > 0 then parts[#parts + 1] = needH .. " healer" .. (needH > 1 and "s" or "") end
    local needD = total - needT - needH
    if needD > 0 then parts[#parts + 1] = needD .. " dps" end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Minimum gear score: nobody is declined for it; players already in the group are
-- flagged once their gear score is known (add-on data, tooltip, or inspect).
---------------------------------------------------------------------------

function GL.GSBelowMin(gs)
    local min = GL.db and GL.db.raid and GL.db.raid.minGS or 0
    return min > 0 and gs ~= nil and gs > 0 and gs < min
end

local gsWarned = {}

function GL.CheckMinGS()
    if not GL.db or not IsInGroup() then return end
    local min = GL.RaidDB().minGS or 0
    if min <= 0 then return end
    for _, g in ipairs(GL.GetGroupInfo()) do
        local id = g.key .. ":" .. min
        if g.gs and g.gs < min and not GL.IsMe(g.key) and not gsWarned[id] then
            gsWarned[id] = true
            GL.Print(("|cffff6060%s|r has GS %d, below your minimum of %d%s. The Group tab has a Remove button."):format(
                GL.Short(g.key), g.gs, min, g.gsApprox and " (estimated by inspecting)" or ""))
            pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
        end
    end
end

-- Remove a flagged player from the group (asks first).
StaticPopupDialogs["GUILDLOCKOUTS_REMOVE"] = {
    text = "%s",
    button1 = YES or "Yes",
    button2 = NO or "No",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function(_, name)
        local kick = (C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit
        if name and kick then
            kick(name)
            GL.Print("Removed " .. name .. " from the group.")
        end
    end,
}

function GL.RemoveFromGroup(e)
    if not IsInGroup() then return end
    local canKick = UnitIsGroupLeader("player") or (IsInRaid() and UnitIsGroupAssistant("player"))
    if not canKick then
        GL.Print("Only the group leader (or a raid assistant) can remove players.")
        return
    end
    local name = e.unit and UnitName(e.unit)
    if not name then return end
    local why = (e.gs and GL.GSBelowMin(e.gs))
        and (" Their GS is %d, your minimum is %d."):format(e.gs, GL.RaidDB().minGS) or ""
    StaticPopup_Show("GUILDLOCKOUTS_REMOVE", ("Remove %s from the group?%s"):format(name, why), nil, name)
end

-- "Hunter, Mage, Tank" of everything switched off.
function GL.RaidClosedText()
    local r = GL.RaidDB()
    local parts = {}
    for _, c in ipairs(GL.RAID_CLASSES) do
        if r.closed[c] then parts[#parts + 1] = GL.ClassName(c) end
    end
    for _, role in ipairs(GL.RAID_ROLES) do
        if r.closedRoles[role] then parts[#parts + 1] = ROLE_NAME[role] end
    end
    return #parts > 0 and table.concat(parts, ", ") or "none"
end

local function fillVars(text, extra)
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    local vars = {
        wanted = GL.RaidWanted(),
        loot_rules = GL.RaidLootText(),
        size = tostring(targetSize(r, #ms)),
        current = tostring(#ms),
        closed = GL.RaidClosedText(),
    }
    for k, v in pairs(extra or {}) do vars[k] = v end
    return (text:gsub("%%(%w+)%%", function(k) return vars[k] end))
end

function GL.RaidReplyText()
    return fillVars(GL.RaidDB().reply)
end

local KEYWORDS = { "inv", "invite", "raid", "spot", "slot", "lfm", "room", "sr" }

-- Words that tell us which class or role the person is asking for.
local CLASS_WORDS = {
    druid = "DRUID", hunter = "HUNTER", hunt = "HUNTER", mage = "MAGE", paladin = "PALADIN", pally = "PALADIN",
    pala = "PALADIN", priest = "PRIEST", rogue = "ROGUE", shaman = "SHAMAN", sham = "SHAMAN",
    warlock = "WARLOCK", lock = "WARLOCK", warrior = "WARRIOR", warr = "WARRIOR",
}
local ROLE_WORDS = { tank = "TANK", healer = "HEALER", heal = "HEALER", healing = "HEALER", dps = "DPS" }

local function words(text)
    local t = {}
    for w in (" " .. text:lower():gsub("[^%a%d ]", " ") .. " "):gmatch("%S+") do t[#t + 1] = w end
    return t
end

-- Class of whoever whispered: from the game (GUID), else the add-on's data, else the guild roster.
local function senderClass(sender, guid)
    if guid and guid ~= "" and GetPlayerInfoByGUID then
        local _, file = GetPlayerInfoByGUID(guid)
        if file then return file end
    end
    local m = GL.members[GL.Key(sender)]
    if m and m.class then return m.class end
    local short = GL.Short(sender)
    for i = 1, (GetNumGuildMembers() or 0) do
        local name, _, _, _, _, _, _, _, _, _, file = GetGuildRosterInfo(i)
        if name and GL.Short(name) == short then return file end
    end
end

local function requestedRole(text, sender)
    for _, w in ipairs(words(text)) do
        if ROLE_WORDS[w] then return ROLE_WORDS[w] end
    end
    local m = GL.members[GL.Key(sender)]
    return m and m.role or nil
end

local function requestedClassWord(text)
    for _, w in ipairs(words(text)) do
        if CLASS_WORDS[w] then return CLASS_WORDS[w] end
    end
end
local replied = {}

local function looksLikeRequest(text)
    text = " " .. text:lower():gsub("[^%a%d ]", " ") .. " "
    for _, k in ipairs(KEYWORDS) do
        if text:find(" " .. k .. " ", 1, true) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Whisper inbox: who asked for a spot, with Invite / Decline
---------------------------------------------------------------------------

local WHISPER_TTL = 12 * 3600
local WHISPER_MAX = 60

local function cleanText(text)
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", "")
    text = text:gsub("|r", "")
    text = text:gsub("|", "/")
    return strtrim(text):sub(1, 200)
end

local function pruneWhispers()
    local list = GL.db.whispers
    local now, n, oldest = time(), 0, nil
    for key, w in pairs(list) do
        if now - (w.at or 0) > WHISPER_TTL then list[key] = nil
        else n = n + 1 end
    end
    while n > WHISPER_MAX do
        oldest = nil
        for key, w in pairs(list) do
            if not oldest or w.at < list[oldest].at then oldest = key end
        end
        list[oldest] = nil
        n = n - 1
    end
end

function GL.RecordWhisper(sender, text, guid, isRequest)
    local db = GL.db
    db.whispers = db.whispers or {}
    local key = GL.Key(sender)
    local w = db.whispers[key]
    if not w then
        w = { key = key, n = 0 }
        db.whispers[key] = w
    end
    w.sender = sender
    w.class = senderClass(sender, guid) or requestedClassWord(text) or w.class
    w.text = cleanText(text)
    w.at = time()
    w.n = (w.n or 0) + 1
    -- Keep the whole conversation, shown nested under the player.
    w.msgs = w.msgs or {}
    w.msgs[#w.msgs + 1] = { at = w.at, text = w.text }
    while #w.msgs > 20 do table.remove(w.msgs, 1) end
    if isRequest then
        w.request = true
        w.status = nil -- asking again: needs a decision again
    end
    pruneWhispers()
    if GL.UpdateBadges then GL.UpdateBadges() end
    GL.RequestRefresh()
    return w
end

function GL.WhisperList()
    local out = {}
    if not GL.db.whispers then return out end
    pruneWhispers()
    for _, w in pairs(GL.db.whispers) do out[#out + 1] = w end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

function GL.PendingWhispers()
    local n = 0
    for _, w in pairs(GL.db and GL.db.whispers or {}) do
        if w.request and not w.status and time() - (w.at or 0) <= WHISPER_TTL then n = n + 1 end
    end
    return n
end

function GL.WhisperInvite(w, auto)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if IsInGroup() and not UnitIsGroupLeader("player") and not (IsInRaid() and UnitIsGroupAssistant("player")) then
        GL.Print("Only the group leader (or a raid assistant) can invite players.")
        return
    end
    -- A full party has to become a raid before the 6th player can join.
    if IsInGroup() and not IsInRaid() and (GetNumGroupMembers() or 0) >= 5 and UnitIsGroupLeader("player") then
        local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid
        if convert then
            convert()
            GL.Print("Party converted to a raid.")
            C_Timer.After(1.2, function() invite(w.sender) end)
            w.status, w.auto = "invited", auto
            GL.RequestRefresh()
            return
        end
    end
    invite(w.sender)
    w.status, w.auto = "invited", auto
    GL.Print((auto and "Auto-invited " or "Invited ") .. GL.Short(w.sender) .. ".")
    GL.UpdateBadges()
    GL.RequestRefresh()
end

function GL.WhisperDecline(w, auto)
    local reply = GL.RaidDB().declineReply
    if reply and strtrim(reply) ~= "" then
        SendChatMessage(reply:sub(1, 250), "WHISPER", nil, w.sender)
    end
    w.status, w.auto = "declined", auto
    GL.UpdateBadges()
    GL.RequestRefresh()
end

function GL.WhisperRemove(w)
    GL.db.whispers[w.key] = nil
    GL.UpdateBadges()
    GL.RequestRefresh()
end

-- Where is the whisperer? Uses the game's /who search (results stay out of the Who window).
local whoPending

function GL.WhisperLocate(w)
    if whoPending and GetTime() - whoPending.at < 8 then
        GL.Print("Still looking up a player, one moment.")
        return
    end
    local send = (C_FriendList and C_FriendList.SendWho) or SendWho
    if not send then
        GL.Print("This client cannot look up players.")
        return
    end
    local name = GL.Short(w.sender)
    whoPending = { key = w.key, name = name:lower(), at = GetTime() }
    w.locating, w.locFail = true, nil
    local setUi = (C_FriendList and C_FriendList.SetWhoToUi) or SetWhoToUi
    if setUi then pcall(setUi, false) end
    pcall(send, 'n-"' .. name .. '"')
    C_Timer.After(8, function()
        if whoPending and whoPending.key == w.key then
            whoPending = nil
            w.locating, w.locFail = false, true
            GL.RequestRefresh()
        end
    end)
    GL.RequestRefresh()
end

local function onWhoResult()
    if not whoPending or not GL.db or not GL.db.whispers then return end
    local w = GL.db.whispers[whoPending.key]
    local want = whoPending.name
    local num = 0
    if C_FriendList and C_FriendList.GetNumWhoResults then num = C_FriendList.GetNumWhoResults() or 0
    elseif GetNumWhoResults then num = GetNumWhoResults() or 0 end
    whoPending = nil
    if not w then return end
    for i = 1, num do
        local name, guild, level, class, zone, classFile
        local info = C_FriendList and C_FriendList.GetWhoInfo and C_FriendList.GetWhoInfo(i)
        if type(info) == "table" then
            name, guild, level, class, zone, classFile = info.fullName, info.fullGuildName, info.level, info.classStr, info.area, info.filename
        elseif GetWhoInfo then
            local race
            name, guild, level, race, class, zone, classFile = GetWhoInfo(i)
        end
        if name and GL.Short(name):lower() == want then
            w.zone, w.level, w.guild = zone, level, guild
            w.class = classFile or w.class
            w.whoAt = time()
            w.locating, w.locFail = false, nil
            GL.RequestRefresh()
            return
        end
    end
    w.locating, w.locFail = false, true -- offline or hidden
    GL.RequestRefresh()
end

function GL.WhisperClear()
    wipe(GL.db.whispers or {})
    GL.UpdateBadges()
    GL.RequestRefresh()
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_WHISPER")
f:RegisterEvent("WHO_LIST_UPDATE")
local onWhisper
f:SetScript("OnEvent", function(_, event, ...)
    if event == "WHO_LIST_UPDATE" then onWhoResult() else onWhisper(...) end
end)

onWhisper = function(text, sender, _, _, _, _, _, _, _, _, _, guid)
    if not GL.db or not GL.me or not sender or GL.IsMe(sender) then return end
    text = text or ""
    local isRequest = looksLikeRequest(text)
    local w = GL.RecordWhisper(sender, text, guid, isRequest)

    local r = GL.RaidDB()
    -- Players on your personal lists are handled automatically (Raid manager ON).
    local p = GL.PlayerGet and GL.PlayerGet(GL.Key(sender))
    if p and p.list and r.on and isRequest then
        local t = time()
        if not replied[sender] or t - replied[sender] >= 900 then
            replied[sender] = t
            if p.list == "decline" then
                GL.WhisperDecline(w, true)
            elseif (GetNumGroupMembers() or 0) < 40 then
                GL.WhisperInvite(w, true)
            end
        end
        return
    end

    if not isRequest or not r.on or not IsInGroup() then return end
    local now = time()
    if replied[sender] and now - replied[sender] < 900 then return end
    replied[sender] = now
    -- Spot filled? Check what class / role they are asking as.
    local class = senderClass(sender, guid) or requestedClassWord(text)
    local role = requestedRole(text, sender)
    local filled
    if class and r.closed and r.closed[class] then filled = GL.ClassName(class)
    elseif role and r.closedRoles and r.closedRoles[role] then filled = ROLE_NAME[role] end
    local msg
    if filled then
        msg = fillVars(r.closedReply or DEFAULTS.closedReply, { class = filled })
    else
        msg = GL.RaidReplyText()
    end
    if msg and msg ~= "" then SendChatMessage(msg:sub(1, 250), "WHISPER", nil, sender) end
end

---------------------------------------------------------------------------
-- Templates
---------------------------------------------------------------------------

local function copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

function GL.RaidSaveTemplate(name)
    name = strtrim(name or ""):sub(1, 30)
    if name == "" then
        GL.Print("Type a template name first.")
        return false
    end
    local r = GL.RaidDB()
    GL.RaidSyncPlan()
    r.templates[name] = {
        plan = copy(r.plan), size = r.size, reply = r.reply,
        msos = r.msos, sr = r.sr, hr = r.hr, lc = r.lc,
        tanks5 = r.tanks5, heal5 = r.heal5, minGS = r.minGS,
        closed = copy(r.closed), closedRoles = copy(r.closedRoles), closedReply = r.closedReply,
    }
    GL.Print(("Template \"%s\" saved."):format(name))
    return true
end

function GL.RaidLoadTemplate(name)
    local r = GL.RaidDB()
    local t = r.templates[name]
    if not t then return end
    r.plan = copy(t.plan)
    r.size, r.reply = t.size or "Auto", t.reply or DEFAULTS.reply
    r.msos, r.sr, r.hr, r.lc = t.msos, t.sr, t.hr, t.lc
    r.tanks5, r.heal5 = t.tanks5 or r.tanks5, t.heal5 or r.heal5
    r.minGS = t.minGS or r.minGS
    r.closed, r.closedRoles = copy(t.closed or {}), copy(t.closedRoles or {})
    r.closedReply = t.closedReply or r.closedReply
    r.fromTemplate = true
    GL.RaidSyncPlan()
    GL.Print(("Template \"%s\" loaded. Players not in your group are greyed; press Apply groups when ready."):format(name))
    GL.RequestRefresh()
end

function GL.RaidDeleteTemplate(name)
    GL.RaidDB().templates[name] = nil
    GL.RequestRefresh()
end

function GL.RaidTemplateNames()
    local list = {}
    for name in pairs(GL.RaidDB().templates) do list[#list + 1] = name end
    table.sort(list)
    return list
end
