-- AbandonTracker.lua
local addonName, AT = ...

-- Initialize frame for event handling
local eventFrame = CreateFrame("Frame")

-- Register events
eventFrame:RegisterEvent("QUEST_REMOVED")
eventFrame:RegisterEvent("QUEST_ACCEPTED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("QUEST_COMPLETE")
eventFrame:RegisterEvent("QUEST_FINISHED")
eventFrame:RegisterEvent("QUEST_QUERY_COMPLETE")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

-- Table to store quest item data
AT.questItems = {}

-- Database to store quest titles for abandoned quests with timestamps
AT.abandonedQuests = {}

-- Game version
AT.gameVersion = "classic"

-- Table to track active quests
AT.activeQuests = {}

-- Cached quest data while quests are still active in the log
AT.questDataCache = {}
AT.questTooltip = nil
AT.lastQuestLogSnapshot = {}
AT.recentlyTurnedIn = {}
AT.completedQuests = {}
AT.completedQuestIDs = {}
AT.pendingTurnInTitle = nil
AT.pendingTurnInContext = nil
AT.pendingTurnInAt = 0
AT.lastCompletedQueryAt = 0
AT.debugEnabled = false

local function wipeTable(tbl)
    if wipe then
        wipe(tbl)
        return
    end
    for k in pairs(tbl) do
        tbl[k] = nil
    end
end

function AT:Debug(message)
    if not self.debugEnabled then
        return
    end
    print("|cff66ccffAbandonTracker Debug|r: " .. tostring(message))
end

function AT:DetectGameVersion()
    local _, _, _, clientVersion = GetBuildInfo()
    clientVersion = tonumber(clientVersion) -- Convert the version string to a number
    if clientVersion and clientVersion >= 40000 then
        self.gameVersion = "cata"
    else
        self.gameVersion = "classic"
    end
end

function AT:GetQuestIDFromQuestLink(questLink)
    if not questLink then
        return nil
    end
    return tonumber(questLink:match("|Hquest:(%d+):"))
end

function AT:GetQuestLogEntry(index)
    local a1, a2, a3, a4, a5, a6, a7, a8, a9 = GetQuestLogTitle(index)
    local title = a1
    local level = a2
    local isHeader
    local isComplete
    local questID

    local function toBool(value)
        return value == true or value == 1
    end

    -- Retail/Cata-style: title, level, tag, isHeader, isCollapsed, isComplete, ...
    if type(a4) == "boolean" then
        isHeader = a4
        isComplete = toBool(a6)
        questID = a8 or a9
    -- Wrath 3.3.5-style: title, level, tag, suggestedGroup, isHeader, isCollapsed, isComplete, ...
    elseif type(a5) == "boolean" or type(a5) == "number" then
        isHeader = toBool(a5)
        isComplete = toBool(a7)
        questID = a9
    else
        isHeader = false
        isComplete = false
        questID = nil
    end

    local questLink = GetQuestLink(index)
    if not questID then
        questID = self:GetQuestIDFromQuestLink(questLink)
    end

    -- No quest link and no ID strongly indicates a category header on 3.3.5
    if not isHeader and not questID and not questLink then
        isHeader = true
    end

    return {
        title = title,
        level = level,
        isHeader = isHeader and true or false,
        isComplete = isComplete and true or false,
        questID = questID
    }
end

function AT:GetQuestIdentifierByIndex(index, title, fallbackQuestID)
    if fallbackQuestID then
        return fallbackQuestID
    end

    local questLink = GetQuestLink(index)
    local questIDFromLink = self:GetQuestIDFromQuestLink(questLink)
    if questIDFromLink then
        return questIDFromLink
    end

    if title and title ~= "" then
        return "title:" .. title
    end

    return "index:" .. tostring(index)
end

function AT:GetQuestLogIndexByID(questID)
    local numEntries = GetNumQuestLogEntries() or 0
    for i = 1, numEntries do
        local entry = self:GetQuestLogEntry(i)
        if not entry.isHeader then
            local resolvedID = self:GetQuestIdentifierByIndex(i, entry.title, entry.questID)
            if resolvedID == questID then
                return i
            end
        end
    end
    return nil
end

function AT:GetQuestTitleFromLog(questID)
    local index = self:GetQuestLogIndexByID(questID)
    if not index then
        return nil
    end
    return self:GetQuestLogEntry(index).title
end

-- Function to get quest title using quest log first, then tooltip fallback
function AT:GetQuestTitle(questID)
    local title = self:GetQuestTitleFromLog(questID)
    if title and title ~= "" then
        return title
    end

    if type(questID) ~= "number" then
        return tostring(questID)
    end

    local tooltip = self.questTooltip
    if not tooltip then
        tooltip = CreateFrame("GameTooltip", "ATQuestTooltip", nil, "GameTooltipTemplate")
        self.questTooltip = tooltip
    end
    tooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
    tooltip:SetHyperlink("quest:" .. questID)
    if tooltip:NumLines() > 0 then
        local firstLine = _G["ATQuestTooltipTextLeft1"]
        if firstLine then
            title = firstLine:GetText()
        end
    end
    return title or ("Unknown Quest (ID: " .. tostring(questID) .. ")")
end

function AT:ExtractItemIDFromLink(itemLink)
    if not itemLink then
        return nil
    end
    return tonumber(itemLink:match("item:(%d+)"))
end

function AT:CaptureQuestData(questID, questLogIndex, skipQuestText)
    local index = questLogIndex or self:GetQuestLogIndexByID(questID)
    if not index then
        return nil
    end

    local entry = self:GetQuestLogEntry(index)
    if entry.isHeader then
        return nil
    end

    local title = entry.title
    local level = entry.level
    local resolvedQuestID = self:GetQuestIdentifierByIndex(index, title, entry.questID or questID)
    local cached = self.questDataCache[resolvedQuestID] or {}
    cached.title = title or cached.title
    cached.level = level or cached.level or 0
    cached.isComplete = entry.isComplete
    cached.objectives = {}
    local numObjectives = GetNumQuestLeaderBoards(index) or 0
    for i = 1, numObjectives do
        local objectiveText, objectiveType, isFinished = GetQuestLogLeaderBoard(i, index)
        if objectiveText and objectiveText ~= "" then
            table.insert(cached.objectives, {
                text = objectiveText,
                objectiveType = objectiveType,
                finished = isFinished and true or false
            })
        end
    end

    if not skipQuestText then
        local selectedIndex = GetQuestLogSelection()
        SelectQuestLogEntry(index)
        local descriptionText, objectiveSummaryText = GetQuestLogQuestText()
        cached.description = descriptionText
        cached.objectiveSummaryText = objectiveSummaryText
        if selectedIndex and selectedIndex ~= index then
            SelectQuestLogEntry(selectedIndex)
        end
    end
    local specialItemLink = GetQuestLogSpecialItemInfo(index)
    local specialItemID = self:ExtractItemIDFromLink(specialItemLink)
    if specialItemID and specialItemID > 0 then
        cached.items = {
            {
                itemId = specialItemID,
                type = "special",
                name = GetItemInfo(specialItemID) or ("Item ID: " .. specialItemID)
            }
        }
    else
        cached.items = nil
    end

    self.questDataCache[resolvedQuestID] = cached
    return cached, resolvedQuestID
end

function AT:CaptureQuestAcceptanceContext(questID)
    local cached = self.questDataCache[questID] or {}
    local zone = GetRealZoneText()
    local subZone = GetSubZoneText()
    local city = GetMinimapZoneText()

    cached.acceptedZone = (zone and zone ~= "") and zone or nil
    cached.acceptedSubZone = (subZone and subZone ~= "") and subZone or nil
    cached.acceptedCity = (city and city ~= "") and city or nil

    local targetName = UnitName("target")
    if UnitExists("target") and targetName and targetName ~= "" and not UnitIsPlayer("target") then
        cached.acceptedFrom = targetName
    end

    local x, y = GetPlayerMapPosition("player")
    if x and y and x > 0 and y > 0 then
        cached.acceptedX = x * 100
        cached.acceptedY = y * 100
    end

    self.questDataCache[questID] = cached
end

-- Scan the quest log and add all active quests to our tracking
function AT:ScanQuestLog(skipQuestText)
    local previousSnapshot = self.lastQuestLogSnapshot
    local newSnapshot = {}
    wipeTable(self.activeQuests)

    local numEntries = GetNumQuestLogEntries() or 0
    for i = 1, numEntries do
        local entry = self:GetQuestLogEntry(i)
        if not entry.isHeader then
            local resolvedID = self:GetQuestIdentifierByIndex(i, entry.title, entry.questID)
            self.activeQuests[resolvedID] = true
            newSnapshot[resolvedID] = true
            self:CaptureQuestData(resolvedID, i, skipQuestText)
        end
    end

    self.lastQuestLogSnapshot = newSnapshot
    return previousSnapshot, newSnapshot
end

function AT:IsTurnInRecent(questKey)
    local turnedInAt = self.recentlyTurnedIn[questKey]
    if not turnedInAt then
        return false
    end
    if (GetTime() - turnedInAt) <= 10 then
        return true
    end
    self.recentlyTurnedIn[questKey] = nil
    return false
end

function AT:IsPendingTurnInForQuest(questKey)
    if not self.pendingTurnInTitle or self.pendingTurnInTitle == "" then
        return false
    end
    if not self.pendingTurnInAt or (GetTime() - self.pendingTurnInAt) > 20 then
        return false
    end

    local cached = self.questDataCache[questKey]
    local questTitle = cached and cached.title
    if not questTitle then
        local stored = self.abandonedQuests[questKey]
        if type(stored) == "table" then
            questTitle = stored.title
        end
    end

    return questTitle and questTitle == self.pendingTurnInTitle
end

function AT:NormalizeCompletedQuestTable(rawCompleted)
    local normalized = {}
    if type(rawCompleted) ~= "table" then
        return normalized
    end

    for key, value in pairs(rawCompleted) do
        if type(key) == "number" then
            if value == true or value == 1 then
                normalized[key] = true
            end
        elseif type(value) == "number" then
            normalized[value] = true
        end
    end

    return normalized
end

function AT:IsQuestTracked(questID)
    if self.abandonedQuests[questID] ~= nil then
        return true
    end

    local numericQuestID = tonumber(questID)
    if numericQuestID and self.abandonedQuests[numericQuestID] ~= nil then
        return true
    end

    if numericQuestID and self.abandonedQuests[tostring(numericQuestID)] ~= nil then
        return true
    end

    return false
end

function AT:RequestCompletedQuestQuery(force)
    if not QueryQuestsCompleted then
        return
    end

    local now = GetTime()
    if force or (now - (self.lastCompletedQueryAt or 0)) >= 2 then
        QueryQuestsCompleted()
        self.lastCompletedQueryAt = now
    end
end

function AT:RefreshCompletedQuestIDs()
    if not GetQuestsCompleted then
        return
    end

    local raw = GetQuestsCompleted()
    local completed = self:NormalizeCompletedQuestTable(raw)
    self.completedQuestIDs = completed

    local context = nil
    local titleHint = nil
    if self.pendingTurnInAt and (GetTime() - self.pendingTurnInAt) <= 20 then
        context = self.pendingTurnInContext
        titleHint = self.pendingTurnInTitle
    end

    local updatedAny = false
    for questID, isDone in pairs(completed) do
        local stored = self.abandonedQuests[questID] or self.abandonedQuests[tostring(questID)]
        if isDone and stored then
            if self:MarkQuestCompleted(questID, context, titleHint, true) then
                updatedAny = true
            end
        end
    end

    self.pendingTurnInContext = nil
    self.pendingTurnInTitle = nil
    self.pendingTurnInAt = 0

    if updatedAny and AbandonTrackerUI and AbandonTrackerUI.frame and AbandonTrackerUI.frame:IsShown() then
        AbandonTrackerUI:UpdateAbandonedList()
    end
end

function AT:IsQuestCompletedByAPI(questID)
    local numericQuestID = tonumber(questID)
    if not numericQuestID then
        return false
    end

    if self.completedQuestIDs and self.completedQuestIDs[numericQuestID] then
        return true
    end

    if not IsQuestFlaggedCompleted then
        return false
    end

    local ok, completed = pcall(IsQuestFlaggedCompleted, numericQuestID)
    return ok and (completed == true or completed == 1) or false
end

function AT:HandleQuestLogRemovals(previousSnapshot, currentSnapshot)
    local previousCount = 0
    for _ in pairs(previousSnapshot) do
        previousCount = previousCount + 1
    end
    local currentCount = 0
    for _ in pairs(currentSnapshot) do
        currentCount = currentCount + 1
    end
    self:Debug("QUEST_LOG_UPDATE snapshot sizes: previous=" .. tostring(previousCount) .. ", current=" .. tostring(currentCount))

    local removedCount = 0
    for questKey in pairs(previousSnapshot) do
        if not currentSnapshot[questKey] then
            removedCount = removedCount + 1
            if self:IsTurnInRecent(questKey) then
                self:Debug("QUEST_LOG_UPDATE removal skipped (quest turned in): " .. tostring(questKey))
                if not self:IsQuestTracked(questKey) then
                    self:RecordAbandonedQuest(questKey)
                end
                self:MarkQuestCompleted(questKey)
                self.recentlyTurnedIn[questKey] = nil
            elseif self:IsPendingTurnInForQuest(questKey) then
                self:Debug("QUEST_LOG_UPDATE removal treated as completion (pending turn-in title match): " .. tostring(questKey))
                if not self:IsQuestTracked(questKey) then
                    self:RecordAbandonedQuest(questKey)
                end
                self:MarkQuestCompleted(questKey, self.pendingTurnInContext, self.pendingTurnInTitle, true)
            elseif self:IsQuestCompletedByAPI(questKey) then
                self:Debug("QUEST_LOG_UPDATE removal treated as completion by API: " .. tostring(questKey))
                if not self:IsQuestTracked(questKey) then
                    self:RecordAbandonedQuest(questKey)
                end
                self:MarkQuestCompleted(questKey)
            else
                self:Debug("QUEST_LOG_UPDATE removal treated as abandon: " .. tostring(questKey))
                self:RecordAbandonedQuest(questKey)
            end
        end
    end
    if removedCount == 0 then
        self:Debug("QUEST_LOG_UPDATE snapshot diff: no quest removals.")
    end
end

function AT:RecordAbandonedQuest(questID)
    if not questID then
        self:Debug("RecordAbandonedQuest called with nil questID.")
        return
    end
    if type(questID) ~= "number" then
        self:Debug("RecordAbandonedQuest skipped non-numeric quest identifier: " .. tostring(questID))
        return
    end

    local cached = self.questDataCache[questID]
    if not cached and not self.activeQuests[questID] then
        self:Debug("RecordAbandonedQuest skipped for questID " .. tostring(questID) .. " (not cached and not active).")
        return
    end
    cached = cached or {}
    local questTitle = cached.title or self:GetQuestTitle(questID)
    local timestamp = date("%Y-%m-%d %H:%M:%S")

    self.abandonedQuests[questID] = {
        title = questTitle,
        status = "ABANDONED",
        timestamp = timestamp,
        abandonedAt = timestamp,
        statusUpdatedAt = timestamp,
        items = cached.items,
        completed = self.completedQuests[questID] and true or false,
        details = {
            level = cached.level,
            description = cached.description,
            objectiveSummaryText = cached.objectiveSummaryText,
            objectives = cached.objectives,
            acceptedZone = cached.acceptedZone,
            acceptedSubZone = cached.acceptedSubZone,
            acceptedCity = cached.acceptedCity,
            acceptedFrom = cached.acceptedFrom,
            acceptedX = cached.acceptedX,
            acceptedY = cached.acceptedY
        }
    }

    local playerKey = self:GetPlayerKey()
    if not AbandonTrackerDB.characters[playerKey] then
        AbandonTrackerDB.characters[playerKey] = {
            abandonedQuests = {},
            questNotes = {}
        }
    end
    AbandonTrackerDB.characters[playerKey].abandonedQuests[questID] = self.abandonedQuests[questID]

    print("|cff33ff99AbandonTracker|r: Quest added to list: |cffff6600" .. questTitle .. "|r")
    self:DisplayQuestItems(questTitle, cached.items)
    self:Debug("Recorded abandoned quest " .. tostring(questID) .. ": " .. tostring(questTitle))

    if AbandonTrackerUI and AbandonTrackerUI.frame and AbandonTrackerUI.frame:IsShown() then
        AbandonTrackerUI:UpdateAbandonedList()
    end

    self.activeQuests[questID] = nil
    self.questDataCache[questID] = nil
end

function AT:MarkQuestCompleted(questID, contextOverride, titleHint, skipLiveContext)
    local numericQuestID = tonumber(questID)
    if numericQuestID then
        self.completedQuests[numericQuestID] = true
    end

    local statusUpdatedAt = date("%Y-%m-%d %H:%M:%S")
    local context = contextOverride
    if not context and self.pendingTurnInContext and self.pendingTurnInAt and (GetTime() - self.pendingTurnInAt) <= 20 then
        context = self.pendingTurnInContext
    end
    if not context and not skipLiveContext then
        context = self:CaptureCurrentQuestContext()
    end
    if not titleHint and self.pendingTurnInTitle and self.pendingTurnInTitle ~= "" then
        titleHint = self.pendingTurnInTitle
    end

    local cachedTitle = nil
    if numericQuestID then
        cachedTitle = (self.questDataCache[numericQuestID] and self.questDataCache[numericQuestID].title) or self:GetQuestTitle(numericQuestID)
    elseif type(questID) == "string" then
        cachedTitle = questID:match("^title:(.+)$") or questID
    end

    local matched = false

    local function ensureStoredTable(key)
        local value = self.abandonedQuests[key]
        if type(value) == "table" then
            return value
        end
        if value == nil then
            return nil
        end
        local converted = {
            title = tostring(value),
            status = "ABANDONED",
            details = {}
        }
        self.abandonedQuests[key] = converted
        return converted
    end

    local function setIfProvided(target, field, value)
        if value ~= nil and value ~= "" then
            target[field] = value
        end
    end

    local function applyCompletion(stored)
        local wasCompleted = stored.status == "COMPLETED" or stored.completed
        stored.completed = true
        stored.status = "COMPLETED"
        if not wasCompleted then
            stored.completedAt = statusUpdatedAt
            stored.statusUpdatedAt = statusUpdatedAt
            stored.timestamp = statusUpdatedAt
        else
            stored.completedAt = stored.completedAt or statusUpdatedAt
            stored.statusUpdatedAt = stored.statusUpdatedAt or stored.completedAt
            stored.timestamp = stored.timestamp or stored.statusUpdatedAt
        end
        stored.details = stored.details or {}

        local canApplyContext = context and (not titleHint or (stored.title and stored.title == titleHint))
        if canApplyContext then
            setIfProvided(stored.details, "completedZone", context.zone)
            setIfProvided(stored.details, "completedSubZone", context.subZone)
            setIfProvided(stored.details, "completedCity", context.city)
            setIfProvided(stored.details, "completedFrom", context.npc)
            if context.x then
                stored.details.completedX = context.x
            end
            if context.y then
                stored.details.completedY = context.y
            end
        end
    end

    local direct = ensureStoredTable(questID)
    if type(direct) == "table" then
        applyCompletion(direct)
        matched = true
    end

    if numericQuestID then
        local numericDirect = ensureStoredTable(numericQuestID)
        if type(numericDirect) == "table" and numericDirect ~= direct then
            applyCompletion(numericDirect)
            matched = true
        end
        local stringDirect = ensureStoredTable(tostring(numericQuestID))
        if type(stringDirect) == "table" and stringDirect ~= direct and stringDirect ~= numericDirect then
            applyCompletion(stringDirect)
            matched = true
        end
    end

    if cachedTitle and cachedTitle ~= "" then
        for key, stored in pairs(self.abandonedQuests) do
            if type(stored) ~= "table" and stored ~= nil then
                stored = ensureStoredTable(key)
            end
            if type(stored) == "table" and stored.title == cachedTitle then
                applyCompletion(stored)
                matched = true
            end
        end
    end

    return matched
end

function AT:CaptureCurrentQuestContext()
    local context = {}
    local zone = GetRealZoneText()
    local subZone = GetSubZoneText()
    local city = GetMinimapZoneText()

    context.zone = (zone and zone ~= "") and zone or nil
    context.subZone = (subZone and subZone ~= "") and subZone or nil
    context.city = (city and city ~= "") and city or nil

    local targetName = UnitName("target")
    if UnitExists("target") and targetName and targetName ~= "" and not UnitIsPlayer("target") then
        context.npc = targetName
    end

    if not context.npc then
        local npcTextCandidates = {
            "QuestNPCModelText",
            "QuestFrameNpcNameText"
        }
        for _, globalName in ipairs(npcTextCandidates) do
            local obj = _G[globalName]
            if obj and obj.GetText then
                local txt = obj:GetText()
                if txt and txt ~= "" then
                    context.npc = txt
                    break
                end
            end
        end
    end

    local x, y = GetPlayerMapPosition("player")
    if x and y and x > 0 and y > 0 then
        context.x = x * 100
        context.y = y * 100
    end

    return context
end

function AT:SetQuestNote(questID, note)
    local playerKey = self:GetPlayerKey()
    if not AbandonTrackerDB or not AbandonTrackerDB.characters or not AbandonTrackerDB.characters[playerKey] then
        return
    end
    if not AbandonTrackerDB.characters[playerKey].questNotes then
        AbandonTrackerDB.characters[playerKey].questNotes = {}
    end
    local normalized = tostring(note or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if normalized == "" then
        AbandonTrackerDB.characters[playerKey].questNotes[questID] = nil
    else
        AbandonTrackerDB.characters[playerKey].questNotes[questID] = normalized
    end
end

function AT:GetQuestNote(questID)
    local playerKey = self:GetPlayerKey()
    if not AbandonTrackerDB or not AbandonTrackerDB.characters or not AbandonTrackerDB.characters[playerKey] then
        return nil
    end
    return AbandonTrackerDB.characters[playerKey].questNotes 
        and AbandonTrackerDB.characters[playerKey].questNotes[questID]
end

function AT:GetStoredQuestDetails(questID)
    local stored = self.abandonedQuests[questID]
    if type(stored) == "table" and stored.details then
        return stored.details
    end
    return self.questDataCache[questID]
end

function AT:GetQuestStatus(questID)
    local numericQuestID = tonumber(questID)
    local stored = self.abandonedQuests[questID]
    if not stored and numericQuestID then
        stored = self.abandonedQuests[numericQuestID]
    end

    if type(stored) == "table" and stored.status == "COMPLETED" then
        return "COMPLETED", "|cff33ff33"
    end

    if type(stored) == "table" and stored.completed then
        return "COMPLETED", "|cff33ff33"
    end

    if numericQuestID and self.completedQuests[numericQuestID] then
        return "COMPLETED", "|cff33ff33"
    end

    if numericQuestID and self.completedQuestIDs[numericQuestID] then
        local alreadyCompleted = type(stored) == "table" and (stored.status == "COMPLETED" or stored.completed)
        if not alreadyCompleted then
            self:MarkQuestCompleted(numericQuestID, nil, nil, true)
        end
        return "COMPLETED", "|cff33ff33"
    end

    local isCompleted = false

    if numericQuestID and IsQuestFlaggedCompleted then
        local ok, completed = pcall(IsQuestFlaggedCompleted, numericQuestID)
        isCompleted = ok and (completed == true or completed == 1) or false
    end

    if isCompleted then
        self.completedQuests[numericQuestID] = true
        if type(stored) == "table" then
            stored.completed = true
        end
        return "COMPLETED", "|cff33ff33"
    end
    return "ABANDONED", "|cffffff00"
end

function AT:DisplayQuestItems(questTitle, items)
    if not items or #items == 0 then
        return
    end

    print("|cff33ff99AbandonTracker|r: Quest helper items for |cffff6600" .. questTitle .. "|r:")
    for _, item in ipairs(items) do
        if item.itemId then
            local itemLink = select(2, GetItemInfo(item.itemId))
            if itemLink then
                print("  - " .. itemLink)
            else
                print("  - " .. (item.name or ("Item ID: " .. item.itemId)))
            end
        else
            print("  - " .. (item.name or "Unknown Item"))
        end
    end
end

-- Function to handle events
eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" and ... == addonName then
        if not AbandonTrackerDB then
            AbandonTrackerDB = {
                characters = {}
            }
        end
        
        if not AbandonTrackerDB.characters then
            AbandonTrackerDB.characters = {}
        end
        
        local playerKey = AT:GetPlayerKey()
        
        if not AbandonTrackerDB.characters[playerKey] then
            AbandonTrackerDB.characters[playerKey] = {
                abandonedQuests = {},
                customQuestItems = {},
                questNotes = {},
                completedQuests = {}
            }
        end

        if not AbandonTrackerDB.characters[playerKey].questNotes then
            AbandonTrackerDB.characters[playerKey].questNotes = {}
        end
        if not AbandonTrackerDB.characters[playerKey].completedQuests then
            AbandonTrackerDB.characters[playerKey].completedQuests = {}
        end

        if AbandonTrackerUI then
            AbandonTrackerUI:Init()
        end

        AT.abandonedQuests = AbandonTrackerDB.characters[playerKey].abandonedQuests or {}
        AT.completedQuests = AbandonTrackerDB.characters[playerKey].completedQuests or {}
        AT:ScanQuestLog(false)
        AT:RequestCompletedQuestQuery(true)
        print("|cff33ff99AbandonTracker|r v1.335.2: Loaded. Tracking abandoned quests for " .. playerKey .. ".")
        AT:Debug("Initial quest log snapshot captured (integrated quest-log mode).")

    elseif event == "PLAYER_ENTERING_WORLD" then
        AT:Debug("Event: PLAYER_ENTERING_WORLD")
        AT:ScanQuestLog(false)
        AT:RequestCompletedQuestQuery(true)

    elseif event == "QUEST_QUERY_COMPLETE" then
        AT:Debug("Event: QUEST_QUERY_COMPLETE")
        AT:RefreshCompletedQuestIDs()

    elseif event == "QUEST_LOG_UPDATE" then
        AT:Debug("Event: QUEST_LOG_UPDATE")
        local previousSnapshot, currentSnapshot = AT:ScanQuestLog(false)
        AT:HandleQuestLogRemovals(previousSnapshot, currentSnapshot)

    elseif event == "QUEST_TURNED_IN" then
        local turnedInQuestID = ...
        if turnedInQuestID then
            AT.recentlyTurnedIn[turnedInQuestID] = GetTime()
            AT:MarkQuestCompleted(turnedInQuestID)
            AT:Debug("Event: QUEST_TURNED_IN for quest " .. tostring(turnedInQuestID))
            if AbandonTrackerUI and AbandonTrackerUI.frame and AbandonTrackerUI.frame:IsShown() then
                AbandonTrackerUI:UpdateAbandonedList()
            end
        else
            AT:Debug("Event: QUEST_TURNED_IN with nil quest ID")
        end

    elseif event == "QUEST_COMPLETE" then
        AT.pendingTurnInContext = AT:CaptureCurrentQuestContext()
        AT.pendingTurnInTitle = GetTitleText and GetTitleText() or nil
        AT.pendingTurnInAt = GetTime()
        AT:Debug("Event: QUEST_COMPLETE; pending turn-in title=" .. tostring(AT.pendingTurnInTitle))

    elseif event == "QUEST_FINISHED" then
        AT.pendingTurnInContext = AT:CaptureCurrentQuestContext()
        if not AT.pendingTurnInTitle or AT.pendingTurnInTitle == "" then
            AT.pendingTurnInTitle = GetTitleText and GetTitleText() or nil
        end
        AT.pendingTurnInAt = GetTime()
        AT:Debug("Event: QUEST_FINISHED; requesting completed quest refresh")
        AT:RequestCompletedQuestQuery(true)

    elseif event == "QUEST_ACCEPTED" then
        local questLogIndex, questID = ...
        if questID then
            AT.activeQuests[questID] = true
            local _, resolvedID = AT:CaptureQuestData(questID)
            AT:CaptureQuestAcceptanceContext(resolvedID or questID)
            AT:Debug("Event: QUEST_ACCEPTED for quest " .. tostring(questID))
        elseif questLogIndex then
            local entry = AT:GetQuestLogEntry(questLogIndex)
            if not entry.isHeader then
                local resolvedID = AT:GetQuestIdentifierByIndex(questLogIndex, entry.title, entry.questID)
                AT.activeQuests[resolvedID] = true
                AT:CaptureQuestData(resolvedID, questLogIndex, false)
                AT:CaptureQuestAcceptanceContext(resolvedID)
                AT:Debug("Event: QUEST_ACCEPTED resolved via index for quest " .. tostring(resolvedID))
            end
        end

    elseif event == "QUEST_REMOVED" then
        local questID = ...
        AT:Debug("Event: QUEST_REMOVED for quest " .. tostring(questID) .. " (classification deferred to QUEST_LOG_UPDATE)")

    elseif event == "PLAYER_LOGOUT" then
        local playerKey = AT:GetPlayerKey()
        if not AbandonTrackerDB.characters[playerKey] then
            AbandonTrackerDB.characters[playerKey] = {}
        end
        AbandonTrackerDB.characters[playerKey].abandonedQuests = AT.abandonedQuests
        AbandonTrackerDB.characters[playerKey].completedQuests = AT.completedQuests
    end
end)

-- Function to get a unique key for the current character
function AT:GetPlayerKey()
    local playerName = UnitName("player")
    local realmName = GetRealmName()
    return playerName .. "-" .. realmName
end


-- Enhanced slash commands
SLASH_ABANDONTRACKER1 = "/at"
SLASH_ABANDONTRACKER2 = "/abandontracker"
SlashCmdList["ABANDONTRACKER"] = function(msg)
    local command, rest = msg:match("^(%S*)%s*(.-)$")
    command = command or ""

    if command == "ui" or command == "" then
        -- Toggle UI
        if AbandonTrackerUI then
            AbandonTrackerUI:Toggle()
        else
            print("|cff33ff99AbandonTracker|r: UI module not loaded.")
        end
    elseif command == "debug" then
        if rest == "on" then
            AT.debugEnabled = true
        elseif rest == "off" then
            AT.debugEnabled = false
        else
            AT.debugEnabled = not AT.debugEnabled
        end
        print("|cff33ff99AbandonTracker|r: Debug " .. (AT.debugEnabled and "enabled" or "disabled") .. ".")
    elseif command == "status" then
        local activeCount = 0
        for _ in pairs(AT.activeQuests) do
            activeCount = activeCount + 1
        end
        local questCount = 0
        for _ in pairs(AT.abandonedQuests) do
            questCount = questCount + 1
        end
        print("|cff33ff99AbandonTracker|r: Status - active quests tracked: " .. tostring(activeCount) .. ", tracked abandoned quests: " .. tostring(questCount))
    end
end

SLASH_ABANDONTRACKER_REMOVE1 = "/atremove"
SlashCmdList["ABANDONTRACKER_REMOVE"] = function(msg)
    local questID = tonumber(msg) or msg
    if questID and questID ~= "" and AT.abandonedQuests[questID] then
        local playerKey = AT:GetPlayerKey()
        AT.abandonedQuests[questID] = nil
        if AbandonTrackerDB.characters and AbandonTrackerDB.characters[playerKey] then
            AbandonTrackerDB.characters[playerKey].abandonedQuests[questID] = nil
        end
        print("|cff33ff99AbandonTracker|r: Removed quest ID " .. tostring(questID) .. " from abandoned quest history.")
        if AbandonTrackerUI and AbandonTrackerUI.frame and AbandonTrackerUI.frame:IsShown() then
            AbandonTrackerUI:UpdateAbandonedList()
        end
    else
        print("|cffff0000AbandonTracker|r: Invalid quest ID or quest not found in abandoned history.")
    end
end

SLASH_ABANDONTRACKER_CLEAR1 = "/atclear"
SlashCmdList["ABANDONTRACKER_CLEAR"] = function()
    AT.abandonedQuests = {}
    local playerKey = AT:GetPlayerKey()
    if AbandonTrackerDB.characters and AbandonTrackerDB.characters[playerKey] then
        AbandonTrackerDB.characters[playerKey].abandonedQuests = {}
    else
        AbandonTrackerDB.abandonedQuests = {}
    end
    print("|cff33ff99AbandonTracker|r: Cleared abandoned quest history.")
    if AbandonTrackerUI and AbandonTrackerUI.frame and AbandonTrackerUI.frame:IsShown() then
        AbandonTrackerUI:UpdateAbandonedList()
    end
end

function AT:ShowQuestDetails(questID)
    local storedQuest = self.abandonedQuests[questID]
    local details = self:GetStoredQuestDetails(questID) or self:CaptureQuestData(questID) or {}
    local statusText, statusColor = self:GetQuestStatus(questID)

    local questTitle
    local questItems
    if type(storedQuest) == "table" then
        questTitle = storedQuest.title
        questItems = storedQuest.items
    else
        questTitle = storedQuest
    end

    questTitle = questTitle or details.title or self:GetQuestTitle(questID)
    local questLevel = details.level or 0
    local description = details.description or "No quest description cached."
    local objectiveSummary = details.objectiveSummaryText or "No objective summary cached."
    local objectives = details.objectives or {}
    local items = questItems or details.items
    local acceptedZone = details.acceptedZone
    local acceptedSubZone = details.acceptedSubZone
    local acceptedCity = details.acceptedCity
    local acceptedFrom = details.acceptedFrom
    local acceptedX = details.acceptedX
    local acceptedY = details.acceptedY
    local completedZone = details.completedZone
    local completedSubZone = details.completedSubZone
    local completedCity = details.completedCity
    local completedFrom = details.completedFrom
    local completedX = details.completedX
    local completedY = details.completedY
    local statusUpdatedAt = (type(storedQuest) == "table" and storedQuest.statusUpdatedAt) or (type(storedQuest) == "table" and storedQuest.timestamp)

    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(550, 450)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(true)
    frame:SetToplevel(true)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 8, right = 8, top = 8, bottom = 8 }
    })

    local titleBar = frame:CreateTexture(nil, "ARTWORK")
    titleBar:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    titleBar:SetWidth(600)
    titleBar:SetHeight(64)
    titleBar:SetPoint("TOP", 0, 12)

    local titleText = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    titleText:SetPoint("TOP", titleBar, "TOP", 0, -14)
    titleText:SetText(questTitle .. " (Level " .. questLevel .. ")")

    local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", -5, -5)
    closeButton:SetScript("OnClick", function()
        frame:Hide()
        if AbandonTrackerUI and AbandonTrackerUI.frame then
            AbandonTrackerUI.frame:Show()
        end
    end)

    local scrollFrame = CreateFrame("ScrollFrame", nil, frame)
    scrollFrame:SetPoint("TOPLEFT", 20, -45)
    scrollFrame:SetPoint("BOTTOMRIGHT", -42, 35)

    local scrollBar = CreateFrame("Slider", nil, frame, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", 4, -16)
    scrollBar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", 4, 16)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValue(0)
    scrollBar:SetValueStep(16)
    scrollBar.scrollStep = 32

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(500, 900)
    scrollFrame:SetScrollChild(content)

    local function updateScrollRange()
        local maxScroll = math.max(0, content:GetHeight() - scrollFrame:GetHeight())
        local currentValue = scrollBar:GetValue()
        scrollBar:SetMinMaxValues(0, maxScroll)
        if currentValue > maxScroll then
            currentValue = maxScroll
        end
        scrollBar:SetValue(currentValue)
        scrollFrame:SetVerticalScroll(currentValue)
        scrollBar:SetShown(maxScroll > 0)
    end

    scrollBar:SetScript("OnValueChanged", function(self, value)
        scrollFrame:SetVerticalScroll(value)
    end)

    scrollFrame:EnableMouseWheel(true)
    scrollFrame:SetScript("OnMouseWheel", function(_, delta)
        local current = scrollBar:GetValue()
        local minVal, maxVal = scrollBar:GetMinMaxValues()
        local nextValue = current - (delta * (scrollBar.scrollStep or 32))
        if nextValue < minVal then
            nextValue = minVal
        elseif nextValue > maxVal then
            nextValue = maxVal
        end
        scrollBar:SetValue(nextValue)
    end)

    scrollFrame:SetScript("OnSizeChanged", function()
        updateScrollRange()
    end)

    local function textHeight(fontString)
        local height = fontString:GetStringHeight()
        if not height or height < 12 then
            height = fontString:GetHeight()
        end
        if not height or height < 12 then
            height = 14
        end
        return height
    end

    local yOffset = -10

    local statusHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    statusHeader:SetPoint("TOPLEFT", 10, yOffset)
    statusHeader:SetText("Status:")
    yOffset = yOffset - 20

    local statusValue = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    statusValue:SetPoint("TOPLEFT", 15, yOffset)
    statusValue:SetWidth(470)
    statusValue:SetJustifyH("LEFT")
    statusValue:SetText(statusColor .. statusText .. "|r")
    yOffset = yOffset - textHeight(statusValue) - 14

    if statusUpdatedAt then
        local updatedHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        updatedHeader:SetPoint("TOPLEFT", 10, yOffset)
        updatedHeader:SetText("Status Updated On:")
        yOffset = yOffset - 20

        local updatedValue = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        updatedValue:SetPoint("TOPLEFT", 15, yOffset)
        updatedValue:SetWidth(470)
        updatedValue:SetJustifyH("LEFT")
        updatedValue:SetText("|cffaaaaaa" .. tostring(statusUpdatedAt) .. "|r")
        yOffset = yOffset - textHeight(updatedValue) - 14
    end

    local descHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    descHeader:SetPoint("TOPLEFT", 10, yOffset)
    descHeader:SetText("Quest Description:")
    yOffset = yOffset - 20

    local descText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    descText:SetPoint("TOPLEFT", 15, yOffset)
    descText:SetWidth(470)
    descText:SetJustifyH("LEFT")
    descText:SetText(description)
    yOffset = yOffset - textHeight(descText) - 20

    local summaryHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    summaryHeader:SetPoint("TOPLEFT", 10, yOffset)
    summaryHeader:SetText("Objective Summary:")
    yOffset = yOffset - 20

    local summaryText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    summaryText:SetPoint("TOPLEFT", 15, yOffset)
    summaryText:SetWidth(470)
    summaryText:SetJustifyH("LEFT")
    summaryText:SetText(objectiveSummary)
    yOffset = yOffset - textHeight(summaryText) - 20

    local hasContext = acceptedZone or acceptedSubZone or acceptedCity or acceptedFrom
    if hasContext then
        local contextHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        contextHeader:SetPoint("TOPLEFT", 10, yOffset)
        contextHeader:SetText("Quest Context:")
        yOffset = yOffset - 20

        if acceptedFrom then
            local fromText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            fromText:SetPoint("TOPLEFT", 15, yOffset)
            fromText:SetWidth(470)
            fromText:SetJustifyH("LEFT")
            local giverLine = "Picked up from: |cffff8800" .. tostring(acceptedFrom)
            if acceptedX and acceptedY then
                giverLine = giverLine .. string.format(" (%.1f, %.1f)", acceptedX, acceptedY)
            end
            giverLine = giverLine .. "|r"
            fromText:SetText(giverLine)
            yOffset = yOffset - textHeight(fromText) - 6
        end

        if acceptedZone then
            local zoneText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            zoneText:SetPoint("TOPLEFT", 15, yOffset)
            zoneText:SetWidth(470)
            zoneText:SetJustifyH("LEFT")
            zoneText:SetText("Zone: |cffff8800" .. tostring(acceptedZone) .. "|r")
            yOffset = yOffset - textHeight(zoneText) - 6
        end

        if acceptedCity and acceptedCity ~= acceptedZone and acceptedCity ~= acceptedSubZone then
            local cityText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            cityText:SetPoint("TOPLEFT", 15, yOffset)
            cityText:SetWidth(470)
            cityText:SetJustifyH("LEFT")
            cityText:SetText("City/Area: " .. tostring(acceptedCity))
            yOffset = yOffset - textHeight(cityText) - 6
        end

        if acceptedSubZone and acceptedSubZone ~= acceptedZone then
            local subZoneText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            subZoneText:SetPoint("TOPLEFT", 15, yOffset)
            subZoneText:SetWidth(470)
            subZoneText:SetJustifyH("LEFT")
            subZoneText:SetText("Subzone: |cffff8800" .. tostring(acceptedSubZone) .. "|r")
            yOffset = yOffset - textHeight(subZoneText) - 6
        end

        yOffset = yOffset - 12
    end

    local hasCompletionContext = completedZone or completedSubZone or completedCity or completedFrom
    if hasCompletionContext then
        local completionHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        completionHeader:SetPoint("TOPLEFT", 10, yOffset)
        completionHeader:SetText("Completion Context:")
        yOffset = yOffset - 20

        if completedFrom then
            local completedFromText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            completedFromText:SetPoint("TOPLEFT", 15, yOffset)
            completedFromText:SetWidth(470)
            completedFromText:SetJustifyH("LEFT")
            local turnedInLine = "Turned in to: |cff33ff99" .. tostring(completedFrom)
            if completedX and completedY then
                turnedInLine = turnedInLine .. string.format(" (%.1f, %.1f)", completedX, completedY)
            end
            turnedInLine = turnedInLine .. "|r"
            completedFromText:SetText(turnedInLine)
            yOffset = yOffset - textHeight(completedFromText) - 6
        end

        if completedZone then
            local completedZoneText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            completedZoneText:SetPoint("TOPLEFT", 15, yOffset)
            completedZoneText:SetWidth(470)
            completedZoneText:SetJustifyH("LEFT")
            completedZoneText:SetText("Zone: |cff33ff99" .. tostring(completedZone) .. "|r")
            yOffset = yOffset - textHeight(completedZoneText) - 6
        end

        if completedCity and completedCity ~= completedZone and completedCity ~= completedSubZone then
            local completedCityText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            completedCityText:SetPoint("TOPLEFT", 15, yOffset)
            completedCityText:SetWidth(470)
            completedCityText:SetJustifyH("LEFT")
            completedCityText:SetText("City/Area: " .. tostring(completedCity))
            yOffset = yOffset - textHeight(completedCityText) - 6
        end

        if completedSubZone and completedSubZone ~= completedZone then
            local completedSubZoneText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            completedSubZoneText:SetPoint("TOPLEFT", 15, yOffset)
            completedSubZoneText:SetWidth(470)
            completedSubZoneText:SetJustifyH("LEFT")
            completedSubZoneText:SetText("Subzone: |cff33ff99" .. tostring(completedSubZone) .. "|r")
            yOffset = yOffset - textHeight(completedSubZoneText) - 6
        end

        yOffset = yOffset - 12
    end

    if #objectives > 0 then
        local objectiveHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        objectiveHeader:SetPoint("TOPLEFT", 10, yOffset)
        objectiveHeader:SetText("Objectives:")
        yOffset = yOffset - 20

        for _, objective in ipairs(objectives) do
            local objectiveLine = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            objectiveLine:SetPoint("TOPLEFT", 15, yOffset)
            objectiveLine:SetWidth(470)
            objectiveLine:SetJustifyH("LEFT")
            objectiveLine:SetText(objective.text or "Unknown objective")
            yOffset = yOffset - textHeight(objectiveLine) - 6
        end
        yOffset = yOffset - 10
    end

    if items and #items > 0 then
        local itemsHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        itemsHeader:SetPoint("TOPLEFT", 10, yOffset)
        itemsHeader:SetText("Quest Helper Items:")
        yOffset = yOffset - 20

        for _, itemData in ipairs(items) do
            local itemID = itemData.itemId

            local icon = content:CreateTexture(nil, "ARTWORK")
            icon:SetSize(20, 20)
            icon:SetPoint("TOPLEFT", 15, yOffset)
            if itemID then
                icon:SetTexture(GetItemIcon(itemID) or "Interface\\Icons\\INV_Misc_QuestionMark")
            else
                icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            end

            local itemText = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            itemText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            if itemID then
                itemText:SetText(select(2, GetItemInfo(itemID)) or itemData.name or ("Item ID: " .. itemID))
            else
                itemText:SetText(itemData.name or "Unknown Item")
            end

            if itemID then
                local iconButton = CreateFrame("Button", nil, content)
                iconButton:SetSize(20, 20)
                iconButton:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, 0)
                iconButton:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetHyperlink("item:" .. itemID)
                    GameTooltip:Show()
                end)
                iconButton:SetScript("OnLeave", function()
                    GameTooltip:Hide()
                end)
            end

            yOffset = yOffset - 24
        end
        yOffset = yOffset - 10
    end

    local wowheadHeader = content:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    wowheadHeader:SetPoint("TOPLEFT", 10, yOffset)
    wowheadHeader:SetText("Wowhead Link:")
    yOffset = yOffset - 20

    AT:DetectGameVersion()
    local url = AT.gameVersion == "cata"
        and ("https://www.wowhead.com/cata/quest=" .. questID)
        or ("https://www.wowhead.com/wotlk/quest=" .. questID)

    local editBox = CreateFrame("EditBox", nil, content)
    editBox:SetSize(400, 20)
    editBox:SetPoint("TOPLEFT", 15, yOffset)
    editBox:SetAutoFocus(false)
    editBox:SetFontObject("GameFontHighlightSmall")
    editBox:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 }
    })
    editBox:SetBackdropColor(0, 0, 0, 0.85)
    editBox:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    editBox:SetTextInsets(6, 6, 0, 0)
    editBox:SetText(url)
    editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    editBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    editBox:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(url)
            self:HighlightText()
        end
    end)

    local copyHint = content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    copyHint:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -2)
    copyHint:SetText("Click to select, Ctrl+C to copy")

    local requiredHeight = math.abs(yOffset) + 100
    if requiredHeight < 900 then
        requiredHeight = 900
    end
    content:SetHeight(requiredHeight)
    updateScrollRange()

    frame:Show()
end
