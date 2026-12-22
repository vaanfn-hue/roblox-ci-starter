--!strict
-- Lightning: un rayo con aviso. Un círculo rojo marca el suelo y al poco cae el rayo ahí: rompe bloques y
-- empuja a quien siga dentro. Lo usan el evento "Tormenta de rayos" y el mapa Tormenta.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local TowerItems = require(script.Parent.TowerItems)

local Lightning = {}

local PUSH = 30
local COLOR = Color3.fromRGB(170, 220, 255)

export type Options = {
	arena: Folder,
	items: TowerItems.TowerItems,
	notify: (player: Player, message: string) -> (),
}

local function neon(name: string, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	part.Color = color
	return part
end

-- Lanza un rayo a los pies de `player`. Devuelve cómo anularlo antes de que caiga (nil = no tiene personaje).
function Lightning.strike(options: Options, player: Player): (() -> ())?
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if root == nil then
		return nil
	end
	local ground = root.Position - Vector3.new(0, 3, 0)
	local radius = ChaosEvents.LIGHTNING_RADIUS
	local mark = neon("LightningWarning", Color3.fromRGB(255, 50, 50))
	mark.Shape = Enum.PartType.Cylinder
	mark.Transparency = 0.35
	mark.Size = Vector3.new(0.3, radius * 2, radius * 2)
	mark.CFrame = CFrame.new(ground) * CFrame.Angles(0, 0, math.pi / 2)
	mark.Parent = options.arena
	local cancelled = false
	task.delay(ChaosEvents.LIGHTNING_WARNING, function()
		mark:Destroy()
		if cancelled or options.arena.Parent == nil then
			return
		end
		local bolt = neon("LightningBolt", COLOR)
		bolt.Size = Vector3.new(0.8, 120, 0.8)
		bolt.Position = ground + Vector3.new(0, 60, 0)
		bolt.Parent = options.arena
		task.delay(0.3, function()
			bolt:Destroy()
		end)
		options.items:blast(ground, radius, COLOR)
		for _, hit in options.items:shockwave(ground, radius, PUSH, nil) do
			options.notify(hit, "⚡ ¡Te ha alcanzado un rayo!")
		end
	end)
	return function()
		cancelled = true
		mark:Destroy()
	end
end

return Lightning
