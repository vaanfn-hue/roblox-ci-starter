--!strict
-- Tests de Shop: precios, compras, pociones que se alargan y caducan, cristales y datos guardados.
local Test = require("./lib/Test")
local Shop = require("../src/shared/Shop")

local describe, it, expect = Test.describe, Test.it, Test.expect

local NOW = 1_000_000

describe("Shop: catálogo y precios", function()
	it("cada tienda tiene objetos y cada objeto es poción o cristal", function()
		expect(#Shop.list("pociones") >= 2).toBe(true)
		expect(#Shop.list("cristales") >= 3).toBe(true)
		for _, item in Shop.ITEMS do
			expect((item.effect ~= nil) ~= (item.slot ~= nil)).toBe(true)
			expect(Shop.item(item.id)).toBe(item)
		end
		expect(Shop.item("nada")).toBeNil()
		expect(Shop.item(5)).toBeNil()
	end)

	it("el precio son segundos de ingresos, con un mínimo", function()
		local potion = Shop.item("monedas") :: Shop.Item
		expect(Shop.price(potion, 1000)).toBe(300 * 1000)
		expect(Shop.price(potion, 0)).toBe(Shop.MIN_PRICE)
		expect(Shop.price(potion, 0 / 0)).toBe(Shop.MIN_PRICE)
	end)
end)

describe("Shop: pociones", function()
	it("comprar activa 10 min y otra igual alarga, hasta el tope", function()
		local state = Shop.newState()
		state = Shop.buy(state, "monedas", NOW) :: Shop.State
		expect(Shop.secondsLeft(state, "monedas", NOW)).toBe(600)
		state = Shop.buy(state, "monedas", NOW + 100) :: Shop.State
		expect(Shop.secondsLeft(state, "monedas", NOW + 100)).toBe(1100)
		for _ = 1, 10 do
			state = Shop.buy(state, "monedas", NOW) or state
		end
		expect(Shop.secondsLeft(state, "monedas", NOW)).toBe(Shop.MAX_POTION_MINUTES * 60)
		local again, reason = Shop.buy(state, "monedas", NOW)
		expect(again).toBeNil()
		expect(reason).toBe("lleno")
	end)

	it("efectos: x2 monedas y suerte solo mientras duran", function()
		local state = Shop.buy(Shop.newState(), "monedas", NOW) :: Shop.State
		expect(Shop.coinMultiplier(state, NOW + 10)).toBe(2)
		expect(Shop.hasEffect(state, "luck", NOW)).toBe(false)
		expect(Shop.coinMultiplier(state, NOW + 601)).toBe(1)
		expect(Shop.luckyRoll(0.2, 0.9)).toBe(0.9)
	end)

	it("caducan y se avisa de cuáles", function()
		local state = Shop.buy(Shop.newState(), "suerte", NOW) :: Shop.State
		local kept, ended = Shop.expire(state, NOW + 10)
		expect(#ended).toBe(0)
		kept, ended = Shop.expire(kept, NOW + 600)
		expect(ended[1]).toBe("suerte")
		expect(kept.potions.suerte).toBeNil()
	end)
end)

describe("Shop: cristales", function()
	it("se compran una vez, se equipan solos y se pueden quitar", function()
		local state = Shop.buy(Shop.newState(), "cristal", NOW) :: Shop.State
		expect(state.owned.cristal).toBe(true)
		expect(state.skin).toBe("cristal")
		local again, reason = Shop.buy(state, "cristal", NOW)
		expect(again).toBeNil()
		expect(reason).toBe("tienes")
		state = Shop.equip(state, nil, "skin") :: Shop.State
		expect(state.skin).toBeNil()
		state = Shop.equip(state, "cristal") :: Shop.State
		expect(state.skin).toBe("cristal")
		state = Shop.buy(state, "sombra", NOW) :: Shop.State
		expect(state.tool).toBe("sombra")
		expect(state.skin).toBe("cristal")
		expect((Shop.sanitize(state, NOW)).tool).toBe("sombra")
		state = Shop.equip(state, nil, "tool") :: Shop.State
		expect(state.tool).toBeNil()
		local premium, needsPass = Shop.buy(state, "imperial", NOW)
		expect(premium).toBeNil()
		expect(needsPass).toBe("premium")
		local _, notOwned = Shop.equip(state, "brasas")
		expect(notOwned).toBe("no_tienes")
	end)
end)

describe("Shop: oferta del día y rareza", function()
	it("cada objeto tiene rareza y la oferta es un objeto real que cambia cada día", function()
		local rarities = { comun = true, raro = true, epico = true, legendario = true }
		for _, item in Shop.ITEMS do
			expect(rarities[item.rarity]).toBe(true)
		end
		local today = Shop.dailyDeal(NOW)
		expect(Shop.item(today) ~= nil).toBe(true)
		expect(Shop.dailyDeal(NOW + 10)).toBe(today)
		local seen = {}
		for day = 0, #Shop.FOR_SALE - 1 do
			seen[Shop.dailyDeal(day * Shop.SECONDS_PER_DAY + 5)] = true
		end
		local count = 0
		for _ in seen do
			count += 1
		end
		expect(count).toBe(#Shop.FOR_SALE)
	end)

	it("la oferta rebaja el precio", function()
		local item = Shop.item("neon") :: Shop.Item
		expect(Shop.price(item, 100, true)).toBe(math.floor(item.priceSeconds * 0.7 * 100))
	end)

	it("ninguna poción cambia la torre", function()
		for _, item in Shop.list("pociones") do
			expect(item.effect == "coins" or item.effect == "luck").toBe(true)
		end
	end)
end)

describe("Shop: datos guardados", function()
	it("sin datos, vacío; con basura, se repara", function()
		local state, repaired = Shop.sanitize(nil, NOW)
		expect(repaired).toBe(false)
		expect(next(state.owned)).toBeNil()
		state, repaired = Shop.sanitize({
			owned = { cristal = true, nada = true, monedas = true },
			skin = "fuego", -- no lo tiene
			trail = "arcoiris",
			potions = { monedas = NOW + 999999, suerte = NOW - 5, nada = NOW + 9, velocidad = NOW + 100 },
		}, NOW)
		expect(repaired).toBe(true)
		expect(state.owned.cristal).toBe(true)
		expect(state.owned.nada).toBeNil()
		expect(state.owned.monedas).toBeNil()
		expect(state.skin).toBeNil()
		expect(state.trail).toBeNil()
		expect(state.potions.monedas).toBe(NOW + Shop.MAX_POTION_MINUTES * 60)
		expect(state.potions.suerte).toBeNil()
		expect(state.potions.velocidad).toBeNil() -- ya no existe
		local _, bad = Shop.sanitize("hola", NOW)
		expect(bad).toBe(true)
	end)
end)

return {}
