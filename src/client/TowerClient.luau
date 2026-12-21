--!strict
-- Torres del Caos en el cliente: cartel sobre el punto de entrada, marcador durante la cola y la
-- ronda, aviso al recibir objetos y los empujones que manda el servidor (el personaje lo mueve su
-- propio cliente; el servidor vigila que se apliquen). Los anuncios de eventos están en Announcer.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MovementRules = require(ReplicatedStorage.Shared.MovementRules)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local TowerClient = {}

local MAX_PUSH_SPEED = 200

-- Color de cada nivel de dificultad (DifficultyManager.LEVELS).
local LEVEL_COLORS: { [string]: Color3 } = {
	["Calma"] = Theme.colors.green,
	["La lava despierta"] = Theme.colors.orange,
	["Caos"] = Theme.colors.red,
	["Infierno"] = Theme.colors.purple,
}

-- Icono de cada objeto (TowerRound.ITEMS).
local ITEM_ICONS: { [string]: string } = {
	bloques = "🧱",
	empujon = "👊",
	plataforma = "🟫",
	escudo = "🛡️",
	escalera = "🪜",
	bomba = "💣",
}

local function number(value: any): number
	return if type(value) == "number" then value else 0
end

-- Empujón: una velocidad durante un instante (el Humanoid frenaría un cambio de velocidad directo).
local function applyPush(velocity: any)
	if typeof(velocity) ~= "Vector3" or velocity.Magnitude > MAX_PUSH_SPEED then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "PushAttachment"
	attachment.Parent = root
	local mover = Instance.new("LinearVelocity")
	mover.Name = "Push"
	mover.Attachment0 = attachment
	mover.RelativeTo = Enum.ActuatorRelativeTo.World
	mover.MaxForce = math.huge
	mover.VectorVelocity = velocity
	mover.Parent = root
	Effects.shake(0.4, 0.35)
	task.delay(MovementRules.PUSH_SECONDS, function()
		mover:Destroy()
		attachment:Destroy()
	end)
end

-- Cartel flotante del punto de entrada.
local function makeSign(promptPoint: Attachment): (TextLabel, TextLabel)
	local board = Theme.new("BillboardGui", {
		Name = "TowerSign",
		Size = UDim2.fromOffset(320, 140),
		StudsOffset = Vector3.new(0, 15, 0), -- por encima de los braseros de la entrada
		MaxDistance = 140,
		Adornee = promptPoint,
		LightInfluence = 0,
	}, promptPoint)
	local frame = Theme.panel(board, { Name = "Frame", Size = UDim2.fromScale(1, 1) })
	local border = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.orange
	border.Transparency = 0.2
	border.Thickness = 2
	local title = Theme.title(frame, {
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 40),
		Text = "TORRES DEL CAOS",
		TextColor3 = Color3.new(1, 1, 1),
	}, 40)
	Theme.gradient(title, Theme.colors.yellow, Theme.colors.orange)
	Theme.label(frame, {
		Position = UDim2.fromOffset(12, 48),
		Size = UDim2.new(1, -24, 0, 20),
		Text = "Último en pie gana",
		TextColor3 = Theme.colors.muted,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
	}, 18)
	local status = Theme.label(frame, {
		Name = "Status",
		Position = UDim2.fromOffset(12, 74),
		Size = UDim2.new(1, -24, 0, 26),
	}, 22)
	local stats = Theme.label(frame, {
		Name = "MyStats",
		Position = UDim2.fromOffset(12, 106),
		Size = UDim2.new(1, -24, 0, 22),
		TextColor3 = Theme.colors.blue,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
	}, 18)
	return status, stats
end

-- Marcador de la ronda: segmentos con icono (nivel, en pie, objeto, lava y tiempo).
type Segment = { frame: Frame, text: TextLabel }

local function makeBar(gui: ScreenGui): (Frame, { [string]: Segment }, TextLabel)
	local bar = Theme.panel(gui, {
		Name = "TowerStatus",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 70),
		Size = UDim2.fromOffset(640, 44),
		Visible = false,
	})
	Theme.padding(bar, 5)
	local row = Theme.new("Frame", { Name = "Row", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, bar)
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	local segments: { [string]: Segment } = {}
	local specs = { { "level", 170 }, { "alive", 86 }, { "item", 96 }, { "lava", 130 }, { "time", 110 } }
	for order, spec in specs do
		local frame = Theme.new("Frame", {
			Name = spec[1],
			LayoutOrder = order,
			Size = UDim2.fromOffset(spec[2], 34),
			BackgroundColor3 = Theme.colors.card,
			BackgroundTransparency = 0.1,
		}, row)
		Theme.corner(frame, 9)
		local text = Theme.label(frame, { Name = "Text", Size = UDim2.fromScale(1, 1) }, 20)
		Theme.padding(frame, 4)
		segments[spec[1]] = { frame = frame, text = text }
	end
	-- Mensaje de cola (cuando no estás jugando).
	local queueText = Theme.label(bar, { Name = "Queue", Size = UDim2.fromScale(1, 1), Visible = false }, 22)
	return bar, segments, queueText
end

-- Objetos recibidos durante la ronda: icono que salta al centro y vuela hacia la mochila.
local function showItem(itemId: string)
	local pops = player.PlayerGui:FindFirstChild("ChaosPops") :: ScreenGui?
	if pops == nil then
		return
	end
	local size = pops.AbsoluteSize
	local center = Vector2.new(size.X / 2, size.Y * 0.55)
	local badge = Theme.badge(pops, ITEM_ICONS[itemId] or "🎁", Theme.colors.yellow, 84, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(center.X, center.Y),
		ZIndex = 16,
	})
	Theme.pop(badge, 0.5)
	Sfx.play("pickup")
	Effects.burstUI(center, Theme.colors.yellow, 8)
	task.delay(0.6, function()
		Theme.tween(badge, 0.45, {
			Position = UDim2.fromOffset(center.X, size.Y - 30),
			Size = UDim2.fromOffset(30, 30),
		}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(0.5)
		badge:Destroy()
	end)
end

function TowerClient.start(gui: ScreenGui)
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local knockbackRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback") :: RemoteEvent
	local promptPoint =
		Workspace:WaitForChild("TowerLobby"):WaitForChild("Pad"):WaitForChild("PromptPoint") :: Attachment

	knockbackRemote.OnClientEvent:Connect(applyPush)

	local sign, myStats = makeSign(promptPoint)
	local bar, segments, queueText = makeBar(gui)
	local lastLevel: string? = nil

	local function update()
		local phase = state:GetAttribute("Phase")
		local queued, needed = number(state:GetAttribute("Queued")), number(state:GetAttribute("Needed"))
		local countdown = number(state:GetAttribute("Countdown"))
		local alive = number(state:GetAttribute("Alive"))
		local inQueue = player:GetAttribute("TowerQueued") == true
		local inRound = player:GetAttribute("InTowerRound") == true
		-- En la ronda, la barra de objetos de Roblox ocupa el pie de la pantalla: la tienda se aparta.
		local actions = gui:FindFirstChild("Actions") :: GuiObject?
		if actions then
			actions.Visible = not inRound
		end

		if phase == "ronda" then
			sign.Text = `🔥 Ronda en marcha · {alive} en pie · {queued} en cola`
		elseif phase == "resultados" then
			sign.Text = `🏁 Ronda terminada · {queued} en cola`
		elseif phase == "cuenta" then
			sign.Text = `⏳ Empieza en {countdown} s · {queued} en cola`
		else
			sign.Text = `{queued}/{needed} en la cola · pulsa para unirte`
		end

		local best = number(player:GetAttribute("TowerBest"))
		myStats.Text = string.format(
			"🏆 %d victorias · 🔥 racha %d · ⏱ récord %d:%02d",
			number(player:GetAttribute("TowerWins")),
			number(player:GetAttribute("TowerStreak")),
			best // 60,
			best % 60
		)

		local prompt = promptPoint:FindFirstChildOfClass("ProximityPrompt")
		if prompt then
			prompt.ActionText = if inQueue then "Salir de la cola" else "Unirse"
			prompt.Enabled = not inRound
		end

		bar.Visible = inQueue or inRound
		for _, segment in segments do
			segment.frame.Visible = inRound
		end
		queueText.Visible = inQueue and not inRound
		if inRound then
			local level = state:GetAttribute("Difficulty")
			local levelName = if type(level) == "string" then level else "Calma"
			local levelColor = LEVEL_COLORS[levelName] or Theme.colors.orange
			segments.level.text.Text = string.upper(levelName)
			segments.level.frame.BackgroundColor3 = levelColor:Lerp(Theme.colors.dark, 0.35)
			segments.level.text.TextColor3 = levelColor:Lerp(Color3.new(1, 1, 1), 0.4)
			if lastLevel ~= nil and lastLevel ~= levelName then
				Theme.pop(segments.level.frame, 0.25)
				Sfx.play("warning", 0.8, 0.6)
			end
			lastLevel = levelName

			segments.alive.text.Text = `👥 {alive}`
			segments.item.text.Text = `🎁 {number(state:GetAttribute("ItemIn"))}s`
			local lavaIn = number(state:GetAttribute("LavaIn"))
			segments.lava.text.Text = if lavaIn > 0 then `🌋 en {lavaIn}s` else "🌋 ¡SUBE!"
			segments.lava.text.TextColor3 = if lavaIn > 0 then Theme.colors.text else Theme.colors.orange
			local timeLeft = number(state:GetAttribute("TimeLeft"))
			segments.time.text.Text = string.format("⏱ %d:%02d", timeLeft // 60, timeLeft % 60)
			segments.time.text.TextColor3 = if timeLeft <= 10 then Theme.colors.red else Theme.colors.text
		else
			lastLevel = nil
			if inQueue then
				queueText.Text = if phase == "cuenta"
					then `⏳ Torres del Caos: empieza en {countdown} s`
					elseif
						phase == "ronda" or phase == "resultados"
					then "🔥 Hay una ronda en marcha: entras en la siguiente"
					else `👥 Esperando jugadores ({queued}/{needed})`
			end
		end
	end

	state.AttributeChanged:Connect(update)
	player:GetAttributeChangedSignal("TowerQueued"):Connect(function()
		Sfx.play("click")
		update()
	end)
	player:GetAttributeChangedSignal("InTowerRound"):Connect(update)
	player:GetAttributeChangedSignal("TowerWins"):Connect(update)
	player:GetAttributeChangedSignal("TowerStreak"):Connect(update)
	player:GetAttributeChangedSignal("TowerBest"):Connect(update)
	promptPoint.ChildAdded:Connect(update) -- el aviso lo crea el servidor y puede llegar después
	update()

	-- Al desequipar, la herramienta vuelve a la mochila: solo se anuncia la primera vez.
	local seen: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function watchBackpack(backpack: Instance)
		backpack.ChildAdded:Connect(function(child)
			local itemId = child:GetAttribute("TowerItem")
			if child:IsA("Tool") and type(itemId) == "string" and not seen[child] then
				seen[child] = true
				showItem(itemId)
			end
		end)
	end
	player.ChildAdded:Connect(function(child)
		if child.Name == "Backpack" then
			watchBackpack(child)
		end
	end)
	local backpack = player:FindFirstChild("Backpack")
	if backpack then
		watchBackpack(backpack)
	end
end

return TowerClient
