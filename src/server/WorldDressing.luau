--!strict
-- WorldDressing: ambiente y decoración de Torres del Caos, construidos al arrancar el servidor.
--   · Iluminación: atardecer cálido, sombras, atmósfera con profundidad, nubes, viento y bloom.
--   · Isla flotante: el hub y las zonas flotan sobre un mar de lava con roca escalonada debajo.
--   · Hub: plaza volcánica con foso de lava, puentes y calzada con braseros, caldera, volcanes y
--     montañas de terreno, y la "Torre del Caos" (el monumento del juego) junto al minijuego.
--   · Arena: dentro del cráter de un volcán, lejos del hub (paredes de terreno, lago y coladas de lava).
-- Solo decora: nada de esto cambia la jugabilidad (no tapa caminos ni la zona de construcción).
-- Es idempotente: si ya existe la carpeta Decor, la rehace. Los movimientos (girar, flotar) y las
-- explosiones ambientales los hace cada cliente (Effects) con las etiquetas que se ponen aquí.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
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
	green = Color3.fromRGB(70, 220, 110),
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
	if props.Shape then
		p.Shape = props.Shape -- antes que el tamaño: cambiar la forma puede tocar el tamaño
	end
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
	atmosphere.Color = Color3.fromRGB(255, 168, 128)
	atmosphere.Decay = Color3.fromRGB(140, 58, 104)
	atmosphere.Glare = 0.5
	atmosphere.Haze = 1.4

	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or effect("BloomEffect", "Bloom")
	bloom.Intensity = 0.7
	bloom.Size = 30
	bloom.Threshold = 1.1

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
	-- Ascuas que suben del mar de lava cerca de la isla y de la arena.
	for _, spot in
		{
			Vector3.new(0, y + 2, 0),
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

-- ===== Hub: plaza volcánica =====
-- El hub es una plaza de piedra sobre roca volcánica agrietada, rodeada de volcanes y montañas (abierta solo
-- al este, hacia las zonas). Todo sale de la plaza en cuatro ejes, cada uno con su color pintado en el
-- suelo de la plaza para que se vea adónde lleva:
--   oeste (morado) → entrada del minijuego y Torre del Caos · este (verde) → calzada a las zonas
--   norte (dorado) → tablón del ranking semanal (SocialService) · sur (naranja) → la caldera de lava

local PLAZA_RADIUS = 20
local MOAT_RADIUS = 25
local GROUND_TOP = 0 -- cara de arriba del Baseplate

type Axis = { dir: Vector3, color: Color3, reach: number }

-- reach: hasta dónde llega el puente que sale de la plaza (el este sigue como calzada).
local AXES: { Axis } = {
	{ dir = Vector3.new(-1, 0, 0), color = PALETTE.purple, reach = 31 },
	{ dir = Vector3.new(0, 0, -1), color = PALETTE.yellow, reach = 36 },
	{ dir = Vector3.new(0, 0, 1), color = PALETTE.orange, reach = 37 },
	{ dir = Vector3.new(1, 0, 0), color = PALETTE.green, reach = 0 },
}

-- ===== Suelo de terreno =====
-- El suelo plano de piezas (Baseplate y el del Bosque) se ve de plástico. Debajo se rellena terreno:
-- pizarra oscura con grietas de lava en el hub y hierba en el Bosque. La pieza se vuelve invisible pero sigue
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
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, Color3.fromRGB(66, 132, 58))
	terrainUnder(Workspace:FindFirstChild("Baseplate") :: BasePart?, Enum.Material.Slate)
	local zones = Workspace:FindFirstChild("Zones")
	local bosque = zones and zones:FindFirstChild("Bosque")
	terrainUnder(bosque and bosque:FindFirstChild("Floor") :: BasePart?, Enum.Material.LeafyGrass)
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
	light.Brightness = 3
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
		pad.Color = PALETTE.purple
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
local function firePost(parent: Instance, base: Vector3, height: number, size: number)
	part(parent, {
		Name = "BrazierPost",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
		Size = Vector3.new(size * 0.4, height, size * 0.4),
		Position = base + Vector3.new(0, height / 2, 0),
	})
	part(parent, {
		Name = "BrazierBowl",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rock,
		Size = Vector3.new(size, size * 0.35, size),
		Position = base + Vector3.new(0, height + size * 0.17, 0),
	})
	local coals = prop(parent, {
		Name = "BrazierCoals",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Size = Vector3.new(size * 0.8, size * 0.15, size * 0.8),
		Position = base + Vector3.new(0, height + size * 0.38, 0),
		CastShadow = false,
	})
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
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
	})
end

-- Puente de piedra sobre el foso, con una línea del color de su destino.
local function bridge(parent: Instance, axis: Axis)
	local from, to = PLAZA_RADIUS - 1, axis.reach
	local length = to - from
	local middle = axis.dir * ((from + to) / 2)
	local frame = CFrame.lookAt(middle, middle + axis.dir)
	part(parent, {
		Name = "Bridge",
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(78, 66, 82),
		Size = Vector3.new(10, 0.6, length),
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
			CFrame = frame * CFrame.new(side * 5.4, 0.45, 0),
		})
		local post = frame * CFrame.new(side * 5.4, 0, -length / 2 + 0.6)
		part(parent, {
			Name = "BridgePost",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rock,
			Size = Vector3.new(1.4, 4, 1.4),
			CFrame = post + Vector3.new(0, 2, 0),
		})
		prop(parent, {
			Name = "BridgeGem",
			Material = Enum.Material.Neon,
			Color = axis.color,
			Size = Vector3.new(1, 1, 1),
			CFrame = (post + Vector3.new(0, 4.7, 0)) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
			CastShadow = false,
		})
	end
end

-- Calzada hacia las zonas: piedra con bordes de neón, canales de lava a los lados y braseros.
local function causeway(parent: Instance, fromX: number, toX: number)
	local length = toX - fromX
	local centerX = (fromX + toX) / 2
	part(parent, {
		Name = "Causeway",
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(78, 66, 82),
		Size = Vector3.new(length, 0.6, 12),
		Position = Vector3.new(centerX, 0.3, 0),
	})
	for _, side in { -1, 1 } do
		prop(parent, {
			Name = "CausewayEdge",
			Material = Enum.Material.Neon,
			Color = PALETTE.green,
			Transparency = 0.2,
			Size = Vector3.new(length, 0.1, 0.4),
			Position = Vector3.new(centerX, 0.62, side * 5.4),
			CastShadow = false,
		})
		prop(parent, {
			Name = "CausewayCurb",
			Material = Enum.Material.Basalt,
			Color = PALETTE.rockDark,
			Size = Vector3.new(length, 1, 1),
			Position = Vector3.new(centerX, 0.5, side * 6.5),
		})
		-- Canal de lava en tramos (cada tramo puede tener su explosión ambiental).
		local segments = 4
		local segmentLength = length / segments
		for s = 1, segments do
			local x = fromX + (s - 0.5) * segmentLength
			local channel = prop(parent, {
				Name = "LavaChannel",
				Material = Enum.Material.Neon,
				Color = PALETTE.lava,
				Size = Vector3.new(segmentLength, 0.3, 3),
				Position = Vector3.new(x, 0.12, side * 9.5),
				CastShadow = false,
			})
			prop(parent, {
				Name = "LavaChannelCrust",
				Material = Enum.Material.CrackedLava,
				Color = Color3.fromRGB(255, 130, 60),
				Transparency = 0.45,
				Size = Vector3.new(segmentLength, 0.3, 2.8),
				Position = Vector3.new(x, 0.16, side * 9.5),
				CastShadow = false,
			})
			embers(channel, 4, Enum.NormalId.Top)
			CollectionService:AddTag(channel, "ChaosAmbientFx")
		end
		for x = 40, toX - 15, 40 do
			firePost(parent, Vector3.new(x, 0, side * 12.5), 5, 2.4)
		end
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
local function caldera(parent: Instance, center: Vector3)
	disc(parent, center + Vector3.new(0, 0.1, 0), 10.5, 0.3, {
		Name = "CalderaRim",
		Material = Enum.Material.Basalt,
		Color = PALETTE.rockDark,
	})
	local pool = disc(parent, center + Vector3.new(0, 0.18, 0), 9, 0.3, {
		Name = "CalderaLava",
		Material = Enum.Material.Neon,
		Color = PALETTE.lava,
	})
	disc(parent, center + Vector3.new(0, 0.22, 0), 8.7, 0.3, {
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
	light.Brightness = 2.5
	light.Shadows = false
	light.Parent = pool
	-- Rocas alrededor, con un hueco hacia la plaza (norte) para verla al llegar.
	for i = 0, 11 do
		if i ~= 9 then
			local angle = math.rad(i * 30)
			local s = rng:NextNumber(4, 7)
			rock(
				parent,
				center + Vector3.new(math.cos(angle) * 11.5, s * 0.3, math.sin(angle) * 11.5),
				Vector3.new(s * 1.2, s, s)
			)
		end
	end
	crystal(parent, center + Vector3.new(-8, 0, 13), PALETTE.purple, 1.4)
	crystal(parent, center + Vector3.new(9, 0, 12), PALETTE.blue, 1.2)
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

-- ===== Vida en la plaza =====
-- La plaza estaba vacía: suelo, rayas y el spawn. Aquí se le pone un emblema que flota sobre el spawn,
-- jardineras con cristales y bancos entre las rayas, estandartes en las cuatro salidas, guirnaldas de
-- farolillos entre los monumentos, farolillos que flotan sobre el foso y cuatro puestos de mercado.
-- Nada se pone en el spawn (radio 9.5), en las rayas de los ejes ni en los puentes: se camina igual.

-- Emblema del Caos: un cristal que gira y sube y baja sobre el spawn, con dos anillos y luz.
local function chaosEmblem(parent: Instance)
	local center = Vector3.new(0, 17, 0)
	local core = prop(parent, {
		Name = "EmblemCore",
		Material = Enum.Material.Neon,
		Color = PALETTE.orange,
		Size = Vector3.new(3.2, 3.2, 3.2),
		CFrame = CFrame.new(center) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		CastShadow = false,
	})
	core:SetAttribute("SpinSpeed", 50)
	CollectionService:AddTag(core, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = PALETTE.orange
	light.Range = 28
	light.Brightness = 1.6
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
			Size = Vector3.new(0.8, 1.6, 0.8),
			CFrame = CFrame.new(center + Vector3.new(math.cos(angle) * 4.5, 0, math.sin(angle) * 4.5))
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
		Transparency = 0.85,
		Size = Vector3.new(15, 1.2, 1.2),
		CFrame = CFrame.new(0, 8.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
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
			local lantern = prop(parent, {
				Name = "Lantern",
				Material = Enum.Material.Neon,
				Color = LANTERN_COLORS[(i % #LANTERN_COLORS) + 1],
				Size = Vector3.new(0.7, 0.9, 0.7),
				Position = point - Vector3.new(0, 0.55, 0),
				CastShadow = false,
			})
			if i % 4 == 0 then
				local light = Instance.new("PointLight")
				light.Color = lantern.Color
				light.Range = 10
				light.Brightness = 0.8
				light.Shadows = false
				light.Parent = lantern
			end
		end
		previous = point
	end
end

-- Farolillo que flota (sube y baja) sobre el foso de lava.
local function floatingLantern(parent: Instance, position: Vector3, color: Color3)
	local model = Instance.new("Model")
	model.Name = "FloatingLantern"
	local body = prop(model, {
		Name = "Body",
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(1.2, 1.6, 1.2),
		Position = position,
		CastShadow = false,
	})
	prop(model, {
		Name = "Cap",
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(50, 40, 46),
		Size = Vector3.new(1.4, 0.3, 1.4),
		Position = position + Vector3.new(0, 0.95, 0),
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 9
	light.Brightness = 0.9
	light.Shadows = false
	light.Parent = body
	model.PrimaryPart = body
	model.Parent = parent
	CollectionService:AddTag(model, "ChaosBob")
end

-- Puesto de mercado: mostrador, toldo de rayas, cartel y mercancía.
type StallGoods = "potions" | "crystals" | "eggs" | "forge"
-- Tendero de cada puesto: nombre, colores de la ropa y del sombrero.
-- stylua: ignore
local KEEPERS: { [string]: { name: string, icon: string, robe: Color3, hat: Color3 } } = {
	potions = { name = "Zara la Alquimista", icon = "🧙", robe = Color3.fromRGB(110, 50, 170), hat = PALETTE.purple },
	crystals = { name = "Cuarzo el Joyero", icon = "💎", robe = Color3.fromRGB(30, 90, 150), hat = PALETTE.blue },
	forge = { name = "Brasa la Herrera", icon = "⚒️", robe = Color3.fromRGB(120, 60, 30), hat = PALETTE.orange },
	eggs = { name = "Nido el Criador", icon = "🥚", robe = Color3.fromRGB(150, 120, 40), hat = PALETTE.yellow },
}
local KEEPER_IDLE = "rbxassetid://507766388"

-- Cartel flotante con el icono y el nombre (se ve desde lejos para encontrar el puesto).
local function floatingLabel(
	parent: BasePart,
	text: string,
	color: Color3,
	offset: Vector3,
	size: Vector2,
	far: number
)
	local gui = Instance.new("BillboardGui")
	gui.Name = "StallLabel"
	gui.Size = UDim2.fromOffset(size.X, size.Y)
	gui.StudsOffsetWorldSpace = offset
	gui.MaxDistance = far
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = color:Lerp(Color3.new(0, 0, 0), 0.6)
	stroke.Parent = label
	label.Parent = gui
	gui.Parent = parent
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
		floatingLabel(head, `{info.icon} {info.name}`, info.hat, Vector3.new(0, 2.6, 0), Vector2.new(200, 30), 45)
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

-- Escaparate: pedestal con el objeto estrella del puesto girando y brillando encima.
local function showcase(parent: Instance, face: CFrame, color: Color3, goods: StallGoods)
	local base = face * CFrame.new(5.4, 0, -2.4)
	part(parent, {
		Name = "ShowcasePedestal",
		Material = Enum.Material.Slate,
		Color = PALETTE.rockLight,
		Size = Vector3.new(1.8, 2.4, 1.8),
		CFrame = base * CFrame.new(0, 1.2, 0),
	})
	prop(parent, {
		Name = "ShowcaseRim",
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(2, 0.2, 2),
		CFrame = base * CFrame.new(0, 2.45, 0),
		CastShadow = false,
	})
	local center = base * CFrame.new(0, 4.4, 0)
	local item
	if goods == "potions" then
		item = prop(parent, {
			Name = "ShowcasePotion",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Neon,
			Color = color,
			Size = Vector3.one * 1.8,
			CFrame = center,
			CastShadow = false,
		})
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
	item:SetAttribute("SpinSpeed", 60)
	CollectionService:AddTag(item, "ChaosSpin")
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 10
	light.Brightness = 2
	light.Shadows = false
	light.Parent = item
	emitter(item, {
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

local function stall(parent: Instance, base: Vector3, title: string, color: Color3, goods: StallGoods)
	local face = CFrame.lookAt(base, Vector3.new(0, base.Y, 0)) -- el frente mira a la plaza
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
	-- Cartel con el nombre.
	local sign = prop(parent, {
		Name = "StallSign",
		Material = Enum.Material.WoodPlanks,
		Color = Color3.fromRGB(70, 46, 32),
		Size = Vector3.new(6, 1.4, 0.3),
		CFrame = face * CFrame.new(0, 6.3, -1.4),
	})
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = title
	label.TextColor3 = Color3.fromRGB(255, 236, 200)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Color3.fromRGB(30, 18, 12)
	stroke.Parent = label
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.12, 0)
	pad.PaddingBottom = UDim.new(0.12, 0)
	pad.Parent = label
	label.Parent = gui
	gui.Parent = sign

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
				prop(parent, {
					Name = "PotionNeck",
					Material = Enum.Material.Glass,
					Color = Color3.fromRGB(220, 230, 240),
					Size = Vector3.new(0.25, 0.5, 0.25),
					Position = bottle.Position + Vector3.new(0, 0.6, 0),
				})
			end
		elseif goods == "crystals" then
			crystal(parent, spot, if i == 0 then PALETTE.blue else PALETTE.purple, 0.45)
		elseif goods == "eggs" then
			prop(parent, {
				Name = "DisplayEgg",
				Material = Enum.Material.SmoothPlastic,
				Color = LANTERN_COLORS[i + 2],
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(1.2, 1.2, 1.2),
				Position = spot + Vector3.new(0, 0.6, 0),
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
	local lamp = prop(parent, {
		Name = "StallLamp",
		Material = Enum.Material.Neon,
		Color = PALETTE.yellow,
		Size = Vector3.new(0.6, 0.8, 0.6),
		CFrame = face * CFrame.new(0, 7, 0.5),
		CastShadow = false,
	})
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 200, 130)
	light.Range = 14
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = lamp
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
	-- Tendero, escaparate, alfombra y cartel flotante (para encontrar el puesto desde lejos).
	showcase(parent, face, color, goods)
	stallRug(parent, face, color)
	local info = KEEPERS[goods]
	if info then
		local text = `{info.icon} {string.upper(title)}`
		floatingLabel(sign, text, color, Vector3.new(0, 4.2, 0), Vector2.new(260, 54), 160)
	end
	task.spawn(keeper, parent, face, goods)
end

local function plazaLife(parent: Instance)
	chaosEmblem(parent)
	-- Jardineras en las diagonales de la plaza y bancos a los lados (entre las rayas de los ejes).
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
		planter(parent, direction * 14.5 + Vector3.new(0, 0.8, 0), if i % 2 == 0 then PALETTE.purple else PALETTE.blue)
		for _, offset in { -16, 16 } do
			local a = angle + math.rad(offset)
			bench(parent, Vector3.new(math.cos(a), 0, math.sin(a)) * 17.5 + Vector3.new(0, 0.8, 0))
		end
	end
	-- Estandartes a los dos lados de cada salida, en el borde de la plaza.
	for _, axis in AXES do
		local side = Vector3.new(-axis.dir.Z, 0, axis.dir.X)
		for _, s in { -1, 1 } do
			banner(parent, axis.dir * 18.6 + side * s * 6.2 + Vector3.new(0, 0.8, 0), axis.color)
		end
	end
	-- Guirnaldas de farolillos de monumento a monumento (pasan por encima de las salidas).
	for i = 0, 3 do
		local a1, a2 = math.rad(45 + i * 90), math.rad(135 + i * 90)
		local p1 = Vector3.new(math.cos(a1) * 33, 15.5, math.sin(a1) * 33)
		local p2 = Vector3.new(math.cos(a2) * 33, 15.5, math.sin(a2) * 33)
		garland(parent, p1, p2, 4)
	end
	-- Farolillos flotando sobre el foso.
	for i = 0, 11 do
		local angle = math.rad(i * 30 + 15)
		floatingLantern(
			parent,
			Vector3.new(math.cos(angle) * 22.5, 6 + (i % 3) * 1.5, math.sin(angle) * 22.5),
			LANTERN_COLORS[(i % #LANTERN_COLORS) + 1]
		)
	end
	-- Puestos de mercado al otro lado del foso, entre los monumentos y la caldera o el tablón.
	local stalls: { { degrees: number, title: string, color: Color3, goods: StallGoods } } = {
		{ degrees = 58, title = "Pociones", color = PALETTE.purple, goods = "potions" },
		{ degrees = 122, title = "Cristales", color = PALETTE.blue, goods = "crystals" },
		{ degrees = 248, title = "Forja", color = PALETTE.orange, goods = "forge" },
		{ degrees = 292, title = "Huevos", color = PALETTE.yellow, goods = "eggs" },
	}
	for _, s in stalls do
		local angle = math.rad(s.degrees)
		stall(parent, Vector3.new(math.cos(angle) * 40, 0, math.sin(angle) * 40), s.title, s.color, s.goods)
	end
end
local function hub(parent: Instance)
	plaza(parent)
	plazaLife(parent)
	for _, axis in AXES do
		if axis.reach > 0 then
			bridge(parent, axis)
		end
	end
	causeway(parent, PLAZA_RADIUS - 1, 255)
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		monument(
			parent,
			Vector3.new(math.cos(angle) * 33, 0, math.sin(angle) * 33),
			if i % 2 == 0 then PALETTE.orange else PALETTE.purple
		)
	end
	caldera(parent, Vector3.new(0, 0, 49))
	lobbyGate(parent, Vector3.new(-40, 0, 0))
	chaosSpire(parent, Vector3.new(-100, 0, 0))

	-- Volcanes de fondo a los lados de la Torre del Caos y montañas que cierran el hub
	-- (abierto al este, hacia las zonas).
	backdropVolcano(parent, Vector3.new(-176, 0, -156), 58, 96)
	backdropVolcano(parent, Vector3.new(-176, 0, 156), 50, 80)
	local edge = 212
	for t = -edge, edge, 32 do
		mountain(Vector3.new(t, 0, -edge), rng:NextNumber(28, 44))
		mountain(Vector3.new(t, 0, edge), rng:NextNumber(28, 44))
		mountain(Vector3.new(-edge, 0, t), rng:NextNumber(28, 44))
		-- Al este, más pequeñas y más dentro: sin invadir el Bosque (empieza en x = 256).
		if math.abs(t) >= 130 then
			mountain(Vector3.new(196, 0, t), rng:NextNumber(20, 28))
		end
	end

	-- Grietas de lava que salen de la plaza hacia las montañas, entre los ejes.
	for _, degrees in { 25, 58, 122, 152, 208, 238, 302, 332 } do
		local angle = math.rad(degrees + rng:NextNumber(-6, 6))
		lavaCrack(Vector3.new(math.cos(angle) * 46, 0, math.sin(angle) * 46), angle, rng:NextInteger(7, 11))
	end

	-- Grupos de rocas y cristales al pie de las montañas (no en la entrada de las zonas, al este).
	for i = 0, 13 do
		local angle = math.rad(i * (360 / 14) + rng:NextNumber(-8, 8))
		local degrees = math.deg(angle) % 360
		if degrees > 40 and degrees < 320 then
			local radius = rng:NextNumber(150, 180)
			local x = math.clamp(math.cos(angle) * radius, -196, 196)
			local z = math.clamp(math.sin(angle) * radius, -196, 196)
			for _ = 1, 3 do
				local s = rng:NextNumber(3, 8)
				local offset = Vector3.new(rng:NextNumber(-8, 8), s * 0.3, rng:NextNumber(-8, 8))
				rock(parent, Vector3.new(x, 0, z) + offset, Vector3.new(s * rng:NextNumber(0.9, 1.4), s, s))
			end
			crystal(
				parent,
				Vector3.new(x + rng:NextNumber(-6, 6), 0, z + rng:NextNumber(-6, 6)),
				if i % 2 == 0 then PALETTE.blue else PALETTE.purple,
				rng:NextNumber(1, 1.8)
			)
		end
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

-- ===== Zonas: Bosque y Volcán =====
-- Las dos zonas desbloqueables eran un suelo plano con cuatro cosas. Aquí se les da relieve (colinas de
-- terreno en los bordes), un camino, árboles grandes, un estanque, flores, setas y luciérnagas en el
-- Bosque; y en el Volcán un volcán pequeño, ríos de lava, agujas de basalto, cristales, fumarolas y
-- ceniza. El centro (el camino, z entre -14 y 14), las entradas y los pedestales de los huevos se dejan
-- libres: todo se puede seguir recorriendo igual.

local ZONE_CLEAR = {
	{ x = 345, z = -55, r = 15 }, -- huevo del Bosque
	{ x = 520, z = -40, r = 15 }, -- huevo de Lava
	{ x = 520, z = 40, r = 15 }, -- huevo de la Tormenta
	{ x = 256, z = 0, r = 24 }, -- entrada del Bosque (cartel)
	{ x = 456, z = 0, r = 24 }, -- entrada del Volcán (cartel)
	{ x = 395, z = 40, r = 14 }, -- estanque
}
local PATH_HALF = 14
-- Puntos de los ríos de lava: nada (colinas, agujas, setas) se pone encima.
local riverPoints: { Vector2 } = {}
local ZONE_SURFACE = GROUND_TOP - 0.5 -- altura a la que se ve la superficie del terreno

local function zoneClear(x: number, z: number, margin: number): boolean
	if math.abs(z) < PATH_HALF + margin then
		return false
	end
	for _, spot in ZONE_CLEAR do
		if Vector2.new(x - spot.x, z - spot.z).Magnitude < spot.r + margin then
			return false
		end
	end
	for _, point in riverPoints do
		if Vector2.new(x - point.X, z - point.Y).Magnitude < 6 + margin then
			return false
		end
	end
	return true
end

-- Colinas de terreno a lo largo de los dos bordes de una zona (medio enterradas: se ven como lomas).
local function zoneHills(minX: number, maxX: number, count: number, materials: { Enum.Material })
	local placed = 0
	local tries = 0
	while placed < count and tries < count * 12 do
		tries += 1
		local radius = rng:NextNumber(9, 17)
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local x = rng:NextNumber(minX + 8, maxX - 8)
		local z = side * rng:NextNumber(60, 96 - radius * 0.3)
		if zoneClear(x, z, radius * 0.5) then
			placed += 1
			Workspace.Terrain:FillBall(
				Vector3.new(x, ZONE_SURFACE - radius * rng:NextNumber(0.4, 0.6), z),
				radius,
				materials[rng:NextInteger(1, #materials)]
			)
		end
	end
end

-- Partícula flotante (luciérnagas, hojas, ceniza): una pieza invisible con un emisor.
local function floater(parent: Instance, center: Vector3, size: Vector3, props: { [string]: any })
	local holder = prop(parent, {
		Name = "Ambient",
		Transparency = 1,
		Size = size,
		Position = center,
	})
	props.Texture = props.Texture or "rbxasset://textures/particles/sparkles_main.dds"
	emitter(holder, props)
	return holder
end

-- Árbol grande: tronco de madera con raíces y copa de terreno (bolas solapadas de hoja).
local function bigTree(parent: Instance, base: Vector3, scale: number, canopy: Enum.Material)
	local height = 13 * scale
	local lean = CFrame.Angles(math.rad(rng:NextNumber(-5, 5)), 0, math.rad(rng:NextNumber(-5, 5)))
	local trunkCf = CFrame.new(base) * lean * CFrame.new(0, height / 2, 0)
	part(parent, {
		Name = "Trunk",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(104, 70, 44),
		Size = Vector3.new(height, 2.6 * scale, 2.6 * scale),
		CFrame = trunkCf * CFrame.Angles(0, 0, math.rad(90)),
	})
	for i = 0, 3 do
		local angle = math.rad(i * 90 + rng:NextNumber(0, 40))
		prop(parent, {
			Name = "Root",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(90, 60, 38),
			Size = Vector3.new(4 * scale, 0.9 * scale, 0.9 * scale),
			CFrame = CFrame.new(base + Vector3.new(math.cos(angle), 0, math.sin(angle)) * 1.4 * scale)
				* CFrame.Angles(0, -angle, math.rad(-28)),
		})
	end
	local top = (CFrame.new(base) * lean * CFrame.new(0, height, 0)).Position
	local terrain = Workspace.Terrain
	terrain:FillBall(top + Vector3.new(0, 1.5 * scale, 0), 6 * scale, canopy)
	for i = 1, 4 do
		local angle = i / 4 * math.pi * 2 + rng:NextNumber(0, 1)
		terrain:FillBall(
			top + Vector3.new(math.cos(angle) * 4 * scale, rng:NextNumber(-1, 1) * scale, math.sin(angle) * 4 * scale),
			rng:NextNumber(3.5, 4.5) * scale,
			canopy
		)
	end
	-- Hojas que caen de la copa.
	floater(parent, top, Vector3.new(8, 1, 8) * scale, {
		Color = ColorSequence.new(Color3.fromRGB(150, 210, 90), Color3.fromRGB(240, 190, 70)),
		Size = NumberSequence.new(0.35),
		Rate = 1.5,
		Lifetime = NumberRange.new(5, 7),
		Speed = NumberRange.new(0.5, 1),
		Acceleration = Vector3.new(0.6, -1.6, 0.3),
		RotSpeed = NumberRange.new(-90, 90),
		SpreadAngle = Vector2.new(180, 180),
	})
end

-- Pino: tronco y pisos de copa cada vez más estrechos.
local function pine(parent: Instance, base: Vector3, scale: number)
	local height = 7 * scale
	part(parent, {
		Name = "Trunk",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Wood,
		Color = Color3.fromRGB(92, 62, 40),
		Size = Vector3.new(height, 1.6 * scale, 1.6 * scale),
		CFrame = CFrame.new(base + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
	})
	for i = 0, 3 do
		Workspace.Terrain:FillCylinder(
			CFrame.new(base + Vector3.new(0, height - 1 + i * 3.2 * scale, 0)),
			3.4 * scale,
			(5.2 - i * 1.2) * scale,
			Enum.Material.Grass
		)
	end
end

-- Seta: pie blanco y sombrero; las azules brillan de noche.
local function mushroom(parent: Instance, base: Vector3, scale: number, glowing: boolean)
	prop(parent, {
		Name = "MushroomStem",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(245, 235, 215),
		Size = Vector3.new(1.6 * scale, 0.7 * scale, 0.7 * scale),
		CFrame = CFrame.new(base + Vector3.new(0, 0.8 * scale, 0)) * CFrame.Angles(0, 0, math.rad(90)),
	})
	local cap = prop(parent, {
		Name = "MushroomCap",
		Shape = Enum.PartType.Ball,
		Material = if glowing then Enum.Material.Neon else Enum.Material.SmoothPlastic,
		Color = if glowing then Color3.fromRGB(90, 200, 255) else Color3.fromRGB(225, 60, 60),
		Size = Vector3.one * 2 * scale,
		Position = base + Vector3.new(0, 1.7 * scale, 0),
	})
	if glowing then
		local light = Instance.new("PointLight")
		light.Color = cap.Color
		light.Range = 10
		light.Brightness = 1
		light.Shadows = false
		light.Parent = cap
	else
		for i = 0, 2 do
			local angle = i / 3 * math.pi * 2
			prop(parent, {
				Name = "MushroomDot",
				Shape = Enum.PartType.Ball,
				Material = Enum.Material.SmoothPlastic,
				Color = Color3.new(1, 1, 1),
				Size = Vector3.one * 0.5 * scale,
				Position = cap.Position + Vector3.new(math.cos(angle) * 0.6, 0.65, math.sin(angle) * 0.6) * scale,
			})
		end
	end
end

local FLOWER_COLORS = {
	Color3.fromRGB(255, 220, 80),
	Color3.fromRGB(255, 130, 190),
	Color3.fromRGB(250, 250, 255),
	Color3.fromRGB(180, 120, 255),
	Color3.fromRGB(255, 150, 70),
}

local function flowerPatch(parent: Instance, center: Vector3)
	local color = FLOWER_COLORS[rng:NextInteger(1, #FLOWER_COLORS)]
	for _ = 1, rng:NextInteger(4, 7) do
		local spot = center + Vector3.new(rng:NextNumber(-2.5, 2.5), 0, rng:NextNumber(-2.5, 2.5))
		prop(parent, {
			Name = "Stem",
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(70, 150, 60),
			Size = Vector3.new(0.15, 1, 0.15),
			Position = spot + Vector3.new(0, 0.5, 0),
			CastShadow = false,
		})
		prop(parent, {
			Name = "Flower",
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.SmoothPlastic,
			Color = color,
			Size = Vector3.one * 0.6,
			Position = spot + Vector3.new(0, 1.1, 0),
			CastShadow = false,
		})
	end
end

local function pond(parent: Instance, center: Vector3, radius: number)
	local terrain = Workspace.Terrain
	-- Orilla de arena, hueco y agua.
	local shore = CFrame.new(center.X, GROUND_Y + 2, center.Z)
	terrain:FillCylinder(shore, GROUND_DEPTH - 2, radius + 3, Enum.Material.Sand)
	-- El terreno va en celdas de 4 studs: el agua ocupa la celda entera de -4 a 0 (si no, se queda en aire).
	terrain:FillCylinder(CFrame.new(center.X, GROUND_TOP + 2, center.Z), 4, radius, Enum.Material.Air)
	terrain:FillCylinder(CFrame.new(center.X, GROUND_TOP - 2, center.Z), 4, radius, Enum.Material.Water)
	-- Nenúfares y juncos.
	for i = 1, 5 do
		local angle = i / 5 * math.pi * 2 + rng:NextNumber(0, 0.8)
		local distance = rng:NextNumber(2, radius - 2)
		local x, z = center.X + math.cos(angle) * distance, center.Z + math.sin(angle) * distance
		disc(
			parent,
			Vector3.new(x, GROUND_TOP - 0.3, z),
			rng:NextNumber(0.8, 1.3),
			0.1,
			{ Name = "LilyPad", Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(70, 160, 70) }
		)
	end
	for i = 1, 9 do
		local angle = i / 9 * math.pi * 2 + rng:NextNumber(0, 0.4)
		local x, z = center.X + math.cos(angle) * (radius + 1), center.Z + math.sin(angle) * (radius + 1)
		local spot = Vector3.new(x, ZONE_SURFACE, z)
		local tall = rng:NextNumber(2.5, 4)
		prop(parent, {
			Name = "Reed",
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(90, 140, 60),
			Size = Vector3.new(0.25, tall, 0.25),
			CFrame = CFrame.new(spot + Vector3.new(0, tall / 2, 0))
				* CFrame.Angles(math.rad(rng:NextNumber(-8, 8)), 0, 0),
		})
		prop(parent, {
			Name = "Cattail",
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(110, 70, 40),
			Size = Vector3.new(0.9, 0.4, 0.4),
			CFrame = CFrame.new(spot + Vector3.new(0, tall, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		})
	end
end

local function forestZone(parent: Instance)
	local zones = Workspace:FindFirstChild("Zones")
	local bosque = zones and zones:FindFirstChild("Bosque")
	if bosque == nil then
		return
	end
	local terrain = Workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(46, 112, 52))
	terrain:SetMaterialColor(Enum.Material.Ground, Color3.fromRGB(122, 92, 62))
	terrain:SetMaterialColor(Enum.Material.Sand, Color3.fromRGB(196, 176, 130))
	-- El suelo de piezas deja de pisarse: se camina sobre el terreno (así el estanque tiene hondo).
	local floor = bosque:FindFirstChild("Floor")
	if floor and floor:IsA("BasePart") then
		floor.CanCollide = false
	end
	-- Los arbolitos de antes se esconden (siguen en el proyecto); en su lugar, árboles grandes.
	for _, child in bosque:GetChildren() do
		if string.sub(child.Name, 1, 4) == "Tree" then
			for _, piece in child:GetDescendants() do
				if piece:IsA("BasePart") then
					piece.Transparency = 1
					piece.CanCollide = false
				end
			end
		end
	end

	-- Camino de tierra de entrada a salida, con piedras en los bordes.
	terrain:FillBlock(CFrame.new(356, GROUND_Y, 0), Vector3.new(200, GROUND_DEPTH, 9), Enum.Material.Ground)
	for x = 262, 450, 7 do
		for _, side in { -1, 1 } do
			if rng:NextNumber() < 0.6 then
				local spot = Vector3.new(x + rng:NextNumber(-2, 2), 0.2, side * rng:NextNumber(5.5, 7))
				rock(parent, spot, Vector3.new(1.4, 0.8, 1.2))
			end
		end
	end

	zoneHills(262, 452, 16, { Enum.Material.LeafyGrass, Enum.Material.Grass, Enum.Material.LeafyGrass })
	pond(parent, Vector3.new(395, 0, 40), 10)

	local trees = {
		{ 300, -50, 1.1 },
		{ 330, 64, 1.2 },
		{ 382, -34, 1 },
		{ 420, 72, 1.25 },
		{ 410, -72, 1.15 },
		{ 436, 40, 0.95 },
		{ 286, 76, 1 },
		{ 362, 86, 1.1 },
		{ 442, -40, 1 },
		{ 302, -86, 1.2 },
		{ 376, -84, 1 },
		{ 318, 30, 0.9 },
		{ 448, 86, 1.1 },
		{ 268, -78, 0.95 },
	}
	for i, t in trees do
		local base = Vector3.new(t[1], ZONE_SURFACE, t[2])
		if i % 4 == 0 then
			pine(parent, base, t[3])
		else
			bigTree(parent, base, t[3], if i % 3 == 0 then Enum.Material.Grass else Enum.Material.LeafyGrass)
		end
	end

	-- Arbustos, flores, setas y rocas con musgo por los lados.
	for _ = 1, 26 do
		local x, z = rng:NextNumber(262, 450), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(18, 95)
		if zoneClear(x, z, 2) then
			terrain:FillBall(Vector3.new(x, ZONE_SURFACE - 0.5, z), rng:NextNumber(1.6, 2.6), Enum.Material.LeafyGrass)
		end
	end
	for _ = 1, 22 do
		local x, z = rng:NextNumber(262, 450), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(16, 90)
		if zoneClear(x, z, 3) then
			flowerPatch(parent, Vector3.new(x, ZONE_SURFACE, z))
		end
	end
	for i = 1, 12 do
		local x, z = rng:NextNumber(266, 448), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(18, 92)
		if zoneClear(x, z, 2) then
			mushroom(parent, Vector3.new(x, ZONE_SURFACE, z), rng:NextNumber(0.8, 1.4), i % 3 == 0)
		end
	end
	for _ = 1, 10 do
		local x, z = rng:NextNumber(266, 448), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(20, 92)
		if zoneClear(x, z, 3) then
			local size = Vector3.new(rng:NextNumber(3, 6), rng:NextNumber(2, 4), rng:NextNumber(3, 5))
			local stone = rock(parent, Vector3.new(x, 1, z), size)
			local moss = stone.Position + Vector3.new(0, size.Y * 0.45, 0)
			terrain:FillBall(moss, size.X * 0.4, Enum.Material.LeafyGrass)
		end
	end

	-- Luciérnagas por toda la zona.
	for _ = 1, 8 do
		floater(parent, Vector3.new(rng:NextNumber(270, 445), 4, rng:NextNumber(-90, 90)), Vector3.new(30, 6, 30), {
			Name = "Fireflies",
			Color = ColorSequence.new(Color3.fromRGB(220, 255, 120)),
			LightEmission = 1,
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.5, 0.35),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Rate = 3,
			Lifetime = NumberRange.new(4, 7),
			Speed = NumberRange.new(0.3, 1),
			SpreadAngle = Vector2.new(180, 180),
		})
	end
end

-- Río de lava serpenteante: tramos de neón a ras de suelo con orillas de basalto y ascuas.
local function lavaRiver(parent: Instance, from: Vector2, to: Vector2, width: number)
	local points = { from }
	local steps = 7
	for i = 1, steps - 1 do
		local t = i / steps
		local p = from:Lerp(to, t)
		local normal = Vector2.new(-(to - from).Y, (to - from).X).Unit
		table.insert(points, p + normal * math.sin(t * math.pi * 2.2) * 7)
	end
	table.insert(points, to)
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		table.insert(riverPoints, a)
		table.insert(riverPoints, (a + b) / 2)
		local mid = (a + b) / 2
		local length = (b - a).Magnitude + width * 0.6
		local cf = CFrame.lookAt(Vector3.new(mid.X, 0.12, mid.Y), Vector3.new(b.X, 0.12, b.Y))
		local segment = prop(parent, {
			Name = "LavaRiver",
			Material = Enum.Material.Neon,
			Color = PALETTE.lava,
			Size = Vector3.new(width, 0.25, length),
			CFrame = cf,
			CastShadow = false,
		})
		-- Orillas oscuras de lava enfriándose.
		for _, side in { -1, 1 } do
			prop(parent, {
				Name = "LavaBank",
				Material = Enum.Material.Basalt,
				Color = Color3.fromRGB(34, 26, 30),
				Size = Vector3.new(1.6, 0.6, length),
				CFrame = cf * CFrame.new(side * (width / 2 + 0.6), 0.1, 0),
			})
		end
		if i % 2 == 1 then
			emitter(segment, {
				Texture = "rbxasset://textures/particles/sparkles_main.dds",
				Color = ColorSequence.new(PALETTE.yellow, PALETTE.lava),
				LightEmission = 1,
				Size = NumberSequence.new(0.4, 0),
				Rate = 5,
				Lifetime = NumberRange.new(1, 2),
				Speed = NumberRange.new(2, 5),
				EmissionDirection = Enum.NormalId.Top,
				SpreadAngle = Vector2.new(25, 25),
			})
			local light = Instance.new("PointLight")
			light.Color = PALETTE.orange
			light.Range = 14
			light.Brightness = 1.2
			light.Shadows = false
			light.Parent = segment
		end
	end
end

-- Aguja de basalto: varios prismas inclinados, el central más alto.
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

local function volcanoZone(parent: Instance)
	local zones = Workspace:FindFirstChild("Zones")
	local volcan = zones and zones:FindFirstChild("Volcán")
	if volcan == nil then
		return
	end
	local terrain = Workspace.Terrain
	-- Suelo de terreno de basalto debajo del de piezas (como el hub), con grietas de lava enfriada.
	terrainUnder(volcan:FindFirstChild("Floor") :: BasePart?, Enum.Material.Basalt)
	terrain:FillBlock(CFrame.new(556, GROUND_Y, 0), Vector3.new(200, GROUND_DEPTH, 9), Enum.Material.Rock)
	for _ = 1, 7 do
		local position = Vector3.new(rng:NextNumber(470, 640), GROUND_Y, rng:NextNumber(-90, 90))
		local heading = rng:NextNumber(0, math.pi * 2)
		for _ = 1, 5 do
			heading += rng:NextNumber(-0.5, 0.5)
			local length = rng:NextNumber(8, 14)
			local direction = Vector3.new(math.cos(heading), 0, math.sin(heading))
			local middle = position + direction * (length / 2)
			if math.abs(middle.Z) > 95 or middle.X < 462 or middle.X > 650 then
				break
			end
			local size = Vector3.new(rng:NextNumber(2, 3.5), GROUND_DEPTH, length)
			terrain:FillBlock(CFrame.lookAt(middle, middle + direction), size, Enum.Material.CrackedLava)
			position += direction * length
		end
	end

	-- Un volcán pequeño al fondo, que humea y escupe ascuas, con dos ríos de lava que bajan de él.
	backdropVolcano(parent, Vector3.new(628, 0, 66), 26, 36)
	lavaRiver(parent, Vector2.new(604, 74), Vector2.new(470, 92), 4.5)
	lavaRiver(parent, Vector2.new(622, 40), Vector2.new(566, -92), 4)
	table.insert(riverPoints, Vector2.new(566, -92))
	table.insert(riverPoints, Vector2.new(470, 92))
	zoneHills(462, 650, 14, { Enum.Material.Basalt, Enum.Material.Rock, Enum.Material.Basalt })

	-- Agujas de basalto, cristales de obsidiana y fumarolas por los lados.
	local placed = 0
	for _ = 1, 60 do
		if placed >= 11 then
			break
		end
		local x, z = rng:NextNumber(466, 646), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(22, 94)
		if zoneClear(x, z, 4) and not (x > 596 and z > 36) then
			placed += 1
			spire(parent, Vector3.new(x, 0, z), rng:NextNumber(9, 20))
		end
	end
	for i = 1, 10 do
		local x, z = rng:NextNumber(466, 646), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(18, 94)
		if zoneClear(x, z, 2) then
			local color = if i % 3 == 0 then PALETTE.orange else PALETTE.purple
			crystal(parent, Vector3.new(x, 0, z), color, rng:NextNumber(0.6, 1.1))
		end
	end
	for i = 1, 9 do
		local x, z = rng:NextNumber(466, 646), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(18, 94)
		if zoneClear(x, z, 2) then
			local vent = prop(parent, {
				Name = "Fumarole",
				Material = Enum.Material.Neon,
				Color = PALETTE.lava,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.3, 2.4, 2.4),
				CFrame = CFrame.new(x, 0.1, z) * CFrame.Angles(0, 0, math.rad(90)),
			})
			emitter(vent, {
				Texture = "rbxasset://textures/particles/smoke_main.dds",
				Color = ColorSequence.new(Color3.fromRGB(150, 130, 130), Color3.fromRGB(70, 60, 66)),
				Size = NumberSequence.new(1.5, 6),
				Transparency = NumberSequence.new(0.4, 1),
				Rate = 3,
				Lifetime = NumberRange.new(3, 5),
				Speed = NumberRange.new(3, 6),
				EmissionDirection = Enum.NormalId.Right, -- el cilindro está tumbado: su eje X apunta arriba
				SpreadAngle = Vector2.new(10, 10),
			})
			if i % 3 == 0 then
				fire(vent, 3)
			end
		end
	end
	-- Ceniza que cae sobre toda la zona.
	floater(parent, Vector3.new(556, 50, 0), Vector3.new(190, 1, 190), {
		Name = "Ash",
		Color = ColorSequence.new(Color3.fromRGB(180, 170, 170), Color3.fromRGB(255, 150, 80)),
		LightEmission = 0.3,
		Size = NumberSequence.new(0.3),
		Transparency = NumberSequence.new(0.2, 0.8),
		Rate = 30,
		Lifetime = NumberRange.new(10, 14),
		Speed = NumberRange.new(1, 2),
		Acceleration = Vector3.new(1, -2, 0.5),
		EmissionDirection = Enum.NormalId.Bottom,
	})
end

-- Laderas a los lados y al fondo de las zonas. Las zonas son islas de 200 de ancho con muros invisibles:
-- mirando a los lados se veía el vacío. Dos filas de montañas de terreno (verdes en el Bosque, de
-- basalto en el Volcán) las cierran como un valle. La de dentro empieza justo en el muro (z = ±100).
local function zoneSides()
	local terrain = Workspace.Terrain
	local function ridgeBall(center: Vector3, radius: number, x: number)
		local forest = x < 456
		local material = if forest
			then (if rng:NextNumber() < 0.6 then Enum.Material.LeafyGrass else Enum.Material.Rock)
			else (if rng:NextNumber() < 0.6 then Enum.Material.Basalt else Enum.Material.Slate)
		terrain:FillBall(center, radius, material)
	end
	for _, side in { -1, 1 } do
		for x = 250, 690, 22 do
			-- Fila de dentro: lomas que nacen en el muro.
			local r = rng:NextNumber(20, 30)
			local inner = Vector3.new(x + rng:NextNumber(-6, 6), rng:NextNumber(-0.2, 0.25) * r, side * (100 + r * 0.9))
			ridgeBall(inner, r, x)
			-- Fila de fuera: montañas más altas que tapan el horizonte.
			local big = rng:NextNumber(30, 44)
			local outer =
				Vector3.new(x + rng:NextNumber(-8, 8), rng:NextNumber(0.1, 0.45) * big, side * (130 + big * 0.8))
			ridgeBall(outer, big, x)
		end
	end
	-- Fondo del Volcán (más allá de x = 656).
	for z = -150, 150, 22 do
		local r = rng:NextNumber(22, 32)
		ridgeBall(Vector3.new(656 + r * 0.9, rng:NextNumber(-0.1, 0.3) * r, z + rng:NextNumber(-6, 6)), r, 600)
		local big = rng:NextNumber(32, 44)
		ridgeBall(Vector3.new(690 + big * 0.8, rng:NextNumber(0.1, 0.45) * big, z), big, 600)
	end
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
		light.Brightness = 2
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
		light.Brightness = 1.2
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
	underside(island, Vector3.new(356, 0, 0), 200, 200)
	underside(island, Vector3.new(556, 0, 0), 200, 200)
	lavaSea(folder("LavaSea"))
	hub(folder("Hub"))
	zoneGates(folder("ZoneGates"))
	forestZone(folder("Forest"))
	volcanoZone(folder("VolcanoZone"))
	zoneSides()
	arenaVolcano(folder("Arena"))

	decor.Parent = Workspace
end

return WorldDressing
