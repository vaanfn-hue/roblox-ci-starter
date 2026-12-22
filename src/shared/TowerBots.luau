--!strict
-- TowerBots: rivales que controla el juego en Torres del Caos cuando hay pocos jugadores (lógica pura,
-- con tests). El servidor (BotService) mueve los personajes; aquí se decide cuántos entran, cuándo
-- construyen, a quién empujan y cuántos bloques tienen.
--   · Rellenan hasta TARGET_TOTAL participantes (nunca más de MAX_BOTS): solo o con un amigo ya hay
--     ronda de verdad, y con 4 jugadores reales no entra ninguno.
--   · Juegan "bien pero no perfecto": reaccionan con retraso, a veces no construyen a tiempo y tienen
--     bloques limitados, así que un jugador que construye con cabeza les gana.
--   · No cobran premios ni cuentan para rankings; eliminarlos sí cuenta como eliminación.

local TowerBots = {}

export type Point = { x: number, y: number, z: number }

TowerBots.ENABLED = true
TowerBots.TARGET_TOTAL = 4 -- jugadores + bots que se buscan en cada ronda
TowerBots.MAX_BOTS = 3
TowerBots.BLOCKS_START = 10
TowerBots.BLOCKS_PER_ITEM = 3 -- cada vez que a los jugadores les toca un objeto, los bots ganan bloques
TowerBots.BLOCKS_MAX = 18
TowerBots.BUILD_GAP = 9 -- empiezan a subir cuando la lava está a menos de esto de sus pies
TowerBots.BRIDGE_RESERVE = 5 -- bloques que se guardan para subir: solo tienden puentes con más que esto
TowerBots.BUILD_DELAY = { 0.6, 1.6 } -- segundos entre bloque y bloque (al azar)
TowerBots.MISTAKE_CHANCE = 0.12 -- a veces se "despistan" y no ponen el bloque a tiempo
TowerBots.PUSH_COOLDOWN = { 7, 13 }
TowerBots.PUSH_REACH = 9 -- un poco más que el alcance del Empujón (8)
TowerBots.PUSH_HEIGHT = 6 -- solo empujan a quien está más o menos a su altura
TowerBots.WANDER_DELAY = { 2.5, 5.5 }

TowerBots.NAMES = {
	"Brasa",
	"Ceniza",
	"Chispa",
	"Magma",
	"Pómez",
	"Basalto",
	"Ascua",
	"Humo",
	"Volcanito",
	"Lavita",
	"Fumarola",
	"Obsidiana",
}

-- Cuántos bots entran con `humans` jugadores reales.
function TowerBots.botsFor(humans: number): number
	if not TowerBots.ENABLED or humans < 1 then
		return 0
	end
	return math.clamp(TowerBots.TARGET_TOTAL - humans, 0, TowerBots.MAX_BOTS)
end

-- Jugadores necesarios en la cola para empezar: con bots basta uno (si no, los de siempre).
function TowerBots.minPlayers(normal: number): number
	return if TowerBots.ENABLED then 1 else normal
end

-- Nombres distintos para los bots de una ronda (r: números al azar entre 0 y 1, uno por bot).
function TowerBots.pickNames(count: number, r: { number }): { string }
	local pool = table.clone(TowerBots.NAMES)
	local names = {}
	for i = 1, math.min(count, #pool) do
		local index = math.clamp(math.floor((r[i] or 0) * #pool) + 1, 1, #pool)
		table.insert(names, table.remove(pool, index) :: string)
	end
	return names
end

-- ¿Pone un bloque ahora? `gap`: studs entre sus pies y la lava. `roll`: número al azar (0-1).
function TowerBots.shouldBuild(gap: number, blocks: number, roll: number): boolean
	return blocks > 0 and gap < TowerBots.BUILD_GAP and roll >= TowerBots.MISTAKE_CHANCE
end

-- ¿Tiende un puente hacia otra celda? Solo sin lava cerca y con bloques de sobra para subir luego.
function TowerBots.shouldBridge(gap: number, blocks: number): boolean
	return gap >= TowerBots.BUILD_GAP and blocks > TowerBots.BRIDGE_RESERVE
end

function TowerBots.refill(blocks: number): number
	return math.min(TowerBots.BLOCKS_MAX, blocks + TowerBots.BLOCKS_PER_ITEM)
end

-- A quién empuja: el más cercano dentro del alcance y a su altura. Devuelve su índice o nil.
function TowerBots.pushTarget(bot: Point, targets: { Point }): number?
	local best, bestDistance = nil, math.huge
	for index, target in targets do
		local dx, dz = target.x - bot.x, target.z - bot.z
		local distance = math.sqrt(dx * dx + dz * dz)
		local inReach = distance > 0.5 and distance <= TowerBots.PUSH_REACH
		if inReach and math.abs(target.y - bot.y) <= TowerBots.PUSH_HEIGHT and distance < bestDistance then
			best, bestDistance = index, distance
		end
	end
	return best
end

-- Celda vecina hacia la que se mueve (o construye) al pasear: una de las 4 direcciones.
function TowerBots.wanderStep(roll: number): (number, number)
	local steps = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
	local step = steps[math.clamp(math.floor(roll * 4) + 1, 1, 4)]
	return step[1], step[2]
end

-- Paso de una celda hacia un punto (por el eje en que está más lejos).
function TowerBots.stepToward(dx: number, dz: number): (number, number)
	if math.abs(dx) >= math.abs(dz) then
		return if dx >= 0 then 1 else -1, 0
	end
	return 0, if dz >= 0 then 1 else -1
end

-- Número al azar entre los dos de un rango {min, max}.
function TowerBots.between(range: { number }, roll: number): number
	return range[1] + (range[2] - range[1]) * math.clamp(roll, 0, 1)
end

return TowerBots
