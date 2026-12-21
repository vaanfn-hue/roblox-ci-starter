--!strict
local Test = require("./lib/Test")
local Eruption = require("../src/shared/Eruption")

local describe, it, expect = Test.describe, Test.it, Test.expect

-- Generador fijo para que los tests no dependan del azar.
local function sequence(values: { number }): () -> number
	local i = 0
	return function()
		i += 1
		return values[(i - 1) % #values + 1]
	end
end

describe("Eruption", function()
	it("reparte los orbes alrededor de la caldera, sin meterse en ella ni salirse", function()
		for _, values in { { 0 }, { 0.999 }, { 0.3, 0.7, 0.1 }, { 0.5 } } do
			local orbs = Eruption.scatter(sequence(values))
			expect(#orbs).toBe(Eruption.ORB_COUNT)
			for _, orb in orbs do
				local distance = math.sqrt((orb.x - Eruption.CENTER_X) ^ 2 + (orb.z - Eruption.CENTER_Z) ^ 2)
				expect(distance >= Eruption.MIN_RADIUS - 1e-6).toBe(true)
				expect(distance <= Eruption.MAX_RADIUS + 1e-6).toBe(true)
			end
		end
	end)

	it("no amontona los orbes: cada uno sale en su propia porción del círculo", function()
		local orbs = Eruption.scatter(sequence({ 0.5 }), 8)
		local angles = {}
		for _, orb in orbs do
			table.insert(angles, math.atan2(orb.z - Eruption.CENTER_Z, orb.x - Eruption.CENTER_X) % (math.pi * 2))
		end
		table.sort(angles)
		for i = 2, #angles do
			expect(angles[i] - angles[i - 1] > math.pi * 2 / 8 * 0.5).toBe(true)
		end
	end)

	it("algunos orbes salen dorados, según GOLD_CHANCE", function()
		local golds = 0
		for _, orb in Eruption.scatter(sequence({ 0.05, 0.5, 0.1, 0.9 }), 40) do
			if orb.gold then
				golds += 1
			end
		end
		expect(golds > 0).toBe(true)
		expect(golds < 40).toBe(true)
		for _, orb in Eruption.scatter(sequence({ 0.99 }), 10) do
			expect(orb.gold).toBe(false)
		end
	end)

	it("el premio va con los ingresos y el dorado vale más", function()
		expect(Eruption.orbReward(100, false)).toBe(100 * Eruption.ORB_SECONDS)
		expect(Eruption.orbReward(100, true)).toBe(100 * Eruption.GOLD_SECONDS)
		expect(Eruption.orbReward(100, true) > Eruption.orbReward(100, false)).toBe(true)
	end)

	it("quien casi no gana nada recibe al menos MIN_ORB, y los datos raros no rompen nada", function()
		expect(Eruption.orbReward(0, false)).toBe(Eruption.MIN_ORB)
		expect(Eruption.orbReward(-50, true)).toBe(Eruption.MIN_ORB)
		expect(Eruption.orbReward(0 / 0, false)).toBe(Eruption.MIN_ORB)
	end)

	it("cuenta atrás hasta la próxima erupción", function()
		expect(Eruption.secondsToNext(1000, 1000)).toBe(Eruption.ERUPTION_SECONDS)
		expect(Eruption.secondsToNext(1000, 1010)).toBe(Eruption.ERUPTION_SECONDS - 10)
		expect(Eruption.secondsToNext(1000, 1000 + Eruption.ERUPTION_SECONDS + 5)).toBe(Eruption.ERUPTION_SECONDS - 5)
		expect(Eruption.secondsToNext(1000, 900)).toBe(Eruption.ERUPTION_SECONDS)
	end)
end)
