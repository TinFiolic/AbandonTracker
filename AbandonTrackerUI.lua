-- AbandonTrackerUI.lua
local addonName, AT = ...

AbandonTrackerUI = {}
local UI = AbandonTrackerUI

-- UI Configuration
local FRAME_WIDTH = 800
local FRAME_HEIGHT = 500
local ITEM_HEIGHT = 25
local COLUMN_WIDTH = {
    QUEST = FRAME_WIDTH * 0.34,
    ZONE = FRAME_WIDTH * 0.22,
    LEVEL = FRAME_WIDTH * 0.09,
    STATUS = FRAME_WIDTH * 0.13,
    TIME = FRAME_WIDTH * 0.2
}

-- Initialize UI components
function UI:Init()
    -- Create minimap button first thing
    self.minimapButton = self:CreateMinimapButton()
end

-- Minimap Button (created at startup)
function UI:CreateMinimapButton()
    local button = CreateFrame("Button", "AbandonTrackerMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("HIGH") -- Increased strata for better visibility
    button:SetPoint("TOPLEFT", Minimap, "TOPLEFT", 0, 0) -- More visible position
    
    -- Make button movable
    button:SetMovable(true)
    button:EnableMouse(true)
    
    -- Create a proper background (darker to make icon stand out)
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", button, "CENTER", -11, 12) -- Explicit center positioning
    
    -- Set your custom icon with precise positioning
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24) -- Slightly smaller for better appearance
    icon:SetPoint("CENTER", button, "CENTER", -11, 12) -- Explicit center positioning
    icon:SetTexture("Interface\\AddOns\\AbandonTracker\\icon\\icon.tga")
    
    -- Add a border
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(54, 54)
    border:SetPoint("CENTER", button, "CENTER", 0, 0) -- Explicit center positioning
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    
    button:RegisterForClicks("LeftButtonUp")
    button:SetScript("OnClick", function() UI:Toggle() end)
    
    button:SetScript("OnEnter", function()
        GameTooltip:SetOwner(button, "ANCHOR_LEFT")
        GameTooltip:SetText("AbandonTracker")
        GameTooltip:AddLine("Left-click to toggle window", 1, 1, 1)
        GameTooltip:AddLine("Right-click and drag to move", 1, 1, 1)
        GameTooltip:Show()
    end)
    
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    
    button:RegisterForDrag("RightButton")
    button:SetScript("OnDragStart", function(self) self:StartMoving() end)
    button:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    
    -- Make sure the button is shown
    button:Show()
    
    return button
end

function UI:CreateMainFrame()
    local frame = CreateFrame("Frame", "AbandonTrackerFrame", UIParent)
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 }
    })
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    -- Title
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -20)
    title:SetText("AbandonTracker v1.335.2")

    -- Close Button
    local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeButton:SetPoint("TOPRIGHT", -5, -5)
    closeButton:SetScript("OnClick", function() frame:Hide() end)

    -- Info Button
    local infoButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    infoButton:SetSize(22, 22)
    infoButton:SetPoint("TOPLEFT", 12, -12)
    infoButton:SetText("")
    local infoText = infoButton:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    infoText:SetPoint("CENTER", 0, 0)
    infoText:SetText("|cff66ccffi|r")
    infoText:SetShadowColor(0, 0, 0, 1)
    infoText:SetShadowOffset(1, -1)
    infoButton:SetScript("OnClick", function()
        if not UI.infoFrame then
            local infoFrame = CreateFrame("Frame", "AbandonTrackerInfoFrame", UIParent)
            infoFrame:SetSize(520, 150)
            infoFrame:SetPoint("CENTER")
            infoFrame:SetFrameStrata("DIALOG")
            infoFrame:EnableMouse(true)
            infoFrame:SetToplevel(true)
            infoFrame:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true,
                tileSize = 32,
                edgeSize = 32,
                insets = { left = 11, right = 12, top = 12, bottom = 11 }
            })
            infoFrame:Hide()

            local infoTitle = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            infoTitle:SetPoint("TOP", 0, -16)
            infoTitle:SetText("AbandonTracker Info")

            local closeInfoButton = CreateFrame("Button", nil, infoFrame, "UIPanelCloseButton")
            closeInfoButton:SetPoint("TOPRIGHT", -5, -5)
            closeInfoButton:SetScript("OnClick", function() infoFrame:Hide() end)

            local creditText = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            creditText:SetPoint("TOPLEFT", 20, -46)
            creditText:SetText("Made by Tin Fiolic")

            local linkLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            linkLabel:SetPoint("TOPLEFT", 20, -72)
            linkLabel:SetText("Addon Link:")

            local addonUrl = "https://www.curseforge.com/wow/addons/abandon-tracker"
            local linkBox = CreateFrame("EditBox", nil, infoFrame)
            linkBox:SetSize(470, 22)
            linkBox:SetPoint("TOPLEFT", 20, -92)
            linkBox:SetAutoFocus(false)
            linkBox:SetFontObject("GameFontHighlightSmall")
            linkBox:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 }
            })
            linkBox:SetBackdropColor(0, 0, 0, 0.85)
            linkBox:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
            linkBox:SetTextInsets(6, 6, 0, 0)
            linkBox:SetText(addonUrl)
            linkBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            linkBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
            linkBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
            linkBox:SetScript("OnTextChanged", function(self, userInput)
                if userInput then
                    self:SetText(addonUrl)
                    self:HighlightText()
                end
            end)

            local copyHint = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            copyHint:SetPoint("TOPLEFT", linkBox, "BOTTOMLEFT", 0, -2)
            copyHint:SetText("Click to select, Ctrl+C to copy")

            UI.infoFrame = infoFrame
        end

        UI.infoFrame:Show()
    end)

    -- Column Headers
    local questHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    questHeader:SetPoint("TOPLEFT", 25, -80)
    questHeader:SetText("Quest Name")
    
    local zoneHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    zoneHeader:SetPoint("TOPLEFT", 25 + COLUMN_WIDTH.QUEST, -80)
    zoneHeader:SetText("Zone")

    local levelHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    levelHeader:SetPoint("TOPLEFT", 25 + COLUMN_WIDTH.QUEST + COLUMN_WIDTH.ZONE, -80)
    levelHeader:SetText("Level")

    local statusHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    statusHeader:SetPoint("TOPLEFT", 25 + COLUMN_WIDTH.QUEST + COLUMN_WIDTH.ZONE + COLUMN_WIDTH.LEVEL, -80)
    statusHeader:SetText("Status")
    
    local timeHeader = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    timeHeader:SetPoint("TOPRIGHT", -35, -80)
    timeHeader:SetText("Status Updated On")

    -- Fix search box - correctly handling placeholder text
    local searchBox = CreateFrame("EditBox", nil, frame)
    searchBox:SetPoint("TOPLEFT", 20, -50)
    searchBox:SetSize(200, 40)
    searchBox:SetFontObject("GameFontHighlight")
    searchBox:SetAutoFocus(false)
    searchBox:SetTextInsets(8, 8, 0, 14)
    
    -- Create texture and border
    local searchBoxBg = searchBox:CreateTexture(nil, "BACKGROUND")
    searchBoxBg:SetTexture("Interface\\Common\\Common-Input-Border")
    searchBoxBg:SetSize(200, 40)
    searchBoxBg:SetPoint("CENTER", 0, 0)
    
    -- Add placeholder text as a separate fontstring
    local placeholderText = searchBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    placeholderText:SetPoint("LEFT", 8, 6)
    placeholderText:SetText("Search quests & items...")
    placeholderText:SetJustifyH("LEFT")
    
    searchBox:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        if text == "" then
            placeholderText:Show()
        else
            placeholderText:Hide()
        end
        UI:UpdateAbandonedList()
    end)
    
    UI.searchBox = searchBox

    -- Scroll Frame
    local scrollFrame = CreateFrame("ScrollFrame", "AbandonTrackerScrollFrame", frame, "FauxScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 5, -100)
    scrollFrame:SetSize(FRAME_WIDTH - 40, FRAME_HEIGHT - 150)
    
    -- List Items
    local listItems = {}
    for i = 1, 15 do
        local item = CreateFrame("Button", "AbandonTrackerItem"..i, frame)
        item:SetSize(FRAME_WIDTH - 40, ITEM_HEIGHT)
        item:SetPoint("TOPLEFT", 25, -100 - (i-1)*ITEM_HEIGHT)
        
        -- Quest Name
        item.quest = item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        item.quest:SetPoint("LEFT", 5, 0)
        item.quest:SetWidth(COLUMN_WIDTH.QUEST - 10)
        item.quest:SetJustifyH("LEFT")
        
        -- Zone
        item.zone = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        item.zone:SetPoint("LEFT", COLUMN_WIDTH.QUEST, 0)
        item.zone:SetWidth(COLUMN_WIDTH.ZONE - 10)
        item.zone:SetJustifyH("LEFT")

        -- Level
        item.level = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        item.level:SetPoint("LEFT", COLUMN_WIDTH.QUEST + COLUMN_WIDTH.ZONE, 0)
        item.level:SetWidth(COLUMN_WIDTH.LEVEL - 10)
        item.level:SetJustifyH("LEFT")

        -- Status
        item.status = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        item.status:SetPoint("LEFT", COLUMN_WIDTH.QUEST + COLUMN_WIDTH.ZONE + COLUMN_WIDTH.LEVEL, 0)
        item.status:SetWidth(COLUMN_WIDTH.STATUS - 10)
        item.status:SetJustifyH("LEFT")
        
        -- Timestamp
        item.time = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        item.time:SetPoint("RIGHT", -20, 0)
        item.time:SetWidth(COLUMN_WIDTH.TIME - 10)
        item.time:SetJustifyH("RIGHT")
        
        item:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight", "ADD")
		item:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
		item:SetScript("OnClick", function(self, btn)
			if btn == "LeftButton" then 
				if self.questID then 
					-- Show details and hide main window
					AT:ShowQuestDetails(self.questID)
					UI.frame:Hide()
				end
			elseif btn == "RightButton" then
				-- Right-click to remove individual quest with confirmation
				if self.questID then
					StaticPopupDialogs["CONFIRM_REMOVE_QUEST"] = {
						text = "Are you sure you want to remove this quest from the list?",
						button1 = "Yes",
						button2 = "No",
						OnAccept = function()
							SlashCmdList["ABANDONTRACKER_REMOVE"](tostring(self.questID))
						end,
						timeout = 0,
						whileDead = true,
						hideOnEscape = true,
						preferredIndex = 3,
					}
					StaticPopup_Show("CONFIRM_REMOVE_QUEST")
				end
			elseif btn == "MiddleButton" then
				StaticPopupDialogs["ABANDONTRACKER_NOTE"] = {
					text = "Enter note (max 40 chars):",
					button1 = "Save", 
					button2 = "Cancel",
					hasEditBox = true, 
					maxLetters = 40,
					OnAccept = function(popup)
						AT:SetQuestNote(self.questID, popup.editBox:GetText())
						UI:UpdateAbandonedList()
					end,
					OnShow = function(popup)
						popup.editBox:SetText(AT:GetQuestNote(self.questID) or "")
					end,
					timeout = 0, 
					whileDead = true, 
					hideOnEscape = true
				}
				StaticPopup_Show("ABANDONTRACKER_NOTE")
			end
		end)
		
        listItems[i] = item
    end
    
    scrollFrame:SetScript("OnVerticalScroll", function(_, offset)
        FauxScrollFrame_OnVerticalScroll(scrollFrame, offset, ITEM_HEIGHT, function() UI:UpdateAbandonedList() end)
    end)

    self.scrollFrame = scrollFrame
    self.listItems = listItems

    -- Clear Button
    local clearButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    clearButton:SetSize(100, 20)
    clearButton:SetPoint("BOTTOMRIGHT", -10, 10)
    clearButton:SetText("Clear All")
	clearButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	clearButton:SetScript("OnClick", function()
		StaticPopupDialogs["CONFIRM_CLEAR_ALL"] = {
			text = "Are you sure you want to clear all abandoned quests?",
			button1 = "Yes",
			button2 = "No",
			OnAccept = function()
				SlashCmdList["ABANDONTRACKER_CLEAR"]()
			end,
			timeout = 0,
			whileDead = true,
			hideOnEscape = true,
			preferredIndex = 3,
		}
		StaticPopup_Show("CONFIRM_CLEAR_ALL")
	end)
    return frame
end

-- Helper function to truncate text with ellipsis for overflow
function UI:TruncateText(text, maxLength)
    if not text then return "" end
    if #text <= maxLength then return text end
    return string.sub(text, 1, maxLength - 3) .. "..."
end

function UI:UpdateAbandonedList()
    local scrollFrame = self.scrollFrame
    local listItems = self.listItems
    local searchText = self.searchBox:GetText():lower()
    
    local filtered = {}
    for questID, questData in pairs(AT.abandonedQuests) do
        local title = type(questData) == "table" and questData.title or questData
        title = title or ("Unknown Quest (ID: " .. tostring(questID) .. ")")
        local details = type(questData) == "table" and questData.details or nil
        local zone = (details and (details.completedZone or details.completedSubZone or details.completedCity or details.acceptedZone or details.acceptedSubZone or details.acceptedCity)) or "Unknown"
        local level = (details and details.level) or "?"
        local statusText, statusColor = AT:GetQuestStatus(questID)
        local statusUpdatedAt = (type(questData) == "table" and (questData.statusUpdatedAt or questData.completedAt or questData.abandonedAt or questData.timestamp)) or nil

        -- Search in title and zone
        if title:lower():find(searchText, 1, true) or tostring(zone):lower():find(searchText, 1, true) then
            table.insert(filtered, {
                id = questID,
                title = title,
                timestamp = statusUpdatedAt,
                zone = zone,
                level = level,
                statusText = statusText,
                statusColor = statusColor
            })
        end
    end
    
    table.sort(filtered, function(a,b) return (a.timestamp or "") > (b.timestamp or "") end)
    
    FauxScrollFrame_Update(scrollFrame, #filtered, #listItems, ITEM_HEIGHT)
    local offset = FauxScrollFrame_GetOffset(scrollFrame)
    
    for i = 1, #listItems do
        local item = listItems[i]
        local index = i + offset
        
        if index <= #filtered then
            local quest = filtered[index]
            item.questID = quest.id
            item.questTitle = quest.title
            
            -- Format timestamp
            local formattedTime = "Unknown"
            if quest.timestamp then
                formattedTime = quest.timestamp:gsub("(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)", "%1/%2/%3 %4:%5:%6")
            end
            
            -- Set columns
            item.quest:SetText("|cffff6600" .. quest.title .. "|r")
            item.zone:SetText("|cffffcc66" .. tostring(quest.zone) .. "|r")
            item.level:SetText("|cff99ddff" .. tostring(quest.level) .. "|r")
            item.status:SetText(quest.statusColor .. quest.statusText .. "|r")
            item.time:SetText("|cffaaaaaa" .. formattedTime .. "|r")

            item:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(self.questTitle)
                GameTooltip:AddLine("Zone: " .. tostring(quest.zone), 1, 0.82, 0, true)
                GameTooltip:AddLine("Level: " .. tostring(quest.level), 0.7, 0.9, 1, true)
                GameTooltip:AddLine("Status: " .. tostring(quest.statusText), quest.statusText == "COMPLETED" and 0.2 or 1, quest.statusText == "COMPLETED" and 1 or 1, quest.statusText == "COMPLETED" and 0.2 or 0)
				GameTooltip:AddLine("Left-click for quest details", 0.4, 1, 0.6)
                GameTooltip:AddLine("Right-click to remove from list", 0.7, 0.7, 1)
				GameTooltip:AddLine("Middle-click: Add note", 1, 0.5, 0)
				GameTooltip:AddLine("__________________________________", 1, 1, 1)

				local note = AT:GetQuestNote(self.questID)
				if note then
					GameTooltip:AddLine("Note: |cffffcc00" .. note, 0.8, 0.8, 0.8, true)
				else
					GameTooltip:AddLine("No note set for this quest.", 0.7, 0.7, 0.7)
				end
				GameTooltip:Show()
            end)
            item:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            
            item:Show()
        else
            item:Hide()
        end
    end
end

function UI:Toggle()
    if not self.frame then
        self.frame = self:CreateMainFrame()
    end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self.frame:Show()
        self:UpdateAbandonedList()
    end
end
