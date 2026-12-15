local ADDON, GL = ...

---------------------------------------------------------------------------
-- Roster check, posting the roster to chat
---------------------------------------------------------------------------

-- Raids that need an attunement. "match" is looked up inside the lower-cased event name.
local RAID_ATTUNE = {
    { match = "onyxia", id = "ONY" },
}

local function eventAttunement(ev)
    local name = (ev.instance or ""):lower()
    for _, r in ipairs(RAID_ATTUNE) do
        if name:find(r.match, 1, true) then
            for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
                if a.id == r.id then return a end
            end
        end
    end
end

local function nameList(list, limit)
    table.sort(list)
    if #list <= limit then return table.concat(list, ", ") end
    return table.concat(list, ", ", 1, limit) .. (" +%d"):format(#list - limit)
end

-- Short problem list for an event's roster (shown under the event header).
function GL.EventWarnings(ev, isOwner)
    local out = {}
    local counts = { TANK = 0, HEALER = 0, DPS = 0 }
    local att = eventAttunement(ev)
    local notAtt, low, noData, waiting = {}, {}, 0, 0

    for player, r in pairs(ev.roster) do
        if r.status == "accepted" then
            counts[r.role] = (counts[r.role] or 0) + 1
            local m = GL.FindMember(player)
            if not m then
                noData = noData + 1
            else
                if (m.level or 0) > 0 and m.level < GL.RAID_LEVEL then low[#low + 1] = GL.Short(player) end
                if att then
                    if m.attune == nil then noData = noData + 1
                    elseif not GL.IsAttuned(m, att.id) then notAtt[#notAtt + 1] = GL.Short(player) end
                end
            end
        elseif r.status == "signed" then
            waiting = waiting + 1
        end
    end

    if counts.TANK == 0 then out[#out + 1] = "No tank accepted yet" end
    if counts.HEALER == 0 then out[#out + 1] = "No healer accepted yet" end
    if #notAtt > 0 then
        out[#out + 1] = ("Not %s-attuned: %s"):format(att.label, nameList(notAtt, 5))
    end
    if #low > 0 then
        out[#out + 1] = ("Below level %d: %s"):format(GL.RAID_LEVEL, nameList(low, 5))
    end
    if noData > 0 then
        out[#out + 1] = ("%d accepted without add-on data (attunement unknown)"):format(noData)
    end
    if isOwner and waiting > 0 then
        out[#out + 1] = ("%d signup%s waiting for your decision"):format(waiting, waiting == 1 and "" or "s")
    end
    return out
end

-- Pack names into lines of at most ~240 characters.
local function wrap(prefix, names, out)
    table.sort(names)
    local line, first = prefix, true
    for _, n in ipairs(names) do
        local piece = (first and "" or ", ") .. n
        if #line + #piece > 240 then
            out[#out + 1] = line
            line, first = "   " .. n, false
        else
            line, first = line .. piece, false
        end
    end
    out[#out + 1] = line
end

function GL.EventSummaryLines(ev)
    local by = { TANK = {}, HEALER = {}, DPS = {} }
    local standby, nAcc, ilvlSum = {}, 0, 0
    for player, r in pairs(ev.roster) do
        local name = GL.Short(player)
        if r.status == "accepted" then
            by[r.role] = by[r.role] or {}
            table.insert(by[r.role], name)
            nAcc = nAcc + 1
            local m = GL.FindMember(player)
            ilvlSum = ilvlSum + (m and m.ilvl or 0)
        elseif r.status == "standby" then
            standby[#standby + 1] = name
        end
    end
    local out = {
        ("[GLK] %s - %s. Accepted %d (%dT %dH %dD), avg ilvl %d"):format(
            ev.instance, ev.when, nAcc, #by.TANK, #by.HEALER, #by.DPS,
            nAcc > 0 and math.floor(ilvlSum / nAcc) or 0),
    }
    if #by.TANK > 0 then wrap("Tanks: ", by.TANK, out) end
    if #by.HEALER > 0 then wrap("Healers: ", by.HEALER, out) end
    if #by.DPS > 0 then wrap("DPS: ", by.DPS, out) end
    if #standby > 0 then wrap("Standby: ", standby, out) end
    return out
end

-- channel: "GUILD" or "GROUP" (raid if in a raid, otherwise party)
function GL.PostEvent(ev, channel)
    if ev.owner ~= GL.me then return end
    if channel == "GROUP" then
        channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY") or nil
        if not channel then GL.Print("You are not in a group.") return end
    elseif not IsInGuild() then
        GL.Print("You are not in a guild.")
        return
    end
    for _, line in ipairs(GL.EventSummaryLines(ev)) do
        SendChatMessage(line, channel)
    end
end

---------------------------------------------------------------------------
-- Attendance (kept on the organizer's side)
---------------------------------------------------------------------------

-- GL.db.attendance[playerKey] = { went = n, missed = n }
function GL.AttendanceText(player)
    local a = GL.db and GL.db.attendance and GL.db.attendance[player]
    if not a then return nil end
    local total = a.went + a.missed
    if total == 0 then return nil end
    return ("%d/%d"):format(a.went, total)
end

-- Reliability of a player from your own events: percentage of accepted events they came to.
-- Returns pct, went, total (nil when there is no record yet).
function GL.Reliability(player)
    local a = GL.db and GL.db.attendance and GL.db.attendance[player]
    if not a then return nil end
    local total = (a.went or 0) + (a.missed or 0)
    if total == 0 then return nil end
    return math.floor((a.went or 0) / total * 100 + 0.5), a.went or 0, total
end

-- "92% (11/12)" coloured green / orange / red; grey while there are fewer than 3 events.
function GL.ReliabilityText(player)
    local pct, went, total = GL.Reliability(player)
    if not pct then return "|cff808080-|r" end
    if total < 3 then return ("|cff808080%d/%d|r"):format(went, total) end
    local col = pct >= 90 and "|cff40ff40" or (pct >= 70 and "|cffffa040" or "|cffff6060")
    return ("%s%d%%|r |cff808080(%d/%d)|r"):format(col, pct, went, total)
end

function GL.RecordAttendance(ev)
    GL.db.attendance = GL.db.attendance or {}
    GL.db.attDone = GL.db.attDone or {}
    local present = {}
    for _, e in ipairs(GL.GetGroupInfo()) do present[GL.Short(e.key):lower()] = true end

    local missing, went = {}, 0
    for player, r in pairs(ev.roster) do
        if r.status == "accepted" then
            local a = GL.db.attendance[player] or { went = 0, missed = 0 }
            GL.db.attendance[player] = a
            if GL.IsMe(player) or present[GL.Short(player):lower()] then
                a.went = a.went + 1
                went = went + 1
            else
                a.missed = a.missed + 1
                missing[#missing + 1] = GL.Short(player)
            end
        end
    end
    GL.db.attDone[ev.id] = time()
    GL.Print(("Attendance recorded for %s: %d came%s."):format(
        ev.instance, went, #missing > 0 and (", missing: " .. nameList(missing, 10)) or ""))
    GL.RequestRefresh()
end

function GL.PrintAttendance()
    local rows = {}
    for player, a in pairs(GL.db.attendance or {}) do
        local total = a.went + a.missed
        if total > 0 then rows[#rows + 1] = { GL.Short(player), a.went, total } end
    end
    if #rows == 0 then
        GL.Print("No attendance recorded yet. It is taken 10 minutes after one of your events starts, while you are in a group.")
        return
    end
    table.sort(rows, function(x, y)
        local px, py = x[2] / x[3], y[2] / y[3]
        if px ~= py then return px > py end
        return x[1] < y[1]
    end)
    GL.Print("Attendance (came / accepted):")
    for _, r in ipairs(rows) do
        GL.Print(("  %s  %d/%d  (%d%%)"):format(r[1], r[2], r[3], math.floor(r[2] / r[3] * 100 + 0.5)))
    end
end

---------------------------------------------------------------------------
-- Event reminders
---------------------------------------------------------------------------

local alert, alertToken = nil, 0

local function showAlert(text, title, onClick)
    if not alert then
        alert = CreateFrame("Frame", "GuildLockoutsAlert", UIParent, "BackdropTemplate")
        alert:SetSize(380, 64)
        alert:SetPoint("TOP", UIParent, "TOP", 0, -160)
        alert:SetFrameStrata("FULLSCREEN_DIALOG")
        alert:EnableMouse(true)
        alert:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        alert:SetBackdropColor(0.07, 0.06, 0.05, 0.96)
        alert:SetBackdropBorderColor(1, 0.82, 0.1, 1)
        alert.title = alert:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        alert.title:SetPoint("TOP", 0, -10)
        alert.title:SetText("Guild Lockouts: event reminder")
        alert.text = alert:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        alert.text:SetPoint("TOP", alert.title, "BOTTOM", 0, -6)
        alert.text:SetWidth(350)
        alert:SetScript("OnMouseUp", function(self)
            self:Hide()
            local go = self.click or GL.OpenEvents
            go()
        end)
    end
    alert.click = onClick
    alert.title:SetText(title or "Guild Lockouts: event reminder")
    alert.text:SetText(text)
    alert:Show()
    alertToken = alertToken + 1
    local token = alertToken
    C_Timer.After(15, function()
        if token == alertToken then alert:Hide() end
    end)
end

-- A guildmate created an event we haven't seen before.
function GL.OnNewEvent(ev)
    if not GL.db then return end
    GL.db.unseen = GL.db.unseen or {}
    GL.db.unseen[ev.id] = true
    local msg = ("%s: %s, organized by %s. Click to open the Events tab."):format(
        ev.instance, ev.when ~= "" and ev.when or "time TBD", GL.Short(ev.owner))
    GL.Print("New event: " .. msg)
    if not GL.db.noRemind then
        showAlert(msg, "Guild Lockouts: new event available")
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
    end
    GL.UpdateBadges()
end

GL.ShowAlert = showAlert

---------------------------------------------------------------------------
-- Attunement completed: tell the guild
---------------------------------------------------------------------------

-- Called after our own data was refreshed. An attunement that is newly complete is announced
-- once per character; what was already complete when the game started is only remembered.
function GL.CheckAttuneAnnounce()
    if not GL.db or not GL.me then return end
    local m = GL.members[GL.me]
    if not m or m.attune == nil then return end
    GL.db.attuneDone = GL.db.attuneDone or {}
    local quiet = GetTime() < (GL.attuneQuietUntil or 0)
    for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
        local key = GL.me .. "|" .. a.id
        if GL.IsAttuned(m, a.id) and not GL.db.attuneDone[key] then
            GL.db.attuneDone[key] = time()
            if not quiet and not GL.db.noAttuneAnnounce then
                local msg = ("%s has completed the %s attunement!"):format(GL.Short(GL.me), a.label)
                GL.Print(msg)
                if IsInGuild() then pcall(SendChatMessage, "[Guild Lockouts] " .. msg, "GUILD") end
            end
        end
    end
end

function GL.ToggleAttuneAnnounce()
    GL.db.noAttuneAnnounce = not GL.db.noAttuneAnnounce
    GL.Print("Attunement announcements to guild chat: "
        .. (GL.db.noAttuneAnnounce and "|cffff6060off|r" or "|cff40ff40on|r") .. ".")
end

-- Smallest first: if we log in 3 minutes before the start, only the "5 minutes" one counts.
local THRESHOLDS = { 300, 1800 }

local function checkReminders()
    if not GL.db or not GL.me or GL.db.noRemind then return end
    GL.db.reminded = GL.db.reminded or {}
    local done, now = GL.db.reminded, time()

    for id, ev in pairs(GL.events) do
        local mine = ev.roster[GL.MyRosterKey(ev) or GL.me]
        local left = ev.startAt and (ev.startAt - now)
        if mine and mine.status ~= "declined" and left and left > 0 then
            for _, t in ipairs(THRESHOLDS) do
                if left <= t then
                    if not done[id .. ":" .. t] then
                        for _, t2 in ipairs(THRESHOLDS) do
                            if t2 >= t then done[id .. ":" .. t2] = now end
                        end
                        local msg = ("%s starts in %d min (%s). Role: %s, status: %s.")
                            :format(ev.instance, math.ceil(left / 60), ev.when,
                                GL.db and (mine.role or "?") or "?", mine.status)
                        GL.Print(msg)
                        showAlert(msg)
                        pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
                    end
                    break
                end
            end
        end
    end
    for key, at in pairs(done) do -- forget old marks
        if now - at > 3 * 86400 then done[key] = nil end
    end
end

function GL.ToggleReminders()
    GL.db.noRemind = not GL.db.noRemind
    GL.Print("Event reminders " .. (GL.db.noRemind and "|cffff6060off|r" or "|cff40ff40on|r") .. ".")
end

local function checkAttendance()
    if not GL.db or not GL.me or not IsInGroup() then return end
    GL.db.attDone = GL.db.attDone or {}
    local now = time()
    for id, ev in pairs(GL.events) do
        if ev.owner == GL.me and ev.startAt and not GL.db.attDone[id]
            and now >= ev.startAt + 600 and now < ev.startAt + 6 * 3600 then
            GL.RecordAttendance(ev)
        end
    end
    for id, at in pairs(GL.db.attDone) do
        if now - at > 30 * 86400 then GL.db.attDone[id] = nil end
    end
end

local init = CreateFrame("Frame")
init:RegisterEvent("PLAYER_LOGIN")
init:SetScript("OnEvent", function()
    C_Timer.After(8, function()
        checkReminders()
        checkAttendance()
        C_Timer.NewTicker(30, function()
            checkReminders()
            checkAttendance()
        end)
    end)
    GL.InitMinimap()
end)

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local mmButton

local function placeMinimap()
    if not mmButton then return end
    local angle = math.rad((GL.db.minimap and GL.db.minimap.angle) or 215)
    local r = Minimap:GetWidth() / 2 + 6
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function GL.InitMinimap()
    GL.db.minimap = GL.db.minimap or { angle = 215, hide = false }
    if not mmButton then
        mmButton = CreateFrame("Button", "GuildLockoutsMinimapButton", Minimap)
        mmButton:SetSize(31, 31)
        mmButton:SetFrameStrata("MEDIUM")
        mmButton:SetFrameLevel(8)
        mmButton:RegisterForClicks("LeftButtonUp")
        mmButton:RegisterForDrag("LeftButton")

        local icon = mmButton:CreateTexture(nil, "BACKGROUND")
        icon:SetSize(20, 20)
        icon:SetPoint("CENTER", 0, 0)
        icon:SetTexture("Interface\\Icons\\INV_Scroll_11")
        local border = mmButton:CreateTexture(nil, "OVERLAY")
        border:SetSize(53, 53)
        border:SetPoint("TOPLEFT")
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        mmButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

        mmButton:SetScript("OnClick", function() GL.Toggle() end)
        mmButton:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine("Guild Lockouts", 1, 0.82, 0.1)
            local now = time()

            -- next event
            local nextEv
            for _, ev in pairs(GL.events) do
                if ev.startAt and ev.startAt > now and (not nextEv or ev.startAt < nextEv.startAt) then nextEv = ev end
            end
            if nextEv then
                GameTooltip:AddLine("Next event: " .. nextEv.instance .. ", " .. nextEv.when
                    .. (GL.FmtIn and ("  (" .. GL.FmtIn(nextEv.startAt) .. ")") or ""), 1, 1, 1)
                local mine = nextEv.roster[GL.MyRosterKey(nextEv) or GL.me]
                if mine then
                    GameTooltip:AddLine(("You are signed up as %s (%s)."):format(mine.role or "?", mine.status), 0.4, 1, 0.4)
                elseif nextEv.owner ~= GL.me then
                    GameTooltip:AddLine("You have not signed up yet.", 1, 0.63, 0.25)
                end
            else
                GameTooltip:AddLine("No upcoming event.", 0.6, 0.6, 0.6)
            end

            -- waiting requests and new events
            local pending = GL.PendingWhispers and GL.PendingWhispers() or 0
            if pending > 0 then
                GameTooltip:AddLine(pending .. " whisper request" .. (pending > 1 and "s" or "") .. " waiting.", 0.4, 1, 0.4)
            end
            local unseen = 0
            for id in pairs(GL.db.unseen or {}) do if GL.events[id] then unseen = unseen + 1 end end
            if unseen > 0 then
                GameTooltip:AddLine(unseen .. " new event" .. (unseen > 1 and "s" or "") .. " you have not looked at.", 0.4, 1, 0.4)
            end

            -- your next lockout reset
            local me = GL.members[GL.me]
            local soon
            for _, l in ipairs(me and me.lockouts or {}) do
                if l.resetAt > now and (not soon or l.resetAt < soon.resetAt) then soon = l end
            end
            if soon then
                GameTooltip:AddLine("Your next reset: " .. soon.name .. (GL.FmtIn and (" " .. GL.FmtIn(soon.resetAt)) or ""), 1, 1, 1)
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: open or close. Drag: move.", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        mmButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        mmButton:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local cx, cy = Minimap:GetCenter()
                local mx, my = GetCursorPosition()
                local scale = Minimap:GetEffectiveScale()
                mx, my = mx / scale, my / scale
                local atan = math.atan2 or math.atan
                GL.db.minimap.angle = math.deg(atan(my - cy, mx - cx))
                placeMinimap()
            end)
        end)
        mmButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    end
    mmButton:SetShown(not GL.db.minimap.hide)
    placeMinimap()
end

function GL.ToggleMinimap()
    GL.db.minimap.hide = not GL.db.minimap.hide
    mmButton:SetShown(not GL.db.minimap.hide)
    GL.Print("Minimap button " .. (GL.db.minimap.hide and "hidden" or "shown") .. ". Use /glk minimap to toggle.")
end

---------------------------------------------------------------------------
-- Sharing the add-on, version check
---------------------------------------------------------------------------

-- Fixed download link; change it here, not in game.
GL.SHARE_URL = "https://github.com/adrenomicon/guild-lockouts/releases"

local shareFrame

function GL.ShowShare()
    if not shareFrame then
        local f = CreateFrame("Frame", "GuildLockoutsShare", UIParent, "BackdropTemplate")
        f:SetSize(460, 230)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true)
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        f:SetBackdropColor(0.07, 0.06, 0.05, 0.98)
        f:SetBackdropBorderColor(1, 0.82, 0.1, 1)
        tinsert(UISpecialFrames, "GuildLockoutsShare")

        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText("Share Guild Lockouts")

        f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.info:SetPoint("TOPLEFT", 16, -44)
        f.info:SetWidth(428)
        f.info:SetJustifyH("LEFT")

        f.box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        f.box:SetSize(410, 20)
        f.box:SetPoint("TOPLEFT", 22, -112)
        f.box:SetAutoFocus(false)
        f.box:SetScript("OnEscapePressed", f.box.ClearFocus)
        f.box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        f.box:SetScript("OnTextChanged", function(self, user)
            if user and f.url then self:SetText(f.url); self:HighlightText() end -- read only
        end)

        f.how = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        f.how:SetPoint("TOPLEFT", 16, -146)
        f.how:SetWidth(428)
        f.how:SetJustifyH("LEFT")
        f.how:SetText("Install: unzip so the folder GuildLockouts sits in World of Warcraft\\_forever_\\Interface\\AddOns\\, then /reload.")

        f.post = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.post:SetSize(150, 22)
        f.post:SetPoint("BOTTOMLEFT", 16, 14)
        f.post:SetText("Post to guild chat")
        f.post:SetScript("OnClick", function()
            if f.url and IsInGuild() then
                SendChatMessage("Guild Lockouts add-on (v" .. GL.VERSION .. "): " .. f.url, "GUILD")
            end
        end)

        local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        close:SetSize(100, 22)
        close:SetPoint("BOTTOMRIGHT", -14, 14)
        close:SetText("Close")
        close:SetScript("OnClick", function() f:Hide() end)
        shareFrame = f
    end

    local url = GL.SHARE_URL
    shareFrame.url = url
    shareFrame.info:SetText("Copy this link (Ctrl+C) and send it to guildmates, or post it in guild chat. Everyone needs the same version for all data to show.")
    shareFrame.box:SetText(url)
    shareFrame.post:Show()
    shareFrame:Show()
end

-- Tell the user once per session when somebody runs a newer version.
local function vnum(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)")
    return a and (tonumber(a) * 1e6 + tonumber(b) * 1e3 + tonumber(c)) or 0
end

local baseS = GL.handlers.S
GL.handlers.S = function(sender, t, ch)
    baseS(sender, t, ch)
    if not GL.newerNotified and vnum(t[2]) > vnum(GL.VERSION) then
        GL.newerNotified = true
        GL.newerVersion = t[2]
        GL.Print(("A guildmate runs a newer version (%s, you have %s). Press Share in the add-on window or ask for the download link."):format(t[2], GL.VERSION))
    end
end
