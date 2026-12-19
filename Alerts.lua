-- Alerts: chat line, sound and pop-ups.
local _, LS = ...

LS.SOUNDS = {
    { "none", "No sound" }, { "ReadyCheck", "Ready check" }, { "RaidWarning", "Raid warning" },
    { "LEVELUPSOUND", "Level up" }, { "AuctionWindowOpen", "Auction bell" }, { "MapPing", "Map ping" },
    { "PVPTHROUGHQUEUE", "Battleground ready" }, { "AlarmClockWarning3", "Alarm clock" },
    { "QUESTCOMPLETED", "Quest complete" }, { "LOOTWINDOWCOINSOUND", "Coins" },
}

local MAX_POPUPS, SHOW_SECONDS, FADE_SECONDS = 4, 6, 1
local WIDTH, HEIGHT = 290, 52
local popups, anchor = {}, nil

local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local function GetAnchor()
    if anchor then return anchor end
    anchor = CreateFrame("Frame", "LootScoutAlertAnchor", UIParent)
    anchor:SetWidth(WIDTH)
    anchor:SetHeight(HEIGHT)
    anchor:SetFrameStrata("DIALOG")
    anchor:SetBackdrop(BACKDROP)
    anchor:SetBackdropColor(0, 0.4, 0.3, 0.9)
    anchor:SetClampedToScreen(true)
    anchor:SetMovable(true)
    local text = anchor:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("CENTER")
    text:SetText("LootScout alerts appear here\nDrag to move, right-click when done")
    anchor:RegisterForDrag("LeftButton")
    anchor:SetScript("OnDragStart", anchor.StartMoving)
    anchor:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        LS.db.position = { point, relativePoint, x, y }
    end)
    anchor:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then self:Hide() end
    end)
    local saved = LS.db.position
    if saved then
        anchor:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    else
        anchor:SetPoint("TOP", UIParent, "TOP", 0, -170)
    end
    anchor:Hide()
    return anchor
end

function LS:ToggleMover()
    local frame = GetAnchor()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

local function CreatePopup(index)
    local popup = CreateFrame("Button", "LootScoutAlert" .. index, UIParent)
    popup:SetWidth(WIDTH)
    popup:SetHeight(HEIGHT)
    popup:SetFrameStrata("HIGH")
    popup:SetPoint("TOP", GetAnchor(), "TOP", 0, -(index - 1) * (HEIGHT + 4))
    popup:SetBackdrop(BACKDROP)
    popup:SetBackdropColor(0, 0, 0, 0.9)
    popup:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    popup.icon = popup:CreateTexture(nil, "ARTWORK")
    popup.icon:SetWidth(36)
    popup.icon:SetHeight(36)
    popup.icon:SetPoint("LEFT", 9, 0)
    popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    popup.title:SetPoint("TOPLEFT", popup.icon, "TOPRIGHT", 8, -2)
    popup.title:SetPoint("RIGHT", -10, 0)
    popup.title:SetJustifyH("LEFT")
    popup.name = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    popup.name:SetPoint("BOTTOMLEFT", popup.icon, "BOTTOMRIGHT", 8, 3)
    popup.name:SetPoint("RIGHT", -10, 0)
    popup.name:SetHeight(14)
    popup.name:SetJustifyH("LEFT")

    popup:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    popup:SetScript("OnLeave", function() GameTooltip:Hide() end)
    popup:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            self:Hide()
        elseif IsModifiedClick() then
            HandleModifiedItemClick(self.fullLink)
        end
    end)
    popup:SetScript("OnHide", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    popup:SetScript("OnUpdate", function(self, elapsed)
        if self:IsMouseOver() then
            self.left = math.max(self.left, FADE_SECONDS + 1)
        else
            self.left = self.left - elapsed
        end
        if self.left <= 0 then
            self:Hide()
        else
            self:SetAlpha(math.min(1, self.left / FADE_SECONDS))
        end
    end)
    popup:Hide()
    popups[index] = popup
    return popup
end

-- A free pop-up, or the one closest to disappearing.
local function GetPopup()
    local oldest
    for i = 1, MAX_POPUPS do
        local popup = popups[i] or CreatePopup(i)
        if not popup:IsShown() then return popup end
        if not oldest or popup.left < oldest.left then oldest = popup end
    end
    return oldest
end

local function ColorCode(color)
    return string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

function LS:Alert(rule, link, count)
    local item = self:GetItem(link)
    if not item then return end
    local amount = count and count > 1 and (" x" .. count) or ""
    if rule.chat then
        self:Print(link .. amount .. " matches " .. ColorCode(rule.color) .. rule.name .. "|r")
    end
    if rule.sound ~= "none" then PlaySound(rule.sound) end
    if rule.popup then
        local popup = GetPopup()
        local r, g, b = GetItemQualityColor(item.quality or 1)
        popup.link, popup.fullLink, popup.left = link:match("item:[%-%d:]+"), link, SHOW_SECONDS + FADE_SECONDS
        popup.icon:SetTexture(item.texture)
        popup.title:SetText(rule.name)
        popup.title:SetTextColor(unpack(rule.color))
        popup.name:SetText(item.name .. amount)
        popup.name:SetTextColor(r, g, b)
        popup:SetBackdropBorderColor(unpack(rule.color))
        popup:SetAlpha(1)
        popup:Show()
    end
end

-- Shows a rule's alert with a real item: one that matches if there is one, else any the player has.
function LS:TestAlert(rule)
    rule = rule or self.db.rules[1]
    if not rule then
        self:Print("Make a rule first with /lootscout.")
        return
    end
    local any
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, GetContainerNumSlots(bag) do
            local link = GetContainerItemLink(bag, slot)
            local item = link and self:GetItem(link)
            if item then
                any = any or link
                if self:Matches(rule, item) then
                    self:Alert(rule, link)
                    return
                end
            end
        end
    end
    for slot = 1, 18 do any = any or GetInventoryItemLink("player", slot) end
    if any then self:Alert(rule, any) end
end
