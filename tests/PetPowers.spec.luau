--!strict
local Test = require("./lib/Test")
local PetPowers = require("../src/shared/PetPowers")
local Pets = require("../src/shared/Pets")
local TowerRound = require("../src/shared/TowerRound")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("PetPowers", function()
	it("todas las mascotas tienen un poder con su texto, y los objetos existen", function()
		for _, kind in Pets.KINDS do
			local power = PetPowers.of(kind.id)
			expect(power ~= nil).toBe(true)
			expect(PetPowers.describe(kind.id) ~= "").toBe(true)
			if power and power.kind == "objeto" then
				expect(TowerRound.item(power.item :: string) ~= nil).toBe(true)
			end
		end
		-- Y no hay poderes de mascotas que no existen.
		for kindId in PetPowers.BY_KIND do
			expect(Pets.kind(kindId) ~= nil).toBe(true)
		end
	end)

	it("sin mascotas no hay poderes", function()
		local totals = PetPowers.total({})
		expect(totals.speed).toBe(0)
		expect(totals.jump).toBe(0)
		expect(totals.luck).toBe(0)
		expect(totals.reward).toBe(0)
		expect(totals.revives).toBe(0)
		expect(#totals.startItems).toBe(0)
		expect(PetPowers.summary(totals)).toBe("")
	end)

	it("los poderes de las equipadas se suman", function()
		local totals = PetPowers.total({ "zorro", "lobo", "golem" })
		expect(math.abs(totals.speed - 0.2) < 1e-9).toBe(true)
		expect(totals.startItems[1]).toBe("escudo")
		expect(PetPowers.summary(totals)).toBe("🏃+20% 🎁x1")
	end)

	it("cada poder tiene tope, y como mucho una segunda vida", function()
		local totals = PetPowers.total({ "aguila", "aguila", "aguila" })
		expect(totals.jump).toBe(PetPowers.MAX_JUMP)
		local lives = PetPowers.total({ "dragon", "fenix", "fenix_hielo" })
		expect(lives.revives).toBe(1)
		local luck = PetPowers.total({ "quimera", "quimera", "hidra" })
		expect(luck.luck).toBe(PetPowers.MAX_LUCK)
	end)

	it("tipos desconocidos no dan nada", function()
		local totals = PetPowers.total({ "trampa", "" })
		expect(totals.speed + totals.jump + totals.luck + totals.reward + totals.revives).toBe(0)
		expect(PetPowers.describe("trampa")).toBe("")
	end)

	it("la suerte da objeto extra según la probabilidad", function()
		local totals = PetPowers.total({ "buho" }) -- 15 %
		expect(PetPowers.luckyRoll(totals, 0.1)).toBe(true)
		expect(PetPowers.luckyRoll(totals, 0.2)).toBe(false)
		expect(PetPowers.luckyRoll(PetPowers.total({}), 0)).toBe(false)
	end)

	it("los textos se leen bien", function()
		expect(PetPowers.describe("liebre")).toBe("🦘 +18 % salto")
		expect(PetPowers.describe("ent")).toBe("🎁 Empiezas con Plataforma")
		expect(PetPowers.describe("fenix")).toBe("❤️ Segunda vida")
	end)
end)

describe("Huevos nuevos", function()
	it("Hielo y Tormenta existen, con 5 mascotas cada uno", function()
		local hielo = Pets.egg("hielo") :: Pets.Egg
		local tormenta = Pets.egg("tormenta") :: Pets.Egg
		expect(hielo.zone).toBeNil()
		expect(tormenta.zone).toBe("volcan")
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
