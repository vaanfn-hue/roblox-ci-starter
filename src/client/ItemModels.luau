--!strict
-- ItemModels: los modelos 3D de los objetos de Torres del Caos, hechos con piezas.
-- Un solo modelo por objeto para todo: la casilla del inventario, la mano del jugador (TowerHeld), lo
-- que sale volando (TowerFeel) y las vistas previas de las tiendas.
-- Estilo común: metal oscuro forjado en el volcán, remates de oro y un brillo del color del objeto.
-- Una skin (Shop, ranura "tool") cambia el metal, los remates y el brillo; nunca la forma ni las reglas.
-- Se construyen alrededor del origen, de unos 2,5 studs y mirando hacia +Z.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shop = require(ReplicatedStorage.Shared.Shop)

local ItemModels = {}

-- Color de cada objeto (casilla, brillo y dibujo).
ItemModels.COLORS = {
	bloques = Color3.fromRGB(255, 150, 60),
	empujon = Color3.fromRGB(255, 80, 80),
	plataforma = Color3.fromRGB(170, 110, 255),
	escudo = Color3.fromRGB(70, 190, 255),
	escalera = Color3.fromRGB(90, 220, 120),
	bomba = Color3.fromRGB(255, 200, 60),
	arpon = Color3.fromRGB(255, 70, 90),
	gancho = Color3.fromRGB(90, 220, 255),
	cambiazo = Color3.fromRGB(200, 90, 255),
	agujero = Color3.fromRGB(255, 170, 30),
} :: { [string]: Color3 }

type Palette = {
	metal: Color3,
	material: Enum.Material,
	trim: Color3,
	glow: Color3,
}

local WHITE = Color3.new(1, 1, 1)
local LEATHER = Color3.fromRGB(96, 58, 40)
local STONE = Color3.fromRGB(140, 126, 142)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- los cilindros van a lo largo de X: así quedan de pie
local FACING = CFrame.Angles(0, math.rad(90), 0) -- disco mirando hacia +Z

local function rgb(values: { number }?, fallback: Color3): Color3
	return if values then Color3.fromRGB(values[1], values[2], values[3]) else fallback
end

local function paletteOf(itemId: string, skin: Shop.Item?): Palette
	local glow = ItemModels.COLORS[itemId] or WHITE
	if skin == nil or skin.slot ~= "tool" then
		return {
			metal = Color3.fromRGB(96, 92, 114),
			material = Enum.Material.Metal,
			trim = Color3.fromRGB(240, 184, 72),
			glow = glow,
		}
	end
	local metal = rgb(skin.color, WHITE)
	local shine = rgb(skin.color2, glow)
	return {
		metal = metal,
		material = (Enum.Material :: any)[skin.material or "Metal"] or Enum.Material.Metal,
		trim = shine:Lerp(Color3.new(), 0.35),
		glow = shine,
	}
end

local function part(
	model: Instance,
	shape: Enum.PartType,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	cf: CFrame
): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = material
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

-- Varilla entre dos puntos.
local function rod(model: Instance, a: Vector3, b: Vector3, thick: number, color: Color3, material: Enum.Material): Part
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b, if math.abs((b - a).Unit.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis)
	local size = Vector3.new(length + thick * 0.35, thick, thick)
	return part(model, Enum.PartType.Cylinder, size, color, material, cf * CFrame.Angles(0, math.rad(90), 0))
end

-- Cadena de varillas que pasa por varios puntos (ganchos, mechas y cuerdas).
local function bend(model: Instance, points: { Vector3 }, thick: number, color: Color3, material: Enum.Material)
	for i = 1, #points - 1 do
		rod(model, points[i], points[i + 1], thick, color, material)
	end
end

-- Punta de flecha plana: dos cuñas espalda con espalda, con la punta hacia +Y de `cf`.
local function tip(
	model: Instance,
	cf: CFrame,
	width: number,
	height: number,
	thick: number,
	color: Color3,
	material: Enum.Material
)
	local size = Vector3.new(thick, height, width / 2)
	for _, side in { -1, 1 } do
		local half = cf * CFrame.new(side * width / 4, 0, 0) * CFrame.Angles(0, math.rad(-side * 90), 0)
		part(model, Enum.PartType.Wedge, size, color, material, half)
	end
end

-- Anillo de `n` tramos en el plano XZ de `cf`; el color va de `from` a `to` y vuelve.
function ItemModels.ring(
	model: Instance,
	cf: CFrame,
	radius: number,
	thick: number,
	n: number,
	from: Color3,
	to: Color3,
	material: Enum.Material
)
	local length = 2 * math.pi * radius / n * 1.08
	for i = 0, n - 1 do
		local t = i / n
		local color = from:Lerp(to, 1 - math.abs(t * 2 - 1))
		local place = cf * CFrame.Angles(0, t * math.pi * 2, 0) * CFrame.new(0, 0, radius)
		part(model, Enum.PartType.Block, Vector3.new(length, thick, thick), color, material, place)
	end
end

local Block, Ball, Cylinder = Enum.PartType.Block, Enum.PartType.Ball, Enum.PartType.Cylinder
local Neon, Smooth, Foil = Enum.Material.Neon, Enum.Material.SmoothPlastic, Enum.Material.Foil

-- Sillar de piedra con una veta de luz alrededor y las esquinas de metal.
local function brick(model: Model, at: CFrame, size: Vector3, p: Palette)
	part(model, Block, size, STONE, Enum.Material.Slate, at)
	part(model, Block, Vector3.new(size.X * 1.02, size.Y * 0.12, size.Z * 1.02), p.glow, Neon, at)
	for _, y in { -1, 1 } do
		local cap = Vector3.new(size.X * 1.05, size.Y * 0.14, size.Z * 1.05)
		part(model, Block, cap, p.metal, p.material, at * CFrame.new(0, y * size.Y * 0.44, 0))
	end
end

type Builder = (model: Model, p: Palette) -> ()

local BUILD: { [string]: Builder } = {
	-- Tres sillares apilados.
	bloques = function(model, p)
		brick(model, CFrame.new(-0.6, -0.55, 0), Vector3.one * 1.12, p)
		brick(model, CFrame.new(0.6, -0.55, 0) * CFrame.Angles(0, math.rad(8), 0), Vector3.one * 1.12, p)
		brick(model, CFrame.new(0, 0.6, 0) * CFrame.Angles(0, math.rad(-14), 0), Vector3.one * 1.12, p)
	end,

	-- Guantelete de forja: puño cerrado hacia +X con nudillos encendidos.
	empujon = function(model, p)
		part(model, Cylinder, Vector3.new(0.95, 1.15, 1.15), p.metal, p.material, CFrame.new(-0.85, 0, 0))
		part(model, Cylinder, Vector3.new(0.2, 1.35, 1.35), p.trim, Foil, CFrame.new(-1.25, 0, 0))
		part(model, Cylinder, Vector3.new(0.16, 1.28, 1.28), p.glow, Neon, CFrame.new(-0.5, 0, 0))
		part(model, Ball, Vector3.one * 1.5, p.metal, Smooth, CFrame.new(0.1, 0, 0))
		part(model, Block, Vector3.new(0.75, 1.15, 1.25), p.metal, p.material, CFrame.new(0.4, 0, 0))
		for i = -1, 1 do
			local z = i * 0.42
			part(model, Ball, Vector3.one * 0.5, p.trim, Foil, CFrame.new(0.78, 0.36, z))
			part(model, Ball, Vector3.one * 0.34, p.glow, Neon, CFrame.new(0.94, 0.42, z))
			part(model, Block, Vector3.new(0.34, 0.7, 0.34), p.metal, Smooth, CFrame.new(0.76, -0.15, z))
		end
		rod(model, Vector3.new(0.05, 0.1, 0.75), Vector3.new(0.7, -0.15, 0.72), 0.36, p.metal, Smooth)
	end,

	-- Losa de baldosas sobre un marco de metal, con luz por debajo.
	plataforma = function(model, p)
		part(model, Block, Vector3.new(2.3, 0.18, 2.3), p.metal, p.material, CFrame.new(0, -0.12, 0))
		part(model, Block, Vector3.new(2.02, 0.12, 2.02), p.glow, Neon, CFrame.new(0, 0, 0))
		for x = -1, 1 do
			for z = -1, 1 do
				local tone = if (x + z) % 2 == 0 then STONE else STONE:Lerp(p.glow, 0.35)
				local at = CFrame.new(x * 0.68, 0.1, z * 0.68)
				part(model, Block, Vector3.new(0.6, 0.18, 0.6), tone, Enum.Material.Slate, at)
			end
		end
		for _, x in { -1, 1 } do
			for _, z in { -1, 1 } do
				local at = CFrame.new(x * 1.08, 0, z * 1.08) * UPRIGHT
				part(model, Cylinder, Vector3.new(0.42, 0.34, 0.34), p.trim, Foil, at)
			end
		end
		tip(model, CFrame.new(0, -0.5, 0) * CFrame.Angles(math.pi, 0, 0), 0.7, 0.5, 0.5, p.glow, Neon)
	end,

	-- Rodela: disco de metal con aro de oro, cruz y una gema de energía.
	escudo = function(model, p)
		part(model, Cylinder, Vector3.new(0.18, 2.35, 2.35), p.trim, Foil, FACING)
		part(model, Cylinder, Vector3.new(0.24, 2.05, 2.05), p.glow, Neon, FACING)
		part(model, Cylinder, Vector3.new(0.3, 1.9, 1.9), p.metal, p.material, FACING)
		for i = 0, 3 do
			local spoke = CFrame.Angles(0, 0, math.rad(45 * i))
			part(model, Block, Vector3.new(0.16, 1.9, 0.38), p.trim:Lerp(p.metal, 0.35), Foil, spoke)
		end
		for i = 0, 7 do
			local angle = math.rad(i * 45 + 22.5)
			local at = CFrame.new(math.cos(angle) * 1.05, math.sin(angle) * 1.05, 0.1)
			part(model, Ball, Vector3.one * 0.2, p.trim, Foil, at)
		end
		part(model, Cylinder, Vector3.new(0.46, 0.95, 0.95), p.trim, Foil, FACING)
		part(model, Ball, Vector3.one * 0.74, p.glow, Neon, CFrame.new(0, 0, 0.14))
		part(model, Ball, Vector3.one * 0.2, WHITE, Neon, CFrame.new(-0.12, 0.14, 0.44))
	end,

	-- Tramo de escalera de piedra con el canto de cada peldaño encendido.
	escalera = function(model, p)
		for i = 0, 3 do
			local x, height = -0.84 + i * 0.56, 0.5 * (i + 1)
			local tone = STONE:Lerp(WHITE, i * 0.05)
			local at = CFrame.new(x, -1 + height / 2, 0)
			part(model, Block, Vector3.new(0.56, height, 1.3), tone, Enum.Material.Slate, at)
			local top = -1 + height
			part(model, Block, Vector3.new(0.6, 0.12, 1.42), p.metal, p.material, CFrame.new(x, top, 0))
			part(model, Block, Vector3.new(0.1, 0.13, 1.44), p.glow, Neon, CFrame.new(x - 0.28, top, 0))
		end
		for _, z in { -0.72, 0.72 } do
			rod(model, Vector3.new(-1.1, -0.35, z), Vector3.new(1.1, 1.45, z), 0.12, p.trim, Foil)
		end
	end,

	-- Bomba de hierro con aro de oro, grietas al rojo y la mecha encendida.
	bomba = function(model, p)
		local center = Vector3.new(0, -0.25, 0)
		part(model, Ball, Vector3.one * 1.9, p.metal, Smooth, CFrame.new(center)).Reflectance = 0.06
		ItemModels.ring(model, CFrame.new(center), 0.95, 0.17, 16, p.trim, p.trim, Foil)
		for i = 0, 4 do
			-- Grietas: trazos en zigzag pegados a la superficie.
			local angle, side = math.rad(i * 72 + 20), if i % 2 == 0 then 1 else -1
			local points = {}
			for j = 0, 2 do
				local turn = angle + (j % 2) * 0.28
				local rise = math.rad(side * (18 + j * 17))
				local flat = math.cos(rise)
				local out = Vector3.new(math.cos(turn) * flat, math.sin(rise), math.sin(turn) * flat)
				table.insert(points, center + out * 0.94)
			end
			bend(model, points, 0.09, p.glow, Neon)
		end
		part(model, Cylinder, Vector3.new(0.34, 0.72, 0.72), p.trim, Foil, CFrame.new(0, 0.72, 0) * UPRIGHT)
		local fuse = { Vector3.new(0, 0.85, 0), Vector3.new(0.05, 1.12, 0), Vector3.new(0.24, 1.3, 0) }
		bend(model, fuse, 0.13, Color3.fromRGB(205, 180, 140), Enum.Material.Fabric)
		local spark = part(model, Ball, Vector3.one * 0.3, Color3.fromRGB(255, 225, 130), Neon, CFrame.new(fuse[3]))
		spark.Name = "Spark"
	end,

	-- Arpón de ballenero (apunta a +X): asta con cuero, collar de oro y punta con dos arponcillos.
	arpon = function(model, p)
		local steel = p.metal:Lerp(WHITE, 0.5)
		rod(model, Vector3.new(-1.7, 0, 0), Vector3.new(0.85, 0, 0), 0.2, LEATHER, Enum.Material.Wood)
		for i = 0, 3 do
			local at = CFrame.new(-0.72 + i * 0.2, 0, 0)
			part(model, Cylinder, Vector3.new(0.12, 0.27, 0.27), Color3.fromRGB(50, 30, 28), Enum.Material.Fabric, at)
		end
		part(model, Cylinder, Vector3.new(0.34, 0.4, 0.4), p.trim, Foil, CFrame.new(0.78, 0, 0))
		part(model, Cylinder, Vector3.new(0.12, 0.46, 0.46), p.glow, Neon, CFrame.new(0.98, 0, 0))
		local ahead = CFrame.Angles(0, 0, math.rad(-90))
		tip(model, CFrame.new(1.62, 0, 0) * ahead, 0.72, 1.15, 0.16, steel, p.material)
		tip(model, CFrame.new(1.5, 0, 0) * ahead, 0.3, 0.75, 0.2, p.glow, Neon)
		for _, side in { -1, 1 } do
			-- Los arponcillos miran hacia atrás: por eso no se suelta.
			local barb = CFrame.new(0.98, side * 0.36, 0) * CFrame.Angles(0, 0, math.rad(90 - side * 28))
			tip(model, barb, 0.24, 0.62, 0.14, steel, p.material)
		end
		part(model, Ball, Vector3.one * 0.3, p.trim, Foil, CFrame.new(-1.72, 0, 0))
		local eye = CFrame.new(-1.98, 0, 0) * CFrame.Angles(math.rad(90), 0, 0)
		ItemModels.ring(model, eye, 0.2, 0.08, 8, steel, steel, Foil)
	end,

	-- Rezón (garfios hacia arriba): cuatro garras curvas, collar de oro y un rollo de cuerda de energía.
	gancho = function(model, p)
		local steel = p.metal:Lerp(WHITE, 0.5)
		rod(model, Vector3.new(0, -1.1, 0), Vector3.new(0, 0.75, 0), 0.24, steel, p.material)
		for i = 0, 3 do
			local turn = CFrame.Angles(0, math.rad(45 + i * 90), 0)
			local claw = {}
			for _, point in { { 0.05, 0.7 }, { 0.42, 1.05 }, { 0.85, 0.95 }, { 1.05, 0.55 } } do
				table.insert(claw, turn * Vector3.new(point[1], point[2], 0))
			end
			bend(model, claw, 0.2, steel, p.material)
			local down = turn * CFrame.new(1.07, 0.3, 0) * CFrame.Angles(math.pi, 0, 0)
			tip(model, down, 0.26, 0.46, 0.16, p.trim, Foil)
		end
		part(model, Ball, Vector3.one * 0.5, p.glow, Neon, CFrame.new(0, 0.86, 0))
		part(model, Cylinder, Vector3.new(0.22, 0.48, 0.48), p.trim, Foil, CFrame.new(0, 0.42, 0) * UPRIGHT)
		for i = 0, 2 do
			ItemModels.ring(model, CFrame.new(0, -0.75 + i * 0.2, 0), 0.34, 0.16, 10, p.glow, p.trim, Neon)
		end
	end,

	-- Dos flechas curvas, tuya y suya, que giran alrededor de una esfera.
	cambiazo = function(model, p)
		local other = Color3.fromRGB(90, 225, 255)
		for side = 0, 1 do
			local color = if side == 0 then p.glow else other
			local points = {}
			for i = 0, 5 do
				local angle = side * math.pi + math.rad(15 + i * 24)
				table.insert(points, Vector3.new(math.cos(angle), math.sin(angle), 0) * 1.05)
			end
			bend(model, points, 0.3, color, Neon)
			local finish = side * math.pi + math.rad(152)
			local at = CFrame.new(math.cos(finish) * 1.05, math.sin(finish) * 1.05, 0) * CFrame.Angles(0, 0, finish)
			tip(model, at, 0.85, 0.62, 0.32, color, Neon)
		end
		part(model, Ball, Vector3.one * 0.95, p.metal, Smooth, CFrame.new())
		ItemModels.ring(model, CFrame.Angles(math.rad(65), 0, 0), 0.55, 0.1, 14, p.trim, p.trim, Foil)
		part(model, Ball, Vector3.one * 0.5, WHITE, Neon, CFrame.new(0, 0, 0.27))
	end,

	-- Singularidad: esfera negra con dos anillos de materia y tres garras que la sujetan.
	agujero = function(model, p)
		local violet = Color3.fromRGB(150, 70, 255)
		part(model, Ball, Vector3.one * 1.3, Color3.fromRGB(6, 3, 12), Smooth, CFrame.new())
		part(model, Ball, Vector3.one * 1.42, violet, Enum.Material.ForceField, CFrame.new())
		ItemModels.ring(model, CFrame.Angles(math.rad(22), 0, math.rad(14)), 1.12, 0.12, 22, violet, p.glow, Neon)
		ItemModels.ring(model, CFrame.Angles(math.rad(22), 0, math.rad(14)), 0.92, 0.07, 18, WHITE, p.glow, Neon)
		for i = 0, 2 do
			local turn = CFrame.Angles(0, math.rad(i * 120 + 30), 0)
			local claw = {}
			for _, point in { { 0.05, -1.35 }, { 0.6, -1.15 }, { 0.9, -0.65 }, { 0.72, -0.3 } } do
				table.insert(claw, turn * Vector3.new(point[1], point[2], 0))
			end
			bend(model, claw, 0.17, p.metal, p.material)
		end
		part(model, Ball, Vector3.one * 0.36, p.trim, Foil, CFrame.new(0, -1.36, 0))
	end,
}

-- Modelo de un objeto (piezas ancladas y sin choques). Con una skin de Shop, con sus colores.
function ItemModels.build(itemId: string, skinId: any): Model
	local model = Instance.new("Model")
	model.Name = itemId
	local palette = paletteOf(itemId, Shop.item(skinId))
	local build = BUILD[itemId]
	if build then
		build(model, palette)
	else
		part(model, Ball, Vector3.one * 1.4, palette.glow, Neon, CFrame.new())
	end
	model.WorldPivot = CFrame.new() -- girar y escalar desde el centro del dibujo, no desde su primera pieza
	return model
end

-- Cómo se ve mejor de frente en una casilla o en una tienda.
local POSES: { [string]: CFrame } = {
	empujon = CFrame.Angles(math.rad(15), math.rad(-35), 0),
	plataforma = CFrame.Angles(math.rad(38), math.rad(35), 0),
	escudo = CFrame.Angles(math.rad(8), math.rad(-18), 0),
	arpon = CFrame.Angles(0, 0, math.rad(45)) * CFrame.Angles(math.rad(20), 0, 0) * CFrame.new(-0.05, 0, 0),
	gancho = CFrame.Angles(math.rad(18), 0, math.rad(-16)) * CFrame.new(0, -0.05, 0),
	cambiazo = CFrame.Angles(math.rad(8), math.rad(-12), 0),
	agujero = CFrame.new(0, 0.2, 0) * CFrame.Angles(math.rad(12), 0, 0),
}

function ItemModels.pose(itemId: string): CFrame
	return POSES[itemId] or CFrame.Angles(math.rad(20), math.rad(35), 0)
end

return ItemModels
