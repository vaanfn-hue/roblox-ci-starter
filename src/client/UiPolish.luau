--!strict
-- UiPolish: lo común a todos los paneles grandes (mascotas, logros, misiones, ajustes, tienda de Robux).
--   · Fondo oscurecido detrás del panel abierto: el marcador y los botones de abajo quedan atenuados
--     en vez de asomar por encima o por debajo del panel.
--   · Animación al abrir: el panel crece un poco y aparece.
-- No cambia cómo se abre ni se cierra cada panel: solo escucha su Visible.

local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local UiPolish = {}

local PANELS = {
	"PetsPanel",
	"AchievementsPanel",
	"QuestsPanel",
	"SeasonPassPanel",
	"SettingsPanel",
	"RobuxShopPanel",
	"CoinShopPanel",
}
local OPEN_TWEEN = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local FADE_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function findPanel(gui: ScreenGui, name: string): GuiObject?
	local found = gui:FindFirstChild(name, true)
	return if found and found:IsA("GuiObject") then found else nil
end

function UiPolish.start(gui: ScreenGui)
	local backdrop = Theme.new("Frame", {
		Name = "ModalBackdrop",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(1, 600, 1, 600), -- de sobra: también tapa la barra de Roblox y los bordes del móvil
		Position = UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = Color3.fromRGB(8, 4, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 7, -- los paneles van en 8 o más
	}, gui) :: Frame

	local panels: { GuiObject } = {}
	local function refresh()
		local anyOpen = false
		for _, panel in panels do
			if panel.Visible then
				anyOpen = true
			end
		end
		-- En móvil el botón de saltar quedaba encima de "Comprar": con un panel abierto se esconden los controles.
		GuiService.TouchControlsEnabled = not anyOpen
		if anyOpen then
			backdrop.Visible = true
			TweenService:Create(backdrop, FADE_TWEEN, { BackgroundTransparency = 0.45 }):Play()
		else
			local fade = TweenService:Create(backdrop, FADE_TWEEN, { BackgroundTransparency = 1 })
			fade.Completed:Connect(function()
				if backdrop.BackgroundTransparency >= 0.99 then
					backdrop.Visible = false
				end
			end)
			fade:Play()
		end
	end

	local function watch(panel: GuiObject)
		table.insert(panels, panel)
		Theme.fit(panel, gui)
		local scale = Theme.scaleOf(panel)
		panel:GetPropertyChangedSignal("Visible"):Connect(function()
			if panel.Visible then
				local rest = Theme.restScale(panel)
				scale.Scale = rest * 0.9
				TweenService:Create(scale, OPEN_TWEEN, { Scale = rest }):Play()
			end
			refresh()
		end)
	end

	-- Los paneles los crean otros módulos al arrancar: se espera a cada uno por separado (el de Robux puede no existir).
	for _, name in PANELS do
		task.spawn(function()
			local panel = findPanel(gui, name)
			local waited = 0
			while panel == nil and waited < 10 do
				waited += task.wait(0.25)
				panel = findPanel(gui, name)
			end
			if panel then
				watch(panel)
				refresh()
			end
		end)
	end
end

return UiPolish
