--!strict
-- DifficultyManager: la dificultad de una ronda de Torres del Caos sube por niveles con el tiempo.
-- Cada nivel decide lo rápido que sube la lava, cada cuánto toca un objeto y cada cuánto hay un
-- evento del Chaos Engine. Hay caos desde el principio (solo eventos suaves). Lógica pura, con tests:
-- para añadir un nivel basta con tocar LEVELS.

local DifficultyManager = {}

export type Level = {
	name: string,
	from: number, -- segundo de la ronda en que empieza
	lavaStep: number, -- studs que sube la lava en cada paso (0 = no sube)
	lavaStepSeconds: number, -- segundos entre pasos
	itemSeconds: number, -- cada cuánto le toca un objeto a cada jugador
	chaosSeconds: number, -- cada cuánto hay un evento caótico (0 = ninguno)
}

DifficultyManager.LEVELS = {
	{ name = "Calma", from = 0, lavaStep = 0, lavaStepSeconds = 5, itemSeconds = 10, chaosSeconds = 20 },
	{ name = "El peligro despierta", from = 45, lavaStep = 2, lavaStepSeconds = 5, itemSeconds = 10, chaosSeconds = 18 },
	{ name = "Caos", from = 90, lavaStep = 3, lavaStepSeconds = 5, itemSeconds = 8, chaosSeconds = 14 },
	{ name = "Infierno", from = 125, lavaStep = 3, lavaStepSeconds = 3, itemSeconds = 7, chaosSeconds = 10 },
} :: { Level }

-- Nivel en el segundo `elapsed` de la ronda, y su número (1 = el primero).
function DifficultyManager.levelAt(elapsed: number): (Level, number)
	local levels = DifficultyManager.LEVELS
	for index = #levels, 1, -1 do
		if elapsed >= levels[index].from then
			return levels[index], index
		end
	end
	return levels[1], 1
end

function DifficultyManager.itemSecondsAt(elapsed: number): number
	return (DifficultyManager.levelAt(elapsed)).itemSeconds
end

-- Segundo en que la lava empieza a subir (primer nivel con lavaStep > 0), o nil si nunca sube.
function DifficultyManager.lavaStartsAt(): number?
	for _, level in DifficultyManager.LEVELS do
		if level.lavaStep > 0 then
			return level.from
		end
	end
	return nil
end

-- Altura de la lava en el segundo `elapsed`: parte de `start`, sube a pasos según cada nivel
-- (el primer paso de un nivel ocurre justo al empezar) y nunca pasa de `max`.
function DifficultyManager.lavaHeight(elapsed: number, start: number, max: number): number
	local levels = DifficultyManager.LEVELS
	local height = start
	for index, level in levels do
		local nextLevel = levels[index + 1]
		local levelEnd = if nextLevel then nextLevel.from else math.huge
		if level.lavaStep > 0 and elapsed >= level.from then
			-- Pasos ocurridos dentro de este nivel: en from, from + s, from + 2s… (antes de levelEnd).
			local lastTime = math.min(elapsed, levelEnd - 1e-6)
			local steps = math.floor((lastTime - level.from) / level.lavaStepSeconds) + 1
			height += steps * level.lavaStep
		end
	end
	return math.min(height, max)
end

return DifficultyManager
