--!strict
-- Tests de las compras con Robux: catálogo, monedas de cada producto, pase x2 y recibos.
local Test = require("./lib/Test")
local Monetization = require("../src/shared/Monetization")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("Monetization", function()
	it("catálogo: claves únicas, ids sin repetir y nada aleatorio", function()
		local keys, ids = {}, {}
		for _, list in { Monetization.PASSES, Monetization.PRODUCTS } :: { { any } } do
			for _, item in list do
				expect(keys[item.key]).toBeNil()
				keys[item.key] = true
				expect(type(item.id) == "number" and item.id >= 0).toBe(true)
				if item.id > 0 then
					expect(ids[item.id]).toBeNil()
					ids[item.id] = true
				end
				expect(#item.name > 0 and #item.description > 0 and #item.icon > 0).toBe(true)
			end
		end
		for _, product in Monetization.PRODUCTS do
			expect(product.minutes > 0 and product.minCoins > 0).toBe(true)
		end
	end)

	it("sin id (0) no se vende ni se encuentra", function()
		local saved = Monetization.PRODUCTS[1].id
		Monetization.PRODUCTS[1].id = 0
		local _, products = Monetization.forSale()
		for _, product in products do
			expect(product.key ~= Monetization.PRODUCTS[1].key).toBe(true)
		end
		expect(Monetization.productById(0)).toBeNil()
		Monetization.PRODUCTS[1].id = 123456
		local _, withId = Monetization.forSale()
		expect(table.find(withId, Monetization.PRODUCTS[1]) ~= nil).toBe(true)
		expect(Monetization.productById(123456)).toBe(Monetization.PRODUCTS[1])
		Monetization.PRODUCTS[1].id = saved
	end)

	it("cada producto da minutos de ingresos, con un mínimo para quien empieza", function()
		local bolsa = Monetization.PRODUCTS[1]
		expect(Monetization.coinsFor(bolsa, 0)).toBe(bolsa.minCoins)
		expect(Monetization.coinsFor(bolsa, 1000)).toBe(1000 * 60 * bolsa.minutes)
		expect(Monetization.coinsFor(bolsa, 0 / 0)).toBe(bolsa.minCoins) -- NaN: no peta
		expect(Monetization.coinsFor(bolsa, math.huge)).toBe(bolsa.minCoins)
		expect(Monetization.coinsFor(bolsa, -5)).toBe(bolsa.minCoins)
	end)

	it("el pase Monedas x2 dobla los ingresos; los demás no", function()
		expect(Monetization.incomeMultiplier({})).toBe(1)
		expect(Monetization.incomeMultiplier({ dorados = true })).toBe(1)
		expect(Monetization.incomeMultiplier({ x2 = true })).toBe(Monetization.X2_MULTIPLIER)
		expect(Monetization.pass("x2") ~= nil and Monetization.pass("dorados") ~= nil).toBe(true)
		expect(Monetization.pass("premium") ~= nil).toBe(true)
	end)

	it("un recibo ya entregado no se vuelve a dar", function()
		local ledger = Monetization.newLedger()
		expect(Monetization.hasReceipt(ledger, "abc")).toBe(false)
		Monetization.addReceipt(ledger, "abc")
		Monetization.addReceipt(ledger, "abc")
		expect(#ledger.receipts).toBe(1)
		expect(Monetization.hasReceipt(ledger, "abc")).toBe(true)
	end)

	it("recuerda los últimos MAX_RECEIPTS recibos y olvida los más antiguos", function()
		local ledger = Monetization.newLedger()
		for i = 1, Monetization.MAX_RECEIPTS + 5 do
			Monetization.addReceipt(ledger, `r{i}`)
		end
		expect(#ledger.receipts).toBe(Monetization.MAX_RECEIPTS)
		expect(Monetization.hasReceipt(ledger, "r1")).toBe(false)
		expect(Monetization.hasReceipt(ledger, `r{Monetization.MAX_RECEIPTS + 5}`)).toBe(true)
	end)

	it("los recibos guardados se limpian al cargar sin perder los válidos", function()
		expect(Monetization.sanitizeLedger(nil)).toEqual({ receipts = {} })
		expect(Monetization.sanitizeLedger("roto")).toEqual({ receipts = {} })
		local clean = Monetization.sanitizeLedger({ receipts = { "a", 5, "", "b", false } })
		expect(clean).toEqual({ receipts = { "a", "b" } })
	end)
end)

return {}
