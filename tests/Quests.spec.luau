--!strict
-- Tests de Quests: misiones diarias, progreso, premios una sola vez y racha del cofre.
local Test = require("./lib/Test")
local Quests = require("../src/shared/Quests")

local describe, it, expect = Test.describe, Test.it, Test.expect

local function indexOfKind(state: Quests.State, kind: string): number?
	for i, id in state.ids do
		local quest = Quests.quest(id)
		if quest and quest.kind == kind then
			return i
		end
	end
	return nil
end

describe("Quests: misiones del día", function()
	it("catálogo: ids únicos, objetivos y premios positivos", function()
		local ids = {}
		for _, quest in Quests.POOL do
			expect(ids[quest.id]).toBeNil()
			ids[quest.id] = true
			expect(quest.target > 0).toBe(true)
			expect(quest.rewardSeconds > 0).toBe(true)
			expect(Quests.quest(quest.id)).toBe(quest)
		end
	end)

	it("cada día da 3 misiones de tipos distintos, siempre las mismas para ese día", function()
		local seen = {}
		for day = 20000, 20060 do
			local ids = Quests.forDay(day)
			expect(#ids).toBe(Quests.PER_DAY)
			local kinds = {}
			for _, id in ids do
				local quest = Quests.quest(id) :: Quests.Quest
				expect(kinds[quest.kind]).toBeNil()
				kinds[quest.kind] = true
			end
			expect(table.concat(Quests.forDay(day), ",")).toBe(table.concat(ids, ","))
			seen[table.concat(ids, ",")] = true
		end
		local variety = 0
		for _ in seen do
			variety += 1
		end
		expect(variety > 10).toBe(true)
	end)

	it("sanitize: datos rotos o de otro día dan misiones nuevas sin perder la racha", function()
		local state = Quests.sanitize(nil, 100)
		expect(state.day).toBe(100)
		expect(state.streak).toBe(0)
		local raw = { day = 99, ids = {}, progress = {}, claimed = {}, streak = 4, lastFull = 99 }
		local old, repaired = Quests.sanitize(raw, 100)
		expect(repaired).toBe(false)
		expect(old.streak).toBe(4)
		expect(old.lastFull).toBe(99)
		expect(old.progress[1]).toBe(0)
		local _, bad = Quests.sanitize({ day = 100, streak = -3, lastFull = "x" }, 100)
		expect(bad).toBe(true)
	end)

	it("sanitize: mismo día conserva el progreso y no deja cobrar lo incompleto", function()
		local state = Quests.sanitize(nil, 300)
		state.progress[1] = 1
		state.claimed[2] = true -- cobrada sin completar: se quita
		local again = Quests.sanitize(state, 300)
		expect(again.progress[1]).toBe(1)
		expect(again.claimed[2]).toBe(false)
	end)
end)

describe("Quests: progreso y premios", function()
	it("suma solo a su tipo, avisa una vez al completar y cobra una sola vez", function()
		local day = 0
		local state, index
		repeat
			day += 1
			state = Quests.sanitize(nil, day)
			index = indexOfKind(state, "round")
		until index ~= nil
		local quest = Quests.quest(state.ids[index :: number]) :: Quests.Quest
		expect(#Quests.add(state, "nada", 5)).toBe(0)
		expect(#Quests.add(state, "round", -1)).toBe(0)
		local done = {}
		for _ = 1, quest.target + 2 do
			for _, i in Quests.add(state, "round", 1) do
				table.insert(done, i)
			end
		end
		expect(#done).toBe(1)
		expect(state.progress[index :: number]).toBe(quest.target)
		expect(Quests.claim(state, index :: number)).toBe(true)
		expect(Quests.claim(state, index :: number)).toBe(false)
		expect(#Quests.add(state, "round", 1)).toBe(0)
	end)

	it("cofre: solo con las 3, una vez al día y la racha sube si es el día siguiente", function()
		local function completeAll(state: Quests.State)
			for i, id in state.ids do
				local quest = Quests.quest(id) :: Quests.Quest
				Quests.add(state, quest.kind, quest.target)
				Quests.claim(state, i)
			end
		end
		local state = Quests.sanitize(nil, 500)
		expect(Quests.claimChest(state)).toBeNil()
		completeAll(state)
		expect(Quests.claimChest(state)).toBe(1)
		expect(Quests.claimChest(state)).toBeNil()
		state = Quests.sanitize(state, 501)
		completeAll(state)
		expect(Quests.claimChest(state)).toBe(2)
		state = Quests.sanitize(state, 503) -- se saltó un día
		completeAll(state)
		expect(Quests.claimChest(state)).toBe(1)
	end)

	it("premios: mínimo para quien empieza y cofre que crece con la racha hasta un tope", function()
		expect(Quests.reward(300, 0)).toBe(Quests.REWARD_MIN)
		expect(Quests.reward(300, 0 / 0)).toBe(Quests.REWARD_MIN)
		expect(Quests.reward(300, 1000)).toBe(300000)
		expect(Quests.chestSeconds(1)).toBe(Quests.CHEST_SECONDS)
		expect(Quests.chestSeconds(3) > Quests.chestSeconds(2)).toBe(true)
		expect(Quests.chestSeconds(100)).toBe(Quests.chestSeconds(Quests.CHEST_STREAK_MAX))
	end)

	it("cuenta atrás hasta el día siguiente", function()
		expect(Quests.secondsToNextDay(86400 * 10)).toBe(86400)
		expect(Quests.secondsToNextDay(86400 * 10 + 86399)).toBe(1)
	end)
end)

return {}
