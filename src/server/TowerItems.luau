--!strict
-- TowerItems: los objetos de una ronda de Torres del Caos (Bloques, Empujón, Plataforma, Escudo,
-- Escalera, Bomba, Arpón y Gancho).
-- Son Tools sin mango; al usarlas, el servidor valida TODO (que sigues en la ronda, el tiempo entre
-- usos, dónde va cada bloque y a quién empujas). Una instancia por ronda, que vive con la arena.
-- Aquí se engancharán los objetos y eventos del futuro Chaos Engine.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerItems = {}
TowerItems.__index = TowerItems

local USE_COOLDOWN = 0.25
local CRUMBLE_SECONDS = 1.5 -- lo que tarda en caer un bloque frágil desde que se pone rojo

export type Dependencies = {
	isAlive: (player: Player) -> boolean,
	alivePlayers: () -> { Player },
	notify: (player: Player, message: string) -> (),
	knockback: (player: Player, velocity: Vector3, seconds: number?) -> (), -- empuja (o lanza) y vigila
	hit: ((attacker: Player, victim: Player) -> ())?, -- quién golpeó a quién (para las eliminaciones)
}

export type TowerItems = {
	give: (self: TowerItems, player: Player, item: TowerRound.Item) -> (),
	clear: (self: TowerItems, player: Player) -> (),
	occupy: (self: TowerItems, x: number, y: number, z: number) -> (),
	setColor: (self: TowerItems, player: Player, color: Color3) -> (),
	isShielded: (self: TowerItems, player: Player) -> boolean,
	crumble: (self: TowerItems, fraction: number, rng: Random) -> number,
	blast: (self: TowerItems, center: Vector3, radius: number, color: Color3) -> number,
	shockwave: (self: TowerItems, center: Vector3, radius: number, speed: number, except: Player?) -> { Player },
}

local BOMB_COLOR = Color3.fromRGB(255, 140, 40)
local HARPOON_COLOR = Color3.fromRGB(255, 70, 90)
local GRAPPLE_COLOR = Color3.fromRGB(90, 220, 255)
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

function TowerItems.new(arena: Folder, deps: Dependencies): TowerItems
	local self = setmetatable({
		_arena = arena,
		_deps = deps,
		_cells = {} :: { [string]: boolean },
		_blocks = {} :: { [BasePart]: string }, -- bloques construidos (no las torres) y su celda
		_blockCount = 0,
		_colors = {} :: { [Player]: Color3 },
		_lastUse = {} :: { [Player]: number },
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

function TowerItems._placeBlock(self: any, player: Player, x: number, y: number, z: number): boolean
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
	block.Color = self._colors[player] or Color3.fromRGB(200, 200, 200)
	if player:GetAttribute("GoldBlocks") == true then
		-- Pase "Bloques dorados": solo cambia el aspecto.
		block.Color = Color3.fromRGB(255, 196, 60)
		block.Material = Enum.Material.Foil
		block.Reflectance = 0.25
	end
	block.TopSurface = Enum.SurfaceType.Smooth
	block.BottomSurface = Enum.SurfaceType.Smooth
	block.Parent = self._arena
	self._blocks[block] = key
	return true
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
		local block = list[i]
		local key = self._blocks[block]
		self._blocks[block] = nil
		block.Color = Color3.fromRGB(200, 40, 30)
		block.Material = Enum.Material.CrackedLava
		task.delay(CRUMBLE_SECONDS, function()
			self._cells[key] = nil
			self._blockCount -= 1
			block:Destroy()
		end)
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
	local hit = {}
	for _, other in self._deps.alivePlayers() do
		local root = if other ~= except then rootOf(other) else nil
		if root and not self:isShielded(other) then
			local offset = (root.Position - center) * Vector3.new(1, 0, 1)
			if (root.Position - center).Magnitude <= radius then
				local direction = if offset.Magnitude > 0.1 then offset.Unit else Vector3.new(1, 0, 0)
				self._deps.knockback(other, direction * speed + Vector3.new(0, speed * 0.5, 0))
				table.insert(hit, other)
			end
		end
	end
	return hit
end

function TowerItems._bomb(self: any, player: Player, root: BasePart)
	local look = root.CFrame.LookVector
	local target = TowerRound.bombTarget(root.Position.X, root.Position.Y, root.Position.Z, look.X, look.Z)
	local position = Vector3.new(target.x, target.y, target.z)
	local bomb = Instance.new("Part")
	bomb.Name = "Bomb"
	bomb.Shape = Enum.PartType.Ball
	bomb.Size = Vector3.one * 2.2
	bomb.Anchored = true
	bomb.CanCollide = false
	bomb.CanQuery = false
	bomb.Material = Enum.Material.Metal
	bomb.Color = Color3.fromRGB(30, 30, 36)
	bomb.Position = position
	local fuse = Instance.new("PointLight")
	fuse.Color = BOMB_COLOR
	fuse.Range = 10
	fuse.Brightness = 3
	fuse.Parent = bomb
	bomb.Parent = self._arena
	task.delay(TowerRound.BOMB_FUSE, function()
		bomb:Destroy()
		if self._arena.Parent == nil then
			return
		end
		local broken = self:blast(position, TowerRound.BOMB_RADIUS, BOMB_COLOR)
		-- Quien la lanza no sale volando con su propia bomba.
		local hit = self:shockwave(position, TowerRound.BOMB_PUSH_RADIUS, TowerRound.BOMB_PUSH_SPEED, player)
		for _, other in hit do
			if other ~= player then
				self:_hit(player, other)
				self._deps.notify(other, `¡La bomba de {player.DisplayName} te ha alcanzado!`)
			end
		end
		if broken > 0 or #hit > 0 then
			self._deps.notify(player, `💣 Bomba: {broken} bloques rotos`)
		end
	end)
end

function TowerItems._push(self: any, player: Player, root: BasePart): boolean
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.01 then
		return false
	end
	look = look.Unit
	local best: Player?, bestDistance = nil, math.huge
	for _, other in self._deps.alivePlayers() do
		local otherRoot = if other ~= player then rootOf(other) else nil
		if otherRoot then
			local offset = (otherRoot.Position - root.Position) * Vector3.new(1, 0, 1)
			local distance = offset.Magnitude
			if distance <= TowerRound.PUSH_RANGE and distance > 0.01 and look:Dot(offset.Unit) > 0.3 then
				if distance < bestDistance then
					best, bestDistance = other, distance
				end
			end
		end
	end
	local notify = self._deps.notify
	if best == nil then
		notify(player, "No hay nadie delante para empujar")
		return true -- el uso se gasta igual: así no se puede spamear
	end
	if self:isShielded(best) then
		notify(player, `{best.DisplayName} tiene escudo`)
		return true
	end
	-- El personaje lo mueve su propio cliente; MovementGuard comprueba que lo aplica y, si no, lo hace él.
	self._deps.knockback(best, look * TowerRound.PUSH_SPEED + Vector3.new(0, TowerRound.PUSH_LIFT, 0))
	self:_hit(player, best)
	notify(best, `¡{player.DisplayName} te ha empujado!`)
	return true
end

-- ===== Arpón y Gancho =====

-- Piezas sobre las que se puede aterrizar con el Gancho (su cara de arriba).
local LANDABLE = { Tower = true, Block = true, Island = true, Slab = true }

local function pointOf(position: Vector3): TowerRound.Point
	return { x = position.X, y = position.Y, z = position.Z }
end

-- Cuerda visible un instante entre dos piezas (Beam: se replica a todos).
local function rope(from: BasePart, to: BasePart, color: Color3)
	local a0 = Instance.new("Attachment")
	a0.Name = "RopeStart"
	a0.Parent = from
	local a1 = Instance.new("Attachment")
	a1.Name = "RopeEnd"
	a1.Parent = to
	local beam = Instance.new("Beam")
	beam.Name = "HarpoonRope"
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

-- Arpón: trae volando al rival que apuntas hasta un poco delante de ti. El escudo lo para.
function TowerItems._harpoon(self: any, player: Player, root: BasePart): boolean
	local look = root.CFrame.LookVector
	local points: { TowerRound.Point } = {}
	local targets: { Player } = {}
	for _, other in self._deps.alivePlayers() do
		local otherRoot = if other ~= player then rootOf(other) else nil
		if otherRoot and math.abs(otherRoot.Position.Y - root.Position.Y) <= TowerRound.HARPOON_RANGE then
			table.insert(points, pointOf(otherRoot.Position))
			table.insert(targets, other)
		end
	end
	local index = TowerRound.pickTarget(
		root.Position.X,
		root.Position.Z,
		look.X,
		look.Z,
		points,
		TowerRound.HARPOON_MIN,
		TowerRound.HARPOON_RANGE,
		TowerRound.HARPOON_AIM
	)
	local notify = self._deps.notify
	if index == nil then
		notify(player, "🔱 No apuntas a nadie: gira hacia un rival")
		return false -- no se gasta: el tiempo entre usos ya evita el spam
	end
	local target = targets[index]
	local targetRoot = rootOf(target) :: BasePart
	rope(root, targetRoot, HARPOON_COLOR)
	if self:isShielded(target) then
		notify(player, `{target.DisplayName} tiene escudo: el arpón rebota`)
		return true
	end
	local landing = TowerRound.harpoonLanding(pointOf(root.Position), points[index])
	local v = TowerRound.launchVelocity(points[index], landing, Workspace.Gravity)
	self._deps.knockback(target, Vector3.new(v.x, v.y, v.z), v.seconds)
	self:_hit(player, target)
	notify(target, `🔱 ¡{player.DisplayName} te ha arponeado!`)
	notify(player, `🔱 Has arponeado a {target.DisplayName}`)
	return true
end

-- Gancho: te lanza encima de la torre, bloque o islote que apuntas.
function TowerItems._grapple(self: any, player: Player, root: BasePart): boolean
	local look = root.CFrame.LookVector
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
	local index = TowerRound.pickTarget(
		root.Position.X,
		root.Position.Z,
		look.X,
		look.Z,
		points,
		TowerRound.GRAPPLE_MIN,
		TowerRound.GRAPPLE_RANGE,
		TowerRound.GRAPPLE_AIM
	)
	if index == nil then
		self._deps.notify(player, "🪝 No hay dónde engancharse: apunta a una torre o a un bloque")
		return false
	end
	rope(root, parts[index], GRAPPLE_COLOR)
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

function TowerItems._use(self: any, player: Player, tool: Tool, item: TowerRound.Item)
	if not self._deps.isAlive(player) then
		return
	end
	local now = os.clock()
	if now - (self._lastUse[player] or 0) < USE_COOLDOWN then
		return
	end
	self._lastUse[player] = now
	local root = rootOf(player)
	if root == nil then
		return
	end

	local used = false
	if item.id == "bloques" or item.id == "plataforma" or item.id == "escalera" then
		-- Las mismas celdas que enseña la vista previa del cliente (TowerRound.buildCells).
		local look = root.CFrame.LookVector
		local cells =
			TowerRound.buildCells(item.id, root.Position.X, feetY(player, root), root.Position.Z, look.X, look.Z)
		for _, cell in cells do
			if self:_placeBlock(player, cell.x, cell.y, cell.z) then
				used = true
			end
		end
	elseif item.id == "empujon" then
		used = self:_push(player, root)
	elseif item.id == "escudo" then
		self:_shield(player)
		used = true
	elseif item.id == "bomba" then
		self:_bomb(player, root)
		used = true
	elseif item.id == "arpon" then
		used = self:_harpoon(player, root)
	elseif item.id == "gancho" then
		used = self:_grapple(player, root)
	end
	if not used then
		return
	end

	local current = tool:GetAttribute("Uses")
	local uses = (if type(current) == "number" then current else 1) - 1
	if uses <= 0 then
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
	tool.Activated:Connect(function()
		self:_use(player, tool, item)
	end)
	tool.Parent = backpack
	self._deps.notify(player, `Te ha tocado: {item.name} · {item.description}`)
end

-- Quita al jugador sus objetos de la ronda y su escudo.
function TowerItems.clear(self: any, player: Player)
	self._shieldUntil[player] = nil
	self._lastUse[player] = nil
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
