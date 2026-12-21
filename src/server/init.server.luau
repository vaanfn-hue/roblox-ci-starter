--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Format = require(ReplicatedStorage.Shared.Format)
local Pets = require(ReplicatedStorage.Shared.Pets)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local Zones = require(ReplicatedStorage.Shared.Zones)
local PlayerStore = require(script.PlayerStore)
local RateLimit = require(script.RateLimit)
local TowerGame = require(script.TowerGame)

local buyUpgradeRemote = ReplicatedStorage.Remotes.BuyUpgrade :: RemoteFunction
local rebirthRemote = ReplicatedStorage.Remotes.Rebirth :: RemoteFunction
local petsRemote = ReplicatedStorage.Remotes.Pets :: RemoteFunction
local notifyRemote = ReplicatedStorage.Remotes.Notify :: RemoteEvent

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

-- Zonas desbloqueadas: los clientes abren la barrera solo para quien la ha pagado.
local function refreshZones(player: Player, zones: Zones.State)
	player:SetAttribute("UnlockedZones", Zones.encode(zones))
end

PlayerStore.start({
	onLoaded = function(player, profile, secondsAway)
		-- Las mascotas se validan aquí (SaveData solo guarda el bloque tal cual).
		local pets, repaired = Pets.sanitize(profile.data.pets)
		profile.data.pets = pets
		if repaired then
			warn(`[Server] mascotas de {player.Name} reparadas al cargar`)
		end
		local zones, zonesRepaired = Zones.sanitize(profile.data.zones)
		profile.data.zones = zones
		if zonesRepaired then
			warn(`[Server] zonas de {player.Name} reparadas al cargar`)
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
		refreshZones(player, zones)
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

-- ===== Zonas =====
-- Cada zona tiene una barrera con un ProximityPrompt. El servidor cobra y guarda el desbloqueo;
-- el bonus solo se da si estás dentro de una zona pagada (colarse con trampas no sirve de nada).

local PROMPT_MAX_DISTANCE = 12

local function unlockZone(player: Player, zone: Zones.Zone, promptPoint: Attachment)
	if not purchaseLimiter:allow(player.UserId, os.clock()) then
		return
	end
	local profile = PlayerStore.get(player)
	if profile == nil then
		return
	end
	-- El cliente podría disparar el prompt desde lejos: se comprueba la distancia aquí.
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil or (root.Position - promptPoint.WorldPosition).Magnitude > PROMPT_MAX_DISTANCE + 8 then
		return
	end
	local zones: Zones.State = profile.data.zones
	-- Antes de cobrar: ya abierta, o falta abrir una zona anterior (se abren en orden).
	local nextZones, reason = Zones.unlock(zones, zone.id)
	if nextZones == nil then
		local before = if reason == "orden" then Zones.missingBefore(zones, zone.id) else nil
		if before then
			notifyRemote:FireClient(player, `Primero tienes que abrir {before.name}`)
		end
		return
	end
	local nextWallet = Economy.buy(profile.data.wallet, zone.price)
	if nextWallet == nil then
		local missing = zone.price - profile.data.wallet.coins
		notifyRemote:FireClient(player, `Te faltan {Format.number(missing)} monedas para abrir {zone.name}`)
		return
	end
	profile.data.wallet = nextWallet
	profile.data.zones = nextZones
	refreshLeaderstats(player, nextWallet)
	refreshZones(player, nextZones)
	notifyRemote:FireClient(player, `¡Has desbloqueado {zone.name}! Dentro ganas x{zone.bonus}`)
	print(`[Server] {player.Name} desbloqueó {zone.name}`)
end

local zonesFolder = Workspace:WaitForChild("Zones")
for _, zone in Zones.LIST do
	local model = zonesFolder:WaitForChild(zone.name)
	local promptPoint = model:WaitForChild("Barrier"):WaitForChild("PromptPoint") :: Attachment
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "UnlockPrompt"
	prompt.ObjectText = zone.name
	prompt.ActionText = `Desbloquear · {Format.number(zone.price)}`
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
	prompt.RequiresLineOfSight = false
	-- E y X ya compran mejoras: el prompt usa otras teclas para no hacer las dos cosas a la vez.
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
	prompt.Parent = promptPoint
	prompt.Triggered:Connect(function(player)
		unlockZone(player, zone, promptPoint)
	end)
end

-- Multiplicador de zona según dónde está el personaje (solo zonas pagadas).
local function zoneMultiplier(player: Player, zones: Zones.State): number
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return 1
	end
	return Zones.multiplierAt(zones, root.Position.X, root.Position.Z)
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
			local inZone = zoneMultiplier(player, profile.data.zones)
			if player:GetAttribute("ZoneMultiplier") ~= inZone then
				player:SetAttribute("ZoneMultiplier", inZone) -- para el indicador y los textos del cliente
			end
			local income = Economy.baseIncomePerSecond(wallet) * Pets.multiplier(profile.data.pets) * inZone
			profile.data.wallet, remainders[player] = Economy.earnWithRemainder(wallet, income, remainders[player])
			refreshLeaderstats(player, profile.data.wallet)
		end
	end
end)

-- ===== Minijuego: Torres del Caos =====
-- Premios en monedas según los ingresos del jugador (ver TowerRound.reward).
TowerGame.start({
	pay = function(player: Player, won: boolean): number
		local profile = PlayerStore.get(player)
		if profile == nil then
			return 0
		end
		local income = Economy.baseIncomePerSecond(profile.data.wallet) * Pets.multiplier(profile.data.pets)
		-- earn aplica además el multiplicador de rebirth: se devuelve lo que se ha pagado de verdad.
		local before = profile.data.wallet.coins
		profile.data.wallet = Economy.earn(profile.data.wallet, TowerRound.reward(income, won))
		refreshLeaderstats(player, profile.data.wallet)
		return profile.data.wallet.coins - before
	end,
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

print("[Server] listo")
