--!strict
-- Torres del Caos en el cliente: cartel sobre el punto de entrada, marcador durante la cola y la
-- ronda, y los empujones que manda el servidor (el personaje lo mueve su propio cliente).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local TowerClient = {}

local FONT = "rbxasset://fonts/families/GothamSSm.json"
local PUSH_SECONDS = 0.25
local MAX_PUSH_SPEED = 200

local function label(parent: Instance, name: string, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextScaled = true
	l.FontFace = Font.new(FONT, Enum.FontWeight.Bold)
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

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
	task.delay(PUSH_SECONDS, function()
		mover:Destroy()
		attachment:Destroy()
	end)
end

function TowerClient.start(gui: ScreenGui)
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local knockbackRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Knockback") :: RemoteEvent
	local promptPoint = Workspace:WaitForChild("TowerLobby"):WaitForChild("Pad"):WaitForChild("PromptPoint")

	knockbackRemote.OnClientEvent:Connect(applyPush)

	-- Cartel sobre el punto de entrada.
	local board = Instance.new("BillboardGui")
	board.Name = "TowerSign"
	board.Size = UDim2.fromOffset(300, 120)
	board.StudsOffset = Vector3.new(0, 5, 0)
	board.MaxDistance = 120
	board.Adornee = promptPoint :: Attachment
	board.Parent = promptPoint
	local frame = Instance.new("Frame")
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.fromRGB(45, 25, 70)
	frame.BackgroundTransparency = 0.2
	frame.Parent = board
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame
	label(frame, "Title", {
		Position = UDim2.fromScale(0.05, 0.04),
		Size = UDim2.fromScale(0.9, 0.34),
		Text = "Torres del Caos · último en pie gana",
	})
	local sign = label(frame, "Status", {
		Position = UDim2.fromScale(0.05, 0.4),
		Size = UDim2.fromScale(0.9, 0.28),
		TextColor3 = Color3.fromRGB(230, 200, 255),
		FontFace = Font.new(FONT, Enum.FontWeight.Medium),
		Text = "",
	})
	-- Tus estadísticas guardadas (atributos que pone el servidor).
	local myStats = label(frame, "MyStats", {
		Position = UDim2.fromScale(0.05, 0.7),
		Size = UDim2.fromScale(0.9, 0.24),
		TextColor3 = Color3.fromRGB(150, 220, 255),
		FontFace = Font.new(FONT, Enum.FontWeight.Medium),
		Text = "",
	})

	-- Marcador arriba, solo si estás en la cola o jugando.
	local bar = label(gui, "TowerStatus", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 104),
		Size = UDim2.fromOffset(520, 36),
		BackgroundTransparency = 0.2,
		BackgroundColor3 = Color3.fromRGB(70, 35, 110),
		Visible = false,
		Text = "",
	})
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 10)
	barCorner.Parent = bar

	-- Aviso del Chaos Engine debajo del marcador: evento que se acerca o eventos en marcha.
	local chaos = label(gui, "ChaosBanner", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 146),
		Size = UDim2.fromOffset(420, 30),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = Color3.fromRGB(190, 70, 20),
		Visible = false,
		Text = "",
	})
	local chaosCorner = Instance.new("UICorner")
	chaosCorner.CornerRadius = UDim.new(0, 10)
	chaosCorner.Parent = chaos

	local function update()
		local phase = state:GetAttribute("Phase")
		local queued, needed = number(state:GetAttribute("Queued")), number(state:GetAttribute("Needed"))
		local countdown = number(state:GetAttribute("Countdown"))
		local alive = number(state:GetAttribute("Alive"))
		local inQueue = player:GetAttribute("TowerQueued") == true
		local inRound = player:GetAttribute("InTowerRound") == true

		if phase == "ronda" then
			sign.Text = `Ronda en marcha · {alive} en pie · {queued} en cola`
		elseif phase == "resultados" then
			sign.Text = `Ronda terminada · {queued} en cola`
		elseif phase == "cuenta" then
			sign.Text = `Empieza en {countdown} s · {queued} en cola`
		else
			sign.Text = `{queued}/{needed} en la cola · pulsa para unirte`
		end

		local best = number(player:GetAttribute("TowerBest"))
		myStats.Text = string.format(
			"Tus victorias: %d · racha %d · récord %d:%02d",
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
		local warning = state:GetAttribute("ChaosWarning")
		local active = state:GetAttribute("ChaosActive")
		if inRound and type(warning) == "string" and warning ~= "" then
			chaos.Text = `⚠ ¡Se acerca: {warning}!`
			chaos.Visible = true
		elseif inRound and type(active) == "string" and active ~= "" then
			chaos.Text = `⚡ {active}`
			chaos.Visible = true
		else
			chaos.Visible = false
		end
		if inRound then
			local lavaIn = number(state:GetAttribute("LavaIn"))
			local lava = if lavaIn > 0 then `lava en {lavaIn} s` else "¡la lava sube!"
			local itemIn = number(state:GetAttribute("ItemIn"))
			local timeLeft = number(state:GetAttribute("TimeLeft"))
			local level = state:GetAttribute("Difficulty")
			local levelText = if type(level) == "string" then `{level} · ` else ""
			bar.Text = `{levelText}{alive} en pie · objeto en {itemIn} s · {lava} · quedan {timeLeft} s`
		elseif inQueue then
			bar.Text = if phase == "cuenta"
				then `Torres del Caos: empieza en {countdown} s`
				elseif
					phase == "ronda" or phase == "resultados"
				then "Torres del Caos: hay una ronda en marcha, entras en la siguiente"
				else `Torres del Caos: esperando jugadores ({queued}/{needed})`
		end
	end

	state.AttributeChanged:Connect(update)
	player:GetAttributeChangedSignal("TowerQueued"):Connect(update)
	player:GetAttributeChangedSignal("InTowerRound"):Connect(update)
	player:GetAttributeChangedSignal("TowerWins"):Connect(update)
	player:GetAttributeChangedSignal("TowerStreak"):Connect(update)
	player:GetAttributeChangedSignal("TowerBest"):Connect(update)
	promptPoint.ChildAdded:Connect(update) -- el aviso lo crea el servidor y puede llegar después
	update()
end

return TowerClient
