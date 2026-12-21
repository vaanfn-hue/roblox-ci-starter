--!strict
-- ChaosEngine: eventos caóticos durante las rondas de Torres del Caos.
-- Se engancha a las señales de RoundService (no toca el código de la ronda). Qué evento sale y cuándo
-- lo deciden ChaosEvents (catálogo, sorteo y reloj, con tests) y el nivel de DifficultyManager.
-- Aquí está lo que hace cada evento en el mundo. Para añadir uno: entrada en ChaosEvents.EVENTS y su
-- función en HANDLERS con el mismo id.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local Signal = require(ReplicatedStorage.Shared.Signal)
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
local LIGHTNING_PUSH = 45
local LIGHTNING_COLOR = Color3.fromRGB(170, 220, 255)

type Context = RoundService.RoundContext

-- Lo que devuelve un evento al empezar. Todo opcional.
type Handle = {
	tick: ((elapsed: number) -> ())?, -- cada TICK mientras dura
	removePlayer: ((player: Player) -> ())?, -- un jugador queda eliminado mientras dura
	stop: (() -> ())?, -- se acaba (o se acaba la ronda): deshacer lo que haya cambiado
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
}

export type Options = {
	notify: (player: Player, message: string) -> (),
}

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local HANDLERS: { [string]: (context: Context, tools: Tools) -> Handle } = {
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
		}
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
			if elapsed >= active.endsAt then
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
		if action == "aviso" then
			r.pending = ChaosEvents.pick(tools.rng:NextNumber(), levelIndex, r.lastId)
			local pending = r.pending
			if pending then
				setState("ChaosWarning", pending.name)
				tell(r, `⚠ En {ChaosEvents.WARNING_SECONDS} s: {pending.name}`)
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

	RoundService.playerEliminated:connect(function(roundId: number, player: Player)
		local r = current
		if r == nil or r.id ~= roundId then
			return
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
		stopAll(r)
		setState("ChaosWarning", "")
		setState("ChaosActive", "")
	end)
end

return ChaosEngine
