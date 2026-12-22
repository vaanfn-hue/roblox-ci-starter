--!strict
-- Monetization: el catálogo de compras con Robux y sus reglas (lógica pura, con tests).
--   · Pases de juego (se compran una vez): Monedas x2, Bloques dorados (estético) y Pase
--     premium (la fila premium del pase de temporada, en todas las temporadas).
--   · Productos (se compran las veces que se quiera): bolsas de monedas que valen minutos de ingresos,
--     así sirven igual al principio que al final del juego.
-- Los pases dan cosas concretas, nada al azar. OJO con las bolsas de monedas: sirven para abrir huevos, y
-- Roblox lo cuenta como objeto aleatorio de pago. Antes de ponerles id, ver README ("Monetización").
--
-- Los ids salen de Creator Hub (Monetización). Con id = 0 el artículo no se enseña ni se vende:
-- el juego funciona igual sin crearlos.

local Monetization = {}

export type Pass = {
	key: string,
	id: number,
	name: string,
	description: string,
	icon: string,
}

export type Product = {
	key: string,
	id: number,
	name: string,
	description: string,
	icon: string,
	minutes: number, -- minutos de ingresos que da
	minCoins: number, -- como poco (para jugadores que acaban de empezar)
}

-- ⬇ Pega aquí los ids de Creator Hub cuando los crees (ver README, "Monetización").
Monetization.PASSES = {
	{
		key = "x2",
		id = 0,
		name = "Monedas x2",
		description = "Ganas el doble de monedas para siempre (también fuera del juego)",
		icon = "💰",
	},
	{
		key = "dorados",
		id = 0,
		name = "Bloques dorados",
		description = "En Torres del Caos tus bloques son dorados y brillan. Solo estético",
		icon = "✨",
	},
	{
		key = "premium",
		id = 2129549161,
		name = "Pase premium",
		description = "Abre la fila premium del pase en todas las temporadas: 3 mascotas y 8 skins exclusivas",
		icon = "👑",
	},
} :: { Pass }

Monetization.PRODUCTS = {
	{
		key = "bolsa",
		id = 0,
		name = "Bolsa de monedas",
		description = "10 minutos de tus ingresos al instante",
		icon = "💰",
		minutes = 10,
		minCoins = 1000,
	},
	{
		key = "cofre",
		id = 0,
		name = "Cofre de monedas",
		description = "1 hora de tus ingresos al instante",
		icon = "👑",
		minutes = 60,
		minCoins = 10000,
	},
} :: { Product }

Monetization.X2_MULTIPLIER = 2
Monetization.MAX_RECEIPTS = 100 -- recibos recordados por jugador (para no dar una compra dos veces)

local function valid(id: number): boolean
	return type(id) == "number" and id > 0
end

-- Pases y productos que se pueden vender (los que ya tienen id).
function Monetization.forSale(): ({ Pass }, { Product })
	local passes, products = {}, {}
	for _, pass in Monetization.PASSES do
		if valid(pass.id) then
			table.insert(passes, pass)
		end
	end
	for _, product in Monetization.PRODUCTS do
		if valid(product.id) then
			table.insert(products, product)
		end
	end
	return passes, products
end

function Monetization.pass(key: string): Pass?
	for _, pass in Monetization.PASSES do
		if pass.key == key then
			return pass
		end
	end
	return nil
end

function Monetization.passById(id: number): Pass?
	if not valid(id) then
		return nil
	end
	for _, pass in Monetization.PASSES do
		if pass.id == id then
			return pass
		end
	end
	return nil
end

function Monetization.productById(id: number): Product?
	if not valid(id) then
		return nil
	end
	for _, product in Monetization.PRODUCTS do
		if product.id == id then
			return product
		end
	end
	return nil
end

-- Monedas (base, antes del rebirth) que da un producto según los ingresos por segundo del jugador.
function Monetization.coinsFor(product: Product, incomePerSecond: number): number
	local income = if incomePerSecond == incomePerSecond and incomePerSecond < math.huge
		then math.max(incomePerSecond, 0)
		else 0
	return math.max(product.minCoins, math.floor(income * 60 * product.minutes))
end

-- Multiplicador de ingresos por los pases que tiene (`owned[key] = true`).
function Monetization.incomeMultiplier(owned: { [string]: boolean }): number
	return if owned.x2 then Monetization.X2_MULTIPLIER else 1
end

-- ===== Recibos ya entregados (se guardan con los datos del jugador) =====

export type Ledger = { receipts: { string } }

function Monetization.newLedger(): Ledger
	return { receipts = {} }
end

-- Lo guardado → registro válido. Nunca lanza errores.
function Monetization.sanitizeLedger(raw: any): Ledger
	local ledger = Monetization.newLedger()
	if type(raw) ~= "table" or type(raw.receipts) ~= "table" then
		return ledger
	end
	for _, id in raw.receipts do
		if type(id) == "string" and #id > 0 and #id <= 100 then
			table.insert(ledger.receipts, id)
		end
	end
	while #ledger.receipts > Monetization.MAX_RECEIPTS do
		table.remove(ledger.receipts, 1)
	end
	return ledger
end

function Monetization.hasReceipt(ledger: Ledger, purchaseId: string): boolean
	return table.find(ledger.receipts, purchaseId) ~= nil
end

-- Apunta un recibo. Olvida los más antiguos para no crecer sin límite (Roblox reintenta un recibo
-- pendiente en poco tiempo: 100 de margen sobra).
function Monetization.addReceipt(ledger: Ledger, purchaseId: string)
	if Monetization.hasReceipt(ledger, purchaseId) then
		return
	end
	table.insert(ledger.receipts, purchaseId)
	while #ledger.receipts > Monetization.MAX_RECEIPTS do
		table.remove(ledger.receipts, 1)
	end
end

return Monetization
