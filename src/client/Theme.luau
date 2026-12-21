--!strict
-- Theme: identidad visual de Torres del Caos (paleta, tipografías y piezas de interfaz comunes).
-- Todas las pantallas se construyen con estas piezas para que el juego se vea coherente:
-- paneles oscuros semitransparentes, esquinas redondeadas, acentos vivos y animaciones suaves.
-- Las medidas están en píxeles para una pantalla de 1280x720; Theme.autoScale lo adapta a móvil,
-- tablet y PC con un solo UIScale.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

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
}

Theme.petIcon = { perro = "🐶", gato = "🐱", zorro = "🦊", buho = "🦉", dragon = "🐲" }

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
		Thickness = 2,
		Transparency = 0.25,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, label)
	return label
end

-- Panel oscuro semitransparente con borde suave.
function Theme.panel(parent: Instance, props: { [string]: any }): Frame
	local defaults: { [string]: any } = {
		BackgroundColor3 = Theme.colors.panel,
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
	}
	for key, value in props do
		defaults[key] = value
	end
	local frame = Theme.new("Frame", defaults, parent)
	Theme.corner(frame, 14)
	Theme.stroke(frame)
	Theme.gradient(frame, Color3.fromRGB(255, 255, 255), Color3.fromRGB(190, 180, 215))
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
	(gradient :: UIGradient).Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176))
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

-- Rebote rápido (al comprar, al recibir algo, al pulsar).
function Theme.pop(object: GuiObject, amount: number?)
	local scale = Theme.scaleOf(object)
	scale.Scale = 1 + (amount or 0.12)
	Theme.tween(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- Botón con acento de color, borde y animaciones de ratón/toque.
function Theme.button(parent: Instance, accent: Color3, props: { [string]: any }): TextButton
	local defaults: { [string]: any } = {
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
		TextColor3 = Theme.colors.text,
		TextScaled = true,
		FontFace = Font.new(Theme.FONT, Enum.FontWeight.Bold),
	}
	for key, value in props do
		defaults[key] = value
	end
	local button: TextButton = Theme.new("TextButton", defaults, parent)
	Theme.corner(button, 12)
	Theme.stroke(button, Theme.colors.dark, 2, 0.35)
	Theme.setAccent(button, accent)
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
	Theme.stroke(badge, Theme.colors.dark, 2, 0.2)
	Theme.gradient(badge, color:Lerp(Color3.new(1, 1, 1), 0.35), color:Lerp(Color3.new(0, 0, 0), 0.35), 45)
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

-- Un UIScale para toda la pantalla: 1 en 1280x720, más pequeño en móvil y algo mayor en 4K.
function Theme.autoScale(gui: ScreenGui)
	local scale = Theme.new("UIScale", { Name = "AutoScale" }, gui)
	local function update()
		local camera = Workspace.CurrentCamera
		if camera == nil then
			return
		end
		local size = camera.ViewportSize
		scale.Scale = math.clamp(math.min(size.X / 1280, size.Y / 720), 0.5, 1.3)
	end
	local function watch()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
		end
		update()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watch)
	watch()
end

return Theme
