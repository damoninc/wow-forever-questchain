local _, ns = ...

ForeverQuestChainTimelinePageMixin = {}
local TimelinePage = ForeverQuestChainTimelinePageMixin

local Widgets = ns.Widgets
local Timeline = ns.Timeline
local colors = Widgets.colors
local statuses = Widgets.statuses
local panelInset = Widgets.panelInset
local partyLineHeight = Widgets.partyLineHeight
local font = Widgets.font
local label = Widgets.label
local setBreadcrumbText = Widgets.setBreadcrumbText
local hideAll = Widgets.hideAll
local updateScroll = Widgets.updateScroll
local resetScroll = Widgets.resetScroll
local setPartyStatus = Widgets.setPartyStatus

local cardEdge = { edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }
local rewardLineHeight = 43
local xpColor = { 0.82, 0.77, 1 }
local coinColor = { 1, 0.82, 0.42 }
local reputationColor = { 0.56, 0.86, 0.66 }

local function addLocations(tooltip, heading, locations)
    tooltip:AddLine(heading)
    if #locations == 0 then tooltip:AddLine("Unavailable", 1, 1, 1) end
    for _, location in ipairs(locations) do
        tooltip:AddLine(Widgets.locationText(location), 1, 1, 1, true)
    end
end

local function addItems(tooltip, heading, field)
    tooltip:AddLine(heading)
    if field.state ~= "known" then
        tooltip:AddLine(Widgets.rewardStatus(field), 1, 1, 1)
    elseif #field.value == 0 then
        tooltip:AddLine("None", 1, 1, 1)
    else
        for _, item in ipairs(field.value) do
            local quantity = item.quantity > 1 and (" x" .. item.quantity) or ""
            tooltip:AddLine(Widgets.itemName(item) .. quantity, 1, 1, 1, true)
        end
    end
end

local function showQuestTooltip(row, quest, rewards)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:SetText(quest.title .. "  /  #" .. quest.id, 1, 1, 1, 1, true)
    addLocations(GameTooltip, "Starts at", quest.starters)
    addLocations(GameTooltip, "Turns in at", quest.finishers)
    addItems(GameTooltip, "Guaranteed items", rewards.guaranteed)
    if rewards.choices.state ~= "known" or #rewards.choices.value > 0 then
        addItems(GameTooltip, "Choose one", rewards.choices)
    end
    local reputation = rewards.reputation
    if reputation.state ~= "known" then
        GameTooltip:AddLine("Reputation  " .. Widgets.rewardStatus(reputation), 1, 1, 1)
    elseif #reputation.value > 0 then
        GameTooltip:AddLine("Reputation")
        for _, change in ipairs(reputation.value) do
            GameTooltip:AddLine(Widgets.reputationText(change), 1, 1, 1, true)
        end
    end
    if row.partyNames then
        GameTooltip:AddLine("Party members on this quest")
        for _, name in ipairs(row.partyNames) do GameTooltip:AddLine(name, 1, 1, 1) end
    end
    GameTooltip:Show()
end

local function showRewardLine(line, value, color)
    line:SetText(value)
    line:SetTextColor(unpack(color))
    line:Show()
end

local function updateNodeRewards(row, rewards)
    local lines, count = row.rewardLines, 0
    local xp, copper = rewards.xp, rewards.copper
    if xp.state == "known" and xp.value > 0 then
        count = count + 1
        showRewardLine(lines[count], "XP  " .. BreakUpLargeNumbers(xp.value), xpColor)
    end
    if copper.state == "known" and copper.value > 0 then
        count = count + 1
        showRewardLine(lines[count], Widgets.coinText(copper), coinColor)
    end
    local gainCount, firstGain = 0, nil
    for _, change in ipairs(rewards.reputation.value or {}) do
        if change.amount > 0 then
            gainCount = gainCount + 1
            firstGain = firstGain or change.amount
        end
    end
    if gainCount > 0 then
        local value = gainCount == 1 and Widgets.reputationAmountText(firstGain) or (gainCount .. " factions")
        count = count + 1
        showRewardLine(lines[count], "Rep  " .. value, reputationColor)
    end
    for index = count + 1, #lines do lines[index]:Hide() end
end

local function makeTimelineButton(parent)
    local button = CreateFrame("Button", nil, parent, "ForeverQuestChainTimelineCardTemplate")
    button:SetBackdrop(cardEdge)
    button.title:SetWordWrap(true)
    button.title:SetMaxLines(2)
    button.meta:ClearAllPoints()
    button.meta:SetPoint("TOPLEFT", 8, -35)
    button.rewardLines = { button.rewardFirst, button.rewardSecond, button.rewardThird }
    return button
end

function TimelinePage.Initialize(chainPanel, initialWidth, bodyHeight, callbacks)
    chainPanel:SetSize(initialWidth, bodyHeight)
    local scrollChild, chainScroll, chainWidth =
        Widgets.bindPanel(chainPanel, initialWidth, "QUEST TIMELINE")
    local chainTitle, chainContext = chainPanel.ChainTitle, chainPanel.ChainContext
    chainTitle:SetWidth(chainWidth)
    chainContext:SetWidth(chainWidth)

    local browseCrumb, kindCrumb, categoryCrumb = chainPanel.BackCrumb, chainPanel.KindCrumb, chainPanel.CategoryCrumb
    Widgets.bindBreadcrumb(browseCrumb)
    Widgets.bindBreadcrumb(kindCrumb)
    Widgets.bindBreadcrumb(categoryCrumb, true)
    setBreadcrumbText(browseCrumb, "Back")
    local kindSeparator = font(chainPanel, "GameFontHighlightSmall", colors.muted)
    kindSeparator:SetText("?")
    kindSeparator:SetPoint("LEFT", browseCrumb, "RIGHT", 8, 0)
    kindCrumb:SetPoint("LEFT", kindSeparator, "RIGHT", 8, 0)
    local categorySeparator = font(chainPanel, "GameFontHighlightSmall", colors.muted)
    categorySeparator:SetText("?")
    categorySeparator:SetPoint("LEFT", kindCrumb, "RIGHT", 8, 0)
    categoryCrumb:SetPoint("LEFT", categorySeparator, "RIGHT", 8, 0)

    local earlierMenu, panHint = chainPanel.EarlierQuests, chainPanel.PanHint
    local earlierWidth = earlierMenu:GetWidth()
    earlierMenu.Text:SetJustifyH("LEFT")
    earlierMenu:SetDefaultText("Earlier quests")
    local scrollTimeline = chainScroll:GetScript("OnMouseWheel")
    chainScroll:SetScript("OnMouseWheel", function(self, delta)
        local horizontalRange = self:GetHorizontalScrollRange()
        if horizontalRange > 0 and IsShiftKeyDown() then
            local offset = self:GetHorizontalScroll() - 96 * delta
            self:SetHorizontalScroll(math.max(0, math.min(offset, horizontalRange)))
        else
            scrollTimeline(self, delta)
        end
    end)
    local chainBody = chainPanel.Canvas
    chainBody:SetParent(scrollChild)
    chainBody:SetPoint("TOP", scrollChild, "TOP")
    chainBody:SetSize(chainWidth, 32)
    local chainLines = chainBody.Lines
    local chainRows, connectors = {}, {}
    local chainIds, incomplete
    local hoveredRow, hoveredQuest, hoveredRewards
    local chainMessage = label(chainBody, "GameFontHighlightSmall", colors.muted, 2, 4, chainWidth - 4, "")
    local zoom, zoomSlider = 1, chainPanel.Zoom
    local function updateViewport(horizontalOffset, offset)
        local scaledWidth = chainBody:GetWidth() * zoom
        scrollChild:SetWidth(math.max(chainWidth, scaledWidth))
        resetScroll(chainScroll, scrollChild, chainBody:GetHeight() * zoom, offset)
        chainScroll:SetHorizontalScroll(math.max(0, math.min(horizontalOffset, chainScroll:GetHorizontalScrollRange())))
        panHint:SetShown(scaledWidth > chainWidth)
    end

    updateViewport(0, 0)
    zoomSlider:SetMinMaxValues(60, 140)
    zoomSlider:SetValueStep(5)
    zoomSlider:SetValue(100)
    zoomSlider:SetScript("OnValueChanged", function(_, percent)
        local scale = percent / 100
        local x = Timeline.ZoomScrollOffset(chainScroll:GetHorizontalScroll(), chainWidth,
            chainBody:GetWidth(), zoom, scale, true)
        local y = Timeline.ZoomScrollOffset(chainScroll:GetVerticalScroll(), chainScroll:GetHeight(),
            chainBody:GetHeight(), zoom, scale, false)
        zoom = scale
        chainBody:SetScale(zoom)
        chainPanel.ZoomText:SetFormattedText("Zoom %d%%", percent)
        updateViewport(x, y)
    end)

    browseCrumb:SetScript("OnClick", callbacks.back)
    local page = chainPanel

    local function showHover(row)
        hoveredRow, hoveredQuest = row, callbacks.previewQuestDetails(row.questId)
        hoveredRewards = callbacks.previewRewards(row.questId)
        showQuestTooltip(row, hoveredQuest, hoveredRewards)
    end

    local function hideHover(row)
        if row == hoveredRow then hoveredRow, hoveredQuest, hoveredRewards = nil, nil, nil end
        Widgets.hideOwnedTooltip(row)
    end

    local function cardRow(index)
        local row = chainRows[index]
        if not row then
            row = makeTimelineButton(chainBody)
            row:SetScript("OnEnter", function(self) if self.questId then showHover(self) end end)
            row:SetScript("OnLeave", hideHover)
            row:SetScript("OnHide", hideHover)
            chainRows[index] = row
        end
        return row
    end

    function page:UpdateHoverRewards(itemId)
        if not hoveredRow or not GameTooltip:IsOwned(hoveredRow) then return end
        local rewards = callbacks.previewRewards(hoveredRow.questId)
        if itemId then
            for _, field in ipairs({ rewards.guaranteed, rewards.choices }) do
                for _, item in ipairs(field.value or {}) do
                    if item.id == itemId then
                        hoveredRewards = rewards
                        showQuestTooltip(hoveredRow, hoveredQuest, rewards)
                        return
                    end
                end
            end
        elseif rewards ~= hoveredRewards then
            hoveredRewards = rewards
            showQuestTooltip(hoveredRow, hoveredQuest, rewards)
        end
    end

    function page:UpdateRewards()
        if not chainIds then return end
        local count = #chainIds
        local countText = count == 1 and "1 quest" or (count .. " quests")
        chainContext:SetText(countText .. "  /  Coin across shown steps  "
            .. Widgets.coinText(callbacks.coinTotal(chainIds, incomplete)))
        for index, id in ipairs(chainIds) do
            updateNodeRewards(chainRows[index], callbacks.previewRewards(id))
        end
        self:UpdateHoverRewards()
    end

    local function showChainNavigation(context, view, layout, selectedId)
        local kind = context and context.kind
        local category = context and context.category
        kindSeparator:SetShown(kind ~= nil)
        kindCrumb:SetShown(kind ~= nil)
        categorySeparator:SetShown(category ~= nil)
        categoryCrumb:SetShown(category ~= nil)
        if kind then
            for _, option in ipairs(callbacks.browseKinds) do
                if option.key == kind then setBreadcrumbText(kindCrumb, option.name) end
            end
            kindCrumb:SetScript("OnClick", function() callbacks.openLocations(kind) end)
        end
        local earlier = Timeline.EarlierSteps(layout, selectedId)
        if category then
            local trailWidth = browseCrumb:GetWidth() + kindCrumb:GetWidth()
                + kindSeparator:GetUnboundedStringWidth() + categorySeparator:GetUnboundedStringWidth()
            local menuWidth = #earlier > 0 and earlierWidth + 10 or 0
            local remaining = chainWidth + panelInset - 58 - trailWidth - menuWidth
            setBreadcrumbText(categoryCrumb, category.name, remaining)
            categoryCrumb:SetScript("OnClick", function() callbacks.openBrowseCategory(kind, category.key) end)
        end

        earlierMenu:SetShown(#earlier > 0)
        if #earlier > 0 then
            local titles = {}
            for _, quest in ipairs(view.quests) do titles[quest.id] = quest.title end
            earlierMenu:SetupMenu(function(_, menu)
                menu:SetScrollMode(280)
                for _, edge in ipairs(earlier) do
                    local id = edge.fromId
                    local title = titles[id] .. "  /  #" .. id
                    if edge.kind == "breadcrumb" or edge.kind == "substitute" then
                        title = title .. "  /  " .. layout.notes[id]
                    end
                    menu:CreateButton(title, function() callbacks.selectStep(id, id) end)
                end
            end)
        end
    end

    local lastView, lastSelected, lastStatuses, lastContext
    function page:Render(view, selectedId, statusesById, scrollToId, context)
        lastView, lastSelected, lastStatuses, lastContext = view, selectedId, statusesById, context
        local hasParent, optionalSource, structural = {}, {}, {}
        for _, edge in ipairs(view.edges) do
            if edge.kind == "breadcrumb" or edge.kind == "substitute" then
                optionalSource[edge.fromId] = true
            else
                hasParent[edge.toId], structural[edge.fromId] = true, true
            end
        end
        local root = view.quests[1]
        for _, quest in ipairs(view.quests) do
            if not hasParent[quest.id] and (structural[quest.id] or not optionalSource[quest.id]) then
                root = quest
                break
            end
        end
        chainTitle:SetText(root and root.title or "")
        local offset = chainScroll:GetVerticalScroll()
        local horizontalOffset = chainScroll:GetHorizontalScroll()
        hideAll(chainRows)
        hideAll(connectors)
        chainMessage:Hide()
        local partyById = {}
        if callbacks.partyOnQuest then
            for _, quest in ipairs(view.quests) do
                partyById[quest.id] = callbacks.partyOnQuest(quest.id)
            end
        end
        local layout = Timeline.Layout(view, chainWidth, rewardLineHeight + (next(partyById) and partyLineHeight or 0))
        showChainNavigation(context, view, layout, selectedId)
        chainBody:SetWidth(layout.width)

        local notices = {}
        if #view.missingIds > 0 then
            notices[#notices + 1] = "Some quest links are missing."
        end
        if layout.hasUnorderedLinks then
            notices[#notices + 1] = "Some quest links could not be ordered."
        end
        if #view.omittedIds > 0 then
            notices[#notices + 1] = "More steps are linked to this chain."
        end
        local top = 4
        if #notices > 0 then
            chainMessage:SetText(table.concat(notices, "\n"))
            chainMessage:Show()
            top = top + chainMessage:GetStringHeight() + 12
        end

        chainIds, incomplete = {}, #view.missingIds > 0 or #view.omittedIds > 0
        for index, quest in ipairs(view.quests) do
            local id = quest.id
            chainIds[index] = id
            local row = cardRow(index)
            row.questId = id
            local card = layout.cards[id]
            local status = statuses[statusesById[id].status]
            local allCount, anyCount = #(quest.allOf or {}), #(quest.anyOf or {})
            local note = layout.notes[id] or ("#" .. id)
            if allCount > 0 and anyCount > 0 then
                note = "Requirements unclear"
            elseif allCount > 1 then
                note = "All required"
            elseif anyCount > 1 then
                note = "Any one required"
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", card.x, -(top + card.y))
            row:SetSize(card.width, card.height)
            row.title:SetWidth(card.width - 16)
            row.meta:SetWidth(card.width - 16)
            row.note:SetWidth(card.width - 16)
            row.title:SetText(quest.title)
            row.meta:SetText(status[1])
            row.meta:SetTextColor(status[2], status[3], status[4])
            row.note:SetText(note)
            row.note:Show()
            setPartyStatus(row, partyById[id])
            row.statusMark:SetColorTexture(status[2], status[3], status[4])
            row.statusMark:Show()
            row.background:SetColorTexture(unpack(id == selectedId and colors.selected or colors.card))
            row:SetBackdropBorderColor(unpack(id == selectedId and colors.connector or colors.edge))
            row:SetScript("OnClick", function() callbacks.selectStep(id) end)
            row:Show()
            if id == scrollToId then
                offset = (top + card.y) * zoom - chainScroll:GetHeight() / 3
                horizontalOffset = card.center * zoom - chainWidth / 2
            end
        end

        for index, segment in ipairs(layout.segments) do
            local texture = connectors[index] or chainLines:CreateTexture(nil, "ARTWORK")
            connectors[index] = texture
            texture:SetColorTexture(unpack(segment.optional and colors.optional or colors.connector))
            texture:ClearAllPoints()
            texture:SetPoint("TOPLEFT", segment.x1 - 0.75, -(top + segment.y1 - 0.75))
            texture:SetSize(segment.x2 - segment.x1 + 1.5, segment.y2 - segment.y1 + 1.5)
            texture:Show()
        end

        local y = top + layout.height + 8
        for index = 1, math.min(#view.omittedIds, 12) do
            local id = view.omittedIds[index]
            local rowIndex = #view.quests + index
            local row = cardRow(rowIndex)
            row.questId = nil
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 26, -y)
            row:SetSize(chainWidth - 26, 32)
            row.title:SetWidth(chainWidth - 42)
            row.title:SetText("Open linked quest #" .. id)
            row.meta:SetText("")
            row.note:Hide()
            hideAll(row.rewardLines)
            setPartyStatus(row, nil)
            row.statusMark:Hide()
            row.background:SetColorTexture(unpack(colors.card))
            row:SetBackdropBorderColor(unpack(colors.edge))
            row:SetScript("OnClick", function() callbacks.openLinkedQuest(id) end)
            row:Show()
            y = y + 36
        end
        chainBody:SetHeight(y)
        updateViewport(horizontalOffset, offset)
        self:UpdateRewards()
    end

    function page:Resize(width, height)
        local offset = chainScroll:GetVerticalScroll()
        chainPanel:SetSize(width, height)
        local newWidth = width - panelInset
        if chainWidth == newWidth then
            updateScroll(chainScroll, offset)
            return
        end
        chainWidth = newWidth
        chainTitle:SetWidth(chainWidth)
        chainContext:SetWidth(chainWidth)
        chainMessage:SetWidth(chainWidth - 4)
        if lastView then
            updateScroll(chainScroll, offset)
            self:Render(lastView, lastSelected, lastStatuses, nil, lastContext)
        else
            chainBody:SetWidth(chainWidth)
            updateViewport(chainScroll:GetHorizontalScroll(), offset)
        end
    end
end
