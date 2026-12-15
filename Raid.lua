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
    reply = "Need %wanted%. Loot: %loot_rules%",
}

function GL.RaidDB()
    local db = GL.db
    db.raid = db.raid or {}
    local r = db.raid
    for k, v in pairs(DEFAULTS) do
        if r[k] == nil then r[k] = v end
    end
    r.plan = r.plan or {}        -- [slot 1..40] = player key
    r.templates = r.templates or {}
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
            class = g.class, role = g.role or "DPS", online = g.online, ilvl = g.ilvl }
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

function GL.RaidReplyText()
    local r = GL.RaidDB()
    local ms = GL.RaidMembers()
    local vars = {
        wanted = GL.RaidWanted(),
        loot_rules = GL.RaidLootText(),
        size = tostring(targetSize(r, #ms)),
        current = tostring(#ms),
    }
    return (r.reply:gsub("%%(%w+)%%", function(k) return vars[k] end))
end

local KEYWORDS = { "inv", "invite", "raid", "spot", "slot", "lfm", "room", "sr" }
local replied = {}

local function looksLikeRequest(text)
    text = " " .. text:lower():gsub("[^%a%d ]", " ") .. " "
    for _, k in ipairs(KEYWORDS) do
        if text:find(" " .. k .. " ", 1, true) then return true end
    end
    return false
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_WHISPER")
f:SetScript("OnEvent", function(_, _, text, sender)
    if not GL.db or not GL.me then return end
    local r = GL.db.raid
    if not r or not r.on or not IsInGroup() then return end
    if not sender or GL.IsMe(sender) then return end
    if not looksLikeRequest(text or "") then return end
    local now = time()
    if replied[sender] and now - replied[sender] < 900 then return end
    replied[sender] = now
    local msg = GL.RaidReplyText()
    if msg and msg ~= "" then SendChatMessage(msg:sub(1, 250), "WHISPER", nil, sender) end
end)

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
        tanks5 = r.tanks5, heal5 = r.heal5,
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
