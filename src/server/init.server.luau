--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local PlayerStore = require(script.PlayerStore)
local RateLimit = require(script.RateLimit)

local buyUpgradeRemote = ReplicatedStorage.Remotes.BuyUpgrade :: RemoteFunction
local rebirthRemote = ReplicatedStorage.Remotes.Rebirth :: RemoteFunction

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

-- Compras (mejoras y rebirth). El cliente solo PIDE: el servidor comprueba el dinero y el precio
-- con su propia copia de la cartera, así que un cliente modificado no puede hacer trampas.
type BuyResult = { ok: boolean, reason: ("dinero" | "cargando" | "espera")? }

local purchaseLimiter = RateLimit.new(10, 8) -- ráfagas de 10 peticiones, 8/s sostenidas

-- `transform` devuelve la nueva cartera, o nil si no hay dinero suficiente.
local function handlePurchase(player: Player, transform: (Economy.Wallet) -> Economy.Wallet?): BuyResult
	if not purchaseLimiter:allow(player.UserId, os.clock()) then
		return { ok = false, reason = "espera" }
	end
	local profile = PlayerStore.get(player)
	if profile == nil then
		return { ok = false, reason = "cargando" }
	end
	local nextWallet = transform(profile.data.wallet)
	if nextWallet == nil then
		return { ok = false, reason = "dinero" }
	end
	profile.data.wallet = nextWallet
	refreshLeaderstats(player, nextWallet)
	return { ok = true }
end

buyUpgradeRemote.OnServerInvoke = function(player: Player): BuyResult
	return handlePurchase(player, Economy.buyUpgrade)
end

rebirthRemote.OnServerInvoke = function(player: Player): BuyResult
	local result = handlePurchase(player, Economy.rebirth)
	if result.ok then
		local profile = PlayerStore.get(player)
		print(`[Server] {player.Name} hizo rebirth (total: {profile and profile.data.wallet.rebirths})`)
	end
	return result
end

Players.PlayerRemoving:Connect(function(player)
	purchaseLimiter:forget(player.UserId)
end)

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
