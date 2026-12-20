--!strict
-- Mascotas: catálogo, huevos con probabilidades, equipar y multiplicador de ingresos.
-- Lógica pura (sin servicios de Roblox): se testea con Lune y la usan servidor y cliente.
-- Todas las funciones devuelven un estado NUEVO; nunca modifican el que reciben.

local Pets = {}

export type Kind = {
	id: string,
	name: string,
	rarity: string,
	weight: number, -- peso en el sorteo del huevo (se convierte en % con Pets.odds)
	bonus: number, -- +X de ingresos cuando está equipada (0.25 = +25 %)
}

export type Pet = { id: number, kind: string }

export type State = {
	owned: { Pet },
	equipped: { number }, -- ids de mascotas de `owned`
	nextId: number,
	hatched: number, -- huevos abiertos (sube el precio del siguiente)
}

Pets.KINDS = {
	{ id = "perro", name = "Perro", rarity = "Común", weight = 60, bonus = 0.05 },
	{ id = "gato", name = "Gato", rarity = "Poco común", weight = 25, bonus = 0.10 },
	{ id = "zorro", name = "Zorro", rarity = "Rara", weight = 10, bonus = 0.25 },
	{ id = "buho", name = "Búho", rarity = "Épica", weight = 4, bonus = 0.50 },
	{ id = "dragon", name = "Dragón", rarity = "Legendaria", weight = 1, bonus = 1.00 },
} :: { Kind }

Pets.MAX_EQUIPPED = 3
Pets.MAX_OWNED = 50
Pets.EGG_PRICE = 1_000_000 -- precio del primer huevo (validado con el simulador: sim/run.luau)
Pets.EGG_PRICE_GROWTH = 1.3 -- cada huevo cuesta x esto más que el anterior (sumidero de monedas)

local byId: { [string]: Kind } = {}
local totalWeight = 0
for _, kind in Pets.KINDS do
	byId[kind.id] = kind
	totalWeight += kind.weight
end

function Pets.kind(id: string): Kind?
	return byId[id]
end

function Pets.newState(): State
	return { owned = {}, equipped = {}, nextId = 1, hatched = 0 }
end

local function copy(state: State): State
	local owned = table.create(#state.owned)
	for i, pet in state.owned do
		owned[i] = { id = pet.id, kind = pet.kind }
	end
	return { owned = owned, equipped = table.clone(state.equipped), nextId = state.nextId, hatched = state.hatched }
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

function Pets.eggPrice(state: State): number
	return math.floor(Pets.EGG_PRICE * Pets.EGG_PRICE_GROWTH ^ state.hatched)
end

-- Probabilidad de cada mascota en %, en el orden del catálogo. Siempre suman 100.
function Pets.odds(): { { kind: Kind, percent: number } }
	local result = {}
	for _, kind in Pets.KINDS do
		table.insert(result, { kind = kind, percent = kind.weight / totalWeight * 100 })
	end
	return result
end

-- Elige una mascota con un número aleatorio `r` en [0, 1). Determinista: testeable.
function Pets.roll(r: number): Kind
	local target = math.clamp(r, 0, 0.999999) * totalWeight
	local acc = 0
	for _, kind in Pets.KINDS do
		acc += kind.weight
		if target < acc then
			return kind
		end
	end
	return Pets.KINDS[#Pets.KINDS]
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

-- Abre un huevo (el dinero lo cobra quien llama). Si hay hueco, la equipa sola.
function Pets.hatch(state: State, r: number): (State?, Pet?, string?)
	if #state.owned >= Pets.MAX_OWNED then
		return nil, nil, "lleno"
	end
	local nextState = copy(state)
	local pet = { id = nextState.nextId, kind = Pets.roll(r).id }
	table.insert(nextState.owned, pet)
	nextState.nextId += 1
	nextState.hatched += 1
	if #nextState.equipped < Pets.MAX_EQUIPPED then
		table.insert(nextState.equipped, pet.id)
	end
	return nextState, pet, nil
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
	return state, repaired
end

return Pets
