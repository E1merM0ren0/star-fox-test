-- Server-side entrypoint for Rojo sync
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SharedModule = require(ReplicatedStorage:WaitForChild("SharedModule"))

print("Rojo server script loaded.")
print("Shared message:", SharedModule.getMessage())
