--!strict
-- Tienda de mejoras: botón en pantalla + atajo de teclado/mando (Input Action System).
-- El cliente solo muestra precios y PIDE comprar; quien decide es el servidor.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Format = require(ReplicatedStorage.Shared.Format)

local player = Players.LocalPlayer
local buyUpgradeRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("BuyUpgrade") :: RemoteFunction

local COLOR_OK = Color3.fromRGB(46, 160, 67)
local COLOR_DISABLED = Color3.fromRGB(90, 90, 90)
local COLOR_ERROR = Color3.fromRGB(200, 60, 60)

-- ===== Interfaz =====

local gui = Instance.new("ScreenGui")
gui.Name = "Shop"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false

local button = Instance.new("TextButton")
button.Name = "BuyUpgradeButton"
button.AnchorPoint = Vector2.new(0.5, 1)
button.Position = UDim2.new(0.5, 0, 1, -24)
button.Size = UDim2.fromScale(0.32, 0.12)
button.BackgroundColor3 = COLOR_DISABLED
button.AutoButtonColor = true
button.Text = ""
button.Parent = gui

local sizeLimit = Instance.new("UISizeConstraint")
sizeLimit.MinSize = Vector2.new(220, 64)
sizeLimit.MaxSize = Vector2.new(420, 110)
sizeLimit.Parent = button

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 14)
corner.Parent = button

local function makeLabel(name: string, position: UDim2, size: UDim2, bold: boolean): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.FontFace = Font.new(
		"rbxasset://fonts/families/GothamSSm.json",
		if bold then Enum.FontWeight.Bold else Enum.FontWeight.Medium
	)
	label.Parent = button
	return label
end

local titleLabel = makeLabel("Title", UDim2.fromScale(0.05, 0.08), UDim2.fromScale(0.9, 0.48), true)
local priceLabel = makeLabel("Price", UDim2.fromScale(0.05, 0.56), UDim2.fromScale(0.9, 0.34), false)
local hintLabel = makeLabel("Hint", UDim2.new(1, -8, 0, -4), UDim2.fromOffset(44, 28), true)
hintLabel.AnchorPoint = Vector2.new(1, 1)
hintLabel.BackgroundTransparency = 0.2
hintLabel.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
local hintCorner = Instance.new("UICorner")
hintCorner.CornerRadius = UDim.new(0, 6)
hintCorner.Parent = hintLabel

gui.Parent = player:WaitForChild("PlayerGui")

-- ===== Entrada: una acción con botón en pantalla, tecla E y botón X del mando =====

local context = Instance.new("InputContext")
context.Name = "ShopContext"

local action = Instance.new("InputAction")
action.Name = "BuyUpgrade"
action.Parent = context

local function bind(name: string, configure: (InputBinding) -> ())
	local binding = Instance.new("InputBinding")
	binding.Name = name
	configure(binding)
	binding.Parent = action
end
bind("KeyboardBinding", function(b)
	b.KeyCode = Enum.KeyCode.E
end)
bind("GamepadBinding", function(b)
	b.KeyCode = Enum.KeyCode.ButtonX
end)
bind("TouchBinding", function(b)
	b.UIButton = button -- también sirve para hacer clic con el ratón
end)

context.Parent = player:WaitForChild("PlayerScripts")

-- Pista de la tecla según el dispositivo que se esté usando (se actualiza al cambiar).
local function updateHint()
	local binding = action.PreferredBinding
	if binding and binding.KeyCode ~= Enum.KeyCode.None then
		hintLabel.Text = UserInputService:GetStringForKeyCode(binding.KeyCode)
		hintLabel.Visible = hintLabel.Text ~= ""
	else
		hintLabel.Visible = false -- en táctil, el propio botón ya es la acción
	end
end
action:GetPropertyChangedSignal("PreferredBinding"):Connect(updateHint)
updateHint()

-- ===== Estado: se lee de leaderstats, que el servidor mantiene al día =====

local leaderstats = player:WaitForChild("leaderstats")
local coinsValue = leaderstats:WaitForChild("Coins") :: IntValue
local upgradesValue = leaderstats:WaitForChild("Upgrades") :: IntValue
local rebirthsValue = leaderstats:WaitForChild("Rebirths") :: IntValue

local flashing = false

local function wallet(): Economy.Wallet
	return { coins = coinsValue.Value, upgrades = upgradesValue.Value, rebirths = rebirthsValue.Value }
end

local function refresh()
	local w = wallet()
	local price = Economy.nextUpgradePrice(w)
	local gain = Economy.nextUpgradeIncome(w) * Economy.incomeMultiplier(w)
	titleLabel.Text = `Mejora {w.upgrades + 1}  ·  +{Format.number(gain)}/s`
	priceLabel.Text = `{Format.number(price)} monedas`
	if not flashing then
		button.BackgroundColor3 = if Economy.canAfford(w, price) then COLOR_OK else COLOR_DISABLED
	end
end

coinsValue.Changed:Connect(refresh)
upgradesValue.Changed:Connect(refresh)
rebirthsValue.Changed:Connect(refresh)
refresh()

local function flash(message: string)
	flashing = true
	priceLabel.Text = message
	button.BackgroundColor3 = COLOR_ERROR
	task.delay(0.6, function()
		flashing = false
		refresh()
	end)
end

-- ===== Compra =====

local buying = false

action.Pressed:Connect(function()
	if buying then
		return
	end
	local w = wallet()
	local price = Economy.nextUpgradePrice(w)
	if not Economy.canAfford(w, price) then
		flash(`Te faltan {Format.number(price - w.coins)}`)
		return
	end

	buying = true
	local ok, result = pcall(function()
		return buyUpgradeRemote:InvokeServer()
	end)
	buying = false

	if not ok or type(result) ~= "table" then
		flash("Error, inténtalo otra vez")
	elseif not result.ok then
		flash(if result.reason == "dinero" then "No tienes suficiente" else "Espera un momento")
	end
	-- Si salió bien, leaderstats cambia y refresh() actualiza el botón.
end)
