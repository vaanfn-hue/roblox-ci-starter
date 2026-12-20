--!strict
-- Simulación por eventos: salta de compra en compra en vez de avanzar segundo a segundo,
-- así miles de jugadores × 30 días tardan pocos segundos.
-- Incluye las ganancias offline entre sesiones (Economy.offlineEarnings).

local Economy = require("../src/shared/Economy")
local Archetypes = require("./Archetypes")

local Simulate = {}

export type PlayerResult = {
	firstRebirthHours: number?, -- horas de juego (no de calendario) hasta el primer rebirth
	firstRebirthDay: number?,
	upgradesAtFirstRebirth: number?,
	rebirths: number,
	playHours: number,
	longestWaitMinutes: number, -- el mayor tramo jugando sin comprar nada ni hacer rebirth (todo el horizonte)
	earlyWaitMinutes: number, -- lo mismo, pero solo hasta el 1er rebirth (o todo, si nunca llega)
	runaway: boolean?, -- la economía se desbocó (crecimiento sin control)
}

-- Generador pseudoaleatorio con semilla propia (LCG de 32 bits): resultados reproducibles.
export type Rng = () -> number
function Simulate.rng(seed: number): Rng
	local state = seed % 4294967296
	return function()
		state = (state * 1664525 + 1013904223) % 4294967296
		return state / 4294967296
	end
end

function Simulate.player(arch: Archetypes.Archetype, horizonDays: number, rand: Rng): PlayerResult
	local wallet = Economy.newWallet()
	local efficiency = arch.efficiency[1] + (arch.efficiency[2] - arch.efficiency[1]) * rand()

	local playtime = 0
	local lastProgressAt = 0
	local longestWait = 0
	local earlyWait: number? = nil
	local result: PlayerResult = { rebirths = 0, playHours = 0, longestWaitMinutes = 0, earlyWaitMinutes = 0 }

	local function progress()
		longestWait = math.max(longestWait, playtime - lastProgressAt)
		lastProgressAt = playtime
	end

	-- Las sesiones se reparten por igual a lo largo del día (tiempo de calendario, en segundos).
	local sessionSpacing = 86400 / arch.sessionsPerDay
	local lastSessionEnd: number? = nil

	for day = 1, horizonDays do
		if result.runaway then
			break
		end
		for session = 1, arch.sessionsPerDay do
			if result.runaway then
				break
			end
			local remaining = arch.sessionMinutes * 60 * (0.5 + rand())
			local sessionStart = (day - 1) * 86400 + (session - 1) * sessionSpacing

			-- Al volver, cobra las ganancias offline del tiempo que estuvo fuera.
			if lastSessionEnd then
				wallet = Economy.offlineEarnings(wallet, math.max(0, sessionStart - lastSessionEnd))
			end
			lastSessionEnd = sessionStart + remaining

			local events = 0
			while remaining > 0 do
				-- Freno de seguridad: una economía desbocada (números que crecen sin control
				-- hasta `inf`) no debe colgar la simulación; se marca y se corta la sesión.
				events += 1
				if events > 5000 or wallet.coins ~= wallet.coins or wallet.coins == math.huge then
					result.runaway = true
					break
				end
				local multiplier = Economy.incomeMultiplier(wallet)
				local price = Economy.nextUpgradePrice(wallet)
				local rebirthCost = Economy.rebirthCost(wallet)
				local gainPerSecond = Economy.nextUpgradeIncome(wallet) * multiplier * efficiency
				local wantsUpgrade = price / gainPerSecond <= arch.paybackLimitSeconds

				if wallet.coins >= rebirthCost then
					-- Estrategia: rebirth en cuanto se puede pagar.
					if result.firstRebirthHours == nil then
						result.firstRebirthHours = playtime / 3600
						result.firstRebirthDay = day
						result.upgradesAtFirstRebirth = wallet.upgrades
						earlyWait = math.max(longestWait, playtime - lastProgressAt)
					end
					wallet = Economy.rebirth(wallet) :: Economy.Wallet
					progress()
				elseif wantsUpgrade and wallet.coins >= price then
					wallet = Economy.buyUpgrade(wallet) :: Economy.Wallet
					progress()
				else
					local goal = if wantsUpgrade then math.min(price, rebirthCost) else rebirthCost
					local baseRate = Economy.baseIncomePerSecond(wallet) * efficiency
					-- +1 s de margen para que el redondeo hacia abajo de earn() nunca se quede corto
					local needed = (goal - wallet.coins) / (baseRate * multiplier) + 1
					local step = math.min(needed, remaining)
					wallet = Economy.earn(wallet, baseRate * step)
					playtime += step
					remaining -= step
				end
			end
		end
	end

	-- Si al final lleva mucho rato atascado, eso también es un muro.
	longestWait = math.max(longestWait, playtime - lastProgressAt)

	result.rebirths = wallet.rebirths
	result.playHours = playtime / 3600
	result.longestWaitMinutes = longestWait / 60
	result.earlyWaitMinutes = (earlyWait or longestWait) / 60
	return result
end

export type Summary = {
	archetype: string,
	players: number,
	rebirthPct: number, -- % que hace al menos un rebirth dentro del horizonte
	firstRebirthHours: { p10: number?, p50: number?, p90: number? },
	firstRebirthDayP50: number?,
	upgradesAtFirstRebirthP50: number?,
	rebirthsP50: number,
	playHoursP50: number,
	longestWaitMinutesP50: number,
	longestWaitMinutesP90: number,
	earlyWaitMinutesP50: number,
	runawayPct: number, -- % de jugadores cuya economía se desbocó
}

local function percentile(values: { number }, p: number): number?
	if #values == 0 then
		return nil
	end
	table.sort(values)
	local index = math.clamp(math.ceil(#values * p), 1, #values)
	return values[index]
end

function Simulate.archetype(arch: Archetypes.Archetype, players: number, horizonDays: number, seed: number): Summary
	local rand = Simulate.rng(seed)
	local firstHours, firstDays, upgrades, rebirths, play, waits, earlyWaits = {}, {}, {}, {}, {}, {}, {}
	local runaways = 0

	for _ = 1, players do
		local r = Simulate.player(arch, horizonDays, rand)
		if r.runaway then
			runaways += 1
		end
		if r.firstRebirthHours then
			table.insert(firstHours, r.firstRebirthHours)
			table.insert(firstDays, r.firstRebirthDay :: number)
			table.insert(upgrades, r.upgradesAtFirstRebirth :: number)
		end
		table.insert(rebirths, r.rebirths)
		table.insert(play, r.playHours)
		table.insert(waits, r.longestWaitMinutes)
		table.insert(earlyWaits, r.earlyWaitMinutes)
	end

	return {
		archetype = arch.name,
		players = players,
		rebirthPct = #firstHours / players * 100,
		firstRebirthHours = {
			p10 = percentile(firstHours, 0.1),
			p50 = percentile(firstHours, 0.5),
			p90 = percentile(firstHours, 0.9),
		},
		firstRebirthDayP50 = percentile(firstDays, 0.5),
		upgradesAtFirstRebirthP50 = percentile(upgrades, 0.5),
		rebirthsP50 = percentile(rebirths, 0.5) :: number,
		playHoursP50 = percentile(play, 0.5) :: number,
		longestWaitMinutesP50 = percentile(waits, 0.5) :: number,
		longestWaitMinutesP90 = percentile(waits, 0.9) :: number,
		earlyWaitMinutesP50 = percentile(earlyWaits, 0.5) :: number,
		runawayPct = runaways / players * 100,
	}
end

return Simulate
