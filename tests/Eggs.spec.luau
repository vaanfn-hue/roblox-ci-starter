--!strict
local Test = require("./lib/Test")
local Pets = require("../src/shared/Pets")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("Huevos nuevos", function()
	it("Hielo y Tormenta existen, con 5 mascotas cada uno", function()
		local hielo = Pets.egg("hielo") :: Pets.Egg
		local tormenta = Pets.egg("tormenta") :: Pets.Egg
		expect(hielo.price < tormenta.price).toBe(true)
		expect(#Pets.kindsOf("hielo")).toBe(5)
		expect(#Pets.kindsOf("tormenta")).toBe(5)
		expect(Pets.roll(0, "hielo").id).toBe("pinguino")
		expect(Pets.roll(0.9999, "tormenta").id).toBe("quimera")
	end)

	it("dentro de cada huevo nuevo, las raras dan más", function()
		for _, eggId in { "hielo", "tormenta" } do
			local last = -1
			for _, kind in Pets.kindsOf(eggId) do
				expect(kind.bonus > last).toBe(true)
				last = kind.bonus
			end
		end
	end)
end)

return {}
