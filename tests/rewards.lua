local ns = {}
assert(loadfile("ForeverQuestChain/Rewards/QuestRewardLoader.lua"))("ForeverQuestChain", ns)

local requests, timers, delivered = {}, {}, {}
local rewardSources = { GetQuestReputation = function(_, id)
    if id == 999 then return { state = "known", value = { { factionId = 72, amount = 250 } } } end
    return { state = "unavailable" }
end }
local readValues = {
    [166] = {
        xp = { state = "known", value = 6200 },
        copper = { state = "unavailable" },
        guaranteed = { state = "known", value = {} },
        choices = { state = "known", value = { { id = 6087, quantity = 1 } } },
    },
    [5724] = {
        xp = { state = "known", value = 2200 },
        copper = { state = "known", value = 0 },
        guaranteed = { state = "known", value = {} },
        choices = { state = "known", value = {} },
    },
}
local ready = {}
local rewards = ns.QuestRewardLoader.New({
    Request = function(_, id) requests[#requests + 1] = id end,
    Read = function(_, id, loaded)
        if loaded or ready[id] then
            return readValues[id]
        end
    end,
}, rewardSources, function(seconds, callback)
    assert(seconds == 3)
    timers[#timers + 1] = callback
end, function(id, view)
    assert(view.xp.state ~= "loading")
    delivered[#delivered + 1] = id
end)

local initial = rewards:Select(166)
assert(initial.xp.state == "loading")
rewards:Select(166)
rewards:Select(5724)
assert(requests[1] == 166 and requests[2] == 5724 and #requests == 2)
rewards:OnQuestDataLoaded(166, true)
assert(rewards:Get(166).xp.value == 6200)
assert(rewards:Get(166).copper.state == "unavailable")
rewards:OnQuestDataLoaded(5724, true)
assert(rewards:Get(5724).copper.state == "known")
assert(rewards:Get(5724).copper.value == 0)
assert(#delivered == 2 and delivered[1] == 166 and delivered[2] == 5724)
timers[2]()
assert(rewards:Get(5724).xp.value == 2200)

rewards:Select(999)
rewards:OnQuestDataLoaded(999, false)
assert(rewards:Get(999).xp.state == "unavailable")
assert(rewards:Get(999).reputation.value[1].amount == 250, "A failed live reward request keeps recorded reputation")
rewards:Select(999)
timers[#timers]()
assert(rewards:Get(999).xp.state == "unavailable")
rewards:Select(999)
timers[#timers - 1]()
assert(rewards:Get(999).xp.state == "loading")

rewards:Select(5724)
ready[5724] = true
readValues[5724].xp = { state = "known", value = 2400 }
rewards:Invalidate()
assert(rewards:Get(5724).xp.value == 2400)
assert(delivered[#delivered] == 5724)
assert(rewards:Select(5724).xp.value == 2400)
local zero = rewards:CopperTotal({ 5724 })
assert(zero.state == "known" and zero.value == 0)
assert(rewards:CopperTotal({ 5724 }, true).state == "unavailable")

local previews, previewTimers, previewRequests = {}, {}, {}
local overview = ns.QuestRewardLoader.New({
    Request = function(_, id) previewRequests[#previewRequests + 1] = id end,
    Read = function(_, id, loaded)
        if loaded and id == 10 then
            return { copper = { state = "known", value = 12500 } }
        elseif loaded and id == 20 then
            return { copper = { state = "known", value = 7500 } }
        end
    end,
}, rewardSources, function(delay, callback)
    previewTimers[#previewTimers + 1] = { delay = delay, run = callback }
end, function(id) previews[#previews + 1] = id end)

local ids = { 10, 20, 10 }
assert(overview:CopperTotal(ids).state == "loading", "Unknown amounts should queue a preview")
assert(#previewRequests == 0 and #previewTimers == 1, "Preview requests should begin in a batch")
overview:Select(20)
assert(#previewRequests == 1 and previewRequests[1] == 20, "Selection should promote a queued preview")
table.remove(previewTimers, 1).run()
assert(#previewRequests == 2 and previewRequests[2] == 10, "Promotion should not duplicate the request")
overview:OnQuestDataLoaded(10, true)
assert(previews[1] == 10 and overview:CopperTotal(ids).state == "loading",
    "A non-selected reply should update the preview while other amounts are pending")
previewTimers[1].run()
local total = overview:CopperTotal(ids)
assert(total.state == "known" and total.value == 12500 and total.partial,
    "Count each quest once and mark a subtotal when another amount is unavailable")
assert(overview:CopperTotal({ 10 }, true).partial, "Missing chain links make the total partial")
assert(overview:CopperTotal({ 20 }).state == "unavailable", "An unknown amount is not zero")
overview:OnQuestDataLoaded(20, true)
local recovered = overview:CopperTotal(ids)
assert(recovered.state == "known" and recovered.value == 20000 and not recovered.partial,
    "A reply after the timeout should still fill in the total")
print("reward tests passed")
