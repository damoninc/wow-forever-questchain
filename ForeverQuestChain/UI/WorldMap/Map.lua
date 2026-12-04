local _, ns = ...

local Map = {}
ns.Map = Map

local pinTemplate = "ForeverQuestChainMapPinTemplate"
local provider, mapMetadata
local questWaypointSource = "QuestChain"
local watchingTomTom
local dungeonWaypoints, activeDungeon = {}, nil

---@param metadata MapMetadata
function Map.Initialize(metadata)
    mapMetadata = metadata
end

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
        if not worldMap:IsShown() then return end
        local mapId = worldMap:GetMapID()
        if self.locations then
            for _, location in ipairs(self.locations) do
                if mapId == location.mapId then
                    worldMap:AcquirePin(pinTemplate, location.x / 100, location.y / 100,
                        location.name .. "\n" .. self.source)
                end
            end
        end
        local selected = self.selected
        if selected then
            local location = selected.location
            local x, y = mapMetadata:ProjectToAncestor(location.x / 100, location.y / 100, location.mapId, mapId)
            if x then
                worldMap:AcquirePin(pinTemplate, x, y, location.name, selected.questLabel, selected.remove)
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

local function addTomTom(location, source, track, world)
    if not (TomTom and type(TomTom.AddWaypoint) == "function") then return nil end
    local ok, waypoint = pcall(TomTom.AddWaypoint, TomTom, location.mapId, location.x / 100, location.y / 100, {
        title = location.name, from = source, persistent = false, silent = true, crazy = track, world = world,
        worldmap_icon = [[Interface\AddOns\ForeverQuestChain\UI\WorldMap\TomTomPin.tga]],
    })
    if ok then return waypoint end
end

local function removeTomTom(waypoint)
    if waypoint and TomTom and type(TomTom.RemoveWaypoint) == "function" then
        pcall(TomTom.RemoveWaypoint, TomTom, waypoint)
    end
end

local function watchTomTomRemovals()
    if watchingTomTom or type(TomTom.RegisterCallback) ~= "function" then return end
    TomTom.RegisterCallback(Map, "WaypointRemoved", function(_, waypoint)
        local selected = provider.selected
        if selected and selected.waypoint == waypoint then selected.waypoint = nil end
    end)
    watchingTomTom = true
end

local function showTemporaryPins(locations, source)
    if not provider and #locations == 0 then return end
    provider = provider or createProvider(WorldMapFrame)
    provider.locations = #locations > 0 and locations or nil
    provider.source = source
    provider:RefreshAllData()
end

function Map.Show(location, quest)
    if InCombatLockdown() or not openMap(location.mapId) then return false end
    provider = provider or createProvider(WorldMapFrame)
    local previous = provider.selected
    local selected = { location = location, questLabel = ("%s (#%d)"):format(quest.title, quest.id) }
    selected.remove = function()
        if provider.selected ~= selected then return end
        provider.selected = nil
        removeTomTom(selected.waypoint)
        provider:RefreshAllData()
    end

    -- Keep TomTom navigation at the exact location and give the world map its own offset marker.
    local waypoint = addTomTom(location, questWaypointSource, nil, false)
    if waypoint and waypoint.from == questWaypointSource and waypoint.world == false then
        selected.waypoint = waypoint
        watchTomTomRemovals()
    end
    provider.locations = nil
    provider.selected = selected
    if previous and previous.waypoint ~= selected.waypoint then removeTomTom(previous.waypoint) end
    provider:RefreshAllData()
    return true
end

local function replaceDungeonWaypoints(nextWaypoints)
    for waypoint in pairs(dungeonWaypoints) do
        if not nextWaypoints[waypoint] then
            removeTomTom(waypoint)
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
