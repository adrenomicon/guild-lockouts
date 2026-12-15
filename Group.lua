local ADDON, GL = ...

-- Current party/raid: who is in it, and what we know about each player.
--   * class / level / assigned role: from the game, for everyone
--   * item level: from the add-on if they run it, otherwise from inspecting them (approximate)
--   * lockouts / attunement: only from players running this add-on

GL.inspected = {} -- [playerKey] = { ilvl = number|nil, at = time(), tries = n }

local INSPECT_TTL = 600      -- re-inspect a player after 10 minutes
local INSPECT_TIMEOUT = 4    -- give up waiting for INSPECT_READY after this many seconds
-- Everything except shirt (4) and tabard (19).
local SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local ROLE_FROM_BLIZZ = { TANK = "TANK", HEALER = "HEALER", DAMAGER = "DPS" }

function GL.GroupUnits()
    local out = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid() then
        for i = 1, n do out[#out + 1] = "raid" .. i end
    elseif IsInGroup() then
        out[1] = "player"
        for i = 1, n - 1 do out[#out + 1] = "party" .. i end
    else
        out[1] = "player"
    end
    return out
end

function GL.UnitKey(unit)
    if UnitIsUnit(unit, "player") and GL.me then return GL.me end
    local name, realm = UnitName(unit)
    if not name or name == UNKNOWNOBJECT then return nil end
    if realm and realm ~= "" then return name .. "-" .. realm end
    return GL.Key(name)
end

-- Add-on data about a player, only if we actually heard from them this session.
local function liveMember(key)
    local m = GL.members[key]
    if not m and not key:find("-", 1, true) then
        -- We couldn't work out this player's realm; match on the short name instead.
        for k, other in pairs(GL.members) do
            if GL.Short(k) == key and other.seen and other.seen >= GL.loginTime then
                m = other
                break
            end
        end
    end
    if not m then return nil end
    if key == GL.me or (m.seen and m.seen >= GL.loginTime) then return m end
    return nil
end

function GL.GetGroupInfo()
    local list = {}
    for _, unit in ipairs(GL.GroupUnits()) do
        local key = GL.UnitKey(unit)
        if key then
            local _, class = UnitClass(unit)
            local m = liveMember(key)

            local role = ROLE_FROM_BLIZZ[UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) or "NONE"]
            if not role and m then role = m.role end

            local ilvl, approx
            if m and (m.ilvl or 0) > 0 then
                ilvl = m.ilvl
            elseif GL.inspected[key] and GL.inspected[key].ilvl then
                ilvl, approx = GL.inspected[key].ilvl, true
            end
            local gs, gsApprox
            if m and (m.gs or 0) > 0 then
                gs = m.gs
            elseif GL.inspected[key] and GL.inspected[key].gs then
                gs, gsApprox = GL.inspected[key].gs, true
            end

            list[#list + 1] = {
                unit = unit,
                key = key,
                class = class,
                level = UnitLevel(unit) or 0,
                online = UnitIsConnected(unit) and true or false,
                role = role,
                ilvl = ilvl,
                approx = approx,
                gs = gs,
                gsApprox = gsApprox,
                m = m, -- nil when they don't run the add-on
            }
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Inspect: estimate item level for players without the add-on
---------------------------------------------------------------------------

local function itemInfo(link)
    return (C_Item and C_Item.GetItemInfo or GetItemInfo)(link)
end

local function linkIlvl(link)
    local fn = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
    if fn then
        local v = fn(link)
        if v and v > 0 then return v end
    end
    local _, _, _, lvl = itemInfo(link)
    return lvl
end

-- Gear score (same formula as the common GearScore add-ons): per item from item level,
-- quality and slot; the sum over all equipped items.
local GS_SLOT = {
    INVTYPE_RELIC = 0.3164, INVTYPE_TRINKET = 1.25, INVTYPE_2HWEAPON = 2, INVTYPE_WEAPONMAINHAND = 1,
    INVTYPE_WEAPONOFFHAND = 1, INVTYPE_RANGED = 0.3164, INVTYPE_THROWN = 0.3164, INVTYPE_RANGEDRIGHT = 0.3164,
    INVTYPE_SHIELD = 1, INVTYPE_WEAPON = 1, INVTYPE_HOLDABLE = 1, INVTYPE_HEAD = 1, INVTYPE_NECK = 0.5625,
    INVTYPE_SHOULDER = 0.75, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_WAIST = 0.75, INVTYPE_LEGS = 1,
    INVTYPE_FEET = 0.75, INVTYPE_WRIST = 0.5625, INVTYPE_HAND = 0.75, INVTYPE_CLOAK = 0.5625,
}
local GS_A = { [4] = { 91.45, 0.65 }, [3] = { 81.375, 0.8125 }, [2] = { 73, 1 } } -- item level > 120
local GS_B = { [4] = { 26, 1.2 }, [3] = { 0.75, 1.8 }, [2] = { 8, 2 }, [1] = { 0, 2.25 } }
local GS_HUNTER_WEAPON = { INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true, INVTYPE_WEAPON = true }
local GS_RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true }

-- nil when the item's data isn't loaded yet.
local function itemGS(link, class)
    local _, _, quality, _, _, _, _, _, equipLoc = itemInfo(link)
    local lvl = linkIlvl(link)
    if not quality or not lvl then return nil end
    local mod = GS_SLOT[equipLoc]
    if not mod then return 0 end
    local scale = 1
    if quality == 5 then scale, quality = 1.3, 4
    elseif quality <= 1 then scale, quality = 0.005, 2
    elseif quality > 5 then quality = 3 end
    local f = (lvl > 120 and GS_A or GS_B)[quality]
    local gs = math.floor(((lvl - f[1]) / f[2]) * mod * 1.8618 * scale)
    if class == "HUNTER" then
        if GS_RANGED[equipLoc] then gs = math.floor(gs * 5.3224)
        elseif GS_HUNTER_WEAPON[equipLoc] then gs = math.floor(gs * 0.3164) end
    end
    return math.max(0, gs)
end

function GL.GearScore(unit)
    local _, class = UnitClass(unit)
    local total, count = 0, 0
    for _, slot in ipairs(SLOTS) do
        local link = GetInventoryItemLink(unit, slot)
        if link then
            local g = itemGS(link, class)
            if not g then return nil end
            total, count = total + g, count + 1
        end
    end
    if count == 0 then return nil end
    return total
end

-- Average item level of the inspected unit, or nil if item data isn't loaded yet.
local function computeIlvl(unit)
    local total, count = 0, 0
    for _, slot in ipairs(SLOTS) do
        local link = GetInventoryItemLink(unit, slot)
        if link then
            local lvl = linkIlvl(link)
            if not lvl then return nil end -- item data not cached yet; try again later
            total, count = total + lvl, count + 1
            if slot == 16 then
                local _, _, _, _, _, _, _, _, equipLoc = itemInfo(link)
                if equipLoc == "INVTYPE_2HWEAPON" then total, count = total + lvl, count + 1 end
            end
        end
    end
    if count == 0 then return nil end
    return math.floor(total / count + 0.5)
end

local current -- { unit, key, guid, startedAt }

local function nextToInspect()
    local now = time()
    for _, unit in ipairs(GL.GroupUnits()) do
        if not UnitIsUnit(unit, "player") then
            local key = GL.UnitKey(unit)
            if key then
                local m = liveMember(key)
                local c = GL.inspected[key]
                local haveIlvl = m and (m.ilvl or 0) > 0 and (m.gs or 0) > 0
                local fresh = c and (now - c.at) < INSPECT_TTL
                if not haveIlvl and not fresh
                    and UnitIsConnected(unit) and UnitIsPlayer(unit)
                    and CanInspect(unit)
                    and (not CheckInteractDistance or CheckInteractDistance(unit, 1)) then
                    return unit, key
                end
            end
        end
    end
end

local function finish(ilvl, gs)
    if not current then return end
    local c = GL.inspected[current.key] or { tries = 0 }
    c.tries = (c.tries or 0) + 1
    if ilvl then
        c.ilvl, c.gs, c.at = ilvl, gs, time()
    elseif c.tries >= 3 then
        c.at = time() -- stop retrying for a while
    else
        c.at = time() - INSPECT_TTL + 5 -- retry in a few seconds
    end
    GL.inspected[current.key] = c
    current = nil
    if ClearInspectPlayer then ClearInspectPlayer() end
    GL.RequestRefresh()
end

function GL.OnInspectReady(guid)
    if not current or current.guid ~= guid then return end
    finish(computeIlvl(current.unit), GL.GearScore(current.unit))
end

local function tick()
    if not IsInGroup() then return end
    if current then
        if GetTime() - current.startedAt > INSPECT_TIMEOUT then finish(nil) end
        return
    end
    if InCombatLockdown() then return end
    if InspectFrame and InspectFrame:IsShown() then return end -- don't fight the default UI
    local unit, key = nextToInspect()
    if unit then
        current = { unit = unit, key = key, guid = UnitGUID(unit), startedAt = GetTime() }
        NotifyInspect(unit)
    end
end

C_Timer.NewTicker(2.5, tick)
