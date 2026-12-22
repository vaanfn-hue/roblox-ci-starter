--!strict
-- TowerHeld: el objeto de la ronda que cada jugador lleva en la mano, en 3D y con su skin.
-- Es solo dibujo: el servidor reparte Tools sin mango y cada cliente les pone aquí el modelo, soldado a
-- la mano y sin peso ni choques. Así no cambia cómo te mueves ni a qué se le puede dar.

local Players = game:GetService("Players")

local ItemModels = require(script.Parent.ItemModels)

local TowerHeld = {}

local player = Players.LocalPlayer
local MODEL_NAME = "HeldItem"
-- Postura de Roblox de brazo extendido (la normal solo sale con objetos que llevan mango).
local HOLD_R15 = "rbxassetid://507768375"
local HOLD_R6 = "rbxassetid://182393478"

type Hold = { scale: number, cf: CFrame }

local FORWARD = CFrame.Angles(0, math.rad(90), 0) -- los que apuntan a +X, hacia delante
local HOLDS: { [string]: Hold } = {
	bloques = { scale = 0.5, cf = CFrame.new(0, 0.6, -0.1) },
	empujon = { scale = 0.95, cf = FORWARD },
	plataforma = { scale = 0.55, cf = CFrame.new(0, 0.35, -0.2) },
	escudo = { scale = 0.95, cf = CFrame.new(0, 0.1, -0.55) * CFrame.Angles(0, math.pi, 0) },
	escalera = { scale = 0.5, cf = CFrame.new(0, 0.6, -0.1) },
	bomba = { scale = 0.7, cf = CFrame.new(0, 0.8, -0.1) },
	arpon = { scale = 1, cf = FORWARD * CFrame.new(0.5, 0, 0) },
	gancho = { scale = 0.75, cf = CFrame.new(0, 0.35, 0) },
	cambiazo = { scale = 0.55, cf = CFrame.new(0, 0.8, -0.1) },
	agujero = { scale = 0.65, cf = CFrame.new(0, 0.95, -0.1) },
}

local function clear(character: Model)
	local old = character:FindFirstChild(MODEL_NAME)
	if old then
		old:Destroy()
	end
end

local function hold(owner: Player, character: Model, tool: Tool)
	local itemId = tool:GetAttribute("TowerItem")
	if type(itemId) ~= "string" then
		return
	end
	clear(character)
	local hand = (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) :: BasePart?
	local grip = if hand then hand:FindFirstChild("RightGripAttachment") :: Attachment? else nil
	if hand == nil or grip == nil then
		return
	end
	local info = HOLDS[itemId] or { scale = 0.6, cf = CFrame.new(0, 0.7, 0) }
	local model = ItemModels.build(itemId, owner:GetAttribute("ToolSkin"))
	model.Name = MODEL_NAME
	model:ScaleTo(info.scale)
	model:PivotTo(grip.WorldCFrame * info.cf)
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = item
			weld.Parent = item
			item.Anchored = false
		end
	end
	model.Parent = character
end

local function watchCharacter(owner: Player, character: Model)
	local pose: AnimationTrack? = nil

	-- La postura solo la pone cada uno en su personaje: Roblox se la enseña a los demás.
	local function setPose(active: boolean)
		if owner ~= player then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
		if humanoid == nil or animator == nil then
			return
		end
		if pose == nil and active then
			local animation = Instance.new("Animation")
			animation.AnimationId = if humanoid.RigType == Enum.HumanoidRigType.R15 then HOLD_R15 else HOLD_R6
			local track = animator:LoadAnimation(animation)
			track.Priority = Enum.AnimationPriority.Action
			track.Looped = true
			pose = track
		end
		if pose then
			if active then
				pose:Play(0.12)
			else
				pose:Stop(0.12)
			end
		end
	end

	local function onChild(child: Instance)
		if child:IsA("Tool") and child:GetAttribute("TowerItem") ~= nil then
			setPose(true)
			hold(owner, character, child)
		end
	end
	character.ChildAdded:Connect(onChild)
	character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") and character:FindFirstChildOfClass("Tool") == nil then
			setPose(false)
			clear(character)
		end
	end)
	for _, child in character:GetChildren() do
		onChild(child)
	end
end

local function watchPlayer(owner: Player)
	if owner.Character then
		watchCharacter(owner, owner.Character)
	end
	owner.CharacterAdded:Connect(function(character)
		watchCharacter(owner, character)
	end)
end

function TowerHeld.start()
	for _, owner in Players:GetPlayers() do
		watchPlayer(owner)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

return TowerHeld
