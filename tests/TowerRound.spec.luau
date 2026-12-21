--!strict
local Test = require("./lib/Test")
local TowerRound = require("../src/shared/TowerRound")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("TowerRound", function()
	it("los objetos salen con sus probabilidades y los pesos suman 100", function()
		local total = 0
		for _, entry in TowerRound.odds() do
			total += entry.percent
		end
		expect(math.abs(total - 100) < 1e-9).toBe(true)
		expect(TowerRound.rollItem(0).id).toBe("bloques")
		expect(TowerRound.rollItem(0.39).id).toBe("bloques")
		expect(TowerRound.rollItem(0.40).id).toBe("empujon")
		expect(TowerRound.rollItem(0.99).id).toBe("escudo")
		expect(TowerRound.rollItem(1).id).toBe("escudo") -- fuera de rango: no peta
	end)

	it("reparto con tiradas repartidas por igual en [0, 1)", function()
		local counts: { [string]: number } = {}
		for i = 1, 20000 do
			local id = TowerRound.rollItem((i - 0.5) / 20000).id
			counts[id] = (counts[id] or 0) + 1
		end
		expect(math.abs(counts.bloques / 20000 - 0.40) < 0.001).toBe(true)
		expect(math.abs(counts.empujon / 20000 - 0.25) < 0.001).toBe(true)
		expect(math.abs(counts.escudo / 20000 - 0.15) < 0.001).toBe(true)
	end)

	it("en Studio se puede jugar solo; en el juego publicado hacen falta 2", function()
		expect(TowerRound.minPlayers(true)).toBe(1)
		expect(TowerRound.minPlayers(false)).toBe(2)
	end)

	it("las torres quedan en la rejilla y separadas para no poder saltar de una a otra", function()
		for _, count in { 1, 2, 5, 12 } do
			local towers = TowerRound.towerPositions(count)
			expect(#towers).toBe(count)
			for i, a in towers do
				expect(a.x % TowerRound.CELL).toBe(0)
				expect(a.z % TowerRound.CELL).toBe(0)
				expect(TowerRound.canBuild(a.x, TowerRound.TOWER_TOP, a.z)).toBe(true)
				for j, b in towers do
					if i ~= j then
						local distance = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
						expect(distance >= TowerRound.TOWER_SPACING - TowerRound.CELL).toBe(true)
					end
				end
			end
		end
	end)

	it("el bloque se pone delante, en el eje hacia el que más miras, a ras de los pies", function()
		local x, z = TowerRound.cellInFront(-450, 0, 0.9, 0.3)
		expect(x).toBe(-447)
		expect(z).toBe(0)
		x, z = TowerRound.cellInFront(-450, 0, 0.2, -0.8)
		expect(x).toBe(-450)
		expect(z).toBe(-3)
		-- de pie sobre la torre (cara de arriba en 60): el bloque queda con su cara de arriba en 60
		expect(TowerRound.blockY(60.2)).toBe(60 - TowerRound.CELL / 2)
	end)

	it("no se construye fuera de la arena ni demasiado alto", function()
		expect(TowerRound.canBuild(TowerRound.ARENA_X, 50, 0)).toBe(true)
		expect(TowerRound.canBuild(TowerRound.ARENA_X + 100, 50, 0)).toBe(false)
		expect(TowerRound.canBuild(TowerRound.ARENA_X, TowerRound.TOWER_TOP + 100, 0)).toBe(false)
		expect(TowerRound.canBuild(TowerRound.ARENA_X, 0, 0)).toBe(false)
	end)

	it("la lava espera y luego sube a pasos, con un tope", function()
		local start = TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT
		expect(TowerRound.lavaHeight(0)).toBe(start)
		expect(TowerRound.lavaHeight(TowerRound.LAVA_DELAY - 1)).toBe(start)
		expect(TowerRound.lavaHeight(TowerRound.LAVA_DELAY)).toBe(start + TowerRound.LAVA_STEP)
		expect(TowerRound.lavaHeight(TowerRound.LAVA_DELAY + TowerRound.LAVA_STEP_SECONDS)).toBe(
			start + 2 * TowerRound.LAVA_STEP
		)
		expect(TowerRound.lavaHeight(1e6)).toBe(TowerRound.TOWER_TOP + TowerRound.BUILD_LIMIT)
		-- antes de que acabe la ronda, la lava ya ha pasado la cima de las torres
		expect(TowerRound.lavaHeight(TowerRound.ROUND_SECONDS) > TowerRound.TOWER_TOP).toBe(true)
	end)

	it("eliminado al tocar la lava", function()
		expect(TowerRound.isEliminated(63, 20)).toBe(false)
		expect(TowerRound.isEliminated(21, 20)).toBe(true)
	end)

	it("cuándo acaba la ronda", function()
		expect(TowerRound.outcome(3, 4, 30)).toBe("sigue")
		expect(TowerRound.outcome(1, 4, 30)).toBe("ganador")
		expect(TowerRound.outcome(0, 4, 30)).toBe("nadie")
		expect(TowerRound.outcome(2, 4, TowerRound.ROUND_SECONDS)).toBe("tiempo")
		-- solo (Studio): sigue hasta caerse o acabar el tiempo
		expect(TowerRound.outcome(1, 1, 30)).toBe("sigue")
		expect(TowerRound.outcome(1, 1, TowerRound.ROUND_SECONDS)).toBe("tiempo")
	end)

	it("premios proporcionales a los ingresos, con mínimo y sin valores raros", function()
		expect(TowerRound.reward(0, true)).toBe(TowerRound.MIN_WIN)
		expect(TowerRound.reward(0, false)).toBe(TowerRound.MIN_PLAY)
		expect(TowerRound.reward(1000, true)).toBe(1000 * TowerRound.WIN_SECONDS)
		expect(TowerRound.reward(1000, false)).toBe(1000 * TowerRound.PLAY_SECONDS)
		expect(TowerRound.reward(0 / 0, true)).toBe(TowerRound.MIN_WIN)
		expect(TowerRound.reward(-5, false)).toBe(TowerRound.MIN_PLAY)
	end)
end)

return {}
