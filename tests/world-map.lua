local ns = {}
assert(loadfile("ForeverQuestChain/UI/WorldMap/Map.lua"))("ForeverQuestChain", ns)

function InCombatLockdown() return false end

local mapId
function OpenWorldMap(id) mapId = id end

WorldMapFrame = {
    IsShown = function() return mapId ~= nil end,
    GetMapID = function() return mapId end,
}

local waypoint, added, removed, waypoints = nil, {}, {}, {}
TomTom = {
    AddWaypoint = function(_, map, x, y, options)
        local key = ("%d:%s:%s:%s"):format(map, x, y, options.title)
        if waypoints[key] then return waypoints[key] end
        waypoint = { map = map, x = x, y = y, options = options, from = options.from, key = key }
        waypoints[key] = waypoint
        added[#added + 1] = waypoint
        return waypoint
    end,
    RemoveWaypoint = function(_, pin)
        removed[#removed + 1] = pin
        waypoints[pin.key] = nil
    end,
}

assert(ns.Map.Show({ mapId = 12, x = 25, y = 75, name = "Quest giver" }))
assert(waypoint.map == 12 and waypoint.x == 0.25 and waypoint.y == 0.75)
local options = waypoint.options
assert(options.worldmap_icon == "Interface\\AddOns\\ForeverQuestChain\\UI\\WorldMap\\TomTomPin.tga",
    "QuestChain's TomTom waypoint uses its own world map pin texture")
assert(options.title == "Quest giver" and options.from == "QuestChain")
assert(options.persistent == false and options.silent == true)
assert(options.minimap_icon == nil and options.crazy == nil, "TomTom retains its minimap and arrow defaults")

local first, second = { mapId = 21, x = 30, y = 40, name = "Quest one" },
    { mapId = 22, x = 50, y = 60, name = "Quest two" }
assert(ns.Map.ShowDungeonPickups, "The map supports a batch of dungeon starts")
local count, opened = ns.Map.ShowDungeonPickups("The Dungeon", { first, second })
assert(count == 2 and opened and mapId == 21 and #added == 3)
assert(added[2].map == 21 and added[3].map == 22)
for _, pin in ipairs({ added[2], added[3] }) do
    assert(pin.options.from == "QuestChain - The Dungeon")
    assert(pin.options.crazy == false and pin.options.worldmap_icon == options.worldmap_icon)
end

ns.Map.ShowDungeonPickups("The Dungeon", { second })
assert(removed[1] == added[2] and #removed == 1 and #added == 3,
    "Refreshing a batch removes the stale dungeon waypoint and reuses the remaining one")

ns.Map.ShowDungeonPickups("Another Dungeon", { second })
assert(removed[2] == added[3] and added[4] and added[4].from == "QuestChain - Another Dungeon",
    "A shared quest start gets the new dungeon label when switching batches")

TomTom = nil
local provider, temporary
MapCanvasDataProviderMixin = {}
function CreateFromMixins() return {} end
function WorldMapFrame:AddDataProvider(data)
    provider = data
    function data:GetMap() return WorldMapFrame end
end
function WorldMapFrame:RemoveAllPinsByTemplate() temporary = {} end
function WorldMapFrame:AcquirePin(_, x, y, name)
    temporary[#temporary + 1] = { x = x, y = y, name = name }
end

count, opened = ns.Map.ShowDungeonPickups("The Dungeon", { first, second })
assert(count == 2 and opened and #temporary == 1 and temporary[1].x == 0.30)
assert(temporary[1].name == "Quest one\nQuestChain - The Dungeon")
OpenWorldMap(22)
provider:RefreshAllData()
assert(#temporary == 1 and temporary[1].x == 0.50)
provider:OnHide()
provider:RefreshAllData()
assert(#temporary == 0, "Temporary dungeon pins disappear when the world map closes")
