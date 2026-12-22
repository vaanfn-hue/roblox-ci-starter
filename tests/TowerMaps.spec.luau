--!strict
local Test = require("./lib/Test")
local GhostVote = require("../src/shared/GhostVote")
local MovementRules = require("../src/shared/MovementRules")
local TowerMaps = require("../src/shared/TowerMaps")
local TowerRound = require("../src/shared/TowerRound")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("TowerMaps", function()
	it("ids distintos, en la rejilla y lejos unos de otros y del hub", function()
		for i, a in TowerMaps.MAPS do
			expect(a.x % TowerRound.CELL).toBe(0)
			expect(a.z % TowerRound.CELL).toBe(0)
			expect(math.sqrt(a.x ^ 2 + a.z ^ 2) > 1000).toBe(true)
			for j, b in TowerMaps.MAPS do
				if i ~= j then
					expect(a.id ~= b.id).toBe(true)
					expect(math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) > 1000).toBe(true)
				end
			end
		end
	end)

	it("un id desconocido es el volcán, que está donde siempre", function()
		expect(TowerMaps.get("no-existe").id).toBe("volcan")
		expect(TowerMaps.get(nil).id).toBe("volcan")
		expect(TowerMaps.get("volcan").x).toBe(TowerRound.ARENA_X)
		expect(TowerMaps.get("volcan").z).toBe(TowerRound.ARENA_Z)
	end)

	it("sin votos sale otro mapa distinto del anterior", function()
		for _, last in TowerMaps.MAPS do
			for i = 0, 10 do
				expect(TowerMaps.random(i / 10, last.id).id ~= last.id).toBe(true)
			end
		end
	end)

	it("la votación acepta los tres mapas y da tiempo a votar", function()
		local ballot = GhostVote.open(TowerMaps.ids())
		expect(GhostVote.cast(ballot, 1, 3)).toBe(true)
		expect(GhostVote.cast(ballot, 1, #TowerMaps.MAPS + 1)).toBe(false)
		expect(GhostVote.winner(ballot, 0)).toBe("tormenta")
		expect(TowerRound.COUNTDOWN_SECONDS - TowerMaps.VOTE_CLOSES >= 5).toBe(true)
	end)

	it("mover la arena mueve torres, límites y Núcleo", function()
		local oldX, oldZ = TowerRound.ARENA_X, TowerRound.ARENA_Z
		for _, map in TowerMaps.MAPS do
			TowerRound.setCenter(map.x, map.z)
			for _, arena in TowerRound.ARENAS do
				for _, tower in TowerRound.layout(arena.id, 8).towers do
					expect(TowerRound.canBuild(tower.x, TowerRound.TOWER_TOP, tower.z)).toBe(true)
				end
			end
			expect(TowerRound.onNucleus(map.x, TowerRound.NUCLEUS_Y + TowerRound.CELL / 2, map.z)).toBe(true)
			expect(TowerRound.canBuild(map.x + 1000, 50, map.z)).toBe(false)
		end
		TowerRound.setCenter(oldX, oldZ)
	end)
end)

describe("Glaciar", function()
	it("el bloque se rompe solo si te quedas quieto", function()
		local anchor, broke = TowerMaps.stillStep(nil, 0, 0, 0)
		expect(broke).toBe(false)
		anchor, broke = TowerMaps.stillStep(anchor, 1, 0, TowerMaps.ICE_STILL_SECONDS - 0.1)
		expect(broke).toBe(false)
		anchor, broke = TowerMaps.stillStep(anchor, 1, 0, TowerMaps.ICE_STILL_SECONDS)
		expect(broke).toBe(true)
		expect(anchor.since).toBe(TowerMaps.ICE_STILL_SECONDS) -- vuelve a contar desde cero
	end)

	it("moverse reinicia la cuenta", function()
		local anchor = TowerMaps.stillStep(nil, 0, 0, 0)
		local moved, broke = TowerMaps.stillStep(anchor, TowerMaps.ICE_MOVE + 0.1, 0, 100)
		expect(broke).toBe(false)
		expect(moved.since).toBe(100)
	end)

	it("el resbalón cabe en una torre", function()
		-- Al soltar, la velocidad decae como e^(-agarre·t): se avanza velocidad / agarre.
		local slide = 16 * (1 + TowerRound.WALK_BONUS) / TowerMaps.ICE_GRIP
		expect(slide > 2).toBe(true)
		expect(slide < TowerRound.TOWER_CELLS * TowerRound.CELL).toBe(true)
		expect(TowerMaps.slideBlend(0)).toBe(0)
		expect(TowerMaps.slideBlend(10) > 0.99).toBe(true)
	end)
end)

describe("Tormenta", function()
	it("una racha no te tira desde el centro de la torre", function()
		local push = TowerMaps.WIND_SPEED * MovementRules.PUSH_SECONDS
		expect(push > 2).toBe(true)
		expect(push < TowerRound.TOWER_CELLS * TowerRound.CELL / 2).toBe(true)
		expect(TowerMaps.WIND_WARNING < TowerMaps.WIND_EVERY).toBe(true)
	end)

	it("el viento siempre cambia de dirección", function()
		for i = 0, 10 do
			local turn = TowerMaps.nextWind(1, i / 10) - 1
			expect(math.cos(turn) < 1e-6).toBe(true) -- 90° o más
		end
	end)
end)

return {}
