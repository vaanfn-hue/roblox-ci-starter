--!strict
-- MarketStalls: los cuatro puestos del mercado de la plaza (los construye WorldDressing en el servidor y
-- los marca con la etiqueta "MarketStall" y el atributo "Goods"). Al acercarte sale un aviso y cada puesto
-- abre su tienda:
--   Huevos → panel de mascotas con el Huevo Básico · Forja → compra una mejora
--   Pociones → tienda de Robux (bolsas de monedas) · Cristales → tienda de Robux (pases)
-- Aquí solo se abre la interfaz: comprar lo sigue decidiendo el servidor.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local Theme = require(script.Parent.Theme)

local MarketStalls = {}

export type Handlers = {
	eggs: () -> (),
	forge: () -> (),
	-- Texto del precio de la siguiente mejora, para el aviso de la Forja.
	forgePrice: () -> string,
	-- nil si la tienda de Robux todavía no tiene nada a la venta.
	robuxShop: (() -> ())?,
}

local LABELS: { [string]: { action: string, object: string } } = {
	eggs = { action = "Ver huevos", object = "Puesto de Huevos" },
	forge = { action = "Mejorar", object = "Forja" },
	potions = { action = "Abrir tienda", object = "Pociones" },
	crystals = { action = "Abrir tienda", object = "Cristales" },
}

local function soon()
	local camera = Workspace.CurrentCamera
	local center = if camera then camera.ViewportSize / 2 else Vector2.new(400, 300)
	Sfx.play("error")
	Effects.floatText(center, "¡Abre pronto!", Theme.colors.yellow)
end

function MarketStalls.start(handlers: Handlers)
	local function attach(counter: Instance)
		if not counter:IsA("BasePart") or counter:FindFirstChildOfClass("ProximityPrompt") then
			return
		end
		local goods = counter:GetAttribute("Goods")
		local label = if type(goods) == "string" then LABELS[goods] else nil
		if label == nil then
			return
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = label.action
		prompt.ObjectText = label.object
		-- Misma tecla que los huevos y las zonas (E y X ya son para comprar mejoras).
		prompt.KeyboardKeyCode = Enum.KeyCode.F
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonB
		prompt.MaxActivationDistance = 11
		prompt.RequiresLineOfSight = false
		prompt.UIOffset = Vector2.new(0, -30)
		prompt.Parent = counter
		if goods == "forge" then
			-- El precio cambia con cada compra: se pone al día cada vez que aparece el aviso.
			prompt.PromptShown:Connect(function()
				prompt.ObjectText = `Forja · 💰 {handlers.forgePrice()}`
			end)
		end
		prompt.Triggered:Connect(function()
			if goods == "eggs" then
				handlers.eggs()
			elseif goods == "forge" then
				handlers.forge()
				prompt.ObjectText = `Forja · 💰 {handlers.forgePrice()}`
			else
				local open = handlers.robuxShop
				if open then
					Sfx.play("click")
					open()
				else
					soon()
				end
			end
		end)
	end

	for _, counter in CollectionService:GetTagged("MarketStall") do
		attach(counter)
	end
	CollectionService:GetInstanceAddedSignal("MarketStall"):Connect(attach)
end

return MarketStalls
