local ADDON, GL = ...

local ALIGN_TOLERANCE = 900 -- seconds; resets within 15 min count as "the same reset"

local ROLE_FROM_BLIZZ = { TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS" }

-- A character is "raid-able" at this level or above.
GL.RAID_LEVEL = 60

-- Raid attunements. To add one: append an entry. "items" = carrying any of them counts,
-- "quests" = having completed any of them counts. Verified for Forever from Wowhead:
-- Onyxia needs the Drakefire Amulet (item 16309); the chain ends with quest 6502
-- (Alliance) / 6602 (Horde).
-- Ragnaros (Molten Core): quest 7848 "Attunement to the Core". Confirmed on Classic only;
--   in Classic it is just a shortcut to the raid entrance, not a hard requirement.
-- BWL: quest 7761 "Blackhand's Command" (Wowhead lists it for Forever too).
-- Order here is the order of the sidebar list.
--
-- pending = true: the requirement isn't confirmed for Forever yet. The sidebar shows the
-- button grayed out and the add-on does not check, send or count it. Remove "pending"
-- (or set it to false) once the quest/item IDs are confirmed to switch it on.
GL.ATTUNEMENTS = {
    { id = "ONY", label = "Onyxia", short = "Ony", items = { 16309 }, quests = { 6502, 6602 } },
    { id = "MC", label = "Ragnaros", short = "MC", quests = { 7848 }, pending = true },
    { id = "BWL", label = "BWL", short = "BWL", quests = { 7761 }, pending = true },
}

-- Only the attunements that are switched on; everything that checks or counts uses this.
GL.ACTIVE_ATTUNEMENTS = {}
for _, a in ipairs(GL.ATTUNEMENTS) do
    if not a.pending then GL.ACTIVE_ATTUNEMENTS[#GL.ACTIVE_ATTUNEMENTS + 1] = a end
end

---------------------------------------------------------------------------
-- Professions. Names are the English skill names; to track another skill, add it here.
---------------------------------------------------------------------------
GL.PRIMARY_PROFS = {
    "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism",
    "Leatherworking", "Mining", "Skinning", "Tailoring",
}
GL.SECONDARY_PROFS = { "Cooking", "First Aid", "Fishing" }
GL.PROF_KIND = {}
for _, n in ipairs(GL.PRIMARY_PROFS) do GL.PROF_KIND[n] = "primary" end
for _, n in ipairs(GL.SECONDARY_PROFS) do GL.PROF_KIND[n] = "secondary" end

-- list of { name, rank, max }  <->  "Alchemy=300/300;Cooking=150/300"
function GL.ProfsString(list)
    local parts = {}
    for _, p in ipairs(list or {}) do
        parts[#parts + 1] = ("%s=%d/%d"):format(p.name, p.rank, p.max)
    end
    return table.concat(parts, ";")
end

function GL.ParseProfs(str)
    local list = {}
    for entry in (str or ""):gmatch("[^;]+") do
        local name, rank, max = entry:match("^(.-)=(%d+)/(%d+)$")
        if name and GL.PROF_KIND[name] then
            list[#list + 1] = { name = name, rank = tonumber(rank), max = tonumber(max) }
        end
    end
    return list
end

-- SKILL_LINES_CHANGED fires when we expand/collapse skill headers below; ignore our own echo.
GL.profsReadAt = 0

local function readProfessions()
    local out = {}
    local hasLines = GetNumSkillLines and GetSkillLineInfo
    local collapsed = {}
    local function scan()
        if not hasLines then return end
        for i = 1, GetNumSkillLines() do
            local name, isHeader, isExpanded, rank, _, _, maxRank = GetSkillLineInfo(i)
            if name then
                if isHeader then
                    if not isExpanded then collapsed[#collapsed + 1] = name end
                elseif GL.PROF_KIND[name] then
                    out[#out + 1] = { name = name, rank = rank or 0, max = maxRank or 0 }
                end
            end
        end
    end
    GL.profsReadAt = GetTime()
    scan()

    -- Newer clients: GetProfessions() gives indexes for the main professions and secondary skills.
    if GetProfessions and GetProfessionInfo then
        local have = {}
        for _, p in ipairs(out) do have[p.name] = true end
        for _, idx in pairs({ GetProfessions() }) do
            if idx then
                local name, _, rank, maxRank = GetProfessionInfo(idx)
                if name and GL.PROF_KIND[name] and not have[name] then
                    out[#out + 1] = { name = name, rank = rank or 0, max = maxRank or 0 }
                    have[name] = true
                end
            end
        end
    end
    if #out > 0 then return out end

    -- Skills under a collapsed header aren't listed: expand everything, read again,
    -- then collapse the headers that were closed before.
    if #collapsed > 0 and ExpandSkillHeader and CollapseSkillHeader then
        out = {}
        ExpandSkillHeader(0)
        local was = {}
        for _, n in ipairs(collapsed) do was[n] = true end
        collapsed = {}
        scan()
        for i = GetNumSkillLines(), 1, -1 do
            local name, isHeader = GetSkillLineInfo(i)
            if isHeader and was[name] then CollapseSkillHeader(i) end
        end
        GL.profsReadAt = GetTime()
    end
    return out
end

-- Raids on Forever (per Wowhead). Used for the "Saved to" filter; any other raid that shows
-- up in someone's saves is added to the filter automatically.
GL.RAIDS = { "Onyxia's Lair", "Hyjal Summit", "Barrow Deeps" }

-- "Onyxia's Lair" -> "onyxiaslair", so small spelling differences still match.
function GL.NormRaid(name)
    return (tostring(name or ""):lower():gsub("[^%w]", ""))
end

-- Is this member saved to the raid (unexpired lockout)?
function GL.IsSavedTo(m, raid)
    if not m then return false end
    local want, now = GL.NormRaid(raid), time()
    for _, l in ipairs(m.lockouts or {}) do
        if l.resetAt > now then
            local have = GL.NormRaid(l.name)
            if have ~= "" and (have == want or have:find(want, 1, true) or want:find(have, 1, true)) then
                return true
            end
        end
    end
    return false
end

local function questDone(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return C_QuestLog.IsQuestFlaggedCompleted(id)
    end
    return IsQuestFlaggedCompleted and IsQuestFlaggedCompleted(id)
end

local function itemCount(id)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    return fn and (fn(id, true) or 0) or 0 -- true = include bank
end

local function isAttuned(a)
    for _, q in ipairs(a.quests or {}) do
        if questDone(q) then return true end
    end
    for _, i in ipairs(a.items or {}) do
        if itemCount(i) > 0 then return true end
    end
    return false
end

-- For /glk attuneinfo: what the add-on sees for one attunement.
function GL.AttuneDebug(a)
    local out = {}
    for _, q in ipairs(a.quests or {}) do
        out[#out + 1] = ("quest %d: %s"):format(q, questDone(q) and "done" or "not done")
    end
    for _, i in ipairs(a.items or {}) do
        out[#out + 1] = ("item %d in your bags or on you: %d"):format(i, itemCount(i))
    end
    return out
end

-- m.attune is a comma list of attunement ids, e.g. "ONY".
function GL.IsAttuned(m, id)
    return m and m.attune and ("," .. m.attune .. ","):find("," .. id .. ",", 1, true) ~= nil or false
end

function GL.MyRole()
    if GL.db and GL.db.role then return GL.db.role end
    if UnitGroupRolesAssigned then
        local r = ROLE_FROM_BLIZZ[UnitGroupRolesAssigned("player")]
        if r then return r end
    end
    return "DPS"
end

-- Read our own class/role/ilvl/saved instances into GL.members[me].
function GL.RefreshSelf()
    if not GL.me then return end
    local _, class = UnitClass("player")
    local overall, equipped
    if GetAverageItemLevel then overall, equipped = GetAverageItemLevel() end
    local ilvl = math.floor(tonumber(equipped) or tonumber(overall) or 0)

    local now = time()
    local lockouts = {}
    local n = GetNumSavedInstances and GetNumSavedInstances() or 0
    for i = 1, n do
        local name, id, reset, diff, locked, extended, _, isRaid, maxPlayers, diffName, numEnc, encProg =
            GetSavedInstanceInfo(i)
        if name and reset and reset > 0 and (locked or extended) then
            lockouts[#lockouts + 1] = {
                name = GL.Clean(name),
                id = id or 0,
                resetAt = now + reset,
                diff = GL.Clean(diffName or ""),
                isRaid = isRaid and true or false,
                max = maxPlayers or 0,
                prog = (numEnc and numEnc > 0) and ((encProg or 0) .. "/" .. numEnc) or "",
            }
        end
    end

    local attuned = {}
    for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
        if isAttuned(a) then attuned[#attuned + 1] = a.id end
    end

    local gsNow = GL.GearScore and GL.GearScore("player")
    if not gsNow and GL.members[GL.me] then gsNow = GL.members[GL.me].gs end

    local okP, profsNow = pcall(readProfessions)
    if not okP then profsNow = {} end

    GL.members[GL.me] = {
        class = class or "WARRIOR",
        role = GL.MyRole(),
        ilvl = ilvl,
        gs = gsNow or 0,
        level = UnitLevel("player") or 0,
        attune = table.concat(attuned, ","),
        profs = profsNow,
        lockouts = lockouts,
        seen = now,
    }
    GL.RequestRefresh()
end

-- channel nil = guild plus our current party/raid; otherwise only that channel.
function GL.BroadcastSelf(channel)
    local m = GL.members[GL.me]
    if not m then return end
    local targets = { channel }
    if not channel then
        targets = { "GUILD" }
        local g = GL.GroupChannel()
        if g then targets[2] = g end
    end
    for _, ch in ipairs(targets) do
        GL.Send(table.concat({ "S", GL.VERSION, m.class, m.role, m.ilvl, #m.lockouts, m.level or 0, m.attune or "", GL.ProfsString(m.profs), m.gs or 0 }, "|"), ch)
        for _, l in ipairs(m.lockouts) do
            GL.Send(table.concat({
                "L", l.name, l.resetAt, l.diff, l.isRaid and 1 or 0, l.max, l.prog, l.id,
            }, "|"), ch)
        end
    end
end

-- S|version|class|role|ilvl|count  -> start of a snapshot, wipes old lockouts
GL.handlers.S = function(sender, t)
    local m = GL.members[sender]
    if not m then
        m = {}
        GL.members[sender] = m
    end
    m.class = t[3] or "WARRIOR"
    m.role = t[4] or "DPS"
    m.ilvl = tonumber(t[5]) or 0
    m.level = tonumber(t[7])   -- nil if the sender runs an older version
    m.attune = t[8]            -- nil if the sender runs an older version
    m.profs = t[9] and GL.ParseProfs(t[9]) or nil -- nil if the sender runs an older version
    m.gs = tonumber(t[10])     -- nil if the sender runs an older version
    m.lockouts = {}
    m.seen = time()
end

-- L|name|resetAt|diff|isRaid|max|progress|id
GL.handlers.L = function(sender, t)
    local m = GL.members[sender]
    if not m then return end
    local resetAt = tonumber(t[3])
    if not resetAt then return end
    m.lockouts[#m.lockouts + 1] = {
        name = t[2] or "?",
        resetAt = resetAt,
        diff = t[4] or "",
        isRaid = t[5] == "1",
        max = tonumber(t[6]) or 0,
        prog = t[7] or "",
        id = tonumber(t[8]) or 0,
    }
    m.seen = time()
end

-- Group saves by instance, then cluster members whose resets line up.
-- Returns a list of { instance, max, isRaid, resetAt, members = { {key, m, l}, ... } }
function GL.GetClusters()
    local now = time()
    local byInst = {}
    for key, m in pairs(GL.members) do
        for _, l in ipairs(m.lockouts or {}) do
            if l.resetAt > now then
                local k = l.name .. "|" .. l.max
                byInst[k] = byInst[k] or {}
                table.insert(byInst[k], { key = key, m = m, l = l })
            end
        end
    end

    local out = {}
    for _, list in pairs(byInst) do
        table.sort(list, function(a, b) return a.l.resetAt < b.l.resetAt end)
        local cur
        for _, e in ipairs(list) do
            if cur and e.l.resetAt - cur.resetAt <= ALIGN_TOLERANCE then
                cur.members[#cur.members + 1] = e
            else
                cur = {
                    instance = e.l.name,
                    max = e.l.max,
                    isRaid = e.l.isRaid,
                    resetAt = e.l.resetAt,
                    members = { e },
                }
                out[#out + 1] = cur
            end
        end
    end

    table.sort(out, function(a, b)
        if #a.members ~= #b.members then return #a.members > #b.members end
        return a.resetAt < b.resetAt
    end)
    return out
end
