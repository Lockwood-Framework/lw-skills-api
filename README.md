# lw-skills-api

Skill definition registry, XP progression, level tracking, unlock resolution, and global boost management for Lockwood RP.

Pure server-side data and logic layer. No gameplay, no client scripts.

**Dependencies:** `lw-db` · `lw-shared` · `lw-characters-api`

---

## Overview

- Skills are defined and registered by consuming resources — this API has no hardcoded skill list.
- All active player skill state is held in-memory. The DB is the persistence layer, not the query layer.
- XP is added via `AddXP`. Everything else (what triggers XP, what unlocks mean, what happens on level-up) belongs to the consuming resource.
- Boosts are global server state — they apply to all players equally and cannot target individuals.

---

## Registering Skills

Define your skills in config, register at the top level of your server script. Never inside an event handler.

```lua
-- server/config.lua
Config.Skills = {
    {
        key     = 'hunting',
        label   = 'Hunting',
        curve   = { type = 'exponential', base = 100, exponent = 1.5 },
        unlocks = {
            [5]  = 'hunting.track_wounded',
            [10] = 'hunting.night_tracking',
            [50] = 'hunting.master_tracker',
        },
    },
}

-- server/main.lua
for _, skill in ipairs(Config.Skills) do
    local ok, err = exports['lw-skills-api']:RegisterSkill(GetCurrentResourceName(), skill)
    if not ok then
        print(('[%s] Failed to register skill: %s'):format(GetCurrentResourceName(), err))
    end
end
```

`max_level` is derived from the highest key in `unlocks` — no separate field. Unlock values are opaque strings; the API stores them and fires events when the corresponding level is reached. What those strings mean is entirely your concern.

### Curve Types

| Type | Parameters | Character |
|---|---|---|
| `linear` | `base` | Flat cost per level. |
| `exponential` | `base`, `exponent` | True exponential — compounds hard at high levels. |
| `polynomial` | `base`, `exponent` | Power curve, smoother than exponential. |
| `logarithmic` | `base`, `scale` | Cheap and slow-growing — fast early leveling, dramatic slowdown late. |
| `stepped` | `base`, `tier_size` | Flat cost within tiers, hard jump at boundaries. |
| `sigmoid` | `base`, `scale`, `midpoint` | Cheap early, rapid ramp at midpoint, plateau late. |
| `fibonacci` | `base` | Costs scale by the Fibonacci sequence. Starts gentle, goes painful. |
| `bell` | `base`, `scale`, `peak` | Valley shape — most expensive at extremes, cheapest at `peak`. |

---

## Adding XP

```lua
-- No thread required. Safe to call from any server event handler.
local ok, err = exports['lw-skills-api']:AddXP(stateId, 'hunting', 25)
```

Pass base amounts only. Active boosts are applied internally before the XP is recorded. Never do boost math in your resource.

At max level `AddXP` is a silent no-op — returns `true`, fires no events.

---

## Listening to Events

```lua
-- XP was added (fires even when a level-up occurred — xp reflects the new level's xp)
AddEventHandler('lw-skills-api:xpGained', function(stateId, skillKey, amount, xp)
    -- amount = boosted XP that was actually added
    -- xp    = XP accumulated toward next level after resolution
end)

-- A level threshold was crossed (fires once per level in normal AddXP flow)
AddEventHandler('lw-skills-api:levelUp', function(stateId, skillKey, newLevel, unlockedLevels)
    -- unlockedLevels = array of level numbers (just newLevel, if it has an unlock entry)
    -- Empty array if this level has no unlock entry.
    for _, lvl in ipairs(unlockedLevels) do
        local definition = exports['lw-skills-api']:GetSkillDefinition(skillKey)
        local unlockKey  = definition and definition.unlocks[lvl]
        if unlockKey then
            -- grant whatever unlockKey means in your resource
        end
    end
end)

-- Character reached max level
AddEventHandler('lw-skills-api:maxLevelReached', function(stateId, skillKey)
    -- award prestige, fire achievement, etc.
end)
```

---

## Reading Skill State

```lua
-- Single skill — returns { level, xp, xpToNext } or nil
local skill = exports['lw-skills-api']:GetSkill(stateId, 'hunting')
if skill then
    print(skill.level, skill.xp, skill.xpToNext)
end

-- Just the level
local level = exports['lw-skills-api']:GetLevel(stateId, 'hunting')

-- All skills for a character — table keyed by skillKey, each { level, xp, xpToNext }
local skills = exports['lw-skills-api']:GetAllSkills(stateId)
```

All skill reads are in-memory during a session. No thread required.

---

## Boosts

Boosts are percentage-based and additive. A 10% and a 5% boost on the same skill stack to 15%. All-skills boosts and skill-specific boosts also stack additively.

Boosts are persisted to DB immediately and survive restarts with remaining duration intact. They always expire — no infinite boosts.

```lua
-- Boost a specific skill by 20% for 60 minutes
-- Must be inside a Citizen.CreateThread
Citizen.CreateThread(function()
    local boostId, err = exports['lw-skills-api']:ActivateBoost('hunting', 20, 60)

    -- Boost all skills by 10% using the default duration (Config.DefaultBoostDuration)
    local globalId, err = exports['lw-skills-api']:ActivateBoost(nil, 10)

    -- Cancel a boost early
    local ok, err = exports['lw-skills-api']:CancelBoost(boostId)

    -- List all active boosts
    local boosts = exports['lw-skills-api']:GetActiveBoosts()
    -- { { id, skillKey, multiplier, expiresAt }, ... }
end)
```

Boost events:

```lua
AddEventHandler('lw-skills-api:boostStarted', function(id, skillKey, multiplier, expiresAt)
    -- skillKey is nil for all-skills boosts
end)

AddEventHandler('lw-skills-api:boostEnded', function(id, skillKey)
    -- fires on expiry or cancellation
end)
```

---

## Exports Reference

### Registration

| Export | Returns | Thread |
|---|---|---|
| `RegisterSkill(resource, data)` | `boolean, string\|nil` | No |
| `GetSkillDefinition(skillKey)` | `table\|nil` | No |
| `GetAllSkillDefinitions()` | `table<string, table>` | No |

### Skill Reads

| Export | Returns | Thread |
|---|---|---|
| `GetSkill(stateId, skillKey)` | `{ level, xp, xpToNext }\|nil` | No |
| `GetAllSkills(stateId)` | `table` | No |
| `GetLevel(stateId, skillKey)` | `integer\|nil` | No |

### XP Writes

| Export | Returns | Thread |
|---|---|---|
| `AddXP(stateId, skillKey, amount)` | `boolean, string\|nil` | No |

### Boost Management

| Export | Returns | Thread |
|---|---|---|
| `ActivateBoost(skillKey, multiplier, duration)` | `string\|nil, string\|nil` | **Yes** |
| `CancelBoost(boostId)` | `boolean, string\|nil` | **Yes** |
| `GetActiveBoosts()` | `table` | No |

`skillKey` on `ActivateBoost` is `nil` to target all skills. `duration` is in real minutes and falls back to `Config.DefaultBoostDuration` if omitted.

---

## Events Reference

| Event | Payload | When |
|---|---|---|
| `lw-skills-api:ready` | — | Migrations run, boosts loaded, save loop started. |
| `lw-skills-api:xpGained` | `stateId, skillKey, amount, xp` | XP was added. |
| `lw-skills-api:levelUp` | `stateId, skillKey, newLevel, unlockedLevels` | Level threshold crossed. |
| `lw-skills-api:maxLevelReached` | `stateId, skillKey` | Character hit max level. |
| `lw-skills-api:boostStarted` | `id, skillKey\|nil, multiplier, expiresAt` | Boost activated. |
| `lw-skills-api:boostEnded` | `id, skillKey\|nil` | Boost expired or cancelled. |

---

## Config

| Key | Default | Notes |
|---|---|---|
| `Config.DevMode` | `false` | Enables registration printout and `/setxplevel`. Never true in prod. |
| `Config.SaveInterval` | `300` | Real seconds between periodic DB saves. |
| `Config.DefaultBoostDuration` | `120` | Real minutes. Used when `ActivateBoost` is called without a duration. |

---

## Dev Mode

When `Config.DevMode = true`, two things are enabled:

**Registration printout** — on each `RegisterSkill` call, a per-level XP cost table is printed to console so you can sanity-check your curve parameters before going to prod.

**`/setxplevel` command** — ACE gated to `lw-dev`.

```
/setxplevel <skillKey> <level> [serverId]
```

Omitting `serverId` targets the player running the command. Required when running from console. Sets the target character to the given level with 0 XP into that level. Fires `levelUp` once (batched) and `maxLevelReached` if applicable.
