local ADDON, GL = ...

-- Ways into Guild Lockouts from the game's own windows:
--   * a side tab on the Looking For Group window (same method as LFG Forever's tab: a
--     LargeSideTabButtonTemplate under the existing side tabs). It only launches: it never shows,
--     reads or changes the game's LFG panels and hooks nothing of the game's. Clicking it opens our
--     window and closes the game's one (out of combat only).
--   * a button at the bottom left of the Guild & Communities window.

local ICON = "Interface/Icons/INV_Scroll_11"

local function buildGroupFinderTab()
    local parent = _G.LFGParentFrame
    if not parent or _G.GuildLockoutsGroupFinderTab then return end

    local t = CreateFrame("Frame", "GuildLockoutsGroupFinderTab", parent, "LargeSideTabButtonTemplate")
    if t.Icon then
        t.Icon:SetTexture(ICON)
        t.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t.Icon:SetSize(30, 30)
    end
    if t.SetFillToInterior then t:SetFillToInterior(true) end

    local function place()
        -- Below LFG Forever's tab when it is there, else below Who List.
        local prev = _G.LFGForeverBlizzardTab or parent.WhoListingTab
        if not prev then return end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2)
    end
    place()
    if t.SetChecked then t:SetChecked(false) end -- a launcher is never drawn as selected
    t.tooltipText = "Guild Lockouts"
    if t.SetCustomOnMouseUpHandler then
        t:SetCustomOnMouseUpHandler(function(_, button, upInside)
            if button == "LeftButton" and upInside then
                if GL.OpenWindow then GL.OpenWindow() end
                if not InCombatLockdown() then HideUIPanel(parent) end
            end
        end)
    end
    -- LFG Forever may build its tab after ours: line up again a little later, without any hook.
    C_Timer.After(2, place)
    C_Timer.After(6, place)
end

local function buildGuildButton()
    local parent = _G.CommunitiesFrame
    if not parent or _G.GuildLockoutsGuildButton then return end
    local b = CreateFrame("Button", "GuildLockoutsGuildButton", parent, "UIPanelButtonTemplate")
    b:SetSize(160, 24)
    b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 14, 8)
    b:SetText("|T" .. ICON .. ":16|t  Guild Lockouts")
    b:SetScript("OnClick", function()
        if GL.OpenWindow then GL.OpenWindow() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Guild Lockouts", 1, 0.82, 0.1)
        GameTooltip:AddLine("Lockouts, events, roster and raid manager of the guild.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

if EventUtil and EventUtil.ContinueOnAddOnLoaded then
    EventUtil.ContinueOnAddOnLoaded("Blizzard_GroupFinder_VanillaStyle", function() pcall(buildGroupFinderTab) end)
    EventUtil.ContinueOnAddOnLoaded("Blizzard_Communities", function() pcall(buildGuildButton) end)
end
