-- ============================================================
-- GameConfig.lua  (ModuleScript)
-- Place inside: ReplicatedStorage > StarFox > GameConfig
-- ============================================================
-- Central config table for every tunable value in the game.
-- Change values here; all other scripts read from this module.
-- ============================================================

local GameConfig = {}

-- ── Player ship stats ────────────────────────────────────────
GameConfig.Ship = {
	MaxHealth       = 3,          -- Lives (shield units)
	LaserCooldown   = 0.15,       -- Seconds between shots
	LaserSpeed      = 300,        -- Studs/sec for laser bolt
	LaserLifetime   = 2.5,        -- Seconds before bolt despawns
	BombCount       = 3,          -- Smart bombs per life
	BombRadius      = 40,         -- Explosion radius in studs
	BombDamage      = 999,        -- Damage applied within radius

	-- On-rails speed (auto-scrolling forward velocity)
	RailSpeed       = 60,         -- Studs/sec the stage scrolls

	-- All-range mode movement
	AllRangeSpeed   = 80,         -- Base forward speed
	AllRangeTurnRate = 2.5,       -- Radians/sec barrel roll etc.
	BoostMultiplier = 1.75,       -- Speed multiplier when boosting
	BrakeMultiplier = 0.4,        -- Speed multiplier when braking
}

-- ── Camera settings ──────────────────────────────────────────
GameConfig.Camera = {
	-- On-rails: fixed offset behind & above ship
	RailOffset      = Vector3.new(0, 6, 22),
	RailLookAhead   = Vector3.new(0, 0, -80),  -- Where camera looks (local space)
	RailLerpSpeed   = 8,          -- How fast camera follows ship (per sec)

	-- All-range: orbits freely
	AllRangeOffset  = Vector3.new(0, 8, 28),
	AllRangeLerpSpeed = 5,
	AllRangeShakeDecay = 0.85,    -- Multiplier applied each frame to shake
	MaxShake        = 1.2,        -- Max shake offset in studs
}

-- ── Stage / level definitions ────────────────────────────────
-- Each stage entry drives the StageManager.
GameConfig.Stages = {
	{
		Name        = "Corneria",
		Mode        = "OnRails",   -- "OnRails" | "AllRange"
		SkyboxId    = 0,           -- Asset ID (0 = default)
		Length      = 2000,        -- Studs of track
		EnemyWaves  = {            -- List of wave configs
			{ Z = 200,  Type = "Invader",  Count = 4, Formation = "V"     },
			{ Z = 500,  Type = "Invader",  Count = 6, Formation = "Line"  },
			{ Z = 900,  Type = "Tank",     Count = 2, Formation = "Spread"},
			{ Z = 1400, Type = "Invader",  Count = 8, Formation = "Ring"  },
		},
		Boss = { Z = 1900, Type = "GreatFox" },
	},
	{
		Name        = "Meteo",
		Mode        = "OnRails",
		SkyboxId    = 0,
		Length      = 2500,
		EnemyWaves  = {
			{ Z = 300,  Type = "Invader",  Count = 5, Formation = "V"    },
			{ Z = 700,  Type = "Invader",  Count = 8, Formation = "Ring" },
			{ Z = 1200, Type = "Invader",  Count = 10, Formation = "Grid"},
			{ Z = 1800, Type = "Turret",   Count = 4, Formation = "Spread"},
		},
		Boss = { Z = 2400, Type = "Meteo" },
	},
	{
		Name        = "Venom",
		Mode        = "AllRange",
		SkyboxId    = 0,
		Length      = 0,           -- Unused in AllRange
		EnemyWaves  = {
			{ Delay = 2,  Type = "Invader", Count = 6  },
			{ Delay = 15, Type = "Tank",    Count = 3  },
			{ Delay = 30, Type = "Invader", Count = 10 },
		},
		Boss = { Delay = 60, Type = "Andross" },
	},
}

-- ── Enemy stats ──────────────────────────────────────────────
GameConfig.Enemies = {
	Invader  = { Health = 1,  Speed = 30,  ScoreValue = 100, LaserRate = 0 },
	Tank     = { Health = 3,  Speed = 10,  ScoreValue = 300, LaserRate = 2 },
	Turret   = { Health = 2,  Speed = 0,   ScoreValue = 200, LaserRate = 1.5 },
	GreatFox = { Health = 30, Speed = 20,  ScoreValue = 5000, LaserRate = 0.8 },
	Meteo    = { Health = 50, Speed = 15,  ScoreValue = 8000, LaserRate = 1.2 },
	Andross  = { Health = 100,Speed = 5,   ScoreValue = 20000,LaserRate = 0.6 },
}

-- ── Scoring ──────────────────────────────────────────────────
GameConfig.Score = {
	HitBonus        = 10,         -- Bonus per non-kill hit
	ComboWindow     = 2,          -- Seconds to sustain a combo
	ComboMultiplier = 0.25,       -- Score multiplier added per combo step
}

-- ── Audio IDs ────────────────────────────────────────────────
-- Replace 0s with real Roblox audio asset IDs.
GameConfig.Audio = {
	LaserFire   = 0,
	Explosion   = 0,
	BossMusic   = 0,
	StageMusic  = 0,
	ShieldHit   = 0,
	BombDrop    = 0,
	BarrelRoll  = 0,
	VoiceDoABarrelRoll = 0,
}

-- ── Networking remote names ───────────────────────────────────
-- RemoteEvents and RemoteFunctions stored in ReplicatedStorage.
GameConfig.Remotes = {
	FireLaser    = "RF_FireLaser",
	DropBomb     = "RF_DropBomb",
	BarrelRoll   = "RF_BarrelRoll",
	Boost        = "RF_Boost",
	Brake        = "RF_Brake",
	SyncState    = "RE_SyncState",
	TakeDamage   = "RE_TakeDamage",
	StageChange  = "RE_StageChange",
	ScoreUpdate  = "RE_ScoreUpdate",
}

return GameConfig