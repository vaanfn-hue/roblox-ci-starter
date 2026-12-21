--!strict
-- TowerItems: los objetos de una ronda de Torres del Caos (Bloques, Empujón, Plataforma, Escudo).
-- Son Tools sin mango; al usarlas, el servidor valida TODO (que sigues en la ronda, el tiempo entre
-- usos, dónde va cada bloque y a quién empujas). Una instancia por ronda, que vive con la arena.
-- Aquí se engancharán los objetos y eventos del futuro Chaos Engine.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerItems = {}
TowerItems.__index = TowerItems

local USE_COOLDOWN = 0.25
local CRUMBLE_SECONDS = 1.5 -- lo que tarda en caer un bloque frágil desde que se pone rojo

export type Dependencies = {
	isAlive: (player: Player) -> boolean,
	alivePlayers: () -> { Player },
	notify: (player: Player, message: string) -> (),
	knockback: (player: Player, velocity: Vector3) -> (), -- empuja y vigila que se aplique
}

export type TowerItems = {
	give: (self: TowerItems, player: Player, item: TowerRound.Item) -> (),
	clear: (self: TowerItems, player: Player) -> (),
	occupy: (self: TowerItems, x: number, y: number, z: number) -> (),
	setColor: (self: TowerItems, player: Player, color: Color3) -> (),
	isShielded: (self: TowerItems, player: Player) -> boolean,
	crumble: (self: TowerItems, fraction: number, rng: Random) -> number,
}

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
	block.Material = Enum.Material.SmoothPlastic
	block.Color = self._colors[player] or Color3.fromRGB(200, 200, 200)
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
	notify(best, `¡{player.DisplayName} te ha empujado!`)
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
	local y = TowerRound.blockY(feetY(player, root))
	if item.id == "bloques" then
		local look = root.CFrame.LookVector
		local x, z = TowerRound.cellInFront(root.Position.X, root.Position.Z, look.X, look.Z)
		used = self:_placeBlock(player, x, y, z)
	elseif item.id == "plataforma" then
		local cx, cz = TowerRound.snap(root.Position.X), TowerRound.snap(root.Position.Z)
		for dx = -1, 1 do
			for dz = -1, 1 do
				if self:_placeBlock(player, cx + dx * TowerRound.CELL, y, cz + dz * TowerRound.CELL) then
					used = true
				end
			end
		end
	elseif item.id == "empujon" then
		used = self:_push(player, root)
	elseif item.id == "escudo" then
		self:_shield(player)
		used = true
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
