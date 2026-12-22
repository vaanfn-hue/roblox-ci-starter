--!strict
-- Tests del Chaos Engine: catálogo, sorteo de eventos y reloj (aviso → lanzamiento).
local Test = require("./lib/Test")
local ChaosEvents = require("../src/shared/ChaosEvents")
local DifficultyManager = require("../src/shared/DifficultyManager")

local describe, it, expect = Test.describe, Test.it, Test.expect

-- Avanza el reloj de TICK en TICK y apunta cuándo avisa y cuándo lanza.
local TICK = 0.25
local function run(clock: ChaosEvents.Clock, from: number, to: number, intervalAt: (number) -> number)
	local log = {}
	local t = from
	while t <= to + 1e-9 do
		local action = ChaosEvents.step(clock, t, intervalAt(t))
		if action then
			table.insert(log, { action = action, t = t })
		end
		t += TICK
	end
	return log
end

describe("ChaosEvents", function()
	it("cada evento tiene rareza válida, icono y se encuentra por su nombre", function()
		local valid = {}
		for _, rarity in ChaosEvents.RARITIES do
			valid[rarity] = true
		end
		for _, event in ChaosEvents.EVENTS do
			expect(valid[event.rarity]).toBe(true)
			expect(#event.icon > 0).toBe(true)
			expect(ChaosEvents.byName(event.name)).toBe(event)
		end
		expect(ChaosEvents.byName("No existe")).toBe(nil)
	end)

	it("catálogo: ids únicos, pesos y duraciones válidos y todos pueden salir alguna vez", function()
		local seen = {}
		for _, event in ChaosEvents.EVENTS do
			expect(seen[event.id]).toBeNil()
			seen[event.id] = true
			expect(event.weight > 0).toBe(true)
			expect(event.duration >= 0).toBe(true)
			expect(event.minLevel >= 1 and event.minLevel <= #DifficultyManager.LEVELS).toBe(true)
		end
	end)

	it("hay eventos desde el principio y cada nivel los trae más a menudo", function()
		local levels = DifficultyManager.LEVELS
		local previous = math.huge
		for i = 1, #levels do
			expect(levels[i].chaosSeconds > ChaosEvents.WARNING_SECONDS).toBe(true)
			expect(levels[i].chaosSeconds <= previous).toBe(true)
			previous = levels[i].chaosSeconds
		end
	end)

	it("cada nivel solo saca los eventos permitidos", function()
		-- En Calma salen algunos (al menos los que necesita una votación), pero ninguno peligroso.
		expect(#ChaosEvents.eligible(1, "lluvia") >= 3).toBe(true)
		for _, event in ChaosEvents.eligible(1, nil) do
			expect(event.id ~= "oleada" and event.id ~= "rayos" and event.id ~= "fragiles").toBe(true)
		end
		for _, event in ChaosEvents.eligible(2, nil) do
			expect(event.minLevel <= 2).toBe(true)
		end
		expect(#ChaosEvents.eligible(4, nil)).toBe(#ChaosEvents.EVENTS)
		expect(ChaosEvents.pick(0.5, 0, nil)).toBeNil()
	end)

	it("nunca repite el mismo evento dos veces seguidas", function()
		for level = 1, #DifficultyManager.LEVELS do
			for _, last in ChaosEvents.EVENTS do
				for i = 0, 99 do
					local event = ChaosEvents.pick(i / 100, level, last.id)
					expect(event ~= nil and event.id ~= last.id).toBe(true)
				end
			end
		end
	end)

	it("los eventos salen con sus probabilidades", function()
		local level = #DifficultyManager.LEVELS
		local count: { [string]: number } = {}
		local n = 20000
		for i = 1, n do
			local event = ChaosEvents.pick((i - 0.5) / n, level, nil) :: ChaosEvents.Event
			count[event.id] = (count[event.id] or 0) + 1
		end
		for id, p in ChaosEvents.odds(level) do
			expect(math.abs(count[id] / n - p) < 0.001).toBe(true)
		end
	end)

	it("avisa WARNING_SECONDS antes y luego lanza, a ritmo fijo", function()
		local clock = ChaosEvents.newClock()
		local log = run(clock, 0, 60, function()
			return 20
		end)
		-- empieza a contar en 0: aviso en 17, lanzamiento en 20, siguiente aviso en 37, lanza en 40…
		expect(#log).toBe(6)
		expect(log[1].action).toBe("aviso")
		expect(log[1].t).toBe(20 - ChaosEvents.WARNING_SECONDS)
		expect(log[2].action).toBe("lanzar")
		expect(log[2].t).toBe(20)
		expect(log[4].t).toBe(40)
		for i = 1, #log do
			expect(log[i].action).toBe(if i % 2 == 1 then "aviso" else "lanzar")
		end
	end)

	it("sin eventos en un nivel no hay nada; al subir de nivel empieza a contar desde ese momento", function()
		local clock = ChaosEvents.newClock()
		local function interval(t: number): number
			return if t < 60 then 0 else 20
		end
		expect(#run(clock, 0, 76.75, interval)).toBe(0)
		-- empieza a contar en 60: aviso en 77, lanzamiento en 80
		local log = run(clock, 77, 80, interval)
		expect(#log).toBe(2)
		expect(log[1].action).toBe("aviso")
		expect(log[1].t).toBe(77)
		expect(log[2].action).toBe("lanzar")
		expect(log[2].t).toBe(80)
	end)

	it("un evento ya anunciado se lanza aunque el nivel cambie", function()
		local clock = ChaosEvents.newClock()
		ChaosEvents.step(clock, 0, 10)
		expect(ChaosEvents.step(clock, 7, 10)).toBe("aviso")
		expect(ChaosEvents.step(clock, 8, 0)).toBeNil()
		expect(ChaosEvents.step(clock, 10, 0)).toBe("lanzar")
		expect(clock.nextAt).toBeNil()
	end)
end)

return {}
