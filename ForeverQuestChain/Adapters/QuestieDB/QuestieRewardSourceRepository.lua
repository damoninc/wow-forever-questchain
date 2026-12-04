local _, ns = ...

local QuestieRewardSourceRepository = {}
ns.QuestieRewardSourceRepository = QuestieRewardSourceRepository

---@param lib LibQuestieDB
---@param factionName? fun(factionId: integer): string?
---@return RewardSourceRepository
function QuestieRewardSourceRepository.New(lib, factionName)
    local items, quests = lib.Item, lib.Quest
    local available = items and items.GetAllIds and items.name and items.questRewards
    local repository = {}

    function repository:ListItemIds()
        if available then return items.GetAllIds() end
    end

    function repository:GetItem(id)
        if not items or not items.name or (items.Exists and not items.Exists(id)) then return nil end
        local name = items.name(id)
        local level = items.requiredLevel and items.requiredLevel(id)
        return {
            id = id,
            name = name and name ~= "" and name or ("Item #" .. id),
            level = type(level) == "number" and level > 0 and level or nil,
        }
    end

    function repository:GetQuestIdsForItem(id)
        if items and items.questRewards then return items.questRewards(id) end
    end

    function repository:GetQuestReputation(id)
        local recorded = quests and quests.reputationReward and quests.reputationReward(id)
        if not recorded then return { state = "unavailable" } end

        local changes = {}
        for _, pair in ipairs(recorded) do
            local factionId, amount = pair[1], pair[2]
            if amount ~= 0 then
                changes[#changes + 1] = {
                    factionId = factionId, amount = amount, name = factionName and factionName(factionId),
                }
            end
        end
        return { state = "known", value = changes }
    end

    return repository
end
