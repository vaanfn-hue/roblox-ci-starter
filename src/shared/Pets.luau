--!strict
-- Mascotas: catálogo, huevos (cada uno con sus mascotas y probabilidades), equipar y multiplicador
-- de ingresos. Hay cinco huevos, todos en la lobby: Básico, Hielo, Bosque, Lava y Tormenta, cada
-- uno más caro y con mascotas más fuertes. En Torres del Caos solo se lucen: no dan ventaja.
-- Lógica pura (sin servicios de Roblox): se testea con Lune y la usan servidor y cliente.
-- Todas las funciones devuelven un estado NUEVO; nunca modifican el que reciben.

local Pets = {}

export type Kind = {
	id: string,
	name: string,
	egg: string, -- huevo del que sale ("pase" y "premium": de ninguno, se ganan en el pase)
	rarity: string,
	weight: number, -- peso en el sorteo del huevo (se convierte en % con Pets.odds)
	bonus: number, -- +X de ingresos cuando está equipada (0.25 = +25 %)
}

export type Pet = { id: number, kind: string }

export type State = {
	owned: { Pet },
	equipped: { number }, -- ids de mascotas de `owned`
	nextId: number,
	hatched: number, -- huevos abiertos en total (para logros)
	eggs: { [string]: number }, -- huevos abiertos de cada tipo (sube el precio del siguiente de ese tipo)
}

export type Egg = {
	id: string,
	name: string,
	price: number, -- precio del primero
	growth: number, -- cada huevo de este tipo cuesta x esto más que el anterior
}

Pets.MAX_EQUIPPED = 3
Pets.MAX_OWNED = 50
-- Precios validados con el simulador (sim/run.luau): el Básico marca el principio del juego; los demás
-- son metas cada vez más lejanas, con mascotas más fuertes.
Pets.EGG_PRICE = 1_000_000 -- precio del primer huevo Básico
Pets.EGG_PRICE_GROWTH = 1.3 -- cada huevo Básico cuesta x esto más que el anterior (sumidero de monedas)

Pets.DEFAULT_EGG = "basico"

Pets.EGGS = {
	{ id = "basico", name = "Huevo Básico", price = Pets.EGG_PRICE, growth = Pets.EGG_PRICE_GROWTH },
	{ id = "hielo", name = "Huevo de Hielo", price = 10_000_000_000, growth = 1.5 },
	{ id = "bosque", name = "Huevo del Bosque", price = 300_000_000_000, growth = 1.5 },
	{ id = "volcan", name = "Huevo de Lava", price = 50_000_000_000_000, growth = 1.5 },
	{ id = "tormenta", name = "Huevo de la Tormenta", price = 10_000_000_000_000_000, growth = 1.5 },
} :: { Egg }

-- Orden de las rarezas (para logros y para ordenar): 1 = Común … 6 = Mítica.
Pets.RARITIES = { "Común", "Poco común", "Rara", "Épica", "Legendaria", "Mítica" }

Pets.KINDS = {
	-- Huevo Básico
	{ id = "perro", name = "Perro", egg = "basico", rarity = "Común", weight = 60, bonus = 0.05 },
	{ id = "gato", name = "Gato", egg = "basico", rarity = "Poco común", weight = 25, bonus = 0.10 },
	{ id = "zorro", name = "Zorro", egg = "basico", rarity = "Rara", weight = 10, bonus = 0.25 },
	{ id = "buho", name = "Búho", egg = "basico", rarity = "Épica", weight = 4, bonus = 0.50 },
	{ id = "dragon", name = "Dragón", egg = "basico", rarity = "Legendaria", weight = 1, bonus = 1.00 },
	-- Huevo de Hielo
	{ id = "pinguino", name = "Pingüino", egg = "hielo", rarity = "Común", weight = 55, bonus = 0.12 },
	{ id = "liebre", name = "Liebre Ártica", egg = "hielo", rarity = "Poco común", weight = 27, bonus = 0.20 },
	{ id = "golem_hielo", name = "Gólem de Hielo", egg = "hielo", rarity = "Rara", weight = 12, bonus = 0.40 },
	{ id = "dragon_hielo", name = "Dragón de Escarcha", egg = "hielo", rarity = "Épica", weight = 5, bonus = 0.75 },
	{ id = "fenix_hielo", name = "Fénix Glacial", egg = "hielo", rarity = "Legendaria", weight = 1, bonus = 1.20 },
	-- Huevo del Bosque
	{ id = "ciervo", name = "Ciervo Musgo", egg = "bosque", rarity = "Común", weight = 55, bonus = 0.20 },
	{ id = "rana", name = "Rana Esmeralda", egg = "bosque", rarity = "Poco común", weight = 27, bonus = 0.35 },
	{ id = "lobo", name = "Lobo Lunar", egg = "bosque", rarity = "Rara", weight = 12, bonus = 0.60 },
	{ id = "mariposa", name = "Mariposa Arcana", egg = "bosque", rarity = "Épica", weight = 5, bonus = 1.00 },
	{ id = "ent", name = "Guardián Ancestral", egg = "bosque", rarity = "Legendaria", weight = 1, bonus = 1.50 },
	-- Huevo de Lava
	{ id = "salamandra", name = "Salamandra", egg = "volcan", rarity = "Común", weight = 55, bonus = 0.45 },
	{ id = "golem", name = "Gólem de Magma", egg = "volcan", rarity = "Poco común", weight = 27, bonus = 0.70 },
	{ id = "fenix", name = "Fénix", egg = "volcan", rarity = "Rara", weight = 12, bonus = 1.10 },
	{ id = "hidra", name = "Hidra Volcánica", egg = "volcan", rarity = "Épica", weight = 5, bonus = 1.70 },
	{ id = "titan", name = "Titán del Caos", egg = "volcan", rarity = "Mítica", weight = 1, bonus = 2.50 },
	-- Huevo de la Tormenta
	{ id = "libelula", name = "Libélula Voltio", egg = "tormenta", rarity = "Común", weight = 55, bonus = 0.60 },
	{ id = "rana_trueno", name = "Rana Trueno", egg = "tormenta", rarity = "Poco común", weight = 27, bonus = 0.90 },
	{ id = "aguila", name = "Águila Tormenta", egg = "tormenta", rarity = "Rara", weight = 12, bonus = 1.30 },
	{ id = "dragon_rayo", name = "Dragón Rayo", egg = "tormenta", rarity = "Épica", weight = 5, bonus = 1.90 },
	{ id = "quimera", name = "Quimera de la Tormenta", egg = "tormenta", rarity = "Mítica", weight = 1, bonus = 2.50 },
	-- Pase de temporada (gratis): no salen de ningún huevo
	{ id = "zorro_estelar", name = "Zorro Estelar", egg = "pase", rarity = "Épica", weight = 1, bonus = 0.60 },
	{ id = "fenix_caos", name = "Fénix del Caos", egg = "pase", rarity = "Legendaria", weight = 1, bonus = 1.60 },
	-- Fila premium del pase: tampoco salen de huevos
	{ id = "lince_magma", name = "Pantera del Caos", egg = "premium", rarity = "Épica", weight = 1, bonus = 0.90 },
	{ id = "leviatan", name = "Leviatán Abisal", egg = "premium", rarity = "Legendaria", weight = 1, bonus = 1.70 },
	{ id = "emperador", name = "Dragón Emperador", egg = "premium", rarity = "Mítica", weight = 1, bonus = 2.20 },
} :: { Kind }

local byId: { [string]: Kind } = {}
local eggById: { [string]: Egg } = {}
local kindsByEgg: { [string]: { Kind } } = {}
local weightByEgg: { [string]: number } = {}
local rarityTier: { [string]: number } = {}
for index, rarity in Pets.RARITIES do
	rarityTier[rarity] = index
end
for _, egg in Pets.EGGS do
	eggById[egg.id] = egg
	kindsByEgg[egg.id] = {}
	weightByEgg[egg.id] = 0
end
for _, kind in Pets.KINDS do
	byId[kind.id] = kind
	if eggById[kind.egg] then
		table.insert(kindsByEgg[kind.egg], kind)
		weightByEgg[kind.egg] += kind.weight
	end
end

function Pets.kind(id: string): Kind?
	return byId[id]
end

function Pets.egg(id: any): Egg?
	return if type(id) == "string" then eggById[id] else nil
end

-- Mascotas que pueden salir de un huevo, de más común a más rara.
function Pets.kindsOf(eggId: string): { Kind }
	return kindsByEgg[eggId] or {}
end

-- 1 = Común … 6 = Mítica (0 si no existe).
function Pets.rarityTier(kind: Kind): number
	return rarityTier[kind.rarity] or 0
end

function Pets.newState(): State
	return { owned = {}, equipped = {}, nextId = 1, hatched = 0, eggs = {} }
end

local function copy(state: State): State
	local owned = table.create(#state.owned)
	for i, pet in state.owned do
		owned[i] = { id = pet.id, kind = pet.kind }
	end
	return {
		owned = owned,
		equipped = table.clone(state.equipped),
		nextId = state.nextId,
		hatched = state.hatched,
		eggs = table.clone(state.eggs),
	}
end

local function find(state: State, petId: number): (Pet?, number?)
	for i, pet in state.owned do
		if pet.id == petId then
			return pet, i
		end
	end
	return nil, nil
end

function Pets.isEquipped(state: State, petId: number): boolean
	return table.find(state.equipped, petId) ~= nil
end

-- Huevos de un tipo abiertos hasta ahora.
function Pets.eggCount(state: State, eggId: string?): number
	return state.eggs[eggId or Pets.DEFAULT_EGG] or 0
end

-- El primer huevo de cada jugador es gratis (solo el Básico): así prueba las mascotas desde el principio.
function Pets.isFree(state: State, eggId: string?): boolean
	return state.hatched == 0 and (eggId or Pets.DEFAULT_EGG) == Pets.DEFAULT_EGG
end

function Pets.eggPrice(state: State, eggId: string?): number
	local egg = eggById[eggId or Pets.DEFAULT_EGG] :: Egg
	if Pets.isFree(state, egg.id) then
		return 0
	end
	return math.floor(egg.price * egg.growth ^ Pets.eggCount(state, egg.id))
end

-- Probabilidad de cada mascota del huevo en %, en el orden del catálogo. Siempre suman 100.
function Pets.odds(eggId: string?): { { kind: Kind, percent: number } }
	local id = eggId or Pets.DEFAULT_EGG
	local total = weightByEgg[id] or 1
	local result = {}
	for _, kind in Pets.kindsOf(id) do
		table.insert(result, { kind = kind, percent = kind.weight / total * 100 })
	end
	return result
end

-- Elige una mascota del huevo con un número aleatorio `r` en [0, 1). Determinista: testeable.
function Pets.roll(r: number, eggId: string?): Kind
	local kinds = Pets.kindsOf(eggId or Pets.DEFAULT_EGG)
	local target = math.clamp(r, 0, 0.999999) * (weightByEgg[eggId or Pets.DEFAULT_EGG] or 0)
	local acc = 0
	for _, kind in kinds do
		acc += kind.weight
		if target < acc then
			return kind
		end
	end
	return kinds[#kinds]
end

-- Multiplicador de ingresos de las mascotas equipadas (los bonus se suman: +25 % y +50 % = x1.75).
function Pets.multiplier(state: State): number
	local total = 1
	for _, petId in state.equipped do
		local pet = find(state, petId)
		local kind = pet and byId[pet.kind]
		if kind then
			total += kind.bonus
		end
	end
	return total
end

function Pets.owns(state: State, kindId: string): boolean
	for _, pet in state.owned do
		if pet.kind == kindId then
			return true
		end
	end
	return false
end

-- Entrega una mascota concreta. Si hay hueco, la equipa sola.
function Pets.grant(state: State, kindId: string): (State?, Pet?, string?)
	if byId[kindId] == nil then
		return nil, nil, "mascota"
	end
	if #state.owned >= Pets.MAX_OWNED then
		return nil, nil, "lleno"
	end
	local nextState = copy(state)
	local pet = { id = nextState.nextId, kind = kindId }
	table.insert(nextState.owned, pet)
	nextState.nextId += 1
	if #nextState.equipped < Pets.MAX_EQUIPPED then
		table.insert(nextState.equipped, pet.id)
	end
	return nextState, pet, nil
end

-- Abre un huevo (el dinero lo comprueba quien llama).
function Pets.hatch(state: State, r: number, eggId: string?): (State?, Pet?, string?)
	local id = eggId or Pets.DEFAULT_EGG
	if eggById[id] == nil then
		return nil, nil, "huevo"
	end
	local nextState, pet, reason = Pets.grant(state, Pets.roll(r, id).id)
	if nextState then
		nextState.hatched += 1
		nextState.eggs[id] = (nextState.eggs[id] or 0) + 1
	end
	return nextState, pet, reason
end

function Pets.setEquipped(state: State, petId: number, equip: boolean): (State?, string?)
	if find(state, petId) == nil then
		return nil, "no_existe"
	end
	local equipped = Pets.isEquipped(state, petId)
	if equip == equipped then
		return copy(state), nil -- ya estaba así
	end
	if equip and #state.equipped >= Pets.MAX_EQUIPPED then
		return nil, "lleno"
	end
	local nextState = copy(state)
	if equip then
		table.insert(nextState.equipped, petId)
	else
		table.remove(nextState.equipped, table.find(nextState.equipped, petId) :: number)
	end
	return nextState, nil
end

-- Suelta (borra) una mascota para hacer hueco.
function Pets.release(state: State, petId: number): (State?, string?)
	local _, index = find(state, petId)
	if index == nil then
		return nil, "no_existe"
	end
	local nextState = copy(state)
	table.remove(nextState.owned, index)
	local slot = table.find(nextState.equipped, petId)
	if slot then
		table.remove(nextState.equipped, slot)
	end
	return nextState, nil
end

-- Equipa las mejores mascotas (mayor bonus; a igualdad, la más antigua).
function Pets.equipBest(state: State): State
	local sorted = table.clone(state.owned)
	table.sort(sorted, function(a, b)
		local ba, bb = (byId[a.kind] :: Kind).bonus, (byId[b.kind] :: Kind).bonus
		if ba ~= bb then
			return ba > bb
		end
		return a.id < b.id
	end)
	local nextState = copy(state)
	nextState.equipped = {}
	for i = 1, math.min(Pets.MAX_EQUIPPED, #sorted) do
		table.insert(nextState.equipped, sorted[i].id)
	end
	return nextState
end

-- Tipos de las mascotas equipadas como texto ("dragon,perro"), de mayor a menor bonus.
-- El servidor lo publica en un atributo del jugador para que todos los clientes las dibujen.
function Pets.encodeEquipped(state: State): string
	local kinds = {}
	for _, petId in state.equipped do
		local pet = find(state, petId)
		if pet and byId[pet.kind] then
			table.insert(kinds, pet.kind)
		end
	end
	table.sort(kinds, function(a, b)
		local ba, bb = (byId[a] :: Kind).bonus, (byId[b] :: Kind).bonus
		if ba ~= bb then
			return ba > bb
		end
		return a < b
	end)
	return table.concat(kinds, ",")
end

-- Lo contrario: solo tipos que existen y como mucho MAX_EQUIPPED (el atributo viene de fuera).
function Pets.decodeEquipped(text: any): { string }
	local kinds = {}
	if type(text) ~= "string" then
		return kinds
	end
	for kind in string.gmatch(text, "[^,]+") do
		if byId[kind] and #kinds < Pets.MAX_EQUIPPED then
			table.insert(kinds, kind)
		end
	end
	return kinds
end

local function isCount(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value ~= math.huge and value % 1 == 0
end

-- Convierte lo que venga del guardado en un estado válido. Nunca lanza errores.
-- Quita mascotas de tipos que ya no existen, ids repetidos, equipadas que no se poseen, excesos...
function Pets.sanitize(raw: any): (State, boolean)
	if type(raw) ~= "table" then
		return Pets.newState(), raw ~= nil
	end
	local repaired = false
	local state = Pets.newState()

	local seen: { [number]: boolean } = {}
	local maxId = 0
	if type(raw.owned) == "table" then
		for _, pet in raw.owned do
			local valid = type(pet) == "table"
				and isCount(pet.id)
				and pet.id > 0
				and type(pet.kind) == "string"
				and byId[pet.kind] ~= nil
				and not seen[pet.id]
				and #state.owned < Pets.MAX_OWNED
			if valid then
				seen[pet.id] = true
				maxId = math.max(maxId, pet.id)
				table.insert(state.owned, { id = pet.id, kind = pet.kind })
			else
				repaired = true
			end
		end
	elseif raw.owned ~= nil then
		repaired = true
	end

	if type(raw.equipped) == "table" then
		for _, petId in raw.equipped do
			if seen[petId] and not table.find(state.equipped, petId) and #state.equipped < Pets.MAX_EQUIPPED then
				table.insert(state.equipped, petId)
			else
				repaired = true
			end
		end
	elseif raw.equipped ~= nil then
		repaired = true
	end

	state.nextId = if isCount(raw.nextId) then math.max(raw.nextId, maxId + 1) else maxId + 1
	state.hatched = if isCount(raw.hatched) then raw.hatched else 0
	if state.nextId ~= raw.nextId or state.hatched ~= raw.hatched then
		repaired = true
	end
	-- Huevos por tipo. Los guardados de antes no lo tienen: todos sus huevos eran Básicos.
	if type(raw.eggs) == "table" then
		for _, egg in Pets.EGGS do
			local count = raw.eggs[egg.id]
			if isCount(count) then
				state.eggs[egg.id] = count
			elseif count ~= nil then
				repaired = true
			end
		end
	else
		state.eggs[Pets.DEFAULT_EGG] = state.hatched
		repaired = true
	end
	return state, repaired
end

return Pets
