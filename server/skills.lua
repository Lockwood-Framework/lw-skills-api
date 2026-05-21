LWSkills = LWSkills or {}

-- Applies a boosted XP amount to a character's skill, resolves level-ups,
-- and fires the appropriate events. All state changes are in-memory only —
-- DB persistence is handled by the save loop and the playerDropped handler.
--
-- Safe to call from any server context — no DB access, no thread required.
--
-- At max level this is a no-op and returns true with no events fired.
-- If multiple levels are crossed, lw-skills-api:levelUp fires once per level.
---@param  stateId   string
---@param  skillKey  string
---@param  amount    number   Base XP amount — boosts are applied internally.
---@return           boolean
---@return           string|nil
local function AddXP(stateId, skillKey, amount)
    if type(amount) ~= 'number' or amount <= 0 then
        return false, 'invalid_amount'
    end

    local state <const> = LWSkills.Session[stateId]
    if not state then return false, 'not_in_session' end

    local definition <const> = LWSkills.Definitions[skillKey]
    if not definition then return false, 'unregistered_skill' end

    if not state[skillKey] then
        state[skillKey] = { level = 1, xp = 0 }
    end

    local entry <const> = state[skillKey]

    if entry.level >= definition.max_level then
        return true, nil
    end

    -- Apply boost before recording. Consuming resources always pass base amounts.
    local boostPct      <const> = LWSkills.GetBoostMultiplier(skillKey)
    local boostedAmount <const> = math.floor(amount * (1 + boostPct / 100))

    entry.xp = entry.xp + boostedAmount

    -- Resolve level-ups. Collect crossed levels for event firing.
    local levelsUp = {}
    local hitMax   = false

    while entry.level < definition.max_level
      and entry.xp >= LWSkills.CostForLevel(definition, entry.level)
    do
        entry.xp    = entry.xp - LWSkills.CostForLevel(definition, entry.level)
        entry.level = entry.level + 1

        levelsUp[#levelsUp + 1] = entry.level

        if entry.level >= definition.max_level then
            entry.xp = 0
            hitMax   = true
            break
        end
    end

    -- xpGained carries the boosted amount and current xp into the new level.
    TriggerEvent('lw-skills-api:xpGained', stateId, skillKey, boostedAmount, entry.xp)

    -- One levelUp event per level crossed. unlockedLevels contains the new level
    -- only if it has an unlock entry, otherwise it is an empty array.
    for _, newLevel in ipairs(levelsUp) do
        local unlockedLevels = {}
        if definition.unlocks[newLevel] then
            unlockedLevels[1] = newLevel
        end
        TriggerEvent('lw-skills-api:levelUp', stateId, skillKey, newLevel, unlockedLevels)
    end

    if hitMax then
        TriggerEvent('lw-skills-api:maxLevelReached', stateId, skillKey)
    end

    return true, nil
end

LWSkills.AddXP = AddXP