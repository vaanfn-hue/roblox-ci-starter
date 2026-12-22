--!strict
-- MonetizationService: compras con Robux en el servidor.
--   · Productos (bolsas de monedas): MarketplaceService.ProcessReceipt. Cada recibo se apunta en los
--     datos del jugador y se GUARDA antes de responder PurchaseGranted. Si el guardado falla se responde
--     NotProcessedYet y Roblox lo reintenta: nunca se da dos veces ni se pierde.
--   · pases (Monedas x2, Bloques dorados, Pase premium): se comprueban al entrar y al comprarlos en el juego, y se
--     publican como atributos del jugador (PassMultiplier, GoldBlocks, PremiumPass) que leen el resto de sistemas.
-- El catálogo y las reglas están en Monetization (src/shared, con tests).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerStore = require(script.Parent.PlayerStore)

local MonetizationService = {}

export type Options = {
	notify: (player: Player, message: string) -> (),
}

local notify: (player: Player, message: string) -> () = function(_player, _message) end

local function ledgerOf(player: Player): Monetization.Ledger?
	local profile = PlayerStore.get(player)
	if profile == nil then
		return nil
	end
	-- Siempre válido: se limpia al cargar (load) y aquí por si acaso.
	if type(profile.data.purchases) ~= "table" or type(profile.data.purchases.receipts) ~= "table" then
		profile.data.purchases = Monetization.sanitizeLedger(profile.data.purchases)
	end
	return profile.data.purchases :: Monetization.Ledger
end

-- ¿Tiene el pase? nil si Roblox no responde (se reintenta más tarde).
local function ownsPass(player: Player, pass: Monetization.Pass): boolean?
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
	end)
	return if ok then owns == true else nil
end

local function applyPasses(player: Player, owned: { [string]: boolean })
	player:SetAttribute("PassMultiplier", Monetization.incomeMultiplier(owned))
	player:SetAttribute("GoldBlocks", owned.dorados == true)
	if owned.premium then
		player:SetAttribute("PremiumPass", true) -- SeasonPassService lo guarda: si Roblox falla otro día, no se pierde
	end
end

local function ownedPasses(player: Player): { [string]: boolean }
	local owned: { [string]: boolean } = {}
	for _, pass in Monetization.PASSES do
		if pass.id > 0 then
			owned[pass.key] = ownsPass(player, pass) == true
		end
	end
	return owned
end

-- Al cargar los datos del jugador: limpia el registro de recibos y comprueba sus pases.
-- Puede esperar a Roblox (UserOwnsGamePassAsync), así que va antes de las ganancias offline.
function MonetizationService.load(player: Player)
	local profile = PlayerStore.get(player)
	if profile then
		profile.data.purchases = Monetization.sanitizeLedger(profile.data.purchases)
	end
	applyPasses(player, ownedPasses(player))
end

-- Multiplicador de ingresos por pases (1 si no tiene Monedas x2).
function MonetizationService.multiplier(player: Player): number
	local value = player:GetAttribute("PassMultiplier")
	return if type(value) == "number" and value >= 1 then value else 1
end

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local product = Monetization.productById(info.ProductId)
	if product == nil then
		warn(`[Monetization] recibo de un producto desconocido: {info.ProductId}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local ledger = if player then ledgerOf(player) else nil
	if player == nil or ledger == nil then
		-- No está o sus datos aún no han cargado: Roblox lo reintenta cuando vuelva.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local purchaseId = tostring(info.PurchaseId)
	if not Monetization.hasReceipt(ledger, purchaseId) then
		local base = Monetization.coinsFor(product, PlayerDataService.incomePerSecond(player) or 0)
		local paid = PlayerDataService.addCoins(player, base, "IAP", product.key)
		if paid == nil then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		Monetization.addReceipt(ledger, purchaseId)
		notify(player, `{product.icon} ¡Gracias! {product.name}: +{paid} monedas`)
		print(`[Monetization] {player.Name} compra {product.name} ({purchaseId}): +{paid}`)
	end
	-- Solo se confirma cuando el recibo y las monedas están guardados.
	if PlayerStore.saveNow(player) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	warn(`[Monetization] {purchaseId}: no se pudo guardar; Roblox lo reintentará`)
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

MonetizationService._processReceipt = processReceipt -- para probarlo en Studio sin comprar

function MonetizationService.start(options: Options)
	notify = options.notify
	MarketplaceService.ProcessReceipt = processReceipt

	-- Pase comprado dentro del juego: se aplica al momento (si no, al volver a entrar).
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		local pass = Monetization.passById(passId)
		if pass == nil then
			return
		end
		local owned = ownedPasses(player)
		owned[pass.key] = true -- la compra acaba de confirmarse aunque la consulta aún no lo refleje
		applyPasses(player, owned)
		notify(player, `{pass.icon} ¡Gracias! Ya tienes {pass.name}`)
	end)
end

return MonetizationService
