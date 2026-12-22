--!strict
-- LobbyService: lo que le da vida al hub.
--   · Pantalla en directo: un panel gigante entre la entrada de Torres del Caos y la Torre del Caos que
--     enseña la ronda que se está jugando (nivel, tiempo, lava, quién sigue en pie y quién está en el
--     Núcleo), o la cola si no hay ronda. Se alimenta de las señales de RoundService.
--   · Estatuas de los campeones: el top 3 de la semana (SocialService) en una repisa sobre el tablón del
--     ranking, con su avatar real hecho estatua de oro, plata y bronce. Si aún no hay campeones, sale
--     una estatua de piedra que invita a ganar.
--   · Erupción de la caldera: cada Eruption.ERUPTION_SECONDS la caldera avisa, estalla y lanza orbes de
--     lava por la plaza. El primero que toca uno se lo queda (Eruption.orbReward, pagado por el servidor).
-- El cliente (LobbyClient) pone el sonido, el temblor y el aviso en pantalla a partir de los atributos.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DifficultyManager = require(ReplicatedStorage.Shared.DifficultyManager)
local Eruption = require(ReplicatedStorage.Shared.Eruption)
local LobbyLayout = require(ReplicatedStorage.Shared.LobbyLayout)
local Format = require(ReplicatedStorage.Shared.Format)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)
local PlayerDataService = require(script.Parent.PlayerDataService)
local RoundService = require(script.Parent.RoundService)
local SocialService = require(script.Parent.SocialService)

local LobbyService = {}

export type Options = {
	notify: (player: Player, message: string) -> (),
}

local notify: (player: Player, message: string) -> () = function(_player, _message) end

local FONT = Font.new("rbxasset://fonts/families/FredokaOne.json")
local FONT_TEXT = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)
local ORANGE = Color3.fromRGB(255, 140, 40)
local DARK = Color3.fromRGB(22, 16, 30)

local function inHub(player: Player): boolean
	return player:GetAttribute("InTowerRound") ~= true
end

local function newPart(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		p.Shape = props.Shape
	end
	for key, value in props do
		if key ~= "Shape" then
			(p :: any)[key] = value
		end
	end
	p.Parent = parent
	return p
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.TextScaled = true
	l.FontFace = FONT
	l.TextColor3 = Color3.new(1, 1, 1)
	for key, value in props do
		(l :: any)[key] = value
	end
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(10, 6, 16)
	stroke.Parent = l
	l.Parent = parent
	return l
end

-- ===== Pantalla en directo =====

-- Frente a las gradas del noroeste, mirando a la plaza.
local SCREEN_CENTER = LobbyLayout.LIVE_SCREEN
local SCREEN_SIZE = Vector2.new(39, 21.9)
local LIST_ROWS = 5
local REFRESH_SECONDS = 0.5
local RESULT_SECONDS = 12

type Live = {
	roundId: number,
	alive: () -> { Player },
	isAlive: (player: Player) -> boolean,
	lava: { height: (self: any) -> number },
	map: { hazard: string, hazardIcon: string },
	names: { [Player]: string },
	order: { Player },
	elapsed: number,
	levelIndex: number,
}

local live: Live? = nil
local lastResult: { text: string, untilTime: number }? = nil
local screen: {
	status: TextLabel,
	big: TextLabel,
	detail: TextLabel,
	rows: { TextLabel },
	dot: Frame,
}? = nil

local function buildScreen()
	local model = Instance.new("Model")
	model.Name = "LiveScreen"
	local face = CFrame.lookAt(SCREEN_CENTER, Vector3.new(0, SCREEN_CENTER.Y, 0))
	local panel = newPart(model, {
		Name = "Panel",
		Size = Vector3.new(SCREEN_SIZE.X, SCREEN_SIZE.Y, 0.6),
		CFrame = face,
		Material = Enum.Material.SmoothPlastic,
		Color = DARK,
		CastShadow = false,
	})
	-- Marco de basalto con borde naranja que brilla, y dos postes hasta el suelo.
	newPart(model, {
		Name = "Frame",
		Size = Vector3.new(SCREEN_SIZE.X + 1.6, SCREEN_SIZE.Y + 1.6, 0.5),
		CFrame = face * CFrame.new(0, 0, 0.4),
		Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(40, 32, 38),
	})
	newPart(model, {
		Name = "Glow",
		Size = Vector3.new(SCREEN_SIZE.X + 0.6, SCREEN_SIZE.Y + 0.6, 0.3),
		CFrame = face * CFrame.new(0, 0, 0.2),
		Material = Enum.Material.Neon,
		Color = ORANGE,
		CastShadow = false,
	})
	for _, side in { -1, 1 } do
		local height = SCREEN_CENTER.Y - SCREEN_SIZE.Y / 2
		newPart(model, {
			Name = "Post",
			Size = Vector3.new(1.6, height + 1, 1.6),
			CFrame = face * CFrame.new(side * (SCREEN_SIZE.X / 2 - 2), -SCREEN_SIZE.Y / 2 - height / 2, 0.6),
			Material = Enum.Material.Basalt,
			Color = Color3.fromRGB(40, 32, 38),
		})
	end

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 26.7
	gui.LightInfluence = 0
	gui.Brightness = 1.4
	gui.Parent = panel
	local background = Instance.new("Frame")
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = DARK
	background.BorderSizePixel = 0
	background.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.fromRGB(70, 30, 60), Color3.fromRGB(20, 12, 28))
	gradient.Rotation = 90
	gradient.Parent = background

	local header = Instance.new("Frame")
	header.Size = UDim2.fromScale(1, 0.16)
	header.BackgroundColor3 = Color3.fromRGB(200, 40, 40)
	header.BorderSizePixel = 0
	header.Parent = background
	local headerGradient = Instance.new("UIGradient")
	headerGradient.Color = ColorSequence.new(Color3.fromRGB(230, 60, 40), Color3.fromRGB(150, 40, 160))
	headerGradient.Parent = header
	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromScale(0.035, 0.5)
	dot.SizeConstraint = Enum.SizeConstraint.RelativeYY
	dot.Position = UDim2.fromScale(0.03, 0.25)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.Parent = header
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot
	label(header, {
		Size = UDim2.fromScale(0.9, 0.7),
		Position = UDim2.fromScale(0.08, 0.15),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "EN DIRECTO · TORRES DEL CAOS",
	})

	local status = label(background, {
		Size = UDim2.fromScale(0.92, 0.1),
		Position = UDim2.fromScale(0.04, 0.19),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(255, 200, 90),
		Text = "",
	})
	local big = label(background, {
		Size = UDim2.fromScale(0.92, 0.2),
		Position = UDim2.fromScale(0.04, 0.31),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	})
	local detail = label(background, {
		Size = UDim2.fromScale(0.44, 0.34),
		Position = UDim2.fromScale(0.04, 0.56),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		FontFace = FONT_TEXT,
		TextColor3 = Color3.fromRGB(230, 220, 240),
		Text = "",
	})
	local rows = {}
	for i = 1, LIST_ROWS do
		rows[i] = label(background, {
			Size = UDim2.fromScale(0.45, 0.075),
			Position = UDim2.fromScale(0.51, 0.56 + (i - 1) * 0.08),
			TextXAlignment = Enum.TextXAlignment.Left,
			FontFace = FONT_TEXT,
			Text = "",
		})
	end
	model.Parent = Workspace
	screen = { status = status, big = big, detail = detail, rows = rows, dot = dot }
end

local function clock(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function refreshScreen()
	local s = screen
	if s == nil then
		return
	end
	s.dot.BackgroundTransparency = if os.clock() % 1 < 0.5 then 0 else 0.7
	local state = live
	if state then
		local level = DifficultyManager.LEVELS[state.levelIndex]
		local left = TowerRound.ROUND_SECONDS - state.elapsed
		s.status.Text = `{if level then level.name else "Ronda"} · ⏱ {clock(left)}`
		local alive = state.alive()
		s.big.Text = `👥 {#alive} en pie`
		local gap = TowerRound.TOWER_TOP - state.lava:height()
		s.detail.Text = if gap > 0
			then `{state.map.hazardIcon} {state.map.hazard} está a {math.floor(gap)} studs de la cima`
			else `{state.map.hazardIcon} ¡{state.map.hazard} ya cubre las torres!`
		local index = 0
		for _, player in state.order do
			index += 1
			local row = s.rows[index]
			if row == nil then
				break
			end
			local name = state.names[player] or "?"
			if state.isAlive(player) then
				local onNucleus = player:GetAttribute("NucleusProgress") ~= nil
				row.Text = if onNucleus then `🔥 {name} · en el Núcleo` else `🧍 {name}`
				row.TextColor3 = if onNucleus then ORANGE else Color3.new(1, 1, 1)
			else
				row.Text = `💀 {name}`
				row.TextColor3 = Color3.fromRGB(130, 120, 140)
			end
		end
		for i = index + 1, LIST_ROWS do
			s.rows[i].Text = ""
		end
		return
	end

	local result = lastResult
	if result and os.clock() < result.untilTime then
		s.status.Text = "Ronda terminada"
		s.big.Text = result.text
		s.detail.Text = "La siguiente empieza en cuanto haya jugadores en la cola."
	else
		local queued = 0
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("TowerQueued") == true then
				queued += 1
			end
		end
		s.status.Text = "Esperando jugadores"
		s.big.Text = `🎟️ {queued} en la cola`
		s.detail.Text = "Ve a la entrada morada y pulsa F para jugar."
	end
	for i = 1, LIST_ROWS do
		s.rows[i].Text = ""
	end
end

local function watchRounds()
	RoundService.roundStarted:connect(function(roundId: number, players: { Player }, context: any)
		local names = {}
		local order = {}
		for _, player in players do
			names[player] = player.DisplayName
			table.insert(order, player)
		end
		live = {
			roundId = roundId,
			alive = context.alivePlayers,
			isAlive = context.isAlive,
			lava = context.lava,
			map = context.map,
			names = names,
			order = order,
			elapsed = 0,
			levelIndex = 1,
		}
	end)
	RoundService.roundTicked:connect(function(roundId: number, elapsed: number, levelIndex: number)
		local state = live
		if state and state.roundId == roundId then
			state.elapsed = elapsed
			state.levelIndex = levelIndex
		end
	end)
	RoundService.roundEnded:connect(function(roundId: number, outcome: string, rows: { any })
		local state = live
		if state == nil or state.roundId ~= roundId then
			return
		end
		live = nil
		local winners = {}
		for _, row in rows do
			if row.status == "ganador" then
				table.insert(winners, row.name)
			end
		end
		local text = if outcome == "nadie" or #winners == 0
			then "Nadie ha sobrevivido"
			elseif #winners == 1 then `🏆 ¡Ha ganado {winners[1]}!`
			else `🏆 Sobreviven {#winners}`
		lastResult = { text = text, untilTime = os.clock() + RESULT_SECONDS }
	end)
end

-- ===== Estatuas de los campeones =====

local STATUE_REFRESH_SECONDS = 60
local STATUE_SCALE = 1.25
local PODIUM = {
	{ x = 0, height = 1.6, color = Color3.fromRGB(255, 196, 60), medal = "🥇" },
	{ x = -4.6, height = 0.9, color = Color3.fromRGB(205, 215, 230), medal = "🥈" },
	{ x = 4.6, height = 0.4, color = Color3.fromRGB(215, 130, 70), medal = "🥉" },
}

local statuesKey = ""
local statueFolder: Folder? = nil

-- Convierte un personaje en estatua: todo anclado, de un solo color metálico y sin ropa ni cara.
local function petrify(model: Model, color: Color3, material: Enum.Material)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.Material = material
			d.Color = color
			if d:IsA("MeshPart") then
				pcall(function()
					d.TextureID = ""
				end)
			end
		elseif
			d:IsA("Clothing")
			or d:IsA("ShirtGraphic")
			or d:IsA("Decal")
			or d:IsA("SurfaceAppearance")
			or d:IsA("Script")
			or d:IsA("LocalScript")
		then
			d:Destroy()
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	end
end

local function statueModel(userId: number?): Model?
	local ok, model = pcall(function()
		if userId then
			return Players:CreateHumanoidModelFromUserIdAsync(userId)
		end
		return Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	if not ok then
		warn(`[LobbyService] no se pudo crear la estatua: {model}`)
		return nil
	end
	return model
end

local function buildStatues(top: { { userId: number, wins: number } })
	local board = Workspace:FindFirstChild("SeasonBoard")
	local boardPart = board and board:FindFirstChild("Board")
	if boardPart == nil or not boardPart:IsA("BasePart") then
		return
	end
	if statueFolder then
		statueFolder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ChampionStatues"
	statueFolder = folder
	local shelf = boardPart.CFrame * CFrame.new(0, boardPart.Size.Y / 2, 0)

	-- Repisa sobre el tablón con borde dorado.
	newPart(folder, {
		Name = "Ledge",
		Size = Vector3.new(15, 0.8, 4),
		CFrame = shelf * CFrame.new(0, 0.4, 0),
		Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(40, 32, 38),
	})
	newPart(folder, {
		Name = "LedgeGlow",
		Size = Vector3.new(15.2, 0.25, 4.2),
		CFrame = shelf * CFrame.new(0, 0.1, 0),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 196, 60),
		CastShadow = false,
	})

	for rank, spot in PODIUM do
		local entry = top[rank]
		local pedestalTop = shelf * CFrame.new(spot.x, 0.8 + spot.height, 0)
		local pedestal = newPart(folder, {
			Name = `Pedestal{rank}`,
			Size = Vector3.new(3.6, spot.height, 3.2),
			CFrame = pedestalTop * CFrame.new(0, -spot.height / 2, 0),
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(60, 50, 58),
		})
		local plaque = Instance.new("SurfaceGui")
		plaque.Face = Enum.NormalId.Front
		plaque.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		plaque.PixelsPerStud = 50
		plaque.LightInfluence = 0
		plaque.Parent = pedestal
		label(plaque, {
			Size = UDim2.fromScale(1, 1),
			Text = spot.medal,
		})

		local model = statueModel(if entry then entry.userId else nil)
		if model then
			model.Name = `Statue{rank}`
			petrify(
				model,
				if entry then spot.color else Color3.fromRGB(90, 84, 92),
				if entry then Enum.Material.Metal else Enum.Material.Slate
			)
			model:ScaleTo(STATUE_SCALE)
			model:PivotTo(pedestalTop * CFrame.new(0, 5, 0))
			local box, size = model:GetBoundingBox()
			model:PivotTo(model:GetPivot() + Vector3.new(0, pedestalTop.Y - (box.Y - size.Y / 2), 0))
			model.Parent = folder

			local tag = Instance.new("BillboardGui")
			tag.Size = if entry then UDim2.fromOffset(170, 46) else UDim2.fromOffset(90, 30)
			tag.StudsOffsetWorldSpace = Vector3.new(0, size.Y + 1.2, 0)
			tag.MaxDistance = 140
			tag.LightInfluence = 0
			tag.Adornee = pedestal
			tag.Parent = pedestal
			label(tag, {
				Size = UDim2.fromScale(1, if entry then 0.6 else 1),
				Text = if entry then `{spot.medal} {SocialService.nameOf(entry.userId)}` else "¿Tú?",
				TextColor3 = if entry then spot.color else Color3.new(1, 1, 1),
			})
			if entry then
				label(tag, {
					Size = UDim2.fromScale(1, 0.4),
					Position = UDim2.fromScale(0, 0.6),
					FontFace = FONT_TEXT,
					Text = `{entry.wins} victorias`,
				})
			end
		end
	end
	folder.Parent = Workspace
end

local function refreshStatues()
	local top = SocialService.currentTop() or {}
	local parts = {}
	for rank = 1, #PODIUM do
		local entry = top[rank]
		table.insert(parts, if entry then `{entry.userId}:{entry.wins}` else "-")
	end
	local key = table.concat(parts, ",")
	if key ~= statuesKey then
		statuesKey = key
		buildStatues(top)
	end
end

-- ===== Erupción de la caldera =====

local random = Random.new()
local caldera: BasePart? = nil
local burst: ParticleEmitter? = nil

local function groundAt(x: number, z: number, ignore: { Instance }): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(Vector3.new(x, 60, z), Vector3.new(0, -120, 0), params)
	return if hit then hit.Position.Y else 0
end

local function spawnOrb(folder: Folder, orb: Eruption.Orb, from: Vector3)
	local ignore: { Instance } = { folder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local target = Vector3.new(orb.x, groundAt(orb.x, orb.z, ignore) + Eruption.ORB_HEIGHT, orb.z)
	local color = if orb.gold then Color3.fromRGB(255, 215, 70) else Color3.fromRGB(255, 110, 30)
	local ball = newPart(folder, {
		Name = if orb.gold then "GoldOrb" else "LavaOrb",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * (if orb.gold then 2.6 else 2),
		Position = from,
		Material = Enum.Material.Neon,
		Color = color,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 10
	light.Brightness = 2
	light.Parent = ball
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(color)
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.5, 0)
	sparks.Rate = if orb.gold then 14 else 6
	sparks.Lifetime = NumberRange.new(0.6, 1.2)
	sparks.Speed = NumberRange.new(1, 3)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = ball

	-- Vuelo en parábola: el servidor mueve la bola; al aterrizar queda quieta y se puede coger.
	local flight = random:NextNumber(1.2, 1.8)
	local start = os.clock()
	local peak = math.max(from.Y, target.Y) + random:NextNumber(14, 22)
	task.spawn(function()
		while ball.Parent do
			local t = math.min((os.clock() - start) / flight, 1)
			local flat = from:Lerp(target, t)
			local height = (1 - t) ^ 2 * from.Y + 2 * (1 - t) * t * peak + t ^ 2 * target.Y
			ball.Position = Vector3.new(flat.X, height, flat.Z)
			if t >= 1 then
				break
			end
			task.wait()
		end
		if ball.Parent == nil then
			return
		end
		ball.CanTouch = true
		CollectionService:AddTag(ball, "ChaosBob")
		local taken = false
		ball.Touched:Connect(function(hit: BasePart)
			if taken then
				return
			end
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if player == nil or root == nil or not root:IsA("BasePart") or not inHub(player) then
				return
			end
			-- El roce lo detecta el servidor, pero comprobamos que de verdad está al lado.
			if (root.Position - ball.Position).Magnitude > 9 then
				return
			end
			taken = true
			local income = PlayerDataService.incomePerSecond(player) or 0
			local paid = PlayerDataService.addCoins(
				player,
				Eruption.orbReward(income, orb.gold),
				"Gameplay",
				if orb.gold then "EruptionOrbGold" else "EruptionOrb"
			)
			ball:Destroy()
			if paid and paid > 0 then
				player:SetAttribute("OrbCoins", paid)
				player:SetAttribute("OrbGold", orb.gold)
				player:SetAttribute("OrbsCollected", (player:GetAttribute("OrbsCollected") or 0) + 1)
				PlayerDataService.quest(player, "orb")
				if orb.gold then
					notify(player, `✨ ¡Orbe dorado! +{Format.number(paid)} monedas`)
				end
			end
		end)
	end)
	task.delay(Eruption.ORB_LIFETIME + flight, function()
		if ball.Parent then
			ball:Destroy()
		end
	end)
end

local function erupt()
	local pool = caldera
	if pool == nil then
		return
	end
	local anyone = false
	for _, player in Players:GetPlayers() do
		if inHub(player) then
			anyone = true
			notify(player, "🌋 ¡La caldera va a entrar en erupción! Corre al sur de la plaza")
		end
	end
	if not anyone then
		return
	end
	Workspace:SetAttribute("EruptionPhase", "aviso")
	task.wait(Eruption.WARNING_SECONDS)
	Workspace:SetAttribute("EruptionPhase", "erupcion")
	if burst then
		burst:Emit(90)
	end
	local folder = Workspace:FindFirstChild("EruptionOrbs") or Instance.new("Folder")
	folder.Name = "EruptionOrbs"
	folder.Parent = Workspace
	local from = pool.Position + Vector3.new(0, 2, 0)
	local orbs = Eruption.scatter(function()
		return random:NextNumber()
	end)
	for _, orb in orbs do
		spawnOrb(folder :: Folder, orb, from)
		task.wait(0.08)
	end
	task.wait(2)
	Workspace:SetAttribute("EruptionPhase", nil)
end

local function prepareCaldera()
	local pool = Workspace:FindFirstChild("CalderaLava", true)
	if pool == nil or not pool:IsA("BasePart") then
		warn("[LobbyService] no encuentro la caldera: sin erupciones")
		return
	end
	caldera = pool
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "EruptionBurst"
	emitter.Enabled = false
	emitter.Texture = "rbxasset://textures/particles/fire_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 70, 20))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 3),
		NumberSequenceKeypoint.new(1, 9),
	})
	emitter.Transparency = NumberSequence.new(0.1, 1)
	emitter.Lifetime = NumberRange.new(1.2, 2.2)
	emitter.Speed = NumberRange.new(35, 55)
	emitter.SpreadAngle = Vector2.new(22, 22)
	emitter.Acceleration = Vector3.new(0, -20, 0)
	emitter.EmissionDirection = Enum.NormalId.Right -- el disco está tumbado: su eje X apunta arriba
	emitter.Parent = pool
	burst = emitter
end

-- ===== Arranque =====

function LobbyService.start(options: Options)
	notify = options.notify

	buildScreen()
	watchRounds()
	task.spawn(function()
		while true do
			refreshScreen()
			task.wait(REFRESH_SECONDS)
		end
	end)

	task.spawn(function()
		task.wait(3) -- deja que SocialService lea el ranking la primera vez
		while true do
			refreshStatues()
			task.wait(STATUE_REFRESH_SECONDS)
		end
	end)

	prepareCaldera()
	local startedAt = os.time()
	task.spawn(function()
		while true do
			task.wait(Eruption.secondsToNext(startedAt, os.time()) - Eruption.WARNING_SECONDS)
			erupt()
			task.wait(Eruption.WARNING_SECONDS + 1)
		end
	end)
end

return LobbyService
