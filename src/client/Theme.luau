--!strict
-- Theme: identidad visual de Torres del Caos (paleta, tipografías y piezas de interfaz comunes).
-- Todas las pantallas se construyen con estas piezas para que el juego se vea coherente:
-- paneles oscuros semitransparentes, esquinas redondeadas, acentos vivos y animaciones suaves.
-- Las medidas están en píxeles para una pantalla de 1280x720; Theme.autoScale lo adapta a móvil,
-- tablet y PC con un solo UIScale.

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ScreenFit = require(ReplicatedStorage.Shared.ScreenFit)

local Theme = {}

Theme.FONT = "rbxasset://fonts/families/GothamSSm.json"
Theme.FONT_DISPLAY = "rbxasset://fonts/families/FredokaOne.json"

Theme.colors = {
	panel = Color3.fromRGB(20, 14, 34),
	panelLight = Color3.fromRGB(44, 32, 70),
	card = Color3.fromRGB(34, 26, 56),
	text = Color3.fromRGB(255, 255, 255),
	muted = Color3.fromRGB(196, 184, 222),
	dark = Color3.fromRGB(8, 6, 14),
	orange = Color3.fromRGB(255, 136, 32),
	red = Color3.fromRGB(255, 64, 64),
	yellow = Color3.fromRGB(255, 210, 64),
	blue = Color3.fromRGB(40, 190, 255),
	purple = Color3.fromRGB(168, 84, 255),
	green = Color3.fromRGB(70, 220, 110),
	gold = Color3.fromRGB(255, 196, 48),
	disabled = Color3.fromRGB(78, 72, 96),
}

-- Rareza de los eventos del Chaos Engine (ChaosEvents) y de las mascotas (Pets).
Theme.rarity = {
	comun = { label = "COMÚN", color = Color3.fromRGB(120, 200, 255) },
	raro = { label = "RARO", color = Color3.fromRGB(40, 140, 255) },
	epico = { label = "ÉPICO", color = Color3.fromRGB(176, 80, 255) },
	legendario = { label = "LEGENDARIO", color = Color3.fromRGB(255, 170, 30) },
}

Theme.petRarity = {
	["Común"] = Color3.fromRGB(150, 160, 180),
	["Poco común"] = Color3.fromRGB(70, 210, 110),
	["Rara"] = Color3.fromRGB(40, 150, 255),
	["Épica"] = Color3.fromRGB(176, 80, 255),
	["Legendaria"] = Color3.fromRGB(255, 170, 30),
	["Mítica"] = Color3.fromRGB(255, 70, 180),
}

Theme.petIcon = {
	perro = "🐶",
	gato = "🐱",
	zorro = "🦊",
	buho = "🦉",
	dragon = "🐲",
	ciervo = "🦌",
	rana = "🐸",
	lobo = "🐺",
	mariposa = "🦋",
	ent = "🌳",
	salamandra = "🦎",
	golem = "🗿",
	fenix = "🦅",
	hidra = "🐉",
	titan = "👹",
	pinguino = "🐧",
	liebre = "🐰",
	golem_hielo = "🧊",
	dragon_hielo = "❄️",
	fenix_hielo = "💎",
	libelula = "⚡",
	rana_trueno = "🌧️",
	aguila = "🌪️",
	dragon_rayo = "🌩️",
	quimera = "👑",
	zorro_estelar = "🌠",
	fenix_caos = "🔥",
	lince_magma = "🐯",
	leviatan = "🐋",
	emperador = "👑",
}

-- Icono de cada huevo.
Theme.eggIcon = { basico = "🥚", hielo = "❄️", bosque = "🌲", volcan = "🌋", tormenta = "⚡" }

-- Iconos dibujados para el juego (subidos a Roblox). Theme.badge y Theme.icon los aceptan en lugar de un emoji.
Theme.icons = {
	paw = "rbxassetid://87808264730469",
	medal = "rbxassetid://101058727956094",
	-- "Berry Basic UI - 20 Icons - Free Pack", de AlgerDev (Creator Store 96940797507934, uso comercial libre).
	coin = "rbxassetid://132123388448433",
	trophy = "rbxassetid://122400187905753",
	rebirth = "rbxassetid://138533388378565",
	upgrade = "rbxassetid://113532507482722",
	shop = "rbxassetid://132000942692847",
	gear = "rbxassetid://109558273647021",
	play = "rbxassetid://104915011936755",
	close = "rbxassetid://93352627659643",
	gift = "rbxassetid://98765217070709",
	quests = "rbxassetid://77359789350483",
	music = "rbxassetid://125047975849256",
	sound = "rbxassetid://91961227251741",
}

-- ===== Construcción =====

function Theme.new(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className) :: any
	for key, value in props do
		instance[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function Theme.corner(parent: Instance, radius: number?): UICorner
	return Theme.new("UICorner", { CornerRadius = UDim.new(0, radius or 12) }, parent)
end

function Theme.stroke(parent: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	return Theme.new("UIStroke", {
		Color = color or Color3.new(1, 1, 1),
		Thickness = thickness or 1.5,
		Transparency = transparency or 0.82,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- Degradado vertical: arriba más claro. Da volumen sin imágenes.
function Theme.gradient(parent: Instance, top: Color3, bottom: Color3, rotation: number?): UIGradient
	return Theme.new("UIGradient", {
		Color = ColorSequence.new(top, bottom),
		Rotation = rotation or 90,
	}, parent)
end

function Theme.padding(parent: Instance, pixels: number)
	Theme.new("UIPadding", {
		PaddingLeft = UDim.new(0, pixels),
		PaddingRight = UDim.new(0, pixels),
		PaddingTop = UDim.new(0, pixels),
		PaddingBottom = UDim.new(0, pixels),
	}, parent)
end

-- Texto con tamaño automático y un tope para que no se vea gigante en pantallas grandes.
function Theme.label(parent: Instance, props: { [string]: any }, maxSize: number?): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = Theme.colors.text,
		TextScaled = true,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Bold),
		Text = "",
	}
	for key, value in props do
		defaults[key] = value
	end
	local label = Theme.new("TextLabel", defaults, parent)
	Theme.new("UITextSizeConstraint", { MaxTextSize = maxSize or 28 }, label)
	return label
end

-- Título con la tipografía del juego y un contorno oscuro (legible sobre cualquier fondo).
function Theme.title(parent: Instance, props: { [string]: any }, maxSize: number?): TextLabel
	props.FontFace = props.FontFace or Font.new(Theme.FONT_DISPLAY)
	local label = Theme.label(parent, props, maxSize or 40)
	Theme.new("UIStroke", {
		Color = Theme.colors.dark,
		Thickness = 2.5,
		Transparency = 0,
		LineJoinMode = Enum.LineJoinMode.Round,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, label)
	return label
end

-- Brillo de cristal en la mitad de arriba (da volumen a paneles y botones sin imágenes).
function Theme.gloss(parent: GuiObject, radius: number?, strength: number?): Frame
	local gloss = Theme.new("Frame", {
		Name = "Gloss",
		Size = UDim2.fromScale(1, 0.5),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Active = false,
		ZIndex = parent.ZIndex,
	}, parent)
	Theme.corner(gloss, radius or 12)
	Theme.new("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1 - (strength or 0.14)),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, gloss)
	return gloss
end

-- Borde con luz arriba y sombra abajo: si otra pantalla cambia el color del borde, conserva el relieve.
local function bevel(stroke: UIStroke)
	Theme.new("UIGradient", {
		Name = "Bevel",
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(110, 110, 110)),
	}, stroke)
end

-- Panel oscuro semitransparente con borde suave.
function Theme.panel(parent: Instance, props: { [string]: any }): Frame
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.colors.panel,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}
	for key, value in props do
		defaults[key] = value
	end
	local frame = Theme.new("Frame", defaults, parent)
	Theme.corner(frame, 14)
	bevel(Theme.stroke(frame, Color3.fromRGB(196, 160, 255), 2, 0.3))
	Theme.gradient(frame, Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 108, 150))
	Theme.gloss(frame, 14, 0.07)
	return frame
end

-- Color "encendido" del botón: degradado del acento a un tono más oscuro.
function Theme.setAccent(button: GuiObject, color: Color3)
	-- El color va en el fondo y el degradado es gris: un UIGradient también tiñe el texto del botón,
	-- y si llevara el color, el texto quedaría del mismo color que el fondo (invisible).
	button.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.12)
	local gradient = button:FindFirstChild("Accent") :: UIGradient?
	if gradient == nil then
		gradient = Theme.new("UIGradient", { Name = "Accent", Rotation = 90 }, button)
	end
	(gradient :: UIGradient).Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(214, 214, 214)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(140, 140, 140)),
	})
end

-- Escala animable de un elemento (para "pop" y efectos de pulsación).
function Theme.scaleOf(object: GuiObject): UIScale
	local scale = object:FindFirstChild("PopScale") :: UIScale?
	if scale == nil then
		scale = Theme.new("UIScale", { Name = "PopScale" }, object)
	end
	return scale :: UIScale
end

function Theme.tween(
	object: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
): Tween
	local tween = TweenService:Create(
		object,
		TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
		props
	)
	tween:Play()
	return tween
end

-- Escala en reposo: 1, o menos si es un panel que se ha encogido para caber (Theme.fit).
function Theme.restScale(object: GuiObject): number
	local rest = object:GetAttribute("RestScale")
	return if type(rest) == "number" then rest else 1
end

-- Rebote rápido (al comprar, al recibir algo, al pulsar).
function Theme.pop(object: GuiObject, amount: number?)
	local scale, rest = Theme.scaleOf(object), Theme.restScale(object)
	scale.Scale = rest * (1 + (amount or 0.12))
	Theme.tween(scale, 0.35, { Scale = rest }, Enum.EasingStyle.Back)
end

-- Botón con acento de color, borde y animaciones de ratón/toque.
function Theme.button(parent: Instance, accent: Color3, props: { [string]: any }): TextButton
	local defaults: { [string]: any } = {
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = Theme.colors.text,
		TextScaled = true,
		FontFace = Font.new(Theme.FONT_DISPLAY),
	}
	for key, value in props do
		defaults[key] = value
	end
	local button: TextButton = Theme.new("TextButton", defaults, parent)
	Theme.corner(button, 14)
	Theme.stroke(button, Theme.colors.dark, 3, 0.05).LineJoinMode = Enum.LineJoinMode.Round
	Theme.setAccent(button, accent)
	-- Labio oscuro abajo: el botón parece una tecla con grosor.
	local lip = Theme.new("Frame", {
		Name = "Lip",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 7),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = button.ZIndex,
	}, button)
	Theme.corner(lip, 14)
	Theme.gloss(button, 14, 0.22)
	Theme.new("UITextSizeConstraint", { MaxTextSize = 24 }, button)
	local scale = Theme.scaleOf(button)
	button.MouseEnter:Connect(function()
		Theme.tween(scale, 0.15, { Scale = 1.05 })
	end)
	button.MouseLeave:Connect(function()
		Theme.tween(scale, 0.15, { Scale = 1 })
	end)
	button.MouseButton1Down:Connect(function()
		Theme.tween(scale, 0.08, { Scale = 0.94 })
	end)
	button.MouseButton1Up:Connect(function()
		Theme.tween(scale, 0.2, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
	return button
end

-- Icono redondo: círculo con degradado del color, borde y un símbolo encima.
function Theme.badge(parent: Instance, glyph: string, color: Color3, size: number, props: { [string]: any }?): Frame
	local defaults: { [string]: any } = {
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}
	for key, value in props or {} do
		defaults[key] = value
	end
	local badge = Theme.new("Frame", defaults, parent)
	Theme.new("UICorner", { CornerRadius = UDim.new(1, 0) }, badge)
	Theme.stroke(badge, Theme.colors.dark, 2.5, 0)
	-- Reflejo ovalado dentro del círculo (arriba), sin salirse del borde.
	local shine = Theme.gloss(badge, 999, 0.45)
	shine.AnchorPoint = Vector2.new(0.5, 0)
	shine.Position = UDim2.fromScale(0.5, 0.07)
	shine.Size = UDim2.fromScale(0.62, 0.36)
	Theme.gradient(badge, color:Lerp(Color3.new(1, 1, 1), 0.35), color:Lerp(Color3.new(0, 0, 0), 0.35), 45)
	if string.sub(glyph, 1, 13) == "rbxassetid://" then
		-- Icono dibujado (Theme.icons) en vez de emoji.
		Theme.new("ImageLabel", {
			Name = "Glyph",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.8, 0.8),
			BackgroundTransparency = 1,
			Image = glyph,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = badge.ZIndex + 1,
		}, badge)
		return badge
	end
	Theme.label(badge, {
		Name = "Glyph",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.72, 0.72),
		Text = glyph,
		-- Con ZIndexBehavior Global el icono debe ir por encima de su círculo.
		ZIndex = badge.ZIndex + 1,
	}, 60)
	return badge
end

-- Icono dibujado suelto (sin círculo detrás), p. ej. la moneda que sobresale del marcador.
function Theme.icon(parent: Instance, image: string, size: number, props: { [string]: any }?): ImageLabel
	local defaults: { [string]: any } = {
		Name = "Icon",
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		Image = image,
		ScaleType = Enum.ScaleType.Fit,
	}
	for key, value in props or {} do
		defaults[key] = value
	end
	return Theme.new("ImageLabel", defaults, parent) :: ImageLabel
end

-- Botón rojo de cerrar, en la esquina de arriba a la derecha de un panel.
function Theme.closeButton(panel: Instance, size: number): TextButton
	local button = Theme.button(panel, Theme.colors.red, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(size, size),
		ZIndex = 9,
	})
	Theme.centerIcon(button, Theme.icons.close, math.round(size * 0.68))
	return button
end

-- Icono dibujado en el centro de un botón cuadrado.
function Theme.centerIcon(button: GuiObject, image: string, size: number): ImageLabel
	return Theme.icon(button, image, size, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = button.ZIndex + 1,
	})
end

-- Destello que cruza el botón cada pocos segundos. Devuelve una función para encenderlo o apagarlo.
function Theme.shimmer(button: GuiObject): (boolean) -> ()
	local sheen = Theme.new("Frame", {
		Name = "Shimmer",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
		ZIndex = button.ZIndex + 3,
	}, button)
	Theme.corner(sheen, 14)
	local band = Theme.new("UIGradient", {
		Rotation = 20,
		Offset = Vector2.new(-1, 0),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.42, 1),
			NumberSequenceKeypoint.new(0.5, 0.6),
			NumberSequenceKeypoint.new(0.58, 1),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, sheen)
	local sweep = TweenService:Create(
		band,
		TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, false, 1.6),
		{ Offset = Vector2.new(1, 0) }
	)
	local on = false
	return function(active: boolean)
		if active == on then
			return
		end
		on = active
		sheen.Visible = active
		if active then
			band.Offset = Vector2.new(-1, 0)
			sweep:Play()
		else
			sweep:Cancel()
		end
	end
end

-- Chip con la tecla del atajo (E, R, P…), en la esquina de un botón.
function Theme.keycap(parent: Instance): TextLabel
	local key = Theme.label(parent, {
		Name = "Hint",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 6, 0, -6),
		Size = UDim2.fromOffset(28, 24),
		BackgroundTransparency = 0.05,
		BackgroundColor3 = Theme.colors.dark,
		TextColor3 = Theme.colors.yellow,
		ZIndex = 5,
	}, 16)
	Theme.corner(key, 6)
	Theme.stroke(key, Theme.colors.yellow, 1, 0.4)
	return key
end

-- Tamaño de la pantalla y de la parte libre bajo la barra de Roblox.
local function screenSizes(gui: ScreenGui?): (Vector2, Vector2)
	local camera = Workspace.CurrentCamera
	local view = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local safe = if gui then gui.AbsoluteSize else Vector2.zero
	if safe.X <= 1 or safe.Y <= 1 then
		safe = view - (GuiService:GetGuiInset())
	end
	return view, safe
end

local function onScreenChange(gui: ScreenGui, update: () -> ())
	local function watch()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
		end
		update()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	watch()
end

-- Avisa de si es una pantalla de móvil, ahora y cada vez que cambie (al arrancar aún no se sabe el tamaño).
function Theme.onCompact(gui: ScreenGui, callback: (boolean) -> ())
	onScreenChange(gui, function()
		local _, safe = screenSizes(gui)
		callback(ScreenFit.isCompact(safe.Y))
	end)
end

local function autoScaleFor(gui: ScreenGui): number
	local view, safe = screenSizes(gui)
	return ScreenFit.scale(view.X, view.Y, safe.X, safe.Y)
end

-- Un UIScale para toda la pantalla: 1 en 1280x720, algo mayor en 4K y ajustado aparte en móvil (ScreenFit).
function Theme.autoScale(gui: ScreenGui)
	local scale = Theme.new("UIScale", { Name = "AutoScale" }, gui)
	onScreenChange(gui, function()
		scale.Scale = autoScaleFor(gui)
	end)
end

-- Encoge un panel grande lo justo para que quepa. En móvil lo aparta de los botones de Roblox (ScreenFit).
function Theme.fit(panel: GuiObject, gui: ScreenGui)
	local home = panel.Position
	local function update()
		local view, safe = screenSizes(gui)
		local scale = autoScaleFor(gui)
		local width, height = panel.Size.X.Offset, panel.Size.Y.Offset
		local rest = ScreenFit.panel(width, height, scale, safe.X, safe.Y)
		local position = home
		if ScreenFit.isCompact(safe.Y) then
			local left = GuiService.TopbarInset.Min.X
			local safeSize = { width = safe.X, height = safe.Y }
			local place = ScreenFit.phonePanel({ width = width, height = height }, scale, safeSize, view.Y, left)
			rest = place.scale
			position = if place.side
				then UDim2.new(0.5, left / 2 / scale, 0.5, (safe.Y - view.Y) / 2 / scale)
				else UDim2.fromScale(0.5, 0.5)
		end
		panel:SetAttribute("RestScale", rest)
		Theme.scaleOf(panel).Scale = rest
		panel.Position = position
	end
	panel:GetPropertyChangedSignal("Size"):Connect(update)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(update)
	onScreenChange(gui, update)
end

-- Sube el marcador a la franja de los botones de Roblox y avisa (atributo "HudRaise") a lo que cuelga debajo.
function Theme.topRow(hud: GuiObject, gui: ScreenGui, gap: number)
	local home = hud.Position
	local function update()
		local width = 36 -- lo que sobresale el icono de la moneda, a los dos lados
		for _, child in hud:GetChildren() do
			if child:IsA("GuiObject") and child.Visible then
				width += child.Size.X.Offset + gap
			end
		end
		local _, safe = screenSizes(gui)
		local scale = autoScaleFor(gui)
		local inset = GuiService.TopbarInset
		local free = { left = inset.Min.X, right = math.min(inset.Max.X, safe.X), height = inset.Height }
		local row = ScreenFit.topRow(width, scale, safe.X, free)
		Theme.scaleOf(hud).Scale = row.scale
		hud.Position = home + UDim2.fromOffset(row.x / scale, -row.raise / scale)
		gui:SetAttribute("HudRaise", row.below / scale)
	end
	local function watch(child: Instance)
		if child:IsA("GuiObject") then
			child:GetPropertyChangedSignal("Visible"):Connect(update)
			child:GetPropertyChangedSignal("Size"):Connect(update)
			update()
		end
	end
	for _, child in hud:GetChildren() do
		watch(child)
	end
	hud.ChildAdded:Connect(watch)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(update)
	onScreenChange(gui, update)
end

-- Sitio de algo que va centrado debajo del marcador, a `y` del borde de arriba.
function Theme.belowHud(gui: ScreenGui, y: number): UDim2
	local raise = gui:GetAttribute("HudRaise")
	return UDim2.new(0.5, 0, 0, y - (if type(raise) == "number" then raise else 0))
end

-- Lo coloca ahí y lo mueve cuando el marcador sube o baja.
function Theme.pinBelowHud(object: GuiObject, gui: ScreenGui, y: number)
	local function update()
		object.Position = Theme.belowHud(gui, y)
	end
	gui:GetAttributeChangedSignal("HudRaise"):Connect(update)
	update()
end

return Theme
