LWSkills        = LWSkills or {}
LWSkills.Boosts = LWSkills.Boosts or {}

local DB = exports['lw-db'].DB()

-- Loads all non-expired boosts from DB into memory.
-- Called once during bootstrap inside a Citizen.CreateThread.
local function LoadBoosts()
    local rows <const> = DB.query(
        [[
            SELECT `id`, `skill_key`, `multiplier`, UNIX_TIMESTAMP(`expires_at`) AS `expires_at`
            FROM `lw_skill_boosts`
            WHERE `expires_at` > NOW()
        ]]
    )

    for _, row in ipairs(rows) do
        LWSkills.Boosts[row.id] = {
            id         = row.id,
            skillKey   = row.skill_key,   -- nil for all-skills boosts (MySQL NULL → Lua nil)
            multiplier = row.multiplier,
            expiresAt  = row.expires_at,
        }
    end
end

-- Returns the total additive boost multiplier percentage for a given skill.
-- Sums all-skills boosts and skill-specific boosts for skillKey.
-- Called internally by AddXP before recording XP.
---@param  skillKey  string
---@return           number
local function GetBoostMultiplier(skillKey)
    local total <const> = 0
    local now   <const> = os.time()
    local sum          = 0

    for _, boost in pairs(LWSkills.Boosts) do
        if boost.expiresAt > now then
            if boost.skillKey == nil or boost.skillKey == skillKey then
                sum = sum + boost.multiplier
            end
        end
    end

    return sum
end

-- Activates a new boost and persists it to DB immediately.
-- skillKey nil = applies to all skills.
-- duration in real minutes; falls back to Config.DefaultBoostDuration if nil.
---@param  skillKey    string|nil
---@param  multiplier  number
---@param  duration    number|nil
---@return             string|nil
---@return             string|nil
local function ActivateBoost(skillKey, multiplier, duration)
    if type(multiplier) ~= 'number' or multiplier <= 0 then
        return nil, 'invalid_multiplier'
    end

    local mins <const> = (type(duration) == 'number' and duration > 0)
        and duration
        or  Config.DefaultBoostDuration

    local secs <const> = math.floor(mins * 60)

    local id <const> = DB.insert(
        [[
            INSERT INTO `lw_skill_boosts` (`skill_key`, `multiplier`, `started_at`, `expires_at`)
            VALUES (?, ?, NOW(), DATE_ADD(NOW(), INTERVAL ? SECOND))
        ]],
        { skillKey, multiplier, secs }
    )

    if not id then
        return nil, 'db_error'
    end

    local expiresAt <const> = os.time() + secs

    LWSkills.Boosts[id] = {
        id         = id,
        skillKey   = skillKey,
        multiplier = multiplier,
        expiresAt  = expiresAt,
    }

    TriggerEvent('lw-skills-api:boostStarted', tostring(id), skillKey, multiplier, expiresAt)

    return tostring(id), nil
end

-- Cancels an active boost by ID, removes from DB and memory immediately.
---@param  boostId  string
---@return          boolean
---@return          string|nil
local function CancelBoost(boostId)
    local id <const> = tonumber(boostId)
    if not id then return false, 'invalid_id' end

    local boost <const> = LWSkills.Boosts[id]
    if not boost then return false, 'not_found' end

    DB.update('DELETE FROM `lw_skill_boosts` WHERE `id` = ?', { id })

    LWSkills.Boosts[id] = nil

    TriggerEvent('lw-skills-api:boostEnded', boostId, boost.skillKey)

    return true, nil
end

-- Returns a snapshot of all currently active (non-expired) boosts.
---@return table
local function GetActiveBoosts()
    local now    <const> = os.time()
    local result         = {}

    for _, boost in pairs(LWSkills.Boosts) do
        if boost.expiresAt > now then
            result[#result + 1] = {
                id         = tostring(boost.id),
                skillKey   = boost.skillKey,
                multiplier = boost.multiplier,
                expiresAt  = boost.expiresAt,
            }
        end
    end

    return result
end

-- Starts the expiry loop. Checks for expired boosts every 60 real seconds,
-- deletes them from DB and memory, and fires boostEnded.
-- Must be called once during bootstrap.
local function StartExpiryLoop()
    Citizen.CreateThread(function()
        while true do
            Wait(60000)

            local now     <const> = os.time()
            local expired         = {}

            for id, boost in pairs(LWSkills.Boosts) do
                if boost.expiresAt <= now then
                    expired[#expired + 1] = { id = id, boost = boost }
                end
            end

            for _, entry in ipairs(expired) do
                DB.update('DELETE FROM `lw_skill_boosts` WHERE `id` = ?', { entry.id })
                LWSkills.Boosts[entry.id] = nil
                TriggerEvent('lw-skills-api:boostEnded', tostring(entry.id), entry.boost.skillKey)
            end
        end
    end)
end

LWSkills.LoadBoosts          = LoadBoosts
LWSkills.GetBoostMultiplier  = GetBoostMultiplier
LWSkills.ActivateBoost       = ActivateBoost
LWSkills.CancelBoost         = CancelBoost
LWSkills.GetActiveBoosts     = GetActiveBoosts
LWSkills.StartExpiryLoop     = StartExpiryLoop