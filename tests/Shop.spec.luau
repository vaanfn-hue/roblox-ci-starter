--!strict
local Test = require("./lib/Test")
local RateLimit = require("../src/server/RateLimit")
local Format = require("../src/shared/Format")
local Economy = require("../src/shared/Economy")

local describe, it, expect = Test.describe, Test.it, Test.expect

describe("RateLimit", function()
	it("permite una ráfaga hasta la capacidad y luego corta", function()
		local limiter = RateLimit.new(3, 1)
		expect(limiter:allow("p", 0)).toBe(true)
		expect(limiter:allow("p", 0)).toBe(true)
		expect(limiter:allow("p", 0)).toBe(true)
		expect(limiter:allow("p", 0)).toBe(false)
	end)

	it("recupera fichas con el tiempo", function()
		local limiter = RateLimit.new(2, 4) -- 4 por segundo
		limiter:allow("p", 0)
		limiter:allow("p", 0)
		expect(limiter:allow("p", 0.1)).toBe(false) -- solo 0.4 fichas
		expect(limiter:allow("p", 0.3)).toBe(true) -- 1.2 fichas
	end)

	it("nunca acumula más que la capacidad", function()
		local limiter = RateLimit.new(2, 10)
		limiter:allow("p", 0)
		local allowed = 0
		for _ = 1, 10 do
			if limiter:allow("p", 1000) then
				allowed += 1
			end
		end
		expect(allowed).toBe(2)
	end)

	it("cada jugador tiene su propio límite", function()
		local limiter = RateLimit.new(1, 1)
		expect(limiter:allow("a", 0)).toBe(true)
		expect(limiter:allow("a", 0)).toBe(false)
		expect(limiter:allow("b", 0)).toBe(true)
	end)

	it("un reloj que va hacia atrás no regala fichas", function()
		local limiter = RateLimit.new(1, 1)
		limiter:allow("p", 10)
		expect(limiter:allow("p", 5)).toBe(false)
	end)

	it("forget reinicia al jugador", function()
		local limiter = RateLimit.new(1, 1)
		limiter:allow("p", 0)
		limiter:forget("p")
		expect(limiter:allow("p", 0)).toBe(true)
	end)
end)

describe("Rebirth", function()
	local cost = Economy.REBIRTH_COST

	it("el progreso va de 0 a 1 y no se pasa", function()
		expect(Economy.rebirthProgress({ coins = 0, upgrades = 0, rebirths = 0 })).toBe(0)
		expect(Economy.rebirthProgress({ coins = cost / 2, upgrades = 0, rebirths = 0 })).toBe(0.5)
		expect(Economy.rebirthProgress({ coins = cost * 5, upgrades = 0, rebirths = 0 })).toBe(1)
	end)

	it("el progreso usa el coste del siguiente rebirth", function()
		local w = { coins = cost, upgrades = 0, rebirths = 1 }
		expect(Economy.rebirthProgress(w)).toBe(1 / Economy.REBIRTH_COST_GROWTH)
	end)

	it("sin dinero suficiente no hay rebirth", function()
		expect(Economy.rebirth({ coins = cost - 1, upgrades = 50, rebirths = 0 })).toBeNil()
	end)

	it("reinicia monedas y mejoras y sube el multiplicador", function()
		local w = Economy.rebirth({ coins = cost + 123, upgrades = 50, rebirths = 0 }) :: Economy.Wallet
		expect(w).toEqual({ coins = 0, upgrades = 0, rebirths = 1 })
		expect(Economy.incomeMultiplier(w)).toBe(1 + Economy.REBIRTH_BONUS)
	end)
end)

describe("Format.decimal", function()
	it("muestra decimales sin ceros sobrantes", function()
		expect(Format.decimal(1, 2)).toBe("1")
		expect(Format.decimal(1.5, 2)).toBe("1.5")
		expect(Format.decimal(2.25, 2)).toBe("2.25")
		expect(Format.decimal(1.259, 2)).toBe("1.25")
		expect(Format.decimal(0 / 0, 2)).toBe("0")
	end)
end)

describe("Format.number", function()
	local cases: { { number | string } } = {
		{ 0, "0" },
		{ 7.9, "7" },
		{ 999, "999" },
		{ 1000, "1K" },
		{ 1234, "1.23K" },
		{ 1500, "1.5K" },
		{ 12_345, "12.3K" },
		{ 123_456, "123K" },
		{ 999_999, "1M" },
		{ 2_500_000, "2.5M" },
		{ 100_000_000, "100M" },
		{ 4.7e14, "470T" },
		{ -1500, "-1.5K" },
	}
	for _, case in cases do
		it(`{case[1]} → {case[2]}`, function()
			expect(Format.number(case[1] :: number)).toBe(case[2])
		end)
	end

	it("no falla con NaN ni infinito", function()
		expect(Format.number(0 / 0)).toBe("0")
		expect(Format.number(math.huge)).toBe("∞")
	end)

	it("usa notación científica más allá del último sufijo", function()
		expect(Format.number(1e25)).toBe("1.00e+25")
	end)
end)

return {}
