--!strict
-- RoundService: el ciclo completo de una partida de Torres del Caos.
--   espera → cuenta (hay jugadores en la cola) → ronda → resultados → espera …
-- Se apoya en: TowerItems (objetos), LavaService (lava), DifficultyManager (niveles),
-- RewardService (premios, uno por jugador y ronda) y RoundResults (clasificación).
-- Emite señales (roundStarted, roundTicked, roundEnded, playerEliminated, difficultyChanged) para que
-- otros sistemas, como el Chaos Engine, se enganchen sin tocar este archivo.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local GhostVote = require(ReplicatedStorage.Shared.GhostVote)
local RoundResults = require(ReplicatedStorage.Shared.RoundResults)
local Progression = require(ReplicatedStorage.Shared.Progression)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TowerBots = require(ReplicatedStorage.Shared.TowerBots)
local TowerMaps = require(ReplicatedStorage.Shared.TowerMaps)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local BotService = require(script.Parent.BotService)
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
RoundService.queued = Signal.new() -- (player), al entrar en la cola

-- Lo que reciben los sistemas enganchados (Chaos Engine) para actuar sobre la ronda en marcha.
export type RoundContext = {
	map: TowerMaps.Map,
	arena: Folder,
	items: TowerItems.TowerItems,
	lava: LavaService.LavaService,
	alivePlayers: () -> { Player },
	isAlive: (player: Player) -> boolean,
	-- Empuja a un jugador; el servidor comprueba que se aplica (MovementGuard).
	knockback: (player: Player, velocity: Vector3, seconds: number?) -> (),
	-- Todos los que están de pie sobre algo (jugadores y bots), para cambiarlos de sitio.
	standing: () -> { Standing },
}

export type Standing = { position: Vector3, move: (position: Vector3) -> () }

-- Progreso guardado del jugador (PlayerDataService). nil = sus datos no están cargados.
export type ProgressHooks = {
	begin: (player: Player) -> number?, -- devuelve la racha que tenía
	finish: (player: Player, previousStreak: number, won: boolean, survived: number) -> Progression.Summary?,
}

export type Options = {
	rewards: RewardService.RewardService,
	progress: ProgressHooks,
	notify: (player: Player, message: string) -> (),
	-- Misiones diarias: avisa de eliminaciones ("kill") y segundos en el Núcleo ("nucleus").
	quest: ((player: Player, kind: string, amount: number) -> ())?,
}

-- Velocidad y salto del personaje antes de la ronda, para dejarlos como estaban.
type BaseMove = { walk: number, jumpHeight: number, jumpPower: number }

type Round = {
	id: number,
	started: number,
	startClock: number,
	releaseAt: number?, -- cuenta atrás en la torre: hasta entonces todos están quietos
	nextItemAt: number,
	levelIndex: number,
	alive: { [Player]: boolean },
	entries: { [Player]: RoundResults.Entry },
	missing: { [Player]: number }, -- ticks seguidos sin personaje
	previousStreak: { [Player]: number }, -- racha de victorias al empezar (para el progreso)
	summaries: { [Player]: Progression.Summary }, -- progreso de cada uno al caer o al acabar
	map: TowerMaps.Map,
	arena: Folder,
	lava: LavaService.LavaService,
	items: TowerItems.TowerItems,
	guard: MovementGuard.MovementGuard,
	connections: { RBXScriptConnection },
	nucleus: { [Player]: number }, -- segundos seguidos encima del Núcleo
	baseMove: { [Player]: BaseMove },
	modifier: TowerRound.Modifier, -- modificador de esta ronda
	lastHit: { [Player]: { by: Player, at: number } }, -- último golpe recibido (para las eliminaciones)
	kills: { [Player]: number },
	bots: BotService.Bots?, -- rivales del juego (si hay pocos jugadores)
	botEntries: { RoundResults.Entry },
	botHits: { [Player]: { name: string, at: number } }, -- último empujón de un bot
	humans: number, -- jugadores reales al empezar
	duelAt: number?, -- segundo de la ronda en que empezó el duelo final
	duelFrom: number, -- altura de la lava en ese momento
	king: Player?, -- Rey del Caos: quien más elimina
	crowns: { [Player]: number }, -- reyes que ha tirado cada uno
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
local mapBallot: GhostVote.Ballot? = nil -- votación del mapa, abierta durante la cuenta atrás
local nextMap: TowerMaps.Map? = nil -- el elegido, desde que se cierra la votación
local lastMapId: string? = nil
local joinQueue: ((player: Player) -> boolean)? = nil -- la rellena start()
local started = false
local feedCount = 0 -- número del último aviso de eliminación (el cliente lo usa para no repetirlo)

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Altura de los pies del personaje (igual que en TowerItems).
local function feetOf(player: Player, root: BasePart): number
	local humanoid = humanoidOf(player)
	local hip = if humanoid then humanoid.HipHeight else 2
	return root.Position.Y - root.Size.Y / 2 - hip
end

-- El Núcleo del centro: losa de basalto con bordes de neón, un cristal que flota encima, un haz de luz
-- que se ve desde todas las torres y un cartel. Sus celdas quedan ocupadas para que no se construya dentro.
local NUCLEUS_COLOR = Color3.fromRGB(255, 150, 40)

local function buildNucleus(r: Round)
	local model = Instance.new("Model")
	model.Name = "Nucleus"
	local width = TowerRound.NUCLEUS_CELLS * TowerRound.CELL
	local center = Vector3.new(TowerRound.ARENA_X, TowerRound.NUCLEUS_Y, TowerRound.ARENA_Z)
	local top = TowerRound.NUCLEUS_Y + TowerRound.CELL / 2

	local function part(props: { [string]: any }): Part
		local p = Instance.new("Part")
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if props.Shape then
			p.Shape = props.Shape -- antes que el tamaño
		end
		for key, value in props do
			(p :: any)[key] = value
		end
		p.Parent = model
		return p
	end

	part({
		Name = "Slab",
		Size = Vector3.new(width, TowerRound.CELL, width),
		Position = center,
		Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(58, 40, 44),
	})
	-- Borde alrededor de la cara de arriba.
	for _, side in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
		local long = if side.X ~= 0 then Vector3.new(0.6, 0.6, width + 0.6) else Vector3.new(width + 0.6, 0.6, 0.6)
		part({
			Name = "Edge",
			Size = long,
			Position = Vector3.new(center.X, top, center.Z) + side * (width / 2),
			Material = Enum.Material.SmoothPlastic,
			Color = NUCLEUS_COLOR:Lerp(Color3.new(0, 0, 0), 0.2),
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
	end
	-- Runa brillante en el suelo de la losa.
	part({
		Name = "Rune",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, width - 2, width - 2),
		CFrame = CFrame.new(center.X, top + 0.05, center.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 200, 90),
		Transparency = 0.85,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	-- Raíz de roca bajo la losa (decorado: no se puede pisar).
	part({
		Name = "Root",
		Size = Vector3.new(width * 0.6, 14, width * 0.6),
		CFrame = CFrame.new(center.X, top - TowerRound.CELL - 7, center.Z) * CFrame.Angles(0, math.rad(45), 0),
		Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(46, 32, 36),
		CanCollide = false,
		CanQuery = false,
	})
	-- Cristal que flota por encima de las cabezas y haz de luz hacia el cielo.
	local crystal = part({
		Name = "Crystal",
		Size = Vector3.new(2.6, 4.4, 2.6),
		CFrame = CFrame.new(center.X, top + 9, center.Z) * CFrame.Angles(0, math.rad(45), math.rad(12)),
		Material = Enum.Material.Neon,
		Color = NUCLEUS_COLOR:Lerp(Color3.new(0, 0, 0), 0.5),
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	local light = Instance.new("PointLight")
	light.Color = NUCLEUS_COLOR
	light.Range = 22
	light.Brightness = 1.8
	light.Parent = crystal
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120), NUCLEUS_COLOR)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.7, 0)
	sparks.Rate = 25
	sparks.Lifetime = NumberRange.new(1, 1.8)
	sparks.Speed = NumberRange.new(3, 7)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = crystal
	part({
		Name = "Beam",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(120, 1.4, 1.4),
		CFrame = CFrame.new(center.X, top + 9 + 60, center.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = NUCLEUS_COLOR,
		Transparency = 0.92,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
	})
	local sign = Instance.new("BillboardGui")
	sign.Name = "NucleusSign"
	sign.Size = UDim2.fromOffset(260, 56)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	sign.MaxDistance = 400
	sign.LightInfluence = 0
	sign.AlwaysOnTop = true
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.6)
	title.BackgroundTransparency = 1
	title.Text = "🔥 NÚCLEO"
	title.TextScaled = true
	title.Font = Enum.Font.FredokaOne
	title.TextColor3 = Color3.fromRGB(255, 210, 90)
	title.TextStrokeTransparency = 0.2
	title.Parent = sign
	local hint = Instance.new("TextLabel")
	hint.Position = UDim2.fromScale(0, 0.6)
	hint.Size = UDim2.fromScale(1, 0.4)
	hint.BackgroundTransparency = 1
	hint.Text = `Quédate encima: objeto gratis cada {TowerRound.NUCLEUS_SECONDS} s`
	hint.TextScaled = true
	hint.Font = Enum.Font.GothamBold
	hint.TextColor3 = Color3.new(1, 1, 1)
	hint.TextStrokeTransparency = 0.3
	hint.Parent = sign
	sign.Parent = crystal
	crystal:SetAttribute("SpinSpeed", 70)
	CollectionService:AddTag(crystal, "ChaosSpin")

	model.Parent = r.arena
	for _, cell in TowerRound.nucleusCells() do
		r.items:occupy(cell.x, cell.y, cell.z)
	end
end

-- Decoración de cada torre: runas del color del jugador en las cuatro caras, grietas con magma abajo y
-- rocas de basalto al pie. Sin colisión ni consultas: no cambia dónde se construye ni dónde se engancha.
local function decorPart(parent: Instance, props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Name = "TowerDecor"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = parent
	return part
end

local function rgb(c: TowerMaps.Rgb): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function stoneOf(map: TowerMaps.Map): Enum.Material
	return (Enum.Material :: any)[map.stone]
end

local function decorateTower(
	parent: Instance,
	x: number,
	z: number,
	width: number,
	bottom: number,
	color: Color3,
	map: TowerMaps.Map
)
	local dim = color:Lerp(Color3.new(0, 0, 0), 0.45) -- que se reconozca sin deslumbrar
	local half = width / 2
	local runeTop = TowerRound.TOWER_TOP - 3
	local runeBottom = math.max(bottom, TowerRound.lavaStart()) + 2
	local runeHeight = runeTop - runeBottom
	for side = 0, 3 do
		local yaw = side * math.pi / 2
		local face = CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0)
		-- Runa: una línea vertical con tres rombos.
		decorPart(parent, {
			Material = Enum.Material.SmoothPlastic,
			Color = dim,
			Transparency = 0.25,
			Size = Vector3.new(0.35, runeHeight, 0.2),
			CFrame = face * CFrame.new(0, runeBottom + runeHeight / 2, -half - 0.08),
		})
		for i = 1, 3 do
			local y = runeBottom + runeHeight * (i / 4)
			decorPart(parent, {
				Material = Enum.Material.Neon,
				Color = dim,
				Transparency = 0.1,
				Size = Vector3.new(1.4, 1.4, 0.2),
				CFrame = face * CFrame.new(0, y, -half - 0.1) * CFrame.Angles(0, 0, math.rad(45)),
			})
		end
		-- Grietas con magma cerca de la base.
		for _ = 1, 2 do
			local crackY = runeBottom + rng:NextNumber(0, 6)
			decorPart(parent, {
				Material = Enum.Material.Neon,
				Color = rgb(map.glow),
				Size = Vector3.new(rng:NextNumber(1.5, 3), 0.25, 0.15),
				CFrame = face
					* CFrame.new(rng:NextNumber(-half + 1.5, half - 1.5), crackY, -half - 0.06)
					* CFrame.Angles(0, 0, math.rad(rng:NextNumber(-40, 40))),
			})
		end
	end
	-- Rocas al pie de la torre, donde empieza la lava.
	local foot = TowerRound.lavaStart()
	for i = 1, 5 do
		local angle = (i / 5) * math.pi * 2 + rng:NextNumber(-0.4, 0.4)
		local size = rng:NextNumber(2.5, 4.5)
		decorPart(parent, {
			Material = stoneOf(map),
			Color = rgb(map.stoneColor):Lerp(Color3.new(0, 0, 0), 0.25),
			Size = Vector3.new(size, size * 0.8, size * 1.2),
			CFrame = CFrame.new(x + math.cos(angle) * (half + 0.8), foot + 0.5, z + math.sin(angle) * (half + 0.8))
				* CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6.28), rng:NextNumber(-0.5, 0.5)),
		})
	end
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

-- Apunta a alguien a la cola sin que pulse nada (la primera ronda de un jugador nuevo).
-- false = ya estaba en cola o jugando, o no cabe.
function RoundService.join(player: Player): boolean
	return joinQueue ~= nil and joinQueue(player)
end

function RoundService.start(options: Options)
	assert(not started, "RoundService.start solo se llama una vez")
	started = true

	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local knockbackRemote = remotes:WaitForChild("Knockback") :: RemoteEvent
	local useRemote = remotes:WaitForChild("TowerUse") :: RemoteEvent
	local resultsRemote = remotes:WaitForChild("RoundResults") :: RemoteEvent
	local promptPoint = Workspace:WaitForChild("TowerLobby"):WaitForChild("Pad"):WaitForChild("PromptPoint")

	-- Solo se escribe un atributo si cambia: así no se replica nada inútil cada tick.
	local function setState(name: string, value: any)
		if state:GetAttribute(name) ~= value then
			state:SetAttribute(name, value)
		end
	end

	-- Votos de cada mapa, para la pantalla ("" = votación cerrada).
	local function publishBallot()
		setState("MapVotes", if mapBallot then table.concat(GhostVote.tally(mapBallot), "|") else "")
	end

	local function removeFromQueue(player: Player)
		if mapBallot and mapBallot.votes[player.UserId] then
			mapBallot.votes[player.UserId] = nil
			publishBallot()
		end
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

	-- ===== Velocidad de la ronda =====

	-- Más velocidad mientras dura la ronda, la misma para todos: ni mascotas ni pociones dan ventaja.
	-- El servidor cambia el Humanoid: MovementGuard usa ese mismo valor como límite, así que el cambio no
	-- dispara la vigilancia.
	local function applyMove(r: Round, player: Player)
		local humanoid = humanoidOf(player)
		if humanoid == nil then
			return
		end
		r.baseMove[player] =
			{ walk = humanoid.WalkSpeed, jumpHeight = humanoid.JumpHeight, jumpPower = humanoid.JumpPower }
		humanoid.WalkSpeed *= 1 + TowerRound.WALK_BONUS
	end

	local function restoreMove(r: Round, player: Player)
		local base = r.baseMove[player]
		r.baseMove[player] = nil
		local humanoid = humanoidOf(player)
		if base and humanoid then
			humanoid.WalkSpeed = base.walk
			humanoid.JumpHeight = base.jumpHeight
			humanoid.JumpPower = base.jumpPower
		end
	end

	-- Multiplicador del premio: modificador de la ronda y eliminaciones conseguidas.
	local function rewardBoost(r: Round, player: Player): number
		local kills = TowerRound.killBonus(r.kills[player] or 0)
		local crowns = TowerRound.bountyBonus(r.crowns[player] or 0)
		return r.modifier.reward * kills * crowns
	end

	local function tellAlive(r: Round, message: string)
		for player in r.alive do
			options.notify(player, message)
		end
	end

	-- ===== Rey del Caos: la corona de quien más elimina =====

	local function setCrown(player: Player, crowned: boolean)
		player:SetAttribute("TowerKing", if crowned then true else nil)
		local character = player.Character
		local old = if character then character:FindFirstChild("KingCrown") else nil
		if old then
			old:Destroy()
		end
		local head = if character then character:FindFirstChild("Head") else nil
		if not crowned or character == nil or head == nil then
			return
		end
		local tag = Instance.new("BillboardGui")
		tag.Name = "KingCrown"
		tag.Size = UDim2.fromOffset(150, 64)
		tag.StudsOffset = Vector3.new(0, 4.4, 0) -- por encima del título
		tag.MaxDistance = 250
		tag.AlwaysOnTop = true
		tag.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.Text = "👑\nREY DEL CAOS"
		label.TextColor3 = Color3.fromRGB(255, 210, 70)
		label.TextStrokeTransparency = 0.2
		label.Parent = tag
		tag.Adornee = head
		tag.Parent = character
	end

	local function updateKing(r: Round)
		local kills = {}
		for player in r.alive do
			kills[player] = r.kills[player] or 0
		end
		local king = TowerRound.king(kills, r.king)
		if king == r.king then
			return
		end
		if r.king then
			setCrown(r.king, false)
		end
		r.king = king
		if king then
			setCrown(king, true)
			local percent = math.floor(TowerRound.BOUNTY_BONUS * 100)
			tellAlive(r, `👑 {king.DisplayName} es el Rey del Caos: túmbalo y ganas +{percent} % de premio`)
		end
	end

	-- Objeto al azar con los pesos del modificador de la ronda.
	local function rollFor(r: Round): TowerRound.Item
		return TowerRound.rollItemWith(r.modifier.weights, rng:NextNumber())
	end

	-- Una eliminación para `attacker` (aviso para todos, premio y misión). Vale igual tirar a un bot.
	local function awardKill(r: Round, attacker: Player, victimName: string, victim: Player?)
		local kills = (r.kills[attacker] or 0) + 1
		r.kills[attacker] = kills
		feedCount += 1
		setState("Feed", `{feedCount}|{attacker.UserId}|{attacker.DisplayName}|{victimName}|{kills}`)
		if options.quest then
			options.quest(attacker, "kill", 1)
		end
		if r.alive[attacker] then
			local bonus = math.floor((TowerRound.killBonus(kills) - 1) * 100 + 0.5)
			local title = TowerRound.killTitle(kills)
			options.notify(attacker, `💥 {title} Has tirado a {victimName} · premio +{bonus} %`)
		end
		if victim and victim == r.king then
			r.crowns[attacker] = (r.crowns[attacker] or 0) + 1
			tellAlive(r, `👑 ¡{attacker.DisplayName} ha destronado a {victimName}!`)
		end
		updateKing(r)
	end

	-- Si cae poco después de que otro le golpeara, la eliminación es de ese otro: se anuncia a todos.
	local function creditElimination(r: Round, victim: Player)
		local hit = r.lastHit[victim]
		local botHit = r.botHits[victim]
		r.lastHit[victim] = nil
		r.botHits[victim] = nil
		if hit and TowerRound.creditFor(hit.at, os.clock()) and r.entries[hit.by] then
			awardKill(r, hit.by, victim.DisplayName, victim)
			options.notify(victim, `💥 {hit.by.DisplayName} te ha eliminado`)
		elseif botHit and TowerRound.creditFor(botHit.at, os.clock()) then
			feedCount += 1
			setState("Feed", `{feedCount}|0|🤖 {botHit.name}|{victim.DisplayName}|1`)
			options.notify(victim, `💥 🤖 {botHit.name} te ha eliminado`)
		end
	end

	local function eliminate(player: Player, reason: "cayo" | "salio")
		local r = round
		if r == nil or not r.alive[player] then
			return -- ya eliminado: nada se hace dos veces
		end
		local elapsed = math.max(0, os.clock() - r.startClock)
		r.alive[player] = nil
		r.missing[player] = nil
		local entry = r.entries[player]
		entry.eliminatedAt = elapsed
		entry.left = reason == "salio"
		r.items:clear(player)
		r.guard:forget(player)
		restoreMove(r, player)
		if reason == "cayo" then
			creditElimination(r, player)
		end
		updateKing(r) -- si caía el rey, la corona pasa al siguiente (o a nadie)
		if reason == "cayo" then
			player:SetAttribute("InTowerRound", false)
			player:SetAttribute("NucleusProgress", nil)
			sendHome(player)
			local summary = options.progress.finish(player, r.previousStreak[player] or 0, false, elapsed)
			if summary then
				r.summaries[player] = summary
			end
			-- Quien abandona no cobra: así salir y volver a entrar no da premios gratis.
			entry.reward = options.rewards:grant(r.id, player, "participar", rewardBoost(r, player))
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
		if r.king then
			setCrown(r.king, false)
		end
		setState("Duel", false)
		local elapsed = math.min(os.clock() - r.startClock, TowerRound.ROUND_SECONDS)

		local winners: { string } = {}
		for _, player in alivePlayers(r) do
			r.items:clear(player)
			restoreMove(r, player)
			player:SetAttribute("InTowerRound", false)
			player:SetAttribute("NucleusProgress", nil)
			sendHome(player)
			local entry = r.entries[player]
			-- Ganar solo contra bots paga el premio, pero no cuenta como victoria (ni para el ranking).
			local won = r.humans >= 2
			local summary = options.progress.finish(player, r.previousStreak[player] or 0, won, elapsed)
			if summary then
				r.summaries[player] = summary
			end
			local bonus = (if summary then summary.bonus else 1) * rewardBoost(r, player)
			entry.reward = options.rewards:grant(r.id, player, "ganador", bonus)
			table.insert(winners, player.DisplayName)
		end

		local list: { RoundResults.Entry } = {}
		for _, entry in r.entries do
			table.insert(list, entry)
		end
		for _, entry in r.botEntries do
			table.insert(list, entry)
		end
		local rows = RoundResults.rank(list, elapsed)
		local title = RoundResults.title(outcome, winners)
		local botWinners = if r.bots then r.bots:aliveNames() else {}
		if #winners == 0 and #botWinners > 0 then
			title = if #botWinners == 1 then `🤖 ¡{botWinners[1]} gana la ronda!` else "🤖 ¡Ganan los bots!"
		elseif #winners > 0 and #botWinners > 0 and outcome == "tiempo" then
			title = `{title} (y {#botWinners} bots)`
		end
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
		if r.bots then
			r.bots:destroy()
		end
		r.guard:destroy()
		r.arena:Destroy()
		options.rewards:forgetRound(r.id)
		resultsUntil = os.clock() + TowerRound.RESULTS_SECONDS
		print(`[RoundService] ronda {r.id} terminada ({outcome}, {#winners} en pie)`)
		RoundService.roundEnded:fire(r.id, outcome, rows)
	end

	-- Cambia a un jugador de sitio sin que la vigilancia lo tome por una trampa.
	local function teleport(r: Round, player: Player, position: Vector3)
		local root = rootOf(player)
		local character = player.Character
		if root and character and r.alive[player] then
			root.AssemblyLinearVelocity = Vector3.zero
			character:PivotTo(CFrame.new(position) * root.CFrame.Rotation)
			r.guard:reset(player)
		end
	end

	-- Los vivos que pisan suelo: quien va por el aire no se cambia de sitio (caería seguro).
	local function standing(r: Round): { Standing }
		local list: { Standing } = {}
		for _, player in alivePlayers(r) do
			local root, humanoid = rootOf(player), humanoidOf(player)
			if root and humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
				table.insert(list, {
					position = root.Position,
					move = function(position)
						teleport(r, player, position)
					end,
				})
			end
		end
		local bots = if r.bots then r.bots:targets() else {}
		for _, bot in bots do
			local root = bot.root()
			local humanoid = if root and root.Parent then root.Parent:FindFirstChildOfClass("Humanoid") else nil
			if root and humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
				table.insert(list, { position = root.Position, move = bot.move })
			end
		end
		return list
	end

	-- ===== Cuenta atrás en la torre =====

	-- Deja al jugador quieto, con los pies en su torre: llegue corriendo o no, no se cae al aparecer.
	local function hold(player: Player)
		local root = rootOf(player)
		local character = player.Character
		if root and character then
			root.AssemblyLinearVelocity = Vector3.zero
			character:PivotTo(character:GetPivot() - Vector3.new(0, feetOf(player, root) - TowerRound.TOWER_TOP, 0))
			root.Anchored = true
		end
	end

	-- "¡Ya!": la ronda empieza a contar ahora.
	local function release(r: Round)
		r.releaseAt = nil
		for _, player in alivePlayers(r) do
			local root = rootOf(player)
			if root then
				root.Anchored = false
				root:SetNetworkOwner(player)
			end
			r.guard:reset(player)
		end
		setState("StartIn", 0)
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
		if #players < TowerBots.minPlayers(TowerRound.minPlayers(RunService:IsStudio())) then
			return
		end
		-- Con pocos jugadores entran bots hasta completar la ronda.
		local botCount = TowerBots.botsFor(#players)
		local total = #players + botCount

		roundCount += 1
		local map = nextMap or TowerMaps.random(rng:NextNumber(), lastMapId)
		nextMap = nil
		lastMapId = map.id
		TowerRound.setCenter(map.x, map.z) -- antes de colocar nada
		setState("Map", map.id)
		local arena = Instance.new("Folder")
		arena.Name = "TowerArena"
		local r: Round = {
			id = roundCount,
			started = total,
			startClock = os.clock(),
			releaseAt = nil,
			nextItemAt = 0, -- se pone al elegir el modificador
			levelIndex = 1,
			alive = {},
			entries = {},
			missing = {},
			previousStreak = {},
			summaries = {},
			arena = arena,
			map = map,
			lava = LavaService.new(arena, map.id),
			items = nil :: any,
			guard = MovementGuard.new({ remote = knockbackRemote, notify = options.notify }),
			connections = {},
			nucleus = {},
			baseMove = {},
			modifier = TowerRound.pickModifier(rng:NextNumber()),
			lastHit = {},
			kills = {},
			bots = nil,
			botEntries = {},
			botHits = {},
			humans = #players,
			duelAt = nil,
			duelFrom = TowerRound.lavaStart(),
			king = nil,
			crowns = {},
		}
		r.nextItemAt = DifficultyManager.itemSecondsAt(0) * r.modifier.itemSpeed
		setState("Modifier", r.modifier.id)
		r.items = TowerItems.new(arena, {
			isAlive = function(player)
				return r.alive[player] == true
			end,
			alivePlayers = function()
				return alivePlayers(r)
			end,
			notify = options.notify,
			knockback = function(player, velocity, seconds)
				r.guard:push(player, velocity, seconds)
			end,
			teleport = function(player, position)
				teleport(r, player, position)
			end,
			hit = function(attacker, victim)
				if r.alive[attacker] and r.alive[victim] then
					r.lastHit[victim] = { by = attacker, at = os.clock() }
				end
			end,
			bots = function()
				return if r.bots then r.bots:targets() else {}
			end,
		})

		local bottom = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
		-- Cada ronda, una forma de arena distinta a la anterior.
		local arenaDef = TowerRound.pickArena(rng:NextNumber(), lastArenaId)
		lastArenaId = arenaDef.id
		setState("Arena", arenaDef.name)
		local layout = TowerRound.layout(arenaDef.id, total)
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
		buildNucleus(r)
		local botHomes: { { home: Vector3, color: Color3 } } = {}
		for index, pos in towers do
			local centerX, centerZ = TowerRound.towerCenter(pos.x, pos.z)
			local tower = Instance.new("Part")
			tower.Name = "Tower"
			tower.Anchored = true
			local width = TowerRound.CELL * TowerRound.TOWER_CELLS
			tower.Size = Vector3.new(width, TowerRound.TOWER_HEIGHT, width)
			tower.Position = Vector3.new(centerX, bottom + TowerRound.TOWER_HEIGHT / 2, centerZ)
			tower.Material = stoneOf(map)
			tower.Color = rgb(map.stoneColor)
			tower.Parent = arena
			-- Anillo con el color del jugador cerca de la cima: se reconoce cada torre de lejos.
			local band = Instance.new("Part")
			band.Name = "TowerBand"
			band.Anchored = true
			band.CanCollide = false
			band.CanQuery = false
			band.CanTouch = false
			band.CastShadow = false
			band.Material = Enum.Material.SmoothPlastic
			band.Color = COLORS[(index - 1) % #COLORS + 1]
			band.Size = Vector3.new(width + 0.3, 0.6, width + 0.3)
			band.Position = Vector3.new(centerX, TowerRound.TOWER_TOP - 1.2, centerZ)
			band.Parent = arena
			decorateTower(arena, centerX, centerZ, width, bottom, COLORS[(index - 1) % #COLORS + 1], map)
			for _, cell in TowerRound.towerCells(pos.x, pos.z) do
				for y = bottom + TowerRound.CELL / 2, TowerRound.TOWER_TOP, TowerRound.CELL do
					r.items:occupy(cell.x, y, cell.z)
				end
			end

			local player = players[index]
			if player == nil then
				-- Torre de un bot.
				table.insert(botHomes, {
					home = Vector3.new(centerX, TowerRound.TOWER_TOP + 4, centerZ),
					color = COLORS[(index - 1) % #COLORS + 1],
				})
				continue
			end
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
		local releaseAt = os.clock() + TowerRound.START_SECONDS
		r.releaseAt = releaseAt
		r.startClock = releaseAt
		setState("StartIn", TowerRound.START_SECONDS)
		for index, pos in towers do
			if players[index] == nil then
				continue
			end
			local character = players[index].Character
			if character then
				local centerX, centerZ = TowerRound.towerCenter(pos.x, pos.z)
				character:PivotTo(CFrame.new(centerX, TowerRound.TOWER_TOP + 4, centerZ))
			end
			hold(players[index])
			r.guard:reset(players[index])
			-- Para empezar, a todos les tocan bloques: sin ellos no se puede salir de la torre.
			r.items:give(players[index], TowerRound.item("bloques") :: TowerRound.Item)
			-- Los del modificador de la ronda.
			for _, itemId in r.modifier.startItems do
				local item = TowerRound.item(itemId)
				if item then
					r.items:give(players[index], item)
				end
			end
			applyMove(r, players[index])
		end
		if botCount > 0 then
			local bots = BotService.new(arena, {
				items = r.items,
				lavaHeight = function()
					return r.lava:height()
				end,
				humans = function()
					return alivePlayers(r)
				end,
				isShielded = function(player)
					return r.items:isShielded(player)
				end,
				knockPlayer = function(player, velocity)
					r.guard:push(player, velocity)
				end,
				botHit = function(victim, botName)
					r.botHits[victim] = { name = botName, at = os.clock() }
				end,
				eliminated = function(name, attacker)
					for _, entry in r.botEntries do
						if entry.name == `🤖 {name}` and entry.eliminatedAt == nil then
							entry.eliminatedAt = os.clock() - r.startClock
						end
					end
					if attacker and r.entries[attacker] then
						awardKill(r, attacker, `🤖 {name}`)
					end
				end,
				notify = options.notify,
			})
			r.bots = bots
			local rolls = {}
			for i = 1, botCount do
				rolls[i] = rng:NextNumber()
			end
			for i, name in TowerBots.pickNames(botCount, rolls) do
				local spot = botHomes[i]
				if spot and bots:add(name, spot.color, spot.home) then
					table.insert(r.botEntries, { userId = -i, name = `🤖 {name}`, reward = 0 })
				else
					r.started -= 1 -- no se pudo crear: la ronda cuenta uno menos
				end
			end
			if #r.botEntries > 0 then
				local names = table.concat(bots:aliveNames(), ", ")
				for _, player in players do
					options.notify(player, `🤖 Rivales del juego: {names}`)
				end
			end
		end
		print(
			`[RoundService] ronda {r.id} empieza con {#players} jugadores y {#r.botEntries} bots en {map.name} ({arenaDef.name})`
		)
		for _, player in players do
			options.notify(player, `{map.icon} {map.name}: {map.description} · Arena {arenaDef.name}`)
			options.notify(player, `{r.modifier.emoji} Ronda: {r.modifier.name} · {r.modifier.description}`)
		end
		local context: RoundContext = {
			map = map,
			arena = arena,
			items = r.items,
			lava = r.lava,
			alivePlayers = function()
				return alivePlayers(r)
			end,
			isAlive = function(player)
				return r.alive[player] == true
			end,
			knockback = function(player, velocity, seconds)
				r.guard:push(player, velocity, seconds)
			end,
			standing = function()
				return standing(r)
			end,
		}
		RoundService.roundStarted:fire(r.id, players, context)
	end

	-- ===== Duelo final: quedan 2, la lava sube sin parar y los objetos llegan el doble de rápido =====

	local function startDuel(r: Round, elapsed: number)
		r.duelAt = elapsed
		r.duelFrom = r.lava:height()
		r.nextItemAt = math.min(r.nextItemAt, elapsed + 3)
		setState("Duel", true)
		for _, player in alivePlayers(r) do
			for _, itemId in TowerRound.DUEL_ITEMS do
				local item = TowerRound.item(itemId)
				if item then
					r.items:give(player, item)
				end
			end
		end
		tellAlive(r, `⚔️ ¡DUELO FINAL! {r.map.hazard} ya no para: solo puede quedar uno`)
		print(`[RoundService] ronda {r.id}: duelo final a los {math.floor(elapsed)} s`)
	end

	local function itemInterval(r: Round, elapsed: number): number
		local duel = if r.duelAt then TowerRound.DUEL_ITEM_SPEED else 1
		return DifficultyManager.itemSecondsAt(elapsed) * r.modifier.itemSpeed * duel
	end

	-- ===== Un paso de la ronda (cada TICK) =====

	local function tickRound(r: Round)
		if r.releaseAt then
			local left = math.ceil(r.releaseAt - os.clock())
			if left > 0 then
				setState("Phase", "ronda")
				setState("Alive", #alivePlayers(r) + (if r.bots then #r.bots:aliveNames() else 0))
				setState("TimeLeft", TowerRound.ROUND_SECONDS)
				-- Los valores del segundo 0: si no, se verían los de la ronda anterior.
				local first = DifficultyManager.levelAt(0)
				setState("Difficulty", first.name)
				setState("ItemIn", math.ceil(r.nextItemAt))
				setState("LavaIn", math.ceil(DifficultyManager.lavaStartsAt() or 0))
				setState("StartIn", left)
				return
			end
			release(r)
		end
		local elapsed = os.clock() - r.startClock
		if r.duelAt then
			-- A saltos de medio stud: así no se anima la lava en cada tick.
			r.lava:setFloor(math.floor(TowerRound.duelLava(r.duelFrom, elapsed - r.duelAt) * 2) / 2)
		end
		r.lava:update(elapsed)
		r.guard:sample(alivePlayers(r))
		if r.bots then
			r.bots:tick()
		end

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
				elseif TowerRound.onNucleus(root.Position.X, feetOf(player, root), root.Position.Z) then
					-- En el Núcleo: cada NUCLEUS_SECONDS seguidos, un objeto gratis.
					local seconds, earned = TowerRound.nucleusTick(r.nucleus[player] or 0, TICK)
					r.nucleus[player] = seconds
					player:SetAttribute("NucleusProgress", seconds / TowerRound.NUCLEUS_SECONDS)
					if options.quest then
						options.quest(player, "nucleus", TICK)
					end
					for _ = 1, earned do
						r.items:give(player, rollFor(r))
					end
				elseif r.nucleus[player] then
					r.nucleus[player] = nil
					player:SetAttribute("NucleusProgress", nil)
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
			r.nextItemAt += itemInterval(r, elapsed)
			if r.bots then
				r.bots:refill()
			end
			for player in r.alive do
				r.items:give(player, rollFor(r))
			end
		end

		local humansAlive = #alivePlayers(r)
		local alive = humansAlive + (if r.bots then #r.bots:aliveNames() else 0)
		if r.duelAt == nil and humansAlive > 0 and TowerRound.isDuel(alive, r.started) then
			startDuel(r, elapsed)
		end
		local lavaStartsAt = DifficultyManager.lavaStartsAt() or math.huge
		setState("Phase", "ronda")
		setState("Alive", alive)
		setState("Difficulty", level.name)
		setState("TimeLeft", math.max(0, math.ceil(TowerRound.ROUND_SECONDS - elapsed)))
		setState("ItemIn", math.max(0, math.ceil(r.nextItemAt - elapsed)))
		setState("LavaIn", if r.duelAt then 0 else math.max(0, math.ceil(lavaStartsAt - elapsed)))

		local outcome = TowerRound.outcome(alive, r.started, elapsed)
		if outcome == "sigue" and humansAlive == 0 then
			outcome = "nadie" -- solo quedan bots: no tiene gracia seguir
		end
		if outcome ~= "sigue" then
			endRound(outcome)
		end
	end

	local function tickLobby()
		local needed = TowerBots.minPlayers(TowerRound.minPlayers(RunService:IsStudio()))
		if os.clock() < resultsUntil then
			setState("Phase", "resultados")
		elseif #queue >= needed then
			if countdownEnd == nil then
				countdownEnd = os.clock() + TowerRound.COUNTDOWN_SECONDS
				mapBallot = GhostVote.open(TowerMaps.ids())
				publishBallot()
			end
			local left = math.max(0, math.ceil((countdownEnd :: number) - os.clock()))
			if mapBallot and left <= TowerMaps.VOTE_CLOSES then
				local winner = GhostVote.winner(mapBallot, rng:NextNumber())
				local map = if winner then TowerMaps.get(winner) else TowerMaps.random(rng:NextNumber(), lastMapId)
				nextMap = map
				mapBallot = nil
				publishBallot()
				setState("Map", map.id) -- antes que Countdown: el cartel de la plaza lo lee
			end
			setState("Phase", "cuenta")
			setState("Countdown", left)
			if left == 0 then
				countdownEnd = nil
				startRound()
			end
		else
			countdownEnd = nil
			mapBallot = nil
			nextMap = nil
			publishBallot()
			setState("Phase", "espera")
		end
		setState("Queued", #queue)
		setState("Needed", needed)
	end

	-- ===== Cola (aviso en el punto de entrada del hub) =====

	local function enqueue(player: Player): boolean
		if player.Parent == nil or RoundService.isPlaying(player) or table.find(queue, player) then
			return false
		end
		if #queue >= TowerRound.MAX_PLAYERS then
			options.notify(player, "La cola está llena, espera a la siguiente ronda")
			return false
		end
		table.insert(queue, player)
		player:SetAttribute("TowerQueued", true)
		RoundService.queued:fire(player)
		return true
	end
	joinQueue = enqueue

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
		if enqueue(player) then
			options.notify(player, "Estás en la cola de Torres del Caos")
		end
	end

	-- Botón "Jugar" de la pantalla: lo mismo que el aviso del hub, sin tener que ir andando.
	local queueRemote = remotes:WaitForChild("TowerQueue") :: RemoteEvent
	queueRemote.OnServerEvent:Connect(toggleQueue)
	local mapRemote = remotes:WaitForChild("MapVote") :: RemoteEvent
	mapRemote.OnServerEvent:Connect(function(player: Player, choice: any)
		if mapBallot and table.find(queue, player) and GhostVote.cast(mapBallot, player.UserId, choice) then
			publishBallot()
		end
	end)
	useRemote.OnServerEvent:Connect(function(player: Player, aim: unknown)
		if round and round.alive[player] and round.releaseAt == nil then
			round.items:use(player, aim)
		end
	end)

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
