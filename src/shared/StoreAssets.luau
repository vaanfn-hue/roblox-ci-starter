--!strict
-- StoreAssets: modelos de la tienda de Roblox guardados en el place (ReplicatedStorage.StoreAssets). Las
-- mallas no se pueden crear desde código, así que NO están en el repositorio. Si faltan, cada sitio usa su
-- versión hecha con piezas.
--   · Creatures: "15+ Creature Pack" de Corvin_kp (100345039086368), sin su script ni sus luces.
--   · Props: "Simulator Props Pack Vol. 2" de k40sk1ng (128717411560134).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StoreAssets = {}

local function find(group: string, name: string): Instance?
	local root = ReplicatedStorage:FindFirstChild("StoreAssets")
	local folder = if root then root:FindFirstChild(group) else nil
	return if folder then folder:FindFirstChild(name) else nil
end

function StoreAssets.creature(name: string): Model?
	local template = find("Creatures", name)
	return if template and template:IsA("Model") then template:Clone() else nil
end

-- Un objeto con la altura pedida (guarda sus proporciones), apoyado en el punto `ground`.
function StoreAssets.prop(name: string, height: number, ground: CFrame): MeshPart?
	local template = find("Props", name)
	if template == nil or not template:IsA("MeshPart") then
		return nil
	end
	local prop = template:Clone()
	prop.Size = template.Size * (height / template.Size.Y)
	prop.CFrame = ground * CFrame.new(0, height / 2, 0)
	prop.Anchored = true
	prop.CanCollide = false
	prop.CanTouch = false
	prop.CanQuery = false
	return prop
end

return StoreAssets
