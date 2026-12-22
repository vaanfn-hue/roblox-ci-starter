--!strict
-- RobuxShopUI: la tienda de Robux. Un botón 🛒 en el marcador de arriba abre un panel con los pases
-- y productos que ya tienen id (Monetization). Si no hay ninguno a la venta, el botón no aparece.
-- Aquí solo se muestra y se abre la ventana de compra de Roblox: lo que se entrega lo decide el
-- servidor (MonetizationService) con el recibo.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local player = Players.LocalPlayer

local RobuxShopUI = {}

local ROW_HEIGHT = 76
local OWNED = "Tienes ✓"

-- Precio en Robux desde Roblox (puede tardar o fallar: entonces se enseña "R$ ?").
local function priceOf(id: number, infoType: Enum.InfoType): number?
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id, infoType)
	end)
	if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
		return info.PriceInRobux
	end
	return nil
end
RobuxShopUI.priceOf = priceOf -- también lo usa el pase de temporada

-- Devuelve una función que abre el panel (la usan los puestos del mercado), o nil si no hay nada a la venta.
function RobuxShopUI.start(gui: ScreenGui, hud: Frame): (() -> ())?
	local passes, products = Monetization.forSale()
	if #passes + #products == 0 then
		return nil -- nada a la venta todavía (ids sin poner): ni botón ni panel
	end

	-- ----- Botón del marcador -----
	local open = Theme.button(hud, Theme.colors.green, {
		Name = "RobuxShop",
		LayoutOrder = 10,
		Size = UDim2.fromOffset(52, 52),
		Text = "",
	})
	Theme.icon(open, Theme.icons.cart, 40, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = open.ZIndex + 1,
	})

	-- ----- Panel -----
	local panel = Theme.panel(gui, {
		Name = "RobuxShopPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 84 + (#passes + #products) * (ROW_HEIGHT + 8)),
		BackgroundTransparency = 0.06,
		Visible = false,
		ZIndex = 8,
	})
	local border = panel:FindFirstChildOfClass("UIStroke") :: UIStroke
	border.Color = Theme.colors.green
	border.Transparency = 0.2
	border.Thickness = 2
	Theme.padding(panel, 14)
	Theme.badge(panel, Theme.icons.cart, Theme.colors.green, 40, { ZIndex = 9 })
	Theme.title(panel, {
		Position = UDim2.fromOffset(50, 0),
		Size = UDim2.new(1, -100, 0, 40),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "Tienda",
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

	local list = Theme.new("Frame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 54),
		Size = UDim2.new(1, 0, 1, -54),
		BackgroundTransparency = 1,
		ZIndex = 9,
	}, panel)
	Theme.new("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	local passButtons: { [string]: TextButton } = {}

	local function row(order: number, icon: string, name: string, description: string, color: Color3): TextButton
		local frame = Theme.panel(list, {
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundTransparency = 0.3,
			ZIndex = 9,
		})
		Theme.badge(frame, icon, color, 56, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 10, 0.5, 0),
			ZIndex = 10,
		})
		Theme.title(frame, {
			Position = UDim2.fromOffset(78, 10),
			Size = UDim2.new(1, -220, 0, 28),
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = name,
			ZIndex = 10,
		}, 22)
		Theme.label(frame, {
			Position = UDim2.fromOffset(78, 40),
			Size = UDim2.new(1, -220, 0, 28),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			TextColor3 = Theme.colors.muted,
			FontFace = Font.new(Theme.FONT, Enum.FontWeight.Medium),
			Text = description,
			ZIndex = 10,
		}, 14)
		return Theme.button(frame, Theme.colors.green, {
			Name = "Buy",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(120, 46),
			Text = "R$ …",
			ZIndex = 10,
		})
	end

	local order = 0
	for _, pass in passes do
		order += 1
		local buy = row(order, pass.icon, pass.name, pass.description, Theme.colors.gold)
		passButtons[pass.key] = buy
		task.spawn(function()
			local price = priceOf(pass.id, Enum.InfoType.GamePass)
			if buy.Text ~= OWNED then
				buy.Text = if price then `R$ {price}` else "R$ ?"
			end
		end)
		buy.Activated:Connect(function()
			if buy.Text == OWNED then
				return
			end
			Sfx.play("click")
			MarketplaceService:PromptGamePassPurchase(player, pass.id)
		end)
	end
	for _, product in products do
		order += 1
		local buy = row(order, product.icon, product.name, product.description, Theme.colors.yellow)
		task.spawn(function()
			local price = priceOf(product.id, Enum.InfoType.Product)
			buy.Text = if price then `R$ {price}` else "R$ ?"
		end)
		buy.Activated:Connect(function()
			Sfx.play("click")
			MarketplaceService:PromptProductPurchase(player, product.id)
		end)
	end

	-- Pases que ya tiene: el botón cambia a "Tienes" y no se puede volver a comprar.
	local function refreshOwned()
		local multiplier = player:GetAttribute("PassMultiplier")
		local owned = {
			x2 = type(multiplier) == "number" and multiplier > 1,
			dorados = player:GetAttribute("GoldBlocks") == true,
			premium = player:GetAttribute("PremiumPass") == true,
		}
		for key, button in passButtons do
			if owned[key] then
				button.Text = OWNED
				Theme.setAccent(button, Theme.colors.disabled)
			end
		end
	end
	player:GetAttributeChangedSignal("PassMultiplier"):Connect(refreshOwned)
	player:GetAttributeChangedSignal("GoldBlocks"):Connect(refreshOwned)
	player:GetAttributeChangedSignal("PremiumPass"):Connect(refreshOwned)
	task.delay(3, refreshOwned) -- después de que lleguen los precios

	local function setOpen(value: boolean)
		panel.Visible = value
		if value then
			Theme.pop(panel, 0.05)
			refreshOwned()
		end
	end
	open.Activated:Connect(function()
		Sfx.play("click")
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)
	return function()
		setOpen(true)
	end
end

return RobuxShopUI
