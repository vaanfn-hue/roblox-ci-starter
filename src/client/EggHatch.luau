--!strict
-- EggHatch: la animación de abrir un huevo, a pantalla completa y en 3D (ViewportFrame).
--   1. El huevo aparece y flota.  2. Tiembla tres veces, cada vez más fuerte, y se agrieta.
--   3. Estalla en trozos con un destello del color de la rareza.  4. Sale la mascota girando, con
--   rayos de luz detrás, su nombre, su rareza y su bonus. Las legendarias y míticas tienen más
--   destello, temblor de cámara y confeti. Se cierra sola o tocando la pantalla.
-- Solo es visual: la mascota ya la ha decidido y guardado el servidor antes de empezar.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Effects = require(script.Parent.Effects)
local Format = require(ReplicatedStorage.Shared.Format)
local PetModels = require(script.Parent.PetModels)
local Pets = require(ReplicatedStorage.Shared.Pets)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local EggHatch = {}

local EGG_HEIGHT = 3.2
local RAY_COUNT = 14
local PET_SIZE = 3.6 -- tamaño de la mascota en la presentación (studs, lado más largo)

local playing = false

function EggHatch.isPlaying(): boolean
	return playing
end

-- Rayos de luz que giran detrás de la mascota.
local function sunburst(parent: Instance, color: Color3, rainbow: boolean): Frame
	local holder = Theme.new("Frame", {
		Name = "Rays",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(760, 760),
		BackgroundTransparency = 1,
		ZIndex = 2,
	}, parent)
	for i = 1, RAY_COUNT do
		local ray = Theme.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(0, 46, 1, 0),
			Rotation = i * 180 / RAY_COUNT,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			ZIndex = 2,
		}, holder)
		local gradient = Theme.new("UIGradient", {
			Rotation = 90,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.35, 0.55),
				NumberSequenceKeypoint.new(0.5, 1),
				NumberSequenceKeypoint.new(0.65, 0.55),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, ray) :: UIGradient
		if rainbow then
			local hue = (i / RAY_COUNT) % 1
			gradient.Color = ColorSequence.new(Color3.fromHSV(hue, 0.7, 1), Color3.fromHSV((hue + 0.3) % 1, 0.7, 1))
		else
			gradient.Color = ColorSequence.new(color)
		end
	end
	return holder
end

function EggHatch.play(eggId: string, kind: Pets.Kind, onDone: (() -> ())?)
	if playing then
		return
	end
	playing = true
	local player = Players.LocalPlayer
	local tier = Pets.rarityTier(kind)
	local special = tier >= 5
	local mythic = tier >= 6
	local color = Theme.petRarity[kind.rarity] or Theme.colors.blue
	local eggGlow = PetModels.eggGlow(eggId)

	local gui = Theme.new("ScreenGui", {
		Name = "EggHatch",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 40,
	}, player:WaitForChild("PlayerGui")) :: ScreenGui
	Theme.autoScale(gui)

	local backdrop = Theme.new("TextButton", {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(8, 4, 16),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 1,
	}, gui) :: TextButton
	Theme.tween(backdrop, 0.3, { BackgroundTransparency = 0.12 })

	local rays = sunburst(backdrop, eggGlow, false)
	for _, ray in rays:GetChildren() do
		if ray:IsA("Frame") then
			ray.BackgroundTransparency = 0.6
		end
	end

	local viewport = Theme.new("ViewportFrame", {
		Name = "Stage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(440, 440),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(150, 140, 170),
		LightColor = Color3.fromRGB(255, 245, 230),
		LightDirection = Vector3.new(-0.4, -1, -0.6),
		ZIndex = 3,
	}, backdrop) :: ViewportFrame
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 1.2, 9), Vector3.new(0, 0.1, 0))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local scale = Theme.scaleOf(viewport)
	scale.Scale = 0.2
	Theme.tween(scale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)

	local egg = PetModels.egg(eggId, EGG_HEIGHT)
	egg.Parent = viewport
	local cracks: { BasePart } = {}
	for _, child in egg:GetChildren() do
		if child:IsA("BasePart") and child.Name == "Crack" then
			table.insert(cracks, child)
		end
	end

	-- Bucle de animación: el huevo flota y se bambolea; luego la mascota gira.
	local wobble = 0 -- amplitud del temblor en grados
	local pet: Model? = nil
	local petScale = 0
	local petFit = 1 -- escala para que cualquier mascota quepa igual en el encuadre
	local started = os.clock()
	local spin = 0
	local connection = RunService.PreRender:Connect(function(dt)
		local t = os.clock() - started
		rays.Rotation += dt * (if pet then 30 else 12)
		if egg.Parent then
			local tilt = math.sin(t * 38) * wobble
			egg:PivotTo(CFrame.new(0, math.sin(t * 2) * 0.12, 0) * CFrame.Angles(0, t * 0.6, math.rad(tilt)))
		end
		if pet then
			spin += dt * 1.4
			petScale = math.min(1, petScale + dt * 3)
			local eased = 1 - (1 - petScale) ^ 3
			pet:ScaleTo(math.max(0.05, eased * petFit))
			pet:PivotTo(CFrame.new(0, 0.1 + math.sin(t * 2.4) * 0.1, 0) * CFrame.Angles(0, math.pi + spin, 0))
		end
	end)

	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		Theme.tween(backdrop, 0.25, { BackgroundTransparency = 1 })
		Theme.tween(scale, 0.25, { Scale = 0.6 })
		task.delay(0.26, function()
			connection:Disconnect()
			gui:Destroy()
			playing = false
			if onDone then
				onDone()
			end
		end)
	end

	task.spawn(function()
		Sfx.play("whoosh")
		task.wait(0.55)
		-- Tres golpes: cada uno tiembla más y abre más grietas.
		for hit = 1, 3 do
			wobble = 6 + hit * 6
			Sfx.play("hatch", 0.6 + hit * 0.15, 0.9 + hit * 0.15)
			for _, crack in cracks do
				if (crack:GetAttribute("Order") or 1) <= hit then
					crack.Transparency = 0
				end
			end
			Theme.tween(rays, 0.15, { Size = UDim2.fromOffset(760 + hit * 60, 760 + hit * 60) })
			task.wait(0.38)
			wobble = 0
			task.wait(if hit == 3 then 0.35 else 0.22)
		end

		-- ¡Estalla!
		Sfx.play("glass")
		pcall(Effects.flash, if special then color else Color3.new(1, 1, 1), if special then 0.9 else 0.7, 0.45)
		local shards: { { part: BasePart, velocity: Vector3, spin: Vector3 } } = {}
		for _, child in egg:GetChildren() do
			if child:IsA("BasePart") then
				local direction = (child.Position + Vector3.new(0, 0.3, 0)).Unit
				table.insert(shards, {
					part = child,
					velocity = direction * (6 + math.random() * 5) + Vector3.new(0, 3, 0),
					spin = Vector3.new(math.random() * 8, math.random() * 8, math.random() * 8),
				})
			end
		end
		local shardModel = Instance.new("Model")
		for _, shard in shards do
			local piece = shard.part:Clone()
			piece.Parent = shardModel
			shard.part = piece
		end
		egg:Destroy()
		shardModel.Parent = viewport
		task.spawn(function()
			local t = 0
			while t < 0.6 do
				local dt = task.wait()
				t += dt
				for _, shard in shards do
					shard.velocity += Vector3.new(0, -20 * dt, 0)
					local p = shard.part
					p.CFrame = (p.CFrame + shard.velocity * dt)
						* CFrame.Angles(shard.spin.X * dt, shard.spin.Y * dt, shard.spin.Z * dt)
					p.Transparency = math.min(1, t / 0.6)
				end
			end
			shardModel:Destroy()
		end)

		-- La mascota.
		local model = PetModels.pet(kind.id)
		if model then
			local extents = model:GetExtentsSize()
			petFit = model:GetScale() * PET_SIZE / math.max(extents.X, extents.Y, extents.Z)
			model:SetAttribute("Animate", true)
			model.Parent = viewport
			pet = model
		end
		for _, ray in rays:GetChildren() do
			ray:Destroy()
		end
		rays:Destroy()
		rays = sunburst(backdrop, color, mythic)
		Sfx.play(if special then "legendary" else "pickup")
		if special then
			-- Efectos extra: si alguno falla, la presentación sigue igual.
			pcall(Effects.shake, if mythic then 1.2 else 0.7, 0.6)
			pcall(Effects.confetti)
		end

		local banner = Theme.label(backdrop, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.17),
			Size = UDim2.fromOffset(520, 34),
			TextColor3 = Theme.colors.yellow,
			Text = if mythic
				then "✨ ¡MASCOTA MÍTICA! ✨"
				elseif special then "✨ ¡LEGENDARIA! ✨"
				else "¡NUEVA MASCOTA!",
			ZIndex = 5,
		}, 30)
		local name = Theme.title(backdrop, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.68),
			Size = UDim2.fromOffset(620, 64),
			Text = string.upper(kind.name),
			ZIndex = 5,
		}, 58)
		Theme.gradient(name, Color3.new(1, 1, 1), color)
		local pill = Theme.label(backdrop, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0.77),
			Size = UDim2.fromOffset(300, 34),
			BackgroundTransparency = 0.1,
			BackgroundColor3 = color:Lerp(Theme.colors.dark, 0.35),
			Text = `{kind.rarity} · +{Format.decimal(kind.bonus * 100, 0)}% ingresos`,
			ZIndex = 5,
		}, 22)
		Theme.corner(pill, 17)
		Theme.stroke(pill, color, 2, 0)
		local hint = Theme.label(backdrop, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -24),
			Size = UDim2.fromOffset(400, 22),
			TextColor3 = Color3.fromRGB(200, 190, 220),
			Text = "Toca para continuar",
			ZIndex = 5,
		}, 18)
		for _, label in { banner, name, pill } do
			Theme.pop(label, 0.25)
		end
		hint.TextTransparency = 1
		Theme.tween(hint, 0.4, { TextTransparency = 0.2 })

		backdrop.Activated:Connect(close)
		task.delay(if special then 6 else 4, close)
	end)
end

return EggHatch
