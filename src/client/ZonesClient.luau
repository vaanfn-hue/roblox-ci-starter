--!strict
-- Zonas en el cliente: abre la barrera solo para quien la ha pagado, pone un cartel encima,
-- muestra un aviso mientras estás dentro y los mensajes del servidor (desbloqueo, falta dinero).
-- La barrera sigue cerrada en el servidor: abrirla aquí solo afecta a este jugador (su personaje
-- lo mueve su propio cliente), y quien la cruce sin pagar no gana nada extra.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Format = require(ReplicatedStorage.Shared.Format)
local Zones = require(ReplicatedStorage.Shared.Zones)

local player = Players.LocalPlayer
local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent

local ZonesClient = {}

local FONT = "rbxasset://fonts/families/GothamSSm.json"
local COLOR_ZONE = Color3.fromRGB(60, 150, 80)

type ZoneParts = {
	barrier: BasePart,
	promptPoint: Attachment,
	sign: TextLabel,
}

local function label(parent: Instance, name: string, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextScaled = true
	l.FontFace = Font.new(FONT, Enum.FontWeight.Bold)
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

-- Cartel flotante sobre el punto del prompt: nombre, bonus y precio (o "desbloqueada").
local function makeSign(zone: Zones.Zone, promptPoint: Attachment): TextLabel
	local board = Instance.new("BillboardGui")
	board.Name = "ZoneSign"
	board.Size = UDim2.fromOffset(280, 90)
	board.StudsOffset = Vector3.new(0, 7, 0)
	board.MaxDistance = 150
	board.Adornee = promptPoint
	board.Parent = promptPoint

	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(25, 40, 30)
	frame.BackgroundTransparency = 0.25
	frame.Parent = board
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame

	label(frame, "Title", {
		Position = UDim2.fromScale(0.05, 0.05),
		Size = UDim2.fromScale(0.9, 0.45),
		Text = `{zone.name} · ingresos x{zone.bonus} dentro`,
	})
	return label(frame, "Status", {
		Position = UDim2.fromScale(0.05, 0.52),
		Size = UDim2.fromScale(0.9, 0.4),
		TextColor3 = Color3.fromRGB(255, 220, 120),
		FontFace = Font.new(FONT, Enum.FontWeight.Medium),
		Text = "",
	})
end

function ZonesClient.start(gui: ScreenGui)
	local parts: { [string]: ZoneParts } = {}
	local zonesFolder = Workspace:WaitForChild("Zones")
	for _, zone in Zones.LIST do
		local model = zonesFolder:WaitForChild(zone.name)
		local barrier = model:WaitForChild("Barrier") :: BasePart
		local promptPoint = barrier:WaitForChild("PromptPoint") :: Attachment
		parts[zone.id] = { barrier = barrier, promptPoint = promptPoint, sign = makeSign(zone, promptPoint) }
	end

	local function setPromptEnabled(promptPoint: Attachment, enabled: boolean)
		local prompt = promptPoint:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			prompt.Enabled = enabled
		end
	end

	local function apply()
		local state: Zones.State = { unlocked = Zones.decode(player:GetAttribute("UnlockedZones")) }
		for _, zone in Zones.LIST do
			local p = parts[zone.id]
			local open = Zones.isUnlocked(state, zone.id)
			local before = if open then nil else Zones.missingBefore(state, zone.id)
			p.barrier.CanCollide = not open
			p.barrier.Transparency = if open then 1 else 0.2
			setPromptEnabled(p.promptPoint, not open and before == nil)
			if open then
				p.sign.Text = "Desbloqueada: pasa y gana más"
			elseif before then
				p.sign.Text = `Primero abre {before.name}`
			else
				p.sign.Text = `Cuesta {Format.number(zone.price)} monedas`
			end
		end
	end

	player:GetAttributeChangedSignal("UnlockedZones"):Connect(apply)
	-- El prompt lo crea el servidor y puede llegar después que este script.
	for _, p in parts do
		p.promptPoint.ChildAdded:Connect(apply)
	end
	apply()

	-- Indicador arriba mientras estás dentro de una zona pagada.
	local indicator = label(gui, "ZoneIndicator", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(320, 40),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = COLOR_ZONE,
		Visible = false,
		Text = "",
	})
	local indicatorCorner = Instance.new("UICorner")
	indicatorCorner.CornerRadius = UDim.new(0, 10)
	indicatorCorner.Parent = indicator

	local function updateIndicator()
		local multiplier = player:GetAttribute("ZoneMultiplier")
		local inZone = type(multiplier) == "number" and multiplier > 1
		indicator.Visible = inZone
		if inZone then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local zone = root and Zones.at(root.Position.X, root.Position.Z)
			indicator.Text = `{if zone then zone.name else "Zona"} · ingresos x{multiplier}`
		end
	end
	player:GetAttributeChangedSignal("ZoneMultiplier"):Connect(updateIndicator)
	updateIndicator()

	-- Mensajes del servidor (desbloqueo o falta de dinero), unos segundos debajo del indicador.
	local toast = label(gui, "ZoneToast", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 60),
		Size = UDim2.fromOffset(460, 36),
		BackgroundTransparency = 0.2,
		BackgroundColor3 = Color3.fromRGB(30, 30, 38),
		Visible = false,
		Text = "",
	})
	local toastCorner = Instance.new("UICorner")
	toastCorner.CornerRadius = UDim.new(0, 10)
	toastCorner.Parent = toast
	local toastId = 0
	notifyRemote.OnClientEvent:Connect(function(message: any)
		if type(message) ~= "string" then
			return
		end
		toastId += 1
		local thisToast = toastId
		toast.Text = message
		toast.Visible = true
		task.delay(3.5, function()
			if toastId == thisToast then
				toast.Visible = false
			end
		end)
	end)
end

return ZonesClient
