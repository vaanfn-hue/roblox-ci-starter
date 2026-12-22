--!strict
-- Tests de SeasonPass: temporadas, niveles, premios que existen y cobro único.
local Test = require("./lib/Test")
local Pets = require("../src/shared/Pets")
local SeasonPass = require("../src/shared/SeasonPass")
local Shop = require("../src/shared/Shop")

local describe, it, expect = Test.describe, Test.it, Test.expect

local START = SeasonPass.FIRST_DAY * 86400
local LENGTH = SeasonPass.SEASON_DAYS * 86400

describe("SeasonPass: temporadas y niveles", function()
	it("la temporada cambia cada 30 días y la cuenta atrás cuadra", function()
		expect(SeasonPass.seasonOf(START)).toBe(1)
		expect(SeasonPass.seasonOf(START + LENGTH - 1)).toBe(1)
		expect(SeasonPass.seasonOf(START + LENGTH)).toBe(2)
		expect(SeasonPass.seasonOf(0)).toBe(1)
		expect(SeasonPass.secondsLeft(START)).toBe(LENGTH)
		expect(SeasonPass.secondsLeft(START + LENGTH - 1)).toBe(1)
	end)

	it("totalFor es la suma de los costes y levelOf la invierte", function()
		local total = 0
		for level = 1, SeasonPass.LEVELS do
			total += SeasonPass.cost(level)
			expect(SeasonPass.totalFor(level)).toBe(total)
			expect(SeasonPass.levelOf(total - 1)).toBe(level - 1)
			expect(SeasonPass.levelOf(total)).toBe(level)
		end
		expect(SeasonPass.levelOf(total * 10)).toBe(SeasonPass.LEVELS)
	end)

	it("se completa jugando a diario, pero no en una tarde", function()
		-- Día normal: 5 rondas, 1 victoria, 4 eliminaciones y las 3 misiones con su cofre.
		local xp = SeasonPass.XP
		local day = 5 * xp.round + xp.win + 4 * xp.kill + 3 * xp.quest + xp.chest
		local days = SeasonPass.MAX_XP / day
		expect(days > 10).toBe(true)
		expect(days < SeasonPass.SEASON_DAYS - 5).toBe(true)
	end)
end)

describe("SeasonPass: premios", function()
	it("hay uno por nivel, existen y los especiales no se pueden comprar", function()
		expect(#SeasonPass.REWARDS).toBe(SeasonPass.LEVELS)
		for _, reward in SeasonPass.REWARDS do
			expect(reward.seconds > 0).toBe(true)
			if reward.kind == "item" then
				local item = Shop.item(reward.id) :: Shop.Item
				expect(item ~= nil).toBe(true)
				expect(item.exclusive == true).toBe(reward.special == true)
				expect(item.premium).toBeNil()
			elseif reward.kind == "pet" then
				local kind = Pets.kind(reward.id :: string) :: Pets.Kind
				expect(kind ~= nil).toBe(true)
				expect(Pets.egg(kind.egg)).toBeNil()
			end
		end
	end)

	it("cada premio se cobra una vez y solo con el nivel alcanzado", function()
		local state = SeasonPass.newState(1)
		expect(SeasonPass.claim(state, 1)).toBeNil()
		expect(SeasonPass.add(state, "win", 5)).toBe(1)
		expect(SeasonPass.claim(state, 1)).toBe(SeasonPass.REWARDS[1])
		expect(SeasonPass.claim(state, 1)).toBeNil()
		expect(SeasonPass.claim(state, 2)).toBeNil()
		expect(SeasonPass.claim(state, 0.5)).toBeNil()
		expect(SeasonPass.claim(state, 0 / 0)).toBeNil()
		expect(SeasonPass.claim(state, "1")).toBeNil()
	end)

	it("la experiencia rara no cuenta y hay un tope", function()
		local state = SeasonPass.newState(1)
		expect(SeasonPass.add(state, "upgrade", 100)).toBe(0)
		expect(SeasonPass.add(state, "win", -5)).toBe(0)
		expect(SeasonPass.add(state, "win", 0 / 0)).toBe(0)
		expect(state.xp).toBe(0)
		expect(SeasonPass.add(state, "win", 1e9)).toBe(SeasonPass.LEVELS)
		expect(state.xp).toBe(SeasonPass.MAX_XP)
	end)
end)

describe("SeasonPass: datos guardados", function()
	it("la misma temporada se conserva; la siguiente empieza de cero y devuelve lo pendiente", function()
		local state = SeasonPass.newState(1)
		SeasonPass.add(state, "win", 10) -- 600: nivel 3
		SeasonPass.claim(state, 2)
		local same, none = SeasonPass.sanitize(state, 1)
		expect(same.xp).toBe(600)
		expect(same.claimed[2]).toBe(true)
		expect(#none).toBe(0)
		local fresh, pending = SeasonPass.sanitize(state, 2)
		expect(fresh.season).toBe(2)
		expect(fresh.xp).toBe(0)
		expect(pending).toEqual({ 1, 3 })
	end)

	it("premium: se cobra con el pase, tarde también, y se conserva entre temporadas", function()
		local state = SeasonPass.newState(1)
		SeasonPass.add(state, "win", 10) -- nivel 3
		expect(#SeasonPass.unclaimed(state, true)).toBe(0)
		expect(SeasonPass.claim(state, 1, true)).toBeNil()
		state.premium = true
		expect(SeasonPass.unclaimed(state, true)).toEqual({ 1, 3 })
		expect(SeasonPass.claim(state, 1, true)).toBe(SeasonPass.PREMIUM[1])
		expect(SeasonPass.claim(state, 1, true)).toBeNil()
		expect(SeasonPass.claim(state, 2, true)).toBeNil() -- ese nivel no tiene premio premium
		expect(SeasonPass.claim(state, 6, true)).toBeNil() -- sin alcanzar
		expect(state.claimed[1]).toBe(false) -- la fila gratis va aparte
		local same = SeasonPass.sanitize(state, 1)
		expect(same.premium).toBe(true)
		expect(same.premiumClaimed[1]).toBe(true)
		local fresh, _, pending = SeasonPass.sanitize(state, 2)
		expect(pending).toEqual({ 3 })
		expect(fresh.premium).toBe(true)
		expect(fresh.premiumClaimed[1]).toBe(false)
	end)

	it("premium: solo mascotas y skins exclusivas, sin nada al azar ni monedas", function()
		local count = 0
		for level, reward in SeasonPass.PREMIUM do
			count += 1
			expect(level >= 1 and level <= SeasonPass.LEVELS).toBe(true)
			if reward.kind == "pet" then
				expect((Pets.kind(reward.id :: string) :: Pets.Kind).egg).toBe("premium")
			else
				expect(reward.kind).toBe("item")
				local item = Shop.item(reward.id) :: Shop.Item
				expect(item.premium == true and item.exclusive == true and item.slot ~= nil).toBe(true)
			end
		end
		expect(count).toBe(11)
	end)

	it("los datos rotos no dan nada", function()
		for _, raw in { false, 5, {}, { season = 1, xp = 0 / 0 }, { season = 1, xp = -5, claimed = 3 } } :: { any } do
			local state, pending = SeasonPass.sanitize(raw, 1)
			expect(state.xp).toBe(0)
			expect(#state.claimed).toBe(SeasonPass.LEVELS)
			expect(#pending).toBe(0)
		end
	end)

	it("las mascotas del pase se entregan, y sin hueco no se pierden", function()
		local state, pet = Pets.grant(Pets.newState(), "zorro_estelar")
		expect((state :: Pets.State).equipped[1]).toBe((pet :: Pets.Pet).id)
		expect((state :: Pets.State).hatched).toBe(0)
		local full = Pets.newState()
		for _ = 1, Pets.MAX_OWNED do
			full = Pets.grant(full, "perro") :: Pets.State
		end
		local none, _, reason = Pets.grant(full, "zorro_estelar")
		expect(none).toBeNil()
		expect(reason).toBe("lleno")
	end)

	it("los cristales del pase no se compran, solo se entregan", function()
		local bought, reason = Shop.buy(Shop.newState(), "aurora", 1000)
		expect(bought).toBeNil()
		expect(reason).toBe("pase")
		local given = Shop.grant(Shop.newState(), "aurora", 1000) :: Shop.State
		expect(given.owned.aurora).toBe(true)
		expect(given.trail).toBe("aurora")
		local again, why = Shop.grant(given, "aurora", 1000)
		expect(again).toBeNil()
		expect(why).toBe("tienes")
	end)
end)

return {}
