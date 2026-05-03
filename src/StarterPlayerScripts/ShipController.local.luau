-- ============================================================
-- ShipController.lua  (LocalScript)
-- Place inside: StarterPlayerScripts  (or StarterCharacterScripts)
-- ============================================================
-- Handles ALL player input and ship movement on the CLIENT.
-- Sends action remotes to the server for laser / bomb / roll.
-- Moves the ship model locally for responsiveness, then the
-- server reconciles position via SyncState.
	-- ============================================================

-- ── Services ─────────────────────────────────────────────────
local Players         = game:GetService("Players")
local RunService      = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local _TweenService    = game:GetService("TweenService")

-- ── Module imports ────────────────────────────────────────────
local StarFox   = ReplicatedStorage:WaitForChild("StarFox")
local Config    = require(StarFox:WaitForChild("GameConfig"))
local MathUtils = require(StarFox:WaitForChild("MathUtils"))

-- ── Local player & ship references ───────────────────────────
local player  = Players.LocalPlayer
local _char    = player.Character or player.CharacterAdded:Wait()
local shipModel = workspace:WaitForChild("PlayerShip_" .. player.UserId)
local shipRoot  = shipModel:WaitForChild("PrimaryPart")

-- ── Remotes ───────────────────────────────────────────────────
local Remotes    = ReplicatedStorage:WaitForChild("Remotes")
local RF_Laser   = Remotes:WaitForChild(Config.Remotes.FireLaser)
local RF_Bomb    = Remotes:WaitForChild(Config.Remotes.DropBomb)
local RF_Roll    = Remotes:WaitForChild(Config.Remotes.BarrelRoll)
local RF_Boost   = Remotes:WaitForChild(Config.Remotes.Boost)
local RF_Brake   = Remotes:WaitForChild(Config.Remotes.Brake)
local RE_Sync    = Remotes:WaitForChild(Config.Remotes.SyncState)

-- ── Game-mode state (set by server via SyncState) ────────────
local gameMode   = "OnRails"   -- "OnRails" | "AllRange"
local stageZ     = 0           -- Current rail position (studs)

-- ── Input state flags ─────────────────────────────────────────
local isBoosting  = false
local isBraking   = false
local isRolling   = false

-- ── Laser cooldown tracking ───────────────────────────────────
local lastLaserTime = 0

-- ── Camera shake state ────────────────────────────────────────
local shakeOffset = Vector3.new(0, 0, 0)

-- ── Ship tilt (visual banking for turns) ─────────────────────
local currentRoll = 0   -- Current Z-axis roll in radians
local targetRoll  = 0   -- Target roll based on horizontal input

-- ─────────────────────────────────────────────────────────────
-- applyShake
-- Decays the shake vector each frame, returns current offset.
-- Used for camera hit reaction and explosions.
-- ─────────────────────────────────────────────────────────────
local function applyShake(_dt: number): Vector3
	-- Decay toward zero each frame using the config decay rate
	shakeOffset = shakeOffset * Config.Camera.AllRangeShakeDecay
	-- Return clamped shake so it can't fly off screen
	local mag = shakeOffset.Magnitude
	if mag > Config.Camera.MaxShake then
		shakeOffset = shakeOffset * (Config.Camera.MaxShake / mag)
	end
	return shakeOffset
end

-- ─────────────────────────────────────────────────────────────
-- addShake
-- Called externally (damage events etc.) to kick the camera.
-- ─────────────────────────────────────────────────────────────
local function addShake(amount: number)
	-- Add a random direction shake of given magnitude
	shakeOffset = shakeOffset + Vector3.new(
		math.random(-100, 100) / 100 * amount,
		math.random(-100, 100) / 100 * amount,
		0
	)
end

-- ─────────────────────────────────────────────────────────────
-- getInput
-- Reads WASD / arrow keys + gamepad left stick.
-- Returns a table: { x = [-1..1], y = [-1..1] }
-- ─────────────────────────────────────────────────────────────
local function getInput(): { x: number, y: number }
	local x, y = 0, 0

	-- Keyboard horizontal
	if UserInputService:IsKeyDown(Enum.KeyCode.A) or
		UserInputService:IsKeyDown(Enum.KeyCode.Left) then
		x = x - 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) or
		UserInputService:IsKeyDown(Enum.KeyCode.Right) then
		x = x + 1
	end

	-- Keyboard vertical
	if UserInputService:IsKeyDown(Enum.KeyCode.W) or
		UserInputService:IsKeyDown(Enum.KeyCode.Up) then
		y = y + 1
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) or
		UserInputService:IsKeyDown(Enum.KeyCode.Down) then
		y = y - 1
	end

	-- Gamepad left stick (overrides keyboard if significant)
	local _gp = UserInputService:GetConnectedGamepads()
	if #_gp > 0 then
		local stick = UserInputService:GetGamepadState(_gp[1])
		for _, state in ipairs(stick) do
			if state.KeyCode == Enum.KeyCode.Thumbstick1 then
				if math.abs(state.Position.X) > 0.15 then
					x = state.Position.X
				end
				if math.abs(state.Position.Y) > 0.15 then
					y = state.Position.Y
				end
			end
		end
	end

	-- Clamp to [-1, 1]
	x = MathUtils.clamp(x, -1, 1)
	y = MathUtils.clamp(y, -1, 1)
	return { x = x, y = y }
end

-- ─────────────────────────────────────────────────────────────
-- updateOnRails  (called every Heartbeat frame in rail mode)
-- The stage scrolls automatically; player steers left/right/up/down.
-- Ship stays within a rectangular "tunnel" boundary.
-- ─────────────────────────────────────────────────────────────
local RAIL_BOUNDS_X = 40   -- Max studs left / right of centre
local RAIL_BOUNDS_Y = 25   -- Max studs up / down from centre
local RAIL_CENTRE_Y = 10   -- World Y of the rail centreline

local function updateOnRails(_dt: number)
	local input = getInput()

	-- Current ship world position
	local pos = shipRoot.Position

	-- Horizontal & vertical move speed (studs/sec)
	local lateralSpeed = 45
	local vertSpeed    = 30

	-- Compute new position from input
	local newX = pos.X + input.x * lateralSpeed * _dt
	local newY = pos.Y + input.y * vertSpeed    * _dt

	-- Clamp within the rail tunnel bounds
	newX = MathUtils.clamp(newX, -RAIL_BOUNDS_X, RAIL_BOUNDS_X)
	newY = MathUtils.clamp(newY, RAIL_CENTRE_Y - RAIL_BOUNDS_Y, RAIL_CENTRE_Y + RAIL_BOUNDS_Y)

	-- Advance Z forward (stage scrolls toward us)
	stageZ = stageZ + Config.Ship.RailSpeed * _dt
	local newZ = pos.Z    -- Z is fixed in rail mode (stage moves, not ship)

	-- Visual banking — tilt ship on Z-axis proportional to horizontal input
	targetRoll  = -input.x * math.rad(30)  -- Max 30 degree bank
	currentRoll = MathUtils.lerp(currentRoll, targetRoll, _dt * 6)

	-- Build new CFrame
	local newCF = CFrame.new(newX, newY, newZ)
		* CFrame.Angles(0, 0, currentRoll)
		* CFrame.Angles(-input.y * math.rad(10), 0, 0)  -- Pitch tilt

	-- Apply to ship model
	shipModel:SetPrimaryPartCFrame(newCF)
end

-- ─────────────────────────────────────────────────────────────
-- updateAllRange  (called every Heartbeat frame in all-range mode)
-- Full 3-D freedom: pitch, yaw, roll, boost, brake.
-- ─────────────────────────────────────────────────────────────
local function updateAllRange(_dt: number)
	local input = getInput()

	-- Determine current speed based on boost / brake
	local speed = Config.Ship.AllRangeSpeed
	if isBoosting then
		speed = speed * Config.Ship.BoostMultiplier
	end
	if isBraking then
		speed = speed * Config.Ship.BrakeMultiplier
	end

	local cf = shipRoot.CFrame

	-- Pitch: W/S tilts nose up / down
	local pitchDelta = -input.y * Config.Ship.AllRangeTurnRate * _dt

	-- Yaw: A/D steers left / right
	local yawDelta = -input.x * Config.Ship.AllRangeTurnRate * _dt

	-- Visual Z-roll while turning (banking effect)
	targetRoll  = -input.x * math.rad(25)
	currentRoll = MathUtils.lerp(currentRoll, targetRoll, _dt * 5)

	-- Build rotation delta
	local rotation = CFrame.Angles(pitchDelta, yawDelta, 0)

	-- Move forward along the ship's look vector
	local forwardVec = cf.LookVector   -- Already unit vector from Roblox
	local newPos = cf.Position + forwardVec * speed * _dt

	-- Compose new CFrame: move + rotate + visual roll
	local newCF = CFrame.new(newPos)
		* (cf - cf.Position)   -- Carry existing rotation
		* rotation
		* CFrame.Angles(0, 0, currentRoll)

	-- Apply to ship model
	shipModel:SetPrimaryPartCFrame(newCF)
end

-- ─────────────────────────────────────────────────────────────
-- updateCamera  (called every RenderStepped for smoothness)
-- Uses MathUtils.normaliseV3 (which calls fastInvSqrt) to
-- compute the camera look direction as a proper unit vector.
-- ─────────────────────────────────────────────────────────────
local camera = workspace.CurrentCamera

local function updateCamera(dt: number)
	local cf = shipRoot.CFrame

	-- Choose offset based on mode
	local offset = (gameMode == "OnRails")
		and Config.Camera.RailOffset
		or  Config.Camera.AllRangeOffset

	local lerpSpeed = (gameMode == "OnRails")
		and Config.Camera.RailLerpSpeed
		or  Config.Camera.AllRangeLerpSpeed

	-- Target camera position = ship position + offset (in world space)
	local targetPos = cf.Position + cf:VectorToWorldSpace(offset)

	-- Where the camera looks: slightly ahead of the ship
	local lookDir
	if gameMode == "OnRails" then
		-- Look at a fixed world-space point ahead on the rail
		lookDir = cf:VectorToWorldSpace(Config.Camera.RailLookAhead) + cf.Position
	else
		-- In all-range: look at ship's nose + small ahead offset
		lookDir = cf.Position + cf.LookVector * 30
	end

	-- Smooth lerp current camera position toward target
	local currentPos = camera.CFrame.Position
	local t = MathUtils.clamp(lerpSpeed * dt, 0, 1)

	local newCamPos = Vector3.new(
		MathUtils.lerp(currentPos.X, targetPos.X, t),
		MathUtils.lerp(currentPos.Y, targetPos.Y, t),
		MathUtils.lerp(currentPos.Z, targetPos.Z, t)
	)

	-- Apply shake (camera hit reaction)
	local shake = applyShake(dt)
	newCamPos = newCamPos + shake

	-- Build look direction as a unit vector using fastInvSqrt
	local rawDir = lookDir - newCamPos
	local unitDir = MathUtils.normaliseV3(rawDir)

	-- Set camera CFrame so it points from newCamPos toward lookDir
	camera.CFrame = CFrame.lookAt(newCamPos, newCamPos + unitDir)
end

-- ─────────────────────────────────────────────────────────────
-- fireLaser  — sends remote to server, enforces cooldown locally
-- ─────────────────────────────────────────────────────────────
local function fireLaser()
	local now = tick()
	if now - lastLaserTime < Config.Ship.LaserCooldown then return end
	lastLaserTime = now
	RF_Laser:FireServer()   -- Server will spawn the laser bolt
end

-- ─────────────────────────────────────────────────────────────
-- dropBomb  — smart bomb, limited per life
-- ─────────────────────────────────────────────────────────────
local function dropBomb()
	RF_Bomb:FireServer()
end

-- ─────────────────────────────────────────────────────────────
-- barrelRoll  — invincibility + deflect lasers for ~0.5 sec
-- ─────────────────────────────────────────────────────────────
local function barrelRoll()
	if isRolling then return end
	isRolling = true
	RF_Roll:FireServer()

	-- Animate a full 360° roll locally
	local rollTime  = 0.45      -- Seconds for one full roll
	local rollStart = tick()
	local startCF   = shipRoot.CFrame

	-- Tween via a loop (RunService) since TweenService can't do PrimaryPartCFrame
	local rollConn
	rollConn = RunService.Heartbeat:Connect(function(_dt)
		local elapsed = tick() - rollStart
		local t = elapsed / rollTime

		if t >= 1 then
			rollConn:Disconnect()
			isRolling = false
			return
		end

		-- Full 360° spin on Z axis
		local angle = math.rad(360) * t
		shipModel:SetPrimaryPartCFrame(startCF * CFrame.Angles(0, 0, angle))
	end)
end

-- ─────────────────────────────────────────────────────────────
-- Input event wiring
-- ─────────────────────────────────────────────────────────────
UserInputService.InputBegan:Connect(function(input, _gpe)
	if _gpe then return end   -- Ignore if game-processed event (UI focus)

	local kc = input.KeyCode

	-- Fire laser: Space or gamepad right trigger
	if kc == Enum.KeyCode.Space or kc == Enum.KeyCode.ButtonR2 then
		fireLaser()
	end

	-- Drop bomb: B or gamepad X button
	if kc == Enum.KeyCode.B or kc == Enum.KeyCode.ButtonX then
		dropBomb()
	end

	-- Barrel roll: Q / E or gamepad bumpers
	if kc == Enum.KeyCode.Q or kc == Enum.KeyCode.E or kc == Enum.KeyCode.ButtonL1 or kc == Enum.KeyCode.ButtonR1 then
		barrelRoll()
	end

	-- Boost: Left Shift or gamepad L3
	if kc == Enum.KeyCode.LeftShift or kc == Enum.KeyCode.ButtonL3 then
		isBoosting = true
		RF_Boost:FireServer()
	end

	-- Brake: Left Ctrl or gamepad B
	if kc == Enum.KeyCode.LeftControl then
		isBraking = true
		RF_Brake:FireServer()
	end
end)

UserInputService.InputEnded:Connect(function(input, _gpe)
	local kc = input.KeyCode
	if kc == Enum.KeyCode.LeftShift or kc == Enum.KeyCode.ButtonL3 then
		isBoosting = false
	end
	if kc == Enum.KeyCode.LeftControl then
		isBraking = false
	end
end)

-- Held fire: keep firing while space is held
RunService.Heartbeat:Connect(function()
	if UserInputService:IsKeyDown(Enum.KeyCode.Space)
		or UserInputService:IsKeyDown(Enum.KeyCode.ButtonR2) then
		fireLaser()
	end
end)

-- ─────────────────────────────────────────────────────────────
-- SyncState handler — server tells us which mode we're in
-- ─────────────────────────────────────────────────────────────
RE_Sync.OnClientEvent:Connect(function(state)
	gameMode = state.Mode or gameMode
	stageZ   = state.StageZ or stageZ
end)

-- ─────────────────────────────────────────────────────────────
-- Main update loops
-- ─────────────────────────────────────────────────────────────

-- Heartbeat: physics / movement (runs at ~60 Hz)
RunService.Heartbeat:Connect(function(dt)
	if gameMode == "OnRails" then
		updateOnRails(dt)
	elseif gameMode == "AllRange" then
		updateAllRange(dt)
	end
end)

-- RenderStepped: camera (runs before frame render, smoothest for camera)
RunService.RenderStepped:Connect(function(dt)
	updateCamera(dt)
end)

-- ── Expose addShake so damage events can call it ──────────────
return { addShake = addShake }