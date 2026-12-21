--!strict
local Test = require("./lib/Test")
local MovementRules = require("../src/shared/MovementRules")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("MovementRules", function()
	it("recorrido esperado de un empujón", function()
		-- 70 studs/s durante 0.25 s
		expect(MovementRules.expectedDistance(70, 0)).toBe(17.5)
		expect(MovementRules.expectedDistance(3, 4, 1)).toBe(5)
	end)

	it("el avance se mide en la dirección del empujón", function()
		expect(MovementRules.progress(10, 0, 70, 0)).toBe(10)
		expect(MovementRules.progress(-4, 0, 70, 0)).toBe(-4) -- fue hacia atrás
		expect(MovementRules.progress(0, 10, 70, 0)).toBe(0) -- de lado no cuenta
		expect(MovementRules.progress(5, 5, 0, 0)).toBe(0) -- sin dirección
	end)

	it("un empujón ignorado no cuenta como aplicado; uno real sí", function()
		local expected = MovementRules.expectedDistance(70, 0)
		expect(MovementRules.pushHonored(0, expected)).toBe(false)
		expect(MovementRules.pushHonored(-2, expected)).toBe(false)
		expect(MovementRules.pushHonored(expected * 0.5, expected)).toBe(true)
		expect(MovementRules.pushHonored(expected, expected)).toBe(true)
	end)

	it("los empujones demasiado pequeños no se comprueban", function()
		expect(MovementRules.pushHonored(0, 0.2)).toBe(true)
	end)

	it("andar normal está dentro del límite; un speed hack no", function()
		local limit = MovementRules.speedLimit(16, false)
		-- 16 studs/s andando, muestras cada 0.25 s → 4 studs
		expect(MovementRules.checkStep(4, 0, 0.25, limit)).toBe("ok")
		-- 80 studs/s
		expect(MovementRules.checkStep(20, 0, 0.25, limit)).toBe("rapido")
	end)

	it("tras un empujón se permite ir mucho más rápido", function()
		local limit = MovementRules.speedLimit(16, true, 70)
		expect(MovementRules.checkStep(17.5, 0, 0.25, limit)).toBe("ok")
	end)

	it("aparecer de golpe lejos es un teletransporte; NaN también", function()
		local limit = MovementRules.speedLimit(16, false)
		expect(MovementRules.checkStep(120, 0, 0.25, limit)).toBe("teletransporte")
		expect(MovementRules.checkStep(0 / 0, 0, 0.25, limit)).toBe("teletransporte")
	end)

	it("los avisos viejos se olvidan y hacen falta varios seguidos para corregir", function()
		local strikes = MovementRules.newStrikes()
		expect(MovementRules.addStrike(strikes, 0)).toBe(1)
		expect(MovementRules.addStrike(strikes, 1)).toBe(2)
		expect(MovementRules.shouldCorrect(2)).toBe(false)
		expect(MovementRules.addStrike(strikes, 2)).toBe(3)
		expect(MovementRules.shouldCorrect(3)).toBe(true)
		-- Un teletransporte se corrige al primer aviso.
		expect(MovementRules.shouldCorrect(1, "teletransporte")).toBe(true)
		expect(MovementRules.shouldCorrect(1, "rapido")).toBe(false)
		-- Mucho después: solo cuenta el nuevo.
		expect(MovementRules.addStrike(strikes, 100)).toBe(1)
	end)
end)
