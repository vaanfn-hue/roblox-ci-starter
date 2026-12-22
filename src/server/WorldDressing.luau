--!strict
-- WorldDressing: ambiente y decoración de Torres del Caos, construidos al arrancar el servidor.
--   · Iluminación: atardecer cálido, sombras, atmósfera con profundidad, nubes, viento y bloom.
--   · Isla flotante: la lobby flota sobre un mar de lava con roca escalonada debajo.
--   · Lobby: plaza volcánica con foso de lava y ocho caminos hasta sus sitios (mercado, santuario de los
--     huevos, campeones, caldera, termas, campamento y gradas), un pueblo de piedra, montañas y la
--     "Torre del Caos" (el monumento del juego) detrás del minijuego.
--   · Arena: dentro del cráter de un volcán, lejos del hub (paredes de terreno, lago y coladas de lava).
-- Solo decora: nada de esto cambia la jugabilidad (no tapa caminos ni la zona de construcción).
-- Es idempotente: si ya existe la carpeta Decor, la rehace. Los movimientos (girar, flotar) y las
-- explosiones ambientales los hace cada cliente (Effects) con las etiquetas que se ponen aquí.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Eruption = require(ReplicatedStorage.Shared.Eruption)
local LobbyLayout = require(ReplicatedStorage.Shared.LobbyLayout)
local StoreAssets = require(ReplicatedStorage.Shared.StoreAssets)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local MapScenery = require(script.Parent.MapScenery)

local WorldDressing = {}

local SEED = 20261221 -- misma decoración en cada servidor

local PALETTE = {
	rock = Color3.fromRGB(58, 46, 66),
	rockLight = Color3.fromRGB(86, 70, 92),
	rockDark = Color3.fromRGB(36, 28, 42),
	path = Color3.fromRGB(214, 128, 62),
	pathEdge = Color3.fromRGB(120, 70, 44),
	lava = Color3.fromRGB(255, 86, 20),
	orange = Color3.fromRGB(255, 136, 32),
	yellow = Color3.fromRGB(255, 210, 80),
	blue = Color3.fromRGB(40, 190, 255),
	purple = Color3.fromRGB(168, 84, 255),
	grass = Color3.fromRGB(88, 176, 70),
	green = Color3.fromRGB(70, 220, 110),
}

local rng = Random.new(SEED)
local decor: Folder

-- ===== Piezas =====

-- El neón brilla según lo claro que sea su color: se apaga aquí para que ninguna pieza deslumbre.
local function softNeon(color: Color3): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s * 0.8, v * 0.5)
end

-- Líneas, aros y remates: color sin brillo propio. La lava lleva costra. Solo brilla lo que da luz.
local PAINTED = { "Line", "Ring", "Stripe", "Band", "Trim", "Rim", "Rug", "Eye", "ArchGlow", "PlanterGlow" }
local function calmNeon(p: BasePart)
	if p.Name == "LampCore" then
		return -- la vela de un farol sí se ve encendida
	end
	if string.find(p.Name, "Lava") and p.Name ~= "LavaSea" then
		p.Material = Enum.Material.CrackedLava
		return
	end
	for _, word in PAINTED do
		if string.find(p.Name, word) then
			local h, s, v = p.Color:ToHSV()
			p.Material = Enum.Material.SmoothPlastic
			p.Color = Color3.fromHSV(h, s * 0.75, v * 0.7)
			return
		end
	end
	p.Color = softNeon(p.Color)
end

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Slate
	p.Color = PALETTE.rock
	if props.Shape then
		p.Shape = props.Shape -- antes que el tamaño: cambiar la forma puede tocar el tamaño
	end
	for key, value in props do
		(p :: any)[key] = value
	end
	if p.Material == Enum.Material.Neon then
		calmNeon(p)
	end
	p.Parent = parent
	return p
end

-- Decoración que no se pisa ni estorba: sin colisión, sin raycasts y sin sombra si es pequeña.
local function prop(parent: Instance, props: { [string]: any }): Part
	props.CanCollide = if props.CanCollide == nil then false else props.CanCollide
	props.CanQuery = false
	return part(parent, props)
end

-- Objeto del pack de la tienda (StoreAssets), apoyado en `ground`. nil si el modelo no está en el place.
local function storeProp(parent: Instance, name: string, height: number, ground: CFrame): MeshPart?
	local item = StoreAssets.prop(name, height, ground)
	if item then
		item.Name = `Store{name}`
		item.Parent = parent
	end
	return item
end

local function folder(name: string, parent: Instance?): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent or decor
	return f
end

-- Disco plano (cilindro tumbado) de radio r: para anillos y plazas.
local function disc(
	parent: Instance,
	center: Vector3,
	radius: number,
	thickness: number,
	props: { [string]: any }
): Part
	props.Shape = Enum.PartType.Cylinder
	props.Size = Vector3.new(thickness, radius * 2, radius * 2)
	props.CFrame = CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90))
	return prop(parent, props)
end

-- Anillo de neón: disco de neón con otro disco del color del suelo encima, algo más pequeño.
local function ring(parent: Instance, center: Vector3, radius: number, width: number, color: Color3, inner: Color3)
	disc(parent, center, radius, 0.3, { Material = Enum.Material.Neon, Color = color })
	disc(
		parent,
		center + Vector3.new(0, 0.05, 0),
		radius - width,
		0.32,
		{ Material = Enum.Material.Slate, Color = inner }
	)
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

local function fire(parent: BasePart, size: number)
	local f = Instance.new("Fire")
	f.Size = size
	f.Heat = size * 1.5
	f.Color = PALETTE.orange
	f.SecondaryColor = PALETTE.yellow
	f.Parent = parent
	local light = Instance.new("PointLight")
	light.Color = PALETTE.orange
	light.Range = size * 3
	light.Brightness = 1.04
	light.Shadows = false
	light.Parent = parent
end

-- Roca irregular: bloque girado al azar.
local function rock(parent: Instance, position: Vector3, size: Vector3, color: Color3?): Part
	return part(parent, {
		Name = "Rock",
		Size = size,
		CFrame = CFrame.new(position) * CFrame.Angles(
			math.rad(rng:NextNumber(-15, 15)),
			math.rad(rng:NextNumber(0, 360)),
			math.rad(rng:NextNumber(-15, 15))
		),
		Color = color or (if rng:NextNumber() < 0.5 then PALETTE.rock else PALETTE.rockLight),
		Material = if rng:NextNumber() < 0.6 then Enum.Material.Slate else Enum.Material.Basalt,
		CanCollide = size.Y > 3,
		CastShadow = size.Magnitude > 6,
	})
end

-- Cristal: tres prismas de neón inclinados.
local function crystal(parent: Instance, base: Vector3, color: Color3, scale: number)
	for i = 1, 3 do
		local height = rng:NextNumber(3, 6) * scale
		prop(parent, {
			Name = "Crystal",
			-- Solo una punta brilla: con las tres de neón el brillo lo tapaba todo.
			Material = if i == 1 then Enum.Material.Neon else Enum.Material.Glass,
			Color = if i == 1 then color:Lerp(Color3.new(0, 0, 0), 0.35) else color,
			Transparency = if i == 1 then 0.1 else 0.2,
			Reflectance = if i == 1 then 0 else 0.1,
			Size = Vector3.new(1.2 * scale, height, 1.2 * scale),
			CFrame = CFrame.new(base + Vector3.new(0, height / 2 - 0.5, 0))
				* CFrame.Angles(0, math.rad(i * 120 + rng:NextNumber(0, 40)), 0)
				* CFrame.Angles(math.rad(rng:NextNumber(10, 28)), 0, math.rad(45)),
			CastShadow = false,
		})
	end
end

-- ===== Iluminación y cielo =====

local function setLighting()
	Lighting.ClockTime = 16.4
	Lighting.GeographicLatitude = 28
	Lighting.Brightness = 2.6
	Lighting.GlobalShadows = true
	Lighting.Ambient = Color3.fromRGB(70, 56, 84)
	Lighting.OutdoorAmbient = Color3.fromRGB(128, 112, 148)
	Lighting.ColorShift_Top = Color3.fromRGB(255, 214, 170)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 1
	Lighting.ExposureCompensation = 0.1
	Lighting.ShadowSoftness = 0.25

	local function effect<T>(className: string, name: string): T
		local existing = Lighting:FindFirstChild(name)
		if existing and existing.ClassName == className then
			return existing :: any
		end
		local created = Instance.new(className)
		created.Name = name
		created.Parent = Lighting
		return created :: any
	end

	local atmosphere = effect("Atmosphere", "ChaosAtmosphere") :: Atmosphere
	atmosphere.Density = 0.3
	atmosphere.Offset = 0.2
	atmosphere.Color = Color3.fromRGB(255, 168, 128)
	atmosphere.Decay = Color3.fromRGB(140, 58, 104)
	atmosphere.Glare = 0.5
	atmosphere.Haze = 1.4

	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or effect("BloomEffect", "Bloom")
	bloom.Intensity = 0.3
	bloom.Size = 18
	bloom.Threshold = 1.6

	-- Menos saturación y más contraste: colores de juego, no de plástico.
	local grading = effect("ColorCorrectionEffect", "ChaosColor") :: ColorCorrectionEffect
	grading.Saturation = 0.04
	grading.Contrast = 0.16
	grading.Brightness = 0.01
	grading.TintColor = Color3.fromRGB(255, 244, 232)

	-- Fondo ligeramente desenfocado: da escala y profundidad.
	local depth = effect("DepthOfFieldEffect", "ChaosDepth") :: DepthOfFieldEffect
	depth.FarIntensity = 0.18
	depth.FocusDistance = 70
	depth.InFocusRadius = 90
	depth.NearIntensity = 0

	local rays = effect("SunRaysEffect", "ChaosSunRays") :: SunRaysEffect
	rays.Intensity = 0.06
	rays.Spread = 0.5

	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = 0.55
	clouds.Density = 0.55
	clouds.Color = Color3.fromRGB(255, 206, 186)
	clouds.Parent = Workspace.Terrain
	Workspace.GlobalWind = Vector3.new(10, 0, 5)
end

-- ===== Isla flotante y mar de lava =====

-- Roca escalonada debajo de una plataforma: capas cada vez más pequeñas hacia abajo, con rocas
-- que sobresalen por los bordes y alguna veta de lava.
local function underside(parent: Instance, center: Vector3, width: number, depth: number)
	local layers = { { 0.98, 20 }, { 0.82, 24 }, { 0.6, 30 }, { 0.36, 34 }, { 0.14, 40 } }
	local top = center.Y - 16
	for index, layer in layers do
		local w, d = width * layer[1], depth * layer[1]
		local h = layer[2]
		part(parent, {
			Name = `Underside{index}`,
			Size = Vector3.new(w, h, d),
			CFrame = CFrame.new(center.X, top - h / 2, center.Z) * CFrame.Angles(0, math.rad(index * 7), 0),
			Color = if index % 2 == 0 then PALETTE.rock else PALETTE.rockDark,
			Material = Enum.Material.Slate,
			CanCollide = false,
			CanQuery = false,
			CastShadow = false,
		})
		for _ = 1, 7 do
			local side = rng:NextInteger(1, 4)
			local along = rng:NextNumber(-0.45, 0.45)
			local x = if side <= 2 then (if side == 1 then w / 2 else -w / 2) else along * w
			local z = if side > 2 then (if side == 3 then d / 2 else -d / 2) else along * d
			local size = rng:NextNumber(14, 30)
			local chunk =
				rock(parent, Vector3.new(center.X + x, top - h / 2, center.Z + z), Vector3.new(size, h * 1.1, size))
			chunk.CanCollide = false
			chunk.CanQuery = false
			chunk.CastShadow = false
		end
		top -= h
	end
	-- Vetas de lava en la roca.
	for _ = 1, 6 do
		local angle = rng:NextNumber(0, math.pi * 2)
		prop(parent, {
			Name = "LavaVein",
			Material = Enum.Material.Neon,
			Color = PALETTE.lava,
			Size = Vector3.new(1.2, rng:NextNumber(18, 40), 1.2),
			CFrame = CFrame.new(
				center.X + math.cos(angle) * width * 0.41,
				center.Y - 40,
				center.Z + math.sin(angle) * depth * 0.41
			) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-20, 20))),
			CastShadow = false,
		})
	end
end

local function lavaSea(parent: Instance)
	local y = -190
	for gx = -1, 1 do
		for gz = -1, 1 do
			local center = Vector3.new(gx * 2048, y, gz * 2048)
			prop(parent, {
				Name = "LavaSea",
				Material = Enum.Material.Neon,
				Color = PALETTE.lava,
				Size = Vector3.new(2048, 2, 2048),
				Position = center,
				CastShadow = false,
				CanTouch = false,
			})
			prop(parent, {
				Name = "LavaCrust",
				Material = Enum.Material.CrackedLava,
				Color = Color3.fromRGB(255, 120, 50),
				Transparency = 0,
				Size = Vector3.new(2048, 1, 2048),
				Position = center + Vector3.new(0, 1.6, 0),
				CastShadow = false,
				CanTouch = false,
			})
		end
	end
	-- Ascuas que suben del mar de lava bajo la isla.
	local source = prop(parent, {
		Name = "EmberSource",
		Transparency = 1,
		Size = Vector3.new(400, 1, 400),
		Position = Vector3.new(0, y + 2, 0),
	})
	emitter(source, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(1.2, 0),
		Rate = 40,
		Lifetime = NumberRange.new(6, 9),
		Speed = NumberRange.new(14, 26),
		SpreadAngle = Vector2.new(10, 10),
		EmissionDirection = Enum.NormalId.Top,
	})
end

-- ===== Lobby: plaza volcánica y sus sitios =====
-- La plaza está en el centro, sobre roca volcánica agrietada y cerrada por montañas y tres volcanes. De ella
-- salen ocho caminos, cada uno con su color y un arco con el nombre del sitio al que lleva (posiciones en
-- LobbyLayout):
--   oeste (morado) → entrada del minijuego y Torre del Caos · este (verde) → santuario de los huevos
--   norte (dorado) → campeones de la semana (SocialService)  · sur (naranja) → la caldera de lava
--   diagonales: mercado, termas, campamento de misiones y gradas de la pantalla en directo.
-- Entre los sitios hay un pueblo de piedra, árboles de brasas y agujas de basalto; arriba, islas flotantes.

local PLAZA_RADIUS = LobbyLayout.PLAZA_RADIUS
local MOAT_RADIUS = LobbyLayout.MOAT_RADIUS
local MONUMENT_RADIUS = 51
local GROUND_TOP = 0 -- cara de arriba del Baseplate

type Axis = { dir: Vector3, color: Color3, finish: number }

-- finish: hasta dónde llega la avenida que sale de la plaza.
local AXES: { Axis } = {
	{ dir = Vector3.new(-1, 0, 0), color = PALETTE.purple, finish = 83 },
	{ dir = Vector3.new(0, 0, -1), color = PALETTE.yellow, finish = 77 },
	{ dir = Vector3.new(0, 0, 1), color = PALETTE.orange, finish = 80 },
	{ dir = Vector3.new(1, 0, 0), color = PALETTE.green, finish = 63 },
}

-- Sitios que se dejan libres al repartir árboles y rocas.
local CLEARINGS: { { at: Vector3, radius: number } } = {
	{ at = LobbyLayout.GATE, radius = 18 },
	{ at = Vector3.new(-152, 0, 0), radius = 27 }, -- Torre del Caos
	{ at = LobbyLayout.CHAMPIONS, radius = 31 },
	{ at = LobbyLayout.SANCTUARY, radius = 45 },
	{ at = Vector3.new(Eruption.CENTER_X, 0, Eruption.CENTER_Z), radius = Eruption.MAX_RADIUS },
	{ at = LobbyLayout.MARKET, radius = 30 },
	{ at = LobbyLayout.GARDEN, radius = 37 },
	{ at = LobbyLayout.CAMP, radius = 27 },
	{ at = LobbyLayout.THEATRE, radius = 31 },
}

local HOUSES = {
	Vector3.new(122, 0, -66),
	Vector3.new(118, 0, -104),
	Vector3.new(80, 0, -122),
	Vector3.new(44, 0, -134),
	Vector3.new(124, 0, 66),
	Vector3.new(118, 0, 108),
	Vector3.new(84, 0, 128),
	Vector3.new(54, 0, 136),
	Vector3.new(-48, 0, 134),
	Vector3.new(-80, 0, 124),
	Vector3.new(-116, 0, 104),
	Vector3.new(-122, 0, 62),
	Vector3.new(-122, 0, -62),
	Vector3.new(-118, 0, -106),
	Vector3.new(-80, 0, -126),
	Vector3.new(-44, 0, -134),
}

-- ===== Suelo de terreno =====
-- El suelo plano de piezas (Baseplate) se ve de plástico. Debajo se rellena terreno:
-- pizarra oscura con grietas de lava. La pieza se vuelve invisible pero sigue
-- ahí con su colisión, así que el juego se juega exactamente igual.
local GROUND_DEPTH = 8
-- Roblox dibuja la superficie del terreno 2 studs por encima del bloque rellenado (medido en Studio).
-- Con 2.5 de margen el terreno queda medio stud por debajo del suelo de piezas: así la plaza, la calzada
-- y los anillos (piezas finas a ras de suelo) se ven por encima.
local GROUND_DROP = 2.5
local GROUND_Y = GROUND_TOP - GROUND_DROP - GROUND_DEPTH / 2 -- centro de la capa de terreno

local function terrainUnder(floor: BasePart?, material: Enum.Material)
	if floor == nil or not floor:IsA("BasePart") then
		return
	end
	local top = floor.Position.Y + floor.Size.Y / 2
	Workspace.Terrain:FillBlock(
		CFrame.new(floor.Position.X, top - GROUND_DROP - GROUND_DEPTH / 2, floor.Position.Z),
		Vector3.new(floor.Size.X, GROUND_DEPTH, floor.Size.Z),
		material
	)
	floor.Transparency = 1
	floor.CastShadow = false
end

local function terrainGround()
	local terrain = Workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Slate, Color3.fromRGB(70, 52, 54))
	terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromRGB(92, 66, 64))
	terrainUnder(Workspace:FindFirstChild("Baseplate") :: BasePart?, Enum.Material.Slate)
end

-- Grieta de lava serpenteante en el suelo: tramos de terreno de lava a ras de la pizarra.
local function lavaCrack(start: Vector3, heading: number, segments: number)
	local position = Vector3.new(start.X, GROUND_Y, start.Z)
	for _ = 1, segments do
		heading += rng:NextNumber(-0.45, 0.45)
		local length = rng:NextNumber(10, 18)
		local direction = Vector3.new(math.cos(heading), 0, math.sin(heading))
		local middle = position + direction * (length / 2)
		Workspace.Terrain:FillBlock(
			CFrame.lookAt(middle, middle + direction),
			Vector3.new(rng:NextNumber(3, 5), GROUND_DEPTH, length + 3),
			Enum.Material.CrackedLava
		)
		position += direction * length
		if math.abs(position.X) > 236 or math.abs(position.Z) > 236 then
			return
		end
	end
end

-- Montaña: varias bolas de terreno de pizarra y roca solapadas.
local function mountain(center: Vector3, size: number)
	for _ = 1, rng:NextInteger(3, 5) do
		local offset = Vector3.new(
			rng:NextNumber(-0.6, 0.6) * size,
			rng:NextNumber(-0.15, 0.4) * size,
			rng:NextNumber(-0.6, 0.6) * size
		)
		Workspace.Terrain:FillBall(
			center + offset,
			size * rng:NextNumber(0.55, 1),
			if rng:NextNumber() < 0.65 then Enum.Material.Slate else Enum.Material.Rock
		)
	end
end

-- Volcán de fondo: cono de terreno con cráter de lava, coladas por la ladera, humo y ascuas.
local function backdropVolcano(parent: Instance, base: Vector3, radius: number, height: number)
	local terrain = Workspace.Terrain
	local steps = 10
	local stepHeight = height / steps
	for i = 0, steps - 1 do
		terrain:FillCylinder(
			CFrame.new(base + Vector3.new(0, i * stepHeight + stepHeight / 2 - 6, 0)),
			stepHeight + 2,
			radius * (1 - (i / steps) * 0.82),
			Enum.Material.Slate
		)
	end
	local top = base + Vector3.new(0, height - 6, 0)
	local craterRadius = radius * 0.18 + 2
	terrain:FillCylinder(CFrame.new(top), 4, craterRadius, Enum.Material.CrackedLava)
	-- Coladas de lava por la ladera (sobre la superficie del cono).
	for _ = 1, 3 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local from = top + outward * (radius * 0.26)
		local to = base + outward * (radius * 0.98) + Vector3.new(0, -2, 0)
		terrain:FillBlock(
			CFrame.lookAt((from + to) / 2, to),
			Vector3.new(4, 4, (to - from).Magnitude),
			Enum.Material.CrackedLava
		)
	end
	local vent = prop(parent, {
		Name = "VolcanoVent",
		Transparency = 1,
		Size = Vector3.new(craterRadius * 1.4, 1, craterRadius * 1.4),
		Position = top + Vector3.new(0, 3, 0),
	})
	CollectionService:AddTag(vent, "ChaosAmbientFx")
	emitter(vent, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(120, 92, 92), Color3.fromRGB(46, 36, 44)),
		Size = NumberSequence.new(8, 26),
		Transparency = NumberSequence.new(0.35, 1),
		Rate = 6,
		Lifetime = NumberRange.new(6, 9),
		Speed = NumberRange.new(8, 14),
		SpreadAngle = Vector2.new(12, 12),
		Acceleration = Vector3.new(4, 1, 2),
		EmissionDirection = Enum.NormalId.Top,
	})
	emitter(vent, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(0.9, 0),
		Rate = 16,
		Lifetime = NumberRange.new(2, 3.5),
		Speed = NumberRange.new(16, 28),
		SpreadAngle = Vector2.new(25, 25),
		Acceleration = Vector3.new(0, -14, 0),
		EmissionDirection = Enum.NormalId.Top,
	})
	local light = Instance.new("PointLight")
	light.Color = PALETTE.lava
	light.Range = 60
	light.Brightness = 1.95
	light.Shadows = false
	light.Parent = vent
end

local function dressExisting()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Color = PALETTE.rockDark
		baseplate.Material = Enum.Material.Basalt
	end
	local spawnLocation = Workspace:FindFirstChildOfClass("SpawnLocation")
	if spawnLocation then
		spawnLocation.Material = Enum.Material.Basalt
		spawnLocation.Color = PALETTE.rockDark
		local decal = spawnLocation:FindFirstChildOfClass("Decal")
		if decal then
			decal.Transparency = 1
		end
	end
	local lobby = Workspace:FindFirstChild("TowerLobby")
	local pad = lobby and lobby:FindFirstChild("Pad")
	if pad and pad:IsA("BasePart") then
		pad.Color = softNeon(PALETTE.purple)
		pad.Material = Enum.Material.Neon
	end
end

local function embers(parent: BasePart, rate: number, direction: Enum.NormalId)
	emitter(parent, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(0.4, 0),
		Rate = rate,
		Lifetime = NumberRange.new(1.5, 3),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(25, 25),
		EmissionDirection = direction,
	})
end

-- Brasero sobre un poste de basalto.
-- Cilindro de pie (los de Roblox vienen tumbados). Solo choca si `solid`.
local function drum(
	parent: Instance,
	name: string,
	center: Vector3,
	diameter: number,
	height: number,
	material: Enum.Material,
	color: Color3,
	solid: boolean?
): Part
	return prop(parent, {
		Name = name,
		Shape = Enum.PartType.Cylinder,
		Material = material,
		Color = color,
		Size = Vector3.new(height, diameter, diameter),
		CFrame = CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)),
		CanCollide = solid == true,
		CastShadow = height > 2,
	})
end

-- Óvalo liso: una bola de Roblox no se puede estirar, un bloque con malla de esfera sí.
local function ovoid(parent: Instance, props: { [string]: any }): Part
	props.CastShadow = false
	local p = prop(parent, props)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local IRON = Color3.fromRGB(46, 38, 46)

-- Farol de hierro: vela encendida dentro de un cristal redondo, con barrotes y tejadillo en punta.
-- `center` es el centro del cristal. Devuelve la vela, que es donde va la luz.
local function lantern(parent: Instance, center: Vector3, scale: number, color: Color3, range: number?): Part
	local function at(y: number): Vector3
		return center + Vector3.new(0, y * scale, 0)
	end
	local metal = Enum.Material.Metal
	local core = ovoid(parent, {
		Name = "LampCore",
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(226, 124, 36),
		Size = Vector3.new(0.55, 0.9, 0.55) * scale,
		Position = at(-0.05),
	})
	local glass = drum(parent, "LampGlass", center, 1.05 * scale, 1.3 * scale, Enum.Material.Glass, color)
	glass.Transparency = 0.75
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		prop(parent, {
			Name = "LampBar",
			Material = metal,
			Color = IRON,
			Size = Vector3.new(0.1, 1.35, 0.1) * scale,
			Position = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 0.54 * scale,
			CastShadow = false,
		})
	end
	drum(parent, "LampBase", at(-0.74), 1.3 * scale, 0.2 * scale, metal, IRON)
	drum(parent, "LampRoof", at(0.74), 1.5 * scale, 0.18 * scale, metal, IRON)
	drum(parent, "LampRoof", at(0.92), 1.05 * scale, 0.2 * scale, metal, IRON)
	drum(parent, "LampRoof", at(1.1), 0.55 * scale, 0.2 * scale, metal, IRON)
	if range then
		local light = Instance.new("PointLight")
		light.Color = color:Lerp(Color3.fromRGB(255, 200, 130), 0.5)
		light.Range = range
		light.Brightness = 0.8
		light.Shadows = false
		light.Parent = core
	end
	return core
end

-- Farola: pie de piedra, poste de hierro y un brazo del que cuelga el farol hacia el camino (frente de `face`).
local function streetLamp(parent: Instance, face: CFrame, color: Color3, range: number?)
	local base = face.Position
	local metal = Enum.Material.Metal
	drum(parent, "LampFoot", base + Vector3.new(0, 0.35, 0), 1.9, 0.7, Enum.Material.Basalt, PALETTE.rock, true)
	drum(parent, "LampFoot", base + Vector3.new(0, 0.9, 0), 1.1, 0.5, Enum.Material.Basalt, PALETTE.rockDark, true)
	drum(parent, "LampPost", base + Vector3.new(0, 4.6, 0), 0.42, 7.2, metal, IRON, true)
	drum(parent, "LampCollar", base + Vector3.new(0, 2.4, 0), 0.7, 0.25, metal, IRON)
	drum(parent, "LampCollar", base + Vector3.new(0, 7, 0), 0.7, 0.25, metal, IRON)
	ovoid(parent, {
		Name = "LampFinial",
		Material = metal,
		Color = IRON,
		Size = Vector3.new(0.6, 0.9, 0.6),
		Position = base + Vector3.new(0, 8.5, 0),
	})
	-- Brazo, tirante en diagonal y gancho.
	prop(parent, {
		Name = "LampArm",
		Material = metal,
		Color = IRON,
		Size = Vector3.new(0.24, 0.24, 2),
		CFrame = face * CFrame.new(0, 7.9, -1),
		CastShadow = false,
	})
	prop(parent, {
		Name = "LampBrace",
		Material = metal,
		Color = IRON,
		Size = Vector3.new(0.18, 0.18, 1.6),
		CFrame = face * CFrame.new(0, 7.4, -0.6) * CFrame.Angles(math.rad(42), 0, 0),
		CastShadow = false,
	})
	prop(parent, {
		Name = "LampHook",
		Material = metal,
		Color = IRON,
		Size = Vector3.new(0.12, 0.6, 0.12),
		CFrame = face * CFrame.new(0, 7.6, -1.7),
		CastShadow = false,
	})
	lantern(parent, (face * CFrame.new(0, 6.15, -1.7)).Position, 1.05, color, range)
end

-- Llama con volumen (dos óvalos, uno dentro de otro, y la punta) además de las partículas de fuego.
local function flame(parent: Instance, base: Vector3, size: number)
	ovoid(parent, {
		Name = "FlameOuter",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Transparency = 0.45,
		Size = Vector3.new(0.6, 1.15, 0.6) * size,
		Position = base + Vector3.new(0, 0.42 * size, 0),
	})
	ovoid(parent, {
		Name = "FlameInner",
		Material = Enum.Material.Neon,
		Color = PALETTE.yellow,
		Size = Vector3.new(0.32, 0.7, 0.32) * size,
		Position = base + Vector3.new(0, 0.3 * size, 0),
	})
	-- Punta de la llama, algo ladeada.
	ovoid(parent, {
		Name = "FlameTip",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Transparency = 0.45,
		Size = Vector3.new(0.26, 0.75, 0.26) * size,
		CFrame = CFrame.new(base + Vector3.new(0.07, 0.95, 0) * size) * CFrame.Angles(0, 0, math.rad(-10)),
	})
end

-- Antorcha: poste redondo con pie, cuenco que se abre hacia arriba, garras de hierro, brasas y llama.
local function firePost(parent: Instance, base: Vector3, height: number, size: number)
	local basalt, metal = Enum.Material.Basalt, Enum.Material.Metal
	local function at(y: number): Vector3
		return base + Vector3.new(0, y, 0)
	end
	if height > 1 then
		drum(parent, "BrazierFoot", at(0.3), size * 0.95, 0.6, basalt, PALETTE.rock, true)
		drum(parent, "BrazierFoot", at(0.8), size * 0.65, 0.4, basalt, PALETTE.rockDark, true)
		drum(parent, "BrazierPost", at(height / 2), size * 0.32, height, basalt, PALETTE.rockDark, true)
		drum(parent, "BrazierCollar", at(height * 0.72), size * 0.45, 0.3, metal, IRON)
	end
	local top = height
	for i, width in { 0.5, 0.78, 1 } do
		local thick = size * (if i == 3 then 0.2 else 0.14)
		drum(parent, "BrazierBowl", at(top + thick / 2), size * width, thick, basalt, PALETTE.rock, true)
		top += thick
	end
	drum(parent, "BrazierLip", at(top), size * 1.1, size * 0.07, metal, IRON)
	for i = 0, 3 do
		local turn = CFrame.new(at(top)) * CFrame.Angles(0, math.rad(45 + i * 90), 0)
		prop(parent, {
			Name = "BrazierClaw",
			Material = metal,
			Color = IRON,
			Size = Vector3.new(0.1, 0.42, 0.14) * size,
			CFrame = turn * CFrame.new(0, 0.12 * size, -0.53 * size) * CFrame.Angles(math.rad(14), 0, 0),
			CastShadow = false,
		})
	end
	local neon = Enum.Material.Neon
	local coals = drum(parent, "BrazierCoals", at(top + size * 0.03), size * 0.86, size * 0.08, neon, PALETTE.lava)
	flame(parent, at(top), size)
	fire(coals, size * 1.2)
end

-- Plaza central: piedra un poco elevada, foso de lava alrededor, rayas de color hacia cada destino
-- y una tarima de basalto bajo el spawn.
local function plaza(parent: Instance)
	disc(parent, Vector3.new(0, 0.1, 0), MOAT_RADIUS + 1.2, 0.3, {
		Name = "MoatRim",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
	})
	local moat = disc(parent, Vector3.new(0, 0.16, 0), MOAT_RADIUS, 0.3, {
		Name = "LavaMoat",
		Material = Enum.Material.Neon,
		Color = PALETTE.lava,
	})
	disc(parent, Vector3.new(0, 0.2, 0), MOAT_RADIUS - 0.3, 0.3, {
		Name = "MoatCrust",
		Material = Enum.Material.CrackedLava,
		Color = Color3.fromRGB(255, 130, 60),
		Transparency = 0.45,
	})
	embers(moat, 12, Enum.NormalId.Right) -- el disco está tumbado: su eje X apunta arriba

	disc(parent, Vector3.new(0, 0.3, 0), PLAZA_RADIUS, 0.6, {
		Name = "Plaza",
		CanCollide = true,
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(78, 66, 82),
	})
	disc(parent, Vector3.new(0, 0.62, 0), PLAZA_RADIUS - 1.4, 0.3, {
		Name = "PlazaRing",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
	})
	disc(parent, Vector3.new(0, 0.65, 0), PLAZA_RADIUS - 2, 0.32, {
		Name = "PlazaTiles",
		CanCollide = true,
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(110, 96, 112),
	})
	-- Rayas: de colores en los cuatro ejes, finas en las diagonales.
	local inner, outer = 9.5, PLAZA_RADIUS - 2
	for i = 0, 7 do
		local angle = i * math.pi / 4
		local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local axisColor: Color3? = nil
		for _, axis in AXES do
			if axis.dir:Dot(direction) > 0.99 then
				axisColor = axis.color
			end
		end
		local middle = direction * ((inner + outer) / 2) + Vector3.new(0, 0.86, 0)
		prop(parent, {
			Name = "PlazaStripe",
			Material = Enum.Material.Neon,
			Color = axisColor or PALETTE.orange,
			Transparency = if axisColor then 0 else 0.35,
			Size = Vector3.new(if axisColor then 1 else 0.4, 0.1, outer - inner),
			CFrame = CFrame.lookAt(middle, middle + direction),
			CastShadow = false,
		})
	end
	disc(parent, Vector3.new(0, 0.7, 0), 9.5, 0.3, {
		Name = "DaisRing",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
	})
	disc(parent, Vector3.new(0, 0.74, 0), 8.8, 0.32, {
		Name = "Dais",
		CanCollide = true,
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
	})
end

-- Puente de piedra sobre el foso, con una línea del color de su destino.
local function bridge(parent: Instance, axis: Axis)
	local from, to = PLAZA_RADIUS - 1, MOAT_RADIUS + 3
	local length = to - from
	local middle = axis.dir * ((from + to) / 2)
	local frame = CFrame.lookAt(middle, middle + axis.dir)
	part(parent, {
		Name = "Bridge",
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(78, 66, 82),
		Size = Vector3.new(12, 0.6, length),
		CFrame = frame + Vector3.new(0, 0.3, 0),
	})
	prop(parent, {
		Name = "BridgeLine",
		Material = Enum.Material.Neon,
		Color = axis.color,
		Size = Vector3.new(1, 0.1, length),
		CFrame = frame + Vector3.new(0, 0.62, 0),
		CastShadow = false,
	})
	for _, side in { -1, 1 } do
		prop(parent, {
			Name = "BridgeCurb",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(0.8, 0.9, length),
			CFrame = frame * CFrame.new(side * 6.4, 0.45, 0),
		})
		local post = frame * CFrame.new(side * 6.4, 0, -length / 2 + 0.6)
		local at, basalt = post.Position, Enum.Material.Basalt
		drum(parent, "BridgeFoot", at + Vector3.new(0, 0.5, 0), 2, 1, basalt, PALETTE.rockDark, true)
		drum(parent, "BridgePost", at + Vector3.new(0, 2, 0), 1.3, 4, basalt, PALETTE.rock, true)
		lantern(parent, at + Vector3.new(0, 4.9, 0), 1.05, axis.color)
	end
end

-- Monumento de las diagonales: columna de basalto con bandas de neón y un gran brasero arriba.
local function monument(parent: Instance, base: Vector3, color: Color3)
	part(parent, {
		Name = "MonumentBase",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Size = Vector3.new(6, 2, 6),
		Position = base + Vector3.new(0, 1, 0),
	})
	part(parent, {
		Name = "Monument",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rock,
		Size = Vector3.new(3.4, 15, 3.4),
		Position = base + Vector3.new(0, 9.5, 0),
	})
	for _, y in { 6, 13 } do
		prop(parent, {
			Name = "MonumentBand",
			Material = Enum.Material.Neon,
			Color = color,
			Size = Vector3.new(3.8, 0.5, 3.8),
			Position = base + Vector3.new(0, y, 0),
			CastShadow = false,
		})
	end
	firePost(parent, base + Vector3.new(0, 17, 0), 0.4, 5)
end

-- Caldera al sur: charca de lava rodeada de rocas, con un surtidor de ascuas y humo de calor.
local function caldera(parent: Instance, center: Vector3, radius: number)
	disc(parent, center + Vector3.new(0, 0.1, 0), radius + 1.5, 0.3, {
		Name = "CalderaRim",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
	})
	local pool = disc(parent, center + Vector3.new(0, 0.18, 0), radius, 0.3, {
		Name = "CalderaLava",
		Material = Enum.Material.Neon,
		Color = PALETTE.lava,
	})
	disc(parent, center + Vector3.new(0, 0.22, 0), radius - 0.3, 0.3, {
		Name = "CalderaCrust",
		Material = Enum.Material.CrackedLava,
		Color = Color3.fromRGB(255, 130, 60),
		Transparency = 0.4,
	})
	CollectionService:AddTag(pool, "ChaosAmbientFx")
	emitter(pool, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(0.7, 0),
		Rate = 28,
		Lifetime = NumberRange.new(1.5, 2.5),
		Speed = NumberRange.new(20, 30),
		SpreadAngle = Vector2.new(14, 14),
		Acceleration = Vector3.new(0, -30, 0),
		EmissionDirection = Enum.NormalId.Right, -- disco tumbado: su eje X apunta arriba
	})
	emitter(pool, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(150, 96, 80), Color3.fromRGB(60, 44, 50)),
		Size = NumberSequence.new(4, 12),
		Transparency = NumberSequence.new(0.6, 1),
		Rate = 4,
		Lifetime = NumberRange.new(3, 5),
		Speed = NumberRange.new(4, 8),
		SpreadAngle = Vector2.new(20, 20),
		EmissionDirection = Enum.NormalId.Right,
	})
	local light = Instance.new("PointLight")
	light.Color = PALETTE.lava
	light.Range = 32
	light.Brightness = 1.62
	light.Shadows = false
	light.Parent = pool
	-- Rocas alrededor, con un hueco hacia la plaza (norte) para verla al llegar.
	for i = 0, 17 do
		if i < 13 or i > 14 then
			local angle = math.rad(i * 20)
			local s = rng:NextNumber(4, 7)
			rock(
				parent,
				center + Vector3.new(math.cos(angle) * (radius + 2.5), s * 0.3, math.sin(angle) * (radius + 2.5)),
				Vector3.new(s * 1.2, s, s)
			)
		end
	end
	crystal(parent, center + Vector3.new(-14, 0, 15), PALETTE.purple, 1.8)
	crystal(parent, center + Vector3.new(14, 0, 15), PALETTE.blue, 1.6)
end

-- La Torre del Caos: espiral de bloques de basalto con vetas de neón, un cristal flotante que gira
-- en la cima, rocas en órbita y el nombre del juego. Se ve desde todo el hub.
local function chaosSpire(parent: Instance, base: Vector3)
	local spire = folder("ChaosSpire", parent)
	local y = 0
	local tiers = 11
	for i = 1, tiers do
		local t = (i - 1) / (tiers - 1)
		local width = 26 - t * 18
		local height = 9
		part(spire, {
			Name = `Tier{i}`,
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark:Lerp(PALETTE.rock, t),
			Size = Vector3.new(width, height, width),
			CFrame = CFrame.new(base + Vector3.new(0, y + height / 2, 0)) * CFrame.Angles(0, math.rad(i * 17), 0),
		})
		prop(spire, {
			Name = `Band{i}`,
			Material = Enum.Material.Neon,
			Color = if i % 2 == 0 then PALETTE.orange else PALETTE.purple,
			Size = Vector3.new(width + 0.6, 0.6, width + 0.6),
			CFrame = CFrame.new(base + Vector3.new(0, y + height - 0.3, 0)) * CFrame.Angles(0, math.rad(i * 17), 0),
			CastShadow = false,
		})
		y += height
	end
	-- Púas rotas que salen de la torre.
	for i = 1, 8 do
		local angle = math.rad(i * 45 + rng:NextNumber(-10, 10))
		local h = rng:NextNumber(10, 80)
		local reach = 13 - (h / (tiers * 9)) * 9
		prop(spire, {
			Name = "Spike",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rock,
			Size = Vector3.new(2, 9, 2),
			CFrame = CFrame.new(base + Vector3.new(math.cos(angle) * reach, h, math.sin(angle) * reach))
				* CFrame.Angles(0, -angle, 0)
				* CFrame.Angles(0, 0, math.rad(-55)),
		})
	end
	-- Cristal en la cima.
	local crystalTop = prop(spire, {
		Name = "ChaosCrystal",
		Material = Enum.Material.Neon,
		Color = PALETTE.purple,
		Size = Vector3.new(7, 7, 7),
		CFrame = CFrame.new(base + Vector3.new(0, y + 12, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		CastShadow = false,
	})
	crystalTop:SetAttribute("SpinSpeed", 40)
	CollectionService:AddTag(crystalTop, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = PALETTE.purple
	light.Range = 50
	light.Brightness = 1.95
	light.Parent = crystalTop
	emitter(crystalTop, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.new(1, 1, 1), PALETTE.purple),
		LightEmission = 1,
		Size = NumberSequence.new(1.2, 0),
		Rate = 14,
		Lifetime = NumberRange.new(1.5, 2.5),
		Speed = NumberRange.new(4, 10),
		SpreadAngle = Vector2.new(180, 180),
	})
	-- Rocas que orbitan (flotan) alrededor de la cima.
	for i = 1, 5 do
		local angle = math.rad(i * 72)
		local orbit = Instance.new("Model")
		orbit.Name = "OrbitRock"
		rock(
			orbit,
			base + Vector3.new(math.cos(angle) * 16, y + rng:NextNumber(-4, 10), math.sin(angle) * 16),
			Vector3.one * rng:NextNumber(2.5, 4.5)
		)
		orbit.Parent = spire
		CollectionService:AddTag(orbit, "ChaosBob")
	end
	-- Nombre del juego.
	local anchor = prop(
		spire,
		{ Name = "TitleAnchor", Transparency = 1, Size = Vector3.one, Position = base + Vector3.new(0, y + 26, 0) }
	)
	local board = Instance.new("BillboardGui")
	board.Name = "GameTitle"
	board.Size = UDim2.fromOffset(520, 120)
	board.LightInfluence = 0
	board.MaxDistance = 900
	board.Parent = anchor
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 1)
	title.BackgroundTransparency = 1
	title.Text = "TORRES DEL CAOS"
	title.TextScaled = true
	title.FontFace = Font.new("rbxasset://fonts/families/FredokaOne.json")
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Parent = board
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava)
	gradient.Rotation = 90
	gradient.Parent = title
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(30, 10, 40)
	stroke.Thickness = 4
	stroke.Parent = title
	-- Grietas de lava al pie de la torre (con explosiones ambientales).
	for i = 1, 6 do
		local angle = math.rad(i * 60 + 20)
		local vent = disc(
			spire,
			base + Vector3.new(math.cos(angle) * 22, 0.12, math.sin(angle) * 22),
			rng:NextNumber(2, 3.2),
			0.25,
			{
				Name = "LavaVent",
				Material = Enum.Material.Neon,
				Color = PALETTE.lava,
			}
		)
		CollectionService:AddTag(vent, "ChaosAmbientFx")
		emitter(vent, {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(90, 70, 70), Color3.fromRGB(40, 30, 35)),
			Size = NumberSequence.new(2, 6),
			Transparency = NumberSequence.new(0.5, 1),
			Rate = 3,
			Lifetime = NumberRange.new(3, 5),
			Speed = NumberRange.new(3, 6),
			EmissionDirection = Enum.NormalId.Right, -- el disco está tumbado: su eje X apunta arriba
			SpreadAngle = Vector2.new(15, 15),
		})
	end
end

-- Entrada del minijuego: pilares con braseros en círculo alrededor de la plataforma.
-- Portal de piedra al fondo de la entrada, mirando a la plaza, con un velo de energía dentro. No choca.
local function towerPortal(parent: Instance, ground: Vector3)
	local face = CFrame.lookAt(ground, ground + Vector3.xAxis)
	local frame = storeProp(parent, "Portal", 15, face)
	if frame == nil then
		return
	end
	local veil = prop(parent, {
		Name = "PortalVeil",
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(120, 50, 200),
		Transparency = 0.55,
		Size = Vector3.new(8, 11, 0.4),
		CFrame = face * CFrame.new(0, 5.9, 0),
		CastShadow = false,
	})
	emitter(veil, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.purple, PALETTE.blue),
		LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(1, 2),
		Rate = 22,
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(30, 30),
		EmissionDirection = Enum.NormalId.Front,
	})
	local light = Instance.new("PointLight")
	light.Color = PALETTE.purple
	light.Range = 22
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = veil
end

local function lobbyGate(parent: Instance, center: Vector3)
	ring(parent, center + Vector3.new(0, 0.12, 0), 10, 1, PALETTE.purple, PALETTE.rockDark)
	for i = 0, 5 do
		local angle = math.rad(i * 60 + 30)
		local base = center + Vector3.new(math.cos(angle) * 12, 0, math.sin(angle) * 12)
		part(parent, {
			Name = "GatePillar",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(2.2, 9, 2.2),
			Position = base + Vector3.new(0, 4.5, 0),
		})
		firePost(parent, base + Vector3.new(0, 9, 0), 0.4, 3.2)
	end
	towerPortal(parent, center + Vector3.new(-13.5, 0, 0))
end

-- ===== Vida en la plaza =====
-- Un emblema que flota sobre el spawn, jardineras y bancos entre los caminos, estandartes en las cuatro
-- avenidas, monumentos unidos por guirnaldas y farolillos que flotan sobre el foso.
-- Nada se pone en el spawn (radio 9.5), en las rayas de los ejes ni en los puentes: se camina igual.

-- Emblema del Caos: un cristal que gira y sube y baja sobre el spawn, con dos anillos y luz.
local function chaosEmblem(parent: Instance)
	local center = Vector3.new(0, 23, 0)
	local core = prop(parent, {
		Name = "EmblemCore",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Size = Vector3.new(5, 5, 5),
		CFrame = CFrame.new(center) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		CastShadow = false,
	})
	core:SetAttribute("SpinSpeed", 50)
	CollectionService:AddTag(core, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = PALETTE.orange
	light.Range = 28
	light.Brightness = 1.04
	light.Shadows = false
	light.Parent = core
	emitter(core, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(0.5, 0),
		Rate = 12,
		Lifetime = NumberRange.new(1.5, 2.5),
		Speed = NumberRange.new(2, 4),
		SpreadAngle = Vector2.new(180, 180),
	})
	-- Cuatro esquirlas que flotan alrededor del cristal.
	for i = 0, 3 do
		local angle = i / 4 * math.pi * 2
		local shard = Instance.new("Model")
		shard.Name = "EmblemShard"
		local piece = prop(shard, {
			Name = "Shard",
			Material = Enum.Material.Neon,
			Color = if i % 2 == 0 then PALETTE.purple else PALETTE.yellow,
			Size = Vector3.new(1.3, 2.6, 1.3),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 6.5, 0, math.sin(angle) * 6.5))
				* CFrame.Angles(0, angle, math.rad(25)),
			CastShadow = false,
		})
		shard.PrimaryPart = piece
		shard.Parent = parent
		CollectionService:AddTag(shard, "ChaosBob")
	end
	-- Haz de luz que baja hasta el spawn.
	prop(parent, {
		Name = "EmblemBeam",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Transparency = 0.9,
		Size = Vector3.new(20, 0.7, 0.7),
		CFrame = CFrame.new(0, 11, 0) * CFrame.Angles(0, 0, math.rad(90)),
		CastShadow = false,
	})
end

-- Jardinera de basalto con cristales y ascuas.
local function planter(parent: Instance, base: Vector3, color: Color3)
	part(parent, {
		Name = "Planter",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.4, 5, 5),
		CFrame = CFrame.new(base + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, 0, math.rad(90)),
	})
	prop(parent, {
		Name = "PlanterGlow",
		Material = Enum.Material.Neon,
		Color = color,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 4.4, 4.4),
		CFrame = CFrame.new(base + Vector3.new(0, 2.05, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		CastShadow = false,
	})
	crystal(parent, base + Vector3.new(0, 2, 0), color, 0.5)
	for i = 0, 2 do
		local angle = i / 3 * math.pi * 2 + 0.4
		crystal(parent, base + Vector3.new(math.cos(angle) * 1.3, 2, math.sin(angle) * 1.3), PALETTE.orange, 0.28)
	end
end

-- Banco de piedra mirando al centro.
local function bench(parent: Instance, base: Vector3)
	local face = CFrame.lookAt(base, Vector3.new(0, base.Y, 0))
	part(parent, {
		Name = "BenchSeat",
		Material = Enum.Material.Slate,
		Color = PALETTE.rockLight,
		Size = Vector3.new(5, 0.6, 1.8),
		CFrame = face * CFrame.new(0, 1.5, 0),
	})
	part(parent, {
		Name = "BenchBack",
		Material = Enum.Material.Slate,
		Color = PALETTE.rock,
		Size = Vector3.new(5, 1.6, 0.5),
		CFrame = face * CFrame.new(0, 2.5, 0.75),
	})
	for _, x in { -2, 2 } do
		part(parent, {
			Name = "BenchLeg",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(0.8, 1.2, 1.6),
			CFrame = face * CFrame.new(x, 0.6, 0),
		})
	end
end

-- Estandarte: mástil con la tela del color de la salida y un remate de fuego.
local function banner(parent: Instance, base: Vector3, color: Color3)
	part(parent, {
		Name = "BannerPole",
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(60, 50, 56),
		Size = Vector3.new(0.5, 11, 0.5),
		Position = base + Vector3.new(0, 5.5, 0),
	})
	local cloth = prop(parent, {
		Name = "BannerCloth",
		Material = Enum.Material.Fabric,
		Color = color,
		Size = Vector3.new(0.15, 5.5, 2.6),
		CFrame = CFrame.lookAt(base, Vector3.new(0, base.Y, 0))
			* CFrame.new(0, 7.4, -0.4)
			* CFrame.Angles(0, math.rad(90), 0),
	})
	prop(parent, {
		Name = "BannerTrim",
		Material = Enum.Material.Neon,
		Color = PALETTE.yellow,
		Size = Vector3.new(0.2, 0.25, 2.7),
		CFrame = cloth.CFrame * CFrame.new(0, -2.75, 0),
		CastShadow = false,
	})
	local top = prop(parent, {
		Name = "BannerFinial",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 0.9,
		Position = base + Vector3.new(0, 11.3, 0),
	})
	fire(top, 1.2)
end

-- Guirnalda de farolillos colgando entre dos puntos (con caída en el centro).
local LANTERN_COLORS = { PALETTE.orange, PALETTE.yellow, PALETTE.purple, PALETTE.lava }
local function garland(parent: Instance, a: Vector3, b: Vector3, sag: number)
	local count = 12
	local previous = a
	for i = 1, count do
		local t = i / count
		local point = a:Lerp(b, t) - Vector3.new(0, math.sin(t * math.pi) * sag, 0)
		local length = (point - previous).Magnitude
		prop(parent, {
			Name = "GarlandRope",
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(40, 32, 36),
			Size = Vector3.new(0.12, 0.12, length),
			CFrame = CFrame.lookAt((point + previous) / 2, point),
			CastShadow = false,
		})
		if i < count then
			local bulb = ovoid(parent, {
				Name = "Lantern",
				Material = Enum.Material.Neon,
				Color = LANTERN_COLORS[(i % #LANTERN_COLORS) + 1],
				Size = Vector3.new(0.8, 1, 0.8),
				Position = point - Vector3.new(0, 0.55, 0),
			})
			if i % 4 == 0 then
				local light = Instance.new("PointLight")
				light.Color = bulb.Color
				light.Range = 10
				light.Brightness = 0.52
				light.Shadows = false
				light.Parent = bulb
			end
		end
		previous = point
	end
end

-- Farolillo que flota (sube y baja) sobre el foso de lava.
local function floatingLantern(parent: Instance, position: Vector3, color: Color3)
	local model = Instance.new("Model")
	model.Name = "FloatingLantern"
	local body = ovoid(model, {
		Name = "Body",
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(1.7, 1.9, 1.7),
		Position = position,
	})
	drum(model, "Cap", position + Vector3.new(0, 0.92, 0), 0.9, 0.2, Enum.Material.Metal, IRON)
	drum(model, "Cap", position - Vector3.new(0, 0.92, 0), 0.8, 0.2, Enum.Material.Metal, IRON)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 9
	light.Brightness = 0.59
	light.Shadows = false
	light.Parent = body
	model.PrimaryPart = body
	model.Parent = parent
	CollectionService:AddTag(model, "ChaosBob")
end

-- Puesto de mercado: mostrador, toldo de rayas, cartel y mercancía.
type StallGoods = "potions" | "crystals" | "eggs" | "forge"
-- Cada puesto: nombre del tendero, icono del cartel, colores de la ropa y del sombrero.
-- stylua: ignore
local KEEPERS: { [string]: { name: string, icon: string, robe: Color3, hat: Color3 } } = {
	potions = { name = "Zara la Alquimista", icon = "🧪", robe = Color3.fromRGB(110, 50, 170), hat = PALETTE.purple },
	crystals = { name = "Cuarzo el Joyero", icon = "💎", robe = Color3.fromRGB(30, 90, 150), hat = PALETTE.blue },
	forge = { name = "Brasa la Herrera", icon = "⚒️", robe = Color3.fromRGB(120, 60, 30), hat = PALETTE.orange },
	eggs = { name = "Nido el Criador", icon = "🥚", robe = Color3.fromRGB(150, 120, 40), hat = PALETTE.yellow },
}
local CORK = Color3.fromRGB(150, 104, 66)
local KEEPER_IDLE = "rbxassetid://507766388"

-- Texto pintado en una o dos caras de un tablón. Al ser parte del mapa se ve más pequeño de lejos y lo
-- tapan las cosas de delante, así que los letreros no se amontonan en la pantalla.
local function boardText(board: BasePart, faces: { Enum.NormalId }, text: string)
	for _, normal in faces do
		local gui = Instance.new("SurfaceGui")
		gui.Name = "BoardText"
		gui.Face = normal
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.Text = text
		label.TextColor3 = Color3.fromRGB(255, 236, 200)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 3
		stroke.Color = Color3.fromRGB(30, 18, 12)
		stroke.Parent = label
		local pad = Instance.new("UIPadding")
		pad.PaddingTop = UDim.new(0.12, 0)
		pad.PaddingBottom = UDim.new(0.12, 0)
		pad.PaddingLeft = UDim.new(0.04, 0)
		pad.PaddingRight = UDim.new(0.04, 0)
		pad.Parent = label
		label.Parent = gui
		gui.Parent = board
	end
end

-- Tablón de madera con marco del color del sitio.
local function signBoard(parent: Instance, name: string, center: CFrame, size: Vector2, color: Color3): Part
	local board = prop(parent, {
		Name = name,
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(70, 46, 32),
		Size = Vector3.new(size.X, size.Y, 0.4),
		CFrame = center,
	})
	local dim = color:Lerp(Color3.new(0, 0, 0), 0.35)
	for _, side in { -1, 1 } do
		prop(parent, {
			Name = "SignFrame",
			Material = Enum.Material.Wood,
			Color = dim,
			Size = Vector3.new(size.X + 0.6, 0.3, 0.6),
			CFrame = center * CFrame.new(0, side * size.Y / 2, 0),
			CastShadow = false,
		})
		prop(parent, {
			Name = "SignFrame",
			Material = Enum.Material.Wood,
			Color = dim,
			Size = Vector3.new(0.3, size.Y + 0.3, 0.6),
			CFrame = center * CFrame.new(side * size.X / 2, 0, 0),
			CastShadow = false,
		})
	end
	return board
end

local function keeper(parent: Instance, face: CFrame, goods: StallGoods)
	local info = KEEPERS[goods]
	if info == nil then
		return
	end
	local description = Instance.new("HumanoidDescription")
	description.HeadColor = Color3.fromRGB(240, 196, 150)
	description.TorsoColor = info.robe
	description.LeftArmColor = info.robe
	description.RightArmColor = info.robe
	description.LeftLegColor = info.robe:Lerp(Color3.new(0, 0, 0), 0.4)
	description.RightLegColor = info.robe:Lerp(Color3.new(0, 0, 0), 0.4)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or model == nil then
		warn(`[WorldDressing] no se pudo crear el tendero {info.name}: {model}`)
		return
	end
	model.Name = "StallKeeper"
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = d.Name == "HumanoidRootPart"
			d.CanCollide = false
			d.CanQuery = false
		end
	end
	-- Detrás del mostrador, mirando a la plaza.
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	local height = humanoid.HipHeight + root.Size.Y / 2
	model:PivotTo(face * CFrame.new(0, height, 1.7))
	model.Parent = parent
	local head = model:FindFirstChild("Head") :: BasePart?
	if head then
		-- Sombrero del color del puesto: ala y copa (soldados a la cabeza).
		local top = head.CFrame * CFrame.new(0, head.Size.Y / 2, 0)
		local brim = prop(model, {
			Name = "HatBrim",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Fabric,
			Color = info.hat:Lerp(Color3.new(0, 0, 0), 0.3),
			Size = Vector3.new(0.15, 2.1, 2.1),
			CFrame = top * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Anchored = false,
		})
		local crown = prop(model, {
			Name = "HatCrown",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Fabric,
			Color = info.hat,
			Size = Vector3.new(1, 1.2, 1.2),
			CFrame = top * CFrame.new(0, 0.55, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Anchored = false,
		})
		for _, piece in { brim, crown } do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = head
			weld.Part1 = piece
			weld.Parent = piece
		end
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local animation = Instance.new("Animation")
	animation.AnimationId = KEEPER_IDLE
	local loaded, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if loaded and track then
		track.Looped = true
		track:Play()
	end
end

-- Objeto estrella de cada puesto, del pack de la tienda (las pociones siguen siendo un frasco propio).
local SHOWCASE_PROPS: { [string]: { name: string, height: number } } = {
	crystals = { name = "Gems", height = 1.7 },
	eggs = { name = "Egg", height = 2.4 },
	forge = { name = "Coins", height = 1.5 },
}

-- Escaparate: pedestal con el objeto estrella del puesto girando y brillando encima.
local function showcase(parent: Instance, face: CFrame, color: Color3, goods: StallGoods)
	local base = face * CFrame.new(5.4, 0, -2.4)
	local body = part(parent, {
		Name = "ShowcasePedestal",
		Material = Enum.Material.Slate,
		Color = PALETTE.rockLight,
		Size = Vector3.new(1.8, 2.4, 1.8),
		CFrame = base * CFrame.new(0, 1.2, 0),
	})
	if storeProp(parent, "Pedestal", 2.4, base) then
		body.Transparency = 1 -- sigue chocando
		body.CastShadow = false
	end
	prop(parent, {
		Name = "ShowcaseRim",
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(2, 0.2, 2),
		CFrame = base * CFrame.new(0, 2.45, 0),
		CastShadow = false,
	})
	local center = base * CFrame.new(0, 4.4, 0)
	local star = SHOWCASE_PROPS[goods]
	local item: BasePart? = nil
	if star then
		item = storeProp(parent, star.name, star.height, base * CFrame.new(0, 3.2, 0))
	end
	if item then
		item.CastShadow = false
	elseif goods == "potions" then
		item = prop(parent, {
			Name = "ShowcasePotion",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Neon,
			Color = color,
			Size = Vector3.one * 1.8,
			CFrame = center,
			CastShadow = false,
		})
		-- La bola gira sobre sí misma, así que el cuello y el corcho pueden quedarse quietos.
		local top = center.Position
		drum(parent, "PotionNeck", top + Vector3.new(0, 1.1, 0), 0.65, 0.8, Enum.Material.Glass, color)
		drum(parent, "PotionCork", top + Vector3.new(0, 1.62, 0), 0.72, 0.35, Enum.Material.Wood, CORK)
	elseif goods == "crystals" then
		item = prop(parent, {
			Name = "ShowcaseCrystal",
			Material = Enum.Material.Glass,
			Color = color,
			Transparency = 0.15,
			Reflectance = 0.2,
			Size = Vector3.one * 1.5,
			CFrame = center * CFrame.Angles(math.rad(45), 0, math.rad(35)),
			CastShadow = false,
		})
	elseif goods == "eggs" then
		item = prop(parent, {
			Name = "ShowcaseEgg",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.SmoothPlastic,
			Color = color,
			Size = Vector3.new(1.6, 2, 1.6),
			CFrame = center,
			CastShadow = false,
		})
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = item
	else
		item = prop(parent, {
			Name = "ShowcaseIngot",
			Material = Enum.Material.Metal,
			Color = PALETTE.yellow,
			Reflectance = 0.3,
			Size = Vector3.new(2, 0.7, 1),
			CFrame = center,
			CastShadow = false,
		})
	end
	local shown = item :: BasePart
	shown:SetAttribute("SpinSpeed", 60)
	CollectionService:AddTag(shown, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 10
	light.Brightness = 1.3
	light.Shadows = false
	light.Parent = shown
	emitter(shown, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(color, Color3.new(1, 1, 1)),
		LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new(0.2, 1),
		Lifetime = NumberRange.new(0.8, 1.4),
		Rate = 6,
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
	})
end

-- Alfombra de luz delante del mostrador: marca dónde ponerse para abrir la tienda.
local function stallRug(parent: Instance, face: CFrame, color: Color3)
	prop(parent, {
		Name = "StallRug",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = color,
		Transparency = 0.55,
		Size = Vector3.new(0.12, 5, 5),
		CFrame = face * CFrame.new(0, 0.06, -3.6) * CFrame.Angles(0, 0, math.rad(90)),
		CastShadow = false,
	})
end

local function stall(parent: Instance, base: Vector3, toward: Vector3, title: string, color: Color3, goods: StallGoods)
	local face = CFrame.lookAt(base, Vector3.new(toward.X, base.Y, toward.Z)) -- el frente mira a `toward`
	local counter = part(parent, {
		Name = "StallCounter",
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(110, 74, 50),
		Size = Vector3.new(8, 2.6, 2.4),
		CFrame = face * CFrame.new(0, 1.3, 0),
	})
	-- El cliente (MarketStalls) pone aquí el aviso que abre la tienda del puesto.
	counter:SetAttribute("Goods", goods)
	CollectionService:AddTag(counter, "MarketStall")
	part(parent, {
		Name = "StallTop",
		Material = Enum.Material.Slate,
		Color = PALETTE.rockLight,
		Size = Vector3.new(8.4, 0.3, 2.8),
		CFrame = face * CFrame.new(0, 2.75, 0),
	})
	for _, x in { -3.8, 3.8 } do
		for _, z in { -1, 3.4 } do
			part(parent, {
				Name = "StallPost",
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(90, 60, 40),
				Size = Vector3.new(0.5, 7.5, 0.5),
				CFrame = face * CFrame.new(x, 3.75, z),
			})
		end
	end
	-- Toldo inclinado con rayas del color del puesto.
	for i = 0, 7 do
		local x = -3.5 + i
		prop(parent, {
			Name = "Awning",
			Material = Enum.Material.Fabric,
			Color = if i % 2 == 0 then color else Color3.fromRGB(240, 230, 220),
			Size = Vector3.new(1, 0.2, 5.6),
			CFrame = face * CFrame.new(x, 7.8, 1.2) * CFrame.Angles(math.rad(-14), 0, 0),
		})
	end
	-- Cartel con el nombre, de pie sobre el borde del toldo.
	local info = KEEPERS[goods]
	local sign = signBoard(parent, "StallSign", face * CFrame.new(0, 8.6, -1.7), Vector2.new(7.6, 2), color)
	boardText(sign, { Enum.NormalId.Front, Enum.NormalId.Back }, `{info.icon} {title}`)
	counter:SetAttribute("Keeper", info.name) -- el aviso de la tienda dice quién atiende

	-- Mercancía sobre el mostrador.
	local shelf = face * CFrame.new(0, 2.9, 0)
	for i = -1, 1 do
		local spot = (shelf * CFrame.new(i * 2.6, 0, 0)).Position
		if goods == "potions" then
			for j = -1, 1 do
				local bottle = prop(parent, {
					Name = "Potion",
					Material = Enum.Material.Neon,
					Color = LANTERN_COLORS[((i + j + 3) % #LANTERN_COLORS) + 1],
					Shape = Enum.PartType.Ball,
					Size = Vector3.one * 0.8,
					Position = spot + (face.RightVector * j * 0.75) + Vector3.new(0, 0.4, 0),
					CastShadow = false,
				})
				local mouth = bottle.Position
				drum(parent, "PotionNeck", mouth + Vector3.new(0, 0.48, 0), 0.3, 0.4, Enum.Material.Glass, bottle.Color)
				drum(parent, "PotionCork", mouth + Vector3.new(0, 0.74, 0), 0.34, 0.2, Enum.Material.Wood, CORK)
			end
		elseif goods == "crystals" then
			crystal(parent, spot, if i == 0 then PALETTE.blue else PALETTE.purple, 0.45)
		elseif goods == "eggs" then
			ovoid(parent, {
				Name = "DisplayEgg",
				Material = Enum.Material.SmoothPlastic,
				Color = LANTERN_COLORS[i + 2],
				Size = Vector3.new(1.2, 1.6, 1.2),
				Position = spot + Vector3.new(0, 0.8, 0),
			})
		else
			prop(parent, {
				Name = "Ingot",
				Material = Enum.Material.Metal,
				Color = if i == 0 then PALETTE.yellow else Color3.fromRGB(150, 150, 160),
				Size = Vector3.new(1.4, 0.5, 0.7),
				Position = spot + Vector3.new(0, 0.25, 0),
			})
		end
	end
	if goods == "forge" then
		-- Yunque y fragua humeante al lado.
		local side = face * CFrame.new(5.6, 0, 0)
		part(parent, {
			Name = "Anvil",
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(70, 70, 78),
			Size = Vector3.new(2, 1.4, 1),
			CFrame = side * CFrame.new(0, 1.6, 0),
		})
		part(parent, {
			Name = "AnvilBase",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(1.2, 1, 1.2),
			CFrame = side * CFrame.new(0, 0.5, 0),
		})
	end
	-- Farol que ilumina el puesto.
	lantern(parent, (face * CFrame.new(0, 6.1, -0.6)).Position, 0.7, PALETTE.yellow, 14)
	-- Cajas y barriles a los lados.
	for _, x in { -5.2, 5.2 } do
		if not (goods == "forge" and x > 0) then
			part(parent, {
				Name = "Crate",
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(130, 92, 60),
				Size = Vector3.new(1.6, 1.6, 1.6),
				CFrame = face * CFrame.new(x, 0.8, 1) * CFrame.Angles(0, math.rad(rng:NextNumber(-20, 20)), 0),
			})
		end
	end
	prop(parent, {
		Name = "Barrel",
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(100, 66, 44),
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.8, 1.4, 1.4),
		CFrame = face * CFrame.new(-5.2, 2.5, 1) * CFrame.Angles(0, 0, math.rad(90)),
	})
	-- Tendero, escaparate y alfombra.
	showcase(parent, face, color, goods)
	stallRug(parent, face, color)
	task.spawn(keeper, parent, face, goods)
end

-- Avenida: calzada de piedra con bordes de neón, canales de lava a los lados y braseros.
local function avenue(parent: Instance, axis: Axis)
	local from, to = MOAT_RADIUS + 3, axis.finish
	local length = to - from
	local middle = axis.dir * ((from + to) / 2)
	local frame = CFrame.lookAt(middle, middle + axis.dir)
	part(parent, {
		Name = "Avenue",
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(78, 66, 82),
		Size = Vector3.new(14, 0.6, length),
		CFrame = frame + Vector3.new(0, 0.3, 0),
	})
	prop(parent, {
		Name = "AvenueLine",
		Material = Enum.Material.Neon,
		Color = axis.color,
		Size = Vector3.new(1, 0.1, length),
		CFrame = frame + Vector3.new(0, 0.62, 0),
		CastShadow = false,
	})
	for _, side in { -1, 1 } do
		prop(parent, {
			Name = "AvenueCurb",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(1, 1, length),
			CFrame = frame * CFrame.new(side * 7.4, 0.5, 0),
		})
		local channel = prop(parent, {
			Name = "LavaChannel",
			Material = Enum.Material.Neon,
			Color = PALETTE.lava,
			Size = Vector3.new(3, 0.3, length),
			CFrame = frame * CFrame.new(side * 9.6, 0.12, 0),
			CastShadow = false,
		})
		prop(parent, {
			Name = "LavaChannelCrust",
			Material = Enum.Material.CrackedLava,
			Color = Color3.fromRGB(255, 130, 60),
			Transparency = 0.45,
			Size = Vector3.new(2.8, 0.3, length),
			CFrame = frame * CFrame.new(side * 9.6, 0.16, 0),
			CastShadow = false,
		})
		embers(channel, 6, Enum.NormalId.Top)
		CollectionService:AddTag(channel, "ChaosAmbientFx")
		for _, along in { -0.32, 0.2 } do
			firePost(parent, (frame * CFrame.new(side * 12.5, 0, along * length)).Position, 5, 2.2)
		end
	end
end

-- Senda en diagonal: losas sueltas y farolas a los lados.
local function trail(parent: Instance, degrees: number, finish: number, color: Color3)
	local angle = math.rad(degrees)
	local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local from = PLAZA_RADIUS - 1
	local step = 4.2
	local count = math.floor((finish - from) / step)
	for i = 0, count do
		local center = direction * (from + (i + 0.5) * step)
		part(parent, {
			Name = "TrailSlab",
			Material = Enum.Material.Slate,
			Color = if i % 2 == 0 then Color3.fromRGB(96, 82, 98) else Color3.fromRGB(80, 68, 84),
			Size = Vector3.new(8.5 + (i % 3) * 0.7, 0.6, step - 0.3),
			CFrame = CFrame.lookAt(center, center + direction)
				* CFrame.new(0, 0.3, 0)
				* CFrame.Angles(0, math.rad(rng:NextNumber(-4, 4)), 0),
		})
	end
	-- Farolas alternadas a cada lado, con el farol colgando hacia el camino.
	for i = 0, 5 do
		local side = if i % 2 == 0 then -1 else 1
		local along = from + 11 + i * ((finish - from - 14) / 5)
		local base = CFrame.lookAt(direction * along, direction * (along + 1)) * CFrame.new(side * 7, 0, 0)
		streetLamp(parent, base * CFrame.Angles(0, math.rad(side * 90), 0), color, 14)
	end
end

-- Suelo de un sitio: base de basalto, aro de neón y adoquines. Se pisa (tiene colisión).
local function districtFloor(parent: Instance, center: Vector3, radius: number, color: Color3)
	disc(parent, center + Vector3.new(0, 0.1, 0), radius + 1.2, 0.5, {
		Name = "DistrictRim",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		CanCollide = true,
	})
	disc(parent, center + Vector3.new(0, 0.2, 0), radius, 0.5, {
		Name = "DistrictRing",
		Material = Enum.Material.Neon,
		Color = color,
	})
	disc(parent, center + Vector3.new(0, 0.28, 0), radius - 0.7, 0.5, {
		Name = "DistrictTiles",
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(104, 90, 106),
		CanCollide = true,
	})
end

-- Arco de entrada de un sitio, con su nombre en un tablón encima (se lee desde la plaza).
local function districtArch(parent: Instance, base: Vector3, width: number, title: string, color: Color3)
	local face = CFrame.lookAt(base, Vector3.new(0, base.Y, 0))
	for _, side in { -1, 1 } do
		part(parent, {
			Name = "ArchFoot",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(3.6, 2, 3.6),
			CFrame = face * CFrame.new(side * width / 2, 1, 0),
		})
		part(parent, {
			Name = "ArchPillar",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rock,
			Size = Vector3.new(2.4, 13, 2.4),
			CFrame = face * CFrame.new(side * width / 2, 6.5, 0),
		})
		prop(parent, {
			Name = "ArchBand",
			Material = Enum.Material.Neon,
			Color = color,
			Size = Vector3.new(2.7, 0.5, 2.7),
			CFrame = face * CFrame.new(side * width / 2, 10.5, 0),
			CastShadow = false,
		})
		-- Cuerno curvado sobre cada pilar.
		prop(parent, {
			Name = "ArchHorn",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(1.4, 6, 1.4),
			CFrame = face * CFrame.new(side * (width / 2 + 1), 16, 0) * CFrame.Angles(0, 0, math.rad(side * -18)),
		})
	end
	prop(parent, {
		Name = "ArchBeam",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Size = Vector3.new(width + 5, 2, 3),
		CFrame = face * CFrame.new(0, 13.6, 0),
	})
	prop(parent, {
		Name = "ArchGlow",
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(width + 2, 0.4, 3.2),
		CFrame = face * CFrame.new(0, 13.2, 0),
		CastShadow = false,
	})
	local sign = signBoard(parent, "ArchSign", face * CFrame.new(0, 16.4, 0), Vector2.new(width - 1, 3.2), color)
	boardText(sign, { Enum.NormalId.Front, Enum.NormalId.Back }, title)
end

-- Colores del sombrero: las que brillan (termas) y las normales.
local GLOW_CAPS = { Color3.fromRGB(40, 96, 160), Color3.fromRGB(110, 60, 170), Color3.fromRGB(30, 130, 130) }
local PLAIN_CAPS = { Color3.fromRGB(150, 40, 38), Color3.fromRGB(170, 92, 36), Color3.fromRGB(120, 74, 52) }

-- Una seta: tallo que se ensancha abajo, faldilla, láminas y sombrero de dos capas con manchas pegadas.
local function toadstool(parent: Instance, base: Vector3, scale: number, glowing: boolean, dots: number)
	local own = Random.new(math.floor(math.abs(base.X * 13 + base.Z * 7))) -- no gasta el azar de la lobby
	local lean = CFrame.new(base)
		* CFrame.Angles(0, own:NextNumber(0, 6.28), 0)
		* CFrame.Angles(math.rad(own:NextNumber(3, 9)), 0, 0)
	local smooth = Enum.Material.SmoothPlastic
	local cream = Color3.fromRGB(190, 170, 140)
	local caps = if glowing then GLOW_CAPS else PLAIN_CAPS
	local cap = caps[math.floor(math.abs(base.X + base.Z)) % #caps + 1]
	local shine = cap:Lerp(Color3.new(1, 1, 1), 0.5)
	local function piece(name: string, size: Vector3, y: number, color: Color3): Part
		return ovoid(parent, {
			Name = name,
			Material = smooth,
			Color = color,
			Size = size * scale,
			CFrame = lean * CFrame.new(0, y * scale, 0),
		})
	end
	piece("MushroomFoot", Vector3.new(1.05, 1.2, 1.05), 0.4, cream:Lerp(Color3.new(0, 0, 0), 0.12))
	piece("MushroomStem", Vector3.new(0.72, 2.5, 0.72), 1.15, cream)
	piece("MushroomSkirt", Vector3.new(1.15, 0.24, 1.15), 1.5, cream:Lerp(Color3.new(0, 0, 0), 0.06))
	local gills = piece(
		"MushroomGills",
		Vector3.new(2.5, 0.7, 2.5),
		2.02,
		if glowing then shine else Color3.fromRGB(176, 142, 112)
	)
	piece("MushroomEdge", Vector3.new(3.1, 0.9, 3.1), 2.25, cap:Lerp(Color3.new(0, 0, 0), 0.18))
	local dome = Vector3.new(2.7, 2, 2.7)
	piece("MushroomCap", dome, 2.45, cap)
	-- Manchas: óvalos aplastados sobre la superficie del sombrero, cada uno de un tamaño.
	for i = 1, dots do
		local around = i * 2.4 + own:NextNumber(-0.25, 0.25)
		local up = math.rad(if i == 1 then 82 else 22 + (i % 3) * 18)
		local dir = Vector3.new(math.cos(around) * math.cos(up), math.sin(up), math.sin(around) * math.cos(up))
		local surface = dir * dome / 2
		local normal = (dir / dome).Unit
		local size = own:NextNumber(0.38, 0.72)
		ovoid(parent, {
			Name = "MushroomDot",
			Material = smooth,
			Color = if glowing then shine else Color3.fromRGB(220, 206, 184),
			Size = Vector3.new(size, size, 0.16) * scale,
			CFrame = lean
				* CFrame.new(Vector3.new(0, 2.45, 0) * scale)
				* CFrame.lookAt(surface * scale, (surface + normal) * scale),
		})
	end
	return gills
end

-- Grupo de setas: una grande y una o dos pequeñas al lado. Las que brillan dan luz.
local function mushroom(parent: Instance, base: Vector3, scale: number, glowing: boolean)
	local gills = toadstool(parent, base, scale, glowing, 7)
	local turn = base.X + base.Z
	toadstool(parent, base + Vector3.new(math.cos(turn), 0, math.sin(turn)) * 1.9 * scale, scale * 0.5, glowing, 4)
	if scale > 1.1 then
		local side = Vector3.new(math.cos(turn + 2), 0, math.sin(turn + 2)) * 1.7 * scale
		toadstool(parent, base + side, scale * 0.34, glowing, 3)
	end
	if glowing then
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(90, 200, 255)
		light.Range = 10
		light.Brightness = 0.65
		light.Shadows = false
		light.Parent = gills
	end
end

-- Agujas de basalto.
local function spire(parent: Instance, base: Vector3, height: number)
	for i = 0, 2 do
		local h = height * (if i == 0 then 1 else rng:NextNumber(0.45, 0.7))
		local offset = Vector3.zero
		if i > 0 then
			offset = Vector3.new(rng:NextNumber(-2.5, 2.5), 0, rng:NextNumber(-2.5, 2.5))
		end
		part(parent, {
			Name = "Spire",
			Material = Enum.Material.Basalt,
			Color = if i == 0 then PALETTE.rockDark else PALETTE.rock,
			Size = Vector3.new(rng:NextNumber(2.5, 4), h, rng:NextNumber(2.5, 4)),
			CFrame = CFrame.new(base + offset + Vector3.new(0, h / 2 - 1, 0))
				* CFrame.Angles(math.rad(rng:NextNumber(-8, 8)), math.rad(rng:NextNumber(0, 90)), 0),
		})
	end
end

-- Árbol de brasas: tronco retorcido y copa de hojas de color (cinco bolas).
local TREE_COLORS = {
	{ Color3.fromRGB(214, 84, 40), Color3.fromRGB(240, 140, 50) },
	{ Color3.fromRGB(176, 48, 52), Color3.fromRGB(222, 90, 58) },
	{ Color3.fromRGB(120, 64, 170), Color3.fromRGB(170, 96, 210) },
}
local GREEN_TREE = { Color3.fromRGB(74, 140, 62), Color3.fromRGB(120, 184, 84) }
local function emberTree(parent: Instance, base: Vector3, scale: number, colors: { Color3 })
	local lean = CFrame.new(base) * CFrame.Angles(0, rng:NextNumber(0, 6.28), math.rad(rng:NextNumber(3, 9)))
	part(parent, {
		Name = "TreeTrunk",
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(64, 44, 40),
		Size = Vector3.new(1.5, 9, 1.5) * scale,
		CFrame = lean * CFrame.new(0, 4 * scale, 0),
	})
	for i = 0, 2 do
		prop(parent, {
			Name = "TreeRoot",
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(54, 38, 36),
			Size = Vector3.new(0.8, 3, 0.8) * scale,
			CFrame = lean
				* CFrame.Angles(0, math.rad(i * 120), 0)
				* CFrame.new(1 * scale, 0.6 * scale, 0)
				* CFrame.Angles(0, 0, math.rad(48)),
		})
	end
	local top = lean * CFrame.new(0, 9.5 * scale, 0)
	for i = 0, 4 do
		local angle = i * math.pi / 2 + 0.4
		local offset = if i == 4
			then Vector3.new(0, 2.6, 0)
			else Vector3.new(math.cos(angle) * 2.6, rng:NextNumber(-0.8, 0.8), math.sin(angle) * 2.6)
		prop(parent, {
			Name = "TreeLeaves",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.LeafyGrass,
			Color = colors[i % 2 + 1],
			Size = Vector3.one * (if i == 4 then 5.6 else rng:NextNumber(4.6, 5.8)) * scale,
			CFrame = top * CFrame.new(offset * scale),
		})
	end
end

-- Casa de piedra del pueblo: tejado a dos aguas, ventanas encendidas y chimenea con humo.
local ROOF_COLORS = { Color3.fromRGB(126, 48, 44), Color3.fromRGB(84, 56, 110), Color3.fromRGB(56, 74, 104) }
local function house(parent: Instance, base: Vector3, scale: number, roof: Color3)
	local face = CFrame.lookAt(base, Vector3.new(0, base.Y, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(-14, 14)), 0)
	local wide, tall, deep = 13 * scale, 8 * scale, 11 * scale
	part(parent, {
		Name = "HouseWalls",
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(116, 98, 104),
		Size = Vector3.new(wide, tall, deep),
		CFrame = face * CFrame.new(0, tall / 2, 0),
	})
	part(parent, {
		Name = "HouseBase",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Size = Vector3.new(wide + 1, 1.2, deep + 1),
		CFrame = face * CFrame.new(0, 0.6, 0),
	})
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			prop(parent, {
				Name = "HouseBeam",
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(70, 46, 36),
				Size = Vector3.new(0.9, tall, 0.9),
				CFrame = face * CFrame.new(x * wide / 2, tall / 2, z * deep / 2),
			})
		end
		-- Tejado: dos cuñas espalda con espalda (la cresta va a lo largo de la casa).
		local wedge = Instance.new("WedgePart")
		wedge.Name = "HouseRoof"
		wedge.Anchored = true
		wedge.CanTouch = false
		wedge.Material = Enum.Material.RoofShingles
		wedge.Color = roof
		wedge.Size = Vector3.new(wide + 2, 5.5 * scale, deep / 2 + 1.2)
		wedge.CFrame = face
			* CFrame.Angles(0, if x == 1 then 0 else math.pi, 0)
			* CFrame.new(0, tall + 2.75 * scale, -(deep / 4 + 0.6))
		wedge.Parent = parent
		local window = prop(parent, {
			Name = "HouseWindow",
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 190, 96),
			Size = Vector3.new(2.2, 2.4, 0.3) * scale,
			CFrame = face * CFrame.new(x * wide * 0.3, tall * 0.58, -deep / 2 - 0.05),
			CastShadow = false,
		})
		prop(parent, {
			Name = "WindowFrame",
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(70, 46, 36),
			Size = Vector3.new(0.3, 2.6, 0.5) * scale,
			CFrame = window.CFrame,
		})
	end
	prop(parent, {
		Name = "HouseDoor",
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(98, 62, 42),
		Size = Vector3.new(2.8, 5, 0.4) * scale,
		CFrame = face * CFrame.new(0, 1 + 2.5 * scale, -deep / 2 - 0.1),
	})
	local porch = face * CFrame.new(2.2 * scale, 1.2 + 5 * scale, -deep / 2 - 0.8)
	lantern(parent, porch.Position, 0.8, PALETTE.orange, 18)
	local chimney = part(parent, {
		Name = "Chimney",
		Material = Enum.Material.Cobblestone,
		Color = Color3.fromRGB(84, 70, 78),
		Size = Vector3.new(2, 6, 2) * scale,
		CFrame = face * CFrame.new(wide * 0.3, tall + 4 * scale, deep * 0.2),
	})
	emitter(chimney, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(150, 130, 134), Color3.fromRGB(80, 68, 78)),
		Size = NumberSequence.new(1.4, 5),
		Transparency = NumberSequence.new(0.55, 1),
		Rate = 2,
		Lifetime = NumberRange.new(4, 6),
		Speed = NumberRange.new(2, 4),
		Acceleration = Vector3.new(1, 0.5, 0.5),
		EmissionDirection = Enum.NormalId.Top,
	})
end

-- Isla de roca que flota en el cielo, con un cristal encima y un hilo de lava que cae.
local function floatingIsle(parent: Instance, center: Vector3, size: number, color: Color3)
	local isle = Instance.new("Model")
	isle.Name = "FloatingIsle"
	local top = prop(isle, {
		Name = "IsleTop",
		Material = Enum.Material.Slate,
		Color = PALETTE.rockLight,
		Size = Vector3.new(size, size * 0.25, size * 0.85),
		CFrame = CFrame.new(center) * CFrame.Angles(0, rng:NextNumber(0, 3), 0),
	})
	for i = 1, 3 do
		local s = size * (0.85 - i * 0.2)
		prop(isle, {
			Name = "IsleRock",
			Material = Enum.Material.Basalt,
			Color = if i % 2 == 0 then PALETTE.rock else PALETTE.rockDark,
			Size = Vector3.new(s, size * 0.3, s),
			CFrame = CFrame.new(center - Vector3.new(0, size * 0.24 * i, 0)) * CFrame.Angles(0, i * 0.8, 0),
		})
	end
	crystal(isle, center + Vector3.new(0, size * 0.1, 0), color, size * 0.13)
	emberTree(isle, center + Vector3.new(size * 0.25, size * 0.1, size * 0.15), size * 0.05, TREE_COLORS[1])
	local fall = prop(isle, {
		Name = "IsleLava",
		Material = Enum.Material.Neon,
		Color = PALETTE.lava,
		Size = Vector3.new(size * 0.14, size * 0.9, size * 0.08),
		CFrame = CFrame.new(center + Vector3.new(-size * 0.3, -size * 0.4, -size * 0.4)),
		CastShadow = false,
	})
	embers(fall, 6, Enum.NormalId.Bottom)
	isle.PrimaryPart = top
	isle.Parent = parent
	CollectionService:AddTag(isle, "ChaosBob")
end

-- ===== Los sitios de la lobby =====

-- Norte: salón de los campeones. Escalinata bajo el tablón del ranking y columnata en semicírculo.
local function championsHall(parent: Instance)
	local center = LobbyLayout.CHAMPIONS
	districtFloor(parent, center + Vector3.new(0, 0, 4), 25, PALETTE.yellow)
	for i, width in { 40, 34, 28 } do
		part(parent, {
			Name = "HallStep",
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(150, 132, 140):Lerp(PALETTE.rock, 0.2 * i),
			Size = Vector3.new(width, 0.7, 20 - i * 3),
			Position = Vector3.new(0, 0.5 + i * 0.7 - 0.35, center.Z - 6),
		})
	end
	prop(parent, {
		Name = "HallCarpet",
		Material = Enum.Material.Fabric,
		Color = Color3.fromRGB(150, 28, 40),
		Size = Vector3.new(7, 0.12, 24),
		Position = Vector3.new(0, 0.6, center.Z + 15),
		CastShadow = false,
	})
	for i = 0, 6 do
		local angle = math.rad(180 + i * 30)
		local base = center + Vector3.new(math.cos(angle) * 24, 0, math.sin(angle) * 20 - 2)
		part(parent, {
			Name = "HallColumn",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(168, 150, 156),
			Size = Vector3.new(20, 3, 3),
			CFrame = CFrame.new(base + Vector3.new(0, 10, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		})
		for _, y in { 0.8, 20 } do
			part(parent, {
				Name = "HallCapital",
				Material = Enum.Material.Basalt,
				Color = PALETTE.rockDark,
				Size = Vector3.new(4.4, 1.6, 4.4),
				Position = base + Vector3.new(0, y, 0),
			})
		end
		firePost(parent, base + Vector3.new(0, 20.8, 0), 0.4, 3)
	end
	-- Trofeo gigante a cada lado de la escalinata.
	for _, side in { -1, 1 } do
		local base = center + Vector3.new(side * 17, 0.5, 12)
		part(parent, {
			Name = "TrophyBase",
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(90, 76, 90),
			Size = Vector3.new(5, 3, 5),
			Position = base + Vector3.new(0, 1.5, 0),
		})
		if storeProp(parent, "Trophy", 7.5, CFrame.new(base + Vector3.new(0, 3, 0))) then
			continue
		end
		for _, piece in { { 1.2, 3, 4.4 }, { 3, 0.8, 3.2 }, { 4.4, 3.4, 7.4 } } do
			prop(parent, {
				Name = "TrophyGold",
				Shape = Enum.PartType.Cylinder,
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(255, 196, 60),
				Reflectance = 0.25,
				Size = Vector3.new(piece[2], piece[1], piece[1]),
				CFrame = CFrame.new(base + Vector3.new(0, piece[3], 0)) * CFrame.Angles(0, 0, math.rad(90)),
			})
		end
	end
end

-- Este: santuario de los huevos. Plataforma redonda y, detrás de cada huevo, un trocito de su mundo.
local function sanctuary(parent: Instance)
	local center = LobbyLayout.SANCTUARY
	districtFloor(parent, center, 38, PALETTE.green)
	disc(parent, center + Vector3.new(0, 0.32, 0), 12, 0.5, {
		Name = "SanctuaryEye",
		Material = Enum.Material.Neon,
		Color = PALETTE.green,
	})
	disc(parent, center + Vector3.new(0, 0.36, 0), 11.3, 0.5, {
		Name = "SanctuaryEyeInner",
		Material = Enum.Material.Marble,
		Color = Color3.fromRGB(92, 82, 104),
	})
	-- Nido gigante con un huevo dorado en el centro.
	for i = 0, 11 do
		local angle = math.rad(i * 30)
		prop(parent, {
			Name = "NestBranch",
			Material = Enum.Material.Wood,
			Color = if i % 2 == 0 then Color3.fromRGB(110, 74, 46) else Color3.fromRGB(84, 56, 38),
			Size = Vector3.new(1.1, 1.1, 5),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 4.6, 1.3 + i % 3 * 0.5, math.sin(angle) * 4.6))
				* CFrame.Angles(0, -angle, 0)
				* CFrame.Angles(math.rad(12), 0, math.rad(20)),
		})
	end
	local golden = prop(parent, {
		Name = "GoldenEgg",
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(255, 200, 80),
		Reflectance = 0.2,
		Size = Vector3.new(5, 6.6, 5),
		Position = center + Vector3.new(0, 5.2, 0),
	})
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = golden
	golden:SetAttribute("SpinSpeed", 25)
	-- El huevo gira y no choca; el cuerpo sólido (nido y huevo) es este cilindro invisible.
	local body = disc(parent, center + Vector3.new(0, 4.4, 0), 4.6, 8.2, { Name = "GoldenEggBody", Transparency = 1 })
	body.CanCollide = true
	body.CastShadow = false
	CollectionService:AddTag(golden, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = PALETTE.yellow
	light.Range = 30
	light.Brightness = 1.04
	light.Shadows = false
	light.Parent = golden

	-- Un trozo de mundo detrás de cada huevo.
	local patches: { [string]: { material: Enum.Material, color: Color3 } } = {
		basico = { material = Enum.Material.Sand, color = Color3.fromRGB(214, 178, 120) },
		hielo = { material = Enum.Material.Glacier, color = Color3.fromRGB(190, 226, 250) },
		bosque = { material = Enum.Material.LeafyGrass, color = Color3.fromRGB(86, 150, 70) },
		volcan = { material = Enum.Material.CrackedLava, color = Color3.fromRGB(255, 120, 50) },
		tormenta = { material = Enum.Material.Slate, color = Color3.fromRGB(70, 66, 130) },
	}
	for id, spot in LobbyLayout.EGGS do
		local patch = patches[id]
		if patch == nil then
			continue
		end
		local outward = (spot - center).Unit
		local sideways = Vector3.new(-outward.Z, 0, outward.X)
		disc(parent, spot + Vector3.new(0, 0.4, 0) + outward * 2, 9, 0.5, {
			Name = "EggPatch",
			Material = patch.material,
			Color = patch.color,
			CanCollide = true,
		})
		for _, side in { -1, 1 } do
			local base = spot + outward * 8.5 + sideways * side * 5 + Vector3.new(0, 0.6, 0)
			if id == "bosque" then
				emberTree(parent, base, 0.9, GREEN_TREE)
				mushroom(parent, base - outward * 3 + sideways * side * 2, 0.9, false)
			elseif id == "hielo" then
				crystal(parent, base, Color3.fromRGB(160, 226, 255), 1.7)
			elseif id == "volcan" then
				spire(parent, base, 9)
				crystal(parent, base - outward * 3 + sideways * side * 2, PALETTE.lava, 0.6)
			elseif id == "tormenta" then
				crystal(parent, base, if side == 1 then PALETTE.yellow else PALETTE.purple, 1.6)
			else
				rock(parent, base + Vector3.new(0, 1.2, 0), Vector3.new(4.5, 4, 4), Color3.fromRGB(190, 150, 100))
				emberTree(parent, base + sideways * side * 2.5 + outward, 0.7, TREE_COLORS[1])
			end
		end
	end
end

type Pile = { name: string, degrees: number, radius: number, height: number, lift: number, turn: number }
local MARKET_PILES: { Pile } = {
	{ name = "Crate", degrees = -108, radius = 22, height = 2.8, lift = 0, turn = 12 },
	{ name = "Crate", degrees = -117, radius = 22.5, height = 2.8, lift = 0, turn = -20 },
	{ name = "Crate", degrees = -112.5, radius = 22.2, height = 2.4, lift = 2.8, turn = 35 },
	{ name = "Chest", degrees = -45, radius = 21, height = 3.4, lift = 0, turn = 0 },
	{ name = "Coins", degrees = -55, radius = 19.5, height = 1.3, lift = 0, turn = 40 },
	{ name = "MoneyBag", degrees = -35, radius = 20.5, height = 2.6, lift = 0, turn = -15 },
	{ name = "Crate", degrees = 19, radius = 22.5, height = 2.8, lift = 0, turn = 18 },
	{ name = "MoneyBag", degrees = 27, radius = 21.5, height = 2.4, lift = 0, turn = 60 },
}

-- Noreste: mercado. Los cuatro puestos en corro alrededor de una fuente, con guirnaldas entre postes.
local function market(parent: Instance)
	local center = LobbyLayout.MARKET
	districtFloor(parent, center, 27, PALETTE.blue)
	local stalls: { { degrees: number, title: string, color: Color3, goods: StallGoods } } = {
		{ degrees = -148, title = "Pociones", color = PALETTE.purple, goods = "potions" },
		{ degrees = -77, title = "Cristales", color = PALETTE.blue, goods = "crystals" },
		{ degrees = -13, title = "Forja", color = PALETTE.orange, goods = "forge" },
		{ degrees = 58, title = "Huevos", color = PALETTE.yellow, goods = "eggs" },
	}
	for _, s in stalls do
		local angle = math.rad(s.degrees)
		local base = center + Vector3.new(math.cos(angle) * 18.5, 0.45, math.sin(angle) * 18.5)
		stall(parent, base, center, s.title, s.color, s.goods)
	end
	-- Fuente.
	for _, layer in { { 5, 1.6, 0.8 }, { 2.4, 1.2, 3.2 } } do
		disc(parent, center + Vector3.new(0, 0.4 + layer[3], 0), layer[1], layer[2], {
			Name = "FountainBowl",
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(150, 134, 146),
			CanCollide = true,
		})
		disc(parent, center + Vector3.new(0, 0.5 + layer[3] + layer[2] / 2, 0), layer[1] - 0.5, 0.2, {
			Name = "FountainWater",
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(80, 200, 255),
			Transparency = 0.25,
		})
	end
	local spout = part(parent, {
		Name = "FountainColumn",
		Material = Enum.Material.Marble,
		Color = Color3.fromRGB(130, 114, 130),
		Size = Vector3.new(1.2, 4, 1.2),
		Position = center + Vector3.new(0, 2.6, 0),
	})
	emitter(spout, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(190, 240, 255), Color3.fromRGB(70, 170, 255)),
		LightEmission = 0.8,
		Size = NumberSequence.new(0.6, 0.2),
		Rate = 35,
		Lifetime = NumberRange.new(0.9, 1.2),
		Speed = NumberRange.new(9, 12),
		SpreadAngle = Vector2.new(20, 20),
		Acceleration = Vector3.new(0, -26, 0),
		EmissionDirection = Enum.NormalId.Top,
	})
	-- Mercancía amontonada en los huecos entre los puestos.
	for _, pile in MARKET_PILES do
		local angle = math.rad(pile.degrees)
		local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local spot = center + outward * pile.radius + Vector3.new(0, 0.45 + pile.lift, 0)
		local toward = CFrame.lookAt(spot, Vector3.new(center.X, spot.Y, center.Z))
		local item = storeProp(parent, pile.name, pile.height, toward * CFrame.Angles(0, math.rad(pile.turn), 0))
		if item then
			item.CanCollide = true
		end
	end
	local tips = {}
	for i = 0, 4 do
		local angle = math.rad(-45 + (i - 2) * 58)
		local base = center + Vector3.new(math.cos(angle) * 26, 0, math.sin(angle) * 26)
		part(parent, {
			Name = "MarketPole",
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(84, 56, 40),
			Size = Vector3.new(1, 15, 1),
			Position = base + Vector3.new(0, 7.5, 0),
		})
		table.insert(tips, base + Vector3.new(0, 14.6, 0))
	end
	for i = 1, #tips - 1 do
		garland(parent, tips[i], tips[i + 1], 2.5)
	end
end

-- Sureste: termas. Pozas de agua caliente con vapor entre cristales gigantes y setas que brillan.
local function garden(parent: Instance)
	local center = LobbyLayout.GARDEN
	districtFloor(parent, center, 11, PALETTE.purple)
	crystal(parent, center + Vector3.new(0, 0.4, 0), PALETTE.purple, 2.2)
	local glow = prop(parent, {
		Name = "GardenGlow",
		Transparency = 1,
		Size = Vector3.one,
		Position = center + Vector3.new(0, 7, 0),
	})
	local light = Instance.new("PointLight")
	light.Color = PALETTE.purple
	light.Range = 34
	light.Brightness = 1.17
	light.Shadows = false
	light.Parent = glow
	for i, pool in { { -20, 25, 8 }, { 45, 24, 9.5 }, { 110, 25, 8 } } do
		local angle = math.rad(pool[1])
		local spot = center + Vector3.new(math.cos(angle) * pool[2], 0, math.sin(angle) * pool[2])
		local radius = pool[3]
		disc(parent, spot + Vector3.new(0, 0.2, 0), radius + 1.4, 0.6, {
			Name = "PoolRim",
			Material = Enum.Material.Limestone,
			Color = Color3.fromRGB(196, 170, 160),
			CanCollide = true,
		})
		local water = disc(parent, spot + Vector3.new(0, 0.42, 0), radius, 0.3, {
			Name = "PoolWater",
			Material = Enum.Material.Glass,
			Color = if i == 2 then Color3.fromRGB(40, 170, 180) else Color3.fromRGB(50, 120, 200),
			Transparency = 0.15,
			Reflectance = 0.15,
		})
		emitter(water, {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(235, 245, 255)),
			Size = NumberSequence.new(3, 8),
			Transparency = NumberSequence.new(0.8, 1),
			Rate = 4,
			Lifetime = NumberRange.new(3, 5),
			Speed = NumberRange.new(1, 3),
			SpreadAngle = Vector2.new(20, 20),
			EmissionDirection = Enum.NormalId.Right, -- disco tumbado: su eje X apunta arriba
		})
		for r = 0, 8 do
			local a = math.rad(r * 40 + i * 13)
			local s = rng:NextNumber(1.8, 3.2)
			local edge = spot + Vector3.new(math.cos(a), 0, math.sin(a)) * (radius + 1)
			if (edge - center).Magnitude > pool[2] then
				rock(parent, edge + Vector3.new(0, s * 0.25, 0), Vector3.new(s * 1.3, s, s * 1.2))
			end
		end
	end
	for i = 0, 11 do
		local angle = math.rad(i * 30 + rng:NextNumber(-8, 8))
		local radius = rng:NextNumber(13, 15)
		local spot = center + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		-- Libre por donde llega la senda (hacia la plaza).
		if (spot - center).Unit:Dot(-center.Unit) < 0.75 then
			mushroom(parent, spot, rng:NextNumber(0.9, 2), true)
		end
	end
	for _, degrees in { -48, 14, 78, 138 } do
		local angle = math.rad(degrees)
		crystal(
			parent,
			center + Vector3.new(math.cos(angle) * 31, 0, math.sin(angle) * 31),
			if degrees > 50 then PALETTE.blue else PALETTE.purple,
			2.4
		)
	end
end

-- Suroeste: campamento. Hoguera, troncos para sentarse y tiendas de lona (el tablón de misiones lo pone el
-- cliente: QuestsUI).
local function camp(parent: Instance)
	local center = LobbyLayout.CAMP
	districtFloor(parent, center, 24, PALETTE.orange)
	disc(parent, center + Vector3.new(0, 0.5, 0), 4.2, 0.5, {
		Name = "BonfirePit",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		CanCollide = true,
	})
	for i = 0, 5 do
		local angle = math.rad(i * 60)
		prop(parent, {
			Name = "BonfireLog",
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(80, 52, 38),
			Size = Vector3.new(0.9, 5, 0.9),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 1.3, 2.6, math.sin(angle) * 1.3))
				* CFrame.Angles(0, -angle, 0)
				* CFrame.Angles(0, 0, math.rad(28)),
		})
	end
	local coals = prop(parent, {
		Name = "BonfireCoals",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Size = Vector3.new(3, 0.6, 3),
		Position = center + Vector3.new(0, 1, 0),
		CastShadow = false,
	})
	fire(coals, 11)
	embers(coals, 14, Enum.NormalId.Top)
	-- Troncos alrededor (con hueco por donde se llega).
	for _, degrees in { 0, 60, 120, 180, 240 } do
		local angle = math.rad(degrees + 15)
		local spot = center + Vector3.new(math.cos(angle) * 9, 1.3, math.sin(angle) * 9)
		if (spot - center).Unit:Dot(-center.Unit) < 0.8 then
			part(parent, {
				Name = "SeatLog",
				Shape = Enum.PartType.Cylinder,
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(104, 70, 48),
				Size = Vector3.new(6, 1.8, 1.8),
				CFrame = CFrame.lookAt(spot, Vector3.new(center.X, spot.Y, center.Z)),
			})
		end
	end
	-- Tiendas: dos faldones de lona inclinados y un palo.
	local cloths = { Color3.fromRGB(190, 70, 50), Color3.fromRGB(110, 70, 160), Color3.fromRGB(210, 150, 60) }
	for i, degrees in { 70, 5, 190 } do
		local angle = math.rad(degrees)
		local spot = center + Vector3.new(math.cos(angle) * 18.5, 0.5, math.sin(angle) * 18.5)
		local face = CFrame.lookAt(spot, Vector3.new(center.X, spot.Y, center.Z))
		for _, side in { -1, 1 } do
			part(parent, {
				Name = "TentCloth",
				Material = Enum.Material.Fabric,
				Color = cloths[i],
				Size = Vector3.new(0.3, 8.4, 9),
				CFrame = face * CFrame.new(side * 2.4, 3.4, 0) * CFrame.Angles(0, 0, math.rad(side * 35)),
			})
		end
		prop(parent, {
			Name = "TentPole",
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(84, 56, 40),
			Size = Vector3.new(0.4, 0.4, 10.4),
			CFrame = face * CFrame.new(0, 6.9, 0),
		})
		lantern(parent, (face * CFrame.new(0, 5.4, -3.9)).Position, 0.7, PALETTE.yellow, 10)
	end
	for _, degrees in { 108, 162 } do
		local angle = math.rad(degrees)
		part(parent, {
			Name = "CampCrate",
			Material = Enum.Material.WoodPlanks,
			Color = Color3.fromRGB(130, 92, 60),
			Size = Vector3.new(2.2, 2.2, 2.2),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 21, 1.6, math.sin(angle) * 21))
				* CFrame.Angles(0, rng:NextNumber(0, 1.5), 0),
		})
	end
end

-- Noroeste: gradas de piedra frente a la pantalla de la ronda en directo (la pantalla la pone LobbyService).
local function theatre(parent: Instance)
	local center = LobbyLayout.THEATRE
	districtFloor(parent, center, 26, PALETTE.lava)
	local screen = Vector3.new(LobbyLayout.LIVE_SCREEN.X, 0.5, LobbyLayout.LIVE_SCREEN.Z)
	local face = CFrame.lookAt(screen, Vector3.new(0, 0.5, 0))
	for row = 0, 2 do
		local height = 1.2 + row * 1.3
		for _, side in { -1, 1 } do
			part(parent, {
				Name = "TheatreSeat",
				Material = Enum.Material.Slate,
				Color = PALETTE.rockLight:Lerp(PALETTE.rock, row * 0.3),
				Size = Vector3.new(11 + row, height, 3.4),
				CFrame = face * CFrame.new(side * (9 + row * 0.5), height / 2, -(20 + row * 3.6)),
			})
			prop(parent, {
				Name = "TheatreTrim",
				Material = Enum.Material.Neon,
				Color = PALETTE.orange,
				Size = Vector3.new(11 + row, 0.15, 0.3),
				CFrame = face * CFrame.new(side * (9 + row * 0.5), height - 0.1, -(18.3 + row * 3.6)),
				CastShadow = false,
			})
		end
	end
	for _, side in { -1, 1 } do
		firePost(parent, (face * CFrame.new(side * 23, 0, -4)).Position, 9, 4)
	end
end

-- ===== Plaza y alrededores =====

local function plazaLife(parent: Instance)
	chaosEmblem(parent)
	for i = 0, 7 do
		local angle = math.rad(22.5 + i * 45)
		local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
		planter(parent, direction * 23.5 + Vector3.new(0, 0.8, 0), if i % 2 == 0 then PALETTE.purple else PALETTE.blue)
		bench(parent, direction * 29.5 + Vector3.new(0, 0.8, 0))
		-- Monumentos en corro fuera del foso, unidos por guirnaldas.
		local base = direction * MONUMENT_RADIUS
		monument(parent, base, if i % 2 == 0 then PALETTE.orange else PALETTE.purple)
		local nextAngle = angle + math.rad(45)
		local nextBase = Vector3.new(math.cos(nextAngle), 0, math.sin(nextAngle)) * MONUMENT_RADIUS
		local up = Vector3.new(0, 16.4, 0)
		garland(parent, base + up, nextBase + up, 2.5)
	end
	-- Estandartes a los dos lados de cada salida, en el borde de la plaza.
	for _, axis in AXES do
		local side = Vector3.new(-axis.dir.Z, 0, axis.dir.X)
		for _, s in { -1, 1 } do
			banner(parent, axis.dir * (PLAZA_RADIUS - 2) + side * s * 6.6 + Vector3.new(0, 0.8, 0), axis.color)
		end
	end
	-- Farolillos flotando sobre el foso.
	for i = 0, 15 do
		local angle = math.rad(i * 22.5 + 11)
		local radius = (PLAZA_RADIUS + MOAT_RADIUS) / 2
		floatingLantern(
			parent,
			Vector3.new(math.cos(angle) * radius, 7 + (i % 3) * 1.8, math.sin(angle) * radius),
			LANTERN_COLORS[(i % #LANTERN_COLORS) + 1]
		)
	end
end

-- ¿Se puede poner algo en (x, z) sin tapar un sitio, una avenida o una senda?
local function lobbyClear(x: number, z: number, margin: number): boolean
	local point = Vector2.new(x, z)
	if point.Magnitude < MONUMENT_RADIUS + 6 + margin then
		return false
	end
	for _, spot in CLEARINGS do
		if (point - Vector2.new(spot.at.X, spot.at.Z)).Magnitude < spot.radius + margin then
			return false
		end
	end
	-- Los ocho caminos, hasta donde llega cada sitio.
	for i = 0, 7 do
		local angle = math.rad(i * 45)
		local direction = Vector2.new(math.cos(angle), math.sin(angle))
		local along = point:Dot(direction)
		if along > 0 and along < 110 and math.abs(point:Cross(direction)) < 14 + margin then
			return false
		end
	end
	return true
end

local taken: { Vector3 } = {}
-- Reparte `count` cosas por la lobby en sitios libres y separadas entre sí.
local function scatter(count: number, near: number, far: number, margin: number, place: (Vector3, number) -> ())
	local placed, tries = 0, 0
	while placed < count and tries < count * 40 do
		tries += 1
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(near, far)
		local spot = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		local free = lobbyClear(spot.X, spot.Z, margin)
		for _, other in taken do
			free = free and (other - spot).Magnitude > margin * 2
		end
		if free then
			placed += 1
			table.insert(taken, spot)
			place(spot, placed)
		end
	end
end

local function hub(parent: Instance)
	taken = {}
	plaza(parent)
	plazaLife(parent)
	for _, axis in AXES do
		bridge(parent, axis)
		avenue(parent, axis)
	end
	trail(parent, -45, 79, PALETTE.blue)
	trail(parent, 45, 94, PALETTE.purple)
	trail(parent, 135, 82, PALETTE.orange)
	trail(parent, 225, 80, PALETTE.lava)

	caldera(parent, Vector3.new(Eruption.CENTER_X, 0, Eruption.CENTER_Z), Eruption.POOL_RADIUS)
	lobbyGate(parent, LobbyLayout.GATE)
	chaosSpire(parent, Vector3.new(-152, 0, 0))
	championsHall(parent)
	sanctuary(parent)
	market(parent)
	garden(parent)
	camp(parent)
	theatre(parent)

	-- Arcos con el nombre de cada sitio, a la salida de la plaza (el minijuego ya tiene su cartel).
	districtArch(parent, Vector3.new(0, 0, -66), 20, "🏆 CAMPEONES", PALETTE.yellow)
	districtArch(parent, Vector3.new(57, 0, 0), 20, "🥚 SANTUARIO", PALETTE.green)
	districtArch(parent, Vector3.new(0, 0, 57), 20, "🌋 CALDERA", PALETTE.orange)
	local diagonal = 46 -- por componente: a unos 65 studs del centro
	districtArch(parent, Vector3.new(diagonal, 0, -diagonal), 17, "🛒 MERCADO", PALETTE.blue)
	districtArch(parent, Vector3.new(diagonal, 0, diagonal), 17, "💎 TERMAS", PALETTE.purple)
	districtArch(parent, Vector3.new(-diagonal, 0, diagonal), 17, "📜 CAMPAMENTO", PALETTE.orange)
	districtArch(parent, Vector3.new(-diagonal, 0, -diagonal), 17, "📺 EN DIRECTO", PALETTE.lava)

	-- Volcanes: dos a los lados de la Torre del Caos y el más grande detrás del santuario.
	backdropVolcano(parent, Vector3.new(-176, 0, -156), 58, 96)
	backdropVolcano(parent, Vector3.new(-176, 0, 156), 50, 80)
	backdropVolcano(parent, Vector3.new(222, 0, 0), 68, 130)
	-- Montañas que cierran la lobby por los cuatro lados.
	local edge = 216
	for t = -edge, edge, 32 do
		mountain(Vector3.new(t, 0, -edge), rng:NextNumber(28, 40))
		mountain(Vector3.new(t, 0, edge), rng:NextNumber(28, 40))
		mountain(Vector3.new(-edge, 0, t), rng:NextNumber(28, 40))
		mountain(Vector3.new(edge, 0, t), rng:NextNumber(28, 40))
	end

	-- Grietas de lava que salen de la plaza hacia las montañas, entre los caminos.
	for i = 0, 7 do
		local angle = math.rad(22.5 + i * 45 + rng:NextNumber(-5, 5))
		lavaCrack(Vector3.new(math.cos(angle) * 58, 0, math.sin(angle) * 58), angle, rng:NextInteger(7, 11))
	end

	-- El pueblo: casas en los huecos entre los sitios.
	for i, spot in HOUSES do
		table.insert(taken, spot)
		house(parent, spot, 1 + (i % 3) * 0.14, ROOF_COLORS[i % #ROOF_COLORS + 1])
	end
	-- Árboles, agujas de basalto, setas, cristales y rocas en lo que queda libre.
	scatter(34, 60, 150, 5, function(spot, i)
		emberTree(parent, spot, rng:NextNumber(0.9, 1.5), TREE_COLORS[i % #TREE_COLORS + 1])
	end)
	scatter(12, 90, 150, 5, function(spot)
		spire(parent, spot, rng:NextNumber(9, 18))
	end)
	scatter(18, 58, 140, 2.5, function(spot, i)
		mushroom(parent, spot, rng:NextNumber(0.8, 1.6), i % 3 == 0)
	end)
	scatter(16, 58, 150, 3, function(spot, i)
		if i % 2 == 0 then
			crystal(parent, spot, if i % 4 == 0 then PALETTE.blue else PALETTE.purple, rng:NextNumber(0.9, 1.6))
		else
			for _ = 1, 3 do
				local s = rng:NextNumber(2, 5)
				local offset = Vector3.new(rng:NextNumber(-3, 3), s * 0.3, rng:NextNumber(-3, 3))
				rock(parent, spot + offset, Vector3.new(s * 1.2, s, s))
			end
		end
	end)

	-- Islas flotantes en el cielo.
	for i = 0, 6 do
		local angle = math.rad(i * (360 / 7) + 12)
		local radius = 92 + (i % 3) * 18
		floatingIsle(
			parent,
			Vector3.new(math.cos(angle) * radius, 52 + (i % 4) * 9, math.sin(angle) * radius),
			14 + (i % 3) * 5,
			if i % 2 == 0 then PALETTE.purple else PALETTE.blue
		)
	end

	-- Ascuas que suben del suelo y ceniza que cae sobre todo el hub.
	local motes = prop(
		parent,
		{ Name = "Motes", Transparency = 1, Size = Vector3.new(480, 1, 480), Position = Vector3.new(0, 3, 0) }
	)
	emitter(motes, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
		LightEmission = 1,
		Size = NumberSequence.new(0.35, 0),
		Rate = 40,
		Lifetime = NumberRange.new(6, 10),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(60, 60),
		Acceleration = Vector3.new(0.6, 0.8, 0.3),
		EmissionDirection = Enum.NormalId.Top,
	})
	local ash = prop(
		parent,
		{ Name = "Ash", Transparency = 1, Size = Vector3.new(480, 1, 480), Position = Vector3.new(0, 70, 0) }
	)
	emitter(ash, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(190, 180, 186), Color3.fromRGB(110, 100, 108)),
		Transparency = NumberSequence.new(0.3, 1),
		Size = NumberSequence.new(0.3, 0.2),
		Rate = 30,
		Lifetime = NumberRange.new(12, 18),
		Speed = NumberRange.new(2, 4),
		SpreadAngle = Vector2.new(30, 30),
		RotSpeed = NumberRange.new(-40, 40),
		EmissionDirection = Enum.NormalId.Bottom,
	})
end

-- ===== El volcán de la arena =====
-- Torres del Caos se juega dentro del cráter de un volcán, lejos del hub: paredes de roca de terreno que
-- suben en cono alrededor de la arena (tapan el horizonte y la lobby), un lago de lava al fondo, coladas
-- brillantes que bajan por la pared y humo que sale por el borde. Las paredes empiezan a más de 90 studs
-- del centro: no tocan la zona de construcción.

local CRATER_LAYERS = 6

local function craterWalls(center: Vector3)
	local terrain = Workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Basalt, Color3.fromRGB(44, 34, 40))
	for layer = 0, CRATER_LAYERS - 1 do
		local y = -30 + layer * 32
		local radius = 135 + layer * 10
		local size = 44 - layer * 3
		local count = math.ceil(2 * math.pi * radius / (size * 1.1))
		for i = 1, count do
			local angle = (i + rng:NextNumber(-0.3, 0.3)) / count * math.pi * 2
			local position = center
				+ Vector3.new(math.cos(angle) * radius, y + rng:NextNumber(-6, 6), math.sin(angle) * radius)
			local roll = rng:NextNumber()
			local material = if layer <= 1 and roll < 0.25
				then Enum.Material.CrackedLava
				elseif roll < 0.5 then Enum.Material.Basalt
				elseif roll < 0.8 then Enum.Material.Slate
				else Enum.Material.Rock
			terrain:FillBall(position, size * rng:NextNumber(0.9, 1.1), material)
		end
	end
end

local function craterLake(parent: Instance, center: Vector3)
	local y = TowerRound.lavaStart() - 6
	prop(parent, {
		Name = "CraterLake",
		Material = Enum.Material.Neon,
		Color = PALETTE.lava,
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2, 236, 236),
		CFrame = CFrame.new(center.X, y, center.Z) * CFrame.Angles(0, 0, math.rad(90)),
		CastShadow = false,
		CanTouch = false,
	})
	prop(parent, {
		Name = "CraterCrust",
		Material = Enum.Material.CrackedLava,
		Color = Color3.fromRGB(255, 120, 50),
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 236, 236),
		CFrame = CFrame.new(center.X, y + 1.6, center.Z) * CFrame.Angles(0, 0, math.rad(90)),
		CastShadow = false,
		CanTouch = false,
	})
end

-- Coladas de lava que bajan por la pared del cráter, desde el borde hasta el lago.
local function lavaFalls(parent: Instance, center: Vector3)
	local bottom = TowerRound.lavaStart() - 4
	for i = 1, 7 do
		local angle = (i / 7) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local from = center + outward * 168 + Vector3.new(0, 150, 0)
		local to = center + outward * 112 + Vector3.new(0, bottom, 0)
		local fall = prop(parent, {
			Name = "LavaFall",
			Material = Enum.Material.Neon,
			Color = if i % 3 == 0 then PALETTE.orange else PALETTE.lava,
			Size = Vector3.new(rng:NextNumber(5, 9), 1.5, (to - from).Magnitude),
			CFrame = CFrame.lookAt((from + to) / 2, to),
			CastShadow = false,
			CanTouch = false,
		})
		emitter(fall, {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
			LightEmission = 1,
			Size = NumberSequence.new(0.8, 0),
			Rate = 10,
			Lifetime = NumberRange.new(1.5, 2.5),
			Speed = NumberRange.new(4, 9),
			SpreadAngle = Vector2.new(30, 30),
			EmissionDirection = Enum.NormalId.Top,
		})
		local light = Instance.new("PointLight")
		light.Color = PALETTE.lava
		light.Range = 40
		light.Brightness = 1.3
		light.Shadows = false
		light.Parent = fall
	end
end

-- Humo que sale por el borde del cráter.
local function rimSmoke(parent: Instance, center: Vector3)
	for i = 1, 8 do
		local angle = (i / 8) * math.pi * 2 + 0.3
		local vent = prop(parent, {
			Name = "RimSmoke",
			Transparency = 1,
			Size = Vector3.new(30, 1, 30),
			Position = center + Vector3.new(math.cos(angle) * 175, 155, math.sin(angle) * 175),
		})
		CollectionService:AddTag(vent, "ChaosAmbientFx")
		emitter(vent, {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(110, 84, 84), Color3.fromRGB(40, 32, 38)),
			Size = NumberSequence.new(12, 34),
			Transparency = NumberSequence.new(0.4, 1),
			Rate = 4,
			Lifetime = NumberRange.new(7, 10),
			Speed = NumberRange.new(6, 12),
			SpreadAngle = Vector2.new(15, 15),
			Acceleration = Vector3.new(3, 1, 2),
			EmissionDirection = Enum.NormalId.Top,
		})
	end
end

-- Rocas flotantes entre las torres y la pared del cráter: suben y bajan despacio, con magma por debajo.
local function floatingRocks(parent: Instance, center: Vector3)
	for i = 1, 16 do
		local angle = (i / 16) * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
		local radius = rng:NextNumber(96, 122)
		local y = rng:NextNumber(32, 96)
		local size = rng:NextNumber(4, 9)
		local position = center + Vector3.new(math.cos(angle) * radius, y, math.sin(angle) * radius)
		local model = Instance.new("Model")
		model.Name = "FloatingRock"
		local body = prop(model, {
			Name = "Rock",
			Material = if i % 3 == 0 then Enum.Material.CrackedLava else Enum.Material.Basalt,
			Color = Color3.fromRGB(52, 40, 48),
			Size = Vector3.new(size, size * 0.7, size * 0.9),
			CFrame = CFrame.new(position) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6.28), 0),
		})
		-- Punta de abajo con magma y su brillo.
		local drip = prop(model, {
			Name = "Drip",
			Material = Enum.Material.Neon,
			Color = PALETTE.lava,
			Size = Vector3.new(size * 0.5, size * 0.5, size * 0.5),
			CFrame = CFrame.new(position - Vector3.new(0, size * 0.35, 0))
				* CFrame.Angles(math.rad(45), 0, math.rad(45)),
			CastShadow = false,
		})
		local light = Instance.new("PointLight")
		light.Color = PALETTE.lava
		light.Range = size * 2.5
		light.Brightness = 0.78
		light.Shadows = false
		light.Parent = drip
		if i % 2 == 0 then
			emitter(drip, {
				Texture = "rbxasset://textures/particles/sparkles_main.dds",
				Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
				LightEmission = 1,
				Size = NumberSequence.new(0.5, 0),
				Rate = 3,
				Lifetime = NumberRange.new(1.5, 2.5),
				Speed = NumberRange.new(1, 3),
				Acceleration = Vector3.new(0, -18, 0),
				EmissionDirection = Enum.NormalId.Bottom,
			})
		end
		model.PrimaryPart = body
		model.Parent = parent
		CollectionService:AddTag(model, "ChaosBob")
	end
end

local function arenaVolcano(parent: Instance)
	local center = Vector3.new(TowerRound.ARENA_X, 0, TowerRound.ARENA_Z)
	craterWalls(center)
	craterLake(parent, center)
	lavaFalls(parent, center)
	rimSmoke(parent, center)
	floatingRocks(parent, center)
end

-- ===== Arranque =====

function WorldDressing.build()
	local existing = Workspace:FindFirstChild("Decor")
	if existing then
		existing:Destroy()
	end
	rng = Random.new(SEED)
	decor = Instance.new("Folder")
	decor.Name = "Decor"

	setLighting()
	dressExisting()
	terrainGround()

	local island = folder("Island")
	underside(island, Vector3.new(0, 0, 0), 512, 512)
	lavaSea(folder("LavaSea"))
	hub(folder("Hub"))
	arenaVolcano(folder("Arena"))
	MapScenery.build(decor)

	decor.Parent = Workspace
end

return WorldDressing
