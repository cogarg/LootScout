-- Highlights matching items on bag and bank buttons: stock bags, Bagnon, ElvUI and TBag.
local _, LS = ...

local buttons = {}   -- button -> item link it shows
local overlays = {}  -- button -> highlight frame, made the first time it is needed
local results = {}   -- link -> matching rule, or false
local looted = {}    -- link -> rule it matched when looted (its look may join the collection right after)
local fresh = {}     -- link -> true until the player has moused over it

local function FindHighlightRule(link)
    local rule = looted[link] or results[link]
    if rule == nil then
        local waiting
        rule, waiting = LS:FindRule(link)
        if waiting and not rule then
            -- the collection's arrival refreshes by itself; an item still loading needs a retry
            if not LS:GetItem(link) then LS:RefreshSoon(1) end
            return nil
        end
        results[link] = rule or false
    end
    return rule or nil
end

local function PulseOverlay(self, elapsed)
    if self.button:IsMouseOver() then
        fresh[self.link] = nil
    end
    if not fresh[self.link] then
        self:SetScript("OnUpdate", nil)
        self.glow:SetAlpha(0.45)
        return
    end
    self.time = (self.time or 0) + elapsed
    self.glow:SetAlpha(0.55 + 0.45 * math.sin(self.time * 5))
end

local function CreateOverlay(button)
    local overlay = CreateFrame("Frame", nil, button)
    overlay:SetAllPoints(button)
    overlay:EnableMouse(false)
    overlay.button = button
    overlay.edges = {}
    for i, points in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = overlay:CreateTexture(nil, "ARTWORK")
        edge:SetPoint(points[1])
        edge:SetPoint(points[2])
        if i <= 2 then edge:SetHeight(2) else edge:SetWidth(2) end
        overlay.edges[i] = edge
    end
    overlay.glow = overlay:CreateTexture(nil, "OVERLAY")
    overlay.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    overlay.glow:SetBlendMode("ADD")
    overlay.glow:SetPoint("CENTER")
    overlays[button] = overlay
    return overlay
end

-- Highlights a button that shows this item, or clears it. Other bag addons can call
-- LootScout:UpdateButton(button, link) whenever they redraw a button.
function LS:UpdateButton(button, link)
    buttons[button] = link or false
    local rule = link and self.db.highlight and FindHighlightRule(link)
    local overlay = overlays[button]
    if not rule then
        if overlay then overlay:Hide() end
        return
    end
    overlay = overlay or CreateOverlay(button)
    overlay.link = link
    overlay:SetFrameLevel(button:GetFrameLevel() + 4)  -- below HoT's upgrade arrow
    local r, g, b = unpack(rule.color)
    for _, edge in ipairs(overlay.edges) do edge:SetTexture(r, g, b, 1) end
    local size = button:GetWidth() * 1.8
    overlay.glow:SetWidth(size)
    overlay.glow:SetHeight(size)
    overlay.glow:SetVertexColor(r, g, b)
    overlay.glow:SetAlpha(0.45)
    overlay:SetScript("OnUpdate", self.db.pulse and fresh[link] and PulseOverlay or nil)
    overlay:Show()
end

-- Refreshing -----------------------------------------------------------------

local refresher = CreateFrame("Frame")
refresher:Hide()
refresher:SetScript("OnUpdate", function(self, elapsed)
    self.wait = self.wait - elapsed
    if self.wait > 0 then return end
    self:Hide()
    for button, link in pairs(buttons) do
        if link and button:IsVisible() then LS:UpdateButton(button, link) end
    end
    if LS.OnRefresh then LS:OnRefresh() end
end)

function LS:RefreshSoon(seconds)
    if not refresher:IsShown() or refresher.wait > seconds then refresher.wait = seconds end
    refresher:Show()
end

-- Call after anything that can change which items match. keepLooted: the rules are the
-- same, only game data changed, so items matched when looted stay highlighted.
function LS:RulesChanged(keepLooted)
    wipe(results)
    if not keepLooted then wipe(looted) end
    self:RefreshSoon(0.2)
end

function LS:MarkLooted(link, rule)
    looted[link] = rule
    fresh[link] = true
    self:RefreshSoon(0.2)
end

-- Number of bag items that match one rule, for the rule editor.
function LS:CountMatches(rule)
    local count = 0
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, GetContainerNumSlots(bag) do
            local link = GetContainerItemLink(bag, slot)
            local item = link and self:GetItem(link)
            if item and self:Matches(rule, item) then count = count + 1 end
        end
    end
    return count
end

-- Hooks ----------------------------------------------------------------------

local function UpdateStockBag(frame)
    local name, bag = frame:GetName(), frame:GetID()
    for i = 1, frame.size or 0 do
        local button = _G[name .. "Item" .. i]
        -- Bagnon can borrow these buttons; leave them alone then
        if button and button:GetParent() == frame then
            LS:UpdateButton(button, GetContainerItemLink(bag, button:GetID()))
        end
    end
end

local function UpdateStockBank(button)
    if not button.isBag then
        LS:UpdateButton(button, GetContainerItemLink(BANK_CONTAINER, button:GetID()))
    end
end

local function UpdateBagnon(button)
    if button:IsVisible() then LS:UpdateButton(button, button:GetItem()) end
end

local function UpdateElvUI(_, frame, bag, slot)
    local button = frame.Bags[bag] and frame.Bags[bag][slot]
    if button then LS:UpdateButton(button, GetContainerItemLink(bag, slot)) end
end

-- TBag can also show another character's bags, or the bank from afar; then only its saved link is right.
local function UpdateTBag(button)
    local item = TBag:GetItmFromFrame(TBag.BUTTONS, button)
    local link = item and item[TBag.I_ITEMLINK]
    if link and TBag:IsLive(button:GetParent():GetParent()) then
        link = GetContainerItemLink(item[TBag.I_BAG], item[TBag.I_SLOT])
    end
    LS:UpdateButton(button, link ~= "" and link or nil)  -- TBag saves "" for an empty slot
end

local hooked = {}

-- Hooks a function of another addon once, as soon as that addon has loaded.
local function HookOnce(name, owner, method, update)
    if hooked[name] or not (owner and owner[method]) then return end
    hooked[name] = true
    hooksecurefunc(owner, method, update)
end

function LS:HookBags()
    HookOnce("bags", _G, "ContainerFrame_Update", UpdateStockBag)
    HookOnce("bank", _G, "BankFrameItemButton_Update", UpdateStockBank)
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local bagnon = ace and ace:GetAddon("Bagnon", true)
    HookOnce("Bagnon", bagnon and bagnon.ItemSlot, "Update", UpdateBagnon)
    local elvui = ace and ace:GetAddon("ElvUI", true)
    HookOnce("ElvUI", elvui and elvui.Bags, "UpdateSlot", UpdateElvUI)
    HookOnce("TBag", TBag and TBag.ItemButton, "Update", UpdateTBag)
end
