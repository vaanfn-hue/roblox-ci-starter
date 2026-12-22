--!strict
-- BotService: los rivales que controla el juego en una ronda de Torres del Caos (uno por ronda, vive
-- con la arena). Las decisiones están en TowerBots (lógica pura, con tests); aquí se mueven los
-- personajes. Todo lo hace el servidor: los bots son suyos (SetNetworkOwner(nil)), así que ningún
-- cliente puede moverlos.
--   · Suben poniendo bloques bajo sus pies cuando la lava se acerca.
--   · Tienden puentes hacia los jugadores y los empujan si los tienen a tiro.
--   · Los objetos de los jugadores (Empujón, Arpón, Bomba, rayos) les afectan igual que a cualquiera.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TowerBots = require(ReplicatedStorage.Shared.TowerBots)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local TowerItems = require(script.Parent.TowerItems)

local BotService = {}
BotService.__index = BotService

-- Animaciones R15 por defecto de Roblox (reposo y andar).
local IDLE_ANIMATION = "rbxassetid://507766388"
local WALK_ANIMATION = "rbxassetid://507777826"
local KILL_Y = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT - 6 -- por debajo de esto, ha caído

export type Context = {
	items: TowerItems.TowerItems,
	lavaHeight: () -> number,
	humans: () -> { Player }, -- jugadores vivos en la ronda
	isShielded: (player: Player) -> boolean,
	knockPlayer: (player: Player, velocity: Vector3) -> (),
	botHit: (victim: Player, botName: string) -> (), -- un bot ha golpeado a un jugador
	eliminated: (name: string, attacker: Player?) -> (), -- un bot ha caído (y quién lo tiró, si alguien)
	notify: (player: Player, message: string) -> (),
}

type Bot = {
	name: string,
	color: Color3,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	alive: boolean,
	blocks: number,
	nextBuild: number,
	nextPush: number,
	nextWander: number,
	knockedUntil: number,
	lastHitBy: Player?,
	lastHitAt: number,
}

export type Bots = {
	add: (self: Bots, name: string, color: Color3, home: Vector3) -> boolean,
	tick: (self: Bots) -> (),
	refill: (self: Bots) -> (),
	targets: (self: Bots) -> { TowerItems.BotTarget },
	aliveNames: (self: Bots) -> { string },
	destroy: (self: Bots) -> (),
}

local rng = Random.new()

function BotService.new(arena: Folder, context: Context): Bots
	local self = setmetatable({
		_arena = arena,
		_context = context,
		_bots = {} :: { Bot },
	}, BotService)
	return (self :: any) :: Bots
end

-- Personaje R15 con los colores del bot y su nombre encima.
local function buildModel(name: string, color: Color3): Model?
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = Color3.fromRGB(255, 205, 160)
	description.TorsoColor = color
	description.LeftArmColor = color
	description.RightArmColor = color
	description.LeftLegColor = color:Lerp(Color3.new(0, 0, 0), 0.35)
	description.RightLegColor = color:Lerp(Color3.new(0, 0, 0), 0.35)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or model == nil then
		warn(`[BotService] no se pudo crear el bot {name}: {model}`)
		return nil
	end
	model.Name = `Bot_{name}`
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = `🤖 {name}`
	humanoid.NameDisplayDistance = 80
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	-- Cartel propio encima de la cabeza (el juego oculta los nombres por defecto).
	local head = model:FindFirstChild("Head")
	if head then
		local tag = Instance.new("BillboardGui")
		tag.Name = "BotTag"
		tag.Size = UDim2.fromOffset(160, 34)
		tag.StudsOffset = Vector3.new(0, 2.6, 0)
		tag.MaxDistance = 120
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.Text = `🤖 {name}`
		label.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35)
		label.TextStrokeTransparency = 0.2
		label.Parent = tag
		tag.Adornee = head
		tag.Parent = model -- como el título de los jugadores: en el personaje, apuntando a la cabeza
	end
	return model
end

local function animate(humanoid: Humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local function load(id: string): AnimationTrack?
		local animation = Instance.new("Animation")
		animation.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(animation)
		end)
		return if ok then track else nil
	end
	local idle, walk = load(IDLE_ANIMATION), load(WALK_ANIMATION)
	if idle then
		idle.Looped = true
		idle:Play()
	end
	if walk then
		walk.Looped = true
		humanoid.Running:Connect(function(speed)
			if speed > 0.5 and not walk.IsPlaying then
				walk:Play(0.15)
			elseif speed <= 0.5 and walk.IsPlaying then
				walk:Stop(0.15)
			end
		end)
	end
end

function BotService.add(self: any, name: string, color: Color3, home: Vector3): boolean
	local model = buildModel(name, color)
	if model == nil then
		return false
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	model:PivotTo(CFrame.new(home))
	model.Parent = self._arena
	root:SetNetworkOwner(nil) -- lo simula el servidor: ningún cliente puede moverlo
	animate(humanoid)
	local now = os.clock()
	table.insert(self._bots, {
		name = name,
		color = color,
		model = model,
		humanoid = humanoid,
		root = root,
		alive = true,
		blocks = TowerBots.BLOCKS_START,
		nextBuild = now + 2,
		nextPush = now + TowerBots.between(TowerBots.PUSH_COOLDOWN, rng:NextNumber()),
		nextWander = now + TowerBots.between(TowerBots.WANDER_DELAY, rng:NextNumber()),
		knockedUntil = 0,
		lastHitBy = nil,
		lastHitAt = 0,
	})
	return true
end

local function feetOf(bot: Bot): number
	return bot.root.Position.Y - bot.root.Size.Y / 2 - bot.humanoid.HipHeight
end

-- Sube una celda: se eleva y pone un bloque bajo sus pies.
function BotService._climb(self: any, bot: Bot): boolean
	local x, z = TowerRound.snap(bot.root.Position.X), TowerRound.snap(bot.root.Position.Z)
	local y = TowerRound.blockY(feetOf(bot)) + TowerRound.CELL
	local items = self._context.items
	if not items:isFree(x, y, z) then
		return false
	end
	bot.model:PivotTo(bot.model:GetPivot() + Vector3.new(0, TowerRound.CELL + 0.3, 0))
	if not items:placeBot(bot.color, x, y, z) then
		return false
	end
	bot.blocks -= 1
	return true
end

-- Da un paso hacia una celda vecina, poniendo un bloque si allí no hay suelo. Nunca anda hacia el vacío.
function BotService._step(self: any, bot: Bot, dx: number, dz: number, gap: number)
	local x = TowerRound.snap(bot.root.Position.X) + dx * TowerRound.CELL
	local z = TowerRound.snap(bot.root.Position.Z) + dz * TowerRound.CELL
	local feet = feetOf(bot)
	local y = TowerRound.blockY(feet)
	if not TowerRound.canBuild(x, y, z) then
		return
	end
	local items = self._context.items
	if items:isFree(x, y, z) then
		if not TowerBots.shouldBridge(gap, bot.blocks) or not items:placeBot(bot.color, x, y, z) then
			return
		end
		bot.blocks -= 1
	end
	bot.humanoid:MoveTo(Vector3.new(x, feet + 3, z))
end

-- Empuja al jugador más cercano que tenga a tiro (si no tiene escudo).
function BotService._push(self: any, bot: Bot): boolean
	local context = self._context
	local humans = context.humans()
	local points: { TowerBots.Point } = {}
	local roots: { BasePart } = {}
	local players: { Player } = {}
	for _, player in humans do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if root then
			table.insert(points, { x = root.Position.X, y = root.Position.Y, z = root.Position.Z })
			table.insert(roots, root)
			table.insert(players, player)
		end
	end
	local here = bot.root.Position
	local index = TowerBots.pushTarget({ x = here.X, y = here.Y, z = here.Z }, points)
	if index == nil then
		return false
	end
	local player, targetRoot = players[index], roots[index]
	local flat = (targetRoot.Position - here) * Vector3.new(1, 0, 1)
	if flat.Magnitude < 0.1 then
		return false
	end
	bot.root.CFrame = CFrame.lookAt(here, here + flat)
	if context.isShielded(player) then
		return true
	end
	context.knockPlayer(player, flat.Unit * TowerRound.PUSH_SPEED + Vector3.new(0, TowerRound.PUSH_LIFT, 0))
	context.botHit(player, bot.name)
	context.notify(player, `🤖 ¡{bot.name} te ha empujado!`)
	return true
end

function BotService._eliminate(self: any, bot: Bot)
	if not bot.alive then
		return
	end
	bot.alive = false
	local attacker = bot.lastHitBy
	if attacker and not TowerRound.creditFor(bot.lastHitAt, os.clock()) then
		attacker = nil
	end
	-- Se funde: brilla en naranja y desaparece.
	for _, part in bot.model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Material = Enum.Material.Neon
			part.Color = Color3.fromRGB(255, 120, 30)
			part.CanCollide = false
		end
	end
	task.delay(1.2, function()
		bot.model:Destroy()
	end)
	self._context.eliminated(bot.name, attacker)
end

-- Un paso de todos los bots (lo llama RoundService en cada tick de la ronda).
function BotService.tick(self: any)
	local now = os.clock()
	local lava = self._context.lavaHeight()
	for _, bot in self._bots do
		if not bot.alive then
			continue
		end
		local root = bot.root
		if root.Parent == nil or bot.humanoid.Health <= 0 or root.Position.Y < KILL_Y then
			self:_eliminate(bot)
			continue
		end
		if TowerRound.isEliminated(root.Position.Y, lava) then
			self:_eliminate(bot)
			continue
		end
		if now < bot.knockedUntil then
			continue -- volando por un golpe: no decide nada
		end
		local gap = feetOf(bot) - lava
		if now >= bot.nextBuild then
			bot.nextBuild = now + TowerBots.between(TowerBots.BUILD_DELAY, rng:NextNumber())
			if TowerBots.shouldBuild(gap, bot.blocks, rng:NextNumber()) then
				self:_climb(bot)
			end
		end
		if now >= bot.nextPush then
			local pushed = self:_push(bot)
			bot.nextPush = now + if pushed then TowerBots.between(TowerBots.PUSH_COOLDOWN, rng:NextNumber()) else 1
		end
		if now >= bot.nextWander then
			bot.nextWander = now + TowerBots.between(TowerBots.WANDER_DELAY, rng:NextNumber())
			local dx, dz = TowerBots.wanderStep(rng:NextNumber())
			-- Más de la mitad de las veces va a por el jugador más cercano.
			local nearest: BasePart?, best = nil, math.huge
			for _, player in self._context.humans() do
				local character = player.Character
				local other = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
				if other and (other.Position - root.Position).Magnitude < best then
					nearest, best = other, (other.Position - root.Position).Magnitude
				end
			end
			if nearest and rng:NextNumber() < 0.55 then
				local offset = nearest.Position - root.Position
				dx, dz = TowerBots.stepToward(offset.X, offset.Z)
			end
			self:_step(bot, dx, dz, gap)
		end
	end
end

-- A los bots también les tocan bloques cuando reparten objetos.
function BotService.refill(self: any)
	for _, bot in self._bots do
		bot.blocks = TowerBots.refill(bot.blocks)
	end
end

-- Los bots vistos desde los objetos (para empujarlos, arponearlos o alcanzarlos con una bomba).
function BotService.targets(self: any): { TowerItems.BotTarget }
	local list: { TowerItems.BotTarget } = {}
	for _, bot in self._bots do
		if bot.alive then
			table.insert(list, {
				name = `🤖 {bot.name}`,
				root = function(): BasePart?
					return if bot.alive and bot.root.Parent then bot.root else nil
				end,
				knock = function(velocity: Vector3, seconds: number?)
					-- Sin control mientras vuela: la física lo lleva (y la gravedad dibuja el arco).
					local flight = seconds or 0.6
					bot.knockedUntil = os.clock() + flight + 0.5
					bot.humanoid.PlatformStand = true
					bot.root.AssemblyLinearVelocity = velocity
					task.delay(flight, function()
						if bot.humanoid.Parent then
							bot.humanoid.PlatformStand = false
						end
					end)
				end,
				nudge = function(velocity: Vector3)
					bot.root.AssemblyLinearVelocity = velocity
				end,
				hit = function(attacker: Player)
					bot.lastHitBy = attacker
					bot.lastHitAt = os.clock()
				end,
				move = function(position: Vector3)
					bot.root.AssemblyLinearVelocity = Vector3.zero
					bot.model:PivotTo(CFrame.new(position) * bot.root.CFrame.Rotation)
					bot.humanoid:MoveTo(position) -- que no vuelva andando a donde iba
				end,
			})
		end
	end
	return list
end

function BotService.aliveNames(self: any): { string }
	local names = {}
	for _, bot in self._bots do
		if bot.alive then
			table.insert(names, bot.name)
		end
	end
	return names
end

function BotService.destroy(self: any)
	for _, bot in self._bots do
		bot.alive = false
		bot.model:Destroy()
	end
	table.clear(self._bots)
end

return BotService
