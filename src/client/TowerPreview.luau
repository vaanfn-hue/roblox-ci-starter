--!strict
-- TowerPreview: con un objeto de construir en la mano (Bloques, Plataforma, Escalera) se ve un "fantasma"
-- de cómo quedaría colocado: azul donde se puede poner y rojo donde no (está ocupado o fuera de la arena).
-- Con la Bomba se ve dónde caerá y hasta dónde llega la explosión; con el Arpón se resalta en rojo el
-- rival al que darías y con el Gancho se marca dónde aterrizarías.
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
local HARPOON_COLOR = Color3.fromRGB(255, 70, 90)
local GRAPPLE_COLOR = Color3.fromRGB(90, 220, 255)
local LANDABLE = { Tower = true, Block = true, Island = true, Slab = true }
local MAX_GHOSTS = 9

local function ghostPart(parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = "Ghost"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Size = Vector3.one * TowerRound.CELL
	p.Transparency = 1
	p.Parent = parent
	local box = Instance.new("SelectionBox")
	box.Adornee = p
	box.LineThickness = 0.08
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
	blast.Material = Enum.Material.Neon
	blast.Color = BOMB_COLOR
	blast.Size = Vector3.new(0.4, TowerRound.BOMB_RADIUS * 2, TowerRound.BOMB_RADIUS * 2)
	blast.Transparency = 1
	blast.Parent = folder

	local showAim: (itemId: string, root: BasePart, look: Vector3, arena: Instance) -> ()
	local hideAim: () -> ()
	-- ----- Arpón (rival resaltado) y Gancho (dónde aterrizas) -----
	local highlight = Instance.new("Highlight")
	highlight.Name = "HarpoonAim"
	highlight.FillColor = HARPOON_COLOR
	highlight.OutlineColor = HARPOON_COLOR
	highlight.FillTransparency = 0.6
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Enabled = false
	highlight.Parent = folder

	local landingMark = Instance.new("Part")
	landingMark.Name = "GrapplePreview"
	landingMark.Shape = Enum.PartType.Cylinder
	landingMark.Anchored = true
	landingMark.CanCollide = false
	landingMark.CanQuery = false
	landingMark.CanTouch = false
	landingMark.CastShadow = false
	landingMark.Material = Enum.Material.Neon
	landingMark.Color = GRAPPLE_COLOR
	landingMark.Size = Vector3.new(0.3, 5, 5)
	landingMark.Transparency = 1
	landingMark.Parent = folder

	-- Piezas donde se puede aterrizar: se repasan cada poco, no en cada fotograma.
	local landable: { BasePart } = {}
	local landableAt = 0

	hideAim = function()
		highlight.Enabled = false
		highlight.Adornee = nil
		landingMark.Transparency = 1
	end

	showAim = function(itemId: string, root: BasePart, look: Vector3, arena: Instance)
		if itemId == "arpon" or itemId == "cambiazo" then
			landingMark.Transparency = 1
			local points: { TowerRound.Point } = {}
			local characters: { Model } = {}
			for _, other in Players:GetPlayers() do
				local character = other.Character
				local otherRoot = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
				if other ~= player and otherRoot and other:GetAttribute("InTowerRound") == true then
					local p = otherRoot.Position
					table.insert(points, { x = p.X, y = p.Y, z = p.Z })
					table.insert(characters, character :: Model)
				end
			end
			-- Los bots también se pueden arponear: antes no se resaltaban.
			for _, child in arena:GetChildren() do
				local botRoot = if string.sub(child.Name, 1, 4) == "Bot_"
					then child:FindFirstChild("HumanoidRootPart") :: BasePart?
					else nil
				if botRoot then
					local p = botRoot.Position
					table.insert(points, { x = p.X, y = p.Y, z = p.Z })
					table.insert(characters, child :: Model)
				end
			end
			local index = TowerRound.pickTarget(
				root.Position.X,
				root.Position.Z,
				look.X,
				look.Z,
				points,
				TowerRound.HARPOON_MIN,
				TowerRound.HARPOON_RANGE,
				TowerRound.HARPOON_AIM
			)
			highlight.Adornee = if index then characters[index] else nil
			highlight.Enabled = index ~= nil
			return
		end
		highlight.Enabled = false
		local now = os.clock()
		if now - landableAt > 0.3 then
			landableAt = now
			table.clear(landable)
			for _, item in arena:GetDescendants() do
				if item:IsA("BasePart") and LANDABLE[item.Name] and item.CanCollide then
					table.insert(landable, item)
				end
			end
		end
		local points: { TowerRound.Point } = {}
		for _, part in landable do
			table.insert(points, { x = part.Position.X, y = part.Position.Y + part.Size.Y / 2, z = part.Position.Z })
		end
		local index = TowerRound.pickTarget(
			root.Position.X,
			root.Position.Z,
			look.X,
			look.Z,
			points,
			TowerRound.GRAPPLE_MIN,
			TowerRound.GRAPPLE_RANGE,
			TowerRound.GRAPPLE_AIM
		)
		if index == nil then
			landingMark.Transparency = 1
			return
		end
		local top = points[index]
		landingMark.CFrame = CFrame.new(top.x, top.y + 0.2, top.z) * CFrame.Angles(0, 0, math.rad(90))
		landingMark.Transparency = 0.45
	end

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
				hideAim()
				showing = false
			end
			return
		end
		showing = true

		local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
		local look = root.CFrame.LookVector

		if itemId == "arpon" or itemId == "gancho" or itemId == "cambiazo" then
			for _, ghost in ghosts do
				ghost.Transparency = 1
				local box = ghost:FindFirstChildOfClass("SelectionBox")
				if box then
					box.Visible = false
				end
			end
			blast.Transparency = 1
			showAim(itemId, root, look, arena)
			return
		end
		hideAim()

		if itemId == "bomba" or itemId == "agujero" then
			for _, ghost in ghosts do
				ghost.Transparency = 1
			end
			local hole = itemId == "agujero"
			local distance = if hole then TowerRound.HOLE_DISTANCE else TowerRound.BOMB_DISTANCE
			local radius = if hole then TowerRound.HOLE_RADIUS else TowerRound.BOMB_RADIUS
			local target = TowerRound.bombTarget(root.Position.X, feet, root.Position.Z, look.X, look.Z, distance)
			blast.Size = Vector3.new(0.4, radius * 2, radius * 2)
			blast.CFrame = CFrame.new(target.x, feet + 0.2, target.z) * CFrame.Angles(0, 0, math.rad(90))
			blast.Transparency = if hole then 0.85 else 0.7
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
				ghost.Transparency = 0.6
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
