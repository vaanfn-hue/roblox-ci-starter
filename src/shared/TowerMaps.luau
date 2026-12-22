--!strict
-- TowerMaps: los mapas de Torres del Caos (lógica pura, con tests). Cada uno está en un sitio distinto del
-- mundo y se juega diferente. Se votan en la cola antes de cada ronda (con GhostVote).
--   · Volcán: el de siempre.
--   · Glaciar: el suelo resbala (cliente, TowerMapClient) y el bloque que pisas se rompe si te quedas quieto.
--   · Tormenta: rachas de viento que cambian de dirección y rayos, los dos con aviso.
-- Los peligros los lleva MapHazards; el decorado, MapScenery (el del volcán, WorldDressing).

local TowerMaps = {}

export type Rgb = { number }

export type Map = {
	id: string,
	name: string,
	icon: string,
	description: string, -- cabe en la tarjeta de la votación
	hazard: string, -- lo que sube desde abajo
	hazardIcon: string,
	x: number, -- centro de la arena (múltiplos de TowerRound.CELL)
	z: number,
	stone: string, -- material de las torres
	stoneColor: Rgb,
	glow: Rgb, -- grietas y luz de las torres
	card: Rgb, -- color de la tarjeta
}

TowerMaps.MAPS = {
	{
		id = "volcan",
		name = "Volcán",
		icon = "🌋",
		description = "El clásico",
		hazard = "La lava",
		hazardIcon = "🌋",
		x = -1500,
		z = 0,
		stone = "Basalt",
		stoneColor = { 62, 50, 74 },
		glow = { 255, 110, 30 },
		card = { 255, 120, 40 },
	},
	{
		id = "glaciar",
		name = "Glaciar",
		icon = "🧊",
		description = "Resbala · no te pares",
		hazard = "El agua helada",
		hazardIcon = "🌊",
		x = -1500,
		z = 1500,
		stone = "Glacier",
		stoneColor = { 126, 168, 200 },
		glow = { 90, 220, 255 },
		card = { 60, 170, 235 },
	},
	{
		id = "tormenta",
		name = "Tormenta",
		icon = "⛈️",
		description = "Viento y rayos",
		hazard = "La tormenta",
		hazardIcon = "🌩️",
		x = -1500,
		z = -1500,
		stone = "Slate",
		stoneColor = { 74, 78, 104 },
		glow = { 150, 130, 255 },
		card = { 130, 100, 235 },
	},
} :: { Map }

TowerMaps.VOTE_CLOSES = 3 -- la votación se cierra cuando faltan estos segundos para la ronda

function TowerMaps.get(id: any): Map
	for _, map in TowerMaps.MAPS do
		if map.id == id then
			return map
		end
	end
	return TowerMaps.MAPS[1]
end

function TowerMaps.ids(): { string }
	local ids = {}
	for _, map in TowerMaps.MAPS do
		table.insert(ids, map.id)
	end
	return ids
end

-- Si nadie vota: uno al azar que no sea el de la ronda anterior.
function TowerMaps.random(roll: number, lastId: string?): Map
	local list = {}
	for _, map in TowerMaps.MAPS do
		if map.id ~= lastId then
			table.insert(list, map)
		end
	end
	return list[math.floor(math.clamp(roll, 0, 0.999999) * #list) + 1]
end

-- ===== Glaciar =====

TowerMaps.ICE_STILL_SECONDS = 3 -- quieto este rato sobre un bloque construido: se agrieta
TowerMaps.ICE_MOVE = 2.5 -- studs que hay que moverse para que no cuente como quieto
TowerMaps.ICE_GRIP = 4 -- agarre del suelo: cuanto más bajo, más resbala

export type Anchor = { x: number, z: number, since: number }

-- ¿Lleva demasiado tiempo quieto? Devuelve desde dónde se mide ahora y si toca romper el bloque.
function TowerMaps.stillStep(anchor: Anchor?, x: number, z: number, now: number): (Anchor, boolean)
	if anchor == nil or math.sqrt((x - anchor.x) ^ 2 + (z - anchor.z) ^ 2) > TowerMaps.ICE_MOVE then
		return { x = x, z = z, since = now }, false
	end
	if now - anchor.since >= TowerMaps.ICE_STILL_SECONDS then
		return { x = x, z = z, since = now }, true
	end
	return anchor, false
end

-- Cuánto se acerca en `dt` segundos la dirección en la que resbalas a la que pulsas (0 a 1).
function TowerMaps.slideBlend(dt: number): number
	return 1 - math.exp(-TowerMaps.ICE_GRIP * math.max(dt, 0))
end

-- ===== Tormenta =====

TowerMaps.WIND_FIRST = 12 -- segundo de la primera racha
TowerMaps.WIND_EVERY = 9
TowerMaps.WIND_WARNING = 2 -- el viento se ve estos segundos antes de empujar
TowerMaps.WIND_SPEED = 14 -- studs/s durante el empujón (≈3.5 studs: desde el centro de la torre no caes)
TowerMaps.WIND_BOT_FACTOR = 0.2 -- los bots vuelan más rato con cada empujón: se les da menos
TowerMaps.BOLT_FIRST = 22
TowerMaps.BOLT_EVERY = 14

-- Dirección de la siguiente racha: siempre cambia bastante respecto a la anterior (entre 90° y 270°).
function TowerMaps.nextWind(angle: number, roll: number): number
	return (angle + math.pi / 2 + math.clamp(roll, 0, 1) * math.pi) % (2 * math.pi)
end

return TowerMaps
