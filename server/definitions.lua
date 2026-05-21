LWSkills             = LWSkills or {}
LWSkills.Definitions = LWSkills.Definitions or {}

local VALID_CURVE_TYPES = {
    linear      = true,
    exponential = true,
    polynomial  = true,
    logarithmic = true,
    stepped     = true,
    sigmoid     = true,
    fibonacci   = true,
    bell        = true,
}

---@param  unlocks  table
---@return          integer
local function DeriveMaxLevel(unlocks)
    local max = 0
    for level in pairs(unlocks) do
        if type(level) == 'number' and level > max then
            max = level
        end
    end
    return max
end

---@param  resource  string
---@param  data      table
---@return           boolean
---@return           string|nil
local function RegisterSkill(resource, data)
    if type(data.key) ~= 'string' or data.key == '' then
        return false, 'invalid_key'
    end

    if type(data.label) ~= 'string' or data.label == '' then
        return false, 'invalid_label'
    end

    if type(data.curve) ~= 'table' or not VALID_CURVE_TYPES[data.curve.type] then
        return false, 'invalid_curve'
    end

    if type(data.unlocks) ~= 'table' then
        return false, 'invalid_unlocks'
    end

    local maxLevel = DeriveMaxLevel(data.unlocks)
    if maxLevel < 1 then
        return false, 'no_unlocks'
    end

    if LWSkills.Definitions[data.key] then
        local existing <const> = LWSkills.Definitions[data.key]
        if Config.DevMode then
            error(('[lw-skills-api] Key collision on "%s" — registered by %s, attempted by %s'):format(
                data.key, existing.registered_by, resource
            ))
        end
        print(('[lw-skills-api] WARNING: Key collision on "%s" — rejected (registered by %s, attempted by %s)'):format(
            data.key, existing.registered_by, resource
        ))
        return false, 'key_collision'
    end

    LWSkills.Definitions[data.key] = {
        key           = data.key,
        label         = data.label,
        curve         = data.curve,
        unlocks       = data.unlocks,
        max_level     = maxLevel,
        registered_by = resource,
    }

    if Config.DevMode and LWSkills.PrintCurveBreakdown then
        LWSkills.PrintCurveBreakdown(LWSkills.Definitions[data.key])
    end

    return true, nil
end

---@param  skillKey  string
---@return           table|nil
local function GetSkillDefinition(skillKey)
    return LWSkills.Definitions[skillKey]
end

-- Returns the live definitions table. Read-only — do not mutate.
---@return table<string, table>
local function GetAllSkillDefinitions()
    return LWSkills.Definitions
end

LWSkills.RegisterSkill          = RegisterSkill
LWSkills.GetSkillDefinition     = GetSkillDefinition
LWSkills.GetAllSkillDefinitions = GetAllSkillDefinitions