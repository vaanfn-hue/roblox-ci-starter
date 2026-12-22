--!strict
-- LobbyClient: la parte del hub que solo se ve y se oye en cada jugador.
--   · Erupción: con el atributo EruptionPhase del Workspace (lo pone LobbyService) suena el temblor,
--     tiembla la cámara si estás cerca y, al estallar, explosión y destello.
--   · Orbes: cuando el servidor te paga uno (atributos OrbsCollected / OrbCoins), suena y sale el número.
--   · Música de fondo: una pista suave en bucle (Audio API). Baja durante las rondas de Torres del Caos.

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local Eruption = require(game:GetService("ReplicatedStorage").Shared.Eruption)
local Format = require(game:GetService("ReplicatedStorage").Shared.Format)
local Sfx = require(script.Parent.Sfx)

local LobbyClient = {}

-- "Ambient Pads & Deep Sub Bass Calm" (Creator Store, gratis, de DistroKid): pads suaves con bajo profundo.
local MUSIC_ASSET = "rbxassetid://122506201887255"
local MUSIC_VOLUME_HUB = 0.35
local MUSIC_VOLUME_ROUND = 0.12
local CALDERA = Vector3.new(Eruption.CENTER_X, 0, Eruption.CENTER_Z)
local SHAKE_DISTANCE = 140

local player = Players.LocalPlayer

local function nearCaldera(): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root == nil or not root:IsA("BasePart") or player:GetAttribute("InTowerRound") == true then
		return false
	end
	return (root.Position - CALDERA).Magnitude < SHAKE_DISTANCE
end

local function startMusic()
	local folder = Instance.new("Folder")
	folder.Name = "Music"
	folder.Parent = SoundService
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = folder
	local music = Instance.new("AudioPlayer")
	music.Asset = MUSIC_ASSET
	music.Looping = true
	music.Volume = 0
	music.Parent = folder
	local wire = Instance.new("Wire")
	wire.SourceInstance = music
	wire.TargetInstance = output
	wire.Parent = music
	music:Play()

	local function target(): number
		local setting = player:GetAttribute("SettingMusic")
		local scale = if type(setting) == "number" then setting else 1
		return scale * (if player:GetAttribute("InTowerRound") == true then MUSIC_VOLUME_ROUND else MUSIC_VOLUME_HUB)
	end
	-- Entra poco a poco y se ajusta al entrar o salir de una ronda.
	TweenService:Create(music, TweenInfo.new(4), { Volume = target() }):Play()
	player:GetAttributeChangedSignal("InTowerRound"):Connect(function()
		TweenService:Create(music, TweenInfo.new(1.5), { Volume = target() }):Play()
	end)
	player:GetAttributeChangedSignal("SettingMusic"):Connect(function()
		TweenService:Create(music, TweenInfo.new(0.4), { Volume = target() }):Play()
	end)
end

function LobbyClient.start(gui: ScreenGui)
	startMusic()

	Workspace:GetAttributeChangedSignal("EruptionPhase"):Connect(function()
		local phase = Workspace:GetAttribute("EruptionPhase")
		if not nearCaldera() then
			return
		end
		if phase == "aviso" then
			Sfx.play("rumble")
			Effects.shake(0.25, 6)
		elseif phase == "erupcion" then
			Sfx.play("explosion")
			Sfx.play("rumble")
			Effects.shake(0.9, 1.2)
			Effects.flash(Color3.fromRGB(255, 120, 40), 0.35, 0.6)
		end
	end)

	player:GetAttributeChangedSignal("OrbsCollected"):Connect(function()
		local coins = player:GetAttribute("OrbCoins")
		local gold = player:GetAttribute("OrbGold") == true
		Sfx.play("coins", 1, if gold then 1.2 else 1.6)
		if type(coins) == "number" then
			local center = gui.AbsoluteSize / 2
			Effects.floatText(
				center - Vector2.new(0, 60),
				`+{Format.number(coins)} 💰`,
				if gold then Color3.fromRGB(255, 215, 70) else Color3.fromRGB(255, 150, 60)
			)
		end
	end)
end

return LobbyClient
