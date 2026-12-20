--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Pets = require(ReplicatedStorage.Shared.Pets)
local PlayerStore = require(script.PlayerStore)
local RateLimit = require(script.RateLimit)

local buyUpgradeRemote = ReplicatedStorage.Remotes.BuyUpgrade :: RemoteFunction
local rebirthRemote = ReplicatedStorage.Remotes.Rebirth :: RemoteFunction
local petsRemote = ReplicatedStorage.Remotes.Pets :: RemoteFunction

-- La cartera y las mascotas viven SOLO en el servidor: el cliente nunca decide qué tiene.

local rng = Random.new()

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

-- Atributos que leen los clientes: el multiplicador (para mostrar ingresos reales) y qué
-- mascotas lleva equipadas (para dibujarlas siguiéndole; lo ven todos los jugadores).
local function refreshPetMultiplier(player: Player, pets: Pets.State)
	player:SetAttribute("PetMultiplier", Pets.multiplier(pets))
	player:SetAttribute("EquippedPets", Pets.encodeEquipped(pets))
end

PlayerStore.start({
	onLoaded = function(player, profile, secondsAway)
		-- Las mascotas se validan aquí (SaveData solo guarda el bloque tal cual).
		local pets, repaired = Pets.sanitize(profile.data.pets)
		profile.data.pets = pets
		if repaired then
			warn(`[Server] mascotas de {player.Name} reparadas al cargar`)
		end

		-- Ganancias offline: calculadas en el servidor con la hora del último guardado.
		local before = profile.data.wallet.coins
		profile.data.wallet = Economy.offlineEarnings(profile.data.wallet, secondsAway, Pets.multiplier(pets))
		local earned = profile.data.wallet.coins - before
		if earned > 0 then
			print(`[Server] {player.Name} estuvo fuera {math.floor(secondsAway / 60)} min y ganó {earned} monedas`)
		end

		createLeaderstats(player)
		refreshLeaderstats(player, profile.data.wallet)
		refreshPetMultiplier(player, pets)
	end,
})

-- ===== Compras (mejoras y rebirth) =====
-- El cliente solo PIDE: el servidor comprueba el dinero y el precio con su propia copia
-- de la cartera, así que un cliente modificado no puede hacer trampas.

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

-- ===== Mascotas =====
-- Un solo remoto con una acción: "get", "hatch", "equip", "unequip", "release" o "best".
-- Cada respuesta lleva el estado completo, así el cliente siempre muestra lo que dice el servidor.

type PetsResult = {
	ok: boolean,
	reason: string?,
	state: Pets.State?,
	pet: Pets.Pet?,
	eggPrice: number?,
}

local function petsResponse(ok: boolean, reason: string?, pets: Pets.State?, pet: Pets.Pet?): PetsResult
	return {
		ok = ok,
		reason = reason,
		state = pets,
		pet = pet,
		eggPrice = if pets then Pets.eggPrice(pets) else nil,
	}
end

petsRemote.OnServerInvoke = function(player: Player, action: any, petId: any): PetsResult
	if type(action) ~= "string" then
		return petsResponse(false, "accion")
	end
	if action ~= "get" and not purchaseLimiter:allow(player.UserId, os.clock()) then
		return petsResponse(false, "espera")
	end
	local profile = PlayerStore.get(player)
	if profile == nil then
		return petsResponse(false, "cargando")
	end
	local pets: Pets.State = profile.data.pets

	-- Los ids vienen del cliente: solo se aceptan enteros (Pets comprueba además que sean suyos).
	local validId = type(petId) == "number" and petId == petId and petId % 1 == 0

	local nextPets: Pets.State?, reason: string?, pet: Pets.Pet? = nil, nil, nil
	if action == "get" then
		return petsResponse(true, nil, pets)
	elseif action == "hatch" then
		local price = Pets.eggPrice(pets)
		local nextWallet = Economy.buy(profile.data.wallet, price)
		if nextWallet == nil then
			return petsResponse(false, "dinero", pets)
		end
		nextPets, pet, reason = Pets.hatch(pets, rng:NextNumber())
		if nextPets then
			profile.data.wallet = nextWallet
			refreshLeaderstats(player, nextWallet)
		end
	elseif (action == "equip" or action == "unequip") and validId then
		nextPets, reason = Pets.setEquipped(pets, petId, action == "equip")
	elseif action == "release" and validId then
		nextPets, reason = Pets.release(pets, petId)
	elseif action == "best" then
		nextPets = Pets.equipBest(pets)
	else
		return petsResponse(false, "accion", pets)
	end

	if nextPets == nil then
		return petsResponse(false, reason, pets)
	end
	profile.data.pets = nextPets
	refreshPetMultiplier(player, nextPets)
	return petsResponse(true, nil, nextPets, pet)
end

-- Decimales de monedas pendientes por jugador (no se guardan: como mucho se pierde < 1 moneda).
local remainders: { [Player]: number } = {}

Players.PlayerRemoving:Connect(function(player)
	purchaseLimiter:forget(player.UserId)
	remainders[player] = nil
end)

-- Ingresos pasivos cada segundo para los jugadores con datos cargados.
task.spawn(function()
	while true do
		task.wait(1)
		for player, profile in PlayerStore.each() do
			local wallet = profile.data.wallet
			local income = Economy.baseIncomePerSecond(wallet) * Pets.multiplier(profile.data.pets)
			profile.data.wallet, remainders[player] = Economy.earnWithRemainder(wallet, income, remainders[player])
			refreshLeaderstats(player, profile.data.wallet)
		end
	end
end)

print("[Server] listo")
