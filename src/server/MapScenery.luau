--!strict
-- MapScenery: el decorado fijo de los mapas Glaciar y Tormenta (el del Volcán está en WorldDressing).
-- Nada se pisa ni choca, y todo queda a más de 90 studs del centro: fuera de la zona de construcción.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TowerMaps = require(ReplicatedStorage.Shared.TowerMaps)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local MapScenery = {}

local SEED = 20261222
local rng = Random.new(SEED)

local function prop(parent: Instance, props: { [string]: any }): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		part.Shape = props.Shape -- antes que el tamaño
	end
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = parent
	return part
end

local function emitter(parent: Instance, props: { [string]: any })
	local e = Instance.new("ParticleEmitter")
	for key, value in props do
		(e :: any)[key] = value
	end
	e.Parent = parent
end

local function light(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

-- Punto a `radius` studs del centro, en el ángulo `angle` y a la altura `y`.
local function around(center: Vector3, angle: number, radius: number, y: number): Vector3
	return center + Vector3.new(math.cos(angle) * radius, y, math.sin(angle) * radius)
end

-- ===== Glaciar: un valle de hielo cerrado, con agujas, bloques a la deriva, aurora y nieve =====

local function glacier(parent: Instance, center: Vector3)
	local terrain = Workspace.Terrain
	for layer = 0, 4 do
		local radius = 135 + layer * 11
		local size = 44 - layer * 4
		local count = math.ceil(2 * math.pi * radius / (size * 1.1))
		for i = 1, count do
			local angle = (i + rng:NextNumber(-0.3, 0.3)) / count * math.pi * 2
			local roll = rng:NextNumber()
			local material = if layer >= 3 or roll < 0.35
				then Enum.Material.Snow
				elseif roll < 0.85 then Enum.Material.Glacier
				else Enum.Material.Ice
			local position = around(center, angle, radius, -30 + layer * 30 + rng:NextNumber(-7, 7))
			terrain:FillBall(position, size * rng:NextNumber(0.85, 1.15), material)
		end
	end
	-- Agua helada del fondo.
	prop(parent, {
		Name = "IceLake",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Ice,
		Color = Color3.fromRGB(16, 84, 150),
		Size = Vector3.new(2, 236, 236),
		CFrame = CFrame.new(center + Vector3.new(0, TowerRound.lavaStart() - 6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
	})
	-- Agujas de hielo inclinadas, en grupos de dos.
	for i = 1, 14 do
		local angle = i / 14 * math.pi * 2 + rng:NextNumber(-0.12, 0.12)
		for k = 0, 1 do
			local height = rng:NextNumber(34, 62) * (1 - k * 0.4)
			local width = rng:NextNumber(6, 10) * (1 - k * 0.3)
			local base = around(center, angle + k * 0.07, rng:NextNumber(98, 110), 14)
			local lean = CFrame.new(base)
				* CFrame.Angles(0, -angle, 0)
				* CFrame.Angles(0, 0, math.rad(-rng:NextNumber(6, 20)))
			prop(parent, {
				Name = "IceSpire",
				Material = Enum.Material.Glacier,
				Color = Color3.fromRGB(150, 210, 245),
				Size = Vector3.new(width, height, width),
				CFrame = lean * CFrame.new(0, height / 2, 0) * CFrame.Angles(0, rng:NextNumber(0, 1.5), 0),
			})
			prop(parent, {
				Name = "IceTip",
				Material = Enum.Material.Ice,
				Color = Color3.fromRGB(215, 242, 255),
				Size = Vector3.new(width * 0.6, height * 0.35, width * 0.6),
				CFrame = lean * CFrame.new(0, height * 1.12, 0) * CFrame.Angles(0, math.rad(45), 0),
			})
		end
	end
	-- Bloques de hielo que flotan, con brillo por debajo.
	for i = 1, 12 do
		local size = rng:NextNumber(4, 9)
		local position = around(center, i / 12 * math.pi * 2, rng:NextNumber(94, 104), rng:NextNumber(50, 100))
		local model = Instance.new("Model")
		model.Name = "FloatingIce"
		local body = prop(model, {
			Name = "Ice",
			Material = Enum.Material.Ice,
			Color = Color3.fromRGB(170, 225, 250),
			Size = Vector3.new(size, size * 0.8, size),
			CFrame = CFrame.new(position) * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6), 0),
		})
		prop(model, {
			Name = "Snow",
			Material = Enum.Material.Snow,
			Color = Color3.fromRGB(240, 248, 255),
			Size = Vector3.new(size * 1.05, size * 0.2, size * 1.05),
			CFrame = body.CFrame * CFrame.new(0, size * 0.45, 0),
		})
		if i % 3 == 0 then
			light(body, Color3.fromRGB(90, 200, 255), size * 4, 1)
		end
		model.PrimaryPart = body
		model.Parent = parent
		CollectionService:AddTag(model, "ChaosBob")
	end
	-- Aurora: cintas translúcidas en lo alto.
	local colors = { Color3.fromRGB(60, 230, 160), Color3.fromRGB(70, 200, 240), Color3.fromRGB(150, 110, 255) }
	for band = 1, 3 do
		for i = 1, 9 do
			local x = (i - 5) * 42
			local z = -130 + band * 70 + math.sin(i * 0.9 + band) * 26
			local nextZ = -130 + band * 70 + math.sin((i + 1) * 0.9 + band) * 26
			local from = center + Vector3.new(x, 225 + band * 14, z)
			local to = center + Vector3.new(x + 42, 225 + band * 14, nextZ)
			prop(parent, {
				Name = "Aurora",
				Material = Enum.Material.Neon,
				Color = colors[band],
				Transparency = 0.72,
				Size = Vector3.new(0.4, 30, (to - from).Magnitude + 0.5),
				CFrame = CFrame.lookAt((from + to) / 2, to),
			})
		end
	end
	-- Nieve sobre toda la arena.
	local snow = prop(parent, {
		Name = "Snowfall",
		Transparency = 1,
		Size = Vector3.new(170, 1, 170),
		Position = center + Vector3.new(0, 125, 0),
	})
	emitter(snow, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.new(1, 1, 1)),
		Size = NumberSequence.new(0.45, 0.3),
		Transparency = NumberSequence.new(0.1, 0.5),
		Rate = 130,
		Lifetime = NumberRange.new(7, 9),
		Speed = NumberRange.new(9, 14),
		SpreadAngle = Vector2.new(18, 18),
		EmissionDirection = Enum.NormalId.Bottom,
	})
end

-- ===== Tormenta: islas en el cielo dentro de un anillo de nubes negras, con lluvia =====

local function cloud(parent: Instance, position: Vector3, size: Vector3, color: Color3)
	local part = prop(parent, {
		Name = "StormCloud",
		Material = Enum.Material.SmoothPlastic,
		Color = color,
		Size = size,
		CFrame = CFrame.new(position) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
	})
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
end

local function storm(parent: Instance, center: Vector3)
	local dark, pale = Color3.fromRGB(38, 38, 58), Color3.fromRGB(96, 94, 132)
	-- Pared de nubes: más claras arriba. Tapa el horizonte.
	for layer = 0, 5 do
		local count = 15
		for i = 1, count do
			local angle = (i + layer * 0.5 + rng:NextNumber(-0.2, 0.2)) / count * math.pi * 2
			local width = rng:NextNumber(74, 100)
			cloud(
				parent,
				around(center, angle, 165 + layer * 9, -12 + layer * 32),
				Vector3.new(width, rng:NextNumber(40, 58), width * 0.8),
				dark:Lerp(pale, layer / 5 * 0.8 + rng:NextNumber(0, 0.2))
			)
		end
	end
	-- Suelo de nubes.
	prop(parent, {
		Name = "CloudFloor",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.SmoothPlastic,
		Color = Color3.fromRGB(30, 26, 52),
		Size = Vector3.new(2, 360, 360),
		CFrame = CFrame.new(center + Vector3.new(0, TowerRound.lavaStart() - 10, 0))
			* CFrame.Angles(0, 0, math.rad(90)),
	})
	-- Islas flotantes con hierba, roca por debajo y un cristal cargado.
	for i = 1, 9 do
		local size = rng:NextNumber(13, 22)
		local position = around(center, i / 9 * math.pi * 2 + 0.2, rng:NextNumber(100, 116), rng:NextNumber(36, 92))
		local yaw = CFrame.Angles(0, rng:NextNumber(0, 6), 0)
		local model = Instance.new("Model")
		model.Name = "StormIsle"
		local top = prop(model, {
			Name = "Grass",
			Material = Enum.Material.Grass,
			Color = Color3.fromRGB(78, 112, 96),
			Size = Vector3.new(size, 2, size * 0.8),
			CFrame = CFrame.new(position) * yaw,
		})
		for k = 1, 3 do
			prop(model, {
				Name = "Rock",
				Material = Enum.Material.Slate,
				Color = Color3.fromRGB(72, 70, 92),
				Size = Vector3.new(size * (1 - k * 0.24), size * 0.3, size * (0.82 - k * 0.2)),
				CFrame = CFrame.new(position - Vector3.new(0, size * 0.26 * k - 1, 0))
					* yaw
					* CFrame.Angles(0, k * 0.4, 0),
			})
		end
		local shard = prop(model, {
			Name = "Shard",
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(120, 130, 235),
			Size = Vector3.new(1.6, size * 0.4, 1.6),
			CFrame = CFrame.new(position + Vector3.new(size * 0.15, size * 0.2, 0)) * CFrame.Angles(0.2, 0.8, 0.15),
		})
		if i % 3 == 0 then
			light(shard, Color3.fromRGB(130, 140, 255), 34, 1.2)
		end
		model.PrimaryPart = top
		model.Parent = parent
		CollectionService:AddTag(model, "ChaosBob")
	end
	-- Lluvia sobre toda la arena.
	local rain = prop(parent, {
		Name = "Rain",
		Transparency = 1,
		Size = Vector3.new(170, 1, 170),
		Position = center + Vector3.new(0, 130, 0),
	})
	emitter(rain, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(180, 200, 240)),
		Size = NumberSequence.new(0.5),
		Squash = NumberSequence.new(2.2),
		Transparency = NumberSequence.new(0.45),
		Rate = 220,
		Lifetime = NumberRange.new(1.2, 1.4),
		Speed = NumberRange.new(85, 100),
		SpreadAngle = Vector2.new(3, 3),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		EmissionDirection = Enum.NormalId.Bottom,
	})
end

function MapScenery.build(decor: Instance)
	rng = Random.new(SEED)
	local builders = { glaciar = glacier, tormenta = storm }
	for id, build in builders do
		local map = TowerMaps.get(id)
		local folder = Instance.new("Folder")
		folder.Name = `Map_{id}`
		build(folder, Vector3.new(map.x, 0, map.z))
		folder.Parent = decor
	end
end

return MapScenery
