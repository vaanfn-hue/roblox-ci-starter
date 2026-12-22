--!strict
-- Panel de Ajustes (botón con engranaje en el marcador): volumen de la música, de los sonidos y nivel
-- de efectos. Cada botón recorre sus pasos; el cambio se aplica al momento y se manda al servidor,
-- que lo valida y lo guarda con el progreso (ver Settings y PlayerDataService.setSettings).
--
-- Efectos reducidos (o "Automático" en pantallas táctiles): sin temblores de cámara, destellos suaves,
-- menos confeti y las partículas del mapa al 30 %. Ayuda en móviles poco potentes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Settings = require(ReplicatedStorage.Shared.Settings)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer
local saveRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SaveSettings") :: RemoteEvent

local SettingsUI = {}

local REDUCED_PARTICLES = 0.3
local ROW_HEIGHT = 64

local function current(): Settings.Settings
	return (
		Settings.sanitize({
			music = player:GetAttribute("SettingMusic"),
			sfx = player:GetAttribute("SettingSfx"),
			effects = player:GetAttribute("SettingEffects"),
		})
	)
end

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- ----- Partículas del mapa al reducir efectos -----

local reduced = false

local function scaleEmitter(emitter: ParticleEmitter)
	if emitter:IsDescendantOf(Workspace) == false then
		return
	end
	local base = emitter:GetAttribute("BaseRate")
	if type(base) ~= "number" then
		base = emitter.Rate
		emitter:SetAttribute("BaseRate", base)
	end
	emitter.Rate = if reduced then base * REDUCED_PARTICLES else base
end

local function applyEffects()
	local nextReduced = Settings.reducedEffects(current().effects, isTouch())
	Effects.reduced = nextReduced
	if nextReduced == reduced then
		return
	end
	reduced = nextReduced
	for _, item in Workspace:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			scaleEmitter(item)
		end
	end
end

-- ----- Panel -----

local function volumeText(value: number): string
	return if value <= 0.01 then "Silencio" else `{math.floor(value * 100 + 0.5)} %`
end

function SettingsUI.start(gui: ScreenGui, hud: Frame)
	local open = Theme.button(hud, Theme.colors.blue, {
		Name = "Settings",
		LayoutOrder = 11,
		Size = UDim2.fromOffset(52, 52),
		Text = "",
	})
	Theme.icon(open, Theme.icons.gear, 40, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = open.ZIndex + 1,
	})

	local panel = Theme.panel(gui, {
		Name = "SettingsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromOffset(440, 84 + 3 * (ROW_HEIGHT + 8)),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.blue
	border.Transparency = 0.2
	border.Thickness = 2
	Theme.padding(panel, 14)
	Theme.badge(panel, Theme.icons.gear, Theme.colors.blue, 40, { ZIndex = 9 })
	Theme.title(panel, {
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -100, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Ajustes",
		ZIndex = 9,
	}, 30)
	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(40, 40),
		Text = "X",
		ZIndex = 9,
	})

	local list = Theme.new("Frame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 54),
		Size = UDim2.new(1, 0, 1, -54),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	local function row(order: number, icon: string, name: string, color: Color3): TextButton
		local frame = Theme.panel(list, {
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundTransparency = 0.3,
			ZIndex = 9,
		})
		Theme.badge(frame, icon, color, 46, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			ZIndex = 10,
		})
		Theme.title(frame, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 68, 0.5, 0),
			Size = UDim2.new(1, -230, 0, 30),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = name,
			ZIndex = 10,
		}, 22)
		return Theme.button(frame, color, {
			Name = "Value",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(150, 44),
			Text = "",
			ZIndex = 10,
		})
	end

	local musicButton = row(1, "🎵", "Música", Theme.colors.purple)
	local sfxButton = row(2, "🔊", "Sonidos", Theme.colors.green)
	local effectsButton = row(3, "✨", "Efectos", Theme.colors.orange)

	local function refresh()
		local s = current()
		musicButton.Text = volumeText(s.music)
		sfxButton.Text = volumeText(s.sfx)
		effectsButton.Text = Settings.EFFECT_NAMES[s.effects]
		applyEffects()
	end

	-- Se aplica ya en este cliente y se manda al servidor para que lo guarde.
	local function change(patch: { [string]: any })
		local s = current()
		for key, value in patch do
			(s :: any)[key] = value
		end
		player:SetAttribute("SettingMusic", s.music)
		player:SetAttribute("SettingSfx", s.sfx)
		player:SetAttribute("SettingEffects", s.effects)
		saveRemote:FireServer(s)
		refresh()
		Sfx.play("click")
	end

	musicButton.Activated:Connect(function()
		change({ music = Settings.nextVolume(current().music) })
	end)
	sfxButton.Activated:Connect(function()
		change({ sfx = Settings.nextVolume(current().sfx) })
	end)
	effectsButton.Activated:Connect(function()
		change({ effects = Settings.nextEffects(current().effects) })
	end)

	local function setOpen(value: boolean)
		panel.Visible = value
		if value then
			Theme.pop(panel, 0.06)
			refresh()
		end
	end
	open.Activated:Connect(function()
		Sfx.play("click")
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		Sfx.play("click")
		setOpen(false)
	end)

	for _, name in { "SettingMusic", "SettingSfx", "SettingEffects" } do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(applyEffects)
	Workspace.DescendantAdded:Connect(function(item)
		if reduced and item:IsA("ParticleEmitter") then
			task.defer(scaleEmitter, item)
		end
	end)
	refresh()
end

return SettingsUI
