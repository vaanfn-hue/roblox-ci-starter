--!strict
local Test = require("./lib/Test")
local Pets = require("../src/shared/Pets")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function withPets(kinds: { string }, equipped: { number }?): Pets.State
	local state = Pets.newState()
	for i, kind in kinds do
		table.insert(state.owned, { id = i, kind = kind })
	end
	state.nextId = #kinds + 1
	state.equipped = equipped or {}
	return state
end

describe("Pets", function()
	describe("probabilidades", function()
		it("suman 100 %", function()
			local total = 0
			for _, entry in Pets.odds() do
				total += entry.percent
			end
			expect(math.abs(total - 100) < 1e-9).toBe(true)
		end)

		it("roll respeta los pesos en los extremos", function()
			expect(Pets.roll(0).id).toBe("perro")
			expect(Pets.roll(0.5999).id).toBe("perro")
			expect(Pets.roll(0.6).id).toBe("gato")
			expect(Pets.roll(0.9999).id).toBe("dragon")
			expect(Pets.roll(1).id).toBe("dragon") -- fuera de rango no rompe
		end)

		it("con muchos sorteos uniformes sale cada mascota en su proporción", function()
			local counts: { [string]: number } = {}
			local n = 100_000
			for i = 0, n - 1 do
				local id = Pets.roll((i + 0.5) / n).id
				counts[id] = (counts[id] or 0) + 1
			end
			for _, entry in Pets.odds() do
				local got = (counts[entry.kind.id] or 0) / n * 100
				expect(math.abs(got - entry.percent) < 0.01).toBe(true)
			end
		end)
	end)

	describe("huevos", function()
		it("el precio sube con cada huevo abierto", function()
			local state = Pets.newState()
			state.hatched = 1 -- el gratis ya lo gastó
			expect(Pets.eggPrice(state)).toBe(Pets.EGG_PRICE)
			state.eggs.basico = 10
			expect(Pets.eggPrice(state)).toBe(math.floor(Pets.EGG_PRICE * Pets.EGG_PRICE_GROWTH ^ 10))
		end)

		it("el primer huevo Básico es gratis, y solo uno", function()
			local state = Pets.newState()
			expect(Pets.eggPrice(state)).toBe(0)
			expect(Pets.isFree(state, "hielo")).toBe(false)
			local s = Pets.hatch(state, 0) :: Pets.State
			expect(Pets.isFree(s)).toBe(false)
			expect(Pets.eggPrice(s) >= Pets.EGG_PRICE).toBe(true)
		end)

		it("abrir un huevo añade la mascota, la equipa si hay hueco y no toca el estado original", function()
			local state = Pets.newState()
			local nextState, pet = Pets.hatch(state, 0.99)
			local s = nextState :: Pets.State
			expect((pet :: Pets.Pet).kind).toBe("dragon")
			expect(#s.owned).toBe(1)
			expect(s.equipped).toEqual({ 1 })
			expect(s.nextId).toBe(2)
			expect(s.hatched).toBe(1)
			expect(#state.owned).toBe(0)
		end)

		it("con 3 equipadas, la nueva va al inventario sin equipar", function()
			local s = Pets.hatch(withPets({ "perro", "perro", "perro" }, { 1, 2, 3 }), 0) :: Pets.State
			expect(#s.owned).toBe(4)
			expect(s.equipped).toEqual({ 1, 2, 3 })
		end)

		it("no se puede abrir con el inventario lleno", function()
			local kinds = table.create(Pets.MAX_OWNED, "perro")
			local s, pet, reason = Pets.hatch(withPets(kinds), 0)
			expect(s).toBeNil()
			expect(pet).toBeNil()
			expect(reason).toBe("lleno")
		end)
	end)

	describe("equipar", function()
		it("multiplicador: los bonus de las equipadas se suman", function()
			expect(Pets.multiplier(Pets.newState())).toBe(1)
			-- zorro +0.25, búho +0.5 → x1.75 (el perro no está equipado)
			expect(Pets.multiplier(withPets({ "zorro", "buho", "perro" }, { 1, 2 }))).toBe(1.75)
		end)

		it("equipa y desequipa", function()
			local s = Pets.setEquipped(withPets({ "gato" }), 1, true) :: Pets.State
			expect(s.equipped).toEqual({ 1 })
			s = Pets.setEquipped(s, 1, false) :: Pets.State
			expect(s.equipped).toEqual({})
		end)

		it("no pasa del máximo de equipadas", function()
			local s, reason = Pets.setEquipped(withPets({ "a", "b", "c", "perro" }, { 1, 2, 3 }), 4, true)
			expect(s).toBeNil()
			expect(reason).toBe("lleno")
		end)

		it("no equipa mascotas que no tiene (cliente tramposo)", function()
			local s, reason = Pets.setEquipped(withPets({ "perro" }), 999, true)
			expect(s).toBeNil()
			expect(reason).toBe("no_existe")
		end)

		it("equipBest elige las de mayor bonus", function()
			local s = Pets.equipBest(withPets({ "perro", "dragon", "gato", "zorro", "perro" }, { 1 }))
			expect(s.equipped).toEqual({ 2, 4, 3 })
		end)
	end)

	describe("con la economía", function()
		local Economy = require("../src/shared/Economy")

		it("las ganancias offline aplican el multiplicador de mascotas", function()
			local wallet = { coins = 0, upgrades = 0, rebirths = 0 }
			local plain = Economy.offlineEarnings(wallet, 1000)
			local boosted = Economy.offlineEarnings(wallet, 1000, 2)
			expect(boosted.coins).toBe(plain.coins * 2)
		end)

		it("los ingresos pequeños no pierden los decimales del multiplicador", function()
			-- 1 moneda/s con rebirth (x1.5) y mascotas (x1.15) = 1.725/s
			local wallet = { coins = 0, upgrades = 0, rebirths = 1 }
			local remainder = 0
			for _ = 1, 100 do
				wallet, remainder = Economy.earnWithRemainder(wallet, 1.15, remainder)
			end
			expect(wallet.coins).toBe(172) -- floor(172.5); con earn() redondeando cada vez serían 100
			expect(remainder >= 0 and remainder < 1).toBe(true)
		end)

		it("sin multiplicador extra, las ganancias offline no cambian", function()
			local wallet = { coins = 0, upgrades = 5, rebirths = 1 }
			expect(Economy.offlineEarnings(wallet, 500, nil)).toEqual(Economy.offlineEarnings(wallet, 500))
		end)
	end)

	describe("soltar", function()
		it("borra la mascota y la quita de equipadas", function()
			local s = Pets.release(withPets({ "perro", "gato" }, { 1, 2 }), 2) :: Pets.State
			expect(#s.owned).toBe(1)
			expect(s.equipped).toEqual({ 1 })
		end)

		it("no suelta mascotas que no existen", function()
			local _, reason = Pets.release(withPets({ "perro" }), 7)
			expect(reason).toBe("no_existe")
		end)
	end)

	describe("sanitize", function()
		it("sin datos da un estado vacío", function()
			local s, repaired = Pets.sanitize(nil)
			expect(s).toEqual(Pets.newState())
			expect(repaired).toBe(false)
		end)

		it("un estado válido pasa igual", function()
			local original = withPets({ "perro", "zorro" }, { 2 })
			original.hatched = 2
			local s, repaired = Pets.sanitize(original)
			expect(s).toEqual(original)
			expect(repaired).toBe(false)
		end)

		it("repara datos corruptos sin fallar", function()
			local s, repaired = Pets.sanitize({
				owned = {
					{ id = 1, kind = "perro" },
					{ id = 1, kind = "gato" }, -- id repetido
					{ id = 2, kind = "unicornio" }, -- tipo que ya no existe
					{ id = -3, kind = "perro" }, -- id inválido
					"basura",
					{ id = 9, kind = "zorro" },
				},
				equipped = { 9, 9, 2, 1, 77 }, -- repetido, no poseída, inexistente
				nextId = 3, -- menor que un id existente
				hatched = 0 / 0,
			})
			expect(repaired).toBe(true)
			expect(s.owned).toEqual({ { id = 1, kind = "perro" }, { id = 9, kind = "zorro" } })
			expect(s.equipped).toEqual({ 9, 1 })
			expect(s.nextId).toBe(10)
			expect(s.hatched).toBe(0)
		end)

		it("recorta un inventario demasiado grande", function()
			local s, repaired = Pets.sanitize(withPets(table.create(Pets.MAX_OWNED + 5, "perro")))
			expect(#s.owned).toBe(Pets.MAX_OWNED)
			expect(repaired).toBe(true)
		end)
	end)

	describe("tipos de huevo", function()
		it("cada huevo tiene sus mascotas y sus probabilidades suman 100 %", function()
			for _, egg in Pets.EGGS do
				local total = 0
				for _, entry in Pets.odds(egg.id) do
					expect(entry.kind.egg).toBe(egg.id)
					total += entry.percent
				end
				expect(math.abs(total - 100) < 1e-9).toBe(true)
				expect(#Pets.kindsOf(egg.id)).toBe(5)
			end
		end)

		it("roll solo da mascotas del huevo pedido", function()
			expect(Pets.roll(0, "bosque").id).toBe("ciervo")
			expect(Pets.roll(0.9999, "bosque").id).toBe("ent")
			expect(Pets.roll(0.9999, "volcan").id).toBe("titan")
			expect(Pets.roll(0.5).egg).toBe("basico")
		end)

		it("cada tipo de huevo lleva su propio precio", function()
			local state = Pets.newState()
			local bosque = Pets.egg("bosque") :: Pets.Egg
			expect(Pets.eggPrice(state, "bosque")).toBe(bosque.price)
			local s1 = Pets.hatch(state, 0, "bosque") :: Pets.State
			expect(Pets.eggCount(s1, "bosque")).toBe(1)
			expect(Pets.eggCount(s1, "basico")).toBe(0)
			expect(s1.hatched).toBe(1)
			expect(Pets.eggPrice(s1, "bosque")).toBe(math.floor(bosque.price * bosque.growth))
			expect(Pets.eggPrice(s1)).toBe(Pets.EGG_PRICE) -- el Básico no sube
		end)

		it("un huevo que no existe no hace nada", function()
			local nextState, pet, reason = Pets.hatch(Pets.newState(), 0, "trampa")
			expect(nextState).toBeNil()
			expect(pet).toBeNil()
			expect(reason).toBe("huevo")
			expect(Pets.egg("trampa")).toBeNil()
			expect(Pets.egg(42)).toBeNil()
		end)

		it("los huevos caros dan más que el Básico, y los raros más que los comunes", function()
			local bestBasic = 0
			for _, kind in Pets.kindsOf("basico") do
				bestBasic = math.max(bestBasic, kind.bonus)
			end
			for _, eggId in { "basico", "bosque", "volcan" } do
				local last = -1
				for _, kind in Pets.kindsOf(eggId) do
					expect(kind.bonus > last).toBe(true)
					expect(Pets.rarityTier(kind) > 0).toBe(true)
					last = kind.bonus
				end
			end
			expect((Pets.kind("titan") :: Pets.Kind).bonus > bestBasic).toBe(true)
			expect(Pets.rarityTier(Pets.kind("titan") :: Pets.Kind)).toBe(6)
			expect(Pets.rarityTier(Pets.kind("dragon") :: Pets.Kind)).toBe(5)
		end)

		it("un guardado antiguo cuenta todos sus huevos como Básicos", function()
			local state = Pets.sanitize({ owned = {}, equipped = {}, nextId = 1, hatched = 7 })
			expect(Pets.eggCount(state, "basico")).toBe(7)
			expect(Pets.eggPrice(state)).toBe(math.floor(Pets.EGG_PRICE * Pets.EGG_PRICE_GROWTH ^ 7))
			local again, repaired = Pets.sanitize(state)
			expect(Pets.eggCount(again, "basico")).toBe(7)
			expect(repaired).toBe(false)
		end)

		it("las mascotas nuevas se pueden equipar y cuentan en el multiplicador", function()
			local s = Pets.hatch(Pets.newState(), 0.9999, "volcan") :: Pets.State
			expect(Pets.multiplier(s)).toBe(1 + (Pets.kind("titan") :: Pets.Kind).bonus)
			expect(Pets.decodeEquipped(Pets.encodeEquipped(s))[1]).toBe("titan")
		end)
	end)
end)

return {}
