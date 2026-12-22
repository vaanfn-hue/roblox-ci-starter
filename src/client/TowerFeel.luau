--!strict
-- TowerFeel: la "sensación" de Torres del Caos, solo en tu pantalla (no cambia nada del juego).
--   · Cada bloque que aparece cae con un pequeño rebote, suena y levanta polvo.
--   · Arpón y Gancho: sonido metálico y chispas en los dos extremos de la cuerda.
--   · Empujones: golpe seco y sacudida; lanzamientos: silbido, la cámara se abre durante el vuelo y al
--     aterrizar hay polvo y un golpe.
--   · Escudo: sonido al activarse.
--   · Lava cerca: un latido grave que se acelera (la viñeta roja la pone Effects).
--   · Cuando eliminan a alguien se oye y se ve dónde cae; arriba a la derecha sale quién tiró a quién.
--   · Al empezar la ronda, un cartel grande con su modificador (Lluvia de objetos, Locura de ganchos…).
-- Todo respeta Ajustes (volumen de sonidos y efectos reducidos).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local ItemModels = require(script.Parent.ItemModels)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)
local TowerAim = require(script.Parent.TowerAim)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerFeel = {}

local player = Players.LocalPlayer

local BASE_FOV = 70
local LAUNCH_FOV = 84
local DANGER_STUDS = 14 -- a esta altura sobre la lava empieza el aviso rojo
local DUST_COLOR = Color3.fromRGB(150, 130, 120)
local CHAIN_FLIGHT = 0.12 -- segundos que tarda la punta del arpón o del gancho en llegar

-- Un poco de polvo y chispas en el mundo (más ligero que Effects.worldBurst).
local function puff(position: Vector3, color: Color3, amount: number)
	local holder = Instance.new("Part")
	holder.Name = "FeelPuff"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one
	holder.Position = position
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 0.2
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	emitter.Speed = NumberRange.new(6, 14)
	emitter.SpreadAngle = Vector2.new(180, 30)
	emitter.Lifetime = NumberRange.new(0.3, 0.7)
	emitter.Drag = 5
	emitter.Acceleration = Vector3.new(0, -10, 0)
	emitter.Parent = holder
	holder.Parent = Workspace
	emitter:Emit(if Effects.reduced then math.ceil(amount / 3) else amount)
	task.delay(1.2, function()
		holder:Destroy()
	end)
end

-- ----- Bloques que aparecen -----
local lastPlaceSound = 0

local function onArenaPart(part: Instance)
	if not part:IsA("BasePart") or part.Name ~= "Block" then
		return
	end
	if TowerAim.confirm(part.Position) then
		-- Mío: ya se veía y sonó al ponerlo. Sin rebote, que lo puedo estar pisando.
		puff(part.Position - Vector3.new(0, part.Size.Y / 2, 0), DUST_COLOR, 4)
		return
	end
	-- Rebote al caer: empieza un poco más arriba y pequeño, y se asienta.
	local final = part.CFrame
	local size = part.Size
	part.CFrame = final + Vector3.new(0, 1.2, 0)
	part.Size = size * 0.6
	local settle = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(part, settle, { CFrame = final, Size = size }):Play()
	local now = os.clock()
	if now - lastPlaceSound > 0.06 then -- la Plataforma pone 9 a la vez: un solo sonido
		lastPlaceSound = now
		Sfx.playAt("place", final.Position, 110, 0.9 + math.random() * 0.25)
	end
	puff(final.Position - Vector3.new(0, size.Y / 2, 0), DUST_COLOR, 6)
end

-- ----- Agujero negro: anillo que gira, chispas que caen hacia dentro y un zumbido grave -----
local function dressBlackHole(hole: BasePart)
	local color = Color3.fromRGB(150, 70, 255)
	local rings = Instance.new("Model")
	rings.Name = "HoleRings"
	local white, amber = Color3.new(1, 1, 1), ItemModels.COLORS.agujero
	ItemModels.ring(rings, CFrame.new(), 5.4, 0.5, 26, color, amber, Enum.Material.Neon)
	ItemModels.ring(rings, CFrame.new(), 4.3, 0.3, 22, white, color, Enum.Material.Neon)
	ItemModels.ring(rings, CFrame.new(), 3.4, 0.2, 18, amber, white, Enum.Material.Neon)
	rings.WorldPivot = CFrame.new()
	rings:PivotTo(CFrame.new(hole.Position) * CFrame.Angles(math.rad(20), 0, math.rad(12)))
	rings.Parent = hole
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 26
	light.Brightness = 5
	light.Parent = hole
	local pull = Instance.new("ParticleEmitter")
	pull.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pull.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	pull.LightEmission = 1
	pull.Size = NumberSequence.new(1.2, 0)
	pull.Rate = if Effects.reduced then 20 else 70
	pull.Lifetime = NumberRange.new(0.5, 0.8)
	pull.Speed = NumberRange.new(18, 26)
	pull.Shape = Enum.ParticleEmitterShape.Sphere
	pull.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
	pull.Parent = hole
	hole.Size = Vector3.one * 0.5
	TweenService:Create(hole, TweenInfo.new(0.5, Enum.EasingStyle.Back), { Size = Vector3.one * 5 }):Play()
	for i = 0, TowerRound.HOLE_SECONDS - 1 do
		task.delay(i, function()
			if hole.Parent then
				Sfx.playAt("rumble", hole.Position, 160, 0.5)
			end
		end)
	end
	task.spawn(function()
		while hole.Parent do
			local dt = RunService.PreRender:Wait()
			rings:PivotTo(rings:GetPivot() * CFrame.Angles(0, dt * 5, 0))
		end
	end)
end

-- ----- Bomba: el modelo entero, girando por el aire, con la mecha echando chispas -----
local function dressBomb(bomb: BasePart)
	local model = ItemModels.build("bomba", bomb:GetAttribute("Skin"))
	model:ScaleTo(1.25)
	bomb.Transparency = 1
	local spark = model:FindFirstChild("Spark")
	if spark then
		local sparks = Instance.new("ParticleEmitter")
		sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparks.Color = ColorSequence.new(Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 110, 30))
		sparks.LightEmission = 1
		sparks.Size = NumberSequence.new(0.5, 0)
		sparks.Rate = if Effects.reduced then 15 else 50
		sparks.Lifetime = NumberRange.new(0.2, 0.45)
		sparks.Speed = NumberRange.new(4, 9)
		sparks.SpreadAngle = Vector2.new(60, 60)
		sparks.Parent = spark
	end
	model:PivotTo(CFrame.new(bomb.Position))
	model.Parent = Workspace
	task.spawn(function()
		local turn = 0
		while bomb.Parent do
			-- En el aire da vueltas; en el suelo se queda de pie hasta que explota.
			local dt = RunService.PreRender:Wait()
			turn = if bomb.Anchored then 0 else turn + dt * 9
			model:PivotTo(CFrame.new(bomb.Position) * CFrame.Angles(turn, turn * 0.4, 0))
		end
		model:Destroy()
	end)
end

local function watchArena(arena: Instance)
	arena.ChildAdded:Connect(onArenaPart)
	arena.ChildAdded:Connect(function(child)
		if child.Name == "BlackHole" and child:IsA("BasePart") then
			dressBlackHole(child)
		elseif child.Name == "Bomb" and child:IsA("BasePart") then
			dressBomb(child)
		end
	end)
end

-- ----- Escudo: burbuja de energía en vez de las chispas de Roblox -----
local function dressShield(character: Model, field: ForceField)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return
	end
	field.Visible = false
	local bubble = Instance.new("Part")
	bubble.Name = "ShieldBubble"
	bubble.Shape = Enum.PartType.Ball
	bubble.Material = Enum.Material.ForceField
	bubble.Color = ItemModels.COLORS.escudo
	bubble.CanCollide = false
	bubble.CanQuery = false
	bubble.CanTouch = false
	bubble.CastShadow = false
	bubble.Massless = true
	bubble.Size = Vector3.one * 8
	bubble.CFrame = root.CFrame
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = bubble
	weld.Parent = bubble
	bubble.Parent = character
	field.Destroying:Once(function()
		bubble:Destroy()
	end)
end

-- Arpón y Gancho: la punta sale disparada con su cadena detrás.
local function shootChain(beam: Beam, a0: Attachment, a1: Attachment)
	local itemId = beam:GetAttribute("Item")
	if itemId ~= "arpon" and itemId ~= "gancho" then
		return -- el Cambiazo se queda con su rayo de luz
	end
	beam.Enabled = false
	local head = ItemModels.build(itemId, beam:GetAttribute("Skin"))
	head:ScaleTo(1.2)
	head.Name = "ChainHead"
	-- El arpón apunta a +X y el gancho a +Y: los dos, hacia donde van.
	local aim = if itemId == "arpon" then CFrame.Angles(0, math.rad(90), 0) else CFrame.Angles(math.rad(-90), 0, 0)
	local chain = Instance.new("Folder")
	chain.Name = "Chain"
	local links: { Part } = {}
	local count = math.clamp(math.floor((a1.WorldPosition - a0.WorldPosition).Magnitude / 1.3), 2, 32)
	for i = 1, if Effects.reduced then count // 2 else count do
		local link = Instance.new("Part")
		link.Name = "ChainLink"
		link.Anchored = true
		link.CanCollide = false
		link.CanQuery = false
		link.CanTouch = false
		link.CastShadow = false
		link.Material = if i % 3 == 0 then Enum.Material.Neon else Enum.Material.Metal
		link.Color = if i % 3 == 0 then beam.Color.Keypoints[1].Value else Color3.fromRGB(120, 118, 135)
		link.Size = Vector3.new(0.42, 0.16, 0.9)
		link.Parent = chain
		links[i] = link
	end
	head.Parent = Workspace
	chain.Parent = Workspace
	local started = os.clock()
	while beam.Parent and a0.Parent and a1.Parent do
		local from, to = a0.WorldPosition, a1.WorldPosition
		local flight = math.min(1, (os.clock() - started) / CHAIN_FLIGHT)
		if (to - from).Magnitude > 0.1 then
			local now = CFrame.lookAt(from:Lerp(to, flight), to + (to - from))
			for i, link in links do
				local at = now.Position:Lerp(from, i / #links)
				link.CFrame = now.Rotation * CFrame.Angles(0, 0, math.rad((i % 2) * 90)) + at
			end
			head:PivotTo(now * aim)
		end
		RunService.PreRender:Wait()
	end
	head:Destroy()
	chain:Destroy()
end

-- ----- Cuerdas del Arpón y del Gancho -----
local function onCharacterDescendant(item: Instance)
	if not item:IsA("Beam") or item.Name ~= "HarpoonRope" then
		return
	end
	task.defer(function()
		local a0, a1 = item.Attachment0, item.Attachment1
		if a0 == nil or a1 == nil then
			return
		end
		task.spawn(shootChain, item, a0, a1)
		local color = item.Color.Keypoints[1].Value
		Sfx.playAt("harpoon", a0.WorldPosition, 140)
		Sfx.playAt("chain", a1.WorldPosition, 140, 1.2)
		puff(a1.WorldPosition, color, 14)
		puff(a0.WorldPosition, color, 6)
	end)
end

local function watchPlayer(other: Player)
	local function onCharacter(character: Model)
		character.DescendantAdded:Connect(onCharacterDescendant)
		character.ChildAdded:Connect(function(child)
			if child.Name == "TowerShield" and child:IsA("ForceField") then
				dressShield(character, child)
			end
		end)
	end
	if other.Character then
		onCharacter(other.Character)
	end
	other.CharacterAdded:Connect(onCharacter)

	-- Eliminación: deja de estar en la ronda mientras la arena sigue en pie.
	local wasIn = other:GetAttribute("InTowerRound") == true
	local lastPosition: Vector3? = nil
	other:GetAttributeChangedSignal("InTowerRound"):Connect(function()
		local now = other:GetAttribute("InTowerRound") == true
		if wasIn and not now and Workspace:FindFirstChild("TowerArena") and other ~= player and lastPosition then
			Sfx.playAt("eliminated", lastPosition, 220)
			Effects.worldBurst(lastPosition, Color3.fromRGB(255, 90, 60), 0.6)
		end
		wasIn = now
	end)
	-- Última posición conocida (para el efecto de eliminación de otros jugadores).
	task.spawn(function()
		while other.Parent do
			local character = other.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			if root and other:GetAttribute("InTowerRound") == true then
				lastPosition = root.Position
			end
			task.wait(0.25)
		end
	end)
end

-- ----- Modificador de la ronda y avisos de eliminación -----
local function startRoundAnnouncements(gui: ScreenGui)
	local state = ReplicatedStorage:WaitForChild("TowerGame")

	-- Al entrar en una ronda: cartel grande con el modificador.
	player:GetAttributeChangedSignal("InTowerRound"):Connect(function()
		if player:GetAttribute("InTowerRound") ~= true then
			return
		end
		local id = state:GetAttribute("Modifier")
		local modifier = if type(id) == "string" then TowerRound.modifier(id) else nil
		if modifier == nil then
			return
		end
		task.delay(0.6, function()
			local color = if modifier.id == "clasica" then Theme.colors.orange else Theme.colors.gold
			Effects.bigText(`{modifier.emoji} {modifier.name}`, color, modifier.description)
			Sfx.play(if modifier.id == "clasica" then "whoosh" else "legendary", 0.7)
		end)
	end)

	-- Lista de eliminaciones arriba a la derecha.
	local feed = Theme.new("Frame", {
		Name = "KillFeed",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 150),
		Size = UDim2.fromOffset(330, 200),
		BackgroundTransparency = 1,
	}, gui)
	Theme.new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 6),
	}, feed)

	local lastSeen = 0
	local order = 0
	state:GetAttributeChangedSignal("Feed"):Connect(function()
		local raw = state:GetAttribute("Feed")
		if type(raw) ~= "string" then
			return
		end
		local parts = string.split(raw, "|")
		local count = tonumber(parts[1]) or 0
		if count <= lastSeen or #parts < 5 then
			return
		end
		lastSeen = count
		local attackerId, attacker, victim, kills = tonumber(parts[2]), parts[3], parts[4], tonumber(parts[5]) or 1
		local mine = attackerId == player.UserId

		order += 1
		local row = Theme.panel(feed, {
			Name = "Kill",
			Size = UDim2.fromOffset(330, 40),
			LayoutOrder = -order, -- la más nueva arriba
		})
		local border = row:FindFirstChildOfClass("UIStroke")
		if border then
			border.Color = if mine then Theme.colors.gold else Theme.colors.red
		end
		Theme.label(row, {
			Size = UDim2.new(1, -16, 1, 0),
			Position = UDim2.fromOffset(8, 0),
			Text = `💥 {attacker} tiró a {victim}`,
			TextColor3 = if mine then Theme.colors.gold else Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Right,
		}, 20)
		local scale = Theme.scaleOf(row)
		scale.Scale = 0.6
		Theme.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
		task.delay(5, function()
			Theme.tween(scale, 0.25, { Scale = 0 })
			task.wait(0.3)
			row:Destroy()
		end)
		-- Mi eliminación: celebración.
		if mine then
			Effects.bigText(TowerRound.killTitle(kills), Theme.colors.gold, `Has tirado a {victim}`)
			Effects.flash(Theme.colors.gold, 0.25, 0.3)
			Sfx.play("kill", 1, 1 + math.min(kills - 1, 3) * 0.12)
		end
	end)
end

function TowerFeel.start(gui: ScreenGui)
	startRoundAnnouncements(gui)
	-- Arena actual y futuras.
	local current = Workspace:FindFirstChild("TowerArena")
	if current then
		watchArena(current)
	end
	Workspace.ChildAdded:Connect(function(child)
		if child.Name == "TowerArena" then
			watchArena(child)
		end
	end)

	for _, other in Players:GetPlayers() do
		watchPlayer(other)
	end
	Players.PlayerAdded:Connect(watchPlayer)

	-- Empujones y lanzamientos que me llegan.
	local camera = Workspace.CurrentCamera
	local flying = false
	local knockback = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback") :: RemoteEvent
	knockback.OnClientEvent:Connect(function(velocity: any, seconds: any)
		if typeof(velocity) ~= "Vector3" then
			return
		end
		if type(seconds) == "number" then
			Sfx.play("launch", 0.9, 0.9 + math.random() * 0.2)
			flying = true
			if camera and not Effects.reduced then
				local tween = TweenService:Create(camera, TweenInfo.new(0.25), { FieldOfView = LAUNCH_FOV })
				tween:Play()
			end
		else
			Sfx.play("hit", 0.9, 0.9 + math.random() * 0.25)
		end
	end)

	local function onCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if humanoid == nil then
			return
		end
		local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		local fallSpeed = 0
		humanoid.StateChanged:Connect(function(_, new)
			if new == Enum.HumanoidStateType.Landed then
				local hard = fallSpeed > 45
				if (flying or hard) and root then
					local feet = root.Position - Vector3.new(0, root.Size.Y / 2 + humanoid.HipHeight, 0)
					puff(feet, DUST_COLOR, if flying then 18 else 10)
					Sfx.play("land", if flying then 1 else 0.7, 0.85 + math.random() * 0.2)
					Effects.shake(if flying then 0.35 else 0.2, 0.2)
				end
				if flying then
					flying = false
					if camera then
						local tween = TweenService:Create(camera, TweenInfo.new(0.4), { FieldOfView = BASE_FOV })
						tween:Play()
					end
				end
			end
		end)
		character.ChildAdded:Connect(function(child)
			if child.Name == "TowerShield" then
				Sfx.play("shield")
			end
		end)
		-- Velocidad de caída del último instante (para saber si el aterrizaje es fuerte).
		local connection: RBXScriptConnection
		connection = RunService.Heartbeat:Connect(function()
			if character.Parent == nil or root == nil then
				connection:Disconnect()
				return
			end
			fallSpeed = math.max(0, -root.AssemblyLinearVelocity.Y)
		end)
	end
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		flying = false
		if camera then
			camera.FieldOfView = BASE_FOV
		end
		onCharacter(character)
	end)
	-- Si el vuelo no acaba en un aterrizaje (caes a la lava), la cámara vuelve igual.
	player:GetAttributeChangedSignal("InTowerRound"):Connect(function()
		if player:GetAttribute("InTowerRound") ~= true and camera then
			flying = false
			camera.FieldOfView = BASE_FOV
		end
	end)

	-- Lava cerca: latido grave, más rápido cuanto más cerca (la viñeta roja ya la pone Effects).
	local lastBeat = 0
	RunService.PreRender:Connect(function()
		local arena = Workspace:FindFirstChild("TowerArena")
		local lava = if arena then arena:FindFirstChild("Lava") :: BasePart? else nil
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if lava == nil or root == nil or player:GetAttribute("InTowerRound") ~= true then
			return
		end
		local above = root.Position.Y - (lava.Position.Y + lava.Size.Y / 2)
		local danger = math.clamp(1 - above / DANGER_STUDS, 0, 1)
		local now = os.clock()
		if danger > 0.35 and now - lastBeat > 1.1 - danger * 0.6 then
			lastBeat = now
			Sfx.play("heartbeat", 0.4 + danger * 0.5)
		end
	end)
end

return TowerFeel
