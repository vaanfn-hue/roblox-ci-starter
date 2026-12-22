--!strict
-- LobbyLife: criaturas que dan vida a la lobby. Unas pasean solas por los caminos (salen de la plaza, llegan
-- hasta un sitio, se paran un momento y vuelven) y otras vuelan en círculo por encima.
-- Son decorado de cada cliente: no gastan red, no chocan y no se pueden tocar. Se quedan quietas cuando la
-- cámara está lejos (por ejemplo, durante una ronda).

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local PetModels = require(script.Parent.PetModels)

local LobbyLife = {}

local WALKERS = { "salamandra", "golem", "zorro", "rana", "lobo", "pinguino", "ciervo", "gato", "ent" }
local FLYERS = { "fenix", "dragon", "aguila" }
-- Hasta dónde se camina por cada uno de los ocho caminos (cada 45°, empezando por el este).
local REACH = { 78, 86, 76, 90, 78, 80, 76, 88 }
local RING = 14 -- radio al que rodean el spawn
local FLOOR = 0.75 -- altura del suelo de la plaza y los caminos
local LANE = 3.6 -- van por un lado del camino, no por el centro
local ACTIVE_DISTANCE = 320

type Walker = {
	model: Model,
	lift: number, -- del pivote a los pies
	road: number,
	goals: { Vector3 },
	position: Vector3,
	facing: Vector3,
	speed: number,
	restUntil: number,
	phase: number,
}
type Flyer = { model: Model, radius: number, height: number, speed: number, phase: number }

local random = Random.new()

local function direction(road: number): Vector3
	local angle = math.rad((road - 1) * 45)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

-- Siguiente paseo: ida y vuelta por un camino vecino.
local function plan(walker: Walker)
	walker.road = (walker.road - 1 + random:NextInteger(-2, 2)) % 8 + 1
	local out = direction(walker.road)
	local side = Vector3.new(-out.Z, 0, out.X) * LANE
	walker.goals = {
		out * RING + side,
		out * REACH[walker.road] + side,
		out * REACH[walker.road] - side,
		out * RING - side,
	}
end

local function makeModel(kind: string, scale: number, parent: Instance): Model?
	local model = PetModels.pet(kind)
	if model == nil then
		return nil
	end
	model:ScaleTo(model:GetScale() * scale)
	model.Parent = parent
	return model
end

local function stepWalker(walker: Walker, dt: number, now: number)
	local moving = now >= walker.restUntil
	if moving then
		if #walker.goals == 0 then
			plan(walker)
		end
		local offset = walker.goals[1] - walker.position
		local distance = offset.Magnitude
		local step = walker.speed * dt
		if distance <= step then
			walker.position = walker.goals[1]
			table.remove(walker.goals, 1)
			-- Al llegar al sitio se queda mirando un rato.
			if #walker.goals == 2 then
				walker.restUntil = now + random:NextNumber(2, 6)
			end
		else
			walker.position += offset.Unit * step
			local blended = walker.facing:Lerp(offset.Unit, math.min(dt * 5, 1))
			walker.facing = if blended.Magnitude > 0.01 then blended.Unit else offset.Unit
		end
	end
	-- Saltitos al andar; respiración suave en reposo.
	local bounce = if moving
		then math.abs(math.sin(now * 7 + walker.phase)) * 0.55
		else math.sin(now * 2 + walker.phase) * 0.06 + 0.06
	local at = walker.position + Vector3.new(0, FLOOR + walker.lift + bounce, 0)
	walker.model:PivotTo(CFrame.lookAt(at, at + walker.facing))
end

function LobbyLife.start()
	local folder = Instance.new("Folder")
	folder.Name = "LobbyLife"
	folder.Parent = Workspace

	local walkers: { Walker } = {}
	for i, kind in WALKERS do
		local model = makeModel(kind, 1.5 + (i % 3) * 0.35, folder)
		if model then
			local box, size = model:GetBoundingBox()
			local road = (i - 1) % 8 + 1
			local walker: Walker = {
				model = model,
				lift = model:GetPivot().Y - (box.Y - size.Y / 2),
				road = road,
				goals = {},
				position = direction(road) * random:NextNumber(40, 60),
				facing = direction(road),
				speed = random:NextNumber(4.5, 7.5),
				restUntil = 0,
				phase = i * 1.3,
			}
			table.insert(walkers, walker)
		end
	end
	local flyers: { Flyer } = {}
	for i, kind in FLYERS do
		local model = makeModel(kind, 3.2, folder)
		if model then
			table.insert(flyers, {
				model = model,
				radius = 55 + i * 22,
				height = 34 + i * 7,
				speed = (0.16 - i * 0.02) * (if i % 2 == 0 then -1 else 1),
				phase = i * 2.1,
			})
		end
	end

	local flying = 0
	local elapsed = 0
	RunService.PreRender:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		if camera == nil or camera.CFrame.Position.Magnitude > ACTIVE_DISTANCE then
			return
		end
		-- Con los efectos reducidos (móvil) se mueven a la mitad de fotogramas.
		elapsed += dt
		if Effects.reduced and elapsed < 1 / 30 then
			return
		end
		local step = math.min(elapsed, 0.1)
		elapsed = 0
		local now = os.clock()
		for _, walker in walkers do
			stepWalker(walker, step, now)
		end
		flying += step
		for _, flyer in flyers do
			local angle = flying * flyer.speed + flyer.phase
			local ahead = angle + 0.05 * math.sign(flyer.speed)
			local y = flyer.height + math.sin(flying * 0.5 + flyer.phase) * 5
			local at = Vector3.new(math.cos(angle) * flyer.radius, y, math.sin(angle) * flyer.radius)
			local look = Vector3.new(math.cos(ahead) * flyer.radius, y, math.sin(ahead) * flyer.radius)
			flyer.model:PivotTo(CFrame.lookAt(at, look) * CFrame.Angles(0, 0, math.rad(18) * -math.sign(flyer.speed)))
		end
	end)
end

return LobbyLife
