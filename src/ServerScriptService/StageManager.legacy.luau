-- ============================================================
-- StageManager.lua  (Script — Server)
-- Place inside: ServerScriptService
-- ============================================================
-- Orchestrates the entire game flow:
--   • Loads stage configs from GameConfig
--   • On-rails: tracks the virtual Z position, triggers waves
--     when the player crosses each wave's Z threshold
--   • All-range: fires waves on timed delays
--   • Spawns bosses at the end of each stage
--   • Switches game mode and broadcasts SyncState to clients
--   • Advances to the next stage when the boss is defeated
-- ============================================================

-- ── Services ─────────────────────────────────────────────────
local RunService        = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local _Players           = game:GetService("Players")

-- ── Module imports ────────────────────────────────────────────
local StarFox   = ReplicatedStorage:WaitForChild("StarFox")
local Config    = require(StarFox:WaitForChild("GameConfig"))
local _MathUtils = require(StarFox:WaitForChild("MathUtils"))
local EnemyAI   = require(script.Parent:FindFirstChild("EnemyAI"))

-- ── Remotes ───────────────────────────────────────────────────
local Remotes      = ReplicatedStorage:WaitForChild("Remotes")
local RE_Sync      = Remotes:WaitForChild(Config.Remotes.SyncState)
local RE_Stage     = Remotes:WaitForChild(Config.Remotes.StageChange)

-- ─────────────────────────────────────────────────────────────
-- Stage state
-- ─────────────────────────────────────────────────────────────
local currentStageIndex = 1          -- Which stage we're on (1-based)
local stageZ            = 0          -- Virtual rail distance in studs
local stageTimer        = 0          -- Elapsed seconds for all-range timed waves
local wavesFired        = {}         -- Tracks which wave indices have been triggered
local bossSpawned       = false
local bossAlive         = false
local stageComplete     = false
local stageTransitioning = false

-- ─────────────────────────────────────────────────────────────
-- broadcastSync  — tell all clients the current game state
-- ─────────────────────────────────────────────────────────────
local function broadcastSync()
	local stage = Config.Stages[currentStageIndex]
	local state = {
		Mode     = stage.Mode,
		StageZ   = stageZ,
		StageName = stage.Name,
		StageIndex = currentStageIndex,
	}
	RE_Sync:FireAllClients(state)
end

-- ─────────────────────────────────────────────────────────────
-- getWaveSpawnOrigin  — where in world space to centre a wave
-- For on-rails: 200 studs ahead of the player on the track
-- For all-range: random position in the arena
-- ─────────────────────────────────────────────────────────────
local function getWaveSpawnOrigin(mode: string): Vector3
	if mode == "OnRails" then
		-- Spawn ahead and slightly above centre
		return Vector3.new(0, 10, -(stageZ + 200))
	else
		-- Scatter around the arena centre
		return Vector3.new(
			math.random(-60, 60),
			10,
			math.random(-60, 60)
		)
	end
end

-- ─────────────────────────────────────────────────────────────
-- spawnBoss  — triggers the end-of-stage boss
-- ─────────────────────────────────────────────────────────────
local function spawnBoss(bossConfig: table, mode: string)
	if bossSpawned then return end
	bossSpawned = true
	bossAlive   = true

	local origin = getWaveSpawnOrigin(mode)

	-- Reuse spawnWave with count=1 using the boss type
	EnemyAI.spawnWave({
		Type      = bossConfig.Type,
		Count     = 1,
		Formation = "Spread",
	}, origin)

	-- Notify clients that a boss has appeared (triggers boss music, etc.)
	RE_Stage:FireAllClients({ Event = "BossSpawn", BossType = bossConfig.Type })

	print("[StageManager] Boss spawned: " .. bossConfig.Type)
end

-- ─────────────────────────────────────────────────────────────
-- checkBossDefeated  — polls enemy count; when the boss wave
-- is gone the stage is cleared.
-- ─────────────────────────────────────────────────────────────
local function checkBossDefeated()
	if not bossAlive then return false end
	-- If all enemies are gone after the boss spawned, boss is dead
	if EnemyAI.getActiveCount() == 0 then
		bossAlive = false
		return true
	end
	return false
end

-- ─────────────────────────────────────────────────────────────
-- advanceStage  — move to the next stage
-- ─────────────────────────────────────────────────────────────
local function advanceStage()
	if stageTransitioning then return end
	stageTransitioning = true

	-- Announce stage clear
	RE_Stage:FireAllClients({ Event = "StageClear", StageIndex = currentStageIndex })
	print("[StageManager] Stage " .. currentStageIndex .. " cleared!")

	-- Wait 5 seconds before loading the next stage
	task.wait(5)

	-- Move to next stage or loop back to start
	currentStageIndex = currentStageIndex + 1
	if currentStageIndex > #Config.Stages then
		currentStageIndex = 1
		RE_Stage:FireAllClients({ Event = "GameClear" })
		print("[StageManager] All stages complete! Looping.")
	end

	-- Reset state for new stage
	stageZ            = 0
	stageTimer        = 0
	wavesFired        = {}
	bossSpawned       = false
	bossAlive         = false
	stageComplete     = false
	stageTransitioning = false

	-- Clear all enemies from the previous stage
	EnemyAI.clearAll()

	-- Tell clients about the new stage
	RE_Stage:FireAllClients({ Event = "StageStart", StageIndex = currentStageIndex })
	broadcastSync()

	print("[StageManager] Starting stage " .. currentStageIndex .. ": " .. Config.Stages[currentStageIndex].Name)
end

-- ─────────────────────────────────────────────────────────────
-- updateOnRails  — advances the virtual rail Z each frame,
-- checks each wave's Z threshold, spawns when passed.
-- ─────────────────────────────────────────────────────────────
local function updateOnRails(dt: number, stage: table)
	-- Advance virtual rail position
	stageZ = stageZ + Config.Ship.RailSpeed * dt

	-- Check each enemy wave
	for i, wave in ipairs(stage.EnemyWaves) do
		if not wavesFired[i] and stageZ >= wave.Z then
			wavesFired[i] = true
			local origin  = getWaveSpawnOrigin("OnRails")
			EnemyAI.spawnWave(wave, origin)
			print("[StageManager] Wave " .. i .. " triggered at Z=" .. math.floor(stageZ))
		end
	end

	-- Check for boss trigger
	if stage.Boss and not bossSpawned and stageZ >= stage.Boss.Z then
		spawnBoss(stage.Boss, "OnRails")
	end

	-- After boss spawns, check if it's been defeated
	if bossSpawned and checkBossDefeated() then
		stageComplete = true
	end

	-- Broadcast sync periodically (every ~0.5 sec handled by timer in main loop)
end

-- ─────────────────────────────────────────────────────────────
-- updateAllRange  — uses elapsed time instead of Z position
-- to trigger waves. Boss triggered after a delay.
-- ─────────────────────────────────────────────────────────────
local function updateAllRange(dt: number, stage: table)
	stageTimer = stageTimer + dt

	-- Check each timed wave
	for i, wave in ipairs(stage.EnemyWaves) do
		if not wavesFired[i] and stageTimer >= wave.Delay then
			wavesFired[i] = true
			local origin  = getWaveSpawnOrigin("AllRange")
			EnemyAI.spawnWave(wave, origin)
			print("[StageManager] AllRange wave " .. i .. " at t=" .. math.floor(stageTimer) .. "s")
		end
	end

	-- Boss trigger
	if stage.Boss and not bossSpawned and stageTimer >= stage.Boss.Delay then
		spawnBoss(stage.Boss, "AllRange")
	end

	-- Check boss defeat
	if bossSpawned and checkBossDefeated() then
		stageComplete = true
	end
end

-- ─────────────────────────────────────────────────────────────
-- Main stage loop
-- ─────────────────────────────────────────────────────────────
local syncBroadcastTimer = 0   -- Throttle sync broadcasts to every 0.5s

EnemyAI.startUpdate()          -- Start enemy AI update loop

-- Announce start of first stage
task.wait(2)                   -- Short delay to let players load in
RE_Stage:FireAllClients({ Event = "StageStart", StageIndex = currentStageIndex })
broadcastSync()
print("[StageManager] Game started. Stage 1: " .. Config.Stages[1].Name)

RunService.Heartbeat:Connect(function(dt)
	-- Don't update during transitions
	if stageTransitioning then return end

	local stage = Config.Stages[currentStageIndex]
	if not stage then return end

	-- Run the correct update function for this stage's mode
	if stage.Mode == "OnRails" then
		updateOnRails(dt, stage)
	elseif stage.Mode == "AllRange" then
		updateAllRange(dt, stage)
	end

	-- Advance to next stage if this one is complete
	if stageComplete then
		stageComplete = false
		task.spawn(advanceStage)   -- Run in separate thread so loop keeps ticking
	end

	-- Throttled sync broadcast to clients
	syncBroadcastTimer = syncBroadcastTimer + dt
	if syncBroadcastTimer >= 0.5 then
		syncBroadcastTimer = 0
		broadcastSync()
	end
end)