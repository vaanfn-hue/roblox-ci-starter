--!strict
-- PetModels: los modelos 3D de las mascotas y de los huevos, hechos con piezas, materiales y luces.
-- Los usan las mascotas que te siguen (PetWorld), los huevos del mapa (EggStands), la animación de
-- abrir huevos (EggHatch) y las tarjetas del panel. Cuanto más rara la mascota, más efectos lleva:
--   Rara: brillo · Épica: aura · Legendaria: halo dorado · Mítica: escudo de energía y gemas en órbita.
-- Los modelos se construyen alrededor del origen, mirando hacia -Z (como los personajes).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Pets = require(ReplicatedStorage.Shared.Pets)

local PetModels = {}

type Look = {
	size: number,
	body: Color3,
	accent: Color3,
	belly: Color3?,
	material: Enum.Material?, -- del cuerpo (por defecto plástico liso)
	ears: string?, -- "pointy" | "round" | "long" | "antlers" | "frog"
	horns: boolean?,
	wings: string?, -- "feather" | "dragon" | "butterfly" | "flame"
	tail: string?, -- "fluffy" | "thin" | "flame"
	eyes: Color3?, -- ojos brillantes de un color (en vez de blancos con pupila)
	extra: string?, -- "moon" | "leaves" | "lava" | "crest" | "heads" | "crown"
	glow: Color3?, -- color de luz y efectos
}

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.fromRGB(16, 12, 18)

local LOOKS: { [string]: Look } = {
	-- Huevo Básico
	perro = { size = 1.3, body = Color3.fromRGB(176, 128, 82), accent = Color3.fromRGB(110, 75, 45), ears = "long" },
	gato = {
		size = 1.3,
		body = Color3.fromRGB(240, 165, 80),
		accent = Color3.fromRGB(255, 235, 200),
		ears = "pointy",
		tail = "thin",
	},
	zorro = {
		size = 1.5,
		body = Color3.fromRGB(230, 105, 40),
		accent = Color3.fromRGB(250, 245, 240),
		belly = Color3.fromRGB(250, 245, 240),
		ears = "pointy",
		tail = "fluffy",
		glow = Color3.fromRGB(255, 150, 60),
	},
	buho = {
		size = 1.6,
		body = Color3.fromRGB(135, 90, 170),
		accent = Color3.fromRGB(230, 200, 120),
		belly = Color3.fromRGB(200, 170, 220),
		ears = "pointy",
		wings = "feather",
		eyes = Color3.fromRGB(255, 220, 90),
		glow = Color3.fromRGB(190, 120, 255),
	},
	dragon = {
		size = 2,
		body = Color3.fromRGB(60, 170, 95),
		accent = Color3.fromRGB(255, 200, 60),
		belly = Color3.fromRGB(240, 220, 140),
		horns = true,
		wings = "dragon",
		tail = "thin",
		glow = Color3.fromRGB(255, 200, 60),
	},
	-- Huevo del Bosque
	ciervo = {
		size = 1.5,
		body = Color3.fromRGB(150, 110, 70),
		accent = Color3.fromRGB(110, 170, 70),
		belly = Color3.fromRGB(235, 215, 180),
		ears = "antlers",
		extra = "leaves",
	},
	rana = {
		size = 1.5,
		body = Color3.fromRGB(40, 200, 110),
		accent = Color3.fromRGB(250, 220, 90),
		belly = Color3.fromRGB(200, 255, 190),
		material = Enum.Material.Glass,
		ears = "frog",
	},
	lobo = {
		size = 1.8,
		body = Color3.fromRGB(70, 80, 120),
		accent = Color3.fromRGB(170, 210, 255),
		belly = Color3.fromRGB(190, 200, 230),
		ears = "pointy",
		tail = "fluffy",
		eyes = Color3.fromRGB(120, 220, 255),
		extra = "moon",
		glow = Color3.fromRGB(120, 200, 255),
	},
	mariposa = {
		size = 1.6,
		body = Color3.fromRGB(70, 40, 110),
		accent = Color3.fromRGB(255, 120, 220),
		wings = "butterfly",
		eyes = Color3.fromRGB(255, 160, 240),
		glow = Color3.fromRGB(220, 120, 255),
	},
	ent = {
		size = 2.2,
		body = Color3.fromRGB(110, 76, 48),
		accent = Color3.fromRGB(90, 200, 90),
		material = Enum.Material.Wood,
		eyes = Color3.fromRGB(170, 255, 120),
		extra = "crown",
		glow = Color3.fromRGB(150, 255, 110),
	},
	-- Huevo de Lava
	salamandra = {
		size = 1.5,
		body = Color3.fromRGB(230, 70, 40),
		accent = Color3.fromRGB(255, 200, 40),
		belly = Color3.fromRGB(255, 170, 90),
		tail = "thin",
		extra = "lava",
	},
	golem = {
		size = 1.9,
		body = Color3.fromRGB(60, 46, 46),
		accent = Color3.fromRGB(255, 110, 30),
		material = Enum.Material.Basalt,
		eyes = Color3.fromRGB(255, 160, 40),
		extra = "lava",
	},
	fenix = {
		size = 1.8,
		body = Color3.fromRGB(255, 110, 30),
		accent = Color3.fromRGB(255, 220, 70),
		belly = Color3.fromRGB(255, 200, 90),
		wings = "flame",
		tail = "flame",
		eyes = Color3.fromRGB(255, 250, 200),
		extra = "crest",
		glow = Color3.fromRGB(255, 140, 40),
	},
	hidra = {
		size = 2.1,
		body = Color3.fromRGB(120, 30, 40),
		accent = Color3.fromRGB(255, 130, 40),
		belly = Color3.fromRGB(255, 170, 90),
		material = Enum.Material.Slate,
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(255, 210, 60),
		extra = "heads",
		glow = Color3.fromRGB(255, 100, 40),
	},
	titan = {
		size = 2.6,
		body = Color3.fromRGB(30, 20, 34),
		accent = Color3.fromRGB(255, 70, 160),
		material = Enum.Material.Basalt,
		horns = true,
		wings = "dragon",
		tail = "flame",
		eyes = Color3.fromRGB(255, 90, 200),
		extra = "lava",
		glow = Color3.fromRGB(255, 70, 180),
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

function PetModels.pet(kindId: string): Model?
	local look = LOOKS[kindId]
	local kind = Pets.kind(kindId)
	if look == nil or kind == nil then
		return nil
	end
	local tier = Pets.rarityTier(kind)
	local s = look.size
	local glow = look.glow or look.accent
	local model = Instance.new("Model")
	model.Name = kindId

	local body = newPart(model, "Body", Enum.PartType.Ball, Vector3.one * s, look.body)
	body.Material = look.material or Enum.Material.SmoothPlastic
	if body.Material == Enum.Material.Glass then
		body.Transparency = 0.15
		body.Reflectance = 0.15
	end
	model.PrimaryPart = body

	local function add(name: string, shape: Enum.PartType, size: Vector3, color: Color3, cf: CFrame): Part
		local p = newPart(model, name, shape, size * s, color)
		p.CFrame = CFrame.new(cf.Position * s) * cf.Rotation
		return p
	end
	local function neon(p: Part): Part
		p.Material = Enum.Material.Neon
		return p
	end

	-- Barriga.
	if look.belly then
		add("Belly", Enum.PartType.Ball, Vector3.new(0.7, 0.62, 0.4), look.belly, CFrame.new(0, -0.14, -0.24))
	end

	-- Ojos: blancos con pupila y brillo, o brillantes de un color (las más raras).
	for _, side in { -1, 1 } do
		if look.eyes then
			neon(add("Eye", Enum.PartType.Ball, Vector3.one * 0.24, look.eyes, CFrame.new(side * 0.2, 0.14, -0.42)))
		else
			add("Eye", Enum.PartType.Ball, Vector3.one * 0.28, WHITE, CFrame.new(side * 0.2, 0.12, -0.4))
			add("Pupil", Enum.PartType.Ball, Vector3.one * 0.16, BLACK, CFrame.new(side * 0.2, 0.12, -0.5))
			neon(add("Shine", Enum.PartType.Ball, Vector3.one * 0.06, WHITE, CFrame.new(side * 0.17, 0.17, -0.57)))
		end
	end
	-- Hocico.
	add("Snout", Enum.PartType.Ball, Vector3.new(0.3, 0.22, 0.3), look.accent, CFrame.new(0, -0.08, -0.46))
	-- Patitas.
	for _, side in { -1, 1 } do
		add("Foot", Enum.PartType.Ball, Vector3.new(0.26, 0.18, 0.3), look.body, CFrame.new(side * 0.24, -0.48, -0.08))
	end

	-- Orejas.
	local ears = look.ears
	for _, side in { -1, 1 } do
		if ears == "pointy" then
			add(
				"Ear",
				Enum.PartType.Wedge,
				Vector3.new(0.14, 0.38, 0.24),
				look.body:Lerp(BLACK, 0.2),
				CFrame.new(side * 0.26, 0.52, 0) * CFrame.Angles(0, math.rad(90), math.rad(side * 15))
			)
		elseif ears == "long" then
			add(
				"Ear",
				Enum.PartType.Block,
				Vector3.new(0.16, 0.42, 0.12),
				look.accent,
				CFrame.new(side * 0.42, 0.1, 0) * CFrame.Angles(0, 0, math.rad(side * 25))
			)
		elseif ears == "round" then
			add("Ear", Enum.PartType.Ball, Vector3.one * 0.26, look.body, CFrame.new(side * 0.3, 0.46, 0))
		elseif ears == "frog" then
			-- Ojos saltones de rana encima de la cabeza.
			add("FrogEye", Enum.PartType.Ball, Vector3.one * 0.3, look.body, CFrame.new(side * 0.22, 0.46, -0.16))
			add("FrogPupil", Enum.PartType.Ball, Vector3.one * 0.16, BLACK, CFrame.new(side * 0.22, 0.5, -0.3))
		elseif ears == "antlers" then
			local base = CFrame.new(side * 0.2, 0.5, 0.02) * CFrame.Angles(0, 0, math.rad(side * -20))
			add("Antler", Enum.PartType.Block, Vector3.new(0.08, 0.5, 0.08), look.accent, base * CFrame.new(0, 0.2, 0))
			add(
				"Antler",
				Enum.PartType.Block,
				Vector3.new(0.07, 0.28, 0.07),
				look.accent,
				base * CFrame.new(side * 0.1, 0.35, 0) * CFrame.Angles(0, 0, math.rad(side * -50))
			)
		end
	end
	if look.horns then
		for _, side in { -1, 1 } do
			local horn = add(
				"Horn",
				Enum.PartType.Wedge,
				Vector3.new(0.12, 0.42, 0.2),
				look.accent,
				CFrame.new(side * 0.2, 0.56, 0.06) * CFrame.Angles(math.rad(-20), math.rad(90), math.rad(side * 10))
			)
			horn.Material = Enum.Material.Foil
		end
	end

	-- Alas.
	local wings = look.wings
	if wings then
		for _, side in { -1, 1 } do
			local base = CFrame.new(side * 0.55, 0.15, 0.12) * CFrame.Angles(0, 0, math.rad(side * 28))
			if wings == "butterfly" then
				for i, size in { Vector3.new(0.9, 0.05, 0.7), Vector3.new(0.6, 0.05, 0.5) } do
					local w = add(
						"Wing",
						Enum.PartType.Ball,
						size,
						if i == 1 then look.accent else Color3.fromRGB(120, 200, 255),
						base * CFrame.new(side * 0.2, if i == 1 then 0.12 else -0.2, if i == 1 then 0 else 0.2)
					)
					w.Material = Enum.Material.Neon
					w.Transparency = 0.25
				end
			else
				local color = if wings == "feather" then look.accent elseif wings == "flame" then glow else look.accent
				local w = add("Wing", Enum.PartType.Wedge, Vector3.new(0.08, 0.5, 0.75), color, base)
				if wings == "flame" then
					w.Material = Enum.Material.Neon
					w.Transparency = 0.15
				elseif wings == "dragon" then
					w.Material = Enum.Material.Fabric
				end
			end
		end
	end

	-- Cola.
	if look.tail then
		local tail = add(
			"Tail",
			Enum.PartType.Ball,
			if look.tail == "fluffy" then Vector3.new(0.34, 0.34, 0.6) else Vector3.new(0.14, 0.14, 0.55),
			if look.tail == "flame"
				then glow
				elseif look.tail == "fluffy" then look.belly or look.accent
				else look.body,
			CFrame.new(0, -0.1, 0.55) * CFrame.Angles(math.rad(-30), 0, 0)
		)
		if look.tail == "flame" then
			tail.Material = Enum.Material.Neon
		end
	end

	-- Detalles de cada una.
	local extra = look.extra
	if extra == "moon" then
		neon(
			add(
				"Moon",
				Enum.PartType.Cylinder,
				Vector3.new(0.04, 0.2, 0.2),
				look.accent,
				CFrame.new(0, 0.32, -0.38) * CFrame.Angles(0, math.rad(90), 0)
			)
		)
	elseif extra == "leaves" then
		for i = 0, 2 do
			local angle = math.rad(-40 + i * 40)
			add(
				"Leaf",
				Enum.PartType.Ball,
				Vector3.new(0.22, 0.06, 0.14),
				Color3.fromRGB(90, 190, 80):Lerp(look.accent, i / 2),
				CFrame.new(math.sin(angle) * 0.28, 0.42, math.cos(angle) * 0.1 + 0.05)
					* CFrame.Angles(0, angle, math.rad(20))
			)
		end
	elseif extra == "crown" then
		for i = 0, 6 do
			local angle = i / 7 * math.pi * 2
			local leaf = add(
				"CrownLeaf",
				Enum.PartType.Ball,
				Vector3.new(0.36, 0.2, 0.36),
				look.accent:Lerp(Color3.fromRGB(40, 140, 60), (i % 2) * 0.5),
				CFrame.new(math.cos(angle) * 0.3, 0.5 + (i % 2) * 0.08, math.sin(angle) * 0.3)
			)
			leaf.Material = Enum.Material.LeafyGrass
		end
		neon(
			add(
				"Blossom",
				Enum.PartType.Ball,
				Vector3.one * 0.16,
				Color3.fromRGB(255, 160, 220),
				CFrame.new(0.12, 0.66, -0.1)
			)
		)
	elseif extra == "lava" then
		-- Vetas de lava por el cuerpo.
		for i = 0, 4 do
			local angle = math.rad(i * 72 + 20)
			neon(
				add(
					"LavaVein",
					Enum.PartType.Block,
					Vector3.new(0.05, 0.42, 0.05),
					look.accent,
					CFrame.new(math.cos(angle) * 0.47, 0, math.sin(angle) * 0.47)
						* CFrame.Angles(0, -angle, math.rad(20))
				)
			)
		end
	elseif extra == "crest" then
		for i = 0, 2 do
			neon(
				add(
					"Crest",
					Enum.PartType.Wedge,
					Vector3.new(0.08, 0.3 - i * 0.06, 0.18),
					look.accent:Lerp(glow, i / 2),
					CFrame.new(0, 0.52 - i * 0.05, 0.02 + i * 0.12) * CFrame.Angles(math.rad(-20 - i * 10), 0, 0)
				)
			)
		end
	elseif extra == "heads" then
		-- Dos cabezas más pequeñas a los lados.
		for _, side in { -1, 1 } do
			local head = CFrame.new(side * 0.52, 0.42, -0.12)
			add("Head", Enum.PartType.Ball, Vector3.one * 0.42, look.body, head).Material = look.material
				or Enum.Material.SmoothPlastic
			neon(
				add(
					"HeadEye",
					Enum.PartType.Ball,
					Vector3.one * 0.09,
					look.eyes or WHITE,
					head * CFrame.new(side * 0.04, 0.05, -0.18)
				)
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
		local segments = 12
		for i = 0, segments - 1 do
			local angle = i / segments * math.pi * 2
			neon(
				add(
					"Halo",
					Enum.PartType.Block,
					Vector3.new(0.18, 0.05, 0.07),
					haloColor,
					CFrame.new(math.cos(angle) * 0.3, 0.85, math.sin(angle) * 0.3)
						* CFrame.Angles(0, -angle + math.pi / 2, 0)
				)
			)
		end
	end
	if tier >= 6 then
		-- Escudo de energía y gemas en órbita.
		local shield = add("Shield", Enum.PartType.Ball, Vector3.one * 1.35, glow, CFrame.new())
		shield.Material = Enum.Material.ForceField
		shield.Transparency = 0.1
		for i = 0, 2 do
			local angle = i / 3 * math.pi * 2
			local gem = neon(
				add(
					"Gem",
					Enum.PartType.Block,
					Vector3.one * 0.16,
					if i == 1 then Color3.fromRGB(120, 220, 255) else glow,
					CFrame.new(math.cos(angle) * 0.9, 0.2, math.sin(angle) * 0.9)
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

	-- Estallido al aparecer (PetWorld lo dispara cuando ya está colocada).
	emitter(body, {
		Name = "SpawnBurst",
		Color = ColorSequence.new(WHITE, glow),
		Size = NumberSequence.new(0.5, 0),
		Rate = 0,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(6, 14),
		SpreadAngle = Vector2.new(180, 180),
	})
	return model
end

-- ===== Huevos =====

type EggLook = { shell: Color3, spots: Color3, band: Color3, glow: Color3, material: Enum.Material }

local EGG_LOOKS: { [string]: EggLook } = {
	basico = {
		shell = Color3.fromRGB(250, 240, 215),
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
	local band = newPart(
		model,
		"Band",
		Enum.PartType.Cylinder,
		Vector3.new(0.08 * height, w * 1.02, w * 1.02),
		look.band
	)
	band.CFrame = CFrame.new(0, -0.05 * height, 0) * CFrame.Angles(0, 0, math.rad(90))
	band.Material = if eggId == "bosque" then Enum.Material.Wood else Enum.Material.Neon
	-- Detalles del Bosque: hojas en la punta.
	if eggId == "bosque" then
		for i = 0, 3 do
			local angle = i * math.pi / 2
			local leaf = newPart(
				model,
				"Leaf",
				Enum.PartType.Ball,
				Vector3.new(0.4, 0.08, 0.2) * w,
				Color3.fromRGB(70, 160, 60)
			)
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
	light(shell, glow, 14, 1.6)
	emitter(shell, {
		Name = "EggSparkles",
		Color = ColorSequence.new(WHITE, glow),
		Size = NumberSequence.new(0.35, 0),
		Rate = 10,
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
