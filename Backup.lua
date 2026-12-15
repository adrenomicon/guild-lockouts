local ADDON, GL = ...

-- Settings backup: all Raid manager settings (loot rules, role counts, open spots, reply texts,
-- LFM message, templates) as one line of text, to keep or to give to another player.
-- Format: GLS1: followed by a compact encoding of numbers, booleans, strings and tables.
-- Importing checks every value, so a damaged or hand-made string cannot put anything unexpected in.

local TAG = "GLS1:"

local function esc(s)
    return (tostring(s):gsub("[^%w]", function(c) return ("%%%02X"):format(c:byte()) end))
end
local function unesc(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function encode(v)
    local t = type(v)
    if t == "number" then return "n" .. tostring(v) end
    if t == "boolean" then return v and "b1" or "b0" end
    if t == "string" then return "s" .. esc(v) end
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            parts[#parts + 1] = encode(k) .. "=" .. encode(val)
        end
        table.sort(parts)
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "b0"
end

-- Returns value, next position.
local function decode(s, pos, depth)
    depth = depth or 0
    if depth > 6 then error("too deep") end
    local c = s:sub(pos, pos)
    if c == "n" then
        local num = s:match("^n(%-?[%d%.]+)", pos)
        if not num then error("number") end
        return tonumber(num), pos + 1 + #num
    elseif c == "b" then
        return s:sub(pos + 1, pos + 1) == "1", pos + 2
    elseif c == "s" then
        local str = s:match("^s([%w%%]*)", pos)
        return unesc(str), pos + 1 + #str
    elseif c == "{" then
        local out = {}
        pos = pos + 1
        if s:sub(pos, pos) == "}" then return out, pos + 1 end
        while true do
            local k
            k, pos = decode(s, pos, depth + 1)
            if s:sub(pos, pos) ~= "=" then error("expected =") end
            local v
            v, pos = decode(s, pos + 1, depth + 1)
            out[k] = v
            local d = s:sub(pos, pos)
            if d == "," then pos = pos + 1
            elseif d == "}" then return out, pos + 1
            else error("bad table") end
        end
    end
    error("unknown value")
end

---------------------------------------------------------------------------
-- What is part of a backup, and how each value is checked
---------------------------------------------------------------------------

local SIZES = { Auto = true, [10] = true, [20] = true, [25] = true, [40] = true }
local EVERY = { [0] = true, [1] = true, [2] = true, [3] = true, [5] = true, [10] = true }
local CLASSES, ROLES = {}, { TANK = true, HEALER = true, DPS = true }

local function setOf(t, allowed)
    local out = {}
    if type(t) == "table" then
        for k, v in pairs(t) do
            if allowed[k] and v == true then out[k] = true end
        end
    end
    return out
end

local function str(v, max) return type(v) == "string" and v:sub(1, max or 250) or nil end
local function num(v, lo, hi)
    if type(v) ~= "number" then return nil end
    return math.max(lo, math.min(hi, math.floor(v)))
end
local function bool(v) if type(v) == "boolean" then return v end end

-- field -> checker returning a clean value or nil (nil = leave the current value)
local function checkers()
    if not next(CLASSES) then
        for _, c in ipairs(GL.RAID_CLASSES) do CLASSES[c] = true end
    end
    return {
        msos = bool, sr = bool, hr = bool, lc = bool,
        size = function(v) return SIZES[v] and v or nil end,
        wantTanks = function(v) return num(v, 0, 40) end,
        wantHealers = function(v) return num(v, 0, 40) end,
        wantDps = function(v) return num(v, 0, 40) end,
        minGS = function(v) return num(v, 0, 99999) end,
        reply = str, closedReply = str, declineReply = str, lfmText = str,
        lfmChannel = function(v) return str(v, 80) end,
        lfmEvery = function(v) return EVERY[v] and v or nil end,
        closed = function(v) return setOf(v, CLASSES) end,
        closedRoles = function(v) return setOf(v, ROLES) end,
    }
end

local function cleanTemplate(t)
    if type(t) ~= "table" then return nil end
    local out = {}
    local ck = checkers()
    for field, fn in pairs(ck) do
        local v = fn(t[field])
        if v ~= nil then out[field] = v end
    end
    out.plan = {}
    if type(t.plan) == "table" then
        for slot, key in pairs(t.plan) do
            if type(slot) == "number" and slot >= 1 and slot <= 40 and type(key) == "string" and #key <= 60 then
                out.plan[math.floor(slot)] = key
            end
        end
    end
    return out
end

function GL.SettingsExport()
    local r = GL.RaidDB()
    local data = {}
    for field in pairs(checkers()) do data[field] = r[field] end
    data.templates = r.templates
    return TAG .. encode(data)
end

-- Returns a message for the dialog.
function GL.SettingsImport(text)
    text = (text or ""):gsub("%s", "")
    if text:sub(1, #TAG) ~= TAG then
        return "|cffff6060That is not a Guild Lockouts settings backup (it should start with GLS1:).|r"
    end
    local ok, data = pcall(function()
        local v = decode(text, #TAG + 1)
        return v
    end)
    if not ok or type(data) ~= "table" then
        return "|cffff6060The backup text is damaged and was not imported.|r"
    end
    local r = GL.RaidDB()
    local n = 0
    for field, fn in pairs(checkers()) do
        local v = fn(data[field])
        if v ~= nil then
            r[field] = v
            n = n + 1
        end
    end
    local nt = 0
    if type(data.templates) == "table" then
        for name, t in pairs(data.templates) do
            if type(name) == "string" and name ~= "" and #name <= 30 then
                local clean = cleanTemplate(t)
                if clean then
                    r.templates[name] = clean
                    nt = nt + 1
                end
            end
        end
    end
    r.active = nil
    GL.RequestRefresh()
    return ("|cff40ff40Imported %d settings and %d templates.|r"):format(n, nt)
end
