--!strict
-- WorldDressing: ambiente y decoración de Torres del Caos, construidos al arrancar el servidor.
--   · Iluminación: atardecer cálido, sombras, atmósfera con profundidad, nubes, viento y bloom.
--   · Isla flotante: el hub y las zonas flotan sobre un mar de lava con roca escalonada debajo.
--   · Hub: plaza central con anillo de neón, caminos, farolas, rocas volcánicas, cristales y
--     la "Torre del Caos" (el monumento que da identidad al juego) junto a la entrada del minijuego.
--   · Arena: anillo de pilares en ruinas con braseros y rocas flotantes alrededor de las torres.
-- Solo decora: nada de esto cambia la jugabilidad (no tapa caminos ni la zona de construcción).
-- Es idempotente: si ya existe la carpeta Decor, la rehace. Los movimientos (girar, flotar) y las
-- explosiones ambientales los hace cada cliente (Effects) con las etiquetas que se ponen aquí.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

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
}

local rng = Random.new(SEED)
local decor: Folder

-- ===== Piezas =====

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Slate
	p.Color = PALETTE.rock
	for key, value in props do
		(p :: any)[key] = value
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
	light.Brightness = 1.6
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
			Material = Enum.Material.Neon,
			Color = color,
			Transparency = 0.1,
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
	atmosphere.Color = Color3.fromRGB(255, 186, 150)
	atmosphere.Decay = Color3.fromRGB(150, 70, 140)
	atmosphere.Glare = 0.5
	atmosphere.Haze = 1.4

	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or effect("BloomEffect", "Bloom")
	bloom.Intensity = 0.7
	bloom.Size = 30
	bloom.Threshold = 1.1

	-- Menos saturaciÃ³n y mÃ¡s contraste: colores de juego, no de plÃ¡stico.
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
	clouds.Color = Color3.fromRGB(255, 226, 210)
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
	-- Ascuas que suben del mar de lava cerca de la isla y de la arena.
	for _, spot in
		{
			Vector3.new(0, y + 2, 0),
			Vector3.new(TowerRound.ARENA_X, y + 2, TowerRound.ARENA_Z),
			Vector3.new(450, y + 2, 0),
		}
	do
		local source =
			prop(parent, { Name = "EmberSource", Transparency = 1, Size = Vector3.new(400, 1, 400), Position = spot })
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
end

-- ===== Hub =====

-- ¿Se puede poner algo en (x, z) sin estorbar? Plaza, caminos, entrada del minijuego, torre y bordes.
local function freeSpot(x: number, z: number): boolean
	if math.abs(x) > 236 or math.abs(z) > 236 then
		return false
	end
	if math.sqrt(x * x + z * z) < 30 then
		return false -- plaza
	end
	if math.abs(z) < 16 and x > -120 and x < 260 then
		return false -- caminos
	end
	if math.sqrt((x + 40) ^ 2 + z ^ 2) < 26 or math.sqrt((x + 100) ^ 2 + z ^ 2) < 34 then
		return false -- entrada del minijuego y Torre del Caos
	end
	return true
end

-- ===== Suelo de terreno =====
-- El suelo plano de piezas (Baseplate y el del Bosque) se ve de plÃ¡stico. Debajo se rellena terreno de
-- hierba con hierba 3D que se mueve con el viento (Terrain.Decoration, activado en el place); la pieza
-- se vuelve invisible pero sigue ahÃ­ con su colisiÃ³n, asÃ­ que el juego se juega exactamente igual.
local GROUND_DEPTH = 8
-- Roblox dibuja la superficie del terreno 2 studs por encima del bloque rellenado (medido en Studio).
-- Con 2.5 de margen la hierba queda medio stud por debajo del suelo de piezas: así la plaza, los caminos
-- y los anillos (piezas finas a ras de suelo) se ven por encima, y la hierba 3D tapa el hueco.
local GROUND_DROP = 2.5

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
	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(96, 158, 62))
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, Color3.fromRGB(66, 132, 58))
	terrainUnder(Workspace:FindFirstChild("Baseplate") :: BasePart?, Enum.Material.Grass)
	local zones = Workspace:FindFirstChild("Zones")
	local bosque = zones and zones:FindFirstChild("Bosque")
	terrainUnder(bosque and bosque:FindFirstChild("Floor") :: BasePart?, Enum.Material.LeafyGrass)
end

local function dressExisting()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Color = PALETTE.grass
		baseplate.Material = Enum.Material.Grass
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
		pad.Color = PALETTE.purple
		pad.Material = Enum.Material.Neon
	end
end

local function plaza(parent: Instance)
	ring(parent, Vector3.new(0, 0.15, 0), 22, 1.4, PALETTE.blue, PALETTE.rock)
	disc(parent, Vector3.new(0, 0.22, 0), 20.6, 0.3, { Material = Enum.Material.Slate, Color = PALETTE.rock })
	ring(parent, Vector3.new(0, 0.3, 0), 9.5, 0.8, PALETTE.orange, PALETTE.rockLight)
	-- Obeliscos en las diagonales.
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local base = Vector3.new(math.cos(angle) * 26, 0, math.sin(angle) * 26)
		part(parent, {
			Name = "Obelisk",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(2.4, 12, 2.4),
			CFrame = CFrame.new(base + Vector3.new(0, 6, 0)) * CFrame.Angles(0, angle, 0),
		})
		local tip = prop(parent, {
			Name = "ObeliskTip",
			Material = Enum.Material.Neon,
			Color = if i % 2 == 0 then PALETTE.orange else PALETTE.blue,
			Size = Vector3.new(1.6, 1.6, 1.6),
			CFrame = CFrame.new(base + Vector3.new(0, 13.4, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		})
		tip:SetAttribute("SpinSpeed", 60)
		CollectionService:AddTag(tip, "ChaosSpin")
		local light = Instance.new("PointLight")
		light.Color = tip.Color
		light.Range = 14
		light.Brightness = 1.2
		light.Parent = tip
	end
end

local function path(parent: Instance, fromX: number, toX: number, width: number)
	local length = toX - fromX
	local centerX = (fromX + toX) / 2
	part(parent, {
		Name = "Path",
		Material = Enum.Material.Pavement,
		Color = PALETTE.path,
		Size = Vector3.new(length, 0.3, width),
		Position = Vector3.new(centerX, 0.15, 0),
		CastShadow = false,
	})
	for _, side in { -1, 1 } do
		part(parent, {
			Name = "PathEdge",
			Material = Enum.Material.Basalt,
			Color = PALETTE.pathEdge,
			Size = Vector3.new(length, 0.5, 1),
			Position = Vector3.new(centerX, 0.25, side * (width / 2 + 0.5)),
			CastShadow = false,
		})
	end
end

local function lamp(parent: Instance, position: Vector3, color: Color3)
	part(parent, {
		Name = "LampPost",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Size = Vector3.new(0.8, 9, 0.8),
		Position = position + Vector3.new(0, 4.5, 0),
	})
	local bulb = prop(parent, {
		Name = "LampBulb",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(1.8, 1.8, 1.8),
		Position = position + Vector3.new(0, 9.6, 0),
		CastShadow = false,
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 16
	light.Brightness = 1.3
	light.Parent = bulb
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
	light.Brightness = 3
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
		local brazier = prop(parent, {
			Name = "Brazier",
			Material = Enum.Material.Neon,
			Color = PALETTE.orange,
			Size = Vector3.new(2.6, 0.8, 2.6),
			Position = base + Vector3.new(0, 9.4, 0),
		})
		fire(brazier, 4)
	end
end

local function hub(parent: Instance)
	plaza(parent)
	path(parent, -33, -22, 8)
	path(parent, 22, 255, 10)
	for x = 30, 240, 30 do
		lamp(parent, Vector3.new(x, 0, 9), if (x / 30) % 2 == 0 then PALETTE.yellow else PALETTE.blue)
		lamp(parent, Vector3.new(x, 0, -9), if (x / 30) % 2 == 0 then PALETTE.blue else PALETTE.yellow)
	end
	lobbyGate(parent, Vector3.new(-40, 0, 0))
	chaosSpire(parent, Vector3.new(-100, 0, 0))

	-- Rocas volcánicas, cristales y grietas de lava repartidos sin estorbar.
	local placed = 0
	local tries = 0
	while placed < 70 and tries < 800 do
		tries += 1
		local x, z = rng:NextNumber(-236, 236), rng:NextNumber(-236, 236)
		if freeSpot(x, z) then
			placed += 1
			local roll = rng:NextNumber()
			if roll < 0.55 then
				local s = rng:NextNumber(2.5, 9)
				rock(parent, Vector3.new(x, s * 0.3, z), Vector3.new(s * rng:NextNumber(0.8, 1.4), s, s))
			elseif roll < 0.85 then
				crystal(
					parent,
					Vector3.new(x, 0, z),
					if rng:NextNumber() < 0.5 then PALETTE.blue else PALETTE.purple,
					rng:NextNumber(0.8, 1.6)
				)
			else
				local vent = disc(parent, Vector3.new(x, 0.12, z), rng:NextNumber(1.5, 3), 0.25, {
					Name = "LavaCrack",
					Material = Enum.Material.Neon,
					Color = PALETTE.lava,
				})
				CollectionService:AddTag(vent, "ChaosAmbientFx")
			end
		end
	end

	-- Borde de roca alrededor del hub (deja abierto el paso a las zonas, al este).
	for _, edge in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		for t = -240, 240, 24 do
			local x = if edge[1] ~= 0 then edge[1] * 253 else t
			local z = if edge[2] ~= 0 then edge[2] * 253 else t
			if not (edge[1] == 1 and math.abs(z) < 110) then
				local h = rng:NextNumber(2, 6)
				part(parent, {
					Name = "Rim",
					Material = Enum.Material.Basalt,
					Color = if rng:NextNumber() < 0.5 then PALETTE.rock else PALETTE.rockDark,
					Size = Vector3.new(if edge[1] ~= 0 then 6 else 25, h, if edge[2] ~= 0 then 6 else 25),
					Position = Vector3.new(x, h / 2, z),
				})
			end
		end
	end

	-- Partículas flotando sobre el hub.
	local motes = prop(
		parent,
		{ Name = "Motes", Transparency = 1, Size = Vector3.new(480, 1, 480), Position = Vector3.new(0, 3, 0) }
	)
	emitter(motes, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PALETTE.yellow, PALETTE.blue),
		LightEmission = 1,
		Size = NumberSequence.new(0.35, 0),
		Rate = 40,
		Lifetime = NumberRange.new(6, 10),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(60, 60),
		Acceleration = Vector3.new(0, 0.6, 0),
		EmissionDirection = Enum.NormalId.Top,
	})
end

-- Arcos de entrada a las zonas (Bosque verde y Volcán naranja), en el lado del camino.
local function zoneGates(parent: Instance)
	for _, gate in { { x = 250, color = Color3.fromRGB(70, 220, 110) }, { x = 450, color = PALETTE.orange } } do
		for _, side in { -1, 1 } do
			part(parent, {
				Name = "GatePillar",
				Material = Enum.Material.Basalt,
				Color = PALETTE.rockDark,
				Size = Vector3.new(3, 16, 3),
				Position = Vector3.new(gate.x, 8, side * 9),
			})
		end
		local beam = prop(parent, {
			Name = "GateBeam",
			Material = Enum.Material.Neon,
			Color = gate.color,
			Size = Vector3.new(2, 1.4, 21),
			Position = Vector3.new(gate.x, 16.6, 0),
		})
		local light = Instance.new("PointLight")
		light.Color = gate.color
		light.Range = 20
		light.Brightness = 1.5
		light.Parent = beam
	end
	-- Humo y ascuas en las charcas de lava del Volcán.
	local zones = Workspace:FindFirstChild("Zones")
	local volcano = zones and zones:FindFirstChild("Volcán")
	if volcano then
		for _, child in volcano:GetChildren() do
			if child:IsA("BasePart") and string.sub(child.Name, 1, 4) == "Lava" then
				CollectionService:AddTag(child, "ChaosAmbientFx")
				emitter(child, {
					Texture = "rbxasset://textures/particles/sparkles_main.dds",
					Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
					LightEmission = 1,
					Size = NumberSequence.new(0.5, 0),
					Rate = 12,
					Lifetime = NumberRange.new(1.5, 3),
					Speed = NumberRange.new(4, 9),
					EmissionDirection = Enum.NormalId.Top,
					SpreadAngle = Vector2.new(20, 20),
				})
			end
		end
	end
end

-- ===== Alrededor de la arena =====

local function arenaRing(parent: Instance)
	local center = Vector3.new(TowerRound.ARENA_X, 0, TowerRound.ARENA_Z)
	-- Anillo de neón bajo las torres (hueco: se sigue viendo el vacío y la lava de abajo).
	local segments = 48
	local ringRadius = 112
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		prop(parent, {
			Name = "ArenaRing",
			Material = Enum.Material.Neon,
			Color = if i % 2 == 0 then PALETTE.orange else PALETTE.yellow,
			Size = Vector3.new(2, 1, 2 * math.pi * ringRadius / segments + 0.5),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * ringRadius, 8, math.sin(angle) * ringRadius))
				* CFrame.Angles(0, -angle, 0),
			CastShadow = false,
		})
	end
	-- Pilares en ruinas con braseros.
	for i = 1, 12 do
		local angle = math.rad(i * 30 + rng:NextNumber(-6, 6))
		local radius = rng:NextNumber(132, 146)
		local h = rng:NextNumber(36, 70)
		local bottom = rng:NextNumber(-10, 12)
		local base = center + Vector3.new(math.cos(angle) * radius, bottom, math.sin(angle) * radius)
		prop(parent, {
			Name = "RuinPillar",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rock,
			Size = Vector3.new(7, h, 7),
			CFrame = CFrame.new(base + Vector3.new(0, h / 2, 0))
				* CFrame.Angles(math.rad(rng:NextNumber(-4, 4)), angle, math.rad(rng:NextNumber(-4, 4))),
			CastShadow = true,
		})
		prop(parent, {
			Name = "RuinBase",
			Material = Enum.Material.Slate,
			Color = PALETTE.rockDark,
			Size = Vector3.new(12, 10, 12),
			CFrame = CFrame.new(base - Vector3.new(0, 4, 0)) * CFrame.Angles(0, angle + 0.4, 0),
		})
		local brazier = prop(parent, {
			Name = "Brazier",
			Material = Enum.Material.Neon,
			Color = if i % 3 == 0 then PALETTE.purple else PALETTE.orange,
			Size = Vector3.new(6, 1.2, 6),
			Position = base + Vector3.new(0, h + 0.6, 0),
		})
		fire(brazier, 8)
		CollectionService:AddTag(brazier, "ChaosAmbientFx")
	end
	-- Islotes flotantes con cristales, más lejos.
	for i = 1, 8 do
		local angle = math.rad(i * 45 + 20)
		local radius = rng:NextNumber(180, 230)
		local model = Instance.new("Model")
		model.Name = "FloatingIsland"
		local top = center + Vector3.new(math.cos(angle) * radius, rng:NextNumber(10, 70), math.sin(angle) * radius)
		local size = rng:NextNumber(14, 26)
		prop(model, {
			Name = "IslandTop",
			Material = Enum.Material.Grass,
			Color = PALETTE.grass,
			Size = Vector3.new(size, 3, size),
			Position = top,
		})
		prop(model, {
			Name = "IslandRock",
			Material = Enum.Material.Slate,
			Color = PALETTE.rock,
			Size = Vector3.new(size * 0.8, size * 0.6, size * 0.8),
			CFrame = CFrame.new(top - Vector3.new(0, size * 0.3 + 1.5, 0)) * CFrame.Angles(0, math.rad(30), 0),
		})
		prop(model, {
			Name = "IslandTip",
			Material = Enum.Material.Slate,
			Color = PALETTE.rockDark,
			Size = Vector3.new(size * 0.4, size * 0.5, size * 0.4),
			CFrame = CFrame.new(top - Vector3.new(0, size * 0.75 + 1.5, 0)) * CFrame.Angles(0, math.rad(10), 0),
		})
		crystal(model, top + Vector3.new(0, 1.5, 0), if i % 2 == 0 then PALETTE.blue else PALETTE.purple, 1.8)
		model.Parent = parent
		CollectionService:AddTag(model, "ChaosBob")
	end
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
	underside(island, Vector3.new(356, 0, 0), 200, 200)
	underside(island, Vector3.new(556, 0, 0), 200, 200)
	lavaSea(folder("LavaSea"))
	hub(folder("Hub"))
	zoneGates(folder("ZoneGates"))
	arenaRing(folder("Arena"))

	decor.Parent = Workspace
end

return WorldDressing
