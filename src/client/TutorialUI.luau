--!strict
-- TutorialUI: la guía de los primeros minutos en pantalla.
--   · Panel "OBJETIVO n/5" a la izquierda con el paso actual, una pista y su progreso.
--   · Indica adónde ir: hace brillar el botón que hay que pulsar, o traza un rayo desde el personaje
--     hasta la entrada de Torres del Caos con una flecha que bota encima.
--   · Celebra cada paso completado con el premio que ha pagado el servidor.
-- El servidor decide el paso (atributo TutorialStep) y paga; aquí solo se muestra.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Format = require(ReplicatedStorage.Shared.Format)
local Tutorial = require(ReplicatedStorage.Shared.Tutorial)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local TutorialUI = {}

local CONFIRM_SECONDS = 3
local BUTTON_FOR_TARGET: { [string]: string } = { upgrade = "BuyUpgradeButton", pets = "PetsButton" }

local function snapshotFromClient(): Tutorial.Snapshot
	local stats = player:FindFirstChild("leaderstats")
	local function stat(name: string): number
		local value = stats and stats:FindFirstChild(name) :: IntValue?
		return if value then value.Value else 0
	end
	return {
		upgrades = stat("Upgrades"),
		rebirths = stat("Rebirths"),
		rounds = 0,
		hatched = 0,
		queued = player:GetAttribute("TowerQueued") == true,
	}
end

function TutorialUI.start(gui: ScreenGui)
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local completedRemote = remotes:WaitForChild("TutorialStep") :: RemoteEvent
	local skipRemote = remotes:WaitForChild("TutorialSkip") :: RemoteEvent
	local actions = gui:WaitForChild("Actions")

	-- ----- Panel -----
	local panel = Theme.panel(gui, {
		Name = "TutorialPanel",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.45, 0),
		Size = UDim2.fromOffset(300, 132),
		Visible = false,
	})
	Theme.padding(panel, 10)
	local header = Theme.label(panel, {
		Name = "Header",
		Size = UDim2.new(1, -70, 0, 16),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.yellow,
		Text = "🎯 OBJETIVO",
	}, 14)
	local skip = Theme.new("TextButton", {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(64, 18),
		BackgroundTransparency = 1,
		Text = "Saltar",
		TextScaled = true,
		TextColor3 = Theme.colors.muted,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
	}, panel)
	Theme.new("UITextSizeConstraint", { MaxTextSize = 13 }, skip)
	local badge = Theme.badge(panel, "🎯", Theme.colors.orange, 46, { Position = UDim2.fromOffset(0, 24) })
	local title = Theme.title(panel, {
		Name = "Title",
		Position = UDim2.fromOffset(56, 22),
		Size = UDim2.new(1, -56, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
	}, 22)
	local hint = Theme.label(panel, {
		Name = "Hint",
		Position = UDim2.fromOffset(56, 50),
		Size = UDim2.new(1, -56, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		TextColor3 = Theme.colors.muted,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
	}, 14)
	local track = Theme.new("Frame", {
		Name = "ProgressTrack",
		Position = UDim2.new(0, 0, 1, -14),
		Size = UDim2.new(1, -90, 0, 10),
		BackgroundColor3 = Theme.colors.dark,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, panel)
	Theme.corner(track, 5)
	local fill = Theme.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, track)
	Theme.corner(fill, 5)
	Theme.gradient(fill, Theme.colors.yellow, Theme.colors.orange, 0)
	local reward = Theme.label(panel, {
		Name = "Reward",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(84, 18),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Theme.colors.gold,
		Text = "🎁 Premio",
	}, 14)

	-- ----- Guía: botón que brilla -----
	local glowStroke: UIStroke? = nil
	local glowArrow: TextLabel? = nil
	local function clearGlow()
		if glowStroke then
			glowStroke:Destroy()
			glowStroke = nil
		end
		if glowArrow then
			glowArrow:Destroy()
			glowArrow = nil
		end
	end
	local function glowButton(name: string)
		local button = actions:FindFirstChild(name) :: GuiObject?
		if button == nil then
			return
		end
		glowStroke = Theme.new("UIStroke", {
			Name = "TutorialGlow",
			Color = Theme.colors.yellow,
			Thickness = 3,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, button)
		glowArrow = Theme.title(button, {
			Name = "TutorialArrow",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 0, -6),
			Size = UDim2.fromOffset(56, 48),
			Text = "⬇",
			TextColor3 = Theme.colors.yellow,
			ZIndex = 5,
		}, 34)
	end

	-- ----- Guía: rayo hasta la entrada del minijuego -----
	local lobby = Workspace:WaitForChild("TowerLobby")
	local promptPoint = lobby:WaitForChild("Pad"):WaitForChild("PromptPoint") :: Attachment
	local beam: Beam? = nil
	local fromAttachment: Attachment? = nil
	local padArrow: BillboardGui? = nil
	local function clearPath()
		if beam then
			beam:Destroy()
			beam = nil
		end
		if fromAttachment then
			fromAttachment:Destroy()
			fromAttachment = nil
		end
		if padArrow then
			padArrow:Destroy()
			padArrow = nil
		end
	end
	local function showPath()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root == nil then
			return
		end
		fromAttachment = Theme.new("Attachment", { Name = "TutorialFrom", Position = Vector3.new(0, -2.5, 0) }, root)
		beam = Theme.new("Beam", {
			Name = "TutorialPath",
			Attachment0 = fromAttachment,
			Attachment1 = promptPoint,
			Color = ColorSequence.new(Theme.colors.yellow, Theme.colors.purple),
			Transparency = NumberSequence.new(0.15, 0.35),
			LightEmission = 1,
			FaceCamera = true,
			Width0 = 1.2,
			Width1 = 1.2,
			Segments = 20,
			CurveSize0 = 6,
			CurveSize1 = -6,
		}, root)
		local board = Theme.new("BillboardGui", {
			Name = "TutorialPadArrow",
			Size = UDim2.fromOffset(80, 80),
			StudsOffset = Vector3.new(0, 4, 0), -- por debajo del cartel de la entrada
			AlwaysOnTop = true,
			LightInfluence = 0,
			Adornee = promptPoint,
		}, gui)
		Theme.title(board, {
			Size = UDim2.fromScale(1, 1),
			Text = "⬇",
			TextColor3 = Theme.colors.yellow,
		}, 80)
		padArrow = board
	end

	-- ----- Mostrar el paso actual -----
	local shownStep = 0
	local function currentStep(): number
		local value = player:GetAttribute("TutorialStep")
		return if type(value) == "number" then value else Tutorial.DONE
	end

	local function refreshGuide()
		clearGlow()
		clearPath()
		local step = Tutorial.step(currentStep())
		if step == nil then
			return
		end
		if step.target == "pad" then
			-- En la cola o jugando ya está donde tiene que estar.
			if player:GetAttribute("InTowerRound") ~= true and player:GetAttribute("TowerQueued") ~= true then
				showPath()
			end
		else
			glowButton(BUTTON_FOR_TARGET[step.target])
		end
	end

	local function refreshProgress()
		local step = Tutorial.step(currentStep())
		if step and step.progress then
			local current, goal = step.progress(snapshotFromClient())
			track.Visible = true
			Theme.tween(fill, 0.25, { Size = UDim2.fromScale(math.clamp(current / goal, 0, 1), 1) })
		else
			track.Visible = false
		end
	end

	local function refresh()
		local index = currentStep()
		local step = Tutorial.step(index)
		panel.Visible = step ~= nil
		if step == nil then
			clearGlow()
			clearPath()
			return
		end
		header.Text = `🎯 OBJETIVO {index}/{#Tutorial.STEPS}`
		title.Text = step.title
		hint.Text = step.hint
		local glyph = badge:FindFirstChild("Glyph") :: TextLabel?
		if glyph then
			glyph.Text = step.icon
		end
		reward.Text = "🎁 Premio"
		refreshProgress()
		refreshGuide()
		if index ~= shownStep then
			if shownStep ~= 0 then
				Theme.pop(panel, 1.08)
			end
			shownStep = index
		end
	end

	-- ----- Saltar (doble pulsación) -----
	local confirmUntil = 0
	skip.Activated:Connect(function()
		local now = os.clock()
		if now < confirmUntil then
			skipRemote:FireServer()
			Sfx.play("click")
			return
		end
		confirmUntil = now + CONFIRM_SECONDS
		skip.Text = "¿Seguro?"
		skip.TextColor3 = Theme.colors.orange
		task.delay(CONFIRM_SECONDS, function()
			if os.clock() >= confirmUntil then
				skip.Text = "Saltar"
				skip.TextColor3 = Theme.colors.muted
			end
		end)
	end)

	-- ----- Paso completado (lo manda el servidor con el premio ya pagado) -----
	-- Varios pasos pueden completarse a la vez: se celebran de uno en uno para que no se pisen.
	local CELEBRATION_SECONDS = 2.2
	local celebrations: { any } = {}
	local celebrating = false
	local function celebrate(info: any)
		local paid = if type(info.reward) == "number" then info.reward else 0
		local stepTitle = if type(info.title) == "string" then info.title else ""
		if info.finished == true then
			Effects.bigText(
				"¡TUTORIAL COMPLETADO!",
				Theme.colors.gold,
				`+{Format.number(paid)} monedas · ¡a por la Torre!`
			)
			Effects.confetti()
			Sfx.play("victory")
		else
			Effects.bigText(
				"¡OBJETIVO CUMPLIDO!",
				Theme.colors.yellow,
				`{stepTitle} · +{Format.number(paid)} monedas`
			)
			Sfx.play("legendary", 0.6)
		end
		if panel.Visible then
			Effects.burstUI(Effects.centerOf(panel), Theme.colors.yellow, 18)
		end
	end
	completedRemote.OnClientEvent:Connect(function(info: any)
		if type(info) ~= "table" then
			return
		end
		table.insert(celebrations, info)
		if celebrating then
			return
		end
		celebrating = true
		task.spawn(function()
			while #celebrations > 0 do
				celebrate(table.remove(celebrations, 1))
				task.wait(CELEBRATION_SECONDS)
			end
			celebrating = false
		end)
	end)

	player:GetAttributeChangedSignal("TutorialStep"):Connect(refresh)
	player:GetAttributeChangedSignal("TowerQueued"):Connect(refreshGuide)
	player:GetAttributeChangedSignal("InTowerRound"):Connect(refreshGuide)
	player.CharacterAdded:Connect(function()
		task.defer(refreshGuide)
	end)
	task.spawn(function()
		local stats = player:WaitForChild("leaderstats")
		local upgrades = stats:WaitForChild("Upgrades") :: IntValue
		upgrades.Changed:Connect(refreshProgress)
		refreshProgress()
	end)

	-- La flecha encima del botón bota suavemente.
	RunService.PreRender:Connect(function()
		if glowArrow then
			glowArrow.Position = UDim2.new(0.5, 0, 0, -6 - math.abs(math.sin(os.clock() * 4)) * 8)
		end
		if glowStroke then
			glowStroke.Transparency = 0.2 + math.sin(os.clock() * 5) * 0.2
		end
	end)

	refresh()
end

return TutorialUI
