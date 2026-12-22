--!strict
-- PlayerDataService: punto único para que los sistemas de juego lean y cambien la cartera del jugador.
-- NO es un segundo sistema de guardado: los datos viven en PlayerStore (DataStore con bloqueo de sesión,
-- reintentos y autoguardado) y su formato en SaveData. Aquí solo se juntan esas piezas con los
-- leaderstats, para que cada cambio de monedas o de progreso quede en el perfil (que es lo que se guarda)
-- y se vea. El progreso (Progression) vive en profile.data.progress, ya validado al cargar.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Pets = require(ReplicatedStorage.Shared.Pets)
local Progression = require(ReplicatedStorage.Shared.Progression)
local Settings = require(ReplicatedStorage.Shared.Settings)
local Analytics = require(script.Parent.Analytics)
local PlayerStore = require(script.Parent.PlayerStore)
local WinsLeaderboard = require(script.Parent.WinsLeaderboard)

local PlayerDataService = {}

function PlayerDataService.get(player: Player): PlayerStore.Profile?
	return PlayerStore.get(player)
end

function PlayerDataService.createLeaderstats(player: Player): Folder
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	for _, name in { "Coins", "Upgrades", "Rebirths", "Wins" } do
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

local function attributeMultiplier(player: Player, name: string, max: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" and value >= 1 and value <= max then value else 1
end

-- Multiplicador del pase Monedas x2 (lo publica MonetizationService como atributo).
function PlayerDataService.passMultiplier(player: Player): number
	return attributeMultiplier(player, "PassMultiplier", 10)
end

-- Poción de monedas de la tienda (la publica ShopService). Solo mientras dura.
function PlayerDataService.potionMultiplier(player: Player): number
	return attributeMultiplier(player, "PotionMultiplier", 10)
end

-- Bonus por jugar con amigos en el servidor (lo publica SocialService). No cuenta fuera del juego.
function PlayerDataService.friendMultiplier(player: Player): number
	return attributeMultiplier(player, "FriendBonus", 2)
end

-- Ingresos por segundo base del jugador con sus mascotas, el pase, los amigos y las pociones (sin el bonus de zona,
-- que depende de dónde esté), antes del multiplicador de rebirth. nil si sus datos no están cargados.
function PlayerDataService.incomePerSecond(player: Player): number?
	local profile = PlayerStore.get(player)
	if profile == nil then
		return nil
	end
	return Economy.baseIncomePerSecond(profile.data.wallet)
		* Pets.multiplier(profile.data.pets)
		* PlayerDataService.passMultiplier(player)
		* PlayerDataService.friendMultiplier(player)
		* PlayerDataService.potionMultiplier(player)
end

-- Lo engancha SocialService: cada victoria cuenta para el ranking semanal.
PlayerDataService.onWin = nil :: ((player: Player) -> ())?
-- Misiones diarias (QuestService): cada sistema avisa aquí cuando pasa algo que cuenta.
PlayerDataService.onQuest = nil :: ((player: Player, kind: string, amount: number) -> ())?

-- Pase de temporada (SeasonPassService): recibe lo mismo que las misiones, más las misiones hechas.
PlayerDataService.onActivity = nil :: ((player: Player, kind: string, amount: number) -> ())?

function PlayerDataService.activity(player: Player, kind: string, amount: number?)
	local onActivity = PlayerDataService.onActivity
	if onActivity then
		onActivity(player, kind, amount or 1)
	end
end

function PlayerDataService.quest(player: Player, kind: string, amount: number?)
	local onQuest = PlayerDataService.onQuest
	if onQuest then
		onQuest(player, kind, amount or 1)
	end
	PlayerDataService.activity(player, kind, amount)
end

-- Suma monedas base (Economy.earn aplica el multiplicador de rebirth) y devuelve las que se han
-- pagado de verdad, o nil si los datos no están cargados. Queda en el perfil: se guarda con él.
-- kind y sku dicen de dónde salen (para las analíticas): por defecto "Gameplay".
function PlayerDataService.addCoins(player: Player, amount: number, kind: string?, sku: string?): number?
	local profile = PlayerStore.get(player)
	if profile == nil or amount < 0 or amount ~= amount then
		return nil
	end
	local before = profile.data.wallet.coins
	profile.data.wallet = Economy.earn(profile.data.wallet, amount)
	PlayerDataService.refreshLeaderstats(player, profile.data.wallet)
	local paid = profile.data.wallet.coins - before
	Analytics.earned(player, paid, profile.data.wallet.coins, kind or "Gameplay", sku)
	return paid
end

-- ===== Progreso (Torres del Caos y recompensa diaria) =====

local function progressOf(player: Player): (PlayerStore.Profile?, Progression.Progress?)
	local profile = PlayerStore.get(player)
	if profile == nil then
		return nil, nil
	end
	return profile, profile.data.progress :: Progression.Progress
end

-- Valida el progreso guardado. Va lo primero al cargar: el resto de la carga espera a Roblox (los pases) y,
-- mientras tanto, otros sistemas ya leen el progreso.
function PlayerDataService.prepareProgress(player: Player)
	local profile = PlayerStore.get(player)
	if profile == nil then
		return
	end
	local progress, repaired = Progression.sanitize(profile.data.progress)
	profile.data.progress = progress
	if repaired then
		warn(`[PlayerDataService] progreso de {player.Name} reparado al cargar`)
	end
end

-- Publica el progreso ya validado. Se llama una vez al cargar los datos del jugador.
function PlayerDataService.loadProgress(player: Player)
	local _, progress = progressOf(player)
	if progress == nil then
		return
	end
	PlayerDataService.setSettings(player, progress.settings)
	PlayerDataService.refreshProgress(player)
	WinsLeaderboard.submit(player, progress.tower.wins)
end

-- Guarda los ajustes (validados: pueden venir del cliente) y los publica en atributos para el cliente.
function PlayerDataService.setSettings(player: Player, raw: any)
	local _, progress = progressOf(player)
	if progress == nil then
		return
	end
	local settings = Settings.sanitize(raw)
	progress.settings = settings
	player:SetAttribute("SettingMusic", settings.music)
	player:SetAttribute("SettingSfx", settings.sfx)
	player:SetAttribute("SettingEffects", settings.effects)
end

-- Columna Wins y atributos que lee el cliente (cartel y resultados).
function PlayerDataService.refreshProgress(player: Player)
	local _, progress = progressOf(player)
	if progress == nil then
		return
	end
	local folder = player:FindFirstChild("leaderstats")
	local wins = folder and folder:FindFirstChild("Wins") :: IntValue?
	if wins then
		wins.Value = progress.tower.wins
	end
	player:SetAttribute("TowerRounds", progress.tower.rounds)
	player:SetAttribute("TowerWins", progress.tower.wins)
	player:SetAttribute("TowerStreak", progress.tower.streak)
	player:SetAttribute("TowerBest", progress.tower.bestSeconds)
	player:SetAttribute("DailyStreak", progress.daily.streak)
end

-- Empieza una ronda: devuelve la racha que tenía (la guardada pasa a 0 hasta que gane).
function PlayerDataService.beginTowerRound(player: Player): number?
	local _, progress = progressOf(player)
	if progress == nil then
		return nil
	end
	local previous
	progress.tower, previous = Progression.beginRound(progress.tower)
	PlayerDataService.refreshProgress(player)
	PlayerDataService.quest(player, "round")
	return previous
end

-- Termina su ronda (cae o la acaba). Si gana, actualiza también el ranking global.
function PlayerDataService.finishTowerRound(
	player: Player,
	previousStreak: number,
	won: boolean,
	survivedSeconds: number
): Progression.Summary?
	local _, progress = progressOf(player)
	if progress == nil then
		return nil
	end
	local summary
	progress.tower, summary = Progression.finishRound(progress.tower, previousStreak, won, survivedSeconds)
	PlayerDataService.refreshProgress(player)
	if won then
		WinsLeaderboard.submit(player, progress.tower.wins)
		local onWin = PlayerDataService.onWin
		if onWin then
			onWin(player)
		end
		PlayerDataService.quest(player, "win")
	end
	return summary
end

-- Recompensa diaria: si hoy (UTC) aún no la ha cobrado, la paga y devuelve el día de la racha y las
-- monedas pagadas. Si ya la cobró, nil.
function PlayerDataService.claimDaily(player: Player, now: number): (number?, number?)
	local _, progress = progressOf(player)
	local income = PlayerDataService.incomePerSecond(player)
	if progress == nil or income == nil then
		return nil, nil
	end
	local daily, day = Progression.claimDaily(progress.daily, now)
	if day == nil then
		return nil, nil
	end
	progress.daily = daily
	local paid = PlayerDataService.addCoins(player, Progression.dailyReward(income, day), "TimedReward", "Daily")
	PlayerDataService.refreshProgress(player)
	return day, paid
end

return PlayerDataService
