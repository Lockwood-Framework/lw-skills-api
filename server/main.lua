local DB = exports['lw-db'].DB()

-- ─── Migrations ──────────────────────────────────────────────────────────────

-- lw_skill_boosts has no FK dependencies — register at the top level.
exports['lw-db']:RegisterMigration('lw-skills-api', '001_create_lw_skill_boosts', [[
    CREATE TABLE IF NOT EXISTS `lw_skill_boosts` (
        `id`         INT UNSIGNED NOT NULL AUTO_INCREMENT,
        `skill_key`  VARCHAR(64)  NULL,
        `multiplier` FLOAT        NOT NULL,
        `started_at` TIMESTAMP    NOT NULL,
        `expires_at` TIMESTAMP    NOT NULL,
        PRIMARY KEY (`id`)
    )
]])

-- lw_skill_state has a FK to lw_characters (owned by lw-characters-api).
-- lw-characters-api registers its own migration inside lw-core:ready. Since it
-- loads before lw-skills-api in the build order, its handler fires first and
-- lw_characters exists before this migration is evaluated.

-- ─── Exports ─────────────────────────────────────────────────────────────────

-- Registration (in-memory, no thread required)

---@param  resource  string
---@param  data      table
---@return           boolean
---@return           string|nil
local function RegisterSkill(resource, data)
    return LWSkills.RegisterSkill(resource, data)
end

---@param  skillKey  string
---@return           table|nil
local function GetSkillDefinition(skillKey)
    return LWSkills.GetSkillDefinition(skillKey)
end

---@return table<string, table>
local function GetAllSkillDefinitions()
    return LWSkills.GetAllSkillDefinitions()
end

-- Skill reads (in-memory, no thread required)

---@param  stateId   string
---@param  skillKey  string
---@return           table|nil
local function GetSkill(stateId, skillKey)
    return LWSkills.GetSkill(stateId, skillKey)
end

---@param  stateId  string
---@return          table
local function GetAllSkills(stateId)
    return LWSkills.GetAllSkills(stateId)
end

---@param  stateId   string
---@param  skillKey  string
---@return           integer|nil
local function GetLevel(stateId, skillKey)
    return LWSkills.GetLevel(stateId, skillKey)
end

-- XP writes (in-memory, no thread required)

---@param  stateId   string
---@param  skillKey  string
---@param  amount    number
---@return           boolean
---@return           string|nil
local function AddXP(stateId, skillKey, amount)
    return LWSkills.AddXP(stateId, skillKey, amount)
end

-- Boost management (touches DB — callers must be inside a Citizen.CreateThread)

---@param  skillKey    string|nil
---@param  multiplier  number
---@param  duration    number|nil
---@return             string|nil
---@return             string|nil
local function ActivateBoost(skillKey, multiplier, duration)
    return LWSkills.ActivateBoost(skillKey, multiplier, duration)
end

---@param  boostId  string
---@return          boolean
---@return          string|nil
local function CancelBoost(boostId)
    return LWSkills.CancelBoost(boostId)
end

---@return table
local function GetActiveBoosts()
    return LWSkills.GetActiveBoosts()
end

exports('RegisterSkill',          RegisterSkill)
exports('GetSkillDefinition',     GetSkillDefinition)
exports('GetAllSkillDefinitions', GetAllSkillDefinitions)
exports('GetSkill',               GetSkill)
exports('GetAllSkills',           GetAllSkills)
exports('GetLevel',               GetLevel)
exports('AddXP',                  AddXP)
exports('ActivateBoost',          ActivateBoost)
exports('CancelBoost',            CancelBoost)
exports('GetActiveBoosts',        GetActiveBoosts)

-- ─── Save Loop ───────────────────────────────────────────────────────────────

local function StartSaveLoop()
    Citizen.CreateThread(function()
        while true do
            Wait(Config.SaveInterval * 1000)
            LWSkills.SaveAll()
        end
    end)
end

-- ─── Bootstrap ───────────────────────────────────────────────────────────────

AddEventHandler('lw-core:ready', function()
    exports['lw-db']:RegisterMigration('lw-skills-api', '002_create_lw_skill_state', [[
        CREATE TABLE IF NOT EXISTS `lw_skill_state` (
            `state_id`  VARCHAR(17)      NOT NULL,
            `skill_key` VARCHAR(64)      NOT NULL,
            `level`     TINYINT UNSIGNED NOT NULL DEFAULT 1,
            `xp`        INT UNSIGNED     NOT NULL DEFAULT 0,
            PRIMARY KEY (`state_id`, `skill_key`),
            CONSTRAINT `fk_lw_skill_state_state_id`
                FOREIGN KEY (`state_id`)
                REFERENCES `lw_characters` (`state_id`)
                ON UPDATE CASCADE ON DELETE CASCADE
        )
    ]])

    Citizen.CreateThread(function()
        -- Load persisted boosts that survived restart.
        LWSkills.LoadBoosts()

        -- If the resource restarted mid-session, reload all active characters.
        local players <const> = exports['lw-core']:GetAllPlayers()
        for _, session in pairs(players) do
            if session.stateId then
                LWSkills.LoadCharacter(session.stateId)
            end
        end

        LWSkills.StartExpiryLoop()
        StartSaveLoop()

        TriggerEvent('lw-skills-api:ready')
    end)
end)

-- ─── Session Events ───────────────────────────────────────────────────────────

AddEventHandler('lw-core:characterSelected', function(source, stateId)
    Citizen.CreateThread(function()
        LWSkills.LoadCharacter(stateId)
    end)
end)

AddEventHandler('lw-core:playerDropped', function(source, session, reason)
    if not session.stateId then return end
    Citizen.CreateThread(function()
        LWSkills.SaveCharacter(session.stateId)
        LWSkills.ClearCharacter(session.stateId)
    end)
end)

-- ─── Resource Stop ────────────────────────────────────────────────────────────

AddEventHandler('onResourceStop', function(resourceName)
    if resourceName ~= GetCurrentResourceName() then
        -- Deregister skill definitions belonging to the stopped resource.
        for key, definition in pairs(LWSkills.Definitions) do
            if definition.registered_by == resourceName then
                LWSkills.Definitions[key] = nil
            end
        end
        return
    end

    -- Async fire-and-forget saves for all loaded characters.
    -- The periodic save loop is the real safety net.
    for stateId, state in pairs(LWSkills.Session) do
        local batch = {}
        for skillKey, entry in pairs(state) do
            batch[#batch + 1] = { stateId, skillKey, entry.level, entry.xp }
        end
        if #batch > 0 then
            DB.prepareAsync(
                [[
                    INSERT INTO `lw_skill_state` (`state_id`, `skill_key`, `level`, `xp`)
                    VALUES (?, ?, ?, ?)
                    ON DUPLICATE KEY UPDATE `level` = VALUES(`level`), `xp` = VALUES(`xp`)
                ]],
                batch,
                function() end
            )
        end
    end
end)

-- ─── Dev Mode ─────────────────────────────────────────────────────────────────

if Config.DevMode then
    RegisterCommand('setxplevel', function(source, args)
        local isConsole <const> = source == 0

        if not isConsole and not IsPlayerAceAllowed(tostring(source), 'lw-dev') then
            TriggerClientEvent('chat:addMessage', source, {
                args = { '[lw-skills-api]', 'Permission denied.' }
            })
            return
        end

        local function Fail(msg)
            if isConsole then
                print('[lw-skills-api] /setxplevel: ' .. msg)
            else
                TriggerClientEvent('chat:addMessage', source, {
                    args = { '[lw-skills-api]', msg }
                })
            end
        end

        local skillKey    <const> = args[1]
        local targetLevel <const> = tonumber(args[2])
        local targetSrc   <const> = tonumber(args[3]) or (not isConsole and source or nil)

        if not skillKey or not targetLevel then
            return Fail('Usage: /setxplevel <skill> <level> [serverId]')
        end

        if not targetSrc then
            return Fail('serverId is required when running from console.')
        end

        local definition <const> = LWSkills.Definitions[skillKey]
        if not definition then
            return Fail(('Unknown skill "%s".'):format(skillKey))
        end

        local clampedLevel <const> = math.max(1, math.min(targetLevel, definition.max_level))

        local session <const> = exports['lw-core']:GetPlayer(targetSrc)
        if not session or not session.stateId then
            return Fail('Player is not connected or has no active character.')
        end

        local stateId  <const> = session.stateId
        local oldLevel <const> = LWSkills.GetLevel(stateId, skillKey) or 1

        LWSkills.SetSkillEntry(stateId, skillKey, clampedLevel, 0)

        -- Fire levelUp once with all crossed levels that have unlock entries (batched).
        local unlockedLevels = {}
        for lvl = oldLevel + 1, clampedLevel do
            if definition.unlocks[lvl] then
                unlockedLevels[#unlockedLevels + 1] = lvl
            end
        end

        if clampedLevel > oldLevel then
            TriggerEvent('lw-skills-api:levelUp', stateId, skillKey, clampedLevel, unlockedLevels)
        end

        if clampedLevel >= definition.max_level then
            TriggerEvent('lw-skills-api:maxLevelReached', stateId, skillKey)
        end

        local msg <const> = ('Set %s → level %d for %s (was %d).'):format(
            skillKey, clampedLevel, stateId, oldLevel
        )
        if isConsole then
            print('[lw-skills-api] ' .. msg)
        else
            TriggerClientEvent('chat:addMessage', source, { args = { '[lw-skills-api]', msg } })
        end
    end, true)
end