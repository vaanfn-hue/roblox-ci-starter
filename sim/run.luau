--!strict
-- Simulador de economía.
--   lune run sim/run.luau                       informe
--   lune run sim/run.luau --check               además falla (exit 1) si no se cumplen los objetivos
--   lune run sim/run.luau --players 5000 --days 14 --seed 7
--   lune run sim/run.luau --set OFFLINE_RATE=0.1 --set OFFLINE_CAP_HOURS=4   prueba valores sin editar
--   lune run sim/run.luau --set EGG_PRICE=5000  (también vale para los valores de Pets.luau)
--   lune run sim/run.luau --sin-mascotas        los jugadores no compran huevos (para comparar)
--   lune run sim/run.luau --sin-zonas           no desbloquean zonas
--   lune run sim/run.luau --set ZONE_PRICE=5e9  precio de la primera zona (ZONE2_PRICE: la segunda;
--                                               también ZONE_BONUS y ZONE2_BONUS)
local process = require("@lune/process")

local Archetypes = require("./Archetypes")
local Simulate = require("./Simulate")
local Targets = require("./Targets")
local Economy = require("../src/shared/Economy")
local Pets = require("../src/shared/Pets")
local Zones = require("../src/shared/Zones")

local options = { check = false, players = 2000, days = 30, seed = 42 }
local i = 1
while i <= #process.args do
	local arg = process.args[i]
	if arg == "--check" then
		options.check = true
	elseif arg == "--sin-mascotas" then
		Simulate.petsEnabled = false
	elseif arg == "--sin-zonas" then
		Simulate.zonesEnabled = false
	elseif arg == "--set" then
		-- Prueba un valor sin tocar el código:  --set OFFLINE_RATE=0.1  o  --set EGG_PRICE=5000
		local key, raw = string.match(process.args[i + 1] or "", "^([%u%d_]+)=(.+)$")
		local value = tonumber(raw)
		assert(key and value, "--set necesita CLAVE=número, p. ej. --set OFFLINE_RATE=0.1")
		local zoneIndex, zoneField = string.match(key, "^ZONE(%d*)_(%u+)$")
		if zoneIndex and (zoneField == "PRICE" or zoneField == "BONUS") then
			local zone: any = Zones.LIST[tonumber(zoneIndex) or 1]
			assert(zone, `no existe la zona {zoneIndex}`)
			zone[if zoneField == "PRICE" then "price" else "bonus"] = value
			i += 2
			continue
		end
		local target: any = if type((Economy :: any)[key]) == "number"
			then Economy
			elseif type((Pets :: any)[key]) == "number" then Pets
			else nil
		assert(target, `{key} no es un valor numérico de Economy ni de Pets`)
		target[key] = value
		i += 1
	elseif arg == "--players" or arg == "--days" or arg == "--seed" then
		local value = tonumber(process.args[i + 1])
		assert(value, `{arg} necesita un número`)
		options[string.sub(arg, 3)] = value
		i += 1
	else
		error(`argumento desconocido: {arg}`)
	end
	i += 1
end

local function fmt(n: number?, decimals: number?): string
	if n == nil then
		return "—"
	end
	return string.format(`%.{decimals or 1}f`, n)
end

local function pad(s: string, width: number): string
	return s .. string.rep(" ", width - utf8.len(s) :: number)
end

print(
	`Economía: precio x{Economy.PRICE_GROWTH}, ingreso por mejora x{Economy.INCOME_GROWTH}, `
		.. `rebirth {Economy.REBIRTH_COST} (x{Economy.REBIRTH_COST_GROWTH} cada vez), bonus +{Economy.REBIRTH_BONUS * 100}%, `
		.. `offline {Economy.OFFLINE_RATE * 100}% (tope {Economy.OFFLINE_CAP_HOURS} h)`
)
if Simulate.petsEnabled then
	print(`Mascotas: hasta {Pets.MAX_EQUIPPED} equipadas`)
	for _, egg in Pets.EGGS do
		local zone = if egg.zone then ` (pide la zona {egg.zone})` else ""
		print(`  {egg.name}: {egg.price} monedas (x{egg.growth} cada uno){zone}`)
	end
else
	print("Mascotas: desactivadas (--sin-mascotas)")
end
if Simulate.zonesEnabled then
	for index, zone in Zones.LIST do
		print(`Zona {index}: {zone.name} {zone.price} monedas, x{zone.bonus} dentro`)
	end
else
	print("Zonas: desactivadas (--sin-zonas)")
end
print(`Simulación: {options.players} jugadores por perfil, {options.days} días, semilla {options.seed}`)
print("Columnas = mediana (p50) salvo indicación. 'muro' = mayor tramo jugando sin comprar nada.\n")

local header = {
	"perfil",
	"% rebirth",
	"1er rebirth h p10/p50/p90",
	"día p50",
	"mejoras",
	"rebirths",
	"horas jugadas",
	"muro pre-rebirth",
	"muro total",
	"huevos",
	"mascotas x (1er reb / final / p90)",
	"zona 1: % / h p50",
	"zona 2: % / h p50",
}
local widths = { 10, 10, 26, 8, 8, 9, 14, 17, 11, 7, 36, 19, 19 }
local line = ""
for c, h in header do
	line ..= pad(h, widths[c])
end
print(line)
print(string.rep("-", #line))

local summaries: { [string]: Simulate.Summary } = {}
for index, arch in Archetypes do
	local s = Simulate.archetype(arch, options.players, options.days, options.seed + index)
	summaries[arch.name] = s
	local cells = {
		s.archetype,
		fmt(s.rebirthPct, 0) .. "%",
		`{fmt(s.firstRebirthHours.p10)} / {fmt(s.firstRebirthHours.p50)} / {fmt(s.firstRebirthHours.p90)}`,
		fmt(s.firstRebirthDayP50, 0),
		fmt(s.upgradesAtFirstRebirthP50, 0),
		fmt(s.rebirthsP50, 0),
		fmt(s.playHoursP50),
		fmt(s.earlyWaitMinutesP50, 0) .. " min",
		fmt(s.longestWaitMinutesP50, 0) .. " min",
		fmt(s.eggsP50, 0),
		`{fmt(s.petMultiplierAtFirstRebirthP50, 2)} / {fmt(s.petMultiplierP50, 2)} / {fmt(s.petMultiplierP90, 2)}`,
		`{fmt(s.zoneUnlockedPct, 0)}% / {fmt(s.zoneUnlockHoursP50)}`,
		`{fmt(s.zone2UnlockedPct, 0)}% / {fmt(s.zone2UnlockHoursP50)}`,
	}
	local row = ""
	for c, cell in cells do
		row ..= pad(cell, widths[c])
	end
	print(row)
end

print("\nObjetivos de diseño:")
local checks, failed = Targets.evaluate(summaries)
for _, c in checks do
	local t = c.target
	local range = if t.min and t.max then `{t.min}–{t.max}` elseif t.min then `≥ {t.min}` else `≤ {t.max}`
	print(`  {if c.ok then "✓" else "✗"} {t.archetype}: {t.label} = {fmt(c.value)} (objetivo {range})`)
	if not c.ok then
		print(`      → {t.why}`)
	end
end
print(`\n{#checks - failed}/{#checks} objetivos cumplidos`)

if options.check and failed > 0 then
	process.exit(1)
end
