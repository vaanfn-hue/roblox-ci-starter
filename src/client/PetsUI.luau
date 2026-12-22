--!strict
-- Panel de mascotas: elegir huevo, abrirlo (con probabilidades visibles), equipar, soltar y equipar las mejores.
-- Todo lo decide el servidor (Remotes.Pets); el panel solo muestra el estado que este le devuelve.
-- Al abrir un huevo se juega la animación en 3D de EggHatch. Los huevos de zona piden esa zona abierta.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggHatch = require(script.Parent.EggHatch)
local Effects = require(script.Parent.Effects)
local Format = require(ReplicatedStorage.Shared.Format)
local PetPowers = require(ReplicatedStorage.Shared.PetPowers)
local Pets = require(ReplicatedStorage.Shared.Pets)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)
local Zones = require(ReplicatedStorage.Shared.Zones)

local petsRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Pets") :: RemoteFunction

local PetsUI = {}

local CONFIRM_SECONDS = 3

local REASONS: { [string]: string } = {
	dinero = "No tienes suficientes monedas",
	espera = "Espera un momento",
	cargando = "Cargando tus datos…",
	no_existe = "Esa mascota ya no existe",
	accion = "Acción no válida",
	zona = "Abre la zona de este huevo primero",
}

local function percentText(value: number): string
	return `{Format.decimal(value, 1)}%`
end

local function bonusText(bonus: number): string
	return `+{Format.decimal(bonus * 100, 0)}%`
end

local function rarityColor(kind: Pets.Kind): Color3
	return Theme.petRarity[kind.rarity] or Theme.colors.blue
end

export type Options = {
	coins: IntValue,
	-- Se llama cada vez que cambia el estado (para el botón de la pantalla principal).
	onStateChanged: (state: Pets.State) -> (),
}

export type Handle = {
	toggle: () -> (),
	isOpen: () -> boolean,
	-- Abre el panel con un huevo elegido (lo usan los huevos del mapa).
	openEgg: (eggId: string) -> (),
}

function PetsUI.mount(gui: ScreenGui, options: Options): Handle
	local state: Pets.State? = nil
	local busy = false
	local confirmRelease: { id: number, untilTime: number }? = nil
	local selectedEgg = Pets.DEFAULT_EGG
	local player = Players.LocalPlayer

	local function zoneOpen(egg: Pets.Egg): boolean
		if egg.zone == nil then
			return true
		end
		return Zones.isUnlocked({ unlocked = Zones.decode(player:GetAttribute("UnlockedZones")) }, egg.zone)
	end

	-- ===== Estructura del panel =====
	local panel = Theme.panel(gui, {
		Name = "PetsPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(680, 580),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.blue
	border.Transparency = 0.2
	border.Thickness = 2
	Theme.padding(panel, 14)

	Theme.badge(panel, Theme.icons.paw, Theme.colors.blue, 40, { ZIndex = 9 })
	local header = Theme.title(panel, {
		Name = "Header",
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -100, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Mascotas",
		ZIndex = 9,
	}, 30)

	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(40, 40),
		Text = "X", -- la fuente no tiene el símbolo ✕
		ZIndex = 9,
	})

	-- Pestañas de huevos: una por huevo, con su icono y su precio; candado si falta la zona.
	local tabs = Theme.new("Frame", {
		Name = "EggTabs",
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	local tabButtons: { [string]: TextButton } = {}
	for order, egg in Pets.EGGS do
		tabButtons[egg.id] = Theme.button(tabs, Theme.colors.disabled, {
			Name = `Egg_{egg.id}`,
			LayoutOrder = order,
			Size = UDim2.new(1 / #Pets.EGGS, -6, 1, 0),
			Text = egg.name,
			ZIndex = 9,
		})
	end

	local hatchButton = Theme.button(panel, Theme.colors.green, {
		Name = "Hatch",
		Position = UDim2.fromOffset(0, 102),
		Size = UDim2.new(0.62, -6, 0, 56),
		Text = "🥚 Abrir huevo",
		ZIndex = 9,
	})

	local bestButton = Theme.button(panel, Theme.colors.purple, {
		Name = "EquipBest",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 102),
		Size = UDim2.new(0.38, -6, 0, 56),
		Text = "⭐ Equipar mejores",
		ZIndex = 9,
	})

	-- Probabilidades del huevo: una pastilla por mascota con el color de su rareza.
	local odds = Theme.new("Frame", {
		Name = "Odds",
		Position = UDim2.fromOffset(0, 168),
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, odds)
	local function renderOdds()
		for _, child in odds:GetChildren() do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		for order, entry in Pets.odds(selectedEgg) do
			local chip = Theme.label(odds, {
				LayoutOrder = order,
				Size = UDim2.new(0.2, -5, 1, 0),
				BackgroundTransparency = 0.25,
				BackgroundColor3 = rarityColor(entry.kind):Lerp(Theme.colors.dark, 0.45),
				TextColor3 = rarityColor(entry.kind):Lerp(Color3.new(1, 1, 1), 0.45),
				Text = `{Theme.petIcon[entry.kind.id] or "❔"} {percentText(entry.percent)} · {bonusText(
					entry.kind.bonus
				)}`,
				ZIndex = 9,
			}, 15)
			Theme.corner(chip, 8)
		end
	end

	local message = Theme.label(panel, {
		Name = "Message",
		Position = UDim2.fromOffset(0, 206),
		Size = UDim2.new(1, 0, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = Theme.colors.yellow,
		Text = "Toca una mascota para equiparla o quitarla. Equipadas: borde verde.",
		ZIndex = 9,
	}, 18)

	local list = Theme.new("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 236),
		Size = UDim2.new(1, 0, 1, -236),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.colors.blue,
		CanvasSize = UDim2.fromScale(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 9,
	}, panel) :: ScrollingFrame
	Theme.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(118, 150),
		CellPadding = UDim2.fromOffset(9, 9),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)
	Theme.new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6) }, list)

	-- ===== Comunicación con el servidor =====

	local render: () -> ()

	local function showMessage(text: string)
		message.Text = text
	end

	local function request(action: string, arg: any?): any
		if busy then
			return nil
		end
		busy = true
		local ok, result = pcall(function()
			return petsRemote:InvokeServer(action, arg)
		end)
		busy = false
		if not ok or type(result) ~= "table" then
			showMessage("Error, inténtalo otra vez")
			Sfx.play("error")
			return nil
		end
		if type(result.state) == "table" then
			state = result.state
			options.onStateChanged(result.state)
			render()
		end
		if not result.ok then
			local reason = result.reason
			Sfx.play("error")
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
		local color = rarityColor(kind)
		local card = Theme.new("TextButton", {
			Name = `Pet{pet.id}`,
			LayoutOrder = order,
			Text = "",
			AutoButtonColor = false,
			BackgroundColor3 = Theme.colors.card,
			ZIndex = 10,
		}, list) :: TextButton
		Theme.corner(card, 12)
		Theme.gradient(card, color:Lerp(Theme.colors.card, 0.55), Theme.colors.card)
		Theme.stroke(
			card,
			if equipped then Theme.colors.green else color,
			if equipped then 3 else 1.5,
			if equipped then 0 else 0.45
		)
		Theme.label(card, {
			Name = "Icon",
			Position = UDim2.fromOffset(0, 6),
			Size = UDim2.new(1, 0, 0, 44),
			Text = Theme.petIcon[pet.kind] or "❔",
			ZIndex = 11,
		}, 40)
		Theme.label(card, {
			Name = "PetName",
			Position = UDim2.fromOffset(4, 50),
			Size = UDim2.new(1, -8, 0, 20),
			Text = kind.name,
			ZIndex = 11,
		}, 18)
		Theme.label(card, {
			Name = "Info",
			Position = UDim2.fromOffset(4, 70),
			Size = UDim2.new(1, -8, 0, 16),
			TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35),
			Text = `{kind.rarity} · {bonusText(kind.bonus)}`,
			ZIndex = 11,
		}, 14)
		-- Su poder en Torres del Caos.
		Theme.label(card, {
			Name = "Power",
			Position = UDim2.fromOffset(4, 86),
			Size = UDim2.new(1, -8, 0, 26),
			TextColor3 = Color3.fromRGB(255, 225, 140),
			TextWrapped = true,
			Text = PetPowers.describe(pet.kind),
			ZIndex = 11,
		}, 12)
		if equipped then
			local tick = Theme.label(card, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -4, 0, 4),
				Size = UDim2.fromOffset(22, 22),
				BackgroundTransparency = 0,
				BackgroundColor3 = Theme.colors.green,
				Text = "✓",
				ZIndex = 12,
			}, 16)
			Theme.new("UICorner", { CornerRadius = UDim.new(1, 0) }, tick)
		end

		local confirming = confirmRelease ~= nil
			and (confirmRelease :: any).id == pet.id
			and os.clock() < (confirmRelease :: any).untilTime
		local release = Theme.button(card, if confirming then Theme.colors.red else Theme.colors.disabled, {
			Name = "Release",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -12, 0, 30),
			Text = if confirming then "¿Seguro?" else "Soltar",
			ZIndex = 11,
		})

		card.Activated:Connect(function()
			Sfx.play("click")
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
			Sfx.play("warning")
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

	local function refreshHatch()
		local s = state
		if s == nil then
			return
		end
		for _, egg in Pets.EGGS do
			local tab = tabButtons[egg.id]
			local open = zoneOpen(egg)
			local icon = Theme.eggIcon[egg.id] or "🥚"
			-- Cinco pestañas: solo la palabra que distingue cada huevo ("Hielo", "Tormenta").
			local short = (string.gsub(egg.name, "^Huevo ", ""))
			short = (string.gsub(short, "^del? ", ""))
			short = (string.gsub(short, "^la ", ""))
			local price = Format.number(Pets.eggPrice(s, egg.id))
			tab.Text = if open then `{icon} {short}\n{price}` else `🔒 {short}\nbloqueado`
			Theme.setAccent(
				tab,
				if egg.id == selectedEgg
					then Theme.colors.blue
					elseif open then Theme.colors.panelLight
					else Theme.colors.disabled
			)
		end
		local egg = Pets.egg(selectedEgg) :: Pets.Egg
		local price = Pets.eggPrice(s, egg.id)
		if not zoneOpen(egg) then
			local zone = Zones.get(egg.zone :: string)
			hatchButton.Text = `🔒 Abre {if zone then zone.name else "la zona"} para este huevo`
			Theme.setAccent(hatchButton, Theme.colors.disabled)
			return
		end
		hatchButton.Text = `{Theme.eggIcon[egg.id] or "🥚"} Abrir · 💰 {Format.number(price)}`
		local can = options.coins.Value >= price and #s.owned < Pets.MAX_OWNED
		Theme.setAccent(hatchButton, if can then Theme.colors.green else Theme.colors.disabled)
	end

	render = function()
		local s = state
		if s == nil then
			header.Text = "Mascotas · cargando…"
			return
		end
		header.Text = `Mascotas · x{Format.decimal(Pets.multiplier(s), 2)} · `
			.. `{#s.equipped}/{Pets.MAX_EQUIPPED} equipadas · {#s.owned}/{Pets.MAX_OWNED}`
		refreshHatch()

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

	local function selectEgg(eggId: string)
		if Pets.egg(eggId) == nil then
			return
		end
		selectedEgg = eggId
		renderOdds()
		refreshHatch()
	end
	for eggId, tab in tabButtons do
		tab.Activated:Connect(function()
			Sfx.play("click")
			selectEgg(eggId)
		end)
	end
	renderOdds()

	hatchButton.Activated:Connect(function()
		if EggHatch.isPlaying() then
			return
		end
		local eggId = selectedEgg
		local result = request("hatch", eggId)
		if result and result.ok and type(result.pet) == "table" then
			local kind = Pets.kind(result.pet.kind)
			if kind then
				local power = PetPowers.describe(kind.id)
				showMessage(`¡Te ha salido {kind.name}! ({kind.rarity}, {bonusText(kind.bonus)}) · {power}`)
				EggHatch.play(eggId, kind)
			end
		end
	end)

	bestButton.Activated:Connect(function()
		local result = request("best")
		if result and result.ok then
			Sfx.play("buy")
			Effects.burstUI(Effects.centerOf(bestButton), Theme.colors.purple, 8)
			showMessage("Equipadas las mejores mascotas")
		end
	end)

	local function setOpen(open: boolean)
		if open then
			panel.Visible = true
			render()
			-- Por si ha llegado una mascota por otro lado (pase de temporada).
			task.spawn(request, "get")
			local scale = Theme.scaleOf(panel)
			scale.Scale = 0.85
			Theme.tween(scale, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
		else
			panel.Visible = false
		end
	end

	close.Activated:Connect(function()
		Sfx.play("click")
		setOpen(false)
	end)

	-- El color del botón del huevo depende de las monedas.
	options.coins.Changed:Connect(function()
		if panel.Visible then
			refreshHatch()
		end
	end)
	-- Al abrir una zona se desbloquea su huevo.
	player:GetAttributeChangedSignal("UnlockedZones"):Connect(function()
		if panel.Visible then
			refreshHatch()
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
		openEgg = function(eggId: string)
			selectEgg(eggId)
			if not panel.Visible then
				setOpen(true)
			end
		end,
	}
end

return PetsUI
