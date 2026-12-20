--!strict
-- Barrido de parámetros: prueba combinaciones de la economía y lista las que cumplen los objetivos.
--   lune run sim/sweep.luau [--players 100] [--days 30] [--top 10]
-- No modifica Economy.luau: copia a mano los valores que elijas.
local process = require("@lune/process")

local Archetypes = require("./Archetypes")
local Simulate = require("./Simulate")
local Targets = require("./Targets")
local Economy = require("../src/shared/Economy")

local options = { players = 100, days = 30, top = 10 }
local i = 1
while i <= #process.args do
	local key = string.sub(process.args[i], 3)
	local value = tonumber(process.args[i + 1])
	assert(options[key] ~= nil and value, `argumento no válido: {process.args[i]}`)
	options[key] = value
	i += 2
end

-- Rejilla de valores a probar. Amplíala o redúcela según lo que quieras explorar.
local GRID = {
	PRICE_GROWTH = { 1.06, 1.08, 1.10, 1.12, 1.15 },
	INCOME_GROWTH = { 1.04, 1.05, 1.06, 1.08, 1.10, 1.12 },
	REBIRTH_COST = { 100_000, 300_000, 1_000_000, 3_000_000, 10_000_000, 30_000_000, 100_000_000 },
	REBIRTH_COST_GROWTH = { 3 },
}

-- Combinaciones sin sentido que no hace falta simular.
local function valid(c: { [string]: number }): boolean
	-- Si una mejora rinde tanto como se encarece, siempre compensa y la economía se desboca.
	return c.INCOME_GROWTH < c.PRICE_GROWTH
end
local KEYS = { "PRICE_GROWTH", "INCOME_GROWTH", "REBIRTH_COST", "REBIRTH_COST_GROWTH" }

-- Distancia normalizada a cumplir un objetivo (0 = cumplido).
local function miss(c: Targets.Check): number
	local t, v = c.target, c.value
	if v == nil then
		return 1
	end
	if t.min and v < t.min then
		return (t.min - v) / math.max(math.abs(t.min), 1)
	end
	if t.max and v > t.max then
		return (v - t.max) / math.max(math.abs(t.max), 1)
	end
	return 0
end

local original = {}
for _, k in KEYS do
	original[k] = (Economy :: any)[k]
end

type Row = { config: { [string]: number }, failed: number, score: number, checks: { Targets.Check } }
local rows: { Row } = {}

local function combos(index: number, current: { [string]: number })
	if index > #KEYS then
		if not valid(current) then
			return
		end
		for k, v in current do
			(Economy :: any)[k] = v
		end
		local summaries = {}
		for n, arch in Archetypes do
			summaries[arch.name] = Simulate.archetype(arch, options.players, options.days, 1000 + n)
		end
		local checks, failed = Targets.evaluate(summaries)
		local score = 0
		for _, c in checks do
			score += miss(c)
		end
		table.insert(rows, { config = table.clone(current), failed = failed, score = score, checks = checks })
		return
	end
	local key = KEYS[index]
	for _, v in GRID[key] do
		current[key] = v
		combos(index + 1, current)
	end
end

local total = 1
for _, k in KEYS do
	total *= #GRID[k]
end
print(`Rejilla de {total} combinaciones ({options.players} jugadores por perfil, {options.days} días)…`)
combos(1, {})
print(`Simuladas {#rows} (descartadas {total - #rows} sin sentido).`)

for k, v in original do
	(Economy :: any)[k] = v
end

table.sort(rows, function(a, b)
	return a.score < b.score
end)

local passing = 0
for _, r in rows do
	if r.failed == 0 then
		passing += 1
	end
end
print(`{passing}/{#rows} combinaciones cumplen todos los objetivos. Mejores {options.top}:\n`)

for rank = 1, math.min(options.top, #rows) do
	local r = rows[rank]
	local c = r.config
	local values = {}
	for _, check in r.checks do
		table.insert(values, if check.value then string.format("%.1f", check.value) else "—")
	end
	print(
		string.format(
			"%2d. %s precio x%.2f  ingreso x%.2f  rebirth %9d (x%d)   [%s]",
			rank,
			if r.failed == 0 then "✓" else `✗{r.failed}`,
			c.PRICE_GROWTH,
			c.INCOME_GROWTH,
			c.REBIRTH_COST,
			c.REBIRTH_COST_GROWTH,
			table.concat(values, ", ")
		)
	)
end

local labels = {}
for _, t in Targets.list do
	table.insert(labels, `{t.archetype}: {t.label}`)
end
print(`\nColumnas: {table.concat(labels, " | ")}`)
