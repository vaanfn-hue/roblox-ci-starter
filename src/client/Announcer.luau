--!strict
-- Announcer: anuncios de los eventos del Chaos Engine.
--   · Aviso: tarjeta grande "¡EVENTO INMINENTE!" con icono, nombre, descripción, cuenta atrás y el
--     color de su rareza. Entra con rebote, pita cada segundo y sale al lanzarse el evento.
--   · Los legendarios tienen presentación especial: borde arcoíris girando, destello y temblor.
--   · Mientras un evento está activo, un chip pequeño bajo el marcador recuerda cuál es.
-- Solo lee los atributos que publica el servidor (ChaosWarning y ChaosActive en TowerGame).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local Announcer = {}

local function rarityOf(event: ChaosEvents.Event?)
	local rarity = if event then Theme.rarity[event.rarity] else nil
	return rarity or Theme.rarity.comun
end

function Announcer.start(gui: ScreenGui)
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder

	-- ===== Tarjeta del aviso =====
	local card = Theme.panel(gui, {
		Name = "ChaosAnnouncement",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 128),
		Size = UDim2.fromOffset(540, 150),
		BackgroundTransparency = 0.08,
		Visible = false,
		ZIndex = 10,
	})
	local border = card:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Thickness = 3
	border.Transparency = 0
	local rainbow = Theme.new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Theme.colors.red),
			ColorSequenceKeypoint.new(0.25, Theme.colors.yellow),
			ColorSequenceKeypoint.new(0.5, Theme.colors.green),
			ColorSequenceKeypoint.new(0.75, Theme.colors.blue),
			ColorSequenceKeypoint.new(1, Theme.colors.purple),
		}),
		Enabled = false,
	}, border)

	local icon = Theme.badge(card, "⚠", Theme.colors.orange, 96, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 18, 0.5, 0),
		ZIndex = 11,
	})
	local header = Theme.title(card, {
		Position = UDim2.fromOffset(130, 12),
		Size = UDim2.new(1, -250, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "¡EVENTO INMINENTE!",
		ZIndex = 11,
	}, 26)
	local name = Theme.title(card, {
		Position = UDim2.fromOffset(130, 40),
		Size = UDim2.new(1, -250, 0, 48),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 11,
	}, 46)
	local description = Theme.label(card, {
		Position = UDim2.fromOffset(130, 92),
		Size = UDim2.new(1, -250, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.muted,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
		ZIndex = 11,
	}, 20)
	local rarityChip = Theme.label(card, {
		Position = UDim2.fromOffset(130, 118),
		Size = UDim2.fromOffset(120, 20),
		BackgroundTransparency = 0,
		TextColor3 = Theme.colors.dark,
		ZIndex = 11,
	}, 16)
	Theme.corner(rarityChip, 6)
	local countdown = Theme.title(card, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -18, 0.5, 0),
		Size = UDim2.fromOffset(104, 64),
		Text = "00:03",
		ZIndex = 11,
	}, 44)

	-- ===== Chip del evento activo =====
	local active = Theme.panel(gui, {
		Name = "ChaosActive",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 122),
		Size = UDim2.fromOffset(360, 34),
		Visible = false,
	})
	local activeText = Theme.label(active, {
		Size = UDim2.fromScale(1, 1),
		TextColor3 = Theme.colors.yellow,
	}, 20)
	Theme.padding(active, 6)

	-- ===== Lógica =====
	local showing: ChaosEvents.Event? = nil
	local endsAt = 0
	local lastSecond = -1
	local spin: RBXScriptConnection? = nil

	local function hide()
		if not card.Visible then
			return
		end
		local scale = Theme.scaleOf(card)
		Theme.tween(scale, 0.25, { Scale = 1.15 })
		Theme.tween(card, 0.25, { BackgroundTransparency = 1 })
		task.delay(0.26, function()
			if showing == nil then
				card.Visible = false
				card.BackgroundTransparency = 0.08
			end
		end)
		if spin then
			spin:Disconnect()
			spin = nil
		end
	end

	local function show(event: ChaosEvents.Event)
		showing = event
		local rarity = rarityOf(event)
		local legendary = event.rarity == "legendario"
		endsAt = os.clock() + ChaosEvents.WARNING_SECONDS
		lastSecond = -1

		local byGhosts = state:GetAttribute("GhostChose") == true
		header.Text = if byGhosts then "👻 ¡LOS FANTASMAS HAN ELEGIDO!" else "¡EVENTO INMINENTE!"
		header.TextColor3 = rarity.color
		name.Text = string.upper(event.name)
		description.Text = event.description
		rarityChip.Text = rarity.label
		rarityChip.BackgroundColor3 = rarity.color
		border.Color = if legendary then Color3.new(1, 1, 1) else rarity.color
		rainbow.Enabled = legendary
		local glyph = icon:FindFirstChild("Glyph") :: TextLabel
		glyph.Text = event.icon
		local gradient = icon:FindFirstChildOfClass("UIGradient") :: UIGradient
		gradient.Color = ColorSequence.new(
			rarity.color:Lerp(Color3.new(1, 1, 1), 0.35),
			rarity.color:Lerp(Color3.new(0, 0, 0), 0.35)
		)

		-- Entrada: cae desde arriba con rebote.
		card.Visible = true
		card.BackgroundTransparency = 0.08
		card.Position = UDim2.new(0.5, 0, 0, 40)
		local scale = Theme.scaleOf(card)
		scale.Scale = 0.6
		Theme.tween(card, 0.4, { Position = UDim2.new(0.5, 0, 0, 128) }, Enum.EasingStyle.Back)
		Theme.tween(scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
		Theme.pop(icon, 0.3)

		if legendary then
			Sfx.play("legendary")
			Effects.flash(rarity.color, 0.45, 0.9)
			Effects.shake(0.5, 0.8)
			if spin == nil then
				spin = RunService.PreRender:Connect(function(dt)
					rainbow.Rotation = (rainbow.Rotation + dt * 240) % 360
				end)
			end
		elseif event.rarity == "epico" then
			Effects.flash(rarity.color, 0.25, 0.5)
		end
	end

	RunService.PreRender:Connect(function()
		local event = showing
		if event == nil or not card.Visible then
			return
		end
		local left = math.max(0, endsAt - os.clock())
		local seconds = math.ceil(left)
		countdown.Text = string.format("00:%02d", seconds)
		if seconds ~= lastSecond and seconds > 0 then
			lastSecond = seconds
			countdown.TextColor3 = if seconds <= 1 then Theme.colors.red else Theme.colors.text
			Theme.pop(countdown, 0.25)
			Sfx.play("warning", 1, 0.8 + (ChaosEvents.WARNING_SECONDS - seconds) * 0.15)
		end
	end)

	local function update()
		local inRound = player:GetAttribute("InTowerRound") == true or player:GetAttribute("Spectating") == true
		local warning = state:GetAttribute("ChaosWarning")
		local warningText = if type(warning) == "string" then warning else ""
		if inRound and warningText ~= "" then
			local event = ChaosEvents.byName(warningText)
			if event and showing ~= event then
				show(event)
			end
		else
			showing = nil
			hide()
		end

		local current = state:GetAttribute("ChaosActive")
		local activeNames = if type(current) == "string" then current else ""
		active.Visible = inRound and activeNames ~= "" and showing == nil
		if active.Visible then
			local first = ChaosEvents.byName((string.split(activeNames, " · "))[1])
			activeText.Text = `{if first then first.icon else "⚡"} {activeNames}`
			activeText.TextColor3 = rarityOf(first).color
		end
	end

	state:GetAttributeChangedSignal("ChaosWarning"):Connect(update)
	state:GetAttributeChangedSignal("ChaosActive"):Connect(update)
	player:GetAttributeChangedSignal("InTowerRound"):Connect(update)
	player:GetAttributeChangedSignal("Spectating"):Connect(update)
	update()
end

return Announcer
