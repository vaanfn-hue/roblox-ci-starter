--!strict
-- UnlocksUI: enseña la interfaz poco a poco. Un jugador nuevo solo ve sus monedas y JUGAR; tras cada
-- ronda aparecen más botones, con un "¡NUEVO!" para que se noten. Las reglas están en Unlocks (con tests).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tutorial = require(ReplicatedStorage.Shared.Tutorial)
local Unlocks = require(ReplicatedStorage.Shared.Unlocks)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local UnlocksUI = {}

local CHECK_SECONDS = 0.5
local CALM_SECONDS = 3.2 -- pantalla despejada este rato: deja sitio a "¡ELIMINADO!", la tabla y el objetivo

local TAG_SECONDS = 8

local open: { [string]: boolean } = {}

-- ¿Ya se ve? Los atajos de teclado lo consultan para no usar un botón que aún no está.
function UnlocksUI.isOpen(feature: string): boolean
	return open[feature] == true
end

-- nil = el servidor aún no ha mandado los datos del jugador.
local function snapshot(): Unlocks.Snapshot?
	local rounds = player:GetAttribute("TowerRounds")
	local step = player:GetAttribute("TutorialStep")
	local stats = player:FindFirstChild("leaderstats")
	if type(rounds) ~= "number" or type(step) ~= "number" or stats == nil then
		return nil
	end
	local function stat(name: string): number
		local value = stats:FindFirstChild(name) :: IntValue?
		return if value then value.Value else 0
	end
	return {
		rounds = rounds,
		upgrades = stat("Upgrades"),
		rebirths = stat("Rebirths"),
		tutorialDone = Tutorial.isDone(step),
	}
end

-- Etiqueta "¡NUEVO!" pegada a la esquina del botón un rato.
local function tag(object: GuiObject)
	local label = Theme.label(object, {
		Name = "NewTag",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(30, 0),
		Size = UDim2.fromOffset(70, 22),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.colors.red,
		Text = "¡NUEVO!",
		ZIndex = object.ZIndex + 6,
	}, 14)
	Theme.corner(label, 8)
	Theme.pop(label, 0.3)
	task.delay(TAG_SECONDS, function()
		label:Destroy()
	end)
end

-- `features`: qué elementos de la pantalla enseña cada parte.
function UnlocksUI.start(gui: ScreenGui, features: { [string]: { GuiObject } })
	for _, objects in features do
		for _, object in objects do
			object.Visible = false
		end
	end

	-- En plena ronda, mirando o con la tabla abierta no se ve la barra: lo nuevo espera a después.
	local function busy(): boolean
		local results = gui:FindFirstChild("RoundResults") :: GuiObject?
		return player:GetAttribute("InTowerRound") == true
			or player:GetAttribute("Spectating") == true
			or (results ~= nil and results.Visible)
	end

	local function reveal(feature: string, celebrate: boolean)
		open[feature] = true
		for _, object in features[feature] do
			object.Visible = true
		end
		if not celebrate then
			return
		end
		task.wait() -- la barra se recoloca antes de medir dónde ha quedado
		for _, object in features[feature] do
			Theme.pop(object, 0.25)
			Effects.burstUI(Effects.centerOf(object), Theme.colors.yellow, 14)
			tag(object)
		end
	end

	task.spawn(function()
		local first = true
		local pending = true
		local calmSince = os.clock()
		while pending do
			if busy() then
				calmSince = os.clock()
			end
			local s = snapshot()
			if s and (first or os.clock() - calmSince >= CALM_SECONDS) then
				pending = false
				local revealed = false
				for feature in features do
					if open[feature] then
						continue
					elseif Unlocks.isOpen(feature, s) then
						-- Lo que ya tenía al entrar aparece sin más; solo se celebra lo que gana ahora.
						reveal(feature, not first)
						revealed = true
					else
						pending = true
					end
				end
				if revealed and not first then
					Sfx.play("legendary", 0.5)
				end
				first = false
			end
			task.wait(CHECK_SECONDS)
		end
	end)
end

return UnlocksUI
