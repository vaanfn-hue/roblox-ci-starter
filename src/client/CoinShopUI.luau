--!strict
-- CoinShopUI: el panel de las tiendas de monedas (puestos de Pociones y Cristales de la plaza) y las
-- pastillas de las pociones activas con su cuenta atrás, debajo del marcador.
-- Aquí solo se muestra y se pide: cobrar y dar lo decide el servidor (ShopService).

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local Shop = require(ReplicatedStorage.Shared.Shop)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Shop") :: RemoteFunction

local CoinShopUI = {}

type Row = { frame: Frame, buy: TextButton, item: Shop.Item, detail: TextLabel }

local ROW_HEIGHT = 78
local REASONS: { [string]: string } = {
	dinero = "No tienes monedas suficientes",
	lleno = "Ya tienes el máximo de tiempo (60 min)",
	tienes = "Ya lo tienes",
	rapido = "Espera un momento",
}

local TABS = {
	{ id = "pociones", title = "Pociones", icon = "🧪", color = Theme.colors.purple },
	{ id = "cristales", title = "Cristales", icon = "💎", color = Theme.colors.blue },
}

local function clock(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

-- Devuelve una función que abre el panel en una pestaña ("pociones" o "cristales").
function CoinShopUI.start(gui: ScreenGui): (tab: string) -> ()
	local rowsCount = math.max(#Shop.list("pociones"), #Shop.list("cristales"))
	local panel = Theme.panel(gui, {
		Name = "CoinShopPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(580, 136 + rowsCount * (ROW_HEIGHT + 8)),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Transparency = 0.2
	border.Thickness = 2
	Theme.padding(panel, 14)
	local badge = Theme.badge(panel, "🧪", Theme.colors.purple, 40, { ZIndex = 9 })
	local title = Theme.title(panel, {
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -100, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Pociones",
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

	local tabBar = Theme.new("Frame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.new(1, 0, 0, 40),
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

	local list = Theme.new("Frame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 100),
		Size = UDim2.new(1, 0, 1, -100),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	-- Una fila por objeto (se crean todas y se enseñan las de la pestaña abierta).
	local rows: { Row } = {}
	for order, item in Shop.ITEMS do
		local color = if item.effect then Theme.colors.purple else Theme.colors.blue
		local frame = Theme.panel(list, {
			Name = item.id,
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundTransparency = 0.3,
			Visible = false,
			ZIndex = 9,
		})
		Theme.badge(frame, item.icon, color, 56, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			ZIndex = 10,
		})
		Theme.title(frame, {
			Position = UDim2.fromOffset(78, 8),
			Size = UDim2.new(1, -230, 0, 28),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = item.name,
			ZIndex = 10,
		}, 22)
		local detail = Theme.label(frame, {
			Position = UDim2.fromOffset(78, 38),
			Size = UDim2.new(1, -230, 0, 32),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			TextColor3 = Theme.colors.muted,
			FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
			Text = item.description,
			ZIndex = 10,
		}, 14)
		local buy = Theme.button(frame, Theme.colors.green, {
			Name = "Buy",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(130, 48),
			Text = "…",
			ZIndex = 10,
		})
		table.insert(rows, { frame = frame, buy = buy, item = item, detail = detail })
	end

	local current = "pociones"
	local latest: { [string]: any } = {}

	local function floatText(text: string, color: Color3)
		local camera = workspace.CurrentCamera
		local center = if camera then camera.ViewportSize / 2 else Vector2.new(400, 300)
		Effects.floatText(center, text, color)
	end

	local function render()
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
		for _, row in rows do
			row.frame.Visible = row.item.shop == current
			local data = latest[row.item.id]
			if data == nil then
				row.buy.Text = "…"
				continue
			end
			local price = `💰 {Format.number(data.price)}`
			if row.item.effect then
				row.buy.Text = price
				Theme.setAccent(row.buy, Theme.colors.green)
				row.detail.Text = if data.secondsLeft > 0
					then `{row.item.description} · activa {clock(data.secondsLeft)}`
					else row.item.description
			elseif data.equipped then
				row.buy.Text = "Quitar"
				Theme.setAccent(row.buy, Theme.colors.orange)
			elseif data.owned then
				row.buy.Text = "Ponerse"
				Theme.setAccent(row.buy, Theme.colors.blue)
			else
				row.buy.Text = price
				Theme.setAccent(row.buy, Theme.colors.green)
			end
		end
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

	for _, row in rows do
		row.buy.Activated:Connect(function()
			local data = latest[row.item.id]
			if data == nil then
				return
			end
			local result
			if row.item.slot and data.equipped then
				result = ask("equip", nil, row.item.slot)
			elseif row.item.slot and data.owned then
				result = ask("equip", row.item.id)
			else
				result = ask("buy", row.item.id)
			end
			if type(result) ~= "table" then
				return
			end
			if result.ok then
				Sfx.play("buy")
				Theme.pop(row.frame, 0.06)
			else
				Sfx.play("error")
				floatText(REASONS[result.reason or ""] or "No se ha podido", Theme.colors.red)
			end
		end)
	end

	local function setOpen(value: boolean)
		panel.Visible = value
		if value then
			render()
			task.spawn(ask, "info")
		end
	end
	for _, tab in TABS do
		tabButtons[tab.id].Activated:Connect(function()
			Sfx.play("click")
			current = tab.id
			render()
		end)
	end
	close.Activated:Connect(function()
		setOpen(false)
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
					stroke.Color = Theme.colors.purple
				end
				Theme.label(made, {
					Name = "Text",
					Size = UDim2.fromScale(1, 1),
					Text = "",
				}, 16)
				chip = made
			end
			local text = (chip :: Frame):FindFirstChild("Text") :: TextLabel
			text.Text = `{item.icon} {clock(left)}`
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
			if panel.Visible and current == "pociones" then
				for id, data in latest do
					if type(data.secondsLeft) == "number" and data.secondsLeft > 0 then
						latest[id].secondsLeft -= 1
					end
				end
				render()
			end
		end
	end)
	return function(tab: string)
		current = if tab == "cristales" then "cristales" else "pociones"
		setOpen(true)
	end
end

return CoinShopUI
