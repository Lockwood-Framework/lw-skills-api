Config = {}

-- Enables per-level XP breakdown printout on skill registration and the
-- /setxplevel command. Never true in prod.
Config.DevMode = false

-- Real seconds between periodic DB saves sweeping all connected players.
Config.SaveInterval = 300

-- Real minutes applied as boost duration when ActivateBoost is called
-- without an explicit duration argument.
Config.DefaultBoostDuration = 120