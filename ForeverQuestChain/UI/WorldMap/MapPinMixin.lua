ForeverQuestChainMapPinMixin = CreateFromMixins(MapCanvasPinMixin)

function ForeverQuestChainMapPinMixin:OnLoad()
    self:SetScalingLimits(1, 1, 1.2)
    self.Marker:SetScript("OnEnter", function(marker)
        GameTooltip:SetOwner(marker, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.title)
        if self.questLabel then GameTooltip:AddLine(self.questLabel, 1, 1, 1, true) end
        if self.remove then GameTooltip:AddLine("Right-click for options", 0.8, 0.8, 0.8) end
        GameTooltip:Show()
    end)
    local function hideTooltip(marker)
        if GameTooltip:IsOwned(marker) then GameTooltip:Hide() end
    end
    self.Marker:SetScript("OnLeave", hideTooltip)
    self.Marker:SetScript("OnHide", hideTooltip)
    self.Marker:RegisterForClicks("RightButtonUp")
    self.Marker:SetScript("OnClick", function(marker)
        local remove = self.remove
        if not remove then return end
        hideTooltip(marker)
        MenuUtil.CreateContextMenu(marker, function(_, menu)
            menu:CreateButton("Remove marker", remove)
        end)
    end)
end

function ForeverQuestChainMapPinMixin:OnAcquired(x, y, title, questLabel, remove)
    self.title = title
    self.questLabel = questLabel
    self.remove = remove
    self.Marker:SetMouseClickEnabled(remove ~= nil)
    if remove and not InCombatLockdown() then
        self.Marker:SetPassThroughButtons("LeftButton", "MiddleButton", "Button4", "Button5")
    end
    self:SetPosition(x, y)
    self:UseFrameLevelType("PIN_FRAME_LEVEL_WAYPOINT_LOCATION")
    self.Marker:ClearAllPoints()
    self.Guide:ClearAllPoints()
    if not questLabel then
        self.Marker:SetPoint("CENTER")
        self.Guide:Hide()
        return
    end

    -- Put the hover target beside the location so the quest icon can receive the mouse.
    local markerPoint, pinPoint, gap = "BOTTOM", "TOP", 5
    if y < 0.08 then markerPoint, pinPoint, gap = "TOP", "BOTTOM", -5 end
    self.Marker:SetPoint(markerPoint, self, pinPoint, 0, gap)
    self.Guide:SetPoint(pinPoint, self.Marker, markerPoint)
    self.Guide:Show()
end
