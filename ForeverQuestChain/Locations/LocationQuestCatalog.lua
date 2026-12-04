local _, ns = ...

---@class LocationQuestCatalog
local LocationQuestCatalog = {}
LocationQuestCatalog.__index = LocationQuestCatalog
ns.LocationQuestCatalog = LocationQuestCatalog

local QuestProgress = ns.QuestProgress
local selectionPriority = QuestProgress.SelectionPriority
local QuestLocationContext = ns.QuestLocationContext
local QuestRequirements = ns.QuestRequirements

local unknownZone = { key = 0, name = "Unknown pickup zone" }

local function typicalLevelRange(levels)
    table.sort(levels)
    local first, last = 1, #levels
    if last >= 8 then
        -- Use quartile fences to reject outliers. Leave room for uncommon
        -- levels around the main cluster when most quests share a level.
        local quarter = math.ceil(last / 4)
        local lower, upper = levels[quarter], levels[last - quarter + 1]
        local padding = math.max(8, 1.5 * (upper - lower))
        while levels[first] < lower - padding do first = first + 1 end
        while levels[last] > upper + padding do last = last - 1 end
    end
    return levels[first], levels[last]
end

local function belongsToLocation(kind, key, step)
    return kind ~= "dungeons" or (step.dungeon and step.dungeon.key == key)
end

local function byStepOrder(a, b)
    if a.order == b.order then return a.quest.id < b.quest.id end
    return a.order < b.order
end

local function rootOf(nodes, id)
    while nodes[id].root ~= id do
        nodes[id].root = nodes[nodes[id].root].root
        id = nodes[id].root
    end
    return id
end

local function groupQuests(questIndex, quests, neighbors, ids)
    local nodes, components = {}, {}
    for _, id in ipairs(ids) do
        nodes[id] = { root = id, incoming = 0, children = {}, parents = {}, optional = {} }
    end
    for _, id in ipairs(ids) do
        local node = nodes[id]
        for _, edge in ipairs(neighbors[id] or {}) do
            local targetId = edge.toId
            local target = nodes[targetId]
            if edge.fromId == id and target and target ~= node then
                if edge.kind == "breadcrumb" or edge.kind == "substitute" then
                    node.optional[#node.optional + 1] = targetId
                else
                    local a, b = rootOf(nodes, id), rootOf(nodes, targetId)
                    nodes[math.max(a, b)].root = math.min(a, b)
                    target.incoming = target.incoming + 1
                    node.children[#node.children + 1] = targetId
                    target.parents[#target.parents + 1] = id
                end
            elseif edge.fromId == id and not target and edge.kind ~= "breadcrumb" and edge.kind ~= "substitute" then
                node.missingSuccessor = true
            elseif edge.toId == id and not nodes[edge.fromId] and edge.kind ~= "breadcrumb" and edge.kind ~= "substitute" then
                node.parents[#node.parents + 1] = edge.fromId
            end
        end
    end
    local queue = {}
    for _, id in ipairs(ids) do
        local node = nodes[id]
        local key = rootOf(nodes, id)
        local group = components[key] or {
            key = key, members = {}, endings = {}, steps = {}, predecessors = {}, requiredOptions = {},
        }
        components[key] = group
        local quest = quests[id]
        group.members[#group.members + 1] = quest
        group.predecessors[id] = node.parents
        if #(quest.allOf or {}) > 0 then
            local requirements = QuestRequirements.Describe(quest, nil, questIndex)
            if not requirements.uncertain then
                group.requiredOptions[id] = requirements.groups[1].options
            end
        end
        group.missingSuccessor = group.missingSuccessor or node.missingSuccessor
        if #node.children == 0 and not node.missingSuccessor then
            group.endings[#group.endings + 1] = quests[id]
        end
        node.group = group
        if node.incoming == 0 then
            group.start = group.start or id
            queue[#queue + 1] = id
        end
    end
    local index = 1
    while queue[index] do
        local node = nodes[queue[index]]
        node.order = index
        index = index + 1
        for _, child in ipairs(node.children) do
            local nextNode = nodes[child]
            nextNode.incoming = nextNode.incoming - 1
            if nextNode.incoming == 0 then
                queue[#queue + 1] = child
            end
        end
    end
    for _, id in ipairs(ids) do
        if not nodes[id].order then
            nodes[id].order = index
            index = index + 1
        end
    end
    for _, id in ipairs(ids) do
        local node = nodes[id]
        if #node.group.members == 1 and #node.optional > 0 then
            local destination
            for _, targetId in ipairs(node.optional) do
                local target = nodes[targetId]
                if destination and destination.group ~= target.group then
                    destination = nil
                    break
                end
                if not destination or target.order < destination.order then
                    destination = target
                    node.destination = targetId
                end
            end
            -- Retain each destination's structural identity, even if it is
            -- itself an optional-only quest assigned to another group.
            if destination and destination.group ~= node.group then
                node.browseGroup = destination.group
                destination.group.hasOptional = true
                node.order = destination.order - 0.5
            else
                node.destination = nil
            end
        end
    end
    for _, group in pairs(components) do
        group.title = quests[group.start or group.key].title
        group.standalone = #group.members == 1 and not group.hasOptional
    end
    return nodes
end

local function dungeonRequirements(group, key, steps, neighbors, questIndex, excluded)
    local function external(id)
        local step = steps[id]
        return step and not excluded[id] and step.dungeon and step.dungeon.key ~= key
    end
    local results = {}
    for _, step in ipairs(group.steps) do
        local id = step.quest.id
        local description = QuestRequirements.Describe(step.quest, nil, questIndex)
        local labeled = {}
        if not description.uncertain then
            for _, requirement in ipairs(description.groups) do
                local crossesDungeon
                for _, option in ipairs(requirement.options) do
                    labeled[option.questId] = true
                    crossesDungeon = crossesDungeon or external(option.questId)
                    for _, alternative in ipairs(option.alternativeIds) do
                        labeled[alternative] = true
                        crossesDungeon = crossesDungeon or external(alternative)
                    end
                end
                if crossesDungeon then
                    results[#results + 1] = {
                        questId = id, kind = requirement.kind, options = requirement.options,
                    }
                end
            end
        end
        for _, edge in ipairs(neighbors[id] or {}) do
            local source = edge.fromId
            if edge.toId == id and edge.kind == "sequence" and external(source) and not labeled[source] then
                labeled[source] = true
                results[#results + 1] = { questId = id, kind = "sequence", options = { { questId = source } } }
            end
        end
    end
    return results
end

---@param locationRepository QuestLocationRepository
---@param mapMetadata MapMetadata
---@param playerClass? string
function LocationQuestCatalog.Build(questIndex, locationRepository, mapMetadata, yieldWork, playerClass)
    local quests, neighbors = questIndex:Catalog(yieldWork)
    local ids = {}
    for id in pairs(quests) do ids[#ids + 1] = id end
    table.sort(ids)
    local nodes = groupQuests(questIndex, quests, neighbors, ids)
    local byKind = { zones = {}, dungeons = {}, classes = {} }
    local steps, levelsByKind = {}, { zones = {}, dungeons = {} }
    local excludedDungeonQuests, dungeonRoots = {}, {}
    local function add(kind, category, step, chain)
        local index = byKind[kind]
        local bucket = index[category.key]
        if not bucket then
            bucket = { key = category.key, name = category.name, byGroup = {}, groups = {} }
            if category.mapId then
                bucket.minLevel, bucket.maxLevel = mapMetadata:GetLevelRange(category.mapId)
            end
            index[category.key] = bucket
        end
        local group = bucket.byGroup[chain.key]
        if not group then
            group = { key = chain.key, title = chain.title, standalone = chain.standalone, steps = {}, chain = chain }
            bucket.byGroup[chain.key] = group
            bucket.groups[#bucket.groups + 1] = group
        end
        group.steps[#group.steps + 1] = step
        local level = step.quest.level
        if level and belongsToLocation(kind, category.key, step) then
            group.level = math.min(group.level or level, level)
            local samples = levelsByKind[kind]
            if samples and (kind ~= "zones" or bucket.key ~= unknownZone.key) then
                local levels = samples[category.key] or {}
                samples[category.key] = levels
                levels[#levels + 1] = level
            end
        end
    end
    for index, id in ipairs(ids) do
        local quest, node = quests[id], nodes[id]
        local chain = node.browseGroup or node.group
        local dungeon = locationRepository:GetDungeon(id)
        local zones = locationRepository:GetPickupZones(id)
        if #zones == 0 then zones = { unknownZone } end
        local step = {
            quest = quest, order = node.order, destination = node.destination,
            dungeon = dungeon, chain = chain, pickupZones = zones,
        }
        steps[id] = step
        chain.steps[#chain.steps + 1] = step
        for _, category in ipairs(zones) do add("zones", category, step, chain) end
        local classes = locationRepository:GetClassCategories(id)
        local matchesClass = not playerClass or #classes == 0
        for _, category in ipairs(classes) do
            add("classes", category, step, chain)
            matchesClass = matchesClass or category.key == playerClass
        end
        if not matchesClass then excludedDungeonQuests[id] = true end
        if dungeon then
            chain.dungeons = chain.dungeons or {}
            chain.dungeons[dungeon.key] = dungeon
            if matchesClass then
                local roots = dungeonRoots[dungeon.key] or { category = dungeon, ids = {}, included = {} }
                roots.ids[#roots.ids + 1] = id
                roots.included[id] = true
                dungeonRoots[dungeon.key] = roots
            end
        end
        if yieldWork and index % 80 == 0 then yieldWork() end
    end
    -- Walk backward from the dungeon quests through their lead-ins. A foreign
    -- dungeon ends this section, even when its quest unlocks a step here.
    local visitedCount = 0
    for key, roots in pairs(dungeonRoots) do
        local queue, included = roots.ids, roots.included
        local index = 1
        while queue[index] do
            local id = queue[index]
            local step = steps[id]
            add("dungeons", roots.category, step, step.chain)
            for _, edge in ipairs(neighbors[id] or {}) do
                local source = edge.fromId
                local previous = steps[source]
                if edge.toId == id and not included[source] and previous and previous.chain == step.chain
                    and not previous.dungeon and not excludedDungeonQuests[source] then
                    included[source] = true
                    queue[#queue + 1] = source
                end
            end
            index, visitedCount = index + 1, visitedCount + 1
            if yieldWork and visitedCount % 80 == 0 then yieldWork() end
        end
        for _, group in ipairs(byKind.dungeons[key].groups) do
            table.sort(group.steps, byStepOrder)
            local members, endings, missingSuccessor = {}, {}, nil
            for _, step in ipairs(group.steps) do
                local node = nodes[step.quest.id]
                if node.group == group.chain then
                    members[#members + 1] = step.quest
                    local endsHere = true
                    for _, target in ipairs(node.children) do
                        if included[target] then endsHere = false end
                    end
                    missingSuccessor = missingSuccessor or node.missingSuccessor
                    if endsHere then endings[#endings + 1] = step.quest end
                end
            end
            if not included[group.chain.start or group.key] then
                group.title = (members[1] or group.steps[1].quest).title
            end
            if #members == 0 then
                for _, step in ipairs(group.steps) do members[#members + 1] = step.quest end
            end
            group.requirements = dungeonRequirements(group, key, steps, neighbors, questIndex, excludedDungeonQuests)
            group.progress = {
                steps = group.steps, members = members, endings = endings, missingSuccessor = missingSuccessor,
                predecessors = group.chain.predecessors, requiredOptions = group.chain.requiredOptions,
            }
        end
    end
    for kind, samples in pairs(levelsByKind) do
        for key, levels in pairs(samples) do
            local bucket = byKind[kind][key]
            local low, high = typicalLevelRange(levels)
            if low ~= levels[1] or high ~= levels[#levels] then
                bucket.typicalMinLevel, bucket.typicalMaxLevel = low, high
            end
            if not bucket.minLevel then bucket.minLevel, bucket.maxLevel = low, high end
        end
    end
    return setmetatable({
        byKind = byKind, mapMetadata = mapMetadata, steps = steps, excludedDungeonQuests = excludedDungeonQuests,
    }, LocationQuestCatalog)
end

local function byName(left, right)
    local a, b = left.name:lower(), right.name:lower()
    if a == b then return left.key < right.key end
    return a < b
end

function LocationQuestCatalog:Categories(kind)
    local results = {}
    for _, category in pairs(self.byKind[kind]) do results[#results + 1] = category end
    table.sort(results, function(left, right)
        local leftLevel, rightLevel = left.minLevel or math.huge, right.minLevel or math.huge
        if kind ~= "classes" and leftLevel ~= rightLevel then return leftLevel < rightLevel end
        return byName(left, right)
    end)
    return results
end

function LocationQuestCatalog:Category(kind, key)
    return self.byKind[kind][key]
end

local function groupByLevel(a, b, aLevel, bLevel)
    aLevel, bLevel = aLevel or math.huge, bLevel or math.huge
    if aLevel ~= bLevel then return aLevel < bLevel end
    local left, right = a.title:lower(), b.title:lower()
    if left == right then return a.key < b.key end
    return left < right
end

function LocationQuestCatalog:Groups(kind, key)
    local category = self:Category(kind, key)
    if not category then return {} end
    if not category.sorted then
        for _, group in ipairs(category.groups) do
            if kind ~= "dungeons" then table.sort(group.steps, byStepOrder) end
        end
        table.sort(category.groups, function(a, b)
            return groupByLevel(a, b, a.level, b.level)
        end)
        category.sorted = true
    end
    return category.groups
end

function LocationQuestCatalog:MatchZone(mapId)
    return QuestLocationContext.FindMapCategory(self.mapMetadata, mapId, self.byKind.zones)
end

function LocationQuestCatalog:GetStep(questId)
    return self.steps[questId]
end

function LocationQuestCatalog:IsDungeonQuestVisible(questId)
    return not self.excludedDungeonQuests[questId]
end

---@param key integer
---@param repository QuestRepository
---@param getLogStatus fun(questId: integer): QuestLogStatus?
---@return QuestLocation[], integer
function LocationQuestCatalog:DungeonPickups(key, repository, getLogStatus)
    local ids, visited = {}, {}
    local function visit(id, predecessors)
        if visited[id] then return end
        visited[id] = true
        if not self.steps[id] or not self:IsDungeonQuestVisible(id) or getLogStatus(id) then return end
        for _, parent in ipairs(predecessors[id] or {}) do visit(parent, predecessors) end
        ids[#ids + 1] = id
    end
    for _, group in ipairs(self:Groups("dungeons", key)) do
        for _, step in ipairs(group.steps) do
            if belongsToLocation("dungeons", key, step) then
                visit(step.quest.id, group.chain.predecessors)
            end
        end
    end

    local pins, byPosition, missing = {}, {}, 0
    for _, id in ipairs(ids) do
        local quest = repository:GetDetails(id)
        local located = false
        for _, start in ipairs(quest and quest.starters or {}) do
            if start.mapId and start.x and start.y then
                local position = ("%d:%.17g:%.17g"):format(start.mapId, start.x, start.y)
                local pin = byPosition[position]
                if not pin then
                    pin = { mapId = start.mapId, x = start.x, y = start.y, names = {}, labels = {} }
                    byPosition[position] = pin
                    pins[#pins + 1] = pin
                end
                local label = id .. ":" .. start.name
                if not pin.labels[label] then
                    pin.labels[label] = true
                    if start.name ~= pin.lastGiver then
                        pin.names[#pin.names + 1] = start.name
                        pin.lastGiver = start.name
                    end
                    pin.names[#pin.names + 1] = quest.title
                end
                located = true
            end
        end
        if not located then missing = missing + 1 end
    end
    for index, pin in ipairs(pins) do
        pins[index] = { mapId = pin.mapId, x = pin.x, y = pin.y, name = table.concat(pin.names, "\n") }
    end
    return pins, missing
end

function LocationQuestCatalog:Rows(kind, key, filter, getStatus, showOutliers)
    local rows, standalone = {}, {}
    local category = self:Category(kind, key)
    if not category then return rows end
    local low = not showOutliers and category.typicalMinLevel
    local high = category.typicalMaxLevel
    local excluded = kind == "dungeons" and self.excludedDungeonQuests or nil
    local statuses = {}
    local function statusOf(id)
        if not statuses[id] then statuses[id] = getStatus(id) or "unstarted" end
        return statuses[id]
    end
    for _, group in ipairs(self:Groups(kind, key)) do
        local chainStatus
        if not group.standalone then
            chainStatus = QuestProgress.ChainStatus(group.progress or group.chain, statusOf, excluded)
        end
        local selected, selectedStatus, priority = nil, nil, 0
        local firstVisible, visibleLevel
        local completed = 0
        for _, step in ipairs(group.steps) do
            local status = statusOf(step.quest.id)
            local done = status == "completed"
            if done then completed = completed + 1 end
            local level = step.quest.level
            local hasLocalLevel = level and belongsToLocation(kind, key, step)
            if not (low and hasLocalLevel and (level < low or level > high)) then
                firstVisible = firstVisible or step
                if hasLocalLevel then visibleLevel = math.min(visibleLevel or level, level) end
                local matches = not filter or (filter == "completed" and done) or (filter == "incomplete" and not done)
                local rank = chainStatus == "completed" and done and math.huge or selectionPriority[status]
                if matches and (rank > priority or (done and rank == priority)) then
                    selected, selectedStatus, priority = step, status, rank
                end
            end
        end
        if chainStatus == "completed" then
            -- A completed chain can have only skipped steps in this category.
            selected = filter ~= "incomplete" and (selected or firstVisible) or nil
        end
        if selected then
            local list = group.standalone and standalone or rows
            list[#list + 1] = {
                group = group, step = selected, level = visibleLevel,
                status = chainStatus or selectedStatus, completed = completed,
            }
        end
    end
    if low then
        local function rowByLevel(a, b)
            return groupByLevel(a.group, b.group, a.level, b.level)
        end
        table.sort(rows, rowByLevel)
        table.sort(standalone, rowByLevel)
    end
    for _, row in ipairs(standalone) do rows[#rows + 1] = row end
    return rows
end

function LocationQuestCatalog.Page(rows, page)
    local pageSize = 40
    local total = math.max(1, math.ceil(#rows / pageSize))
    page = math.max(1, math.min(page, total))
    local first = (page - 1) * pageSize + 1
    local result = {}
    for index = first, math.min(#rows, first + pageSize - 1) do
        result[#result + 1] = rows[index]
    end
    return result, page, total
end
