local ADDON, GL = ...

-- Recurring events: a schedule ("Onyxia's Lair every Wednesday 20:00 server time") that creates
-- the next event by itself a few days ahead, as long as you are the one who runs it.
--   db.recurring = { { instance, wday (1 = Sunday), hour, min, lead (days ahead), post (guild chat),
--                      on (false = paused), last (start time of the event made last) }, ... }

GL.WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

local TOLERANCE = 300 -- the server clock is read to the minute; treat starts this close as the same

function GL.RecurList()
    GL.db.recurring = GL.db.recurring or {}
    return GL.db.recurring
end

function GL.RecurAdd(instance, wday, hour, min, lead, post)
    instance = GL.Clean(instance or "")
    if instance == "" then
        GL.Print("Type the raid or dungeon name first.")
        return false
    end
    local list = GL.RecurList()
    if #list >= 12 then
        GL.Print("That is enough schedules (12).")
        return false
    end
    list[#list + 1] = { instance = instance, wday = wday, hour = hour, min = min, lead = lead, post = post and true or false, on = true }
    GL.RecurCheck()
    GL.RequestRefresh()
    return true
end

function GL.RecurRemove(rule)
    local list = GL.RecurList()
    for i, r in ipairs(list) do
        if r == rule then table.remove(list, i) break end
    end
    GL.RequestRefresh()
end

function GL.RecurText(rule)
    return ("%s, every %s at %02d:%02d"):format(rule.instance, GL.WEEKDAYS[rule.wday] or "?", rule.hour, rule.min)
end

-- Start time (epoch) of the next occurrence, and its server-time selection.
function GL.RecurNext(rule)
    local now = GL.ServerNow()
    local noon = time({ year = now.year, month = now.month, day = now.day, hour = 12 })
    local today = date("*t", noon).wday
    local delta = (rule.wday - today) % 7
    for add = 0, 7, 7 do -- today's slot may already be over: take next week's
        local d = date("*t", noon + (delta + add) * 86400)
        local sel = { year = d.year, month = d.month, day = d.day, hour = rule.hour, min = rule.min }
        local at = GL.SelToEpoch(sel)
        if at > time() then return at, sel end
    end
end

-- Make the next event of every schedule once it is inside its "days ahead" window.
function GL.RecurCheck()
    if not GL.db or not GL.me or not GL.ServerNow or not GL.CreateEvent then return end
    for _, rule in ipairs(GL.RecurList()) do
        if rule.on ~= false then
            local at, sel = GL.RecurNext(rule)
            if at and at - time() <= (rule.lead or 5) * 86400 then
                local exists = rule.last and math.abs(rule.last - at) < TOLERANCE
                for _, ev in pairs(GL.events) do
                    if ev.owner == GL.me and ev.startAt and math.abs(ev.startAt - at) < TOLERANCE
                        and ev.instance:lower() == rule.instance:lower() then
                        exists = true
                    end
                end
                if not exists then
                    rule.last = at
                    local ev = GL.CreateEvent(rule.instance, nil, GL.SelText(sel), at)
                    GL.Print(("Recurring event created: %s, %s."):format(rule.instance, GL.SelText(sel)))
                    if rule.post and IsInGuild() and GL.PostEvent then GL.PostEvent(ev, "GUILD") end
                end
            end
        end
    end
end

-- At login (after the add-on has said hello) and every 5 minutes after that.
C_Timer.After(45, function() GL.RecurCheck() end)
C_Timer.NewTicker(300, function() GL.RecurCheck() end)
