local ADDON, GL = ...

-- Loot log: who received which item, read from the loot messages in chat.
--   db.loot = { { at, player, link, id, q, n }, ... }   newest last, at most 400 entries

local MAX = 400
local MIN_QUALITY = 2 -- uncommon (green) and better are kept

local QUALITY_BY_COLOR = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6,
}

GL.QUALITY_NAME = { [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }
GL.QUALITY_COLOR = { [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee", [5] = "|cffff8000" }

local function qualityOf(link)
    local c = link:match("|cff(%x%x%x%x%x%x)")
    return c and QUALITY_BY_COLOR[c:lower()] or 1
end

-- "%s receives loot: %s." from the game's own strings -> a Lua pattern with captures.
local function toPattern(template)
    local p = template:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)")
    p = p:gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- Longer (counted) forms first so "x2" is not swallowed by the plain one.
local SOURCES = {
    { "LOOT_ITEM_MULTIPLE", "player,item,count" },
    { "LOOT_ITEM", "player,item" },
    { "LOOT_ITEM_SELF_MULTIPLE", "item,count" },
    { "LOOT_ITEM_SELF", "item" },
    { "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "item,count" },
    { "LOOT_ITEM_PUSHED_SELF", "item" },
    { "LOOT_ITEM_PUSHED", "player,item" },
}
local compiled

local function parse(text)
    if not compiled then
        compiled = {}
        for _, src in ipairs(SOURCES) do
            local tpl = _G[src[1]]
            if type(tpl) == "string" then
                compiled[#compiled + 1] = { pattern = toPattern(tpl), fields = src[2] }
            end
        end
    end
    for _, c in ipairs(compiled) do
        local a, b, d = text:match(c.pattern)
        if a then
            local out = {}
            local i = 0
            for field in c.fields:gmatch("[^,]+") do
                i = i + 1
                out[field] = (i == 1 and a) or (i == 2 and b) or d
            end
            return out
        end
    end
end

local function onLoot(text)
    if not GL.db or not GL.me or not IsInGroup() then return end
    local ok, got = pcall(parse, text)
    if not ok or not got or not got.item then return end
    local link = got.item
    local q = qualityOf(link)
    if q < MIN_QUALITY then return end
    local player = got.player and GL.Key(got.player) or GL.me
    GL.db.loot = GL.db.loot or {}
    local list = GL.db.loot
    list[#list + 1] = {
        at = time(), player = player, link = link,
        id = tonumber(link:match("item:(%d+)")), q = q, n = tonumber(got.count) or 1,
    }
    while #list > MAX do table.remove(list, 1) end
    if GL.WishObtained then GL.WishObtained(player, list[#list].id, link:match("%[(.-)%]")) end
    GL.RequestRefresh()
end

function GL.LootList()
    return GL.db and GL.db.loot or {}
end

function GL.LootClear()
    if GL.db then GL.db.loot = {} end
    GL.RequestRefresh()
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_LOOT")
f:SetScript("OnEvent", function(_, _, text) onLoot(text or "") end)

---------------------------------------------------------------------------
-- Soft reserves: who reserved which item. The list is yours (kept on this computer).
--   db.sr = { { player = "Name", id = 12345 or nil, name = "Item name", link = "|c...|h[...]|h|r" or nil }, ... }
---------------------------------------------------------------------------

local SR_MAX = 400

function GL.SRList()
    GL.db.sr = GL.db.sr or {}
    return GL.db.sr
end

-- Item typed or shift-clicked: a link, an item id, or just a name.
local function parseItem(text)
    text = strtrim(text or "")
    if text == "" then return nil end
    local link = text:match("|c%x+|Hitem:.-|h%[.-%]|h|r")
    if link then
        return { id = tonumber(link:match("item:(%d+)")), name = link:match("%[(.-)%]"), link = link }
    end
    local id = tonumber(text)
    if id then
        local api = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local name, link, q = api(id)
        return { id = id, name = name or ("item " .. id), link = link, q = q }
    end
    return { name = text }
end

local silent = false -- while importing a list: no message for every line
local function say(msg) if not silent then GL.Print(msg) end end

function GL.SRAdd(playerText, itemText, pickedId, pickedName, pickedQ)
    playerText = strtrim(playerText or "")
    if playerText == "" then
        say("Type the player's name first.")
        return false
    end
    local item = (pickedId and pickedName) and { id = pickedId, name = pickedName, q = pickedQ } or parseItem(itemText)
    if not item then
        say("Type or shift-click the item first.")
        return false
    end
    local list = GL.SRList()
    for _, e in ipairs(list) do
        if e.player:lower() == playerText:lower() and ((item.id and e.id == item.id) or e.name:lower() == item.name:lower()) then
            say(playerText .. " already reserved " .. item.name .. ".")
            return false
        end
    end
    if #list >= SR_MAX then
        say("The reserve list is full.")
        return false
    end
    local q = item.q
    if not q and item.link then
        local c = item.link:match("|cff(%x%x%x%x%x%x)")
        q = c and QUALITY_BY_COLOR[c:lower()]
    end
    list[#list + 1] = { player = playerText, id = item.id, name = item.name, link = item.link, q = q }
    GL.RequestRefresh()
    return true
end

-- The list as text, one "Player, Item" line each, to copy or keep.
function GL.SRExportText()
    local lines = {}
    for _, e in ipairs(GL.SRList()) do lines[#lines + 1] = e.player .. ", " .. e.name end
    table.sort(lines, function(a, b) return a:lower() < b:lower() end)
    return table.concat(lines, "\n")
end

-- Lines like "Player, Item", "Player: Item", "Player - Item" or two spreadsheet columns (tab).
-- Several items on one line: separate them with ";" (links need no separator).
-- Returns a message for the dialog.
function GL.SRImportText(text)
    local added, skipped = 0, 0
    silent = true
    for line in (text or ""):gmatch("[^\r\n]+") do
        line = strtrim(line)
        if line ~= "" and not line:match("^#") then
            -- The player is what comes before the first separator; look only at the text before any item link.
            local head = line:match("^(.-)|c%x") or line
            local player, rest
            local pos = head:find("[,;:\t]")
            if pos then
                player, rest = line:sub(1, pos - 1), line:sub(pos + 1)
            else
                local da, db = head:find("%s+%-%s+")
                if da then
                    player, rest = line:sub(1, da - 1), line:sub(db + 1)
                elseif head ~= line and strtrim(head) ~= "" then
                    player, rest = head, line:sub(#head + 1) -- "Name [item] [item]"
                end
            end
            if player and rest and strtrim(player) ~= "" then
                player = strtrim(player)
                local items = {}
                for link in rest:gmatch("|c%x+|Hitem:.-|h%[.-%]|h|r") do items[#items + 1] = link end
                if #items == 0 then
                    for piece in rest:gmatch("[^;]+") do items[#items + 1] = strtrim(piece) end
                end
                for _, it in ipairs(items) do
                    if GL.SRAdd(player, it) then added = added + 1 else skipped = skipped + 1 end
                end
            else
                skipped = skipped + 1
            end
        end
    end
    silent = false
    GL.RequestRefresh()
    return ("|cff40ff40%d reserves added|r, %d lines or duplicates skipped."):format(added, skipped)
end

-- Tell the group the whole list (one message per few players).
function GL.SRPost()
    local list = GL.SRList()
    if #list == 0 then
        GL.Print("The reserve list is empty.")
        return
    end
    local byPlayer, order = {}, {}
    for _, e in ipairs(list) do
        local key = e.player:lower()
        if not byPlayer[key] then
            byPlayer[key] = { name = e.player, items = {} }
            order[#order + 1] = key
        end
        table.insert(byPlayer[key].items, e.link or e.name)
    end
    table.sort(order)
    local ch = GL.GroupChannel()
    local line = "Soft reserves: "
    local function flush()
        if line:match("%S") then
            if ch then SendChatMessage(line, ch) else GL.Print(line) end
        end
    end
    for i, key in ipairs(order) do
        local p = byPlayer[key]
        local piece = p.name .. ": " .. table.concat(p.items, ", ") .. (i < #order and " | " or "")
        if #line + #piece > 240 then
            flush()
            line = ""
        end
        line = line .. piece
    end
    flush()
    if not ch then GL.Print("(You are not in a group, so this was shown here only.)") end
end

function GL.SRRemove(entry)
    local list = GL.SRList()
    for i, e in ipairs(list) do
        if e == entry then table.remove(list, i) break end
    end
    GL.RequestRefresh()
end

function GL.SRClear()
    GL.db.sr = {}
    GL.RequestRefresh()
end

-- Names of everyone who reserved this item (by id when both have one, else by name).
function GL.SRMatch(id, name)
    local out = {}
    if not GL.db or not GL.db.sr then return out end
    for _, e in ipairs(GL.db.sr) do
        if (id and e.id and e.id == id) or (name and e.name and e.name:lower() == name:lower()) then
            out[#out + 1] = e.player
        end
    end
    return out
end

-- When a loot window opens: say which of its items are reserved, and by whom.
local function onLootOpened()
    if not GL.db or not GL.db.sr or #GL.db.sr == 0 then return end
    local parts = {}
    local ok = pcall(function()
        for i = 1, (GetNumLootItems() or 0) do
            local link = GetLootSlotLink(i)
            if link then
                local id = tonumber(link:match("item:(%d+)"))
                local name = link:match("%[(.-)%]")
                local who = GL.SRMatch(id, name)
                if #who > 0 then parts[#parts + 1] = link .. " reserved by " .. table.concat(who, ", ") end
            end
        end
    end)
    if not ok or #parts == 0 then return end
    local ch = IsInGroup() and UnitIsGroupLeader("player") and GL.GroupChannel() or nil
    local line = "Soft reserve: "
    for i, piece in ipairs(parts) do
        local add = piece .. (i < #parts and "; " or "")
        if #line + #add > 240 then
            if ch then SendChatMessage(line, ch) else GL.Print(line) end
            line = ""
        end
        line = line .. add
    end
    if line ~= "" then
        if ch then SendChatMessage(line, ch) else GL.Print(line) end
    end
end

local sf = CreateFrame("Frame")
sf:RegisterEvent("LOOT_OPENED")
sf:SetScript("OnEvent", function() onLootOpened() end)

---------------------------------------------------------------------------
-- Wishlist: items you (or a friend or alt) want, with tracking.
--   db.wish = { { owner = "Name", id, name, link, q, got = time or nil }, ... }
-- An entry is ticked off by itself when the owner is seen looting the item (loot log) or, for
-- your own character, when the item shows up in your bags or on your character.
---------------------------------------------------------------------------

local WISH_MAX = 500

function GL.WishList()
    GL.db.wish = GL.db.wish or {}
    return GL.db.wish
end

function GL.WishAdd(ownerText, itemText, pickedId, pickedName, pickedQ)
    ownerText = strtrim(ownerText or "")
    if ownerText == "" then
        GL.Print("Type who the item is for first.")
        return false
    end
    local item = (pickedId and pickedName) and { id = pickedId, name = pickedName, q = pickedQ } or parseItem(itemText)
    if not item then
        GL.Print("Type or shift-click the item first.")
        return false
    end
    local list = GL.WishList()
    for _, e in ipairs(list) do
        if e.owner:lower() == ownerText:lower() and ((item.id and e.id == item.id) or e.name:lower() == item.name:lower()) then
            GL.Print(ownerText .. " already wants " .. item.name .. ".")
            return false
        end
    end
    if #list >= WISH_MAX then
        GL.Print("The wishlist is full.")
        return false
    end
    local q = item.q
    if not q and item.link then
        local c = item.link:match("|cff(%x%x%x%x%x%x)")
        q = c and QUALITY_BY_COLOR[c:lower()]
    end
    list[#list + 1] = { owner = ownerText, id = item.id, name = item.name, link = item.link, q = q }
    GL.WishCheckBags()
    GL.RequestRefresh()
    return true
end

function GL.WishToggle(entry)
    entry.got = (not entry.got) and time() or nil
    GL.RequestRefresh()
end

function GL.WishRemove(entry)
    local list = GL.WishList()
    for i, e in ipairs(list) do
        if e == entry then table.remove(list, i) break end
    end
    GL.RequestRefresh()
end

local function wishDone(e, how)
    e.got = time()
    GL.Print(("|cff40ff40Wishlist:|r %s got %s%s."):format(GL.Short(e.owner), e.link or e.name, how or ""))
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.UI_EPICLOOT_TOAST or 8960)
    GL.RequestRefresh()
end

-- Somebody received an item (from the loot messages).
function GL.WishObtained(player, id, name)
    if not GL.db or not GL.db.wish then return end
    local short = GL.Short(player):lower()
    for _, e in ipairs(GL.db.wish) do
        if not e.got and (GL.Short(e.owner):lower() == short or (GL.IsMe(e.owner) and GL.IsMe(player)))
            and ((id and e.id == id) or (name and e.name:lower() == name:lower())) then
            wishDone(e, " (looted)")
        end
    end
end

-- Your own character already has the item (bags, bank, worn): quest rewards, crafting, trades...
function GL.WishCheckBags()
    if not GL.db or not GL.db.wish then return end
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not count then return end
    for _, e in ipairs(GL.db.wish) do
        if not e.got and e.id and GL.IsMe(e.owner) then
            local ok, n = pcall(count, e.id, true)
            if ok and (n or 0) > 0 then wishDone(e, " (in your bags)") end
        end
    end
end

local wf = CreateFrame("Frame")
wf:RegisterEvent("BAG_UPDATE_DELAYED")
wf:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
wf:SetScript("OnEvent", function()
    if GL.Debounce then GL.Debounce("wishbags", 3, GL.WishCheckBags) end
end)
