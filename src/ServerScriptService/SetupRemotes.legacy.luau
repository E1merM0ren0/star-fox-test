-- ============================================================
-- SetupRemotes.lua  (Script — Server)
-- Place inside: ServerScriptService
-- ============================================================
-- Creates all RemoteEvents and RemoteFunctions in
-- ReplicatedStorage > Remotes so every other script can find
-- them via WaitForChild.
-- Run this FIRST — it must execute before any other script
-- tries to access remotes. Set its RunContext to "Server" and
-- ensure it has no dependencies.
-- ============================================================

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ── Ensure the StarFox module folder exists ───────────────────
-- (In Studio, create ReplicatedStorage > StarFox and place
--  MathUtils and GameConfig ModuleScripts inside it manually,
--  or use the model file if provided.)
local sfFolder = ReplicatedStorage:FindFirstChild("StarFox")
if not sfFolder then
	sfFolder      = Instance.new("Folder")
	sfFolder.Name = "StarFox"
	sfFolder.Parent = ReplicatedStorage
	print("[SetupRemotes] Created ReplicatedStorage.StarFox folder")
end

-- ── Create the Remotes folder ────────────────────────────────
local remFolder = ReplicatedStorage:FindFirstChild("Remotes")
if not remFolder then
	remFolder      = Instance.new("Folder")
	remFolder.Name = "Remotes"
	remFolder.Parent = ReplicatedStorage
	print("[SetupRemotes] Created ReplicatedStorage.Remotes folder")
end

-- ── Remote definitions ────────────────────────────────────────
-- Format: { name, class }
-- RemoteFunction = has a return value (client invokes, server handles)
-- RemoteEvent    = fire-and-forget (no return)
local remoteList = {
	-- Client → Server (RemoteEvents fired by LocalScripts)
	{ name = "RF_FireLaser",  class = "RemoteEvent"    },
	{ name = "RF_DropBomb",   class = "RemoteEvent"    },
	{ name = "RF_BarrelRoll", class = "RemoteEvent"    },
	{ name = "RF_Boost",      class = "RemoteEvent"    },
	{ name = "RF_Brake",      class = "RemoteEvent"    },

	-- Server → Client (RemoteEvents fired by Server scripts)
	{ name = "RE_SyncState",  class = "RemoteEvent"    },
	{ name = "RE_TakeDamage", class = "RemoteEvent"    },
	{ name = "RE_StageChange", class = "RemoteEvent"  },
	{ name = "RE_ScoreUpdate", class = "RemoteEvent"  },
}

-- Fix the malformed entry above (copy-paste artifact):
remoteList = {
	{ name = "RF_FireLaser",   class = "RemoteEvent" },
	{ name = "RF_DropBomb",    class = "RemoteEvent" },
	{ name = "RF_BarrelRoll",  class = "RemoteEvent" },
	{ name = "RF_Boost",       class = "RemoteEvent" },
	{ name = "RF_Brake",       class = "RemoteEvent" },
	{ name = "RE_SyncState",   class = "RemoteEvent" },
	{ name = "RE_TakeDamage",  class = "RemoteEvent" },
	{ name = "RE_StageChange", class = "RemoteEvent" },
	{ name = "RE_ScoreUpdate", class = "RemoteEvent" },
}

-- ── Create each remote if it doesn't already exist ───────────
for _, entry in ipairs(remoteList) do
	if not remFolder:FindFirstChild(entry.name) then
		local remote = Instance.new(entry.class)
		remote.Name   = entry.name
		remote.Parent = remFolder
		print("[SetupRemotes] Created " .. entry.class .. ": " .. entry.name)
	end
end

print("[SetupRemotes] All remotes ready.")