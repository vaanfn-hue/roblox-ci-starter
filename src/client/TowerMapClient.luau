--!strict
-- TowerMapClient: los mapas de Torres del Caos en esta pantalla.
--   · Centra la arena en el mapa de la ronda (TowerRound.setCenter).
--   · Votación del mapa mientras corre la cuenta atrás de la cola.
--   · Luz propia de cada mapa, solo mientras juegas o miras la ronda.
--   · Glaciar: el suelo resbala. Tormenta: se ve hacia dónde va a soplar el viento, y relámpagos lejanos.
-- Las reglas están en TowerMaps.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TowerMaps = require(ReplicatedStorage.Shared.TowerMaps)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local TowerMapClient = {}

local function rgb(c: TowerMaps.Rgb): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- Luz de cada mapa. La niebla del Chaos Engine toca Density, Haze y Offset: aquí, solo el color.
type Mood = { snow: Color3?, light: { [string]: any }, air: { [string]: any } }

local MOODS: { [string]: Mood } = {
	glaciar = {
		light = {
			ClockTime = 9.5,
			Ambient = Color3.fromRGB(70, 86, 116),
			OutdoorAmbient = Color3.fromRGB(96, 114, 146),
			ColorShift_Top = Color3.fromRGB(205, 230, 255),
			ExposureCompensation = -0.55,
		},
		air = { Color = Color3.fromRGB(180, 215, 245), Decay = Color3.fromRGB(110, 150, 200) },
	},
	tormenta = {
		snow = Color3.fromRGB(92, 90, 128), -- las nubes son de nieve: aquí, de tormenta
		light = {
			ClockTime = 16.9,
			Ambient = Color3.fromRGB(100, 98, 142),
			OutdoorAmbient = Color3.fromRGB(136, 134, 184),
			ColorShift_Top = Color3.fromRGB(170, 175, 230),
			ExposureCompensation = 0.25,
		},
		air = { Color = Color3.fromRGB(120, 118, 160), Decay = Color3.fromRGB(60, 56, 96) },
	},
}

local MOOD_SECONDS = 0.6

local function inRound(): boolean
	return player:GetAttribute("InTowerRound") == true
end

local function startMood(state: Folder)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local base: Mood? = nil -- cómo estaba la lobby
	local shown = ""
	local terrain = Workspace.Terrain
	local snow = terrain:GetMaterialColor(Enum.Material.Snow)
	local function apply(mood: Mood)
		terrain:SetMaterialColor(Enum.Material.Snow, mood.snow or snow)
		Theme.tween(Lighting, MOOD_SECONDS, mood.light)
		if atmosphere then
			Theme.tween(atmosphere, MOOD_SECONDS, mood.air)
		end
	end
	local function update()
		local there = inRound() or player:GetAttribute("Spectating") == true
		local id = if there then TowerMaps.get(state:GetAttribute("Map")).id else ""
		if id == shown then
			return
		end
		shown = id
		local mood = MOODS[id]
		if mood then
			if base == nil then
				local saved: Mood = { light = {}, air = {} }
				for key in mood.light do
					saved.light[key] = (Lighting :: any)[key]
				end
				for key in mood.air do
					saved.air[key] = if atmosphere then (atmosphere :: any)[key] else nil
				end
				base = saved
			end
			apply(mood)
		elseif base then
			apply(base)
		end
	end
	player:GetAttributeChangedSignal("InTowerRound"):Connect(update)
	player:GetAttributeChangedSignal("Spectating"):Connect(update)
	state:GetAttributeChangedSignal("Map"):Connect(update)
	update()
end

-- ===== Glaciar: resbala =====
-- El personaje no sigue tu dirección al instante, sino que se va acercando a ella: al soltar o girar,
-- patina. Se hace justo después de que los controles muevan al personaje, así vale con teclado, mando y móvil.
local function startSlide(state: Folder)
	local slide = Vector3.zero
	RunService:BindToRenderStep("TowerIceSlide", Enum.RenderPriority.Input.Value + 1, function(dt)
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid == nil then
			return
		end
		local starting = state:GetAttribute("StartIn")
		local held = type(starting) == "number" and starting > 0
		if not inRound() or held or TowerMaps.get(state:GetAttribute("Map")).id ~= "glaciar" then
			slide = Vector3.zero
			return
		end
		local wanted = humanoid.MoveDirection
		if humanoid.FloorMaterial == Enum.Material.Air then
			slide = wanted -- en el aire se controla como siempre
			return
		end
		slide = slide:Lerp(wanted, TowerMaps.slideBlend(dt))
		if slide.Magnitude < 0.05 then
			slide = Vector3.zero
		end
		humanoid:Move(slide)
	end)
end

-- ===== Tormenta =====

local function startWind(gui: ScreenGui, state: Folder)
	local chip = Theme.panel(gui, {
		Name = "WindWarning",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -230),
		Size = UDim2.fromOffset(210, 52),
		Visible = false,
	})
	Theme.title(chip, {
		Name = "Text",
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -70, 1, -12),
		Text = "💨 ¡VIENTO!",
	}, 26)
	local arrow = Theme.title(chip, {
		Name = "Arrow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -32, 0.5, 0),
		Size = UDim2.fromOffset(40, 40),
		Text = "⬆",
		TextColor3 = Theme.colors.yellow,
	}, 34)
	local direction = Vector3.zero

	state:GetAttributeChangedSignal("Wind"):Connect(function()
		local wind = state:GetAttribute("Wind")
		direction = if typeof(wind) == "Vector3" then wind else Vector3.zero
		local blowing = direction.Magnitude > 0.1
		chip.Visible = blowing and inRound()
		if blowing and (inRound() or player:GetAttribute("Spectating") == true) then
			Effects.wind(direction, TowerMaps.WIND_WARNING + 0.4)
			Theme.pop(chip, 0.2)
			Sfx.play("whoosh", 0.7, 0.6)
		end
	end)
	-- La flecha apunta hacia donde te va a empujar, vista desde tu cámara.
	RunService.PreRender:Connect(function()
		local camera = Workspace.CurrentCamera
		if not chip.Visible or camera == nil then
			return
		end
		local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude > 0.01 then
			local ahead = look.Unit
			local right = Vector3.new(-ahead.Z, 0, ahead.X)
			arrow.Rotation = math.deg(math.atan2(direction:Dot(right), direction:Dot(ahead)))
		end
	end)

	-- Relámpagos lejanos: solo ambiente (los que hacen daño los lanza el servidor, con círculo rojo).
	task.spawn(function()
		while true do
			task.wait(7 + math.random() * 7)
			local there = inRound() or player:GetAttribute("Spectating") == true
			if there and TowerMaps.get(state:GetAttribute("Map")).id == "tormenta" then
				Effects.flash(Color3.fromRGB(190, 200, 255), 0.75, 0.35)
				task.delay(0.6, function()
					Sfx.play("rumble", 0.5, 0.7)
				end)
			end
		end
	end)
end

-- ===== Votación =====

type Card = { button: TextButton, votes: TextLabel, stroke: UIStroke? }

local function startVote(gui: ScreenGui, state: Folder)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("MapVote") :: RemoteEvent
	local count = #TowerMaps.MAPS
	local panel = Theme.panel(gui, {
		Name = "MapVote",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(12 + count * 202, 186),
		Visible = false,
	})
	Theme.pinBelowHud(panel, gui, 128)
	local title = Theme.title(panel, {
		Name = "Title",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 30),
	}, 26)
	local cards: { Card } = {}
	local mine: number? = nil
	local update: () -> ()
	for index, map in TowerMaps.MAPS do
		local button = Theme.button(panel, rgb(map.card), {
			Name = `Map{index}`,
			Position = UDim2.fromOffset(12 + (index - 1) * 202, 46),
			Size = UDim2.fromOffset(190, 128),
		})
		local function text(name: string, y: number, height: number, size: number, value: string): TextLabel
			return Theme.label(button, {
				Name = name,
				Position = UDim2.fromOffset(8, y),
				Size = UDim2.new(1, -16, 0, height),
				Text = value,
				ZIndex = button.ZIndex + 1,
			}, size)
		end
		text("Icon", 4, 40, 36, map.icon)
		text("MapName", 44, 28, 24, map.name)
		text("Description", 72, 22, 17, map.description)
		cards[index] = {
			button = button,
			votes = text("Votes", 98, 24, 18, ""),
			stroke = button:FindFirstChildOfClass("UIStroke"),
		}
		button.Activated:Connect(function()
			mine = index
			remote:FireServer(index)
			Sfx.play("click")
			Theme.pop(button, 0.12)
			update()
		end)
	end

	update = function()
		local raw = state:GetAttribute("MapVotes")
		local votes = if type(raw) == "string" and raw ~= "" then string.split(raw, "|") else {}
		local open = #votes > 0 and player:GetAttribute("TowerQueued") == true
		if open and not panel.Visible then
			mine = nil
			local scale = Theme.scaleOf(panel)
			scale.Scale = 0.6
			Theme.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
			Sfx.play("warning", 0.6, 1.3)
		end
		panel.Visible = open
		if not open then
			return
		end
		local countdown = state:GetAttribute("Countdown")
		local left = if type(countdown) == "number" then math.max(countdown - TowerMaps.VOTE_CLOSES, 0) else 0
		title.Text = `🗺️ ¿DÓNDE JUGAMOS? · {left} s`
		for index, card in cards do
			local total = tonumber(votes[index]) or 0
			card.votes.Text = if total == 1 then "1 voto" else `{total} votos`
			if card.stroke then
				card.stroke.Color = if mine == index then Theme.colors.gold else Theme.colors.dark
				card.stroke.Thickness = if mine == index then 4 else 2
			end
		end
	end
	state.AttributeChanged:Connect(update)
	player:GetAttributeChangedSignal("TowerQueued"):Connect(update)
	update()
end

function TowerMapClient.start(gui: ScreenGui)
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local function center()
		local map = TowerMaps.get(state:GetAttribute("Map"))
		TowerRound.setCenter(map.x, map.z)
	end
	state:GetAttributeChangedSignal("Map"):Connect(center)
	center()
	startMood(state)
	startSlide(state)
	startWind(gui, state)
	startVote(gui, state)
end

return TowerMapClient
