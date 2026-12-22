--!strict
-- MovementGuard: vigilancia del movimiento durante una ronda de Torres del Caos (una por ronda).
-- Cada personaje lo mueve su propio cliente; el servidor no puede impedir una trampa, pero la comprueba:
--   · Empujones (Empujón y Vendaval): se mandan al cliente como siempre (así se sienten al instante),
--     y el servidor mira si el personaje se movió de verdad. Si no, el servidor toma el control del
--     personaje un instante y aplica el empujón él mismo. Ignorarlo con trampas ya no sirve.
--   · Velocidad y teletransportes: compara posiciones en cada paso de la ronda. Un aviso suelto puede
--     ser lag; varios seguidos devuelven al jugador a su última posición válida.
-- Las reglas (cuánto es "moverse de verdad", los límites y los avisos) están en MovementRules, con tests.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MovementRules = require(ReplicatedStorage.Shared.MovementRules)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local MovementGuard = {}
MovementGuard.__index = MovementGuard

local MAX_PING_WAIT = 1 -- s: con más lag que esto el resultado se decide igual
local CHECK_MARGIN = 0.3 -- s extra tras el empujón antes de decidir
local SPAWN_GRACE = 1.5 -- s sin vigilar tras moverle el servidor (inicio de ronda)

export type Options = {
	remote: RemoteEvent,
	notify: (player: Player, message: string) -> (),
}

type PendingPush = {
	player: Player,
	root: BasePart,
	start: Vector3,
	velocity: Vector3,
	expected: number,
	seconds: number?,
	best: number,
	deadline: number,
}

type Sample = { position: Vector3, time: number }

export type MovementGuard = {
	push: (self: MovementGuard, player: Player, velocity: Vector3, seconds: number?) -> (),
	sample: (self: MovementGuard, players: { Player }) -> (),
	reset: (self: MovementGuard, player: Player) -> (),
	forget: (self: MovementGuard, player: Player) -> (),
	destroy: (self: MovementGuard) -> (),
	stats: (self: MovementGuard) -> { enforced: number, corrected: number },
}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function walkSpeedOf(player: Player): number
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	-- El valor del servidor: si un tramposo cambia WalkSpeed en su cliente, aquí no se nota.
	return if humanoid then humanoid.WalkSpeed else 16
end

function MovementGuard.new(options: Options): MovementGuard
	local self = setmetatable({
		_options = options,
		_pending = {} :: { PendingPush },
		_lastPush = {} :: { [Player]: number },
		_lastSample = {} :: { [Player]: Sample },
		_valid = {} :: { [Player]: Vector3 },
		_graceUntil = {} :: { [Player]: number },
		_strikes = {} :: { [Player]: MovementRules.Strikes },
		_enforced = 0,
		_corrected = 0,
		_connection = nil :: RBXScriptConnection?,
	}, MovementGuard)
	return self :: any
end

-- Aplica el empujón desde el servidor: toma el control físico del personaje un instante.
function MovementGuard._enforce(self: any, player: Player, root: BasePart, velocity: Vector3, seconds: number?)
	self._enforced += 1
	self._lastPush[player] = os.clock()
	warn(`[MovementGuard] {player.Name} no aplicó un empujón: lo aplica el servidor`)
	local tookOwnership = pcall(function()
		root:SetNetworkOwner(nil)
	end)
	local attachment = Instance.new("Attachment")
	attachment.Name = "ServerPushAttachment"
	attachment.Parent = root
	local mover = Instance.new("LinearVelocity")
	mover.Name = "ServerPush"
	mover.Attachment0 = attachment
	mover.RelativeTo = Enum.ActuatorRelativeTo.World
	mover.MaxForce = math.huge
	if seconds then
		-- Lanzamiento (Arpón, Gancho): solo se fija la velocidad horizontal; la vertical la lleva la gravedad.
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		mover.PrimaryTangentAxis = Vector3.xAxis
		mover.SecondaryTangentAxis = Vector3.zAxis
		mover.PlaneVelocity = Vector2.new(velocity.X, velocity.Z)
		root.AssemblyLinearVelocity = velocity
	else
		mover.VectorVelocity = velocity
	end
	mover.Parent = root
	task.delay(seconds or MovementRules.PUSH_SECONDS, function()
		mover:Destroy()
		attachment:Destroy()
		if tookOwnership and root.Parent and player.Parent then
			pcall(function()
				root:SetNetworkOwner(player)
			end)
		end
	end)
end

function MovementGuard._watchPushes(self: any)
	if self._connection then
		return
	end
	self._connection = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local pending: { PendingPush } = self._pending
		for i = #pending, 1, -1 do
			local push = pending[i]
			if push.root.Parent == nil or push.player.Parent == nil then
				table.remove(pending, i)
				continue
			end
			local offset = push.root.Position - push.start
			local progress = MovementRules.progress(offset.X, offset.Z, push.velocity.X, push.velocity.Z)
			if progress > push.best then
				push.best = progress
			end
			if MovementRules.pushHonored(push.best, push.expected) then
				table.remove(pending, i) -- se movió: todo bien
			elseif now >= push.deadline then
				table.remove(pending, i)
				self:_enforce(push.player, push.root, push.velocity, push.seconds)
			end
		end
		if #pending == 0 and self._connection then
			self._connection:Disconnect()
			self._connection = nil
		end
	end)
end

function MovementGuard.push(self: any, player: Player, velocity: Vector3, seconds: number?)
	local root = rootOf(player)
	if root == nil then
		return
	end
	local now = os.clock()
	self._lastPush[player] = now
	self._options.remote:FireClient(player, velocity, seconds)
	local expected = MovementRules.expectedDistance(velocity.X, velocity.Z)
	if expected < MovementRules.MIN_EXPECTED then
		return
	end
	-- Ida y vuelta de la red + lo que dura el empujón + margen.
	local wait = MovementRules.PUSH_SECONDS + math.min(player:GetNetworkPing() * 2, MAX_PING_WAIT) + CHECK_MARGIN
	table.insert(self._pending, {
		player = player,
		root = root,
		start = root.Position,
		velocity = velocity,
		expected = expected,
		seconds = seconds,
		best = -math.huge,
		deadline = now + wait,
	})
	self:_watchPushes()
end

-- Un paso de vigilancia (lo llama la ronda en cada TICK con los jugadores vivos).
function MovementGuard.sample(self: any, players: { Player })
	local now = os.clock()
	for _, player in players do
		local root = rootOf(player)
		if root == nil or now < (self._graceUntil[player] or 0) then
			continue
		end
		local position = root.Position
		local last: Sample? = self._lastSample[player]
		self._lastSample[player] = { position = position, time = now }
		if last == nil then
			self._valid[player] = position
			continue
		end
		local pushed = now - (self._lastPush[player] or -math.huge) < MovementRules.PUSH_GRACE
		local limit = MovementRules.speedLimit(walkSpeedOf(player), pushed, TowerRound.PUSH_SPEED)
		local offset = position - last.position
		local verdict = MovementRules.checkStep(offset.X, offset.Z, now - last.time, limit)
		if verdict == "ok" then
			self._valid[player] = position
			continue
		end
		local strikes = self._strikes[player] or MovementRules.newStrikes()
		self._strikes[player] = strikes
		local count = MovementRules.addStrike(strikes, now)
		warn(`[MovementGuard] {player.Name}: movimiento {verdict} ({count}/{MovementRules.STRIKES_TO_CORRECT})`)
		if MovementRules.shouldCorrect(count, verdict) and self._valid[player] then
			self._corrected += 1
			self._strikes[player] = MovementRules.newStrikes()
			local back = self._valid[player] :: Vector3
			root.AssemblyLinearVelocity = Vector3.zero
			local character = player.Character :: Model
			character:PivotTo(CFrame.new(back) * root.CFrame.Rotation)
			self._lastSample[player] = { position = back, time = now }
			self._graceUntil[player] = now + 0.5
			self._options.notify(player, "Movimiento no válido: vuelves a tu sitio")
		end
	end
end

-- El servidor acaba de mover al jugador (inicio de ronda): se empieza a vigilar desde cero.
function MovementGuard.reset(self: any, player: Player)
	self._lastSample[player] = nil
	self._valid[player] = nil
	self._strikes[player] = nil
	self._graceUntil[player] = os.clock() + SPAWN_GRACE
end

-- Eliminado o fuera de la ronda: se olvida todo lo suyo.
function MovementGuard.forget(self: any, player: Player)
	self:reset(player)
	self._graceUntil[player] = nil
	self._lastPush[player] = nil
	local pending: { PendingPush } = self._pending
	for i = #pending, 1, -1 do
		if pending[i].player == player then
			table.remove(pending, i)
		end
	end
end

function MovementGuard.stats(self: any): { enforced: number, corrected: number }
	return { enforced = self._enforced, corrected = self._corrected }
end

function MovementGuard.destroy(self: any)
	if self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
	table.clear(self._pending)
end

return MovementGuard
