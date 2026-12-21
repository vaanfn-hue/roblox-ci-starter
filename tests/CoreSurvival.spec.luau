--!strict
-- Tests del Core Survival de Torres del Caos: dificultad, resultados, señales y premios.
local Test = require("./lib/Test")
local DifficultyManager = require("../src/shared/DifficultyManager")
local RoundResults = require("../src/shared/RoundResults")
local Signal = require("../src/shared/Signal")
local TowerRound = require("../src/shared/TowerRound")
local RewardService = require("../src/server/RewardService")

local describe, it, expect = Test.describe, Test.it, Test.expect

local START, MAX = TowerRound.lavaStart(), TowerRound.lavaMax()

describe("DifficultyManager", function()
	it("los niveles empiezan en 0, van en orden y la dificultad no baja", function()
		local levels = DifficultyManager.LEVELS
		expect(levels[1].from).toBe(0)
		for i = 2, #levels do
			expect(levels[i].from > levels[i - 1].from).toBe(true)
			expect(levels[i].itemSeconds <= levels[i - 1].itemSeconds).toBe(true)
			local speed = levels[i].lavaStep / levels[i].lavaStepSeconds
			local before = levels[i - 1].lavaStep / levels[i - 1].lavaStepSeconds
			expect(speed >= before).toBe(true)
		end
	end)

	it("nivel según el segundo de la ronda", function()
		expect((DifficultyManager.levelAt(0)).name).toBe("Calma")
		local level, index = DifficultyManager.levelAt(130)
		expect(level.name).toBe("Caos")
		expect(index).toBe(3)
		expect(DifficultyManager.itemSecondsAt(170)).toBe(7)
	end)

	it("la lava no sube en calma y empieza justo al cambiar de nivel", function()
		local startsAt = DifficultyManager.lavaStartsAt() :: number
		expect(DifficultyManager.lavaHeight(0, START, MAX)).toBe(START)
		expect(DifficultyManager.lavaHeight(startsAt - 0.1, START, MAX)).toBe(START)
		expect(DifficultyManager.lavaHeight(startsAt, START, MAX) > START).toBe(true)
	end)

	it("la lava nunca baja, cada vez sube más rápido y tiene tope", function()
		local previous = START
		for t = 0, 400, 0.5 do
			local h = DifficultyManager.lavaHeight(t, START, MAX)
			expect(h >= previous).toBe(true)
			previous = h
		end
		expect(DifficultyManager.lavaHeight(1e6, START, MAX)).toBe(MAX)
	end)

	it("antes de acabar la ronda la lava ha pasado la cima: hay que construir", function()
		expect(DifficultyManager.lavaHeight(TowerRound.ROUND_SECONDS, START, MAX) > TowerRound.TOWER_TOP).toBe(true)
		-- pero queda sitio para sobrevivir construyendo hasta el límite
		expect(DifficultyManager.lavaHeight(TowerRound.ROUND_SECONDS, START, MAX) < MAX).toBe(true)
	end)
end)

describe("RoundResults", function()
	local entries = {
		{ userId = 3, name = "C", eliminatedAt = 40, reward = 10 },
		{ userId = 1, name = "A", eliminatedAt = nil, reward = 500 },
		{ userId = 4, name = "D", eliminatedAt = 40, left = true, reward = 0 },
		{ userId = 2, name = "B", eliminatedAt = 95.7, reward = 10 },
	}

	it("ordena por quién aguantó más; el que sigue en pie gana", function()
		local rows = RoundResults.rank(entries, 180)
		expect(rows[1].name).toBe("A")
		expect(rows[1].place).toBe(1)
		expect(rows[1].status).toBe("ganador")
		expect(rows[1].survived).toBe(180)
		expect(rows[2].name).toBe("B")
		expect(rows[2].survived).toBe(95)
		expect(rows[3].name).toBe("C") -- empate a 40 s: el que abandona va detrás
		expect(rows[4].name).toBe("D")
		expect(rows[4].status).toBe("abandono")
		expect(rows[3].place).toBe(rows[4].place) -- empate: mismo puesto
	end)

	it("varios supervivientes comparten el 1er puesto", function()
		local rows = RoundResults.rank({
			{ userId = 1, name = "A", reward = 1 },
			{ userId = 2, name = "B", reward = 1 },
			{ userId = 3, name = "C", eliminatedAt = 10, reward = 1 },
		}, 180)
		expect(rows[1].place).toBe(1)
		expect(rows[2].place).toBe(1)
		expect(rows[3].place).toBe(3)
	end)

	it("no modifica la lista original", function()
		RoundResults.rank(entries, 180)
		expect(entries[1].name).toBe("C")
	end)

	it("títulos y tiempos", function()
		expect(RoundResults.formatTime(125)).toBe("2:05")
		expect(RoundResults.formatTime(-3)).toBe("0:00")
		expect(RoundResults.title("ganador", { "Ana" })).toBe("¡Ana es el último en pie!")
		expect(RoundResults.title("tiempo", { "Ana", "Leo" })).toBe("¡Han sobrevivido 2!")
		expect(RoundResults.title("nadie", {})).toBe("Nadie ha sobrevivido")
	end)
end)

describe("Signal", function()
	it("avisa a los oyentes con los argumentos y se puede desconectar", function()
		local signal = Signal.new()
		local got = {}
		local connection = signal:connect(function(a, b)
			table.insert(got, `{a}-{b}`)
		end)
		signal:fire(1, 2)
		connection:disconnect()
		signal:fire(3, 4)
		expect(got).toEqual({ "1-2" })
	end)

	it("un oyente que falla no impide avisar al resto", function()
		local signal = Signal.new()
		local reached = false
		signal:connect(function()
			error("roto")
		end)
		signal:connect(function()
			reached = true
		end)
		signal:fire()
		expect(reached).toBe(true)
	end)
end)

describe("RewardService", function()
	-- Dobles: cartera en memoria, ingresos fijos y la fórmula real de TowerRound.
	local function make(loaded: { [number]: boolean })
		local coins: { [number]: number } = {}
		local service = RewardService.new({
			incomePerSecond = function(player)
				return if loaded[player.UserId] then 10 else nil
			end,
			addCoins = function(player, amount)
				coins[player.UserId] = (coins[player.UserId] or 0) + amount
				return amount
			end,
			rewardFor = TowerRound.reward,
		})
		return service, coins
	end

	it("paga el premio de ganador y el de participar según los ingresos", function()
		local service, coins = make({ [1] = true, [2] = true })
		expect(service:grant(1, { UserId = 1 }, "ganador")).toBe(10 * TowerRound.WIN_SECONDS)
		expect(service:grant(1, { UserId = 2 }, "participar")).toBe(10 * TowerRound.PLAY_SECONDS)
		expect(coins[1]).toBe(10 * TowerRound.WIN_SECONDS)
	end)

	it("nunca paga dos veces al mismo jugador en la misma ronda", function()
		local service, coins = make({ [1] = true })
		service:grant(7, { UserId = 1 }, "participar")
		expect(service:grant(7, { UserId = 1 }, "participar")).toBe(0)
		expect(service:grant(7, { UserId = 1 }, "ganador")).toBe(0)
		expect(coins[1]).toBe(10 * TowerRound.PLAY_SECONDS)
		-- en otra ronda sí cobra
		expect(service:grant(8, { UserId = 1 }, "participar")).toBe(10 * TowerRound.PLAY_SECONDS)
	end)

	it("sin datos cargados no paga ni lo apunta como cobrado", function()
		local loaded = { [1] = false }
		local service, coins = make(loaded)
		expect(service:grant(1, { UserId = 1 }, "ganador")).toBe(0)
		expect(service:hasReward(1, { UserId = 1 })).toBe(false)
		expect(coins[1]).toBeNil()
	end)

	it("el bonus de racha multiplica el premio, acotado", function()
		local service = make({ [1] = true, [2] = true, [3] = true })
		expect(service:grant(1, { UserId = 1 }, "ganador", 1.5)).toBe(math.floor(10 * TowerRound.WIN_SECONDS * 1.5))
		expect(service:grant(1, { UserId = 2 }, "ganador", 0.1)).toBe(10 * TowerRound.WIN_SECONDS)
		expect(service:grant(1, { UserId = 3 }, "ganador", 0 / 0)).toBe(10 * TowerRound.WIN_SECONDS)
	end)

	it("olvidar una ronda libera su memoria", function()
		local service = make({ [1] = true })
		service:grant(3, { UserId = 1 }, "participar")
		service:forgetRound(3)
		expect(service:hasReward(3, { UserId = 1 })).toBe(false)
	end)
end)

return {}
