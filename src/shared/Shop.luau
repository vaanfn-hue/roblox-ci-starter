--!strict
-- Shop: las tiendas de monedas de la plaza (lógica pura, con tests).
--   · Pociones: efectos temporales (x2 monedas y suerte en los huevos). Ninguna cambia la torre: allí
--     todos juegan con lo mismo.
--     Comprar otra igual alarga el tiempo, hasta MAX_POTION_MINUTES.
--   · Cristales: cosméticos para siempre (bloques, rastros y skins de los objetos de la torre).
-- Los precios son segundos de ingresos (como los premios), así valen igual al principio y al final.
-- El servidor (ShopService) cobra, guarda y aplica los efectos; aquí solo están las reglas.

local Shop = {}

export type Item = {
	id: string,
	shop: "pociones" | "cristales",
	name: string,
	icon: string,
	description: string,
	rarity: "comun" | "raro" | "epico" | "legendario",
	priceSeconds: number, -- segundos de ingresos que cuesta
	minutes: number?, -- pociones: lo que dura
	effect: string?, -- pociones: "coins" | "luck"
	slot: string?, -- cristales: "skin" | "trail" | "tool" (skin de los objetos de la torre)
	material: string?, -- aspecto de los bloques o metal de los objetos (nombre de Enum.Material)
	color: { number }?, -- RGB
	color2: { number }?, -- rastros: color final · objetos: brillo
	transparency: number?,
	exclusive: boolean?, -- no se vende: se gana en el pase de temporada (SeasonPass)
	premium: boolean?, -- además, solo en la fila premium del pase
}

export type State = {
	owned: { [string]: boolean },
	skin: string?,
	trail: string?,
	tool: string?,
	potions: { [string]: number }, -- os.time() en que se acaba cada poción activa
}

Shop.MIN_PRICE = 500
Shop.MAX_POTION_MINUTES = 60
Shop.COIN_MULTIPLIER = 2
-- Oferta del día: un objeto distinto cada día (el mismo para todos), más barato.
Shop.DEAL_DISCOUNT = 0.3
Shop.SECONDS_PER_DAY = 86400
local SLOTS = { "skin", "trail", "tool" }

-- stylua: ignore
local ITEMS: { Item } = {
	{ id = "monedas", shop = "pociones", name = "Poción de monedas", icon = "🧪", rarity = "epico",
		description = "x2 monedas durante 10 min", priceSeconds = 300, minutes = 10, effect = "coins",
		color = { 255, 210, 64 } },
	{ id = "suerte", shop = "pociones", name = "Poción de suerte", icon = "🍀", rarity = "raro",
		description = "Huevos: más mascotas raras durante 10 min", priceSeconds = 240, minutes = 10, effect = "luck",
		color = { 70, 220, 110 } },
	{ id = "cristal", shop = "cristales", name = "Bloques de cristal", icon = "💎", rarity = "comun",
		description = "Tus bloques, de cristal azul brillante", priceSeconds = 900, slot = "skin",
		material = "Glass", color = { 110, 200, 255 }, transparency = 0.25 },
	{ id = "hielo", shop = "cristales", name = "Bloques de hielo", icon = "❄️", rarity = "raro",
		description = "Tus bloques, de hielo", priceSeconds = 1200, slot = "skin",
		material = "Ice", color = { 190, 235, 255 } },
	{ id = "obsidiana", shop = "cristales", name = "Bloques de obsidiana", icon = "🌑", rarity = "raro",
		description = "Tus bloques, de roca volcánica negra", priceSeconds = 1500, slot = "skin",
		material = "Basalt", color = { 40, 30, 52 } },
	{ id = "fuego", shop = "cristales", name = "Bloques de magma", icon = "🔥", rarity = "epico",
		description = "Tus bloques, de roca con magma", priceSeconds = 1800, slot = "skin",
		material = "CrackedLava", color = { 255, 120, 40 } },
	{ id = "neon", shop = "cristales", name = "Bloques de neón", icon = "🟪", rarity = "legendario",
		description = "Tus bloques brillan en la oscuridad", priceSeconds = 3600, slot = "skin",
		material = "Neon", color = { 190, 90, 255 } },
	{ id = "brasas", shop = "cristales", name = "Rastro de brasas", icon = "✨", rarity = "raro",
		description = "Un rastro de fuego detrás de ti", priceSeconds = 1200, slot = "trail",
		color = { 255, 170, 40 }, color2 = { 255, 40, 20 } },
	{ id = "estelar", shop = "cristales", name = "Rastro estelar", icon = "🌌", rarity = "epico",
		description = "Un rastro de galaxia detrás de ti", priceSeconds = 2000, slot = "trail",
		color = { 120, 90, 255 }, color2 = { 20, 10, 60 } },
	{ id = "arcoiris", shop = "cristales", name = "Rastro arcoíris", icon = "🌈", rarity = "legendario",
		description = "Un rastro de colores detrás de ti", priceSeconds = 2700, slot = "trail",
		color = { 255, 80, 200 }, color2 = { 80, 220, 255 } },
	{ id = "sombra", shop = "cristales", name = "Objetos de sombra", icon = "🌘", rarity = "epico",
		description = "Arpón, gancho, bomba… de acero negro con brillo violeta", priceSeconds = 2400, slot = "tool",
		material = "Metal", color = { 34, 30, 46 }, color2 = { 175, 90, 255 } },
	-- Exclusivos del pase de temporada (gratis): no se compran ni salen en la oferta.
	{ id = "ceniza", shop = "cristales", name = "Rastro de ceniza", icon = "🌫️", rarity = "raro",
		description = "Ceniza del volcán detrás de ti. Se gana en el pase de temporada", priceSeconds = 3600,
		slot = "trail", color = { 125, 110, 125 }, color2 = { 45, 30, 40 }, exclusive = true },
	{ id = "meteorito", shop = "cristales", name = "Bloques de meteorito", icon = "☄️", rarity = "epico",
		description = "Tus bloques, de roca del espacio. Se ganan en el pase de temporada", priceSeconds = 3600,
		slot = "skin", material = "CrackedLava", color = { 130, 70, 255 }, exclusive = true },
	{ id = "aurora", shop = "cristales", name = "Rastro de aurora", icon = "🌠", rarity = "epico",
		description = "Una aurora boreal detrás de ti. Se gana en el pase de temporada", priceSeconds = 3600,
		slot = "trail", color = { 80, 255, 170 }, color2 = { 150, 80, 255 }, exclusive = true },
	{ id = "oro_fundido", shop = "cristales", name = "Bloques de oro fundido", icon = "🏆", rarity = "legendario",
		description = "Tus bloques, de oro puro. Se ganan en el pase de temporada", priceSeconds = 3600,
		slot = "skin", material = "Foil", color = { 255, 200, 50 }, exclusive = true },
	-- Exclusivos de la fila premium del pase (Robux). Solo cambian el aspecto.
	{ id = "glaciar", shop = "cristales", name = "Objetos glaciares", icon = "🧊", rarity = "epico",
		description = "Arpón, gancho, bomba… de hielo eterno. Pase premium", priceSeconds = 7200, slot = "tool",
		material = "Glacier", color = { 165, 215, 245 }, color2 = { 90, 240, 255 }, exclusive = true, premium = true },
	{ id = "rubi", shop = "cristales", name = "Bloques de rubí", icon = "♦️", rarity = "epico",
		description = "Tus bloques, de rubí tallado. Pase premium", priceSeconds = 7200, slot = "skin",
		material = "Foil", color = { 225, 30, 75 }, exclusive = true, premium = true },
	{ id = "vacio", shop = "cristales", name = "Rastro del vacío", icon = "🕳️", rarity = "epico",
		description = "La oscuridad se abre detrás de ti. Pase premium", priceSeconds = 7200, slot = "trail",
		color = { 200, 60, 255 }, color2 = { 20, 0, 60 }, exclusive = true, premium = true },
	{ id = "erupcion", shop = "cristales", name = "Objetos en erupción", icon = "🌋", rarity = "legendario",
		description = "Arpón, gancho, bomba… de magma vivo. Pase premium", priceSeconds = 7200, slot = "tool",
		material = "CrackedLava", color = { 255, 105, 40 }, color2 = { 255, 200, 60 },
		exclusive = true, premium = true },
	{ id = "abismo", shop = "cristales", name = "Bloques del abismo", icon = "🔮", rarity = "legendario",
		description = "Tus bloques, de cristal oscuro. Pase premium", priceSeconds = 7200, slot = "skin",
		material = "Glass", color = { 95, 25, 190 }, transparency = 0.12, exclusive = true, premium = true },
	{ id = "real", shop = "cristales", name = "Rastro real", icon = "👑", rarity = "legendario",
		description = "Un manto de oro detrás de ti. Pase premium", priceSeconds = 7200, slot = "trail",
		color = { 255, 245, 190 }, color2 = { 255, 165, 20 }, exclusive = true, premium = true },
	{ id = "imperial", shop = "cristales", name = "Objetos imperiales", icon = "⚜️", rarity = "legendario",
		description = "Arpón, gancho, bomba… de oro y amatista. Pase premium", priceSeconds = 7200, slot = "tool",
		material = "Foil", color = { 255, 200, 70 }, color2 = { 205, 80, 255 }, exclusive = true, premium = true },
	{ id = "plasma", shop = "cristales", name = "Bloques de plasma", icon = "🟦", rarity = "legendario",
		description = "Tus bloques, de energía pura. Pase premium", priceSeconds = 7200, slot = "skin",
		material = "Neon", color = { 40, 235, 215 }, exclusive = true, premium = true },
}
Shop.ITEMS = ITEMS

local byId: { [string]: Item } = {}
local forSale: { Item } = {}
for _, item in Shop.ITEMS do
	byId[item.id] = item
	if not item.exclusive then
		table.insert(forSale, item)
	end
end
Shop.FOR_SALE = forSale

function Shop.item(id: any): Item?
	return if type(id) == "string" then byId[id] else nil
end

function Shop.list(shop: string): { Item }
	local list = {}
	for _, item in Shop.ITEMS do
		if item.shop == shop then
			table.insert(list, item)
		end
	end
	return list
end

function Shop.newState(): State
	return { owned = {}, skin = nil, trail = nil, tool = nil, potions = {} }
end

-- Oferta del día: el objeto rebajado hoy (cambia cada día UTC y es el mismo para todos).
function Shop.dailyDeal(now: number): string
	local day = math.floor(now / Shop.SECONDS_PER_DAY)
	return forSale[(day * 7) % #forSale + 1].id
end

-- Precio en monedas con los ingresos por segundo del jugador (sin pociones). deal: rebajado por la oferta.
function Shop.price(item: Item, income: number, deal: boolean?): number
	local safe = if income == income and income > 0 then income else 0
	local seconds = if deal then item.priceSeconds * (1 - Shop.DEAL_DISCOUNT) else item.priceSeconds
	return math.max(Shop.MIN_PRICE, math.floor(seconds * safe))
end

-- Repara lo guardado: solo objetos que existen, equipados que se tienen y pociones aún activas.
function Shop.sanitize(raw: any, now: number): (State, boolean)
	local state = Shop.newState()
	if raw == nil then
		return state, false
	end
	if type(raw) ~= "table" then
		return state, true
	end
	local repaired = false
	if type(raw.owned) == "table" then
		for id, value in raw.owned do
			local item = Shop.item(id)
			if value == true and item and item.slot then
				state.owned[id] = true
			else
				repaired = true
			end
		end
	end
	for _, slot in SLOTS do
		local id = raw[slot]
		local item = Shop.item(id)
		if item and item.slot == slot and state.owned[id] then
			(state :: any)[slot] = id
		elseif id ~= nil then
			repaired = true
		end
	end
	if type(raw.potions) == "table" then
		for id, ends in raw.potions do
			local item = Shop.item(id)
			if item and item.effect and type(ends) == "number" and ends == ends then
				if ends > now then
					state.potions[id] = math.min(ends, now + Shop.MAX_POTION_MINUTES * 60)
				end
			else
				repaired = true
			end
		end
	end
	return state, repaired
end

local function copy(state: State): State
	return {
		owned = table.clone(state.owned),
		skin = state.skin,
		trail = state.trail,
		tool = state.tool,
		potions = table.clone(state.potions),
	}
end

-- Compra (sin cobrar: eso lo hace el servidor). Los exclusivos del pase no se venden.
function Shop.buy(state: State, id: string, now: number): (State?, string?)
	local item = Shop.item(id)
	if item and item.exclusive then
		return nil, if item.premium then "premium" else "pase"
	end
	return Shop.grant(state, id, now)
end

-- Entrega un objeto. Una poción se alarga; un cristal se queda y se equipa.
function Shop.grant(state: State, id: string, now: number): (State?, string?)
	local item = Shop.item(id)
	if item == nil then
		return nil, "objeto"
	end
	local nextState = copy(state)
	if item.effect then
		local current = math.max(now, state.potions[id] or 0)
		local limit = now + Shop.MAX_POTION_MINUTES * 60
		if current >= limit then
			return nil, "lleno"
		end
		nextState.potions[id] = math.min(limit, current + (item.minutes or 10) * 60)
		return nextState, nil
	end
	if state.owned[id] then
		return nil, "tienes"
	end
	nextState.owned[id] = true
	(nextState :: any)[item.slot :: string] = id
	return nextState, nil
end

-- Equipa un cristal que se tiene, o quita el de esa ranura (id = nil + slot).
function Shop.equip(state: State, id: string?, slot: string?): (State?, string?)
	local nextState = copy(state)
	if id == nil then
		if slot == nil or table.find(SLOTS, slot) == nil then
			return nil, "objeto"
		end
		(nextState :: any)[slot] = nil
		return nextState, nil
	end
	local item = Shop.item(id)
	if item == nil or item.slot == nil then
		return nil, "objeto"
	end
	if not state.owned[id] then
		return nil, "no_tienes"
	end
	(nextState :: any)[item.slot] = id
	return nextState, nil
end

-- Segundos que le quedan a una poción (0 si no está activa).
function Shop.secondsLeft(state: State, id: string, now: number): number
	return math.max(0, (state.potions[id] or 0) - now)
end

-- ¿Algún efecto de ese tipo activo?
function Shop.hasEffect(state: State, effect: string, now: number): boolean
	for id, ends in state.potions do
		local item = byId[id]
		if item and item.effect == effect and ends > now then
			return true
		end
	end
	return false
end

-- Pociones activas que se acaban de terminar (para avisar y quitarlas).
function Shop.expire(state: State, now: number): (State, { string })
	local nextState = copy(state)
	local ended = {}
	for id, ends in state.potions do
		if ends <= now then
			nextState.potions[id] = nil
			table.insert(ended, id)
		end
	end
	table.sort(ended)
	return nextState, ended
end

function Shop.coinMultiplier(state: State, now: number): number
	return if Shop.hasEffect(state, "coins", now) then Shop.COIN_MULTIPLIER else 1
end

-- Tirada de huevo con suerte: la mejor de dos (los números altos son las mascotas más raras).
function Shop.luckyRoll(first: number, second: number): number
	return math.max(first, second)
end

return Shop
