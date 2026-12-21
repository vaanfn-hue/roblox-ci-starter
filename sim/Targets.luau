--!strict
-- Objetivos de diseño. Si un cambio de balance los rompe, `--check` (y el CI) falla.

local Simulate = require("./Simulate")
local Pets = require("../src/shared/Pets")

-- Multiplicador con las 3 mejores mascotas del juego equipadas.
local function maxPetMultiplier(): number
	local best = 0
	for _, kind in Pets.KINDS do
		best = math.max(best, kind.bonus)
	end
	return 1 + best * Pets.MAX_EQUIPPED
end

export type Target = {
	archetype: string,
	label: string,
	get: (Simulate.Summary) -> number?,
	min: number?,
	max: number?,
	why: string,
}

local Targets: { Target } = {
	{
		archetype = "hardcore",
		label = "% con economía desbocada",
		get = function(s)
			return s.runawayPct
		end,
		max = 0,
		why = "los números crecen sin control: las mejoras rinden tanto como cuestan",
	},
	{
		archetype = "regular",
		label = "horas hasta el 1er rebirth (p50)",
		get = function(s)
			return s.firstRebirthHours.p50
		end,
		min = 0.5,
		max = 1.5,
		why = "el primer rebirth debe llegar en la 1ª-2ª sesión, como en la mayoría de simuladores",
	},
	{
		archetype = "hardcore",
		label = "horas hasta el 1er rebirth (p50)",
		get = function(s)
			return s.firstRebirthHours.p50
		end,
		min = 0.75,
		why = "si es demasiado rápido, el rebirth no se siente como un logro",
	},
	{
		archetype = "casual",
		label = "% con rebirth en el horizonte",
		get = function(s)
			return s.rebirthPct
		end,
		min = 60,
		why = "la mayoría de casuales tiene que ver el sistema de rebirth",
	},
	{
		archetype = "regular",
		label = "mayor espera antes del 1er rebirth, min (p50)",
		get = function(s)
			return s.earlyWaitMinutesP50
		end,
		max = 30,
		why = "más de media hora sin comprar nada es un muro donde se abandona",
	},
	{
		archetype = "casual",
		label = "mayor espera antes del 1er rebirth, min (p50)",
		get = function(s)
			return s.earlyWaitMinutesP50
		end,
		max = 30,
		why = "con sesiones de 20 min, un muro largo son días seguidos sin progresar",
	},
	{
		archetype = "hardcore",
		label = "rebirths al final del horizonte (p50)",
		get = function(s)
			return s.rebirthsP50
		end,
		min = 3,
		max = 50,
		why = "si se disparan, la economía está inflada y el contenido se agota",
	},
	-- ===== Mascotas =====
	{
		archetype = "regular",
		label = "multiplicador de mascotas en el 1er rebirth (p50)",
		get = function(s)
			return s.petMultiplierAtFirstRebirthP50
		end,
		max = 1.5,
		why = "las mascotas ayudan, pero el gran salto del principio tiene que seguir siendo el rebirth",
	},
	{
		archetype = "hardcore",
		-- Relativo al máximo posible (3 equipadas de la mejor mascota): así sigue valiendo si se añaden
		-- huevos o mascotas más fuertes. 0 % = sin bonus de mascotas, 100 % = las 3 mejores equipadas.
		label = "% del bonus máximo de mascotas al final (p50)",
		get = function(s)
			return (s.petMultiplierP50 - 1) / (maxPetMultiplier() - 1) * 100
		end,
		max = 50,
		why = "si en un mes ya tienen las mejores mascotas, no queda nada que perseguir",
	},
	{
		archetype = "casual",
		label = "huevos abiertos en el horizonte (p50)",
		get = function(s)
			return s.eggsP50
		end,
		min = 5,
		why = "los casuales también tienen que llegar a disfrutar de las mascotas",
	},
	-- ===== Zonas =====
	{
		archetype = "regular",
		label = "horas hasta desbloquear la zona (p50)",
		get = function(s)
			return s.zoneUnlockHoursP50
		end,
		min = 1,
		max = 5,
		why = "ni regalada en la primera sesión ni inalcanzable: es una meta de las primeras tardes",
	},
	{
		archetype = "casual",
		label = "% que desbloquea la zona en el horizonte",
		get = function(s)
			return s.zoneUnlockedPct
		end,
		-- Era 50: con las monedas más difíciles, el Bosque es una meta de jugadores habituales.
		min = 20,
		why = "al menos parte de los casuales tiene que llegar a ver la zona nueva",
	},
	{
		archetype = "regular",
		label = "horas hasta desbloquear la 2ª zona (p50)",
		get = function(s)
			return s.zone2UnlockHoursP50
		end,
		min = 3,
		max = 8,
		why = "la 2ª zona es una meta claramente posterior a la 1ª, no una compra seguida",
	},
	{
		archetype = "regular",
		label = "% que desbloquea la 2ª zona en el horizonte",
		get = function(s)
			return s.zone2UnlockedPct
		end,
		min = 80,
		why = "más cara sí, pero un jugador habitual tiene que llegar en un mes",
	},
}

export type Check = { target: Target, value: number?, ok: boolean }

-- Evalúa todos los objetivos contra los resúmenes de cada perfil.
local function evaluate(summaries: { [string]: Simulate.Summary }): ({ Check }, number)
	local checks, failed = {}, 0
	for _, t in Targets do
		local summary = summaries[t.archetype]
		local value = if summary then t.get(summary) else nil
		local ok = value ~= nil and (t.min == nil or value >= t.min) and (t.max == nil or value <= t.max)
		if not ok then
			failed += 1
		end
		table.insert(checks, { target = t, value = value, ok = ok })
	end
	return checks, failed
end

return { list = Targets, evaluate = evaluate }
