--!strict
-- MovementRules: reglas puras de la vigilancia de movimiento de Torres del Caos (con tests).
-- Cada personaje lo mueve su propio cliente, así que el servidor no puede impedir que un tramposo
-- ignore un empujón o corra más de la cuenta, pero sí comprobarlo después:
--   · ¿Se aplicó de verdad un empujón? (avanzó en su dirección al menos una parte de lo esperado)
--   · ¿Se mueve más rápido de lo posible o aparece de golpe en otro sitio?
--   · Avisos acumulados en una ventana de tiempo: uno suelto puede ser lag; varios seguidos, no.
-- Solo números (sin Vector3) para poder probarlo fuera de Roblox.

local MovementRules = {}

MovementRules.PUSH_SECONDS = 0.25 -- lo que dura cada empujón (cliente y servidor usan el mismo)
MovementRules.HONOR_FRACTION = 0.35 -- parte mínima del recorrido esperado para darlo por aplicado
MovementRules.MIN_EXPECTED = 0.4 -- por debajo de esto (studs) no se comprueba: demasiado pequeño
MovementRules.SPEED_FACTOR = 1.6 -- margen sobre la velocidad de andar (lag, rampas, saltos)
MovementRules.SPEED_SLACK = 8 -- studs/s extra de margen fijo
MovementRules.PUSH_GRACE = 1.5 -- s tras un empujón en que se permite ir mucho más rápido
MovementRules.TELEPORT_STUDS = 40 -- salto horizontal en una sola muestra que no puede ser andando
MovementRules.STRIKE_WINDOW = 6 -- s
MovementRules.STRIKES_TO_CORRECT = 3

-- Recorrido horizontal esperado de un empujón con velocidad (vx, vz).
function MovementRules.expectedDistance(vx: number, vz: number, seconds: number?): number
	return math.sqrt(vx * vx + vz * vz) * (seconds or MovementRules.PUSH_SECONDS)
end

-- Cuánto avanzó en la dirección del empujón (puede ser negativo si fue hacia atrás).
function MovementRules.progress(dx: number, dz: number, vx: number, vz: number): number
	local speed = math.sqrt(vx * vx + vz * vz)
	if speed < 1e-6 then
		return 0
	end
	return (dx * vx + dz * vz) / speed
end

-- ¿Cuenta como aplicado? Un empujón muy pequeño siempre cuenta (no se puede medir bien).
-- Un bloqueo físico (una pared) también da poco recorrido: por eso fallar no castiga, solo hace
-- que el servidor lo aplique él mismo, que contra una pared tampoco mueve.
function MovementRules.pushHonored(progress: number, expected: number): boolean
	if expected < MovementRules.MIN_EXPECTED then
		return true
	end
	return progress >= expected * MovementRules.HONOR_FRACTION
end

-- Velocidad horizontal máxima creíble (studs/s).
function MovementRules.speedLimit(walkSpeed: number, pushedRecently: boolean, pushSpeed: number?): number
	local limit = walkSpeed * MovementRules.SPEED_FACTOR + MovementRules.SPEED_SLACK
	if pushedRecently then
		limit += (pushSpeed or 0) * 1.5
	end
	return limit
end

export type Verdict = "ok" | "rapido" | "teletransporte"

-- Compara dos muestras de posición horizontal separadas dt segundos.
function MovementRules.checkStep(dx: number, dz: number, dt: number, limit: number): Verdict
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance ~= distance then
		return "teletransporte" -- NaN: posición imposible
	end
	if distance > MovementRules.TELEPORT_STUDS and distance > limit * math.max(dt, 0) * 2 then
		return "teletransporte"
	end
	if dt <= 0 then
		return "ok"
	end
	if distance / dt > limit then
		return "rapido"
	end
	return "ok"
end

-- Avisos recientes de un jugador: lista de momentos (os.clock()).
export type Strikes = { number }

function MovementRules.newStrikes(): Strikes
	return {}
end

-- Añade un aviso, olvida los viejos y devuelve cuántos quedan en la ventana.
function MovementRules.addStrike(strikes: Strikes, now: number): number
	local kept = 0
	for i = 1, #strikes do
		if now - strikes[i] <= MovementRules.STRIKE_WINDOW then
			kept += 1
			strikes[kept] = strikes[i]
		end
	end
	for i = #strikes, kept + 1, -1 do
		strikes[i] = nil
	end
	table.insert(strikes, now)
	return #strikes
end

-- ¿Hay que corregirle (devolverle a su última posición válida)? Un teletransporte, al momento: si
-- no, bastaría con quedarse quieto en el sitio nuevo para que contara como válido. Ir rápido puede
-- ser lag, así que solo tras varios avisos seguidos.
function MovementRules.shouldCorrect(count: number, verdict: Verdict?): boolean
	return verdict == "teletransporte" or count >= MovementRules.STRIKES_TO_CORRECT
end

return MovementRules
