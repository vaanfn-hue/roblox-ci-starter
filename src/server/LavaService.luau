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
	height: (self: LavaService) -> number,
	touches: (self: LavaService, root: BasePart) -> boolean,
}

function LavaService.new(arena: Folder): LavaService
	local part = Instance.new("Part")
	part.Name = "Lava"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = Color3.fromRGB(255, 90, 20)
	part.Size = Vector3.new(TowerRound.ARENA_HALF_SIZE * 2 + 60, 2, TowerRound.ARENA_HALF_SIZE * 2 + 60)
	local start = TowerRound.lavaStart()
	part.Position = Vector3.new(TowerRound.ARENA_X, start - 1, TowerRound.ARENA_Z)
	part.Parent = arena
	local self = setmetatable({ _part = part, _height = start, _base = start, _surge = 0 }, LavaService)
	return (self :: any) :: LavaService
end

-- Mueve la pieza a la altura base + subida extra (con tope). Solo anima si ha cambiado.
function LavaService._apply(self: any)
	local target = math.min(self._base + self._surge, TowerRound.lavaMax())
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

-- Altura lógica (la que cuenta para eliminar, aunque la animación vaya un poco por detrás).
function LavaService.height(self: any): number
	return self._height
end

function LavaService.touches(self: any, root: BasePart): boolean
	return TowerRound.isEliminated(root.Position.Y, self._height)
end

return LavaService
