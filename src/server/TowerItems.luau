--!strict
-- TowerItems: los objetos de una ronda de Torres del Caos (Bloques, Empujón, Plataforma, Escudo,
-- Escalera, Bomba, Arpón, Gancho, Cambiazo y Agujero negro).
-- Son Tools sin mango: el modelo de la mano lo dibuja cada cliente (TowerHeld). El cliente (TowerAim)
-- manda a qué punto apunta y el servidor valida TODO: que sigues en la ronda, qué objeto
-- llevas en la mano, el tiempo entre usos, el alcance y a quién le das.
-- Una instancia por ronda, que vive con la arena.
-- Aquí se engancharán los objetos y eventos del futuro Chaos Engine.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shop = require(ReplicatedStorage.Shared.Shop)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local RateLimit = require(script.Parent.RateLimit)

local TowerItems = {}
TowerItems.__index = TowerItems

local USE_COOLDOWN = 0.25
local BLOCK_BURST, BLOCK_RATE = 4, 12 -- bloques: ráfaga y ritmo máximo por segundo
local CRUMBLE_SECONDS = 1.5 -- lo que tarda en caer un bloque frágil desde que se pone rojo

-- Un bot visto desde los objetos: dónde está, cómo se le empuja y a quién apuntar el golpe.
export type BotTarget = {
	name: string,
	root: () -> BasePart?,
	knock: (velocity: Vector3, seconds: number?) -> (),
	nudge: (velocity: Vector3) -> (), -- lo desplaza sin tumbarlo (viento)
	hit: (attacker: Player) -> (),
	move: (position: Vector3) -> (), -- lo cambia de sitio (Cambiazo, Ruleta de torres)
}

export type Dependencies = {
	isAlive: (player: Player) -> boolean,
	alivePlayers: () -> { Player },
	notify: (player: Player, message: string) -> (),
	knockback: (player: Player, velocity: Vector3, seconds: number?) -> (), -- empuja (o lanza) y vigila
	teleport: (player: Player, position: Vector3) -> (), -- lo cambia de sitio sin que salte la vigilancia
	hit: ((attacker: Player, victim: Player) -> ())?, -- quién golpeó a quién (para las eliminaciones)
	bots: (() -> { BotTarget })?, -- rivales controlados por el juego (BotService)
}

export type TowerItems = {
	give: (self: TowerItems, player: Player, item: TowerRound.Item) -> (),
	use: (self: TowerItems, player: Player, aim: unknown) -> (),
	clear: (self: TowerItems, player: Player) -> (),
	occupy: (self: TowerItems, x: number, y: number, z: number) -> (),
	setColor: (self: TowerItems, player: Player, color: Color3) -> (),
	isShielded: (self: TowerItems, player: Player) -> boolean,
	placeBot: (self: TowerItems, color: Color3, x: number, y: number, z: number) -> boolean,
	isFree: (self: TowerItems, x: number, y: number, z: number) -> boolean,
	crumble: (self: TowerItems, fraction: number, rng: Random) -> number,
	crackAt: (self: TowerItems, x: number, y: number, z: number, color: Color3) -> boolean,
	gust: (self: TowerItems, velocity: Vector3) -> (),
	blast: (self: TowerItems, center: Vector3, radius: number, color: Color3) -> number,
	shockwave: (self: TowerItems, center: Vector3, radius: number, speed: number, except: Player?) -> { Player },
}

local BOMB_COLOR = Color3.fromRGB(255, 140, 40)
local HARPOON_COLOR = Color3.fromRGB(255, 70, 90)
local GRAPPLE_COLOR = Color3.fromRGB(90, 220, 255)
local SWAP_COLOR = Color3.fromRGB(200, 90, 255)
local HOLE_COLOR = Color3.fromRGB(140, 60, 255)
local ROPE_SECONDS = 0.45

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

-- Altura de los pies a partir de la HumanoidRootPart.
local function feetY(player: Player, root: BasePart): number
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local hip = if humanoid then humanoid.HipHeight else 2
	return root.Position.Y - root.Size.Y / 2 - hip
end

local function pointOf(position: Vector3): TowerRound.Point
	return { x = position.X, y = position.Y, z = position.Z }
end

function TowerItems.new(arena: Folder, deps: Dependencies): TowerItems
	local self = setmetatable({
		_arena = arena,
		_deps = deps,
		_cells = {} :: { [string]: boolean },
		_blocks = {} :: { [BasePart]: string }, -- bloques construidos (no las torres) y su celda
		_blockCount = 0,
		_colors = {} :: { [Player]: Color3 },
		_lastUse = {} :: { [Player]: number },
		_blockLimit = RateLimit.new(BLOCK_BURST, BLOCK_RATE),
		_given = {} :: { [Tool]: TowerRound.Item }, -- objetos repartidos en esta ronda
		_shieldUntil = {} :: { [Player]: number },
	}, TowerItems)
	return (self :: any) :: TowerItems
end

function TowerItems.setColor(self: any, player: Player, color: Color3)
	self._colors[player] = color
end

-- Marca una celda como ocupada (las torres): ahí no se pueden poner bloques.
function TowerItems.occupy(self: any, x: number, y: number, z: number)
	self._cells[TowerRound.cellKey(x, y, z)] = true
end

function TowerItems.isShielded(self: any, player: Player): boolean
	return (self._shieldUntil[player] or 0) > os.clock()
end

function TowerItems._hit(self: any, attacker: Player, victim: Player)
	local hit = self._deps.hit
	if hit and attacker ~= victim then
		hit(attacker, victim)
	end
end

-- ===== Objetivos (jugadores y bots) =====

type Target = { name: string, root: BasePart, player: Player?, bot: BotTarget? }

-- Todos los vivos a los que se puede golpear (menos `except`), jugadores y bots.
function TowerItems._targets(self: any, except: Player?): { Target }
	local list: { Target } = {}
	for _, other in self._deps.alivePlayers() do
		local root = if other ~= except then rootOf(other) else nil
		if root then
			table.insert(list, { name = other.DisplayName, root = root, player = other })
		end
	end
	local bots = self._deps.bots
	if bots then
		for _, bot in bots() do
			local root = bot.root()
			if root then
				table.insert(list, { name = bot.name, root = root, bot = bot })
			end
		end
	end
	return list
end

function TowerItems._shieldedTarget(self: any, target: Target): boolean
	return target.player ~= nil and self:isShielded(target.player)
end

function TowerItems._knock(self: any, target: Target, velocity: Vector3, seconds: number?)
	if target.player then
		self._deps.knockback(target.player, velocity, seconds)
	elseif target.bot then
		target.bot.knock(velocity, seconds)
	end
end

-- Apunta el golpe (para saber quién eliminó a quién) y avisa al golpeado si es un jugador.
function TowerItems._strike(self: any, attacker: Player, target: Target, message: string?)
	if target.player then
		self:_hit(attacker, target.player)
		if message then
			self._deps.notify(target.player, message)
		end
	elseif target.bot then
		target.bot.hit(attacker)
	end
end

function TowerItems._placeBlock(self: any, player: Player, x: number, y: number, z: number): boolean
	-- Nunca dentro de un rival: lo dejaría atrapado.
	for _, target in self:_targets(player) do
		local offset = target.root.Position - Vector3.new(x, y, z)
		if math.abs(offset.X) < 2.2 and math.abs(offset.Y) < 3.8 and math.abs(offset.Z) < 2.2 then
			return false
		end
	end
	local color = self._colors[player] or Color3.fromRGB(200, 200, 200)
	local skin = Shop.item(player:GetAttribute("BlockSkin"))
	local look = if skin and skin.slot == "skin" then skin else nil
	return self:_makeBlock(color, player:GetAttribute("GoldBlocks") == true, x, y, z, look)
end

-- Bloque de un bot (mismas reglas que los de los jugadores).
function TowerItems.placeBot(self: any, color: Color3, x: number, y: number, z: number): boolean
	return self:_makeBlock(color, false, x, y, z)
end

-- ¿Se puede poner un bloque en esa celda? (dentro de la arena y libre)
function TowerItems.isFree(self: any, x: number, y: number, z: number): boolean
	return TowerRound.canBuild(x, y, z) and not self._cells[TowerRound.cellKey(x, y, z)]
end

function TowerItems._makeBlock(
	self: any,
	color: Color3,
	gold: boolean,
	x: number,
	y: number,
	z: number,
	skin: Shop.Item?
): boolean
	if not TowerRound.canBuild(x, y, z) or self._blockCount >= TowerRound.MAX_BLOCKS then
		return false
	end
	local key = TowerRound.cellKey(x, y, z)
	if self._cells[key] then
		return false
	end
	self._cells[key] = true
	self._blockCount += 1
	local block = Instance.new("Part")
	block.Name = "Block"
	block.Anchored = true
	block.Size = Vector3.one * TowerRound.CELL
	block.Position = Vector3.new(x, y, z)
	block.Material = Enum.Material.Slate -- piedra con textura (el color del jugador la tiñe)
	block.Color = color
	if gold then
		-- Pase "Bloques dorados": solo cambia el aspecto.
		block.Color = Color3.fromRGB(255, 196, 60)
		block.Material = Enum.Material.Foil
		block.Reflectance = 0.25
	end
	if skin then
		-- Cristal de la tienda: el aspecto que haya comprado (gana al pase dorado).
		local rgb = skin.color or { 255, 255, 255 }
		block.Color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		block.Material = (Enum.Material :: any)[skin.material or "Slate"] or Enum.Material.Slate
		block.Reflectance = 0
		block.Transparency = skin.transparency or 0
	end
	block.TopSurface = Enum.SurfaceType.Smooth
	block.BottomSurface = Enum.SurfaceType.Smooth
	block.Parent = self._arena
	self._blocks[block] = key
	return true
end

-- Un bloque construido cambia de aspecto (aviso) y desaparece al poco.
function TowerItems._drop(self: any, block: BasePart, color: Color3, material: Enum.Material)
	local key = self._blocks[block]
	self._blocks[block] = nil
	block.Color = color
	block.Material = material
	task.delay(CRUMBLE_SECONDS, function()
		self._cells[key] = nil
		self._blockCount -= 1
		block:Destroy()
	end)
end

-- Rompe el bloque construido de una celda (Glaciar). false si ahí no hay ninguno: las torres no se rompen.
function TowerItems.crackAt(self: any, x: number, y: number, z: number, color: Color3): boolean
	local wanted = TowerRound.cellKey(x, y, z)
	for block, key in self._blocks do
		if key == wanted then
			self:_drop(block, color, Enum.Material.Ice)
			return true
		end
	end
	return false
end

-- Racha de viento (Tormenta): empuja a todos los que no llevan escudo.
function TowerItems.gust(self: any, velocity: Vector3)
	for _, target in self:_targets(nil) do
		if not self:_shieldedTarget(target) then
			if target.bot then
				target.bot.nudge(velocity)
			else
				self:_knock(target, velocity)
			end
		end
	end
end

-- Rompe una fracción de los bloques construidos (nunca las torres): se ponen rojos y caen al poco.
-- Devuelve cuántos se rompen.
function TowerItems.crumble(self: any, fraction: number, rng: Random): number
	local list: { BasePart } = {}
	for block in self._blocks do
		table.insert(list, block)
	end
	local count = math.floor(#list * math.clamp(fraction, 0, 1))
	for i = 1, count do
		local j = rng:NextInteger(i, #list)
		list[i], list[j] = list[j], list[i]
		self:_drop(list[i], Color3.fromRGB(200, 40, 30), Enum.Material.CrackedLava)
	end
	return count
end

-- Explosión: rompe los bloques construidos a `radius` studs (nunca las torres ni el islote) y deja una
-- marca "BlastMark" que el cliente convierte en fuego y sonido. Devuelve cuántos bloques rompe.
function TowerItems.blast(self: any, center: Vector3, radius: number, color: Color3): number
	if self._arena.Parent == nil then
		return 0 -- la ronda ya acabó
	end
	local broken = 0
	for block, key in table.clone(self._blocks) do
		if (block.Position - center).Magnitude <= radius then
			self._blocks[block] = nil
			self._cells[key] = nil
			self._blockCount -= 1
			block:Destroy()
			broken += 1
		end
	end
	local mark = Instance.new("Part")
	mark.Name = "BlastMark"
	mark.Anchored = true
	mark.CanCollide = false
	mark.CanQuery = false
	mark.CanTouch = false
	mark.Transparency = 1
	mark.Size = Vector3.one
	mark.Position = center
	mark:SetAttribute("Radius", radius)
	mark:SetAttribute("Color", color)
	mark.Parent = self._arena
	task.delay(1, function()
		mark:Destroy()
	end)
	return broken
end

-- Onda expansiva: empuja hacia fuera (y un poco hacia arriba) a los vivos a `radius` studs.
-- El escudo protege. Devuelve a quién ha empujado.
function TowerItems.shockwave(self: any, center: Vector3, radius: number, speed: number, except: Player?): { Player }
	local players = {}
	for _, target in self:_shockTargets(center, radius, speed, except) do
		if target.player then
			table.insert(players, target.player)
		end
	end
	return players
end

-- La onda de verdad: empuja a jugadores y bots y devuelve a todos los alcanzados.
function TowerItems._shockTargets(
	self: any,
	center: Vector3,
	radius: number,
	speed: number,
	except: Player?
): { Target }
	local hit = {}
	for _, target in self:_targets(except) do
		if not self:_shieldedTarget(target) and (target.root.Position - center).Magnitude <= radius then
			local offset = (target.root.Position - center) * Vector3.new(1, 0, 1)
			local direction = if offset.Magnitude > 0.1 then offset.Unit else Vector3.new(1, 0, 0)
			self:_knock(target, direction * speed + Vector3.new(0, speed * 0.5, 0))
			table.insert(hit, target)
		end
	end
	return hit
end

-- La bomba vuela en parábola hasta donde apuntas y explota al poco de caer.
function TowerItems._bomb(self: any, player: Player, root: BasePart, aim: Vector3)
	local from = root.Position + Vector3.new(0, 2, 0)
	local target = TowerRound.clampAim(pointOf(from), pointOf(aim), TowerRound.THROW_RANGE)
	local position = Vector3.new(target.x, target.y, target.z)
	local launch = TowerRound.launchVelocity(pointOf(from), target, Workspace.Gravity)
	local bomb = Instance.new("Part")
	bomb.Name = "Bomb" -- TowerFeel le pone el modelo
	bomb:SetAttribute("Skin", player:GetAttribute("ToolSkin"))
	bomb.Shape = Enum.PartType.Ball
	bomb.Size = Vector3.one * 2.2
	bomb.CanCollide = false
	bomb.CanTouch = false
	bomb.CanQuery = false
	bomb.Material = Enum.Material.Metal
	bomb.Color = Color3.fromRGB(30, 30, 36)
	bomb.Position = from
	local fuse = Instance.new("PointLight")
	fuse.Color = BOMB_COLOR
	fuse.Range = 10
	fuse.Brightness = 3
	fuse.Parent = bomb
	bomb.Parent = self._arena
	bomb:SetNetworkOwner(nil)
	bomb.AssemblyLinearVelocity = Vector3.new(launch.x, launch.y, launch.z)
	task.delay(launch.seconds, function()
		bomb.Anchored = true
		bomb.Position = position
	end)
	task.delay(launch.seconds + TowerRound.BOMB_FUSE, function()
		bomb:Destroy()
		if self._arena.Parent == nil then
			return
		end
		local broken = self:blast(position, TowerRound.BOMB_RADIUS, BOMB_COLOR)
		-- Quien la lanza no sale volando con su propia bomba.
		local hit = self:_shockTargets(position, TowerRound.BOMB_PUSH_RADIUS, TowerRound.BOMB_PUSH_SPEED, player)
		for _, victim in hit do
			self:_strike(player, victim, `¡La bomba de {player.DisplayName} te ha alcanzado!`)
		end
		if broken > 0 or #hit > 0 then
			self._deps.notify(player, `💣 Bomba: {broken} bloques rotos`)
		end
	end)
end

function TowerItems._push(self: any, player: Player, root: BasePart, aim: Vector3): boolean
	local look = (aim - root.Position) * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.01 then
		return false
	end
	look = look.Unit
	local best: Target?, bestDistance = nil, math.huge
	for _, target in self:_targets(player) do
		local offset = (target.root.Position - root.Position) * Vector3.new(1, 0, 1)
		local distance = offset.Magnitude
		if distance <= TowerRound.PUSH_RANGE and distance > 0.01 and look:Dot(offset.Unit) > 0.3 then
			if distance < bestDistance then
				best, bestDistance = target, distance
			end
		end
	end
	local notify = self._deps.notify
	if best == nil then
		notify(player, "No hay nadie delante para empujar")
		return true -- el uso se gasta igual: así no se puede spamear
	end
	if self:_shieldedTarget(best) then
		notify(player, `{best.name} tiene escudo`)
		return true
	end
	-- El personaje lo mueve su propio cliente; MovementGuard comprueba que lo aplica y, si no, lo hace él.
	self:_knock(best, look * TowerRound.PUSH_SPEED + Vector3.new(0, TowerRound.PUSH_LIFT, 0))
	self:_strike(player, best, `¡{player.DisplayName} te ha empujado!`)
	return true
end

-- ===== Arpón y Gancho =====

-- Piezas sobre las que se puede aterrizar con el Gancho (su cara de arriba).
local LANDABLE = { Tower = true, Block = true, Island = true, Slab = true }

-- Cuerda visible un instante entre dos piezas (Beam: se replica a todos).
local function rope(player: Player, itemId: string, from: BasePart, to: BasePart, color: Color3)
	local a0 = Instance.new("Attachment")
	a0.Name = "RopeStart"
	a0.Parent = from
	local a1 = Instance.new("Attachment")
	a1.Name = "RopeEnd"
	a1.Parent = to
	local beam = Instance.new("Beam")
	beam.Name = "HarpoonRope"
	beam:SetAttribute("Item", itemId) -- TowerFeel dibuja la punta y la cadena
	beam:SetAttribute("Skin", player:GetAttribute("ToolSkin"))
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(color)
	beam.LightEmission = 1
	beam.Width0 = 0.35
	beam.Width1 = 0.2
	beam.FaceCamera = true
	beam.Segments = 12
	beam.CurveSize0 = 1.5
	beam.Parent = a0
	task.delay(ROPE_SECONDS, function()
		beam:Destroy()
		a0:Destroy()
		a1:Destroy()
	end)
end

-- Rival al que apunta el jugador (Arpón y Cambiazo), o nil.
function TowerItems._aimRival(self: any, player: Player, root: BasePart, aim: Vector3): Target?
	local points: { TowerRound.Point } = {}
	local targets: { Target } = self:_targets(player)
	for _, target in targets do
		table.insert(points, pointOf(target.root.Position))
	end
	local index = TowerRound.nearestTo(
		pointOf(root.Position),
		pointOf(aim),
		points,
		TowerRound.HARPOON_MIN,
		TowerRound.HARPOON_RANGE + TowerRound.BUILD_SLACK,
		TowerRound.AIM_SNAP
	)
	return if index then targets[index] else nil
end

-- Arpón: trae volando al rival que apuntas hasta un poco delante de ti. El escudo lo para.
function TowerItems._harpoon(self: any, player: Player, root: BasePart, aim: Vector3): boolean
	local target: Target? = self:_aimRival(player, root, aim)
	local notify = self._deps.notify
	if target == nil then
		notify(player, "🔱 No apuntas a nadie: pon la mira sobre un rival")
		return false -- no se gasta: el tiempo entre usos ya evita el spam
	end
	rope(player, "arpon", root, target.root, HARPOON_COLOR)
	if self:_shieldedTarget(target) then
		notify(player, `{target.name} tiene escudo: el arpón rebota`)
		return true
	end
	local from = pointOf(target.root.Position)
	local landing = TowerRound.harpoonLanding(pointOf(root.Position), from)
	local v = TowerRound.launchVelocity(from, landing, Workspace.Gravity)
	self:_knock(target, Vector3.new(v.x, v.y, v.z), v.seconds)
	self:_strike(player, target, `🔱 ¡{player.DisplayName} te ha arponeado!`)
	notify(player, `🔱 Has arponeado a {target.name}`)
	return true
end

-- Cambiazo: tú y el rival que apuntas os cambiáis de sitio. El escudo lo para.
function TowerItems._swap(self: any, player: Player, root: BasePart, aim: Vector3): boolean
	local target: Target? = self:_aimRival(player, root, aim)
	local notify = self._deps.notify
	if target == nil then
		notify(player, "🔄 No apuntas a nadie: pon la mira sobre un rival")
		return false
	end
	rope(player, "cambiazo", root, target.root, SWAP_COLOR)
	if self:_shieldedTarget(target) then
		notify(player, `{target.name} tiene escudo: el cambiazo falla`)
		return true
	end
	local mine, theirs = root.Position, target.root.Position
	self._deps.teleport(player, theirs)
	if target.player then
		self._deps.teleport(target.player, mine)
	elseif target.bot then
		target.bot.move(mine)
	end
	self:_strike(player, target, `🔄 ¡{player.DisplayName} te ha dado el cambiazo!`)
	notify(player, `🔄 Has cambiado de sitio con {target.name}`)
	return true
end

-- Agujero negro: tira de los rivales cercanos hacia él y al final rompe los bloques de alrededor.
function TowerItems._blackHole(self: any, player: Player, root: BasePart, aim: Vector3)
	local spot = TowerRound.clampAim(pointOf(root.Position), pointOf(aim), TowerRound.THROW_RANGE)
	local center = Vector3.new(spot.x, spot.y + 2, spot.z)
	local hole = Instance.new("Part")
	hole.Name = "BlackHole" -- TowerFeel le pone el anillo, las partículas y el sonido
	hole.Shape = Enum.PartType.Ball
	hole.Size = Vector3.one * 5
	hole.Anchored = true
	hole.CanCollide = false
	hole.CanQuery = false
	hole.CanTouch = false
	hole.CastShadow = false
	hole.Material = Enum.Material.Neon
	hole.Color = Color3.new(0, 0, 0)
	hole.Position = center
	hole.Parent = self._arena
	local warned: { [Player]: boolean } = {}
	task.spawn(function()
		for _ = 1, math.floor(TowerRound.HOLE_SECONDS / TowerRound.HOLE_PULSE) do
			if self._arena.Parent == nil then
				return
			end
			for _, target in self:_targets(player) do
				local offset = center - target.root.Position
				local flat = offset * Vector3.new(1, 0, 1)
				if
					offset.Magnitude <= TowerRound.HOLE_RADIUS
					and flat.Magnitude > 2
					and not self:_shieldedTarget(target)
				then
					self:_knock(target, flat.Unit * TowerRound.HOLE_PULL_SPEED + Vector3.new(0, 8, 0))
					local victim = target.player
					local first = victim ~= nil and not warned[victim]
					if victim then
						warned[victim] = true
					end
					local message = `🌌 ¡Te arrastra el agujero negro de {player.DisplayName}!`
					self:_strike(player, target, if first then message else nil)
				end
			end
			task.wait(TowerRound.HOLE_PULSE)
		end
		hole:Destroy()
		self:blast(center, TowerRound.HOLE_BLAST_RADIUS, HOLE_COLOR)
	end)
end

-- Gancho: te lanza encima de la torre, bloque o islote que apuntas.
function TowerItems._grapple(self: any, player: Player, root: BasePart, aim: Vector3): boolean
	local lift = root.Position.Y - feetY(player, root) + 0.5 -- de los pies a la HumanoidRootPart
	local points: { TowerRound.Point } = {}
	local parts: { BasePart } = {}
	for _, item in self._arena:GetDescendants() do
		if item:IsA("BasePart") and LANDABLE[item.Name] and item.CanCollide then
			local top = item.Position + Vector3.new(0, item.Size.Y / 2 + lift, 0)
			table.insert(points, pointOf(top))
			table.insert(parts, item)
		end
	end
	local index = TowerRound.nearestTo(
		pointOf(root.Position),
		pointOf(aim + Vector3.new(0, lift, 0)),
		points,
		TowerRound.GRAPPLE_MIN,
		TowerRound.GRAPPLE_RANGE + TowerRound.BUILD_SLACK,
		TowerRound.AIM_SNAP
	)
	if index == nil then
		self._deps.notify(player, "⚓ No hay dónde engancharse: apunta a una torre o a un bloque")
		return false
	end
	rope(player, "gancho", root, parts[index], GRAPPLE_COLOR)
	local v = TowerRound.launchVelocity(pointOf(root.Position), points[index], Workspace.Gravity)
	self._deps.knockback(player, Vector3.new(v.x, v.y, v.z), v.seconds)
	return true
end

function TowerItems._shield(self: any, player: Player)
	self._shieldUntil[player] = os.clock() + TowerRound.SHIELD_SECONDS
	local character = player.Character
	if character then
		local field = Instance.new("ForceField")
		field.Name = "TowerShield"
		field.Parent = character
		task.delay(TowerRound.SHIELD_SECONDS, function()
			field:Destroy()
		end)
	end
	self._deps.notify(player, `Escudo activado: {TowerRound.SHIELD_SECONDS} s sin que te empujen`)
end

-- El jugador usa el objeto que lleva en la mano. `aim` lo manda su cliente: no se confía en él.
--   Bloques y Plataforma: centro de la celda · los demás: punto del mundo al que apunta.
function TowerItems.use(self: any, player: Player, aim: unknown)
	if typeof(aim) ~= "Vector3" or not TowerRound.isFinite(pointOf(aim)) then
		return
	end
	local character = player.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	local item = if tool then self._given[tool] else nil
	local root = rootOf(player)
	if tool == nil or item == nil or root == nil or not self._deps.isAlive(player) then
		return
	end
	local now = os.clock()
	if item.id == "bloques" then
		if not self._blockLimit:allow(player, now) then
			return
		end
	elseif now - (self._lastUse[player] or 0) < USE_COOLDOWN then
		return
	else
		self._lastUse[player] = now
	end

	local used = false
	if item.id == "bloques" or item.id == "plataforma" then
		local cell = TowerRound.snapCell(aim.X, aim.Y, aim.Z)
		if TowerRound.distance(pointOf(root.Position), cell) > TowerRound.BUILD_REACH + TowerRound.BUILD_SLACK then
			return
		end
		for _, c in if item.id == "bloques" then { cell } else TowerRound.platformCells(cell) do
			if self:_placeBlock(player, c.x, c.y, c.z) then
				used = true
			end
		end
	elseif item.id == "escalera" then
		local look = aim - root.Position
		local cells =
			TowerRound.buildCells(item.id, root.Position.X, feetY(player, root), root.Position.Z, look.X, look.Z)
		for _, c in cells do
			if self:_placeBlock(player, c.x, c.y, c.z) then
				used = true
			end
		end
	elseif item.id == "empujon" then
		used = self:_push(player, root, aim)
	elseif item.id == "escudo" then
		self:_shield(player)
		used = true
	elseif item.id == "bomba" then
		self:_bomb(player, root, aim)
		used = true
	elseif item.id == "arpon" then
		used = self:_harpoon(player, root, aim)
	elseif item.id == "gancho" then
		used = self:_grapple(player, root, aim)
	elseif item.id == "cambiazo" then
		used = self:_swap(player, root, aim)
	elseif item.id == "agujero" then
		self:_blackHole(player, root, aim)
		used = true
	end
	if not used then
		return
	end

	local current = tool:GetAttribute("Uses")
	local uses = (if type(current) == "number" then current else 1) - 1
	if uses <= 0 then
		self._given[tool] = nil
		tool:Destroy()
	else
		tool:SetAttribute("Uses", uses)
		tool.Name = `{item.name} ({uses})`
	end
end

function TowerItems.give(self: any, player: Player, item: TowerRound.Item)
	local backpack = player:FindFirstChild("Backpack")
	if backpack == nil then
		return
	end
	local tool = Instance.new("Tool")
	tool.Name = if item.uses > 1 then `{item.name} ({item.uses})` else item.name
	tool.ToolTip = item.description
	tool.RequiresHandle = false
	tool.CanBeDropped = false
	tool:SetAttribute("TowerItem", item.id)
	tool:SetAttribute("Uses", item.uses)
	self._given[tool] = item -- lo usa el cliente con el remoto TowerUse (ver TowerItems.use)
	tool.Parent = backpack
	self._deps.notify(player, `Te ha tocado: {item.name} · {item.description}`)
end

-- Quita al jugador sus objetos de la ronda y su escudo.
function TowerItems.clear(self: any, player: Player)
	self._shieldUntil[player] = nil
	self._lastUse[player] = nil
	self._blockLimit:forget(player)
	local containers: { Instance } = {}
	local backpack = player:FindFirstChild("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, child in container:GetChildren() do
			if (child:IsA("Tool") and child:GetAttribute("TowerItem") ~= nil) or child.Name == "TowerShield" then
				child:Destroy()
			end
		end
	end
end

return TowerItems
