--!strict
local Test = require("./lib/Test")
local Simulate = require("../sim/Simulate")
local Archetypes = require("../sim/Archetypes")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function byName(name: string): Archetypes.Archetype
	for _, a in Archetypes do
		if a.name == name then
			return a
		end
	end
	error(`no existe el perfil {name}`)
end

describe("Simulate", function()
	it("el generador aleatorio es reproducible y está en [0, 1)", function()
		local a, b = Simulate.rng(7), Simulate.rng(7)
		for _ = 1, 1000 do
			local x = a()
			expect(x).toBe(b())
			assert(x >= 0 and x < 1, `fuera de rango: {x}`)
		end
	end)

	it("la misma semilla da el mismo resultado", function()
		local regular = byName("regular")
		expect(Simulate.archetype(regular, 20, 7, 99)).toEqual(Simulate.archetype(regular, 20, 7, 99))
	end)

	it("las horas jugadas cuadran con las sesiones configuradas", function()
		local casual = byName("casual")
		local s = Simulate.archetype(casual, 200, 10, 1)
		local expected = casual.sessionsPerDay * casual.sessionMinutes * 10 / 60
		assert(math.abs(s.playHoursP50 - expected) < expected * 0.15, `p50 {s.playHoursP50} vs {expected}`)
	end)

	it("jugar más nunca hace que el primer rebirth llegue más tarde en días", function()
		local casual = Simulate.archetype(byName("casual"), 100, 30, 5)
		local hardcore = Simulate.archetype(byName("hardcore"), 100, 30, 5)
		assert(hardcore.firstRebirthDayP50 ~= nil, "el hardcore debería llegar al rebirth")
		if casual.firstRebirthDayP50 then
			assert(hardcore.firstRebirthDayP50 <= casual.firstRebirthDayP50, "el hardcore llegó más tarde")
		end
	end)
end)

return {}
