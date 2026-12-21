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
		expect(TowerRound.rollItem(0.33).id).toBe("bloques")
		expect(TowerRound.rollItem(0.34).id).toBe("empujon")
		expect(TowerRound.rollItem(0.91).id).toBe("escalera")
		expect(TowerRound.rollItem(0.99).id).toBe("bomba")
		expect(TowerRound.rollItem(1).id).toBe("bomba") -- fuera de rango: no peta
	end)

	it("reparto con tiradas repartidas por igual en [0, 1)", function()
		local counts: { [string]: number } = {}
		for i = 1, 20000 do
			local id = TowerRound.rollItem((i - 0.5) / 20000).id
			counts[id] = (counts[id] or 0) + 1
		end
		for _, item in TowerRound.ITEMS do
			expect(math.abs(counts[item.id] / 20000 - item.weight / 100) < 0.001).toBe(true)
		end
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

	it("la lava va del pie de las torres al límite de construcción", function()
		expect(TowerRound.lavaStart()).toBe(TowerRound.TOWER_TOP - TowerRound.TOWER_HEIGHT)
		expect(TowerRound.lavaMax()).toBe(TowerRound.TOWER_TOP + TowerRound.BUILD_LIMIT)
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
	it("cada arena coloca las torres dentro, en la rejilla y sin poder saltar de una a otra", function()
		for _, arena in TowerRound.ARENAS do
			for count = 1, TowerRound.MAX_PLAYERS do
				local layout = TowerRound.layout(arena.id, count)
				expect(#layout.towers).toBe(count)
				for i, a in layout.towers do
					expect(a.x % TowerRound.CELL).toBe(0)
					expect(a.z % TowerRound.CELL).toBe(0)
					expect(TowerRound.canBuild(a.x, TowerRound.TOWER_TOP, a.z)).toBe(true)
					for j, b in layout.towers do
						if i ~= j then
							local distance = math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
							expect(distance >= TowerRound.TOWER_SPACING - TowerRound.CELL).toBe(true)
						end
					end
					-- Del islote (si hay) tampoco se llega de un salto.
					for _, cell in layout.island do
						local distance = math.sqrt((a.x - cell.x) ^ 2 + (a.z - cell.z) ^ 2)
						expect(distance >= TowerRound.TOWER_SPACING - TowerRound.CELL).toBe(true)
					end
				end
			end
		end
	end)

	it("solo la Corona tiene islote, de 3x3 celdas en el centro", function()
		for _, arena in TowerRound.ARENAS do
			local island = TowerRound.layout(arena.id, 6).island
			expect(#island).toBe(if arena.id == "corona" then 9 else 0)
		end
		expect(TowerRound.layout("no-existe", 3).towers[1] ~= nil).toBe(true) -- desconocida: anillo
	end)

	it("la arena cambia cada ronda: nunca repite la anterior", function()
		for _, last in TowerRound.ARENAS do
			for i = 0, 99 do
				expect(TowerRound.pickArena(i / 100, last.id).id ~= last.id).toBe(true)
			end
		end
		expect(TowerRound.arena(TowerRound.pickArena(1, nil).id) ~= nil).toBe(true)
	end)

	it("la escalera sube un escalón por celda hacia donde miras", function()
		local cells = TowerRound.stairCells(-450, 58.5, 0, 0.9, 0.2)
		expect(#cells).toBe(TowerRound.STAIR_STEPS)
		for i, cell in cells do
			expect(cell.x).toBe(-450 + TowerRound.CELL * i)
			expect(cell.z).toBe(0)
			expect(cell.y).toBe(58.5 + TowerRound.CELL * (i - 1))
		end
		local back = TowerRound.stairCells(-450, 58.5, 0, 0.1, -1)
		expect(back[2].z).toBe(-2 * TowerRound.CELL)
		expect(back[2].x).toBe(-450)
	end)

	it("la bomba cae delante y nunca fuera de la arena", function()
		local target = TowerRound.bombTarget(-450, 60, 0, 1, 0)
		expect(target.x).toBe(-450 + TowerRound.BOMB_DISTANCE)
		expect(target.y).toBe(60)
		local edge = TowerRound.bombTarget(TowerRound.ARENA_X + TowerRound.ARENA_HALF_SIZE, 60, 0, 1, 0)
		expect(edge.x).toBe(TowerRound.ARENA_X + TowerRound.ARENA_HALF_SIZE)
		local still = TowerRound.bombTarget(-450, 60, 0, 0, 0)
		expect(still.x).toBe(-450)
	end)
end)

describe("TowerRound: tamaño de las torres", function()
	it("la cima de cada torre ocupa un cuadrado de TOWER_CELLS x TOWER_CELLS celdas centrado", function()
		local cells = TowerRound.towerCells(-450, 0)
		expect(#cells).toBe(TowerRound.TOWER_CELLS * TowerRound.TOWER_CELLS)
		local reach = (TowerRound.TOWER_CELLS - 1) // 2 * TowerRound.CELL
		local hasCenter = false
		for _, cell in cells do
			expect(cell.x % TowerRound.CELL).toBe(0)
			expect(math.abs(cell.x + 450) <= reach).toBe(true)
			expect(math.abs(cell.z) <= reach).toBe(true)
			if cell.x == -450 and cell.z == 0 then
				hasCenter = true
			end
		end
		expect(hasCenter).toBe(true)
	end)

	it("entre torres vecinas hay hueco de sobra para no llegar de un salto", function()
		local width = TowerRound.CELL * TowerRound.TOWER_CELLS
		expect(TowerRound.TOWER_SPACING - TowerRound.CELL - width >= 12).toBe(true)
	end)
end)

return {}
