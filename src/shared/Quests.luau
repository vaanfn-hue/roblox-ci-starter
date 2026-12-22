--!strict
-- Quests: misiones diarias (lógica pura, con tests).
--   · Cada día (UTC) hay 3 misiones, las mismas para todos los jugadores ese día, de tipos distintos.
--   · El progreso lo suma el servidor cuando pasa algo de verdad (ronda jugada, eliminación, huevo…).
--   · Al completar una misión se paga su premio UNA vez (se apunta antes de pagar).
--   · Completar las 3 da un cofre extra, mayor cuanto más días seguidos lo consigas (racha).
-- El estado guardado (State) vive en progress.quests; aquí se valida y se actualiza.

local Quests = {}

export type Quest = {
	id: string,
	kind: string, -- qué cuenta: round · win · kill · nucleus · egg · upgrade · orb
	target: number,
	text: string,
	icon: string,
	rewardSeconds: number, -- premio: segundos de ingresos
}

export type State = {
	day: number,
	ids: { string },
	progress: { number },
	claimed: { boolean },
	streak: number, -- días seguidos completando las 3
	lastFull: number, -- último día en que completó las 3 (-1 = nunca)
}

Quests.PER_DAY = 3
Quests.REWARD_MIN = 200 -- monedas mínimas de una misión
Quests.CHEST_SECONDS = 300 -- cofre de las 3 misiones, antes de la racha
Quests.CHEST_STREAK_STEP = 0.25 -- +25 % por cada día seguido después del primero
Quests.CHEST_STREAK_MAX = 7

Quests.POOL = {
	{ id = "rondas3", kind = "round", target = 3, text = "Juega 3 rondas", icon = "🗼", rewardSeconds = 240 },
	{ id = "rondas6", kind = "round", target = 6, text = "Juega 6 rondas", icon = "🗼", rewardSeconds = 420 },
	{ id = "gana1", kind = "win", target = 1, text = "Gana 1 ronda", icon = "🏆", rewardSeconds = 420 },
	{ id = "gana2", kind = "win", target = 2, text = "Gana 2 rondas", icon = "🏆", rewardSeconds = 720 },
	{ id = "elimina2", kind = "kill", target = 2, text = "Elimina a 2 rivales", icon = "💥", rewardSeconds = 360 },
	{ id = "elimina5", kind = "kill", target = 5, text = "Elimina a 5 rivales", icon = "💥", rewardSeconds = 720 },
	{
		id = "nucleo15",
		kind = "nucleus",
		target = 15,
		text = "Aguanta 15 s en el Núcleo",
		icon = "🔆",
		rewardSeconds = 300,
	},
	{
		id = "nucleo40",
		kind = "nucleus",
		target = 40,
		text = "Aguanta 40 s en el Núcleo",
		icon = "🔆",
		rewardSeconds = 600,
	},
	{ id = "huevos2", kind = "egg", target = 2, text = "Abre 2 huevos", icon = "🥚", rewardSeconds = 240 },
	{ id = "huevos5", kind = "egg", target = 5, text = "Abre 5 huevos", icon = "🥚", rewardSeconds = 480 },
	{
		id = "mejoras10",
		kind = "upgrade",
		target = 10,
		text = "Compra 10 mejoras",
		icon = "⬆️",
		rewardSeconds = 180,
	},
	{
		id = "mejoras30",
		kind = "upgrade",
		target = 30,
		text = "Compra 30 mejoras",
		icon = "⬆️",
		rewardSeconds = 360,
	},
	{
		id = "orbes3",
		kind = "orb",
		target = 3,
		text = "Coge 3 orbes de la caldera",
		icon = "🌋",
		rewardSeconds = 240,
	},
} :: { Quest }

local byId: { [string]: Quest } = {}
for _, quest in Quests.POOL do
	byId[quest.id] = quest
end

function Quests.quest(id: string): Quest?
	return byId[id]
end

function Quests.dayIndex(now: number): number
	return math.floor(now / 86400)
end

function Quests.secondsToNextDay(now: number): number
	return (Quests.dayIndex(now) + 1) * 86400 - now
end

-- Las 3 misiones de un día: siempre las mismas para ese día y de tipos distintos.
function Quests.forDay(day: number): { string }
	-- Generador propio (igual en Roblox y en los tests): congruencial lineal con semilla el día.
	local seed = (day * 7919 + 17) % 2147483647
	local order = table.clone(Quests.POOL)
	for i = #order, 2, -1 do
		seed = (seed * 48271) % 2147483647
		local j = seed % i + 1
		order[i], order[j] = order[j], order[i]
	end
	local ids, kinds = {}, {}
	for _, quest in order do
		if not kinds[quest.kind] then
			kinds[quest.kind] = true
			table.insert(ids, quest.id)
			if #ids == Quests.PER_DAY then
				break
			end
		end
	end
	return ids
end

local function fresh(day: number, streak: number, lastFull: number): State
	local ids = Quests.forDay(day)
	local progress, claimed = {}, {}
	for i = 1, #ids do
		progress[i] = 0
		claimed[i] = false
	end
	return { day = day, ids = ids, progress = progress, claimed = claimed, streak = streak, lastFull = lastFull }
end

local function whole(value: any, min: number, max: number): number?
	if type(value) ~= "number" or value ~= value or value < min or value > max then
		return nil
	end
	return math.floor(value)
end

-- Convierte lo guardado en un estado válido para `day`. Si es de otro día, salen misiones nuevas
-- (la racha se conserva; se pierde al completar las 3 si no fue el día anterior). Nunca lanza errores.
function Quests.sanitize(raw: any, day: number): (State, boolean)
	if type(raw) ~= "table" then
		return fresh(day, 0, -1), raw ~= nil
	end
	local streak = whole(raw.streak, 0, Quests.CHEST_STREAK_MAX * 1000) or 0
	local lastFull = whole(raw.lastFull, -1, day) or -1
	local repaired = streak ~= raw.streak or lastFull ~= raw.lastFull
	if raw.day ~= day then
		return fresh(day, streak, lastFull), repaired
	end
	local state = fresh(day, streak, lastFull)
	-- Mismo día: se conserva el progreso de las misiones del día (si coinciden).
	if type(raw.ids) == "table" and type(raw.progress) == "table" and type(raw.claimed) == "table" then
		for i, id in state.ids do
			if raw.ids[i] == id then
				local quest = byId[id]
				local value = raw.progress[i]
				if type(value) == "number" and value == value and value >= 0 then
					state.progress[i] = math.min(value, quest.target)
				else
					repaired = true
				end
				state.claimed[i] = raw.claimed[i] == true and state.progress[i] >= quest.target
			else
				repaired = true
			end
		end
	else
		repaired = true
	end
	return state, repaired
end

-- Suma progreso a las misiones de ese tipo. Devuelve los índices de las misiones que se acaban de
-- completar (aún sin cobrar).
function Quests.add(state: State, kind: string, amount: number): { number }
	local completed = {}
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
		return completed
	end
	for i, id in state.ids do
		local quest = byId[id]
		if quest and quest.kind == kind and state.progress[i] < quest.target then
			state.progress[i] = math.min(quest.target, state.progress[i] + amount)
			if state.progress[i] >= quest.target and not state.claimed[i] then
				table.insert(completed, i)
			end
		end
	end
	return completed
end

-- Apunta la misión como cobrada. false si no estaba completa o ya se cobró.
function Quests.claim(state: State, index: number): boolean
	local id = state.ids[index]
	local quest = id and byId[id]
	if quest == nil or state.claimed[index] or state.progress[index] < quest.target then
		return false
	end
	state.claimed[index] = true
	return true
end

function Quests.allClaimed(state: State): boolean
	for i = 1, #state.ids do
		if not state.claimed[i] then
			return false
		end
	end
	return #state.ids > 0
end

-- Si ya están las 3 y el cofre de hoy no se ha dado, lo apunta y devuelve el día de la racha.
function Quests.claimChest(state: State): number?
	if not Quests.allClaimed(state) or state.lastFull >= state.day then
		return nil
	end
	state.streak = if state.lastFull == state.day - 1 then state.streak + 1 else 1
	state.lastFull = state.day
	return state.streak
end

function Quests.reward(seconds: number, incomePerSecond: number): number
	local income = if incomePerSecond == incomePerSecond and incomePerSecond > 0 then incomePerSecond else 0
	return math.max(Quests.REWARD_MIN, math.floor(seconds * income))
end

function Quests.chestSeconds(streak: number): number
	local days = math.clamp(streak, 1, Quests.CHEST_STREAK_MAX)
	return Quests.CHEST_SECONDS * (1 + (days - 1) * Quests.CHEST_STREAK_STEP)
end

return Quests
