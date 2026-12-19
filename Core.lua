-- LootScout: shared table, saved settings, events and the loot queue.
local ADDON, LS = ...
LootScout = LS

local DEFAULTS = {
    highlight = true,     -- colour matching items in the bags
    pulse = true,         -- pulse newly looted matches until moused over
    includeOther = true,  -- crafted, bought and quest reward items, not only loot
    minimapButton = true,
    minimapAngle = 195,   -- degrees around the minimap, counted anticlockwise from its right edge
}

local EXAMPLE_RULES = {
    { name = "Epic or better", enabled = false, color = { 0.8, 0.3, 1 }, qualities = { [4] = true, [5] = true, [7] = true } },
    { name = "Looks I'm missing", enabled = false, color = { 1, 0.4, 0.7 }, uncollected = true },
}

function LS:Print(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ddaaLootScout:|r " .. text)
end

-- Version 1.0 kept item classes in "types" and slots separately. Returns the 1.1 form.
local OLD_SLOTS = {
    Head = "Armor|Head", Shoulder = "Armor|Shoulders", Back = "Armor|Back", Chest = "Armor|Chest",
    Wrist = "Armor|Wrist", Hands = "Armor|Hands", Waist = "Armor|Waist", Legs = "Armor|Legs", Feet = "Armor|Feet",
    Neck = "Jewelry|Amulet", Finger = "Jewelry|Ring", Trinket = "Jewelry|Trinket",
    ["One-hand weapon"] = "Weapons", ["Two-hand weapon"] = "Weapons", Ranged = "Weapons",
}

local function UpgradeRule(rule)
    local types, materials = {}, rule.materials or {}
    for key in pairs(rule.types or {}) do
        local class, kind = key:match("^(.-)|(.+)$")
        if key == "Weapon" then
            types.Weapons = true
        elseif class == "Weapon" then
            types["Weapons|" .. kind] = true
        elseif key == "Armor" then
            types.Armor = not next(rule.slots) or nil
        elseif class == "Armor" and (kind == "Cloth" or kind == "Leather" or kind == "Mail" or kind == "Plate") then
            materials[kind] = true
        end
    end
    for slot in pairs(rule.slots) do
        if slot == "Shield or off-hand" then
            types["Armor|Shield"], types["Armor|Held in off-hand"] = true, true
        elseif OLD_SLOTS[slot] then
            types[OLD_SLOTS[slot]] = true
        end
    end
    rule.types, rule.materials, rule.slots = types, materials, nil
    if rule.qualities then rule.qualities[0] = nil end
end

-- Fills in anything a rule lacks, so the rest of the code can index it freely.
function LS:NormalizeRule(rule)
    if rule.slots then UpgradeRule(rule) end
    rule.upgrade = nil  -- an option removed in 1.1.3
    rule.name = rule.name or "New rule"
    if rule.enabled == nil then rule.enabled = true end
    if rule.chat == nil then rule.chat = true end
    if rule.popup == nil then rule.popup = true end
    rule.sound = rule.sound or "ReadyCheck"
    rule.color = rule.color or { 0.2, 1, 0.5 }
    rule.qualities = rule.qualities or {}
    rule.types = rule.types or {}
    rule.materials = rule.materials or {}
    rule.catalysts = rule.catalysts or {}
    rule.stats = rule.stats or {}
    rule.excluded = rule.excluded or {}
    if rule.minSpeed or rule.maxSpeed then  -- separate settings in 1.4
        table.insert(rule.stats, { key = self.SPEED, min = rule.minSpeed, max = rule.maxSpeed })
        rule.minSpeed, rule.maxSpeed = nil, nil
    end
    rule.looks = rule.looks or {}
    return rule
end

local function LoadSettings()
    LootScoutDB = LootScoutDB or {}
    local db = LootScoutDB
    for key, value in pairs(DEFAULTS) do
        if db[key] == nil then db[key] = value end
    end
    -- Names seen so far. The full list is learned after login; these four are known to exist.
    db.catalysts = db.catalysts or {}
    for _, name in ipairs({ "Bandit", "Physician", "Skirmisher", "Sorcerer" }) do db.catalysts[name] = true end
    db.rules = db.rules or EXAMPLE_RULES
    for _, rule in ipairs(db.rules) do LS:NormalizeRule(rule) end
    LS.db = db
end

-- Loot queue -----------------------------------------------------------------
-- A new item's data can arrive after the loot message, so items wait here until
-- the client knows them.

local RETRY_SECONDS, MAX_TRIES = 0.25, 60
local queue = {}
local worker = CreateFrame("Frame")
worker:Hide()

local function CheckLoot(entry)
    local rule, waiting = LS:FindRule(entry.link, true)
    if rule then
        LS:MarkLooted(entry.link, rule)
        LS:Alert(rule, entry.link, entry.count)
    end
    return rule or not waiting
end

worker:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - elapsed
    if self.wait > 0 then return end
    self.wait = RETRY_SECONDS
    for i = #queue, 1, -1 do
        local entry = queue[i]
        entry.tries = entry.tries + 1
        if CheckLoot(entry) or entry.tries >= MAX_TRIES then table.remove(queue, i) end
    end
    if #queue == 0 then self:Hide() end
end)

function LS:OnItemReceived(link, count)
    local entry = { link = link, count = count, tries = 0 }
    if not CheckLoot(entry) then
        queue[#queue + 1] = entry
        worker:Show()
    end
end

-- Loot messages --------------------------------------------------------------

local function Prefix(template)
    return template and template:match("^(.-)%%s")
end

local LOOT_PREFIXES = { Prefix(LOOT_ITEM_SELF) }
local OTHER_PREFIXES = { Prefix(LOOT_ITEM_PUSHED_SELF), Prefix(LOOT_ITEM_CREATED_SELF) }

local function StartsWithAny(text, prefixes)
    for _, prefix in pairs(prefixes) do
        if prefix ~= "" and text:sub(1, #prefix) == prefix then return true end
    end
end

-- Returns link, count when the message is about an item the player received.
function LS:ParseLootMessage(message)
    if not (StartsWithAny(message, LOOT_PREFIXES)
        or (self.db.includeOther and StartsWithAny(message, OTHER_PREFIXES))) then return end
    local link = message:match("(|c%x+|Hitem:.-|h%[.-%]|h|r)")
    if not link then return end
    return link, tonumber(message:match("|h|rx(%d+)")) or 1
end

-- Events ---------------------------------------------------------------------

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
    if LS[event] then LS[event](LS, ...) end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "CHAT_MSG_LOOT",
    "HOT_ITEM_STAT_GROUP_UPDATE",
    "HOT_TRANSMOG_COLLECTION_UPDATE", "HOT_TRANSMOG_COLLECTION_ITEM_UPDATE" }) do
    events:RegisterEvent(event)
end

function LS:ADDON_LOADED(name)
    if name == ADDON then LoadSettings() end
    if self.db then self:HookBags() end  -- also catches a bag addon that loads later
end

function LS:PLAYER_LOGIN()
    self:RequestCollection()
    self:StartLearningCatalysts()
    self:CreateMinimapButton()
    self:CreateOptionsPanel()
end

function LS:CHAT_MSG_LOOT(message)
    local link, count = self:ParseLootMessage(message)
    if link then self:OnItemReceived(link, count) end
end

SLASH_LOOTSCOUT1 = "/lootscout"
SlashCmdList["LOOTSCOUT"] = function(input)
    local command = strtrim(input or ""):lower()
    if command == "test" then
        LS:TestAlert()
    elseif command == "move" then
        LS:ToggleMover()
    elseif command == "" then
        LS:ToggleOptions()
    else
        LS:Print("/lootscout opens your rules, /lootscout test shows a sample alert, /lootscout move moves the alerts.")
    end
end
