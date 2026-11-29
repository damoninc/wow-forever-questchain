local _, ns = ...

---@class QuestRewardLoader
local QuestRewardLoader = {}
QuestRewardLoader.__index = QuestRewardLoader
ns.QuestRewardLoader = QuestRewardLoader

local previewBatchSize, previewBatchDelay = 8, 0.1

---@param state QuestRewardState
---@return QuestRewardView
local function emptyView(state)
    return {
        xp = { state = state },
        copper = { state = state },
        guaranteed = { state = state },
        choices = { state = state },
    }
end

---@param gateway QuestRewardGateway
---@param schedule fun(delaySeconds: number, callback: fun())
---@param onUpdate fun(questId: integer, view: QuestRewardView)
---@return QuestRewardLoader
function QuestRewardLoader.New(gateway, schedule, onUpdate)
    return setmetatable({
        gateway = gateway,
        schedule = schedule,
        onUpdate = onUpdate,
        cache = {},
        pending = {},
        previewQueue = {},
        previewHead = 1,
    }, QuestRewardLoader)
end

function QuestRewardLoader:Get(id)
    local entry = self.cache[id]
    return entry and entry.view or emptyView("unavailable")
end

---@private
function QuestRewardLoader:Finish(id, view, retry)
    self.pending[id] = nil
    self.cache[id] = { view = view, retry = retry }
    self.onUpdate(id, view)
end

---@private
function QuestRewardLoader:Start(id, notifyReady)
    local ready = self.gateway:Read(id, false)
    if ready then
        if notifyReady then
            self:Finish(id, ready)
        else
            self.cache[id] = { view = ready }
        end
        return ready
    end

    local request = {}
    self.pending[id] = request
    self.cache[id] = { view = emptyView("loading") }
    self.schedule(3, function()
        if self.pending[id] == request then
            local result = self.gateway:Read(id, false)
            self:Finish(id, result or emptyView("unavailable"), not result)
        end
    end)
    self.gateway:Request(id)
    return self:Get(id)
end

---@private
function QuestRewardLoader:SchedulePreviews()
    if self.previewScheduled then return end
    self.previewScheduled = true
    self.schedule(previewBatchDelay, function()
        local queue = self.previewQueue
        local last = math.min(#queue, self.previewHead + previewBatchSize - 1)
        for index = self.previewHead, last do
            local entry = queue[index]
            if self.cache[entry.id] == entry then
                self:Start(entry.id, true)
            end
        end
        self.previewScheduled = false
        if last < #queue then
            self.previewHead = last + 1
            self:SchedulePreviews()
        else
            self.previewQueue, self.previewHead = {}, 1
        end
    end)
end

function QuestRewardLoader:Preview(id)
    if not self.cache[id] then
        local entry = { id = id, view = emptyView("loading"), queued = true }
        self.cache[id] = entry
        self.previewQueue[#self.previewQueue + 1] = entry
        self:SchedulePreviews()
    end
    return self:Get(id)
end

function QuestRewardLoader:Select(id)
    self.selected = id
    local cached = self.cache[id]
    if cached and not cached.retry and not cached.queued then
        return cached.view
    end
    return self:Start(id)
end

---@param ids integer[]
---@param incomplete? boolean
---@return QuestRewardAmount
function QuestRewardLoader:CopperTotal(ids, incomplete)
    local seen, sum, known, loading = {}, 0, false, false
    for _, id in ipairs(ids) do
        if not seen[id] then
            seen[id] = true
            local amount = self:Preview(id).copper
            if amount.state == "known" then
                sum, known = sum + amount.value, true
            elseif amount.state == "loading" then
                loading = true
            else
                incomplete = true
            end
        end
    end
    if loading then return { state = "loading" } end
    if not known or (incomplete and sum == 0) then return { state = "unavailable" } end
    return { state = "known", value = sum, partial = incomplete }
end

function QuestRewardLoader:OnQuestDataLoaded(id, success)
    local cached = self.cache[id]
    if not self.pending[id] and not (success and cached and cached.retry) then
        return
    end
    local result = success and self.gateway:Read(id, true)
    self:Finish(id, result or emptyView("unavailable"), not result)
end

function QuestRewardLoader:Invalidate(id)
    if id then
        self.cache[id], self.pending[id] = nil, nil
    else
        self.cache, self.pending = {}, {}
    end
    if self.selected and (not id or self.selected == id) then
        local selected = self.selected
        local result = self:Select(selected)
        self.onUpdate(selected, result)
    end
end
