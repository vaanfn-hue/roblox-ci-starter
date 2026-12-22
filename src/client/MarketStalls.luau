--!strict
-- MarketStalls: los cuatro puestos del mercado de la plaza (los construye WorldDressing en el servidor y
-- los marca con la etiqueta "MarketStall" y el atributo "Goods"). Al acercarte sale un aviso y cada puesto
-- abre su tienda:
--   Huevos → panel de mascotas con el Huevo Básico · Forja → compra una mejora
--   Pociones y Cristales → tiendas de monedas (CoinShopUI): pociones temporales y cosméticos
-- Aquí solo se abre la interfaz: comprar lo sigue decidiendo el servidor.

local CollectionService = game:GetService("CollectionService")

local Sfx = require(script.Parent.Sfx)

local MarketStalls = {}

export type Handlers = {
	eggs: () -> (),
	forge: () -> (),
	-- Texto del precio de la siguiente mejora, para el aviso de la Forja.
	forgePrice: () -> string,
	-- Abre la tienda de monedas en una pestaña ("pociones" o "cristales").
	coinShop: (tab: string) -> (),
}

local LABELS: { [string]: { action: string, object: string } } = {
	eggs = { action = "Ver huevos", object = "Puesto de Huevos" },
	forge = { action = "Mejorar", object = "Forja" },
	potions = { action = "Abrir tienda", object = "Pociones" },
	crystals = { action = "Abrir tienda", object = "Cristales" },
}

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
		local seller = counter:GetAttribute("Keeper")
		prompt.ObjectText = if type(seller) == "string" then seller else label.object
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
				Sfx.play("click")
				handlers.coinShop(if goods == "crystals" then "cristales" else "pociones")
			end
		end)
	end

	for _, counter in CollectionService:GetTagged("MarketStall") do
		attach(counter)
	end
	CollectionService:GetInstanceAddedSignal("MarketStall"):Connect(attach)
end

return MarketStalls
