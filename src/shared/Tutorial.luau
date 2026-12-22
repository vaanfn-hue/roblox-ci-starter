--!strict
-- Tutorial: los objetivos de los primeros minutos (lógica pura, con tests).
-- Cada paso se comprueba con datos que el servidor ya tiene (cartera, rondas, mascotas, cola), así que
-- no hace falta enganchar nada nuevo: el servidor mira el paso actual y, si se cumple, paga y avanza.
-- El paso guardado vive en progress.tutorial (Progression lo valida).

local Tutorial = {}

-- Lo que hace falta saber del jugador para comprobar los pasos.
export type Snapshot = {
	upgrades: number,
	rebirths: number,
	rounds: number, -- rondas de Torres del Caos jugadas
	hatched: number, -- huevos abiertos
	playing: boolean, -- jugando una ronda ahora mismo
}

-- Qué botón de la interfaz brilla.
export type Target = "play" | "upgrade" | "pets"

export type Step = {
	id: string,
	icon: string,
	title: string,
	hint: string,
	target: Target,
	done: (s: Snapshot) -> boolean,
	-- Progreso para la barra (actual, objetivo). nil = sin barra.
	progress: ((s: Snapshot) -> (number, number))?,
	rewardSeconds: number, -- premio: segundos de ingresos…
	rewardMin: number, -- …con un mínimo de monedas (al principio los ingresos son muy bajos)
}

Tutorial.STEPS = {
	{
		id = "ronda",
		icon = "🔥",
		title = "Juega tu primera ronda",
		hint = "Haz puentes con los bloques y que no te alcance la lava",
		target = "play",
		-- Al acabarla, no al empezar: el aviso no tapa la ronda.
		done = function(s)
			return s.rounds >= 1 and not s.playing
		end,
		rewardSeconds = 60,
		rewardMin = 100,
	},
	{
		id = "mejora",
		icon = "⬆️",
		title = "Compra tu primera mejora",
		hint = "Pulsa el botón verde de abajo (o la tecla E)",
		target = "upgrade",
		done = function(s)
			return s.upgrades >= 1
		end,
		rewardSeconds = 30,
		rewardMin = 25,
	},
	{
		id = "mejoras",
		icon = "📈",
		title = "Consigue 5 mejoras",
		hint = "Cada mejora te da más monedas por segundo",
		target = "upgrade",
		done = function(s)
			return s.upgrades >= 5
		end,
		progress = function(s)
			return math.min(s.upgrades, 5), 5
		end,
		rewardSeconds = 60,
		rewardMin = 60,
	},
	{
		id = "rondas",
		icon = "🏰",
		title = "Juega 3 rondas",
		hint = "Con cada ronda se desbloquea algo nuevo",
		target = "play",
		done = function(s)
			return s.rounds >= 3 and not s.playing
		end,
		progress = function(s)
			return math.min(s.rounds, 3), 3
		end,
		rewardSeconds = 120,
		rewardMin = 300,
	},
	{
		id = "huevo",
		icon = "🥚",
		title = "Abre tu primer huevo",
		hint = "Ahorra monedas y abre Mascotas (tecla P): multiplican tus ingresos",
		target = "pets",
		done = function(s)
			return s.hatched >= 1
		end,
		rewardSeconds = 300,
		rewardMin = 1000,
	},
} :: { Step }

Tutorial.DONE = #Tutorial.STEPS + 1

-- Paso inicial de alguien que no tenía tutorial guardado: quien ya había jugado no lo repite.
function Tutorial.initial(s: Snapshot): number
	if s.rebirths > 0 or s.upgrades >= 5 or s.rounds > 0 or s.hatched > 0 then
		return Tutorial.DONE
	end
	return 1
end

-- Valida un paso guardado (nil o basura = sin decidir).
function Tutorial.sanitize(raw: any): number?
	if type(raw) ~= "number" or raw ~= raw then
		return nil
	end
	return math.clamp(math.floor(raw), 1, Tutorial.DONE)
end

function Tutorial.step(index: number): Step?
	return Tutorial.STEPS[index]
end

function Tutorial.isDone(index: number): boolean
	return index >= Tutorial.DONE
end

-- Avanza todos los pasos que ya se cumplen (pueden ser varios a la vez). Devuelve el paso nuevo y
-- los pasos completados ahora, en orden.
function Tutorial.advance(index: number, s: Snapshot): (number, { Step })
	local completed: { Step } = {}
	local current = index
	while current < Tutorial.DONE do
		local step = Tutorial.STEPS[current]
		if not step.done(s) then
			break
		end
		table.insert(completed, step)
		current += 1
	end
	return current, completed
end

-- Premio de un paso según los ingresos por segundo del jugador.
function Tutorial.reward(step: Step, incomePerSecond: number): number
	local income = if incomePerSecond == incomePerSecond and incomePerSecond > 0 then incomePerSecond else 0
	return math.max(step.rewardMin, math.floor(income * step.rewardSeconds))
end

return Tutorial
