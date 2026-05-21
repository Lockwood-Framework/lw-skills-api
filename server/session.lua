LWSkills         = LWSkills or {}
LWSkills.Session = LWSkills.Session or {}

local DB = exports['lw-db'].DB()

-- Loads a character's skill rows from DB into the in-memory session table.
-- Any registered skill with no DB row is initialised at level 1, xp 0.
-- Orphaned DB rows (skill registered_by a resource that is currently stopped)
-- are retained in memory so XP is not lost if the resource restarts.
-- Must be called inside a Citizen.CreateThread.
---@param stateId string
local function LoadCharacter(stateId)
    local rows  <const> = DB.query(
        'SELECT `skill_key`, `level`, `xp` FROM `lw_skill_state` WHERE `state_id` = ?',
        { stateId }
    )

    local state = {}

    for _, row in ipairs(rows) do
        state[row.skill_key] = { level = row.level, xp = row.xp }
    end

    for key in pairs(LWSkills.Definitions) do
        if not state[key] then
            state[key] = { level = 1, xp = 0 }
        end
    end

    LWSkills.Session[stateId] = state
end

-- Persists a character's current in-memory skill state to DB via batch upsert.
-- Must be called inside a Citizen.CreateThread.
---@param stateId string
local function SaveCharacter(stateId)
    local state <const> = LWSkills.Session[stateId]
    if not state then return end

    local batch = {}
    for skillKey, entry in pairs(state) do
        batch[#batch + 1] = { stateId, skillKey, entry.level, entry.xp }
    end

    if #batch == 0 then return end

    DB.prepare(
        [[
            INSERT INTO `lw_skill_state` (`state_id`, `skill_key`, `level`, `xp`)
            VALUES (?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE `level` = VALUES(`level`), `xp` = VALUES(`xp`)
        ]],
        batch
    )
end

-- Removes a character's skill state from memory. Does not touch DB.
-- Always call SaveCharacter before ClearCharacter on disconnect.
---@param stateId string
local function ClearCharacter(stateId)
    LWSkills.Session[stateId] = nil
end

-- Saves all currently loaded characters to DB in one sweep.
-- Must be called inside a Citizen.CreateThread.
local function SaveAll()
    for stateId in pairs(LWSkills.Session) do
        SaveCharacter(stateId)
    end
end

-- Directly overwrites a character's entry for one skill.
-- Does not fire any events — caller owns event logic.
-- Used by /setxplevel in dev mode.
---@param stateId   string
---@param skillKey  string
---@param level     integer
---@param xp        integer
local function SetSkillEntry(stateId, skillKey, level, xp)
    if not LWSkills.Session[stateId] then return end
    LWSkills.Session[stateId][skillKey] = { level = level, xp = xp }
end

-- Returns skill state for one skill with xpToNext resolved.
-- Returns nil if the character is not in session or the skill is unregistered.
---@param  stateId   string
---@param  skillKey  string
---@return           table|nil
local function GetSkill(stateId, skillKey)
    local state <const> = LWSkills.Session[stateId]
    if not state then return nil end

    local entry      <const> = state[skillKey]
    if not entry then return nil end

    local definition <const> = LWSkills.Definitions[skillKey]
    if not definition then return nil end

    return {
        level    = entry.level,
        xp       = entry.xp,
        xpToNext = LWSkills.XPToNext(definition, entry.level, entry.xp),
    }
end

-- Returns all skill state for a character with xpToNext resolved per entry.
-- Skips orphaned entries whose skill definition is not currently registered.
-- Returns empty table if the character is not in session.
---@param  stateId  string
---@return          table
local function GetAllSkills(stateId)
    local state <const> = LWSkills.Session[stateId]
    if not state then return {} end

    local result = {}
    for skillKey, entry in pairs(state) do
        local definition <const> = LWSkills.Definitions[skillKey]
        if definition then
            result[skillKey] = {
                level    = entry.level,
                xp       = entry.xp,
                xpToNext = LWSkills.XPToNext(definition, entry.level, entry.xp),
            }
        end
    end
    return result
end

-- Returns the current level for a skill, or nil if not in session or unregistered.
---@param  stateId   string
---@param  skillKey  string
---@return           integer|nil
local function GetLevel(stateId, skillKey)
    local state <const> = LWSkills.Session[stateId]
    if not state then return nil end
    local entry <const> = state[skillKey]
    return entry and entry.level or nil
end

LWSkills.LoadCharacter  = LoadCharacter
LWSkills.SaveCharacter  = SaveCharacter
LWSkills.ClearCharacter = ClearCharacter
LWSkills.SaveAll        = SaveAll
LWSkills.SetSkillEntry  = SetSkillEntry
LWSkills.GetSkill       = GetSkill
LWSkills.GetAllSkills   = GetAllSkills
LWSkills.GetLevel       = GetLevel