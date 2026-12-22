--!strict
-- LightBudget: en móvil (o con los efectos reducidos) solo se encienden las luces del mapa más cercanas.
-- La lobby tiene casi 200 y cada una cuesta, aunque esté lejos y no se note. Se apagan y encienden poco
-- a poco, solo en esta pantalla. En PC se quedan todas como estaban.

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local Theme = require(script.Parent.Theme)

local LightBudget = {}

local MAX_LIGHTS = 14
local REFRESH_SECONDS = 0.5
local FADE_SECONDS = 0.35

type Entry = { light: Light, part: BasePart, brightness: number, range: number, on: boolean, distance: number }

local function setOn(entry: Entry, on: boolean)
	if entry.on == on then
		return
	end
	entry.on = on
	if on then
		entry.light.Enabled = true
		Theme.tween(entry.light, FADE_SECONDS, { Brightness = entry.brightness })
	else
		Theme.tween(entry.light, FADE_SECONDS, { Brightness = 0 })
		task.delay(FADE_SECONDS, function()
			if not entry.on then
				entry.light.Enabled = false
			end
		end)
	end
end

function LightBudget.start()
	local entries: { [Light]: Entry } = {}

	local function add(item: Instance)
		if not (item:IsA("PointLight") or item:IsA("SpotLight") or item:IsA("SurfaceLight")) then
			return
		end
		local light = item :: PointLight
		local part = light:FindFirstAncestorWhichIsA("BasePart")
		if part and light.Enabled and entries[light] == nil then
			entries[light] = {
				light = light,
				part = part,
				brightness = light.Brightness,
				range = light.Range,
				on = true,
				distance = 0,
			}
		end
	end
	local function watch(folder: Instance)
		for _, item in folder:GetDescendants() do
			add(item)
		end
		folder.DescendantAdded:Connect(add)
		folder.DescendantRemoving:Connect(function(item)
			entries[item :: Light] = nil
		end)
	end
	-- Solo lo que es decorado: las luces de los objetos y de los eventos de la ronda no se tocan.
	for _, name in { "Decor", "LobbyLife", "EggStands" } do
		task.spawn(function()
			local folder = Workspace:WaitForChild(name, 30)
			if folder then
				watch(folder)
			end
		end)
	end

	local wasReduced = false
	local function setPostEffects(on: boolean)
		for _, effect in Lighting:GetChildren() do
			if effect:IsA("SunRaysEffect") or effect:IsA("DepthOfFieldEffect") then
				effect.Enabled = on
			end
		end
	end

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			local reduced = Effects.reduced
			if reduced ~= wasReduced then
				wasReduced = reduced
				setPostEffects(not reduced)
				if not reduced then
					for _, entry in entries do
						setOn(entry, true)
					end
				end
			end
			local camera = Workspace.CurrentCamera
			if not reduced or camera == nil then
				continue
			end
			local eye = camera.CFrame.Position
			local list: { Entry } = {}
			for _, entry in entries do
				-- Las que ya están encendidas tienen una pequeña ventaja: así no parpadean en el límite.
				local away = (entry.part.Position - eye).Magnitude - entry.range
				entry.distance = away - (if entry.on then 6 else 0)
				table.insert(list, entry)
			end
			table.sort(list, function(a, b)
				return a.distance < b.distance
			end)
			for index, entry in list do
				setOn(entry, index <= MAX_LIGHTS)
			end
		end
	end)
end

return LightBudget
