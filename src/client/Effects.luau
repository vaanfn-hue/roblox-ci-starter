--!strict
-- Effects: efectos visuales del cliente. Solo decoran: no cambian nada del juego.
--   · Mundo: lava con costra animada, explosiones ambientales, cristales que giran, rocas flotantes.
--   · Ronda: aviso de peligro cuando la lava está cerca (viñeta roja y calor), meteoritos, ondas de
--     choque, viento, oleada de lava y la pantalla de "¡ELIMINADO!".
--   · Interfaz: destellos al comprar, confeti de victoria, flashes, temblor de cámara y textos grandes.
-- Todo efecto temporal se borra solo; los bucles por frame solo recorren lo que está a la vista.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local TowerMaps = require(ReplicatedStorage.Shared.TowerMaps)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local Effects = {}

-- Efectos reducidos (ajuste del jugador, o automático en móvil): sin temblores, destellos suaves y menos
-- confeti. Lo cambia SettingsUI.
Effects.reduced = false

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

local DANGER_DISTANCE = 14 -- studs de lava bajo los pies a partir de los que avisa
local AMBIENT_MIN, AMBIENT_MAX = 4, 8 -- segundos entre explosiones ambientales
local AMBIENT_RANGE = 380

local overlay: ScreenGui -- viñeta y flashes (toda la pantalla)
local pops: ScreenGui -- destellos y textos (mismas coordenadas que la interfaz)
local fxFolder: Folder
local shakeUntil, shakePower = 0, 0

-- ===== Utilidades =====

local function fxPart(props: { [string]: any }): Part
	local part = Theme.new("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.Neon,
	}) :: Part
	for key, value in props do
		(part :: any)[key] = value
	end
	part.Parent = fxFolder
	return part
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local defaults: { [string]: any } = {
		Texture = SPARK,
		Rate = 0,
		LightEmission = 1,
		Lifetime = NumberRange.new(0.5, 1),
		Speed = NumberRange.new(10, 30),
		SpreadAngle = Vector2.new(180, 180),
	}
	for key, value in props do
		defaults[key] = value
	end
	return Theme.new("ParticleEmitter", defaults, parent)
end

local function sequence(a: number, b: number): NumberSequence
	return NumberSequence.new(a, b)
end

local function colors(a: Color3, b: Color3): ColorSequence
	return ColorSequence.new(a, b)
end

-- Explosión en el mundo: chispas, humo, destello de luz y onda de choque.
function Effects.worldBurst(position: Vector3, color: Color3, size: number)
	local holder = fxPart({ Transparency = 1, Size = Vector3.one, Position = position })
	local sparks = emitter(holder, {
		Color = colors(color:Lerp(Color3.new(1, 1, 0.6), 0.5), color),
		Size = sequence(0.5 * size, 0),
		Speed = NumberRange.new(15 * size, 40 * size),
		Lifetime = NumberRange.new(0.4, 0.9),
		Drag = 4,
	})
	local smoke = emitter(holder, {
		Texture = SMOKE,
		LightEmission = 0,
		Color = colors(Color3.fromRGB(80, 60, 60), Color3.fromRGB(30, 25, 30)),
		Size = sequence(2 * size, 5 * size),
		Transparency = sequence(0.4, 1),
		Speed = NumberRange.new(3, 8),
		Lifetime = NumberRange.new(1, 1.8),
	})
	sparks:Emit(math.floor(30 * size))
	smoke:Emit(math.floor(8 * size))
	local light = Theme.new("PointLight", { Color = color, Range = 18 * size, Brightness = 6 }, holder)
	Theme.tween(light, 0.6, { Brightness = 0 })

	local ring = fxPart({
		Shape = Enum.PartType.Cylinder,
		Color = color,
		Transparency = 0.2,
		Size = Vector3.new(0.4, 2, 2),
		CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)),
	})
	Theme.tween(ring, 0.6, { Size = Vector3.new(0.4, 26 * size, 26 * size), Transparency = 1 })
	task.delay(2, function()
		holder:Destroy()
		ring:Destroy()
	end)
end

-- Temblor de cámara (se suma al movimiento normal de la cámara).
function Effects.shake(power: number, seconds: number)
	if Effects.reduced then
		return
	end
	shakePower = math.max(shakePower, power)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
end

-- Destello de toda la pantalla.
function Effects.flash(color: Color3, strength: number, seconds: number)
	if Effects.reduced then
		strength *= 0.35
	end
	local frame = Theme.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BackgroundTransparency = 1 - strength,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, overlay)
	Theme.tween(frame, seconds, { BackgroundTransparency = 1 })
	task.delay(seconds + 0.1, function()
		frame:Destroy()
	end)
end

-- Texto enorme en el centro (¡ELIMINADO!, ¡REBIRTH!…) que entra con rebote y se desvanece.
-- Solo hay uno a la vez: si llega otro, sustituye al anterior.
local bigHolder: Frame? = nil
local bigUntil = 0

-- Espera a que se vaya el texto grande (para no abrir un panel encima).
function Effects.waitBigText()
	while os.clock() < bigUntil do
		task.wait(0.05)
	end
end

function Effects.bigText(text: string, color: Color3, subtitle: string?)
	if bigHolder then
		bigHolder:Destroy()
	end
	bigUntil = os.clock() + 2
	local holder = Theme.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.fromOffset(700, 160),
		BackgroundTransparency = 1,
		ZIndex = 20,
	}, pops)
	bigHolder = holder :: Frame
	local title = Theme.title(holder, {
		Size = UDim2.fromScale(1, 0.65),
		Text = text,
		TextColor3 = color,
		ZIndex = 20,
	}, 96)
	Theme.gradient(title, Color3.new(1, 1, 1), color:Lerp(Color3.new(0, 0, 0), 0.1))
	if subtitle then
		Theme.title(holder, {
			Position = UDim2.fromScale(0, 0.66),
			Size = UDim2.fromScale(1, 0.3),
			Text = subtitle,
			ZIndex = 20,
		}, 36)
	end
	local scale = Theme.scaleOf(holder)
	scale.Scale = 0.3
	Theme.tween(scale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
	task.delay(1.6, function()
		Theme.tween(scale, 0.35, { Scale = 1.25 })
		for _, child in holder:GetDescendants() do
			if child:IsA("TextLabel") then
				Theme.tween(child, 0.35, { TextTransparency = 1 })
			elseif child:IsA("UIStroke") then
				Theme.tween(child, 0.35, { Transparency = 1 })
			end
		end
		task.wait(0.4)
		holder:Destroy()
	end)
end

-- Estrellitas que salen disparadas desde un punto de la interfaz (al comprar o recibir algo).
function Effects.burstUI(center: Vector2, color: Color3, count: number?)
	for i = 1, count or 10 do
		local angle = (i / (count or 10)) * math.pi * 2 + math.random() * 0.4
		local distance = 50 + math.random() * 50
		local star = Theme.label(pops, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(center.X, center.Y),
			Size = UDim2.fromOffset(22, 22),
			Text = if i % 2 == 0 then "✦" else "★",
			TextColor3 = color:Lerp(Color3.new(1, 1, 1), math.random() * 0.5),
			Rotation = math.random(0, 360),
			ZIndex = 15,
		}, 26)
		Theme.tween(star, 0.6, {
			Position = UDim2.fromOffset(center.X + math.cos(angle) * distance, center.Y + math.sin(angle) * distance),
			TextTransparency = 1,
			Rotation = star.Rotation + 180,
		})
		task.delay(0.7, function()
			star:Destroy()
		end)
	end
end

-- Texto pequeño que sube y se desvanece ("+1.2K").
function Effects.floatText(center: Vector2, text: string, color: Color3)
	local label = Theme.title(pops, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(center.X, center.Y),
		Size = UDim2.fromOffset(200, 30),
		Text = text,
		TextColor3 = color,
		ZIndex = 15,
	}, 26)
	Theme.tween(label, 1, { Position = UDim2.fromOffset(center.X, center.Y + 50), TextTransparency = 1 })
	-- El borde se va con el texto: si no, queda una mancha oscura.
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		Theme.tween(stroke, 1, { Transparency = 1 })
	end
	task.delay(1.1, function()
		label:Destroy()
	end)
end

-- Iconos que salen de un punto, se abren en abanico y vuelan hasta otro (monedas que entran en el marcador,
-- el trofeo al ganar). onArrive se llama cada vez que llega uno.
function Effects.flyIcons(image: string, from: Vector2, to: Vector2, count: number, onArrive: (() -> ())?)
	for i = 1, count do
		local angle = math.random() * math.pi * 2
		local spread = from + Vector2.new(math.cos(angle), math.sin(angle)) * (40 + math.random() * 80)
		local icon = Theme.icon(pops, image, 20, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(from.X, from.Y),
			Rotation = math.random(-35, 35),
			ZIndex = 16,
		})
		Theme.tween(
			icon,
			0.28,
			{ Position = UDim2.fromOffset(spread.X, spread.Y), Size = UDim2.fromOffset(46, 46) },
			Enum.EasingStyle.Back
		)
		task.delay(0.32 + i * 0.05, function()
			Theme.tween(icon, 0.42, {
				Position = UDim2.fromOffset(to.X, to.Y),
				Size = UDim2.fromOffset(26, 26),
				Rotation = 0,
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.delay(0.42, function()
				icon:Destroy()
				if onArrive then
					onArrive()
				end
			end)
		end)
	end
end

-- Centro de la pantalla en las mismas coordenadas que centerOf.
function Effects.screenCenter(): Vector2
	return pops.AbsoluteSize / 2
end

function Effects.centerOf(object: GuiObject): Vector2
	return object.AbsolutePosition + object.AbsoluteSize / 2
end

-- Confeti de victoria cayendo por toda la pantalla.
function Effects.confetti()
	local palette = {
		Theme.colors.yellow,
		Theme.colors.orange,
		Theme.colors.blue,
		Theme.colors.purple,
		Theme.colors.green,
		Theme.colors.red,
	}
	local width = pops.AbsoluteSize.X
	local height = pops.AbsoluteSize.Y
	for i = 1, if Effects.reduced then 18 else 60 do
		local piece = Theme.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(math.random() * width, -20 - math.random() * 200),
			Size = UDim2.fromOffset(math.random(8, 14), math.random(14, 22)),
			BackgroundColor3 = palette[(i % #palette) + 1],
			BorderSizePixel = 0,
			Rotation = math.random(0, 360),
			ZIndex = 18,
		}, pops)
		local seconds = 1.8 + math.random() * 1.4
		Theme.tween(piece, seconds, {
			Position = UDim2.fromOffset(piece.Position.X.Offset + math.random(-120, 120), height + 40),
			Rotation = piece.Rotation + math.random(-540, 540),
		}, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
		task.delay(seconds + 0.1, function()
			piece:Destroy()
		end)
	end
end

-- ===== Efectos de los eventos del Chaos Engine =====

local function arenaRandomPoint(): Vector3
	local half = TowerRound.ARENA_HALF_SIZE - 6
	return Vector3.new(
		TowerRound.ARENA_X + (math.random() * 2 - 1) * half,
		TowerRound.TOWER_TOP - 6 + math.random() * 14,
		TowerRound.ARENA_Z + (math.random() * 2 - 1) * half
	)
end

-- Meteorito: bola de fuego con estela que cae en diagonal y estalla al llegar.
local function meteor(target: Vector3, delay: number)
	task.delay(delay, function()
		local start = target + Vector3.new(math.random(-60, 60), 140, math.random(-60, 60))
		local rock = fxPart({
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 3.2,
			Color = Color3.fromRGB(255, 120, 30),
			CFrame = CFrame.lookAt(start, target),
		})
		local a0 = Theme.new("Attachment", { Position = Vector3.new(0, 1.2, 0) }, rock)
		local a1 = Theme.new("Attachment", { Position = Vector3.new(0, -1.2, 0) }, rock)
		Theme.new("Trail", {
			Attachment0 = a0,
			Attachment1 = a1,
			Lifetime = 0.45,
			LightEmission = 1,
			Color = colors(Color3.fromRGB(255, 230, 120), Color3.fromRGB(255, 60, 20)),
			Transparency = sequence(0.1, 1),
			WidthScale = sequence(1, 0),
		}, rock)
		emitter(rock, {
			Texture = FIRE,
			Rate = 60,
			Color = colors(Color3.fromRGB(255, 200, 80), Color3.fromRGB(255, 60, 20)),
			Size = sequence(2.5, 0),
			Speed = NumberRange.new(1, 3),
			Lifetime = NumberRange.new(0.3, 0.5),
		})
		local seconds = 1.1
		Theme.tween(
			rock,
			seconds,
			{ CFrame = CFrame.lookAt(target, target + (target - start)) },
			Enum.EasingStyle.Linear
		)
		task.delay(seconds, function()
			Effects.worldBurst(target, Color3.fromRGB(255, 120, 30), 0.8)
			Sfx.playAt("explosion", target, 260, 1 + math.random() * 0.2)
			rock:Destroy()
		end)
	end)
end

local function characterRoot(): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

-- Viento: rachas de partículas alrededor de la cámara mientras dura el vendaval.
-- Con `direction` (mapa Tormenta) soplan hacia ahí; sin ella, hacia +X.
local function windStreaks(seconds: number, direction: Vector3?)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local holder = fxPart({ Transparency = 1, Size = Vector3.new(60, 30, 60) })
	local streaks = emitter(holder, {
		Rate = 70,
		LightEmission = 0.3,
		Color = colors(Color3.fromRGB(220, 240, 255), Color3.fromRGB(150, 200, 255)),
		Size = sequence(0.15, 0.05),
		Transparency = sequence(0.3, 1),
		Lifetime = NumberRange.new(0.6, 1),
		Speed = NumberRange.new(60, 90),
		SpreadAngle = Vector2.new(4, 4),
		EmissionDirection = Enum.NormalId.Right,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
	})
	streaks.Shape = Enum.ParticleEmitterShape.Box
	local untilTime = os.clock() + seconds
	local connection
	connection = RunService.PreRender:Connect(function()
		if os.clock() > untilTime then
			connection:Disconnect()
			streaks.Enabled = false
			task.delay(1.2, function()
				holder:Destroy()
			end)
			return
		end
		local toward = direction or Vector3.xAxis
		local origin = camera.CFrame.Position - toward * 30
		-- La cara derecha (X+), por donde salen, mira hacia donde sopla.
		holder.CFrame = CFrame.fromMatrix(origin, toward, Vector3.yAxis)
	end)
	for i = 0, math.floor(seconds / 2) - 1 do
		task.delay(i * 2, function()
			Sfx.play("whoosh", 0.9, 0.8 + math.random() * 0.3)
			Effects.shake(0.25, 0.4)
		end)
	end
end

function Effects.wind(direction: Vector3, seconds: number)
	windStreaks(seconds, direction)
end

-- Niebla: solo en este cliente. Espesa la atmósfera del cielo y la devuelve como estaba al acabar.
local fogUntil = 0
local function fog(seconds: number)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere == nil then
		return
	end
	local alreadyFoggy = os.clock() < fogUntil
	fogUntil = math.max(fogUntil, os.clock() + seconds)
	if alreadyFoggy then
		return
	end
	local original = { Density = atmosphere.Density, Haze = atmosphere.Haze, Offset = atmosphere.Offset }
	local info = TweenInfo.new(1.5)
	TweenService:Create(atmosphere, info, { Density = 0.6, Haze = 2.4, Offset = 0.05 }):Play()
	task.spawn(function()
		while os.clock() < fogUntil do
			task.wait(0.25)
		end
		TweenService:Create(atmosphere, info, original):Play()
	end)
end

-- Terremoto: sacudidas de cámara con un retumbar cada segundo.
local function quake(seconds: number)
	for i = 0, math.max(math.floor(seconds) - 1, 0) do
		task.delay(i, function()
			Effects.shake(0.7, 0.9)
			Sfx.play("rumble", 0.7, 0.8 + math.random() * 0.3)
		end)
	end
end

local function onEventLaunched(event: ChaosEvents.Event)
	local id = event.id
	if id == "lluvia" then
		for i = 1, 14 do
			meteor(arenaRandomPoint(), (i - 1) * 0.18)
		end
	elseif id == "vendaval" then
		windStreaks(event.duration)
	elseif id == "fragiles" then
		Sfx.play("glass")
		Effects.shake(0.6, 0.6)
		local center = Vector3.new(TowerRound.ARENA_X, TowerRound.TOWER_TOP, TowerRound.ARENA_Z)
		for i = 0, 2 do
			task.delay(i * 0.15, function()
				Effects.worldBurst(center, Theme.rarity.epico.color, 2.6)
			end)
		end
	elseif id == "oleada" then
		Sfx.play("rumble")
		local tint = TowerMaps.get(ReplicatedStorage.TowerGame:GetAttribute("Map")).glow
		Effects.flash(Color3.fromRGB(tint[1], tint[2], tint[3]), 0.45, 0.8)
		Effects.shake(1, 1.5)
	elseif id == "niebla" then
		fog(event.duration)
	elseif id == "terremoto" then
		quake(event.duration)
	elseif id == "rayos" then
		Effects.flash(Color3.fromRGB(200, 225, 255), 0.4, 0.4)
		Sfx.play("rumble")
	elseif id == "cofre" then
		Effects.flash(Theme.colors.gold, 0.3, 0.5)
		Sfx.play("legendary", 0.8)
	elseif id == "ruleta" then
		Effects.flash(Theme.rarity.epico.color, 0.6, 0.6)
		Effects.shake(0.5, 0.4)
		Sfx.play("whoosh", 1, 0.7)
		local root = characterRoot()
		if root then
			Effects.worldBurst(root.Position, Theme.rarity.epico.color, 0.8)
		end
	elseif id == "supersalto" then
		Sfx.play("spring")
		local root = characterRoot()
		if root then
			Effects.worldBurst(root.Position - Vector3.new(0, 2.5, 0), Theme.colors.green, 0.6)
		end
	end
end

-- ===== Lava: costra que fluye y late con la lava del servidor =====
-- Dos capas que se repiten (assets/textures): venas de magma y manchas de brillo, desplazándose en
-- sentidos distintos. Van en un SurfaceGui sin luz de la escena, así el magma brilla aunque el cráter
-- esté oscuro.

local LAVA_VEINS = "rbxassetid://132250357911483"
local LAVA_GLOW = "rbxassetid://101795397017430"
local LAVA_CANVAS = 1024

type LavaFlow = { gui: SurfaceGui, veins: ImageLabel, glow: ImageLabel, tile: number, glowTile: number, speed: number }
local lavaFlows: { [SurfaceGui]: LavaFlow } = {}

-- Pone la lava que fluye en la cara de arriba de `part`. `studsPerTile`: tamaño de cada repetición.
local function flowingLava(part: BasePart, studsPerTile: number)
	local gui = Theme.new("SurfaceGui", {
		Name = "LavaFlow",
		Face = Enum.NormalId.Top,
		LightInfluence = 0,
		Brightness = 1.05,
		SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
		CanvasSize = Vector2.new(LAVA_CANVAS, LAVA_CANVAS),
		ClipsDescendants = true,
		Adornee = part,
	}, part)
	local studs = math.max(part.Size.X, part.Size.Z)
	local tile = math.max(16, math.floor(LAVA_CANVAS * studsPerTile / studs))
	local glowTile = math.floor(tile * 1.7)
	local function layer(image: string, size: number, transparency: number): ImageLabel
		return Theme.new("ImageLabel", {
			Size = UDim2.new(1, size, 1, size),
			BackgroundTransparency = 1,
			Image = image,
			ImageTransparency = transparency,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(size, size),
		}, gui) :: ImageLabel
	end
	local veins = layer(LAVA_VEINS, tile, 0)
	local glow = layer(LAVA_GLOW, glowTile, 0.1)
	-- Píxeles por segundo para que la costra avance ~1.2 studs/s.
	local speed = tile / studsPerTile * 1.2
	lavaFlows[gui] = { gui = gui, veins = veins, glow = glow, tile = tile, glowTile = glowTile, speed = speed }
	gui.Destroying:Connect(function()
		lavaFlows[gui] = nil
	end)
end

local function updateLavaFlows(t: number)
	for _, flow in lavaFlows do
		local x, y = (t * flow.speed) % flow.tile, (t * flow.speed * 0.45) % flow.tile
		flow.veins.Position = UDim2.fromOffset(-x, -y)
		local gx, gy = (t * flow.speed * 1.6) % flow.glowTile, (t * flow.speed * 0.8) % flow.glowTile
		flow.glow.Position = UDim2.fromOffset(gx - flow.glowTile, gy - flow.glowTile)
		flow.gui.Brightness = 1.05 + math.sin(t * 2.4) * 0.15
	end
end

local function dressLava(lava: BasePart)
	local crust = fxPart({
		Name = "LavaCrust",
		Transparency = 1,
		Size = Vector3.new(lava.Size.X, 0.4, lava.Size.Z),
	})
	flowingLava(crust, 48)
	local connection
	connection = RunService.PreRender:Connect(function()
		if lava.Parent == nil then
			connection:Disconnect()
			crust:Destroy()
			return
		end
		local t = os.clock()
		local top = lava.Position.Y + lava.Size.Y / 2
		crust.CFrame = CFrame.new(lava.Position.X, top + 0.15 + math.sin(t * 1.3) * 0.12, lava.Position.Z)
	end)
end

-- La lava fija del mapa (lago del cráter de la arena y mar de lava bajo la isla) también fluye.
local function dressMapLava()
	local decor = Workspace:WaitForChild("Decor", 30)
	if decor == nil then
		return
	end
	local arenaDecor = decor:WaitForChild("Arena", 10)
	local lake = if arenaDecor then arenaDecor:FindFirstChild("CraterCrust") :: BasePart? else nil
	if lake then
		-- Es un cilindro: encima va un cuadrado (las esquinas quedan dentro de las paredes del cráter).
		lake.Transparency = 1
		local square = fxPart({
			Name = "CraterFlow",
			Transparency = 1,
			Size = Vector3.new(lake.Size.Y, 0.4, lake.Size.Z),
			CFrame = CFrame.new(lake.Position + Vector3.new(0, 0.6, 0)),
		})
		flowingLava(square, 48)
	end
	local sea = decor:FindFirstChild("LavaSea")
	if sea then
		for _, crust in sea:GetChildren() do
			if crust:IsA("BasePart") and crust.Name == "LavaCrust" then
				crust.Transparency = 1
				flowingLava(crust, 160)
			end
		end
	end
end

-- ===== Peligro: viñeta roja y calor cuando la lava está cerca de tus pies =====

local function makeVignette(): { Frame }
	local edges = {}
	local specs = {
		{ UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.3), 90 },
		{ UDim2.fromScale(0, 0.7), UDim2.fromScale(1, 0.3), -90 },
		{ UDim2.fromScale(0, 0), UDim2.fromScale(0.25, 1), 0 },
		{ UDim2.fromScale(0.75, 0), UDim2.fromScale(0.25, 1), 180 },
	}
	for _, spec in specs do
		local frame = Theme.new("Frame", {
			Position = spec[1],
			Size = spec[2],
			BackgroundColor3 = Color3.fromRGB(255, 40, 20),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, overlay)
		Theme.new("UIGradient", {
			Rotation = spec[3],
			Transparency = NumberSequence.new(0, 1),
		}, frame)
		table.insert(edges, frame)
	end
	return edges
end

-- ===== Mundo: giros, flotación y explosiones ambientales (lo marca el servidor con etiquetas) =====

type Spinner = { part: BasePart, base: CFrame, speed: number }
type Bobber = { model: PVInstance, base: CFrame, phase: number }

local spinners: { [Instance]: Spinner } = {}
local bobbers: { [Instance]: Bobber } = {}

local function watchTag(tag: string, add: (Instance) -> (), remove: (Instance) -> ())
	CollectionService:GetInstanceAddedSignal(tag):Connect(add)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(remove)
	for _, instance in CollectionService:GetTagged(tag) do
		add(instance)
	end
end

local function ambientExplosion()
	local camera = Workspace.CurrentCamera
	local candidates = CollectionService:GetTagged("ChaosAmbientFx")
	if camera == nil or #candidates == 0 then
		return
	end
	local origin = camera.CFrame.Position
	local near = {}
	for _, instance in candidates do
		if instance:IsA("BasePart") and (instance.Position - origin).Magnitude < AMBIENT_RANGE then
			table.insert(near, instance)
		end
	end
	if #near == 0 then
		return
	end
	local part = near[math.random(1, #near)] :: BasePart
	local position = part.Position + Vector3.new(0, part.Size.Y / 2 + 1, 0)
	Effects.worldBurst(position, Color3.fromRGB(255, 110 + math.random(0, 60), 30), 0.5 + math.random() * 0.4)
	Sfx.playAt("explosion", position, AMBIENT_RANGE * 0.8, 1.1 + math.random() * 0.3)
end

-- ===== Arranque =====

function Effects.start()
	local playerGui = player:WaitForChild("PlayerGui")
	overlay = Theme.new("ScreenGui", {
		Name = "ChaosOverlay",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 5,
	}, playerGui)
	pops = Theme.new("ScreenGui", { Name = "ChaosPops", ResetOnSpawn = false, DisplayOrder = 20 }, playerGui)
	fxFolder = Theme.new("Folder", { Name = "LocalEffects" }, Workspace)

	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local camera = Workspace.CurrentCamera

	-- Calor (solo para este jugador: los efectos en la cámara son locales).
	local heat = Theme.new("ColorCorrectionEffect", { Name = "LavaHeat", Enabled = true }, camera)
	local blur = Theme.new("BlurEffect", { Name = "LavaBlur", Size = 0 }, camera)
	local vignette = makeVignette()

	-- Lava: se viste cada vez que el servidor crea la arena.
	local function watchArena(arena: Instance)
		if arena.Name ~= "TowerArena" then
			return
		end
		-- Explosiones (bomba y rayos): el servidor deja una marca "BlastMark" y aquí se ve y se oye.
		arena.DescendantAdded:Connect(function(child)
			if child.Name ~= "BlastMark" or not child:IsA("BasePart") then
				return
			end
			local radius = child:GetAttribute("Radius")
			local color = child:GetAttribute("Color")
			local size = if type(radius) == "number" then radius / 4 else 1.5
			local tint = if typeof(color) == "Color3" then color else Theme.colors.orange
			Effects.worldBurst(child.Position, tint, size)
			Sfx.playAt("explosion", child.Position, 260, 0.9 + math.random() * 0.2)
			local root = characterRoot()
			if root and (root.Position - child.Position).Magnitude < 30 then
				Effects.shake(0.5, 0.4)
			end
		end)
		local lava = arena:WaitForChild("Lava", 10)
		if lava and lava:IsA("BasePart") and TowerMaps.get(state:GetAttribute("Map")).id == "volcan" then
			dressLava(lava)
		end
	end
	Workspace.ChildAdded:Connect(watchArena)
	local current = Workspace:FindFirstChild("TowerArena")
	if current then
		task.spawn(watchArena, current)
	end

	-- Eventos: el aviso (ChaosWarning) se borra cuando el evento se lanza.
	local lastWarning = ""
	state:GetAttributeChangedSignal("ChaosWarning"):Connect(function()
		local warning = state:GetAttribute("ChaosWarning")
		local text = if type(warning) == "string" then warning else ""
		if text == "" and lastWarning ~= "" and state:GetAttribute("Phase") == "ronda" then
			local event = ChaosEvents.byName(lastWarning)
			if event and player:GetAttribute("InTowerRound") == true then
				onEventLaunched(event)
			end
		end
		lastWarning = text
	end)

	-- Al llegar a la torre: "3, 2, 1" con el personaje quieto (lo sujeta el servidor) y "¡SOBREVIVE!".
	local lastStart = 0
	local function showStart()
		local value = state:GetAttribute("StartIn")
		local left = if type(value) == "number" and player:GetAttribute("InTowerRound") == true then value else 0
		if left == lastStart then
			return
		end
		lastStart = left
		if left > 0 then
			Effects.bigText(tostring(left), Theme.colors.yellow, "¡Prepárate! El último en pie gana")
			Sfx.play("warning")
		elseif player:GetAttribute("InTowerRound") == true then
			local map = TowerMaps.get(state:GetAttribute("Map"))
			Effects.bigText("¡SOBREVIVE!", Theme.colors.yellow, `{map.icon} {map.name} · {map.description}`)
			Sfx.play("legendary")
		end
	end

	-- Eliminado: estabas en la ronda y sales mientras sigue en marcha.
	local wasInRound = player:GetAttribute("InTowerRound") == true
	player:GetAttributeChangedSignal("InTowerRound"):Connect(function()
		local inRound = player:GetAttribute("InTowerRound") == true
		if wasInRound and not inRound and state:GetAttribute("Phase") == "ronda" then
			Effects.flash(Color3.fromRGB(255, 30, 30), 0.5, 0.9)
			Effects.bigText("¡ELIMINADO!", Theme.colors.red, "Te ha atrapado el caos")
			Sfx.play("defeat")
		elseif inRound and not wasInRound then
			Effects.flash(Theme.colors.orange, 0.35, 0.6)
			Sfx.play("whoosh")
		end
		wasInRound = inRound
		showStart()
	end)
	state:GetAttributeChangedSignal("StartIn"):Connect(showStart)

	-- Aviso en la plaza justo antes de ir a la torre (una vez por cuenta atrás).
	state:GetAttributeChangedSignal("Countdown"):Connect(function()
		local left = state:GetAttribute("Countdown")
		if left == 3 and player:GetAttribute("TowerQueued") == true then
			local map = TowerMaps.get(state:GetAttribute("Map"))
			Effects.bigText("¡A LA TORRE!", Theme.colors.orange, `Mapa: {map.icon} {map.name}`)
			Sfx.play("warning")
		end
	end)

	-- Etiquetas que pone el servidor en la decoración.
	watchTag("ChaosSpin", function(instance)
		if instance:IsA("BasePart") then
			local speed = instance:GetAttribute("SpinSpeed")
			spinners[instance] = {
				part = instance,
				base = instance.CFrame,
				speed = if type(speed) == "number" then speed else 30,
			}
		end
	end, function(instance)
		spinners[instance] = nil
	end)
	watchTag("ChaosBob", function(instance)
		if instance:IsA("PVInstance") then
			bobbers[instance] = { model = instance, base = instance:GetPivot(), phase = math.random() * math.pi * 2 }
		end
	end, function(instance)
		bobbers[instance] = nil
	end)

	task.spawn(dressMapLava)

	-- Bucle por frame: giros, flotación, peligro y temblor.
	local dangerLevel = 0
	RunService.PreRender:Connect(function(dt)
		local t = os.clock()
		local cameraPosition = camera.CFrame.Position
		updateLavaFlows(t)
		for _, spinner in spinners do
			if (spinner.part.Position - cameraPosition).Magnitude < 600 then
				spinner.part.CFrame = spinner.base
					* CFrame.new(0, math.sin(t * 1.5) * 1.5, 0)
					* CFrame.Angles(0, math.rad(t * spinner.speed), 0)
			end
		end
		for _, bobber in bobbers do
			if (bobber.base.Position - cameraPosition).Magnitude < 700 then
				bobber.model:PivotTo(bobber.base * CFrame.new(0, math.sin(t * 0.6 + bobber.phase) * 2.5, 0))
			end
		end

		-- Peligro de lava.
		local target = 0
		local arena = Workspace:FindFirstChild("TowerArena")
		local lava = arena and arena:FindFirstChild("Lava") :: BasePart?
		local root = characterRoot()
		if lava and root and player:GetAttribute("InTowerRound") == true then
			local gap = root.Position.Y - 3 - (lava.Position.Y + lava.Size.Y / 2)
			target = math.clamp(1 - gap / DANGER_DISTANCE, 0, 1)
		end
		dangerLevel += (target - dangerLevel) * math.min(1, dt * 4)
		local pulse = 0.75 + math.sin(t * (4 + dangerLevel * 6)) * 0.25
		for _, edge in vignette do
			edge.BackgroundTransparency = 1 - dangerLevel * 0.6 * pulse
		end
		heat.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(255, 190, 150), dangerLevel)
		heat.Saturation = dangerLevel * 0.2
		blur.Size = dangerLevel * 4

		-- Temblor.
		if t < shakeUntil then
			local power = shakePower * (shakeUntil - t)
			camera.CFrame *= CFrame.Angles(
				math.rad((math.random() - 0.5) * power * 2),
				math.rad((math.random() - 0.5) * power * 2),
				0
			)
		else
			shakePower = 0
		end
	end)

	-- Explosiones ambientales de vez en cuando.
	task.spawn(function()
		while true do
			task.wait(AMBIENT_MIN + math.random() * (AMBIENT_MAX - AMBIENT_MIN))
			ambientExplosion()
		end
	end)
end

return Effects
