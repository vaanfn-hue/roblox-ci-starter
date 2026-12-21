--!strict
-- Mascotas en 3D que siguen a su dueño. Cada cliente dibuja las de TODOS los jugadores a partir
-- del atributo "EquippedPets" que pone el servidor: el movimiento es local, suave y no gasta red.
-- Son solo decorado: sin colisiones, sin física y no se pueden tocar ni seleccionar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Pets = require(ReplicatedStorage.Shared.Pets)
local PetFollow = require(ReplicatedStorage.Shared.PetFollow)

local PetWorld = {}

type Look = {
	size: number,
	body: Color3,
	accent: Color3,
	wings: boolean,
	horns: boolean,
	glow: boolean,
}

-- Aspecto de cada tipo: más rara = más grande y vistosa.
local LOOKS: { [string]: Look } = {
	perro = {
		size = 1.3,
		body = Color3.fromRGB(176, 128, 82),
		accent = Color3.fromRGB(110, 75, 45),
		wings = false,
		horns = false,
		glow = false,
	},
	gato = {
		size = 1.3,
		body = Color3.fromRGB(240, 165, 80),
		accent = Color3.fromRGB(255, 235, 200),
		wings = false,
		horns = false,
		glow = false,
	},
	zorro = {
		size = 1.5,
		body = Color3.fromRGB(230, 105, 40),
		accent = Color3.fromRGB(250, 245, 240),
		wings = false,
		horns = false,
		glow = false,
	},
	buho = {
		size = 1.6,
		body = Color3.fromRGB(135, 90, 170),
		accent = Color3.fromRGB(230, 200, 120),
		wings = true,
		horns = false,
		glow = false,
	},
	dragon = {
		size = 2,
		body = Color3.fromRGB(60, 170, 95),
		accent = Color3.fromRGB(255, 200, 60),
		wings = true,
		horns = true,
		glow = true,
	},
}

type Entry = {
	kinds: string,
	models: { Model },
	positions: { Vector3 },
}

local folder: Folder
local entries: { [Player]: Entry } = {}

-- ===== Construcción de los modelos =====

local function part(model: Model, name: string, shape: Enum.PartType, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	p.Parent = model
	return p
end

-- Construye el modelo alrededor del origen, mirando hacia -Z (como los personajes).
local function buildModel(kind: string): Model?
	local look = LOOKS[kind]
	if look == nil then
		return nil
	end
	local s = look.size
	local model = Instance.new("Model")
	model.Name = kind

	local body = part(model, "Body", Enum.PartType.Ball, Vector3.one * s, look.body)
	model.PrimaryPart = body

	local function place(p: BasePart, x: number, y: number, z: number, rotZ: number?)
		p.CFrame = CFrame.new(x * s, y * s, z * s) * CFrame.Angles(0, 0, math.rad(rotZ or 0))
	end

	-- Ojos blancos con pupila, en la cara (hacia -Z).
	for _, side in { -1, 1 } do
		local eye = part(model, "Eye", Enum.PartType.Ball, Vector3.one * s * 0.28, Color3.new(1, 1, 1))
		place(eye, side * 0.2, 0.12, -0.4)
		local pupil = part(model, "Pupil", Enum.PartType.Ball, Vector3.one * s * 0.15, Color3.new(0.05, 0.05, 0.05))
		place(pupil, side * 0.2, 0.12, -0.5)
	end

	-- Hocico / pico.
	local snout = part(model, "Snout", Enum.PartType.Ball, Vector3.new(0.3, 0.22, 0.3) * s, look.accent)
	place(snout, 0, -0.1, -0.45)

	-- Orejas (o cuernos en el dragón).
	for _, side in { -1, 1 } do
		local ear = part(
			model,
			if look.horns then "Horn" else "Ear",
			Enum.PartType.Block,
			Vector3.new(0.18, 0.4, 0.12) * s,
			if look.horns then look.accent else look.body:Lerp(Color3.new(0, 0, 0), 0.25)
		)
		place(ear, side * 0.28, 0.5, 0, -side * 20)
	end

	-- Alas para búho y dragón.
	if look.wings then
		for _, side in { -1, 1 } do
			local wing = part(model, "Wing", Enum.PartType.Block, Vector3.new(0.7, 0.12, 0.5) * s, look.accent)
			place(wing, side * 0.6, 0.1, 0.1, side * 25)
		end
	end

	-- La legendaria brilla.
	if look.glow then
		local light = Instance.new("PointLight")
		light.Color = look.accent
		light.Range = 8
		light.Brightness = 1.5
		light.Parent = body
		-- Destellos dorados alrededor de la legendaria.
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Name = "LegendarySparkles"
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 240, 150), look.accent)
		sparkles.LightEmission = 1
		sparkles.Size = NumberSequence.new(0.35, 0)
		sparkles.Rate = 8
		sparkles.Lifetime = NumberRange.new(0.6, 1.1)
		sparkles.Speed = NumberRange.new(1, 3)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Parent = body
	end

	-- Al aparecer: estallido de chispas (se borra solo).
	local spawnBurst = Instance.new("ParticleEmitter")
	spawnBurst.Name = "SpawnBurst"
	spawnBurst.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	spawnBurst.Color = ColorSequence.new(Color3.new(1, 1, 1), look.accent)
	spawnBurst.LightEmission = 1
	spawnBurst.Size = NumberSequence.new(0.5, 0)
	spawnBurst.Rate = 0
	spawnBurst.Lifetime = NumberRange.new(0.4, 0.8)
	spawnBurst.Speed = NumberRange.new(6, 14)
	spawnBurst.SpreadAngle = Vector2.new(180, 180)
	spawnBurst.Parent = body

	return model
end

-- ===== Seguimiento =====

local function clear(entry: Entry)
	for _, model in entry.models do
		model:Destroy()
	end
	table.clear(entry.models)
	table.clear(entry.positions)
end

local function rebuild(player: Player)
	local entry = entries[player]
	if entry == nil then
		return
	end
	local text = player:GetAttribute("EquippedPets")
	local kinds = if type(text) == "string" then text else ""
	if kinds == entry.kinds and #entry.models > 0 then
		return
	end
	clear(entry)
	entry.kinds = kinds
	for _, kind in Pets.decodeEquipped(kinds) do
		local model = buildModel(kind)
		if model then
			model.Name = `{player.Name}_{kind}`
			model.Parent = folder
			table.insert(entry.models, model)
			-- El estallido sale cuando el modelo ya está colocado junto a su dueño.
			task.delay(0.1, function()
				local burst = model.PrimaryPart and model.PrimaryPart:FindFirstChild("SpawnBurst")
				if burst and burst:IsA("ParticleEmitter") then
					burst:Emit(25)
				end
			end)
		end
	end
end

local function track(player: Player)
	if entries[player] then
		return
	end
	entries[player] = { kinds = "", models = {}, positions = {} }
	player:GetAttributeChangedSignal("EquippedPets"):Connect(function()
		rebuild(player)
	end)
	rebuild(player)
end

local function untrack(player: Player)
	local entry = entries[player]
	if entry then
		clear(entry)
		entries[player] = nil
	end
end

local function update(dt: number)
	local camera = Workspace.CurrentCamera
	local cameraPosition = if camera then camera.CFrame.Position else nil
	local now = os.clock()
	local alpha = PetFollow.smoothing(dt)

	for player, entry in entries do
		if #entry.models == 0 then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil then
			continue
		end
		local rootCFrame = root.CFrame
		if cameraPosition and (rootCFrame.Position - cameraPosition).Magnitude > PetFollow.DRAW_DISTANCE then
			continue
		end

		-- Miran hacia donde mira el dueño, pero siempre en horizontal.
		local forward = rootCFrame.LookVector * Vector3.new(1, 0, 1)
		forward = if forward.Magnitude > 1e-3 then forward.Unit else Vector3.new(0, 0, -1)
		local flat = CFrame.lookAt(rootCFrame.Position, rootCFrame.Position + forward)

		for index, model in entry.models do
			local x, y, z = PetFollow.offset(index, now)
			local target = (flat * CFrame.new(x, y, z)).Position
			local current = entry.positions[index]
			if current == nil or PetFollow.shouldSnap((target - current).Magnitude) then
				current = target
			else
				current = current:Lerp(target, alpha)
			end
			entry.positions[index] = current
			model:PivotTo(CFrame.lookAt(current, current + forward))
		end
	end
end

function PetWorld.start()
	folder = Instance.new("Folder")
	folder.Name = "PetModels"
	folder.Parent = Workspace

	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerAdded:Connect(track)
	Players.PlayerRemoving:Connect(untrack)

	-- PreRender: justo antes de dibujar cada frame (el sustituto de RenderStepped).
	RunService.PreRender:Connect(update)
end

return PetWorld
