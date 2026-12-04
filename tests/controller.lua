local ns = {}
local handlers, registered, requests = {}, {}, {}
local onEvent, callbacks, details, statuses, results, browseEntries
local currentRoute, previewUpdates = { page = "search" }, 0
local runTimers, showOutliers
local timers, catalogReads, starterReads = {}, 0, 0
local completed = {}
local rewardDataReady = false
local function noop() end
local quests = {
    [11] = { name = "First step", nextQuestInChain = 12, zoneOrSort = 1584, requiredLevel = 31 },
    [12] = { name = "Next step", preQuestSingle = { 11 } },
    [13] = { name = "Mage branch", parentQuest = 11, requiredClasses = 128 },
    [14] = { name = "Spire step", preQuestSingle = { 12 }, zoneOrSort = 1583 },
}

SlashCmdList = {}
C_Timer = { After = function(_, callback)
    if runTimers then callback() else timers[#timers + 1] = callback end
end }
C_QuestLog = {
    IsOnQuest = noop,
    ReadyForTurnIn = noop,
    IsQuestFlaggedCompleted = function(id) return completed[id] end,
    RequestLoadQuestByID = function(id) requests[#requests + 1] = id end,
}
C_Reputation = { GetFactionDataByID = function(id) return id == 72 and { name = "Stormwind" } end }
Menu = { ModifyMenu = function(name, handler) handlers[name] = handler end }
function CreateFrame()
    return {
        RegisterEvent = function(_, name) registered[name] = true end,
        SetScript = function(_, script, handler)
            assert(script == "OnEvent")
            onEvent = handler
        end,
    }
end
function UnitLevel() return 30 end
function UnitClass() return "Warrior", "WARRIOR" end
function IsLoggedIn() return false end
function HaveQuestRewardData() return rewardDataReady end
function GetQuestLogRewardXP(id) return id * 10 end
function GetQuestLogRewardMoney(id) return 10000 + 100 * id end
function GetNumQuestLogChoices() return 0 end
function GetNumQuestLogRewards() return 1 end
function GetQuestLogRewardInfo(_, questId) return "Reward", 1, 1, nil, nil, 100 + questId end

LibQuestieDB = {
    RequireContract = function(version) return version == 1 end,
    Quest = {
        reputationReward = function(id) return id == 11 and { { 72, 250 } } or { { 47, 100 } } end,
        GetAllIds = function()
            catalogReads = catalogReads + 1
            return { 11, 12, 13, 14 }
        end,
        Exists = function(id) return quests[id] ~= nil end,
        GetAll = function(id, keys)
            local fields = {}
            for index, key in ipairs(keys) do
                if key == "startedBy" then starterReads = starterReads + 1 end
                fields[index] = quests[id][key]
            end
            return fields
        end,
    },
}
ns.Window = { New = function(actions)
    callbacks = actions
    return {
        ShowJournal = noop,
        OpenQuestPage = function() currentRoute = { page = "chain" } end,
        IsActiveChainsOpen = noop,
        Route = function() return currentRoute end,
        RefreshNavigation = noop,
        questList = {
            ShowResults = function(_, questsFound) results = questsFound end,
            Offset = function() return 0 end,
            SetBrowseMode = noop,
            SetBrowseCategories = noop,
            SetCompletedFilter = noop,
            SetShowOutliers = function(_, shown) showOutliers = shown == true end,
            ShowBrowse = function(_, entries) browseEntries = entries end,
            UpdateRewards = noop,
        },
        timeline = {
            Render = function(_, _, _, progress) statuses = progress end,
            UpdateRewards = function() previewUpdates = previewUpdates + 1 end,
            UpdateHoverRewards = noop,
        },
        questDetails = { Render = function(_, quest, rewards, requirements)
            details = { id = quest.id, xp = rewards.xp, reputation = rewards.reputation, requirements = requirements }
        end },
    }
end }

-- Load the real composition order with a fake window and no game frames.
for entry in io.lines("ForeverQuestChain/ForeverQuestChain.toc") do
    local file = entry:match("^%s*(.-)%s*$"):gsub("\\", "/")
    if file:match("%.lua$") and (not file:match("^UI/")
        or file == "UI/Journal/JournalController.lua" or file == "UI/QuestLog/QuestLog.lua" or file == "UI/WorldMap/Map.lua"
        or file == "UI/Journal/Chain/QuestRequirementsText.lua") then
        assert(loadfile("ForeverQuestChain/" .. file))("ForeverQuestChain", ns)
    end
end

local function emit(event, ...)
    assert(registered[event], "Missing event: " .. event)
    onEvent(nil, event, ...)
end

assert(SLASH_FOREVERQUESTCHAIN1 == "/questchain" and callbacks == nil)
assert(SLASH_FOREVERQUESTCHAIN2 == "/qc", "Register /qc as a QuestChain alias")
assert(catalogReads == 0 and #timers == 0, "Wait for the player identity before scheduling the catalog")
emit("PLAYER_LOGIN")
emit("PLAYER_LOGIN")
assert(#timers == 1 and catalogReads == 0, "Login queues one background build")
table.remove(timers, 1)()
assert(catalogReads == 1 and starterReads == 4 and callbacks == nil,
    "Build the quest and location indexes before creating the journal window")
handlers.MENU_QUEST_MAP_LOG_TITLE({ questID = 11 }, {
    CreateButton = function(_, _, click) click() end,
})
assert(details.id == 11 and details.xp.state == "loading" and requests[1] == 11)
assert(details.reputation.value[1].name == "Stormwind" and details.reputation.value[1].amount == 250,
    "Recorded reputation is available while live rewards load")
assert(callbacks.previewRewards(12).xp.state == "loading")
assert(callbacks.coinTotal({ 11, 12 }).state == "loading")

callbacks.selectStep(12)
assert(details.id == 12 and details.xp.state == "loading" and requests[2] == 12)
assert(details.requirements == "Complete one prerequisite\nAny one required  /  First step")
emit("QUEST_DATA_LOAD_RESULT", 11, true)
assert(details.id == 12 and details.xp.state == "loading")
emit("QUEST_DATA_LOAD_RESULT", 12, true)
assert(details.id == 12 and details.xp.value == 120)
assert(details.reputation.value[1].factionId == 47 and details.reputation.value[1].amount == 100,
    "Reputation stays with the quest ID when live rewards arrive out of order")
assert(callbacks.previewRewards(11).copper.value == 11100, "The earlier reply still fills its own node")
assert(callbacks.coinTotal({ 11, 12 }).value == 22300, "Timeline coin includes both quests")
table.remove(timers)()
assert(previewUpdates == 1, "Both replies refresh the previews in one update")
local currentDetails = details
emit("GET_ITEM_INFO_RECEIVED", 111, true)
assert(details == currentDetails, "A late item reply for quest 11 must leave the selected details alone")
emit("GET_ITEM_INFO_RECEIVED", 112, true)
assert(details ~= currentDetails and details.id == 12, "The selected reward item can refresh quest 12")

completed[12] = true
emit("QUEST_TURNED_IN", 12)
assert(statuses[12].status == "completed" and requests[3] == 12)

callbacks.search("11")
assert(#results == 1 and results[1].id == 11)
assert(details.id == 11 and details.xp.value == 110)
assert(statuses[13], "A timeline opened from Search can show other-class context")

runTimers = true
local zoneRoute = { page = "quests", kind = "zones", key = 0 }
local dungeonRoute = { page = "quests", kind = "dungeons", key = 1584 }
currentRoute = zoneRoute
callbacks.openJournalRoute(zoneRoute)
assert(not showOutliers, "Outliers are hidden when first opening zone quests")
callbacks.setShowOutliers(true)
currentRoute = dungeonRoute
callbacks.openJournalRoute(dungeonRoute)
assert(not showOutliers, "The zone toggle should not change the dungeon toggle")
assert(#browseEntries == 1, "The dungeon has one applicable chain")
emit("QUEST_DATA_LOAD_RESULT", 12, true)
local dungeonCoin = browseEntries[1].coin()
assert(dungeonCoin.state == "known" and dungeonCoin.value == 11100 and not dungeonCoin.partial,
    "The source dungeon row totals the local section")
browseEntries[1].action()
assert(statuses[11] and statuses[12] and not statuses[13],
    "Opening a chain from the dungeon applies the player's class to its timeline")
currentRoute = { page = "quests", kind = "dungeons", key = 1583 }
callbacks.openJournalRoute(currentRoute)
assert(#browseEntries == 1 and browseEntries[1].title == "Next step")
assert(browseEntries[1].requirements[1].links[1].text == "Requires First step")
browseEntries[1].requirements[1].links[1].action()
assert(details.id == 11 and statuses[12] and statuses[14],
    "The prerequisite link opens the full timeline at the source quest")
currentRoute = zoneRoute
callbacks.openJournalRoute(zoneRoute)
assert(showOutliers, "Return to the zone with its outlier preference intact")
assert(catalogReads == 1, "Browsing reuses the startup index")

callbacks.search("11")
assert(details.requirements == "Requires level 31")
rewardDataReady = true
emit("PLAYER_LEVEL_UP", 31)
assert(statuses[11].status ~= "blocked" and details.requirements == "Minimum level 31",
    "Level-up should refresh the selected requirement even when the rewards are already cached")
