--!strict
local Test = require("./lib/Test")
local Pets = require("../src/shared/Pets")
local PetFollow = require("../src/shared/PetFollow")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function stateWith(kinds: { string }, equippedIds: { number }): Pets.State
	local state = Pets.newState()
	for i, kind in kinds do
		table.insert(state.owned, { id = i, kind = kind })
	end
	state.equipped = equippedIds
	state.nextId = #kinds + 1
	return state
end

describe("Pets equipadas (atributo para dibujarlas)", function()
	it("codifica solo las equipadas, de mayor a menor bonus", function()
		local state = stateWith({ "perro", "dragon", "gato", "buho" }, { 1, 2, 3 })
		expect(Pets.encodeEquipped(state)).toBe("dragon,gato,perro")
	end)

	it("sin mascotas equipadas da texto vacío", function()
		expect(Pets.encodeEquipped(Pets.newState())).toBe("")
		expect(#Pets.decodeEquipped("")).toBe(0)
	end)

	it("ida y vuelta", function()
		local state = stateWith({ "zorro", "zorro" }, { 1, 2 })
		expect(Pets.decodeEquipped(Pets.encodeEquipped(state))).toEqual({ "zorro", "zorro" })
	end)

	it("al decodificar ignora tipos inventados, basura y excesos", function()
		expect(Pets.decodeEquipped("dragon,unicornio,,gato")).toEqual({ "dragon", "gato" })
		expect(Pets.decodeEquipped("perro,perro,perro,perro,perro")).toEqual({ "perro", "perro", "perro" })
		expect(#Pets.decodeEquipped(nil)).toBe(0)
		expect(#Pets.decodeEquipped(42)).toBe(0)
	end)
end)

describe("PetFollow", function()
	it("cada mascota tiene su hueco detrás del personaje", function()
		local seen = {}
		for i = 1, #PetFollow.SLOTS do
			local x, _, z = PetFollow.offset(i, 0)
			expect(z > 0).toBe(true) -- detrás, nunca delante
			local key = `{x},{z}`
			expect(seen[key]).toBeNil()
			seen[key] = true
		end
	end)

	it("un índice fuera de rango no rompe nada", function()
		local x, _, z = PetFollow.offset(99, 0)
		local lx, _, lz = PetFollow.offset(#PetFollow.SLOTS, 0)
		expect(x).toBe(lx)
		expect(z).toBe(lz)
	end)

	it("flotan sin alejarse más del rebote permitido", function()
		for t = 0, 10, 0.37 do
			local _, y = PetFollow.offset(1, t)
			expect(math.abs(y - PetFollow.HEIGHT) <= PetFollow.BOB_HEIGHT + 1e-9).toBe(true)
		end
	end)

	it("el suavizado no depende de los FPS", function()
		local oneFrame = PetFollow.smoothing(1 / 60)
		local half = PetFollow.smoothing(1 / 120)
		local twoFrames = 1 - (1 - half) * (1 - half)
		expect(math.abs(oneFrame - twoFrames) < 1e-9).toBe(true)
		expect(PetFollow.smoothing(0)).toBe(0)
		expect(PetFollow.smoothing(-1)).toBe(0) -- dt raro: no se mueve hacia atrás
		expect(PetFollow.smoothing(100) <= 1).toBe(true)
	end)

	it("aparece de golpe junto al dueño si está muy lejos", function()
		expect(PetFollow.shouldSnap(5)).toBe(false)
		expect(PetFollow.shouldSnap(PetFollow.SNAP_DISTANCE + 1)).toBe(true)
		expect(PetFollow.shouldSnap(0 / 0)).toBe(true)
	end)
end)
