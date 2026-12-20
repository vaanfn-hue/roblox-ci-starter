--!strict
local Test = require("./lib/Test")
local Economy = require("../src/shared/Economy")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function wallet(coins: number, upgrades: number?, rebirths: number?): Economy.Wallet
	return { coins = coins, upgrades = upgrades or 0, rebirths = rebirths or 0 }
end

describe("Economy", function()
	describe("upgradePrice", function()
		it("el nivel 1 cuesta el precio base", function()
			expect(Economy.upgradePrice(1)).toBe(Economy.BASE_UPGRADE_PRICE)
		end)

		it("el precio nunca baja al subir de nivel", function()
			for level = 1, 200 do
				assert(Economy.upgradePrice(level + 1) >= Economy.upgradePrice(level), `bajó en el nivel {level}`)
			end
		end)

		it("rechaza niveles no válidos", function()
			expect(function()
				Economy.upgradePrice(0)
			end).toThrow()
			expect(function()
				Economy.upgradePrice(1.5)
			end).toThrow()
		end)
	end)

	describe("ingresos", function()
		it("una cartera nueva gana el ingreso base", function()
			expect(Economy.incomePerSecond(Economy.newWallet())).toBe(Economy.BASE_INCOME)
		end)

		it("los ingresos base son la suma de lo que aporta cada mejora", function()
			for upgrades = 0, 60 do
				local sum = Economy.BASE_INCOME
				for level = 1, upgrades do
					sum += Economy.upgradeIncome(level)
				end
				local got = Economy.baseIncomePerSecond(wallet(0, upgrades))
				assert(math.abs(got - sum) < 1e-6 * sum, `con {upgrades} mejoras: {got} vs {sum}`)
			end
		end)

		it("cada rebirth multiplica los ingresos", function()
			local w = wallet(0, 4, 2)
			local base = Economy.baseIncomePerSecond(w)
			expect(Economy.incomePerSecond(w)).toBe(base * (1 + 2 * Economy.REBIRTH_BONUS))
		end)

		it("las mejoras se encarecen más rápido de lo que rinden (si no, la economía se desboca)", function()
			assert(Economy.INCOME_GROWTH < Economy.PRICE_GROWTH, "INCOME_GROWTH debe ser menor que PRICE_GROWTH")
		end)

		it("una mejora nunca rinde menos que la anterior", function()
			for level = 1, 100 do
				assert(Economy.upgradeIncome(level + 1) >= Economy.upgradeIncome(level), `bajó en el nivel {level}`)
			end
		end)
	end)

	describe("rebirthCost", function()
		it("el primer rebirth cuesta REBIRTH_COST", function()
			expect(Economy.rebirthCost(wallet(0))).toBe(Economy.REBIRTH_COST)
		end)

		it("nunca baja al acumular rebirths", function()
			for r = 0, 30 do
				assert(Economy.rebirthCost(wallet(0, 0, r + 1)) >= Economy.rebirthCost(wallet(0, 0, r)), `bajó en {r}`)
			end
		end)
	end)

	describe("earn", function()
		it("sin rebirths gana la cantidad exacta", function()
			expect(Economy.earn(wallet(0), 100)).toEqual(wallet(100))
		end)

		it("cada rebirth suma +50 %", function()
			expect(Economy.earn(wallet(0, 0, 2), 100).coins).toBe(200)
		end)

		it("no acepta cantidades negativas", function()
			expect(function()
				Economy.earn(wallet(0), -5)
			end).toThrow()
		end)
	end)

	describe("offlineEarnings", function()
		-- Valores fijos para que el test no dependa del balance actual.
		local function withOffline(rate: number, capHours: number, fn: () -> ())
			local oldRate, oldCap = Economy.OFFLINE_RATE, Economy.OFFLINE_CAP_HOURS
			Economy.OFFLINE_RATE, Economy.OFFLINE_CAP_HOURS = rate, capHours
			local ok, err = pcall(fn)
			Economy.OFFLINE_RATE, Economy.OFFLINE_CAP_HOURS = oldRate, oldCap
			if not ok then
				error(err, 0)
			end
		end

		it("paga una fracción de los ingresos base por el tiempo fuera", function()
			withOffline(0.1, 8, function()
				local w = wallet(0, 0)
				local expected = math.floor(Economy.baseIncomePerSecond(w) * 3600 * 0.1)
				expect(Economy.offlineEarnings(w, 3600).coins).toBe(expected)
			end)
		end)

		it("no acumula más allá del tope", function()
			withOffline(0.1, 8, function()
				local w = wallet(0, 10)
				expect(Economy.offlineEarnings(w, 48 * 3600)).toEqual(Economy.offlineEarnings(w, 8 * 3600))
			end)
		end)

		it("aplica el multiplicador de rebirth", function()
			withOffline(0.1, 8, function()
				local sin = Economy.offlineEarnings(wallet(0, 0, 0), 3600).coins
				local con = Economy.offlineEarnings(wallet(0, 0, 2), 3600).coins
				expect(con).toBe(math.floor(sin * (1 + 2 * Economy.REBIRTH_BONUS)))
			end)
		end)

		it("con OFFLINE_RATE = 0 no paga nada", function()
			withOffline(0, 8, function()
				expect(Economy.offlineEarnings(wallet(5, 10), 3600)).toEqual(wallet(5, 10))
			end)
		end)

		it("rechaza tiempos negativos", function()
			expect(function()
				Economy.offlineEarnings(wallet(0), -1)
			end).toThrow()
		end)
	end)

	describe("buy", function()
		it("resta el precio si hay dinero", function()
			expect(Economy.buy(wallet(50, 3), 30)).toEqual(wallet(20, 3))
		end)

		it("devuelve nil si no hay dinero", function()
			expect(Economy.buy(wallet(10), 30)).toBeNil()
		end)
	end)

	describe("buyUpgrade", function()
		it("cobra el precio de la siguiente mejora y la suma", function()
			local price = Economy.upgradePrice(3)
			expect(Economy.buyUpgrade(wallet(price, 2))).toEqual(wallet(0, 3))
		end)

		it("devuelve nil si no llega", function()
			expect(Economy.buyUpgrade(wallet(Economy.upgradePrice(1) - 1))).toBeNil()
		end)
	end)

	describe("rebirth", function()
		it("reinicia monedas y mejoras y suma un rebirth", function()
			expect(Economy.rebirth(wallet(Economy.REBIRTH_COST, 25))).toEqual(wallet(0, 0, 1))
		end)

		it("no se puede sin llegar al coste", function()
			expect(Economy.rebirth(wallet(Economy.REBIRTH_COST - 1))).toBeNil()
		end)

		it("usa el coste del rebirth actual, no el del primero", function()
			local w = wallet(0, 0, 3)
			local cost = Economy.rebirthCost(w)
			expect(Economy.rebirth(wallet(cost - 1, 0, 3))).toBeNil()
			expect(Economy.rebirth(wallet(cost, 0, 3))).toEqual(wallet(0, 0, 4))
		end)
	end)
end)

return {}
