local ns = {}
assert(loadfile("ForeverQuestChain/Adapters/Forever/ForeverMapMetadata.lua"))("ForeverQuestChain", ns)
assert(loadfile("ForeverQuestChain/UI/WorldMap/Map.lua"))("ForeverQuestChain", ns)
ns.Map.Initialize(ns.ForeverMapMetadata.New())

function InCombatLockdown() return false end

local mapId
function OpenWorldMap(id) mapId = id end

local parents = { [12] = 10, [13] = 10, [10] = 1, [1] = 100 }
local rectangles = {
    [12] = { 0.125, 0.375, 0.25, 0.75 },
    [10] = { 0.5, 1, 0, 0.5 },
}
C_Map = {
    GetMapInfo = function(id)
        return parents[id] and { parentMapID = parents[id] }
    end,
    GetMapRectOnMap = function(id, parent)
        assert(parents[id] == parent)
        if rectangles[id] then return unpack(rectangles[id]) end
    end,
}

WorldMapFrame = {
    IsShown = function() return mapId ~= nil end,
    GetMapID = function() return mapId end,
}

local provider, temporary
MapCanvasDataProviderMixin = {}
function CreateFromMixins() return {} end
function WorldMapFrame:AddDataProvider(data)
    provider = data
    function data:GetMap() return WorldMapFrame end
end
function WorldMapFrame:RemoveAllPinsByTemplate() temporary = {} end
function WorldMapFrame:AcquirePin(_, x, y, name, questLabel, remove)
    temporary[#temporary + 1] = { x = x, y = y, name = name, questLabel = questLabel, remove = remove }
end

local waypoint, added, removed, waypoints = nil, {}, {}, {}
local onWaypointRemoved
TomTom = {
    RegisterCallback = function(_, event, callback)
        assert(event == "WaypointRemoved")
        onWaypointRemoved = callback
    end,
    AddWaypoint = function(_, map, x, y, options)
        local key = ("%d:%s:%s:%s"):format(map, x, y, options.title)
        if waypoints[key] then return waypoints[key] end
        waypoint = { map = map, x = x, y = y, options = options, from = options.from, world = options.world, key = key }
        waypoints[key] = waypoint
        added[#added + 1] = waypoint
        return waypoint
    end,
    RemoveWaypoint = function(_, pin)
        removed[#removed + 1] = pin
        waypoints[pin.key] = nil
        if onWaypointRemoved then onWaypointRemoved("WaypointRemoved", pin) end
    end,
}

local location = { mapId = 12, x = 25, y = 75, name = "Quest giver" }
local quest = { id = 123, title = "The Next Step" }
assert(ns.Map.Show(location, quest))
assert(waypoint.map == 12 and waypoint.x == 0.25 and waypoint.y == 0.75)
local options = waypoint.options
assert(options.title == "Quest giver" and options.from == "QuestChain")
assert(options.world == false, "TomTom must leave the quest coordinates clear on the world map")
assert(options.persistent == false and options.silent == true)
assert(options.minimap_icon == nil and options.crazy == nil, "TomTom retains its minimap and arrow defaults")
assert(#temporary == 1 and temporary[1].x == 0.25 and temporary[1].y == 0.75)
assert(temporary[1].name == "Quest giver" and temporary[1].questLabel == "The Next Step (#123)")
OpenWorldMap(nil)
provider:OnHide()
assert(#temporary == 0)
OpenWorldMap(location.mapId)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].questLabel == "The Next Step (#123)",
    "Reopening the world map restores the selected quest marker")
OpenWorldMap(10)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].x == 0.1875 and temporary[1].y == 0.625,
    "The quest marker uses the zone's position on the continent map")
OpenWorldMap(1)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].x == 0.59375 and temporary[1].y == 0.3125,
    "The world map position includes the continent's position")
OpenWorldMap(100)
provider:RefreshAllData()
assert(#temporary == 0, "A parent with no mapped rectangle has no marker position")
OpenWorldMap(13)
provider:RefreshAllData()
assert(#temporary == 0, "A sibling zone does not contain the selected location")
OpenWorldMap(location.mapId)
provider:RefreshAllData()
local removeOriginal = temporary[1].remove
assert(ns.Map.Show(location, { id = 456, title = quest.title }))
assert(#added == 1 and temporary[1].questLabel == "The Next Step (#456)",
    "Selecting another quest at the same NPC updates the marker without duplicating TomTom waypoints")
removeOriginal()
assert(#temporary == 1 and #removed == 0, "A stale menu cannot remove a replacement marker")

local first, second = { mapId = 21, x = 30, y = 40, name = "Quest one" },
    { mapId = 22, x = 50, y = 60, name = "Quest two" }
assert(ns.Map.ShowDungeonPickups, "The map supports a batch of dungeon starts")
local count, opened = ns.Map.ShowDungeonPickups("The Dungeon", { first, second })
assert(count == 2 and opened and mapId == 21 and #added == 3)
assert(added[2].map == 21 and added[3].map == 22)
for _, pin in ipairs({ added[2], added[3] }) do
    assert(pin.options.from == "QuestChain - The Dungeon")
    assert(pin.options.crazy == false and pin.options.world == nil and pin.options.worldmap_icon == options.worldmap_icon)
end

ns.Map.ShowDungeonPickups("The Dungeon", { second })
assert(removed[1] == added[2] and #removed == 1 and #added == 3,
    "Refreshing a batch removes the stale dungeon waypoint and reuses the remaining one")

ns.Map.ShowDungeonPickups("Another Dungeon", { second })
assert(removed[2] == added[3] and added[4] and added[4].from == "QuestChain - Another Dungeon",
    "A shared quest start gets the new dungeon label when switching batches")

OpenWorldMap(location.mapId)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].questLabel == "The Next Step (#456)",
    "Browsing the dungeon batch leaves the selected quest marker available on its map")
local other = { mapId = 12, x = 40, y = 75, name = "Another quest giver" }
assert(ns.Map.Show(other, quest))
assert(#temporary == 1 and temporary[1].x == 0.40 and removed[3] == added[1],
    "A new location replaces the previous marker and its TomTom waypoint")
OpenWorldMap(1)
provider:RefreshAllData()
temporary[1].remove()
assert(#temporary == 0 and removed[4] == added[5] and waypoints[added[4].key] == added[4],
    "Removing the marker from the world map clears its TomTom waypoint and leaves dungeon waypoints alone")

local userWaypoint = TomTom:AddWaypoint(location.mapId, 0.25, 0.75, { title = location.name, from = "TomTom" })
assert(ns.Map.Show(location, quest))
temporary[1].remove()
assert(waypoints[userWaypoint.key] == userWaypoint, "A reused TomTom waypoint can belong to the player")
assert(ns.Map.Show(other, quest))
TomTom:RemoveWaypoint(waypoint)
local manualReplacement = TomTom:AddWaypoint(other.mapId, 0.40, 0.75, { title = other.name, from = "TomTom" })
temporary[1].remove()
assert(waypoints[manualReplacement.key] == manualReplacement,
    "Clearing the QuestChain marker leaves a player waypoint created after TomTom removed its waypoint")

TomTom = nil
assert(ns.Map.Show(location, quest))
assert(#temporary == 1 and temporary[1].questLabel == "The Next Step (#123)")
provider:OnHide()
provider:RefreshAllData()
assert(#temporary == 1, "The quest marker persists without TomTom")
temporary[1].remove()
provider:RefreshAllData()
assert(#temporary == 0, "Removing the marker without TomTom clears the stored selection")

count, opened = ns.Map.ShowDungeonPickups("The Dungeon", { first, second })
assert(count == 2 and opened and #temporary == 1 and temporary[1].x == 0.30)
assert(temporary[1].name == "Quest one\nQuestChain - The Dungeon" and temporary[1].questLabel == nil)
OpenWorldMap(22)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].x == 0.50)
provider:OnHide()
provider:RefreshAllData()
assert(#temporary == 0, "Temporary dungeon pins disappear when the world map closes")

assert(loadfile("ForeverQuestChain/UI/WorldMap/MapPinMixin.lua"))()
local marker, scripts = {}, {}
function marker:RegisterForClicks(button) assert(button == "RightButtonUp") end
function marker:SetScript(event, handler) scripts[event] = handler end
local pin = { Marker = marker, SetScalingLimits = function() end }
ForeverQuestChainMapPinMixin.OnLoad(pin)
GameTooltip = { IsOwned = function() return false end }
local selectMenuOption
MenuUtil = {
    CreateContextMenu = function(owner, generate)
        assert(owner == marker)
        generate(owner, {
            CreateButton = function(_, name, action)
                assert(name == "Remove marker")
                selectMenuOption = action
            end,
        })
    end,
}
scripts.OnClick(marker)
assert(selectMenuOption == nil, "Dungeon pins do not offer to remove the selected quest marker")
assert(ns.Map.Show(location, quest))
pin.remove = temporary[1].remove
scripts.OnClick(marker)
selectMenuOption()
assert(#temporary == 0, "The menu option removes the marker")
