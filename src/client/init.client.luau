--!strict
-- Interfaz del juego: botón de mejora y botón de rebirth, con atajos de teclado/mando
-- (Input Action System). El cliente solo muestra datos y PIDE acciones; quien decide es el servidor.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Economy = require(ReplicatedStorage.Shared.Economy)
local Format = require(ReplicatedStorage.Shared.Format)
local Pets = require(ReplicatedStorage.Shared.Pets)
local PetsUI = require(script.PetsUI)
local PetWorld = require(script.PetWorld)
local RoundResultsUI = require(script.RoundResultsUI)
local TowerClient = require(script.TowerClient)
local ZonesClient = require(script.ZonesClient)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local buyUpgradeRemote = remotes:WaitForChild("BuyUpgrade") :: RemoteFunction
local rebirthRemote = remotes:WaitForChild("Rebirth") :: RemoteFunction

local COLOR_OK = Color3.fromRGB(46, 160, 67)
local COLOR_DISABLED = Color3.fromRGB(90, 90, 90)
local COLOR_ERROR = Color3.fromRGB(200, 60, 60)
local COLOR_REBIRTH = Color3.fromRGB(140, 70, 200)
local COLOR_CONFIRM = Color3.fromRGB(220, 140, 30)

local CONFIRM_SECONDS = 3 -- el rebirth pide una segunda pulsación en este tiempo

-- ===== Construcción de la interfaz =====

local gui = Instance.new("ScreenGui")
gui.Name = "Shop"
gui.ResetOnSpawn = false

type ActionButton = {
	button: TextButton,
	title: TextLabel,
	detail: TextLabel,
	hint: TextLabel,
}

local function makeLabel(parent: Instance, name: string, position: UDim2, size: UDim2, bold: boolean): TextLabel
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
	label.ZIndex = 2
	label.Parent = parent
	return label
end

local function makeActionButton(name: string, anchor: Vector2, position: UDim2, scale: Vector2): ActionButton
	local button = Instance.new("TextButton")
	button.Name = name
	button.AnchorPoint = anchor
	button.Position = position
	button.Size = UDim2.fromScale(scale.X, scale.Y)
	button.BackgroundColor3 = COLOR_DISABLED
	button.AutoButtonColor = true
	button.Text = ""
	button.Parent = gui

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MinSize = Vector2.new(200, 64)
	sizeLimit.MaxSize = Vector2.new(420, 110)
	sizeLimit.Parent = button

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = button

	local title = makeLabel(button, "Title", UDim2.fromScale(0.05, 0.08), UDim2.fromScale(0.9, 0.48), true)
	local detail = makeLabel(button, "Price", UDim2.fromScale(0.05, 0.56), UDim2.fromScale(0.9, 0.34), false)
	local hint = makeLabel(button, "Hint", UDim2.new(1, -8, 0, -4), UDim2.fromOffset(44, 28), true)
	hint.AnchorPoint = Vector2.new(1, 1)
	hint.BackgroundTransparency = 0.2
	hint.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	local hintCorner = Instance.new("UICorner")
	hintCorner.CornerRadius = UDim.new(0, 6)
	hintCorner.Parent = hint

	return { button = button, title = title, detail = detail, hint = hint }
end

-- Botón de mejora: abajo en el centro.
local upgrade =
	makeActionButton("BuyUpgradeButton", Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -24), Vector2.new(0.32, 0.12))

-- Botón de rebirth: a la derecha, a media altura (en móvil no tapa el botón de saltar).
local rebirth =
	makeActionButton("RebirthButton", Vector2.new(1, 0.5), UDim2.new(1, -16, 0.5, 0), Vector2.new(0.24, 0.12))

-- Botón de mascotas: a la izquierda, a media altura.
local petsButton =
	makeActionButton("PetsButton", Vector2.new(0, 0.5), UDim2.new(0, 16, 0.5, 0), Vector2.new(0.18, 0.12))
petsButton.button.BackgroundColor3 = Color3.fromRGB(50, 110, 200)
petsButton.title.Text = "Mascotas"
petsButton.detail.Text = "x1"

-- Barra de progreso hacia el rebirth, dentro del botón.
local progressBar = Instance.new("Frame")
progressBar.Name = "Progress"
progressBar.BackgroundColor3 = COLOR_REBIRTH
progressBar.BorderSizePixel = 0
progressBar.Size = UDim2.fromScale(0, 1)
progressBar.ZIndex = 1
progressBar.Parent = rebirth.button
local progressCorner = Instance.new("UICorner")
progressCorner.CornerRadius = UDim.new(0, 14)
progressCorner.Parent = progressBar

gui.Parent = player:WaitForChild("PlayerGui")

-- ===== Entrada (Input Action System) =====

local context = Instance.new("InputContext")
context.Name = "ShopContext"

-- Crea una acción con tecla, botón de mando y botón en pantalla, y mantiene la pista de la tecla.
local function makeAction(name: string, key: Enum.KeyCode, padKey: Enum.KeyCode, ui: ActionButton): InputAction
	local action = Instance.new("InputAction")
	action.Name = name
	action.Parent = context

	local function bind(bindingName: string, configure: (InputBinding) -> ())
		local binding = Instance.new("InputBinding")
		binding.Name = bindingName
		configure(binding)
		binding.Parent = action
	end
	bind("KeyboardBinding", function(b)
		b.KeyCode = key
	end)
	bind("GamepadBinding", function(b)
		b.KeyCode = padKey
	end)
	bind("TouchBinding", function(b)
		b.UIButton = ui.button -- también sirve para hacer clic con el ratón
	end)

	local function updateHint()
		local binding = action.PreferredBinding
		if binding and binding.KeyCode ~= Enum.KeyCode.None then
			ui.hint.Text = UserInputService:GetStringForKeyCode(binding.KeyCode)
			ui.hint.Visible = ui.hint.Text ~= ""
		else
			ui.hint.Visible = false -- en táctil, el propio botón ya es la acción
		end
	end
	action:GetPropertyChangedSignal("PreferredBinding"):Connect(updateHint)
	updateHint()
	return action
end

local upgradeAction = makeAction("BuyUpgrade", Enum.KeyCode.E, Enum.KeyCode.ButtonX, upgrade)
local rebirthAction = makeAction("Rebirth", Enum.KeyCode.R, Enum.KeyCode.ButtonY, rebirth)
local petsAction = makeAction("TogglePets", Enum.KeyCode.P, Enum.KeyCode.DPadUp, petsButton)

context.Parent = player:WaitForChild("PlayerScripts")

-- ===== Estado: se lee de leaderstats, que el servidor mantiene al día =====

local leaderstats = player:WaitForChild("leaderstats")
local coinsValue = leaderstats:WaitForChild("Coins") :: IntValue
local upgradesValue = leaderstats:WaitForChild("Upgrades") :: IntValue
local rebirthsValue = leaderstats:WaitForChild("Rebirths") :: IntValue

local function wallet(): Economy.Wallet
	return { coins = coinsValue.Value, upgrades = upgradesValue.Value, rebirths = rebirthsValue.Value }
end

local flashing: { [TextButton]: boolean } = {}
local confirmUntil = 0 -- hasta cuándo vale la segunda pulsación del rebirth

local function multiplierText(rebirths: number): string
	return `x{Format.decimal(1 + rebirths * Economy.REBIRTH_BONUS, 2)}`
end

local function refresh()
	local w = wallet()

	local price = Economy.nextUpgradePrice(w)
	local petMultiplier = player:GetAttribute("PetMultiplier")
	local zoneMultiplier = player:GetAttribute("ZoneMultiplier")
	local gain = Economy.nextUpgradeIncome(w)
		* Economy.incomeMultiplier(w)
		* (if type(petMultiplier) == "number" then petMultiplier else 1)
		* (if type(zoneMultiplier) == "number" then zoneMultiplier else 1)
	local gainText = if gain < 100 then Format.decimal(gain, 1) else Format.number(gain)
	upgrade.title.Text = `Mejora {w.upgrades + 1}  ·  +{gainText}/s`
	upgrade.detail.Text = `{Format.number(price)} monedas`
	if not flashing[upgrade.button] then
		upgrade.button.BackgroundColor3 = if Economy.canAfford(w, price) then COLOR_OK else COLOR_DISABLED
	end

	local cost = Economy.rebirthCost(w)
	local ready = Economy.canAfford(w, cost)
	progressBar.Size = UDim2.fromScale(Economy.rebirthProgress(w), 1)
	progressBar.Visible = not ready
	if flashing[rebirth.button] then
		return
	end
	if os.clock() < confirmUntil then
		rebirth.title.Text = "¿Seguro?"
		rebirth.detail.Text = "Pulsa otra vez: pierdes monedas y mejoras"
		rebirth.button.BackgroundColor3 = COLOR_CONFIRM
	else
		rebirth.title.Text = `Rebirth  {multiplierText(w.rebirths)} → {multiplierText(w.rebirths + 1)}`
		rebirth.detail.Text = `{Format.number(w.coins)} / {Format.number(cost)}`
		rebirth.button.BackgroundColor3 = if ready then COLOR_REBIRTH else COLOR_DISABLED
	end
end

coinsValue.Changed:Connect(refresh)
upgradesValue.Changed:Connect(refresh)
rebirthsValue.Changed:Connect(refresh)
player:GetAttributeChangedSignal("PetMultiplier"):Connect(refresh)
player:GetAttributeChangedSignal("ZoneMultiplier"):Connect(refresh)
refresh()

-- ===== Mascotas =====

-- Las mascotas equipadas de todos los jugadores, en 3D siguiendo a su dueño.
PetWorld.start()

-- Zonas: barrera, cartel, indicador de zona y mensajes del servidor.
ZonesClient.start(gui)

-- Minijuego Torres del Caos: cartel, marcador y empujones.
TowerClient.start(gui)
RoundResultsUI.start(gui)

local petsPanel = PetsUI.mount(gui, {
	coins = coinsValue,
	onStateChanged = function(state)
		petsButton.detail.Text = `x{Format.decimal(Pets.multiplier(state), 2)} · {#state.equipped}/{Pets.MAX_EQUIPPED}`
	end,
})

petsAction.Pressed:Connect(function()
	petsPanel.toggle()
end)

local function flash(ui: ActionButton, message: string)
	flashing[ui.button] = true
	ui.detail.Text = message
	ui.button.BackgroundColor3 = COLOR_ERROR
	task.delay(0.8, function()
		flashing[ui.button] = nil
		refresh()
	end)
end

-- Llama al servidor y muestra el motivo si rechaza la petición.
local function request(remote: RemoteFunction, ui: ActionButton)
	local ok, result = pcall(function()
		return remote:InvokeServer()
	end)
	if not ok or type(result) ~= "table" then
		flash(ui, "Error, inténtalo otra vez")
	elseif not result.ok then
		flash(ui, if result.reason == "dinero" then "No tienes suficiente" else "Espera un momento")
	end
	-- Si salió bien, leaderstats cambia y refresh() actualiza los botones.
end

-- ===== Mejora =====

local buyingUpgrade = false

upgradeAction.Pressed:Connect(function()
	if buyingUpgrade then
		return
	end
	local w = wallet()
	local price = Economy.nextUpgradePrice(w)
	if not Economy.canAfford(w, price) then
		flash(upgrade, `Te faltan {Format.number(price - w.coins)}`)
		return
	end
	buyingUpgrade = true
	request(buyUpgradeRemote, upgrade)
	buyingUpgrade = false
end)

-- ===== Rebirth (con confirmación, porque reinicia el progreso) =====

local rebirthing = false

rebirthAction.Pressed:Connect(function()
	if rebirthing then
		return
	end
	local w = wallet()
	local cost = Economy.rebirthCost(w)
	if not Economy.canAfford(w, cost) then
		confirmUntil = 0
		flash(rebirth, `Te faltan {Format.number(cost - w.coins)}`)
		return
	end

	if os.clock() >= confirmUntil then
		-- Primera pulsación: pedir confirmación durante unos segundos.
		local thisConfirm = os.clock() + CONFIRM_SECONDS
		confirmUntil = thisConfirm
		refresh()
		task.delay(CONFIRM_SECONDS, function()
			if confirmUntil == thisConfirm then
				confirmUntil = 0
				refresh()
			end
		end)
		return
	end

	-- Segunda pulsación a tiempo: hacer el rebirth.
	confirmUntil = 0
	rebirthing = true
	request(rebirthRemote, rebirth)
	rebirthing = false
	refresh()
end)
