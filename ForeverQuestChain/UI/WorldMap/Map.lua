local _, ns = ...

local Map = {}
ns.Map = Map

local pinTemplate = "ForeverQuestChainMapPinTemplate"
local provider
local dungeonWaypoints, activeDungeon = {}, nil

local function createProvider(map)
    local data = CreateFromMixins(MapCanvasDataProviderMixin)

    function data:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate(pinTemplate)
    end

    function data:OnHide()
        self.locations = nil
        self:RemoveAllData()
    end

    function data:RefreshAllData()
        self:RemoveAllData()
        local worldMap = self:GetMap()
        if not self.locations or not worldMap:IsShown() then return end
        local mapId = worldMap:GetMapID()
        for _, location in ipairs(self.locations) do
            if mapId == location.mapId then
                local title = self.source and (location.name .. "\n" .. self.source) or location.name
                worldMap:AcquirePin(pinTemplate, location.x / 100, location.y / 100, title)
            end
        end
    end

    map:AddDataProvider(data)
    return data
end

local function openMap(mapId)
    local open = C_Map and C_Map.OpenWorldMap or OpenWorldMap
    open(mapId)
    return WorldMapFrame:IsShown() and WorldMapFrame:GetMapID() == mapId
end

local function addTomTom(location, source, track)
    if not (TomTom and type(TomTom.AddWaypoint) == "function") then return nil end
    local ok, waypoint = pcall(TomTom.AddWaypoint, TomTom, location.mapId, location.x / 100, location.y / 100, {
        title = location.name, from = source, persistent = false, silent = true, crazy = track,
        worldmap_icon = [[Interface\AddOns\ForeverQuestChain\UI\WorldMap\TomTomPin.tga]],
    })
    if ok then return waypoint end
end

local function showTemporaryPins(locations, source)
    if #locations == 0 then
        if provider then provider:OnHide() end
        return
    end
    provider = provider or createProvider(WorldMapFrame)
    provider.locations = locations
    provider.source = source
    provider:RefreshAllData()
end

function Map.Show(location)
    if InCombatLockdown() or not openMap(location.mapId) then return false end
    local waypoint = addTomTom(location, "QuestChain")
    showTemporaryPins(waypoint and {} or { location })
    return true
end

local function replaceDungeonWaypoints(nextWaypoints)
    if TomTom and type(TomTom.RemoveWaypoint) == "function" then
        for waypoint in pairs(dungeonWaypoints) do
            if not nextWaypoints[waypoint] then
                pcall(TomTom.RemoveWaypoint, TomTom, waypoint)
            end
        end
    end
    dungeonWaypoints = nextWaypoints
end

---@return integer count Pins added, including temporary pins if the map opens.
---@return boolean opened
function Map.ShowDungeonPickups(dungeonName, locations)
    if InCombatLockdown() then return 0, false end
    -- TomTom reuses pins by title and coordinates, so release the previous dungeon's labels first.
    if dungeonName ~= activeDungeon then replaceDungeonWaypoints({}) end
    activeDungeon = dungeonName
    local source = "QuestChain - " .. dungeonName
    local nextWaypoints, temporary, count = {}, {}, 0
    for _, location in ipairs(locations) do
        local waypoint = addTomTom(location, source, false)
        if waypoint then
            count = count + 1
            if waypoint.from == source then nextWaypoints[waypoint] = true end
        else
            temporary[#temporary + 1] = location
        end
    end

    replaceDungeonWaypoints(nextWaypoints)

    local attempted = {}
    for _, location in ipairs(locations) do
        local mapId = location.mapId
        if not attempted[mapId] and openMap(mapId) then
            showTemporaryPins(temporary, source)
            return count + #temporary, true
        end
        attempted[mapId] = true
    end
    showTemporaryPins({})
    return count, false
end
