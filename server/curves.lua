LWSkills = LWSkills or {}

-- Formats an integer with comma thousands separators.
---@param  n  integer
---@return    string
local function FormatNumber(n)
    return (tostring(math.floor(n)):reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', ''))
end

-- Precomputes any data the curve needs at registration time.
-- Currently only fibonacci requires up-front work.
---@param definition table
local function PrepareCurve(definition)
    if definition.curve.type ~= 'fibonacci' then return end

    local seq <const> = { 1, 1 }
    for i = 3, definition.max_level do
        seq[i] = seq[i - 1] + seq[i - 2]
    end
    definition._fib_seq = seq
end

-- XP required to advance from `level` to `level + 1`.
-- Always returns at least 1.
---@param  definition  table
---@param  level       integer
---@return             integer
local function CostForLevel(definition, level)
    local curve <const> = definition.curve
    local t     <const> = curve.type

    if t == 'linear' then
        return curve.base

    elseif t == 'exponential' then
        -- True exponential: base * exponent^(level-1). Grows very fast.
        return math.max(1, math.floor(curve.base * curve.exponent ^ (level - 1)))

    elseif t == 'polynomial' then
        -- Polynomial: base * level^exponent. Smoother than exponential.
        return math.max(1, math.floor(curve.base * level ^ curve.exponent))

    elseif t == 'logarithmic' then
        -- Grows slowly: cheap early, diminishing cost increase late.
        -- "Fast early gains" = leveling speed is high early relative to XP spent.
        return math.max(1, math.floor(curve.base * (1 + curve.scale * math.log(level))))

    elseif t == 'stepped' then
        -- Flat cost within tiers of tier_size levels, hard jump at tier boundaries.
        local tier <const> = math.ceil(level / curve.tier_size)
        return math.max(1, math.floor(curve.base * tier))

    elseif t == 'sigmoid' then
        -- S-curve: cheap early, rapidly increasing at midpoint, plateau late.
        local e <const> = math.exp(-curve.scale * (level - curve.midpoint))
        return math.max(1, math.floor(curve.base / (1 + e)))

    elseif t == 'fibonacci' then
        -- Each level costs base * fib(level). Sequence precomputed in PrepareCurve.
        local idx <const> = math.min(level, #definition._fib_seq)
        return math.max(1, math.floor(curve.base * definition._fib_seq[idx]))

    elseif t == 'bell' then
        -- Valley shape: cheapest at peak, more expensive before and after.
        -- cost(N) = base * (1 + scale * ((N - peak) / peak)^2)
        local offset <const> = (level - curve.peak) / curve.peak
        return math.max(1, math.floor(curve.base * (1 + curve.scale * offset * offset)))
    end

    return 1
end

-- XP still needed to reach the next level from the current state.
-- Returns 0 if already at max level.
---@param  definition  table
---@param  level       integer
---@param  xp          integer
---@return             integer
local function XPToNext(definition, level, xp)
    if level >= definition.max_level then return 0 end
    return math.max(0, CostForLevel(definition, level) - xp)
end

-- Dev mode only. Prints a per-level XP cost breakdown to console.
---@param definition table
local function PrintCurveBreakdown(definition)
    local maxLevel <const> = definition.max_level
    local total    = 0
    local costs    = {}

    for lvl = 1, maxLevel - 1 do
        costs[lvl] = CostForLevel(definition, lvl)
        total      = total + costs[lvl]
    end

    print(('[lw-skills-api] %s (%s)'):format(definition.key, definition.registered_by))

    local showFull <const> = maxLevel <= 5

    if showFull then
        for lvl = 1, maxLevel - 1 do
            print(('  %2d → %2d : %10s XP'):format(lvl, lvl + 1, FormatNumber(costs[lvl])))
        end
    else
        print(('  %2d → %2d : %10s XP'):format(1, 2, FormatNumber(costs[1])))
        print(('  %2d → %2d : %10s XP'):format(2, 3, FormatNumber(costs[2])))
        print(('  %2d → %2d : %10s XP'):format(3, 4, FormatNumber(costs[3])))
        print('  ...')
        print(('  %2d → %2d : %10s XP'):format(maxLevel - 1, maxLevel, FormatNumber(costs[maxLevel - 1])))
    end

    print(('  %s'):format(string.rep('─', 32)))
    print(('  Total   : %10s XP'):format(FormatNumber(total)))
end

LWSkills.PrepareCurve       = PrepareCurve
LWSkills.CostForLevel       = CostForLevel
LWSkills.XPToNext           = XPToNext
LWSkills.PrintCurveBreakdown = PrintCurveBreakdown