--!strict
-- TutorialService: el tutorial de los primeros minutos en el servidor.
-- Decide el paso de cada jugador, lo comprueba con sus datos reales (cartera, rondas, mascotas),
-- paga el premio de cada paso una sola vez y guarda el paso en progress.tutorial (se guarda con el perfil).
-- Los pasos y sus premios están en Tutorial (con tests). El cliente solo lo muestra (TutorialUI).
-- No empieza hasta que el jugador ha cargado de verdad (Player.Presence): en móvil puede estar viendo
-- un anuncio mientras carga, y el primer objetivo no debe salir antes de que pueda jugar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tutorial = require(ReplicatedStorage.Shared.Tutorial)
local Analytics = require(script.Parent.Analytics)
local PlayerDataService = require(script.Parent.PlayerDataService)

local TutorialService = {}

local CHECK_SECONDS = 1
local FIRST_ROUND_DELAY = 3 -- lo que ve la plaza un jugador nuevo antes de entrar en la cola

export type Options = {
	completedRemote: RemoteEvent,
	skipRemote: RemoteEvent,
	firstRound: (player: Player) -> (), -- mete en la cola a quien entra por primera vez
}

local ready: { [Player]: boolean } = {}
local completedRemote: RemoteEvent
local firstRound: ((player: Player) -> ())? = nil

local function snapshot(player: Player): Tutorial.Snapshot?
	local profile = PlayerDataService.get(player)
	if profile == nil then
		return nil
	end
	local data = profile.data
	local pets = data.pets
	return {
		upgrades = data.wallet.upgrades,
		rebirths = data.wallet.rebirths,
		rounds = if data.progress then data.progress.tower.rounds else 0,
		hatched = if type(pets) == "table" and type(pets.hatched) == "number" then pets.hatched else 0,
		playing = player:GetAttribute("InTowerRound") == true,
	}
end

local function stepOf(player: Player): number?
	local profile = PlayerDataService.get(player)
	local progress = profile and profile.data.progress
	return if progress then progress.tutorial else nil
end

local function setStep(player: Player, index: number)
	local profile = PlayerDataService.get(player)
	if profile == nil or profile.data.progress == nil then
		return
	end
	profile.data.progress.tutorial = index
	if ready[player] then
		player:SetAttribute("TutorialStep", index)
	end
end

local function isConnected(player: Player): boolean
	local ok, presence = pcall(function()
		return (player :: any).Presence
	end)
	-- Si la propiedad no existe (versión antigua del motor), no hay anuncio que esperar.
	return not ok or presence == (Enum :: any).PlayerPresence.Connected
end

-- Comprueba el paso actual y paga lo que se haya completado.
local function check(player: Player)
	local index = stepOf(player)
	local s = snapshot(player)
	if index == nil or s == nil or Tutorial.isDone(index) then
		return
	end
	local nextIndex, completed = Tutorial.advance(index, s)
	if #completed == 0 then
		return
	end
	-- Primero se guarda el paso nuevo: así ningún premio se paga dos veces.
	setStep(player, nextIndex)
	local income = PlayerDataService.incomePerSecond(player) or 0
	for i, step in completed do
		local paid = PlayerDataService.addCoins(player, Tutorial.reward(step, income), "Onboarding", step.id) or 0
		-- Embudo de primeros minutos: el paso 1 es "Entra", así que el paso n del tutorial es el n + 1.
		local stepNumber = table.find(Tutorial.STEPS, step)
		if stepNumber then
			Analytics.onboarding(player, stepNumber + 1, step.title)
		end
		local finished = Tutorial.isDone(nextIndex) and i == #completed
		completedRemote:FireClient(player, { id = step.id, title = step.title, reward = paid, finished = finished })
		print(`[Tutorial] {player.Name} completa "{step.title}" (+{paid})`)
	end
end

-- Se llama al cargar los datos del jugador (después de PlayerDataService.loadProgress).
function TutorialService.load(player: Player)
	local profile = PlayerDataService.get(player)
	local s = snapshot(player)
	if profile == nil or s == nil or profile.data.progress == nil then
		return
	end
	local saved = Tutorial.sanitize(profile.data.progress.tutorial)
	-- Sin paso guardado (datos de antes del tutorial): quien ya había jugado no lo repite.
	profile.data.progress.tutorial = saved or Tutorial.initial(s)
	if not Tutorial.isDone(stepOf(player) or Tutorial.DONE) then
		Analytics.onboarding(player, 1, "Entra")
	end

	task.spawn(function()
		if not isConnected(player) then
			(player :: any):GetPropertyChangedSignal("Presence"):Wait()
		end
		if player.Parent == nil then
			return
		end
		ready[player] = true
		player:SetAttribute("TutorialStep", stepOf(player))
		check(player)

		-- Nunca ha jugado: directo a su primera ronda (puede salirse de la cola con el mismo botón).
		if s.rounds == 0 and stepOf(player) == 1 then
			if player.Character == nil then
				player.CharacterAdded:Wait()
			end
			task.wait(FIRST_ROUND_DELAY)
			if firstRound and player.Parent and stepOf(player) == 1 then
				firstRound(player)
			end
		end
	end)
end

function TutorialService.start(options: Options)
	completedRemote = options.completedRemote
	firstRound = options.firstRound

	options.skipRemote.OnServerEvent:Connect(function(player)
		local index = stepOf(player)
		if index == nil or Tutorial.isDone(index) then
			return
		end
		setStep(player, Tutorial.DONE)
		print(`[Tutorial] {player.Name} salta el tutorial en el paso {index}`)
	end)

	Players.PlayerRemoving:Connect(function(player)
		ready[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			for player in ready do
				if player.Parent then
					check(player)
				end
			end
		end
	end)
end

return TutorialService
