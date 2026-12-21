--!strict
-- Torres del Caos en el servidor: cola en el hub, rondas, torres, objetos, lava y premios.
-- Las reglas (probabilidades, lava, cuándo acaba, premios) están en TowerRound.luau, con tests.
-- Todo lo decide el servidor: el cliente solo muestra el estado y aplica los empujones que recibe.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerGame = {}

export type Options = {
	-- Paga el premio (o el de participar) y devuelve las monedas pagadas.
	pay: (player: Player, won: boolean) -> number,
	notify: (player: Player, message: string) -> (),
}

type Round = {
	started: number,
	startClock: number,
	nextItemAt: number,
	alive: { [Player]: boolean },
	arena: Folder,
	lava: BasePart,
	cells: { [string]: boolean },
	blockCount: number,
	colors: { [Player]: Color3 },
	connections: { RBXScriptConnection },
}

local USE_COOLDOWN = 0.25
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
local countdownEnd: number? = nil
local lastUse: { [Player]: number } = {}
local shieldUntil: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

-- Altura de los pies a partir de la HumanoidRootPart.
local function feetY(player: Player, root: BasePart): number
	local humanoid = humanoidOf(player)
	local hip = if humanoid then humanoid.HipHeight else 2
	return root.Position.Y - root.Size.Y / 2 - hip
end

local function hubCFrame(): CFrame
	local spawn = Workspace:FindFirstChildOfClass("SpawnLocation")
	local base = if spawn then spawn.Position else Vector3.zero
	return CFrame.new(base + Vector3.new(0, 4, 0))
end

local function aliveCount(r: Round): number
	local n = 0
	for _ in r.alive do
		n += 1
	end
	return n
end

local function clearTools(player: Player)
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
			if child:IsA("Tool") and child:GetAttribute("TowerItem") ~= nil then
				child:Destroy()
			end
		end
	end
end

function TowerGame.start(options: Options)
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local knockbackRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback") :: RemoteEvent
	local promptPoint = Workspace:WaitForChild("TowerLobby"):WaitForChild("Pad"):WaitForChild("PromptPoint")

	local function notifyAll(message: string)
		for _, player in Players:GetPlayers() do
			options.notify(player, message)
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

	-- ===== Bloques y objetos =====

	local function placeBlock(player: Player, x: number, y: number, z: number): boolean
		local r = round
		if r == nil or not TowerRound.canBuild(x, y, z) or r.blockCount >= TowerRound.MAX_BLOCKS then
			return false
		end
		local key = TowerRound.cellKey(x, y, z)
		if r.cells[key] then
			return false
		end
		r.cells[key] = true
		r.blockCount += 1
		local block = Instance.new("Part")
		block.Name = "Block"
		block.Anchored = true
		block.Size = Vector3.one * TowerRound.CELL
		block.Position = Vector3.new(x, y, z)
		block.Material = Enum.Material.SmoothPlastic
		block.Color = r.colors[player] or COLORS[1]
		block.TopSurface = Enum.SurfaceType.Smooth
		block.BottomSurface = Enum.SurfaceType.Smooth
		block.Parent = r.arena
		return true
	end

	local function isShielded(player: Player): boolean
		return (shieldUntil[player] or 0) > os.clock()
	end

	local function push(player: Player, root: BasePart): boolean
		local r = round :: Round
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude < 0.01 then
			return false
		end
		look = look.Unit
		local best: Player?, bestDistance = nil, math.huge
		for other in r.alive do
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
		if best == nil then
			options.notify(player, "No hay nadie delante para empujar")
			return true -- el uso se gasta igual: así no se puede spamear
		end
		if isShielded(best) then
			options.notify(player, `{best.DisplayName} tiene escudo`)
			return true
		end
		local velocity = look * TowerRound.PUSH_SPEED + Vector3.new(0, TowerRound.PUSH_LIFT, 0)
		knockbackRemote:FireClient(best, velocity)
		options.notify(best, `¡{player.DisplayName} te ha empujado!`)
		return true
	end

	local function shield(player: Player)
		shieldUntil[player] = os.clock() + TowerRound.SHIELD_SECONDS
		local character = player.Character
		if character then
			local field = Instance.new("ForceField")
			field.Name = "TowerShield"
			field.Parent = character
			task.delay(TowerRound.SHIELD_SECONDS, function()
				field:Destroy()
			end)
		end
		options.notify(player, `Escudo activado: {TowerRound.SHIELD_SECONDS} s sin que te empujen`)
	end

	local function useItem(player: Player, tool: Tool, item: TowerRound.Item)
		local r = round
		if r == nil or not r.alive[player] then
			return
		end
		local now = os.clock()
		if now - (lastUse[player] or 0) < USE_COOLDOWN then
			return
		end
		lastUse[player] = now
		local root = rootOf(player)
		if root == nil then
			return
		end

		local used = false
		local y = TowerRound.blockY(feetY(player, root))
		if item.id == "bloques" then
			local look = root.CFrame.LookVector
			local x, z = TowerRound.cellInFront(root.Position.X, root.Position.Z, look.X, look.Z)
			used = placeBlock(player, x, y, z)
		elseif item.id == "plataforma" then
			local cx, cz = TowerRound.snap(root.Position.X), TowerRound.snap(root.Position.Z)
			for dx = -1, 1 do
				for dz = -1, 1 do
					if placeBlock(player, cx + dx * TowerRound.CELL, y, cz + dz * TowerRound.CELL) then
						used = true
					end
				end
			end
		elseif item.id == "empujon" then
			used = push(player, root)
		elseif item.id == "escudo" then
			shield(player)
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

	local function giveItem(player: Player, item: TowerRound.Item)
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
			useItem(player, tool, item)
		end)
		tool.Parent = backpack
		options.notify(player, `Te ha tocado: {item.name} · {item.description}`)
	end

	-- ===== Rondas =====

	local function leaveRound(player: Player, teleport: boolean)
		clearTools(player)
		shieldUntil[player] = nil
		if player.Parent then
			player:SetAttribute("InTowerRound", false)
			local character = player.Character
			local humanoid = humanoidOf(player)
			if teleport and character and humanoid and humanoid.Health > 0 then
				character:PivotTo(hubCFrame())
			end
		end
	end

	local function eliminate(player: Player, reason: "cayo" | "salio")
		local r = round
		if r == nil or not r.alive[player] then
			return
		end
		r.alive[player] = nil
		leaveRound(player, true)
		if reason == "cayo" then
			local coins = options.pay(player, false)
			options.notify(player, `Eliminado. +{coins} monedas por participar`)
		end
	end

	local function endRound(outcome: TowerRound.Outcome)
		local r = round
		if r == nil then
			return
		end
		round = nil
		local winners: { Player } = {}
		for player in r.alive do
			table.insert(winners, player)
		end
		for _, player in winners do
			leaveRound(player, true)
			local coins = options.pay(player, true)
			options.notify(player, `¡Has ganado Torres del Caos! +{coins} monedas`)
		end
		if outcome == "ganador" then
			notifyAll(`{winners[1].DisplayName} ha ganado Torres del Caos`)
		elseif outcome == "tiempo" then
			notifyAll(`Torres del Caos: se acabó el tiempo, ganan {#winners}`)
		else
			notifyAll("Torres del Caos: nadie ha sobrevivido")
		end
		for _, connection in r.connections do
			connection:Disconnect()
		end
		r.arena:Destroy()
		print(`[TowerGame] ronda terminada ({outcome}, {#winners} ganadores)`)
	end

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

		local arena = Instance.new("Folder")
		arena.Name = "TowerArena"
		local lava = Instance.new("Part")
		lava.Name = "Lava"
		lava.Anchored = true
		lava.CanCollide = false
		lava.CastShadow = false
		lava.Material = Enum.Material.Neon
		lava.Color = Color3.fromRGB(255, 90, 20)
		lava.Size = Vector3.new(TowerRound.ARENA_HALF_SIZE * 2 + 60, 2, TowerRound.ARENA_HALF_SIZE * 2 + 60)
		lava.Parent = arena

		local r: Round = {
			started = #players,
			startClock = os.clock(),
			nextItemAt = TowerRound.ITEM_SECONDS,
			alive = {},
			arena = arena,
			lava = lava,
			cells = {},
			blockCount = 0,
			colors = {},
			connections = {},
		}

		local bottom = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
		for index, pos in TowerRound.towerPositions(#players) do
			local tower = Instance.new("Part")
			tower.Name = "Tower"
			tower.Anchored = true
			tower.Size = Vector3.new(TowerRound.CELL, TowerRound.TOWER_HEIGHT, TowerRound.CELL)
			tower.Position = Vector3.new(pos.x, bottom + TowerRound.TOWER_HEIGHT / 2, pos.z)
			tower.Material = Enum.Material.Slate
			tower.Color = Color3.fromRGB(110, 105, 120)
			tower.Parent = arena
			-- Las celdas de la torre cuentan como ocupadas: no se ponen bloques dentro.
			for y = bottom + TowerRound.CELL / 2, TowerRound.TOWER_TOP, TowerRound.CELL do
				r.cells[TowerRound.cellKey(pos.x, y, pos.z)] = true
			end

			local player = players[index]
			r.alive[player] = true
			r.colors[player] = COLORS[(index - 1) % #COLORS + 1]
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
		for index, pos in TowerRound.towerPositions(#players) do
			local character = players[index].Character
			if character then
				character:PivotTo(CFrame.new(pos.x, TowerRound.TOWER_TOP + 4, pos.z))
			end
			-- Para empezar, a todos les tocan bloques: sin ellos no se puede salir de la torre.
			giveItem(players[index], TowerRound.item("bloques") :: TowerRound.Item)
		end
		print(`[TowerGame] ronda empieza con {#players} jugadores`)
	end

	-- ===== Cola (cartel en el hub) =====

	local function toggleQueue(player: Player)
		local r = round
		if r and r.alive[player] then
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

	Players.PlayerRemoving:Connect(function(player)
		removeFromQueue(player)
		eliminate(player, "salio")
		lastUse[player] = nil
		shieldUntil[player] = nil
	end)

	-- ===== Bucle principal =====

	task.spawn(function()
		while true do
			task.wait(0.25)
			local r = round
			if r then
				local elapsed = os.clock() - r.startClock
				local lavaY = TowerRound.lavaHeight(elapsed)
				r.lava.Position = Vector3.new(TowerRound.ARENA_X, lavaY - 1, TowerRound.ARENA_Z)
				for player in table.clone(r.alive) do
					local root = rootOf(player)
					if root and TowerRound.isEliminated(root.Position.Y, lavaY) then
						eliminate(player, "cayo")
					end
				end
				if elapsed >= r.nextItemAt then
					r.nextItemAt += TowerRound.ITEM_SECONDS
					for player in r.alive do
						giveItem(player, TowerRound.rollItem(rng:NextNumber()))
					end
				end
				local outcome = TowerRound.outcome(aliveCount(r), r.started, elapsed)
				state:SetAttribute("Phase", "ronda")
				state:SetAttribute("Alive", aliveCount(r))
				state:SetAttribute("TimeLeft", math.max(0, math.ceil(TowerRound.ROUND_SECONDS - elapsed)))
				state:SetAttribute("ItemIn", math.max(0, math.ceil(r.nextItemAt - elapsed)))
				state:SetAttribute("LavaIn", math.max(0, math.ceil(TowerRound.LAVA_DELAY - elapsed)))
				if outcome ~= "sigue" then
					endRound(outcome)
				end
			else
				local needed = TowerRound.minPlayers(RunService:IsStudio())
				if #queue >= needed then
					countdownEnd = countdownEnd or os.clock() + TowerRound.COUNTDOWN_SECONDS
					local left = math.max(0, math.ceil((countdownEnd :: number) - os.clock()))
					state:SetAttribute("Phase", "cuenta")
					state:SetAttribute("Countdown", left)
					if left == 0 then
						countdownEnd = nil
						startRound()
					end
				else
					countdownEnd = nil
					state:SetAttribute("Phase", "espera")
				end
				state:SetAttribute("Queued", #queue)
				state:SetAttribute("Needed", needed)
			end
		end
	end)
end

return TowerGame
