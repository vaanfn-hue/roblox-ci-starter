--!strict
-- Simulación por eventos: salta de compra en compra en vez de avanzar segundo a segundo,
-- así miles de jugadores × 30 días tardan pocos segundos.
-- Incluye las ganancias offline entre sesiones (Economy.offlineEarnings) y las mascotas
-- (el Pets.luau real): huevos, equipar las mejores y su multiplicador de ingresos, y las zonas
-- (Zones.luau): se desbloquean pagando y, una vez abiertas, se juega en la mejor (no afecta a offline).

local Economy = require("../src/shared/Economy")
local Pets = require("../src/shared/Pets")
local Zones = require("../src/shared/Zones")
local Archetypes = require("./Archetypes")

local Simulate = {}

-- Si es false, los jugadores simulados no compran huevos (para comparar con y sin mascotas).
Simulate.petsEnabled = true
-- Si es false, no desbloquean zonas.
Simulate.zonesEnabled = true

export type PlayerResult = {
	firstRebirthHours: number?, -- horas de juego (no de calendario) hasta el primer rebirth
	firstRebirthDay: number?,
	upgradesAtFirstRebirth: number?,
	rebirths: number,
	playHours: number,
	longestWaitMinutes: number, -- el mayor tramo jugando sin comprar nada ni hacer rebirth (todo el horizonte)
	earlyWaitMinutes: number, -- lo mismo, pero solo hasta el 1er rebirth (o todo, si nunca llega)
	runaway: boolean?, -- la economía se desbocó (crecimiento sin control)
	eggs: number, -- huevos abiertos en todo el horizonte
	petMultiplier: number, -- multiplicador de mascotas al final
	petMultiplierAtFirstRebirth: number?,
	zoneUnlockHours: number?, -- horas de juego hasta desbloquear la primera zona
	zone2UnlockHours: number?, -- horas de juego hasta desbloquear la segunda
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

-- Cuánto sube de media el multiplicador de mascotas al abrir un huevo y equipar las mejores:
-- con un hueco libre suma el bonus entero; si no, solo lo que mejore a la peor equipada.
function Simulate.expectedEggBonus(pets: Pets.State, eggId: string?): number
	local worst = math.huge
	for _, pet in pets.owned do
		if Pets.isEquipped(pets, pet.id) then
			worst = math.min(worst, (Pets.kind(pet.kind) :: Pets.Kind).bonus)
		end
	end
	local freeSlot = #pets.equipped < Pets.MAX_EQUIPPED
	local expected = 0
	for _, entry in Pets.odds(eggId) do
		local bonus = entry.kind.bonus
		local delta = if freeSlot then bonus else math.max(0, bonus - worst)
		expected += entry.percent / 100 * delta
	end
	return expected
end

-- Con el inventario lleno, suelta la mascota no equipada de menos bonus para hacer hueco.
local function makeRoom(pets: Pets.State): Pets.State
	if #pets.owned < Pets.MAX_OWNED then
		return pets
	end
	local worstId: number?, worstBonus = nil, math.huge
	for _, pet in pets.owned do
		local bonus = (Pets.kind(pet.kind) :: Pets.Kind).bonus
		if not Pets.isEquipped(pets, pet.id) and bonus < worstBonus then
			worstId, worstBonus = pet.id, bonus
		end
	end
	if worstId == nil then
		return pets
	end
	return Pets.release(pets, worstId) or pets
end

function Simulate.player(arch: Archetypes.Archetype, horizonDays: number, rand: Rng): PlayerResult
	local wallet = Economy.newWallet()
	local pets = Pets.newState()
	-- Solo cambian al abrir un huevo: se guardan para no recalcularlos en cada evento.
	local petMultiplier = 1
	-- Ganancia media de cada huevo: solo cambia al abrir uno, así que se guarda (va mucho más rápido).
	local function eggBonuses(): { [string]: number }
		local bonuses = {}
		for _, egg in Pets.EGGS do
			bonuses[egg.id] = Simulate.expectedEggBonus(pets, egg.id)
		end
		return bonuses
	end
	local eggBonus = eggBonuses()
	local eggChoice = Pets.DEFAULT_EGG
	local zones = Zones.newState()
	local zoneMultiplier = 1 -- solo jugando: offline no estás en ninguna zona
	local efficiency = arch.efficiency[1] + (arch.efficiency[2] - arch.efficiency[1]) * rand()

	local playtime = 0
	local lastProgressAt = 0
	local longestWait = 0
	local earlyWait: number? = nil
	local result: PlayerResult = {
		rebirths = 0,
		playHours = 0,
		longestWaitMinutes = 0,
		earlyWaitMinutes = 0,
		eggs = 0,
		petMultiplier = 1,
	}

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
				wallet = Economy.offlineEarnings(wallet, math.max(0, sessionStart - lastSessionEnd), petMultiplier)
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
				local activeMultiplier = petMultiplier * zoneMultiplier
				local gainPerSecond = Economy.nextUpgradeIncome(wallet) * multiplier * activeMultiplier * efficiency
				local upgradePayback = price / gainPerSecond
				local wantsUpgrade = upgradePayback <= arch.paybackLimitSeconds

				-- Huevo: misma regla de amortización que una mejora, con la ganancia media esperada. De los
				-- huevos disponibles (los de zona piden la zona abierta) elige el que antes se amortiza.
				local baseActive = Economy.baseIncomePerSecond(wallet) * multiplier * efficiency
				local eggPrice, eggPayback = math.huge, math.huge
				for _, egg in Pets.EGGS do
					if egg.zone == nil or Zones.isUnlocked(zones, egg.zone) then
						local bonus = eggBonus[egg.id]
						local thisPrice = Pets.eggPrice(pets, egg.id)
						local gain = baseActive * zoneMultiplier * bonus
						local payback = if gain > 0 then thisPrice / gain else math.huge
						if payback < eggPayback then
							eggPrice, eggPayback, eggChoice = thisPrice, payback, egg.id
						end
					end
				end
				local wantsEgg = Simulate.petsEnabled and eggPayback <= arch.paybackLimitSeconds

				-- Zona: pago único; se compra si se amortiza como una mejora (ganancia: pasar a su bonus).
				local nextZone = if Simulate.zonesEnabled then Zones.nextLocked(zones) else nil
				local zonePrice = if nextZone then nextZone.price else math.huge
				local zoneGain = if nextZone and nextZone.bonus > zoneMultiplier
					then baseActive * petMultiplier * (nextZone.bonus - zoneMultiplier)
					else 0
				local wantsZone = zoneGain > 0 and zonePrice / zoneGain <= arch.paybackLimitSeconds

				if wallet.coins >= rebirthCost then
					-- Estrategia: rebirth en cuanto se puede pagar.
					if result.firstRebirthHours == nil then
						result.firstRebirthHours = playtime / 3600
						result.firstRebirthDay = day
						result.upgradesAtFirstRebirth = wallet.upgrades
						result.petMultiplierAtFirstRebirth = petMultiplier
						earlyWait = math.max(longestWait, playtime - lastProgressAt)
					end
					wallet = Economy.rebirth(wallet) :: Economy.Wallet
					progress()
				elseif wantsZone and wallet.coins >= zonePrice then
					-- Las zonas se conservan con el rebirth.
					local zone = nextZone :: Zones.Zone
					wallet = Economy.buy(wallet, zonePrice) :: Economy.Wallet
					zones = Zones.unlock(zones, zone.id) :: Zones.State
					zoneMultiplier = Zones.bestBonus(zones)
					if #zones.unlocked == 1 then
						result.zoneUnlockHours = playtime / 3600
					elseif #zones.unlocked == 2 then
						result.zone2UnlockHours = playtime / 3600
					end
					progress()
				elseif
					wantsEgg
					and wallet.coins >= eggPrice
					and (not wantsUpgrade or eggPayback < upgradePayback or wallet.coins < price)
				then
					-- Las mascotas no se pierden con el rebirth: abre el huevo y equipa las mejores.
					local nextPets = Pets.hatch(makeRoom(pets), rand(), eggChoice)
					if nextPets then
						wallet = Economy.buy(wallet, eggPrice) :: Economy.Wallet
						pets = Pets.equipBest(nextPets)
						petMultiplier = Pets.multiplier(pets)
						eggBonus = eggBonuses()
						result.eggs += 1
					end
					progress()
				elseif wantsUpgrade and wallet.coins >= price then
					wallet = Economy.buyUpgrade(wallet) :: Economy.Wallet
					progress()
				else
					local goal = rebirthCost
					if wantsUpgrade then
						goal = math.min(goal, price)
					end
					if wantsEgg then
						goal = math.min(goal, eggPrice)
					end
					if wantsZone then
						goal = math.min(goal, zonePrice)
					end
					local baseRate = Economy.baseIncomePerSecond(wallet) * efficiency * activeMultiplier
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
	result.petMultiplier = petMultiplier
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
	eggsP50: number,
	petMultiplierP50: number, -- multiplicador de mascotas al final del horizonte
	petMultiplierP90: number,
	petMultiplierAtFirstRebirthP50: number?,
	zoneUnlockedPct: number, -- % que desbloquea la primera zona dentro del horizonte
	zoneUnlockHoursP50: number?, -- horas de juego hasta desbloquearla
	zone2UnlockedPct: number, -- lo mismo para la segunda zona
	zone2UnlockHoursP50: number?,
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
	local eggs, petMults, petMultsAtRebirth = {}, {}, {}
	local zoneHours, zone2Hours = {}, {}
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
			table.insert(petMultsAtRebirth, r.petMultiplierAtFirstRebirth :: number)
		end
		table.insert(rebirths, r.rebirths)
		table.insert(play, r.playHours)
		table.insert(waits, r.longestWaitMinutes)
		table.insert(earlyWaits, r.earlyWaitMinutes)
		table.insert(eggs, r.eggs)
		table.insert(petMults, r.petMultiplier)
		if r.zoneUnlockHours then
			table.insert(zoneHours, r.zoneUnlockHours)
		end
		if r.zone2UnlockHours then
			table.insert(zone2Hours, r.zone2UnlockHours)
		end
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
		eggsP50 = percentile(eggs, 0.5) :: number,
		petMultiplierP50 = percentile(petMults, 0.5) :: number,
		petMultiplierP90 = percentile(petMults, 0.9) :: number,
		petMultiplierAtFirstRebirthP50 = percentile(petMultsAtRebirth, 0.5),
		zoneUnlockedPct = #zoneHours / players * 100,
		zoneUnlockHoursP50 = percentile(zoneHours, 0.5),
		zone2UnlockedPct = #zone2Hours / players * 100,
		zone2UnlockHoursP50 = percentile(zone2Hours, 0.5),
	}
end

return Simulate
