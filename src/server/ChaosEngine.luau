--!strict
-- ChaosEngine: eventos caóticos durante las rondas de Torres del Caos.
-- Se engancha a las señales de RoundService (no toca el código de la ronda). Qué evento sale y cuándo
-- lo deciden ChaosEvents (catálogo, sorteo y reloj, con tests) y el nivel de DifficultyManager.
-- Aquí está lo que hace cada evento en el mundo. Para añadir uno: entrada en ChaosEvents.EVENTS y su
-- función en HANDLERS con el mismo id.
-- Los eliminados ("fantasmas") eligen el próximo evento entre tres: ver GhostVote.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local GhostVote = require(ReplicatedStorage.Shared.GhostVote)
local Signal = require(ReplicatedStorage.Shared.Signal)
local StoreAssets = require(ReplicatedStorage.Shared.StoreAssets)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local RoundService = require(script.Parent.RoundService)

local ChaosEngine = {}

-- Señal pública: (roundId, event) cuando empieza un evento (para analíticas, sonidos, logros…).
ChaosEngine.eventStarted = Signal.new()

local SUPER_JUMP = 2 -- multiplicador de la altura de salto
local GUST_SECONDS = 2
local GUST_SPEED = 6 -- studs/s durante el empujón de cada ráfaga (≈1.5 studs)
local SURGE_STUDS = 8
local CRUMBLE_FRACTION = 1 / 3
local QUAKE_SHAKE_SECONDS = 1
local LIGHTNING_PUSH = 30
local LIGHTNING_COLOR = Color3.fromRGB(170, 220, 255)

type Context = RoundService.RoundContext

-- Lo que devuelve un evento al empezar. Todo opcional.
type Handle = {
	tick: ((elapsed: number) -> ())?, -- cada TICK mientras dura
	removePlayer: ((player: Player) -> ())?, -- un jugador queda eliminado mientras dura
	stop: (() -> ())?, -- se acaba (o se acaba la ronda): deshacer lo que haya cambiado
	isDone: (() -> boolean)?, -- true = se acaba ya, sin esperar a su duración
}

type Tools = { rng: Random, notify: (player: Player, message: string) -> () }

type Active = { event: ChaosEvents.Event, endsAt: number, handle: Handle }

type RoundState = {
	id: number,
	context: Context,
	clock: ChaosEvents.Clock,
	pending: ChaosEvents.Event?,
	lastId: string?,
	active: { Active },
	ghosts: { [Player]: boolean }, -- eliminados de esta ronda que siguen en el juego
	ballot: GhostVote.Ballot?,
}

export type Options = {
	notify: (player: Player, message: string) -> (),
}

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local CHEST_COLOR = Color3.fromRGB(255, 200, 60)

-- Dónde cae el cofre: un hueco libre de 3x3 dentro de la arena, lo más justo posible para los vivos.
local function chestSpot(context: Context, rng: Random): Vector3?
	local lowest = math.max(TowerRound.TOWER_TOP, context.lava:height() + ChaosEvents.CHEST_LAVA_GAP)
	local y = TowerRound.blockY(math.min(lowest, TowerRound.lavaMax() - TowerRound.CELL))
	local spots: { ChaosEvents.Spot } = {}
	for _ = 1, 60 do
		local angle = rng:NextNumber(0, 2 * math.pi)
		local radius = rng:NextNumber(ChaosEvents.CHEST_MIN_RADIUS, ChaosEvents.CHEST_MAX_RADIUS)
		local x = TowerRound.snap(TowerRound.ARENA_X + math.cos(angle) * radius)
		local z = TowerRound.snap(TowerRound.ARENA_Z + math.sin(angle) * radius)
		local free = true
		for _, cell in TowerRound.towerCells(x, z) do
			free = free and context.items:isFree(cell.x, y, cell.z)
		end
		if free then
			table.insert(spots, { x = x, z = z })
		end
		if #spots >= 12 then
			break
		end
	end
	local players: { ChaosEvents.Spot } = {}
	for _, standing in context.standing() do
		table.insert(players, { x = standing.position.X, z = standing.position.Z })
	end
	local index = ChaosEvents.fairSpot(spots, players, ChaosEvents.CHEST_MIN_GAP)
	return if index then Vector3.new(spots[index].x, y, spots[index].z) else nil
end

local function buildChest(position: Vector3): BasePart
	local model = StoreAssets.prop("Chest", 2.8, CFrame.new(position))
	local chest: BasePart = model or Instance.new("Part")
	chest.Name = "ChaosChest"
	if model == nil then
		chest.Size = Vector3.new(3, 2.4, 2.4)
		chest.Material = Enum.Material.Foil
		chest.Color = CHEST_COLOR
	end
	chest.Position = position
	chest.Anchored = true
	chest.CanCollide = false
	chest.CanQuery = false
	chest.CanTouch = false
	if model == nil then
		local band = Instance.new("SelectionBox")
		band.Adornee = chest
		band.Color3 = Color3.fromRGB(120, 60, 220)
		band.LineThickness = 0.12
		band.Parent = chest
	end
	local light = Instance.new("PointLight")
	light.Color = CHEST_COLOR
	light.Range = 18
	light.Brightness = 1.2
	light.Parent = chest
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(CHEST_COLOR)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.8, 0)
	sparks.Rate = 25
	sparks.Lifetime = NumberRange.new(0.8, 1.4)
	sparks.Speed = NumberRange.new(4, 8)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = chest
	local sign = Instance.new("BillboardGui")
	sign.Name = "ChestSign"
	sign.Size = UDim2.fromOffset(200, 46)
	sign.StudsOffsetWorldSpace = Vector3.new(0, 4.5, 0)
	sign.MaxDistance = 400
	sign.AlwaysOnTop = true
	sign.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = "🎁 COFRE DEL CAOS"
	label.TextColor3 = CHEST_COLOR
	label.TextStrokeTransparency = 0.2
	label.Parent = sign
	sign.Parent = chest
	chest:SetAttribute("SpinSpeed", 90)
	CollectionService:AddTag(chest, "ChaosSpin")
	return chest
end

local HANDLERS: { [string]: (context: Context, tools: Tools) -> Handle } = {
	-- Cofre: aparece sobre una losa a medio camino de todos. El primero en tocarlo se lleva el objeto.
	cofre = function(context, tools)
		local spot = chestSpot(context, tools.rng)
		if spot == nil then
			return {}
		end
		for _, cell in TowerRound.towerCells(spot.X, spot.Z) do
			context.items:placeBot(CHEST_COLOR, cell.x, spot.Y, cell.z)
		end
		local chest = buildChest(spot + Vector3.new(0, TowerRound.CELL / 2 + 2.4, 0))
		chest.Parent = context.arena
		local done = false
		return {
			tick = function()
				if done then
					return
				end
				for _, player in context.alivePlayers() do
					local character = player.Character
					local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
					if root and (root.Position - chest.Position).Magnitude <= ChaosEvents.CHEST_REACH then
						done = true
						local legendary = tools.rng:NextNumber() < ChaosEvents.CHEST_LEGENDARY
						local loot = TowerRound.item(if legendary then "agujero" else "cambiazo") :: TowerRound.Item
						context.items:give(player, loot)
						for _, other in context.alivePlayers() do
							tools.notify(other, `🎁 ¡{player.DisplayName} ha abierto el cofre: {loot.name}!`)
						end
						chest:Destroy()
						return
					end
				end
			end,
			isDone = function()
				return done
			end,
			stop = function()
				chest:Destroy()
			end,
		}
	end,

	-- Ruleta: todos los que pisan suelo (bots incluidos) pasan al sitio de otro.
	ruleta = function(context, tools)
		local list = context.standing()
		if #list < 2 then
			return {}
		end
		local positions = {}
		for i, standing in list do
			positions[i] = standing.position
		end
		for i, place in ChaosEvents.rotation(#list, tools.rng:NextNumber()) do
			list[i].move(positions[place])
		end
		return {}
	end,

	-- Bloques gratis para todos los que siguen en pie.
	lluvia = function(context)
		local bloques = TowerRound.item("bloques") :: TowerRound.Item
		for _, player in context.alivePlayers() do
			context.items:give(player, bloques)
		end
		return {}
	end,

	-- Salto doble de alto. Se deshace al acabar, y a quien cae antes, en cuanto cae.
	supersalto = function(context)
		local original: { [Player]: { humanoid: Humanoid, usePower: boolean, value: number } } = {}
		for _, player in context.alivePlayers() do
			local humanoid = humanoidOf(player)
			if humanoid then
				if humanoid.UseJumpPower then
					original[player] = { humanoid = humanoid, usePower = true, value = humanoid.JumpPower }
					humanoid.JumpPower *= math.sqrt(SUPER_JUMP) -- la altura crece con el cuadrado
				else
					original[player] = { humanoid = humanoid, usePower = false, value = humanoid.JumpHeight }
					humanoid.JumpHeight *= SUPER_JUMP
				end
			end
		end
		local function restore(player: Player)
			local saved = original[player]
			original[player] = nil
			if saved == nil or saved.humanoid.Parent == nil then
				return -- personaje nuevo: ya tiene el salto normal
			end
			if saved.usePower then
				saved.humanoid.JumpPower = saved.value
			else
				saved.humanoid.JumpHeight = saved.value
			end
		end
		return {
			removePlayer = restore,
			stop = function()
				for player in table.clone(original) do
					restore(player)
				end
			end,
		}
	end,

	-- Ráfagas en una dirección al azar cada GUST_SECONDS. El escudo protege.
	vendaval = function(context, tools)
		local angle = tools.rng:NextNumber(0, 2 * math.pi)
		local push = Vector3.new(math.cos(angle), 0, math.sin(angle)) * GUST_SPEED
		local nextGust = -math.huge
		return {
			tick = function(elapsed)
				if elapsed < nextGust then
					return
				end
				nextGust = elapsed + GUST_SECONDS
				for _, player in context.alivePlayers() do
					if not context.items:isShielded(player) then
						context.knockback(player, push)
					end
				end
			end,
		}
	end,

	-- Un tercio de los bloques construidos se pone rojo y cae (las torres no).
	fragiles = function(context, tools)
		context.items:crumble(CRUMBLE_FRACTION, tools.rng)
		return {}
	end,

	-- Niebla: solo se ve en cada cliente (Effects la pone y la quita). Aquí no cambia nada.
	niebla = function()
		return {}
	end,

	-- Terremoto: cada segundo se cae una parte de los bloques construidos. La sacudida la pone el cliente.
	terremoto = function(context, tools)
		local nextShake = -math.huge
		return {
			tick = function(elapsed)
				if elapsed < nextShake then
					return
				end
				nextShake = elapsed + QUAKE_SHAKE_SECONDS
				context.items:crumble(ChaosEvents.QUAKE_CRUMBLE, tools.rng)
			end,
		}
	end,

	-- Rayos: cada LIGHTNING_EVERY s un círculo rojo marca dónde está un jugador al azar; al poco cae el
	-- rayo ahí: rompe bloques y empuja a quien siga dentro. El que se mueve a tiempo se salva.
	rayos = function(context, tools)
		local nextStrike = -math.huge
		local stopped = false
		local warnings: { [BasePart]: boolean } = {}
		return {
			tick = function(elapsed)
				if elapsed < nextStrike then
					return
				end
				nextStrike = elapsed + ChaosEvents.LIGHTNING_EVERY
				local alive = context.alivePlayers()
				if #alive == 0 then
					return
				end
				local target = alive[tools.rng:NextInteger(1, #alive)]
				local character = target.Character
				local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
				if root == nil then
					return
				end
				local ground = root.Position - Vector3.new(0, 3, 0)
				local radius = ChaosEvents.LIGHTNING_RADIUS
				local mark = Instance.new("Part")
				mark.Name = "LightningWarning"
				mark.Shape = Enum.PartType.Cylinder
				mark.Anchored = true
				mark.CanCollide = false
				mark.CanQuery = false
				mark.CanTouch = false
				mark.Material = Enum.Material.Neon
				mark.Color = Color3.fromRGB(255, 50, 50)
				mark.Transparency = 0.35
				mark.Size = Vector3.new(0.3, radius * 2, radius * 2)
				mark.CFrame = CFrame.new(ground) * CFrame.Angles(0, 0, math.pi / 2)
				mark.Parent = context.arena
				warnings[mark] = true
				task.delay(ChaosEvents.LIGHTNING_WARNING, function()
					warnings[mark] = nil
					mark:Destroy()
					if stopped or context.arena.Parent == nil then
						return
					end
					local bolt = Instance.new("Part")
					bolt.Name = "LightningBolt"
					bolt.Anchored = true
					bolt.CanCollide = false
					bolt.CanQuery = false
					bolt.CanTouch = false
					bolt.Material = Enum.Material.Neon
					bolt.Color = LIGHTNING_COLOR
					bolt.Size = Vector3.new(0.8, 120, 0.8)
					bolt.Position = ground + Vector3.new(0, 60, 0)
					bolt.Parent = context.arena
					task.delay(0.3, function()
						bolt:Destroy()
					end)
					context.items:blast(ground, radius, LIGHTNING_COLOR)
					for _, hit in context.items:shockwave(ground, radius, LIGHTNING_PUSH, nil) do
						tools.notify(hit, "⚡ ¡Te ha alcanzado un rayo!")
					end
				end)
			end,
			stop = function()
				stopped = true
				for mark in warnings do
					mark:Destroy()
				end
				table.clear(warnings)
			end,
		}
	end,

	-- La lava sube de golpe durante el evento.
	oleada = function(context)
		context.lava:setSurge(SURGE_STUDS)
		return {
			stop = function()
				context.lava:setSurge(0)
			end,
		}
	end,
}

-- Para el test de integración: todo evento del catálogo tiene qué hacer.
function ChaosEngine.missingHandlers(): { string }
	local missing = {}
	for _, event in ChaosEvents.EVENTS do
		if HANDLERS[event.id] == nil then
			table.insert(missing, event.id)
		end
	end
	return missing
end

function ChaosEngine.start(options: Options)
	local missing = ChaosEngine.missingHandlers()
	assert(#missing == 0, `ChaosEngine: eventos sin HANDLER: {table.concat(missing, ", ")}`)

	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local tools: Tools = {
		rng = Random.new(),
		notify = options.notify,
	}
	local current: RoundState? = nil

	local function setState(name: string, value: any)
		if state:GetAttribute(name) ~= value then
			state:SetAttribute(name, value)
		end
	end

	local function showActive(r: RoundState)
		local names = {}
		for _, active in r.active do
			table.insert(names, active.event.name)
		end
		setState("ChaosActive", table.concat(names, " · "))
	end

	local function tell(r: RoundState, message: string)
		for _, player in r.context.alivePlayers() do
			options.notify(player, message)
		end
	end

	-- ===== Votación de los fantasmas =====

	local function publishBallot(r: RoundState)
		local ballot = r.ballot
		setState("GhostBallot", if ballot then table.concat(ballot.options, "|") else "")
		setState("GhostVotes", if ballot then table.concat(GhostVote.tally(ballot), "|") else "")
	end

	local function openBallot(r: RoundState, levelIndex: number)
		local pool, rolls = {}, {}
		for _, event in ChaosEvents.eligible(levelIndex, r.lastId) do
			table.insert(pool, event.id)
		end
		for i = 1, GhostVote.OPTIONS do
			rolls[i] = tools.rng:NextNumber()
		end
		r.ballot = GhostVote.open(GhostVote.pickOptions(pool, GhostVote.OPTIONS, rolls))
		publishBallot(r)
	end

	local function forgetGhost(r: RoundState, player: Player)
		r.ghosts[player] = nil
		player:SetAttribute("TowerGhost", nil)
	end

	local voteRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("GhostVote") :: RemoteEvent
	voteRemote.OnServerEvent:Connect(function(player: Player, choice: any)
		local r = current
		if r and r.ballot and r.ghosts[player] and GhostVote.cast(r.ballot, player.UserId, choice) then
			publishBallot(r)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		if current then
			current.ghosts[player] = nil
		end
	end)

	-- Ejecuta una parte de un evento sin que un fallo tumbe el motor ni la ronda.
	local function safely(what: string, fn: () -> ())
		local ok, err = pcall(fn)
		if not ok then
			warn(`[ChaosEngine] fallo en {what}: {err}`)
		end
	end

	local function launch(r: RoundState, event: ChaosEvents.Event, elapsed: number)
		local handle: Handle = {}
		safely(event.id, function()
			handle = HANDLERS[event.id](r.context, tools)
		end)
		r.lastId = event.id
		tell(r, `⚡ {event.name}: {event.description}`)
		if event.duration > 0 then
			table.insert(r.active, { event = event, endsAt = elapsed + event.duration, handle = handle })
			showActive(r)
		elseif handle.stop then
			safely(`{event.id}.stop`, handle.stop)
		end
		print(`[ChaosEngine] ronda {r.id}: {event.name}`)
		ChaosEngine.eventStarted:fire(r.id, event)
	end

	local function stopAll(r: RoundState)
		for _, active in r.active do
			if active.handle.stop then
				safely(`{active.event.id}.stop`, active.handle.stop)
			end
		end
		table.clear(r.active)
	end

	RoundService.roundStarted:connect(function(roundId: number, _players: { Player }, context: Context)
		current = {
			id = roundId,
			context = context,
			clock = ChaosEvents.newClock(),
			pending = nil,
			lastId = nil,
			active = {},
			ghosts = {},
			ballot = nil,
		}
		setState("GhostBallot", "")
		setState("GhostChose", false)
		setState("ChaosWarning", "")
		setState("ChaosActive", "")
	end)

	RoundService.roundTicked:connect(function(roundId: number, elapsed: number, levelIndex: number)
		local r = current
		if r == nil or r.id ~= roundId then
			return
		end
		-- Eventos en marcha: avanzan o se acaban.
		local ended = false
		for index = #r.active, 1, -1 do
			local active = r.active[index]
			local isDone = active.handle.isDone
			if elapsed >= active.endsAt or (isDone ~= nil and isDone()) then
				table.remove(r.active, index)
				ended = true
				if active.handle.stop then
					safely(`{active.event.id}.stop`, active.handle.stop)
				end
			elseif active.handle.tick then
				local tick = active.handle.tick
				safely(`{active.event.id}.tick`, function()
					tick(elapsed)
				end)
			end
		end
		if ended then
			showActive(r)
		end

		-- ¿Toca anunciar o lanzar uno nuevo?
		local level = DifficultyManager.LEVELS[levelIndex]
		local action = ChaosEvents.step(r.clock, elapsed, if level then level.chaosSeconds else 0)
		local nextAt = r.clock.nextAt
		if r.ballot == nil and nextAt and not r.clock.warned and next(r.ghosts) ~= nil then
			-- Se abre solo si queda tiempo de votar antes del aviso.
			local left = nextAt - elapsed
			if left <= GhostVote.SECONDS and left > ChaosEvents.WARNING_SECONDS + 1 then
				openBallot(r, levelIndex)
			end
		end
		if r.ballot and nextAt then
			setState("GhostLeft", math.max(0, math.ceil(nextAt - ChaosEvents.WARNING_SECONDS - elapsed)))
		end
		if action == "aviso" then
			local chosen = if r.ballot then GhostVote.winner(r.ballot, tools.rng:NextNumber()) else nil
			r.ballot = nil
			publishBallot(r)
			r.pending = if chosen
				then ChaosEvents.get(chosen)
				else ChaosEvents.pick(tools.rng:NextNumber(), levelIndex, r.lastId)
			setState("GhostChose", chosen ~= nil) -- antes que ChaosWarning: el cartel lo lee al salir
			local pending = r.pending
			if pending then
				setState("ChaosWarning", pending.name)
				local who = if chosen then "👻 Los fantasmas han elegido" else "⚠"
				tell(r, `{who} · En {ChaosEvents.WARNING_SECONDS} s: {pending.name}`)
			end
		elseif action == "lanzar" then
			local event = r.pending
			r.pending = nil
			setState("ChaosWarning", "")
			if event then
				launch(r, event, elapsed)
			end
		end
	end)

	RoundService.playerEliminated:connect(function(roundId: number, player: Player, reason: string)
		local r = current
		if r == nil or r.id ~= roundId then
			return
		end
		if reason == "cayo" and #r.context.alivePlayers() > 0 then
			r.ghosts[player] = true
			player:SetAttribute("TowerGhost", true)
		end
		for _, active in r.active do
			local removePlayer = active.handle.removePlayer
			if removePlayer then
				safely(`{active.event.id}.removePlayer`, function()
					removePlayer(player)
				end)
			end
		end
	end)

	RoundService.roundEnded:connect(function(roundId: number)
		local r = current
		if r == nil or r.id ~= roundId then
			return
		end
		current = nil
		for player in table.clone(r.ghosts) do
			forgetGhost(r, player)
		end
		setState("GhostBallot", "")
		setState("GhostChose", false)
		stopAll(r)
		setState("ChaosWarning", "")
		setState("ChaosActive", "")
	end)
end

return ChaosEngine
