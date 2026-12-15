local ADDON, GL = ...

-- Raid manager: plan raid groups, loot rules, auto-reply to whispers, templates.
-- Everything here is local to this player; only the sub-group moves and the loot
-- announcement are visible to others.

GL.RAID_SIZES = { "Auto", 10, 20, 25, 40 }

local DEFAULTS = {
    on = false,
    msos = true, sr = false, hr = false, lc = false,
    size = "Auto",
    wantTanks = 2, wantHealers = 2, wantDps = 6, -- how many of each role you want in the raid, set by the user
    minGS = 0,               -- players below this gear score get flagged (0 = off)
    reply = "Need %wanted%. Loot: %loot_rules%",
    closedReply = "Sorry, %class% spots are filled right now.",
    lfmText = "LFM %raid%, need %wanted%. Loot: %loot_rules%. Whisper inv to join!",
    lfmChannel = "GUILD", -- GUILD | SAY | YELL | GROUP | CH:<channel name>
    lfmEvery = 0,         -- repeat every N minutes (0 = only when you press Post now)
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
        local sub, rank, raidRole, isML = 1, 0, nil, false
        if idx and GetRaidRosterInfo then
            local _, rk, s, _, _, _, _, _, _, rr, ml = GetRaidRosterInfo(idx)
            sub, rank, raidRole, isML = s or 1, rk or 0, rr, ml and true or false
        end
        local m = { key = g.key, unit = g.unit, index = idx, subgroup = sub,
            rank = rank, raidRole = raidRole, isML = isML,
            isLeader = (rank == 2) or (g.unit and UnitIsGroupLeader(g.unit)) and true or false,
            class = g.class, role = g.role or "DPS", online = g.online, ilvl = g.ilvl, gs = g.gs, gsApprox = g.gsApprox }
        out[#out + 1] = m
        byKey[m.key] = m
    end
    return out, byKey
end

-- Small icons in front of a name: leader, assistant, main tank, main assist, master looter.
local MARK = "|TInterface/GroupFrame/UI-Group-%s:16|t"
function GL.RaidMarks(m)
    local s = ""
    if m.isLeader then s = s .. MARK:format("LeaderIcon")
    elseif m.rank == 1 then s = s .. MARK:format("AssistantIcon") end
    if m.raidRole == "MAINTANK" then s = s .. MARK:format("MainTankIcon")
    elseif m.raidRole == "MAINASSIST" then s = s .. MARK:format("MainAssistIcon") end
    if m.isML then s = s .. MARK:format("MasterLooter") end
    return s
end

-- Right-click menu for a raid member, like the game's own raid panel.
function GL.RaidMemberMenu(owner, key)
    local _, by = GL.RaidMembers()
    local m = by[key]
    if not m or not m.unit then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        GL.Print("This client has no context menu for raid assignments.")
        return
    end
    local unit = m.unit
    local isMe = UnitIsUnit(unit, "player")
    local leader = UnitIsGroupLeader("player")
    local raid = IsInRaid()
    local assist = raid and UnitIsGroupAssistant("player")
    local function call(fn, ...)
        if not fn then
            GL.Print("This action is not available in this client.")
            return
        end
        local ok, err = pcall(fn, ...)
        if not ok then GL.Print("Could not do that: " .. tostring(err)) end
        GL.RequestRefresh()
    end
    local function toggleRole(role)
        if m.raidRole == role then
            call(ClearPartyAssignment, role, unit)
        else
            call(SetPartyAssignment, role, unit)
        end
    end
    pcall(function()
        MenuUtil.CreateContextMenu(owner, function(_, root)
            root:CreateTitle(GL.Short(key))
            if not IsInGroup() then
                root:CreateTitle("Not in a group")
                return
            end
            if leader and not isMe then
                root:CreateButton("Promote to leader", function()
                    call((C_PartyInfo and C_PartyInfo.PromoteToLeader) or PromoteToLeader, unit)
                end)
            end
            if raid and leader and not isMe then
                if m.rank == 1 then
                    root:CreateButton("Demote assistant", function()
                        call((C_PartyInfo and C_PartyInfo.DemoteAssistant) or DemoteAssistant, unit)
                    end)
                elseif m.rank == 0 then
                    root:CreateButton("Promote to assistant", function()
                        call((C_PartyInfo and C_PartyInfo.PromoteToAssistant) or PromoteToAssistant, unit)
                    end)
                end
            end
            if raid and (leader or assist) then
                root:CreateButton(m.raidRole == "MAINTANK" and "Clear main tank" or "Set as main tank",
                    function() toggleRole("MAINTANK") end)
                root:CreateButton(m.raidRole == "MAINASSIST" and "Clear main assist" or "Set as main assist",
                    function() toggleRole("MAINASSIST") end)
            end
            if leader then
                root:CreateButton("Make master looter", function()
                    call((C_PartyInfo and C_PartyInfo.SetLootMethod) or SetLootMethod, "master", (UnitName(unit)))
                end)
            end
            if (leader or assist) and not isMe then
                root:CreateDivider()
                root:CreateButton("|cffff6060Remove from group|r", function() GL.RemoveFromGroup(m) end)
            end
        end)
    end)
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

-- Tanks and healers wanted: exactly the numbers the user typed (never more than the raid size).
function GL.RaidTargets(size)
    local r = GL.RaidDB()
    return math.min(r.wantTanks, size), math.min(r.wantHealers, size), math.min(r.wantDps, size)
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
    local need = GL.RaidNeeds()
    if need.total == 0 then return "nobody, the raid is full" end
    local parts = {}
    if need.tank > 0 then parts[#parts + 1] = need.tank .. " tank" .. (need.tank > 1 and "s" or "") end
    if need.healer > 0 then parts[#parts + 1] = need.healer .. " healer" .. (need.healer > 1 and "s" or "") end
    if need.dps > 0 then parts[#parts + 1] = need.dps .. " dps" end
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

-- How many of each role are still missing for the chosen raid size (all 0 when full).
function GL.RaidNeeds()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    local size = targetSize(r, #ms)
    local tanks, healers = 0, 0
    for _, m in ipairs(ms) do
        if m.role == "TANK" then tanks = tanks + 1 elseif m.role == "HEALER" then healers = healers + 1 end
    end
    local dps = #ms - tanks - healers
    local wantT, wantH, wantD = GL.RaidTargets(size)
    local out = {
        size = size,
        tank = math.max(0, wantT - tanks),
        healer = math.max(0, wantH - healers),
        dps = math.max(0, wantD - dps),
    }
    out.total = out.tank + out.healer + out.dps
    return out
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

---------------------------------------------------------------------------
-- LFM announcer: one message with placeholders, posted by button or on a timer
---------------------------------------------------------------------------

function GL.LfmText()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    return fillVars(r.lfmText or DEFAULTS.lfmText, {
        raid = (r.active and r.active.name) or (tostring(targetSize(r, #ms)) .. "-man"),
        min_gs = (r.minGS or 0) > 0 and tostring(r.minGS) or "any",
    })
end

local lastLfm = 0
function GL.LfmReset() lastLfm = GetTime() end

function GL.LfmPost(auto)
    local r = GL.RaidDB()
    local text = GL.LfmText():sub(1, 250)
    if strtrim(text) == "" then return end
    local ch = r.lfmChannel or "GUILD"
    local ok = true
    if ch == "GUILD" then
        if not IsInGuild() then GL.Print("You are not in a guild.") return end
        ok = pcall(SendChatMessage, text, "GUILD")
    elseif ch == "SAY" or ch == "YELL" then
        ok = pcall(SendChatMessage, text, ch)
    elseif ch == "GROUP" then
        local c = GL.GroupChannel()
        if not c then GL.Print("You are not in a group.") return end
        ok = pcall(SendChatMessage, text, c)
    else
        local name = ch:match("^CH:(.+)$")
        local id = name and GetChannelName(name)
        if not id or id == 0 then
            GL.Print("You have not joined the channel \"" .. tostring(name) .. "\".")
            return
        end
        ok = pcall(SendChatMessage, text, "CHANNEL", nil, id)
    end
    lastLfm = GetTime()
    if not auto then GL.Print(ok and "LFM posted." or "The game did not accept the message.") end
end

C_Timer.NewTicker(20, function()
    local r = GL.db and GL.db.raid
    if not r or not r.on or (r.lfmEvery or 0) <= 0 then return end
    if GL.RaidNeeds().total == 0 then return end -- raid is full: stay quiet
    if GetTime() - lastLfm < r.lfmEvery * 60 then return end
    GL.LfmPost(true)
end)

---------------------------------------------------------------------------
-- Readiness check: who is not ready for the chosen raid?
---------------------------------------------------------------------------

function GL.RaidAttuneId(raidName)
    if raidName and GL.NormRaid(raidName) == GL.NormRaid("Onyxia's Lair") then return "ONY" end
end

-- e = an entry of GL.GetGroupInfo(). Returns a list of problem codes and whether the
-- saved / attunement checks were impossible (no add-on data from that player).
local READY_WORDS = { Lv = "level", GS = "gear score", Saved = "already saved", Attune = "not attuned", Offline = "offline" }
function GL.Readiness(e, raidName)
    local probs = {}
    if (e.level or 0) < GL.RAID_LEVEL then probs[#probs + 1] = "Lv" end
    if e.gs and GL.GSBelowMin(e.gs) then probs[#probs + 1] = "GS" end
    if not e.online then probs[#probs + 1] = "Offline" end
    local unknown = false
    if raidName then
        if not e.m then
            unknown = true
        else
            if GL.IsSavedTo(e.m, raidName) then probs[#probs + 1] = "Saved" end
            local att = GL.RaidAttuneId(raidName)
            if att and e.m.attune ~= nil and not GL.IsAttuned(e.m, att) then probs[#probs + 1] = "Attune" end
        end
    end
    return probs, unknown
end

function GL.PostReadiness(raidName)
    local ch = GL.GroupChannel()
    if not ch then
        GL.Print("You are not in a group.")
        return
    end
    local bad = {}
    for _, e in ipairs(GL.GetGroupInfo()) do
        if not GL.IsMe(e.key) then
            local probs = GL.Readiness(e, raidName)
            if #probs > 0 then
                local words = {}
                for _, c in ipairs(probs) do words[#words + 1] = READY_WORDS[c] or c end
                bad[#bad + 1] = ("%s (%s)"):format(GL.Short(e.key), table.concat(words, ", "))
            end
        end
    end
    if #bad == 0 then
        SendChatMessage("Readiness check" .. (raidName and (" for " .. raidName) or "") .. ": everyone is ready.", ch)
        return
    end
    local line = "Not ready" .. (raidName and (" for " .. raidName) or "") .. ": "
    for i, item in ipairs(bad) do
        local piece = item .. (i < #bad and "; " or "")
        if #line + #piece > 240 then
            SendChatMessage(line, ch)
            line = ""
        end
        line = line .. piece
    end
    if line ~= "" then SendChatMessage(line, ch) end
end

---------------------------------------------------------------------------
-- Buff check: who has no food and no flask / elixir?
-- Reads the helpful auras of group members (only those close enough to be seen).
---------------------------------------------------------------------------

local function spellName(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        return info and info.name
    end
    return GetSpellInfo and (GetSpellInfo(id))
end

-- { food = bool, flask = bool } for a unit, or nil when its buffs cannot be read.
function GL.BuffState(unit)
    if not UnitExists(unit) or not UnitIsConnected(unit) then return nil end
    if not UnitIsUnit(unit, "player") and not UnitIsVisible(unit) then return nil end
    local wellFed = spellName(19705) or "Well Fed"
    local state, seen = { food = false, flask = false }, 0
    local ok = pcall(function()
        for i = 1, 40 do
            local name
            if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
                local d = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
                if not d then break end
                name = d.name
            else
                name = UnitBuff(unit, i)
                if not name then break end
            end
            seen = seen + 1
            if name:find(wellFed, 1, true) or name:find("Well Fed", 1, true) then state.food = true end
            if name:find("Flask", 1, true) or name:find("Elixir", 1, true) then state.flask = true end
        end
    end)
    if not ok then return nil end
    return state
end

function GL.BuffCheck(post)
    local noFood, noFlask, noData = {}, {}, {}
    local checked = 0
    for _, e in ipairs(GL.GetGroupInfo()) do
        local st = GL.BuffState(e.unit)
        local name = GL.Short(e.key)
        if not st then
            noData[#noData + 1] = name
        else
            checked = checked + 1
            if not st.food then noFood[#noFood + 1] = name end
            if not st.flask then noFlask[#noFlask + 1] = name end
        end
    end
    local parts = {}
    if #noFood > 0 then parts[#parts + 1] = "No food: " .. table.concat(noFood, ", ") end
    if #noFlask > 0 then parts[#parts + 1] = "No flask/elixir: " .. table.concat(noFlask, ", ") end
    local lines = {}
    if #parts == 0 then
        lines[1] = checked > 0 and "Buff check: everyone I can see has food and a flask or elixir."
            or "Buff check: nobody close enough to check."
    else
        lines[1] = "Buff check: " .. table.concat(parts, ". ") .. "."
    end
    if #noData > 0 then lines[#lines + 1] = "Out of range, not checked: " .. table.concat(noData, ", ") .. "." end

    local ch = post and GL.GroupChannel()
    for _, line in ipairs(lines) do
        -- Long lists are cut into several messages.
        while #line > 240 do
            local cut = line:sub(1, 240):match("^(.*), ") or line:sub(1, 240)
            if ch then SendChatMessage(cut .. ",", ch) else GL.Print(cut .. ",") end
            line = line:sub(#cut + 3)
        end
        if ch then SendChatMessage(line, ch) else GL.Print(line) end
    end
    if post and not ch then GL.Print("(You are not in a group, so this was shown here only.)") end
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

-- A popup and a sound when someone asks for a spot and you are not looking at the Whispers tab.
-- Muted by /glk remind, like the event reminders. At most one popup per player every 5 minutes.
local alerted = {}
local function notifyRequest(w, sender)
    if not GL.db or GL.db.noRemind or not GL.ShowAlert then return end
    if GL.WhispersVisible and GL.WhispersVisible() then return end
    local now = time()
    if alerted[sender] and now - alerted[sender] < 300 then return end
    alerted[sender] = now
    local who = GL.Short(sender)
    if w.class then who = who .. " (" .. GL.ClassName(w.class) .. ")" end
    local msg = ("%s asks for a spot: \"%s\""):format(who, (w.text or ""):sub(1, 60))
    GL.Print("New request: " .. msg)
    GL.ShowAlert(msg, "Guild Lockouts: new request", GL.OpenWhispers)
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
end

-- /glk alerttest: show the request popup without needing a whisper.
function GL.TestRequestAlert()
    if not GL.ShowAlert then return end
    GL.Print("Test: " .. (GL.db and GL.db.noRemind and "popups are muted (/glk remind turns them on)" or "popups are on"))
    GL.ShowAlert("Testname (Mage) asks for a spot: \"inv for hyjal\"", "Guild Lockouts: new request", GL.OpenWhispers)
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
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
    if isRequest and not (p and p.list and r.on) then notifyRequest(w, sender) end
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
        wantTanks = r.wantTanks, wantHealers = r.wantHealers, wantDps = r.wantDps, minGS = r.minGS,
        closed = copy(r.closed), closedRoles = copy(r.closedRoles), closedReply = r.closedReply,
    }
    r.active = { kind = "mine", name = name, size = r.size, tanks = r.wantTanks, healers = r.wantHealers, dps = r.wantDps }
    GL.Print(("Template \"%s\" saved."):format(name))
    return true
end

-- Which setup / template is loaded, and whether its numbers were changed afterwards.
function GL.RaidActiveInfo()
    local r = GL.RaidDB()
    local a = r.active
    if not a then return nil end
    local changed = r.size ~= a.size or r.wantTanks ~= a.tanks or r.wantHealers ~= a.healers or r.wantDps ~= a.dps
    return { name = a.name, kind = a.kind, changed = changed }
end

function GL.RaidLoadTemplate(name)
    local r = GL.RaidDB()
    local t = r.templates[name]
    if not t then return end
    r.plan = copy(t.plan)
    r.size, r.reply = t.size or "Auto", t.reply or DEFAULTS.reply
    r.msos, r.sr, r.hr, r.lc = t.msos, t.sr, t.hr, t.lc
    r.wantTanks, r.wantHealers = t.wantTanks or r.wantTanks, t.wantHealers or r.wantHealers
    r.wantDps = t.wantDps or r.wantDps
    r.minGS = t.minGS or r.minGS
    r.closed, r.closedRoles = copy(t.closed or {}), copy(t.closedRoles or {})
    r.closedReply = t.closedReply or r.closedReply
    r.fromTemplate = true
    r.active = { kind = "mine", name = name, size = r.size, tanks = r.wantTanks, healers = r.wantHealers, dps = r.wantDps }
    GL.RaidSyncPlan()
    GL.Print(("Template \"%s\" loaded. Players not in your group are greyed; press Apply groups when ready."):format(name))
    GL.RequestRefresh()
end

function GL.RaidDeleteTemplate(name)
    GL.RaidDB().templates[name] = nil
    GL.RequestRefresh()
end

-- Built-in, common setups. They set the raid size and how many tanks / healers / damage dealers you want.
GL.DEFAULT_TEMPLATES = {
    { short = "Barrow Deeps (10)", name = "Barrow Deeps, 10: 2 tanks, 3 healers, 5 damage", size = 10, tanks = 2, healers = 3, dps = 5 },
    { short = "Hyjal Summit (20)", name = "Hyjal Summit, 20: 2 tanks, 4 healers, 14 damage", size = 20, tanks = 2, healers = 4, dps = 14 },
    { short = "Onyxia's Lair (40)", name = "Onyxia's Lair, 40: 2 tanks, 10 healers, 28 damage", size = 40, tanks = 2, healers = 10, dps = 28 },
}

function GL.RaidLoadDefault(d)
    local r = GL.RaidDB()
    r.size, r.wantTanks, r.wantHealers, r.wantDps = d.size, d.tanks, d.healers, d.dps
    r.active = { kind = "common", name = d.short or d.name, size = d.size, tanks = d.tanks, healers = d.healers, dps = d.dps }
    GL.Print(("Setup loaded: %s."):format(d.name))
    GL.RequestRefresh()
end

function GL.RaidTemplateNames()
    local list = {}
    for name in pairs(GL.RaidDB().templates) do list[#list + 1] = name end
    table.sort(list)
    return list
end
