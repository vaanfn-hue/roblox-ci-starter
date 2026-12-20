--!strict
-- Objetivos de diseño. Si un cambio de balance los rompe, `--check` (y el CI) falla.

local Simulate = require("./Simulate")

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
