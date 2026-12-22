--!strict
-- Progression: progreso que se guarda entre sesiones (lógica pura, con tests).
--   · Estadísticas de Torres del Caos: rondas, victorias, récord de tiempo y rachas de victorias.
--   · Recompensa diaria con racha de días seguidos (ciclo de 7).
-- SaveData guarda el bloque tal cual; aquí se valida (sanitize) y se actualiza.

local Progression = {}

export type TowerStats = {
	rounds: number,
	wins: number,
	bestSeconds: number, -- lo máximo que ha aguantado en una ronda
	streak: number, -- victorias seguidas ahora mismo
	bestStreak: number,
}

export type Daily = {
	lastDay: number, -- día (UTC, días desde 1970) de la última recompensa; -1 = nunca
	streak: number, -- días seguidos (1-7)
}

-- tutorial: paso del tutorial (ver Tutorial). nil = aún sin decidir (datos de antes del tutorial).
-- social: logros, título y temporada. Aquí solo se conserva; lo valida Social.sanitize en el servidor.
-- quests: misiones diarias; aquí solo se conservan, las valida Quests.sanitize en el servidor.
-- shop: pociones y cristales de las tiendas de monedas; los valida Shop.sanitize en el servidor.
-- seasonPass: pase de temporada; lo valida SeasonPass.sanitize en el servidor.
export type Progress = {
	tower: TowerStats,
	daily: Daily,
	tutorial: number?,
	social: any,
	settings: any,
	quests: any,
	shop: any,
	seasonPass: any,
}

-- Lo que se cuenta al jugador al acabar una ronda.
export type Summary = {
	won: boolean,
	wins: number,
	streak: number,
	bestSeconds: number,
	newRecord: boolean,
	bonus: number, -- multiplicador del premio de victoria por la racha
}

Progression.SECONDS_PER_DAY = 86400
Progression.STREAK_BONUS_STEP = 0.25 -- +25 % de premio por cada victoria seguida después de la primera
Progression.STREAK_BONUS_MAX = 2
-- Recompensa diaria: segundos de ingresos según el día de la racha, con un mínimo de monedas.
Progression.DAILY_SECONDS = { 60, 90, 120, 180, 240, 300, 600 }
Progression.DAILY_MIN = 50

function Progression.default(): Progress
	return {
		tower = { rounds = 0, wins = 0, bestSeconds = 0, streak = 0, bestStreak = 0 },
		daily = { lastDay = -1, streak = 0 },
		tutorial = nil,
		social = nil,
		settings = nil,
		quests = nil,
		shop = nil,
		seasonPass = nil,
	}
end

-- Entero >= 0 y finito; si no, 0 y se marca como reparado.
local function count(value: any, max: number?): (number, boolean)
	if type(value) ~= "number" or value ~= value or value < 0 or value == math.huge then
		return 0, value ~= nil
	end
	local n = math.floor(value)
	if max and n > max then
		return max, true
	end
	return n, n ~= value
end

-- Convierte lo guardado en un progreso válido. Nunca lanza errores.
function Progression.sanitize(raw: any): (Progress, boolean)
	local result = Progression.default()
	if raw == nil then
		return result, false
	end
	if type(raw) ~= "table" then
		return result, true
	end
	local repaired = false
	local tower = if type(raw.tower) == "table" then raw.tower else {}
	repaired = repaired or (raw.tower ~= nil and type(raw.tower) ~= "table")
	for _, key in { "rounds", "wins", "bestSeconds", "streak", "bestStreak" } do
		local value, bad = count(tower[key])
		result.tower[key] = value
		repaired = repaired or bad
	end
	local t = result.tower
	if t.wins > t.rounds or t.streak > t.wins or t.bestStreak < t.streak or t.bestStreak > t.wins then
		t.wins = math.min(t.wins, t.rounds)
		t.streak = math.min(t.streak, t.wins)
		t.bestStreak = math.clamp(t.bestStreak, t.streak, t.wins)
		repaired = true
	end

	local daily = if type(raw.daily) == "table" then raw.daily else {}
	repaired = repaired or (raw.daily ~= nil and type(raw.daily) ~= "table")
	local lastDay = daily.lastDay
	if type(lastDay) == "number" and lastDay == lastDay and lastDay >= -1 and lastDay < 1e7 then
		result.daily.lastDay = math.floor(lastDay)
	elseif lastDay ~= nil then
		repaired = true
	end
	local streak, badStreak = count(daily.streak, #Progression.DAILY_SECONDS)
	result.daily.streak = streak
	repaired = repaired or badStreak

	local tutorial = raw.tutorial
	if type(tutorial) == "number" and tutorial == tutorial and tutorial >= 1 and tutorial < 1000 then
		result.tutorial = math.floor(tutorial)
	elseif tutorial ~= nil then
		repaired = true
	end
	if type(raw.social) == "table" then
		result.social = raw.social
	elseif raw.social ~= nil then
		repaired = true
	end
	-- Ajustes (música, sonidos, efectos): aquí solo se guardan; los valida Settings.sanitize.
	if type(raw.settings) == "table" then
		result.settings = raw.settings
	elseif raw.settings ~= nil then
		repaired = true
	end
	if type(raw.quests) == "table" then
		result.quests = raw.quests
	elseif raw.quests ~= nil then
		repaired = true
	end
	if type(raw.shop) == "table" then
		result.shop = raw.shop
	elseif raw.shop ~= nil then
		repaired = true
	end
	if type(raw.seasonPass) == "table" then
		result.seasonPass = raw.seasonPass
	elseif raw.seasonPass ~= nil then
		repaired = true
	end
	return result, repaired
end

-- ===== Torres del Caos =====

-- Al empezar una ronda: cuenta la ronda y pone la racha a 0 YA (y se guarda así), para que salir
-- del juego a mitad de ronda no sirva para protegerla. Devuelve la racha que había.
function Progression.beginRound(stats: TowerStats): (TowerStats, number)
	local nextStats = table.clone(stats)
	nextStats.rounds += 1
	nextStats.streak = 0
	return nextStats, stats.streak
end

-- Al acabar la ronda (o al caer). `previousStreak` es lo que devolvió beginRound.
function Progression.finishRound(
	stats: TowerStats,
	previousStreak: number,
	won: boolean,
	survivedSeconds: number
): (TowerStats, Summary)
	local nextStats = table.clone(stats)
	local survived = math.max(0, math.floor(survivedSeconds))
	local newRecord = survived > stats.bestSeconds
	nextStats.bestSeconds = math.max(stats.bestSeconds, survived)
	if won then
		nextStats.wins += 1
		nextStats.streak = previousStreak + 1
		nextStats.bestStreak = math.max(stats.bestStreak, nextStats.streak)
	else
		nextStats.streak = 0
	end
	return nextStats,
		{
			won = won,
			wins = nextStats.wins,
			streak = nextStats.streak,
			bestSeconds = nextStats.bestSeconds,
			newRecord = newRecord,
			bonus = if won then Progression.streakBonus(nextStats.streak) else 1,
		}
end

-- Multiplicador del premio de victoria: 1 victoria = x1, 2 seguidas = x1.25 … hasta x2.
function Progression.streakBonus(streak: number): number
	if streak <= 1 then
		return 1
	end
	return math.min(1 + (streak - 1) * Progression.STREAK_BONUS_STEP, Progression.STREAK_BONUS_MAX)
end

-- ===== Recompensa diaria =====

function Progression.dayIndex(now: number): number
	return math.floor(now / Progression.SECONDS_PER_DAY)
end

-- Si hoy (UTC) aún no la ha cobrado: devuelve el nuevo estado y el día de la racha (1-7).
-- Si ya la cobró hoy: devuelve el estado igual y nil. Un día sin entrar reinicia la racha.
-- Si el reloj va hacia atrás (lastDay en el futuro) no se paga nada.
function Progression.claimDaily(daily: Daily, now: number): (Daily, number?)
	local today = Progression.dayIndex(now)
	if daily.lastDay >= today then
		return daily, nil
	end
	local cycle = #Progression.DAILY_SECONDS
	local streak = if daily.lastDay == today - 1 then daily.streak % cycle + 1 else 1
	return { lastDay = today, streak = streak }, streak
end

-- Monedas base de la recompensa del día `day` (1-7) según los ingresos por segundo.
function Progression.dailyReward(incomePerSecond: number, day: number): number
	local seconds = Progression.DAILY_SECONDS[math.clamp(day, 1, #Progression.DAILY_SECONDS)]
	local income = if incomePerSecond == incomePerSecond and incomePerSecond > 0 then incomePerSecond else 0
	return math.max(Progression.DAILY_MIN, math.floor(income * seconds))
end

return Progression
