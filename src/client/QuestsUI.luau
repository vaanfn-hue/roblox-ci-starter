--!strict
-- QuestsUI: misiones diarias.
--   · Botón 📜 en el marcador de arriba (con cuántas llevas hechas) que abre el panel.
--   · Tablón en la plaza (lo crea cada cliente con SUS misiones) con aviso para abrir el panel.
-- Todo lo decide el servidor (QuestService) y llega en el atributo "Quests" (JSON); aquí solo se muestra.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LobbyLayout = require(ReplicatedStorage.Shared.LobbyLayout)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local QuestsUI = {}

-- Al fondo del campamento, mirando a la plaza.
local BOARD_POSITION = LobbyLayout.QUEST_BOARD
local ROW_H = 74

type QuestView = { icon: string, text: string, target: number, progress: number, done: boolean }
type View = { day: number, quests: { QuestView }, streak: number, chest: boolean }

local function readView(): View?
	local raw = player:GetAttribute("Quests")
	if type(raw) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(decoded) ~= "table" or type(decoded.quests) ~= "table" then
		return nil
	end
	return decoded :: View
end

local function countDone(view: View): number
	local done = 0
	for _, quest in view.quests do
		if quest.done then
			done += 1
		end
	end
	return done
end

local function timeLeft(): string
	local seconds = 86400 - os.time() % 86400
	local hours = math.floor(seconds / 3600)
	local minutes = math.floor(seconds % 3600 / 60)
	return if hours > 0 then `{hours} h {minutes} min` else `{minutes} min`
end

-- Una fila: icono, texto, barra de progreso y número.
type Row = { frame: Frame, badge: Frame, text: TextLabel, fill: Frame, count: TextLabel }

local function makeRow(parent: Instance, order: number, zIndex: number): Row
	local frame = Theme.panel(parent, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, ROW_H),
		BackgroundTransparency = 0.25,
		ZIndex = zIndex,
	})
	local badge = Theme.badge(frame, "📜", Theme.colors.disabled, 50, {
		Position = UDim2.fromOffset(10, 12),
		ZIndex = zIndex + 1,
	})
	local text = Theme.title(frame, {
		Position = UDim2.fromOffset(72, 8),
		Size = UDim2.new(1, -150, 0, 28),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = zIndex + 1,
	}, 20)
	local track = Theme.new("Frame", {
		Position = UDim2.fromOffset(72, 44),
		Size = UDim2.new(1, -150, 0, 16),
		BackgroundColor3 = Color3.fromRGB(20, 14, 30),
		BorderSizePixel = 0,
		ZIndex = zIndex + 1,
	}, frame)
	Theme.corner(track, 8)
	local fill = Theme.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = zIndex + 2,
	}, track)
	Theme.corner(fill, 8)
	Theme.gradient(fill, Theme.colors.yellow, Theme.colors.orange, 90)
	local count = Theme.title(frame, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(66, 30),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = zIndex + 1,
	}, 20)
	return { frame = frame, badge = badge, text = text, fill = fill, count = count }
end

local function paintRow(row: Row, quest: QuestView?)
	row.frame.Visible = quest ~= nil
	if quest == nil then
		return
	end
	local glyph = row.badge:FindFirstChild("Glyph")
	if glyph and glyph:IsA("TextLabel") then
		glyph.Text = quest.icon
	end
	local color = if quest.done then Theme.colors.green else Theme.colors.orange
	local gradient = row.badge:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.35), color:Lerp(Color3.new(0, 0, 0), 0.35))
	end
	local edge = row.frame:FindFirstChildOfClass("UIStroke")
	if edge then
		edge.Color = if quest.done then Theme.colors.green else Theme.colors.panelLight
	end
	row.text.Text = quest.text
	local ratio = math.clamp(quest.progress / math.max(quest.target, 1), 0, 1)
	row.fill.Size = UDim2.fromScale(ratio, 1)
	row.count.Text = if quest.done then "✓" else `{quest.progress}/{quest.target}`
	row.count.TextColor3 = if quest.done then Theme.colors.green else Theme.colors.text
end

-- Tablón de la plaza: piedra con un SurfaceGui que enseña tus misiones.
local function buildBoard(openPanel: () -> ()): (View?) -> ()
	local model = Instance.new("Model")
	model.Name = "QuestBoard"
	local facing = CFrame.lookAt(BOARD_POSITION, Vector3.new(0, BOARD_POSITION.Y, 0))
	local function part(name: string, size: Vector3, offset: CFrame, props: { [string]: any }): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = true
		p.Size = size
		p.CFrame = facing * offset
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		for key, value in props do
			(p :: any)[key] = value
		end
		p.Parent = model
		return p
	end
	local stone = Color3.fromRGB(58, 46, 56)
	local rock = { Material = Enum.Material.Basalt, Color = stone }
	part("PostLeft", Vector3.new(1.4, 12, 1.4), CFrame.new(-6.4, 6, 0), rock)
	part("PostRight", Vector3.new(1.4, 12, 1.4), CFrame.new(6.4, 6, 0), rock)
	local board = part("Board", Vector3.new(12, 8, 0.6), CFrame.new(0, 7, 0), {
		Material = Enum.Material.Slate,
		Color = Color3.fromRGB(40, 30, 42),
	})
	part("Roof", Vector3.new(14.5, 0.8, 2.6), CFrame.new(0, 12.3, 0), {
		Material = Enum.Material.Basalt,
		Color = stone,
	})
	local glow = part("Trim", Vector3.new(12.4, 0.3, 0.7), CFrame.new(0, 2.9, 0), {
		Material = Enum.Material.Neon,
		Color = Theme.colors.orange,
		CanCollide = false,
	})
	local light = Instance.new("PointLight")
	light.Color = Theme.colors.orange
	light.Range = 14
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = glow

	local gui = Instance.new("SurfaceGui")
	gui.Name = "QuestBoardGui"
	gui.Face = Enum.NormalId.Front
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Adornee = board
	gui.Parent = board
	local root = Theme.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)
	Theme.padding(root, 24)
	local header = Theme.title(root, {
		Size = UDim2.new(1, 0, 0, 60),
		Text = "📜 MISIONES DEL DÍA",
		TextColor3 = Theme.colors.yellow,
	}, 56)
	header.TextXAlignment = Enum.TextXAlignment.Center
	local sub = Theme.label(root, {
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.new(1, 0, 0, 34),
		TextColor3 = Theme.colors.muted,
	}, 30)
	local list = Theme.new("Frame", {
		Position = UDim2.fromOffset(0, 104),
		Size = UDim2.new(1, 0, 1, -104),
		BackgroundTransparency = 1,
	}, root)
	Theme.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	local lines: { TextLabel } = {}
	for i = 1, 3 do
		lines[i] = Theme.title(list, { LayoutOrder = i, Size = UDim2.new(1, 0, 0, 64) }, 44)
		lines[i].TextXAlignment = Enum.TextXAlignment.Left
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Ver misiones"
	prompt.ObjectText = "Tablón"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = board
	prompt.Triggered:Connect(openPanel)

	model.PrimaryPart = board
	model.Parent = Workspace

	return function(view: View?)
		if view == nil then
			sub.Text = "Cargando…"
			return
		end
		sub.Text = `{countDone(view)}/{#view.quests} hechas · nuevas en {timeLeft()}`
		for i, line in lines do
			local quest = view.quests[i]
			if quest then
				local pending = `{quest.icon} {quest.text}  {quest.progress}/{quest.target}`
				line.Text = if quest.done then `✅ {quest.text}` else pending
				line.TextColor3 = if quest.done then Theme.colors.green else Theme.colors.text
			else
				line.Text = ""
			end
		end
	end
end

function QuestsUI.start(gui: ScreenGui, hud: Frame)
	local open = Theme.button(hud, Theme.colors.orange, {
		Name = "Quests",
		LayoutOrder = 10,
		Size = UDim2.fromOffset(52, 58),
		Text = "📜",
	})
	-- Contador de misiones hechas, como una insignia en la esquina del botón.
	local pip = Theme.label(open, {
		Name = "Pip",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 4, 1, 4),
		Size = UDim2.fromOffset(30, 20),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.colors.red,
		ZIndex = open.ZIndex + 2,
	}, 14)
	Theme.corner(pip, 10)

	local panel = Theme.panel(gui, {
		Name = "QuestsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(520, 120 + 3 * (ROW_H + 10) + 70),
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.orange
	border.Transparency = 0.15
	Theme.padding(panel, 14)
	Theme.badge(panel, "📜", Theme.colors.orange, 40, { ZIndex = 9 })
	Theme.title(panel, {
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -110, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Misiones del día",
		ZIndex = 9,
	}, 30)
	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(40, 40),
		Text = "X",
		ZIndex = 9,
	})
	local summary = Theme.label(panel, {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.muted,
		ZIndex = 9,
	}, 18)
	local list = Theme.new("Frame", {
		Position = UDim2.fromOffset(0, 82),
		Size = UDim2.new(1, 0, 0, 3 * (ROW_H + 10)),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	local rows: { Row } = {}
	for i = 1, 3 do
		rows[i] = makeRow(list, i, 9)
	end
	local chest = Theme.panel(panel, {
		Name = "Chest",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundTransparency = 0.25,
		ZIndex = 9,
	})
	local chestText = Theme.title(chest, {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -28, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 10,
	}, 20)

	local function setOpen(value: boolean)
		panel.Visible = value
	end
	local paintBoard = buildBoard(function()
		Sfx.play("click")
		setOpen(true)
	end)

	local lastDone = -1
	local function refresh()
		local view = readView()
		paintBoard(view)
		if view == nil then
			pip.Visible = false
			summary.Text = "Cargando misiones…"
			return
		end
		local done = countDone(view)
		pip.Text = `{done}/{#view.quests}`
		pip.Visible = true
		pip.BackgroundColor3 = if done == #view.quests then Theme.colors.green else Theme.colors.red
		local streak = if view.streak > 0 then ` · racha {view.streak} 🔥` else ""
		summary.Text = `{done}/{#view.quests} hechas · nuevas en {timeLeft()}{streak}`
		for i, row in rows do
			paintRow(row, view.quests[i])
		end
		if view.chest then
			chestText.Text = "🎁 Cofre del día cobrado · vuelve mañana para subir la racha"
			chestText.TextColor3 = Theme.colors.green
		else
			chestText.Text = "🎁 Completa las 3 misiones para abrir el cofre del día"
			chestText.TextColor3 = Theme.colors.yellow
		end
		if lastDone >= 0 and done > lastDone then
			Theme.pop(open, 0.35)
			Sfx.play("buy")
		end
		lastDone = done
	end

	open.Activated:Connect(function()
		Sfx.play("click")
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)
	player:GetAttributeChangedSignal("Quests"):Connect(refresh)
	refresh()
	-- La cuenta atrás del tablón y del panel se actualiza cada minuto.
	task.spawn(function()
		while true do
			task.wait(60)
			refresh()
		end
	end)
end

return QuestsUI
