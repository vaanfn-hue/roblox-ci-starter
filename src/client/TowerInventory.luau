--!strict
-- TowerInventory: el inventario de Torres del Caos, al pie de la pantalla durante la ronda.
-- Sustituye a la barra de herramientas de Roblox: una casilla por tipo de objeto, con su dibujo en
-- 3D, su nombre, los usos que quedan (sumando todos los que tengas de ese tipo) y su tecla.
--   · Tocar una casilla (o pulsar 1-9) lo equipa; otra vez, lo guarda.
--   · Al recibir un objeto, su icono salta al centro de la pantalla y vuela hasta su casilla.
--   · Si se gasta el objeto equipado y te queda otro igual, se equipa solo.
-- Los objetos siguen siendo Tools que da y valida el servidor (TowerItems): esto solo los enseña.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Effects = require(script.Parent.Effects)
local ItemModels = require(script.Parent.ItemModels)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)
local TowerRound = require(ReplicatedStorage.Shared.TowerRound)

local TowerInventory = {}

local player = Players.LocalPlayer

local SLOT_WIDTH = 92
local SLOT_HEIGHT = 104
local THUMB_SPACE = 600 -- lo que ocupan a los lados los controles táctiles

local COLORS = ItemModels.COLORS

-- Icono plano para la animación de "te ha tocado" (vuela hasta su casilla).
local GLYPHS: { [string]: string } = {
	bloques = "🧱",
	empujon = "👊",
	plataforma = "🟫",
	escudo = "🛡️",
	escalera = "🪜",
	bomba = "💣",
	arpon = "🔱",
	gancho = "⚓",
	cambiazo = "🔄",
	agujero = "🌌",
}

local KEYS = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
}

-- ===== Dibujos en 3D (ViewportFrame) =====

local function makeIcon(parent: GuiObject, itemId: string): ViewportFrame
	local viewport = Theme.new("ViewportFrame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		Size = UDim2.fromOffset(64, 64),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(160, 150, 175),
		LightColor = Color3.fromRGB(255, 245, 230),
		LightDirection = Vector3.new(-0.5, -1, -0.7),
		ZIndex = 12,
	}, parent) :: ViewportFrame
	local model = ItemModels.build(itemId, player:GetAttribute("ToolSkin"))
	local pose = ItemModels.pose(itemId)
	if itemId == "arpon" then
		-- Apuntando hacia abajo: arriba a la derecha el número de usos le tapaba la punta.
		model:ScaleTo(0.8)
		pose = CFrame.Angles(0, 0, math.rad(-80)) * pose
	end
	model:PivotTo(pose)
	model.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 1.6, 6.4), Vector3.new(0, 0, 0))
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	return viewport
end

-- ===== Inventario =====

type Slot = {
	itemId: string,
	frame: TextButton,
	uses: TextLabel,
	key: TextLabel,
	stroke: UIStroke,
}

function TowerInventory.start(gui: ScreenGui)
	local bar = Theme.new("Frame", {
		Name = "TowerInventory",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(0, SLOT_HEIGHT + 12),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 10,
	}, gui) :: Frame
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bar)

	local slots: { [string]: Slot } = {}
	local tools: { [Tool]: string } = {} -- herramientas de la ronda que tenemos -> id del objeto
	local order: { [string]: number } = {}
	for index, item in TowerRound.ITEMS do
		order[item.id] = index
	end

	local function character(): Model?
		return player.Character
	end

	local function humanoid(): Humanoid?
		local c = character()
		return if c then c:FindFirstChildOfClass("Humanoid") else nil
	end

	local function equippedTool(): Tool?
		local c = character()
		if c == nil then
			return nil
		end
		for _, child in c:GetChildren() do
			if child:IsA("Tool") and tools[child] then
				return child
			end
		end
		return nil
	end

	local function toolsOf(itemId: string): { Tool }
		local list = {}
		for tool, id in tools do
			if id == itemId and tool.Parent ~= nil then
				table.insert(list, tool)
			end
		end
		return list
	end

	-- Casillas visibles, en el orden de TowerRound.ITEMS (es el orden de las teclas 1-9).
	local function visibleSlots(): { Slot }
		local list = {}
		for _, slot in slots do
			table.insert(list, slot)
		end
		table.sort(list, function(a, b)
			return (order[a.itemId] or 99) < (order[b.itemId] or 99)
		end)
		return list
	end

	local refresh: () -> ()

	local function toggle(itemId: string)
		local h = humanoid()
		if h == nil then
			return
		end
		local current = equippedTool()
		Sfx.play("click")
		if current and tools[current] == itemId then
			h:UnequipTools()
		else
			local list = toolsOf(itemId)
			if #list > 0 then
				h:EquipTool(list[1])
			end
		end
	end

	local function newSlot(itemId: string): Slot
		local color = COLORS[itemId] or Theme.colors.orange
		local item = TowerRound.item(itemId)
		local frame = Theme.new("TextButton", {
			Name = `Slot_{itemId}`,
			LayoutOrder = order[itemId] or 99,
			Size = UDim2.fromOffset(SLOT_WIDTH, SLOT_HEIGHT),
			BackgroundColor3 = Theme.colors.card,
			BackgroundTransparency = 0.08,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 11,
		}, bar) :: TextButton
		Theme.corner(frame, 16)
		Theme.gradient(frame, color:Lerp(Theme.colors.card, 0.45), Theme.colors.panel)
		local stroke = Theme.stroke(frame, color, 2, 0.25)
		Theme.gloss(frame, 16, 0.12)
		makeIcon(frame, itemId)
		Theme.label(frame, {
			Name = "ItemName",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -8, 0, 20),
			Text = if item then item.name else itemId,
			ZIndex = 12,
		}, 17)
		local uses = Theme.label(frame, {
			Name = "Uses",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(34, 22),
			BackgroundTransparency = 0,
			BackgroundColor3 = color:Lerp(Theme.colors.dark, 0.25),
			Text = "x1",
			ZIndex = 13,
		}, 16)
		Theme.corner(uses, 11)
		local key = Theme.label(frame, {
			Name = "Key",
			Position = UDim2.fromOffset(5, 4),
			Size = UDim2.fromOffset(20, 20),
			BackgroundTransparency = 0.2,
			BackgroundColor3 = Theme.colors.dark,
			TextColor3 = Theme.colors.muted,
			Text = "1",
			ZIndex = 13,
		}, 14)
		Theme.corner(key, 6)
		frame.Activated:Connect(function()
			toggle(itemId)
		end)
		local slot = { itemId = itemId, frame = frame, uses = uses, key = key, stroke = stroke }
		slots[itemId] = slot
		Theme.pop(frame, 0.35)
		return slot
	end

	refresh = function()
		-- Una casilla por tipo de objeto que tengas; fuera las que se han gastado.
		local counts: { [string]: number } = {}
		for tool, itemId in tools do
			if tool.Parent == nil then
				tools[tool] = nil
			else
				local uses = tool:GetAttribute("Uses")
				counts[itemId] = (counts[itemId] or 0) + (if type(uses) == "number" then uses else 1)
			end
		end
		for itemId, slot in slots do
			if counts[itemId] == nil then
				slot.frame:Destroy()
				slots[itemId] = nil
			end
		end
		for itemId in counts do
			if slots[itemId] == nil then
				newSlot(itemId)
			end
		end
		local equipped = equippedTool()
		local equippedId = if equipped then tools[equipped] else nil
		for index, slot in visibleSlots() do
			slot.uses.Text = `x{counts[slot.itemId]}`
			slot.key.Text = tostring(index)
			local selected = slot.itemId == equippedId
			slot.stroke.Color = if selected then Theme.colors.yellow else COLORS[slot.itemId] or Theme.colors.orange
			slot.stroke.Thickness = if selected then 4 else 2
			slot.stroke.Transparency = if selected then 0 else 0.25
		end
		-- Muchos objetos en una pantalla estrecha: la fila se encoge para no meterse bajo los pulgares.
		local count = #visibleSlots()
		local width = count * (SLOT_WIDTH + 10)
		local touch = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		local auto = gui:FindFirstChild("AutoScale") :: UIScale?
		local free = gui.AbsoluteSize.X / (if auto then auto.Scale else 1) - (if touch then THUMB_SPACE else 40)
		Theme.scaleOf(bar).Scale = if width > 0 then math.clamp(free / width, 0.5, 1) else 1
	end

	-- "¡Te ha tocado!": el icono salta en el centro y vuela hasta su casilla.
	local function announce(itemId: string)
		local pops = player.PlayerGui:FindFirstChild("ChaosPops") :: ScreenGui?
		if pops == nil then
			return
		end
		local size = pops.AbsoluteSize
		local center = Vector2.new(size.X / 2, size.Y * 0.55)
		local color = COLORS[itemId] or Theme.colors.yellow
		local badge = Theme.badge(pops, GLYPHS[itemId] or "🎁", color, 84, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(center.X, center.Y),
			ZIndex = 16,
		})
		Theme.pop(badge, 0.5)
		Sfx.play("pickup")
		-- Objeto especial: cartel grande con su rareza.
		local item = TowerRound.item(itemId)
		local rarity = if item and item.rarity then Theme.rarity[item.rarity] else nil
		if item and rarity then
			Effects.bigText(`{GLYPHS[itemId] or ""} {string.upper(item.name)}`, rarity.color, item.description)
			Effects.flash(rarity.color, 0.3, 0.5)
			if item.rarity == "legendario" then
				Sfx.play("legendary")
			end
		end
		pcall(Effects.burstUI, center, color, 8)
		task.delay(0.6, function()
			local slot = slots[itemId]
			local target = if slot then slot.frame.AbsolutePosition + slot.frame.AbsoluteSize / 2 else center
			Theme.tween(badge, 0.4, {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(30, 30),
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.wait(0.4)
			badge:Destroy()
			if slot and slot.frame.Parent then
				Theme.pop(slot.frame, 0.2)
			end
		end)
	end

	local function track(tool: Instance)
		if not tool:IsA("Tool") then
			return
		end
		local itemId = tool:GetAttribute("TowerItem")
		if type(itemId) ~= "string" or tools[tool] then
			return
		end
		local isNew = tool:GetAttribute("Announced") ~= true
		tool:SetAttribute("Announced", true)
		tools[tool] = itemId
		tool:GetAttributeChangedSignal("Uses"):Connect(refresh)
		tool.AncestryChanged:Connect(function()
			if tool.Parent ~= nil then
				refresh()
				return
			end
			-- Gastado: si era el equipado y queda otro igual, se equipa ese.
			tools[tool] = nil
			local h = humanoid()
			local nextTool = toolsOf(itemId)[1]
			if h and nextTool and equippedTool() == nil then
				h:EquipTool(nextTool)
			end
			refresh()
		end)
		refresh()
		if isNew then
			-- Con las manos vacías, los Bloques se equipan solos: se empieza a construir al momento.
			local h = humanoid()
			if h and itemId == "bloques" and equippedTool() == nil then
				task.defer(function()
					if tool.Parent and equippedTool() == nil then
						h:EquipTool(tool)
					end
				end)
			end
			announce(itemId)
		end
	end

	local function watch(container: Instance)
		container.ChildAdded:Connect(track)
		for _, child in container:GetChildren() do
			track(child)
		end
	end

	local function onCharacter(c: Model)
		watch(c)
		c.ChildRemoved:Connect(refresh)
	end
	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			watch(child)
		end
	end)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		watch(backpack)
	end
	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		onCharacter(player.Character)
	end

	-- Teclas 1-9.
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not bar.Visible then
			return
		end
		for index, keyCode in KEYS do
			if input.KeyCode == keyCode then
				local slot = visibleSlots()[index]
				if slot then
					toggle(slot.itemId)
				end
				return
			end
		end
	end)

	-- Barra del Núcleo: se llena mientras estás encima; al llenarse te toca un objeto gratis.
	local nucleusBar = Theme.panel(gui, {
		Name = "NucleusBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(300, 34),
		Visible = false,
	})
	Theme.pinBelowHud(nucleusBar, gui, 124) -- bajo el marcador de la ronda
	local fill = Theme.new("Frame", {
		Name = "Fill",
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(0, 0, 1, -8),
		BackgroundColor3 = Color3.new(1, 1, 1), -- el degradado le da el color
		ZIndex = 11,
	}, nucleusBar) :: Frame
	Theme.corner(fill, 12)
	Theme.gradient(fill, Color3.fromRGB(255, 210, 90), Color3.fromRGB(255, 110, 30))
	Theme.label(nucleusBar, {
		Name = "Text",
		Size = UDim2.fromScale(1, 1),
		Text = "🔥 NÚCLEO · objeto gratis",
		ZIndex = 12,
	}, 18)
	local function updateNucleus()
		local progress = player:GetAttribute("NucleusProgress")
		nucleusBar.Visible = type(progress) == "number"
		if type(progress) == "number" then
			Theme.tween(fill, 0.25, { Size = UDim2.new(math.clamp(progress, 0, 1), -8, 1, -8) })
		end
	end
	player:GetAttributeChangedSignal("NucleusProgress"):Connect(updateNucleus)
	updateNucleus()

	-- Solo en la ronda; mientras, la mochila de Roblox se oculta (este inventario la sustituye).
	local function updateVisible()
		local inRound = player:GetAttribute("InTowerRound") == true
		bar.Visible = inRound
		pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, not inRound)
		end)
		refresh()
	end
	player:GetAttributeChangedSignal("InTowerRound"):Connect(updateVisible)
	updateVisible()
end

return TowerInventory
