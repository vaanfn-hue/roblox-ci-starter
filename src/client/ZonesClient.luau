--!strict
-- Zonas en el cliente: abre la barrera solo para quien la ha pagado, pone un cartel encima,
-- muestra un aviso mientras estás dentro y los mensajes del servidor (desbloqueo, falta dinero…).
-- La barrera sigue cerrada en el servidor: abrirla aquí solo afecta a este jugador (su personaje
-- lo mueve su propio cliente), y quien la cruce sin pagar no gana nada extra.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local Format = require(ReplicatedStorage.Shared.Format)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)
local Zones = require(ReplicatedStorage.Shared.Zones)

local player = Players.LocalPlayer
local notifyRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Notify") :: RemoteEvent

local ZonesClient = {}

-- Color e icono de cada zona.
local ZONE_STYLE: { [string]: { color: Color3, icon: string } } = {
	bosque = { color = Theme.colors.green, icon = "🌲" },
	volcan = { color = Theme.colors.orange, icon = "🌋" },
}

type ZoneParts = {
	barrier: BasePart,
	promptPoint: Attachment,
	sign: TextLabel,
	wasOpen: boolean?,
}

local function styleOf(zone: Zones.Zone)
	return ZONE_STYLE[zone.id] or { color = Theme.colors.blue, icon = "⭐" }
end

-- Cartel flotante sobre el punto del prompt: nombre, bonus y precio (o "desbloqueada").
local function makeSign(zone: Zones.Zone, promptPoint: Attachment): TextLabel
	local style = styleOf(zone)
	local board = Theme.new("BillboardGui", {
		Name = "ZoneSign",
		Size = UDim2.fromOffset(300, 110),
		StudsOffset = Vector3.new(0, 8, 0),
		MaxDistance = 160,
		Adornee = promptPoint,
		LightInfluence = 0,
	}, promptPoint)
	local frame = Theme.panel(board, { Name = "Frame", Size = UDim2.fromScale(1, 1) })
	local border = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = style.color
	border.Transparency = 0.15
	border.Thickness = 2
	Theme.badge(frame, style.icon, style.color, 64, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
	})
	local title = Theme.title(frame, {
		Position = UDim2.fromOffset(86, 10),
		Size = UDim2.new(1, -96, 0, 36),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = string.upper(zone.name),
	}, 34)
	Theme.gradient(title, Color3.new(1, 1, 1), style.color:Lerp(Color3.new(1, 1, 1), 0.3))
	Theme.label(frame, {
		Position = UDim2.fromOffset(86, 46),
		Size = UDim2.new(1, -96, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = style.color:Lerp(Color3.new(1, 1, 1), 0.35),
		Text = `Ingresos x{zone.bonus} dentro`,
	}, 20)
	return Theme.label(frame, {
		Name = "Status",
		Position = UDim2.fromOffset(86, 72),
		Size = UDim2.new(1, -96, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.yellow,
	}, 20)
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
			p.barrier.Transparency = if open then 1 else 0.35
			p.barrier.Color = styleOf(zone).color
			setPromptEnabled(p.promptPoint, not open and before == nil)
			if open then
				p.sign.Text = "✅ Desbloqueada: pasa y gana más"
			elseif before then
				p.sign.Text = `🔒 Primero abre {before.name}`
			else
				p.sign.Text = `🔒 Cuesta {Format.number(zone.price)} monedas`
			end
			-- Al abrirse: estallido de color en la barrera.
			if open and p.wasOpen == false then
				local root = p.barrier.Position
				Effects.worldBurst(Vector3.new(root.X, 6, root.Z), styleOf(zone).color, 3)
				Effects.flash(styleOf(zone).color, 0.35, 0.7)
				Effects.bigText(
					`¡{string.upper(zone.name)} ABIERTO!`,
					styleOf(zone).color,
					`Ingresos x{zone.bonus} dentro`
				)
				Sfx.play("victory")
			end
			p.wasOpen = open
		end
	end

	player:GetAttributeChangedSignal("UnlockedZones"):Connect(apply)
	-- El prompt lo crea el servidor y puede llegar después que este script.
	for _, p in parts do
		p.promptPoint.ChildAdded:Connect(apply)
	end
	apply()

	-- Indicador mientras estás dentro de una zona pagada.
	local indicator = Theme.panel(gui, {
		Name = "ZoneIndicator",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 120),
		Size = UDim2.fromOffset(300, 36),
		Visible = false,
	})
	Theme.padding(indicator, 6)
	local indicatorText = Theme.label(indicator, { Name = "Text", Size = UDim2.fromScale(1, 1) }, 20)

	local function updateIndicator()
		local multiplier = player:GetAttribute("ZoneMultiplier")
		local inZone = type(multiplier) == "number" and multiplier > 1
		indicator.Visible = inZone
		if inZone then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local zone = root and Zones.at(root.Position.X, root.Position.Z)
			local style = if zone then styleOf(zone) else { color = Theme.colors.green, icon = "⭐" }
			indicatorText.Text = `{style.icon} {if zone then zone.name else "Zona"} · ingresos x{multiplier}`
			indicatorText.TextColor3 = style.color:Lerp(Color3.new(1, 1, 1), 0.4)
			Theme.pop(indicator, 0.15)
		end
	end
	player:GetAttributeChangedSignal("ZoneMultiplier"):Connect(updateIndicator)
	updateIndicator()

	-- Mensajes del servidor: aparecen abajo, encima de los botones, y se van solos.
	local toast = Theme.panel(gui, {
		Name = "ZoneToast",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -128),
		Size = UDim2.fromOffset(560, 40),
		Visible = false,
	})
	Theme.padding(toast, 7)
	local toastText = Theme.label(toast, { Name = "Text", Size = UDim2.fromScale(1, 1) }, 20)
	local toastId = 0
	notifyRemote.OnClientEvent:Connect(function(message: any)
		if type(message) ~= "string" then
			return
		end
		toastId += 1
		local thisToast = toastId
		toastText.Text = message
		toast.Visible = true
		toast.Position = UDim2.new(0.5, 0, 1, -100)
		Theme.tween(toast, 0.25, { Position = UDim2.new(0.5, 0, 1, -128) }, Enum.EasingStyle.Back)
		Theme.pop(toast, 0.08)
		local lower = string.lower(message)
		if string.find(lower, "falta") or string.find(lower, "no ") == 1 then
			Sfx.play("error")
		else
			Sfx.play("click")
		end
		task.delay(3.5, function()
			if toastId == thisToast then
				toast.Visible = false
			end
		end)
	end)
end

return ZonesClient
