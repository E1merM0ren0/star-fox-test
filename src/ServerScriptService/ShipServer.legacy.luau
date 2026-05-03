-- ============================================================
-- ShipServer.lua  (Script — Server)
-- Place inside: ServerScriptService
-- ============================================================
-- Authoritative server logic:
--   • Receives laser / bomb / roll requests from the client
--   • Spawns projectiles and applies damage
--   • Tracks player health and broadcasts SyncState
--   • Communicates with StageManager to know current mode
-- ============================================================

-- ── Services ─────────────────────────────────────────────────
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace         = game:GetService("Workspace")

-- ── Module imports ────────────────────────────────────────────
local StarFox   = ReplicatedStorage:WaitForChild("StarFox")
local Config    = require(StarFox:WaitForChild("GameConfig"))
local MathUtils = require(StarFox:WaitForChild("MathUtils"))

-- ── Remote references ─────────────────────────────────────────
local Remotes    = ReplicatedStorage:WaitForChild("Remotes")
local RF_Laser   = Remotes:WaitForChild(Config.Remotes.FireLaser)
local RF_Bomb    = Remotes:WaitForChild(Config.Remotes.DropBomb)
local RF_Roll    = Remotes:WaitForChild(Config.Remotes.BarrelRoll)
local RF_Boost   = Remotes:WaitForChild(Config.Remotes.Boost)
local RF_Brake   = Remotes:WaitForChild(Config.Remotes.Brake)
local _RE_Sync    = Remotes:WaitForChild(Config.Remotes.SyncState)
local RE_Damage  = Remotes:WaitForChild(Config.Remotes.TakeDamage)
local RE_Score   = Remotes:WaitForChild(Config.Remotes.ScoreUpdate)

-- ── Per-player state table ────────────────────────────────────
-- playerState[userId] = { health, bombs, score, isRolling, lastLaser }
local playerState = {}

-- ── Track active projectile models so we can clean them up ───
local activeProjectiles = {}

-- ─────────────────────────────────────────────────────────────
-- initPlayer  — called when a player joins
-- ─────────────────────────────────────────────────────────────
local function initPlayer(player: Player)
	playerState[player.UserId] = {
		health    = Config.Ship.MaxHealth,
		bombs     = Config.Ship.BombCount,
		score     = 0,
		isRolling = false,
		lastLaser = 0,
		comboCount= 0,
		comboTimer= 0,
	}

	-- Create the ship model in Workspace for this player
	-- (In practice you'd clone a pre-built Model from ServerStorage)
	local shipFolder = Workspace:FindFirstChild("Ships")
	if not shipFolder then
		shipFolder = Instance.new("Folder")
		shipFolder.Name = "Ships"
		shipFolder.Parent = Workspace
	end

	local shipModel = Instance.new("Model")
	shipModel.Name  = "PlayerShip_" .. player.UserId

	-- PrimaryPart: a small invisible root part
	local root = Instance.new("Part")
	root.Name          = "PrimaryPart"
	root.Size          = Vector3.new(2, 1, 4)
	root.Anchored      = true     -- Server moves it via SetPrimaryPartCFrame
	root.CanCollide    = false
	root.Transparency  = 1        -- Invisible — real mesh is a MeshPart child
	root.CFrame        = CFrame.new(0, 10, 0)
	root.Parent        = shipModel

	shipModel.PrimaryPart = root
	shipModel.Parent       = shipFolder
end

-- ─────────────────────────────────────────────────────────────
-- spawnLaser  — creates a laser bolt Part and moves it each frame
-- ─────────────────────────────────────────────────────────────
local function spawnLaser(player: Player)
	local uid   = player.UserId
	local state = playerState[uid]
	if not state then return end

	-- Enforce server-side cooldown (anti-exploit)
	local now = tick()
	if now - state.lastLaser < Config.Ship.LaserCooldown then return end
	state.lastLaser = now

	-- Get ship position and look direction
	local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. uid)
	if not ship then return end
	local root = ship.PrimaryPart
	if not root then return end

	-- Spawn two laser bolts side-by-side (like Star Fox)
	for _, offset in ipairs({ Vector3.new(-1.2, 0, 0), Vector3.new(1.2, 0, 0) }) do
		local bolt = Instance.new("Part")
		bolt.Name        = "Laser_" .. uid
		bolt.Size        = Vector3.new(0.3, 0.3, 2.5)
		bolt.BrickColor  = BrickColor.new("Bright yellow")
		bolt.Material    = Enum.Material.Neon
		bolt.CanCollide  = false
		bolt.Anchored    = true
		bolt.CFrame      = root.CFrame * CFrame.new(offset)
		bolt.Parent      = Workspace

		-- Normalise the ship's forward direction using fastInvSqrt
		local forwardRaw = root.CFrame.LookVector   -- Already unit, but we normalise
		local forward    = MathUtils.normaliseV3(forwardRaw)

		-- Schedule lifetime cleanup
		local spawnTime  = tick()
		local boltEntry  = { part = bolt, dir = forward, owner = uid, born = spawnTime }
		table.insert(activeProjectiles, boltEntry)
	end
end

-- ─────────────────────────────────────────────────────────────
-- spawnBomb  — smart bomb: sphere of destruction around ship
-- ─────────────────────────────────────────────────────────────
local function spawnBomb(player: Player)
	local uid   = player.UserId
	local state = playerState[uid]
	if not state or state.bombs <= 0 then return end
	state.bombs = state.bombs - 1

	local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. uid)
	if not ship then return end
	local pos = ship.PrimaryPart.Position

	-- Visual explosion sphere (grows then fades)
	local sphere = Instance.new("Part")
	sphere.Shape        = Enum.PartType.Ball
	sphere.Size         = Vector3.new(2, 2, 2)
	sphere.Position     = pos
	sphere.Anchored     = true
	sphere.CanCollide   = false
	sphere.BrickColor   = BrickColor.new("Bright orange")
	sphere.Material     = Enum.Material.Neon
	sphere.Transparency = 0.2
	sphere.Parent       = Workspace

	-- Expand over 0.5 seconds then destroy
	local startTime = tick()
	local radius    = Config.Ship.BombRadius

	local conn
	conn = RunService.Heartbeat:Connect(function()
		local t = (tick() - startTime) / 0.5
		if t >= 1 then
			conn:Disconnect()
			sphere:Destroy()
			return
		end
		local r = radius * t
		sphere.Size        = Vector3.new(r * 2, r * 2, r * 2)
		sphere.Transparency = t   -- Fades out as it expands

		-- Damage any enemy within radius each frame
		for _, obj in ipairs(Workspace:GetDescendants()) do
			if obj:IsA("Model") and obj:FindFirstChild("EnemyTag") then
				local ep = obj:FindFirstChild("PrimaryPart")
				if ep then
					local dist = (ep.Position - pos).Magnitude
					if dist <= r then
						-- Apply bomb damage to enemy (EnemyAI module handles health)
						local healthVal = obj:FindFirstChild("Health")
						if healthVal then
							healthVal.Value = healthVal.Value - Config.Ship.BombDamage
						end
					end
				end
			end
		end
	end)
end

-- ─────────────────────────────────────────────────────────────
-- handleDamage  — called when an enemy laser hits the player
-- Checks if the player is in barrel roll (invincible) first.
-- ─────────────────────────────────────────────────────────────
local function handleDamage(player: Player, amount: number)
	local uid   = player.UserId
	local state = playerState[uid]
	if not state then return end

	-- Barrel roll grants invincibility
	if state.isRolling then return end

	state.health = state.health - amount

	-- Notify client to flash HUD and shake camera
	RE_Damage:FireClient(player, state.health)

	if state.health <= 0 then
		-- Player death: respawn or game over
		state.health = 0
		-- (Respawn logic handled by StageManager)
	end
end

-- ─────────────────────────────────────────────────────────────
-- addScore  — award points with combo multiplier
-- ─────────────────────────────────────────────────────────────
local function addScore(player: Player, baseValue: number)
	local uid   = player.UserId
	local state = playerState[uid]
	if not state then return end

	-- Combo: if we killed something within the combo window, bump multiplier
	local now = tick()
	if now - state.comboTimer < Config.Score.ComboWindow then
		state.comboCount = state.comboCount + 1
	else
		state.comboCount = 1
	end
	state.comboTimer = now

	-- Total score = base * (1 + 0.25 * comboSteps)
	local mult  = 1 + Config.Score.ComboMultiplier * (state.comboCount - 1)
	local total = math.floor(baseValue * mult)
	state.score = state.score + total

	-- Tell client to update the score HUD
	RE_Score:FireClient(player, state.score, state.comboCount)
end

-- ─────────────────────────────────────────────────────────────
-- checkLaserHits  — called every frame, moves bolts and checks
-- for collisions with enemy models.
-- ─────────────────────────────────────────────────────────────
local function checkLaserHits(dt: number)
	local speed     = Config.Ship.LaserSpeed
	local lifetime  = Config.Ship.LaserLifetime
	local now       = tick()

	-- Iterate backwards so we can remove entries safely
	for i = #activeProjectiles, 1, -1 do
		local entry = activeProjectiles[i]
		local bolt  = entry.part

		-- Check lifetime expiry
		if now - entry.born >= lifetime then
			bolt:Destroy()
			table.remove(activeProjectiles, i)
		else
			-- Move bolt forward along its normalised direction
			local newPos = bolt.Position + entry.dir * speed * dt
			bolt.CFrame  = CFrame.new(newPos, newPos + entry.dir)

			-- Overlap check: find parts within 3 studs of bolt tip
			local hits = Workspace:GetPartBoundsInRadius(newPos, 3)
			for _, hitPart in ipairs(hits) do
				local model = hitPart:FindFirstAncestorOfClass("Model")
				if model and model:FindFirstChild("EnemyTag") then
					-- Hit an enemy
					local healthVal = model:FindFirstChild("Health")
					if healthVal then
						healthVal.Value = healthVal.Value - 1
						if healthVal.Value <= 0 then
							-- Enemy killed: award score
							local scoreTag = model:FindFirstChild("ScoreValue")
							local sv = scoreTag and scoreTag.Value or 100
							local owner = Players:GetPlayerByUserId(entry.owner)
							if owner then
								addScore(owner, sv)
							end
							model:Destroy()
						end
					end
					-- Destroy bolt after first hit
					bolt:Destroy()
					table.remove(activeProjectiles, i)
					break
				end
			end
		end
	end
end

-- ─────────────────────────────────────────────────────────────
-- Remote event handlers
-- ─────────────────────────────────────────────────────────────
RF_Laser.OnServerEvent:Connect(function(player)
	spawnLaser(player)
end)

RF_Bomb.OnServerEvent:Connect(function(player)
	spawnBomb(player)
end)

RF_Roll.OnServerEvent:Connect(function(player)
	local state = playerState[player.UserId]
	if not state then return end
	state.isRolling = true
	-- Clear rolling flag after 0.5 seconds
	task.delay(0.5, function()
		state.isRolling = false
	end)
end)

RF_Boost.OnServerEvent:Connect(function(_player)
	-- Server can log / validate boost here if needed
end)

RF_Brake.OnServerEvent:Connect(function(_player)
	-- Server can log / validate brake here if needed
end)

-- ─────────────────────────────────────────────────────────────
-- Player lifecycle
-- ─────────────────────────────────────────────────────────────
Players.PlayerAdded:Connect(initPlayer)

Players.PlayerRemoving:Connect(function(player)
	-- Clean up ship model and state
	local ship = Workspace.Ships:FindFirstChild("PlayerShip_" .. player.UserId)
	if ship then
		ship:Destroy()
	end
	playerState[player.UserId] = nil

	-- Remove any lingering lasers owned by this player
	for i = #activeProjectiles, 1, -1 do
		local entry = activeProjectiles[i]
		if entry.owner == player.UserId then
			entry.part:Destroy()
			table.remove(activeProjectiles, i)
		end
	end
end)

-- ─────────────────────────────────────────────────────────────
-- Main server heartbeat loop
-- ─────────────────────────────────────────────────────────────
RunService.Heartbeat:Connect(function(dt)
	checkLaserHits(dt)
end)

-- ── Expose handleDamage for EnemyAI to call ──────────────────
return { handleDamage = handleDamage, addScore = addScore, playerState = playerState }