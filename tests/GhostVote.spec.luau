--!strict
-- Tests de los fantasmas: votación del próximo evento, duelo final, Rey del Caos y eventos nuevos.
local Test = require("./lib/Test")
local ChaosEvents = require("../src/shared/ChaosEvents")
local DifficultyManager = require("../src/shared/DifficultyManager")
local GhostVote = require("../src/shared/GhostVote")
local TowerRound = require("../src/shared/TowerRound")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("GhostVote", function()
	it("las opciones son distintas y salen de la lista", function()
		for i = 0, 20 do
			local r = i / 20
			local options = GhostVote.pickOptions({ "a", "b", "c", "d" }, 3, { r, 1 - r, r })
			expect(#options).toBe(3)
			expect(options[1] ~= options[2] and options[2] ~= options[3] and options[1] ~= options[3]).toBe(true)
		end
		expect(#GhostVote.pickOptions({ "a" }, 3, { 0.5 })).toBe(1)
		expect(#GhostVote.pickOptions({}, 3, {})).toBe(0)
	end)

	it("un voto por fantasma: cambiarlo no suma dos", function()
		local ballot = GhostVote.open({ "a", "b", "c" })
		expect(GhostVote.cast(ballot, 1, 1)).toBe(true)
		expect(GhostVote.cast(ballot, 1, 2)).toBe(true)
		expect(GhostVote.tally(ballot)).toEqual({ 0, 1, 0 })
		expect(GhostVote.winner(ballot, 0)).toBe("b")
	end)

	it("rechaza votos inventados", function()
		local ballot = GhostVote.open({ "a", "b" })
		for _, bad in { 0, 3, 1.5, -1, 0 / 0, math.huge, "1", {}, true } :: { any } do
			expect(GhostVote.cast(ballot, 1, bad)).toBe(false)
		end
		expect(GhostVote.cast(ballot, 1, nil)).toBe(false)
		expect(GhostVote.winner(ballot, 0.5)).toBeNil()
	end)

	it("gana la más votada y los empates van a sorteo", function()
		local ballot = GhostVote.open({ "a", "b", "c" })
		GhostVote.cast(ballot, 1, 1)
		GhostVote.cast(ballot, 2, 3)
		expect(GhostVote.winner(ballot, 0)).toBe("a")
		expect(GhostVote.winner(ballot, 0.99)).toBe("c")
		GhostVote.cast(ballot, 3, 3)
		expect(GhostVote.winner(ballot, 0)).toBe("c")
	end)

	it("la votación cabe entre evento y evento en todos los niveles", function()
		for _, level in DifficultyManager.LEVELS do
			expect(GhostVote.SECONDS < level.chaosSeconds).toBe(true)
		end
		expect(GhostVote.SECONDS > ChaosEvents.WARNING_SECONDS).toBe(true)
	end)
end)

describe("Eventos nuevos", function()
	it("la ruleta manda a cada uno al sitio de otro", function()
		for n = 2, 12 do
			for i = 0, 10 do
				local used: { [number]: boolean } = {}
				local places = ChaosEvents.rotation(n, i / 10)
				expect(#places).toBe(n)
				for from, to in places do
					expect(to ~= from).toBe(true)
					expect(used[to]).toBeNil()
					used[to] = true
				end
			end
		end
		expect(#ChaosEvents.rotation(1, 0.5)).toBe(1)
	end)

	it("el cofre cae en el sitio más justo: a la misma distancia de todos", function()
		local players = { { x = 0, z = 0 }, { x = 20, z = 0 } }
		local spots = { { x = 2, z = 0 }, { x = 10, z = 0 }, { x = 19, z = 0 } }
		expect(ChaosEvents.fairSpot(spots, players)).toBe(2)
		expect(ChaosEvents.fairSpot({}, players)).toBeNil()
		expect(ChaosEvents.fairSpot(spots, {})).toBe(1)
		-- Equidistante pero pegado a los dos: con distancia mínima gana el lejano.
		local close = { { x = 0, z = 0 }, { x = 10, z = 0 } }
		local choices = { { x = 5, z = 0 }, { x = 40, z = 0 } }
		expect(ChaosEvents.fairSpot(choices, close)).toBe(1)
		expect(ChaosEvents.fairSpot(choices, close, 14)).toBe(2)
	end)
end)

describe("Duelo final y Rey del Caos", function()
	it("el duelo empieza con 2 en pie de 3 o más", function()
		expect(TowerRound.isDuel(2, 4)).toBe(true)
		expect(TowerRound.isDuel(3, 4)).toBe(false)
		expect(TowerRound.isDuel(1, 4)).toBe(false)
		expect(TowerRound.isDuel(2, 2)).toBe(false)
	end)

	it("la lava del duelo no baja, pasa la cima de las torres y tiene tope", function()
		local previous = TowerRound.lavaStart()
		for t = 0, 200 do
			local h = TowerRound.duelLava(TowerRound.lavaStart(), t)
			expect(h >= previous).toBe(true)
			previous = h
		end
		expect(TowerRound.duelLava(TowerRound.lavaStart(), 0)).toBe(TowerRound.lavaStart())
		expect(TowerRound.duelLava(TowerRound.lavaStart(), 45) > TowerRound.TOWER_TOP).toBe(true)
		expect(TowerRound.duelLava(TowerRound.lavaStart(), 1e6)).toBe(TowerRound.lavaMax())
	end)

	it("la corona es de quien más elimina, y un empate no se la quita", function()
		expect(TowerRound.king({ a = 1, b = 1 }, nil)).toBeNil()
		expect(TowerRound.king({ a = 2, b = 1 }, nil)).toBe("a")
		expect(TowerRound.king({ a = 2, b = 2 }, "a")).toBe("a")
		expect(TowerRound.king({ a = 2, b = 3 }, "a")).toBe("b")
		expect(TowerRound.king({ b = 2 }, "a")).toBe("b") -- el rey ya no está
	end)

	it("tirar al rey sube el premio, con tope", function()
		expect(TowerRound.bountyBonus(0)).toBe(1)
		expect(TowerRound.bountyBonus(1)).toBe(1 + TowerRound.BOUNTY_BONUS)
		expect(TowerRound.bountyBonus(50)).toBe(TowerRound.bountyBonus(TowerRound.BOUNTY_MAX))
	end)

	it("el Agujero negro cae más lejos que la bomba y sin salirse de la arena", function()
		local x = TowerRound.ARENA_X
		local hole = TowerRound.bombTarget(x, 60, 0, 1, 0, TowerRound.HOLE_DISTANCE)
		expect(hole.x - x).toBe(TowerRound.HOLE_DISTANCE)
		expect(TowerRound.bombTarget(x, 60, 0, 1, 0).x - x).toBe(TowerRound.BOMB_DISTANCE)
		local edge = TowerRound.bombTarget(x + TowerRound.ARENA_HALF_SIZE, 60, 0, 1, 0, TowerRound.HOLE_DISTANCE)
		expect(edge.x).toBe(x + TowerRound.ARENA_HALF_SIZE)
	end)
end)

return {}
