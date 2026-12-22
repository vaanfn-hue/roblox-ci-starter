--!strict
-- PetModels: los modelos 3D de las mascotas y de los huevos, hechos con piezas, materiales y luces.
-- Los usan las mascotas que te siguen (PetWorld), los huevos del mapa (EggStands), la animación de
-- abrir huevos (EggHatch) y las tarjetas del panel.
-- Estilo "chibi": cabeza grande, cuerpo pequeño, ojos grandes con brillo y mejillas sonrosadas. Cada
-- especie tiene su forma (plan): cuadrúpedo, pájaro, dragón, lagartija, rana, mariposa, árbol o roca.
-- Cuanto más rara la mascota, más efectos lleva:
--   Rara: brillo · Épica: aura · Legendaria: halo dorado · Mítica: escudo de energía y gemas en órbita.
-- Los modelos se construyen alrededor del origen, mirando hacia -Z (como los personajes).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Pets = require(ReplicatedStorage.Shared.Pets)
local Creatures = require(script.Parent.Creatures)

local PetModels = {}

type Plan = "quad" | "bird" | "dragon" | "lizard" | "frog" | "bug" | "tree" | "rock"

type Look = {
	plan: Plan,
	size: number,
	body: Color3,
	accent: Color3,
	belly: Color3?,
	material: Enum.Material?, -- del cuerpo (por defecto plástico liso con un poco de brillo)
	ears: string?, -- "pointy" | "long" | "antlers"
	horns: boolean?,
	wings: string?, -- "feather" | "dragon" | "butterfly" | "flame"
	tail: string?, -- "fluffy" | "thin" | "flame"
	eyes: Color3?, -- ojos brillantes de un color (en vez de negros con brillo)
	extra: string?, -- "moon" | "leaves" | "lava" | "crest" | "heads" | "crown" | "owl" | "frost" | "spark"
	glow: Color3?, -- color de luz y efectos
}

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.fromRGB(22, 16, 26)
local BLUSH = Color3.fromRGB(255, 130, 160)
local INNER_EAR = Color3.fromRGB(255, 175, 190)

local LOOKS: { [string]: Look } = {
	-- Huevo Básico
	perro = {
		plan = "quad",
		size = 1.3,
		body = Color3.fromRGB(196, 140, 90),
		accent = Color3.fromRGB(250, 232, 205),
		belly = Color3.fromRGB(250, 232, 205),
		ears = "long",
		tail = "thin",
	},
	gato = {
		plan = "quad",
		size = 1.3,
		body = Color3.fromRGB(245, 160, 70),
		accent = Color3.fromRGB(255, 240, 215),
		belly = Color3.fromRGB(255, 240, 215),
		ears = "pointy",
		tail = "thin",
	},
	zorro = {
		plan = "quad",
		size = 1.45,
		body = Color3.fromRGB(240, 110, 40),
		accent = Color3.fromRGB(255, 248, 240),
		belly = Color3.fromRGB(255, 248, 240),
		ears = "pointy",
		tail = "fluffy",
		glow = Color3.fromRGB(255, 150, 60),
	},
	buho = {
		plan = "bird",
		size = 1.5,
		body = Color3.fromRGB(140, 95, 180),
		accent = Color3.fromRGB(255, 200, 90),
		belly = Color3.fromRGB(215, 190, 235),
		ears = "pointy",
		wings = "feather",
		eyes = Color3.fromRGB(255, 215, 80),
		extra = "owl",
		glow = Color3.fromRGB(190, 120, 255),
	},
	dragon = {
		plan = "dragon",
		size = 1.8,
		body = Color3.fromRGB(70, 190, 110),
		accent = Color3.fromRGB(255, 205, 70),
		belly = Color3.fromRGB(250, 230, 150),
		horns = true,
		wings = "dragon",
		tail = "thin",
		glow = Color3.fromRGB(255, 200, 60),
	},
	-- Huevo de Hielo
	pinguino = {
		plan = "bird",
		size = 1.35,
		body = Color3.fromRGB(45, 55, 85),
		accent = Color3.fromRGB(255, 170, 60),
		belly = Color3.fromRGB(245, 250, 255),
		wings = "feather",
	},
	liebre = {
		plan = "quad",
		size = 1.4,
		body = Color3.fromRGB(235, 242, 255),
		accent = Color3.fromRGB(255, 255, 255),
		belly = Color3.fromRGB(205, 225, 255),
		ears = "long",
		tail = "fluffy",
		eyes = Color3.fromRGB(110, 200, 255),
	},
	golem_hielo = {
		plan = "rock",
		size = 1.7,
		body = Color3.fromRGB(150, 205, 245),
		accent = Color3.fromRGB(120, 230, 255),
		material = Enum.Material.Glacier,
		eyes = Color3.fromRGB(200, 250, 255),
		extra = "frost",
		glow = Color3.fromRGB(140, 230, 255),
	},
	dragon_hielo = {
		plan = "dragon",
		size = 1.8,
		body = Color3.fromRGB(120, 180, 240),
		accent = Color3.fromRGB(225, 245, 255),
		belly = Color3.fromRGB(215, 235, 255),
		horns = true,
		wings = "dragon",
		tail = "thin",
		eyes = Color3.fromRGB(150, 240, 255),
		extra = "frost",
		glow = Color3.fromRGB(150, 225, 255),
	},
	fenix_hielo = {
		plan = "bird",
		size = 1.7,
		body = Color3.fromRGB(110, 190, 255),
		accent = Color3.fromRGB(230, 250, 255),
		belly = Color3.fromRGB(200, 235, 255),
		wings = "flame",
		tail = "flame",
		eyes = Color3.fromRGB(240, 255, 255),
		extra = "crest",
		glow = Color3.fromRGB(120, 210, 255),
	},
	-- Huevo del Bosque
	ciervo = {
		plan = "quad",
		size = 1.5,
		body = Color3.fromRGB(175, 120, 75),
		accent = Color3.fromRGB(250, 235, 210),
		belly = Color3.fromRGB(250, 235, 210),
		ears = "antlers",
		extra = "leaves",
		tail = "fluffy",
	},
	rana = {
		plan = "frog",
		size = 1.45,
		body = Color3.fromRGB(70, 215, 120),
		accent = Color3.fromRGB(255, 225, 90),
		belly = Color3.fromRGB(215, 255, 200),
	},
	lobo = {
		plan = "quad",
		size = 1.7,
		body = Color3.fromRGB(80, 92, 140),
		accent = Color3.fromRGB(200, 215, 245),
		belly = Color3.fromRGB(200, 215, 245),
		ears = "pointy",
		tail = "fluffy",
		eyes = Color3.fromRGB(120, 225, 255),
		extra = "moon",
		glow = Color3.fromRGB(120, 200, 255),
	},
	mariposa = {
		plan = "bug",
		size = 1.6,
		body = Color3.fromRGB(80, 50, 120),
		accent = Color3.fromRGB(255, 120, 220),
		wings = "butterfly",
		eyes = Color3.fromRGB(255, 170, 240),
		glow = Color3.fromRGB(220, 120, 255),
	},
	ent = {
		plan = "tree",
		size = 2,
		body = Color3.fromRGB(125, 86, 54),
		accent = Color3.fromRGB(95, 205, 95),
		material = Enum.Material.Wood,
		eyes = Color3.fromRGB(170, 255, 120),
		extra = "crown",
		glow = Color3.fromRGB(150, 255, 110),
	},
	-- Huevo de Lava
	salamandra = {
		plan = "lizard",
		size = 1.7,
		body = Color3.fromRGB(240, 80, 45),
		accent = Color3.fromRGB(255, 210, 50),
		belly = Color3.fromRGB(255, 185, 110),
		tail = "thin",
		extra = "lava",
	},
	golem = {
		plan = "rock",
		size = 1.8,
		body = Color3.fromRGB(70, 56, 58),
		accent = Color3.fromRGB(255, 120, 30),
		material = Enum.Material.Basalt,
		eyes = Color3.fromRGB(255, 170, 40),
		extra = "lava",
	},
	fenix = {
		plan = "bird",
		size = 1.7,
		body = Color3.fromRGB(255, 115, 35),
		accent = Color3.fromRGB(255, 225, 80),
		belly = Color3.fromRGB(255, 210, 110),
		wings = "flame",
		tail = "flame",
		eyes = Color3.fromRGB(255, 250, 210),
		extra = "crest",
		glow = Color3.fromRGB(255, 140, 40),
	},
	hidra = {
		plan = "dragon",
		size = 2,
		body = Color3.fromRGB(140, 35, 50),
		accent = Color3.fromRGB(255, 140, 45),
		belly = Color3.fromRGB(255, 180, 100),
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(255, 215, 60),
		extra = "heads",
		glow = Color3.fromRGB(255, 100, 40),
	},
	titan = {
		plan = "dragon",
		size = 2.4,
		body = Color3.fromRGB(40, 28, 46),
		accent = Color3.fromRGB(255, 70, 170),
		belly = Color3.fromRGB(90, 50, 100),
		material = Enum.Material.Basalt,
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(255, 100, 210),
		extra = "lava",
		glow = Color3.fromRGB(255, 70, 180),
	},
	-- Pase de temporada
	zorro_estelar = {
		plan = "quad",
		size = 1.6,
		body = Color3.fromRGB(60, 44, 130),
		accent = Color3.fromRGB(150, 235, 255),
		belly = Color3.fromRGB(190, 180, 255),
		ears = "pointy",
		tail = "fluffy",
		eyes = Color3.fromRGB(170, 245, 255),
		extra = "moon",
		glow = Color3.fromRGB(130, 170, 255),
	},
	fenix_caos = {
		plan = "bird",
		size = 2,
		body = Color3.fromRGB(110, 30, 150),
		accent = Color3.fromRGB(255, 170, 40),
		belly = Color3.fromRGB(255, 120, 90),
		wings = "flame",
		tail = "flame",
		eyes = Color3.fromRGB(255, 240, 140),
		extra = "crest",
		glow = Color3.fromRGB(255, 90, 160),
	},
	-- Pase premium
	lince_magma = {
		plan = "quad",
		size = 1.75,
		body = Color3.fromRGB(58, 34, 40),
		accent = Color3.fromRGB(255, 130, 40),
		belly = Color3.fromRGB(255, 185, 110),
		ears = "pointy",
		tail = "fluffy",
		eyes = Color3.fromRGB(255, 220, 90),
		extra = "lava",
		glow = Color3.fromRGB(255, 110, 40),
	},
	leviatan = {
		plan = "dragon",
		size = 2.2,
		body = Color3.fromRGB(20, 80, 125),
		accent = Color3.fromRGB(70, 255, 220),
		belly = Color3.fromRGB(170, 245, 240),
		horns = true,
		wings = "butterfly",
		tail = "flame",
		eyes = Color3.fromRGB(140, 255, 235),
		extra = "frost",
		glow = Color3.fromRGB(50, 235, 225),
	},
	emperador = {
		plan = "dragon",
		size = 2.5,
		body = Color3.fromRGB(235, 175, 50),
		accent = Color3.fromRGB(180, 60, 255),
		belly = Color3.fromRGB(255, 240, 190),
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(225, 130, 255),
		extra = "crest",
		glow = Color3.fromRGB(200, 90, 255),
	},
	-- Huevo de la Tormenta
	libelula = {
		plan = "bug",
		size = 1.5,
		body = Color3.fromRGB(40, 70, 120),
		accent = Color3.fromRGB(110, 230, 255),
		wings = "butterfly",
		eyes = Color3.fromRGB(255, 240, 90),
		extra = "spark",
		glow = Color3.fromRGB(120, 220, 255),
	},
	rana_trueno = {
		plan = "frog",
		size = 1.5,
		body = Color3.fromRGB(70, 90, 190),
		accent = Color3.fromRGB(255, 230, 60),
		belly = Color3.fromRGB(190, 210, 255),
		extra = "spark",
		glow = Color3.fromRGB(255, 230, 80),
	},
	aguila = {
		plan = "bird",
		size = 1.7,
		body = Color3.fromRGB(90, 80, 120),
		accent = Color3.fromRGB(255, 215, 60),
		belly = Color3.fromRGB(235, 235, 250),
		ears = "pointy",
		wings = "feather",
		eyes = Color3.fromRGB(255, 230, 90),
		extra = "spark",
		glow = Color3.fromRGB(255, 225, 80),
	},
	dragon_rayo = {
		plan = "dragon",
		size = 1.9,
		body = Color3.fromRGB(45, 50, 95),
		accent = Color3.fromRGB(255, 230, 60),
		belly = Color3.fromRGB(120, 130, 200),
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(255, 240, 120),
		extra = "spark",
		glow = Color3.fromRGB(255, 225, 70),
	},
	quimera = {
		plan = "dragon",
		size = 2.3,
		body = Color3.fromRGB(70, 40, 120),
		accent = Color3.fromRGB(120, 235, 255),
		belly = Color3.fromRGB(160, 120, 220),
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(140, 245, 255),
		extra = "heads",
		glow = Color3.fromRGB(110, 220, 255),
	},
}

-- ===== Piezas =====

local function newPart(model: Model, name: string, shape: Enum.PartType, size: Vector3, color: Color3): Part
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
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- Elipsoide: un bloque con malla de esfera (las piezas "Ball" siempre son esferas perfectas).
local function ellipsoidPart(model: Model, name: string, size: Vector3, color: Color3): Part
	local p = newPart(model, name, Enum.PartType.Block, size, color)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

local function emitter(parent: BasePart, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.LightEmission = 1
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
	return e
end

local function light(parent: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

-- ===== Mascotas =====

-- Medidas de cabeza y cuerpo de cada plan (en unidades del tamaño de la mascota).
type Shape = {
	head: Vector3, -- centro de la cabeza
	headSize: Vector3,
	body: Vector3, -- centro del cuerpo
	bodySize: Vector3,
	eyeY: number,
	eyeX: number,
}

local SHAPES: { [Plan]: Shape } = {
	quad = {
		head = Vector3.new(0, 0.3, -0.06),
		headSize = Vector3.new(1, 0.86, 0.86),
		body = Vector3.new(0, -0.3, 0.14),
		bodySize = Vector3.new(0.74, 0.62, 0.8),
		eyeY = 0.04,
		eyeX = 0.2,
	},
	bird = {
		head = Vector3.new(0, 0.26, 0),
		headSize = Vector3.new(1.02, 0.92, 0.9),
		body = Vector3.new(0, -0.32, 0.06),
		bodySize = Vector3.new(0.82, 0.66, 0.72),
		eyeY = 0.06,
		eyeX = 0.22,
	},
	dragon = {
		head = Vector3.new(0, 0.32, -0.12),
		headSize = Vector3.new(0.94, 0.82, 0.86),
		body = Vector3.new(0, -0.28, 0.18),
		bodySize = Vector3.new(0.8, 0.7, 0.92),
		eyeY = 0.1,
		eyeX = 0.2,
	},
	lizard = {
		head = Vector3.new(0, 0.14, -0.32),
		headSize = Vector3.new(0.9, 0.7, 0.8),
		body = Vector3.new(0, -0.2, 0.26),
		bodySize = Vector3.new(0.7, 0.5, 1),
		eyeY = 0.08,
		eyeX = 0.2,
	},
	frog = {
		head = Vector3.new(0, 0.06, -0.04),
		headSize = Vector3.new(1.2, 0.8, 0.98),
		body = Vector3.new(0, -0.3, 0.16),
		bodySize = Vector3.new(0.86, 0.5, 0.7),
		eyeY = 0.3,
		eyeX = 0.3,
	},
	bug = {
		head = Vector3.new(0, 0.22, -0.32),
		headSize = Vector3.new(0.62, 0.6, 0.6),
		body = Vector3.new(0, -0.04, 0.18),
		bodySize = Vector3.new(0.36, 0.36, 0.86),
		eyeY = 0.04,
		eyeX = 0.13,
	},
	tree = {
		head = Vector3.new(0, 0.3, 0),
		headSize = Vector3.new(0.96, 0.84, 0.86),
		body = Vector3.new(0, -0.36, 0.02),
		bodySize = Vector3.new(0.62, 0.6, 0.62),
		eyeY = 0.02,
		eyeX = 0.2,
	},
	rock = {
		head = Vector3.new(0, 0.34, -0.02),
		headSize = Vector3.new(0.82, 0.66, 0.72),
		body = Vector3.new(0, -0.32, 0.04),
		bodySize = Vector3.new(1.02, 0.72, 0.76),
		eyeY = 0.04,
		eyeX = 0.19,
	},
}

-- Estallido al aparecer (PetWorld lo dispara cuando ya está colocada).
local function spawnBurst(parent: BasePart, glow: Color3)
	emitter(parent, {
		Name = "SpawnBurst",
		Color = ColorSequence.new(WHITE, glow),
		Size = NumberSequence.new(0.5, 0),
		Rate = 0,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(6, 14),
		SpreadAngle = Vector2.new(180, 180),
	})
end

function PetModels.pet(kindId: string): Model?
	local look = LOOKS[kindId]
	local kind = Pets.kind(kindId)
	if look == nil or kind == nil then
		return nil
	end
	local tier = Pets.rarityTier(kind)
	local shape = SHAPES[look.plan]
	local s = look.size * 0.8
	local glow = look.glow or look.accent
	local plan = look.plan
	-- Las que tienen criatura propia (StoreAssets) no se hacen con piezas.
	local creature = Creatures.build(kindId)
	if creature then
		spawnBurst(creature.PrimaryPart :: BasePart, glow)
		return creature
	end
	local model = Instance.new("Model")
	model.Name = kindId

	-- Coloca una pieza: las posiciones van en unidades de la mascota (se multiplican por `s`).
	local function place(p: Part, cf: CFrame): Part
		p.CFrame = CFrame.new(cf.Position * s) * cf.Rotation
		return p
	end
	local function blob(name: string, size: Vector3, color: Color3, cf: CFrame): Part
		return place(ellipsoidPart(model, name, size * s, color), cf)
	end
	local function piece(name: string, kindOf: Enum.PartType, size: Vector3, color: Color3, cf: CFrame): Part
		return place(newPart(model, name, kindOf, size * s, color), cf)
	end
	local function neon(p: Part): Part
		p.Material = Enum.Material.Neon
		return p
	end
	local function skin(p: Part): Part
		p.Material = look.material or Enum.Material.SmoothPlastic
		if p.Material == Enum.Material.SmoothPlastic then
			p.Reflectance = 0.04
		end
		return p
	end
	-- Triángulo plano (dos cuñas espalda con espalda) con la punta hacia +Y de `cf`.
	local function triangle(name: string, cf: CFrame, width: number, height: number, thick: number, color: Color3)
		local half = width / 2
		local size = Vector3.new(thick, height, half)
		local left = piece(name, Enum.PartType.Wedge, size, color, cf * CFrame.new(-half / 2, 0, 0))
		left.CFrame = left.CFrame * CFrame.Angles(0, math.rad(90), 0)
		local right = piece(name, Enum.PartType.Wedge, size, color, cf * CFrame.new(half / 2, 0, 0))
		right.CFrame = right.CFrame * CFrame.Angles(0, math.rad(-90), 0)
		return left, right
	end

	-- Punto de la superficie de la cabeza (x, y desde su centro), mirando hacia fuera, `out` por delante.
	local headRadius = shape.headSize / 2
	local function onHead(x: number, y: number, out: number): CFrame
		local k = 1 - (x / headRadius.X) ^ 2 - (y / headRadius.Y) ^ 2
		local z = -headRadius.Z * math.sqrt(math.max(k, 0.05))
		local point = shape.head + Vector3.new(x, y, z)
		local normal = Vector3.new(x / headRadius.X ^ 2, y / headRadius.Y ^ 2, z / headRadius.Z ^ 2).Unit
		if plan == "rock" then
			-- La cabeza del golem es un bloque: la cara es plana.
			point = shape.head + Vector3.new(x, y, -headRadius.Z)
			normal = Vector3.new(0, 0, -1)
		end
		return CFrame.lookAt(point + normal * out, point + normal * (out + 1))
	end

	-- ===== Cabeza y cuerpo =====
	local body: Part, head: Part
	if plan == "rock" then
		body = skin(piece("Body", Enum.PartType.Block, shape.bodySize, look.body, CFrame.new(shape.body)))
		head = skin(piece("Head", Enum.PartType.Block, shape.headSize, look.body, CFrame.new(shape.head)))
	elseif plan == "tree" then
		body = skin(
			piece(
				"Body",
				Enum.PartType.Cylinder,
				Vector3.new(shape.bodySize.Y, shape.bodySize.X, shape.bodySize.X),
				look.body,
				CFrame.new(shape.body) * CFrame.Angles(0, 0, math.rad(90))
			)
		)
		head = skin(blob("Head", shape.headSize, look.body, CFrame.new(shape.head)))
	else
		body = skin(blob("Body", shape.bodySize, look.body, CFrame.new(shape.body)))
		head = skin(blob("Head", shape.headSize, look.body, CFrame.new(shape.head)))
	end
	model.PrimaryPart = body
	-- El punto de apoyo del modelo es el origen, derecho: así no hereda el giro de piezas como el tronco.
	body.PivotOffset = body.CFrame:Inverse()
	local top = shape.head.Y + headRadius.Y

	if look.belly then
		local bodyFront = shape.body.Z - shape.bodySize.Z / 2
		blob(
			"Belly",
			Vector3.new(shape.bodySize.X * 0.66, shape.bodySize.Y * 0.7, 0.2),
			look.belly,
			CFrame.new(0, shape.body.Y - 0.02, bodyFront + 0.1)
		)
	end

	-- ===== Cara =====
	local eyeSize = if plan == "bird" then Vector3.new(0.2, 0.24, 0.08) else Vector3.new(0.17, 0.22, 0.08)
	for _, side in { -1, 1 } do
		local x = side * shape.eyeX
		if plan == "frog" then
			-- Ojos saltones encima de la cabeza.
			local bulb = CFrame.new(shape.head + Vector3.new(x, headRadius.Y * 0.75, -0.18))
			blob("EyeBulb", Vector3.one * 0.34, look.body, bulb)
			blob("Sclera", Vector3.new(0.26, 0.26, 0.12), WHITE, bulb * CFrame.new(0, 0.02, -0.14))
			blob("Pupil", Vector3.new(0.15, 0.18, 0.08), BLACK, bulb * CFrame.new(0, 0.02, -0.19))
			neon(blob("Shine", Vector3.one * 0.06, WHITE, bulb * CFrame.new(-0.03, 0.07, -0.23)))
		else
			local at = onHead(x, shape.eyeY, 0)
			if look.extra == "owl" then
				-- Disco de la cara del búho alrededor de cada ojo.
				blob("FaceDisc", Vector3.new(0.36, 0.38, 0.06), look.belly or WHITE, onHead(x, shape.eyeY, -0.01))
			end
			if look.eyes then
				local eye = neon(blob("Eye", eyeSize * 1.05, look.eyes, at))
				eye.Transparency = 0.05
				local pupil = Vector3.new(eyeSize.X * 0.45, eyeSize.Y * 0.62, 0.06)
				blob("Pupil", pupil, BLACK, at * CFrame.new(0, 0, -0.03))
			elseif plan == "rock" then
				neon(piece("Eye", Enum.PartType.Block, Vector3.new(0.2, 0.09, 0.04), glow, at))
			else
				blob("Eye", eyeSize, BLACK, at)
			end
			if plan ~= "rock" then
				local shine = at * CFrame.new(-side * 0.03, 0.05, -0.04)
				neon(blob("Shine", Vector3.one * 0.065, WHITE, shine))
				neon(blob("Shine", Vector3.one * 0.032, WHITE, at * CFrame.new(side * 0.035, -0.05, -0.04)))
			end
		end
		-- Mejillas sonrosadas (menos en la roca y el árbol).
		if plan ~= "rock" and plan ~= "tree" then
			local cheekY = if plan == "frog" then -0.02 else shape.eyeY - 0.14
			local cheek =
				blob("Cheek", Vector3.new(0.15, 0.08, 0.03), BLUSH, onHead(side * (shape.eyeX + 0.11), cheekY, 0))
			cheek.Transparency = 0.2
		end
	end

	-- Hocico, pico o boca según el plan.
	if plan == "quad" then
		local muzzle = onHead(0, -0.12, -0.02)
		blob("Muzzle", Vector3.new(0.36, 0.24, 0.18), look.accent, muzzle)
		blob("Nose", Vector3.new(0.12, 0.08, 0.06), BLACK, muzzle * CFrame.new(0, 0.05, -0.09))
		neon(blob("NoseShine", Vector3.one * 0.03, WHITE, muzzle * CFrame.new(-0.02, 0.07, -0.12)))
	elseif plan == "bird" then
		local beak = onHead(0, -0.08, 0.02)
		blob("Beak", Vector3.new(0.14, 0.12, 0.2), look.accent, beak)
	elseif plan == "dragon" or plan == "lizard" then
		local snout = onHead(0, -0.14, -0.06)
		skin(blob("Snout", Vector3.new(0.46, 0.28, 0.34), look.body, snout))
		for _, side in { -1, 1 } do
			blob("Nostril", Vector3.new(0.05, 0.04, 0.03), BLACK, snout * CFrame.new(side * 0.08, 0.04, -0.17))
		end
		blob("Smile", Vector3.new(0.22, 0.03, 0.03), BLACK, snout * CFrame.new(0, -0.07, -0.15))
	elseif plan == "frog" then
		blob("Smile", Vector3.new(0.5, 0.04, 0.04), BLACK, onHead(0, -0.12, 0))
	elseif plan == "bug" or plan == "tree" then
		blob("Smile", Vector3.new(0.12, 0.03, 0.03), BLACK, onHead(0, -0.13, 0))
	end

	-- ===== Patas =====
	local feetY = shape.body.Y - shape.bodySize.Y / 2 + 0.03
	local bodyFront = shape.body.Z - shape.bodySize.Z / 2
	local bodyBack = shape.body.Z + shape.bodySize.Z / 2
	if plan == "quad" or plan == "dragon" or plan == "lizard" then
		local spread = shape.bodySize.X / 2 - 0.08
		for _, side in { -1, 1 } do
			for _, z in { bodyFront + 0.16, bodyBack - 0.18 } do
				local pawCf = CFrame.new(side * spread, feetY, z)
				local paw = skin(blob("Paw", Vector3.new(0.22, 0.16, 0.26), look.body, pawCf))
				paw.Color = look.body:Lerp(BLACK, 0.12)
				if plan ~= "quad" then
					for c = -1, 1 do
						blob(
							"Claw",
							Vector3.new(0.04, 0.04, 0.06),
							WHITE,
							CFrame.new(side * spread + c * 0.06, feetY - 0.02, z - 0.13)
						)
					end
				end
			end
		end
	elseif plan == "bird" then
		for _, side in { -1, 1 } do
			blob("Foot", Vector3.new(0.2, 0.08, 0.22), look.accent, CFrame.new(side * 0.16, feetY - 0.02, -0.02))
		end
	elseif plan == "frog" then
		for _, side in { -1, 1 } do
			local front = CFrame.new(side * 0.36, feetY, bodyFront + 0.12)
			local back = CFrame.new(side * 0.4, feetY + 0.12, bodyBack - 0.2)
			skin(blob("Foot", Vector3.new(0.34, 0.12, 0.36), look.body, front))
			skin(blob("Leg", Vector3.new(0.3, 0.3, 0.42), look.body, back))
		end
	elseif plan == "tree" then
		for i = 0, 3 do
			local angle = math.rad(45 + i * 90)
			local root = piece(
				"Root",
				Enum.PartType.Cylinder,
				Vector3.new(0.42, 0.13, 0.13),
				look.body:Lerp(BLACK, 0.2),
				CFrame.new(math.cos(angle) * 0.3, feetY + 0.02, math.sin(angle) * 0.3)
					* CFrame.Angles(0, -angle, math.rad(-25))
			)
			root.Material = Enum.Material.Wood
		end
		-- Brazos de rama.
		for _, side in { -1, 1 } do
			local arm = piece(
				"Branch",
				Enum.PartType.Cylinder,
				Vector3.new(0.42, 0.12, 0.12),
				look.body,
				CFrame.new(side * 0.42, shape.body.Y + 0.05, 0) * CFrame.Angles(0, 0, math.rad(side * 30))
			)
			arm.Material = Enum.Material.Wood
			neon(blob("Bud", Vector3.one * 0.12, look.accent, CFrame.new(side * 0.6, shape.body.Y + 0.17, 0)))
		end
	elseif plan == "rock" then
		-- Núcleo de lava en el pecho y grietas que salen de él.
		local chest = CFrame.new(0, shape.body.Y + 0.04, shape.body.Z - shape.bodySize.Z / 2 - 0.01)
		neon(blob("Core", Vector3.new(0.3, 0.3, 0.06), look.accent, chest))
		for i = 0, 3 do
			neon(
				piece(
					"Crack",
					Enum.PartType.Block,
					Vector3.new(0.04, 0.26, 0.03),
					look.accent,
					chest * CFrame.Angles(0, 0, math.rad(45 + i * 90)) * CFrame.new(0, 0.24, 0)
				)
			)
		end
		for _, side in { -1, 1 } do
			skin(
				piece(
					"Arm",
					Enum.PartType.Block,
					Vector3.new(0.3, 0.66, 0.36),
					look.body,
					CFrame.new(side * 0.66, shape.body.Y - 0.06, -0.02) * CFrame.Angles(0, 0, math.rad(side * 8))
				)
			)
			skin(
				piece(
					"Fist",
					Enum.PartType.Block,
					Vector3.new(0.36, 0.3, 0.4),
					look.body:Lerp(BLACK, 0.15),
					CFrame.new(side * 0.7, shape.body.Y - 0.42, -0.04)
				)
			)
			skin(
				piece(
					"Leg",
					Enum.PartType.Block,
					Vector3.new(0.34, 0.24, 0.38),
					look.body:Lerp(BLACK, 0.15),
					CFrame.new(side * 0.26, feetY - 0.06, 0.04)
				)
			)
			-- Roca en el hombro.
			skin(
				piece(
					"Boulder",
					Enum.PartType.Block,
					Vector3.new(0.26, 0.2, 0.26),
					look.body:Lerp(WHITE, 0.08),
					CFrame.new(side * 0.6, shape.body.Y + 0.38, 0.04)
						* CFrame.Angles(math.rad(20), math.rad(35), math.rad(side * 15))
				)
			)
		end
	end

	-- ===== Orejas, cuernos y antenas =====
	local ears = look.ears
	for _, side in { -1, 1 } do
		if ears == "pointy" then
			local base = CFrame.new(shape.head + Vector3.new(side * 0.27, headRadius.Y * 0.78, 0.04))
				* CFrame.Angles(0, 0, math.rad(-side * 16))
			local height = if plan == "bird" then 0.26 else 0.36
			triangle("Ear", base * CFrame.new(0, height / 2, 0), 0.3, height, 0.1, look.body:Lerp(BLACK, 0.08))
			if plan ~= "bird" then
				triangle(
					"InnerEar",
					base * CFrame.new(0, height / 2 - 0.04, -0.05),
					0.18,
					height * 0.7,
					0.04,
					INNER_EAR
				)
			end
		elseif ears == "long" then
			skin(
				blob(
					"Ear",
					Vector3.new(0.2, 0.46, 0.12),
					look.body:Lerp(BLACK, 0.22),
					CFrame.new(shape.head + Vector3.new(side * 0.48, 0.02, 0.02))
						* CFrame.Angles(0, 0, math.rad(side * 18))
				)
			)
		elseif ears == "antlers" then
			local base = CFrame.new(shape.head + Vector3.new(side * 0.2, headRadius.Y * 0.85, 0.04))
				* CFrame.Angles(0, 0, math.rad(side * -22))
			local antlerColor = Color3.fromRGB(235, 215, 175)
			piece(
				"Antler",
				Enum.PartType.Cylinder,
				Vector3.new(0.46, 0.07, 0.07),
				antlerColor,
				base * CFrame.new(0, 0.22, 0) * CFrame.Angles(0, 0, math.rad(90))
			)
			for i, height in { 0.16, 0.32 } do
				piece(
					"Tine",
					Enum.PartType.Cylinder,
					Vector3.new(0.22 - i * 0.03, 0.055, 0.055),
					antlerColor,
					base * CFrame.new(side * 0.08, height + 0.06, 0) * CFrame.Angles(0, 0, math.rad(90 + side * -50))
				)
			end
			skin(
				blob(
					"Ear",
					Vector3.new(0.26, 0.14, 0.1),
					look.body,
					CFrame.new(shape.head + Vector3.new(side * 0.46, 0.16, 0.02))
						* CFrame.Angles(0, 0, math.rad(side * -25))
				)
			)
		end
		if look.horns then
			local horn = shape.head + Vector3.new(side * 0.2, headRadius.Y * 0.8, 0.12)
			local hornColor = look.accent:Lerp(WHITE, 0.3)
			triangle(
				"Horn",
				CFrame.new(horn) * CFrame.Angles(math.rad(-30), 0, math.rad(-side * 12)) * CFrame.new(0, 0.18, 0),
				0.16,
				0.4,
				0.14,
				hornColor
			)
		end
		if plan == "bug" then
			local stalk = CFrame.new(shape.head + Vector3.new(side * 0.12, headRadius.Y * 0.8, 0))
				* CFrame.Angles(math.rad(-20), 0, math.rad(-side * 20))
			piece(
				"Antenna",
				Enum.PartType.Cylinder,
				Vector3.new(0.4, 0.03, 0.03),
				BLACK,
				stalk * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90))
			)
			neon(blob("AntennaTip", Vector3.one * 0.09, look.accent, stalk * CFrame.new(0, 0.41, 0)))
		end
	end

	-- ===== Alas =====
	local wings = look.wings
	if wings then
		for _, side in { -1, 1 } do
			if wings == "butterfly" then
				local base = CFrame.new(side * 0.16, 0.12, 0.3) * CFrame.Angles(0, math.rad(side * 25), 0)
				local parts = {
					{ size = Vector3.new(0.85, 0.8, 0.04), offset = Vector3.new(side * 0.42, 0.28, 0) },
					{ size = Vector3.new(0.6, 0.55, 0.04), offset = Vector3.new(side * 0.32, -0.3, 0.02) },
				}
				for i, info in parts do
					local tilt = side * (if i == 1 then -20 else 25)
					local wingCf = base * CFrame.new(info.offset) * CFrame.Angles(0, 0, math.rad(tilt))
					local edge = blob("WingEdge", info.size + Vector3.new(0.08, 0.08, -0.01), look.body, wingCf)
					edge.CFrame = edge.CFrame * CFrame.new(0, 0, 0.01 * s)
					local color = if i == 1 then look.accent else Color3.fromRGB(130, 210, 255)
					local wing = neon(blob("Wing", info.size, color, wingCf))
					wing.Transparency = 0.12
					local spotCf = wingCf * CFrame.new(side * 0.1, 0.06, -0.01)
					neon(blob("WingSpot", Vector3.new(0.18, 0.18, 0.05), WHITE, spotCf))
				end
			elseif wings == "dragon" then
				local root = CFrame.new(side * 0.3, shape.body.Y + 0.24, shape.body.Z + 0.12)
					* CFrame.Angles(0, math.rad(side * 20), math.rad(-side * 50))
				local membrane = look.accent:Lerp(look.body, 0.35)
				-- Membrana con un borde más oscuro detrás, como un ala de murciélago.
				local edge = look.body:Lerp(BLACK, 0.25)
				triangle("WingEdge", root * CFrame.new(0, 0.38, 0.02), 0.76, 0.82, 0.03, edge)
				triangle("Wing", root * CFrame.new(0, 0.34, -0.01), 0.62, 0.68, 0.04, membrane)
			else
				-- Plumas (búho) o llamas (fénix): tres capas que se abren un poco.
				for i = 1, 3 do
					local color = if wings == "flame"
						then glow:Lerp(look.accent, (i - 1) / 2)
						else look.body:Lerp(look.accent, (i - 1) * 0.15)
					local feather = blob(
						"Wing",
						Vector3.new(0.12, 0.5 - i * 0.08, 0.36 - i * 0.04),
						color,
						CFrame.new(side * (0.42 + i * 0.03), shape.body.Y + 0.08 - i * 0.07, shape.body.Z + i * 0.06)
							* CFrame.Angles(0, 0, math.rad(side * (18 + i * 14)))
					)
					if wings == "flame" then
						neon(feather).Transparency = 0.1
					else
						skin(feather)
						feather.Color = color
					end
				end
			end
		end
	end

	-- ===== Cola =====
	local tail = look.tail
	if tail == "fluffy" then
		local base = CFrame.new(0, shape.body.Y + 0.02, bodyBack - 0.02) * CFrame.Angles(math.rad(50), 0, 0)
		skin(blob("Tail", Vector3.new(0.34, 0.6, 0.34), look.body, base * CFrame.new(0, 0.26, 0)))
		blob("TailTip", Vector3.new(0.26, 0.24, 0.26), look.belly or WHITE, base * CFrame.new(0, 0.52, 0))
	elseif tail == "thin" or tail == "flame" then
		local count = if plan == "quad" then 3 else 5
		for i = 1, count do
			local t = i / count
			local radius = (if plan == "quad" then 0.13 else 0.2) * (1 - t * 0.55)
			local position = Vector3.new(0, shape.body.Y - 0.08 + t * t * 0.4, bodyBack - 0.06 + t * 0.42)
			local color = if tail == "flame" then look.body:Lerp(glow, t) else look.body
			local segment = blob("Tail", Vector3.one * radius * 2, color, CFrame.new(position))
			if tail == "flame" and i > 1 then
				neon(segment)
			else
				skin(segment)
				segment.Color = color
			end
			if i == count and plan ~= "quad" then
				if tail == "flame" then
					emitter(segment, {
						Name = "TailFire",
						Texture = "rbxasset://textures/particles/fire_main.dds",
						Color = ColorSequence.new(glow, look.accent),
						Size = NumberSequence.new(0.5, 0),
						Rate = 10,
						Lifetime = NumberRange.new(0.3, 0.6),
						Speed = NumberRange.new(0.5, 1.5),
						Acceleration = Vector3.new(0, 3, 0),
					})
				else
					triangle(
						"TailTip",
						CFrame.new(position + Vector3.new(0, 0.04, 0.08)) * CFrame.Angles(math.rad(70), 0, 0),
						0.26,
						0.22,
						0.04,
						look.accent
					)
				end
			end
		end
	end

	-- Púas en la espalda de los dragones.
	if plan == "dragon" or plan == "lizard" then
		for i = 0, 2 do
			local z = shape.head.Z + headRadius.Z * 0.6 + i * 0.22
			local y = if i == 0 then top - 0.12 else shape.body.Y + shape.bodySize.Y / 2 - 0.02 - (i - 1) * 0.06
			triangle(
				"Spike",
				CFrame.new(0, y + 0.08, z) * CFrame.Angles(0, math.rad(90), math.rad(-15)),
				0.22,
				0.18,
				0.06,
				look.accent
			)
		end
	end

	-- ===== Detalles de cada una =====
	local extra = look.extra
	if extra == "moon" then
		local forehead = onHead(0, 0.26, 0)
		neon(
			piece(
				"Moon",
				Enum.PartType.Cylinder,
				Vector3.new(0.03, 0.2, 0.2),
				look.eyes or look.accent,
				forehead * CFrame.Angles(0, math.rad(90), 0)
			)
		)
		piece(
			"MoonShadow",
			Enum.PartType.Cylinder,
			Vector3.new(0.03, 0.17, 0.17),
			look.body,
			forehead * CFrame.new(0.05, 0.03, -0.01) * CFrame.Angles(0, math.rad(90), 0)
		)
	elseif extra == "leaves" then
		for _, side in { -1, 1 } do
			for i = 0, 1 do
				local leaf = blob(
					"Leaf",
					Vector3.new(0.18, 0.06, 0.12),
					Color3.fromRGB(110, 200, 90):Lerp(Color3.fromRGB(255, 170, 60), i * 0.5),
					CFrame.new(shape.head + Vector3.new(side * (0.36 + i * 0.08), headRadius.Y + 0.34 + i * 0.1, 0.04))
						* CFrame.Angles(0, 0, math.rad(side * 30))
				)
				leaf.Material = Enum.Material.SmoothPlastic
			end
		end
	elseif extra == "crown" then
		for i = 0, 7 do
			local angle = i / 8 * math.pi * 2
			local leaf = blob(
				"CrownLeaf",
				Vector3.new(0.44, 0.3, 0.44),
				look.accent:Lerp(Color3.fromRGB(40, 140, 60), (i % 3) * 0.3),
				CFrame.new(math.cos(angle) * 0.32, top + 0.02 + (i % 2) * 0.1, math.sin(angle) * 0.3 + 0.04)
			)
			leaf.Material = Enum.Material.LeafyGrass
		end
		blob("CrownTop", Vector3.new(0.5, 0.36, 0.5), look.accent, CFrame.new(0, top + 0.2, 0.04)).Material =
			Enum.Material.LeafyGrass
		for i = 0, 2 do
			local angle = i / 3 * math.pi * 2 + 0.4
			neon(
				blob(
					"Blossom",
					Vector3.one * 0.12,
					Color3.fromRGB(255, 160, 220),
					CFrame.new(math.cos(angle) * 0.36, top + 0.16, math.sin(angle) * 0.34 - 0.04)
				)
			)
		end
	elseif extra == "lava" then
		-- Grietas de lava por cabeza y cuerpo.
		for i = 0, 5 do
			local onBody = i >= 3
			local angle = math.rad(i * 61 + 25)
			local center = if onBody then shape.body else shape.head
			local radius = (if onBody then shape.bodySize else shape.headSize) / 2
			local x = math.cos(angle) * radius.X * 0.98
			local z = math.sin(angle) * radius.Z * 0.98
			local position = center + Vector3.new(x, math.sin(i * 1.7) * radius.Y * 0.4, z)
			if position.Z < center.Z - radius.Z * 0.6 then
				position += Vector3.new(0, 0, radius.Z * 0.5) -- no tapar la cara
			end
			neon(
				blob(
					"LavaVein",
					Vector3.new(0.05, 0.3, 0.05),
					look.accent,
					CFrame.lookAt(position, center) * CFrame.Angles(0, 0, math.rad(i * 35))
				)
			)
		end
	elseif extra == "crest" then
		for i = 0, 2 do
			neon(
				blob(
					"Crest",
					Vector3.new(0.1, 0.42 - i * 0.08, 0.16),
					look.accent:Lerp(glow, i / 2),
					CFrame.new(0, top + 0.12 - i * 0.04, shape.head.Z + 0.04 + i * 0.14)
						* CFrame.Angles(math.rad(-25 - i * 12), 0, 0)
				)
			)
		end
	elseif extra == "frost" then
		-- Cristales de hielo en la espalda y escarcha que cae.
		for i = 0, 4 do
			local angle = math.rad(-60 + i * 30)
			local crystal = piece(
				"Crystal",
				Enum.PartType.Block,
				Vector3.new(0.1, 0.3 - math.abs(i - 2) * 0.05, 0.1),
				Color3.fromRGB(200, 245, 255),
				CFrame.new(math.sin(angle) * 0.3, shape.body.Y + shape.bodySize.Y / 2 + 0.06, shape.body.Z + 0.1)
					* CFrame.Angles(0, math.rad(45), math.rad(-math.deg(angle) * 0.5))
			)
			crystal.Material = Enum.Material.Glass
			crystal.Transparency = 0.15
		end
		emitter(body, {
			Name = "Frost",
			Color = ColorSequence.new(WHITE, glow),
			Size = NumberSequence.new(0.12, 0),
			Rate = 6,
			Lifetime = NumberRange.new(0.8, 1.4),
			Speed = NumberRange.new(0.2, 0.6),
			Acceleration = Vector3.new(0, -1.5, 0),
			SpreadAngle = Vector2.new(180, 180),
		})
	elseif extra == "spark" then
		-- Rayo en la frente (tres trazos en zigzag) y chispas eléctricas.
		local forehead = onHead(0, 0.22, 0)
		for i, angle in { 25, -25, 25 } do
			neon(
				piece(
					"Bolt",
					Enum.PartType.Block,
					Vector3.new(0.05, 0.11, 0.03),
					glow,
					forehead * CFrame.new((i - 2) * 0.03, 0.08 - i * 0.07, -0.01) * CFrame.Angles(0, 0, math.rad(angle))
				)
			)
		end
		emitter(body, {
			Name = "Sparks",
			Color = ColorSequence.new(WHITE, glow),
			Size = NumberSequence.new(0.14, 0),
			Rate = 5,
			Lifetime = NumberRange.new(0.15, 0.3),
			Speed = NumberRange.new(3, 6),
			SpreadAngle = Vector2.new(180, 180),
		})
	elseif extra == "heads" then
		-- Dos cabezas más pequeñas con su cuello, a los lados.
		for _, side in { -1, 1 } do
			for i = 1, 2 do
				skin(
					blob(
						"Neck",
						Vector3.one * (0.24 - i * 0.02),
						look.body,
						CFrame.new(side * (0.32 + i * 0.1), shape.body.Y + 0.24 + i * 0.12, shape.body.Z - 0.08)
					)
				)
			end
			local sideHead = CFrame.new(side * 0.6, shape.body.Y + 0.6, shape.body.Z - 0.18)
			skin(blob("SideHead", Vector3.new(0.4, 0.34, 0.42), look.body, sideHead))
			skin(blob("SideSnout", Vector3.new(0.24, 0.16, 0.2), look.body, sideHead * CFrame.new(0, -0.06, -0.22)))
			for _, eyeSide in { -1, 1 } do
				neon(
					blob(
						"SideEye",
						Vector3.new(0.08, 0.1, 0.04),
						look.eyes or WHITE,
						sideHead * CFrame.new(eyeSide * 0.09, 0.06, -0.19)
					)
				)
			end
			triangle(
				"SideHorn",
				sideHead * CFrame.new(side * 0.08, 0.2, 0.06) * CFrame.Angles(math.rad(-30), 0, 0),
				0.1,
				0.22,
				0.08,
				look.accent
			)
		end
	end

	-- ===== Efectos según la rareza =====
	if tier >= 3 then
		light(body, glow, 6 + tier, 0.6 + tier * 0.2)
		emitter(body, {
			Name = "Aura",
			Color = ColorSequence.new(WHITE, glow),
			Size = NumberSequence.new(0.18 + tier * 0.04, 0),
			Rate = tier * 2,
			Lifetime = NumberRange.new(0.6, 1.2),
			Speed = NumberRange.new(0.5, 2),
			SpreadAngle = Vector2.new(180, 180),
		})
	end
	if tier >= 5 then
		-- Halo: anillo de piezas de neón sobre la cabeza.
		local haloColor = if tier >= 6 then glow else Color3.fromRGB(255, 220, 90)
		local haloY = top + (if extra == "crown" or extra == "crest" or look.horns then 0.5 else 0.3)
		local segments = 14
		for i = 0, segments - 1 do
			local angle = i / segments * math.pi * 2
			neon(
				piece(
					"Halo",
					Enum.PartType.Block,
					Vector3.new(0.16, 0.05, 0.06),
					haloColor,
					CFrame.new(math.cos(angle) * 0.3, haloY, shape.head.Z + math.sin(angle) * 0.3)
						* CFrame.Angles(0, -angle + math.pi / 2, 0)
				)
			)
		end
	end
	if tier >= 6 then
		-- Escudo de energía y gemas en órbita.
		local shield = blob("Shield", Vector3.one * 1.9, glow, CFrame.new(0, 0, 0.05))
		shield.Material = Enum.Material.ForceField
		shield.Transparency = 0.1
		for i = 0, 2 do
			local angle = i / 3 * math.pi * 2
			local gem = neon(
				piece(
					"OrbitGem",
					Enum.PartType.Block,
					Vector3.one * 0.16,
					if i == 1 then Color3.fromRGB(120, 220, 255) else glow,
					CFrame.new(math.cos(angle) * 1.05, 0.1, math.sin(angle) * 1.05)
						* CFrame.Angles(math.rad(45), 0, math.rad(45))
				)
			)
			gem.Name = "OrbitGem"
		end
		emitter(body, {
			Name = "MythicFlames",
			Texture = "rbxasset://textures/particles/fire_main.dds",
			Color = ColorSequence.new(glow, Color3.fromRGB(255, 160, 60)),
			Size = NumberSequence.new(0.7, 0),
			Transparency = NumberSequence.new(0.3, 1),
			Rate = 14,
			Lifetime = NumberRange.new(0.5, 0.9),
			Speed = NumberRange.new(1, 3),
			Acceleration = Vector3.new(0, 4, 0),
			SpreadAngle = Vector2.new(40, 40),
		})
	end
	if look.material == Enum.Material.Basalt and tier >= 3 then
		-- Las de piedra brillan un poco por dentro (si no, en sitios oscuros son solo una sombra).
		light(head, glow, 4, 0.5)
	end

	spawnBurst(body, glow)
	return model
end

-- ===== Huevos =====

type EggLook = { shell: Color3, spots: Color3, band: Color3, glow: Color3, material: Enum.Material }

local EGG_LOOKS: { [string]: EggLook } = {
	basico = {
		shell = Color3.fromRGB(236, 222, 196),
		spots = Color3.fromRGB(90, 180, 255),
		band = Color3.fromRGB(255, 200, 90),
		glow = Color3.fromRGB(120, 200, 255),
		material = Enum.Material.SmoothPlastic,
	},
	bosque = {
		shell = Color3.fromRGB(110, 190, 90),
		spots = Color3.fromRGB(230, 255, 170),
		band = Color3.fromRGB(110, 76, 48),
		glow = Color3.fromRGB(150, 255, 110),
		material = Enum.Material.SmoothPlastic,
	},
	volcan = {
		shell = Color3.fromRGB(46, 32, 36),
		spots = Color3.fromRGB(255, 120, 30),
		band = Color3.fromRGB(255, 70, 30),
		glow = Color3.fromRGB(255, 120, 40),
		material = Enum.Material.Basalt,
	},
	hielo = {
		shell = Color3.fromRGB(185, 225, 250),
		spots = Color3.fromRGB(255, 255, 255),
		band = Color3.fromRGB(90, 160, 230),
		glow = Color3.fromRGB(140, 220, 255),
		material = Enum.Material.Glacier,
	},
	tormenta = {
		shell = Color3.fromRGB(55, 50, 110),
		spots = Color3.fromRGB(255, 230, 70),
		band = Color3.fromRGB(110, 220, 255),
		glow = Color3.fromRGB(255, 225, 80),
		material = Enum.Material.SmoothPlastic,
	},
}

function PetModels.eggGlow(eggId: string): Color3
	local look = EGG_LOOKS[eggId] or EGG_LOOKS.basico
	return look.glow
end

-- Huevo de altura `height` con manchas, una banda y grietas escondidas (la animación las enseña).
function PetModels.egg(eggId: string, height: number): Model
	local look = EGG_LOOKS[eggId] or EGG_LOOKS.basico
	local model = Instance.new("Model")
	model.Name = `Egg_{eggId}`
	local w = height / 1.3

	local shell = newPart(model, "Shell", Enum.PartType.Block, Vector3.new(w, height, w), look.shell)
	shell.Material = look.material
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = shell
	model.PrimaryPart = shell

	-- Punto de la superficie del huevo a una altura (de -1 a 1) y un ángulo.
	local function surface(v: number, angle: number, inset: number): CFrame
		local radius = (w / 2) * math.sqrt(math.max(0, 1 - v * v)) - inset
		local position = Vector3.new(math.cos(angle) * radius, v * height / 2, math.sin(angle) * radius)
		return CFrame.lookAt(position, position * 2)
	end

	-- Manchas.
	local spotCount = 9
	for i = 1, spotCount do
		local angle = i * 2.4
		local v = ((i % 3) - 1) * 0.45 + 0.1
		local spot = newPart(model, "Spot", Enum.PartType.Ball, Vector3.new(0.22, 0.22, 0.06) * w, look.spots)
		spot.CFrame = surface(v, angle, 0.02 * w)
		if eggId == "volcan" then
			spot.Material = Enum.Material.Neon
		end
	end
	-- Banda alrededor (anillo de neón en el ecuador).
	local band =
		newPart(model, "Band", Enum.PartType.Cylinder, Vector3.new(0.08 * height, w * 1.02, w * 1.02), look.band)
	band.CFrame = CFrame.new(0, -0.05 * height, 0) * CFrame.Angles(0, 0, math.rad(90))
	band.Material = if eggId == "bosque" then Enum.Material.Wood else Enum.Material.Neon
	-- Detalles del Bosque: hojas en la punta.
	if eggId == "bosque" then
		for i = 0, 3 do
			local angle = i * math.pi / 2
			local leaf =
				newPart(model, "Leaf", Enum.PartType.Ball, Vector3.new(0.4, 0.08, 0.2) * w, Color3.fromRGB(70, 160, 60))
			leaf.CFrame = CFrame.new(math.cos(angle) * 0.12 * w, height * 0.48, math.sin(angle) * 0.12 * w)
				* CFrame.Angles(0, -angle, math.rad(25))
			leaf.Material = Enum.Material.LeafyGrass
		end
	end
	-- Grietas: escondidas hasta que la animación las enseñe (atributo "Order" = en qué golpe salen).
	for i = 1, 9 do
		local angle = i * 0.7 + 0.3
		local v = -0.2 + (i % 4) * 0.15
		local crack = newPart(model, "Crack", Enum.PartType.Block, Vector3.new(0.04, 0.28, 0.02) * w, look.glow)
		crack.Material = Enum.Material.Neon
		crack.CFrame = surface(v, angle, -0.01 * w) * CFrame.Angles(0, 0, math.rad((i * 47) % 90 - 45))
		crack.Transparency = 1
		crack:SetAttribute("Order", (i - 1) % 3 + 1)
	end
	return model
end

-- Efectos de mundo para un huevo expuesto (las partículas no se ven dentro de los ViewportFrame).
function PetModels.decorateEgg(model: Model, eggId: string)
	local shell = model.PrimaryPart
	if shell == nil then
		return
	end
	local glow = PetModels.eggGlow(eggId)
	light(shell, glow, 8, 0.5)
	emitter(shell, {
		Name = "EggSparkles",
		Color = ColorSequence.new(WHITE, glow),
		Size = NumberSequence.new(0.25, 0),
		Rate = 5,
		Lifetime = NumberRange.new(0.8, 1.6),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
	})
	if eggId == "volcan" then
		emitter(shell, {
			Name = "Embers",
			Color = ColorSequence.new(Color3.fromRGB(255, 220, 80), Color3.fromRGB(255, 80, 20)),
			Size = NumberSequence.new(0.3, 0),
			Rate = 12,
			Lifetime = NumberRange.new(1, 2),
			Speed = NumberRange.new(2, 5),
			Acceleration = Vector3.new(0, 3, 0),
			SpreadAngle = Vector2.new(30, 30),
		})
	end
end

return PetModels
