--!strict
-- Interfaz principal: marcador de monedas y victorias arriba, y abajo la barra de acciones
-- (JUGAR en grande, y mejora, rebirth y mascotas alrededor) con atajos de teclado/mando (Input Action System).
-- El cliente solo muestra datos y PIDE acciones; quien decide es el servidor.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Announcer = require(script.Announcer)
local Economy = require(ReplicatedStorage.Shared.Economy)
local Effects = require(script.Effects)
local Format = require(ReplicatedStorage.Shared.Format)
local Pets = require(ReplicatedStorage.Shared.Pets)
local PetsUI = require(script.PetsUI)
local PetWorld = require(script.PetWorld)
local EggStands = require(script.EggStands)
local LobbyClient = require(script.LobbyClient)
local LobbyLife = require(script.LobbyLife)
local LightBudget = require(script.LightBudget)
local CoinShopUI = require(script.CoinShopUI)
local MarketStalls = require(script.MarketStalls)
local RoundResultsUI = require(script.RoundResultsUI)
local TutorialUI = require(script.TutorialUI)
local RobuxShopUI = require(script.RobuxShopUI)
local SettingsUI = require(script.SettingsUI)
local AchievementsUI = require(script.AchievementsUI)
local QuestsUI = require(script.QuestsUI)
local SeasonPassUI = require(script.SeasonPassUI)
local Sfx = require(script.Sfx)
local Theme = require(script.Theme)
local TowerClient = require(script.TowerClient)
local TowerInventory = require(script.TowerInventory)
local TowerPreview = require(script.TowerPreview)
local SpectateUI = require(script.SpectateUI)
local TowerMapClient = require(script.TowerMapClient)
local TowerAim = require(script.TowerAim)
local TowerFeel = require(script.TowerFeel)
local TowerHeld = require(script.TowerHeld)
local UiPolish = require(script.UiPolish)
local UnlocksUI = require(script.UnlocksUI)
local Toast = require(script.Toast)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local buyUpgradeRemote = remotes:WaitForChild("BuyUpgrade") :: RemoteFunction
local rebirthRemote = remotes:WaitForChild("Rebirth") :: RemoteFunction

local COLOR_UPGRADE = Theme.colors.green
local COLOR_REBIRTH = Theme.colors.purple
local COLOR_PETS = Theme.colors.blue
local COLOR_PLAY = Theme.colors.orange
local COLOR_CONFIRM = Theme.colors.orange

local CONFIRM_SECONDS = 3 -- el rebirth pide una segunda pulsación en este tiempo

-- ===== Construcción de la interfaz =====

local gui = Instance.new("ScreenGui")
gui.Name = "Shop"
gui.ResetOnSpawn = false
Theme.autoScale(gui)

Effects.start()

-- ----- Marcador de arriba: monedas (con ingresos por segundo), victorias y rebirths -----

local hud = Theme.new("Frame", {
	Name = "Hud",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 10),
	Size = UDim2.fromOffset(820, 58),
	BackgroundTransparency = 1,
}, gui)
Theme.new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	Padding = UDim.new(0, 10),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, hud)
Theme.topRow(hud, gui, 10)

local function pill(
	name: string,
	order: number,
	width: number,
	image: string,
	color: Color3
): (Frame, TextLabel, ImageLabel)
	local frame = Theme.panel(hud, { Name = name, LayoutOrder = order, Size = UDim2.fromOffset(width, 58) })
	-- El icono sobresale por la izquierda, como una moneda pegada al marcador.
	local icon = Theme.icon(frame, image, 68, {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -18, 0.5, 0),
		ZIndex = 2,
	})
	local value = Theme.title(frame, {
		Name = "Value",
		Position = UDim2.fromOffset(56, 4),
		Size = UDim2.new(1, -64, 0, 34),
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "0",
	}, 34)
	Theme.gradient(value, Color3.new(1, 1, 1), color:Lerp(Color3.new(1, 1, 1), 0.45))
	return frame, value, icon
end

local coinsPill, coinsText, coinIcon = pill("Coins", 1, 270, Theme.icons.coin, Theme.colors.gold)
local incomeText = Theme.label(coinsPill, {
	Name = "Income",
	Position = UDim2.fromOffset(56, 37),
	Size = UDim2.new(1, -64, 0, 16),
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Theme.colors.green,
}, 15)
local winsPill, winsText, winsIcon = pill("Wins", 2, 140, Theme.icons.trophy, Theme.colors.yellow)
local rebirthPill, rebirthText, rebirthIcon = pill("Rebirths", 3, 140, Theme.icons.rebirth, COLOR_REBIRTH)

-- ----- Barra de acciones de abajo -----

local actions = Theme.new("Frame", {
	Name = "Actions",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -14),
	Size = UDim2.fromOffset(860, 116),
	BackgroundTransparency = 1,
}, gui)
Theme.new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	Padding = UDim.new(0, 12),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, actions)

type ActionButton = {
	button: TextButton,
	badge: Frame,
	title: TextLabel,
	detail: TextLabel,
	hint: TextLabel,
	accent: Color3,
}

local BADGE_TEXT_LEFT = 70 -- dónde empieza el texto a la derecha del icono

local function setMaxText(label: TextLabel, size: number)
	local limit = label:FindFirstChildOfClass("UITextSizeConstraint")
	if limit then
		limit.MaxTextSize = size
	end
end

-- Coloca lo de dentro de un botón: estrecho (icono arriba y texto debajo) o ancho (texto a la derecha).
local function layoutButton(ui: ActionButton, width: number, height: number)
	local narrow = width < 120
	local middle = height / 2
	local align = if narrow then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
	ui.button.Size = UDim2.fromOffset(width, height)
	ui.badge.Size = if narrow then UDim2.fromOffset(42, 42) else UDim2.fromOffset(50, 50)
	ui.badge.AnchorPoint = if narrow then Vector2.new(0.5, 0) else Vector2.new(0, 0.5)
	ui.badge.Position = if narrow then UDim2.new(0.5, 0, 0, 6) else UDim2.new(0, 10, 0.5, 0)
	ui.title.Position = if narrow then UDim2.fromOffset(4, 50) else UDim2.fromOffset(BADGE_TEXT_LEFT, middle - 33)
	ui.title.Size = if narrow then UDim2.new(1, -8, 0, 20) else UDim2.new(1, -BADGE_TEXT_LEFT - 10, 0, 32)
	ui.title.TextXAlignment = align
	setMaxText(ui.title, if narrow then 18 else 30)
	ui.detail.Position = if narrow then UDim2.fromOffset(4, 69) else UDim2.fromOffset(BADGE_TEXT_LEFT, middle + 1)
	ui.detail.Size = if narrow then UDim2.new(1, -8, 0, 16) else UDim2.new(1, -BADGE_TEXT_LEFT - 10, 0, 22)
	ui.detail.TextXAlignment = align
	setMaxText(ui.detail, if narrow then 14 else 22)
end

local function makeActionButton(name: string, order: number, glyph: string, accent: Color3): ActionButton
	local button = Theme.button(actions, accent, { Name = name, LayoutOrder = order })
	local badge = Theme.badge(button, glyph, accent, 50)
	local title = Theme.title(button, { Name = "Title" }, 30)
	local detail = Theme.label(button, { Name = "Price", TextColor3 = Color3.fromRGB(255, 246, 210) }, 22)
	return {
		button = button,
		badge = badge,
		title = title,
		detail = detail,
		hint = Theme.keycap(button),
		accent = accent,
	}
end

local upgrade = makeActionButton("BuyUpgradeButton", 1, Theme.icons.upgrade, COLOR_UPGRADE)
-- Lo principal del juego, en el centro y más grande que lo demás. El texto lo pone SpectateUI.
local play = makeActionButton("PlayButton", 2, Theme.icons.play, COLOR_PLAY)
local rebirth = makeActionButton("RebirthButton", 3, Theme.icons.rebirth, COLOR_REBIRTH)
local petsButton = makeActionButton("PetsButton", 4, Theme.icons.paw, COLOR_PETS)
petsButton.title.Text = "Mascotas"
petsButton.detail.Text = "x1"

-- Barra de progreso hacia el rebirth, abajo dentro del botón.
local progressTrack = Theme.new("Frame", {
	Name = "ProgressTrack",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, BADGE_TEXT_LEFT, 1, -10),
	Size = UDim2.new(1, -BADGE_TEXT_LEFT - 14, 0, 8),
	BackgroundColor3 = Theme.colors.dark,
	BackgroundTransparency = 0.4,
	BorderSizePixel = 0,
}, rebirth.button)
Theme.corner(progressTrack, 4)
local progressBar = Theme.new("Frame", {
	Name = "Progress",
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
}, progressTrack)
Theme.corner(progressBar, 4)
Theme.gradient(progressBar, Theme.colors.yellow, Theme.colors.orange, 0)

-- En móvil los botones de los lados son cuadrados: la barra queda en el centro, lejos de los pulgares.
local compactBar = false
local function layoutBar(compact: boolean)
	compactBar = compact
	local side = if compact then 96 else 88
	layoutButton(upgrade, if compact then 96 else 230, side)
	layoutButton(play, if compact then 250 else 280, if compact then 100 else 112)
	layoutButton(rebirth, if compact then 96 else 214, side)
	layoutButton(petsButton, 96, side)
	progressTrack.Position = if compact then UDim2.new(0, 10, 1, -4) else UDim2.new(0, BADGE_TEXT_LEFT, 1, -10)
	progressTrack.Size = if compact then UDim2.new(1, -20, 0, 6) else UDim2.new(1, -BADGE_TEXT_LEFT - 14, 0, 8)
end
layoutBar(false)

gui.Parent = player:WaitForChild("PlayerGui")

-- ===== Entrada (Input Action System) =====

local context = Instance.new("InputContext")
context.Name = "ShopContext"

-- Nombre corto de los botones del mando para la pista (GetStringForKeyCode da "ButtonX").
local PAD_LABELS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.ButtonX] = "X",
	[Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonA] = "A",
	[Enum.KeyCode.ButtonB] = "B",
	[Enum.KeyCode.DPadUp] = "▲",
	[Enum.KeyCode.DPadDown] = "▼",
}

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
			ui.hint.Text = PAD_LABELS[binding.KeyCode] or UserInputService:GetStringForKeyCode(binding.KeyCode)
			ui.hint.Visible = ui.hint.Text ~= ""
		else
			ui.hint.Visible = false -- en táctil, el propio botón ya es la acción
		end
	end
	action:GetPropertyChangedSignal("PreferredBinding"):Connect(updateHint)
	updateHint()
	return action
end

local playAction = makeAction("Play", Enum.KeyCode.J, Enum.KeyCode.DPadDown, play)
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

local function attributeNumber(name: string): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" then value else 1
end

local function incomePerSecond(): number
	return Economy.incomePerSecond(wallet())
		* attributeNumber("PetMultiplier")
		* attributeNumber("PassMultiplier")
		* attributeNumber("FriendBonus")
		* attributeNumber("PotionMultiplier")
end

local flashing: { [TextButton]: boolean } = {}
local confirmUntil = 0 -- hasta cuándo vale la segunda pulsación del rebirth

local function multiplierText(rebirths: number): string
	return `x{Format.decimal(1 + rebirths * Economy.REBIRTH_BONUS, 2)}`
end

local shimmers: { [TextButton]: (boolean) -> () } = {}

local function setEnabledLook(ui: ActionButton, enabled: boolean, color: Color3?)
	Theme.setAccent(ui.button, if enabled then color or ui.accent else Theme.colors.disabled)
	-- Un destello cruza el botón cuando ya se puede usar (comprar la mejora, hacer rebirth).
	local shimmer = shimmers[ui.button]
	if shimmer == nil then
		shimmer = Theme.shimmer(ui.button)
		shimmers[ui.button] = shimmer
	end
	shimmer(enabled)
end

local function refresh()
	local w = wallet()

	local price = Economy.nextUpgradePrice(w)
	local gain = Economy.nextUpgradeIncome(w)
		* Economy.incomeMultiplier(w)
		* attributeNumber("PetMultiplier")
		* attributeNumber("PassMultiplier")
		* attributeNumber("FriendBonus")
		* attributeNumber("PotionMultiplier")
	local gainText = if gain < 100 then Format.decimal(gain, 1) else Format.number(gain)
	upgrade.title.Text = `MEJORA {w.upgrades + 1}`
	if not flashing[upgrade.button] then
		upgrade.detail.Text = if compactBar
			then `💰 {Format.number(price)}`
			else `💰 {Format.number(price)} · +{gainText}/s`
		setEnabledLook(upgrade, Economy.canAfford(w, price))
	end

	local income = incomePerSecond()
	local friends = attributeNumber("FriendBonus")
	incomeText.Text = `+{if income < 100 then Format.decimal(income, 1) else Format.number(income)}/s`
		.. if friends > 1 then `  👥 +{math.floor((friends - 1) * 100 + 0.5)}%` else ""
	rebirthText.Text = tostring(w.rebirths)

	local cost = Economy.rebirthCost(w)
	local ready = Economy.canAfford(w, cost)
	progressBar.Size = UDim2.fromScale(Economy.rebirthProgress(w), 1)
	progressTrack.Visible = not ready
	if flashing[rebirth.button] then
		return
	end
	if os.clock() < confirmUntil then
		rebirth.title.Text = "¿SEGURO?"
		rebirth.detail.Text = if compactBar then "Pierdes monedas" else "Pierdes monedas y mejoras"
		setEnabledLook(rebirth, true, COLOR_CONFIRM)
	else
		rebirth.title.Text = if compactBar then "REBIRTH" else `REBIRTH {multiplierText(w.rebirths + 1)}`
		if ready then
			rebirth.detail.Text = if compactBar then "¡Listo!" else "¡Listo! Pulsa"
		else
			rebirth.detail.Text = if compactBar
				then Format.number(cost)
				else `{Format.number(w.coins)} / {Format.number(cost)}`
		end
		setEnabledLook(rebirth, ready)
	end
end

Theme.onCompact(gui, function(compact)
	if compact ~= compactBar then
		layoutBar(compact)
		refresh()
	end
end)

-- Contador de monedas animado, con "+X" flotante cuando entra un premio grande.
local shownCoins = coinsValue.Value
local lastCoins = coinsValue.Value
local coinTween = Instance.new("NumberValue")
coinTween.Value = shownCoins
coinTween.Changed:Connect(function(value)
	coinsText.Text = Format.number(math.floor(value))
end)
coinsText.Text = Format.number(shownCoins)

local lastCoinBump = 0
coinsValue.Changed:Connect(function(value)
	local delta = value - lastCoins
	lastCoins = value
	Theme.tween(coinTween, 0.4, { Value = value })
	local center = Effects.centerOf(coinsPill)
	if delta > math.max(incomePerSecond() * 3, 5) then
		-- Premio grande: una lluvia de monedas vuela desde el centro hasta el marcador.
		local count = math.clamp(math.floor(delta / math.max(incomePerSecond(), 1) / 4), 5, 14)
		Effects.flyIcons(Theme.icons.coin, Effects.screenCenter(), Effects.centerOf(coinIcon), count, function()
			Theme.pop(coinIcon, 0.18)
			Sfx.play("coins")
		end)
		Effects.floatText(center + Vector2.new(0, 34), `+{Format.number(delta)}`, Theme.colors.yellow)
		task.delay(0.9, function()
			Effects.burstUI(center, Theme.colors.gold, 10)
			Theme.pop(coinsPill, 0.12)
		end)
	elseif delta > 0 and os.clock() - lastCoinBump > 0.9 then
		-- Ingreso normal de cada segundo: la moneda da un pequeño salto.
		lastCoinBump = os.clock()
		Theme.pop(coinIcon, 0.07)
	elseif delta < 0 then
		Effects.floatText(center + Vector2.new(0, 34), `-{Format.number(-delta)}`, Theme.colors.red)
	end
	refresh()
end)

local function refreshWins()
	local wins = player:GetAttribute("TowerWins")
	winsText.Text = tostring(if type(wins) == "number" then wins else 0)
end
local lastWins = player:GetAttribute("TowerWins")
player:GetAttributeChangedSignal("TowerWins"):Connect(function()
	local wins = player:GetAttribute("TowerWins")
	if type(wins) == "number" and type(lastWins) == "number" and wins > lastWins then
		-- Victoria nueva: trofeos que vuelan al marcador, que brilla y salta.
		Effects.flyIcons(Theme.icons.trophy, Effects.screenCenter(), Effects.centerOf(winsIcon), 6, function()
			Theme.pop(winsIcon, 0.25)
		end)
		task.delay(0.9, function()
			refreshWins()
			Theme.pop(winsPill, 0.2)
			Effects.burstUI(Effects.centerOf(winsPill), Theme.colors.yellow, 12)
			Effects.floatText(Effects.centerOf(winsPill) + Vector2.new(0, 34), "+1 victoria", Theme.colors.yellow)
			Sfx.play("pickup")
		end)
	else
		refreshWins()
	end
	lastWins = wins
end)
refreshWins()

local lastUpgrades = upgradesValue.Value
upgradesValue.Changed:Connect(function(value)
	if value > lastUpgrades then
		Theme.pop(upgrade.button, 0.1)
		Effects.burstUI(Effects.centerOf(upgrade.badge), Theme.colors.green, 10)
		Sfx.play("buy")
	end
	lastUpgrades = value
	refresh()
end)

local lastRebirths = rebirthsValue.Value
rebirthsValue.Changed:Connect(function(value)
	if value > lastRebirths then
		Effects.flash(COLOR_REBIRTH, 0.55, 1)
		Effects.bigText("¡REBIRTH!", Theme.colors.purple, `Ingresos {multiplierText(value)} para siempre`)
		Effects.confetti()
		Effects.flyIcons(Theme.icons.rebirth, Effects.screenCenter(), Effects.centerOf(rebirthIcon), 8, function()
			Theme.pop(rebirthIcon, 0.2)
		end)
		Theme.pop(rebirthPill, 0.25)
		Sfx.play("legendary")
	end
	lastRebirths = value
	refresh()
end)
player:GetAttributeChangedSignal("PetMultiplier"):Connect(refresh)
player:GetAttributeChangedSignal("PassMultiplier"):Connect(refresh)
player:GetAttributeChangedSignal("FriendBonus"):Connect(refresh)
player:GetAttributeChangedSignal("PotionMultiplier"):Connect(refresh)
refresh()

-- ===== Resto de la interfaz =====

-- Las mascotas equipadas de todos los jugadores, en 3D siguiendo a su dueño.
PetWorld.start()

-- Mensajes cortos del servidor.
Toast.start(gui)

-- Minijuego Torres del Caos: cartel, marcador, anuncios de eventos y resultados.
TowerClient.start(gui)
TowerInventory.start(gui)
TowerAim.start()
TowerPreview.start()
TowerFeel.start(gui)
TowerHeld.start()
UiPolish.start(gui)
Announcer.start(gui)
RoundResultsUI.start(gui)
-- Jugar desde cualquier sitio, mirar la ronda y votar el caos cuando ya has caído.
-- Mapas: votación, luz de cada uno, hielo y viento.
TowerMapClient.start(gui)
local togglePlay = SpectateUI.start(gui, play)
playAction.Pressed:Connect(togglePlay)

-- Tutorial de los primeros minutos (el paso lo decide el servidor).
TutorialUI.start(gui)

-- Tienda de Robux (solo aparece cuando hay pases o productos con id en Monetization).
RobuxShopUI.start(gui, hud) -- botón 🛒 (solo si hay algo a la venta con Robux)
local openCoinShop = CoinShopUI.start(gui)
SettingsUI.start(gui, hud)

-- Logros y títulos (lo desbloqueado lo decide el servidor).
AchievementsUI.start(gui, hud, remotes:WaitForChild("SetTitle") :: RemoteEvent)
QuestsUI.start(gui, hud)
SeasonPassUI.start(gui, hud)

-- Quien acaba de llegar solo ve sus monedas y JUGAR; el resto aparece según juega rondas.
local function hudItem(name: string): GuiObject
	return hud:WaitForChild(name) :: GuiObject
end
local paseItems = { hudItem("SeasonPass") }
local robuxButton = hud:FindFirstChild("RobuxShop") -- solo existe si hay algo a la venta
if robuxButton then
	table.insert(paseItems, robuxButton :: GuiObject)
end
UnlocksUI.start(gui, {
	mejora = { upgrade.button :: GuiObject },
	misiones = { hudItem("Quests") },
	mascotas = { petsButton.button :: GuiObject },
	rebirth = { rebirth.button :: GuiObject, rebirthPill :: GuiObject },
	pase = paseItems,
	logros = { hudItem("Achievements") },
})

local petsPanel = PetsUI.mount(gui, {
	coins = coinsValue,
	onStateChanged = function(state)
		petsButton.detail.Text = `x{Format.decimal(Pets.multiplier(state), 2)} · {#state.equipped}/{Pets.MAX_EQUIPPED}`
	end,
})

EggStands.start(petsPanel.openEgg)

-- Hub: erupción de la caldera, orbes y música de fondo.
LobbyClient.start(gui)
LobbyLife.start()
LightBudget.start()

petsAction.Pressed:Connect(function()
	if not UnlocksUI.isOpen("mascotas") then
		return
	end
	Sfx.play("click")
	petsPanel.toggle()
end)

-- Rechazo: el botón se pone rojo, tiembla y dice por qué.
local function flash(ui: ActionButton, message: string)
	flashing[ui.button] = true
	ui.detail.Text = message
	Theme.setAccent(ui.button, Theme.colors.red)
	Sfx.play("error")
	local scale = Theme.scaleOf(ui.button)
	scale.Scale = 0.95
	Theme.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Elastic)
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
	-- Si salió bien, leaderstats cambia y refresh() actualiza los botones (y lanza los efectos).
end

-- ===== Mejora =====

local buyingUpgrade = false

local function buyUpgrade()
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
end
upgradeAction.Pressed:Connect(function()
	if UnlocksUI.isOpen("mejora") then
		buyUpgrade()
	end
end)

-- ===== Rebirth (con confirmación, porque reinicia el progreso) =====

local rebirthing = false

rebirthAction.Pressed:Connect(function()
	if rebirthing or not UnlocksUI.isOpen("rebirth") then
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
		Sfx.play("warning")
		Theme.pop(rebirth.button, 0.08)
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

-- ===== Puestos del mercado de la plaza =====

MarketStalls.start({
	eggs = function()
		Sfx.play("click")
		petsPanel.openEgg("basico")
	end,
	forge = buyUpgrade,
	forgePrice = function()
		return Format.number(Economy.nextUpgradePrice(wallet()))
	end,
	coinShop = openCoinShop,
})
