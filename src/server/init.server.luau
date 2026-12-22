--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Format = require(ReplicatedStorage.Shared.Format)
local Pets = require(ReplicatedStorage.Shared.Pets)
local PetPowers = require(ReplicatedStorage.Shared.PetPowers)
local Shop = require(ReplicatedStorage.Shared.Shop)
local Progression = require(ReplicatedStorage.Shared.Progression)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local Zones = require(ReplicatedStorage.Shared.Zones)
local Analytics = require(script.Analytics)
local ChaosEngine = require(script.ChaosEngine)
local PlayerDataService = require(script.PlayerDataService)
local PlayerStore = require(script.PlayerStore)
local RateLimit = require(script.RateLimit)
local RewardService = require(script.RewardService)
local RoundService = require(script.RoundService)
local TutorialService = require(script.TutorialService)
local MonetizationService = require(script.MonetizationService)
local LobbyService = require(script.LobbyService)
local SocialService = require(script.SocialService)
local QuestService = require(script.QuestService)
local ShopService = require(script.ShopService)
local SeasonPassService = require(script.SeasonPassService)
local WorldDressing = require(script.WorldDressing)

-- Ambiente y decoración (solo visual).
WorldDressing.build()

local buyUpgradeRemote = ReplicatedStorage.Remotes.BuyUpgrade :: RemoteFunction
local rebirthRemote = ReplicatedStorage.Remotes.Rebirth :: RemoteFunction
local saveSettingsRemote = ReplicatedStorage.Remotes.SaveSettings :: RemoteEvent
local petsRemote = ReplicatedStorage.Remotes.Pets :: RemoteFunction
local notifyRemote = ReplicatedStorage.Remotes.Notify :: RemoteEvent

-- La cartera y las mascotas viven SOLO en el servidor: el cliente nunca decide qué tiene.

local rng = Random.new()

-- Leaderstats: los crea y actualiza PlayerDataService (lo usan también los servicios de ronda).
local createLeaderstats = PlayerDataService.createLeaderstats
local refreshLeaderstats = PlayerDataService.refreshLeaderstats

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

-- Recompensa diaria (día UTC): al entrar y, para quien sigue jugando al cambiar de día, cada minuto.
local function checkDaily(player: Player)
	local day, paid = PlayerDataService.claimDaily(player, os.time())
	if day and paid then
		local cycle = #Progression.DAILY_SECONDS
		notifyRemote:FireClient(player, `🎁 Recompensa diaria (día {day}/{cycle}): +{Format.number(paid)} monedas`)
	end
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

		-- Pases y recibos de compras con Robux (antes de las ganancias offline: el pase x2 cuenta).
		MonetizationService.load(player)

		-- Ganancias offline: calculadas en el servidor con la hora del último guardado.
		local before = profile.data.wallet.coins
		profile.data.wallet = Economy.offlineEarnings(
			profile.data.wallet,
			secondsAway,
			Pets.multiplier(pets) * PlayerDataService.passMultiplier(player)
		)
		local earned = profile.data.wallet.coins - before
		if earned > 0 then
			Analytics.earned(player, earned, profile.data.wallet.coins, "TimedReward", "Offline")
			print(`[Server] {player.Name} estuvo fuera {math.floor(secondsAway / 60)} min y ganó {earned} monedas`)
		end

		createLeaderstats(player)
		refreshLeaderstats(player, profile.data.wallet)
		refreshPetMultiplier(player, pets)
		refreshZones(player, zones)
		PlayerDataService.loadProgress(player)
		SocialService.load(player)
		QuestService.load(player)
		ShopService.load(player)
		SeasonPassService.load(player)
		TutorialService.load(player)
		checkDaily(player)
	end,
})

-- ===== Compras (mejoras y rebirth) =====
-- El cliente solo PIDE: el servidor comprueba el dinero y el precio con su propia copia
-- de la cartera, así que un cliente modificado no puede hacer trampas.

type BuyResult = { ok: boolean, reason: ("dinero" | "cargando" | "espera")?, spent: number? }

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
	local spent = profile.data.wallet.coins - nextWallet.coins
	profile.data.wallet = nextWallet
	refreshLeaderstats(player, nextWallet)
	return { ok = true, spent = spent }
end

buyUpgradeRemote.OnServerInvoke = function(player: Player): BuyResult
	local result = handlePurchase(player, Economy.buyUpgrade)
	local profile = PlayerStore.get(player)
	if result.ok and profile then
		-- Las mejoras se compran muy seguido: se juntan y se envían una vez por minuto.
		Analytics.accumulate(player, false, "Shop", "Upgrade", result.spent or 0, profile.data.wallet.coins)
		PlayerDataService.quest(player, "upgrade")
	end
	result.spent = nil
	return result
end

rebirthRemote.OnServerInvoke = function(player: Player): BuyResult
	local result = handlePurchase(player, Economy.rebirth)
	if result.ok then
		local profile = PlayerStore.get(player)
		print(`[Server] {player.Name} hizo rebirth (total: {profile and profile.data.wallet.rebirths})`)
		if profile then
			Analytics.spent(player, result.spent or 0, profile.data.wallet.coins, "Gameplay", "Rebirth")
		end
	end
	result.spent = nil
	return result
end

-- ===== Ajustes (música, sonidos y efectos) =====
-- El cliente manda la tabla entera; PlayerDataService la valida con Settings.sanitize y la guarda.
local settingsLimiter = RateLimit.new(6, 2)
saveSettingsRemote.OnServerEvent:Connect(function(player: Player, raw: any)
	if settingsLimiter:allow(player.UserId, os.clock()) then
		PlayerDataService.setSettings(player, raw)
	end
end)
Players.PlayerRemoving:Connect(function(player)
	settingsLimiter:forget(player.UserId)
end)

-- ===== Mascotas =====
-- Un solo remoto con una acción: "get", "hatch" (con el tipo de huevo), "equip", "unequip", "release"
-- o "best".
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
		-- El segundo argumento es el tipo de huevo (por defecto el Básico). Los de zona piden la zona abierta.
		local egg = Pets.egg(if petId == nil then Pets.DEFAULT_EGG else petId)
		if egg == nil then
			return petsResponse(false, "accion", pets)
		end
		if egg.zone and not Zones.isUnlocked(profile.data.zones, egg.zone) then
			return petsResponse(false, "zona", pets)
		end
		local price = Pets.eggPrice(pets, egg.id)
		local nextWallet = Economy.buy(profile.data.wallet, price)
		if nextWallet == nil then
			return petsResponse(false, "dinero", pets)
		end
		-- Poción de suerte: la mejor de dos tiradas.
		local roll = rng:NextNumber()
		if player:GetAttribute("PotionLuck") == true then
			roll = Shop.luckyRoll(roll, rng:NextNumber())
		end
		nextPets, pet, reason = Pets.hatch(pets, roll, egg.id)
		if nextPets then
			profile.data.wallet = nextWallet
			refreshLeaderstats(player, nextWallet)
			Analytics.spent(player, price, nextWallet.coins, "Shop", `Egg_{egg.id}`)
			PlayerDataService.quest(player, "egg")
			if pet then
				local kind = Pets.kind(pet.kind)
				Analytics.event(
					player,
					"PetHatched",
					1,
					Analytics.fields(`Rarity - {kind and kind.rarity or "?"}`, `Egg - {egg.id}`, `Pet - {pet.kind}`)
				)
			end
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
	Analytics.spent(player, zone.price, nextWallet.coins, "Shop", `Zone_{zone.id}`)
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

-- Ingresos pasivos cada segundo para los jugadores con datos cargados (y, cada minuto, la diaria).
local DAILY_CHECK_SECONDS = 60
task.spawn(function()
	local ticks = 0
	while true do
		task.wait(1)
		ticks += 1
		if ticks % DAILY_CHECK_SECONDS == 0 then
			for player in PlayerStore.each() do
				checkDaily(player)
			end
		end
		for player, profile in PlayerStore.each() do
			local wallet = profile.data.wallet
			local inZone = zoneMultiplier(player, profile.data.zones)
			if player:GetAttribute("ZoneMultiplier") ~= inZone then
				player:SetAttribute("ZoneMultiplier", inZone) -- para el indicador y los textos del cliente
			end
			local income = Economy.baseIncomePerSecond(wallet)
				* Pets.multiplier(profile.data.pets)
				* inZone
				* PlayerDataService.passMultiplier(player)
				* PlayerDataService.friendMultiplier(player)
				* PlayerDataService.potionMultiplier(player)
			profile.data.wallet, remainders[player] = Economy.earnWithRemainder(wallet, income, remainders[player])
			refreshLeaderstats(player, profile.data.wallet)
			local earned = profile.data.wallet.coins - wallet.coins
			Analytics.accumulate(player, true, "Gameplay", "Income", earned, profile.data.wallet.coins)
		end
	end
end)

-- ===== Minijuego: Torres del Caos (Core Survival) =====
-- RoundService lleva el ciclo de la ronda; RewardService paga cada premio una sola vez, a partir de
-- los ingresos del jugador (ver TowerRound.reward), y los cambios de monedas pasan por PlayerDataService.
RoundService.start({
	rewards = RewardService.new({
		incomePerSecond = PlayerDataService.incomePerSecond,
		addCoins = function(player: Player, amount: number): number?
			return PlayerDataService.addCoins(player, amount, "Gameplay", "TowerRound")
		end,
		rewardFor = TowerRound.reward,
	}),
	progress = {
		begin = PlayerDataService.beginTowerRound,
		finish = PlayerDataService.finishTowerRound,
	},
	-- Poderes de las mascotas equipadas: el atributo lo escribe solo el servidor (ver más arriba).
	powers = function(player: Player)
		local totals = PetPowers.total(Pets.decodeEquipped(player:GetAttribute("EquippedPets")))
		-- Pociones de velocidad y salto de la tienda (atributos del servidor), además de las mascotas.
		local potion = player:GetAttribute("PotionSpeed")
		if type(potion) == "number" and potion > 0 and potion <= 1 then
			totals.speed += potion
		end
		local jump = player:GetAttribute("PotionJump")
		if type(jump) == "number" and jump > 0 and jump <= 1 then
			totals.jump += jump
		end
		return totals
	end,
	quest = PlayerDataService.quest,
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

-- ===== Analíticas de Torres del Caos =====
-- Embudo por visita (cola → empieza → aguanta 1 minuto → gana) y el resultado de cada participante.
Analytics.start()
RoundService.queued:connect(function(player: Player)
	Analytics.roundStep(player, 1, "En cola", true)
end)
RoundService.roundStarted:connect(function(_roundId: number, players: { Player })
	for _, player in players do
		Analytics.roundStep(player, 2, "Empieza la ronda")
	end
end)
RoundService.roundEnded:connect(function(_roundId: number, outcome: string, rows: { any })
	for _, row in rows do
		local player = Players:GetPlayerByUserId(row.userId)
		if player then
			if row.survived >= Analytics.ROUND_MILESTONE_SECONDS then
				Analytics.roundStep(player, 3, "Aguanta 1 minuto")
			end
			if row.status == "ganador" then
				Analytics.roundStep(player, 4, "Gana")
			end
			Analytics.event(
				player,
				"RoundResult",
				math.floor(row.survived),
				Analytics.fields(`Outcome - {row.status}`, `Players - {#rows}`, `Round - {outcome}`)
			)
			Analytics.endRoundSession(player)
		end
	end
end)

-- Chaos Engine: eventos caóticos durante la ronda, enganchados a las señales de RoundService.
ChaosEngine.start({
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

-- Compras con Robux: recibos de productos y pases (ver Monetization y MonetizationService).
MonetizationService.start({
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

-- Logros, títulos, ranking semanal y bonus de amigos.
SocialService.start({
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
	setTitleRemote = ReplicatedStorage.Remotes.SetTitle :: RemoteEvent,
})
PlayerDataService.onWin = SocialService.recordWin

-- Misiones diarias: 3 retos al día con premio y cofre por racha.
ShopService.start({
	remote = ReplicatedStorage.Remotes.Shop :: RemoteFunction,
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

QuestService.start({
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

-- Pase de temporada gratis: experiencia por jugar y un premio por nivel.
SeasonPassService.start({
	remote = ReplicatedStorage.Remotes.SeasonPass :: RemoteFunction,
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
	petsChanged = refreshPetMultiplier,
})

-- Hub con vida: pantalla de la ronda en directo, estatuas de los campeones y erupción de la caldera.
LobbyService.start({
	notify = function(player: Player, message: string)
		notifyRemote:FireClient(player, message)
	end,
})

-- Tutorial de los primeros minutos: objetivos paso a paso con premio.
TutorialService.start({
	completedRemote = ReplicatedStorage.Remotes.TutorialStep :: RemoteEvent,
	skipRemote = ReplicatedStorage.Remotes.TutorialSkip :: RemoteEvent,
})

print("[Server] listo")
