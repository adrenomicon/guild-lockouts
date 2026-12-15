local ADDON, GL = ...

-- Outgoing queue, drained slowly to stay under addon-message throttling.
local queue, ticker = {}, nil

local function sendFn(...)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        return C_ChatInfo.SendAddonMessage(...)
    end
    return SendAddonMessage(...)
end

local function pump()
    local item = table.remove(queue, 1)
    if item then
        pcall(sendFn, GL.PREFIX, item.msg, item.channel, item.target)
    end
    if #queue == 0 and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function GL.Send(msg, channel, target)
    channel = channel or "GUILD"
    if channel == "GUILD" and not IsInGuild() then return end
    queue[#queue + 1] = { msg = msg:sub(1, 250), channel = channel, target = target }
    if not ticker then ticker = C_Timer.NewTicker(0.12, pump) end
end

function GL.OnAddonMsg(prefix, text, channel, sender)
    if prefix ~= GL.PREFIX or not text or not sender then return end
    sender = GL.Key(sender)
    if sender == GL.me then return end
    local t = { strsplit("|", text) }
    local h = GL.handlers[t[1]]
    if h then
        local ok, err = pcall(h, sender, t, channel)
        if not ok then GL.Print("handler error:", err) end
    end
    GL.RequestRefresh()
    if GL.CheckMinGS then GL.Debounce("mings", 3, GL.CheckMinGS) end
end

-- Channel to talk to the current party/raid, or nil when solo.
function GL.GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

-- Everyone answers a snapshot request, jittered so a full guild doesn't flood.
-- The answer goes back on the channel the question came from.
GL.handlers.Q = function(_, _, channel)
    C_Timer.After(0.5 + math.random() * 3.5, function() GL.BroadcastSelf(channel) end)
end
