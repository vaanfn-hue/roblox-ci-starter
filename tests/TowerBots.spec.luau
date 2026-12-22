--!strict
-- Tests de TowerBots: cuántos bots entran, cuándo construyen, a quién empujan y sus bloques.
local Test = require("./lib/Test")
local TowerBots = require("../src/shared/TowerBots")
local TowerRound = require("../src/shared/TowerRound")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("TowerBots: cuántos y quiénes", function()
	it("rellenan hasta 4 participantes, como mucho 3 bots, y ninguno sin jugadores", function()
		expect(TowerBots.botsFor(0)).toBe(0)
		expect(TowerBots.botsFor(1)).toBe(3)
		expect(TowerBots.botsFor(2)).toBe(2)
		expect(TowerBots.botsFor(3)).toBe(1)
		expect(TowerBots.botsFor(4)).toBe(0)
		expect(TowerBots.botsFor(12)).toBe(0)
	end)

	it("con bots basta un jugador para empezar; las torres caben en todas las arenas", function()
		expect(TowerBots.minPlayers(TowerRound.minPlayers(false))).toBe(1)
		for _, arena in TowerRound.ARENAS do
			for humans = 1, 4 do
				local layout = TowerRound.layout(arena.id, humans + TowerBots.botsFor(humans))
				expect(#layout.towers).toBe(humans + TowerBots.botsFor(humans))
			end
		end
	end)

	it("nombres distintos aunque el azar se repita", function()
		local names = TowerBots.pickNames(3, { 0, 0, 0 })
		expect(#names).toBe(3)
		expect(names[1] ~= names[2] and names[2] ~= names[3] and names[1] ~= names[3]).toBe(true)
		expect(#TowerBots.pickNames(3, { 0.999, 0.999, 0.999 })).toBe(3)
	end)
end)

describe("TowerBots: decisiones", function()
	it("construyen solo con lava cerca, con bloques y sin despiste", function()
		expect(TowerBots.shouldBuild(4, 5, 0.9)).toBe(true)
		expect(TowerBots.shouldBuild(TowerBots.BUILD_GAP + 1, 5, 0.9)).toBe(false)
		expect(TowerBots.shouldBuild(4, 0, 0.9)).toBe(false)
		expect(TowerBots.shouldBuild(4, 5, 0)).toBe(false) -- despiste
	end)

	it("puentes: solo sin lava cerca y guardando bloques para subir", function()
		expect(TowerBots.shouldBridge(20, TowerBots.BRIDGE_RESERVE + 1)).toBe(true)
		expect(TowerBots.shouldBridge(20, TowerBots.BRIDGE_RESERVE)).toBe(false)
		expect(TowerBots.shouldBridge(2, 15)).toBe(false)
	end)

	it("bloques: se recargan con tope", function()
		expect(TowerBots.refill(0)).toBe(TowerBots.BLOCKS_PER_ITEM)
		expect(TowerBots.refill(TowerBots.BLOCKS_MAX)).toBe(TowerBots.BLOCKS_MAX)
	end)

	it("empujan al más cercano a su altura y dentro del alcance", function()
		local bot = { x = 0, y = 60, z = 0 }
		local targets = {
			{ x = 7, y = 60, z = 0 }, -- a tiro
			{ x = 3, y = 75, z = 0 }, -- cerca pero muy arriba
			{ x = 30, y = 60, z = 0 }, -- lejos
			{ x = 4, y = 61, z = 2 }, -- el más cercano válido
		}
		expect(TowerBots.pushTarget(bot, targets)).toBe(4)
		expect(TowerBots.pushTarget(bot, { targets[2], targets[3] })).toBeNil()
		expect(TowerBots.pushTarget(bot, {})).toBeNil()
	end)

	it("se acercan por el eje en que el rival está más lejos", function()
		local x, z = TowerBots.stepToward(10, -3)
		expect(x).toBe(1)
		expect(z).toBe(0)
		x, z = TowerBots.stepToward(2, -9)
		expect(x).toBe(0)
		expect(z).toBe(-1)
	end)

	it("paseo: siempre una de las 4 direcciones; rangos al azar dentro de sus límites", function()
		for roll = 0, 1, 0.05 do
			local dx, dz = TowerBots.wanderStep(roll)
			expect(math.abs(dx) + math.abs(dz)).toBe(1)
			local value = TowerBots.between(TowerBots.BUILD_DELAY, roll)
			expect(value >= TowerBots.BUILD_DELAY[1] and value <= TowerBots.BUILD_DELAY[2]).toBe(true)
		end
	end)
end)

return {}
