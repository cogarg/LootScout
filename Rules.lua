-- Rule matching. An item must pass every criterion a rule has set.
local _, LS = ...

-- Splits "a, b" into lower-case words; nil when there is nothing to look for.
local function SplitWords(text)
    local words
    for word in (text or ""):gmatch("[^,]+") do
        word = strtrim(word):lower()
        if word ~= "" then
            words = words or {}
            words[#words + 1] = word
        end
    end
    return words
end

local function ContainsAny(text, words)
    for _, word in ipairs(words) do
        if text:find(word, 1, true) then return true end
    end
    return false
end

-- Excluded stats do not count: on their own they would match nearly everything.
function LS:RuleHasCriteria(rule)
    return (next(rule.qualities) or next(rule.types) or next(rule.materials) or next(rule.catalysts) or rule.minLevel or rule.maxLevel
        or SplitWords(rule.nameText) or SplitWords(rule.tooltipText) or rule.stats[1]
        or rule.uncollected or rule.looks[1]) and true or false
end

local function MatchesType(rule, item)
    return item.category and (rule.types[item.category] or rule.types[item.category .. "|" .. item.kind])
end

-- Only armor has a material. Other gear passes if the rule picks its type as well, so one rule
-- can ask for plate armor and maces. The same goes for cloaks: the game calls them all cloth.
local function MatchesMaterial(rule, item)
    if item.material and rule.materials[item.material] then return true end
    if item.material and item.equipLoc ~= "INVTYPE_CLOAK" then return false end
    return MatchesType(rule, item)
end

-- The five stats an item rolls as primaries. Every other rolled stat, sockets included, takes one of
-- the remaining slots. Armor, weapon speed and DPS are part of the item, not rolls.
local PRIMARY = { ITEM_MOD_STRENGTH = true, ITEM_MOD_AGILITY = true, ITEM_MOD_INTELLECT = true,
    ITEM_MOD_SPIRIT = true, ITEM_MOD_STAMINA = true }
local SOCKET = "ITEM_MOD_ADDITONAL_SOCKET"
local BASE = { RESISTANCE0_NAME = true, ITEM_MOD_DAMAGE_PER_SECOND = true, [LS.SPEED] = true }

local function Group(key)
    return BASE[key] and "base" or PRIMARY[key] and "primary" or "other"
end

-- How many of the rule's stats must match. With rule.fitItem, each group needs as many of the
-- listed stats as the item has room for: an item with 1 primary and 2 other stats can match at
-- most 1 listed primary and 2 listed others. Listed base stats are always needed.
local function Needed(rule, stats)
    if not rule.fitItem or rule.statsNeeded then
        return { all = math.min(rule.statsNeeded or #rule.stats, #rule.stats) }
    end
    local listed, has, asked = { primary = 0, other = 0, base = 0 }, { primary = 0, other = 0 }, {}
    for _, wanted in ipairs(rule.stats) do
        local group = Group(wanted.key)
        listed[group] = listed[group] + 1
        asked[wanted.key] = true
    end
    -- A socket fills a slot, but it is welcome: it only counts against the rule if the rule lists it.
    for key in pairs(stats) do
        local group = Group(key)
        if group ~= "base" and (key ~= SOCKET or asked[key]) then has[group] = has[group] + 1 end
    end
    return { primary = math.min(listed.primary, has.primary), other = math.min(listed.other, has.other),
        base = listed.base }
end

-- true, false, or nil while the roll ranges are still loading.
local function MatchesStats(rule, item)
    local stats, rolls = LS:GetStats(item), nil
    local needed = Needed(rule, stats)
    local hits, unknown = {}, {}
    for _, wanted in ipairs(rule.stats) do
        local group = needed.all and "all" or Group(wanted.key)
        hits[group], unknown[group] = hits[group] or 0, unknown[group] or 0
        local value = stats[wanted.key]
        if value and value >= (wanted.min or 0) and value <= (wanted.max or math.huge) then
            if not wanted.roll then
                hits[group] = hits[group] + 1
            else
                rolls = rolls or LS:GetRolls(item)
                if not rolls then
                    unknown[group] = unknown[group] + 1
                elseif (rolls[wanted.key] or -1) >= wanted.roll then
                    hits[group] = hits[group] + 1
                end
            end
        end
    end
    -- Every group must reach its count, and at least one listed stat must match:
    -- an item with room for none of them is not what the rule asks for.
    local sure, possible, total, totalUnknown = true, true, 0, 0
    for group, count in pairs(needed) do
        local hit, maybe = hits[group] or 0, unknown[group] or 0
        if hit < count then sure = false end
        if hit + maybe < count then possible = false end
        total, totalUnknown = total + hit, totalUnknown + maybe
    end
    if total == 0 then sure = false end
    if total + totalUnknown == 0 then possible = false end
    if sure then return true end
    if possible then return nil end
    return false
end

local function HasExcludedStat(rule, item)
    local stats = LS:GetStats(item)
    for key in pairs(rule.excluded) do
        if stats[key] then return true end
    end
    return false
end

local function MatchesLook(rule, item)
    for _, look in ipairs(rule.looks) do
        if LS:IsSameLook(look.id, item.look) then return true end
    end
    return false
end

-- Returns true or false, or nil when the answer depends on data that is still loading.
function LS:Matches(rule, item, isLoot)
    if not self:RuleHasCriteria(rule) then return false end
    if next(rule.qualities) and not rule.qualities[item.quality] then return false end
    if next(rule.types) and not MatchesType(rule, item) then return false end
    if next(rule.materials) and not MatchesMaterial(rule, item) then return false end
    if rule.minLevel and item.level < rule.minLevel then return false end
    if rule.maxLevel and item.level > rule.maxLevel then return false end
    local words = SplitWords(rule.nameText)
    if words and not ContainsAny(item.name:lower(), words) then return false end
    if rule.looks[1] and not MatchesLook(rule, item) then return false end
    words = SplitWords(rule.tooltipText)
    if words and not ContainsAny(table.concat(self:GetTooltipLines(item), "\n"), words) then return false end
    if next(rule.excluded) and HasExcludedStat(rule, item) then return false end
    -- These can still be loading. A definite "no" wins over "not known yet".
    local waiting = false
    if next(rule.catalysts) then
        local catalyst = self:GetCatalyst(item)
        if catalyst == nil then
            waiting = true
        elseif not rule.catalysts[catalyst] then
            return false
        end
    end
    if rule.stats[1] then
        local result = MatchesStats(rule, item)
        if result == false then return false end
        waiting = waiting or result == nil
    end
    if rule.uncollected then
        local missing = self:IsLookMissing(item, isLoot)
        if missing == false then return false end
        waiting = waiting or missing == nil
    end
    if waiting then return nil end
    return true
end

-- Returns the first enabled rule that matches, plus true if the answer may still change.
function LS:FindRule(link, isLoot)
    local item = self:GetItem(link)
    if not item then return nil, true end
    local waiting = false
    for _, rule in ipairs(self.db.rules) do
        if rule.enabled then
            local result = self:Matches(rule, item, isLoot)
            if result then return rule end
            if result == nil then waiting = true end
        end
    end
    return nil, waiting
end
