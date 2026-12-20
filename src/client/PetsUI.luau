--!strict
-- Panel de mascotas: abrir huevos (con probabilidades visibles), equipar, soltar y equipar las mejores.
-- Todo lo decide el servidor (Remotes.Pets); el panel solo muestra el estado que este le devuelve.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Pets = require(ReplicatedStorage.Shared.Pets)
local Format = require(ReplicatedStorage.Shared.Format)

local petsRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Pets") :: RemoteFunction

local PetsUI = {}

local RARITY_COLORS: { [string]: Color3 } = {
	perro = Color3.fromRGB(120, 120, 120),
	gato = Color3.fromRGB(60, 140, 70),
	zorro = Color3.fromRGB(50, 110, 200),
	buho = Color3.fromRGB(140, 70, 200),
	dragon = Color3.fromRGB(220, 150, 30),
}
local COLOR_PANEL = Color3.fromRGB(28, 30, 38)
local COLOR_OK = Color3.fromRGB(46, 160, 67)
local COLOR_DISABLED = Color3.fromRGB(90, 90, 90)
local COLOR_BUTTON = Color3.fromRGB(60, 64, 80)
local COLOR_EQUIPPED = Color3.fromRGB(90, 230, 120)
local COLOR_DANGER = Color3.fromRGB(200, 60, 60)

local CONFIRM_SECONDS = 3

local REASONS: { [string]: string } = {
	dinero = "No tienes suficientes monedas",
	espera = "Espera un momento",
	cargando = "Cargando tus datos…",
	no_existe = "Esa mascota ya no existe",
	accion = "Acción no válida",
}

local FONT = "rbxasset://fonts/families/GothamSSm.json"

local function percentText(value: number): string
	return `{Format.decimal(value, 1)}%`
end

local function bonusText(bonus: number): string
	return `+{Format.decimal(bonus * 100, 0)}%`
end

local function new<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local instance = Instance.new(className) :: any
	for key, value in props do
		instance[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function corner(parent: Instance, radius: number)
	new("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		FontFace = Font.new(FONT, Enum.FontWeight.Medium),
	}
	for key, value in props do
		defaults[key] = value
	end
	return new("TextLabel", defaults, parent)
end

local function button(parent: Instance, props: { [string]: any }): TextButton
	local defaults: { [string]: any } = {
		BackgroundColor3 = COLOR_BUTTON,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		FontFace = Font.new(FONT, Enum.FontWeight.Bold),
		AutoButtonColor = true,
	}
	for key, value in props do
		defaults[key] = value
	end
	local b: TextButton = new("TextButton", defaults, parent)
	corner(b, 10)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
	}, b)
	return b
end

export type Options = {
	coins: IntValue,
	-- Se llama cada vez que cambia el estado (para el botón de la pantalla principal).
	onStateChanged: (state: Pets.State) -> (),
}

export type Handle = {
	toggle: () -> (),
	isOpen: () -> boolean,
}

function PetsUI.mount(gui: ScreenGui, options: Options): Handle
	local state: Pets.State? = nil
	local busy = false
	local confirmRelease: { id: number, untilTime: number }? = nil

	-- ===== Estructura del panel =====
	local panel: Frame = new("Frame", {
		Name = "PetsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(0.55, 0.7),
		BackgroundColor3 = COLOR_PANEL,
		BackgroundTransparency = 0.05,
		Visible = false,
	}, gui)
	corner(panel, 16)
	new("UISizeConstraint", { MinSize = Vector2.new(320, 380), MaxSize = Vector2.new(680, 560) }, panel)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
		PaddingTop = UDim.new(0, 12),
		PaddingBottom = UDim.new(0, 12),
	}, panel)

	local header = label(panel, {
		Name = "Header",
		Size = UDim2.new(1, -44, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
		FontFace = Font.new(FONT, Enum.FontWeight.Bold),
		Text = "Mascotas",
	})

	local close = button(panel, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(34, 30),
		BackgroundColor3 = COLOR_DANGER,
		Text = "X",
	})

	local hatchButton = button(panel, {
		Name = "Hatch",
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(0.6, -6, 0, 52),
		Text = "Abrir huevo",
	})

	local bestButton = button(panel, {
		Name = "EquipBest",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 40),
		Size = UDim2.new(0.4, -6, 0, 52),
		Text = "Equipar mejores",
	})

	local oddsParts = {}
	for _, entry in Pets.odds() do
		table.insert(oddsParts, `{entry.kind.name} {percentText(entry.percent)} ({bonusText(entry.kind.bonus)})`)
	end
	label(panel, {
		Name = "Odds",
		Position = UDim2.fromOffset(0, 98),
		Size = UDim2.new(1, 0, 0, 34),
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = Color3.fromRGB(200, 200, 210),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Probabilidades del huevo: " .. table.concat(oddsParts, " · "),
	})

	local message = label(panel, {
		Name = "Message",
		Position = UDim2.fromOffset(0, 136),
		Size = UDim2.new(1, 0, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Color3.fromRGB(255, 220, 120),
		FontFace = Font.new(FONT, Enum.FontWeight.Bold),
		Text = "Toca una mascota para equiparla o quitarla. Equipadas: borde verde.",
	})

	local list: ScrollingFrame = new("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 168),
		Size = UDim2.new(1, 0, 1, -168),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		CanvasSize = UDim2.fromScale(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, panel)
	new("UIGridLayout", {
		CellSize = UDim2.fromOffset(112, 100),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	-- ===== Comunicación con el servidor =====

	local render: () -> ()

	local function showMessage(text: string)
		message.Text = text
	end

	local function request(action: string, petId: number?): any
		if busy then
			return nil
		end
		busy = true
		local ok, result = pcall(function()
			return petsRemote:InvokeServer(action, petId)
		end)
		busy = false
		if not ok or type(result) ~= "table" then
			showMessage("Error, inténtalo otra vez")
			return nil
		end
		if type(result.state) == "table" then
			state = result.state
			options.onStateChanged(result.state)
			render()
		end
		if not result.ok then
			local reason = result.reason
			if reason == "lleno" then
				showMessage(
					if action == "hatch"
						then `Inventario lleno ({Pets.MAX_OWNED}): suelta alguna mascota`
						else `Ya tienes {Pets.MAX_EQUIPPED} equipadas: quita una primero`
				)
			else
				showMessage(REASONS[reason] or "No se pudo hacer")
			end
		end
		return result
	end

	-- ===== Pintar el estado =====

	local function cardFor(pet: Pets.Pet, order: number, equipped: boolean)
		local kind = Pets.kind(pet.kind) :: Pets.Kind
		local card = button(list, {
			Name = `Pet{pet.id}`,
			LayoutOrder = order,
			Text = "",
			BackgroundColor3 = RARITY_COLORS[pet.kind] or COLOR_BUTTON,
		})
		new("UIStroke", {
			Color = if equipped then COLOR_EQUIPPED else Color3.new(0, 0, 0),
			Thickness = if equipped then 3 else 1,
			Transparency = if equipped then 0 else 0.6,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, card)
		label(card, {
			Name = "PetName",
			Size = UDim2.new(1, 0, 0.3, 0),
			FontFace = Font.new(FONT, Enum.FontWeight.Bold),
			Text = kind.name,
		})
		label(card, {
			Name = "Info",
			Position = UDim2.fromScale(0, 0.3),
			Size = UDim2.new(1, 0, 0.22, 0),
			Text = `{kind.rarity} · {bonusText(kind.bonus)}`,
		})

		local confirming = confirmRelease ~= nil
			and (confirmRelease :: any).id == pet.id
			and os.clock() < (confirmRelease :: any).untilTime
		local release = button(card, {
			Name = "Release",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = UDim2.new(1, 0, 0.34, 0),
			BackgroundColor3 = if confirming then COLOR_DANGER else Color3.fromRGB(40, 40, 48),
			Text = if confirming then "¿Seguro?" else (if equipped then "Equipada · Soltar" else "Soltar"),
		})

		card.Activated:Connect(function()
			request(if equipped then "unequip" else "equip", pet.id)
		end)
		release.Activated:Connect(function()
			local current = confirmRelease
			if current and current.id == pet.id and os.clock() < current.untilTime then
				confirmRelease = nil
				local result = request("release", pet.id)
				if result and result.ok then
					showMessage(`Has soltado: {kind.name}`)
				end
				return
			end
			local untilTime = os.clock() + CONFIRM_SECONDS
			confirmRelease = { id = pet.id, untilTime = untilTime }
			render()
			task.delay(CONFIRM_SECONDS, function()
				if confirmRelease and confirmRelease.untilTime == untilTime then
					confirmRelease = nil
					render()
				end
			end)
		end)
	end

	render = function()
		local s = state
		if s == nil then
			header.Text = "Mascotas · cargando…"
			return
		end
		header.Text = `Mascotas · x{Format.decimal(Pets.multiplier(s), 2)} ingresos · `
			.. `{#s.equipped}/{Pets.MAX_EQUIPPED} equipadas · {#s.owned}/{Pets.MAX_OWNED}`

		local price = Pets.eggPrice(s)
		hatchButton.Text = `Abrir huevo · {Format.number(price)} monedas`
		hatchButton.BackgroundColor3 = if options.coins.Value >= price and #s.owned < Pets.MAX_OWNED
			then COLOR_OK
			else COLOR_DISABLED

		for _, child in list:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		-- Orden: equipadas primero, luego por bonus, luego las más antiguas.
		local sorted = table.clone(s.owned)
		table.sort(sorted, function(a, b)
			local ea, eb = Pets.isEquipped(s, a.id), Pets.isEquipped(s, b.id)
			if ea ~= eb then
				return ea
			end
			local ba, bb = (Pets.kind(a.kind) :: Pets.Kind).bonus, (Pets.kind(b.kind) :: Pets.Kind).bonus
			if ba ~= bb then
				return ba > bb
			end
			return a.id < b.id
		end)
		for i, pet in sorted do
			cardFor(pet, i, Pets.isEquipped(s, pet.id))
		end
	end

	-- ===== Botones =====

	hatchButton.Activated:Connect(function()
		local result = request("hatch")
		if result and result.ok and type(result.pet) == "table" then
			local kind = Pets.kind(result.pet.kind)
			if kind then
				showMessage(`¡Te ha salido {kind.name}! ({kind.rarity}, {bonusText(kind.bonus)})`)
			end
		end
	end)

	bestButton.Activated:Connect(function()
		local result = request("best")
		if result and result.ok then
			showMessage("Equipadas las mejores mascotas")
		end
	end)

	local function setOpen(open: boolean)
		panel.Visible = open
		if open then
			render()
		end
	end

	close.Activated:Connect(function()
		setOpen(false)
	end)

	-- El color del botón del huevo depende de las monedas.
	options.coins.Changed:Connect(function()
		local s = state
		if s and panel.Visible then
			local price = Pets.eggPrice(s)
			hatchButton.BackgroundColor3 = if options.coins.Value >= price and #s.owned < Pets.MAX_OWNED
				then COLOR_OK
				else COLOR_DISABLED
		end
	end)

	-- Estado inicial.
	task.spawn(function()
		for _ = 1, 10 do
			local result = request("get")
			if result and result.ok then
				return
			end
			task.wait(1)
		end
	end)

	return {
		toggle = function()
			setOpen(not panel.Visible)
		end,
		isOpen = function()
			return panel.Visible
		end,
	}
end

return PetsUI
