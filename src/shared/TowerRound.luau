--!strict
-- Torres del Caos: reglas del minijuego (lógica pura, sin servicios de Roblox; se testea con Lune).
-- Cada jugador empieza sobre una torre estrecha encima del vacío. Cada pocos segundos a todos les
-- toca un objeto al azar; la lava sube pasado un rato. Gana el último que queda en pie.
-- La lava y el ritmo de los objetos dependen del nivel de dificultad: ver DifficultyManager.luau.

local TowerRound = {}

-- ===== Ajustes =====
TowerRound.MIN_PLAYERS = 2
TowerRound.MAX_PLAYERS = 12
TowerRound.COUNTDOWN_SECONDS = 10 -- cuenta atrás cuando hay jugadores suficientes en la cola
TowerRound.ROUND_SECONDS = 180 -- si se acaba el tiempo, ganan todos los que sigan en pie
TowerRound.RESULTS_SECONDS = 6 -- pausa para ver los resultados antes de la siguiente cuenta atrás

-- Arena: dentro de un volcán, lejos al oeste del spawn (desde ahí no se ve la lobby).
TowerRound.ARENA_X = -1500
TowerRound.ARENA_Z = 0
TowerRound.ARENA_HALF_SIZE = 72 -- se puede construir hasta esta distancia del centro (en X y en Z)
TowerRound.CELL = 3 -- rejilla de bloques (studs)
TowerRound.TOWER_CELLS = 3 -- ancho de la cima de cada torre, en celdas (3 = plataforma de 3x3 bloques)
TowerRound.TOWER_TOP = 60 -- altura de la parte de arriba de las torres
TowerRound.TOWER_HEIGHT = 40
TowerRound.TOWER_SPACING = 24 -- entre centros de torres vecinas: 15 studs de hueco, demasiado para saltar sin construir
TowerRound.BUILD_LIMIT = 45 -- no se construye más de esto por encima de las torres
TowerRound.MAX_BLOCKS = 600 -- bloques como mucho en una ronda (para que no haya lag)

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
	rarity: string?, -- "epico" o "legendario": presentación especial al recibirlo (nil = normal)
}

-- Objetos que pueden tocar. Las probabilidades salen de los pesos (suman 100).
TowerRound.ITEMS = {
	{
		id = "bloques",
		name = "Bloques",
		weight = 28,
		uses = 8,
		description = "Pon un bloque delante de tus pies: sirve para hacer puentes",
	},
	{
		id = "empujon",
		name = "Empujón",
		weight = 16,
		uses = 3,
		description = "Empuja al jugador que tengas delante",
	},
	{
		id = "plataforma",
		name = "Plataforma",
		weight = 13,
		uses = 1,
		description = "Crea un suelo de 3x3 bloques bajo tus pies",
	},
	{
		id = "escudo",
		name = "Escudo",
		weight = 10,
		uses = 1,
		description = "Nadie puede empujarte durante 10 segundos",
	},
	{
		id = "escalera",
		name = "Escalera",
		weight = 8,
		uses = 2,
		description = "Sube 4 escalones hacia donde miras: para escapar de la lava",
	},
	{
		id = "bomba",
		name = "Bomba",
		weight = 6,
		uses = 1,
		description = "Lánzala delante: rompe bloques y empuja a quien esté cerca",
	},
	{
		id = "arpon",
		name = "Arpón",
		weight = 6,
		uses = 2,
		description = "Dispara al rival que apuntas (hasta 45 studs) y lo trae volando hasta tu torre",
	},
	{
		id = "gancho",
		name = "Gancho",
		weight = 6,
		uses = 2,
		description = "Engánchate a la torre o bloque que apuntas y sal disparado hasta encima",
	},
	{
		id = "cambiazo",
		name = "Cambiazo",
		weight = 5,
		uses = 1,
		description = "Cambia tu sitio por el del rival que apuntas: úsalo cuando el tuyo se hunda",
		rarity = "epico",
	},
	{
		id = "agujero",
		name = "Agujero negro",
		weight = 2,
		uses = 1,
		description = "Lánzalo delante: arrastra a todos los rivales y luego implosiona",
		rarity = "legendario",
	},
} :: { Item }

-- Celdas (x, z) que ocupa una torre centrada en (x, z): un cuadrado de TOWER_CELLS x TOWER_CELLS.
function TowerRound.towerCells(x: number, z: number): { { x: number, z: number } }
	local cells = {}
	local reach = (TowerRound.TOWER_CELLS - 1) // 2
	for dx = -reach, reach do
		for dz = -reach, reach do
			table.insert(cells, { x = x + dx * TowerRound.CELL, z = z + dz * TowerRound.CELL })
		end
	end
	return cells
end

TowerRound.STAIR_STEPS = 4
TowerRound.BOMB_DISTANCE = 9 -- studs delante del jugador donde cae la bomba
TowerRound.BOMB_FUSE = 1.5 -- segundos hasta que explota
TowerRound.BOMB_RADIUS = 7 -- rompe los bloques construidos a esta distancia (las torres no)
TowerRound.BOMB_PUSH_RADIUS = 10
TowerRound.BOMB_PUSH_SPEED = 55

-- Agujero negro: aparece HOLE_DISTANCE studs delante, tira de los rivales cada HOLE_PULSE y al final
-- rompe los bloques cercanos. A quien lo lanza no le afecta.
TowerRound.HOLE_DISTANCE = 15
TowerRound.HOLE_SECONDS = 4
TowerRound.HOLE_PULSE = 0.5
TowerRound.HOLE_RADIUS = 24
TowerRound.HOLE_PULL_SPEED = 34
TowerRound.HOLE_BLAST_RADIUS = 7

TowerRound.SHIELD_SECONDS = 10
TowerRound.PUSH_RANGE = 8
TowerRound.PUSH_SPEED = 70 -- velocidad horizontal del empujón (studs/s)
TowerRound.PUSH_LIFT = 30

-- ===== Arpón y Gancho =====
-- Los dos apuntan hacia donde mira el personaje (en horizontal): eligen el objetivo más centrado en un
-- cono delante de ti. El Arpón trae a un rival hasta tu torre; el Gancho te lanza a ti encima de una
-- torre o bloque. Ambos usan un lanzamiento calculado para caer justo en el sitio (ver launchVelocity).
TowerRound.HARPOON_RANGE = 45
TowerRound.HARPOON_MIN = 4
TowerRound.HARPOON_AIM = 0.9 -- coseno del cono de apuntado (unos 25°)
TowerRound.HARPOON_LAND = 3 -- studs delante de ti donde cae el rival
TowerRound.GRAPPLE_RANGE = 45
TowerRound.GRAPPLE_MIN = 6
TowerRound.GRAPPLE_AIM = 0.85 -- unos 30°
TowerRound.LAUNCH_SPEED = 55 -- velocidad horizontal de referencia del vuelo (studs/s)
TowerRound.LAUNCH_MAX_SPEED = 190 -- por debajo del tope que acepta el cliente (200)
TowerRound.LAUNCH_MIN_SECONDS = 0.4

export type Point = { x: number, y: number, z: number }

-- Índice del punto más centrado en el cono (desempata el más cercano), o nil si no hay ninguno.
function TowerRound.pickTarget(
	ox: number,
	oz: number,
	lookX: number,
	lookZ: number,
	points: { Point },
	minDistance: number,
	maxDistance: number,
	minDot: number
): number?
	local length = math.sqrt(lookX * lookX + lookZ * lookZ)
	if length < 1e-3 then
		return nil
	end
	local lx, lz = lookX / length, lookZ / length
	local best, bestScore = nil, -math.huge
	for i, point in points do
		local dx, dz = point.x - ox, point.z - oz
		local distance = math.sqrt(dx * dx + dz * dz)
		if distance >= minDistance and distance <= maxDistance then
			local dot = (dx * lx + dz * lz) / distance
			if dot >= minDot then
				local score = dot - distance / maxDistance * 0.1
				if score > bestScore then
					best, bestScore = i, score
				end
			end
		end
	end
	return best
end

-- Lanzamiento de `from` a `to`: la velocidad horizontal se mantiene fija todo el vuelo (`seconds`) y en vertical
-- manda la gravedad, así que la parábola acaba justo en `to`. Devuelve la velocidad inicial y la duración.
export type Launch = { x: number, y: number, z: number, seconds: number }

function TowerRound.launchVelocity(from: Point, to: Point, gravity: number): Launch
	local dx, dy, dz = to.x - from.x, to.y - from.y, to.z - from.z
	local distance = math.sqrt(dx * dx + dz * dz)
	local total = math.max(distance / TowerRound.LAUNCH_SPEED, TowerRound.LAUNCH_MIN_SECONDS)
	local vy = (dy + 0.5 * gravity * total * total) / total
	-- Muy alto: se alarga el vuelo hasta que la velocidad entra en el tope.
	while math.sqrt((distance / total) ^ 2 + vy * vy) > TowerRound.LAUNCH_MAX_SPEED and total < 3 do
		total += 0.05
		vy = (dy + 0.5 * gravity * total * total) / total
	end
	return { x = dx / total, y = vy, z = dz / total, seconds = total }
end

-- Dónde cae el rival del Arpón: un poco delante de quien lo lanza, a su altura.
function TowerRound.harpoonLanding(from: Point, target: Point): Point
	local dx, dz = target.x - from.x, target.z - from.z
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance < 1e-3 then
		return { x = from.x, y = from.y + 1, z = from.z }
	end
	local reach = math.min(TowerRound.HARPOON_LAND, distance)
	return { x = from.x + dx / distance * reach, y = from.y + 1, z = from.z + dz / distance * reach }
end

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
	return TowerRound.layout("anillo", count).towers
end

-- ===== Arenas: cada ronda las torres se colocan de una forma distinta =====

export type Arena = { id: string, name: string, description: string }

TowerRound.ARENAS = {
	{ id = "anillo", name = "Anillo", description = "Torres en círculo" },
	{ id = "cuadricula", name = "Cuadrícula", description = "Torres en filas y columnas" },
	{ id = "zigzag", name = "Zigzag", description = "Dos filas desplazadas: los vecinos quedan cerca" },
	{ id = "corona", name = "Corona", description = "Círculo con un islote en el centro: todos van a por él" },
} :: { Arena }

TowerRound.ISLAND_CELLS = 1 -- el islote de la Corona mide (2·n+1)² celdas: 3x3

function TowerRound.arena(id: string): Arena?
	for _, arena in TowerRound.ARENAS do
		if arena.id == id then
			return arena
		end
	end
	return nil
end

-- Elige arena con una tirada en [0, 1), sin repetir la anterior.
function TowerRound.pickArena(roll: number, lastId: string?): Arena
	local list = {}
	for _, arena in TowerRound.ARENAS do
		if arena.id ~= lastId then
			table.insert(list, arena)
		end
	end
	local index = math.clamp(math.floor(math.clamp(roll, 0, 0.999999) * #list) + 1, 1, #list)
	return list[index]
end

export type Layout = {
	towers: { { x: number, z: number } },
	island: { { x: number, z: number } }, -- celdas del islote central (vacío si no hay)
}

local function circle(count: number, minRadius: number): { { x: number, z: number } }
	local radius = math.max(minRadius, count * TowerRound.TOWER_SPACING / (2 * math.pi))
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

-- Torres (y el islote, si lo hay) de una arena para `count` jugadores.
function TowerRound.layout(arenaId: string, count: number): Layout
	local spacing = TowerRound.TOWER_SPACING
	local towers: { { x: number, z: number } } = {}
	local island: { { x: number, z: number } } = {}
	if arenaId == "cuadricula" then
		-- Filas y columnas con el hueco del centro libre para el Núcleo: se rellenan los puntos de la
		-- rejilla del más cercano al centro al más lejano.
		local step = spacing + TowerRound.CELL
		local spots = {}
		for column = -2, 2 do
			for row = -2, 2 do
				if column ~= 0 or row ~= 0 then
					table.insert(spots, { column = column, row = row, angle = math.atan2(row, column) })
				end
			end
		end
		table.sort(spots, function(a, b)
			local da, db = a.column * a.column + a.row * a.row, b.column * b.column + b.row * b.row
			if da ~= db then
				return da < db
			end
			return a.angle < b.angle
		end)
		for i = 1, math.min(count, #spots) do
			table.insert(towers, {
				x = TowerRound.snap(TowerRound.ARENA_X + spots[i].column * step),
				z = TowerRound.snap(TowerRound.ARENA_Z + spots[i].row * step),
			})
		end
	elseif arenaId == "zigzag" then
		-- Dos filas desplazadas, a TOWER_SPACING del centro (ahí está el Núcleo).
		local stepX = 12
		local offsetZ = spacing
		for i = 1, count do
			table.insert(towers, {
				x = TowerRound.snap(TowerRound.ARENA_X + (i - (count + 1) / 2) * stepX),
				z = TowerRound.snap(TowerRound.ARENA_Z + (if i % 2 == 1 then -offsetZ else offsetZ)),
			})
		end
	elseif arenaId == "corona" then
		-- El islote ocupa el centro: las torres, a TOWER_SPACING de su borde como poco.
		local islandHalf = TowerRound.ISLAND_CELLS * TowerRound.CELL + TowerRound.CELL / 2
		towers = circle(count, spacing + islandHalf + TowerRound.CELL)
		local cx, cz = TowerRound.snap(TowerRound.ARENA_X), TowerRound.snap(TowerRound.ARENA_Z)
		for dx = -TowerRound.ISLAND_CELLS, TowerRound.ISLAND_CELLS do
			for dz = -TowerRound.ISLAND_CELLS, TowerRound.ISLAND_CELLS do
				table.insert(island, { x = cx + dx * TowerRound.CELL, z = cz + dz * TowerRound.CELL })
			end
		end
	else
		towers = circle(count, spacing)
	end
	return { towers = towers, island = island }
end

-- Celda delante del jugador, en el eje hacia el que más mira (así los puentes salen rectos).
function TowerRound.cellInFront(x: number, z: number, lookX: number, lookZ: number): (number, number)
	local cx, cz = TowerRound.snap(x), TowerRound.snap(z)
	if math.abs(lookX) >= math.abs(lookZ) then
		return cx + (if lookX >= 0 then TowerRound.CELL else -TowerRound.CELL), cz
	end
	return cx, cz + (if lookZ >= 0 then TowerRound.CELL else -TowerRound.CELL)
end

-- Celdas de una escalera que sube hacia donde mira el jugador, empezando delante de sus pies.
-- (x, z): posición del jugador; y: centro del bloque a ras de sus pies (blockY).
export type Cell = { x: number, y: number, z: number }

function TowerRound.stairCells(x: number, y: number, z: number, lookX: number, lookZ: number): { Cell }
	local cx, cz = TowerRound.snap(x), TowerRound.snap(z)
	local nx, nz = TowerRound.cellInFront(x, z, lookX, lookZ)
	local dx, dz = nx - cx, nz - cz
	local cells = {}
	for i = 1, TowerRound.STAIR_STEPS do
		table.insert(cells, { x = cx + dx * i, y = y + TowerRound.CELL * (i - 1), z = cz + dz * i })
	end
	return cells
end

-- Dónde cae una bomba: BOMB_DISTANCE delante (o `distance`), sin salirse de la arena.
function TowerRound.bombTarget(
	x: number,
	y: number,
	z: number,
	lookX: number,
	lookZ: number,
	distance: number?
): Cell
	local reach = distance or TowerRound.BOMB_DISTANCE
	local length = math.sqrt(lookX * lookX + lookZ * lookZ)
	local ux, uz = 0, 0
	if length > 1e-6 then
		ux, uz = lookX / length, lookZ / length
	end
	local half = TowerRound.ARENA_HALF_SIZE
	return {
		x = math.clamp(x + ux * reach, TowerRound.ARENA_X - half, TowerRound.ARENA_X + half),
		y = y,
		z = math.clamp(z + uz * reach, TowerRound.ARENA_Z - half, TowerRound.ARENA_Z + half),
	}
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

-- ===== El Núcleo: el premio del centro =====
-- Una losa de NUCLEUS_CELLS x NUCLEUS_CELLS bloques flota en el centro de la arena, un bloque más alta que
-- la cima de las torres: se llega haciendo un puente y saltando. Mientras estás encima, cada
-- NUCLEUS_SECONDS te toca un objeto gratis (los normales llegan cada 7-10 s), así que todos van a por él.
TowerRound.NUCLEUS_CELLS = 3
TowerRound.NUCLEUS_SECONDS = 4
TowerRound.NUCLEUS_Y = TowerRound.TOWER_TOP + TowerRound.CELL / 2 -- centro (en Y) de sus bloques

function TowerRound.nucleusCells(): { Cell }
	local cx, cz = TowerRound.snap(TowerRound.ARENA_X), TowerRound.snap(TowerRound.ARENA_Z)
	local reach = (TowerRound.NUCLEUS_CELLS - 1) // 2
	local cells = {}
	for dx = -reach, reach do
		for dz = -reach, reach do
			table.insert(cells, {
				x = cx + dx * TowerRound.CELL,
				y = TowerRound.NUCLEUS_Y,
				z = cz + dz * TowerRound.CELL,
			})
		end
	end
	return cells
end

-- ¿Está de pie sobre el Núcleo un personaje cuyos pies están en (x, feetY, z)?
function TowerRound.onNucleus(x: number, feetY: number, z: number): boolean
	local half = TowerRound.NUCLEUS_CELLS * TowerRound.CELL / 2 + 0.5
	local top = TowerRound.NUCLEUS_Y + TowerRound.CELL / 2
	return math.abs(x - TowerRound.ARENA_X) <= half
		and math.abs(z - TowerRound.ARENA_Z) <= half
		and feetY >= top - 0.5
		and feetY <= top + 4
end

-- Suma `dt` segundos al tiempo acumulado en el Núcleo. Devuelve el tiempo que queda acumulado y
-- cuántos objetos gratis se han ganado.
function TowerRound.nucleusTick(seconds: number, dt: number): (number, number)
	local total = math.max(seconds, 0) + math.max(dt, 0)
	local earned = total // TowerRound.NUCLEUS_SECONDS
	return total - earned * TowerRound.NUCLEUS_SECONDS, earned
end

-- ===== Dónde queda lo que colocas =====
-- Lo usan el servidor (para colocarlo) y el cliente (para enseñar antes dónde quedará).
-- (x, z): posición del jugador · feetY: altura de sus pies · (lookX, lookZ): hacia dónde mira.
function TowerRound.buildCells(
	itemId: string,
	x: number,
	feetY: number,
	z: number,
	lookX: number,
	lookZ: number
): { Cell }
	local y = TowerRound.blockY(feetY)
	if itemId == "bloques" then
		local nx, nz = TowerRound.cellInFront(x, z, lookX, lookZ)
		return { { x = nx, y = y, z = nz } }
	elseif itemId == "plataforma" then
		local cx, cz = TowerRound.snap(x), TowerRound.snap(z)
		local cells = {}
		for dx = -1, 1 do
			for dz = -1, 1 do
				table.insert(cells, { x = cx + dx * TowerRound.CELL, y = y, z = cz + dz * TowerRound.CELL })
			end
		end
		return cells
	elseif itemId == "escalera" then
		return TowerRound.stairCells(x, y, z, lookX, lookZ)
	end
	return {}
end

-- ===== Lava, final de la ronda y premios =====

-- La lava empieza al pie de las torres y como mucho llega al límite de construcción.
function TowerRound.lavaStart(): number
	return TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
end

function TowerRound.lavaMax(): number
	return TowerRound.TOWER_TOP + TowerRound.BUILD_LIMIT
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

-- ===== Modificadores de ronda =====
-- Cada ronda sale uno al azar y cambia las reglas un poco, para que no haya dos rondas iguales.
--   itemSpeed: multiplica el tiempo entre objetos (0.5 = el doble de objetos)
--   reward: multiplica el premio
--   startItems: objetos extra al empezar
--   weights: pesos de los objetos que cambian (los que no salen, igual que siempre; 0 = no sale)
export type Modifier = {
	id: string,
	name: string,
	emoji: string,
	description: string,
	weight: number,
	itemSpeed: number,
	reward: number,
	startItems: { string },
	weights: { [string]: number },
}

TowerRound.MODIFIERS = {
	{
		id = "clasica",
		name = "Clásica",
		emoji = "🏰",
		description = "Las reglas de siempre",
		weight = 30,
		itemSpeed = 1,
		reward = 1,
		startItems = {},
		weights = {},
	},
	{
		id = "lluvia",
		name = "Lluvia de objetos",
		emoji = "🎁",
		description = "Los objetos llegan el doble de rápido",
		weight = 15,
		itemSpeed = 0.5,
		reward = 1,
		startItems = {},
		weights = {},
	},
	{
		id = "pelea",
		name = "Todos contra todos",
		emoji = "👊",
		description = "Solo salen objetos de pelea · premio +25 %",
		weight = 15,
		itemSpeed = 0.8,
		reward = 1.25,
		startItems = { "empujon" },
		weights = { plataforma = 0, escalera = 0, gancho = 0, empujon = 30, arpon = 20, bomba = 15 },
	},
	{
		id = "constructores",
		name = "Constructores",
		emoji = "🧱",
		description = "Empiezas con Plataforma y Escalera, y salen más bloques",
		weight = 15,
		itemSpeed = 1,
		reward = 1,
		startItems = { "plataforma", "escalera" },
		weights = { bloques = 45, plataforma = 20, escalera = 14 },
	},
	{
		id = "ganchos",
		name = "Locura de ganchos",
		emoji = "🪝",
		description = "Todos empiezan con Arpón y Gancho, y salen muchos más",
		weight = 12,
		itemSpeed = 1,
		reward = 1,
		startItems = { "arpon", "gancho" },
		weights = { arpon = 20, gancho = 20 },
	},
	{
		id = "doble",
		name = "Premio doble",
		emoji = "💰",
		description = "El premio de esta ronda vale el doble",
		weight = 8,
		itemSpeed = 1,
		reward = 2,
		startItems = {},
		weights = {},
	},
} :: { Modifier }

function TowerRound.modifier(id: string): Modifier?
	for _, modifier in TowerRound.MODIFIERS do
		if modifier.id == id then
			return modifier
		end
	end
	return nil
end

-- Elige el modificador con una tirada r en [0, 1).
function TowerRound.pickModifier(r: number): Modifier
	local total = 0
	for _, modifier in TowerRound.MODIFIERS do
		total += modifier.weight
	end
	local target = math.clamp(r, 0, 0.999999) * total
	local acc = 0
	for _, modifier in TowerRound.MODIFIERS do
		acc += modifier.weight
		if target < acc then
			return modifier
		end
	end
	return TowerRound.MODIFIERS[#TowerRound.MODIFIERS]
end

-- Como rollItem, pero con los pesos cambiados por un modificador.
function TowerRound.rollItemWith(weights: { [string]: number }, r: number): Item
	local function weightOf(item: Item): number
		local custom = weights[item.id]
		return if custom ~= nil then custom else item.weight
	end
	local total = 0
	for _, item in TowerRound.ITEMS do
		total += weightOf(item)
	end
	local target = math.clamp(r, 0, 0.999999) * total
	local acc = 0
	for _, item in TowerRound.ITEMS do
		acc += weightOf(item)
		if target < acc then
			return item
		end
	end
	return TowerRound.ITEMS[1]
end

-- ===== Eliminaciones =====
-- Si alguien cae poco después de que otro le empuje, arponee o le alcance su bomba, la eliminación es
-- de ese otro: sube su premio y se anuncia a todos.
TowerRound.CREDIT_SECONDS = 6
TowerRound.KILL_BONUS = 0.25 -- +25 % de premio por eliminación
TowerRound.KILL_BONUS_MAX = 1 -- hasta +100 %

function TowerRound.creditFor(hitAt: number?, now: number): boolean
	return hitAt ~= nil and now - hitAt <= TowerRound.CREDIT_SECONDS and now >= hitAt
end

function TowerRound.killBonus(kills: number): number
	return 1 + math.min(math.max(kills, 0) * TowerRound.KILL_BONUS, TowerRound.KILL_BONUS_MAX)
end

-- ===== Duelo final =====
-- Cuando de una ronda de 3 o más quedan 2, la lava sube sin parar hasta el límite: siempre hay desenlace.
TowerRound.DUEL_LAVA_SECONDS = 75 -- lo que tarda en llegar al tope
TowerRound.DUEL_ITEM_SPEED = 0.5 -- los objetos llegan el doble de rápido
TowerRound.DUEL_ITEMS = { "empujon", "arpon" }

function TowerRound.isDuel(alive: number, started: number): boolean
	return started >= 3 and alive == 2
end

-- Altura mínima de la lava `seconds` después de empezar el duelo, si entonces estaba en `from`.
function TowerRound.duelLava(from: number, seconds: number): number
	local progress = math.clamp(seconds / TowerRound.DUEL_LAVA_SECONDS, 0, 1)
	return from + (TowerRound.lavaMax() - from) * progress
end

-- ===== Rey del Caos =====
-- Lleva la corona quien más eliminaciones tiene (desde KING_KILLS). Tirarlo da un premio extra.
TowerRound.KING_KILLS = 2
TowerRound.BOUNTY_BONUS = 0.5
TowerRound.BOUNTY_MAX = 2 -- coronas que cuentan como mucho en una ronda

-- Quién es el rey entre los vivos (`kills`: eliminaciones de cada uno). Un empate no quita la corona.
function TowerRound.king(kills: { [any]: number }, current: any?): any?
	local best = current
	local bestKills = if current ~= nil then kills[current] or 0 else 0
	if bestKills < TowerRound.KING_KILLS then
		best, bestKills = nil, TowerRound.KING_KILLS - 1
	end
	for who, count in kills do
		if count > bestKills then
			best, bestKills = who, count
		end
	end
	return best
end

function TowerRound.bountyBonus(crowns: number): number
	return 1 + math.clamp(crowns, 0, TowerRound.BOUNTY_MAX) * TowerRound.BOUNTY_BONUS
end

function TowerRound.killTitle(kills: number): string
	if kills >= 4 then
		return "¡IMPARABLE!"
	elseif kills == 3 then
		return "¡Triple eliminación!"
	elseif kills == 2 then
		return "¡Doble eliminación!"
	end
	return "¡Eliminación!"
end

return TowerRound
