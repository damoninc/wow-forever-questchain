local ns = {}
for _, path in ipairs({
    "Quests/QuestRequirements", "Quests/QuestIndex", "Progress/QuestProgress",
    "Locations/LocationQuestCatalog",
}) do
    assert(loadfile("ForeverQuestChain/" .. path .. ".lua"))("ForeverQuestChain", ns)
end

local function quest(id, title, successors, starter)
    return { id = id, title = title, successors = successors, starters = starter and { starter } or {} }
end

local shared = { name = "Valen", mapId = 25, x = 42, y = 68 }
local records = {
    quest(1, "Required lead-in", { 2 }, shared),
    quest(2, "Dungeon quest", { 3 }, shared),
    quest(3, "Unrelated follow-up", {}, shared),
    quest(4, "Accepted", {}, shared),
    quest(5, "Ready", {}, shared),
    quest(6, "Completed", {}, shared),
    quest(7, "Unknown pickup", {}),
    quest(8, "Across the continent", {}, { name = "Rae", mapId = 50, x = 10, y = 90 }),
    quest(9, "Other class", {}, shared),
    quest(10, "Optional breadcrumb", {}, shared),
}
records[10].breadcrumbTarget = 2
local function get(_, id) return records[id] end
local repository = { ListIds = function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 } end,
    GetSummary = get, GetDetails = get }
local index = ns.QuestIndex.New(repository, { GetIdentity = function() return {} end })
local dungeon = { key = 12, name = "The Dungeon" }
local catalog = ns.LocationQuestCatalog.Build(index, {
    GetPickupZones = function() return {} end,
    GetDungeon = function(_, id) if id == 2 or (id >= 4 and id <= 9) then return dungeon end end,
    GetClassCategories = function(_, id) return id == 9 and { { key = "MAGE", name = "Mage" } } or {} end,
}, {}, nil, "WARRIOR")

local status = { [4] = "active", [5] = "ready", [6] = "completed" }
local function getStatus(id) return status[id] end
assert(catalog.DungeonPickups, "The dungeon catalog exposes pickup locations for unaccepted quests")
local pins, missing = catalog:DungeonPickups(dungeon.key, repository, getStatus)
assert(missing == 1 and #pins == 2)
local byMap = {}
for _, pin in ipairs(pins) do byMap[pin.mapId] = pin end
assert(byMap[25] and byMap[25].x == 42 and byMap[25].y == 68)
assert(byMap[25].name == "Valen\nRequired lead-in\nDungeon quest",
    "Group the lead-in and dungeon quest at the shared giver without unrelated or already obtained quests")
assert(byMap[50] and byMap[50].name == "Rae\nAcross the continent")

status[2], status[7], status[8] = "active", "completed", "completed"
pins, missing = catalog:DungeonPickups(dungeon.key, repository, getStatus)
assert(#pins == 0 and missing == 0, "An accepted dungeon quest no longer needs its lead-in")
