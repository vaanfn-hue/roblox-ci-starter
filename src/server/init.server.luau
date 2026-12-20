--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local PlayerStore = require(script.PlayerStore)

-- La cartera vive SOLO en el servidor: el cliente nunca decide cuánto dinero tiene.

local function createLeaderstats(player: Player): Folder
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	for _, name in { "Coins", "Upgrades", "Rebirths" } do
		local value = Instance.new("IntValue")
		value.Name = name
		value.Parent = folder
	end
	folder.Parent = player
	return folder
end

local function refreshLeaderstats(player: Player, wallet: Economy.Wallet)
	local folder = player:FindFirstChild("leaderstats")
	if folder == nil then
		return
	end
	(folder:FindFirstChild("Coins") :: IntValue).Value = wallet.coins;
	(folder:FindFirstChild("Upgrades") :: IntValue).Value = wallet.upgrades;
	(folder:FindFirstChild("Rebirths") :: IntValue).Value = wallet.rebirths
end

PlayerStore.start({
	onLoaded = function(player, profile, secondsAway)
		-- Ganancias offline: calculadas en el servidor con la hora del último guardado.
		local before = profile.data.wallet.coins
		profile.data.wallet = Economy.offlineEarnings(profile.data.wallet, secondsAway)
		local earned = profile.data.wallet.coins - before
		if earned > 0 then
			print(`[Server] {player.Name} estuvo fuera {math.floor(secondsAway / 60)} min y ganó {earned} monedas`)
		end

		createLeaderstats(player)
		refreshLeaderstats(player, profile.data.wallet)
	end,
})

-- Ingresos pasivos cada segundo para los jugadores con datos cargados.
task.spawn(function()
	while true do
		task.wait(1)
		for player, profile in PlayerStore.each() do
			local wallet = profile.data.wallet
			profile.data.wallet = Economy.earn(wallet, Economy.baseIncomePerSecond(wallet))
			refreshLeaderstats(player, profile.data.wallet)
		end
	end
end)

print("[Server] listo")
