--!strict
-- SeasonPass: pase de temporada (lógica pura, con tests). La fila normal es gratis; la premium, con el
-- pase de juego "Pase premium" (Robux), que vale para todas las temporadas.
--   · Cada temporada dura SEASON_DAYS días y es la misma para todos (sale de la fecha UTC).
--   · Se gana experiencia jugando (XP): rondas, victorias, eliminaciones, Núcleo, orbes y misiones.
--   · Hay LEVELS niveles, cada uno con un premio que se cobra UNA vez.
--   · La fila premium (PREMIUM) son solo mascotas y skins, nada al azar ni ventajas en la torre. Los niveles
--     son los mismos: si lo compras tarde, cobras de golpe lo que ya habías alcanzado.
--   · Al cambiar de temporada se empieza de cero; lo alcanzado y sin cobrar se devuelve en `pending`
--     para que el servidor lo pague (nadie pierde un premio que ya se había ganado).
-- El estado (State) vive en progress.seasonPass; lo aplica SeasonPassService.

local SeasonPass = {}

export type Reward = {
	kind: "coins" | "item" | "pet",
	id: string?, -- item: objeto de Shop · pet: especie de Pets
	seconds: number, -- coins: segundos de ingresos. En los demás, lo que se paga si no se puede dar
	icon: string,
	name: string,
	special: boolean?, -- exclusivo del pase: se destaca en el panel
}

export type State = {
	season: number,
	xp: number,
	claimed: { boolean }, -- una casilla por nivel
	premium: boolean, -- tiene el pase premium (no se pierde al cambiar de temporada)
	premiumClaimed: { boolean },
}

SeasonPass.LEVELS = 30
SeasonPass.SEASON_DAYS = 30
SeasonPass.FIRST_DAY = 20808 -- día (desde 1970, UTC) en que empezó la temporada 1
SeasonPass.LEVEL_BASE = 150 -- experiencia del nivel 1
SeasonPass.LEVEL_STEP = 10 -- cada nivel pide esto más que el anterior
SeasonPass.REWARD_MIN = 200

-- Experiencia por unidad de cada cosa. Las mejoras y los huevos no dan: se podrían comprar sin jugar.
SeasonPass.XP = {
	round = 20,
	win = 60,
	kill = 15,
	nucleus = 1, -- por segundo encima del Núcleo
	orb = 3,
	quest = 60,
	chest = 100,
} :: { [string]: number }

local function coins(seconds: number): Reward
	return { kind = "coins", seconds = seconds, icon = "💰", name = "Monedas" }
end

local function item(id: string, icon: string, name: string, special: boolean?): Reward
	return { kind = "item", id = id, seconds = 600, icon = icon, name = name, special = special }
end

local function pet(id: string, icon: string, name: string): Reward
	return { kind = "pet", id = id, seconds = 1200, icon = icon, name = name, special = true }
end

SeasonPass.REWARDS = {
	coins(60),
	item("monedas", "🧪", "Poción de monedas"),
	coins(90),
	item("suerte", "🍀", "Poción de suerte"),
	item("ceniza", "🌫️", "Rastro de ceniza", true),
	coins(120),
	item("suerte", "🍀", "Poción de suerte"),
	coins(150),
	item("monedas", "🧪", "Poción de monedas"),
	pet("zorro_estelar", "🌠", "Zorro Estelar"),
	coins(180),
	item("suerte", "🍀", "Poción de suerte"),
	coins(210),
	item("monedas", "🧪", "Poción de monedas"),
	item("meteorito", "☄️", "Bloques de meteorito", true),
	coins(240),
	item("monedas", "🧪", "Poción de monedas"),
	coins(270),
	item("suerte", "🍀", "Poción de suerte"),
	item("aurora", "🌠", "Rastro de aurora", true),
	coins(300),
	item("suerte", "🍀", "Poción de suerte"),
	coins(360),
	item("monedas", "🧪", "Poción de monedas"),
	item("oro_fundido", "🏆", "Bloques de oro fundido", true),
	coins(420),
	item("suerte", "🍀", "Poción de suerte"),
	coins(480),
	coins(600),
	pet("fenix_caos", "🔥", "Fénix del Caos"),
} :: { Reward }

-- Fila premium: nivel → premio. Uno al comprarlo (nivel 1) y luego uno cada 3 niveles.
SeasonPass.PREMIUM = {
	[1] = pet("lince_magma", "🐆", "Pantera del Caos"),
	[3] = item("glaciar", "🧊", "Objetos glaciares", true),
	[6] = item("rubi", "♦️", "Bloques de rubí", true),
	[9] = item("vacio", "🕳️", "Rastro del vacío", true),
	[12] = item("erupcion", "🌋", "Objetos en erupción", true),
	[15] = pet("leviatan", "🐋", "Leviatán Abisal"),
	[18] = item("abismo", "🔮", "Bloques del abismo", true),
	[21] = item("real", "👑", "Rastro real", true),
	[24] = item("imperial", "⚜️", "Objetos imperiales", true),
	[27] = item("plasma", "🟦", "Bloques de plasma", true),
	[30] = pet("emperador", "👑", "Dragón Emperador"),
} :: { [number]: Reward }

-- Temporada en curso (1, 2, 3…).
function SeasonPass.seasonOf(now: number): number
	local day = math.floor(now / 86400)
	return math.max(1, (day - SeasonPass.FIRST_DAY) // SeasonPass.SEASON_DAYS + 1)
end

function SeasonPass.secondsLeft(now: number): number
	local lastDay = SeasonPass.FIRST_DAY + SeasonPass.seasonOf(now) * SeasonPass.SEASON_DAYS
	return math.max(0, lastDay * 86400 - now)
end

-- Experiencia que pide pasar al nivel `level` desde el anterior.
function SeasonPass.cost(level: number): number
	return SeasonPass.LEVEL_BASE + SeasonPass.LEVEL_STEP * (level - 1)
end

-- Experiencia total necesaria para tener el nivel `level`.
function SeasonPass.totalFor(level: number): number
	return level * SeasonPass.LEVEL_BASE + SeasonPass.LEVEL_STEP * level * (level - 1) // 2
end

SeasonPass.MAX_XP = SeasonPass.totalFor(SeasonPass.LEVELS)

-- Nivel alcanzado (0 al empezar, hasta LEVELS).
function SeasonPass.levelOf(xp: number): number
	local level = 0
	while level < SeasonPass.LEVELS and xp >= SeasonPass.totalFor(level + 1) do
		level += 1
	end
	return level
end

function SeasonPass.newState(season: number): State
	return {
		season = season,
		xp = 0,
		claimed = table.create(SeasonPass.LEVELS, false),
		premium = false,
		premiumClaimed = table.create(SeasonPass.LEVELS, false),
	}
end

-- Niveles alcanzados cuyo premio sigue sin cobrar, de menor a mayor. `premium`: los de la fila premium
-- (ninguno si no tiene el pase).
function SeasonPass.unclaimed(state: State, premium: boolean?): { number }
	local list = {}
	if premium and not state.premium then
		return list
	end
	for level = 1, SeasonPass.levelOf(state.xp) do
		if premium then
			if SeasonPass.PREMIUM[level] and not state.premiumClaimed[level] then
				table.insert(list, level)
			end
		elseif not state.claimed[level] then
			table.insert(list, level)
		end
	end
	return list
end

-- Convierte lo guardado en un estado válido para `season`. Si era de una temporada anterior, empieza
-- de cero y devuelve los niveles que quedaron sin cobrar (los normales y los premium). Nunca lanza errores.
function SeasonPass.sanitize(raw: any, season: number): (State, { number }, { number })
	local state = SeasonPass.newState(season)
	if type(raw) ~= "table" or type(raw.season) ~= "number" or raw.season > season then
		return state, {}, {}
	end
	state.premium = raw.premium == true
	local xp = raw.xp
	if type(xp) == "number" and xp == xp and xp > 0 then
		state.xp = math.min(xp, SeasonPass.MAX_XP)
	end
	if type(raw.claimed) == "table" then
		for level = 1, SeasonPass.levelOf(state.xp) do
			state.claimed[level] = raw.claimed[level] == true
		end
	end
	if type(raw.premiumClaimed) == "table" then
		for level = 1, SeasonPass.levelOf(state.xp) do
			state.premiumClaimed[level] = raw.premiumClaimed[level] == true
		end
	end
	if raw.season ~= season then
		local fresh = SeasonPass.newState(season)
		fresh.premium = state.premium
		return fresh, SeasonPass.unclaimed(state), SeasonPass.unclaimed(state, true)
	end
	return state, {}, {}
end

-- Suma la experiencia de `amount` unidades de algo. Devuelve cuántos niveles ha subido.
function SeasonPass.add(state: State, kind: string, amount: number): number
	local each = SeasonPass.XP[kind]
	if each == nil or amount ~= amount or amount <= 0 or amount == math.huge then
		return 0
	end
	local before = SeasonPass.levelOf(state.xp)
	state.xp = math.min(SeasonPass.MAX_XP, state.xp + each * amount)
	return SeasonPass.levelOf(state.xp) - before
end

-- Apunta el premio de un nivel como cobrado. nil si no existe, no se ha alcanzado o ya se cobró.
function SeasonPass.claim(state: State, level: any, premium: boolean?): Reward?
	if type(level) ~= "number" or level % 1 ~= 0 or level < 1 or level > SeasonPass.levelOf(state.xp) then
		return nil
	end
	if premium and not state.premium then
		return nil
	end
	local reward = (if premium then SeasonPass.PREMIUM else SeasonPass.REWARDS)[level]
	local claimed = if premium then state.premiumClaimed else state.claimed
	if reward == nil or claimed[level] then
		return nil
	end
	claimed[level] = true
	return reward
end

-- Monedas (antes del multiplicador de rebirth) de un premio de `seconds` segundos de ingresos.
function SeasonPass.coins(seconds: number, incomePerSecond: number): number
	local income = if incomePerSecond == incomePerSecond and incomePerSecond > 0 then incomePerSecond else 0
	return math.max(SeasonPass.REWARD_MIN, math.floor(seconds * income))
end

return SeasonPass
