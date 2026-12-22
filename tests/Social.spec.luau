--!strict
-- Tests de Social: logros, títulos, temporada semanal y bonus de amigos.
local Test = require("./lib/Test")
local Social = require("../src/shared/Social")
local Progression = require("../src/shared/Progression")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function empty(): Social.Snapshot
	return {
		wins = 0,
		rounds = 0,
		bestStreak = 0,
		bestSeconds = 0,
		rebirths = 0,
		hatched = 0,
		bestPetTier = 0,
		eggTypes = 0,
		dailyStreak = 0,
		seasonsTop = 0,
	}
end

describe("Social: logros", function()
	it("catálogo: ids y títulos únicos, rareza conocida y premio positivo", function()
		local ids, titles = {}, {}
		local rarities = { comun = true, raro = true, epico = true, legendario = true }
		for _, a in Social.ACHIEVEMENTS do
			expect(ids[a.id]).toBeNil()
			expect(titles[a.title]).toBeNil()
			ids[a.id] = true
			titles[a.title] = true
			expect(rarities[a.rarity]).toBe(true)
			expect(a.rewardSeconds > 0).toBe(true)
			expect(#a.title <= 40).toBe(true)
			expect(Social.achievement(a.id)).toBe(a)
		end
	end)

	it("un jugador nuevo no tiene ningún logro; cada logro se puede conseguir", function()
		local state = Social.default()
		expect(#Social.newlyUnlocked(state, empty())).toBe(0)
		local maxed = {
			wins = 1000,
			rounds = 1000,
			bestStreak = 100,
			bestSeconds = 1000,
			rebirths = 100,
			hatched = 1000,
			bestPetTier = 5,
			eggTypes = 5,
			dailyStreak = 7,
			seasonsTop = 1,
		}
		expect(#Social.newlyUnlocked(state, maxed)).toBe(#Social.ACHIEVEMENTS)
	end)

	it("primera victoria: se desbloquea una sola vez", function()
		local state = Social.default()
		local s = empty()
		s.wins = 1
		local unlocked = Social.newlyUnlocked(state, s)
		expect(#unlocked).toBe(1)
		expect(unlocked[1].id).toBe("superviviente")
		expect(Social.unlock(state, "superviviente")).toBe(true)
		expect(Social.unlock(state, "superviviente")).toBe(false)
		expect(#Social.newlyUnlocked(state, s)).toBe(0)
		expect(Social.unlock(state, "no-existe")).toBe(false)
	end)

	it("premio: segundos de ingresos con un mínimo; ingresos raros no rompen nada", function()
		local a = Social.achievement("superviviente") :: Social.Achievement
		expect(Social.reward(a, 0)).toBe(Social.REWARD_MIN)
		expect(Social.reward(a, 1000)).toBe(1000 * a.rewardSeconds)
		expect(Social.reward(a, 0 / 0)).toBe(Social.REWARD_MIN)
		expect(Social.reward(a, math.huge)).toBe(Social.REWARD_MIN)
	end)

	it("título: solo uno desbloqueado; vacío lo quita", function()
		local state = Social.default()
		expect(Social.setTitle(state, "leyenda")).toBe(false)
		expect(state.title).toBeNil()
		Social.unlock(state, "leyenda")
		expect(Social.setTitle(state, "leyenda")).toBe(true)
		expect(state.title).toBe("leyenda")
		expect(Social.setTitle(state, "")).toBe(true)
		expect(state.title).toBeNil()
	end)

	it("lo guardado se limpia: sin repetidos, sin logros inventados y título válido", function()
		local clean, repaired = Social.sanitize({
			achievements = { "superviviente", "superviviente", "hack", 5, "fenix" },
			title = "leyenda",
			seasonClaimed = 2900,
			seasonsTop = 2,
		})
		expect(repaired).toBe(true)
		expect(clean.achievements).toEqual({ "superviviente", "fenix" })
		expect(clean.title).toBeNil() -- leyenda no está desbloqueado
		expect(clean.seasonClaimed).toBe(2900)
		expect(clean.seasonsTop).toBe(2)
		local fine, fineRepaired = Social.sanitize({ achievements = { "fenix" }, title = "fenix" })
		expect(fineRepaired).toBe(false)
		expect(fine.title).toBe("fenix")
		expect(Social.sanitize(nil)).toEqual(Social.default())
		local _, broken = Social.sanitize("roto")
		expect(broken).toBe(true)
	end)

	it("Progression conserva el bloque social tal cual", function()
		local progress = Progression.sanitize({ social = { achievements = { "fenix" } } })
		expect(progress.social).toEqual({ achievements = { "fenix" } })
		local _, repaired = Progression.sanitize({ social = 7 })
		expect(repaired).toBe(true)
	end)
end)

describe("Social: temporada semanal", function()
	it("la semana empieza el lunes a las 00:00 UTC", function()
		local monday = 1766361600 -- lunes 22-12-2025 00:00 UTC
		expect(Social.weekIndex(monday)).toBe(Social.weekIndex(monday + 6 * 86400 + 86399))
		expect(Social.weekIndex(monday - 1)).toBe(Social.weekIndex(monday) - 1)
		expect(Social.secondsToNextWeek(monday)).toBe(7 * 86400)
		expect(Social.secondsToNextWeek(monday + 7 * 86400 - 10)).toBe(10)
	end)

	it("premios: top 3 más grande, hasta el 10 y nada fuera", function()
		expect(Social.seasonPrizeSeconds(1)).toBe(3600)
		expect((Social.seasonPrizeSeconds(2) :: number) < 3600).toBe(true)
		expect((Social.seasonPrizeSeconds(3) :: number) < (Social.seasonPrizeSeconds(2) :: number)).toBe(true)
		expect(Social.seasonPrizeSeconds(10)).toBe(900)
		expect(Social.seasonPrizeSeconds(11)).toBeNil()
		expect(Social.seasonPrizeSeconds(0)).toBeNil()
	end)

	it("el premio de una semana se cobra una sola vez", function()
		local state = Social.default()
		expect(Social.canClaimSeason(state, 2900)).toBe(true)
		Social.claimSeason(state, 2900)
		expect(Social.canClaimSeason(state, 2900)).toBe(false)
		expect(state.seasonsTop).toBe(1)
		expect(Social.canClaimSeason(state, 2901)).toBe(true)
	end)
end)

describe("Social: amigos", function()
	it("+10 % por amigo, hasta 3 amigos", function()
		expect(Social.friendMultiplier(0)).toBe(1)
		expect(math.abs(Social.friendMultiplier(1) - 1.1) < 1e-9).toBe(true)
		expect(math.abs(Social.friendMultiplier(3) - 1.3) < 1e-9).toBe(true)
		expect(Social.friendMultiplier(10)).toBe(Social.friendMultiplier(3))
		expect(Social.friendMultiplier(-2)).toBe(1)
		expect(Social.friendMultiplier(0 / 0)).toBe(1)
	end)
end)

return {}
