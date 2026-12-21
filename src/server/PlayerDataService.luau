--!strict
-- PlayerDataService: punto único para que los sistemas de juego lean y cambien la cartera del jugador.
-- NO es un segundo sistema de guardado: los datos viven en PlayerStore (DataStore con bloqueo de sesión,
-- reintentos y autoguardado) y su formato en SaveData. Aquí solo se juntan esas piezas con los
-- leaderstats, para que cada cambio de monedas quede en el perfil (que es lo que se guarda) y se vea.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Pets = require(ReplicatedStorage.Shared.Pets)
local PlayerStore = require(script.Parent.PlayerStore)

local PlayerDataService = {}

function PlayerDataService.get(player: Player): PlayerStore.Profile?
	return PlayerStore.get(player)
end

function PlayerDataService.createLeaderstats(player: Player): Folder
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

function PlayerDataService.refreshLeaderstats(player: Player, wallet: Economy.Wallet)
	local folder = player:FindFirstChild("leaderstats")
	if folder == nil then
		return
	end
	(folder:FindFirstChild("Coins") :: IntValue).Value = wallet.coins;
	(folder:FindFirstChild("Upgrades") :: IntValue).Value = wallet.upgrades;
	(folder:FindFirstChild("Rebirths") :: IntValue).Value = wallet.rebirths
end

-- Ingresos por segundo base del jugador con sus mascotas (sin el bonus de zona, que depende de dónde
-- esté), antes del multiplicador de rebirth. nil si sus datos aún no están cargados.
function PlayerDataService.incomePerSecond(player: Player): number?
	local profile = PlayerStore.get(player)
	if profile == nil then
		return nil
	end
	return Economy.baseIncomePerSecond(profile.data.wallet) * Pets.multiplier(profile.data.pets)
end

-- Suma monedas base (Economy.earn aplica el multiplicador de rebirth) y devuelve las que se han
-- pagado de verdad, o nil si los datos no están cargados. Queda en el perfil: se guarda con él.
function PlayerDataService.addCoins(player: Player, amount: number): number?
	local profile = PlayerStore.get(player)
	if profile == nil or amount < 0 or amount ~= amount then
		return nil
	end
	local before = profile.data.wallet.coins
	profile.data.wallet = Economy.earn(profile.data.wallet, amount)
	PlayerDataService.refreshLeaderstats(player, profile.data.wallet)
	return profile.data.wallet.coins - before
end

return PlayerDataService
