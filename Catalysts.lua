-- Learns the names of all catalysts. HoT only tells players the catalyst of one item at a time, so
-- this asks about a varied sample of items, slowly, once per account, and remembers the names.
local _, LS = ...

-- One item from each of the 200 most common stat combinations.
local SAMPLE = {
    1007499, 1006253, 1006993, 1079589, 1066605, 1003453, 1132757, 1015324, 1059522, 1125108,
    1004680, 1013250, 1012871, 1105300, 1015448, 1084575, 1068011, 1014329, 1003588, 1004922,
    1010250, 1019091, 1059938, 1112515, 1105605, 1069405, 1009792, 1018955, 1070246, 1015614,
    1015206, 1015963, 1011166, 1013801, 1049588, 1012115, 1014724, 1009661, 1008926, 1013863,
    1003541, 1053543, 1038472, 1035459, 1016307, 1017164, 1025484, 1011359, 1012719, 1009510,
    1012157, 1074751, 1008094, 1136472, 1014050, 1019749, 1055009, 1121969, 1016642, 1163979,
    1007855, 1147099, 1036656, 1002995, 1011337, 1015995, 1007806, 1001099, 1005954, 1082073,
    1008956, 1093261, 1129417, 1148710, 1050238, 1005586, 1013379, 1064613, 1005325, 1008532,
    1025654, 1012705, 1095997, 1003825, 1109541, 1015766, 1145674, 1008519, 1044350, 1008777,
    1111141, 1016066, 1018784, 1017930, 1010556, 1102478, 1064278, 1152474, 1121993, 1086021,
    1164431, 1010759, 1068285, 1084254, 1022499, 1079529, 1070110, 1092199, 1084299, 1011199,
    1115491, 1158758, 1133106, 1004320, 1005715, 1035197, 1137086, 1029633, 1009593, 1110950,
    1003316, 1047588, 1029298, 1015909, 1008301, 1020702, 1089947, 1004666, 1084336, 1136473,
    1012275, 1010498, 1107683, 1007103, 1011873, 1020508, 1065978, 1001707, 1011431, 1045322,
    1000183, 1004480, 1007750, 1004531, 1008726, 1002672, 1015202, 1050092, 1147953, 1029883,
    1135609, 1014862, 1164059, 1012711, 1003177, 1078371, 1012957, 1010211, 1137824, 1085731,
    1033320, 1140878, 1002351, 1010557, 1163936, 1011455, 1089435, 1101038, 1010589, 1011411,
    1025411, 1004649, 1010165, 1058597, 1063148, 1011220, 1154895, 1125917, 1147480, 1093144,
    1001189, 1055134, 1070168, 1016381, 1021060, 1054941, 1064341, 1009761, 1078478, 1164390,
    1133145, 1058850, 1008388, 1074324, 1075986, 1118492, 1017887, 1053727, 1152889, 1165714,
}

local START_DELAY, SECONDS_PER_ITEM = 8, 0.25

local asked = {}  -- sample items asked about this session
local learner = CreateFrame("Frame")
learner:Hide()
learner:SetScript("OnUpdate", function(self, elapsed)
    self.wait = self.wait - elapsed
    if self.wait > 0 or InCombatLockdown() then return end
    self.wait = SECONDS_PER_ITEM
    self.index = self.index + 1
    if SAMPLE[self.index] then
        asked[SAMPLE[self.index]] = true
        LS:LearnCatalyst(SAMPLE[self.index])
    else
        self:Hide()
        -- no answers at all means something went wrong: try again next login
        LS.db.catalystsLearned = self.answered
    end
end)

-- Asks for an item's catalyst and remembers its name. The answer usually comes a moment later, with
-- HOT_ITEM_STAT_GROUP_UPDATE, which calls this again.
function LS:LearnCatalyst(id)
    local _, name = GetItemStatGroup(id)
    if name and name ~= "" then
        self.db.catalysts[name] = true
        if asked[id] then learner.answered = true end
    end
end

function LS:StartLearningCatalysts()
    if self.db.catalystsLearned or not GetItemStatGroup then return end
    learner.index, learner.wait = 0, START_DELAY
    learner:Show()
end

-- 0 to 100 while learning, nil otherwise.
function LS:GetLearningProgress()
    return learner:IsShown() and math.floor(learner.index / #SAMPLE * 100) or nil
end
