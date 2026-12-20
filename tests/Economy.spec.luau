--!strict
local Test = require("./lib/Test")
local Economy = require("../src/shared/Economy")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("Economy", function()
	describe("upgradePrice", function()
		it("el nivel 1 cuesta el precio base", function()
			expect(Economy.upgradePrice(1)).toBe(Economy.BASE_UPGRADE_PRICE)
		end)

		it("el precio nunca baja al subir de nivel", function()
			for level = 1, 200 do
				assert(Economy.upgradePrice(level + 1) >= Economy.upgradePrice(level), `bajó en el nivel {level}`)
			end
		end)

		it("rechaza niveles no válidos", function()
			expect(function()
				Economy.upgradePrice(0)
			end).toThrow()
			expect(function()
				Economy.upgradePrice(1.5)
			end).toThrow()
		end)
	end)

	describe("earn", function()
		it("sin rebirths gana la cantidad exacta", function()
			expect(Economy.earn({ coins = 0, rebirths = 0 }, 100)).toEqual({ coins = 100, rebirths = 0 })
		end)

		it("cada rebirth suma +50 %", function()
			expect(Economy.earn({ coins = 0, rebirths = 2 }, 100).coins).toBe(200)
		end)

		it("no acepta cantidades negativas", function()
			expect(function()
				Economy.earn({ coins = 0, rebirths = 0 }, -5)
			end).toThrow()
		end)
	end)

	describe("buy", function()
		it("resta el precio si hay dinero", function()
			expect(Economy.buy({ coins = 50, rebirths = 0 }, 30)).toEqual({ coins = 20, rebirths = 0 })
		end)

		it("devuelve nil si no hay dinero", function()
			expect(Economy.buy({ coins = 10, rebirths = 0 }, 30)).toBeNil()
		end)
	end)

	describe("rebirth", function()
		it("reinicia monedas y suma un rebirth", function()
			expect(Economy.rebirth({ coins = Economy.REBIRTH_COST, rebirths = 0 })).toEqual({ coins = 0, rebirths = 1 })
		end)

		it("no se puede sin llegar al coste", function()
			expect(Economy.rebirth({ coins = Economy.REBIRTH_COST - 1, rebirths = 0 })).toBeNil()
		end)
	end)
end)

return {}
