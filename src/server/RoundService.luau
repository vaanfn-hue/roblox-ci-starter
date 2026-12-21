--!strict
-- RoundService: el ciclo completo de una partida de Torres del Caos.
--   espera → cuenta (hay jugadores en la cola) → ronda → resultados → espera …
-- Se apoya en: TowerItems (objetos), LavaService (lava), DifficultyManager (niveles),
-- RewardService (premios, uno por jugador y ronda) y RoundResults (clasificación).
-- Emite señales (roundStarted, roundTicked, roundEnded, playerEliminated, difficultyChanged) para que
-- otros sistemas, como el Chaos Engine, se enganchen sin tocar este archivo.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local RoundResults = require(ReplicatedStorage.Shared.RoundResults)
local Progression = require(ReplicatedStorage.Shared.Progression)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local LavaService = require(script.Parent.LavaService)
local MovementGuard = require(script.Parent.MovementGuard)
local RewardService = require(script.Parent.RewardService)
local TowerItems = require(script.Parent.TowerItems)

local RoundService = {}

-- Señales públicas. Argumentos entre paréntesis.
RoundService.roundStarted = Signal.new() -- (roundId, players, context: RoundContext)
RoundService.roundTicked = Signal.new() -- (roundId, elapsed, levelIndex), cada TICK durante la ronda
RoundService.roundEnded = Signal.new() -- (roundId, outcome, rows)
RoundService.playerEliminated = Signal.new() -- (roundId, player, reason "cayo" | "salio", segundo)
RoundService.difficultyChanged = Signal.new() -- (roundId, level, levelIndex)

-- Lo que reciben los sistemas enganchados (Chaos Engine) para actuar sobre la ronda en marcha.
export type RoundContext = {
	arena: Folder,
	items: TowerItems.TowerItems,
	lava: LavaService.LavaService,
	alivePlayers: () -> { Player },
	isAlive: (player: Player) -> boolean,
	-- Empuja a un jugador; el servidor comprueba que se aplica (MovementGuard).
	knockback: (player: Player, velocity: Vector3) -> (),
}

-- Progreso guardado del jugador (PlayerDataService). nil = sus datos no están cargados.
export type ProgressHooks = {
	begin: (player: Player) -> number?, -- devuelve la racha que tenía
	finish: (player: Player, previousStreak: number, won: boolean, survived: number) -> Progression.Summary?,
}

export type Options = {
	rewards: RewardService.RewardService,
	progress: ProgressHooks,
	notify: (player: Player, message: string) -> (),
}

type Round = {
	id: number,
	started: number,
	startClock: number,
	nextItemAt: number,
	levelIndex: number,
	alive: { [Player]: boolean },
	entries: { [Player]: RoundResults.Entry },
	missing: { [Player]: number }, -- ticks seguidos sin personaje
	previousStreak: { [Player]: number }, -- racha de victorias al empezar (para el progreso)
	summaries: { [Player]: Progression.Summary }, -- progreso de cada uno al caer o al acabar
	arena: Folder,
	lava: LavaService.LavaService,
	items: TowerItems.TowerItems,
	guard: MovementGuard.MovementGuard,
	connections: { RBXScriptConnection },
}

local TICK = 0.25
local MISSING_TICKS = 8 -- 2 s sin personaje (p. ej. se lo cambiaron por script) = eliminado
local QUEUE_COOLDOWN = 0.5
local COLORS = {
	Color3.fromRGB(240, 90, 90),
	Color3.fromRGB(90, 160, 240),
	Color3.fromRGB(110, 210, 110),
	Color3.fromRGB(245, 205, 80),
	Color3.fromRGB(190, 120, 235),
	Color3.fromRGB(80, 210, 210),
}

local rng = Random.new()
local queue: { Player } = {}
local round: Round? = nil
local roundCount = 0
local countdownEnd: number? = nil
local resultsUntil = 0
local lastQueueToggle: { [Player]: number } = {}
local lastArenaId: string? = nil
local started = false

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function hubCFrame(): CFrame
	local spawnLocation = Workspace:FindFirstChildOfClass("SpawnLocation")
	local base = if spawnLocation then spawnLocation.Position else Vector3.zero
	return CFrame.new(base + Vector3.new(0, 4, 0))
end

local function alivePlayers(r: Round): { Player }
	local list = {}
	for player in r.alive do
		table.insert(list, player)
	end
	return list
end

-- ¿Está jugando una ronda ahora mismo? (para que otros sistemas lo consulten)
function RoundService.isPlaying(player: Player): boolean
	local r = round
	return r ~= nil and r.alive[player] == true
end

function RoundService.start(options: Options)
	assert(not started, "RoundService.start solo se llama una vez")
	started = true

	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local knockbackRemote = remotes:WaitForChild("Knockback") :: RemoteEvent
	local resultsRemote = remotes:WaitForChild("RoundResults") :: RemoteEvent
	local promptPoint = Workspace:WaitForChild("TowerLobby"):WaitForChild("Pad"):WaitForChild("PromptPoint")

	-- Solo se escribe un atributo si cambia: así no se replica nada inútil cada tick.
	local function setState(name: string, value: any)
		if state:GetAttribute(name) ~= value then
			state:SetAttribute(name, value)
		end
	end

	local function removeFromQueue(player: Player)
		local index = table.find(queue, player)
		if index then
			table.remove(queue, index)
		end
		if player.Parent then
			player:SetAttribute("TowerQueued", false)
		end
	end

	-- ===== Eliminación y final =====

	local function sendHome(player: Player)
		local character = player.Character
		local humanoid = humanoidOf(player)
		if character and humanoid and humanoid.Health > 0 then
			character:PivotTo(hubCFrame())
		end
	end

	local function eliminate(player: Player, reason: "cayo" | "salio")
		local r = round
		if r == nil or not r.alive[player] then
			return -- ya eliminado: nada se hace dos veces
		end
		local elapsed = os.clock() - r.startClock
		r.alive[player] = nil
		r.missing[player] = nil
		local entry = r.entries[player]
		entry.eliminatedAt = elapsed
		entry.left = reason == "salio"
		r.items:clear(player)
		r.guard:forget(player)
		if reason == "cayo" then
			player:SetAttribute("InTowerRound", false)
			sendHome(player)
			local summary = options.progress.finish(player, r.previousStreak[player] or 0, false, elapsed)
			if summary then
				r.summaries[player] = summary
			end
			-- Quien abandona no cobra: así salir y volver a entrar no da premios gratis.
			entry.reward = options.rewards:grant(r.id, player, "participar")
			options.notify(player, `Eliminado. +{entry.reward} monedas por participar`)
		end
		RoundService.playerEliminated:fire(r.id, player, reason, elapsed)
	end

	local function endRound(outcome: TowerRound.Outcome)
		local r = round
		if r == nil then
			return
		end
		round = nil -- primero: nada de esta ronda puede volver a ejecutarse
		local elapsed = math.min(os.clock() - r.startClock, TowerRound.ROUND_SECONDS)

		local winners: { string } = {}
		for _, player in alivePlayers(r) do
			r.items:clear(player)
			player:SetAttribute("InTowerRound", false)
			sendHome(player)
			local entry = r.entries[player]
			local summary = options.progress.finish(player, r.previousStreak[player] or 0, true, elapsed)
			if summary then
				r.summaries[player] = summary
			end
			entry.reward = options.rewards:grant(r.id, player, "ganador", if summary then summary.bonus else 1)
			table.insert(winners, player.DisplayName)
		end

		local list: { RoundResults.Entry } = {}
		for _, entry in r.entries do
			table.insert(list, entry)
		end
		local rows = RoundResults.rank(list, elapsed)
		local title = RoundResults.title(outcome, winners)
		for player in r.entries do
			if player.Parent then
				-- `you`: su progreso (victorias, racha, récord), solo para él.
				local payload =
					{ roundId = r.id, outcome = outcome, title = title, rows = rows, you = r.summaries[player] }
				resultsRemote:FireClient(player, payload)
			end
		end
		for _, player in Players:GetPlayers() do
			if r.entries[player] == nil then
				options.notify(player, `Torres del Caos: {title}`)
			end
		end

		for _, connection in r.connections do
			connection:Disconnect()
		end
		local guardStats = r.guard:stats()
		if guardStats.enforced + guardStats.corrected > 0 then
			print(
				`[RoundService] vigilancia: {guardStats.enforced} empujones aplicados por el servidor, {guardStats.corrected} correcciones`
			)
		end
		r.guard:destroy()
		r.arena:Destroy()
		options.rewards:forgetRound(r.id)
		resultsUntil = os.clock() + TowerRound.RESULTS_SECONDS
		print(`[RoundService] ronda {r.id} terminada ({outcome}, {#winners} en pie)`)
		RoundService.roundEnded:fire(r.id, outcome, rows)
	end

	-- ===== Inicio de ronda =====

	local function startRound()
		local players: { Player } = {}
		for _, player in queue do
			local humanoid = humanoidOf(player)
			if player.Parent and rootOf(player) and humanoid and humanoid.Health > 0 then
				table.insert(players, player)
			end
		end
		for _, player in table.clone(queue) do
			removeFromQueue(player)
		end
		if #players < TowerRound.minPlayers(RunService:IsStudio()) then
			return
		end

		roundCount += 1
		local arena = Instance.new("Folder")
		arena.Name = "TowerArena"
		local r: Round = {
			id = roundCount,
			started = #players,
			startClock = os.clock(),
			nextItemAt = DifficultyManager.itemSecondsAt(0),
			levelIndex = 1,
			alive = {},
			entries = {},
			missing = {},
			previousStreak = {},
			summaries = {},
			arena = arena,
			lava = LavaService.new(arena),
			items = nil :: any,
			guard = MovementGuard.new({ remote = knockbackRemote, notify = options.notify }),
			connections = {},
		}
		r.items = TowerItems.new(arena, {
			isAlive = function(player)
				return r.alive[player] == true
			end,
			alivePlayers = function()
				return alivePlayers(r)
			end,
			notify = options.notify,
			knockback = function(player, velocity)
				r.guard:push(player, velocity)
			end,
		})

		local bottom = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
		-- Cada ronda, una forma de arena distinta a la anterior.
		local arenaDef = TowerRound.pickArena(rng:NextNumber(), lastArenaId)
		lastArenaId = arenaDef.id
		setState("Arena", arenaDef.name)
		local layout = TowerRound.layout(arenaDef.id, #players)
		local towers = layout.towers
		for _, cell in layout.island do
			local y = TowerRound.TOWER_TOP - TowerRound.CELL / 2
			local piece = Instance.new("Part")
			piece.Name = "Island"
			piece.Anchored = true
			piece.Size = Vector3.one * TowerRound.CELL
			piece.Position = Vector3.new(cell.x, y, cell.z)
			piece.Material = Enum.Material.Slate
			piece.Color = Color3.fromRGB(120, 90, 170)
			piece.TopSurface = Enum.SurfaceType.Smooth
			piece.Parent = arena
			r.items:occupy(cell.x, y, cell.z)
		end
		for index, pos in towers do
			local tower = Instance.new("Part")
			tower.Name = "Tower"
			tower.Anchored = true
			local width = TowerRound.CELL * TowerRound.TOWER_CELLS
			tower.Size = Vector3.new(width, TowerRound.TOWER_HEIGHT, width)
			tower.Position = Vector3.new(pos.x, bottom + TowerRound.TOWER_HEIGHT / 2, pos.z)
			tower.Material = Enum.Material.Basalt
			tower.Color = Color3.fromRGB(62, 50, 74)
			tower.Parent = arena
			-- Anillo de neón con el color del jugador cerca de la cima: se reconoce cada torre de lejos.
			local band = Instance.new("Part")
			band.Name = "TowerBand"
			band.Anchored = true
			band.CanCollide = false
			band.CanQuery = false
			band.CanTouch = false
			band.CastShadow = false
			band.Material = Enum.Material.Neon
			band.Color = COLORS[(index - 1) % #COLORS + 1]
			band.Size = Vector3.new(width + 0.3, 0.6, width + 0.3)
			band.Position = Vector3.new(pos.x, TowerRound.TOWER_TOP - 1.2, pos.z)
			band.Parent = arena
			for _, cell in TowerRound.towerCells(pos.x, pos.z) do
				for y = bottom + TowerRound.CELL / 2, TowerRound.TOWER_TOP, TowerRound.CELL do
					r.items:occupy(cell.x, y, cell.z)
				end
			end

			local player = players[index]
			r.alive[player] = true
			r.entries[player] = { userId = player.UserId, name = player.DisplayName, reward = 0 }
			r.previousStreak[player] = options.progress.begin(player) or 0
			r.items:setColor(player, COLORS[(index - 1) % #COLORS + 1])
			player:SetAttribute("InTowerRound", true)
			local humanoid = humanoidOf(player)
			if humanoid then
				table.insert(
					r.connections,
					humanoid.Died:Connect(function()
						eliminate(player, "cayo")
					end)
				)
			end
		end

		arena.Parent = Workspace
		round = r
		for index, pos in towers do
			local character = players[index].Character
			if character then
				character:PivotTo(CFrame.new(pos.x, TowerRound.TOWER_TOP + 4, pos.z))
			end
			r.guard:reset(players[index])
			-- Para empezar, a todos les tocan bloques: sin ellos no se puede salir de la torre.
			r.items:give(players[index], TowerRound.item("bloques") :: TowerRound.Item)
		end
		print(`[RoundService] ronda {r.id} empieza con {#players} jugadores en la arena {arenaDef.name}`)
		for _, player in players do
			options.notify(player, `🏟️ Arena: {arenaDef.name} · {arenaDef.description}`)
		end
		local context: RoundContext = {
			arena = arena,
			items = r.items,
			lava = r.lava,
			alivePlayers = function()
				return alivePlayers(r)
			end,
			isAlive = function(player)
				return r.alive[player] == true
			end,
			knockback = function(player, velocity)
				r.guard:push(player, velocity)
			end,
		}
		RoundService.roundStarted:fire(r.id, players, context)
	end

	-- ===== Un paso de la ronda (cada TICK) =====

	local function tickRound(r: Round)
		local elapsed = os.clock() - r.startClock
		r.lava:update(elapsed)
		r.guard:sample(alivePlayers(r))

		for _, player in alivePlayers(r) do
			local root = rootOf(player)
			if root == nil then
				-- Sin personaje un rato (lo cambiaron sin morir): fuera, para no quedarse "vivo" sin jugar.
				r.missing[player] = (r.missing[player] or 0) + 1
				if r.missing[player] >= MISSING_TICKS then
					eliminate(player, "cayo")
				end
			else
				r.missing[player] = nil
				if r.lava:touches(root) then
					eliminate(player, "cayo")
				end
			end
		end

		local level, levelIndex = DifficultyManager.levelAt(elapsed)
		if levelIndex ~= r.levelIndex then
			r.levelIndex = levelIndex
			for player in r.alive do
				options.notify(player, `¡Nivel: {level.name}!`)
			end
			RoundService.difficultyChanged:fire(r.id, level, levelIndex)
		end
		RoundService.roundTicked:fire(r.id, elapsed, levelIndex)

		if elapsed >= r.nextItemAt then
			r.nextItemAt += DifficultyManager.itemSecondsAt(elapsed)
			for player in r.alive do
				r.items:give(player, TowerRound.rollItem(rng:NextNumber()))
			end
		end

		local alive = #alivePlayers(r)
		local lavaStartsAt = DifficultyManager.lavaStartsAt() or math.huge
		setState("Phase", "ronda")
		setState("Alive", alive)
		setState("Difficulty", level.name)
		setState("TimeLeft", math.max(0, math.ceil(TowerRound.ROUND_SECONDS - elapsed)))
		setState("ItemIn", math.max(0, math.ceil(r.nextItemAt - elapsed)))
		setState("LavaIn", math.max(0, math.ceil(lavaStartsAt - elapsed)))

		local outcome = TowerRound.outcome(alive, r.started, elapsed)
		if outcome ~= "sigue" then
			endRound(outcome)
		end
	end

	local function tickLobby()
		local needed = TowerRound.minPlayers(RunService:IsStudio())
		if os.clock() < resultsUntil then
			setState("Phase", "resultados")
		elseif #queue >= needed then
			countdownEnd = countdownEnd or os.clock() + TowerRound.COUNTDOWN_SECONDS
			local left = math.max(0, math.ceil((countdownEnd :: number) - os.clock()))
			setState("Phase", "cuenta")
			setState("Countdown", left)
			if left == 0 then
				countdownEnd = nil
				startRound()
			end
		else
			countdownEnd = nil
			setState("Phase", "espera")
		end
		setState("Queued", #queue)
		setState("Needed", needed)
	end

	-- ===== Cola (aviso en el punto de entrada del hub) =====

	local function toggleQueue(player: Player)
		local now = os.clock()
		if now - (lastQueueToggle[player] or 0) < QUEUE_COOLDOWN then
			return
		end
		lastQueueToggle[player] = now
		if RoundService.isPlaying(player) then
			return
		end
		if table.find(queue, player) then
			removeFromQueue(player)
			options.notify(player, "Has salido de la cola de Torres del Caos")
			return
		end
		if #queue >= TowerRound.MAX_PLAYERS then
			options.notify(player, "La cola está llena, espera a la siguiente ronda")
			return
		end
		table.insert(queue, player)
		player:SetAttribute("TowerQueued", true)
		options.notify(player, "Estás en la cola de Torres del Caos")
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "JoinPrompt"
	prompt.ObjectText = "Torres del Caos"
	prompt.ActionText = "Unirse / salir"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	-- E y X compran mejoras: igual que las zonas, este aviso usa F / B.
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
	prompt.Parent = promptPoint
	prompt.Triggered:Connect(toggleQueue)

	-- Quien entra a mitad de ronda no hace nada especial: ve el cartel y puede ponerse en cola.
	Players.PlayerRemoving:Connect(function(player)
		removeFromQueue(player)
		eliminate(player, "salio")
		lastQueueToggle[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			local r = round
			if r then
				tickRound(r)
			else
				tickLobby()
			end
		end
	end)
end

return RoundService
