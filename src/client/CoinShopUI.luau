--!strict
-- CoinShopUI: el panel de las tiendas de monedas (puestos de Pociones y Cristales de la plaza).
--   · Izquierda: tarjetas con vista previa 3D, rareza, precio y estado (activa, tienes, puesto).
--   · Derecha: ficha del objeto elegido girando, descripción y botón de comprar o ponérselo.
--   · Arriba: tu saldo y la oferta del día (un objeto rebajado, el mismo para todos).
--   · Debajo del marcador: pastillas con la cuenta atrás de las pociones activas.
-- Si te alejas del puesto, el panel se cierra solo. Aquí solo se muestra y se pide: cobrar y dar lo
-- decide el servidor (ShopService).

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Format = require(ReplicatedStorage.Shared.Format)
local Shop = require(ReplicatedStorage.Shared.Shop)
local Effects = require(script.Parent.Effects)
local ItemModels = require(script.Parent.ItemModels)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Shop") :: RemoteFunction

local CoinShopUI = {}

type Card = {
	item: Shop.Item,
	frame: TextButton,
	price: TextLabel,
	badge: TextLabel,
	stroke: UIStroke,
}

local PANEL_SIZE = Vector2.new(820, 540)
local DETAIL_WIDTH = 280
local CARD_SIZE = Vector2.new(152, 172)
local CLOSE_DISTANCE = 18 -- studs: si te alejas del puesto, se cierra
local REASONS: { [string]: string } = {
	dinero = "No tienes monedas suficientes",
	lleno = "Ya tienes el máximo de tiempo (60 min)",
	tienes = "Ya lo tienes",
	pase = "Se gana en el pase de temporada 🎟️",
	premium = "Se gana en la fila premium del pase 👑",
	rapido = "Espera un momento",
}

local TABS = {
	{ id = "pociones", title = "Pociones", icon = "🧪", color = Theme.colors.purple },
	{ id = "cristales", title = "Cristales", icon = "💎", color = Theme.colors.blue },
}

local function rgb(values: { number }?, fallback: Color3): Color3
	return if values then Color3.fromRGB(values[1], values[2], values[3]) else fallback
end

local function clock(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= 3600 then
		return string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60)
	end
	return string.format("%d:%02d", s // 60, s % 60)
end

local function rarityOf(item: Shop.Item): { label: string, color: Color3 }
	return Theme.rarity[item.rarity] or Theme.rarity.comun
end

-- ===== Vistas previas 3D (dentro de un ViewportFrame) =====

local function piece(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props.Shape then
		p.Shape = props.Shape
	end
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Modelo del objeto, centrado en el origen y de unos 4 studs.
local function previewModel(item: Shop.Item): Model
	if item.slot == "tool" then
		-- Skin de objetos: el arpón, que es donde más se nota.
		local harpoon = ItemModels.build("arpon", item.id)
		harpoon:ScaleTo(1.35)
		harpoon:PivotTo(ItemModels.pose("arpon"))
		harpoon.WorldPivot = CFrame.new()
		return harpoon
	end
	local model = Instance.new("Model")
	local color = rgb(item.color, Theme.colors.purple)
	if item.effect then
		-- Frasco: cuerpo redondo de neón, cuello de cristal y tapón de corcho.
		piece(model, {
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Neon,
			Color = color,
			Size = Vector3.one * 2.4,
			CFrame = CFrame.new(0, -0.5, 0),
		})
		piece(model, {
			Shape = Enum.PartType.Ball,
			Material = Enum.Material.Glass,
			Color = Color3.fromRGB(230, 240, 255),
			Transparency = 0.6,
			Size = Vector3.one * 2.7,
			CFrame = CFrame.new(0, -0.5, 0),
		})
		piece(model, {
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Glass,
			Color = Color3.fromRGB(230, 240, 255),
			Transparency = 0.3,
			Size = Vector3.new(1.1, 0.8, 0.8),
			CFrame = CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
		piece(model, {
			Shape = Enum.PartType.Cylinder,
			Material = Enum.Material.Wood,
			Color = Color3.fromRGB(150, 100, 60),
			Size = Vector3.new(0.5, 0.9, 0.9),
			CFrame = CFrame.new(0, 1.9, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
	elseif item.slot == "skin" then
		-- Tres bloques apilados con el material del aspecto.
		local material = (Enum.Material :: any)[item.material or "Slate"] or Enum.Material.Slate
		for _, offset in { Vector3.new(-0.85, -0.85, 0), Vector3.new(0.85, -0.85, 0), Vector3.new(0, 0.85, 0) } do
			piece(model, {
				Material = material,
				Color = color,
				Transparency = item.transparency or 0,
				Size = Vector3.one * 1.6,
				CFrame = CFrame.new(offset),
			})
		end
	else
		-- Rastro: cinta curva que pasa del primer color al segundo.
		local finish = rgb(item.color2, color)
		local steps = 9
		for i = 0, steps - 1 do
			local t = i / (steps - 1)
			local angle = math.rad(-70 + t * 140)
			piece(model, {
				Material = Enum.Material.Neon,
				Color = color:Lerp(finish, t),
				Transparency = t * 0.5,
				Size = Vector3.new(0.9, 1.6 - t * 0.9, 0.25),
				CFrame = CFrame.new(math.sin(angle) * 2, math.cos(angle * 1.5) * 0.4, math.cos(angle) * 1.2 - 0.6)
					* CFrame.Angles(0, angle, 0),
			})
		end
	end
	return model
end

-- ViewportFrame con su cámara mirando al modelo. Devuelve el modelo para poder girarlo.
local function viewport(parent: Instance, item: Shop.Item, props: { [string]: any }): (ViewportFrame, Model)
	local frame = Theme.new("ViewportFrame", {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(170, 160, 190),
		LightColor = Color3.fromRGB(255, 245, 230),
		LightDirection = Vector3.new(-1, -1.4, -1),
	}, parent)
	for key, value in props do
		(frame :: any)[key] = value
	end
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 1.6, 8.6), Vector3.new(0, 0, 0))
	camera.Parent = frame
	frame.CurrentCamera = camera
	local model = previewModel(item)
	model:PivotTo(CFrame.Angles(0, math.rad(25), 0))
	model.Parent = frame
	return frame, model
end

CoinShopUI.viewport = viewport -- también lo usa el pase de temporada

-- ===== Panel =====

-- Devuelve una función que abre el panel en una pestaña ("pociones" o "cristales").
function CoinShopUI.start(gui: ScreenGui): (tab: string) -> ()
	local panel = Theme.panel(gui, {
		Name = "CoinShopPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(PANEL_SIZE.X, PANEL_SIZE.Y),
		BackgroundTransparency = 0.04,
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Transparency = 0.1
	border.Thickness = 2.5
	Theme.padding(panel, 14)

	-- Cabecera: icono, título, saldo y cerrar.
	local badge = Theme.badge(panel, "🧪", Theme.colors.purple, 44, { ZIndex = 9 })
	local title = Theme.title(panel, {
		Position = UDim2.fromOffset(54, 0),
		Size = UDim2.fromOffset(260, 44),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Pociones",
		ZIndex = 9,
	}, 32)
	local wallet = Theme.panel(panel, {
		Name = "Wallet",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -54, 0, 4),
		Size = UDim2.fromOffset(180, 36),
		BackgroundColor3 = Theme.colors.dark,
		BackgroundTransparency = 0.2,
		ZIndex = 9,
	})
	local walletText = Theme.label(wallet, {
		Size = UDim2.fromScale(1, 1),
		Text = "💰 0",
		TextColor3 = Theme.colors.yellow,
		ZIndex = 10,
	}, 22)
	local close = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(44, 44),
		Text = "X",
		ZIndex = 9,
	})

	-- Pestañas.
	local tabBar = Theme.new("Frame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(0, 54),
		Size = UDim2.new(1, -DETAIL_WIDTH - 14, 0, 40),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabBar)
	local tabButtons: { [string]: TextButton } = {}
	for index, tab in TABS do
		tabButtons[tab.id] = Theme.button(tabBar, Theme.colors.disabled, {
			Name = tab.id,
			LayoutOrder = index,
			Size = UDim2.new(0.5, -4, 1, 0),
			Text = `{tab.icon} {tab.title}`,
			ZIndex = 10,
		})
	end

	-- Oferta del día.
	local dealBar = Theme.button(panel, Theme.colors.orange, {
		Name = "Deal",
		Position = UDim2.fromOffset(0, 102),
		Size = UDim2.new(1, -DETAIL_WIDTH - 14, 0, 38),
		Text = "",
		ZIndex = 9,
	})
	local dealText = Theme.label(dealBar, {
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "🔥 OFERTA DEL DÍA",
		ZIndex = 10,
	}, 18)

	-- Rejilla de tarjetas.
	local grid = Theme.new("ScrollingFrame", {
		Name = "Grid",
		Position = UDim2.fromOffset(0, 150),
		Size = UDim2.new(1, -DETAIL_WIDTH - 14, 1, -150),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = Theme.colors.muted,
		CanvasSize = UDim2.fromOffset(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 9,
	}, panel)
	Theme.new("UIGridLayout", {
		CellSize = UDim2.fromOffset(CARD_SIZE.X, CARD_SIZE.Y),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	Theme.new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4) }, grid)

	-- Ficha del objeto elegido.
	local detail = Theme.panel(panel, {
		Name = "Detail",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 54),
		Size = UDim2.new(0, DETAIL_WIDTH, 1, -54),
		BackgroundColor3 = Theme.colors.card,
		BackgroundTransparency = 0.15,
		ZIndex = 9,
	})
	local detailStroke = detail:FindFirstChildOfClass("UIStroke") :: UIStroke
	local glow = Theme.new("Frame", {
		Name = "Glow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 120),
		Size = UDim2.fromOffset(190, 190),
		BackgroundColor3 = Theme.colors.purple,
		BackgroundTransparency = 0.75,
		ZIndex = 9,
	}, detail)
	Theme.corner(glow, 999)
	local rarityTag = Theme.label(detail, {
		Name = "Rarity",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromOffset(130, 24),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.colors.purple,
		Text = "ÉPICO",
		ZIndex = 11,
	}, 16)
	Theme.corner(rarityTag, 999)
	local detailName = Theme.title(detail, {
		Position = UDim2.fromOffset(10, 230),
		Size = UDim2.new(1, -20, 0, 34),
		Text = "",
		ZIndex = 10,
	}, 26)
	local detailText = Theme.label(detail, {
		Position = UDim2.fromOffset(14, 268),
		Size = UDim2.new(1, -28, 0, 54),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Theme.colors.muted,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
		Text = "",
		ZIndex = 10,
	}, 16)
	local detailStatus = Theme.label(detail, {
		Position = UDim2.fromOffset(14, 326),
		Size = UDim2.new(1, -28, 0, 24),
		Text = "",
		TextColor3 = Theme.colors.green,
		ZIndex = 10,
	}, 17)
	local buy = Theme.button(detail, Theme.colors.green, {
		Name = "Buy",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -14),
		Size = UDim2.new(1, -28, 0, 56),
		Text = "…",
		ZIndex = 10,
	})
	local oldPrice = Theme.label(detail, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -74),
		Size = UDim2.new(1, -28, 0, 20),
		Text = "",
		TextColor3 = Theme.colors.muted,
		ZIndex = 10,
	}, 16)

	-- Estado.
	local current = "pociones"
	local selected: Shop.Item = Shop.list("pociones")[1]
	local latest: { [string]: any } = {}
	local dealId: string? = nil
	local dealEndsAt = 0
	local cards: { Card } = {}
	local detailView: ViewportFrame? = nil
	local detailModel: Model? = nil
	local openedAt: Vector3? = nil

	local function coins(): number
		local stats = player:FindFirstChild("leaderstats")
		local value = if stats then stats:FindFirstChild("Coins") else nil
		return if value and value:IsA("IntValue") then value.Value else 0
	end

	-- Tarjetas (todas; se enseñan las de la pestaña abierta).
	for order, item in Shop.ITEMS do
		local rarity = rarityOf(item)
		local frame = Theme.new("TextButton", {
			Name = item.id,
			LayoutOrder = order,
			AutoButtonColor = false,
			Text = "",
			BackgroundColor3 = Theme.colors.card,
			BackgroundTransparency = 0.1,
			Visible = false,
			ZIndex = 10,
		}, grid)
		Theme.corner(frame, 12)
		local stroke = Theme.stroke(frame, rarity.color, 2, 0.15)
		Theme.gradient(frame, Color3.new(1, 1, 1), Color3.fromRGB(140, 130, 170))
		local shine = Theme.new("Frame", {
			Name = "RarityGlow",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 10),
			Size = UDim2.fromOffset(100, 100),
			BackgroundColor3 = rarity.color,
			BackgroundTransparency = 0.8,
			ZIndex = 10,
		}, frame)
		Theme.corner(shine, 999)
		viewport(frame, item, {
			Name = "Preview",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 4),
			Size = UDim2.fromOffset(112, 112),
			ZIndex = 11,
		})
		Theme.label(frame, {
			Name = "Name",
			Position = UDim2.fromOffset(6, 112),
			Size = UDim2.new(1, -12, 0, 22),
			Text = item.name,
			ZIndex = 11,
		}, 15)
		local price = Theme.label(frame, {
			Name = "Price",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -16, 0, 26),
			BackgroundTransparency = 0.2,
			BackgroundColor3 = Theme.colors.dark,
			Text = "…",
			TextColor3 = Theme.colors.yellow,
			ZIndex = 11,
		}, 17)
		Theme.corner(price, 999)
		local tag = Theme.label(frame, {
			Name = "Badge",
			Position = UDim2.fromOffset(6, 6),
			Size = UDim2.fromOffset(74, 20),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.colors.green,
			Text = "",
			Visible = false,
			ZIndex = 12,
		}, 13)
		Theme.corner(tag, 999)
		table.insert(cards, { item = item, frame = frame, price = price, badge = tag, stroke = stroke })
	end

	local function setBadge(card: Card, text: string?, color: Color3?)
		card.badge.Visible = text ~= nil
		card.badge.Text = text or ""
		card.badge.BackgroundColor3 = color or Theme.colors.green
	end

	local function render()
		local balance = coins()
		walletText.Text = `💰 {Format.number(balance)}`
		for _, tab in TABS do
			Theme.setAccent(tabButtons[tab.id], if tab.id == current then tab.color else Theme.colors.disabled)
			if tab.id == current then
				border.Color = tab.color
				title.Text = tab.title
				local glyph = badge:FindFirstChild("Glyph")
				if glyph and glyph:IsA("TextLabel") then
					glyph.Text = tab.icon
				end
			end
		end
		-- Oferta del día.
		local deal = Shop.item(dealId)
		dealBar.Visible = deal ~= nil
		if deal then
			local left = dealEndsAt - os.clock()
			local off = math.floor(Shop.DEAL_DISCOUNT * 100)
			dealText.Text = `🔥 OFERTA DEL DÍA: {deal.icon} {deal.name} −{off} % · acaba en {clock(left)}`
		end
		-- Tarjetas.
		for _, card in cards do
			local item = card.item
			card.frame.Visible = item.shop == current
			card.stroke.Thickness = if item == selected then 4 else 2
			card.stroke.Color = if item == selected then Color3.new(1, 1, 1) else rarityOf(item).color
			local data = latest[item.id]
			if data == nil then
				card.price.Text = "…"
				setBadge(card, nil)
				continue
			end
			if item.slot and data.equipped then
				card.price.Text = "✓ Puesto"
				card.price.TextColor3 = Theme.colors.green
				setBadge(card, "PUESTO", Theme.colors.green)
			elseif item.slot and data.owned then
				card.price.Text = "Tienes"
				card.price.TextColor3 = Theme.colors.blue
				setBadge(card, "TIENES", Theme.colors.blue)
			elseif item.exclusive then
				card.price.Text = if item.premium then "👑 Pase premium" else "🎟️ Pase gratis"
				card.price.TextColor3 = Theme.colors.yellow
				setBadge(card, if item.premium then "👑 PREMIUM" else "🎟️ PASE", Theme.colors.orange)
			else
				card.price.Text = `💰 {Format.number(data.price)}`
				card.price.TextColor3 = if balance >= data.price then Theme.colors.yellow else Theme.colors.red
				if data.secondsLeft and data.secondsLeft > 0 then
					setBadge(card, `⏱ {clock(data.secondsLeft)}`, Theme.colors.purple)
				elseif item.id == dealId then
					setBadge(card, "🔥 OFERTA", Theme.colors.orange)
				else
					setBadge(card, nil)
				end
			end
		end
		-- Ficha.
		local item = selected
		local rarity = rarityOf(item)
		rarityTag.Text = rarity.label
		rarityTag.BackgroundColor3 = rarity.color
		glow.BackgroundColor3 = rarity.color
		detailStroke.Color = rarity.color
		detailName.Text = `{item.icon} {item.name}`
		detailText.Text = item.description
		local data = latest[item.id]
		oldPrice.Text = ""
		if data == nil then
			buy.Text = "…"
			detailStatus.Text = ""
			return
		end
		if item.effect then
			buy.Text = `Comprar · 💰 {Format.number(data.price)}`
			detailStatus.Text = if data.secondsLeft > 0
				then `⏱ Activa: quedan {clock(data.secondsLeft)} (comprar suma 10 min)`
				else `Dura {item.minutes or 10} min`
			detailStatus.TextColor3 = if data.secondsLeft > 0 then Theme.colors.green else Theme.colors.muted
		elseif data.equipped then
			buy.Text = "Quitármelo"
			detailStatus.Text = "✓ Lo llevas puesto"
			detailStatus.TextColor3 = Theme.colors.green
		elseif data.owned then
			buy.Text = "Ponérmelo"
			detailStatus.Text = "Ya es tuyo"
			detailStatus.TextColor3 = Theme.colors.blue
		elseif item.exclusive then
			buy.Text = if item.premium then "👑 Pase premium" else "🎟️ Se gana jugando"
			detailStatus.Text = if item.premium
				then "Premio de la fila premium del pase"
				else "Premio del pase de temporada gratis"
			detailStatus.TextColor3 = Theme.colors.yellow
			Theme.setAccent(buy, Theme.colors.disabled)
			return
		else
			buy.Text = `Comprar · 💰 {Format.number(data.price)}`
			detailStatus.Text = if item.slot == "skin"
				then "Se ve en tus bloques de la ronda"
				elseif item.slot == "tool" then "Cambia todos tus objetos de la torre"
				else "Te sigue a todas partes"
			detailStatus.TextColor3 = Theme.colors.muted
		end
		local canPay = item.slot ~= nil and data.owned or balance >= data.price
		Theme.setAccent(
			buy,
			if data.equipped then Theme.colors.orange elseif canPay then Theme.colors.green else Theme.colors.disabled
		)
		if not canPay then
			detailStatus.Text = `Te faltan 💰 {Format.number(data.price - balance)}`
			detailStatus.TextColor3 = Theme.colors.red
		end
		if item.id == dealId and not (item.slot and data.owned) and data.fullPrice then
			oldPrice.Text = `Antes 💰 {Format.number(data.fullPrice)} · −{math.floor(Shop.DEAL_DISCOUNT * 100)} %`
		end
	end

	local function choose(item: Shop.Item)
		selected = item
		if detailView then
			detailView:Destroy()
		end
		local view, model = viewport(detail, item, {
			Name = "Preview",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0, 125),
			Size = UDim2.fromOffset(210, 210),
			ZIndex = 10,
		})
		detailView, detailModel = view, model
		render()
	end

	local function apply(result: any)
		if type(result) ~= "table" or type(result.items) ~= "table" then
			return
		end
		latest = {}
		for _, data in result.items do
			if type(data) == "table" and type(data.id) == "string" then
				latest[data.id] = data
			end
		end
		if type(result.deal) == "string" then
			dealId = result.deal
		end
		if type(result.dealEndsIn) == "number" then
			dealEndsAt = os.clock() + result.dealEndsIn
		end
		render()
	end

	local function ask(action: string, id: string?, slot: string?): any
		local ok, result = pcall(function()
			return remote:InvokeServer(action, id, slot)
		end)
		if not ok then
			return nil
		end
		apply(result)
		return result
	end

	for _, card in cards do
		card.frame.Activated:Connect(function()
			Sfx.play("click")
			Theme.pop(card.frame, 0.05)
			choose(card.item)
		end)
	end

	buy.Activated:Connect(function()
		local item = selected
		local data = latest[item.id]
		if data == nil then
			return
		end
		local wasOwned = data.owned
		local result
		if item.slot and data.equipped then
			result = ask("equip", nil, item.slot)
		elseif item.slot and data.owned then
			result = ask("equip", item.id)
		else
			if item.exclusive then
				Sfx.play("error")
				local why = if item.premium then REASONS.premium else REASONS.pase
				Effects.floatText(Effects.centerOf(buy), why, Theme.colors.yellow)
				return
			end
			if coins() < data.price then
				Sfx.play("error")
				Theme.pop(buy, -0.06)
				local missing = `Te faltan {Format.number(data.price - coins())}`
				Effects.floatText(Effects.centerOf(buy), missing, Theme.colors.red)
				return
			end
			result = ask("buy", item.id)
		end
		if type(result) ~= "table" then
			return
		end
		if not result.ok then
			Sfx.play("error")
			local why = REASONS[result.reason or ""] or "No se ha podido"
			Effects.floatText(Effects.centerOf(buy), why, Theme.colors.red)
			return
		end
		Theme.pop(buy, 0.08)
		if detailView then
			Theme.pop(detailView, 0.18)
		end
		if item.slot and wasOwned then
			Sfx.play("click")
			return
		end
		-- Compra hecha: chispas del color de la rareza y, si es nuevo y épico o mejor, gran anuncio.
		local rarity = rarityOf(item)
		Sfx.play("buy")
		Effects.burstUI(Effects.centerOf(detailView or buy), rarity.color, 26)
		if item.slot and (item.rarity == "epico" or item.rarity == "legendario") then
			Sfx.play("legendary")
			Effects.bigText(`¡{item.name}!`, rarity.color, `{rarity.label} · ya lo llevas puesto`)
		elseif item.effect then
			Effects.floatText(Effects.centerOf(buy), `{item.icon} +10 min`, Theme.colors.green)
		end
	end)

	local function setOpen(value: boolean)
		panel.Visible = value
		if value then
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
			openedAt = if root then root.Position else nil
			choose(selected)
			task.spawn(ask, "info")
		end
	end
	for _, tab in TABS do
		tabButtons[tab.id].Activated:Connect(function()
			Sfx.play("click")
			current = tab.id
			choose(Shop.list(current)[1])
		end)
	end
	dealBar.Activated:Connect(function()
		local deal = Shop.item(dealId)
		if deal then
			Sfx.play("click")
			current = deal.shop
			choose(deal)
		end
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)
	task.spawn(function()
		local stats = player:WaitForChild("leaderstats", 30)
		local coinValue = if stats then stats:WaitForChild("Coins", 10) else nil
		if coinValue and coinValue:IsA("IntValue") then
			coinValue.Changed:Connect(function()
				if panel.Visible then
					render()
				end
			end)
		end
	end)

	-- Mientras está abierto: gira la ficha, baja las cuentas atrás y se cierra si te alejas.
	local elapsed = 0
	RunService.PreRender:Connect(function(dt)
		if not panel.Visible then
			return
		end
		if detailModel then
			detailModel:PivotTo(detailModel:GetPivot() * CFrame.Angles(0, dt * 0.9, 0))
		end
		elapsed += dt
		if elapsed < 1 then
			return
		end
		elapsed = 0
		for _, data in latest do
			if type(data.secondsLeft) == "number" and data.secondsLeft > 0 then
				data.secondsLeft -= 1
			end
		end
		render()
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
		if openedAt and root and (root.Position - openedAt).Magnitude > CLOSE_DISTANCE then
			setOpen(false)
		end
	end)

	-- ----- Pociones activas: pastillas con cuenta atrás debajo del marcador -----
	local chips = Theme.new("Frame", {
		Name = "PotionChips",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 74),
		Size = UDim2.fromOffset(600, 30),
		BackgroundTransparency = 1,
	}, gui)
	Theme.new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.Name,
	}, chips)
	local endsAt: { [string]: number } = {}
	local function readPotions()
		table.clear(endsAt)
		local raw = player:GetAttribute("Potions")
		if type(raw) == "string" then
			local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
			if ok and type(decoded) == "table" then
				for id, left in decoded do
					if type(left) == "number" and left > 0 then
						endsAt[id] = os.clock() + left
					end
				end
			end
		end
	end
	local function drawChips()
		local inRound = player:GetAttribute("InTowerRound") == true
		chips.Visible = not inRound -- en la ronda ya está la barra de la ronda en ese sitio
		for _, child in chips:GetChildren() do
			if child:IsA("Frame") and endsAt[child.Name] == nil then
				child:Destroy()
			end
		end
		for id, ends in endsAt do
			local item = Shop.item(id)
			local left = ends - os.clock()
			if item == nil or left <= 0 then
				continue
			end
			local chip = chips:FindFirstChild(id) :: Frame?
			if chip == nil then
				local made = Theme.panel(chips, {
					Name = id,
					Size = UDim2.fromOffset(118, 30),
					BackgroundTransparency = 0.2,
				})
				local stroke = made:FindFirstChildOfClass("UIStroke")
				if stroke then
					stroke.Color = rgb(item.color, Theme.colors.purple)
				end
				Theme.label(made, {
					Name = "Text",
					Size = UDim2.fromScale(1, 1),
					Text = "",
				}, 16)
				chip = made
				Theme.pop(made, 0.2)
			end
			local text = (chip :: Frame):FindFirstChild("Text") :: TextLabel
			text.Text = `{item.icon} {clock(left)}`
			text.TextColor3 = if left < 60 then Theme.colors.red else Theme.colors.text
		end
	end
	player:GetAttributeChangedSignal("Potions"):Connect(function()
		readPotions()
		drawChips()
		if panel.Visible then
			task.spawn(ask, "info")
		end
	end)
	readPotions()
	task.spawn(function()
		while true do
			task.wait(1)
			drawChips()
		end
	end)

	return function(tab: string)
		current = if tab == "cristales" then "cristales" else "pociones"
		if selected.shop ~= current then
			selected = Shop.list(current)[1]
		end
		setOpen(true)
	end
end

return CoinShopUI
