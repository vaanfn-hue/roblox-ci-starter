--!strict
-- TowerAim: apuntar y usar los objetos de Torres del Caos.
--   · Clic derecho (L2 en mando, botón 🎯 en móvil): la cámara se acerca, sale la mira en el centro y tu
--     personaje mira hacia donde apuntas. Todo va a donde está la mira.
--   · Sin apuntar: Bomba, Arpón, Gancho… van hacia el cursor, y los Bloques salen delante de tus pies.
--   · Mantener pulsado con Bloques construye sin parar. El bloque aparece al instante en tu pantalla y el
--     servidor lo confirma después: así no se nota la espera.
-- Aquí solo se decide a qué punto apuntas; el servidor (TowerItems.use) lo valida y decide el resultado.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerAim = {}

local player = Players.LocalPlayer

local BASE_FOV = 70
local AIM_FOV = 48
local AIM_OFFSET = Vector3.new(1.8, 0.4, 0) -- la cámara, por encima del hombro
local ZOOM_SPEED = 14
local BLOCK_INTERVAL = 0.1 -- segundos entre bloques al mantener pulsado
local PREDICTION_SECONDS = 0.7 -- si el servidor no confirma un bloque en este tiempo, desaparece
local MAX_RAY = 250
local LANDABLE = { Tower = true, Block = true, Island = true, Slab = true }

export type State = {
	itemId: string,
	point: Vector3, -- lo que se manda al servidor
	cells: { TowerRound.Cell }, -- dónde quedarían los bloques
	free: { boolean }, -- cuáles de esas celdas están libres
	target: Model?, -- rival al que darías
	landing: Vector3?, -- dónde aterrizas con el Gancho
	throw: TowerRound.Launch?, -- vuelo de la Bomba
	from: Vector3?,
}

type Prediction = { part: Part, expires: number }

local current: State? = nil
local aiming = false
local tapped: Vector2? = nil -- punto que se acaba de tocar en la pantalla táctil
local predictions: { [string]: Prediction } = {}

function TowerAim.current(): State?
	return current
end

function TowerAim.isAiming(): boolean
	return aiming
end

-- Ha llegado un bloque del servidor: true si es uno que ya se estaba viendo aquí.
function TowerAim.confirm(position: Vector3): boolean
	local key = TowerRound.cellKey(position.X, position.Y, position.Z)
	local prediction = predictions[key]
	if prediction == nil then
		return false
	end
	predictions[key] = nil
	prediction.part:Destroy()
	return true
end

local function pointOf(v: Vector3): TowerRound.Point
	return { x = v.X, y = v.Y, z = v.Z }
end

local function vectorOf(p: TowerRound.Point): Vector3
	return Vector3.new(p.x, p.y, p.z)
end

-- Rivales en pie (jugadores y bots): su personaje y su posición.
local function rivals(arena: Instance): { { model: Model, position: Vector3 } }
	local list = {}
	local function add(model: Instance?)
		local root = if model then model:FindFirstChild("HumanoidRootPart") else nil
		if model and model:IsA("Model") and root and root:IsA("BasePart") then
			table.insert(list, { model = model, position = root.Position })
		end
	end
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("InTowerRound") == true then
			add(other.Character)
		end
	end
	for _, child in arena:GetChildren() do
		if string.sub(child.Name, 1, 4) == "Bot_" then
			add(child)
		end
	end
	return list
end

local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Include

local function isFree(cell: TowerRound.Cell, arena: Instance): boolean
	if not TowerRound.canBuild(cell.x, cell.y, cell.z) then
		return false
	end
	if predictions[TowerRound.cellKey(cell.x, cell.y, cell.z)] then
		return false
	end
	overlap.FilterDescendantsInstances = { arena }
	local size = Vector3.one * (TowerRound.CELL - 0.4)
	return #Workspace:GetPartBoundsInBox(CFrame.new(cell.x, cell.y, cell.z), size, overlap) == 0
end

-- Piezas donde se puede aterrizar con el Gancho: se repasan cada poco, no en cada fotograma.
local landable: { Vector3 } = {}
local landableAt = 0
local function landingSpots(arena: Instance): { Vector3 }
	local now = os.clock()
	if now - landableAt > 0.3 then
		landableAt = now
		table.clear(landable)
		for _, item in arena:GetDescendants() do
			if item:IsA("BasePart") and LANDABLE[item.Name] and item.CanCollide then
				table.insert(landable, item.Position + Vector3.new(0, item.Size.Y / 2, 0))
			end
		end
	end
	return landable
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

-- Rayo de la mira: por el cursor en PC sin apuntar; por el centro si apuntas o juegas con mando o en móvil.
-- En móvil, si tocas un punto de la pantalla, va a donde has tocado (tapped).
-- Empieza a la altura del personaje para no chocar con lo que hay entre él y la cámara.
local function aimRay(camera: Camera, root: BasePart): Ray
	local spot = camera.ViewportSize / 2
	if tapped then
		spot = tapped
	elseif not aiming and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
		spot = UserInputService:GetMouseLocation()
	end
	local ray = camera:ViewportPointToRay(spot.X, spot.Y)
	local skip = math.max((root.Position - ray.Origin):Dot(ray.Direction), 0)
	return Ray.new(ray.Origin + ray.Direction * skip, ray.Direction)
end

-- Celda a la que apuntas: pegada a la cara del bloque que tocas o, si apuntas al aire, a la altura de tus pies.
local function aimedCell(ray: Ray, hit: RaycastResult?, root: BasePart, feet: number): TowerRound.Cell
	local reach = TowerRound.BUILD_REACH
	if hit and hit.Instance:IsA("BasePart") and LANDABLE[hit.Instance.Name] then
		local p = hit.Position + hit.Normal * (TowerRound.CELL / 2)
		if (p - root.Position).Magnitude <= reach then
			return TowerRound.snapCell(p.X, p.Y, p.Z)
		end
	end
	local y = TowerRound.blockY(feet)
	local flat = ray.Direction * Vector3.new(1, 0, 1)
	local distance = reach - 4
	if ray.Direction.Y < -0.02 then
		local point = ray.Origin + ray.Direction * ((y - ray.Origin.Y) / ray.Direction.Y)
		local offset = (point - root.Position) * Vector3.new(1, 0, 1)
		if offset.Magnitude <= distance then
			return { x = TowerRound.snap(point.X), y = y, z = TowerRound.snap(point.Z) }
		end
		flat = offset
	end
	local spot = root.Position + (if flat.Magnitude > 0.01 then flat.Unit else Vector3.xAxis) * distance
	return { x = TowerRound.snap(spot.X), y = y, z = TowerRound.snap(spot.Z) }
end

local function resolve(itemId: string, root: BasePart, humanoid: Humanoid, arena: Instance, camera: Camera): State
	local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
	local ray = aimRay(camera, root)
	local others = rivals(arena)
	local filter: { Instance } = { arena }
	for _, rival in others do
		table.insert(filter, rival.model)
	end
	rayParams.FilterDescendantsInstances = filter
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * MAX_RAY, rayParams)
	local point = if hit then hit.Position else ray.Origin + ray.Direction * TowerRound.THROW_RANGE
	local lava = arena:FindFirstChild("Lava") :: BasePart?
	if hit == nil and lava and ray.Direction.Y < -0.02 then
		-- Al vacío: el punto donde la mira toca la lava.
		local top = lava.Position.Y + lava.Size.Y / 2
		local t = (top - ray.Origin.Y) / ray.Direction.Y
		if t > 0 then
			point = ray.Origin + ray.Direction * t
		end
	end
	local state: State = { itemId = itemId, point = point, cells = {}, free = {} }

	if itemId == "bloques" or itemId == "plataforma" or itemId == "escalera" then
		-- Sin apuntar, hacia donde andas (o hacia donde miras si estás quieto).
		local look = if humanoid.MoveDirection.Magnitude > 0.1 then humanoid.MoveDirection else root.CFrame.LookVector
		if aiming then
			look = ray.Direction
		end
		if aiming and itemId ~= "escalera" then
			local cell = aimedCell(ray, hit, root, feet)
			if itemId == "bloques" and not isFree(cell, arena) then
				-- Casilla ocupada (un puente ya hecho): la siguiente libre en esa dirección.
				local p = root.Position
				cell = TowerRound.buildCells(itemId, p.X, feet, p.Z, look.X, look.Z, function(other)
					return isFree(other, arena)
				end)[1]
			end
			state.cells = if itemId == "bloques" then { cell } else TowerRound.platformCells(cell)
			state.point = vectorOf(cell)
		else
			local p = root.Position
			state.cells = TowerRound.buildCells(itemId, p.X, feet, p.Z, look.X, look.Z, function(cell)
				return isFree(cell, arena)
			end)
			if itemId == "escalera" then
				state.point = p + look * 10
			else
				local cell = state.cells[if itemId == "plataforma" then 5 else 1] -- la 5 es la del centro
				state.point = vectorOf(cell)
			end
		end
		for i, cell in state.cells do
			state.free[i] = isFree(cell, arena)
		end
	elseif itemId == "arpon" or itemId == "cambiazo" then
		local points: { TowerRound.Point } = {}
		local models: { Model } = {}
		for _, rival in others do
			local distance = (rival.position - root.Position).Magnitude
			if distance >= TowerRound.HARPOON_MIN and distance <= TowerRound.HARPOON_RANGE then
				table.insert(points, pointOf(rival.position))
				table.insert(models, rival.model)
			end
		end
		local index = TowerRound.rayPick(pointOf(ray.Origin), pointOf(ray.Direction), points, TowerRound.AIM_ASSIST)
		if index then
			state.target = models[index]
			state.point = vectorOf(points[index])
		end
	elseif itemId == "gancho" then
		local spots = landingSpots(arena)
		local points: { TowerRound.Point } = {}
		for _, spot in spots do
			table.insert(points, pointOf(spot))
		end
		local from = pointOf(Vector3.new(root.Position.X, feet, root.Position.Z))
		local min, max = TowerRound.GRAPPLE_MIN, TowerRound.GRAPPLE_RANGE
		-- Primero lo que toca la mira; si no toca nada, lo que pase más cerca de ella.
		local index: number? = nil
		if hit then
			index = TowerRound.nearestTo(from, pointOf(point), points, min, max, TowerRound.AIM_SNAP)
		end
		if index == nil then
			local near = {}
			for _, p in points do
				local distance = TowerRound.distance(from, p)
				if distance >= min and distance <= max then
					table.insert(near, p)
				end
			end
			points = near
			index = TowerRound.rayPick(pointOf(ray.Origin), pointOf(ray.Direction), near, TowerRound.AIM_ASSIST)
		end
		if index then
			state.landing = vectorOf(points[index])
			state.point = state.landing :: Vector3
		end
	elseif itemId == "bomba" or itemId == "agujero" then
		local from = root.Position + (if itemId == "bomba" then Vector3.new(0, 2, 0) else Vector3.zero)
		local target = TowerRound.clampAim(pointOf(from), pointOf(point), TowerRound.THROW_RANGE)
		state.point = vectorOf(target)
		if itemId == "bomba" then
			state.from = from
			state.throw = TowerRound.launchVelocity(pointOf(from), target, Workspace.Gravity)
		end
	end
	return state
end

-- Mira del centro de la pantalla.
local function makeCrosshair(parent: Instance): (Frame, (Color3) -> ())
	local holder = Theme.new("Frame", {
		Name = "Crosshair",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(44, 44),
		BackgroundTransparency = 1,
		Visible = false,
	}, parent) :: Frame
	local pieces: { Frame } = {}
	local specs = {
		{ 0.5, 0.5, 5, 5 },
		{ 0.5, 0.12, 3, 11 },
		{ 0.5, 0.88, 3, 11 },
		{ 0.12, 0.5, 11, 3 },
		{ 0.88, 0.5, 11, 3 },
	}
	for _, spec in specs do
		local piece = Theme.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(spec[1], spec[2]),
			Size = UDim2.fromOffset(spec[3], spec[4]),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
		}, holder) :: Frame
		Theme.corner(piece, 3)
		Theme.stroke(piece, Color3.new(0, 0, 0), 1, 0.4)
		table.insert(pieces, piece)
	end
	return holder, function(color)
		for _, piece in pieces do
			piece.BackgroundColor3 = color
		end
	end
end

local function touchButton(parent: Instance, name: string, text: string, position: UDim2, color: Color3): TextButton
	local button = Theme.new("TextButton", {
		Name = name,
		AnchorPoint = Vector2.new(1, 1),
		Position = position,
		Size = UDim2.fromOffset(72, 72),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.25,
		Text = text,
		TextSize = 30,
		Visible = false,
	}, parent) :: TextButton
	Theme.corner(button, 60)
	Theme.stroke(button, Color3.new(1, 1, 1), 2, 0.4)
	return button
end

function TowerAim.start()
	local useRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TowerUse") :: RemoteEvent
	local towerGame = ReplicatedStorage:WaitForChild("TowerGame")
	local folder = Instance.new("Folder")
	folder.Name = "TowerPredictions"
	folder.Parent = Workspace

	local screen = Theme.new("ScreenGui", {
		Name = "TowerAim",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 5,
	}, player:WaitForChild("PlayerGui"))
	local crosshair, paintCrosshair = makeCrosshair(screen)
	local hint = Theme.label(screen, {
		Name = "AimHint",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -136), -- encima del inventario
		Size = UDim2.fromOffset(420, 24),
		TextStrokeTransparency = 0.5,
		Visible = false,
	}, 18)
	local aimButton = touchButton(screen, "AimButton", "🎯", UDim2.new(1, -24, 1, -190), Theme.colors.blue)
	local useButton = touchButton(screen, "UseButton", "✊", UDim2.new(1, -104, 1, -190), Theme.colors.orange)

	-- Alrededor del botón de saltar de Roblox, al alcance del pulgar: ✊ a su izquierda y 🎯 encima.
	local function placeTouchButtons()
		local playerGui = player:FindFirstChildOfClass("PlayerGui")
		local touchGui = if playerGui then playerGui:FindFirstChild("TouchGui") else nil
		local jump = if touchGui then touchGui:FindFirstChild("JumpButton", true) :: GuiObject? else nil
		if jump == nil or jump.AbsoluteSize.X < 10 then
			return
		end
		local corner = jump.AbsolutePosition - screen.AbsolutePosition
		local size = math.clamp(jump.AbsoluteSize.X, 72, 100)
		local middle = jump.AbsoluteSize / 2
		useButton.Size = UDim2.fromOffset(size, size)
		useButton.Position = UDim2.fromOffset(corner.X - 16, corner.Y + middle.Y + size / 2)
		aimButton.Size = UDim2.fromOffset(size, size)
		aimButton.Position = UDim2.fromOffset(corner.X + middle.X + size / 2, corner.Y - 16)
	end

	-- ----- Entrada -----
	local context = Instance.new("InputContext")
	context.Name = "TowerContext"
	context.Enabled = false
	local function action(name: string, keys: { Enum.KeyCode }, button: GuiButton?): InputAction
		local new = Instance.new("InputAction")
		new.Name = name
		for _, key in keys do
			local binding = Instance.new("InputBinding")
			binding.KeyCode = key
			binding.Parent = new
		end
		if button then
			local binding = Instance.new("InputBinding")
			binding.UIButton = button
			binding.Parent = new
		end
		new.Parent = context
		return new
	end
	local aimHeld, aimToggled, holding = false, false, false
	local aimAction = action("TowerAim", { Enum.KeyCode.MouseRightButton, Enum.KeyCode.ButtonL2 }, nil)
	aimAction.StateChanged:Connect(function(pressed: boolean)
		aimHeld = pressed
	end)
	action("TowerAimToggle", {}, aimButton).Pressed:Connect(function()
		aimToggled = not aimToggled
	end)

	context.Parent = player:WaitForChild("PlayerScripts")

	local lastBlock = 0
	local function usesOf(tool: Tool): number
		local uses = tool:GetAttribute("Uses")
		return if type(uses) == "number" then uses else 1
	end

	local function equipped(): Tool?
		local character = player.Character
		local tool = if character then character:FindFirstChildOfClass("Tool") else nil
		return if tool and tool:GetAttribute("TowerItem") ~= nil then tool else nil
	end

	local function counting(): boolean
		local left = towerGame:GetAttribute("StartIn")
		return type(left) == "number" and left > 0
	end

	-- Pone un bloque: se ve ya (y se puede pisar) mientras el servidor lo confirma.
	local function placeBlock(tool: Tool)
		local state = current
		local cell = if state then state.cells[1] else nil
		local now = os.clock()
		if state == nil or cell == nil or not state.free[1] or now - lastBlock < BLOCK_INTERVAL or counting() then
			return
		end
		local waiting = 0
		for _ in predictions do
			waiting += 1
		end
		if waiting >= usesOf(tool) then
			return
		end
		lastBlock = now
		local part = Instance.new("Part")
		part.Name = "PredictedBlock"
		part.Anchored = true
		part.CanQuery = false
		part.Size = Vector3.one * TowerRound.CELL
		part.Position = vectorOf(cell)
		part.Material = Enum.Material.Slate
		part.Color = Color3.fromRGB(190, 190, 200)
		part.Transparency = 0.15
		part.Parent = folder
		predictions[TowerRound.cellKey(cell.x, cell.y, cell.z)] = { part = part, expires = now + PREDICTION_SECONDS }
		Sfx.play("place", 0.8, 0.9 + math.random() * 0.25)
		useRemote:FireServer(vectorOf(cell))
	end

	local function press()
		local tool, state = equipped(), current
		if tool == nil or state == nil then
			return
		end
		holding = true
		-- Durante el "3, 2, 1" no se usa nada; si sigues pulsando, los bloques salen con el "¡Ya!".
		if counting() then
			return
		end
		if state.itemId == "bloques" then
			placeBlock(tool)
		else
			useRemote:FireServer(state.point)
		end
	end
	local function release()
		holding = false
	end
	action("TowerUse", {}, useButton).StateChanged:Connect(function(pressed: boolean)
		if pressed then
			press()
		else
			release()
		end
	end)

	-- En táctil, un toque en la pantalla apunta a ese punto solo para ese uso.
	local function tapAt(spot: Vector2)
		local tool, character = equipped(), player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local arena, camera = Workspace:FindFirstChild("TowerArena"), Workspace.CurrentCamera
		if tool and root and humanoid and arena and camera then
			tapped = spot
			current = resolve(tool:GetAttribute("TowerItem") :: string, root, humanoid, arena, camera)
			tapped = nil
		end
	end

	-- Clic, toque o R2 con el objeto en la mano: Roblox ya avisa (y no cuenta los clics en botones).
	local connected: { [Tool]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function onCharacter(character: Model)
		local function onChild(child: Instance)
			if child:IsA("Tool") and child:GetAttribute("TowerItem") ~= nil and not connected[child] then
				connected[child] = true
				child.Activated:Connect(function()
					if UserInputService.PreferredInput == Enum.PreferredInput.Touch and not aiming then
						tapAt(UserInputService:GetMouseLocation())
					end
					press()
				end)
				child.Deactivated:Connect(release)
			end
		end
		character.ChildAdded:Connect(onChild)
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				release()
			end
		end)
		for _, child in character:GetChildren() do
			onChild(child)
		end
	end
	if player.Character then
		onCharacter(player.Character)
	end
	player.CharacterAdded:Connect(onCharacter)

	-- ----- Cámara y personaje -----
	local turned: Humanoid? = nil -- a quién se le ha quitado el giro automático
	local settled = true
	local placedAt = 0
	local function zoom(dt: number, camera: Camera, humanoid: Humanoid?)
		if settled and not aiming then
			return
		end
		local k = math.min(dt * ZOOM_SPEED, 1)
		local fov = if aiming then AIM_FOV else BASE_FOV
		local offset = if aiming then AIM_OFFSET else Vector3.zero
		settled = not aiming and math.abs(camera.FieldOfView - fov) < 0.3
		camera.FieldOfView = if settled then fov else camera.FieldOfView + (fov - camera.FieldOfView) * k
		if humanoid then
			humanoid.CameraOffset = if settled then offset else humanoid.CameraOffset:Lerp(offset, k)
		end
	end

	RunService:BindToRenderStep("TowerAim", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local now = os.clock()
		for key, prediction in predictions do
			if now > prediction.expires then
				prediction.part:Destroy()
				predictions[key] = nil
			end
		end

		local camera = Workspace.CurrentCamera
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		local arena = Workspace:FindFirstChild("TowerArena")
		local inRound = player:GetAttribute("InTowerRound") == true
		context.Enabled = inRound
		if not inRound then
			aimHeld, aimToggled, holding = false, false, false
		end
		local tool = equipped()
		local ready = inRound and tool ~= nil and root ~= nil and humanoid ~= nil and arena ~= nil

		local wasAiming = aiming
		aiming = ready and (aimHeld or aimToggled)
		local input = UserInputService.PreferredInput
		local touch = input == Enum.PreferredInput.Touch
		crosshair.Visible = aiming or (ready and touch)
		if aiming ~= wasAiming then
			UserInputService.MouseIconEnabled = not aiming
			if aiming then
				settled = false
			end
		end
		if humanoid and aiming then
			humanoid.AutoRotate = false
			turned = humanoid
		elseif turned then
			turned.AutoRotate = true
			turned = nil
		end
		zoom(dt, camera, humanoid)

		if ready and touch and now - placedAt > 0.5 then
			placedAt = now
			placeTouchButtons()
		end
		local showButtons = ready and touch and GuiService.TouchControlsEnabled -- con un panel abierto, no
		aimButton.Visible = showButtons
		useButton.Visible = showButtons
		aimButton.BackgroundTransparency = if aiming then 0 else 0.25
		hint.Visible = ready and not aiming and not touch
		hint.Text = if input == Enum.PreferredInput.Gamepad
			then "Mantén L2 para apuntar"
			else "Mantén clic derecho para apuntar"

		if not ready or tool == nil or root == nil or humanoid == nil or arena == nil then
			current = nil
			return
		end
		if aiming then
			-- El personaje mira hacia donde apuntas.
			local flat = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
			if flat.Magnitude > 0.01 then
				root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
			end
		end
		local state = resolve(tool:GetAttribute("TowerItem") :: string, root, humanoid, arena, camera)
		current = state
		paintCrosshair(if state.target then Theme.colors.red else Color3.new(1, 1, 1))
		if holding and state.itemId == "bloques" then
			placeBlock(tool)
		end
	end)
end

return TowerAim
