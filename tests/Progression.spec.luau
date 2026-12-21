--!strict
-- Tests de progresión: estadísticas de Torres del Caos, rachas, recompensa diaria y guardado (v4).
local Test = require("./lib/Test")
local Progression = require("../src/shared/Progression")
local SaveData = require("../src/server/SaveData")

local describe, it, expect = Test.describe, Test.it, Test.expect

local DAY = Progression.SECONDS_PER_DAY
local NOW = 20000 * DAY + 3600 -- un día cualquiera, a la 1:00 UTC

describe("Progression: rondas y rachas", function()
	it("ganar suma victoria y racha; perder la pone a 0 pero guarda la mejor", function()
		local stats = Progression.default().tower
		local s, prev = Progression.beginRound(stats)
		local summary
		s, summary = Progression.finishRound(s, prev, true, 180)
		expect(s.rounds).toBe(1)
		expect(s.wins).toBe(1)
		expect(summary.streak).toBe(1)
		s, prev = Progression.beginRound(s)
		s, summary = Progression.finishRound(s, prev, true, 180)
		expect(summary.streak).toBe(2)
		expect(s.bestStreak).toBe(2)
		s, prev = Progression.beginRound(s)
		s, summary = Progression.finishRound(s, prev, false, 40)
		expect(s.streak).toBe(0)
		expect(s.bestStreak).toBe(2)
		expect(summary.won).toBe(false)
		expect(s.rounds).toBe(3)
	end)

	it("salir a mitad de ronda pierde la racha: beginRound la pone a 0 en lo que se guarda", function()
		local stats = { rounds = 5, wins = 4, bestSeconds = 180, streak = 3, bestStreak = 3 }
		local during, previous = Progression.beginRound(stats)
		expect(during.streak).toBe(0) -- si el jugador se va aquí, esto es lo que queda guardado
		expect(previous).toBe(3)
		expect(stats.streak).toBe(3) -- no modifica la tabla original
	end)

	it("récord de tiempo solo si lo supera", function()
		local stats = { rounds = 1, wins = 0, bestSeconds = 90, streak = 0, bestStreak = 0 }
		local _, summary = Progression.finishRound(stats, 0, false, 60.9)
		expect(summary.newRecord).toBe(false)
		expect(summary.bestSeconds).toBe(90)
		local s2, summary2 = Progression.finishRound(stats, 0, false, 120.4)
		expect(summary2.newRecord).toBe(true)
		expect(s2.bestSeconds).toBe(120)
	end)

	it("bonus de racha: x1, x1.25, x1.5… con tope x2; sin bonus al perder", function()
		expect(Progression.streakBonus(0)).toBe(1)
		expect(Progression.streakBonus(1)).toBe(1)
		expect(Progression.streakBonus(2)).toBe(1.25)
		expect(Progression.streakBonus(3)).toBe(1.5)
		expect(Progression.streakBonus(50)).toBe(Progression.STREAK_BONUS_MAX)
		local _, summary = Progression.finishRound(Progression.default().tower, 4, false, 10)
		expect(summary.bonus).toBe(1)
	end)
end)

describe("Progression: recompensa diaria", function()
	it("la primera vez es el día 1; el mismo día no se repite", function()
		local daily, day = Progression.claimDaily(Progression.default().daily, NOW)
		expect(day).toBe(1)
		local again, day2 = Progression.claimDaily(daily, NOW + 3600 * 20)
		expect(day2).toBeNil()
		expect(again).toEqual(daily)
	end)

	it("días seguidos suben la racha hasta 7 y vuelve a empezar", function()
		local daily = Progression.default().daily
		local days = {}
		for i = 0, 8 do
			local day
			daily, day = Progression.claimDaily(daily, NOW + i * DAY)
			table.insert(days, day)
		end
		expect(days).toEqual({ 1, 2, 3, 4, 5, 6, 7, 1, 2 })
	end)

	it("saltarse un día reinicia la racha; un reloj hacia atrás no paga", function()
		local daily = Progression.claimDaily(Progression.default().daily, NOW)
		daily = Progression.claimDaily(daily, NOW + DAY)
		local _, day = Progression.claimDaily(daily, NOW + 3 * DAY)
		expect(day).toBe(1)
		local _, back = Progression.claimDaily(daily, NOW - 2 * DAY)
		expect(back).toBeNil()
	end)

	it("la recompensa crece con el día y con los ingresos, con mínimo", function()
		expect(Progression.dailyReward(0, 1)).toBe(Progression.DAILY_MIN)
		expect(Progression.dailyReward(10, 1)).toBe(600)
		expect(Progression.dailyReward(10, 7)).toBe(6000)
		expect(Progression.dailyReward(10, 99)).toBe(6000)
		expect(Progression.dailyReward(0 / 0, 3)).toBe(Progression.DAILY_MIN)
	end)
end)

describe("Progression: datos guardados", function()
	it("sin datos: progreso vacío y sin reparar", function()
		local progress, repaired = Progression.sanitize(nil)
		expect(progress).toEqual(Progression.default())
		expect(repaired).toBe(false)
	end)

	it("valores corruptos o imposibles se reparan", function()
		local progress, repaired = Progression.sanitize({
			tower = { rounds = 3, wins = 10, bestSeconds = -5, streak = 0 / 0, bestStreak = 2 },
			daily = { lastDay = "ayer", streak = 99 },
		})
		expect(repaired).toBe(true)
		expect(progress.tower.wins).toBe(3)
		expect(progress.tower.bestSeconds).toBe(0)
		expect(progress.tower.streak).toBe(0)
		expect(progress.daily.lastDay).toBe(-1)
		expect(progress.daily.streak).toBe(#Progression.DAILY_SECONDS)
		local _, broken = Progression.sanitize("hola")
		expect(broken).toBe(true)
	end)

	it("SaveData (v4 en adelante) guarda el progreso y migra v3 sin perder nada", function()
		expect(SaveData.VERSION >= 4).toBe(true)
		local v3 = {
			version = 3,
			wallet = { coins = 10, upgrades = 2, rebirths = 1 },
			pets = { owned = {} },
			zones = { unlocked = { "bosque" } },
			lastSeen = 5,
		}
		local data, status = SaveData.sanitize(v3)
		expect(status).toBe("migrated")
		local loaded = data :: SaveData.Data
		expect(loaded.zones).toEqual(v3.zones)
		expect(loaded.pets).toEqual(v3.pets)
		expect(loaded.progress).toBeNil()

		loaded.progress = Progression.default()
		local stored = SaveData.commit({ _lock = { id = "a", at = 0 } }, "a", 100, loaded, true)
		local again = SaveData.sanitize(stored) :: SaveData.Data
		expect(again.progress).toEqual(Progression.default())
		local _, bad =
			SaveData.sanitize({ version = 4, wallet = { coins = 0, upgrades = 0, rebirths = 0 }, progress = 3 })
		expect(bad).toBe("repaired")
	end)
end)

describe("Progression: paso del tutorial", function()
	it("se conserva si es válido, se repara si no, y falta en los datos antiguos", function()
		local old = Progression.sanitize({ tower = {}, daily = {} })
		expect(old.tutorial).toBeNil()
		local kept, repaired = Progression.sanitize({ tutorial = 3 })
		expect(kept.tutorial).toBe(3)
		expect(repaired).toBe(false)
		local bad, badRepaired = Progression.sanitize({ tutorial = "x" })
		expect(bad.tutorial).toBeNil()
		expect(badRepaired).toBe(true)
	end)
end)

return {}
