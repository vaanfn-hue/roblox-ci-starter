--!strict
local Test = require("./lib/Test")
local Tutorial = require("../src/shared/Tutorial")
local Unlocks = require("../src/shared/Unlocks")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function snapshot(rounds: number, overrides: { [string]: any }?): Unlocks.Snapshot
	local s: { [string]: any } = { rounds = rounds, upgrades = 0, rebirths = 0, tutorialDone = false }
	for key, value in overrides or {} do
		s[key] = value
	end
	return s :: any
end

describe("Unlocks", function()
	it("un jugador nuevo no ve nada más que jugar", function()
		for feature in Unlocks.ROUNDS do
			expect(Unlocks.isOpen(feature, snapshot(0))).toBe(false)
		end
	end)

	it("se abre poco a poco y a las 3 rondas está todo", function()
		expect(Unlocks.isOpen("mejora", snapshot(1))).toBe(true)
		expect(Unlocks.isOpen("mascotas", snapshot(1))).toBe(false)
		expect(Unlocks.isOpen("mascotas", snapshot(2))).toBe(true)
		expect(Unlocks.isOpen("rebirth", snapshot(2))).toBe(false)
		for feature in Unlocks.ROUNDS do
			expect(Unlocks.isOpen(feature, snapshot(3))).toBe(true)
		end
	end)

	it("veteranos y quien salta el tutorial lo ven todo", function()
		for feature in Unlocks.ROUNDS do
			expect(Unlocks.isOpen(feature, snapshot(0, { tutorialDone = true }))).toBe(true)
			expect(Unlocks.isOpen(feature, snapshot(0, { rebirths = 1 }))).toBe(true)
		end
		expect(Unlocks.isOpen("mejora", snapshot(0, { upgrades = 1 }))).toBe(true)
		expect(Unlocks.isOpen("mascotas", snapshot(0, { upgrades = 1 }))).toBe(false)
	end)

	it("cada objetivo del tutorial tiene su botón ya a la vista", function()
		-- Al llegar al paso, el jugador ya ha jugado al menos estas rondas.
		local roundsAt = { mejora = 1, mejoras = 1, rondas = 1, huevo = 3 }
		local featureOf = { mejora = "mejora", mejoras = "mejora", huevo = "mascotas" }
		for _, step in Tutorial.STEPS do
			local feature = featureOf[step.id]
			if feature then
				expect(Unlocks.isOpen(feature, snapshot(roundsAt[step.id]))).toBe(true)
			end
		end
	end)
end)

return {}
