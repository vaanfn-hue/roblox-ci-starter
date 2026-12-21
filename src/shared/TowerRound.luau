--!strict
-- Torres del Caos: reglas del minijuego (lógica pura, sin servicios de Roblox; se testea con Lune).
-- Cada jugador empieza sobre una torre estrecha encima del vacío. Cada pocos segundos a todos les
-- toca un objeto al azar; la lava sube pasado un rato. Gana el último que queda en pie.

local TowerRound = {}

-- ===== Ajustes =====
TowerRound.MIN_PLAYERS = 2
TowerRound.MAX_PLAYERS = 12
TowerRound.COUNTDOWN_SECONDS = 10 -- cuenta atrás cuando hay jugadores suficientes en la cola
TowerRound.ROUND_SECONDS = 180 -- si se acaba el tiempo, ganan todos los que sigan en pie
TowerRound.ITEM_SECONDS = 6 -- cada cuánto le toca un objeto a cada jugador

-- Arena: flota fuera del mapa principal, al oeste del spawn.
TowerRound.ARENA_X = -450
TowerRound.ARENA_Z = 0
TowerRound.ARENA_HALF_SIZE = 72 -- se puede construir hasta esta distancia del centro (en X y en Z)
TowerRound.CELL = 3 -- rejilla de bloques (studs); las torres miden una celda de ancho
TowerRound.TOWER_TOP = 60 -- altura de la parte de arriba de las torres
TowerRound.TOWER_HEIGHT = 40
TowerRound.TOWER_SPACING = 21 -- distancia entre torres vecinas: demasiado para saltar sin construir
TowerRound.BUILD_LIMIT = 45 -- no se construye más de esto por encima de las torres
TowerRound.MAX_BLOCKS = 600 -- bloques como mucho en una ronda (para que no haya lag)

-- Lava: empieza al pie de las torres y, pasado LAVA_DELAY, sube LAVA_STEP cada LAVA_STEP_SECONDS.
TowerRound.LAVA_DELAY = 60
TowerRound.LAVA_STEP = 2
TowerRound.LAVA_STEP_SECONDS = 5

-- Premios en "segundos de ingresos" del jugador: así valen lo mismo al principio que al final del juego.
TowerRound.WIN_SECONDS = 120
TowerRound.PLAY_SECONDS = 15
TowerRound.MIN_WIN = 100
TowerRound.MIN_PLAY = 10

export type Item = {
	id: string,
	name: string,
	weight: number,
	uses: number,
	description: string,
}

-- Objetos que pueden tocar. Las probabilidades salen de los pesos (suman 100).
TowerRound.ITEMS = {
	{
		id = "bloques",
		name = "Bloques",
		weight = 40,
		uses = 8,
		description = "Pon un bloque delante de tus pies: sirve para hacer puentes",
	},
	{
		id = "empujon",
		name = "Empujón",
		weight = 25,
		uses = 3,
		description = "Empuja al jugador que tengas delante",
	},
	{
		id = "plataforma",
		name = "Plataforma",
		weight = 20,
		uses = 1,
		description = "Crea un suelo de 3x3 bloques bajo tus pies",
	},
	{
		id = "escudo",
		name = "Escudo",
		weight = 15,
		uses = 1,
		description = "Nadie puede empujarte durante 10 segundos",
	},
} :: { Item }

TowerRound.SHIELD_SECONDS = 10
TowerRound.PUSH_RANGE = 8
TowerRound.PUSH_SPEED = 70 -- velocidad horizontal del empujón (studs/s)
TowerRound.PUSH_LIFT = 30

local byId: { [string]: Item } = {}
local totalWeight = 0
for _, item in TowerRound.ITEMS do
	byId[item.id] = item
	totalWeight += item.weight
end

function TowerRound.item(id: string): Item?
	return byId[id]
end

-- Objeto según un número aleatorio r en [0, 1).
function TowerRound.rollItem(r: number): Item
	local target = math.clamp(r, 0, 0.999999) * totalWeight
	local acc = 0
	for _, item in TowerRound.ITEMS do
		acc += item.weight
		if target < acc then
			return item
		end
	end
	return TowerRound.ITEMS[#TowerRound.ITEMS]
end

-- Probabilidad de cada objeto en %, para enseñarla.
function TowerRound.odds(): { { name: string, percent: number } }
	local list = {}
	for _, item in TowerRound.ITEMS do
		table.insert(list, { name = item.name, percent = item.weight / totalWeight * 100 })
	end
	return list
end

function TowerRound.minPlayers(isStudio: boolean): number
	-- En Studio se puede probar solo (con un jugador la ronda dura hasta caerse o acabar el tiempo).
	return if isStudio then 1 else TowerRound.MIN_PLAYERS
end

-- ===== Rejilla y torres =====

function TowerRound.snap(v: number): number
	return math.floor(v / TowerRound.CELL + 0.5) * TowerRound.CELL
end

-- Centro (en Y) del bloque cuya cara de arriba queda a la altura de los pies.
-- Las caras de arriba de los bloques caen en múltiplos de CELL, igual que la de las torres.
function TowerRound.blockY(feetY: number): number
	return TowerRound.snap(feetY) - TowerRound.CELL / 2
end

-- Posiciones de las torres: en círculo alrededor del centro de la arena, alineadas con la rejilla.
-- El radio crece con el número de jugadores para que entre torres vecinas haya TOWER_SPACING.
function TowerRound.towerPositions(count: number): { { x: number, z: number } }
	local radius = math.max(TowerRound.TOWER_SPACING, count * TowerRound.TOWER_SPACING / (2 * math.pi))
	local list = {}
	for i = 1, count do
		local angle = (i - 1) / count * 2 * math.pi
		table.insert(list, {
			x = TowerRound.snap(TowerRound.ARENA_X + math.cos(angle) * radius),
			z = TowerRound.snap(TowerRound.ARENA_Z + math.sin(angle) * radius),
		})
	end
	return list
end

-- Celda delante del jugador, en el eje hacia el que más mira (así los puentes salen rectos).
function TowerRound.cellInFront(x: number, z: number, lookX: number, lookZ: number): (number, number)
	local cx, cz = TowerRound.snap(x), TowerRound.snap(z)
	if math.abs(lookX) >= math.abs(lookZ) then
		return cx + (if lookX >= 0 then TowerRound.CELL else -TowerRound.CELL), cz
	end
	return cx, cz + (if lookZ >= 0 then TowerRound.CELL else -TowerRound.CELL)
end

-- ¿Se puede poner un bloque en (x, y, z)? Dentro de la arena y sin pasarse de altura.
function TowerRound.canBuild(x: number, y: number, z: number): boolean
	return math.abs(x - TowerRound.ARENA_X) <= TowerRound.ARENA_HALF_SIZE
		and math.abs(z - TowerRound.ARENA_Z) <= TowerRound.ARENA_HALF_SIZE
		and y <= TowerRound.TOWER_TOP + TowerRound.BUILD_LIMIT
		and y >= TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
end

function TowerRound.cellKey(x: number, y: number, z: number): string
	return `{x},{y},{z}`
end

-- ===== Lava, final de la ronda y premios =====

function TowerRound.lavaHeight(elapsed: number): number
	local start = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
	if elapsed < TowerRound.LAVA_DELAY then
		return start
	end
	local steps = math.floor((elapsed - TowerRound.LAVA_DELAY) / TowerRound.LAVA_STEP_SECONDS) + 1
	return math.min(start + steps * TowerRound.LAVA_STEP, TowerRound.TOWER_TOP + TowerRound.BUILD_LIMIT)
end

-- Eliminado si el personaje (su HumanoidRootPart) baja hasta la lava.
function TowerRound.isEliminated(rootY: number, lavaY: number): boolean
	return rootY < lavaY + 2
end

export type Outcome = "sigue" | "ganador" | "tiempo" | "nadie"

-- "ganador": queda uno de varios · "tiempo": se acabó con gente en pie · "nadie": no queda nadie.
function TowerRound.outcome(alive: number, started: number, elapsed: number): Outcome
	if alive == 0 then
		return "nadie"
	end
	if started >= 2 and alive == 1 then
		return "ganador"
	end
	if elapsed >= TowerRound.ROUND_SECONDS then
		return "tiempo"
	end
	return "sigue"
end

-- Monedas de premio según los ingresos por segundo del jugador.
function TowerRound.reward(incomePerSecond: number, won: boolean): number
	local income = if incomePerSecond == incomePerSecond then math.max(incomePerSecond, 0) else 0
	if won then
		return math.max(TowerRound.MIN_WIN, math.floor(income * TowerRound.WIN_SECONDS))
	end
	return math.max(TowerRound.MIN_PLAY, math.floor(income * TowerRound.PLAY_SECONDS))
end

return TowerRound
