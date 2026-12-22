--!strict
-- Sfx: sonidos de interfaz y de efectos, con la Audio API (AudioPlayer → Wire → AudioDeviceOutput).
-- Usa sonidos que vienen con Roblox (rbxasset://sounds/…), así que no depende de audios subidos.
-- Cada reproducción crea un AudioPlayer corto y lo borra al terminar; hay un tope de sonidos a la vez.

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

local Sfx = {}

type Def = { asset: string, volume: number, speed: number? }

local SOUNDS: { [string]: Def } = {
	click = { asset = "rbxasset://sounds/clickfast.wav", volume = 0.5 },
	buy = { asset = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, speed = 1.25 },
	coins = { asset = "rbxasset://sounds/electronicpingshort.wav", volume = 0.35, speed = 1.6 },
	error = { asset = "rbxasset://sounds/switch.wav", volume = 0.6, speed = 0.7 },
	warning = { asset = "rbxasset://sounds/electronicpingshort.wav", volume = 0.7, speed = 0.8 },
	whoosh = { asset = "rbxasset://sounds/swoosh.wav", volume = 0.6 },
	explosion = { asset = "rbxasset://sounds/impact_explosion_03.mp3", volume = 0.7 },
	rumble = { asset = "rbxasset://sounds/bass.mp3", volume = 0.9, speed = 0.6 },
	legendary = { asset = "rbxasset://sounds/Launching rocket.wav", volume = 0.6 },
	victory = { asset = "rbxasset://sounds/victory.wav", volume = 0.7 },
	defeat = { asset = "rbxasset://sounds/bass.mp3", volume = 0.7, speed = 0.45 },
	pickup = { asset = "rbxasset://sounds/flashbulb.wav", volume = 0.5, speed = 1.3 },
	hatch = { asset = "rbxasset://sounds/snap.wav", volume = 0.7 },
	glass = { asset = "rbxasset://sounds/glassbreak.wav", volume = 0.6 },
	spring = { asset = "rbxasset://sounds/short spring sound.wav", volume = 0.5 },
	-- Torres del Caos (TowerFeel)
	place = { asset = "rbxasset://sounds/Kerplunk.wav", volume = 0.55, speed = 0.9 },
	harpoon = { asset = "rbxasset://sounds/swordlunge.wav", volume = 0.7 },
	chain = { asset = "rbxasset://sounds/unsheath.wav", volume = 0.55 },
	launch = { asset = "rbxasset://sounds/swordslash.wav", volume = 0.7, speed = 0.8 },
	hit = { asset = "rbxasset://sounds/hit.wav", volume = 0.7 },
	land = { asset = "rbxasset://sounds/action_jump_land.mp3", volume = 1, speed = 0.6 },
	shield = { asset = "rbxasset://sounds/electronicpingshort.wav", volume = 0.6, speed = 0.5 },
	heartbeat = { asset = "rbxasset://sounds/action_jump_land.mp3", volume = 0.8, speed = 0.45 },
	eliminated = { asset = "rbxasset://sounds/uuhhh.mp3", volume = 0.8 },
	kill = { asset = "rbxasset://sounds/victory.wav", volume = 0.55, speed = 1.5 },
}

local MAX_PLAYING = 12

local output: AudioDeviceOutput? = nil
local playing = 0

local function getOutput(): AudioDeviceOutput
	if output == nil or output.Parent == nil then
		local folder = SoundService:FindFirstChild("SfxOutput") or Instance.new("Folder")
		folder.Name = "SfxOutput"
		folder.Parent = SoundService
		local device = Instance.new("AudioDeviceOutput")
		device.Parent = folder
		output = device
	end
	return output :: AudioDeviceOutput
end

-- Reproduce un sonido por nombre. `volume` multiplica el volumen (0 = silencio) y `speed` cambia el tono.
function Sfx.play(name: string, volume: number?, speed: number?)
	local def = SOUNDS[name]
	-- Volumen de sonidos elegido en Ajustes (0 = silenciados).
	local setting = Players.LocalPlayer:GetAttribute("SettingSfx")
	if type(setting) ~= "number" then
		setting = 1
	end
	if def == nil or playing >= MAX_PLAYING or (volume and volume <= 0.01) or setting <= 0.01 then
		return
	end
	local device = getOutput()
	local audio = Instance.new("AudioPlayer")
	audio.Asset = def.asset
	audio.Volume = def.volume * (volume or 1) * setting
	audio.PlaybackSpeed = speed or def.speed or 1
	audio.Parent = device.Parent
	local wire = Instance.new("Wire")
	wire.SourceInstance = audio
	wire.TargetInstance = device
	wire.Parent = audio
	playing += 1
	local done = false
	local function finish()
		if not done then
			done = true
			playing -= 1
			audio:Destroy()
		end
	end
	audio.Ended:Connect(finish)
	task.delay(8, finish) -- por si no llega a cargar
	audio:Play()
end

-- Volumen según la distancia a la cámara: para explosiones y efectos del mundo.
function Sfx.playAt(name: string, position: Vector3, maxDistance: number, speed: number?)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return
	end
	local distance = (camera.CFrame.Position - position).Magnitude
	if distance > maxDistance then
		return
	end
	Sfx.play(name, 1 - distance / maxDistance, speed)
end

return Sfx
