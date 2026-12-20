--!strict
-- Zonas desbloqueables: se abren pagando monedas una vez y dentro se gana más.
-- Lógica pura (sin servicios de Roblox): se testea con Lune y la usan servidor, cliente y simulador.
-- Las zonas desbloqueadas se conservan al hacer rebirth. Se abren en orden: cada zona está detrás
-- de la anterior en el mapa, y el servidor no deja pagar una sin haber abierto las de antes.

local Zones = {}

export type Zone = {
	id: string,
	name: string,
	price: number, -- monedas para desbloquearla (una sola vez)
	bonus: number, -- multiplicador de ingresos mientras estás dentro (2 = x2)
	-- Límites en el mapa (studs). Deben coincidir con las piezas de default.project.json:
	-- hay un test que lo comprueba.
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number,
}

export type State = { unlocked: { string } }

Zones.LIST = {
	{
		id = "bosque",
		name = "Bosque",
		price = 1_000_000_000, -- elegido con el simulador (sim/run.luau)
		bonus = 2,
		minX = 256,
		maxX = 456,
		minZ = -100,
		maxZ = 100,
	},
	{
		id = "volcan",
		name = "Volcán",
		price = 100_000_000_000, -- elegido con el simulador (sim/run.luau)
		bonus = 3,
		minX = 456, -- empieza donde acaba el Bosque: se entra desde él
		maxX = 656,
		minZ = -100,
		maxZ = 100,
	},
} :: { Zone }

local byId: { [string]: Zone } = {}
for _, zone in Zones.LIST do
	byId[zone.id] = zone
end

function Zones.get(id: string): Zone?
	return byId[id]
end

function Zones.newState(): State
	return { unlocked = {} }
end

function Zones.isUnlocked(state: State, id: string): boolean
	return table.find(state.unlocked, id) ~= nil
end

-- Primera zona anterior a `id` que sigue cerrada (o nil si todas las anteriores están abiertas).
function Zones.missingBefore(state: State, id: string): Zone?
	for _, zone in Zones.LIST do
		if zone.id == id then
			return nil
		end
		if not Zones.isUnlocked(state, zone.id) then
			return zone
		end
	end
	return nil
end

-- Marca la zona como desbloqueada (el dinero lo cobra quien llama). Devuelve un estado nuevo.
-- Motivos de rechazo: "no_existe", "ya" o "orden" (falta abrir una zona anterior).
function Zones.unlock(state: State, id: string): (State?, string?)
	if byId[id] == nil then
		return nil, "no_existe"
	end
	if Zones.isUnlocked(state, id) then
		return nil, "ya"
	end
	if Zones.missingBefore(state, id) ~= nil then
		return nil, "orden"
	end
	local unlocked = table.clone(state.unlocked)
	table.insert(unlocked, id)
	return { unlocked = unlocked }, nil
end

-- Zona en la que está un punto del mapa (o nil si está fuera de todas).
function Zones.at(x: number, z: number): Zone?
	for _, zone in Zones.LIST do
		if x >= zone.minX and x <= zone.maxX and z >= zone.minZ and z <= zone.maxZ then
			return zone
		end
	end
	return nil
end

-- Multiplicador por estar en (x, z): solo cuenta si la zona está desbloqueada.
-- Así, colarse en una zona sin pagarla (con trampas) no da nada.
function Zones.multiplierAt(state: State, x: number, z: number): number
	local zone = Zones.at(x, z)
	if zone and Zones.isUnlocked(state, zone.id) then
		return zone.bonus
	end
	return 1
end

-- El mayor bonus entre las zonas desbloqueadas (el simulador supone que juegas en la mejor).
function Zones.bestBonus(state: State): number
	local best = 1
	for _, id in state.unlocked do
		local zone = byId[id]
		if zone then
			best = math.max(best, zone.bonus)
		end
	end
	return best
end

-- Siguiente zona por desbloquear, en el orden de la lista (o nil si ya están todas).
function Zones.nextLocked(state: State): Zone?
	for _, zone in Zones.LIST do
		if not Zones.isUnlocked(state, zone.id) then
			return zone
		end
	end
	return nil
end

-- Para el atributo del jugador que leen los clientes ("bosque,volcan").
function Zones.encode(state: State): string
	return table.concat(state.unlocked, ",")
end

function Zones.decode(text: any): { string }
	local ids = {}
	if type(text) ~= "string" then
		return ids
	end
	for id in string.gmatch(text, "[^,]+") do
		if byId[id] and not table.find(ids, id) then
			table.insert(ids, id)
		end
	end
	return ids
end

-- Convierte lo que venga del guardado en un estado válido. Nunca lanza errores.
function Zones.sanitize(raw: any): (State, boolean)
	if type(raw) ~= "table" then
		return Zones.newState(), raw ~= nil
	end
	local state = Zones.newState()
	local repaired = false
	if type(raw.unlocked) == "table" then
		for _, id in raw.unlocked do
			if type(id) == "string" and byId[id] and not table.find(state.unlocked, id) then
				table.insert(state.unlocked, id)
			else
				repaired = true
			end
		end
	elseif raw.unlocked ~= nil then
		repaired = true
	end
	return state, repaired
end

return Zones
