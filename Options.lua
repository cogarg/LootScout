-- The rule editor window (/lootscout) and the page in HoT's Settings > AddOns.
local _, LS = ...

local window, selected, loading
local listRows, blocks, statRows, lookRows = {}, {}, {}, {}
local ui = {}
local names = 0

local WIDTH, HEIGHT, LIST_WIDTH, EDITOR_WIDTH = 720, 540, 190, 450
local ROW = 24

-- Widgets --------------------------------------------------------------------

local function NextName(kind)
    names = names + 1
    return "LootScout" .. kind .. names
end

local function Changed()
    if loading then return end
    LS:RulesChanged()
end

local function Label(parent, text, x, y, font)
    local label = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", x, y)
    label:SetJustifyH("LEFT")
    label:SetText(text)
    return label
end

local function Tooltip(widget, title, text)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Button(parent, text, width, x, y, onClick)
    local button = CreateFrame("Button", NextName("Button"), parent, "UIPanelButtonTemplate")
    button:SetWidth(width)
    button:SetHeight(22)
    if x then button:SetPoint("TOPLEFT", x, y) end
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function Check(parent, text, x, y, onClick)
    local name = NextName("Check")
    local check = CreateFrame("CheckButton", name, parent, "UICheckButtonTemplate")
    check:SetWidth(24)
    check:SetHeight(24)
    check:SetPoint("TOPLEFT", x, y)
    local label = _G[name .. "Text"]
    label:SetFontObject("GameFontHighlightSmall")
    label:SetText(text)
    check:SetHitRectInsets(0, -label:GetStringWidth() - 4, 0, 0)
    check:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
    end)
    return check
end

local function Edit(parent, width, x, y, onText, numeric)
    local edit = CreateFrame("EditBox", NextName("Edit"), parent, "InputBoxTemplate")
    edit:SetWidth(width)
    edit:SetHeight(20)
    edit:SetPoint("TOPLEFT", x + 6, y)
    edit:SetAutoFocus(false)
    edit:SetFontObject("ChatFontSmall")
    if numeric then edit:SetMaxLetters(6) end
    edit:SetScript("OnEnterPressed", edit.ClearFocus)
    edit:SetScript("OnEscapePressed", edit.ClearFocus)
    edit:SetScript("OnTextChanged", function(self)
        if loading or not selected then return end
        onText(self:GetText())
        Changed()
    end)
    return edit
end

local menuFrame, menuOwner

-- Opens a button's menu, or closes it if that button's menu is already open.
local function OpenMenu(anchor, menu)
    -- EasyMenu hides an open list before it checks for one, so it would always reopen
    if menuFrame and menuOwner == anchor and UIDROPDOWNMENU_OPEN_MENU == menuFrame and DropDownList1:IsShown() then
        CloseDropDownMenus()
        return
    end
    menuOwner = anchor
    if not menuFrame then
        menuFrame = CreateFrame("Frame", "LootScoutMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, menuFrame, anchor, 0, 0, "MENU")
end

-- A menu line that toggles set[key] and keeps the menu open.
local function ToggleItem(text, set, key, after)
    return {
        text = text, checked = set[key] and true or false, keepShownOnClick = 1,
        func = function()
            set[key] = not set[key] and true or nil
            after()
            Changed()
        end,
    }
end

local function Summary(set, describe, none)
    local words = {}
    for key in pairs(set) do words[#words + 1] = describe and describe(key) or key end
    table.sort(words)
    return #words > 0 and table.concat(words, ", ") or none or "Any"
end

-- Type and catalyst menus -----------------------------------------------------

local function TypeMenu(rule, after)
    local menu = {}
    for _, category in ipairs(LS.CATEGORIES) do
        local entry = ToggleItem(category, rule.types, category, after)
        entry.hasArrow = true
        entry.menuList = {}
        for _, kind in ipairs(LS:GetKinds(category)) do
            entry.menuList[#entry.menuList + 1] = ToggleItem(kind, rule.types, category .. "|" .. kind, after)
        end
        menu[#menu + 1] = entry
    end
    return menu
end

local function CatalystMenu(rule, after)
    local menu = {}
    for _, name in ipairs(LS:GetCatalystNames()) do
        menu[#menu + 1] = ToggleItem(name, rule.catalysts, name, after)
    end
    local progress = LS:GetLearningProgress()
    if progress then
        menu[#menu + 1] = { text = "Looking for more (" .. progress .. "%)", notCheckable = 1, disabled = 1 }
    end
    return menu
end

-- Stats the rule already asks for are greyed out, as excluding them too would match nothing.
local function ExcludeMenu(rule, after)
    local required = {}
    for _, stat in ipairs(rule.stats) do required[stat.key] = true end
    local menu = {}
    for _, group in ipairs(LS.STAT_GROUPS) do
        local list = {}
        for _, stat in ipairs(group[2]) do
            if stat[1] ~= LS.SPEED then  -- every weapon has one
                local entry = ToggleItem(stat[2], rule.excluded, stat[1], after)
                entry.disabled = required[stat[1]] and 1 or nil
                list[#list + 1] = entry
            end
        end
        menu[#menu + 1] = { text = group[1], notCheckable = 1, hasArrow = true, keepShownOnClick = 1, menuList = list }
    end
    return menu
end

-- Editor layout --------------------------------------------------------------

local function Block(height, title)
    local block = CreateFrame("Frame", nil, ui.editor)
    block:SetWidth(EDITOR_WIDTH)
    block:SetHeight(height)
    if title then Label(block, title, 0, 0, "GameFontNormal") end
    blocks[#blocks + 1] = block
    return block
end

local function LayoutEditor()
    local y = 0
    for _, block in ipairs(blocks) do
        block:ClearAllPoints()
        block:SetPoint("TOPLEFT", 0, -y)
        y = y + block:GetHeight() + 8
    end
    ui.editor:SetHeight(y)
end

local ShowRule, RefreshList

local function ParseNumber(text)
    return tonumber((text:gsub(",", ".")))
end

local function StatRow(index)
    local row = statRows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, ui.statBlock)
    row:SetWidth(EDITOR_WIDTH)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 0, -20 - (index - 1) * ROW)
    row.label = Label(row, "", 8, -5)
    row.minLabel = Label(row, "", 168, -5)
    row.min = Edit(row, 45, 198, -1, function(text)
        local stat = selected.stats[index]
        if stat then stat.min = ParseNumber(text) end
    end, true)
    row.secondLabel = Label(row, "", 264, -5)
    -- the lowest roll, or the highest value for weapon speed
    row.second = Edit(row, 32, 286, -1, function(text)
        local stat = selected.stats[index]
        if stat then stat[stat.key == LS.SPEED and "max" or "roll"] = ParseNumber(text) end
    end, true)
    row.percent = Label(row, "%", 328, -5)
    Button(row, "Remove", 70, 350, 0, function()
        table.remove(selected.stats, index)
        ShowRule(selected)
        Changed()
    end)
    statRows[index] = row
    return row
end

local function LookRow(index)
    local row = lookRows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, ui.lookBlock)
    row:SetWidth(EDITOR_WIDTH)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 0, -74 - (index - 1) * ROW)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(20)
    row.icon:SetHeight(20)
    row.icon:SetPoint("TOPLEFT", 8, -1)
    row.label = Label(row, "", 34, -5)
    Button(row, "Remove", 70, 336, 0, function()
        table.remove(selected.looks, index)
        ShowRule(selected)
        Changed()
    end)
    lookRows[index] = row
    return row
end

local SPEED_HELP = "For slow weapons, fill in only \"from\", such as 2.60. For fast ones, fill in only \"to\", "
    .. "such as 1.50. Leave both empty for any weapon."

local function ShowStat(row, stat)
    local isSpeed = stat.key == LS.SPEED
    row.label:SetText(LS.STAT_LABELS[stat.key] or stat.key)
    row.minLabel:SetText(isSpeed and "from" or "value")
    row.secondLabel:SetText(isSpeed and "to" or "roll")
    row.percent:SetText(isSpeed and "" or "%")
    row.min:SetText(stat.min or "")
    row.second:SetText((isSpeed and stat.max or stat.roll) or "")
    if isSpeed then
        Tooltip(row.min, "Weapon speed", SPEED_HELP)
        Tooltip(row.second, "Weapon speed", SPEED_HELP)
    else
        Tooltip(row.min, "Lowest value", "The stat must be at least this high. Leave empty for any value.")
        Tooltip(row.second, "Lowest roll", "How well the stat rolled within the range you see when holding Alt. If it "
            .. "can roll 10 to 20, then 10 is 0%, 15 is 50% and 20 is 100%. Leave empty for any roll.")
    end
    row:Show()
end

-- Adds the look of any item id, also one the server does not know: the look comes from the game files.
local function AddLook(id)
    if not selected or not id then return end
    local look = GetItemDisplayID and GetItemDisplayID(id)
    if not LS:IsVisibleLook(look) then
        LS:Print("Item " .. id .. (look and " has no look to match." or " was not found in the game files."))
        return
    end
    for _, known in ipairs(selected.looks) do
        if LS:IsSameLook(known.id, look) then
            LS:Print("That look is already in this rule.")
            return
        end
    end
    local item = LS:GetItem("item:" .. id)
    table.insert(selected.looks, { id = look, item = id, name = item and item.name, texture = GetItemIcon(id) })
    ShowRule(selected)
    Changed()
end

-- Finds the item id in a number, an item link or a web address such as .../item=49623.
local function ParseItemId(text)
    return tonumber(text:match("item[=:/](%d+)") or text:match("^%s*(%d+)%s*$"))
end

-- Names can arrive after the look was added; an item the server does not know keeps its number.
local function ShowLookNames()
    for i, look in ipairs(selected.looks) do
        look.name = look.name or (look.item and GetItemInfo(look.item))
        lookRows[i].label:SetText(look.name or ("Item " .. (look.item or "?")))
    end
end

local function AcceptCursorItem()
    local kind, id = GetCursorInfo()
    if kind ~= "item" then return end
    ClearCursor()
    AddLook(id)
end

local function PickColor()
    local rule, old = selected, selected.color
    local function Apply(color)
        rule.color = color
        if rule == selected then ui.swatch:SetTexture(unpack(color)) end
        RefreshList()
        Changed()
    end
    ColorPickerFrame:Hide()
    ColorPickerFrame.func, ColorPickerFrame.cancelFunc = nil, nil
    ColorPickerFrame.hasOpacity = false
    ColorPickerFrame:SetColorRGB(unpack(old))
    ColorPickerFrame.func = function() Apply({ ColorPickerFrame:GetColorRGB() }) end
    ColorPickerFrame.cancelFunc = function() Apply(old) end
    ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    ColorPickerFrame:Show()
end

local function SoundName(key)
    for _, sound in ipairs(LS.SOUNDS) do
        if sound[1] == key then return sound[2] end
    end
    return key
end

local function BuildAlertBlock()
    local block = Block(76)
    Label(block, "Name", 0, -5, "GameFontNormal")
    ui.name = Edit(block, 200, 46, -1, function(text)
        selected.name = text
        RefreshList()
    end)
    ui.enabled = Check(block, "Rule is on", 270, 1, function(on)
        selected.enabled = on
        RefreshList()
        Changed()
    end)
    Label(block, "When it matches:", 0, -33, "GameFontNormal")
    ui.popup = Check(block, "Pop-up", 110, -27, function(on) selected.popup = on end)
    ui.chat = Check(block, "Chat message", 190, -27, function(on) selected.chat = on end)
    Label(block, "Sound", 0, -59)
    ui.sound = Button(block, "", 130, 46, -53, function(self)
        local menu = {}
        for _, sound in ipairs(LS.SOUNDS) do
            menu[#menu + 1] = { text = sound[2], checked = selected.sound == sound[1], func = function()
                selected.sound = sound[1]
                ui.sound:SetText(sound[2])
                if sound[1] ~= "none" then PlaySound(sound[1]) end
            end }
        end
        OpenMenu(self, menu)
    end)
    local color = Button(block, "Highlight colour", 120, 196, -53, PickColor)
    ui.swatch = block:CreateTexture(nil, "ARTWORK")
    ui.swatch:SetWidth(18)
    ui.swatch:SetHeight(18)
    ui.swatch:SetPoint("LEFT", color, "RIGHT", 6, 0)
end

local function BuildItemBlocks()
    local hint = Block(14)
    Label(hint, "An item must pass everything you fill in below. Leave the rest empty.", 0, 0, "GameFontDisableSmall")

    local rarity = Block(68, "Rarity")
    ui.qualities = {}
    for i, quality in ipairs({ 1, 2, 3, 4, 5, 7 }) do
        local r, g, b = GetItemQualityColor(quality)
        local text = string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255,
            _G["ITEM_QUALITY" .. quality .. "_DESC"] or quality)
        ui.qualities[quality] = Check(rarity, text, 4 + ((i - 1) % 4) * 105, -18 - math.floor((i - 1) / 4) * 24,
            function(on)
                selected.qualities[quality] = on or nil
                Changed()
            end)
    end

    local kind = Block(72, "Type and catalyst")
    local function ShowKinds()
        ui.types:SetText(Summary(selected.types, function(key) return key:match("|(.+)$") or ("All " .. key:lower()) end))
        ui.catalysts:SetText(Summary(selected.catalysts))
    end
    ui.ShowKinds = ShowKinds
    Button(kind, "Choose types", 120, 4, -18, function(self) OpenMenu(self, TypeMenu(selected, ShowKinds)) end)
    Button(kind, "Choose catalysts", 120, 4, -44, function(self) OpenMenu(self, CatalystMenu(selected, ShowKinds)) end)
    for key, y in pairs({ types = -24, catalysts = -50 }) do
        ui[key] = Label(kind, "", 132, y)
        ui[key]:SetWidth(EDITOR_WIDTH - 136)
        ui[key]:SetHeight(12)
    end

    local material = Block(44, "Armor material")
    ui.materials = {}
    for i, name in ipairs(LS.MATERIALS) do
        ui.materials[name] = Check(material, name, 4 + (i - 1) * 105, -18, function(on)
            selected.materials[name] = on or nil
            Changed()
        end)
    end

    local level = Block(44, "Item level")
    Label(level, "from", 8, -24)
    ui.minLevel = Edit(level, 45, 34, -20, function(text) selected.minLevel = tonumber(text) end, true)
    Label(level, "to", 96, -24)
    ui.maxLevel = Edit(level, 45, 110, -20, function(text) selected.maxLevel = tonumber(text) end, true)

    local text = Block(70, "Words")
    Label(text, "Name contains", 8, -24)
    ui.nameText = Edit(text, 320, 106, -20, function(value) selected.nameText = value end)
    Tooltip(ui.nameText, "Name contains", "Use this for a base item, such as Thick Leather Tunic, whatever its "
        .. "prefix. Separate several with commas; any one of them is enough.")
    Label(text, "Tooltip contains", 8, -48)
    ui.tooltipText = Edit(text, 320, 106, -44, function(value) selected.tooltipText = value end)
    Tooltip(ui.tooltipText, "Tooltip contains", "Finds any text in the item's tooltip, such as Paradoxical or the "
        .. "words of a special effect. Separate several with commas; any one of them is enough.")
end

local function BuildStatBlock()
    local block = Block(72, "Stats")
    ui.statBlock = block
    ui.statFooter = CreateFrame("Frame", nil, block)
    ui.statFooter:SetWidth(EDITOR_WIDTH)
    ui.statFooter:SetHeight(ROW * 3 + 2)
    Button(ui.statFooter, "Add a stat", 110, 4, 0, function(self)
        local menu = {}
        for _, group in ipairs(LS.STAT_GROUPS) do
            local list = {}
            for _, stat in ipairs(group[2]) do
                list[#list + 1] = { text = stat[2], notCheckable = 1, func = function()
                    table.insert(selected.stats, { key = stat[1] })
                    selected.excluded[stat[1]] = nil
                    CloseDropDownMenus()
                    ShowRule(selected)
                    Changed()
                end }
            end
            menu[#menu + 1] = { text = group[1], notCheckable = 1, hasArrow = true, keepShownOnClick = 1, menuList = list }
        end
        OpenMenu(self, menu)
    end)
    ui.needLabel = Label(ui.statFooter, "How many must match (empty = all)", 130, -5)
    ui.statsNeeded = Edit(ui.statFooter, 30, 320, -1, function(value)
        local needed = tonumber(value)
        selected.statsNeeded = needed and needed >= 1 and needed or nil
    end, true)

    ui.fitItem = Check(ui.statFooter, "Only count stats the item can have", 4, -50, function(on)
        selected.fitItem = on or nil
        if on then selected.statsNeeded = nil end
        ShowRule(selected)
        Changed()
    end)
    Tooltip(ui.fitItem, "Only count stats the item can have",
        "Items roll a set number of primary stats (strength, agility, intellect, spirit, stamina) and other stats. "
        .. "With this ticked, an item needs as many of your listed primaries as it has, and as many of your listed "
        .. "other stats as it has; at least one must match. A common item with 2 primaries only needs your primaries, "
        .. "an epic needs more. Armor, weapon speed and DPS are always needed when listed.")

    function ui.ShowExcluded()
        ui.excluded:SetText(Summary(selected.excluded, function(key) return LS.STAT_LABELS[key] or key end, "None"))
    end
    local exclude = Button(ui.statFooter, "Exclude stats", 110, 4, -26, function(self)
        OpenMenu(self, ExcludeMenu(selected, ui.ShowExcluded))
    end)
    Tooltip(exclude, "Exclude stats", "Items with any of these stats never match this rule, whatever else they have.")
    ui.excluded = Label(ui.statFooter, "", 122, -32)
    ui.excluded:SetWidth(EDITOR_WIDTH - 126)
    ui.excluded:SetHeight(12)
end

local function BuildLookBlock()
    local block = Block(74, "Looks")
    ui.lookBlock = block
    ui.uncollected = Check(block, "Only looks missing from my transmog collection", 4, -17, function(on)
        selected.uncollected = on or nil
        Changed()
    end)
    Label(block, "Match the look of", 8, -50)
    ui.lookEdit = Edit(block, 214, 106, -46, function() end)
    ui.lookEdit:SetScript("OnTextChanged", nil)
    ui.lookEdit:SetScript("OnReceiveDrag", AcceptCursorItem)
    ui.lookEdit:SetScript("OnMouseDown", AcceptCursorItem)
    local function AddTyped()
        local text = strtrim(ui.lookEdit:GetText())
        if text == "" then return end
        local id = ParseItemId(text)
        if id then
            AddLook(id)
        else
            LS:Print("Type an item's number, such as 49623. Names can't be looked up.")
        end
        ui.lookEdit:SetText("")
        ui.lookEdit:ClearFocus()
    end
    ui.lookEdit:SetScript("OnEnterPressed", AddTyped)
    Button(block, "Add", 70, 350, -45, AddTyped)
    Tooltip(ui.lookEdit, "Match a look", "Type the number of any original WotLK item, such as 49623 for Shadowmourne, "
        .. "or paste its Wowhead address. You can also drop an item here, or click here and then shift-click one. "
        .. "Anything that looks the same will match, whatever its name or stats.")
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if link and ui.lookEdit:IsVisible() and ui.lookEdit:HasFocus() and link:find("|Hitem:", 1, true) then
            AddLook(ParseItemId(link))
            ui.lookEdit:ClearFocus()
        end
    end)
end

-- Showing a rule -------------------------------------------------------------

local function ShowStatus()
    if not selected then
        ui.status:SetText("")
    elseif not LS:RuleHasCriteria(selected) then
        ui.status:SetText("This rule has no criteria yet, so it matches nothing.")
    else
        local count = LS:CountMatches(selected)
        ui.status:SetText(string.format("Matches %d item%s in your bags right now.", count, count == 1 and "" or "s"))
    end
end

function LS:OnRefresh()
    if not (window and window:IsShown()) then return end
    if selected then ShowLookNames() end
    ShowStatus()
end

function ShowRule(rule)
    selected = rule
    if not rule then
        ui.scroll:Hide()
        ui.empty:Show()
        ShowStatus()
        return
    end
    loading = true
    ui.scroll:Show()
    ui.empty:Hide()
    for _, key in ipairs({ "enabled", "popup", "chat", "uncollected", "fitItem" }) do
        ui[key]:SetChecked(rule[key] and 1 or nil)
    end
    for _, key in ipairs({ "name", "minLevel", "maxLevel", "nameText", "tooltipText", "statsNeeded" }) do
        ui[key]:SetText(rule[key] or "")
        ui[key]:SetCursorPosition(0)
    end
    for quality, check in pairs(ui.qualities) do check:SetChecked(rule.qualities[quality] and 1 or nil) end
    for name, check in pairs(ui.materials) do check:SetChecked(rule.materials[name] and 1 or nil) end
    ui.sound:SetText(SoundName(rule.sound))
    ui.swatch:SetTexture(unpack(rule.color))
    ui.ShowKinds()

    for i, stat in ipairs(rule.stats) do
        ShowStat(StatRow(i), stat)
    end
    for i = #rule.stats + 1, #statRows do statRows[i]:Hide() end
    ui.statFooter:SetPoint("TOPLEFT", 0, -20 - #rule.stats * ROW)
    local several = #rule.stats > 1
    ui.statBlock:SetHeight(72 + #rule.stats * ROW + (several and ROW or 0))
    ui.ShowExcluded()
    for _, widget in ipairs({ ui.needLabel, ui.statsNeeded }) do
        if several and not rule.fitItem then widget:Show() else widget:Hide() end
    end
    if several then ui.fitItem:Show() else ui.fitItem:Hide() end

    for i, look in ipairs(rule.looks) do
        local row = LookRow(i)
        row.icon:SetTexture(look.texture)
        row:Show()
    end
    for i = #rule.looks + 1, #lookRows do lookRows[i]:Hide() end
    ShowLookNames()
    ui.lookBlock:SetHeight(74 + #rule.looks * ROW)
    LayoutEditor()
    loading = false
    ShowStatus()
end

-- Rule list ------------------------------------------------------------------

local function ListRow(index)
    local row = listRows[index]
    if row then return row end
    row = CreateFrame("Button", nil, ui.list)
    row:SetWidth(LIST_WIDTH - 26)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * 20)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetAllPoints()
    row.back:SetTexture(0.2, 0.6, 0.5, 0.4)
    row.color = row:CreateTexture(nil, "ARTWORK")
    row.color:SetWidth(8)
    row.color:SetHeight(14)
    row.color:SetPoint("LEFT", 3, 0)
    row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 16, 0)
    row.text:SetPoint("RIGHT", -2, 0)
    row.text:SetHeight(12)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function()
        CloseDropDownMenus()
        ShowRule(LS.db.rules[index])
        RefreshList()
    end)
    listRows[index] = row
    return row
end

function RefreshList()
    local rules = LS.db.rules
    for i, rule in ipairs(rules) do
        local row = ListRow(i)
        row.text:SetText(rule.enabled and rule.name or (rule.name .. " (off)"))
        if rule.enabled then row.text:SetTextColor(1, 1, 1) else row.text:SetTextColor(0.5, 0.5, 0.5) end
        row.color:SetTexture(unpack(rule.color))
        if rule == selected then row.back:Show() else row.back:Hide() end
        row:Show()
    end
    for i = #rules + 1, #listRows do listRows[i]:Hide() end
    ui.list:SetHeight(math.max(1, #rules * 20))
end

local function SelectedIndex()
    for i, rule in ipairs(LS.db.rules) do
        if rule == selected then return i end
    end
end

local function Select(rule)
    ShowRule(rule)
    RefreshList()
    Changed()
end

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, inner in pairs(value) do copy[key] = Copy(inner) end
    return copy
end

local function MoveRule(step)
    local rules, index = LS.db.rules, SelectedIndex()
    if not index or not rules[index + step] then return end
    rules[index], rules[index + step] = rules[index + step], rules[index]
    RefreshList()
    Changed()
end

StaticPopupDialogs["LOOTSCOUT_DELETE_RULE"] = {
    text = "Delete the LootScout rule \"%s\"?",
    button1 = YES, button2 = NO,
    OnAccept = function(_, rule)
        local rules = LS.db.rules
        for i = #rules, 1, -1 do
            if rules[i] == rule then
                table.remove(rules, i)
                Select(rules[i] or rules[i - 1])
            end
        end
    end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

local function BuildList()
    Label(window, "Rules", 20, -40, "GameFontNormal")
    local scroll = CreateFrame("ScrollFrame", "LootScoutListScroll", window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -58)
    scroll:SetWidth(LIST_WIDTH - 26)
    scroll:SetHeight(HEIGHT - 58 - 148)
    ui.list = CreateFrame("Frame", nil, scroll)
    ui.list:SetWidth(LIST_WIDTH - 26)
    ui.list:SetHeight(1)
    scroll:SetScrollChild(ui.list)

    local y = -(HEIGHT - 140)
    Button(window, "New", 92, 16, y, function()
        local rule = LS:NormalizeRule({})
        table.insert(LS.db.rules, rule)
        Select(rule)
    end)
    Button(window, "Copy", 92, 110, y, function()
        if not selected then return end
        local rule = Copy(selected)
        rule.name = rule.name .. " (copy)"
        table.insert(LS.db.rules, rule)
        Select(rule)
    end)
    local up = Button(window, "Move up", 92, 16, y - 24, function() MoveRule(-1) end)
    Tooltip(up, "Rule order", "If an item matches several rules, the highest one in the list is used.")
    Button(window, "Move down", 92, 110, y - 24, function() MoveRule(1) end)
    Button(window, "Delete", 92, 16, y - 48, function()
        if not selected then return end
        local dialog = StaticPopup_Show("LOOTSCOUT_DELETE_RULE", selected.name)
        if dialog then dialog.data = selected end
    end)
    Button(window, "Test alert", 92, 110, y - 48, function()
        if selected then LS:TestAlert(selected) end
    end)
end

-- Window ---------------------------------------------------------------------

local function Setting(text, key, x)
    local check = Check(window, text, x, -(HEIGHT - 42), function(on)
        LS.db[key] = on
        LS:RefreshSoon(0)
    end)
    check:SetChecked(LS.db[key] and 1 or nil)
end

local function BuildWindow()
    window = CreateFrame("Frame", "LootScoutWindow", UIParent)
    window:Hide()
    window:SetWidth(WIDTH)
    window:SetHeight(HEIGHT)
    window:SetPoint("CENTER")
    window:SetFrameStrata("HIGH")
    window:SetToplevel(true)
    window:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    window:EnableMouse(true)
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetScript("OnHide", function() CloseDropDownMenus() end)
    table.insert(UISpecialFrames, "LootScoutWindow")
    local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -16)
    title:SetText("LootScout")
    local version = GetAddOnMetadata and GetAddOnMetadata("LootScout", "Version")
    if version then
        local label = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        label:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 4, 1)
        label:SetText(version)
    end
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    BuildList()
    ui.scroll = CreateFrame("ScrollFrame", "LootScoutEditorScroll", window, "UIPanelScrollFrameTemplate")
    ui.scroll:SetPoint("TOPLEFT", LIST_WIDTH + 38, -42)
    ui.scroll:SetWidth(EDITOR_WIDTH)
    ui.scroll:SetHeight(HEIGHT - 42 - 72)
    ui.editor = CreateFrame("Frame", nil, ui.scroll)
    ui.editor:SetWidth(EDITOR_WIDTH)
    ui.editor:SetHeight(1)
    ui.scroll:SetScrollChild(ui.editor)
    ui.empty = Label(window, "Click New to make your first rule.", LIST_WIDTH + 38, -60, "GameFontHighlight")
    ui.status = Label(window, "", LIST_WIDTH + 38, -(HEIGHT - 60), "GameFontNormalSmall")

    BuildAlertBlock()
    BuildItemBlocks()
    BuildStatBlock()
    BuildLookBlock()

    Setting("Highlight in bags", "highlight", 16)
    Setting("Pulse new finds", "pulse", 150)
    Setting("Also check crafted, bought and quest items", "includeOther", 275)
    Button(window, "Move alerts", 100, WIDTH - 124, -(HEIGHT - 42), function() LS:ToggleMover() end)
end

function LS:ToggleOptions()
    if not window then BuildWindow() end
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        ShowRule(selected or self.db.rules[1])
        RefreshList()
    end
end

-- Minimap button -------------------------------------------------------------

local minimapButton

local function PlaceMinimapButton()
    local angle, radius = math.rad(LS.db.minimapAngle), Minimap:GetWidth() / 2 + 5
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then  -- as with ElvUI
        local side = math.max(math.abs(x), math.abs(y))
        x, y = x / side, y / side
    end
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function FollowCursor()
    local x, y = GetCursorPosition()
    local centerX, centerY = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    LS.db.minimapAngle = math.deg(math.atan2(y / scale - centerY, x / scale - centerX)) % 360
    PlaceMinimapButton()
end

local function ShowMinimapButton()
    if LS.db.minimapButton then minimapButton:Show() else minimapButton:Hide() end
end

function LS:CreateMinimapButton()
    local button = CreateFrame("Button", "LootScoutMinimapButton", Minimap)
    minimapButton = button
    button:SetWidth(32)
    button:SetHeight(32)
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetWidth(20)
    icon:SetHeight(20)
    icon:SetPoint("TOPLEFT", 6, -6)
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetWidth(54)
    ring:SetHeight(54)
    ring:SetPoint("TOPLEFT")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", FollowCursor) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnClick", function()
        GameTooltip:Hide()
        LS:ToggleOptions()
    end)
    Tooltip(button, "LootScout", "Click to open or close your rules. Drag to move this button around the minimap.")
    PlaceMinimapButton()
    ShowMinimapButton()
end

function LS:CreateOptionsPanel()
    local panel = CreateFrame("Frame", "LootScoutOptionsPanel", UIParent)
    panel:Hide()
    panel.name = "LootScout"
    Label(panel, "LootScout", 16, -16, "GameFontNormalLarge")
    Label(panel, "Alerts you when loot matches your rules and highlights it in your bags.", 16, -42)
    Button(panel, "Open LootScout", 140, 16, -64, function()
        if not (window and window:IsShown()) then LS:ToggleOptions() end
    end)
    Label(panel, "You can also type /lootscout.", 16, -94)
    local check = Check(panel, "Show the minimap button", 12, -112, function(on)
        LS.db.minimapButton = on
        ShowMinimapButton()
    end)
    check:SetChecked(LS.db.minimapButton and 1 or nil)
    InterfaceOptions_AddCategory(panel)
end
