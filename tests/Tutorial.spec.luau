--!strict
local Test = require("./lib/Test")
local Tutorial = require("../src/shared/Tutorial")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function snapshot(overrides: { [string]: any }?): Tutorial.Snapshot
	local s: { [string]: any } = { upgrades = 0, rebirths = 0, rounds = 0, hatched = 0, playing = false }
	for key, value in overrides or {} do
		s[key] = value
	end
	return s :: any
end

describe("Tutorial", function()
	it("un jugador nuevo empieza en el paso 1; quien ya jugó no lo repite", function()
		expect(Tutorial.initial(snapshot())).toBe(1)
		expect(Tutorial.initial(snapshot({ upgrades = 2 }))).toBe(1)
		expect(Tutorial.initial(snapshot({ rebirths = 1 }))).toBe(Tutorial.DONE)
		expect(Tutorial.initial(snapshot({ rounds = 3 }))).toBe(Tutorial.DONE)
		expect(Tutorial.initial(snapshot({ upgrades = 80 }))).toBe(Tutorial.DONE)
	end)

	it("no avanza si el paso no se cumple", function()
		local index, completed = Tutorial.advance(1, snapshot())
		expect(index).toBe(1)
		expect(#completed).toBe(0)
	end)

	it("la primera ronda cuenta al acabarla, no al empezarla", function()
		local during = Tutorial.advance(1, snapshot({ rounds = 1, playing = true }))
		expect(during).toBe(1)
		local index, completed = Tutorial.advance(1, snapshot({ rounds = 1 }))
		expect(index).toBe(2)
		expect(completed[1].id).toBe("ronda")
	end)

	it("puede completar varios pasos a la vez", function()
		local index, completed = Tutorial.advance(1, snapshot({ upgrades = 6, rounds = 1 }))
		expect(index).toBe(4)
		expect(#completed).toBe(3)
		expect(completed[3].id).toBe("mejoras")
	end)

	it("un paso posterior no cuenta si falta uno anterior", function()
		-- Ya abrió un huevo, pero aún no ha jugado: se queda en el paso 1.
		local index = Tutorial.advance(1, snapshot({ hatched = 1 }))
		expect(index).toBe(1)
	end)

	it("al acabar todos los pasos queda terminado y no pasa de ahí", function()
		local all = snapshot({ upgrades = 10, rounds = 3, hatched = 1 })
		local index = Tutorial.advance(1, all)
		expect(index).toBe(Tutorial.DONE)
		expect(Tutorial.isDone(index)).toBe(true)
		local again, completed = Tutorial.advance(index, all)
		expect(again).toBe(Tutorial.DONE)
		expect(#completed).toBe(0)
	end)

	it("el premio es un mínimo fijo o los segundos de ingresos, lo que sea mayor", function()
		local first = Tutorial.step(1) :: Tutorial.Step
		expect(Tutorial.reward(first, 0.5)).toBe(first.rewardMin)
		expect(Tutorial.reward(first, 1000)).toBe(1000 * first.rewardSeconds)
		expect(Tutorial.reward(first, 0 / 0)).toBe(first.rewardMin)
	end)

	it("sanitize limpia lo guardado", function()
		expect(Tutorial.sanitize(nil)).toBeNil()
		expect(Tutorial.sanitize("x")).toBeNil()
		expect(Tutorial.sanitize(0 / 0)).toBeNil()
		expect(Tutorial.sanitize(2.7)).toBe(2)
		expect(Tutorial.sanitize(-5)).toBe(1)
		expect(Tutorial.sanitize(99)).toBe(Tutorial.DONE)
	end)

	it("cada paso tiene título, pista, icono y premio", function()
		for _, step in Tutorial.STEPS do
			expect(#step.title > 0 and #step.hint > 0 and #step.icon > 0).toBe(true)
			expect(step.rewardMin > 0 and step.rewardSeconds > 0).toBe(true)
		end
	end)
end)
