--!strict
-- Creatures: las mascotas que usan un modelo con esqueleto (StoreAssets) en vez de piezas. Aquí se elige qué
-- criatura es cada mascota y se mueven sus huesos (alas, patas, cola…) con CreatureMotion.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CreatureMotion = require(ReplicatedStorage.Shared.CreatureMotion)
local Effects = require(script.Parent.Effects)
local StoreAssets = require(ReplicatedStorage.Shared.StoreAssets)

local Creatures = {}

-- size: lado más largo, en studs (con las alas abiertas o la cola incluidas).
local SPECIES: { [string]: { model: string, size: number } } = {
	zorro = { model = "Blaze Kitsune", size = 3.1 },
	dragon = { model = "Inferno Dragon", size = 5 },
	dragon_hielo = { model = "Frost Dragon", size = 5 },
	lobo = { model = "Dire Wolf", size = 3.8 },
	ent = { model = "Jungle Triceratops", size = 4.6 },
	aguila = { model = "Thunderbird", size = 4.8 },
	quimera = { model = "Storm Griffin", size = 5.4 },
	zorro_estelar = { model = "Frost Kitsune", size = 3.5 },
	fenix_caos = { model = "Ember Phoenix", size = 5.2 },
	lince_magma = { model = "Shadow Panther", size = 4.4 },
	leviatan = { model = "Abyss Watcher", size = 3.8 },
	emperador = { model = "Void Dragon", size = 5.8 },
}

local ANIMATE_DISTANCE = 110
local EMITTERS = 3 -- por mascota; con los efectos reducidos (móvil), solo una
local PARTICLE_RATE = 0.5

type Joint = { bone: Bone, side: number, right: Vector3, up: Vector3, back: Vector3 }
type Rig = { joints: { Joint }, position: Vector3, speed: number, phase: number }

local rigs: { [Model]: Rig } = {}
local started = false

local function makeRig(body: BasePart): Rig
	local joints: { Joint } = {}
	for _, bone in body:GetDescendants() do
		if bone:IsA("Bone") then
			-- Los ejes del cuerpo vistos desde el hueso: así da igual cómo esté orientado cada uno.
			local frame = bone.WorldCFrame
			local x = body.CFrame:PointToObjectSpace(frame.Position).X
			local isLeft = if math.abs(x) > 0.02 then x < 0 else string.sub(bone.Name, -1) == "L"
			table.insert(joints, {
				bone = bone,
				side = if isLeft then -1 else 1,
				right = frame:VectorToObjectSpace(body.CFrame.RightVector),
				up = frame:VectorToObjectSpace(body.CFrame.UpVector),
				back = frame:VectorToObjectSpace(-body.CFrame.LookVector),
			})
		end
	end
	return { joints = joints, position = body.Position, speed = 0, phase = math.random() * 10 }
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	if camera == nil or dt <= 0 then
		return
	end
	local eye = camera.CFrame.Position
	local now = os.clock()
	for model, rig in rigs do
		local body = model.PrimaryPart
		if body == nil then
			continue
		end
		local inWorld = model:IsDescendantOf(Workspace)
		-- En los paneles se quedan quietas, salvo que se pida (p. ej. al salir del huevo).
		if not inWorld and model:GetAttribute("Animate") ~= true then
			continue
		end
		local position = body.Position
		local speed = (position - rig.position).Magnitude / dt
		rig.position = position
		if inWorld and (position - eye).Magnitude > ANIMATE_DISTANCE then
			continue
		end
		rig.speed += (math.min(speed, 40) - rig.speed) * math.min(dt * 8, 1)
		local gait = CreatureMotion.gait(rig.speed)
		for _, joint in rig.joints do
			local pitch, yaw, roll = CreatureMotion.pose(joint.bone.Name, now + rig.phase, gait, joint.side)
			joint.bone.Transform = CFrame.fromAxisAngle(joint.up, yaw)
				* CFrame.fromAxisAngle(joint.right, pitch)
				* CFrame.fromAxisAngle(joint.back, roll)
		end
	end
end

-- La criatura de esa mascota, centrada en el origen y mirando a -Z. nil si no tiene o falta el modelo.
function Creatures.build(kindId: string): Model?
	local species = SPECIES[kindId]
	local model = if species then StoreAssets.creature(species.model) else nil
	local body = if model then model.PrimaryPart else nil
	if species == nil or model == nil or body == nil then
		return nil
	end
	model.Name = kindId
	-- ScaleTo es absoluto y los modelos ya vienen con su propia escala.
	model:ScaleTo(model:GetScale() * species.size / math.max(body.Size.X, body.Size.Y, body.Size.Z))
	model:PivotTo(CFrame.new())
	local kept = 0
	for _, d in model:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			kept += 1
			if kept > (if Effects.reduced then 1 else EMITTERS) then
				d:Destroy()
			else
				d.Rate *= PARTICLE_RATE
			end
		end
	end
	rigs[model] = makeRig(body)
	model.Destroying:Connect(function()
		rigs[model] = nil
	end)
	if not started then
		started = true
		RunService.PreRender:Connect(step)
	end
	return model
end

-- Descarga las criaturas en segundo plano al entrar: si no, la primera vez tardan unos segundos en verse.
function Creatures.preload()
	local assets = ReplicatedStorage:FindFirstChild("StoreAssets")
	local folder = if assets then assets:FindFirstChild("Creatures") else nil
	if folder then
		task.spawn(function()
			ContentProvider:PreloadAsync(folder:GetChildren())
		end)
	end
end

return Creatures
