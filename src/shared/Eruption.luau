--!strict
-- Eruption: reglas de la erupción de la caldera del hub (lógica pura, con tests).
-- Cada ERUPTION_SECONDS la caldera avisa, tiembla y escupe ORB_COUNT orbes de lava por la plaza. El primero
-- que toca un orbe se lo queda: vale ORB_SECONDS de sus ingresos (los dorados, GOLD_SECONDS). Así vale lo
-- mismo al principio que al final del juego, igual que los premios de Torres del Caos.

local Eruption = {}

Eruption.ERUPTION_SECONDS = 150 -- cada cuánto hay erupción
Eruption.WARNING_SECONDS = 8 -- aviso (temblor y cuenta atrás) antes de que estalle
Eruption.ORB_COUNT = 14
Eruption.GOLD_CHANCE = 0.15 -- probabilidad de que un orbe sea dorado
Eruption.ORB_SECONDS = 8 -- segundos de ingresos que da un orbe normal
Eruption.GOLD_SECONDS = 45 -- y uno dorado
Eruption.MIN_ORB = 25 -- monedas mínimas por orbe (para quien aún no gana casi nada)
Eruption.ORB_LIFETIME = 30 -- segundos que duran los orbes en el suelo
Eruption.ORB_HEIGHT = 3 -- altura a la que flotan sobre el suelo

-- La caldera está al sur de la plaza. Los orbes caen alrededor, sin meterse en la lava de la caldera.
Eruption.CENTER_X = 0 -- sin Vector3: los tests corren fuera de Roblox (Lune)
Eruption.CENTER_Z = 98
Eruption.POOL_RADIUS = 15 -- radio de la lava
Eruption.MIN_RADIUS = 21
Eruption.MAX_RADIUS = 38

export type Orb = { x: number, z: number, gold: boolean }

-- Dónde caen los orbes. `random` devuelve números en [0, 1): en el servidor, Random:NextNumber.
-- Se reparten en ángulos iguales (con algo de azar) para que no se amontonen en un sitio.
function Eruption.scatter(random: () -> number, count: number?): { Orb }
	local total = count or Eruption.ORB_COUNT
	local orbs = {}
	for i = 1, total do
		local angle = ((i - 1) + random() * 0.8) / total * math.pi * 2
		local radius = Eruption.MIN_RADIUS + random() * (Eruption.MAX_RADIUS - Eruption.MIN_RADIUS)
		table.insert(orbs, {
			x = Eruption.CENTER_X + math.cos(angle) * radius,
			z = Eruption.CENTER_Z + math.sin(angle) * radius,
			gold = random() < Eruption.GOLD_CHANCE,
		})
	end
	return orbs
end

-- Monedas que da un orbe a un jugador que gana `incomePerSecond` (base, sin multiplicadores).
function Eruption.orbReward(incomePerSecond: number, gold: boolean): number
	local income = if incomePerSecond == incomePerSecond then math.max(incomePerSecond, 0) else 0
	local seconds = if gold then Eruption.GOLD_SECONDS else Eruption.ORB_SECONDS
	return math.max(Eruption.MIN_ORB, math.floor(income * seconds))
end

-- Segundos que faltan para la próxima erupción, contando desde `startedAt` (cuando arrancó el servidor).
function Eruption.secondsToNext(startedAt: number, now: number): number
	local elapsed = math.max(now - startedAt, 0)
	return Eruption.ERUPTION_SECONDS - elapsed % Eruption.ERUPTION_SECONDS
end

return Eruption
