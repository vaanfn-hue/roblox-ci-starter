--!strict
-- TowerPreview: enseña qué pasará si usas el objeto que llevas en la mano.
--   · Bloques, Plataforma, Escalera: un "fantasma" azul donde se puede poner y rojo donde no.
--   · Bomba: el arco del lanzamiento y el radio de la explosión. Agujero negro: hasta dónde arrastra.
--   · Arpón y Cambiazo: el rival al que darías, resaltado. Gancho: dónde aterrizas.
-- El punto lo decide TowerAim (es el mismo que se manda al servidor). Solo se ve en tu pantalla.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TowerAim = require(script.Parent.TowerAim)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerPreview = {}

local FREE_COLOR = Color3.fromRGB(80, 200, 255)
local BLOCKED_COLOR = Color3.fromRGB(255, 70, 70)
local BOMB_COLOR = Color3.fromRGB(255, 190, 60)
local HOLE_COLOR = Color3.fromRGB(150, 80, 255)
local HARPOON_COLOR = Color3.fromRGB(255, 70, 90)
local GRAPPLE_COLOR = Color3.fromRGB(90, 220, 255)
local MAX_GHOSTS = 9
local ARC_DOTS = 14

local function ghostPart(parent: Instance, name: string, shape: Enum.PartType, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.Transparency = 1
	p.Parent = parent
	return p
end

function TowerPreview.start()
	local folder = Instance.new("Folder")
	folder.Name = "TowerPreview"
	folder.Parent = Workspace

	local ghosts: { { part: Part, box: SelectionBox } } = {}
	for i = 1, MAX_GHOSTS do
		local part =
			ghostPart(folder, "Ghost", Enum.PartType.Block, Vector3.one * (TowerRound.CELL + 0.02), FREE_COLOR)
		local box = Instance.new("SelectionBox")
		box.Adornee = part
		box.LineThickness = 0.08
		box.SurfaceTransparency = 1
		box.Visible = false
		box.Parent = part
		ghosts[i] = { part = part, box = box }
	end
	local dots: { Part } = {}
	for i = 1, ARC_DOTS do
		dots[i] = ghostPart(folder, "ArcDot", Enum.PartType.Ball, Vector3.one * 0.5, BOMB_COLOR)
	end
	local area = ghostPart(folder, "AreaPreview", Enum.PartType.Cylinder, Vector3.one, BOMB_COLOR)
	local landingSize = Vector3.new(0.3, 5, 5)
	local landing = ghostPart(folder, "GrapplePreview", Enum.PartType.Cylinder, landingSize, GRAPPLE_COLOR)

	local highlight = Instance.new("Highlight")
	highlight.Name = "HarpoonAim"
	highlight.FillColor = HARPOON_COLOR
	highlight.OutlineColor = HARPOON_COLOR
	highlight.FillTransparency = 0.6
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Enabled = false
	highlight.Parent = folder

	local flat = CFrame.Angles(0, 0, math.rad(90)) -- cilindro tumbado = disco

	RunService.PreRender:Connect(function()
		local state = TowerAim.current()
		for i, ghost in ghosts do
			local cell = if state then state.cells[i] else nil
			if state and cell then
				local color = if state.free[i] then FREE_COLOR else BLOCKED_COLOR
				ghost.part.CFrame = CFrame.new(cell.x, cell.y, cell.z)
				ghost.part.Color = color
				ghost.box.Color3 = color
			end
			ghost.part.Transparency = if cell then 0.6 else 1
			ghost.box.Visible = cell ~= nil
		end

		local launch, from = if state then state.throw else nil, if state then state.from else nil
		for i, dot in dots do
			if launch and from then
				local t = launch.seconds * i / (ARC_DOTS + 1)
				local drop = 0.5 * Workspace.Gravity * t * t
				dot.Position = from + Vector3.new(launch.x * t, launch.y * t - drop, launch.z * t)
				dot.Transparency = 0.25
			else
				dot.Transparency = 1
			end
		end

		if state and (state.itemId == "bomba" or state.itemId == "agujero") then
			local hole = state.itemId == "agujero"
			local radius = if hole then TowerRound.HOLE_RADIUS else TowerRound.BOMB_RADIUS
			area.Size = Vector3.new(0.4, radius * 2, radius * 2)
			area.Color = if hole then HOLE_COLOR else BOMB_COLOR
			area.CFrame = CFrame.new(state.point + Vector3.new(0, 0.3, 0)) * flat
			area.Transparency = if hole then 0.85 else 0.7
		else
			area.Transparency = 1
		end

		local spot = if state then state.landing else nil
		if spot then
			landing.CFrame = CFrame.new(spot + Vector3.new(0, 0.2, 0)) * flat
		end
		landing.Transparency = if spot then 0.45 else 1

		local target = if state then state.target else nil
		highlight.Adornee = target
		highlight.Enabled = target ~= nil
	end)
end

return TowerPreview
