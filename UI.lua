local ADDON, GL = ...

local ROW_H, ROW_W = 28, 640
local mode = "lockouts"
local frame, content, scroll, guildBar, classBtn, classMenu, levelCheck, levelLabel
local savedBtn, groupSavedBtn, savedMenu
local pageTitle, pageDesc, newEventBtn, searchBox, infoPanel, raidPanel, whisperBar, playerBar, postIssuesBtn, srBar, wishBar
local guildHeaderBtns = {}
local layoutGuildBar -- defined with the Guild columns further down
local rows = {}

-- Shell layout (pixels)
local HEADER_H, TAB_H, SIDE_W, BOTTOM_H = 50, 30, 170, 34

-- Sidebar / tab state shared with render()
local tabs, sidePanels, navItems = {}, {}, {}
local sideCounts = {}          -- sideCounts.lockouts / .events = { key = count }
local lockoutKind = "all"      -- all | raid | dungeon
local eventView = "all"        -- all | mine | signed
local whisperView = "requests" -- requests | all | pending
local playerView = "all"       -- all | rated | invite | decline | recent
local wishView = "all"           -- all | mine | others | missing | got
local itemSource               -- "Boss, Dungeon" of an item id (defined with the item suggestions)
local lootView, lootQ = "log", 2   -- log | players ; lowest quality shown (2 = green)
local whisperOpen = {}         -- [player key] = true: conversation unfolded
local searchText = ""          -- lower-case; matches any visible text on every tab

---------------------------------------------------------------------------
-- Theme: dark brown panels, gold accents
---------------------------------------------------------------------------

local WHITE = "Interface\\Buttons\\WHITE8X8"
local T = {
    bg     = { 0.055, 0.047, 0.042, 0.97 },
    header = { 0.095, 0.078, 0.060, 1 },
    side   = { 0.072, 0.060, 0.050, 1 },
    btn    = { 0.135, 0.112, 0.088, 1 },
    hover  = { 0.215, 0.175, 0.100, 1 },
    active = { 0.270, 0.215, 0.085, 1 },
    line   = { 0.420, 0.330, 0.150, 1 },
    gold   = { 1.000, 0.820, 0.100, 1 },
    text   = { 0.850, 0.830, 0.780, 1 },
}

-- "Classic look": the game's own tooltip / panel button / tab artwork instead of flat colours.
-- Chosen in the Info tab; applied when the window is built (needs a /reload to switch).
local classic, INSET = false, 1
local CLASSIC_EDGE = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local PANEL_BTN = "Interface\\Buttons\\UI-Panel-Button-"

local function flatBackdrop(f, bg, border)
    if not f.SetBackdrop then return end -- the game's own input boxes draw themselves
    if classic then
        f:SetBackdrop(CLASSIC_EDGE)
        f:SetBackdropColor(bg[1], bg[2], bg[3], math.max(bg[4] or 1, 0.9))
        f:SetBackdropBorderColor(unpack(border))
        return
    end
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(unpack(bg))
    f:SetBackdropBorderColor(unpack(border))
end

-- A small down arrow on the right of a button, so it is clear that it opens a list.
local function dropdownArrow(btn)
    local arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface/ChatFrame/UI-ChatIcon-ScrollDown-Up")
    arrow:SetSize(18, 18)
    arrow:SetPoint("RIGHT", btn, "RIGHT", -3, -1)
    btn.arrow = arrow
    return btn
end

-- Edit box: flat style, or the game's own input box in the Classic look.
local function newEditBox(parent)
    if classic then
        local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        e:SetAutoFocus(false)
        -- No backdrop to colour; keep the focus-highlight calls of the flat style harmless.
        e.SetBackdropColor = function() end
        e.SetBackdropBorderColor = function() end
        return e
    end
    return CreateFrame("EditBox", nil, parent, "BackdropTemplate")
end

-- Flat button with a gold outline. Call :SetText / :SetSize on the result as usual.
-- :SetActive(true) shows it as selected.
local function flatButton(parent)
    -- Classic look: the game's own panel button, drawn and animated by the client.
    local b = CreateFrame("Button", nil, parent, classic and "UIPanelButtonTemplate" or "BackdropTemplate")
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetDisabledFontObject("GameFontDisableSmall")
    b.active = false
    if classic then
        function b:Paint() end
        function b:SetActive(on)
            self.active = on and true or false
            if self.active then self:LockHighlight() else self:UnlockHighlight() end
        end
        return b
    end
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    function b:Paint(hover)
        self:SetBackdropColor(unpack(self.active and T.active or (hover and T.hover or T.btn)))
        self:SetBackdropBorderColor(unpack(self.active and T.gold or T.line))
    end
    b:SetScript("OnEnter", function(self) self:Paint(true) end)
    b:SetScript("OnLeave", function(self) self:Paint(false) end)
    function b:SetActive(on)
        self.active = on and true or false
        self:Paint(self.IsMouseOver and self:IsMouseOver() or false)
    end
    b:Paint(false)
    return b
end

-- Tab with a gold underline when active.
local function makeTab(parent, label)
    local t = CreateFrame("Button", nil, parent)
    t:SetHeight(TAB_H)
    t.fs = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t.fs:SetPoint("CENTER", 0, 1)
    t.fs:SetText(label)
    t:SetWidth(t.fs:GetStringWidth() + 40)
    t.bg = t:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints()
    t.bg:SetColorTexture(0, 0, 0, 0)
    t.line = t:CreateTexture(nil, "OVERLAY")
    t.line:SetPoint("BOTTOMLEFT")
    t.line:SetPoint("BOTTOMRIGHT")
    t.line:SetHeight(2)
    t.line:SetColorTexture(unpack(T.gold))
    t.line:Hide()
    t:SetScript("OnEnter", function(self) if not self.on then self.bg:SetColorTexture(1, 0.82, 0.1, 0.07) end end)
    t:SetScript("OnLeave", function(self) if not self.on then self.bg:SetColorTexture(0, 0, 0, 0) end end)
    function t:SetActive(on)
        self.on = on and true or false
        self.line:SetShown(self.on)
        self.bg:SetColorTexture(1, 0.82, 0.1, self.on and 0.12 or 0)
        if self.on then self.fs:SetTextColor(unpack(T.gold)) else self.fs:SetTextColor(unpack(T.text)) end
    end
    if classic then
        t.tex = t:CreateTexture(nil, "BACKGROUND")
        t.tex:SetAllPoints()
        t.tex:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-InActiveTab")
        t.tex:SetTexCoord(0, 1, 1, 0) -- these tabs hang below a frame; ours sit on top, so flip them
        t:SetScript("OnEnter", nil)
        t:SetScript("OnLeave", nil)
        function t:SetActive(on)
            self.on = on and true or false
            -- Same artwork for every tab (the active one has a different size); the active tab is marked by colour.
            self.tex:SetVertexColor(self.on and 1 or 0.65, self.on and 1 or 0.65, self.on and 1 or 0.65)
            self.bg:SetColorTexture(0, 0, 0, 0)
            self.line:SetShown(self.on)
            if self.on then self.fs:SetTextColor(unpack(T.gold)) else self.fs:SetTextColor(unpack(T.text)) end
        end
    end
    t:SetActive(false)
    return t
end

-- Sidebar entry: label on the left, count on the right, gold bar when selected.
local function navItem(parent, label, y, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(24)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, y)
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -6, y)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0)
    b.bar = b:CreateTexture(nil, "OVERLAY")
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(2)
    b.bar:SetColorTexture(unpack(T.gold))
    b.bar:Hide()
    b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.fs:SetPoint("LEFT", 10, 0)
    b.fs:SetText(label)
    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.count:SetPoint("RIGHT", -8, 0)
    b:SetScript("OnEnter", function(self)
        if not self.on and not self.locked then self.bg:SetColorTexture(1, 0.82, 0.1, 0.07) end
    end)
    b:SetScript("OnLeave", function(self) if not self.on then self.bg:SetColorTexture(0, 0, 0, 0) end end)
    b:SetScript("OnClick", onClick)
    function b:SetActive(on)
        self.on = on and true or false
        self.bar:SetShown(self.on)
        self.bg:SetColorTexture(1, 0.82, 0.1, self.on and 0.14 or 0)
        if self.locked then self.fs:SetTextColor(0.42, 0.39, 0.34)
        elseif self.on then self.fs:SetTextColor(unpack(T.gold))
        else self.fs:SetTextColor(unpack(T.text)) end
    end
    -- Shown but not usable (e.g. a raid whose requirements aren't known yet).
    function b:SetLocked(note)
        self.locked = true
        self:Disable()
        self.count:SetText(note or "")
        self:SetActive(false)
    end
    b:SetActive(false)
    return b
end

-- Text used for search: strip color codes, lower case.
local function plain(s)
    local t = tostring(s or "")
    t = t:gsub("|c%x%x%x%x%x%x%x%x", "")
    t = t:gsub("|r", "")
    return t:lower()
end

local ROLE_LABEL = { TANK = "Tank", HEALER = "Healer", DPS = "DPS" }
local STATUS_COLOR = { accepted = "ff40ff40", signed = "ffffff40", standby = "ffffa040", declined = "ffff4040" }
local STATUS_ORDER = { accepted = 1, signed = 2, standby = 3, declined = 4 }

local function colorClass(class, text)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return text end
    return ("|cff%02x%02x%02x%s|r"):format(c.r * 255, c.g * 255, c.b * 255, text)
end

-- The class icon the client already has (the group finder's), as inline text. "" if missing.
local function classIcon(class, size)
    if not class or not CreateAtlasMarkup then return "" end
    local atlas = "groupfinder-icon-class-" .. class:lower()
    if C_Texture and C_Texture.GetAtlasInfo and not C_Texture.GetAtlasInfo(atlas) then return "" end
    size = size or 26
    return CreateAtlasMarkup(atlas, size, size) .. " "
end

-- Tank / healer / damage icons the client already has (the group finder's), or nil.
local ROLE_ATLAS = { TANK = "tank", HEALER = "heal", DPS = "dps" }
local function roleIcon(role, size)
    local key = ROLE_ATLAS[role or ""]
    if not key or not CreateAtlasMarkup then return nil end
    size = size or 26
    for _, kind in ipairs({ "large", "micro" }) do
        local atlas = "groupfinder-icon-role-" .. kind .. "-" .. key
        if not (C_Texture and C_Texture.GetAtlasInfo) or C_Texture.GetAtlasInfo(atlas) then
            return CreateAtlasMarkup(atlas, size, size)
        end
    end
end

-- Classic look: pop up the client's own menu under a button. entries = { label, selected, onClick }.
-- Returns false (so the caller draws its own menu) when that is not possible.
local function popupMenu(anchor, entries)
    if not (classic and MenuUtil and MenuUtil.CreateContextMenu) then return false end
    return (pcall(function()
        MenuUtil.CreateContextMenu(anchor, function(_, root)
            for _, e in ipairs(entries) do
                root:CreateRadio(e.label, function() return e.selected end, function() e.onClick() end)
            end
        end)
    end))
end

local function className(class)
    local names = LOCALIZED_CLASS_NAMES_MALE or {}
    return names[class] or class or "?"
end

local function fmtReset(t)
    local left = t - time()
    local d = math.floor(left / 86400)
    local h = math.floor((left % 86400) / 3600)
    return ("%s (in %dd %dh)"):format(date("%a %b %d %H:%M", t), d, h)
end

---------------------------------------------------------------------------
-- Row descriptors
---------------------------------------------------------------------------

local function memberRow(key, m, extra)
    local heard = m.seen and m.seen >= GL.loginTime -- we received data from them this session
    local online = (key == GL.me) and "|cff40ff40you|r"
        or heard and "|cff40ff40online|r"
        or "|cff808080cached|r"
    return {
        cols = {
            classIcon(m.class) .. colorClass(m.class, GL.Short(key)),
            colorClass(m.class, className(m.class)),
            roleIcon(m.role or "DPS") or ROLE_LABEL[m.role] or "DPS",
            tostring(m.ilvl or 0),
            extra or online,
        },
        w = { 170, 90, 60, 50, 120 },
        -- Only people we've heard from this session are online; you can't invite yourself.
        buttons = (not GL.IsMe(key) and heard)
            and { { "Invite", function() GL.InvitePlayer(key) end, 54 } } or nil,
    }
end

local function buildLockoutRows()
    local out = {}
    local all = GL.GetClusters()
    local nRaid, nDungeon = 0, 0
    local clusters = {}
    for _, c in ipairs(all) do
        if c.isRaid then nRaid = nRaid + 1 else nDungeon = nDungeon + 1 end
        if lockoutKind == "all" or (lockoutKind == "raid") == c.isRaid then clusters[#clusters + 1] = c end
    end
    sideCounts.lockouts = { all = #all, raid = nRaid, dungeon = nDungeon }

    if #clusters == 0 then
        out[1] = { cols = { "|cff808080No lockout data" .. (#all > 0 and " for this filter" or " yet")
            .. ". Guild members need this add-on installed; click Refresh. You can also create an event without lockouts on the Events tab.|r" }, w = { 620 } }
        return out
    end
    for _, c in ipairs(clusters) do
        local label = c.instance .. (c.max > 0 and (" (" .. c.max .. ")") or "")
        out[#out + 1] = {
            cols = { "|cffffd100" .. label .. "|r", "Resets " .. fmtReset(c.resetAt), #c.members .. " saved" },
            w = { 200, 240, 70 },
            header = true,
            groupStart = true,
            buttons = {
                { "New event", function()
                    GL.ShowNewEvent(c.instance, c.resetAt)
                end },
            },
        }
        local sum, cnt = 0, 0
        table.sort(c.members, function(a, b) return GL.Short(a.key) < GL.Short(b.key) end)
        for _, e in ipairs(c.members) do
            out[#out + 1] = memberRow(e.key, e.m, e.l.prog ~= "" and ("cleared " .. e.l.prog) or nil)
            sum, cnt = sum + (e.m.ilvl or 0), cnt + 1
        end
    end
    return out
end

local function buildEventRows()
    local out = {}
    local list, nAll, nMine, nSigned = {}, 0, 0, 0
    for _, ev in pairs(GL.events) do
        local isOwner = ev.owner == GL.me
        local signed = (not isOwner) and GL.MyRosterKey(ev) ~= nil
        nAll = nAll + 1
        if isOwner then nMine = nMine + 1 end
        if signed then nSigned = nSigned + 1 end
        if eventView == "all" or (eventView == "mine" and isOwner) or (eventView == "signed" and signed) then
            list[#list + 1] = ev
        end
    end
    sideCounts.events = { all = nAll, mine = nMine, signed = nSigned }
    table.sort(list, function(a, b) return (a.startAt or a.resetAt) < (b.startAt or b.resetAt) end)

    if #list == 0 then
        out[1] = { cols = { "|cff808080No events" .. (nAll > 0 and " in this view" or " yet")
            .. ". Click New event (top right) to organize a raid or dungeon run.|r" }, w = { 600 } }
        return out
    end

    for _, ev in ipairs(list) do
        local mine = ev.roster[GL.MyRosterKey(ev) or GL.me]
        local isOwner = ev.owner == GL.me

        local buttons
        if isOwner then
            buttons = { { "Post guild", function() GL.PostEvent(ev, "GUILD") end } }
            if IsInGroup() then
                buttons[#buttons + 1] = { "Post group", function() GL.PostEvent(ev, "GROUP") end }
            end
            buttons[#buttons + 1] = { "Invite", function() GL.InviteAccepted(ev) end }
            buttons[#buttons + 1] = { "Cancel", function() GL.CancelEvent(ev) end }
        elseif mine then
            buttons = { { "Withdraw", function() GL.Withdraw(ev) end } }
        else
            buttons = {
                { "Tank", function() GL.SignUp(ev, "TANK") end },
                { "Healer", function() GL.SignUp(ev, "HEALER") end },
                { "DPS", function() GL.SignUp(ev, "DPS") end },
            }
        end
        out[#out + 1] = {
            cols = {
                "|cffffd100" .. ev.instance .. "|r  " .. ev.when
                    .. (ev.startAt and ("  |cff808080(" .. GL.FmtIn(ev.startAt) .. ")|r") or ""),
            },
            w = { 380 },
            header = true,
            groupStart = true,
            buttons = buttons,
        }

        local roster, counts, nAcc, ilvlSum = {}, { TANK = 0, HEALER = 0, DPS = 0 }, 0, 0
        for player, r in pairs(ev.roster) do
            roster[#roster + 1] = { player = player, r = r }
            if r.status == "accepted" then
                counts[r.role] = (counts[r.role] or 0) + 1
                nAcc = nAcc + 1
                local m = GL.FindMember(player)
                ilvlSum = ilvlSum + (m and m.ilvl or 0)
            end
        end
        out[#out + 1] = {
            cols = {
                "    Organizer: " .. GL.Short(ev.owner),
                ev.manual and "" or ("Lockout resets " .. fmtReset(ev.resetAt)),
                ("Accepted %d  (%dT %dH %dD)  avg ilvl %d"):format(
                    nAcc, counts.TANK, counts.HEALER, counts.DPS, nAcc > 0 and math.floor(ilvlSum / nAcc) or 0),
            },
            w = { 150, 210, 270 },
        }
        for _, text in ipairs(GL.EventWarnings(ev, isOwner)) do
            out[#out + 1] = { cols = { "    |cffffa040! " .. text .. "|r" }, w = { 640 } }
        end

        table.sort(roster, function(a, b)
            local oa, ob = STATUS_ORDER[a.r.status] or 9, STATUS_ORDER[b.r.status] or 9
            if oa ~= ob then return oa < ob end
            return a.player < b.player
        end)
        -- Column headers for the signed-up players of this event.
        local EW = { 130, 64, 30, 44, 40, 44, 70, 72 }
        local hdr = {}
        local names = { "       Name", "Class", "Lv", "Role", "iLvl", "GS", "Status" }
        if isOwner then names[#names + 1] = "Attendance" end
        for i, h in ipairs(names) do hdr[i] = "|cffffd100" .. h .. "|r" end
        out[#out + 1] = { cols = hdr, w = EW, header = true }

        local unknown = "|cff808080?|r"
        for _, e in ipairs(roster) do
            local player = e.player
            local m = GL.FindMember(player)
            local heard = m and m.seen and m.seen >= GL.loginTime
            local class = m and m.class
            local short = GL.Short(player)
            local lvl = m and m.level and m.level > 0 and m.level or nil
            local gs = (m and (m.gs or 0) > 0 and m.gs) or GL.SeenGS(player)
            local row = {
                cols = {
                    classIcon(class) .. (class and colorClass(class, short) or short),
                    class and colorClass(class, className(class)) or unknown,
                    lvl and ((lvl >= GL.RAID_LEVEL) and tostring(lvl) or ("|cffff6060" .. lvl .. "|r")) or unknown,
                    roleIcon(e.r.role) or ROLE_LABEL[e.r.role] or unknown,
                    (m and (m.ilvl or 0) > 0) and tostring(m.ilvl) or unknown,
                    gs and (GL.GSBelowMin(gs) and ("|cffff4040" .. gs .. "|r") or tostring(gs)) or unknown,
                    "|c" .. (STATUS_COLOR[e.r.status] or "ffffffff") .. e.r.status .. "|r",
                },
                w = EW,
            }
            if isOwner then
                local att = GL.AttendanceText(player)
                row.cols[8] = att and ("|cff808080came " .. att .. "|r") or ""
                row.buttons = {
                    -- The button of the current status is greyed out (4th value = disabled).
                    { "Accept", function() GL.SetStatus(ev, player, "accepted") end, 52, e.r.status == "accepted" },
                    { "Standby", function() GL.SetStatus(ev, player, "standby") end, 58, e.r.status == "standby" },
                    { "Decline", function() GL.SetStatus(ev, player, "declined") end, 54, e.r.status == "declined" },
                }
            elseif heard and not GL.IsMe(player) then
                row.buttons = { { "Invite", function() GL.InvitePlayer(player) end, 54 } }
            end
            out[#out + 1] = row
        end
        out[#out + 1] = { cols = { "" }, w = { 10 } }
    end
    return out
end

-- Guild tab state: column sort and class filter.
local guildSort = { key = "online", asc = true } -- for "online", asc = online first
local guildClass = nil                            -- class file name or nil for all
local guildLevelOnly = false                      -- only characters at GL.RAID_LEVEL or above
local guildHideOffline = false                    -- hide members who are offline
local guildSaved = nil                             -- raid name the member must be saved to, or nil
local guildAttune = nil                          -- attunement id (e.g. "ONY") or nil for any
local attuneItems = {}                            -- sidebar entries: Any, Onyxia, Ragnaros, BWL

-- Role the player picked (Tank/Healer/DPS). "?" = no add-on data from that player.
local ROLE_RANK = { TANK = 1, HEALER = 2, DPS = 3 }
local ROLE_COLOR = { TANK = "ff6fa8ff", HEALER = "ff40ff40", DPS = "ffff8040" }
local function roleText(m)
    if not m or not m.role then return "|cff808080?|r", 9 end
    return roleIcon(m.role) or ("|c" .. (ROLE_COLOR[m.role] or "ffffffff") .. (ROLE_LABEL[m.role] or m.role) .. "|r"),
        ROLE_RANK[m.role] or 9
end

-- Attunement as shown in the list. "?" = we have no data from that player.
local function attuneText(m)
    if not m or m.attune == nil then return "|cff808080?|r", -1 end
    local parts = {}
    for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
        if GL.IsAttuned(m, a.id) then parts[#parts + 1] = a.short end
    end
    if #parts == 0 then return "|cffff6060none|r", 0 end
    return "|cff40ff40" .. table.concat(parts, " ") .. "|r", #parts
end

-- Lockouts as shown in the list, plus how many there are (-1 = unknown, no add-on).
local function savedText(m)
    if not m then return "|cff808080?|r", -1 end
    local list = m.lockouts or {}
    if #list == 0 then return "|cff808080none|r", 0 end
    local parts = {}
    for _, l in ipairs(list) do
        local left = l.resetAt - time()
        parts[#parts + 1] = ("%s (%dd%dh)"):format(
            l.name, math.floor(left / 86400), math.floor((left % 86400) / 3600))
    end
    return table.concat(parts, ", "), #list
end

local function guildLess(a, b)
    local av, bv
    local k = guildSort.key
    if k == "name" then av, bv = GL.Short(a.key):lower(), GL.Short(b.key):lower()
    elseif k == "class" then av, bv = a.classLoc or "", b.classLoc or ""
    elseif k == "role" then av, bv = a.roleN or 9, b.roleN or 9
    elseif k == "level" then av, bv = a.level or 0, b.level or 0
    elseif k == "ilvl" then av, bv = a.ilvl or -1, b.ilvl or -1
    elseif k == "gs" then av, bv = a.gs or -1, b.gs or -1
    elseif k == "attune" then av, bv = a.attuneN or -1, b.attuneN or -1
    elseif k == "saved" then av, bv = a.savedN or -1, b.savedN or -1
    elseif k == "online" then av, bv = a.online and 0 or 1, b.online and 0 or 1
    else av, bv = (a.zone or ""):lower(), (b.zone or ""):lower() end
    if av ~= bv then
        if guildSort.asc then return av < bv else return av > bv end
    end
    return GL.Short(a.key):lower() < GL.Short(b.key):lower()
end

-- Guild roster members we have never heard from (no add-on, or never online with it).
local function buildGuildRows()
    local out = {}
    if not IsInGuild() then
        out[1] = { cols = { "You are not in a guild." }, w = { 620 } }
        return out
    end

    local missing, have, missingOnline, total = {}, {}, 0, 0
    for i = 1, (GetNumGuildMembers() or 0) do
        local name, _, _, level, classDisplay, zone, _, _, isOnline, _, classFile = GetGuildRosterInfo(i)
        if name then
            total = total + 1
            local key = GL.Key(name)
            local m = GL.members[key]
            -- Level: trust the roster; fall back to what the player told us.
            local lvl = (level and level > 0) and level or (m and m.level) or 0
            local pass = (not guildClass or classFile == guildClass)
                and (not guildLevelOnly or lvl >= GL.RAID_LEVEL)
                and (not guildHideOffline or isOnline)
                and (not guildAttune or GL.IsAttuned(m, guildAttune))
                and (not guildSaved or GL.IsSavedTo(m, guildSaved))
            if pass then
                local e = {
                    key = key, level = lvl, class = classFile, classLoc = classDisplay,
                    zone = zone or "", online = isOnline and true or false,
                }
                if m and (m.ilvl or 0) > 0 then e.ilvl = m.ilvl end
                if m and (m.gs or 0) > 0 then e.gs = m.gs
                elseif GL.SeenGS(key) then e.gs = GL.SeenGS(key) end
                e.roleText, e.roleN = roleText(m)
                e.attuneText, e.attuneN = attuneText(m)
                e.savedText, e.savedN = savedText(m)
                if m then
                    have[#have + 1] = e
                else
                    missing[#missing + 1] = e
                    if isOnline then missingOnline = missingOnline + 1 end
                end
            end
        end
    end

    if total == 0 then
        out[1] = { cols = { "Guild roster not loaded yet. Click Refresh." }, w = { 620 } }
        return out
    end

    out[1] = {
        cols = {
            ("|cffffd100No add-on yet:|r %d members (%d online)"):format(#missing, missingOnline),
            ("Have it: %d"):format(#have),
        },
        w = { 330, 150 },
        header = true,
    }
    if #missing == 0 and #have == 0 then
        out[#out + 1] = { cols = { "No guild members match this filter." }, w = { 620 } }
        return out
    end

    local function addList(list)
        table.sort(list, guildLess)
        for _, e in ipairs(list) do
            out[#out + 1] = {
                cols = {
                    classIcon(e.class) .. colorClass(e.class, GL.Short(e.key)),
                    colorClass(e.class, e.classLoc or className(e.class)),
                    e.roleText,
                    tostring(e.level or "?"),
                    e.online and "|cff40ff40online|r" or "|cff808080offline|r",
                    e.ilvl and tostring(e.ilvl) or "|cff808080?|r",
                    e.gs and tostring(e.gs) or "|cff808080?|r",
                    e.attuneText,
                    e.zone,
                    e.savedText,
                },
                w = GL.GuildWidths(),
                -- Offline players can't be invited, and neither can you.
                buttons = (e.online and not GL.IsMe(e.key))
                    and { { "Invite", function() GL.InvitePlayer(e.key) end, 54 } } or nil,
            }
        end
    end

    addList(missing)
    if #have > 0 then
        out[#out + 1] = { cols = { "|cffffd100Has the add-on:|r " .. #have }, w = { 330 }, header = true }
        addList(have)
    end
    return out
end

-- Current party/raid, with the same details as the guild list so nobody has to be asked.
local ROLE_ORDER = { TANK = 1, HEALER = 2, DPS = 3 }

local function buildGroupRows()
    local out = {}
    local list = GL.GetGroupInfo()

    local raidable, withAddon, ilvlSum, ilvlN, gsSum, gsN, underMin, readyN = 0, 0, 0, 0, 0, 0, 0, 0
    local att = {}
    for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do att[a.id] = { 0, 0, 0 } end -- attuned, not, unknown
    for _, e in ipairs(list) do
        if e.level >= GL.RAID_LEVEL then raidable = raidable + 1 end
        if e.m then withAddon = withAddon + 1 end
        if e.ilvl then ilvlSum, ilvlN = ilvlSum + e.ilvl, ilvlN + 1 end
        if e.gs then gsSum, gsN = gsSum + e.gs, gsN + 1 end
        if GL.GSBelowMin(e.gs) then underMin = underMin + 1 end
        if #GL.Readiness(e, guildSaved) == 0 then readyN = readyN + 1 end
        for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
            local c = att[a.id]
            if not e.m or e.m.attune == nil then c[3] = c[3] + 1
            elseif GL.IsAttuned(e.m, a.id) then c[1] = c[1] + 1
            else c[2] = c[2] + 1 end
        end
    end

    local n = #list
    out[#out + 1] = {
        cols = {
            ("|cffffd100Group:|r %d players"):format(n),
            ("Level %d+: %d/%d"):format(GL.RAID_LEVEL, raidable, n),
            ("Add-on: %d/%d"):format(withAddon, n),
            ("Avg ilvl: %d"):format(ilvlN > 0 and math.floor(ilvlSum / ilvlN + 0.5) or 0),
            ("Avg GS: %d"):format(gsN > 0 and math.floor(gsSum / gsN + 0.5) or 0),
            ("Ready: |c%s%d/%d|r"):format(readyN == n and "ff40ff40" or "ffffa040", readyN, n),
            (GL.RaidDB().minGS or 0) > 0 and ("Under min GS: |cffff6060%d|r"):format(underMin) or nil,
        },
        w = { 120, 100, 85, 85, 85, 80, 110 },
        header = true,
    }
    for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
        local c = att[a.id]
        out[#out + 1] = {
            cols = { ("    %s: |cff40ff40%d attuned|r   |cffff6060%d not attuned|r   |cff808080%d unknown|r"):format(
                a.label, c[1], c[2], c[3]) },
            w = { 600 },
        }
    end
    if guildSaved then
        local nSaved, nFree, nUnknown = 0, 0, 0
        for _, e in ipairs(list) do
            if not e.m then nUnknown = nUnknown + 1
            elseif GL.IsSavedTo(e.m, guildSaved) then nSaved = nSaved + 1
            else nFree = nFree + 1 end
        end
        out[#out + 1] = {
            cols = { ("    %s: |cffff6060%d already saved|r   |cff40ff40%d free|r   |cff808080%d unknown|r"):format(
                guildSaved, nSaved, nFree, nUnknown) },
            w = { 600 },
        }
    end
    if not IsInGroup() then
        out[#out + 1] = { cols = { "|cff808080You are not in a group. Invite players and they will show up here.|r" }, w = { 600 } }
    end

    local hdr = {}
    for i, h in ipairs({ "Name", "Class", "Lv", "Role", "iLvl", "GS", "Attuned", "Saved to", "Ready", "Food", "Flask" }) do
        hdr[i] = "|cffffd100" .. h .. "|r"
    end
    -- Widths: the minimum fits the smallest window; a wider window gives the rest to Name and Saved to.
    local GW = { 100, 58, 30, 46, 38, 42, 58, 90, 78, 42, 42 }
    do
        local sum = 0
        for _, w in ipairs(GW) do sum = sum + w end
        local extra = math.max(0, ((scroll and scroll:GetWidth()) or 640) - 8 - 64 - sum)
        GW[1] = GW[1] + math.floor(extra * 0.4)
        GW[8] = GW[8] + math.floor(extra * 0.6)
    end
    out[#out + 1] = { cols = hdr, w = GW, header = true }

    table.sort(list, function(a, b)
        local ra, rb = ROLE_ORDER[a.role] or 9, ROLE_ORDER[b.role] or 9
        if ra ~= rb then return ra < rb end
        return GL.Short(a.key):lower() < GL.Short(b.key):lower()
    end)

    local unknown = "|cff808080?|r"
    for _, e in ipairs(list) do
        local name = classIcon(e.class) .. colorClass(e.class, GL.Short(e.key))
        if not e.online then name = name .. " |cff808080(off)|r" end

        local saved = unknown
        if e.m then
            if #(e.m.lockouts or {}) == 0 then
                saved = "|cff808080none|r"
            else
                local parts = {}
                for _, l in ipairs(e.m.lockouts) do
                    local left = l.resetAt - time()
                    parts[#parts + 1] = ("%s (%dd%dh)"):format(
                        l.name, math.floor(left / 86400), math.floor((left % 86400) / 3600))
                end
                saved = table.concat(parts, ", ")
            end
            -- With a raid picked in the sidebar, say clearly who can still enter it.
            if guildSaved then
                saved = (GL.IsSavedTo(e.m, guildSaved) and "|cffff6060SAVED|r  " or "|cff40ff40free|r  ") .. saved
            end
        end

        -- Ready for the raid picked under "Saved to": level, gear score, not saved, attuned.
        -- Food and flask / elixir: pass or fail as read from their buffs (? = too far to see).
        local PASS = "|TInterface/RaidFrame/ReadyCheck-Ready:18|t"
        local FAIL = "|TInterface/RaidFrame/ReadyCheck-NotReady:18|t"
        local bs = GL.BuffState(e.unit)
        local foodCell = bs and (bs.food and PASS or FAIL) or "|cff808080?|r"
        local flaskCell = bs and (bs.flask and PASS or FAIL) or "|cff808080?|r"
        local probs, unsure = GL.Readiness(e, guildSaved)
        local ready
        if #probs > 0 then ready = "|cffff6060" .. table.concat(probs, ", ") .. "|r"
        elseif unsure then ready = "|cffffa040OK?|r"
        else ready = "|cff40ff40OK|r" end

        out[#out + 1] = {
            cols = {
                name,
                colorClass(e.class, className(e.class)),
                e.level >= GL.RAID_LEVEL and tostring(e.level) or ("|cffff6060" .. e.level .. "|r"),
                roleIcon(e.role) or ROLE_LABEL[e.role] or unknown,
                e.ilvl and ((e.approx and "~" or "") .. e.ilvl) or unknown,
                e.gs and (GL.GSBelowMin(e.gs) and ("|cffff4040" .. (e.gsApprox and "~" or "") .. e.gs .. " !|r")
                    or ((e.gsApprox and "~" or "") .. e.gs)) or unknown,
                (attuneText(e.m)),
                saved,
                ready,
                foodCell,
                flaskCell,
            },
            w = GW,
            -- Under the minimum gear score: offer to remove them (asks first).
            buttons = (e.gs and GL.GSBelowMin(e.gs) and not GL.IsMe(e.key))
                and { { "Remove", function() GL.RemoveFromGroup(e) end, 56 } } or nil,
        }
    end

    out[#out + 1] = {
        cols = { "|cff808080? = no add-on, so lockouts/attunement are unknown. ~ = item level / gear score estimated by inspecting (needs range). Ready: OK? = not all checks possible.|r" },
        w = { 620 },
    }
    return out
end

-- Professions tab: everyone we have add-on data from, with skill levels.
local profFilter = nil   -- primary profession name or nil for all
local profItems = {}     -- sidebar entries

local function profSkill(m, name)
    for _, p in ipairs(m.profs or {}) do
        if p.name == name then return p end
    end
end

local function profText(m, kind)
    local parts = {}
    for _, p in ipairs(m.profs or {}) do
        if GL.PROF_KIND[p.name] == kind then
            local col = (p.rank >= p.max and p.max > 0) and "|cff40ff40" or "|cffffffff"
            if p.name == profFilter then col = "|cffffd100" end
            parts[#parts + 1] = ("%s %s%d|r|cff808080/%d|r"):format(p.name, col, p.rank, p.max)
        end
    end
    if #parts == 0 then return "|cff808080none|r" end
    return table.concat(parts, "   ")
end

local function buildProfRows()
    local list, noData = {}, 0
    for key, m in pairs(GL.members) do
        if GL.IsMe(key) and key ~= GL.me then
            -- our own echo under a differently spelled name; we're listed once already
        elseif m.profs == nil then
            noData = noData + 1
        elseif not profFilter or profSkill(m, profFilter) then
            list[#list + 1] = { key = key, m = m }
        end
    end
    table.sort(list, function(a, b)
        if profFilter then
            local ra, rb = profSkill(a.m, profFilter).rank, profSkill(b.m, profFilter).rank
            if ra ~= rb then return ra > rb end
        end
        return GL.Short(a.key):lower() < GL.Short(b.key):lower()
    end)

    local out = {}
    out[1] = {
        cols = {
            ("|cffffd100%s:|r %d players"):format(profFilter or "Professions", #list),
            noData > 0 and ("|cff808080%d without profession data (old add-on version)|r"):format(noData) or "",
        },
        w = { 230, 340 },
        header = true,
    }
    out[2] = {
        cols = { "|cffffd100Name|r", "|cffffd100Class|r", "|cffffd100Primary|r", "|cffffd100Secondary|r" },
        w = { 125, 70, 250, 340 },
        header = true,
    }
    if #list == 0 then
        out[#out + 1] = { cols = { "|cff808080Nobody with the add-on has this profession yet.|r" }, w = { 600 } }
        return out
    end
    for _, e in ipairs(list) do
        out[#out + 1] = {
            cols = {
                classIcon(e.m.class) .. colorClass(e.m.class, GL.Short(e.key)),
                colorClass(e.m.class, className(e.m.class)),
                profText(e.m, "primary"),
                profText(e.m, "secondary"),
            },
            w = { 125, 70, 250, 340 },
        }
    end
    return out
end

---------------------------------------------------------------------------
-- Row pool + rendering
---------------------------------------------------------------------------

local function getRow(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.cols = {}
    for c = 1, 12 do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        row.cols[c] = fs
    end
    -- An invisible hot spot over an item column: shows the item's tooltip (rows that ask for it).
    row.tip = CreateFrame("Button", nil, row)
    row.tip:SetHeight(ROW_H)
    row.tip:Hide()
    row.tip:SetScript("OnEnter", function(self)
        if not self.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.item.link then
            GameTooltip:SetHyperlink(self.item.link)
        elseif self.item.id then
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(self.item.id) end
            GameTooltip:SetHyperlink("item:" .. self.item.id)
        end
        GameTooltip:Show()
    end)
    row.tip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Three clickable rating stars (only used by rows that ask for them, e.g. the Players tab).
    row.stars = {}
    function row.paintStars(n)
        for i = 1, 3 do row.stars[i].full:SetShown(i <= n) end
    end
    for i = 1, 3 do
        local b = CreateFrame("Button", nil, row)
        b:SetSize(20, 20)
        b.empty = b:CreateTexture(nil, "BACKGROUND")
        b.empty:SetAllPoints()
        pcall(b.empty.SetAtlas, b.empty, "auctionhouse-icon-favorite-off")
        b.full = b:CreateTexture(nil, "OVERLAY")
        b.full:SetAllPoints()
        pcall(b.full.SetAtlas, b.full, "auctionhouse-icon-favorite")
        b:SetScript("OnEnter", function(self)
            row.paintStars(i)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(i .. (i == 1 and " star" or " stars"), 1, 0.82, 0.1)
            GameTooltip:AddLine("Click to rate. Click your current rating again to clear it.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function()
            row.paintStars(row.starRating or 0)
            GameTooltip:Hide()
        end)
        b:SetScript("OnClick", function() if row.starClick then row.starClick(i) end end)
        b:Hide()
        row.stars[i] = b
    end
    row.btns = {}
    for b = 1, 5 do
        local btn = flatButton(row)
        btn:SetSize(66, 18)
        btn:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        row.btns[b] = btn
    end
    rows[i] = row
    return row
end

-- Search matches any text on the row. Rows are filtered one by one, except in tabs that
-- group rows under a header (groupStart): a group stays whole if any of its rows match.
local function applySearch(list)
    if searchText == "" then return list end
    local function rowHit(d)
        for _, c in ipairs(d.cols) do
            if plain(c):find(searchText, 1, true) then return true end
        end
        return false
    end

    local out, group, groupHit = {}, nil, false
    local function flush()
        if group and groupHit then
            for _, d in ipairs(group) do out[#out + 1] = d end
        end
        group, groupHit = nil, false
    end
    for _, d in ipairs(list) do
        if d.groupStart then
            flush()
            group = { d }
            groupHit = rowHit(d)
        elseif group then
            group[#group + 1] = d
            if rowHit(d) then groupHit = true end
        elseif d.header or rowHit(d) then
            out[#out + 1] = d -- column headers / section headers always stay
        end
    end
    flush()

    local hits = 0
    for _, d in ipairs(out) do if not d.header then hits = hits + 1 end end
    if hits == 0 then
        out[#out + 1] = { cols = { "|cff808080No matches for \"" .. searchText .. "\".|r" }, w = { 600 } }
    end
    return out
end

-- "Events (2)" in green on the tab while there are events you haven't looked at yet.
function GL.UpdateBadges()
    local t = tabs.events
    if not t then return end
    local n = 0
    for id in pairs(GL.db and GL.db.unseen or {}) do
        if GL.events[id] then n = n + 1 end
    end
    if n > 0 then
        t.fs:SetText(("Events |cff40ff40(%d new)|r"):format(n))
    else
        t.fs:SetText("Events")
    end
    if t.SetTabWidth then t:SetTabWidth(t.fs:GetStringWidth() + 40) else t:SetWidth(t.fs:GetStringWidth() + 40) end

    local wt = tabs.whispers
    if wt then
        local p = GL.PendingWhispers and GL.PendingWhispers() or 0
        wt.fs:SetText(p > 0 and ("Whispers |cff40ff40(%d)|r"):format(p) or "Whispers")
        if wt.SetTabWidth then wt:SetTabWidth(wt.fs:GetStringWidth() + 40) else wt:SetWidth(wt.fs:GetStringWidth() + 40) end
    end
end

local function ago(t)
    local d = time() - (t or 0)
    if d < 90 then return "just now" end
    if d < 5400 then return ("%d min ago"):format(d / 60) end
    if d < 2 * 86400 then return ("%d h ago"):format(d / 3600) end
    return ("%d days ago"):format(d / 86400)
end

function GL.RefreshInfo()
    if not infoPanel then return end
    local G, R = "|cff40ff40", "|r"
    local me = GL.members[GL.me]
    local className = UnitClass and (UnitClass("player")) or "?"
    local guildName = IsInGuild() and GetGuildInfo and GetGuildInfo("player") or nil
    local others, newest = 0, 0
    for k, m in pairs(GL.members) do
        if k ~= GL.me then
            others = others + 1
            if (m.seen or 0) > newest then newest = m.seen end
        end
    end
    local evs, mineEv = 0, 0
    for _, ev in pairs(GL.events) do
        evs = evs + 1
        if ev.owner == GL.me then mineEv = mineEv + 1 end
    end
    local version, build = "?", "?"
    if GetBuildInfo then version, build = GetBuildInfo() end
    local nInv, nDec, nRated = 0, 0, 0
    for _, p in pairs(GL.db.players or {}) do
        if p.list == "invite" then nInv = nInv + 1 elseif p.list == "decline" then nDec = nDec + 1 end
        if (p.rating or 0) > 0 then nRated = nRated + 1 end
    end
    local raidOn = GL.RaidDB().on
    local lines = {
        ("|cffffd21aGuild Lockouts %s|r  by adrenomicon"):format(GL.VERSION),
        GL.newerVersion and ("|cffff9020Newer version available: " .. GL.newerVersion .. "|r")
            or (G .. "You have the newest version seen so far" .. R),
        "",
        ("Character: %s, %s, level %s%s"):format(GL.Short(GL.me), className, tostring(UnitLevel("player")),
            me and me.role and (", " .. (ROLE_LABEL[me.role] or me.role)) or ""),
        ("Gear: ilvl %s, GS %s"):format(me and (me.ilvl or 0) > 0 and me.ilvl or "?", me and (me.gs or 0) > 0 and me.gs or "?"),
        "Guild: " .. (guildName and ("<" .. guildName .. ">") or "not in a guild"),
        ("Client: WoW Forever (%s, build %s)"):format(tostring(version), tostring(build)),
        "",
        ("Guildmates known: %s%d%s, last data %s"):format(G, others, R,
            newest > 0 and ago(newest) or "|cff808080never|r"),
        ("Events: %d known, %d organized by you"):format(evs, mineEv),
        ("Raid manager: %s   Pending whispers: %d"):format(
            raidOn and (G .. "ON" .. R) or "|cffff6060OFF|r", GL.PendingWhispers and GL.PendingWhispers() or 0),
        ("Player book: %d auto-invite, %d auto-decline, %d rated"):format(nInv, nDec, nRated),
        ("Reminders: %s   Minimap button: %s"):format(
            GL.db.noRemind and "|cffff6060off|r" or (G .. "on" .. R),
            (GL.db.minimap and GL.db.minimap.hide) and "|cffff6060hidden|r" or (G .. "shown" .. R)),
    }
    infoPanel.status:SetText(table.concat(lines, "\n"))
    infoPanel.urlBox:SetText(GL.SHARE_URL or "")
end

local function buildWhisperRows()
    local out = {}
    local all, pending, requests = GL.WhisperList(), 0, 0
    local list = {}
    for _, w in ipairs(all) do
        if w.request then requests = requests + 1 end
        local isPending = w.request and not w.status
        if isPending then pending = pending + 1 end
        if whisperView == "all" or (whisperView == "requests" and w.request)
            or (whisperView == "pending" and isPending) then
            list[#list + 1] = w
        end
    end
    sideCounts.whispers = { requests = requests, all = #all, pending = pending }

    if #list == 0 then
        out[1] = { cols = { "|cff808080No whispers here yet. Players who whisper \"inv\", \"raid\", \"spot\" and similar show up in this list, with Invite and Decline buttons.|r" }, w = { 600 } }
        return out
    end

    local function minutes(t)
        local d = time() - t
        if d < 60 then return "now" end
        if d < 3600 then return ("%dm"):format(d / 60) end
        return ("%dh"):format(d / 3600)
    end

    -- Widths: the message column takes whatever the window has left.
    local avail = ((scroll and scroll:GetWidth()) or 640) - 8 - 250
    local widths = { 36, 100, 130, math.max(150, avail - 36 - 100 - 130) }

    for _, w in ipairs(list) do
        local m = GL.members[w.key]
        local msgs = w.msgs
        if not msgs or #msgs == 0 then msgs = { { at = w.at, text = w.text } } end
        local open = whisperOpen[w.key]

        -- Third column: where they are (after Locate), else their gear.
        local info = "|cff808080-|r"
        if w.locating then info = "|cff808080looking up...|r"
        elseif w.zone then info = ("|cff80c0ffLv%s %s|r"):format(tostring(w.level or "?"), w.zone)
        elseif w.locFail then info = "|cff808080not found|r"
        elseif m and (m.gs or 0) > 0 then info = "GS " .. m.gs
        elseif GL.SeenGS(w.key) then info = "GS " .. GL.SeenGS(w.key)
        elseif m and (m.ilvl or 0) > 0 then info = "iLvl " .. m.ilvl end

        do -- how often they came to your events, if you have a record
            local pct, _, total = GL.Reliability(w.key)
            if pct and total >= 3 then
                local col = pct >= 90 and "|cff40ff40" or (pct >= 70 and "|cffffa040" or "|cffff6060")
                info = info .. "  " .. col .. pct .. "%|r"
            end
        end
        local prefix = w.status == "invited" and ("|cff40ff40[" .. (w.auto and "auto-" or "") .. "invited]|r ")
            or w.status == "declined" and ("|cffff6060[" .. (w.auto and "auto-" or "") .. "declined]|r ") or ""
        local who = GL.Short(w.sender)
        local buttons = {
            { "Locate", function() GL.WhisperLocate(w) end, 52 },
            { w.status == "invited" and "Re-invite" or "Invite", function() GL.WhisperInvite(w) end, 58 },
        }
        if w.status ~= "declined" then
            buttons[#buttons + 1] = { "Decline", function() GL.WhisperDecline(w) end, 54 }
        end
        if #msgs > 1 then
            buttons[#buttons + 1] = { (open and "- " or "+ ") .. #msgs, function()
                whisperOpen[w.key] = not whisperOpen[w.key] or nil
                GL.RequestRefresh()
            end, 38 }
        end
        buttons[#buttons + 1] = { "x", function() GL.WhisperRemove(w) end, 22 }

        out[#out + 1] = {
            cols = {
                "|cff808080" .. minutes(w.at) .. "|r",
                classIcon(w.class) .. (w.class and colorClass(w.class, who) or who),
                info,
                prefix .. msgs[#msgs].text,
            },
            w = widths,
            buttons = buttons,
        }
        -- Older messages of the same player, nested below.
        if open then
            for i = #msgs - 1, 1, -1 do
                out[#out + 1] = {
                    cols = { "", "|cff808080    " .. date("%H:%M", msgs[i].at) .. "|r", "", "|cffb0b0b0" .. msgs[i].text .. "|r" },
                    w = widths,
                }
            end
        end
    end
    return out
end

-- Loot tab: the log, newest first, or the totals per player.
local function buildLootRows()
    local out = {}
    local all = GL.LootList()
    local list = {}
    for _, e in ipairs(all) do
        if e.q >= lootQ then list[#list + 1] = e end
    end

    if lootView == "sr" then
        local sr = GL.SRList()
        local sorted = {}
        for _, e in ipairs(sr) do sorted[#sorted + 1] = e end
        table.sort(sorted, function(a, b)
            if a.player:lower() ~= b.player:lower() then return a.player:lower() < b.player:lower() end
            return a.name:lower() < b.name:lower()
        end)
        local hdr = {}
        for i, h in ipairs({ "Player", "Item reserved" }) do hdr[i] = "|cffffd100" .. h .. "|r" end
        out[#out + 1] = { cols = hdr, w = { 220, 420 }, header = true }
        if #sorted == 0 then
            out[#out + 1] = { cols = { "|cff808080No reserves yet. Type a player and an item above (shift-click an item into the item box), then press Add reserve.|r" }, w = { 640 } }
            return out
        end
        for _, e in ipairs(sorted) do
            local class = GL.ClassOf(e.player)
            -- The item in its quality colour (from the link, the stored quality, or the game's item data).
            local text = e.link
            if not text then
                local q = e.q
                if not q and e.id then
                    local api = (C_Item and C_Item.GetItemInfo) or GetItemInfo
                    local _, _, qq = api(e.id)
                    q = qq
                end
                text = (GL.QUALITY_COLOR[q or 0] or "|cffffffff") .. e.name .. "|r"
            end
            out[#out + 1] = {
                cols = { classIcon(class, 20) .. (class and colorClass(class, e.player) or e.player), text },
                w = { 220, 420 },
                tip = (e.id or e.link) and { x = 4 + 220, w = 300, id = e.id, link = e.link } or nil,
                buttons = { { "x", function() GL.SRRemove(e) end, 22 } },
            }
        end
        return out
    end

    if #list == 0 then
        out[1] = { cols = { "|cff808080No loot logged yet" .. (#all > 0 and " at this quality" or "") ..
            ". Items your group members receive (green or better) show up here while you are grouped.|r" }, w = { 600 } }
        return out
    end

    local function who(key)
        local class = GL.ClassOf(key)
        local name = GL.Short(key)
        return classIcon(class, 20) .. (class and colorClass(class, name) or name)
    end

    if lootView == "players" then
        local per = {}
        for _, e in ipairs(list) do
            local t = per[e.player] or { key = e.player, total = 0, epic = 0, rare = 0, green = 0 }
            per[e.player] = t
            t.total = t.total + e.n
            if e.q >= 4 then t.epic = t.epic + e.n elseif e.q == 3 then t.rare = t.rare + e.n else t.green = t.green + e.n end
        end
        local rows = {}
        for _, t in pairs(per) do rows[#rows + 1] = t end
        table.sort(rows, function(a, b)
            if a.epic ~= b.epic then return a.epic > b.epic end
            if a.total ~= b.total then return a.total > b.total end
            return a.key < b.key
        end)
        local hdr = {}
        for i, h in ipairs({ "Player", "Items", "Epic", "Rare", "Uncommon" }) do hdr[i] = "|cffffd100" .. h .. "|r" end
        out[#out + 1] = { cols = hdr, w = { 180, 60, 60, 60, 80 }, header = true }
        for _, t in ipairs(rows) do
            out[#out + 1] = {
                cols = { who(t.key), tostring(t.total), "|cffa335ee" .. t.epic .. "|r", "|cff0070dd" .. t.rare .. "|r",
                    "|cff1eff00" .. t.green .. "|r" },
                w = { 180, 60, 60, 60, 80 },
            }
        end
        return out
    end

    local hdr = {}
    for i, h in ipairs({ "Time", "Player", "Item", "Soft reserve" }) do hdr[i] = "|cffffd100" .. h .. "|r" end
    out[#out + 1] = { cols = hdr, w = { 70, 160, 300, 220 }, header = true }
    for i = #list, 1, -1 do
        local e = list[i]
        local stamp = (time() - e.at < 86400) and date("%H:%M", e.at) or date("%d.%m %H:%M", e.at)
        -- Was the item reserved, and did a reserving player get it?
        local reserved = ""
        local names = GL.SRMatch(e.id, e.link:match("%[(.-)%]"))
        if #names > 0 then
            local gotIt = false
            for _, n in ipairs(names) do
                if GL.Short(n):lower() == GL.Short(e.player):lower() then gotIt = true end
            end
            reserved = gotIt and ("|cff40ff40Reserved by " .. table.concat(names, ", ") .. "|r")
                or ("|cffff6060Reserved by " .. table.concat(names, ", ") .. " !|r")
        end
        out[#out + 1] = {
            cols = { "|cff808080" .. stamp .. "|r", who(e.player), e.link .. ((e.n or 1) > 1 and ("  x" .. e.n) or ""), reserved },
            w = { 70, 160, 300, 220 },
            tip = { x = 4 + 70 + 160, w = 280, link = e.link },
        }
    end
    return out
end

-- Wishlist tab.
local function buildWishRows()
    local out = {}
    local all = GL.WishList()
    local list, nMine, nOthers, nMissing, nGot = {}, 0, 0, 0, 0
    for _, e in ipairs(all) do
        local mine = GL.IsMe(e.owner)
        if mine then nMine = nMine + 1 else nOthers = nOthers + 1 end
        if e.got then nGot = nGot + 1 else nMissing = nMissing + 1 end
        if wishView == "all" or (wishView == "mine" and mine) or (wishView == "others" and not mine)
            or (wishView == "missing" and not e.got) or (wishView == "got" and e.got) then
            list[#list + 1] = e
        end
    end
    sideCounts.wish = { all = #all, mine = nMine, others = nOthers, missing = nMissing, got = nGot }

    local hdr = {}
    for i, h in ipairs({ "For", "Item", "Drops in", "Status" }) do hdr[i] = "|cffffd100" .. h .. "|r" end
    local WW = { 170, 270, 220, 100 }
    out[#out + 1] = { cols = hdr, w = WW, header = true }
    if #list == 0 then
        out[#out + 1] = { cols = { "|cff808080" .. (#all == 0
            and "Your wishlist is empty. Type who the item is for (you or a friend) and the item above, then press Add. Item names are suggested while you type."
            or "Nothing here for this view.") .. "|r" }, w = { 640 } }
        return out
    end
    table.sort(list, function(a, b)
        if (a.got and 1 or 0) ~= (b.got and 1 or 0) then return not a.got end
        if a.owner:lower() ~= b.owner:lower() then return a.owner:lower() < b.owner:lower() end
        return a.name:lower() < b.name:lower()
    end)
    for _, e in ipairs(list) do
        local class = GL.ClassOf(e.owner)
        local who = e.owner .. (GL.IsMe(e.owner) and " |cff808080(you)|r" or "")
        local text = e.link
        if not text then
            local q = e.q
            if not q and e.id then
                local api = (C_Item and C_Item.GetItemInfo) or GetItemInfo
                local _, _, qq = api(e.id)
                q = qq
            end
            text = (GL.QUALITY_COLOR[q or 0] or "|cffffffff") .. e.name .. "|r"
        end
        out[#out + 1] = {
            cols = {
                classIcon(class, 20) .. (class and colorClass(class, who) or who),
                e.got and ("|cff808080" .. (e.link and e.link:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or e.name) .. "|r") or text,
                "|cffb0b0b0" .. (itemSource(e.id) or "") .. "|r",
                e.got and ("|cff40ff40Got it " .. date("%d.%m", e.got) .. "|r") or "|cffffa040Missing|r",
            },
            w = WW,
            tip = (e.id or e.link) and { x = 4 + 170, w = 250, id = e.id, link = e.link } or nil,
            buttons = {
                { e.got and "Undo" or "Got it", function() GL.WishToggle(e) end, 56 },
                { "x", function() GL.WishRemove(e) end, 22 },
            },
        }
    end
    return out
end

local function buildPlayerRows()
    local out = {}
    local db = GL.db.players or {}
    local c = { all = 0, rated = 0, invite = 0, decline = 0, recent = 0 }
    local list = {}
    for _, p in pairs(db) do
        c.all = c.all + 1
        local rated = (p.rating or 0) > 0
        if rated then c.rated = c.rated + 1 end
        if p.list == "invite" then c.invite = c.invite + 1 end
        if p.list == "decline" then c.decline = c.decline + 1 end
        if not rated and not p.list then c.recent = c.recent + 1 end
        if playerView == "all" or (playerView == "rated" and rated) or (playerView == p.list)
            or (playerView == "recent" and not rated and not p.list) then
            list[#list + 1] = p
        end
    end
    sideCounts.players = c
    table.sort(list, function(a, b)
        if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
        return a.key < b.key
    end)

    if #list == 0 then
        out[1] = { cols = { "|cff808080No players here yet. People you group with show up automatically; you can also add a name in the sidebar.|r" }, w = { 600 } }
        return out
    end

    local function since(t)
        local d = time() - t
        if d < 3600 then return "< 1h ago" end
        if d < 86400 then return ("%dh ago"):format(d / 3600) end
        return ("%dd ago"):format(d / 86400)
    end

    local hdr = {}
    for i, h in ipairs({ "    Character", "Class", "Role", "Lv", "Rating", "Reliability", "Auto list", "Last seen", "Tags and note" }) do
        hdr[i] = "|cffffd100" .. h .. "|r"
    end
    -- The notes column takes what is left after the other columns and the four buttons.
    local notesW = math.max(60, ((scroll and scroll:GetWidth()) or 640) - 8 - 616 - 176)
    local PW = { 130, 64, 48, 28, 86, 86, 84, 90, notesW } -- the rating column is wider than the stars: a gap before Reliability
    out[#out + 1] = { cols = hdr, w = PW, header = true }

    for _, p in ipairs(list) do
        local r = p.rating or 0
        local listText = p.list == "invite" and "|cff40ff40Auto-invite|r"
            or p.list == "decline" and "|cffff6060Auto-decline|r" or "|cff808080none|r"
        local listBtn = p.list == "invite" and "|cff40ff40Auto-invite|r"
            or p.list == "decline" and "|cffff6060Auto-decline|r" or "Set list"
        local name = GL.Short(p.key)
        local class, role = GL.PlayerInfo(p)
        out[#out + 1] = {
            cols = {
                classIcon(class) .. (class and colorClass(class, name) or name),
                class and colorClass(class, className(class)) or "|cff808080?|r",
                (roleText({ role = role })),
                p.level and tostring(p.level) or "",
                "", -- the rating stars are drawn over this column
                GL.ReliabilityText(p.key),
                listText,
                p.at and ((p.where or "?") .. ", " .. since(p.at)) or "|cff808080added by hand|r",
                GL.PlayerTagText(p) .. ((p.note and p.note ~= "") and ((GL.PlayerTagText(p) ~= "" and "  " or "")
                    .. "|cffb0b0b0" .. p.note .. "|r") or ""),
            },
            w = PW,
            stars = { x = 4 + 130 + 64 + 48 + 28 + 2, rating = r, onClick = function(n) GL.PlayerSetRating(p.key, n) end },
            buttons = {
                { ((p.note and p.note ~= "") or (p.tags and next(p.tags))) and "|cffffd21aNote|r" or "Note",
                    function() GL.ShowNoteDialog(p.key) end, 44 },
                { listBtn, function() GL.PlayerCycleList(p.key) end, 86 },
                { "x", function() GL.PlayerRemove(p.key) end, 22 },
            },
        }
    end
    return out
end

local function render()
    if not frame or not frame:IsShown() then return end
    GL.PurgeExpired()
    if mode == "events" and GL.db and GL.db.unseen then wipe(GL.db.unseen) end
    GL.UpdateBadges()
    local list
    if mode == "guild" then layoutGuildBar() end
    if mode == "lockouts" then list = buildLockoutRows()
    elseif mode == "events" then list = buildEventRows()
    elseif mode == "group" then list = buildGroupRows()
    elseif mode == "professions" then list = buildProfRows()
    elseif mode == "whispers" then list = buildWhisperRows()
    elseif mode == "players" then list = buildPlayerRows()
    elseif mode == "loot" then list = buildLootRows()
    elseif mode == "wish" then list = buildWishRows()
    elseif mode == "info" or mode == "raid" then list = {}
    else list = buildGuildRows() end
    if mode ~= "info" and mode ~= "raid" then list = applySearch(list) end
    if mode == "info" and GL.RefreshInfo then GL.RefreshInfo() end
    if mode == "raid" and GL.RefreshRaid then GL.RefreshRaid() end

    for _, it in ipairs(navItems) do
        local c = sideCounts[it.group]
        it.count:SetText(c and c[it.key] or "")
    end

    for i, d in ipairs(list) do
        local row = getRow(i)
        row:Show()
        if d.groupStart then row.bg:SetColorTexture(1, 0.82, 0.1, 0.10)
        elseif d.header then row.bg:SetColorTexture(1, 0.82, 0.1, 0.06)
        elseif i % 2 == 0 then row.bg:SetColorTexture(1, 1, 1, 0.025)
        else row.bg:SetColorTexture(0, 0, 0, 0) end

        local x = 4
        for c = 1, 12 do
            local fs = row.cols[c]
            if d.cols[c] then
                local w = d.w[c] or 80
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", row, "LEFT", x, 0)
                fs:SetWidth(w)
                fs:SetText(d.cols[c])
                fs:Show()
                x = x + w
            else
                fs:Hide()
            end
        end

        row.tip:Hide()
        if d.tip then
            row.tip.item = d.tip
            row.tip:ClearAllPoints()
            row.tip:SetPoint("LEFT", row, "LEFT", d.tip.x, 0)
            row.tip:SetWidth(d.tip.w)
            row.tip:Show()
        end
        for k = 1, 3 do row.stars[k]:Hide() end
        if d.stars then
            for k = 1, 3 do
                local sb = row.stars[k]
                sb:ClearAllPoints()
                sb:SetPoint("LEFT", row, "LEFT", d.stars.x + (k - 1) * 22, 0)
                sb:Show()
            end
            row.starRating, row.starClick = d.stars.rating, d.stars.onClick
            row.paintStars(d.stars.rating)
        end

        for b = 1, 5 do row.btns[b]:Hide() end
        local bl = d.buttons or {}
        local x = -2 -- buttons are packed against the right edge
        for k = #bl, 1, -1 do
            local def = bl[k]
            local btn = row.btns[k]
            local bw = def[3] or 66
            btn:SetWidth(bw)
            btn:SetText(def[1])
            btn:SetScript("OnClick", def[2])
            if def[4] then btn:Disable() else btn:Enable() end
            btn:SetAlpha(def[4] and 0.55 or 1)
            btn:ClearAllPoints()
            btn:SetPoint("RIGHT", row, "RIGHT", x, 0)
            btn:Show()
            x = x - bw - 4
        end
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #list * ROW_H))

    local known, withSaves = 0, 0
    for _, m in pairs(GL.members) do
        known = known + 1
        if #(m.lockouts or {}) > 0 then withSaves = withSaves + 1 end
    end
    local mine = GL.members[GL.me]
    frame.status:SetText(("Known: %d (%d saved) | Your saves: %d | ilvl %d"):format(
        known, withSaves, mine and #mine.lockouts or 0, mine and mine.ilvl or 0))
end

function GL.RequestRefresh()
    if frame and frame:IsShown() then GL.Debounce("render", 0.25, render) end
end

-- Buffs come and go without any event: keep the Group tab's Food / Flask columns current.
C_Timer.NewTicker(5, function()
    if frame and frame:IsShown() and mode == "group" then GL.RequestRefresh() end
end)

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------

local roleButtons = {}

local function updateRoleButtons()
    local cur = GL.MyRole()
    for role, btn in pairs(roleButtons) do
        btn:SetActive(role == cur)
    end
end

-- Change our role, tell the guild, and update any events we're signed up for.
function GL.SetRole(role)
    GL.db.role = role
    GL.RefreshSelf()
    GL.BroadcastSelf()
    for _, ev in pairs(GL.events) do
        if GL.MyRosterKey(ev) then GL.SignUp(ev, role) end
    end
    updateRoleButtons()
    render()
end

local GUILD_COLS = {
    -- key, label, smallest width, comfortable width
    { "name", "Name", 105, 150 }, { "class", "Class", 58, 76 }, { "role", "Role", 46, 60 },
    { "level", "Lv", 32, 40 }, { "online", "Status", 50, 62 }, { "ilvl", "iLvl", 36, 46 },
    { "gs", "GS", 38, 50 }, { "attune", "Attuned", 52, 66 }, { "zone", "Zone", 62, 120 },
    { "saved", "Saved to", 110, 190 },
}

-- Column widths for the Guild tab: roomy when the window is wide, tighter when it is small.
-- Anything left over goes to the text columns (name, zone, saved).
function GL.GuildWidths()
    local avail = ((scroll and scroll:GetWidth()) or 640) - 8 - 70 -- 70 = Invite button
    local sumMin, sumPref = 0, 0
    for _, c in ipairs(GUILD_COLS) do sumMin, sumPref = sumMin + c[3], sumPref + c[4] end
    local w = {}
    if avail >= sumPref then
        local extra = avail - sumPref
        local share = { name = 0.3, zone = 0.3, saved = 0.4 }
        for i, c in ipairs(GUILD_COLS) do
            w[i] = math.floor(c[4] + extra * (share[c[1]] or 0))
        end
    else
        local t = math.max(0, math.min(1, (avail - sumMin) / (sumPref - sumMin)))
        for i, c in ipairs(GUILD_COLS) do w[i] = math.floor(c[3] + (c[4] - c[3]) * t) end
    end
    return w
end

layoutGuildBar = function()
    if not guildBar then return end
    local w = GL.GuildWidths()
    local x = 4
    for i, b in ipairs(guildHeaderBtns) do
        b:SetWidth(w[i])
        b:ClearAllPoints()
        b:SetPoint("LEFT", guildBar, "LEFT", x, 0)
        x = x + w[i]
    end
end

local function updateGuildBar()
    if not guildBar then return end
    for _, b in ipairs(guildHeaderBtns) do
        local arrow = ""
        if guildSort.key == b.sortKey then arrow = guildSort.asc and " ^" or " v" end
        b.fs:SetText(b.label .. arrow)
    end
    classBtn:SetText(guildClass and ("Class: " .. className(guildClass)) or "Class: All")
    savedBtn:SetText(guildSaved or "Any raid")
    groupSavedBtn:SetText(guildSaved or "Any raid")
    for _, it in ipairs(attuneItems) do
        it:SetActive(it.attuneId == guildAttune) -- "Any" has attuneId nil
    end
    levelCheck:SetChecked(guildLevelOnly)
end

local function getMenuItem(i)
    local it = classMenu.items[i]
    if it then return it end
    it = CreateFrame("Button", nil, classMenu)
    it:SetSize(126, 18)
    it:SetPoint("TOPLEFT", classMenu, "TOPLEFT", 2, -2 - (i - 1) * 18)
    it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    it.text:SetPoint("LEFT", 4, 0)
    local hl = it:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    classMenu.items[i] = it
    return it
end

local function toggleClassMenu()
    if classMenu:IsShown() then classMenu:Hide() return end
    savedMenu:Hide()

    local classes = {}
    for i = 1, (GetNumGuildMembers() or 0) do
        local name, _, _, _, classLoc, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
        if name and classFile then classes[classFile] = classLoc or className(classFile) end
    end
    local list = {}
    for file, loc in pairs(classes) do list[#list + 1] = { file = file, loc = loc } end
    table.sort(list, function(a, b) return a.loc < b.loc end)
    table.insert(list, 1, { loc = "All classes" })

    if classic then
        local entries = {}
        for _, e in ipairs(list) do
            entries[#entries + 1] = {
                label = e.file and (classIcon(e.file) .. colorClass(e.file, e.loc)) or e.loc,
                selected = (e.file == guildClass),
                onClick = function()
                    guildClass = e.file
                    updateGuildBar()
                    render()
                end,
            }
        end
        if popupMenu(classBtn, entries) then return end
    end

    for i, e in ipairs(list) do
        local it = getMenuItem(i)
        it.text:SetText(e.file and colorClass(e.file, e.loc) or e.loc)
        it:SetScript("OnClick", function()
            guildClass = e.file
            classMenu:Hide()
            updateGuildBar()
            render()
        end)
        it:Show()
    end
    for i = #list + 1, #classMenu.items do classMenu.items[i]:Hide() end
    classMenu:SetHeight(#list * 18 + 4)
    classMenu:Show()
end

-- "Saved to" filter: every raid we know about, plus any other raid name seen in members' saves.
local function savedMenuItem(i)
    local it = savedMenu.items[i]
    if it then return it end
    it = CreateFrame("Button", nil, savedMenu)
    it:SetSize(146, 18)
    it:SetPoint("TOPLEFT", savedMenu, "TOPLEFT", 2, -2 - (i - 1) * 18)
    it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    it.text:SetPoint("LEFT", 4, 0)
    local hl = it:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)
    savedMenu.items[i] = it
    return it
end

-- anchor: the button that opened the menu (Guild or Group sidebar); the pick is shared by both tabs.
local function toggleSavedMenu(anchor)
    if savedMenu:IsShown() and savedMenu.anchor == anchor then savedMenu:Hide() return end
    classMenu:Hide()
    savedMenu.anchor = anchor
    savedMenu:ClearAllPoints()
    savedMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)

    local list, have = { { name = nil, label = "Any raid" } }, {}
    for _, r in ipairs(GL.RAIDS) do
        list[#list + 1] = { name = r, label = r }
        have[GL.NormRaid(r)] = true
    end
    local extra = {}
    for _, m in pairs(GL.members) do
        for _, l in ipairs(m.lockouts or {}) do
            if l.isRaid and not have[GL.NormRaid(l.name)] then
                have[GL.NormRaid(l.name)] = true
                extra[#extra + 1] = l.name
            end
        end
    end
    table.sort(extra)
    for _, n in ipairs(extra) do list[#list + 1] = { name = n, label = n } end

    if classic then
        local entries = {}
        for _, e in ipairs(list) do
            entries[#entries + 1] = {
                label = e.label,
                selected = (e.name == guildSaved),
                onClick = function()
                    guildSaved = e.name
                    updateGuildBar()
                    render()
                end,
            }
        end
        if popupMenu(anchor, entries) then return end
    end

    for i, e in ipairs(list) do
        local it = savedMenuItem(i)
        it.text:SetText(e.label == guildSaved and ("|cff40ff40" .. e.label .. "|r") or e.label)
        it:SetScript("OnClick", function()
            guildSaved = e.name
            savedMenu:Hide()
            updateGuildBar()
            render()
        end)
        it:Show()
    end
    for i = #list + 1, #savedMenu.items do savedMenu.items[i]:Hide() end
    savedMenu:SetHeight(#list * 18 + 4)
    savedMenu:Show()
end

local PAGES = {
    lockouts = { "Lockouts", "Raid and dungeon saves of everyone running the add-on. Aligned resets can become an event." },
    events = { "Events", "Organize runs, sign up, and manage the roster." },
    guild = { "Guild roster", "Who has the add-on, their level and attunement. Click a column to sort." },
    group = { "Group", "Your party or raid, with add-on data and inspected item level." },
    professions = { "Professions", "Professions and skill levels of everyone running the add-on. Green = maxed." },
    raid = { "Raid manager", "Plan raid groups, loot rules and the auto-reply. Click a player, then another slot, to swap. Right-click for assist and tank roles." },
    players = { "Players", "Your private player book: rate people you grouped with and keep auto-invite / auto-decline lists. Only stored on your computer." },
    wish = { "Wishlist", "Items you want, for your own character and for friends. They tick themselves off when the item is looted or lands in your bags." },
    loot = { "Loot", "Who received what in your group. Per player shows how much each person got." },
    whispers = { "Whispers", "One line per player, newest first. + unfolds the conversation, Locate shows where they are." },
    info = { "Info", "Add-on status, commands and where to get updates." },
}
local TAB_ORDER = {
    { "lockouts", "Lockouts" }, { "events", "Events" }, { "guild", "Guild" }, { "group", "Group" },
    { "raid", "Raid" }, { "whispers", "Whispers" }, { "players", "Players" }, { "loot", "Loot" }, { "wish", "Wishlist" }, { "professions", "Professions" }, { "info", "Info" },
}

local function updateNav()
    for _, it in ipairs(navItems) do
        local on
        if it.group == "lockouts" then on = (lockoutKind == it.key)
        elseif it.group == "whispers" then on = (whisperView == it.key)
        elseif it.group == "players" then on = (playerView == it.key)
        elseif it.group == "loot" then on = (lootView == it.key)
        elseif it.group == "wish" then on = (wishView == it.key)
        elseif it.group == "lootq" then on = (lootQ == it.key)
        else on = (eventView == it.key) end
        it:SetActive(on)
    end
end

local function layoutForMode()
    local g = (mode == "guild")
    guildBar:SetShown(g)
    for m, p in pairs(sidePanels) do p:SetShown(m == mode) end
    for m, t in pairs(tabs) do t:SetActive(m == mode) end
    newEventBtn:SetShown(mode == "events")
    if newEventBtn.recur then newEventBtn.recur:SetShown(mode == "events") end
    if postIssuesBtn then
        postIssuesBtn:SetShown(mode == "group")
        if postIssuesBtn.buffBtn then postIssuesBtn.buffBtn:SetShown(mode == "group") end
    end
    if infoPanel then infoPanel:SetShown(mode == "info") end
    scroll:SetShown(mode ~= "info" and mode ~= "raid")
    if raidPanel then
        raidPanel:SetShown(mode == "raid")
        if raidPanel.tmenu then raidPanel.tmenu:Hide() end
    end
    savedMenu:Hide()
    if not g then classMenu:Hide() end
    pageTitle:SetText(PAGES[mode][1])
    pageDesc:SetText(PAGES[mode][2])
    updateNav()
    scroll:ClearAllPoints()
    if whisperBar then whisperBar:SetShown(mode == "whispers") end
    if playerBar then playerBar:SetShown(mode == "players") end
    if srBar then srBar:SetShown(mode == "loot" and lootView == "sr") end
    if wishBar then wishBar:SetShown(mode == "wish") end
    local extra = g and 22 or ((mode == "whispers" or mode == "players" or (mode == "loot" and lootView == "sr") or mode == "wish") and 32 or 0)
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 8, -(HEADER_H + TAB_H + 54 + extra))
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, BOTTOM_H + 6)
end

local function setMode(m)
    mode = m
    if m == "guild" then GL.RequestGuildRoster() end
    layoutForMode()
    render()
end

local function buildInfoTab()
    ---------------------------------------------------------------- info tab
    infoPanel = CreateFrame("ScrollFrame", "GuildLockoutsInfoScroll", frame, "UIPanelScrollFrameTemplate")
    infoPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 14, -(HEADER_H + TAB_H + 54))
    infoPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, BOTTOM_H + 6)
    infoPanel:Hide()
    local ic = CreateFrame("Frame", nil, infoPanel)
    ic:SetSize(640, 530)
    infoPanel:SetScrollChild(ic)

    local function infoHeading(text, x, y, w)
        local fs = ic:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
        local ln = ic:CreateTexture(nil, "ARTWORK")
        ln:SetPoint("TOPLEFT", x, y - 22)
        ln:SetSize(w, 1)
        ln:SetColorTexture(unpack(T.line))
    end
    local function infoText(x, y, w, font, spacing)
        local fs = ic:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetWidth(w)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetSpacing(spacing or 4)
        return fs
    end

    -- status (left) and commands (right)
    infoHeading("Add-on status", 0, 0, 320)
    infoPanel.status = infoText(0, -32, 320, "GameFontHighlightSmall", 4)

    infoHeading("Useful commands", 350, 0, 290)
    local cmds = infoText(350, -32, 290, "GameFontHighlightSmall", 4)
    cmds:SetText(table.concat({
        "|cffffd21a/glk|r  Open or close the window",
        "|cffffd21a/glk role|r tank|healer|dps  Set your role",
        "|cffffd21a/glk minimap|r  Show or hide the minimap button",
        "|cffffd21a/glk remind|r  Event reminders and popups on or off",
        "|cffffd21a/glk attune|r  Announce finished attunements to guild chat on or off",
        "|cffffd21a/glk attendance|r  Attendance of your events",
        "|cffffd21a/glk share|r  Download link for guildmates",
        "|cffffd21a/glk refresh|r  Ask everyone for fresh data",
        "|cffffd21a/glk reset|r  Clear cached data and ask again",
        "|cffffd21a/glk debug|r, |cffffd21a/glk skills|r  Diagnostics",
    }, "\n"))

    -- quick guide
    infoHeading("Quick guide", 0, -264, 640)
    local guide = infoText(0, -296, 640, "GameFontHighlightSmall", 4)
    guide:SetText(table.concat({
        "|cffffd21aLockouts|r  who is saved where, and when resets line up   |cffffd21aEvents|r  signups, roles, reminders",
        "|cffffd21aGuild|r  roster with iLvl, GS, attunement and saves   |cffffd21aGroup|r  your party or raid in detail",
        "|cffffd21aRaid|r  group planner, loot rules, auto-reply, open spots, templates",
        "|cffffd21aWhispers|r  inbox with Invite / Decline   |cffffd21aPlayers|r  private ratings, auto-invite / decline lists",
        "|cffffd21aProfessions|r  skills of everyone with the add-on",
        "|cff808080A \"?\" means that player does not run the add-on (or an older version), so the data is unknown.|r",
    }, "\n"))

    -- updates and support
    infoHeading("Updates and support", 0, -404, 640)
    local urlLabel = infoText(0, -434, 640, "GameFontDisableSmall")
    urlLabel:SetText("Download the latest version, read the release notes or report a bug here (Ctrl+C to copy):")
    local urlBox = newEditBox(ic)
    urlBox:SetSize(420, 24)
    urlBox:SetPoint("TOPLEFT", 0, -454)
    flatBackdrop(urlBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    urlBox:SetFontObject("GameFontHighlightSmall")
    urlBox:SetTextInsets(8, 8, 0, 0)
    urlBox:SetAutoFocus(false)
    urlBox:SetScript("OnEscapePressed", urlBox.ClearFocus)
    urlBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    urlBox:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(GL.SHARE_URL or ""); self:HighlightText() end -- read only
    end)
    infoPanel.urlBox = urlBox

    local function infoButton(label, x, w, fn)
        local b = flatButton(ic)
        b:SetSize(w, 24)
        b:SetPoint("TOPLEFT", x, -490)
        b:SetText(label)
        b:SetScript("OnClick", fn)
        return b
    end
    infoButton("Share", 0, 90, function() GL.ShowShare() end)
    infoButton("Run diagnostics", 100, 130, function() SlashCmdList.GUILDLOCKOUTS("debug") end)
    infoButton("Reset cached data", 240, 150, function() StaticPopup_Show("GUILDLOCKOUTS_RESET") end)
    -- Look: flat (default) or the game's classic artwork. Applies after a reload.
    infoButton("Settings backup", 540, 130, function()
        GL.ShowTextDialog({
            title = "Raid settings backup",
            info = "Copy your Raid manager settings (loot rules, role counts, open spots, reply texts, LFM message and templates) "
                .. "with Fill with my settings, or paste a backup and press Import. Importing replaces those settings.",
            text = "",
            importLabel = "Import",
            onImport = GL.SettingsImport,
            fillLabel = "Fill with my settings",
            onFill = GL.SettingsExport,
        })
    end)
    infoButton("Look: " .. (classic and "Classic" or "Flat"), 400, 130, function()
        GL.db.classic = not GL.db.classic
        StaticPopup_Show("GUILDLOCKOUTS_LOOK", GL.db.classic and "Classic" or "Flat")
    end)
end

local function buildRaidTab(raidSideText)
    ---------------------------------------------------------------- raid tab
    do
    raidPanel = CreateFrame("ScrollFrame", "GuildLockoutsRaidScroll", frame, "UIPanelScrollFrameTemplate")
    raidPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 14, -(HEADER_H + TAB_H + 54))
    raidPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, BOTTOM_H + 6)
    raidPanel:Hide()
    local rc = CreateFrame("Frame", nil, raidPanel)
    rc:SetSize(640, 724)
    raidPanel:SetScrollChild(rc)

    local function rHeading(text, y)
        local fs = rc:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        fs:SetPoint("TOPLEFT", 0, y)
        fs:SetText(text)
        local ln = rc:CreateTexture(nil, "ARTWORK")
        ln:SetPoint("TOPLEFT", 0, y - 22)
        ln:SetSize(640, 1)
        ln:SetColorTexture(unpack(T.line))
    end
    local function rLabel(text, x, y, font)
        local fs = rc:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
        return fs
    end
    local function rButton(label, x, y, w)
        local b = flatButton(rc)
        b:SetSize(w, 24)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(label)
        return b
    end
    local function rEdit(x, y, w)
        local e = newEditBox(rc)
        e:SetSize(w, 24)
        e:SetPoint("TOPLEFT", x, y)
        flatBackdrop(e, { 0.04, 0.035, 0.03, 1 }, T.line)
        e:SetFontObject("GameFontHighlightSmall")
        e:SetTextInsets(8, 8, 0, 0)
        e:SetAutoFocus(false)
        e:SetScript("OnEscapePressed", e.ClearFocus)
        e:SetScript("OnEnterPressed", e.ClearFocus)
        e:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(T.gold)) end)
        e:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(T.line)) end)
        return e
    end

    -- controls
    rHeading("Raid controls", 0)
    local managerBtn = rButton("Raid manager: OFF", 0, -28, 140)
    -- Solid green when ON, solid red when OFF, so the state is clear at a glance.
    function managerBtn:Paint(hover)
        local on = GL.RaidDB().on
        local k = hover and 1.25 or 1
        if classic then
            local r, g, bl = 1, 0.4, 0.4
            if on then r, g, bl = 0.45, 1, 0.45 end
            for _, part in ipairs({ "Left", "Middle", "Center", "Right" }) do
                if self[part] then self[part]:SetVertexColor(r, g, bl) end
            end
            local t = self:GetNormalTexture()
            if t then t:SetVertexColor(r, g, bl) end
            return
        end
        if on then
            self:SetBackdropColor(0.10 * k, 0.38 * k, 0.12 * k, 1)
            self:SetBackdropBorderColor(0.35, 0.95, 0.35, 1)
        else
            self:SetBackdropColor(0.45 * k, 0.09 * k, 0.09 * k, 1)
            self:SetBackdropBorderColor(0.95, 0.30, 0.30, 1)
        end
    end
    managerBtn:SetNormalFontObject("GameFontHighlightSmall")
    local lootBtn = rButton("Send loot rules", 148, -28, 118)
    local fillBtn = rButton("Auto-fill", 274, -28, 80)
    local applyBtn = rButton("Apply groups", 362, -28, 120)
    local resetBtn = rButton("Reset layout", 490, -28, 100)

    -- templates
    rLabel("Template", 0, -66)
    local nameBox = rEdit(70, -62, 150)
    nameBox:SetMaxLetters(30)
    local saveBtn = rButton("Save", 228, -62, 60)
    -- Which setup is loaded (and whether it was changed), to the right of the template list.
    local setupInfo = rLabel("", 478, -66, "GameFontHighlightSmall")
    setupInfo:SetWidth(162)
    setupInfo:SetJustifyH("LEFT")
    setupInfo:SetWordWrap(true)
    -- Content of the template menu: common setups first, then your own saved templates.
    local function fillTemplateMenu(root)
        root:CreateTitle("Common setups")
        for _, d in ipairs(GL.DEFAULT_TEMPLATES) do
            root:CreateButton(d.name, function() GL.RaidLoadDefault(d) end)
        end
        root:CreateDivider()
        root:CreateTitle("My templates")
        local names = GL.RaidTemplateNames()
        if #names == 0 then
            root:CreateButton("|cff808080None saved yet (type a name, press Save)|r", function() end)
            return
        end
        for _, name in ipairs(names) do
            root:CreateButton(name, function()
                nameBox:SetText(name)
                GL.RaidLoadTemplate(name)
            end)
        end
        root:CreateDivider()
        local del = root:CreateButton("|cffff6060Delete template|r")
        for _, name in ipairs(names) do
            del:CreateButton(name, function() GL.RaidDeleteTemplate(name) end)
        end
    end

    -- A real drop-down (arrow, "Load template" as its caption). Classic look: the client's own
    -- drop-down; flat look: a button with an arrow that opens the same list.
    local loadBtn
    if classic then
        local okDd, dd = pcall(function()
            local d = CreateFrame("DropdownButton", nil, rc, "WowStyle1DropdownTemplate")
            d:SetPoint("TOPLEFT", 296, -62)
            d:SetSize(170, 24)
            d:SetDefaultText("Load template")
            d:SetupMenu(function(_, root) fillTemplateMenu(root) end)
            return d
        end)
        if okDd then loadBtn = dd; loadBtn.isDropdown = true end
    end
    if not loadBtn then
        loadBtn = rButton("Load template", 296, -62, 150)
        dropdownArrow(loadBtn)
    end

    -- settings
    rHeading("Raid settings", -96)
    local checks = {}
    local function checkbox(x, label, key)
        local cb = CreateFrame("CheckButton", nil, rc, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", x, -124)
        local fs = rc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        fs:SetText(label)
        cb.key = key
        cb:SetScript("OnClick", function(self)
            GL.RaidDB()[key] = self:GetChecked() and true or false
        end)
        checks[#checks + 1] = cb
    end
    checkbox(0, "MS>OS", "msos")
    checkbox(110, "Soft reserve", "sr")
    checkbox(240, "Hard reserve", "hr")
    checkbox(370, "Loot council", "lc")

    rLabel("Raid size", 0, -159)
    -- Drop-downs: raid size and how many tanks, healers and damage dealers you want.
    -- Classic look: the client's own drop-down. Flat look: a button with an arrow that opens the client's menu.
    local dropdowns = {}
    local function makeDropdown(x, y, w, entries, isSelected, onPick, textOf)
        local function fill(root)
            pcall(function() root:SetScrollMode(20 * 12) end) -- long lists scroll
            for _, e in ipairs(entries()) do
                root:CreateRadio(e.label, function() return isSelected(e.value) end, function() onPick(e.value) end)
            end
        end
        local d
        if classic then
            local ok, dd = pcall(function()
                local f = CreateFrame("DropdownButton", nil, rc, "WowStyle1DropdownTemplate")
                f:SetPoint("TOPLEFT", x, y)
                f:SetSize(w, 24)
                f:SetupMenu(function(_, root) fill(root) end)
                return f
            end)
            if ok then d = dd; d.isDropdown = true end
        end
        if not d then
            d = rButton("", x, y, w)
            dropdownArrow(d)
            d:SetScript("OnClick", function(self)
                if MenuUtil and MenuUtil.CreateContextMenu then
                    pcall(MenuUtil.CreateContextMenu, self, function(_, root) fill(root) end)
                end
            end)
        end
        dropdowns[#dropdowns + 1] = { frame = d, textOf = textOf }
        return d
    end
    local function countEntries()
        local list = {}
        for i = 0, 40 do list[#list + 1] = { label = tostring(i), value = i } end
        return list
    end
    local function sizeEntries()
        local list = {}
        for _, v in ipairs(GL.RAID_SIZES) do list[#list + 1] = { label = tostring(v), value = v } end
        return list
    end
    local function setField(key) return function(v) GL.RaidDB()[key] = v; GL.RefreshRaid() end end
    local function isField(key) return function(v) return GL.RaidDB()[key] == v end end
    local function textField(key) return function() return tostring(GL.RaidDB()[key]) end end

    rLabel("Raid size", 0, -159)
    makeDropdown(100, -154, 84, sizeEntries, isField("size"), setField("size"), textField("size"))
    rLabel((roleIcon("TANK", 20) or "") .. " Tanks", 200, -159)
    makeDropdown(268, -154, 64, countEntries, isField("wantTanks"), setField("wantTanks"), textField("wantTanks"))
    rLabel((roleIcon("HEALER", 20) or "") .. " Healers", 342, -159)
    makeDropdown(420, -154, 64, countEntries, isField("wantHealers"), setField("wantHealers"), textField("wantHealers"))
    rLabel((roleIcon("DPS", 20) or "") .. " Damage", 494, -159)
    makeDropdown(566, -154, 64, countEntries, isField("wantDps"), setField("wantDps"), textField("wantDps"))

    rLabel("Min GS", 506, -129)
    local minBox = rEdit(560, -122, 70)
    minBox:SetNumeric(true)
    minBox:SetMaxLetters(5)
    minBox:SetScript("OnTextChanged", function(self, user)
        if user then
            GL.RaidDB().minGS = tonumber(self:GetText()) or 0
            GL.RefreshRaid()
        end
    end)
    minBox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Minimum gear score", 1, 0.82, 0.1)
        GameTooltip:AddLine("0 = off. Nobody is declined for it. Players in your group below this number are flagged in red (chat, Group tab, Raid tab) as soon as their gear score is known: from the add-on, a tooltip, or by inspecting them (they have to be close).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    minBox:SetScript("OnLeave", function() GameTooltip:Hide() end)

    rLabel("Auto-response", 0, -189)
    local replyBox = rEdit(100, -184, 440)
    replyBox:SetMaxLetters(200)
    local hint = CreateFrame("Frame", nil, rc)
    hint:SetSize(20, 20)
    hint:SetPoint("TOPLEFT", 550, -186)
    hint:EnableMouse(true)
    local hintText = hint:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hintText:SetAllPoints()
    hintText:SetText("?")
    hint:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Auto-response", 1, 0.82, 0.1)
        GameTooltip:AddLine("Sent while Raid manager is ON and you are in a group, to whispers asking for a spot (inv, invite, raid, spot, slot, lfm, room, sr). Once per player every 15 minutes.", 1, 1, 1, true)
        GameTooltip:AddLine("Placeholders: %wanted%  %loot_rules%  %size%  %current%  %closed%", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Classes or roles switched off under Open spots get the Filled reply instead (placeholder %class%).", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    hint:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- groups
    -- open spots: switch a class or role off and the auto-response says it is filled
    rHeading("Open spots", -216)
    local spotBtns = {}
    local function spotButton(x, y, w, kind, id, label)
        local b = rButton(label, x, y, w)
        b.kind, b.id, b.label = kind, id, label
        -- A filled spot is solid red, like Raid manager OFF; an open one keeps the normal button look.
        local normalPaint = b.Paint
        function b:Paint(hover)
            local rr = GL.RaidDB()
            local isClosed = (self.kind == "class" and rr.closed or rr.closedRoles)[self.id]
            if classic then
                local cr, cg, cb = 1, 1, 1
                if isClosed then cr, cg, cb = 1, 0.35, 0.35 end
                for _, part in ipairs({ "Left", "Middle", "Center", "Right" }) do
                    if self[part] then self[part]:SetVertexColor(cr, cg, cb) end
                end
                return
            end
            if isClosed then
                local k = hover and 1.25 or 1
                self:SetBackdropColor(0.45 * k, 0.09 * k, 0.09 * k, 1)
                self:SetBackdropBorderColor(0.95, 0.30, 0.30, 1)
            else
                normalPaint(self, hover)
            end
        end
        b:SetScript("OnClick", function()
            local r = GL.RaidDB()
            local t = kind == "class" and r.closed or r.closedRoles
            t[id] = (not t[id]) or nil
            GL.RefreshRaid()
        end)
        b:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.label .. " spots", 1, 0.82, 0.1)
            GameTooltip:AddLine("Click to switch between open and filled. While filled, players asking for a spot as this " .. kind .. " get the filled reply instead of the normal auto-response.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        spotBtns[#spotBtns + 1] = b
    end
    for i, class in ipairs(GL.RAID_CLASSES) do
        spotButton((i - 1) * 71, -246, 67, "class", class, GL.ClassName(class))
    end
    for i, role in ipairs({ "TANK", "HEALER", "DPS" }) do
        spotButton((i - 1) * 71, -276, 67, "role", role, ({ TANK = "Tank", HEALER = "Healer", DPS = "DPS" })[role])
    end
    rLabel("Filled reply", 226, -281)
    local closedBox = rEdit(300, -274, 340)
    closedBox:SetMaxLetters(200)
    closedBox:SetScript("OnTextChanged", function(self, user)
        if user then GL.RaidDB().closedReply = self:GetText() end
    end)

    rHeading("Raid groups", -310)
    -- Buff check on the heading line of the groups, where you are looking at who is in the raid.
    local raidBuffBtn = rButton("Buff check", 530, -312, 110)
    raidBuffBtn:SetScript("OnClick", function() GL.BuffCheck(true) end)
    raidBuffBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Buff check", 1, 0.82, 0.1)
        GameTooltip:AddLine("Tells the group who has no food (Well Fed) and no flask or elixir. Only players close enough to be seen are checked; the others are listed as not checked.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    raidBuffBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local status = rLabel("", 0, -338, "GameFontDisableSmall")
    local ROLE_TAG = {
        TANK = roleIcon("TANK", 18) or "|cff5aa0ffT|r",
        HEALER = roleIcon("HEALER", 18) or "|cff40ff40H|r",
        DPS = roleIcon("DPS", 18) or "|cffff6060D|r",
    }
    local cells, selSlot = {}, nil
    local glabels, gfoots = {}, {}
    for g = 1, 8 do
        glabels[g] = rLabel("Group " .. g, (g - 1) * 80, -354, "GameFontDisableSmall")
        gfoots[g] = rLabel("", (g - 1) * 80, -524, "GameFontDisableSmall")
        for i = 1, 5 do
            local slot = (g - 1) * 5 + i
            local c = CreateFrame("Button", nil, rc, "BackdropTemplate")
            c:SetSize(77, 28)
            c:SetPoint("TOPLEFT", (g - 1) * 80, -368 - (i - 1) * 30)
            c:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
            c.fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            c.fs:SetPoint("LEFT", 4, 0)
            c.fs:SetWidth(70)
            c.fs:SetJustifyH("LEFT")
            c.fs:SetWordWrap(false)
            c.gsFs = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            c.gsFs:SetPoint("RIGHT", -4, 0)
            c.gsFs:SetJustifyH("RIGHT")
            c.slot, c.g, c.i = slot, g, i
            c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            c:SetScript("OnClick", function(self, btn)
                if btn == "RightButton" then
                    -- Like the game's raid panel: assist, main tank, leader, loot master...
                    local k = GL.RaidDB().plan[slot]
                    if k then GL.RaidMemberMenu(self, k) end
                    return
                end
                if not selSlot then
                    if GL.RaidDB().plan[slot] then selSlot = slot end
                elseif selSlot == slot then
                    selSlot = nil
                else
                    GL.RaidSwap(selSlot, slot)
                    selSlot = nil
                end
                GL.RefreshRaid()
            end)
            c:SetScript("OnEnter", function(self)
                if not self.key then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(GL.Short(self.key), 1, 0.82, 0.1)
                if self.info then
                    GameTooltip:AddLine(("%s, %s%s%s"):format(className(self.info.class), ROLE_LABEL[self.info.role] or "DPS",
                        self.info.ilvl and (", ilvl " .. self.info.ilvl) or "",
                        self.info.gs and (", GS " .. self.info.gs) or ""), 1, 1, 1)
                    GameTooltip:AddLine("Currently in group " .. self.info.subgroup, 0.7, 0.7, 0.7)
                    GameTooltip:AddLine("Right-click: assistant, main tank, main assist, leader, loot master", 0.6, 0.8, 1)
                else
                    GameTooltip:AddLine("Not in your group right now", 0.7, 0.7, 0.7)
                end
                GameTooltip:Show()
            end)
            c:SetScript("OnLeave", function() GameTooltip:Hide() end)
            cells[slot] = c
        end
    end

    -- The grid grows with the window; GS shows inside the cells when they are wide enough.
    local colW, showGS = 80, false
    local function relayout()
        local w = math.floor((raidPanel:GetWidth() or 640) - 4)
        colW = math.max(80, math.min(170, math.floor(w / 8)))
        showGS = colW >= 112
        rc:SetWidth(colW * 8)
        for g = 1, 8 do
            glabels[g]:ClearAllPoints()
            glabels[g]:SetPoint("TOPLEFT", (g - 1) * colW, -354)
            gfoots[g]:ClearAllPoints()
            gfoots[g]:SetPoint("TOPLEFT", (g - 1) * colW, -524)
        end
        for _, c in pairs(cells) do
            c:SetSize(colW - 3, 28)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", (c.g - 1) * colW, -368 - (c.i - 1) * 30)
            c.fs:SetWidth(colW - 3 - 8 - (showGS and 34 or 0))
            c.gsFs:SetShown(showGS)
        end
    end
    raidPanel:SetScript("OnSizeChanged", relayout)

    -- LFM announcer ------------------------------------------------------
    rHeading("LFM announcer", -566)
    rLabel("Message", 0, -602)
    local lfmBox = rEdit(70, -598, 570)
    lfmBox:SetMaxLetters(250)
    lfmBox:SetScript("OnTextChanged", function(self, user)
        if user then
            GL.RaidDB().lfmText = self:GetText()
            GL.RefreshRaid()
        end
    end)
    rLabel("Placeholders: %raid%  %wanted%  %loot_rules%  %size%  %current%  %min_gs%  %closed%", 70, -626, "GameFontDisableSmall")

    local function lfmChannelEntries()
        local list = {
            { label = "Guild", value = "GUILD" }, { label = "Say", value = "SAY" },
            { label = "Yell", value = "YELL" }, { label = "Party / Raid", value = "GROUP" },
        }
        local ch = { GetChannelList() }
        for i = 1, #ch, 3 do
            if ch[i + 1] then list[#list + 1] = { label = ch[i] .. ". " .. ch[i + 1], value = "CH:" .. ch[i + 1] } end
        end
        return list
    end
    local function lfmChannelText()
        local v = GL.RaidDB().lfmChannel
        for _, e in ipairs(lfmChannelEntries()) do
            if e.value == v then return e.label end
        end
        return tostring(v)
    end
    local function repeatEntries()
        local list = { { label = "Off", value = 0 } }
        for _, m in ipairs({ 1, 2, 3, 5, 10 }) do list[#list + 1] = { label = "Every " .. m .. " min", value = m } end
        return list
    end
    local function repeatText()
        local v = GL.RaidDB().lfmEvery or 0
        return v == 0 and "Off" or ("Every " .. v .. " min")
    end
    rLabel("Post to", 0, -660)
    makeDropdown(60, -655, 190, lfmChannelEntries, isField("lfmChannel"), setField("lfmChannel"), lfmChannelText)
    rLabel("Repeat", 270, -660)
    makeDropdown(325, -655, 130, repeatEntries, isField("lfmEvery"),
        function(v) GL.RaidDB().lfmEvery = v; GL.LfmReset(); GL.RefreshRaid() end, repeatText)
    local lfmPost = rButton("Post now", 480, -655, 110)
    lfmPost:SetScript("OnClick", function() GL.LfmPost(false) end)
    local lfmPreview = rLabel("", 70, -688, "GameFontHighlightSmall")
    lfmPreview:SetWidth(560)
    lfmPreview:SetJustifyH("LEFT")

    -- template menu
    local tmenu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    tmenu:SetFrameStrata("DIALOG")
    flatBackdrop(tmenu, T.btn, T.gold)
    tmenu:Hide()
    tmenu.items = {}
    raidPanel.tmenu = tmenu
    local function showTemplates()
        if tmenu:IsShown() then tmenu:Hide() return end
        if MenuUtil and MenuUtil.CreateContextMenu then
            if pcall(MenuUtil.CreateContextMenu, loadBtn, function(_, root) fillTemplateMenu(root) end) then return end
        end
        local names = GL.RaidTemplateNames()
        if #names == 0 then
            GL.Print("No templates saved yet. Type a name and press Save.")
            return
        end
        tmenu:ClearAllPoints()
        tmenu:SetPoint("TOPLEFT", loadBtn, "BOTTOMLEFT", 0, -2)
        for i, name in ipairs(names) do
            local it = tmenu.items[i]
            if not it then
                it = CreateFrame("Button", nil, tmenu)
                it:SetSize(168, 18)
                it:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 18)
                it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                it.text:SetPoint("LEFT", 4, 0)
                local hl = it:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.15)
                it.del = CreateFrame("Button", nil, tmenu)
                it.del:SetSize(18, 18)
                it.del:SetPoint("LEFT", it, "RIGHT", 0, 0)
                local x = it.del:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                x:SetAllPoints()
                x:SetText("|cffff6060x|r")
                it.del:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Delete template")
                end)
                it.del:SetScript("OnLeave", function() GameTooltip:Hide() end)
                tmenu.items[i] = it
            end
            it.text:SetText(name)
            it:SetScript("OnClick", function()
                tmenu:Hide()
                nameBox:SetText(name)
                GL.RaidLoadTemplate(name)
            end)
            it.del:SetScript("OnClick", function()
                tmenu:Hide()
                GL.RaidDeleteTemplate(name)
            end)
            it:Show()
            it.del:Show()
        end
        for i = #names + 1, #tmenu.items do
            tmenu.items[i]:Hide()
            tmenu.items[i].del:Hide()
        end
        tmenu:SetSize(192, #names * 18 + 4)
        tmenu:Show()
    end

    -- actions
    managerBtn:SetScript("OnClick", function()
        local r = GL.RaidDB()
        r.on = not r.on
        GL.Print("Raid manager " .. (r.on and "|cff40ff40on|r (auto-response active)." or "|cffff6060off|r."))
        GL.RefreshRaid()
    end)
    lootBtn:SetScript("OnClick", function() GL.RaidSendLoot() end)
    fillBtn:SetScript("OnClick", function() selSlot = nil; GL.RaidAutoFill() end)
    applyBtn:SetScript("OnClick", function() GL.RaidApply() end)
    resetBtn:SetScript("OnClick", function() selSlot = nil; GL.RaidResetPlan() end)
    saveBtn:SetScript("OnClick", function()
        if GL.RaidSaveTemplate(nameBox:GetText()) then nameBox:ClearFocus() end
    end)
    if not loadBtn.isDropdown then loadBtn:SetScript("OnClick", showTemplates) end
    replyBox:SetScript("OnTextChanged", function(self, user)
        if user then GL.RaidDB().reply = self:GetText() end
    end)

    function GL.RefreshRaid()
        relayout()
        local r = GL.RaidDB()
        local ms, by = GL.RaidSyncPlan()
        managerBtn:SetText("Raid manager: " .. (r.on and "ON" or "OFF"))
        managerBtn:Paint(managerBtn:IsMouseOver())
        for _, cb in ipairs(checks) do cb:SetChecked(r[cb.key]) end
        if not lfmBox:HasFocus() then lfmBox:SetText(r.lfmText or "") end
        lfmPreview:SetText("|cffb0b0b0Preview:|r " .. GL.LfmText() .. (((r.lfmEvery or 0) > 0 and not r.on)
            and "|n|cffffa040The timer only posts while Raid manager is ON and spots are still open.|r" or ""))
        local act = GL.RaidActiveInfo()
        if act then
            setupInfo:SetText(("|cffffd100Setup:|r %s%s|n|cffb0b0b0%d tanks, %d healers, %d damage|r"):format(
                act.name, act.changed and " |cffffa040(changed)|r" or "", r.wantTanks, r.wantHealers, r.wantDps))
        else
            setupInfo:SetText("|cff808080No setup loaded. Pick one from the list.|r")
        end
        for _, d in ipairs(dropdowns) do
            if d.frame.isDropdown then
                if d.frame.GenerateMenu then pcall(d.frame.GenerateMenu, d.frame) end
            else
                d.frame:SetText(d.textOf())
            end
        end
        if not replyBox:HasFocus() then replyBox:SetText(r.reply or "") end
        if not minBox:HasFocus() then minBox:SetText((r.minGS or 0) > 0 and tostring(r.minGS) or "") end
        if not closedBox:HasFocus() then closedBox:SetText(r.closedReply or "") end
        for _, b in ipairs(spotBtns) do
            local closed = (b.kind == "class" and r.closed or r.closedRoles)[b.id]
            local icon = b.kind == "class" and classIcon(b.id, 18) or ((roleIcon(b.id, 18) or "") .. (roleIcon(b.id, 18) and " " or ""))
            if closed then
                b:SetText(icon .. "|cffffffff" .. b.label .. "|r")
            elseif b.kind == "class" then
                b:SetText(icon .. colorClass(b.id, b.label))
            else
                b:SetText(icon .. b.label)
            end
            b:Paint(b:IsMouseOver())
        end

        local inRaid = IsInRaid()
        local mism = GL.RaidMismatches()
        applyBtn:SetText(mism > 0 and ("Apply groups (" .. mism .. ")") or "Apply groups")
        if inRaid and GL.RaidCanManage() and mism > 0 then applyBtn:Enable() else applyBtn:Disable() end
        if #ms > 0 then fillBtn:Enable() else fillBtn:Disable() end

        local tanks, healers, dps = 0, 0, 0
        for _, m in ipairs(ms) do
            if m.role == "TANK" then tanks = tanks + 1 elseif m.role == "HEALER" then healers = healers + 1 else dps = dps + 1 end
        end
        local note
        if not IsInGroup() then note = "You are not in a group. Load a template to plan ahead."
        elseif not inRaid then note = "You are in a party. Convert to a raid to use groups 2-8."
        elseif not GL.RaidCanManage() then note = "You need raid leader or assist to apply groups."
        else note = mism > 0 and (mism .. " player(s) are not in their planned group yet.") or "Groups match the plan." end
        status:SetText(note)

        for slot, c in pairs(cells) do
            local key = r.plan[slot]
            local m = key and by[key]
            c.key, c.info = key, m
            local g = math.ceil(slot / 5)
            local low = m and GL.GSBelowMin(m.gs)
            local gsText = m and m.gs and ((m.gsApprox and "~" or "") .. m.gs) or ""
            c.gsFs:SetText(low and ("|cffff4040" .. gsText .. "|r") or gsText)
            if not key then
                c.fs:SetText("")
                c:SetBackdropColor(0, 0, 0, 0.30)
            elseif m then
                c.fs:SetText(GL.RaidMarks(m) .. (ROLE_TAG[m.role] or ROLE_TAG.DPS) .. " " .. classIcon(m.class, 24) .. colorClass(m.class, GL.Short(key))
                    .. (low and " |cffff4040!|r" or ""))
                if inRaid and m.subgroup ~= g then c:SetBackdropColor(0.45, 0.27, 0.05, 0.9) else c:SetBackdropColor(1, 1, 1, 0.08) end
            else
                c.fs:SetText("|cff808080" .. GL.Short(key) .. "|r")
                c:SetBackdropColor(0, 0, 0, 0.30)
            end
            if selSlot == slot then c:SetBackdropBorderColor(unpack(T.gold))
            elseif low then c:SetBackdropBorderColor(1, 0.25, 0.25, 1)
            else c:SetBackdropBorderColor(unpack(T.line)) end
        end

        -- Per group: average gear score of the players planned there.
        local gSum, gN, gI, tSum, tN, iSum, iN, underMinN = {}, {}, {}, 0, 0, 0, 0, 0
        for slot, key in pairs(r.plan) do
            local m = by[key]
            if m then
                if GL.GSBelowMin(m.gs) then underMinN = underMinN + 1 end
                local g = math.ceil(slot / 5)
                gI[g] = (gI[g] or 0) + 1
                if m.gs then
                    gSum[g], gN[g] = (gSum[g] or 0) + m.gs, (gN[g] or 0) + 1
                    tSum, tN = tSum + m.gs, tN + 1
                end
                if m.ilvl then iSum, iN = iSum + m.ilvl, iN + 1 end
            end
        end
        for g = 1, 8 do
            gfoots[g]:SetText(gN[g] and ("Avg GS |cffffd21a%d|r"):format(math.floor(gSum[g] / gN[g] + 0.5)) or "")
        end

        -- Left panel: plain labels (gold) and values (white), grouped under short headings.
        local size = GL.RaidTargetSize(#ms)
        local wantT, wantH, wantD = GL.RaidTargets(size)
        local need = GL.RaidNeeds()
        local GOLD, GREEN, ORANGE, RED, WHITE = "|cffffd100", "|cff40ff40", "|cffffa040", "|cffff6060", "|cffffffff"
        local function row(label, value) return GOLD .. label .. "|r  " .. value .. "|r" end
        local function ic(role) return (roleIcon(role, 20) or "") .. " " end
        local function ratio(have, want)
            return ((have >= want) and GREEN or ORANGE) .. have .. "|r" .. WHITE .. " / " .. want .. "|r"
        end
        local L = {}
        if not IsInGroup() then
            L[#L + 1] = "|cff808080Not in a group yet.|r"
        end
        L[#L + 1] = row("Raid manager:", r.on and (GREEN .. "ON") or (RED .. "OFF"))
        L[#L + 1] = row("Members:", ((#ms >= size) and GREEN or WHITE) .. #ms .. "|r" .. WHITE .. " / " .. size)
        L[#L + 1] = ""
        L[#L + 1] = GOLD .. "Roles|r"
        L[#L + 1] = ic("TANK") .. WHITE .. "Tanks|r  " .. ratio(tanks, wantT)
        L[#L + 1] = ic("HEALER") .. WHITE .. "Healers|r  " .. ratio(healers, wantH)
        L[#L + 1] = ic("DPS") .. WHITE .. "Damage|r  " .. ratio(dps, wantD)
        L[#L + 1] = ""
        L[#L + 1] = GOLD .. "Gear|r"
        L[#L + 1] = row("Avg ilvl:", WHITE .. (iN > 0 and math.floor(iSum / iN + 0.5) or "?"))
        L[#L + 1] = row("Avg GS:", WHITE .. (tN > 0 and math.floor(tSum / tN + 0.5) or "?"))
        if (r.minGS or 0) > 0 then
            L[#L + 1] = row("Under " .. r.minGS .. ":", ((underMinN > 0) and RED or GREEN) .. underMinN)
        end
        L[#L + 1] = ""
        L[#L + 1] = GOLD .. "Loot|r"
        L[#L + 1] = WHITE .. GL.RaidLootText() .. "|r"
        L[#L + 1] = ""
        L[#L + 1] = GOLD .. "Still needed|r"
        if need.total == 0 then
            L[#L + 1] = GREEN .. "Nobody, the raid is full|r"
        else
            if need.tank > 0 then L[#L + 1] = ic("TANK") .. WHITE .. need.tank .. " tank" .. (need.tank > 1 and "s" or "") .. "|r" end
            if need.healer > 0 then L[#L + 1] = ic("HEALER") .. WHITE .. need.healer .. " healer" .. (need.healer > 1 and "s" or "") .. "|r" end
            if need.dps > 0 then L[#L + 1] = ic("DPS") .. WHITE .. need.dps .. " damage|r" end
        end
        -- Spots switched off under Open spots, with their icons.
        local closed = {}
        for _, c in ipairs(GL.RAID_CLASSES) do
            if r.closed[c] then closed[#closed + 1] = classIcon(c, 20) .. colorClass(c, GL.ClassName(c)) end
        end
        for _, role in ipairs(GL.RAID_ROLES) do
            if r.closedRoles[role] then closed[#closed + 1] = ic(role) .. WHITE .. ({ TANK = "Tank", HEALER = "Healer", DPS = "DPS" })[role] .. "|r" end
        end
        L[#L + 1] = ""
        L[#L + 1] = GOLD .. "Filled spots|r"
        if #closed == 0 then
            L[#L + 1] = "|cff808080none|r"
        else
            for _, c in ipairs(closed) do L[#L + 1] = c end
        end
        raidSideText:SetText(table.concat(L, "\n"))
    end
    end

end

-- Suggestions while typing. collect(q) returns up to 7 entries { name, tag, class | label, rank, ... };
-- onPick(entry) is called when one is clicked (default: put its name in the box).
local function attachSuggestions(box, pp, collect, onPick)
    local sug = CreateFrame("Frame", nil, pp, "BackdropTemplate")
    sug:SetFrameStrata("DIALOG")
    sug:SetWidth(math.max(170, box:GetWidth()))
    sug:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2)
    flatBackdrop(sug, T.btn, T.gold)
    sug:Hide()
    sug.items = {}

    local function showSuggestions()
        local q = strtrim(box:GetText() or "")
        if q == "" or not box:HasFocus() then sug:Hide() return end
        local list = collect(q)
        if #list == 0 then sug:Hide() return end
        local w = math.max(170, box:GetWidth())
        for i, e in ipairs(list) do
            local it = sug.items[i]
            if not it then
                it = CreateFrame("Button", nil, sug)
                it:SetSize(w - 4, 18)
                it:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 18)
                it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                it.text:SetPoint("LEFT", 4, 0)
                it.text:SetJustifyH("LEFT")
                it.text:SetWordWrap(false)
                it.tag = it:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                it.tag:SetPoint("RIGHT", -4, 0)
                it.tag:SetJustifyH("RIGHT")
                it.tag:SetWordWrap(false)
                local hl = it:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.15)
                sug.items[i] = it
            end
            local tagW = e.tag and math.min(110, #e.tag * 6) or 0
            it.tag:SetWidth(tagW)
            it.text:SetWidth(w - 12 - tagW)
            it.text:SetText(e.label or (e.class and colorClass(e.class, e.name) or e.name))
            it.tag:SetText(e.tag or "")
            it.entry = e
            it:SetScript("OnEnter", function(self)
                local en = self.entry
                if en and en.id then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(en.id) end
                    GameTooltip:SetHyperlink("item:" .. en.id)
                    GameTooltip:Show()
                end
            end)
            it:SetScript("OnLeave", function() GameTooltip:Hide() end)
            it:SetScript("OnClick", function()
                if onPick then
                    onPick(e)
                else
                    box:SetText(e.name)
                    box:SetCursorPosition(#e.name)
                end
                sug:Hide()
            end)
            it:Show()
        end
        for i = #list + 1, #sug.items do sug.items[i]:Hide() end
        sug:SetHeight(#list * 18 + 4)
        sug:Show()
    end
    box:HookScript("OnTextChanged", function(_, user) if user then showSuggestions() end end)
    box:HookScript("OnEditFocusGained", function() GL.RequestGuildRoster() end)
    box:HookScript("OnEditFocusLost", function() C_Timer.After(0.2, function() sug:Hide() end) end)
    box:HookScript("OnEnterPressed", function() sug:Hide() end)
    box:HookScript("OnEscapePressed", function() sug:Hide() end)
end

-- Names of players: friends, guild, your group and your player book.
local function nameCollector(includeMe)
    return function(q)
        q = q:lower()
        local out, seen = {}, {}
        local function add(name, tag, class)
            if not name or name == "" then return end
            local short = GL.Short(name)
            -- Your own character is spelled differently by the guild list, the group and chat:
            -- show it once, under one spelling.
            if GL.IsMe(name) or GL.IsMe(short) then
                if not includeMe then return end
                short = GL.Short(GL.me)
            end
            local low = short:lower()
            if seen[low] then return end
            local rank = (low:sub(1, #q) == q) and 1 or (low:find(" " .. q, 1, true) and 2)
            if not rank then return end
            seen[low] = true
            out[#out + 1] = { name = short, tag = tag, class = class, rank = rank }
        end
        local nf = (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetNumFriends())
            or (GetNumFriends and GetNumFriends()) or 0
        for i = 1, nf do
            local info = C_FriendList and C_FriendList.GetFriendInfoByIndex and C_FriendList.GetFriendInfoByIndex(i)
            local name = info and info.name or (GetFriendInfo and (GetFriendInfo(i)))
            add(name, "friend")
        end
        for i = 1, (GetNumGuildMembers() or 0) do
            local name, _, _, _, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
            add(name, "guild", classFile)
        end
        for _, g in ipairs(GL.GetGroupInfo()) do add(GL.Short(g.key), "group", g.class) end
        for key, p in pairs(GL.db.players or {}) do add(GL.Short(key), "book", p.class) end
        -- The group shows "Lola", the guild "Lola Moure": one player. Keep the full name.
        local merged = {}
        for _, e in ipairs(out) do
            local dup = false
            if not e.name:find(" ", 1, true) then
                local prefix = e.name:lower() .. " "
                for _, f in ipairs(out) do
                    if f ~= e and f.name:lower():sub(1, #prefix) == prefix
                        and (not e.class or not f.class or e.class == f.class) then
                        dup = true
                        break
                    end
                end
            end
            if not dup then merged[#merged + 1] = e end
        end
        out = merged
        table.sort(out, function(x, y)
            if x.rank ~= y.rank then return x.rank < y.rank end
            return x.name:lower() < y.name:lower()
        end)
        while #out > 7 do out[#out] = nil end
        return out
    end
end

-- Item names for soft reserves: the Dungeon Journal's loot lists (if that add-on is installed) and
-- what your own loot log has seen. Picking one remembers its item id.
local itemIndex, itemById
local function buildItemIndex()
    local idx, seen, byId = {}, {}, {}
    local ns = _G.ForeverDungeonJournal_NS
    if ns and type(ns.DB) == "table" then
        for dname, d in pairs(ns.DB) do
            for _, boss in ipairs(type(d) == "table" and d.bosses or {}) do
                for _, it in ipairs(boss.loot or {}) do
                    local id, name = it[1], it[2]
                    if id and name and not seen[id] then
                        seen[id] = true
                        local entry = { id = id, name = name, q = it[4] or 3, tag = dname, boss = boss.name }
                        idx[#idx + 1] = entry
                        byId[id] = entry
                    end
                end
            end
        end
    end
    return idx, byId
end

-- "Boss, Dungeon" for an item id, from the Dungeon Journal's loot lists (nil when unknown).
itemSource = function(id)
    if not itemIndex then itemIndex, itemById = buildItemIndex() end
    local e = id and itemById[id]
    return e and ((e.boss and (e.boss .. ", ") or "") .. e.tag) or nil
end

local function itemCollector(q)
    q = q:lower()
    if not itemIndex then itemIndex, itemById = buildItemIndex() end
    local out, seen = {}, {}
    local function consider(id, name, quality, tag)
        if not name or (id and seen[id]) then return end
        local low = name:lower()
        local rank = (low:sub(1, #q) == q) and 1 or (low:find(" " .. q, 1, true) and 2)
            or (#q >= 3 and low:find(q, 1, true) and 3)
        if not rank then return end
        if id then seen[id] = true end
        out[#out + 1] = {
            id = id, name = name, tag = tag, rank = rank, q = quality,
            label = (GL.QUALITY_COLOR[quality or 0] or "|cffffffff") .. name .. "|r",
        }
    end
    for _, it in ipairs(GL.LootList()) do
        consider(it.id, it.link:match("%[(.-)%]"), it.q, "your loot log")
    end
    for _, it in ipairs(itemIndex) do consider(it.id, it.name, it.q, it.tag) end
    table.sort(out, function(x, y)
        if x.rank ~= y.rank then return x.rank < y.rank end
        return x.name:lower() < y.name:lower()
    end)
    while #out > 7 do out[#out] = nil end
    return out
end

-- A window with a big text box: paste text in, or fill it with something to copy.
-- o = { title, info, text, importLabel, onImport(text) -> message, fillLabel, onFill() -> text }
local textDlg
function GL.ShowTextDialog(o)
    if not textDlg then
        local d = CreateFrame("Frame", "GuildLockoutsTextDialog", UIParent, "BackdropTemplate")
        d:SetSize(500, 338)
        d:SetPoint("CENTER")
        d:SetFrameStrata("DIALOG")
        d:EnableMouse(true)
        flatBackdrop(d, T.bg, T.gold)
        tinsert(UISpecialFrames, "GuildLockoutsTextDialog")
        d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        d.title:SetPoint("TOPLEFT", 16, -14)
        d.info = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        d.info:SetPoint("TOPLEFT", 16, -44)
        d.info:SetWidth(468)
        d.info:SetJustifyH("LEFT")
        local holder = CreateFrame("Frame", nil, d, "BackdropTemplate")
        holder:SetPoint("TOPLEFT", 16, -96)
        holder:SetSize(468, 170)
        flatBackdrop(holder, { 0.04, 0.035, 0.03, 1 }, T.line)
        local scroll = CreateFrame("ScrollFrame", "GuildLockoutsTextScroll", holder, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 6, -6)
        scroll:SetPoint("BOTTOMRIGHT", -26, 6)
        local eb = CreateFrame("EditBox", nil, scroll)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFontObject("GameFontHighlightSmall")
        eb:SetWidth(430)
        eb:SetMaxLetters(0)
        eb:SetScript("OnEscapePressed", eb.ClearFocus)
        eb:SetScript("OnTextChanged", function(self)
            local txt = self:GetText() or ""
            local lines = select(2, txt:gsub("\n", "\n")) + 1 + math.floor(#txt / 70)
            self:SetHeight(math.max(158, lines * 14 + 8))
        end)
        scroll:SetScrollChild(eb)
        scroll:SetScript("OnMouseDown", function() eb:SetFocus() end)
        d.box = eb
        d.status = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        d.status:SetPoint("BOTTOMLEFT", 16, 50)
        d.status:SetWidth(468)
        d.status:SetJustifyH("LEFT")
        d.go = flatButton(d)
        d.go:SetSize(110, 24)
        d.go:SetPoint("BOTTOMLEFT", 16, 16)
        d.fill = flatButton(d)
        d.fill:SetSize(200, 24)
        d.fill:SetPoint("LEFT", d.go, "RIGHT", 8, 0)
        local close = flatButton(d)
        close:SetSize(90, 24)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        close:SetText("Close")
        close:SetScript("OnClick", function() d:Hide() end)
        textDlg = d
    end
    local d = textDlg
    d.title:SetText(o.title or "")
    d.info:SetText(o.info or "")
    d.status:SetText("")
    d.box:SetText(o.text or "")
    d.go:SetText(o.importLabel or "Import")
    d.go:SetScript("OnClick", function() d.status:SetText(o.onImport(d.box:GetText()) or "") end)
    if o.onFill then
        d.fill:SetText(o.fillLabel or "Fill with my current data")
        d.fill:SetScript("OnClick", function()
            d.box:SetText(o.onFill() or "")
            d.box:SetFocus()
            d.box:HighlightText()
        end)
        d.fill:Show()
    else
        d.fill:Hide()
    end
    d:Show()
end

-- Notes and tags for one player of the player book.
local noteDlg
function GL.ShowNoteDialog(key)
    local p = GL.PlayerGet(key)
    if not p then return end
    if not noteDlg then
        local d = CreateFrame("Frame", "GuildLockoutsNoteDialog", UIParent, "BackdropTemplate")
        d:SetSize(470, 236)
        d:SetPoint("CENTER")
        d:SetFrameStrata("DIALOG")
        d:EnableMouse(true)
        flatBackdrop(d, T.bg, T.gold)
        tinsert(UISpecialFrames, "GuildLockoutsNoteDialog")
        d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        d.title:SetPoint("TOPLEFT", 16, -14)
        local tagLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        tagLabel:SetPoint("TOPLEFT", 16, -46)
        tagLabel:SetText("Tags (click to switch on or off)")
        d.tagBtns = {}
        for i, tag in ipairs(GL.PLAYER_TAGS) do
            local b = flatButton(d)
            b:SetSize(104, 24)
            b:SetPoint("TOPLEFT", 16 + ((i - 1) % 4) * 110, -68 - math.floor((i - 1) / 4) * 30)
            b:SetText((GL.PLAYER_TAGS_BAD[tag] and "|cffff8080" or "|cff90ff90") .. tag .. "|r")
            b:SetScript("OnClick", function()
                local pp = GL.PlayerGet(d.key)
                if not pp then return end
                pp.tags = pp.tags or {}
                pp.tags[tag] = (not pp.tags[tag]) or nil
                b:SetActive(pp.tags[tag] and true or false)
                GL.RequestRefresh()
            end)
            d.tagBtns[tag] = b
        end
        local noteLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        noteLabel:SetPoint("TOPLEFT", 16, -136)
        noteLabel:SetText("Note")
        d.box = newEditBox(d)
        d.box:SetSize(438, 26)
        d.box:SetPoint("TOPLEFT", 16, -156)
        flatBackdrop(d.box, { 0.04, 0.035, 0.03, 1 }, T.line)
        d.box:SetFontObject("GameFontHighlightSmall")
        d.box:SetTextInsets(8, 8, 0, 0)
        d.box:SetAutoFocus(false)
        d.box:SetMaxLetters(120)
        d.box:SetScript("OnEscapePressed", d.box.ClearFocus)
        d.box:SetScript("OnEnterPressed", d.box.ClearFocus)
        d.box:SetScript("OnTextChanged", function(self, user)
            if not user then return end
            local pp = GL.PlayerGet(d.key)
            if not pp then return end
            local text = strtrim(self:GetText())
            pp.note = text ~= "" and text or nil
            GL.RequestRefresh()
        end)
        local done = flatButton(d)
        done:SetSize(100, 24)
        done:SetPoint("BOTTOMRIGHT", -16, 16)
        done:SetText("Done")
        done:SetScript("OnClick", function() d:Hide() end)
        noteDlg = d
    end
    noteDlg.key = p.key
    noteDlg.title:SetText("Notes: " .. GL.Short(p.key))
    for tag, b in pairs(noteDlg.tagBtns) do b:SetActive(p.tags and p.tags[tag] and true or false) end
    noteDlg.box:SetText(p.note or "")
    noteDlg:Show()
end

local function buildWishSide(panel, caption)
    local wp = panel("wish")
    caption(wp, "SHOW", -14)
    local function item(label, y, key)
        local it = navItem(wp, label, y, function()
            wishView = key
            updateNav()
            render()
        end)
        it.group, it.key = "wish", key
        navItems[#navItems + 1] = it
    end
    item("Everything", -34, "all")
    item("My character", -60, "mine")
    item("Friends and others", -86, "others")
    item("Still missing", -112, "missing")
    item("Got it", -138, "got")

    -- Bar above the list: who it is for, which item, Add.
    wishBar = CreateFrame("Frame", nil, frame)
    wishBar:SetHeight(24)
    wishBar:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 12, -(HEADER_H + TAB_H + 54))
    wishBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 54))
    wishBar:Hide()
    local fl = wishBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fl:SetPoint("LEFT", 0, 0)
    fl:SetText("For")
    local ownerBox = newEditBox(wishBar)
    ownerBox:SetSize(130, 24)
    ownerBox:SetPoint("LEFT", 30, 0)
    flatBackdrop(ownerBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    ownerBox:SetFontObject("GameFontHighlightSmall")
    ownerBox:SetTextInsets(8, 8, 0, 0)
    ownerBox:SetAutoFocus(false)
    ownerBox:SetMaxLetters(40)
    ownerBox:SetScript("OnEscapePressed", ownerBox.ClearFocus)
    attachSuggestions(ownerBox, wishBar, nameCollector(true))
    local il = wishBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    il:SetPoint("LEFT", ownerBox, "RIGHT", 14, 0)
    il:SetText("Item")
    local itemBox = newEditBox(wishBar)
    itemBox:SetSize(260, 24)
    itemBox:SetPoint("LEFT", il, "RIGHT", 8, 0)
    flatBackdrop(itemBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    itemBox:SetFontObject("GameFontHighlightSmall")
    itemBox:SetTextInsets(8, 8, 0, 0)
    itemBox:SetAutoFocus(false)
    itemBox:SetMaxLetters(250)
    itemBox:SetScript("OnEscapePressed", itemBox.ClearFocus)
    local picked
    attachSuggestions(itemBox, wishBar, itemCollector, function(e)
        picked = e.id and { id = e.id, name = e.name, q = e.q } or nil
        itemBox:SetText(e.name)
        itemBox:SetCursorPosition(#e.name)
    end)
    local function add()
        local pid, pname, pq
        if picked and picked.name == itemBox:GetText() then pid, pname, pq = picked.id, picked.name, picked.q end
        if GL.WishAdd(ownerBox:GetText(), itemBox:GetText(), pid, pname, pq) then
            itemBox:SetText("")
            picked = nil
            itemBox:SetFocus()
        end
    end
    itemBox:SetScript("OnEnterPressed", add)
    local addBtn = flatButton(wishBar)
    addBtn:SetSize(100, 24)
    addBtn:SetPoint("LEFT", itemBox, "RIGHT", 8, 0)
    addBtn:SetText("Add to wishlist")
    addBtn:SetScript("OnClick", add)
    -- Start with your own character in the "For" box.
    wishBar:SetScript("OnShow", function()
        if ownerBox:GetText() == "" and GL.me then ownerBox:SetText(GL.Short(GL.me)) end
    end)
    -- Shift-click an item while the item box has focus.
    if ChatEdit_InsertLink and hooksecurefunc then
        hooksecurefunc("ChatEdit_InsertLink", function(link)
            if link and itemBox:HasFocus() then itemBox:Insert(link) end
        end)
    end
end

local function buildLootSide(panel, caption)
    local lp = panel("loot")
    caption(lp, "SHOW", -14)
    local function item(label, y, group, key, setter)
        local it = navItem(lp, label, y, function()
            setter(key)
            updateNav()
            render()
        end)
        it.group, it.key = group, key
        navItems[#navItems + 1] = it
    end
    item("Loot log", -34, "loot", "log", function(k) lootView = k; layoutForMode() end)
    item("Per player", -60, "loot", "players", function(k) lootView = k; layoutForMode() end)
    item("Soft reserves", -86, "loot", "sr", function(k) lootView = k; layoutForMode() end)
    caption(lp, "LOWEST QUALITY", -130)
    item("|cff1eff00Uncommon|r and up", -150, "lootq", 2, function(k) lootQ = k end)
    item("|cff0070ddRare|r and up", -176, "lootq", 3, function(k) lootQ = k end)
    item("|cffa335eeEpic|r and up", -202, "lootq", 4, function(k) lootQ = k end)
    local clear = flatButton(lp)
    clear:SetSize(SIDE_W - 24, 22)
    clear:SetPoint("TOPLEFT", 12, -248)
    clear:SetText("Clear loot log")
    clear:SetScript("OnClick", function() GL.LootClear() end)
    local postSR = flatButton(lp)
    postSR:SetSize(SIDE_W - 24, 22)
    postSR:SetPoint("TOPLEFT", 12, -278)
    postSR:SetText("Post reserves to group")
    postSR:SetScript("OnClick", function() GL.SRPost() end)

    -- Soft reserves: a bar above the list to add a reservation.
    srBar = CreateFrame("Frame", nil, frame)
    srBar:SetHeight(24)
    srBar:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 12, -(HEADER_H + TAB_H + 54))
    srBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 54))
    srBar:Hide()
    local pl = srBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pl:SetPoint("LEFT", 0, 0)
    pl:SetText("Player")
    local playerBox = newEditBox(srBar)
    playerBox:SetSize(130, 24)
    playerBox:SetPoint("LEFT", 52, 0)
    flatBackdrop(playerBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    playerBox:SetFontObject("GameFontHighlightSmall")
    playerBox:SetTextInsets(8, 8, 0, 0)
    playerBox:SetAutoFocus(false)
    playerBox:SetMaxLetters(40)
    playerBox:SetScript("OnEscapePressed", playerBox.ClearFocus)
    attachSuggestions(playerBox, srBar, nameCollector(true))
    local il = srBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    il:SetPoint("LEFT", playerBox, "RIGHT", 14, 0)
    il:SetText("Item")
    local itemBox = newEditBox(srBar)
    itemBox:SetSize(220, 24)
    itemBox:SetPoint("LEFT", il, "RIGHT", 8, 0)
    flatBackdrop(itemBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    itemBox:SetFontObject("GameFontHighlightSmall")
    itemBox:SetTextInsets(8, 8, 0, 0)
    itemBox:SetAutoFocus(false)
    itemBox:SetMaxLetters(250)
    itemBox:SetScript("OnEscapePressed", itemBox.ClearFocus)
    local picked -- { id, name } of a suggestion that was clicked
    attachSuggestions(itemBox, srBar, itemCollector, function(e)
        picked = e.id and { id = e.id, name = e.name, q = e.q } or nil
        itemBox:SetText(e.name)
        itemBox:SetCursorPosition(#e.name)
    end)
    local function add()
        local pid, pname
        local pq
        if picked and picked.name == itemBox:GetText() then pid, pname, pq = picked.id, picked.name, picked.q end
        if GL.SRAdd(playerBox:GetText(), itemBox:GetText(), pid, pname, pq) then
            itemBox:SetText("")
            picked = nil
            itemBox:SetFocus()
        end
    end
    itemBox:SetScript("OnEnterPressed", add)
    local addBtn = flatButton(srBar)
    addBtn:SetSize(100, 24)
    addBtn:SetPoint("LEFT", itemBox, "RIGHT", 8, 0)
    addBtn:SetText("Add reserve")
    addBtn:SetScript("OnClick", add)
    local clearAll = flatButton(srBar)
    clearAll:SetSize(80, 24)
    clearAll:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
    clearAll:SetText("Clear all")
    clearAll:SetScript("OnClick", function() GL.SRClear() end)
    local ioBtn = flatButton(srBar)
    ioBtn:SetSize(110, 24)
    ioBtn:SetPoint("LEFT", clearAll, "RIGHT", 6, 0)
    ioBtn:SetText("Import / Export")
    ioBtn:SetScript("OnClick", function()
        GL.ShowTextDialog({
            title = "Soft reserve list",
            info = "Paste a list and press Import: one line per reserve, \"Player, Item\" (or \"Player: Item\", or two spreadsheet columns). "
                .. "Item can be a link, an item id or a name; several items on one line are separated by \";\". "
                .. "To copy your list, press Fill with my current list.",
            text = "",
            importLabel = "Import",
            onImport = GL.SRImportText,
            fillLabel = "Fill with my current list",
            onFill = GL.SRExportText,
        })
    end)
    -- Shift-click an item (bags, loot window, chat) while the item box has focus: its link goes in.
    if ChatEdit_InsertLink and hooksecurefunc then
        hooksecurefunc("ChatEdit_InsertLink", function(link)
            if link and itemBox:HasFocus() then itemBox:Insert(link) end
        end)
    end
end

local function buildPlayersSide(panel, navGroup, caption)
    do
        local pp = panel("players")
        navGroup(pp, "players", "SHOW",
            { { "all", "Everyone" }, { "rated", "Rated" }, { "invite", "Auto-invite" },
              { "decline", "Auto-decline" }, { "recent", "Recent, not rated" } },
            function(k) playerView = k end)
        caption(pp, "ADD BY NAME", -176)
        local box = newEditBox(pp)
        box:SetSize(SIDE_W - 24, 24)
        box:SetPoint("TOPLEFT", 12, -194)
        flatBackdrop(box, { 0.04, 0.035, 0.03, 1 }, T.line)
        box:SetFontObject("GameFontHighlightSmall")
        box:SetTextInsets(6, 6, 0, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(40)
        box:SetScript("OnEscapePressed", box.ClearFocus)
        box:SetScript("OnEnterPressed", box.ClearFocus)
        box:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(T.gold)) end)
        box:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(T.line)) end)
        attachSuggestions(box, pp, nameCollector(false))

        local function addBtn(y, label, list)
            local b = flatButton(pp)
            b:SetSize(SIDE_W - 24, 22)
            b:SetPoint("TOPLEFT", 12, y)
            b:SetText(label)
            b:SetScript("OnClick", function()
                if GL.PlayerAdd(box:GetText(), list) then box:SetText(""); box:ClearFocus() end
            end)
        end
        addBtn(-224, "Add to auto-invite", "invite")
        addBtn(-250, "Add to auto-decline", "decline")
        -- Export / import / share bar above the list.
        playerBar = CreateFrame("Frame", nil, frame)
        playerBar:SetHeight(24)
        playerBar:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 12, -(HEADER_H + TAB_H + 54))
        playerBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 54))
        playerBar:Hide()
        local expBtn = flatButton(playerBar)
        expBtn:SetSize(120, 24)
        expBtn:SetPoint("LEFT", 0, 0)
        expBtn:SetText("Export / Share")
        expBtn:SetScript("OnClick", function() GL.ShowListDialog("export") end)
        local impBtn = flatButton(playerBar)
        impBtn:SetSize(80, 24)
        impBtn:SetPoint("LEFT", expBtn, "RIGHT", 6, 0)
        impBtn:SetText("Import")
        impBtn:SetScript("OnClick", function() GL.ShowListDialog("import") end)
        local barHint = playerBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        barHint:SetPoint("LEFT", impBtn, "RIGHT", 12, 0)
        barHint:SetText("Share the auto-invite / auto-decline lists with officers and raid leaders.")

        -- Dialog: copy the list as text, send it to the guild or group, or paste one in.
        local dlg
        function GL.ShowListDialog(kind)
            if not dlg then
                dlg = CreateFrame("Frame", "GuildLockoutsListDialog", UIParent, "BackdropTemplate")
                dlg:SetSize(520, 214)
                dlg:SetPoint("CENTER")
                dlg:SetFrameStrata("DIALOG")
                dlg:EnableMouse(true)
                flatBackdrop(dlg, T.bg, T.gold)
                tinsert(UISpecialFrames, "GuildLockoutsListDialog")
                dlg.title = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                dlg.title:SetPoint("TOPLEFT", 16, -14)
                dlg.info = dlg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                dlg.info:SetPoint("TOPLEFT", 16, -46)
                dlg.info:SetWidth(488)
                dlg.info:SetJustifyH("LEFT")
                dlg.box = newEditBox(dlg)
                dlg.box:SetSize(488, 26)
                dlg.box:SetPoint("TOPLEFT", 16, -104)
                flatBackdrop(dlg.box, { 0.04, 0.035, 0.03, 1 }, T.line)
                dlg.box:SetFontObject("GameFontHighlightSmall")
                dlg.box:SetTextInsets(8, 8, 0, 0)
                dlg.box:SetAutoFocus(false)
                dlg.box:SetMaxLetters(0)
                dlg.box:SetScript("OnEscapePressed", dlg.box.ClearFocus)
                dlg.box:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(T.gold)); if dlg.kind == "export" then self:HighlightText() end end)
                dlg.box:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(T.line)) end)
                dlg.box:SetScript("OnTextChanged", function(self, user)
                    if user and dlg.kind == "export" and dlg.text then self:SetText(dlg.text); self:HighlightText() end
                end)
                dlg.guildBtn = flatButton(dlg)
                dlg.guildBtn:SetSize(130, 24)
                dlg.guildBtn:SetPoint("BOTTOMLEFT", 16, 16)
                dlg.guildBtn:SetText("Send to guild")
                dlg.guildBtn:SetScript("OnClick", function() GL.PlayerShare("GUILD") end)
                dlg.groupBtn = flatButton(dlg)
                dlg.groupBtn:SetSize(130, 24)
                dlg.groupBtn:SetPoint("LEFT", dlg.guildBtn, "RIGHT", 8, 0)
                dlg.groupBtn:SetText("Send to group")
                dlg.groupBtn:SetScript("OnClick", function() GL.PlayerShare(GL.GroupChannel()) end)
                dlg.goBtn = flatButton(dlg)
                dlg.goBtn:SetSize(130, 24)
                dlg.goBtn:SetPoint("BOTTOMLEFT", 16, 16)
                dlg.goBtn:SetText("Import list")
                dlg.goBtn:SetScript("OnClick", function()
                    if GL.PlayerImport(dlg.box:GetText()) then dlg:Hide() end
                end)
                local close = flatButton(dlg)
                close:SetSize(90, 24)
                close:SetPoint("BOTTOMRIGHT", -16, 16)
                close:SetText("Close")
                close:SetScript("OnClick", function() dlg:Hide() end)
            end
            dlg.kind = kind
            if kind == "export" then
                local text, nI, nD = GL.PlayerExport()
                dlg.text = text
                dlg.title:SetText("Export / share player lists")
                dlg.info:SetText(("%d auto-invite and %d auto-decline players. Copy the text below (Ctrl+C) and send it to someone, "
                    .. "or press a Send button: guildmates / group members who run the add-on get a question and can accept or decline. "
                    .. "Ratings are never shared."):format(nI, nD))
                dlg.box:SetText(text)
                dlg.guildBtn:Show(); dlg.groupBtn:Show(); dlg.goBtn:Hide()
            else
                dlg.text = nil
                dlg.title:SetText("Import player lists")
                dlg.info:SetText("Paste a list exported by another player (it starts with GLP1:) and press Import. "
                    .. "Players are added to your lists. Entries you already have are kept as they are.")
                dlg.box:SetText("")
                dlg.guildBtn:Hide(); dlg.groupBtn:Hide(); dlg.goBtn:Show()
            end
            dlg:Show()
            dlg.box:SetFocus()
        end

        local hint = pp:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("TOPLEFT", 12, -282)
        hint:SetWidth(SIDE_W - 24)
        hint:SetJustifyH("LEFT")
        hint:SetText("Lists act only while Raid manager is ON: whispers asking for a spot are invited or declined for you.")
    end

end

local function buildWhispersSide(panel, navGroup, caption)
    do
        local wp = panel("whispers")
        navGroup(wp, "whispers", "SHOW",
            { { "requests", "Requests" }, { "pending", "Not answered" }, { "all", "All whispers" } },
            function(k) whisperView = k end)
        -- Decline reply: a wide bar above the list, so it is easy to read and edit.
        whisperBar = CreateFrame("Frame", nil, frame)
        whisperBar:SetHeight(24)
        whisperBar:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 12, -(HEADER_H + TAB_H + 54))
        whisperBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 54))
        whisperBar:Hide()
        local lbl = whisperBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        lbl:SetPoint("LEFT", 0, 0)
        lbl:SetText("Decline reply")
        local box = newEditBox(whisperBar)
        box:SetPoint("TOPLEFT", 100, 0)
        box:SetPoint("BOTTOMRIGHT", 0, 0)
        flatBackdrop(box, { 0.04, 0.035, 0.03, 1 }, T.line)
        box:SetFontObject("GameFontHighlightSmall")
        box:SetTextInsets(8, 8, 0, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(200)
        local ph = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        ph:SetPoint("LEFT", 8, 0)
        ph:SetText("Whispered to the player when you press Decline. Leave empty to decline silently.")
        local function syncPh() ph:SetShown(box:GetText() == "") end
        box:SetScript("OnEscapePressed", box.ClearFocus)
        box:SetScript("OnEnterPressed", box.ClearFocus)
        box:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(T.gold)) end)
        box:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(T.line)) end)
        box:SetScript("OnTextChanged", function(self, user)
            if user then GL.RaidDB().declineReply = self:GetText() end
            syncPh()
        end)
        whisperBar:SetScript("OnShow", function()
            if not box:HasFocus() then box:SetText(GL.RaidDB().declineReply or "") end
            syncPh()
        end)
        local clear = flatButton(wp)
        clear:SetSize(SIDE_W - 24, 22)
        clear:SetPoint("TOPLEFT", 12, -130)
        clear:SetText("Clear list")
        clear:SetScript("OnClick", function() GL.WhisperClear() end)
    end

end

local function buildGuildSide(panel, caption)
    -- Guild filters
    local gp = panel("guild")
    caption(gp, "FILTERS", -14)
    levelCheck = CreateFrame("CheckButton", nil, gp, "UICheckButtonTemplate")
    levelCheck:SetSize(24, 24)
    levelCheck:SetPoint("TOPLEFT", 6, -30)
    levelCheck:SetScript("OnClick", function(self)
        guildLevelOnly = self:GetChecked() and true or false
        render()
    end)
    levelLabel = gp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    levelLabel:SetPoint("LEFT", levelCheck, "RIGHT", 2, 0)
    levelLabel:SetText("Level " .. GL.RAID_LEVEL .. "+ only")

    local offlineCheck = CreateFrame("CheckButton", nil, gp, "UICheckButtonTemplate")
    offlineCheck:SetSize(24, 24)
    offlineCheck:SetPoint("TOPLEFT", 6, -54)
    offlineCheck:SetScript("OnClick", function(self)
        guildHideOffline = self:GetChecked() and true or false
        render()
    end)
    local offlineLabel = gp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    offlineLabel:SetPoint("LEFT", offlineCheck, "RIGHT", 2, 0)
    offlineLabel:SetText("Hide offline")

    caption(gp, "CLASS", -92)
    classBtn = flatButton(gp)
    dropdownArrow(classBtn)
    classBtn:SetSize(146, 22)
    classBtn:SetPoint("TOPLEFT", 12, -108)
    classBtn:SetScript("OnClick", toggleClassMenu)

    caption(gp, "SAVED TO", -142)
    savedBtn = flatButton(gp)
    dropdownArrow(savedBtn)
    savedBtn:SetSize(146, 22)
    savedBtn:SetPoint("TOPLEFT", 12, -158)
    savedBtn:SetScript("OnClick", function() toggleSavedMenu(savedBtn) end)

    caption(gp, "ATTUNED", -192)
    local attuneDefs = { { nil, "Any" } }
    for _, a in ipairs(GL.ATTUNEMENTS) do attuneDefs[#attuneDefs + 1] = { a.id, a.label, a.pending } end
    for i, def in ipairs(attuneDefs) do
        local it = navItem(gp, def[2], -210 - (i - 1) * 26, function()
            guildAttune = def[1]
            updateGuildBar()
            render()
        end)
        it.attuneId = def[1]
        if def[3] then it:SetLocked("soon") end
        attuneItems[#attuneItems + 1] = it
    end

    -- Group legend
    local pp = panel("group")
    caption(pp, "SAVED TO", -14)
    groupSavedBtn = flatButton(pp)
    dropdownArrow(groupSavedBtn)
    groupSavedBtn:SetSize(146, 22)
    groupSavedBtn:SetPoint("TOPLEFT", 12, -30)
    groupSavedBtn:SetScript("OnClick", function() toggleSavedMenu(groupSavedBtn) end)

    caption(pp, "LEGEND", -72)
    local legend = pp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    legend:SetPoint("TOPLEFT", 12, -92)
    legend:SetWidth(148)
    legend:SetJustifyH("LEFT")
    legend:SetText("|cff808080?|r  No add-on: lockouts and attunement are unknown.\n\n"
        .. "|cffffffff~|r  Item level estimated by inspecting; needs range.\n\n"
        .. "|cffff6060Red level|r  Below " .. GL.RAID_LEVEL .. ".\n\n"
        .. "|cffff6060SAVED|r / |cff40ff40free|r  Pick a raid under Saved to.")
end

local function buildProfessionsSide(panel, caption)
    -- Professions filter
    local prp = panel("professions")
    caption(prp, "PROFESSION", -14)
    local profDefs = { { nil, "Any" } }
    for _, n in ipairs(GL.PRIMARY_PROFS) do profDefs[#profDefs + 1] = { n, n } end
    for i, def in ipairs(profDefs) do
        local it = navItem(prp, def[2], -32 - (i - 1) * 24, function()
            profFilter = def[1]
            for _, o in ipairs(profItems) do o:SetActive(o.profName == profFilter) end
            render()
        end)
        it.profName = def[1]
        it:SetActive(def[1] == profFilter)
        profItems[#profItems + 1] = it
    end
end

-- Classic look: the game's own tab strip (the same one the LFG window uses), standing on the tab bar.
-- Returns false when this client lacks it, so the flat tabs are used instead.
local function buildClassicTabs(tabBar)
    if not (TabSystemMixin and TabSystemOwnerMixin) then return false end
    local ok = pcall(function()
        local ts = CreateFrame("Frame", nil, tabBar, "TabSystemTemplate")
        ts.tabTemplate = "TabSystemTopButtonTemplate" -- the top-facing variant
        TabSystemMixin.OnLoad(ts)
        ts:SetPoint("BOTTOMLEFT", tabBar, "BOTTOMLEFT", 10, 0)

        local owner = CreateFrame("Frame", nil, tabBar)
        Mixin(owner, TabSystemOwnerMixin)
        TabSystemOwnerMixin.OnLoad(owner)
        local modeByID, idByMode, selected = {}, {}, nil
        local orig = owner.SetTab
        owner.SetTab = function(self, id, ...)
            orig(self, id, ...)
            local m = modeByID[id]
            if m and m ~= mode then
                selected = id
                setMode(m)
            end
        end
        owner:SetTabSystem(ts)

        for _, def in ipairs(TAB_ORDER) do
            local id = owner:AddNamedTab(def[2])
            modeByID[id], idByMode[def[1]] = def[1], id
            local b = owner:GetTabButton(id)
            b.fs = b.Text
            -- layoutForMode() calls this on every tab; only the chosen one acts.
            function b:SetActive(on)
                if on and selected ~= id then
                    selected = id
                    owner:SetTab(id)
                end
            end
            tabs[def[1]] = b
            local needed = b.Text:GetStringWidth() + 20
            if b.SetTabWidth and b:GetWidth() < needed then b:SetTabWidth(needed) end
        end
        selected = idByMode[mode]
        owner:SetTab(selected)
    end)
    return ok
end

-- Group tab: tell the group who is not ready for the raid picked under "Saved to".
local function buildGroupExtras()
    postIssuesBtn = flatButton(frame)
    postIssuesBtn:SetSize(150, 24)
    postIssuesBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 12))
    postIssuesBtn:SetText("Post problems to group")
    postIssuesBtn:SetScript("OnClick", function() GL.PostReadiness(guildSaved) end)
    postIssuesBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Readiness check", 1, 0.82, 0.1)
        GameTooltip:AddLine("Sends one message to the group naming everyone who is not ready (level, gear score under your minimum, already saved, not attuned, offline). Pick the raid under Saved to in the sidebar first.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    postIssuesBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    postIssuesBtn:Hide()

    -- Events tab: the recurring schedules.
    local recurBtn = flatButton(frame)
    recurBtn:SetSize(110, 24)
    recurBtn:SetPoint("RIGHT", newEventBtn, "LEFT", -8, 0)
    recurBtn:SetText("Recurring...")
    recurBtn:SetScript("OnClick", function() GL.ShowRecurDialog() end)
    recurBtn:Hide()
    newEventBtn.recur = recurBtn

    local buffBtn = flatButton(frame)
    buffBtn:SetSize(100, 24)
    buffBtn:SetPoint("RIGHT", postIssuesBtn, "LEFT", -8, 0)
    buffBtn:SetText("Buff check")
    buffBtn:SetScript("OnClick", function() GL.BuffCheck(true) end)
    buffBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Buff check", 1, 0.82, 0.1)
        GameTooltip:AddLine("Tells the group who has no food (Well Fed) and no flask or elixir. Only players close enough to be seen are checked; the others are listed as not checked.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    buffBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buffBtn:Hide()
    postIssuesBtn.buffBtn = buffBtn
end

local function build()
    classic = GL.db and GL.db.classic and true or false
    INSET = classic and 5 or 1
    frame = CreateFrame("Frame", "GuildLockoutsFrame", UIParent, "BackdropTemplate")
    local size = GL.db and GL.db.size
    frame:SetSize(math.max(size and size[1] or 1040, 1040), math.max(size and size[2] or 540, 420))
    frame:SetPoint("CENTER")
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(1040, 420, 1400, 1000)
    elseif frame.SetMinResize then
        frame:SetMinResize(1040, 420)
    end
    frame:SetFrameStrata("HIGH")
    if classic then
        frame:SetBackdrop({
            bgFile = WHITE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        frame:SetBackdropColor(0.045, 0.04, 0.04, 0.98) -- solid dark, readable over the game world
        frame:SetBackdropBorderColor(0.9, 0.8, 0.5, 1)
    else
        flatBackdrop(frame, T.bg, T.line)
    end
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetScript("OnShow", render)
    tinsert(UISpecialFrames, "GuildLockoutsFrame")

    ---------------------------------------------------------------- header
    local header = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    header:SetPoint("TOPLEFT", INSET, -INSET)
    header:SetPoint("TOPRIGHT", -INSET, -INSET)
    header:SetHeight(HEADER_H - (INSET - 1))
    header:SetBackdrop({ bgFile = WHITE })
    header:SetBackdropColor(unpack(T.header))
    local hline = header:CreateTexture(nil, "OVERLAY")
    hline:SetPoint("BOTTOMLEFT")
    hline:SetPoint("BOTTOMRIGHT")
    hline:SetHeight(1)
    hline:SetColorTexture(unpack(T.line))

    local emblem = CreateFrame("Frame", nil, header, "BackdropTemplate")
    emblem:SetSize(34, 34)
    emblem:SetPoint("LEFT", 14, 0)
    flatBackdrop(emblem, T.btn, T.gold)
    local emblemText = emblem:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    emblemText:SetPoint("CENTER", 0, 1)
    emblemText:SetText("GL")

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", emblem, "TOPRIGHT", 10, -1)
    title:SetText("Guild Lockouts")
    local subtitle = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    subtitle:SetPoint("BOTTOMLEFT", emblem, "BOTTOMRIGHT", 10, 1)
    subtitle:SetText("|cffffd100<Gentlemen Take Polaroids>|r  FOREVER RAID PLANNER")

    -- Hiding our own frame directly always works, also in combat (the stock close button
    -- goes through HideUIPanel, which can be blocked).
    local close = flatButton(header)
    close:SetSize(24, 24)
    close:SetPoint("RIGHT", -12, 0)
    close:SetText("X")
    close:SetScript("OnClick", function() frame:Hide() end)

    searchBox = newEditBox(header)
    searchBox:SetSize(200, 24)
    searchBox:SetPoint("RIGHT", close, "LEFT", -12, 0)
    flatBackdrop(searchBox, { 0.04, 0.035, 0.03, 1 }, T.line)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetTextInsets(8, 8, 0, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(40)
    local placeholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    placeholder:SetPoint("LEFT", 8, 0)
    placeholder:SetText("Search everything...")
    searchBox:SetScript("OnTextChanged", function(self)
        local t = self:GetText() or ""
        placeholder:SetShown(t == "")
        searchText = strtrim(t):lower()
        GL.Debounce("search", 0.15, render)
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    searchBox:SetScript("OnEnterPressed", searchBox.ClearFocus)
    searchBox:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(unpack(T.gold)) end)
    searchBox:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(unpack(T.line)) end)

    local refresh = flatButton(header)
    refresh:SetSize(64, 24)
    refresh:SetPoint("RIGHT", searchBox, "LEFT", -10, 0)
    refresh:SetText("Refresh")
    refresh:SetScript("OnClick", function()
        if RequestRaidInfo then RequestRaidInfo() end
        GL.RefreshSelf()
        GL.BroadcastSelf()
        GL.Send("Q")
        GL.Send("EQ")
        local ch = GL.GroupChannel()
        if ch then GL.Send("Q", ch) end
        GL.RequestGuildRoster()
    end)

    ---------------------------------------------------------------- tab bar
    local tabBar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    tabBar:SetPoint("TOPLEFT", INSET, -(HEADER_H + 1))
    tabBar:SetPoint("TOPRIGHT", -INSET, -(HEADER_H + 1))
    tabBar:SetHeight(TAB_H)
    tabBar:SetBackdrop({ bgFile = WHITE })
    tabBar:SetBackdropColor(unpack(T.side))
    local tline = tabBar:CreateTexture(nil, "OVERLAY")
    tline:SetPoint("BOTTOMLEFT")
    tline:SetPoint("BOTTOMRIGHT")
    tline:SetHeight(1)
    tline:SetColorTexture(unpack(T.line))
    local prevTab
    if not (classic and buildClassicTabs(tabBar)) then
        for _, def in ipairs(TAB_ORDER) do
            local t = makeTab(tabBar, def[2])
            if prevTab then t:SetPoint("LEFT", prevTab, "RIGHT", 2, 0) else t:SetPoint("LEFT", 12, 0) end
            t:SetScript("OnClick", function() setMode(def[1]) end)
            tabs[def[1]] = t
            prevTab = t
        end
    end

    ---------------------------------------------------------------- sidebar
    local side = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    side:SetPoint("TOPLEFT", INSET, -(HEADER_H + TAB_H + 2))
    side:SetPoint("BOTTOMLEFT", INSET, BOTTOM_H)
    side:SetWidth(SIDE_W)
    side:SetBackdrop({ bgFile = WHITE })
    side:SetBackdropColor(unpack(T.side))
    local sline = side:CreateTexture(nil, "OVERLAY")
    sline:SetPoint("TOPRIGHT")
    sline:SetPoint("BOTTOMRIGHT")
    sline:SetWidth(1)
    sline:SetColorTexture(unpack(T.line))

    local function panel(key)
        local p = CreateFrame("Frame", nil, side)
        p:SetAllPoints()
        p:Hide()
        sidePanels[key] = p
        return p
    end
    local function caption(p, text, y)
        local fs = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", 12, y)
        fs:SetText(text)
        return fs
    end
    local function navGroup(p, group, title, defs, setter)
        caption(p, title, -14)
        for i, def in ipairs(defs) do
            local it = navItem(p, def[2], -34 - (i - 1) * 26, function()
                setter(def[1])
                updateNav()
                render()
            end)
            it.group, it.key = group, def[1]
            navItems[#navItems + 1] = it
        end
    end

    navGroup(panel("lockouts"), "lockouts", "SHOW",
        { { "all", "All lockouts" }, { "raid", "Raids" }, { "dungeon", "Dungeons" } },
        function(k) lockoutKind = k end)
    navGroup(panel("events"), "events", "VIEW",
        { { "all", "All events" }, { "mine", "Organizing" }, { "signed", "Signed up" } },
        function(k) eventView = k end)

    buildWhispersSide(panel, navGroup, caption)

    buildPlayersSide(panel, navGroup, caption)
    buildLootSide(panel, caption)
    buildWishSide(panel, caption)

    local raidSideText
    do
        local rp = panel("raid")
        caption(rp, "RAID", -14)
        raidSideText = rp:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        raidSideText:SetPoint("TOPLEFT", 12, -36)
        raidSideText:SetWidth(SIDE_W - 20)
        raidSideText:SetJustifyH("LEFT")
        raidSideText:SetJustifyV("TOP")
        raidSideText:SetSpacing(3)
    end
    do
        local ip = panel("info")
        caption(ip, "ABOUT", -14)
        local v = ip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        v:SetPoint("TOPLEFT", 12, -34)
        v:SetText("Guild Lockouts v" .. GL.VERSION)
    end

    buildGuildSide(panel, caption)

    buildProfessionsSide(panel, caption)

    ---------------------------------------------------------------- content
    pageTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    pageTitle:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 14, -(HEADER_H + TAB_H + 12))
    pageDesc = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pageDesc:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 14, -(HEADER_H + TAB_H + 34))
    pageDesc:SetPoint("RIGHT", frame, "RIGHT", -150, 0)
    pageDesc:SetJustifyH("LEFT")
    pageDesc:SetWordWrap(false)

    newEventBtn = flatButton(frame)
    newEventBtn:SetSize(110, 24)
    newEventBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 12))
    newEventBtn:SetText("+ New event")
    newEventBtn:SetScript("OnClick", function() GL.ShowNewEvent() end)
    buildGroupExtras()

    scroll = CreateFrame("ScrollFrame", "GuildLockoutsScroll", frame, "UIPanelScrollFrameTemplate")
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ROW_W, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(self, w)
        if w and w > 0 then
            content:SetWidth(w)
            if mode == "guild" or mode == "whispers" or mode == "players" then GL.RequestRefresh() end
        end
    end)

    buildInfoTab()
    buildRaidTab(raidSideText)

    -- Guild column headers: click to sort.
    guildBar = CreateFrame("Frame", nil, frame)
    guildBar:SetHeight(20)
    guildBar:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE_W + 12, -(HEADER_H + TAB_H + 54))
    guildBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -(HEADER_H + TAB_H + 54))
    local barBg = guildBar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(1, 0.82, 0.1, 0.08)
    local x = 0
    for _, c in ipairs(GUILD_COLS) do
        local key, label, w = c[1], c[2], c[3]
        local b = CreateFrame("Button", nil, guildBar)
        b:SetSize(w, 20)
        b:SetPoint("LEFT", guildBar, "LEFT", x, 0)
        b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.fs:SetPoint("LEFT", b, "LEFT", key == "name" and 12 or 0, 0)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.12)
        b.sortKey, b.label = key, label
        b:SetScript("OnClick", function()
            if guildSort.key == key then
                guildSort.asc = not guildSort.asc
            else
                guildSort.key, guildSort.asc = key, true
            end
            updateGuildBar()
            render()
        end)
        guildHeaderBtns[#guildHeaderBtns + 1] = b
        x = x + w
    end

    classMenu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    classMenu:SetSize(130, 20)
    classMenu:SetFrameStrata("DIALOG")
    classMenu:SetPoint("TOPLEFT", classBtn, "BOTTOMLEFT", 0, -2)
    flatBackdrop(classMenu, { 0.1, 0.085, 0.07, 1 }, T.line)
    classMenu.items = {}
    classMenu:Hide()

    savedMenu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    savedMenu:SetSize(150, 20)
    savedMenu:SetFrameStrata("DIALOG")
    savedMenu:SetPoint("TOPLEFT", savedBtn, "BOTTOMLEFT", 0, -2)
    flatBackdrop(savedMenu, { 0.1, 0.085, 0.07, 1 }, T.line)
    savedMenu.items = {}
    savedMenu:Hide()

    ---------------------------------------------------------------- bottom bar
    local bottom = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    bottom:SetPoint("BOTTOMLEFT", INSET, INSET)
    bottom:SetPoint("BOTTOMRIGHT", -INSET, INSET)
    bottom:SetHeight(BOTTOM_H - INSET)
    bottom:SetBackdrop({ bgFile = WHITE })
    bottom:SetBackdropColor(unpack(T.header))
    local bline = bottom:CreateTexture(nil, "OVERLAY")
    bline:SetPoint("TOPLEFT")
    bline:SetPoint("TOPRIGHT")
    bline:SetHeight(1)
    bline:SetColorTexture(unpack(T.line))

    frame.status = bottom:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.status:SetPoint("LEFT", 12, 0)

    -- "My role" selector: [Tank] [Healer] [DPS]
    local prev
    for _, role in ipairs({ "DPS", "HEALER", "TANK" }) do
        local btn = flatButton(bottom)
        btn:SetSize(86, 24)
        if prev then btn:SetPoint("RIGHT", prev, "LEFT", -4, 0) else btn:SetPoint("RIGHT", -26, 0) end
        btn:SetText((roleIcon(role, 18) and (roleIcon(role, 18) .. " ") or "") .. ROLE_LABEL[role])
        btn:SetScript("OnClick", function() GL.SetRole(role) end)
        roleButtons[role] = btn
        prev = btn
    end
    local roleLabel = bottom:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    roleLabel:SetPoint("RIGHT", prev, "LEFT", -8, 0)
    roleLabel:SetText("My role:")

    local shareBtn = flatButton(bottom)
    shareBtn:SetSize(80, 22)
    shareBtn:SetPoint("RIGHT", roleLabel, "LEFT", -24, 0)
    shareBtn:SetText("Share")
    shareBtn:SetScript("OnClick", function() GL.ShowShare() end)

    local credit = bottom:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credit:SetPoint("RIGHT", shareBtn, "LEFT", -14, 0)
    credit:SetText("Made by |cffffd21aadrenomicon|r")
    frame:HookScript("OnShow", updateRoleButtons)

    -- Resize grip, bottom-right corner.
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(bottom:GetFrameLevel() + 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        if GL.db then GL.db.size = { math.floor(frame:GetWidth()), math.floor(frame:GetHeight()) } end
    end)

    updateGuildBar()
    layoutForMode()
    frame:Hide()
end

-- Clear everything we've cached about other players, then ask for fresh data.
-- Events you organize yourself are kept (cancel them from the Events tab).
function GL.ResetData()
    wipe(GL.members)
    wipe(GL.inspected)
    for id, ev in pairs(GL.events) do
        if ev.owner ~= GL.me then GL.events[id] = nil end
    end
    GL.RefreshSelf()
    GL.BroadcastSelf()
    GL.Send("Q")
    GL.Send("EQ")
    local ch = GL.GroupChannel()
    if ch then GL.Send("Q", ch) end
    GL.Print("Cached data cleared. Asking guild and group to send their data again.")
    render()
end

StaticPopupDialogs["GUILDLOCKOUTS_LOOK"] = {
    text = "Look set to %s. Reload the interface now to apply it?",
    button1 = "Reload now",
    button2 = "Later",
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function() ReloadUI() end,
}

StaticPopupDialogs["GUILDLOCKOUTS_RESET"] = {
    text = "Clear all cached guild and group data, and events from other organizers?\n\nYour own events are kept. Online players with the add-on will send their data again.",
    button1 = "Reset",
    button2 = CANCEL,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function() GL.ResetData() end,
}

---------------------------------------------------------------------------
-- New event dialog (used by the Events tab and by lockout groups)
---------------------------------------------------------------------------

-- Raids on Forever per Wowhead. "Presets" cycles through them; the box is free text too.
local RAID_PRESETS = { "Onyxia's Lair", "Hyjal Summit", "Barrow Deeps" }
local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

local function daysInMonth(month, year)
    if month == 2 and (year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)) then return 29 end
    return MONTH_DAYS[month]
end

-- Current date/time on the realm (server) clock.
local function serverNow()
    if C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime then
        local t = C_DateAndTime.GetCurrentCalendarTime()
        if t and t.year then
            return { year = t.year, month = t.month, day = t.monthDay, hour = t.hour, min = t.minute }
        end
    end
    local h, m = GetGameTime()
    local d = date("*t") -- fallback: local date with the server hour/minute
    return { year = d.year, month = d.month, day = d.day, hour = h, min = m }
end

local function stamp(s)
    return time({ year = s.year, month = s.month, day = s.day, hour = s.hour, min = s.min, sec = 0 })
end

-- Server-time selection -> real epoch time (the difference to "server now" is clock independent).
local function selToEpoch(s)
    return time() + (stamp(s) - stamp(serverNow()))
end

local function selText(s)
    local noon = time({ year = s.year, month = s.month, day = s.day, hour = 12 })
    return ("%s %d %s %d, %02d:%02d server time"):format(
        date("%a", noon), s.day, date("%b", noon), s.year, s.hour, s.min)
end

local function fmtIn(t)
    local left = t - time()
    if left <= 0 then return "now" end
    local d, h, m = math.floor(left / 86400), math.floor((left % 86400) / 3600), math.floor((left % 3600) / 60)
    if d > 0 then return ("in %dd %dh"):format(d, h) end
    if h > 0 then return ("in %dh %dm"):format(h, m) end
    return ("in %dm"):format(m)
end
GL.FmtIn = fmtIn
GL.ServerNow, GL.SelToEpoch, GL.SelText = serverNow, selToEpoch, selText

-- Recurring events: the schedules and a small form to add one.
local recurDlg
local function chooseFrom(anchor, entries, onPick)
    if MenuUtil and MenuUtil.CreateContextMenu then
        local ok = pcall(MenuUtil.CreateContextMenu, anchor, function(_, root)
            pcall(function() root:SetScrollMode(20 * 12) end)
            for _, e in ipairs(entries) do
                root:CreateRadio(e.label, function() return e.selected end, function() onPick(e.value) end)
            end
        end)
        if ok then return end
    end
    for i, e in ipairs(entries) do -- no client menu: step to the next value
        if e.selected then onPick(entries[i % #entries + 1].value) return end
    end
    onPick(entries[1].value)
end

function GL.ShowRecurDialog()
    if not recurDlg then
        local d = CreateFrame("Frame", "GuildLockoutsRecurDialog", UIParent, "BackdropTemplate")
        d:SetSize(580, 420)
        d:SetPoint("CENTER")
        d:SetFrameStrata("DIALOG")
        d:EnableMouse(true)
        flatBackdrop(d, T.bg, T.gold)
        tinsert(UISpecialFrames, "GuildLockoutsRecurDialog")
        local title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetText("Recurring events")
        local info = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        info:SetPoint("TOPLEFT", 16, -42)
        info:SetWidth(548)
        info:SetJustifyH("LEFT")
        info:SetText("A schedule creates the next event by itself a few days ahead, while the game is running on your side. "
            .. "Times are server time. If you cancel an event it is not made again.")

        d.rows = {}
        for i = 1, 6 do
            local row = CreateFrame("Frame", nil, d)
            row:SetSize(548, 26)
            row:SetPoint("TOPLEFT", 16, -86 - (i - 1) * 28)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.text:SetPoint("LEFT", 6, 0)
            row.text:SetWidth(380)
            row.text:SetJustifyH("LEFT")
            row.toggle = flatButton(row)
            row.toggle:SetSize(60, 22)
            row.toggle:SetPoint("RIGHT", -34, 0)
            row.del = flatButton(row)
            row.del:SetSize(24, 22)
            row.del:SetPoint("RIGHT", 0, 0)
            row.del:SetText("x")
            row:Hide()
            d.rows[i] = row
        end
        d.empty = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        d.empty:SetPoint("TOPLEFT", 22, -92)
        d.empty:SetText("No schedules yet. Fill in the form below and press Add schedule.")

        -- Form
        d.form = { wday = 4, hour = 20, min = 0, lead = 5, post = false }
        local function lab(text, x, y)
            local fs = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("TOPLEFT", x, y)
            fs:SetText(text)
            return fs
        end
        local line = d:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", 16, -262)
        line:SetSize(548, 1)
        line:SetColorTexture(unpack(T.line))
        lab("New schedule", 16, -274)
        lab("Raid", 16, -306)
        d.inst = newEditBox(d)
        d.inst:SetSize(190, 24)
        d.inst:SetPoint("TOPLEFT", 56, -302)
        flatBackdrop(d.inst, { 0.04, 0.035, 0.03, 1 }, T.line)
        d.inst:SetFontObject("GameFontHighlightSmall")
        d.inst:SetTextInsets(8, 8, 0, 0)
        d.inst:SetAutoFocus(false)
        d.inst:SetMaxLetters(40)
        d.inst:SetScript("OnEscapePressed", d.inst.ClearFocus)
        d.inst:SetText("Onyxia's Lair")
        attachSuggestions(d.inst, d, function(q)
            q = q:lower()
            local out = {}
            for _, r in ipairs(RAID_PRESETS) do
                if r:lower():find(q, 1, true) then out[#out + 1] = { name = r, rank = 1 } end
            end
            return out
        end)
        lab("Every", 262, -306)
        d.dayBtn = flatButton(d)
        d.dayBtn:SetSize(100, 24)
        d.dayBtn:SetPoint("TOPLEFT", 306, -302)
        lab("at", 414, -306)
        d.hourBtn = flatButton(d)
        d.hourBtn:SetSize(44, 24)
        d.hourBtn:SetPoint("TOPLEFT", 436, -302)
        d.minBtn = flatButton(d)
        d.minBtn:SetSize(44, 24)
        d.minBtn:SetPoint("LEFT", d.hourBtn, "RIGHT", 4, 0)
        lab("server time", 16, -342)
        lab("Create the event", 100, -342)
        d.leadBtn = flatButton(d)
        d.leadBtn:SetSize(150, 24)
        d.leadBtn:SetPoint("TOPLEFT", 226, -338)
        d.postCheck = CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate")
        d.postCheck:SetSize(24, 24)
        d.postCheck:SetPoint("TOPLEFT", 392, -338)
        local postLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        postLabel:SetPoint("LEFT", d.postCheck, "RIGHT", 2, 0)
        postLabel:SetText("Announce in guild chat")
        d.postCheck:SetScript("OnClick", function(self) d.form.post = self:GetChecked() and true or false end)

        local function sync()
            local f = d.form
            d.dayBtn:SetText(GL.WEEKDAYS[f.wday])
            d.hourBtn:SetText(("%02d"):format(f.hour))
            d.minBtn:SetText(("%02d"):format(f.min))
            d.leadBtn:SetText(f.lead .. (f.lead == 1 and " day ahead" or " days ahead"))
            d.postCheck:SetChecked(f.post)
        end
        d.sync = sync
        d.dayBtn:SetScript("OnClick", function(self)
            local e = {}
            for i, n in ipairs(GL.WEEKDAYS) do e[#e + 1] = { label = n, value = i, selected = d.form.wday == i } end
            chooseFrom(self, e, function(v) d.form.wday = v; sync() end)
        end)
        d.hourBtn:SetScript("OnClick", function(self)
            local e = {}
            for h = 0, 23 do e[#e + 1] = { label = ("%02d"):format(h), value = h, selected = d.form.hour == h } end
            chooseFrom(self, e, function(v) d.form.hour = v; sync() end)
        end)
        d.minBtn:SetScript("OnClick", function(self)
            local e = {}
            for _, m in ipairs({ 0, 15, 30, 45 }) do e[#e + 1] = { label = ("%02d"):format(m), value = m, selected = d.form.min == m } end
            chooseFrom(self, e, function(v) d.form.min = v; sync() end)
        end)
        d.leadBtn:SetScript("OnClick", function(self)
            local e = {}
            for _, n in ipairs({ 1, 2, 3, 4, 5, 6, 7 }) do
                e[#e + 1] = { label = n .. (n == 1 and " day ahead" or " days ahead"), value = n, selected = d.form.lead == n }
            end
            chooseFrom(self, e, function(v) d.form.lead = v; sync() end)
        end)

        local add = flatButton(d)
        add:SetSize(130, 26)
        add:SetPoint("BOTTOMLEFT", 16, 16)
        add:SetText("Add schedule")
        add:SetScript("OnClick", function()
            local f = d.form
            if GL.RecurAdd(d.inst:GetText(), f.wday, f.hour, f.min, f.lead, f.post) then d.refresh() end
        end)
        local close = flatButton(d)
        close:SetSize(90, 26)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        close:SetText("Close")
        close:SetScript("OnClick", function() d:Hide() end)

        function d.refresh()
            local list = GL.RecurList()
            d.empty:SetShown(#list == 0)
            for i, row in ipairs(d.rows) do
                local rule = list[i]
                if rule then
                    local at = GL.RecurNext(rule)
                    row.text:SetText(GL.RecurText(rule) .. "  |cff808080(" .. (rule.lead or 5) .. "d ahead, next "
                        .. (at and GL.FmtIn(at) or "?") .. (rule.post and ", guild post" or "") .. ")|r")
                    row.toggle:SetText(rule.on == false and "|cffff6060Paused|r" or "|cff40ff40On|r")
                    row.toggle:SetScript("OnClick", function()
                        rule.on = (rule.on == false)
                        if rule.on then GL.RecurCheck() end
                        d.refresh()
                    end)
                    row.del:SetScript("OnClick", function() GL.RecurRemove(rule); d.refresh() end)
                    row:Show()
                else
                    row:Hide()
                end
            end
        end
        sync()
        recurDlg = d
    end
    recurDlg.refresh()
    recurDlg:Show()
end

local newDlg, instBox, summary, ddMenu
local sel = {}
local ddButtons = {}

-- Small shared popup of numbers, laid out in columns of 8.
local function openMenu(anchor, options, current, onPick)
    if not ddMenu then
        ddMenu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        ddMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        ddMenu:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        ddMenu:SetBackdropColor(0.1, 0.1, 0.13, 1)
        ddMenu:SetBackdropBorderColor(0, 0, 0, 1)
        ddMenu.items = {}
    end
    if ddMenu:IsShown() and ddMenu.anchor == anchor then ddMenu:Hide() return end
    ddMenu.anchor = anchor

    local ROWS, W, H = 8, 44, 18
    for i, opt in ipairs(options) do
        local it = ddMenu.items[i]
        if not it then
            it = CreateFrame("Button", nil, ddMenu)
            it:SetSize(W, H)
            it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            it.text:SetPoint("CENTER")
            local hl = it:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.15)
            ddMenu.items[i] = it
        end
        it:ClearAllPoints()
        it:SetPoint("TOPLEFT", ddMenu, "TOPLEFT", 2 + math.floor((i - 1) / ROWS) * W, -2 - ((i - 1) % ROWS) * H)
        it.text:SetText(opt.label == current and ("|cff40ff40" .. opt.label .. "|r") or opt.label)
        it:SetScript("OnClick", function()
            ddMenu:Hide()
            onPick(opt.value)
        end)
        it:Show()
    end
    for i = #options + 1, #ddMenu.items do ddMenu.items[i]:Hide() end
    ddMenu:SetSize(math.ceil(#options / ROWS) * W + 4, math.min(#options, ROWS) * H + 4)
    ddMenu:ClearAllPoints()
    ddMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    ddMenu:Show()
end

local function range(from, to, step, fmt)
    local out = {}
    for v = from, to, step or 1 do
        out[#out + 1] = { label = (fmt or "%d"):format(v), value = v }
    end
    return out
end

local FIELDS = {
    { key = "day", label = "Day", w = 50, fmt = "%d", opts = function() return range(1, daysInMonth(sel.month, sel.year)) end },
    { key = "month", label = "Month", w = 50, fmt = "%d", opts = function() return range(1, 12) end },
    { key = "year", label = "Year", w = 62, fmt = "%d", opts = function()
        local y = serverNow().year
        return range(y, y + 1)
    end },
    { key = "hour", label = "Hour", w = 50, fmt = "%02d", opts = function() return range(0, 23, 1, "%02d") end, gap = 22 },
    { key = "min", label = "Min", w = 50, fmt = "%02d", opts = function() return range(0, 55, 5, "%02d") end },
}

local function refreshDialog()
    sel.day = math.min(sel.day, daysInMonth(sel.month, sel.year)) -- e.g. 31 -> 30 when month changes
    for _, f in ipairs(FIELDS) do
        ddButtons[f.key]:SetText(f.fmt:format(sel[f.key]))
    end
    local at = selToEpoch(sel)
    local localTime = date("%a %d %b, %H:%M", at)
    local line = ("%s\nYour local time: %s  |cff808080(%s)|r"):format(selText(sel), localTime, fmtIn(at))
    if at <= time() then line = "|cffff6060" .. line .. "  - in the past|r" end
    summary:SetText(line)
end

local function createFromDialog()
    local instance = strtrim(instBox:GetText() or "")
    if instance == "" then
        GL.Print("Enter the raid or dungeon name first.")
        return
    end
    local at = selToEpoch(sel)
    if at <= time() then
        GL.Print("That date and time is in the past.")
        return
    end
    if newDlg.resetAt and at >= newDlg.resetAt then
        GL.Print("That is after the lockout resets (" .. date("%a %d %b, %H:%M", newDlg.resetAt) .. " your time).")
        return
    end
    GL.CreateEvent(instance, newDlg.resetAt, selText(sel), at)
    newDlg:Hide()
    setMode("events")
end

local function buildNewEventDialog()
    newDlg = CreateFrame("Frame", "GuildLockoutsNewEvent", UIParent, "BackdropTemplate")
    newDlg:SetSize(380, 250)
    newDlg:SetPoint("CENTER")
    newDlg:SetFrameStrata("DIALOG")
    newDlg:EnableMouse(true)
    newDlg:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    newDlg:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
    newDlg:SetBackdropBorderColor(0, 0, 0, 1)
    newDlg:SetScript("OnHide", function() if ddMenu then ddMenu:Hide() end end)
    tinsert(UISpecialFrames, "GuildLockoutsNewEvent")

    local title = newDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("New event")

    local l1 = newDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    l1:SetPoint("TOPLEFT", 16, -44)
    l1:SetText("Raid or dungeon")

    instBox = CreateFrame("EditBox", nil, newDlg, "InputBoxTemplate")
    instBox:SetSize(240, 20)
    instBox:SetPoint("TOPLEFT", 22, -62)
    instBox:SetAutoFocus(false)
    instBox:SetMaxLetters(40)
    instBox:SetScript("OnEscapePressed", instBox.ClearFocus)
    instBox:SetScript("OnEnterPressed", instBox.ClearFocus)

    local presets = flatButton(newDlg)
    presets:SetSize(80, 22)
    presets:SetPoint("LEFT", instBox, "RIGHT", 8, 0)
    presets:SetText("Presets")
    presets:SetScript("OnClick", function()
        local cur, nxt = instBox:GetText(), 1
        for i, name in ipairs(RAID_PRESETS) do
            if name == cur then nxt = i % #RAID_PRESETS + 1 end
        end
        instBox:SetText(RAID_PRESETS[nxt])
    end)

    local l2 = newDlg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    l2:SetPoint("TOPLEFT", 16, -96)
    l2:SetText("Date and time (server time)")

    local prev
    for _, f in ipairs(FIELDS) do
        local btn = flatButton(newDlg)
        btn:SetSize(f.w, 22)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", f.gap or 4, 0)
        else
            btn:SetPoint("TOPLEFT", 22, -130)
        end
        local cap = newDlg:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        cap:SetPoint("BOTTOM", btn, "TOP", 0, 2)
        cap:SetText(f.label)
        btn:SetScript("OnClick", function(self)
            openMenu(self, f.opts(), f.fmt:format(sel[f.key]), function(v)
                sel[f.key] = v
                refreshDialog()
            end)
        end)
        ddButtons[f.key] = btn
        prev = btn
    end

    summary = newDlg:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summary:SetPoint("TOPLEFT", 16, -166)
    summary:SetWidth(348)
    summary:SetJustifyH("LEFT")

    local create = flatButton(newDlg)
    create:SetSize(100, 22)
    create:SetPoint("BOTTOMRIGHT", -120, 14)
    create:SetText("Create")
    create:SetScript("OnClick", createFromDialog)

    local cancel = flatButton(newDlg)
    cancel:SetSize(100, 22)
    cancel:SetPoint("BOTTOMRIGHT", -14, 14)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick", function() newDlg:Hide() end)

    newDlg:Hide()
end

-- instance/resetAt are given when starting from a lockout group.
-- With no resetAt it's a manual event, which ends 6 hours after it starts.
function GL.ShowNewEvent(instance, resetAt)
    if not newDlg then buildNewEventDialog() end
    newDlg.resetAt = resetAt
    instBox:SetText(instance or RAID_PRESETS[1])

    local now = serverNow()
    sel.day, sel.month, sel.year, sel.hour, sel.min = now.day, now.month, now.year, 20, 0
    if selToEpoch(sel) <= time() then -- 20:00 already passed today: default to tomorrow
        local d = date("*t", time({ year = now.year, month = now.month, day = now.day + 1, hour = 12 }))
        sel.day, sel.month, sel.year = d.day, d.month, d.year
    end
    refreshDialog()
    newDlg:Show()
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

function GL.Toggle()
    if not frame then build() end
    frame:SetShown(not frame:IsShown())
end

-- Show the window on the tab it was on (used by the button on the game's Looking For Group window).
function GL.OpenWindow()
    if not frame then build() end
    frame:Show()
end

function GL.WhispersVisible()
    return frame and frame:IsShown() and mode == "whispers"
end

function GL.OpenWhispers()
    if not frame then build() end
    frame:Show()
    setMode("whispers")
end

function GL.OpenEvents()
    if not frame then build() end
    frame:Show()
    setMode("events")
end

SLASH_GUILDLOCKOUTS1 = "/glk"
SLASH_GUILDLOCKOUTS2 = "/guildlockouts"
SlashCmdList.GUILDLOCKOUTS = function(msg)
    local rawArg = (msg or ""):match("^%S+%s+(%S+)") -- keeps the original case (links)
    msg = strlower(strtrim(msg or ""))
    local cmd, arg = msg:match("^(%S*)%s*(%S*)")
    if cmd == "share" then
        GL.ShowShare()
    elseif cmd == "minimap" then
        GL.ToggleMinimap()
    elseif cmd == "remind" then
        GL.ToggleReminders()
    elseif cmd == "attune" then
        GL.ToggleAttuneAnnounce()
    elseif cmd == "attuneinfo" then
        local m = GL.members[GL.me]
        GL.Print("Attunement check for " .. GL.Short(GL.me) .. " (add-on data: " .. tostring(m and m.attune) .. ")")
        for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do
            local done = GL.db.attuneDone and GL.db.attuneDone[GL.me .. "|" .. a.id]
            GL.Print(("%s: %s, announced before: %s"):format(a.label, GL.IsAttuned(m, a.id) and "attuned" or "NOT attuned",
                done and date("%d.%m %H:%M", done) or "no"))
            for _, line in ipairs(GL.AttuneDebug(a)) do GL.Print("  " .. line) end
        end
        GL.Print("Announcements are " .. (GL.db.noAttuneAnnounce and "off" or "on")
            .. ". /glk attunereset forgets the announced mark and posts once if you are attuned.")
    elseif cmd == "attunereset" then
        GL.db.attuneDone = GL.db.attuneDone or {}
        for _, a in ipairs(GL.ACTIVE_ATTUNEMENTS) do GL.db.attuneDone[GL.me .. "|" .. a.id] = nil end
        GL.attuneQuietUntil = 0
        GL.RefreshSelf()
        GL.CheckAttuneAnnounce()
        GL.Print("Announced marks cleared.")
    elseif cmd == "attunetest" then
        -- Shows the message only to you, to see what the guild would read.
        local a = GL.ACTIVE_ATTUNEMENTS[1]
        GL.Print(("[Guild Lockouts] %s has completed the %s attunement!"):format(GL.Short(GL.me), a and a.label or "Onyxia"))
    elseif cmd == "attendance" then
        GL.PrintAttendance()
    elseif cmd == "role" then
        local map = { tank = "TANK", healer = "HEALER", heal = "HEALER", dps = "DPS" }
        if map[arg] then
            GL.SetRole(map[arg])
            GL.Print("Role set to " .. ROLE_LABEL[map[arg]])
        else
            GL.Print("Usage: /glk role tank|healer|dps")
        end
    elseif cmd == "reset" then
        GL.ResetData()
    elseif cmd == "test" then
        -- Fake guild members so the UI can be checked without other players.
        local now = time()
        local fakes = {
            { "Testtank-Realm", "WARRIOR", "TANK", 61 },
            { "Testheal-Realm", "PRIEST", "HEALER", 58 },
            { "Testmage-Realm", "MAGE", "DPS", 60 },
            { "Testrogue-Realm", "ROGUE", "DPS", 57 },
        }
        for _, f in ipairs(fakes) do
            GL.members[f[1]] = {
                class = f[2], role = f[3], ilvl = f[4], seen = now,
                lockouts = { { name = "Onyxia's Lair", id = 1, resetAt = now + 3 * 86400 + 120, diff = "", isRaid = true, max = 40, prog = "" } },
            }
        end
        GL.Print("Added 4 fake members with an Onyxia lockout. Use /glk reset to clear.")
        if not frame then build() end
        frame:Show()
        render()
    elseif cmd == "debug" then
        local m = GL.members[GL.me]
        GL.Print(("me=%s guild=%s saves=%d ilvl=%s"):format(
            tostring(GL.me), tostring(IsInGuild()), m and #m.lockouts or -1, tostring(m and m.ilvl)))
        for i = 1, (GetNumSavedInstances and GetNumSavedInstances() or 0) do
            GL.Print(i, GetSavedInstanceInfo(i))
        end
        -- How names look: our own key vs. what the game reports.
        GL.Print(("UnitName=%q normalizedRealm=%q realm=%q"):format(
            tostring(UnitName("player")),
            tostring(GetNormalizedRealmName and GetNormalizedRealmName()),
            tostring(GetRealmName and GetRealmName())))
        for i = 1, math.min(3, GetNumGuildMembers() or 0) do
            GL.Print(("roster[%d]=%q -> key=%q"):format(i, tostring((GetGuildRosterInfo(i))), tostring(GL.Key((GetGuildRosterInfo(i))))))
        end
    elseif cmd == "skills" then
        GL.Print("GetProfessions=" .. tostring(GetProfessions ~= nil)
            .. " GetNumSkillLines=" .. tostring(GetNumSkillLines ~= nil)
            .. " C_TradeSkillUI=" .. tostring(C_TradeSkillUI ~= nil))
        if GetNumSkillLines and GetSkillLineInfo then
            for i = 1, GetNumSkillLines() do
                GL.Print(i, GetSkillLineInfo(i))
            end
        end
        if GetProfessions then
            GL.Print("GetProfessions:", GetProfessions())
            for _, idx in pairs({ GetProfessions() }) do
                if idx then GL.Print("  info[" .. idx .. "]", GetProfessionInfo(idx)) end
            end
        end
        local m = GL.members[GL.me]
        GL.Print("stored: " .. (m and m.profs and GL.ProfsString(m.profs) or "nil"))
    elseif cmd == "testrel" then
        -- Fake attendance for the first players of your player book, to look at the Reliability column.
        GL.db.attendance = GL.db.attendance or {}
        GL.db.attFake = GL.db.attFake or {}
        if arg == "clear" then
            for key in pairs(GL.db.attFake) do GL.db.attendance[key] = nil end
            GL.db.attFake = {}
            GL.Print("Fake attendance removed.")
        else
            local samples = { { 11, 1 }, { 8, 4 }, { 3, 6 }, { 2, 0 } }
            local n = 0
            for key in pairs(GL.PlayerDB()) do
                n = n + 1
                if n > #samples then break end
                GL.db.attendance[key] = { went = samples[n][1], missed = samples[n][2] }
                GL.db.attFake[key] = true
            end
            GL.Print(("Fake attendance set for %d players. /glk testrel clear removes it."):format(math.min(n, #samples)))
        end
        GL.RequestRefresh()
    elseif cmd == "testloot" then
        -- Three fake loot entries, to look at the Loot tab. "Clear loot log" removes them.
        GL.db.loot = GL.db.loot or {}
        local t = time()
        local fake = {
            { GL.me, "|cffa335ee|Hitem:19019::::::::60:::::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r", 19019, 4 },
            { "Testtank-Realm", "|cff0070dd|Hitem:12640::::::::60:::::::|h[Lionheart Helm]|h|r", 12640, 3 },
            { "Testheal-Realm", "|cff1eff00|Hitem:15402::::::::60:::::::|h[Rune Cloth Bag]|h|r", 15402, 2 },
        }
        for i, f in ipairs(fake) do
            GL.db.loot[#GL.db.loot + 1] = { at = t - i * 600, player = f[1], link = f[2], id = f[3], q = f[4], n = 1 }
        end
        GL.Print("Three fake loot entries added.")
        GL.RequestRefresh()
    elseif cmd == "buffs" then
        GL.BuffCheck(false)
    elseif cmd == "alerttest" then
        GL.TestRequestAlert()
    elseif cmd == "gs" then
        GL.DumpTooltipGS()
    elseif cmd == "refresh" then
        if RequestRaidInfo then RequestRaidInfo() end
        GL.Hello()
    else
        if not frame then build() end
        frame:SetShown(not frame:IsShown())
    end
end
