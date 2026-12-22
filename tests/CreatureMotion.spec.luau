--!strict
local Test = require("./lib/Test")
local CreatureMotion = require("../src/shared/CreatureMotion")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("CreatureMotion", function()
	it("las patas no se mueven si la mascota está quieta", function()
		for _, leg in { "legFL", "legFR", "legBL", "legBR" } do
			expect(math.abs((CreatureMotion.pose(leg, 1.3, 0, 1)))).toBe(0)
		end
	end)

	it("al andar, las patas delanteras van al revés una de otra", function()
		local left = CreatureMotion.pose("legFL", 0.1, 1, -1)
		local right = CreatureMotion.pose("legFR", 0.1, 1, 1)
		expect(math.abs(left) > 0.1).toBe(true)
		expect(math.abs(left + right) < 1e-6).toBe(true)
	end)

	it("las dos alas suben a la vez", function()
		local _, _, left = CreatureMotion.pose("wingL", 0.2, 0, -1)
		local _, _, right = CreatureMotion.pose("wingR", 0.2, 0, 1)
		expect(math.abs(left + right) < 1e-6).toBe(true)
		expect(right > 0).toBe(true)
	end)

	it("un hueso desconocido se queda quieto", function()
		local pitch, yaw, roll = CreatureMotion.pose("root", 5, 1, 1)
		expect(pitch == 0 and yaw == 0 and roll == 0).toBe(true)
	end)

	it("la velocidad se limita entre 0 y 1", function()
		expect(CreatureMotion.gait(0)).toBe(0)
		expect(CreatureMotion.gait(500)).toBe(1)
		expect(CreatureMotion.gait(0 / 0)).toBe(0)
	end)
end)
