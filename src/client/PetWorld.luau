--!strict
-- Mascotas en 3D que siguen a su dueño. Cada cliente dibuja las de TODOS los jugadores a partir
-- del atributo "EquippedPets" que pone el servidor: el movimiento es local, suave y no gasta red.
-- Son solo decorado: sin colisiones, sin física y no se pueden tocar ni seleccionar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Pets = require(ReplicatedStorage.Shared.Pets)
local PetFollow = require(ReplicatedStorage.Shared.PetFollow)
local Creatures = require(script.Parent.Creatures)
local PetModels = require(script.Parent.PetModels)

local PetWorld = {}

type Entry = {
	kinds: string,
	models: { Model },
	positions: { Vector3 },
}

local folder: Folder
local entries: { [Player]: Entry } = {}

-- Los modelos (con sus efectos según la rareza) los hace PetModels.
local buildModel = PetModels.pet

-- ===== Seguimiento =====

local function clear(entry: Entry)
	for _, model in entry.models do
		model:Destroy()
	end
	table.clear(entry.models)
	table.clear(entry.positions)
end

local function rebuild(player: Player)
	local entry = entries[player]
	if entry == nil then
		return
	end
	local text = player:GetAttribute("EquippedPets")
	local kinds = if type(text) == "string" then text else ""
	if kinds == entry.kinds and #entry.models > 0 then
		return
	end
	clear(entry)
	entry.kinds = kinds
	for _, kind in Pets.decodeEquipped(kinds) do
		local model = buildModel(kind)
		if model then
			model.Name = `{player.Name}_{kind}`
			model.Parent = folder
			table.insert(entry.models, model)
			-- El estallido sale cuando el modelo ya está colocado junto a su dueño.
			task.delay(0.1, function()
				local burst = model.PrimaryPart and model.PrimaryPart:FindFirstChild("SpawnBurst")
				if burst and burst:IsA("ParticleEmitter") then
					burst:Emit(25)
				end
			end)
		end
	end
end

local function track(player: Player)
	if entries[player] then
		return
	end
	entries[player] = { kinds = "", models = {}, positions = {} }
	player:GetAttributeChangedSignal("EquippedPets"):Connect(function()
		rebuild(player)
	end)
	rebuild(player)
end

local function untrack(player: Player)
	local entry = entries[player]
	if entry then
		clear(entry)
		entries[player] = nil
	end
end

local function update(dt: number)
	local camera = Workspace.CurrentCamera
	local cameraPosition = if camera then camera.CFrame.Position else nil
	local now = os.clock()
	local alpha = PetFollow.smoothing(dt)

	for player, entry in entries do
		if #entry.models == 0 then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil then
			continue
		end
		local rootCFrame = root.CFrame
		if cameraPosition and (rootCFrame.Position - cameraPosition).Magnitude > PetFollow.DRAW_DISTANCE then
			continue
		end

		-- Miran hacia donde mira el dueño, pero siempre en horizontal.
		local forward = rootCFrame.LookVector * Vector3.new(1, 0, 1)
		forward = if forward.Magnitude > 1e-3 then forward.Unit else Vector3.new(0, 0, -1)
		local flat = CFrame.lookAt(rootCFrame.Position, rootCFrame.Position + forward)

		for index, model in entry.models do
			local x, y, z = PetFollow.offset(index, now)
			local target = (flat * CFrame.new(x, y, z)).Position
			local current = entry.positions[index]
			if current == nil or PetFollow.shouldSnap((target - current).Magnitude) then
				current = target
			else
				current = current:Lerp(target, alpha)
			end
			entry.positions[index] = current
			model:PivotTo(CFrame.lookAt(current, current + forward))
		end
	end
end

function PetWorld.start()
	Creatures.preload()
	folder = Instance.new("Folder")
	folder.Name = "PetModels"
	folder.Parent = Workspace

	for _, player in Players:GetPlayers() do
		track(player)
	end
	Players.PlayerAdded:Connect(track)
	Players.PlayerRemoving:Connect(untrack)

	-- PreRender: justo antes de dibujar cada frame (el sustituto de RenderStepped).
	RunService.PreRender:Connect(update)
end

return PetWorld
