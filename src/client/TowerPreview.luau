--!strict
-- TowerPreview: con un objeto de construir en la mano (Bloques, Plataforma, Escalera) se ve un "fantasma"
-- de cómo quedaría colocado: azul donde se puede poner y rojo donde no (está ocupado o fuera de la arena).
-- Con la Bomba se ve dónde caerá y hasta dónde llega la explosión.
-- Las celdas salen de TowerRound.buildCells, la misma función que usa el servidor para colocarlos.
-- Solo se ve en tu pantalla: no cambia nada del juego.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerPreview = {}

local player = Players.LocalPlayer

local FREE_COLOR = Color3.fromRGB(80, 200, 255)
local BLOCKED_COLOR = Color3.fromRGB(255, 70, 70)
local BOMB_COLOR = Color3.fromRGB(255, 190, 60)
local MAX_GHOSTS = 9

local function ghostPart(parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = "Ghost"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.ForceField
	p.Size = Vector3.one * TowerRound.CELL
	p.Transparency = 1
	p.Parent = parent
	local box = Instance.new("SelectionBox")
	box.Adornee = p
	box.LineThickness = 0.05
	box.SurfaceTransparency = 1
	box.Visible = false
	box.Parent = p
	return p
end

function TowerPreview.start()
	local folder = Instance.new("Folder")
	folder.Name = "TowerPreview"
	folder.Parent = Workspace

	local ghosts: { Part } = {}
	for i = 1, MAX_GHOSTS do
		ghosts[i] = ghostPart(folder)
	end

	-- La bomba: un disco con el radio de la explosión.
	local blast = Instance.new("Part")
	blast.Name = "BombPreview"
	blast.Shape = Enum.PartType.Cylinder
	blast.Anchored = true
	blast.CanCollide = false
	blast.CanQuery = false
	blast.CanTouch = false
	blast.CastShadow = false
	blast.Material = Enum.Material.ForceField
	blast.Color = BOMB_COLOR
	blast.Size = Vector3.new(0.4, TowerRound.BOMB_RADIUS * 2, TowerRound.BOMB_RADIUS * 2)
	blast.Transparency = 1
	blast.Parent = folder

	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include

	local function hideAll()
		for _, ghost in ghosts do
			ghost.Transparency = 1
			local box = ghost:FindFirstChildOfClass("SelectionBox")
			if box then
				box.Visible = false
			end
		end
		blast.Transparency = 1
	end

	local function isFree(cell: TowerRound.Cell, arena: Instance): boolean
		if not TowerRound.canBuild(cell.x, cell.y, cell.z) then
			return false
		end
		overlap.FilterDescendantsInstances = { arena }
		local size = Vector3.one * (TowerRound.CELL - 0.4)
		local hits = Workspace:GetPartBoundsInBox(CFrame.new(cell.x, cell.y, cell.z), size, overlap)
		return #hits == 0
	end

	local showing = false
	RunService.PreRender:Connect(function()
		local character = player.Character
		local tool = if character then character:FindFirstChildOfClass("Tool") else nil
		local itemId = if tool then tool:GetAttribute("TowerItem") else nil
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local arena = Workspace:FindFirstChild("TowerArena")
		if
			type(itemId) ~= "string"
			or root == nil
			or humanoid == nil
			or arena == nil
			or player:GetAttribute("InTowerRound") ~= true
		then
			if showing then
				hideAll()
				showing = false
			end
			return
		end
		showing = true

		local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
		local look = root.CFrame.LookVector

		if itemId == "bomba" then
			for _, ghost in ghosts do
				ghost.Transparency = 1
			end
			local target = TowerRound.bombTarget(root.Position.X, feet, root.Position.Z, look.X, look.Z)
			blast.CFrame = CFrame.new(target.x, feet + 0.2, target.z) * CFrame.Angles(0, 0, math.rad(90))
			blast.Transparency = 0.35
			return
		end
		blast.Transparency = 1

		local cells = TowerRound.buildCells(itemId, root.Position.X, feet, root.Position.Z, look.X, look.Z)
		for i, ghost in ghosts do
			local cell = cells[i]
			local box = ghost:FindFirstChildOfClass("SelectionBox")
			if cell then
				local color = if isFree(cell, arena) then FREE_COLOR else BLOCKED_COLOR
				ghost.CFrame = CFrame.new(cell.x, cell.y, cell.z)
				ghost.Color = color
				ghost.Transparency = 0.25
				if box then
					box.Color3 = color
					box.Visible = true
				end
			else
				ghost.Transparency = 1
				if box then
					box.Visible = false
				end
			end
		end
	end)
end

return TowerPreview
