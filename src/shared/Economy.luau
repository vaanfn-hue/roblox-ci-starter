--!strict
-- Lógica pura de la economía: sin servicios de Roblox, así se puede testear y simular con Lune.

local Economy = {}

export type Wallet = {
	coins: number,
	upgrades: number,
	rebirths: number,
}

-- Ingresos al 70 % (antes 1 y 1): las monedas cuestan más de conseguir mientras juegas. Para que los
-- casuales no se atasquen antes del 1er rebirth, a cambio se gana más desconectado (50 %, hasta 12 h).
Economy.BASE_INCOME = 0.7 -- monedas/s sin mejoras
Economy.INCOME_PER_UPGRADE = 0.7 -- monedas/s que da la 1ª mejora
-- Valores elegidos con `lune run sim/sweep.luau`; comprueba cualquier cambio con `lune run sim/run.luau`.
Economy.INCOME_GROWTH = 1.04 -- cada mejora rinde x esto más que la anterior (debe ser < PRICE_GROWTH)
Economy.BASE_UPGRADE_PRICE = 10
Economy.PRICE_GROWTH = 1.06
Economy.REBIRTH_COST = 100_000_000 -- coste del 1er rebirth
Economy.REBIRTH_COST_GROWTH = 3 -- cada rebirth cuesta x esto más que el anterior
Economy.REBIRTH_BONUS = 0.5 -- +50 % de ingresos por cada rebirth
Economy.OFFLINE_RATE = 0.5 -- fracción de los ingresos que se gana desconectado (0 = desactivado)
Economy.OFFLINE_CAP_HOURS = 12 -- como mucho se acumulan estas horas desconectado

function Economy.newWallet(): Wallet
	return { coins = 0, upgrades = 0, rebirths = 0 }
end

-- Precio de la mejora número `level` (empieza en 1).
function Economy.upgradePrice(level: number): number
	assert(level >= 1 and level % 1 == 0, "level debe ser un entero >= 1")
	return math.floor(Economy.BASE_UPGRADE_PRICE * Economy.PRICE_GROWTH ^ (level - 1))
end

function Economy.nextUpgradePrice(wallet: Wallet): number
	return Economy.upgradePrice(wallet.upgrades + 1)
end

function Economy.incomeMultiplier(wallet: Wallet): number
	return 1 + wallet.rebirths * Economy.REBIRTH_BONUS
end

-- Ingresos que aporta la mejora número `level` (empieza en 1), sin multiplicador.
function Economy.upgradeIncome(level: number): number
	return Economy.INCOME_PER_UPGRADE * Economy.INCOME_GROWTH ^ (level - 1)
end

function Economy.nextUpgradeIncome(wallet: Wallet): number
	return Economy.upgradeIncome(wallet.upgrades + 1)
end

-- Ingresos base por segundo, antes del multiplicador de rebirth.
function Economy.baseIncomePerSecond(wallet: Wallet): number
	local n, g = wallet.upgrades, Economy.INCOME_GROWTH
	local fromUpgrades = if g == 1
		then n * Economy.INCOME_PER_UPGRADE
		else Economy.INCOME_PER_UPGRADE * (g ^ n - 1) / (g - 1)
	return Economy.BASE_INCOME + fromUpgrades
end

function Economy.rebirthCost(wallet: Wallet): number
	return math.floor(Economy.REBIRTH_COST * Economy.REBIRTH_COST_GROWTH ^ wallet.rebirths)
end

-- Ingresos reales por segundo, con el multiplicador aplicado.
function Economy.incomePerSecond(wallet: Wallet): number
	return Economy.baseIncomePerSecond(wallet) * Economy.incomeMultiplier(wallet)
end

-- Suma `amount` monedas base, aplicando el multiplicador de rebirth.
function Economy.earn(wallet: Wallet, amount: number): Wallet
	assert(amount >= 0, "amount no puede ser negativo")
	return {
		coins = wallet.coins + math.floor(amount * Economy.incomeMultiplier(wallet)),
		upgrades = wallet.upgrades,
		rebirths = wallet.rebirths,
	}
end

-- Igual que earn, pero sin perder decimales: con ingresos pequeños (p. ej. 1.7/s), redondear
-- cada segundo anularía los multiplicadores. Devuelve el resto (< 1) para sumarlo la próxima vez.
function Economy.earnWithRemainder(wallet: Wallet, amount: number, remainder: number?): (Wallet, number)
	assert(amount >= 0, "amount no puede ser negativo")
	local exact = amount * Economy.incomeMultiplier(wallet) + (remainder or 0)
	local whole = math.floor(exact)
	return {
		coins = wallet.coins + whole,
		upgrades = wallet.upgrades,
		rebirths = wallet.rebirths,
	},
		exact - whole
end

-- Ganancias por el tiempo desconectado (`secondsAway`), con tope y multiplicador de rebirth.
-- `extraMultiplier` (opcional): otros multiplicadores, como el de las mascotas equipadas.
-- En el servidor: guarda os.time() al salir y llama a esto al volver a entrar.
function Economy.offlineEarnings(wallet: Wallet, secondsAway: number, extraMultiplier: number?): Wallet
	assert(secondsAway >= 0, "secondsAway no puede ser negativo")
	local seconds = math.min(secondsAway, Economy.OFFLINE_CAP_HOURS * 3600)
	local extra = extraMultiplier or 1
	return Economy.earn(wallet, Economy.baseIncomePerSecond(wallet) * seconds * Economy.OFFLINE_RATE * extra)
end

function Economy.canAfford(wallet: Wallet, price: number): boolean
	return wallet.coins >= price
end

-- Compra genérica. Devuelve la nueva cartera, o nil si no hay dinero suficiente.
function Economy.buy(wallet: Wallet, price: number): Wallet?
	if not Economy.canAfford(wallet, price) then
		return nil
	end
	return { coins = wallet.coins - price, upgrades = wallet.upgrades, rebirths = wallet.rebirths }
end

function Economy.buyUpgrade(wallet: Wallet): Wallet?
	local price = Economy.nextUpgradePrice(wallet)
	if not Economy.canAfford(wallet, price) then
		return nil
	end
	return { coins = wallet.coins - price, upgrades = wallet.upgrades + 1, rebirths = wallet.rebirths }
end

-- Reinicia monedas y mejoras a cambio de un multiplicador permanente.
function Economy.rebirth(wallet: Wallet): Wallet?
	if wallet.coins < Economy.rebirthCost(wallet) then
		return nil
	end
	return { coins = 0, upgrades = 0, rebirths = wallet.rebirths + 1 }
end

-- Progreso hacia el siguiente rebirth, de 0 a 1 (para barras de progreso).
function Economy.rebirthProgress(wallet: Wallet): number
	local cost = Economy.rebirthCost(wallet)
	if cost <= 0 then
		return 1
	end
	return math.clamp(wallet.coins / cost, 0, 1)
end

return Economy
