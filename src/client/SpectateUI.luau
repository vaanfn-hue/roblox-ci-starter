--!strict
-- SpectateUI: lo que haces cuando no estás en pie en una ronda de Torres del Caos.
--   · Botón ⚔️ JUGAR: te pone en la cola desde cualquier sitio (y te saca si lo vuelves a pulsar).
--     Es el grande de la barra; mientras miras la ronda, sale otro igual a la derecha.
--   · Botón 👁 VER RONDA: la cámara sigue a quien queda en pie; ◀ ▶ cambian de jugador. Moverte la cierra.
--   · Fantasma: al caer pasas solo a ver la ronda y, antes de cada evento, votas cuál sale.
-- Solo pide cosas: la cola y los votos los valida el servidor (RoundService y ChaosEngine).
-- El atributo local "Spectating" avisa al resto de la interfaz (marcador, anuncios y acciones).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ChaosEvents = require(ReplicatedStorage.Shared.ChaosEvents)
local GhostVote = require(ReplicatedStorage.Shared.GhostVote)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local SpectateUI = {}

local AUTO_DELAY = 2.2 -- al caer: lo que se ve el cartel de "¡ELIMINADO!" antes de pasar a mirar
local MOVE_GRACE = 1.2 -- al empezar a mirar, moverse no cierra la cámara durante este rato

type Target = { name: string, humanoid: Humanoid }

local function humanoidOf(model: Instance?): Humanoid?
	return if model then model:FindFirstChildOfClass("Humanoid") else nil
end

-- Quién sigue en pie: jugadores y bots, siempre en el mismo orden.
local function targets(): { Target }
	local list: { Target } = {}
	for _, other in Players:GetPlayers() do
		local humanoid = humanoidOf(other.Character)
		if other ~= player and humanoid and other:GetAttribute("InTowerRound") == true then
			local crown = if other:GetAttribute("TowerKing") == true then "👑 " else ""
			table.insert(list, { name = crown .. other.DisplayName, humanoid = humanoid })
		end
	end
	local arena = Workspace:FindFirstChild("TowerArena")
	if arena then
		for _, child in arena:GetChildren() do
			local humanoid = if string.sub(child.Name, 1, 4) == "Bot_" then humanoidOf(child) else nil
			if humanoid then
				table.insert(list, { name = `🤖 {string.sub(child.Name, 5)}`, humanoid = humanoid })
			end
		end
	end
	return list
end

-- El botón grande de la barra de abajo (lo crea init.client).
export type PlayUi = { button: TextButton, badge: Frame, title: TextLabel, detail: TextLabel }

-- Devuelve la función que entra o sale de la cola, para el botón y su tecla.
function SpectateUI.start(gui: ScreenGui, play: PlayUi): () -> ()
	local state = ReplicatedStorage:WaitForChild("TowerGame") :: Folder
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local voteRemote = remotes:WaitForChild("GhostVote") :: RemoteEvent
	local queueRemote = remotes:WaitForChild("TowerQueue") :: RemoteEvent

	-- ===== Botones de la derecha =====
	local dock = Theme.new("Frame", {
		Name = "TowerDock",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 0),
		Size = UDim2.fromOffset(190, 116),
		BackgroundTransparency = 1,
	}, gui) :: Frame
	Theme.new("UIListLayout", {
		Padding = UDim.new(0, 10),
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, dock)
	local playButton = Theme.button(dock, Theme.colors.orange, {
		Name = "Play",
		LayoutOrder = 1,
		Size = UDim2.fromOffset(190, 56),
		Text = "⚔️ JUGAR",
	})
	local watchButton = Theme.button(dock, Theme.colors.purple, {
		Name = "Watch",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(190, 46),
		Text = "👁 VER RONDA",
		Visible = false,
	})

	-- ===== Barra del espectador (abajo) =====
	local panel = Theme.panel(gui, {
		Name = "SpectateBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(520, 92),
		Visible = false,
	})
	local header = Theme.label(panel, {
		Name = "Header",
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 18),
		TextColor3 = Theme.colors.muted,
	}, 16)
	local function arrow(name: string, text: string, x: number): TextButton
		return Theme.button(panel, Theme.colors.blue, {
			Name = name,
			Position = UDim2.fromOffset(x, 34),
			Size = UDim2.fromOffset(52, 46),
			Text = text,
		})
	end
	local previous = arrow("Previous", "◀", 12)
	local following = arrow("Next", "▶", 316)
	local nameText = Theme.title(panel, {
		Name = "Target",
		Position = UDim2.fromOffset(72, 34),
		Size = UDim2.fromOffset(236, 46),
	}, 30)
	local leave = Theme.button(panel, Theme.colors.purple, {
		Name = "Leave",
		Position = UDim2.fromOffset(380, 34),
		Size = UDim2.fromOffset(128, 46),
		Text = "Ir a la plaza",
	})

	-- ===== Votación =====
	local ballot = Theme.panel(gui, {
		Name = "GhostBallot",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(620, 178),
		Visible = false,
	})
	Theme.pinBelowHud(ballot, gui, 128)
	local ballotTitle = Theme.title(ballot, {
		Name = "Title",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 30),
	}, 26)
	type Card = { button: TextButton, icon: TextLabel, name: TextLabel, votes: TextLabel, stroke: UIStroke? }
	local cards: { Card } = {}
	local myVote: number? = nil
	for index = 1, GhostVote.OPTIONS do
		local button = Theme.button(ballot, Theme.colors.purple, {
			Name = `Option{index}`,
			Position = UDim2.fromOffset(12 + (index - 1) * 202, 46),
			Size = UDim2.fromOffset(192, 120),
		})
		local function text(name: string, y: number, height: number, size: number): TextLabel
			return Theme.label(button, {
				Name = name,
				Position = UDim2.fromOffset(8, y),
				Size = UDim2.new(1, -16, 0, height),
				ZIndex = button.ZIndex + 1,
			}, size)
		end
		cards[index] = {
			button = button,
			icon = text("Icon", 6, 44, 40),
			name = text("EventName", 52, 26, 20),
			votes = text("Votes", 82, 24, 18),
			stroke = button:FindFirstChildOfClass("UIStroke"),
		}
		button.Activated:Connect(function()
			myVote = index
			voteRemote:FireServer(index)
			Sfx.play("click")
			Theme.pop(button, 0.12)
		end)
	end

	local update: () -> ()

	-- ===== Cámara =====
	local spectating = false
	local startedAt = 0
	local index = 1
	local current: Target? = nil

	local function follow(step: number)
		local list = targets()
		if #list == 0 then
			current = nil
			return
		end
		if step == 0 and current then
			-- Mismo objetivo aunque la lista haya cambiado.
			for i, target in list do
				if target.humanoid == current.humanoid then
					index = i
				end
			end
		end
		index = (index - 1 + step) % #list + 1
		current = list[index]
		local target = list[index]
		nameText.Text = target.name
		local camera = Workspace.CurrentCamera
		if camera and camera.CameraSubject ~= target.humanoid then
			camera.CameraSubject = target.humanoid
		end
	end

	local function stop()
		if not spectating then
			return
		end
		spectating = false
		current = nil
		player:SetAttribute("Spectating", nil)
		local humanoid = humanoidOf(player.Character)
		local camera = Workspace.CurrentCamera
		if camera and humanoid then
			camera.CameraSubject = humanoid
		end
		update()
	end

	local function start()
		if spectating or player:GetAttribute("InTowerRound") == true or #targets() == 0 then
			return
		end
		spectating = true
		startedAt = os.clock()
		index = 1
		player:SetAttribute("Spectating", true)
		follow(0)
		Sfx.play("whoosh", 0.6)
		update()
	end

	update = function()
		local phase = state:GetAttribute("Phase")
		local inRound = player:GetAttribute("InTowerRound") == true
		local queued = player:GetAttribute("TowerQueued") == true
		local ghost = player:GetAttribute("TowerGhost") == true
		dock.Visible = not inRound
		watchButton.Visible = phase == "ronda" and not spectating
		-- En la plaza se juega con el botón grande; mirando la ronda la barra no está y sale este.
		playButton.Visible = spectating
		playButton.Text = if queued then "✖ SALIR DE LA COLA" else "⚔️ JUGAR"
		local accent = if queued then Theme.colors.red else Theme.colors.orange
		Theme.setAccent(playButton, accent)
		Theme.setAccent(play.button, accent)
		play.title.Text = if queued then "SALIR" else "JUGAR"
		local glyph = play.badge:FindFirstChild("Glyph") :: ImageLabel?
		if glyph then
			glyph.Image = if queued then Theme.icons.close else Theme.icons.play
		end
		local countdown = state:GetAttribute("Countdown")
		local detail = "Torres del Caos"
		if queued and phase == "cuenta" and type(countdown) == "number" then
			detail = `Empieza en {countdown} s`
		elseif queued then
			detail = "Estás en la cola"
		elseif phase == "ronda" then
			detail = "Entras en la siguiente"
		end
		play.detail.Text = detail
		panel.Visible = spectating
		header.Text = if ghost
			then "👻 ERES UN FANTASMA · vota el caos que les cae a los demás"
			else "👁 VIENDO LA RONDA · muévete para volver"

		local raw = state:GetAttribute("GhostBallot")
		local options = if type(raw) == "string" and raw ~= "" then string.split(raw, "|") else {}
		local open = ghost and #options > 0
		if open and not ballot.Visible then
			myVote = nil
			local scale = Theme.scaleOf(ballot)
			scale.Scale = 0.6
			Theme.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
			Sfx.play("warning", 0.7, 1.3)
		end
		ballot.Visible = open
		if not open then
			return
		end
		local left = state:GetAttribute("GhostLeft")
		ballotTitle.Text = `👻 ¡ELIGE EL CAOS! · {if type(left) == "number" then left else 0} s`
		local rawVotes = state:GetAttribute("GhostVotes")
		local votes = if type(rawVotes) == "string" then string.split(rawVotes, "|") else {}
		for i, card in cards do
			local event = if options[i] then ChaosEvents.get(options[i]) else nil
			card.button.Visible = event ~= nil
			if event then
				card.icon.Text = event.icon
				card.name.Text = event.name
				local count = tonumber(votes[i]) or 0
				card.votes.Text = if count == 1 then "1 voto" else `{count} votos`
				if card.stroke then
					card.stroke.Color = if myVote == i then Theme.colors.gold else Theme.colors.dark
				end
			end
		end
	end

	local function togglePlay()
		Sfx.play("click")
		queueRemote:FireServer()
	end
	playButton.Activated:Connect(togglePlay)
	watchButton.Activated:Connect(start)
	leave.Activated:Connect(stop)
	previous.Activated:Connect(function()
		follow(-1)
	end)
	following.Activated:Connect(function()
		follow(1)
	end)

	state.AttributeChanged:Connect(update)
	for _, name in { "InTowerRound", "TowerQueued" } do
		player:GetAttributeChangedSignal(name):Connect(function()
			if player:GetAttribute("InTowerRound") == true then
				stop()
			end
			update()
		end)
	end
	player:GetAttributeChangedSignal("TowerGhost"):Connect(function()
		if player:GetAttribute("TowerGhost") == true then
			task.delay(AUTO_DELAY, function()
				if player:GetAttribute("TowerGhost") == true and state:GetAttribute("Phase") == "ronda" then
					start()
				end
			end)
		end
		update()
	end)
	player.CharacterAdded:Connect(stop)

	-- Mientras se mira: si el seguido cae, pasa al siguiente; si te mueves o acaba la ronda, vuelves.
	RunService.Heartbeat:Connect(function()
		if not spectating then
			return
		end
		local humanoid = humanoidOf(player.Character)
		local moved = humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1
		if state:GetAttribute("Phase") ~= "ronda" or (moved and os.clock() - startedAt > MOVE_GRACE) then
			stop()
			return
		end
		local target = current
		local owner = if target then Players:GetPlayerFromCharacter(target.humanoid.Parent) else nil
		local gone = target == nil
			or target.humanoid.Parent == nil
			or not target.humanoid:IsDescendantOf(Workspace)
			or (owner ~= nil and owner:GetAttribute("InTowerRound") ~= true)
		if gone then
			current = nil
			follow(0)
			if current == nil then
				stop()
			end
		end
	end)

	-- Duelo final: cartel para quien juega y para quien mira.
	state:GetAttributeChangedSignal("Duel"):Connect(function()
		local watching = spectating or player:GetAttribute("InTowerRound") == true
		if state:GetAttribute("Duel") == true and watching then
			Effects.bigText("⚔️ DUELO FINAL", Theme.colors.red, "El peligro ya no para de subir: solo puede quedar uno")
			Effects.flash(Theme.colors.red, 0.4, 0.7)
			Effects.shake(0.6, 0.7)
			Sfx.play("legendary")
		end
	end)
	update()
	return togglePlay
end

return SpectateUI
