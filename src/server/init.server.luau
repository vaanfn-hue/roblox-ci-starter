--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)

-- La cartera vive SOLO en el servidor: el cliente nunca decide cuánto dinero tiene.
local wallets: { [Player]: Economy.Wallet } = {}

Players.PlayerAdded:Connect(function(player)
	wallets[player] = Economy.newWallet()
end)

Players.PlayerRemoving:Connect(function(player)
	wallets[player] = nil
end)

print("[Server] listo")
