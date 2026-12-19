-- What LootScout knows about an item: type, catalyst, stats and their rolls, tooltip text, look.
-- On HoT every rolled item has its own item id, so an item link is enough.
local _, LS = ...

-- Read from its own tooltip line. Rules give it a lowest and highest value instead of a roll.
LS.SPEED = "WEAPON_SPEED"

-- Stats a rule can ask for. Each key names a tooltip template in HoT's strings.
LS.STAT_GROUPS = {
    { "Main stats", {
        { "ITEM_MOD_STRENGTH", "Strength" }, { "ITEM_MOD_AGILITY", "Agility" },
        { "ITEM_MOD_STAMINA", "Stamina" }, { "ITEM_MOD_INTELLECT", "Intellect" },
        { "ITEM_MOD_SPIRIT", "Spirit" }, { "ITEM_MOD_ALL_PRIMARY_STAT", "All primary stats" } } },
    { "Attack and spell", {
        { "ITEM_MOD_ATTACK_POWER", "Attack power" }, { "ITEM_MOD_RANGED_ATTACK_POWER", "Ranged attack power" },
        { "ITEM_MOD_SPELL_POWER", "Spell power" },
        { "ITEM_MOD_SPELL_DAMAGE_DONE", "Spell damage" }, { "ITEM_MOD_SPELL_HEALING_DONE", "Bonus healing" },
        { "ITEM_MOD_CRIT_RATING", "Critical strike rating" }, { "ITEM_MOD_HASTE_RATING", "Haste rating" },
        { "ITEM_MOD_HIT_RATING", "Hit rating" }, { "ITEM_MOD_EXPERTISE_RATING", "Expertise rating" },
        { "ITEM_MOD_ARMOR_PENETRATION_RATING", "Armor penetration rating" },
        { "ITEM_MOD_SPELL_PENETRATION", "Spell penetration" },
        { "ITEM_MOD_CRIT_DAMAGE", "Critical damage %" }, { "ITEM_MOD_CRIT_HEALING", "Critical healing %" },
        { "ITEM_MOD_FOCUS", "Focus" } } },
    { "Weapon", {
        { LS.SPEED, "Weapon speed" },
        { "ITEM_MOD_DAMAGE_PER_SECOND", "Damage per second", "DPS_TEMPLATE" },
        { "ITEM_MOD_WEP_DMG_FLAT", "Weapon damage" }, { "ITEM_MOD_WEP_DMG_PCT", "Weapon damage %" } } },
    { "Defence", {
        { "RESISTANCE0_NAME", "Armor", "ARMOR_TEMPLATE" }, { "ITEM_MOD_ARMOR_PCT", "Armor %" },
        { "ITEM_MOD_HEALTH", "Health" }, { "ITEM_MOD_DEFENSE_SKILL_RATING", "Defense rating" },
        { "ITEM_MOD_DODGE_RATING", "Dodge rating" }, { "ITEM_MOD_PARRY_RATING", "Parry rating" },
        { "ITEM_MOD_BLOCK_RATING", "Block rating" }, { "ITEM_MOD_BLOCK_VALUE", "Block value" },
        { "ITEM_MOD_RESILIENCE_RATING", "Resilience rating" }, { "ITEM_MOD_THORNS", "Thorns" },
        { "ITEM_RESIST_ALL", "All resistances" },
        { "ITEM_MOD_PCT_RED_PHYS", "Reduced physical damage %" },
        { "ITEM_MOD_PCT_RED_MAGIC", "Reduced magical damage %" } } },
    { "Percent bonuses", {
        { "ITEM_MOD_PCT_STR", "Strength %" }, { "ITEM_MOD_PCT_AGI", "Agility %" },
        { "ITEM_MOD_PCT_STAM", "Stamina %" }, { "ITEM_MOD_PCT_INT", "Intellect %" },
        { "ITEM_MOD_PCT_SPI", "Spirit %" }, { "ITEM_MOD_PCT_ALL_STAT", "Primary stats %" },
        { "ITEM_MOD_PCT_ATK_POWER", "Attack power %" }, { "ITEM_MOD_PCT_SPELL_DMG", "Spell damage %" },
        { "ITEM_MOD_PCT_HEALING", "Bonus healing %" }, { "ITEM_MOD_PCT_FOCUS", "Focus %" } } },
    { "Regeneration and utility", {
        { "ITEM_MOD_LEECH", "Life leech" }, { "ITEM_MOD_MANA_LEECH", "Mana leech" },
        { "ITEM_MOD_MANA", "Mana" }, { "ITEM_MOD_HEALTH_REGEN", "Health per 5 sec" },
        { "ITEM_MOD_MANA_REGENERATION", "Mana per 5 sec" },
        { "ITEM_MOD_MAGIC_FIND", "Magic find %" }, { "ITEM_MOD_MOVEMENT_SPEED", "Movement speed %" },
        { "ITEM_MOD_POTION_EFFECT", "Potion effect %" }, { "ITEM_MOD_ADDITONAL_SOCKET", "Gem sockets" } } },
}

-- GetItemStats names that differ from "<key>_SHORT".
local STAT_ALIASES = { ITEM_MOD_MANA_REGENERATION = "ITEM_MOD_POWER_REGEN0_SHORT" }

-- Turns a template such as "%c%d%% More Strength" into a pattern for a whole tooltip line.
local function TemplateToPattern(template)
    local text = template:lower():gsub("%%c%s*", ""):gsub("%%%%", "\1"):gsub("%%[%d%.]*[df]", "\2")
    text = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    text = text:gsub("\1", "%%%%"):gsub("\2", "%%+?%%s*(%%-?[%%d,%%.]+)")
    return "^%+?%s*" .. text .. "%.?$"
end

LS.STAT_LABELS = {}
local statPatterns = {}
for _, group in ipairs(LS.STAT_GROUPS) do
    for _, stat in ipairs(group[2]) do
        local key, label, templateName = stat[1], stat[2], stat[3] or stat[1]
        LS.STAT_LABELS[key] = label
        local template = key ~= LS.SPEED and _G[templateName]
        if type(template) == "string" then statPatterns[key] = TemplateToPattern(template) end
    end
end

-- Tooltip --------------------------------------------------------------------

local scanner

-- A tooltip line as plain text: no colours, no "(min - max)" roll range, no honed bonus.
local function CleanLine(text)
    text = text:gsub("%s*|cff00ff00%s*%+[%d,%.]+|r", "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    text = text:gsub("%s*%([%d,%.]+%s*%-%s*[%d,%.]+%)", "")
    return strtrim(text)
end

-- Every line of the item's tooltip as the client wrote it, colour codes included.
local function ReadRawTooltip(link)
    if not scanner then
        scanner = CreateFrame("GameTooltip", "LootScoutScanTooltip", UIParent, "GameTooltipTemplate")
    end
    scanner:SetOwner(UIParent, "ANCHOR_NONE")
    scanner:ClearLines()
    scanner:SetHyperlink(link:match("item:[%-%d:]+") or link)
    local lines = {}
    for i = 1, scanner:NumLines() do
        for _, side in ipairs({ "TextLeft", "TextRight" }) do
            local region = _G["LootScoutScanTooltip" .. side .. i]
            local text = region and region:IsShown() and region:GetText()
            if text and text ~= "" then lines[#lines + 1] = text end
        end
    end
    scanner:Hide()
    return lines
end

local function ReadTooltip(link)
    local lines = ReadRawTooltip(link)
    for i, line in ipairs(lines) do lines[i] = CleanLine(line):lower() end
    return lines
end

-- Calls found(key, value) for each stat a cleaned line names.
local function MatchStats(line, found)
    local equip = (ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"):lower()
    if line:sub(1, #equip) == equip then line = strtrim(line:sub(#equip + 1)) end
    for key, pattern in pairs(statPatterns) do
        local text = line:match(pattern)
        local value = text and tonumber((text:gsub(",", "")))
        if value then found(key, value) end
    end
end

local function ReadStats(link, lines)
    local stats = {}
    local raw = GetItemStats and GetItemStats(link) or {}
    for key in pairs(LS.STAT_LABELS) do
        local alias = STAT_ALIASES[key]
        local value = raw[key .. "_SHORT"] or raw[key] or (alias and raw[alias])
        stats[key] = value and value > 0 and value or nil
    end
    for _, line in ipairs(lines) do
        MatchStats(line, function(key, value)
            if value > (stats[key] or 0) then stats[key] = value end
        end)
    end
    return stats
end

-- Rolls ----------------------------------------------------------------------

local function RangesShown()
    return GetItemRollRangesAlwaysShown and GetItemRollRangesAlwaysShown() and true or false
end

-- The tooltip as it looks with Alt held. The player's own setting is put back at once.
local function ReadTooltipWithRanges(link)
    local change = SetItemRollRangesAlwaysShown and not RangesShown()
    if change then SetItemRollRangesAlwaysShown(true) end
    local ok, lines = pcall(ReadRawTooltip, link)
    if change then SetItemRollRangesAlwaysShown(false) end
    return ok and lines or {}
end

-- How good each stat's roll is, 0 to 100. The value shown includes the honed bonus, which is not part of the roll.
local function ReadRolls(link)
    local rolls = {}
    for _, line in ipairs(ReadTooltipWithRanges(link)) do
        local low, high, rest = line:match("|cff808080%(([%d%.]+) %- ([%d%.]+)%)|r(.*)$")
        low, high = tonumber(low), tonumber(high)
        if low and high then
            local honed = tonumber(rest:match("|cff00ff00%+([%d%.]+)|r")) or 0
            MatchStats(CleanLine(line):lower(), function(key, value)
                local roll = high > low and (value - honed - low) / (high - low) * 100 or 100
                rolls[key] = math.max(0, math.min(100, roll))
            end)
        end
    end
    return rolls
end

-- Item facts -----------------------------------------------------------------

-- Gear comes in three categories; weapons are split by weapon type, the others by slot.
local GEAR_SLOTS = {
    { "Armor", "Head", "INVTYPE_HEAD" }, { "Armor", "Shoulders", "INVTYPE_SHOULDER" },
    { "Armor", "Back", "INVTYPE_CLOAK" }, { "Armor", "Chest", "INVTYPE_CHEST", "INVTYPE_ROBE" },
    { "Armor", "Wrist", "INVTYPE_WRIST" }, { "Armor", "Hands", "INVTYPE_HAND" },
    { "Armor", "Waist", "INVTYPE_WAIST" }, { "Armor", "Legs", "INVTYPE_LEGS" },
    { "Armor", "Feet", "INVTYPE_FEET" }, { "Armor", "Shield", "INVTYPE_SHIELD" },
    { "Armor", "Held in off-hand", "INVTYPE_HOLDABLE" },
    { "Jewelry", "Ring", "INVTYPE_FINGER" }, { "Jewelry", "Amulet", "INVTYPE_NECK" },
    { "Jewelry", "Trinket", "INVTYPE_TRINKET" },
}
LS.CATEGORIES = { "Armor", "Weapons", "Jewelry" }
LS.MATERIALS = { "Cloth", "Leather", "Mail", "Plate" }

local gearSlot = {}
for _, entry in ipairs(GEAR_SLOTS) do
    for i = 3, #entry do gearSlot[entry[i]] = entry end
end

local WEAPON_CLASS = (GetAuctionItemClasses())

-- The kinds of gear in a category, for the type menu.
function LS:GetKinds(category)
    local kinds = {}
    if category == "Weapons" then
        for _, name in ipairs({ GetAuctionItemSubClasses(1) }) do
            if name ~= "Miscellaneous" then kinds[#kinds + 1] = name end
        end
    else
        for _, entry in ipairs(GEAR_SLOTS) do
            if entry[1] == category then kinds[#kinds + 1] = entry[2] end
        end
    end
    return kinds
end

local materials = {}
for _, name in ipairs(LS.MATERIALS) do materials[name] = true end

local function Classify(item)
    if item.itemType == WEAPON_CLASS then
        item.category, item.kind = "Weapons", item.subType
    elseif gearSlot[item.equipLoc] then
        item.category, item.kind = gearSlot[item.equipLoc][1], gearSlot[item.equipLoc][2]
    end
    if item.category == "Armor" and materials[item.subType] then item.material = item.subType end
end

local INVENTORY_TYPES = {
    INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5, INVTYPE_WAIST = 6,
    INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_WEAPON = 13,
    INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15, INVTYPE_CLOAK = 16, INVTYPE_2HWEAPON = 17, INVTYPE_TABARD = 19,
    INVTYPE_ROBE = 20, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23,
    INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26,
}  -- only slots whose look shows on the character

local cache, cached = {}, 0

-- Returns the item's facts, or nil while the client is still fetching the item.
function LS:GetItem(link)
    local item = cache[link]
    if item then return item end
    local name, _, quality, level, _, itemType, subType, _, equipLoc, texture = GetItemInfo(link)
    if not name then
        ReadTooltip(link)  -- asks the server for the item
        return nil
    end
    if cached >= 1500 then cache, cached = {}, 0 end
    item = {
        link = link, id = tonumber(link:match("item:(%d+)")), name = name, quality = quality, level = level or 0, texture = texture,
        itemType = itemType or "", subType = subType or "", equipLoc = equipLoc or "",
        look = GetItemDisplayID and GetItemDisplayID(link) or nil,
    }
    item.inventoryType = INVENTORY_TYPES[item.equipLoc]
    Classify(item)
    cache[link], cached = item, cached + 1
    return item
end

function LS:GetTooltipLines(item)
    item.lines = item.lines or ReadTooltip(item.link)
    return item.lines
end

function LS:GetStats(item)
    if not item.stats then
        item.stats = ReadStats(item.link, self:GetTooltipLines(item))
        item.stats[self.SPEED] = self:GetSpeed(item)
    end
    return item.stats
end

-- A weapon's speed, or nil for other items. The tooltip writes it as "Speed 2.60".
function LS:GetSpeed(item)
    if item.category ~= "Weapons" then return nil end
    if not item.speed then
        local word = (WEAPON_SPEED or "Speed"):lower() .. " "
        for _, line in ipairs(self:GetTooltipLines(item)) do
            if line:sub(1, #word) == word then
                item.speed = tonumber((line:sub(#word + 1):gsub(",", ".")))
                if item.speed then break end
            end
        end
    end
    return item.speed
end

-- Catalysts ------------------------------------------------------------------
-- HoT calls them stat groups. An item's group and roll ranges come from the server the first
-- time they are asked for; HOT_ITEM_STAT_GROUP_UPDATE says they have arrived.

local rollsArrived = {}

function LS:HOT_ITEM_STAT_GROUP_UPDATE(id)
    id = tonumber(id)
    if id then
        rollsArrived[id] = true
        self:LearnCatalyst(id)
    end
    self:RefreshSoon(0.2)
end

-- The catalyst's name, false for an item without one, or nil while it is still loading.
function LS:GetCatalyst(item)
    if item.catalyst ~= nil then return item.catalyst end
    if not item.category or not GetItemStatGroup then return false end
    local _, name = GetItemStatGroup(item.id)
    if name and name ~= "" then
        item.catalyst = name
        self.db.catalysts[name] = true
    elseif rollsArrived[item.id] then
        item.catalyst = false
    end
    return item.catalyst
end

-- Stat key -> roll quality in percent, or nil while the ranges are still loading.
function LS:GetRolls(item)
    if not item.rolls then
        if self:GetCatalyst(item) == nil then return nil end
        item.rolls = item.category and ReadRolls(item.link) or {}
    end
    return item.rolls
end

-- Every catalyst name known so far, including those on the player's own items.
function LS:GetCatalystNames()
    local function Learn(link)
        local item = link and self:GetItem(link)
        if item then self:GetCatalyst(item) end
    end
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, GetContainerNumSlots(bag) do Learn(GetContainerItemLink(bag, slot)) end
    end
    for slot = 1, 18 do Learn(GetInventoryItemLink("player", slot)) end
    local names = {}
    for name in pairs(self.db.catalysts) do names[#names + 1] = name end
    table.sort(names)
    return names
end

-- Looks ----------------------------------------------------------------------

-- Looting can itself add a look to the collection, so for a few seconds afterwards
-- loot is judged by how things were before.
local GRACE_SECONDS = 10
local collectionReady = false
local addedLooks = {}

function LS:RequestCollection()
    if TransmogRequestCollection then TransmogRequestCollection(1) end
end

function LS:HOT_TRANSMOG_COLLECTION_UPDATE()
    collectionReady = true
    self:RulesChanged(true)
end

function LS:HOT_TRANSMOG_COLLECTION_ITEM_UPDATE(look)
    if look then addedLooks[tonumber(look)] = GetTime() end
    self:RulesChanged(true)
end

-- true / false, or nil while the collection has not arrived yet.
function LS:IsLookMissing(item, isLoot)
    if not item.look or not item.inventoryType or not TransmogGetAppearance then return false end
    if not collectionReady then return nil end
    if isLoot and addedLooks[item.look] and GetTime() - addedLooks[item.look] < GRACE_SECONDS then return true end
    if TransmogGetAppearance(item.look, item.inventoryType) then return false end
    -- robes and chest pieces share a slot
    local other = item.inventoryType == 5 and 20 or item.inventoryType == 20 and 5
    return not (other and TransmogGetAppearance(item.look, other))
end
