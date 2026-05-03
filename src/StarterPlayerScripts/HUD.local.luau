-- ============================================================
-- HUD.lua  (LocalScript)
-- Place inside: StarterPlayerScripts
-- ============================================================
-- Draws and updates the heads-up display:
--   • Shield (health) indicator — wing icons that go red/grey
--   • Score and combo display
--   • Smart bomb count
--   • Stage name and mode badge
--   • Damage flash overlay
--   • Boss health bar (appears when boss spawns)
-- Uses Roblox's ScreenGui / TextLabel / Frame system.
-- ============================================================

-- ── Services ─────────────────────────────────────────────────
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")

-- ── Config ────────────────────────────────────────────────────
local StarFox  = ReplicatedStorage:WaitForChild("StarFox")
local Config   = require(StarFox:WaitForChild("GameConfig"))

-- ── Remotes ───────────────────────────────────────────────────
local Remotes  = ReplicatedStorage:WaitForChild("Remotes")
local RE_Damage = Remotes:WaitForChild(Config.Remotes.TakeDamage)
local RE_Score  = Remotes:WaitForChild(Config.Remotes.ScoreUpdate)
local RE_Stage  = Remotes:WaitForChild(Config.Remotes.StageChange)
local RE_Sync   = Remotes:WaitForChild(Config.Remotes.SyncState)

-- ── Player ref ────────────────────────────────────────────────
local player = Players.LocalPlayer

-- ─────────────────────────────────────────────────────────────
-- buildHUD  — constructs all GUI elements programmatically
-- In a full game you'd build this in Studio; here it's code-only
-- so the script is self-contained.
-- ─────────────────────────────────────────────────────────────
local screenGui = Instance.new("ScreenGui")
screenGui.Name         = "StarFoxHUD"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.Parent       = player.PlayerGui

-- ── Damage flash overlay ──────────────────────────────────────
local flashFrame = Instance.new("Frame")
flashFrame.Size            = UDim2.fromScale(1, 1)
flashFrame.Position        = UDim2.fromOffset(0, 0)
flashFrame.BackgroundColor3 = Color3.fromRGB(255, 0, 0)
flashFrame.BackgroundTransparency = 1   -- Hidden by default
flashFrame.ZIndex          = 10
flashFrame.Parent          = screenGui

-- ── Score display (top-centre) ────────────────────────────────
local scoreLabel = Instance.new("TextLabel")
scoreLabel.Size              = UDim2.fromOffset(300, 50)
scoreLabel.Position          = UDim2.new(0.5, -150, 0, 10)
scoreLabel.BackgroundTransparency = 1
scoreLabel.Text              = "SCORE: 0"
scoreLabel.TextColor3        = Color3.fromRGB(255, 220, 0)
scoreLabel.TextScaled        = true
scoreLabel.Font              = Enum.Font.Bangers
scoreLabel.ZIndex            = 5
scoreLabel.Parent            = screenGui

-- ── Combo label (just below score) ───────────────────────────
local comboLabel = Instance.new("TextLabel")
comboLabel.Size              = UDim2.fromOffset(200, 35)
comboLabel.Position          = UDim2.new(0.5, -100, 0, 60)
comboLabel.BackgroundTransparency = 1
comboLabel.Text              = ""
comboLabel.TextColor3        = Color3.fromRGB(255, 120, 0)
comboLabel.TextScaled        = true
comboLabel.Font              = Enum.Font.Bangers
comboLabel.ZIndex            = 5
comboLabel.Parent            = screenGui

-- ── Shield display (bottom-left) — 3 shield icons ────────────
local shieldFrame = Instance.new("Frame")
shieldFrame.Size              = UDim2.fromOffset(120, 40)
shieldFrame.Position          = UDim2.new(0, 15, 1, -60)
shieldFrame.BackgroundTransparency = 1
shieldFrame.Parent            = screenGui

local shieldIcons = {}
for i = 1, Config.Ship.MaxHealth do
	local icon = Instance.new("TextLabel")
	icon.Size              = UDim2.fromOffset(30, 35)
	icon.Position          = UDim2.fromOffset((i - 1) * 35, 0)
	icon.BackgroundTransparency = 1
	icon.Text              = "❤"          -- Heart / shield icon
	icon.TextColor3        = Color3.fromRGB(0, 200, 255)
	icon.TextScaled        = true
	icon.ZIndex            = 5
	icon.Parent            = shieldFrame
	shieldIcons[i]         = icon
end

-- ── Bomb counter (bottom-left, above shield) ──────────────────
local bombLabel = Instance.new("TextLabel")
bombLabel.Size              = UDim2.fromOffset(150, 35)
bombLabel.Position          = UDim2.new(0, 15, 1, -100)
bombLabel.BackgroundTransparency = 1
bombLabel.Text              = "💣 x" .. Config.Ship.BombCount
bombLabel.TextColor3        = Color3.fromRGB(200, 255, 100)
bombLabel.TextScaled        = true
bombLabel.Font              = Enum.Font.Bangers
bombLabel.ZIndex            = 5
bombLabel.Parent            = screenGui

-- ── Stage name badge (top-left) ───────────────────────────────
local stageLabel = Instance.new("TextLabel")
stageLabel.Size              = UDim2.fromOffset(220, 40)
stageLabel.Position          = UDim2.fromOffset(10, 10)
stageLabel.BackgroundTransparency = 1
stageLabel.Text              = "CORNERIA"
stageLabel.TextColor3        = Color3.fromRGB(255, 255, 255)
stageLabel.TextScaled        = true
stageLabel.Font              = Enum.Font.Bangers
stageLabel.ZIndex            = 5
stageLabel.Parent            = screenGui

-- ── Mode badge (top-left, below stage name) ───────────────────
local modeLabel = Instance.new("TextLabel")
modeLabel.Size              = UDim2.fromOffset(150, 28)
modeLabel.Position          = UDim2.fromOffset(10, 52)
modeLabel.BackgroundTransparency = 1
modeLabel.Text              = "ON-RAILS"
modeLabel.TextColor3        = Color3.fromRGB(100, 200, 255)
modeLabel.TextScaled        = true
modeLabel.Font              = Enum.Font.Bangers
modeLabel.ZIndex            = 5
modeLabel.Parent            = screenGui

-- ── Boss health bar (bottom-centre, hidden until boss spawns) ─
local bossBarFrame = Instance.new("Frame")
bossBarFrame.Size              = UDim2.fromOffset(500, 28)
bossBarFrame.Position          = UDim2.new(0.5, -250, 1, -45)
bossBarFrame.BackgroundColor3  = Color3.fromRGB(30, 30, 30)
bossBarFrame.BorderColor3      = Color3.fromRGB(255, 0, 0)
bossBarFrame.Visible           = false
bossBarFrame.ZIndex            = 5
bossBarFrame.Parent            = screenGui

local bossBarFill = Instance.new("Frame")
bossBarFill.Size               = UDim2.fromScale(1, 1)
bossBarFill.BackgroundColor3   = Color3.fromRGB(255, 30, 30)
bossBarFill.ZIndex             = 6
bossBarFill.Parent             = bossBarFrame

local bossNameLabel = Instance.new("TextLabel")
bossNameLabel.Size              = UDim2.fromScale(1, 1)
bossNameLabel.BackgroundTransparency = 1
bossNameLabel.Text              = "BOSS"
bossNameLabel.TextColor3        = Color3.fromRGB(255, 255, 255)
bossNameLabel.TextScaled        = true
bossNameLabel.Font              = Enum.Font.Bangers
bossNameLabel.ZIndex            = 7
bossNameLabel.Parent            = bossBarFrame

-- ── Message label (centre screen — "STAGE CLEAR", etc.) ───────
local messageLabel = Instance.new("TextLabel")
messageLabel.Size              = UDim2.fromOffset(600, 80)
messageLabel.Position          = UDim2.new(0.5, -300, 0.35, 0)
messageLabel.BackgroundTransparency = 1
messageLabel.Text              = ""
messageLabel.TextColor3        = Color3.fromRGB(255, 220, 0)
messageLabel.TextScaled        = true
messageLabel.Font              = Enum.Font.Bangers
messageLabel.ZIndex            = 8
messageLabel.Parent            = screenGui

-- ─────────────────────────────────────────────────────────────
-- Helper: show a temporary centre message then fade it out
-- ─────────────────────────────────────────────────────────────
local function showMessage(text: string, duration: number)
	messageLabel.Text         = text
	messageLabel.TextTransparency = 0

	-- Fade out after duration seconds
	task.delay(duration, function()
		TweenService:Create(messageLabel,
			TweenInfo.new(0.6, Enum.EasingStyle.Linear),
			{ TextTransparency = 1 }
		):Play()
	end)
end

-- ─────────────────────────────────────────────────────────────
-- updateShieldIcons  — grey out icons for lost shields
-- ─────────────────────────────────────────────────────────────
local function updateShieldIcons(health: number)
	for i, icon in ipairs(shieldIcons) do
		if i <= health then
			icon.TextColor3 = Color3.fromRGB(0, 200, 255)   -- Active: bright blue
		else
			icon.TextColor3 = Color3.fromRGB(80, 80, 80)    -- Lost: dark grey
		end
	end
end

-- ─────────────────────────────────────────────────────────────
-- triggerDamageFlash  — red screen flash on taking damage
-- ─────────────────────────────────────────────────────────────
local function triggerDamageFlash()
	flashFrame.BackgroundTransparency = 0.4   -- Show red
	TweenService:Create(flashFrame,
		TweenInfo.new(0.35, Enum.EasingStyle.Linear),
		{ BackgroundTransparency = 1 }
	):Play()
end

-- ─────────────────────────────────────────────────────────────
-- Remote event handlers
-- ─────────────────────────────────────────────────────────────

-- Damage: update health display and flash screen
RE_Damage.OnClientEvent:Connect(function(newHealth: number)
	updateShieldIcons(newHealth)
	triggerDamageFlash()
	if newHealth <= 0 then
		showMessage("GAME OVER", 4)
	end
end)

-- Score update: refresh score and combo display
RE_Score.OnClientEvent:Connect(function(newScore: number, combo: number)
	scoreLabel.Text = "SCORE: " .. tostring(newScore)

	if combo > 1 then
		comboLabel.Text = combo .. "x COMBO!"
		-- Pop animation on combo label
		comboLabel.TextSize = 28
		TweenService:Create(comboLabel,
			TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ TextSize = 20 }
		):Play()
	else
		comboLabel.Text = ""
	end
end)

-- SyncState: update stage name and mode badge
RE_Sync.OnClientEvent:Connect(function(state)
	if state.StageName then
		stageLabel.Text = state.StageName:upper()
	end
	if state.Mode then
		modeLabel.Text = (state.Mode == "OnRails") and "ON-RAILS" or "ALL-RANGE"
	end
end)

-- Stage events: boss spawn, stage clear, game clear
RE_Stage.OnClientEvent:Connect(function(event)
	if event.Event == "BossSpawn" then
		bossBarFrame.Visible = true
		bossNameLabel.Text   = (event.BossType or "BOSS"):upper()
		showMessage("BOSS INCOMING!", 3)

	elseif event.Event == "StageClear" then
		bossBarFrame.Visible = false
		showMessage("STAGE CLEAR!", 4)

	elseif event.Event == "GameClear" then
		showMessage("YOU SAVED THE LYLAT SYSTEM!", 6)

	elseif event.Event == "StageStart" then
		local stage = Config.Stages[event.StageIndex]
		if stage then
			showMessage(stage.Name:upper(), 3)
		end
	end
end)

-- ─────────────────────────────────────────────────────────────
-- Initialise display with full health
-- ─────────────────────────────────────────────────────────────
updateShieldIcons(Config.Ship.MaxHealth)
showMessage("CORNERIA", 3)