--!strict
-- LavaService: la lava de una ronda de Torres del Caos. La altura la calcula DifficultyManager según
-- el segundo de la ronda; aquí se mueve la pieza (con una animación corta en cada subida) y se decide
-- quién la toca. Una instancia por ronda: se crea al empezar y se destruye con la arena.
-- El Chaos Engine puede subirla de golpe un rato (setSurge) por encima de lo que toca por nivel.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local LavaService = {}
LavaService.__index = LavaService

local TWEEN = TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

export type LavaService = {
	update: (self: LavaService, elapsed: number) -> number,
	setSurge: (self: LavaService, studs: number) -> (),
	setFloor: (self: LavaService, height: number) -> (),
	height: (self: LavaService) -> number,
	touches: (self: LavaService, root: BasePart) -> boolean,
}

-- Aspecto de lo que sube en cada mapa. Las reglas son las mismas en todos.
type Style = {
	material: Enum.Material,
	color: Color3,
	light: Color3,
	lightPower: number,
	sparks: ColorSequence,
	smoke: ColorSequence,
	smokeRate: number,
}

local STYLES: { [string]: Style } = {
	volcan = {
		material = Enum.Material.Neon,
		color = Color3.fromRGB(255, 90, 20),
		light = Color3.fromRGB(255, 120, 40),
		lightPower = 4,
		sparks = ColorSequence.new(Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 70, 20)),
		smoke = ColorSequence.new(Color3.fromRGB(90, 60, 55), Color3.fromRGB(40, 30, 35)),
		smokeRate = 6,
	},
	glaciar = {
		material = Enum.Material.Ice,
		color = Color3.fromRGB(14, 70, 120),
		light = Color3.fromRGB(80, 200, 255),
		lightPower = 0.6,
		sparks = ColorSequence.new(Color3.fromRGB(235, 250, 255), Color3.fromRGB(110, 210, 255)),
		smoke = ColorSequence.new(Color3.fromRGB(225, 242, 255), Color3.fromRGB(170, 210, 235)),
		smokeRate = 14,
	},
	tormenta = {
		material = Enum.Material.SmoothPlastic,
		color = Color3.fromRGB(46, 42, 72),
		light = Color3.fromRGB(150, 130, 255),
		lightPower = 1.2,
		sparks = ColorSequence.new(Color3.fromRGB(225, 225, 255), Color3.fromRGB(130, 110, 255)),
		smoke = ColorSequence.new(Color3.fromRGB(86, 80, 124), Color3.fromRGB(44, 42, 66)),
		smokeRate = 26,
	},
}

function LavaService.new(arena: Folder, mapId: string): LavaService
	local style = STYLES[mapId] or STYLES.volcan
	local part = Instance.new("Part")
	part.Name = "Lava"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = style.material
	part.Color = style.color
	part.Size = Vector3.new(TowerRound.ARENA_HALF_SIZE * 2 + 60, 2, TowerRound.ARENA_HALF_SIZE * 2 + 60)
	local start = TowerRound.lavaStart()
	part.Position = Vector3.new(TowerRound.ARENA_X, start - 1, TowerRound.ARENA_Z)
	-- Aspecto: brillo hacia arriba, ascuas, humo y burbujas que estallan (la costra animada la pone
	-- cada cliente en Effects). Son partículas de Roblox, sin recursos externos.
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Top
	light.Color = style.light
	light.Brightness = style.lightPower
	light.Range = 30
	light.Angle = 150
	light.Parent = part
	local function emitter(name: string, props: { [string]: any })
		local e = Instance.new("ParticleEmitter")
		e.Name = name
		e.EmissionDirection = Enum.NormalId.Top
		for key, value in props do
			(e :: any)[key] = value
		end
		e.Parent = part
	end
	emitter("Embers", {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = style.sparks,
		LightEmission = 1,
		Size = NumberSequence.new(0.6, 0),
		Rate = 70,
		Lifetime = NumberRange.new(2, 4),
		Speed = NumberRange.new(6, 16),
		SpreadAngle = Vector2.new(25, 25),
		Acceleration = Vector3.new(0, 2, 0),
	})
	emitter("Smoke", {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = style.smoke,
		Size = NumberSequence.new(6, 16),
		Transparency = NumberSequence.new(0.6, 1),
		Rate = style.smokeRate,
		Lifetime = NumberRange.new(4, 6),
		Speed = NumberRange.new(3, 6),
		RotSpeed = NumberRange.new(-20, 20),
	})
	emitter("Bubbles", {
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Color = style.sparks,
		LightEmission = 1,
		Size = NumberSequence.new(1.6, 0),
		Rate = 18,
		Lifetime = NumberRange.new(0.4, 0.7),
		Speed = NumberRange.new(1, 4),
	})
	part.Parent = arena
	local self = setmetatable({ _part = part, _height = start, _base = start, _surge = 0, _floor = start }, LavaService)
	return (self :: any) :: LavaService
end

-- Mueve la pieza a la altura base + subida extra (con tope). Solo anima si ha cambiado.
function LavaService._apply(self: any)
	local target = math.min(math.max(self._base, self._floor) + self._surge, TowerRound.lavaMax())
	if target ~= self._height then
		self._height = target
		local goal = Vector3.new(TowerRound.ARENA_X, target - 1, TowerRound.ARENA_Z)
		TweenService:Create(self._part, TWEEN, { Position = goal }):Play()
	end
end

-- Recalcula la altura para el segundo `elapsed` y la devuelve.
function LavaService.update(self: any, elapsed: number): number
	self._base = DifficultyManager.lavaHeight(elapsed, TowerRound.lavaStart(), TowerRound.lavaMax())
	self:_apply()
	return self._height
end

-- Subida extra temporal (0 = ninguna).
function LavaService.setSurge(self: any, studs: number)
	self._surge = math.max(0, studs)
	self:_apply()
end

-- Altura mínima (duelo final): la lava no baja de aquí. Se aplica en el siguiente update.
function LavaService.setFloor(self: any, height: number)
	self._floor = height
end

-- Altura lógica (la que cuenta para eliminar, aunque la animación vaya un poco por detrás).
function LavaService.height(self: any): number
	return self._height
end

function LavaService.touches(self: any, root: BasePart): boolean
	return TowerRound.isEliminated(root.Position.Y, self._height)
end

return LavaService
