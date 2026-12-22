--!strict
-- EggStands: un pedestal con su huevo gigante en el mapa por cada tipo de huevo, en el
-- santuario de la lobby. El huevo flota y gira; al acercarte, "Abrir huevo" abre el panel de mascotas con ese
-- huevo elegido. Solo es decorado del cliente: comprar lo sigue decidiendo el servidor.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Format = require(ReplicatedStorage.Shared.Format)
local LobbyLayout = require(ReplicatedStorage.Shared.LobbyLayout)
local PetModels = require(script.Parent.PetModels)
local Pets = require(ReplicatedStorage.Shared.Pets)
local StoreAssets = require(ReplicatedStorage.Shared.StoreAssets)
local Theme = require(script.Parent.Theme)

local EggStands = {}

local EGG_HEIGHT = 6
local PEDESTAL_TOP = 3.4 -- altura de la cara de arriba del pedestal
local HOVER = 1.2

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

local function stand(folder: Folder, egg: Pets.Egg, spot: Vector3, onOpen: (string) -> ()): (Model, Vector3)
	local glow = PetModels.eggGlow(egg.id)
	local model = Instance.new("Model")
	model.Name = `EggStand_{egg.id}`

	-- Pedestal: base de piedra hundida en el suelo, anillo de neón y losa de arriba.
	local base = part(model, {
		Name = "Base",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(PEDESTAL_TOP + 4, 9, 9),
		CFrame = CFrame.new(spot + Vector3.new(0, (PEDESTAL_TOP - 4) / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(58, 50, 62),
	})
	local ground = spot + Vector3.new(0, 0.4, 0)
	local front = Vector3.new(LobbyLayout.SANCTUARY.X, ground.Y, LobbyLayout.SANCTUARY.Z)
	local stone = StoreAssets.prop("Pedestal", PEDESTAL_TOP + 0.1, CFrame.lookAt(ground, front))
	if stone then
		-- La piedra es del pack de la tienda; la base queda invisible y es la que choca.
		stone.Name = "Stone"
		stone.Size = Vector3.new(7, stone.Size.Y, 7)
		stone.Parent = model
		base.Transparency = 1
		base.CastShadow = false
	end
	local ringHeight = if stone then 0.75 else PEDESTAL_TOP - 0.6
	part(model, {
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 9.6, 9.6),
		CFrame = CFrame.new(spot + Vector3.new(0, ringHeight, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = glow:Lerp(Color3.new(0, 0, 0), 0.5),
		CanCollide = false,
	})
	if stone == nil then
		part(model, {
			Name = "Top",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.5, 7.4, 7.4),
			CFrame = CFrame.new(spot + Vector3.new(0, PEDESTAL_TOP + 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(235, 228, 240),
		})
	end
	-- Cuerpo sólido e invisible: el huevo flota y gira, esto es lo que choca.
	local bodyHeight = EGG_HEIGHT + HOVER + 1
	part(model, {
		Name = "EggBody",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(bodyHeight, 5.2, 5.2),
		CFrame = CFrame.new(spot + Vector3.new(0, PEDESTAL_TOP + bodyHeight / 2, 0))
			* CFrame.Angles(0, 0, math.rad(90)),
		Transparency = 1,
		CastShadow = false,
		CanQuery = false, -- la cámara no choca con él
	})
	model.PrimaryPart = base

	-- Cartel con el nombre y el precio inicial, sobre el huevo.
	local signPoint = Instance.new("Attachment")
	signPoint.Name = "SignPoint"
	signPoint.Parent = base
	-- El del medio va más alto para que no lo tapen los de al lado.
	local raise = if egg.id == "bosque" then 9 else 4
	signPoint.WorldPosition = spot + Vector3.new(0, PEDESTAL_TOP + EGG_HEIGHT + HOVER + raise, 0)
	local sign = Theme.new("BillboardGui", {
		Name = "Sign",
		-- En studs, no en píxeles: de lejos se encoge y no se monta con el de al lado.
		Size = UDim2.fromScale(8.4, 2.8),
		MaxDistance = 90,
		LightInfluence = 0,
		Adornee = signPoint,
	}, signPoint)
	local frame = Theme.panel(sign, { Name = "Frame", Size = UDim2.fromScale(1, 1) })
	local border = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = glow
	border.Thickness = 2
	local title = Theme.title(frame, {
		Position = UDim2.fromScale(0.04, 0.09),
		Size = UDim2.fromScale(0.92, 0.46),
		Text = `{Theme.eggIcon[egg.id] or "🥚"} {egg.name}`,
	}, 90)
	Theme.gradient(title, Color3.new(1, 1, 1), glow)
	Theme.label(frame, {
		Position = UDim2.fromScale(0.04, 0.58),
		Size = UDim2.fromScale(0.92, 0.32),
		TextColor3 = Theme.colors.yellow,
		Text = `desde 💰 {Format.number(egg.price)}`,
	}, 60)

	-- El huevo.
	local eggModel = PetModels.egg(egg.id, EGG_HEIGHT)
	for _, p in eggModel:GetDescendants() do
		if p:IsA("BasePart") then
			p.CastShadow = true
		end
	end
	PetModels.decorateEgg(eggModel, egg.id)
	local center = spot + Vector3.new(0, PEDESTAL_TOP + 0.5 + EGG_HEIGHT / 2 + HOVER, 0)
	eggModel:PivotTo(CFrame.new(center))
	eggModel.Parent = model

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Abrir huevo"
	prompt.ObjectText = egg.name
	-- Mismas teclas que los demás carteles (E y X ya son para comprar mejoras).
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = base
	prompt.Triggered:Connect(function()
		onOpen(egg.id)
	end)

	model.Parent = folder
	return eggModel, center
end

function EggStands.start(onOpen: (eggId: string) -> ())
	local folder = Instance.new("Folder")
	folder.Name = "EggStands"
	local eggs: { { model: Model, center: Vector3, phase: number } } = {}
	for index, egg in Pets.EGGS do
		local spot = LobbyLayout.EGGS[egg.id]
		if spot then
			local model, center = stand(folder, egg, spot, onOpen)
			table.insert(eggs, { model = model, center = center, phase = index * 1.7 })
		end
	end
	folder.Parent = Workspace

	-- Flotar y girar (solo los huevos cerca de la cámara).
	RunService.PreRender:Connect(function()
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		local t = os.clock()
		for _, entry in eggs do
			if (camera.CFrame.Position - entry.center).Magnitude < 160 then
				local y = math.sin(t * 1.6 + entry.phase) * 0.35
				entry.model:PivotTo(CFrame.new(entry.center + Vector3.new(0, y, 0)) * CFrame.Angles(0, t * 0.5, 0))
			end
		end
	end)
end

return EggStands
