-- ============================================================
-- EnemyAI.lua  (ModuleScript)
-- Place inside: ServerScriptService > StarFoxServer > EnemyAI
-- ============================================================
-- Handles:
--   • Spawning enemies in formations (V, Line, Ring, Spread, Grid)
--   • Each enemy's movement AI (patrol, chase, attack run)
--   • Enemy laser fire toward players
--   • Death effects and score callbacks
-- ============================================================

-- ── Services ─────────────────────────────────────────────────
local RunService        = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local Workspace         = game:GetService("Workspace")

-- ── Module imports ────────────────────────────────────────────
local StarFox   = ReplicatedStorage:WaitForChild("StarFox")
local Config    = require(StarFox:WaitForChild("GameConfig"))
local MathUtils = require(StarFox:WaitForChild("MathUtils"))

local EnemyAI = {}

-- ── Active enemy list (updated each frame) ───────────────────
-- Each entry = { model, state, timer, type, ai }
local activeEnemies = {}

-- ── Enemy laser projectiles ───────────────────────────────────
local enemyProjectiles = {}

-- ─────────────────────────────────────────────────────────────
-- FORMATION OFFSET GENERATORS
-- Each function returns a table of Vector3 local offsets.
-- The spawner places enemies at: spawnOrigin + offset.
-- ─────────────────────────────────────────────────────────────

-- V formation: two diagonal wings fanning outward
local function formationV(count: number): { Vector3 }
	local offsets = {}
	local spacing = 8
	for i = 1, count do
		local side  = (i % 2 == 0) and 1 or -1
		local depth = math.ceil(i / 2)
		-- Alternating left/right, each pair stepping back and outward
		table.insert(offsets, Vector3.new(side * depth * spacing, 0, depth * spacing * 0.6))
	end
	return offsets
end

-- Line formation: evenly spaced horizontal row
local function formationLine(count: number): { Vector3 }
	local offsets = {}
	local spacing = 8
	local startX  = -((count - 1) / 2) * spacing
	for i = 1, count do
		table.insert(offsets, Vector3.new(startX + (i - 1) * spacing, 0, 0))
	end
	return offsets
end

-- Ring formation: enemies arranged in a circle
local function formationRing(count: number): { Vector3 }
	local offsets = {}
	local radius  = 15
	for i = 1, count do
		local angle = (i - 1) / count * math.pi * 2
		table.insert(offsets, Vector3.new(
			math.cos(angle) * radius,
			math.sin(angle) * radius * 0.5,   -- Slight vertical variation
			0
			))
	end
	return offsets
end

-- Spread formation: randomly scattered (good for asteroids)
local function formationSpread(count: number): { Vector3 }
	local offsets = {}
	for i = 1, count do
		table.insert(offsets, Vector3.new(
			math.random(-30, 30),
			math.random(-15, 15),
			math.random(-10, 10)
			))
	end
	return offsets
end

-- Grid formation: rows and columns
local function formationGrid(count: number): { Vector3 }
	local offsets = {}
	local cols    = math.ceil(math.sqrt(count))
	local spacing = 9
	for i = 1, count do
		local col = ((i - 1) % cols)
		local row = math.floor((i - 1) / cols)
		table.insert(offsets, Vector3.new(
			(col - cols / 2) * spacing,
			0,
			row * spacing * 0.8
			))
	end
	return offsets
end

-- Map formation names to their generator functions
local FORMATIONS = {
	V      = formationV,
	Line   = formationLine,
	Ring   = formationRing,
	Spread = formationSpread,
	Grid   = formationGrid,
}

-- ─────────────────────────────────────────────────────────────
-- buildEnemyModel  — creates a minimal enemy Part (replace with
-- a cloned MeshModel from ServerStorage in production)
-- ─────────────────────────────────────────────────────────────
local function buildEnemyModel(enemyType: string, spawnCF: CFrame): Model
	local model = Instance.new("Model")
	model.Name  = enemyType .. "_" .. tostring(math.random(1e6))

	-- Tag so laser-hit detection can find it
	local tag = Instance.new("BoolValue")
	tag.Name   = "EnemyTag"
	tag.Parent = model

	-- Health value (server reads/writes this directly)
	local stats     = Config.Enemies[enemyType] or Config.Enemies.Invader
	local healthVal = Instance.new("IntValue")
	healthVal.Name  = "Health"
	healthVal.Value = stats.Health
	healthVal.Parent = model

	-- Score value
	local scoreVal = Instance.new("IntValue")
	scoreVal.Name  = "ScoreValue"
	scoreVal.Value = stats.ScoreValue
	scoreVal.Parent = model

	-- Body part
	local body = Instance.new("Part")
	body.Name        = "PrimaryPart"
	body.Size        = Vector3.new(4, 2, 5)
	body.BrickColor  = BrickColor.new("Bright red")
	body.Material    = Enum.Material.Metal
	body.Anchored    = true
	body.CanCollide  = true
	body.CFrame      = spawnCF
	body.Parent      = model

	model.PrimaryPart = body

	-- Place in world
	model.Parent = Workspace

	return model
end

-- ─────────────────────────────────────────────────────────────
-- spawnWave  — public function called by StageManager
-- waveConfig = { Z, Type, Count, Formation } (on-rails)
--            = { Delay, Type, Count }         (all-range)
-- origin     = Vector3 spawn centre in world space
-- ─────────────────────────────────────────────────────────────
function EnemyAI.spawnWave(waveConfig: table, origin: Vector3)
	local enemyType   = waveConfig.Type       or "Invader"
	local count       = waveConfig.Count      or 1
	local formName    = waveConfig.Formation  or "Line"
	local stats       = Config.Enemies[enemyType] or Config.Enemies.Invader

	-- Get per-formation offsets
	local formFn  = FORMATIONS[formName] or formationLine
	local offsets = formFn(count)

	for i = 1, count do
		local offset   = offsets[i] or Vector3.new(0, 0, 0)
		local spawnPos = origin + offset
		local spawnCF  = CFrame.new(spawnPos)

		local model = buildEnemyModel(enemyType, spawnCF)

		-- Register in active list with its AI state machine
		table.insert(activeEnemies, {
			model    = model,
			type     = enemyType,
			stats    = stats,
			laserTimer = math.random() * stats.LaserRate,  -- Stagger fire times
			phase    = "patrol",    -- patrol | attack | retreat
			phaseTimer = 0,
			speed    = stats.Speed,
		})
	end
end

-- ─────────────────────────────────────────────────────────────
-- spawnEnemyLaser  — enemy fires toward the nearest player
-- ─────────────────────────────────────────────────────────────
local function spawnEnemyLaser(enemy: table)
	local root = enemy.model and enemy.model.PrimaryPart
	if not root then return end

	-- Find the nearest player ship
	local nearestPlayer = nil
	local nearestDist   = math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. player.UserId)
		if ship and ship.PrimaryPart then
			local dist = (ship.PrimaryPart.Position - root.Position).Magnitude
			if dist < nearestDist then
				nearestDist   = dist
				nearestPlayer = ship
			end
		end
	end

	if not nearestPlayer then return end

	-- Direction from enemy to player, normalised with fastInvSqrt
	local rawDir = nearestPlayer.PrimaryPart.Position - root.Position
	local dir    = MathUtils.normaliseV3(rawDir)

	-- Spawn laser bolt
	local bolt = Instance.new("Part")
	bolt.Name        = "EnemyLaser"
	bolt.Size        = Vector3.new(0.25, 0.25, 2)
	bolt.BrickColor  = BrickColor.new("Bright red")
	bolt.Material    = Enum.Material.Neon
	bolt.CanCollide  = false
	bolt.Anchored    = true
	bolt.CFrame      = CFrame.new(root.Position, root.Position + dir)
	bolt.Parent      = Workspace

	table.insert(enemyProjectiles, {
		part  = bolt,
		dir   = dir,
		born  = tick(),
		speed = 120,
	})
end

-- ─────────────────────────────────────────────────────────────
-- updateEnemyAI  — called every Heartbeat
-- Moves each enemy, runs its state machine, fires lasers.
-- ─────────────────────────────────────────────────────────────
local function updateEnemyAI(dt: number)
	local now = tick()

	for i = #activeEnemies, 1, -1 do
		local enemy = activeEnemies[i]
		local model = enemy.model
		local root  = model and model.PrimaryPart

		-- Remove dead / destroyed enemies
		if not model or not model.Parent or (model:FindFirstChild("Health") and model.Health.Value <= 0) then
			if model and model.Parent then model:Destroy() end
			table.remove(activeEnemies, i)

		else
			-- ── State machine ─────────────────────────────────
			enemy.phaseTimer = enemy.phaseTimer + dt

			if enemy.phase == "patrol" then
				-- Orbit in a gentle sine wave
				local t   = now * 0.8
				local sinY = math.sin(t + i) * 5
				local cosX = math.cos(t * 0.7 + i) * 4
				local newPos = root.Position + Vector3.new(cosX, sinY, -enemy.speed) * dt
				root.CFrame  = CFrame.new(newPos)

				-- Transition to attack when a player is within 150 studs
				for _, player in ipairs(Players:GetPlayers()) do
					local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. player.UserId)
					if ship and ship.PrimaryPart then
						local dist = (ship.PrimaryPart.Position - root.Position).Magnitude
						if dist < 150 then
							enemy.phase     = "attack"
							enemy.phaseTimer = 0
							break
						end
					end
				end

			elseif enemy.phase == "attack" then
				-- Dive toward the nearest player
				local nearest = nil
				local nDist   = math.huge
				for _, player in ipairs(Players:GetPlayers()) do
					local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. player.UserId)
					if ship and ship.PrimaryPart then
						local d = (ship.PrimaryPart.Position - root.Position).Magnitude
						if d < nDist then nDist = d; nearest = ship end
					end
				end
				if nearest then
					local rawDir = nearest.PrimaryPart.Position - root.Position
					local dir    = MathUtils.normaliseV3(rawDir)
					local newPos = root.Position + dir * enemy.speed * 1.5 * dt
					root.CFrame  = CFrame.lookAt(newPos, newPos + dir)
				end

				-- After 3 seconds of attacking, retreat
				if enemy.phaseTimer > 3 then
					enemy.phase     = "retreat"
					enemy.phaseTimer = 0
				end

			elseif enemy.phase == "retreat" then
				-- Fly away, then return to patrol
				local awayDir = MathUtils.normaliseV3(Vector3.new(
					math.sin(i * 1.3), 0.3, 1   -- Away from player (positive Z = away in on-rails)
					))
				local newPos = root.Position + awayDir * enemy.speed * 2 * dt
				root.CFrame  = CFrame.lookAt(newPos, newPos + awayDir)

				-- After 2 seconds retreating, go back to patrol
				if enemy.phaseTimer > 2 then
					enemy.phase     = "patrol"
					enemy.phaseTimer = 0
				end
			end

			-- ── Laser fire ────────────────────────────────────
			if enemy.stats.LaserRate > 0 then
				enemy.laserTimer = enemy.laserTimer - dt
				if enemy.laserTimer <= 0 then
					spawnEnemyLaser(enemy)
					-- Reset timer with slight randomness so enemies don't fire in sync
					enemy.laserTimer = (1 / enemy.stats.LaserRate) * (0.85 + math.random() * 0.3)
				end
			end
		end
	end
end

-- ─────────────────────────────────────────────────────────────
-- updateEnemyProjectiles  — move enemy bolts and check player hits
-- ─────────────────────────────────────────────────────────────
local function updateEnemyProjectiles(dt: number)
	local now = tick()

	for i = #enemyProjectiles, 1, -1 do
		local entry = enemyProjectiles[i]
		local bolt  = entry.part

		-- Lifetime check (2 second max)
		if now - entry.born >= 2 then
			bolt:Destroy()
			table.remove(enemyProjectiles, i)
		else
			-- Move bolt
			local newPos = bolt.Position + entry.dir * entry.speed * dt
			bolt.CFrame  = CFrame.new(newPos, newPos + entry.dir)

			-- Hit check: see if any player ship is within 3 studs
			local hits = Workspace:GetPartBoundsInRadius(newPos, 3)
			for _, hitPart in ipairs(hits) do
				if hitPart.Name == "PrimaryPart" then
					local shipModel = hitPart.Parent
					if shipModel and shipModel.Name:sub(1, 11) == "PlayerShip_" then
						local uid    = tonumber(shipModel.Name:sub(12))
						local player = Players:GetPlayerByUserId(uid)
						if player then
							-- Notify ShipServer to apply damage
							local RE_Damage = game:GetService("ReplicatedStorage")
								:WaitForChild("Remotes")
								:WaitForChild(Config.Remotes.TakeDamage)
							RE_Damage:FireClient(player, 1)
						end
						bolt:Destroy()
						table.remove(enemyProjectiles, i)
						break
					end
				end
			end
		end
	end
end

-- ─────────────────────────────────────────────────────────────
-- Main update loop — connected externally by StageManager
-- ─────────────────────────────────────────────────────────────
function EnemyAI.startUpdate()
	RunService.Heartbeat:Connect(function(dt)
		updateEnemyAI(dt)
		updateEnemyProjectiles(dt)
	end)
end

-- ─────────────────────────────────────────────────────────────
-- clearAll  — called between stages to reset enemy lists
-- ─────────────────────────────────────────────────────────────
function EnemyAI.clearAll()
	for _, enemy in ipairs(activeEnemies) do
		if enemy.model and enemy.model.Parent then
			enemy.model:Destroy()
		end
	end
	activeEnemies = {}

	for _, entry in ipairs(enemyProjectiles) do
		if entry.part and entry.part.Parent then
			entry.part:Destroy()
		end
	end
	enemyProjectiles = {}
end

-- ── Accessor for StageManager ─────────────────────────────────
function EnemyAI.getActiveCount(): number
	return #activeEnemies
end

return EnemyAI