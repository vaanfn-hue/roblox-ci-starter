--!strict
-- ChaosEvents: el catálogo de eventos caóticos de Torres del Caos y cuándo lanzarlos (lógica pura,
-- con tests). Lo que hace cada evento en el mundo está en src/server/ChaosEngine.luau.
-- Cada cuánto hay un evento lo decide el nivel de dificultad (DifficultyManager, campo chaosSeconds).

local ChaosEvents = {}

export type Event = {
	id: string,
	name: string,
	description: string,
	weight: number, -- probabilidad relativa entre los eventos posibles
	duration: number, -- segundos que dura (0 = instantáneo)
	minLevel: number, -- nivel de dificultad desde el que puede salir (1 = Calma)
	rarity: string, -- "comun", "raro", "epico" o "legendario": cómo se presenta el aviso en pantalla
	icon: string, -- símbolo del aviso
}

ChaosEvents.RARITIES = { "comun", "raro", "epico", "legendario" }

ChaosEvents.WARNING_SECONDS = 3 -- aviso antes de que empiece cada evento

ChaosEvents.EVENTS = {
	{
		id = "lluvia",
		name = "Lluvia de bloques",
		description = "¡Bloques gratis para todos!",
		weight = 25,
		duration = 0,
		minLevel = 1,
		rarity = "comun",
		icon = "☄️",
	},
	{
		id = "supersalto",
		name = "Supersalto",
		description = "Saltas el doble de alto durante 10 s",
		weight = 20,
		duration = 10,
		minLevel = 1,
		rarity = "comun",
		icon = "🦘",
	},
	{
		id = "vendaval",
		name = "Vendaval",
		description = "Ráfagas de viento empujan a todos (el escudo protege)",
		weight = 20,
		duration = 6,
		minLevel = 2,
		rarity = "raro",
		icon = "🌪️",
	},
	{
		id = "fragiles",
		name = "Bloques frágiles",
		description = "Un tercio de los bloques construidos se va a romper",
		weight = 15,
		duration = 0,
		minLevel = 3,
		rarity = "epico",
		icon = "💥",
	},
	{
		id = "oleada",
		name = "Gran oleada",
		description = "El peligro de abajo sube de golpe durante 8 s",
		weight = 10,
		duration = 8,
		minLevel = 3,
		rarity = "legendario",
		icon = "🌋",
	},
	{
		id = "niebla",
		name = "Niebla",
		description = "Una niebla espesa no deja ver más allá de unos pocos bloques",
		weight = 12,
		duration = 12,
		minLevel = 2,
		rarity = "comun",
		icon = "🌫️",
	},
	{
		id = "terremoto",
		name = "Terremoto",
		description = "Todo tiembla y algunos bloques construidos se caen",
		weight = 15,
		duration = 6,
		minLevel = 2,
		rarity = "raro",
		icon = "🫨",
	},
	{
		id = "rayos",
		name = "Tormenta de rayos",
		description = "Caen rayos donde estás: ¡muévete cuando veas el círculo rojo!",
		weight = 12,
		duration = 10,
		minLevel = 3,
		rarity = "epico",
		icon = "⚡",
	},
	{
		id = "cofre",
		name = "Cofre del caos",
		description = "¡El primero que lo toque se lleva un objeto épico o legendario!",
		weight = 22,
		duration = 18,
		minLevel = 1,
		rarity = "raro",
		icon = "🎁",
	},
	{
		id = "ruleta",
		name = "Ruleta de torres",
		description = "¡Todos cambian de sitio con otro!",
		weight = 16,
		duration = 0,
		minLevel = 1,
		rarity = "epico",
		icon = "🎲",
	},
} :: { Event }

-- Cofre del caos: a qué distancia del centro puede caer, a cuánto se coge y qué trae dentro.
ChaosEvents.CHEST_MIN_RADIUS = 12
ChaosEvents.CHEST_MAX_RADIUS = 27
ChaosEvents.CHEST_REACH = 6
ChaosEvents.CHEST_MIN_GAP = 14 -- nunca cae más cerca que esto de nadie: hay que ir a por él
ChaosEvents.CHEST_LEGENDARY = 0.4 -- probabilidad de Agujero negro (si no, Cambiazo)
ChaosEvents.CHEST_LAVA_GAP = 9 -- queda como poco a esta altura sobre la lava

-- Tormenta de rayos: cada cuánto cae uno, el aviso en el suelo y su alcance.
-- (Probado en Studio: con 1,2 s de aviso y 5 studs no daba tiempo a apartarse en una torre estrecha.)
ChaosEvents.LIGHTNING_EVERY = 2.5
ChaosEvents.LIGHTNING_WARNING = 1.6
ChaosEvents.LIGHTNING_RADIUS = 4
-- Terremoto: fracción de bloques construidos que cae en cada sacudida (una por segundo).
ChaosEvents.QUAKE_CRUMBLE = 0.08

function ChaosEvents.get(id: string): Event?
	for _, event in ChaosEvents.EVENTS do
		if event.id == id then
			return event
		end
	end
	return nil
end

-- Eventos que pueden salir en el nivel `levelIndex`, sin repetir el último (si hay alternativa).
-- Busca un evento por su nombre visible (el servidor publica el nombre en ChaosWarning/ChaosActive).
function ChaosEvents.byName(name: string): Event?
	for _, event in ChaosEvents.EVENTS do
		if event.name == name then
			return event
		end
	end
	return nil
end

function ChaosEvents.eligible(levelIndex: number, lastId: string?): { Event }
	local list = {}
	for _, event in ChaosEvents.EVENTS do
		if event.minLevel <= levelIndex and event.id ~= lastId then
			table.insert(list, event)
		end
	end
	if #list == 0 and lastId then
		local last = ChaosEvents.get(lastId)
		if last and last.minLevel <= levelIndex then
			table.insert(list, last)
		end
	end
	return list
end

-- Elige un evento con una tirada `roll` en [0, 1), según los pesos. nil si no puede salir ninguno.
function ChaosEvents.pick(roll: number, levelIndex: number, lastId: string?): Event?
	local list = ChaosEvents.eligible(levelIndex, lastId)
	local total = 0
	for _, event in list do
		total += event.weight
	end
	if total <= 0 then
		return nil
	end
	local target = math.clamp(roll, 0, 0.999999) * total
	for _, event in list do
		target -= event.weight
		if target < 0 then
			return event
		end
	end
	return list[#list]
end

-- Probabilidad (0-1) de cada evento en un nivel, para enseñarla o comprobarla.
function ChaosEvents.odds(levelIndex: number): { [string]: number }
	local list = ChaosEvents.eligible(levelIndex, nil)
	local total = 0
	for _, event in list do
		total += event.weight
	end
	local odds = {}
	for _, event in list do
		odds[event.id] = event.weight / total
	end
	return odds
end

-- Ruleta: a qué sitio va cada uno de los `count`. Todos avanzan los mismos puestos, así que nadie se
-- queda donde estaba y no hay dos en el mismo sitio.
function ChaosEvents.rotation(count: number, roll: number): { number }
	local shift = if count > 1 then 1 + math.floor(math.clamp(roll, 0, 0.999999) * (count - 1)) else 0
	local places = {}
	for i = 1, count do
		places[i] = (i - 1 + shift) % count + 1
	end
	return places
end

-- Sitio más justo para el cofre: donde menos diferencia hay entre el jugador más cercano y el más lejano.
-- Con `minGap`, los sitios a menos de esa distancia de alguien solo se usan si no hay otros.
export type Spot = { x: number, z: number }

function ChaosEvents.fairSpot(spots: { Spot }, players: { Spot }, minGap: number?): number?
	local best, bestGap = nil, math.huge
	for index, spot in spots do
		local near, far = math.huge, 0
		for _, player in players do
			local distance = math.sqrt((spot.x - player.x) ^ 2 + (spot.z - player.z) ^ 2)
			near, far = math.min(near, distance), math.max(far, distance)
		end
		local gap = if #players > 0 then far - near else 0
		if near < (minGap or 0) then
			gap += 1000 -- demasiado cerca de alguien: último recurso
		end
		if gap < bestGap then
			best, bestGap = index, gap
		end
	end
	return best
end

-- Reloj de eventos de una ronda.
export type Clock = { nextAt: number?, warned: boolean }

function ChaosEvents.newClock(): Clock
	return { nextAt = nil, warned = false }
end

-- Avanza el reloj al segundo `elapsed` con un evento cada `interval` s (0 = ninguno en este nivel).
-- Devuelve "aviso" cuando toca anunciar el próximo evento, "lanzar" cuando toca que empiece, o nil.
-- Siempre hay un aviso antes de cada lanzamiento.
function ChaosEvents.step(clock: Clock, elapsed: number, interval: number): ("aviso" | "lanzar")?
	if interval <= 0 then
		if not clock.warned then
			clock.nextAt = nil
			return nil
		end
		-- Ya se avisó: el evento anunciado se lanza aunque el nivel cambie.
	elseif clock.nextAt == nil then
		clock.nextAt = elapsed + interval
		return nil
	end
	local nextAt = clock.nextAt :: number
	if not clock.warned and elapsed >= nextAt - ChaosEvents.WARNING_SECONDS then
		clock.warned = true
		return "aviso"
	end
	if clock.warned and elapsed >= nextAt then
		clock.warned = false
		clock.nextAt = if interval > 0 then elapsed + interval else nil
		return "lanzar"
	end
	return nil
end

return ChaosEvents
