--!strict
-- Social: logros, títulos, temporada semanal y bonus de amigos (lógica pura, con tests).
--   · Logros: cada uno se comprueba con los datos reales del jugador (Snapshot), da un premio en
--     segundos de ingresos UNA vez y desbloquea un título que se ve sobre el personaje.
--   · Temporada: cada semana (lunes 00:00 UTC) empieza un ranking nuevo de victorias. Los 10 primeros
--     de la semana anterior cobran un premio al volver a entrar.
--   · Amigos: jugar con amigos en el mismo servidor sube los ingresos (+10 % por amigo, hasta +30 %).
-- El estado guardado (State) vive en progress.social; aquí se valida (sanitize) y se actualiza.

local Social = {}

export type Snapshot = {
	wins: number,
	rounds: number,
	bestStreak: number,
	bestSeconds: number,
	rebirths: number,
	hatched: number,
	bestPetTier: number, -- 1 = común … 5 = legendaria, 6 = mítica; 0 = sin mascotas
	eggTypes: number, -- tipos de huevo distintos que ha abierto
	dailyStreak: number,
	seasonsTop: number, -- veces en el top 10 semanal
}

export type Achievement = {
	id: string,
	name: string,
	description: string,
	icon: string,
	title: string, -- lo que se ve sobre el personaje al elegirlo
	rarity: string, -- comun · raro · epico · legendario (colores de Theme.rarity)
	rewardSeconds: number, -- premio: segundos de ingresos
	check: (Snapshot) -> boolean,
}

export type State = {
	achievements: { string }, -- ids desbloqueados, en orden
	title: string?, -- id del logro cuyo título lleva puesto
	seasonClaimed: number, -- última semana cuyo premio cobró (-1 = ninguna)
	seasonsTop: number,
}

Social.REWARD_MIN = 100 -- monedas mínimas de un logro (para quien acaba de empezar)

Social.ACHIEVEMENTS = {
	{
		id = "superviviente",
		name = "Primera victoria",
		description = "Gana una ronda de Torres del Caos",
		icon = "🏆",
		title = "Superviviente",
		rarity = "comun",
		rewardSeconds = 120,
		check = function(s: Snapshot)
			return s.wins >= 1
		end,
	},
	{
		id = "renacido",
		name = "Renacer",
		description = "Haz tu primer rebirth",
		icon = "♻️",
		title = "Renacido",
		rarity = "comun",
		rewardSeconds = 120,
		check = function(s: Snapshot)
			return s.rebirths >= 1
		end,
	},
	{
		id = "veterano",
		name = "Veterano",
		description = "Juega 25 rondas",
		icon = "🎖️",
		title = "Veterano",
		rarity = "raro",
		rewardSeconds = 300,
		check = function(s: Snapshot)
			return s.rounds >= 25
		end,
	},
	{
		id = "inquebrantable",
		name = "Inquebrantable",
		description = "Aguanta 2:30 en una ronda",
		icon = "🛡️",
		title = "Inquebrantable",
		rarity = "raro",
		rewardSeconds = 300,
		check = function(s: Snapshot)
			return s.bestSeconds >= 150
		end,
	},
	{
		id = "criador",
		name = "Criador",
		description = "Abre 10 huevos",
		icon = "🥚",
		title = "Criador",
		rarity = "raro",
		rewardSeconds = 300,
		check = function(s: Snapshot)
			return s.hatched >= 10
		end,
	},
	{
		id = "explorador",
		name = "Explorador",
		description = "Abre 3 tipos de huevo distintos",
		icon = "🗺️",
		title = "Explorador",
		rarity = "raro",
		rewardSeconds = 300,
		check = function(s: Snapshot)
			return s.eggTypes >= 3
		end,
	},
	{
		id = "imparable",
		name = "Imparable",
		description = "Gana 3 rondas seguidas",
		icon = "🔥",
		title = "Imparable",
		rarity = "epico",
		rewardSeconds = 600,
		check = function(s: Snapshot)
			return s.bestStreak >= 3
		end,
	},
	{
		id = "constante",
		name = "Constante",
		description = "Entra 7 días seguidos",
		icon = "📅",
		title = "Constante",
		rarity = "epico",
		rewardSeconds = 600,
		check = function(s: Snapshot)
			return s.dailyStreak >= 7
		end,
	},
	{
		id = "fenix",
		name = "Fénix",
		description = "Haz 5 rebirths",
		icon = "💫",
		title = "Fénix",
		rarity = "epico",
		rewardSeconds = 600,
		check = function(s: Snapshot)
			return s.rebirths >= 5
		end,
	},
	{
		id = "domador",
		name = "Domador de dragones",
		description = "Consigue una mascota legendaria",
		icon = "🐲",
		title = "Domador de Dragones",
		rarity = "legendario",
		rewardSeconds = 1200,
		check = function(s: Snapshot)
			return s.bestPetTier >= 5
		end,
	},
	{
		id = "leyenda",
		name = "Leyenda del Caos",
		description = "Gana 50 rondas",
		icon = "👑",
		title = "Leyenda del Caos",
		rarity = "legendario",
		rewardSeconds = 1200,
		check = function(s: Snapshot)
			return s.wins >= 50
		end,
	},
	{
		id = "elite",
		name = "Élite semanal",
		description = "Acaba una semana en el top 10",
		icon = "🌟",
		title = "Élite Semanal",
		rarity = "legendario",
		rewardSeconds = 1200,
		check = function(s: Snapshot)
			return s.seasonsTop >= 1
		end,
	},
} :: { Achievement }

local byId: { [string]: Achievement } = {}
for _, achievement in Social.ACHIEVEMENTS do
	byId[achievement.id] = achievement
end

function Social.achievement(id: string): Achievement?
	return byId[id]
end

-- ===== Estado guardado =====

function Social.default(): State
	return { achievements = {}, title = nil, seasonClaimed = -1, seasonsTop = 0 }
end

local function whole(value: any, low: number, high: number): number?
	if type(value) ~= "number" or value ~= value or value < low or value > high then
		return nil
	end
	return math.floor(value)
end

-- Convierte lo guardado en un estado válido: solo logros que existen, sin repetidos, y un título que
-- el jugador tenga desbloqueado. Nunca lanza errores.
function Social.sanitize(raw: any): (State, boolean)
	local result = Social.default()
	if raw == nil then
		return result, false
	end
	if type(raw) ~= "table" then
		return result, true
	end
	local repaired = false
	local seen: { [string]: boolean } = {}
	if type(raw.achievements) == "table" then
		for _, id in raw.achievements do
			if type(id) == "string" and byId[id] and not seen[id] then
				seen[id] = true
				table.insert(result.achievements, id)
			else
				repaired = true
			end
		end
	elseif raw.achievements ~= nil then
		repaired = true
	end
	if raw.title ~= nil then
		if type(raw.title) == "string" and seen[raw.title] then
			result.title = raw.title
		else
			repaired = true
		end
	end
	local claimed = whole(raw.seasonClaimed, -1, 1e6)
	if claimed then
		result.seasonClaimed = claimed
	elseif raw.seasonClaimed ~= nil then
		repaired = true
	end
	local top = whole(raw.seasonsTop, 0, 1e6)
	if top then
		result.seasonsTop = top
	elseif raw.seasonsTop ~= nil then
		repaired = true
	end
	return result, repaired
end

function Social.has(state: State, id: string): boolean
	return table.find(state.achievements, id) ~= nil
end

-- Logros que el jugador cumple y aún no tenía. No cambia el estado.
function Social.newlyUnlocked(state: State, snapshot: Snapshot): { Achievement }
	local result = {}
	for _, achievement in Social.ACHIEVEMENTS do
		if not Social.has(state, achievement.id) and achievement.check(snapshot) then
			table.insert(result, achievement)
		end
	end
	return result
end

-- Apunta un logro (una sola vez). Devuelve true si es nuevo.
function Social.unlock(state: State, id: string): boolean
	if byId[id] == nil or Social.has(state, id) then
		return false
	end
	table.insert(state.achievements, id)
	return true
end

-- Elegir título: solo uno desbloqueado; nil o "" lo quita. Devuelve si se aceptó.
function Social.setTitle(state: State, id: string?): boolean
	if id == nil or id == "" then
		state.title = nil
		return true
	end
	if not Social.has(state, id) then
		return false
	end
	state.title = id
	return true
end

-- Monedas base del premio de un logro según los ingresos por segundo.
function Social.reward(achievement: Achievement, incomePerSecond: number): number
	local income = if incomePerSecond == incomePerSecond
			and incomePerSecond > 0
			and incomePerSecond < math.huge
		then incomePerSecond
		else 0
	return math.max(Social.REWARD_MIN, math.floor(income * achievement.rewardSeconds))
end

-- ===== Temporada semanal =====

Social.SECONDS_PER_WEEK = 7 * 86400
-- El 1-1-1970 fue jueves: con 3 días de desfase las semanas empiezan el lunes a las 00:00 UTC.
local WEEK_OFFSET = 3 * 86400

function Social.weekIndex(now: number): number
	return math.floor((now + WEEK_OFFSET) / Social.SECONDS_PER_WEEK)
end

-- Segundos que faltan para que empiece la semana siguiente.
function Social.secondsToNextWeek(now: number): number
	local nextStart = (Social.weekIndex(now) + 1) * Social.SECONDS_PER_WEEK - WEEK_OFFSET
	return math.max(0, nextStart - now)
end

-- Premio de la temporada según el puesto (segundos de ingresos). nil fuera del top 10.
Social.SEASON_TOP = 10
function Social.seasonPrizeSeconds(rank: number): number?
	if rank == 1 then
		return 3600
	elseif rank == 2 then
		return 2400
	elseif rank == 3 then
		return 1800
	elseif rank >= 4 and rank <= Social.SEASON_TOP then
		return 900
	end
	return nil
end

-- ¿Puede cobrar el premio de la semana `week`? Solo una vez por semana.
function Social.canClaimSeason(state: State, week: number): boolean
	return state.seasonClaimed < week
end

function Social.claimSeason(state: State, week: number)
	state.seasonClaimed = week
	state.seasonsTop += 1
end

-- ===== Amigos =====

Social.FRIEND_BONUS = 0.10
Social.FRIEND_BONUS_MAX = 3 -- amigos que cuentan

function Social.friendMultiplier(friendsHere: number): number
	local n = math.clamp(math.floor(if friendsHere == friendsHere then friendsHere else 0), 0, Social.FRIEND_BONUS_MAX)
	return 1 + n * Social.FRIEND_BONUS
end

return Social
