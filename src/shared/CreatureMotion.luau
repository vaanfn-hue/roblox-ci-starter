--!strict
-- CreatureMotion: cómo se mueve cada hueso de las mascotas con esqueleto (sin servicios de Roblox: se
-- testea con Lune). Las criaturas no traen animaciones, pero todas nombran igual sus huesos, así que una
-- sola función las mueve a todas.

local CreatureMotion = {}

CreatureMotion.RUN_SPEED = 12 -- a esta velocidad (studs/s) las patas dan el paso completo

local STEP: { [string]: number } = { legFL = 0, legBR = 0, legFR = math.pi, legBL = math.pi }

-- Giro del hueso en radianes: cabeceo (adelante/atrás), guiñada (a los lados) y alabeo.
--   t: segundos · gait: 0 quieta … 1 corriendo · side: 1 si el hueso está a la derecha, -1 a la izquierda
function CreatureMotion.pose(bone: string, t: number, gait: number, side: number): (number, number, number)
	local step = STEP[bone]
	if step then
		return math.sin(t * 11 + step) * 0.55 * gait, 0, 0
	end
	local part, digits = string.match(bone, "^(%a+)(%d*)$")
	local index = tonumber(digits) or 0
	if part == "wingL" or part == "wingR" then
		-- Aletea más deprisa al moverse. Las dos alas suben a la vez.
		return 0, 0, side * (0.12 + math.sin(t * 5.5) * (0.32 + 0.14 * gait))
	elseif part == "tail" then
		return math.sin(t * 1.7 + index) * 0.05, math.sin(t * 2.6 - index * 0.7) * 0.16, 0
	elseif part == "tent" or part == "low" then
		return math.sin(t * 1.9 + index * 1.1) * 0.16, 0, math.cos(t * 1.5 + index * 1.7) * 0.14
	elseif part == "head" then
		return math.sin(t * 1.6) * 0.06, math.sin(t * 0.8) * 0.14, 0
	elseif part == "neck" then
		return math.sin(t * 1.6 + 0.6) * 0.05, 0, 0
	elseif part == "jaw" then
		-- Abre la boca un momento cada pocos segundos.
		return -math.max(0, math.sin(t * 0.9) - 0.9) * 2.5, 0, 0
	elseif part == "earL" or part == "earR" then
		return 0, 0, side * math.max(0, math.sin(t * 2.3) - 0.75) * 0.8
	end
	return 0, 0, 0
end

-- Cuánto corre (0…1) según su velocidad en studs por segundo.
function CreatureMotion.gait(speed: number): number
	return if speed == speed then math.clamp(speed / CreatureMotion.RUN_SPEED, 0, 1) else 0
end

return CreatureMotion
