--!strict
-- Lógica pura de la economía: sin servicios de Roblox, así se puede testear con Lune.

local Economy = {}

export type Wallet = {
	coins: number,
	rebirths: number,
}

Economy.BASE_UPGRADE_PRICE = 10
Economy.PRICE_GROWTH = 1.15
Economy.REBIRTH_COST = 1_000_000
Economy.REBIRTH_BONUS = 0.5 -- +50 % de ingresos por cada rebirth

-- Precio de la mejora número `level` (empieza en 1).
function Economy.upgradePrice(level: number): number
	assert(level >= 1 and level % 1 == 0, "level debe ser un entero >= 1")
	return math.floor(Economy.BASE_UPGRADE_PRICE * Economy.PRICE_GROWTH ^ (level - 1))
end

function Economy.incomeMultiplier(wallet: Wallet): number
	return 1 + wallet.rebirths * Economy.REBIRTH_BONUS
end

function Economy.earn(wallet: Wallet, amount: number): Wallet
	assert(amount >= 0, "amount no puede ser negativo")
	return {
		coins = wallet.coins + math.floor(amount * Economy.incomeMultiplier(wallet)),
		rebirths = wallet.rebirths,
	}
end

function Economy.canAfford(wallet: Wallet, price: number): boolean
	return wallet.coins >= price
end

-- Devuelve la nueva cartera, o nil si no hay dinero suficiente.
function Economy.buy(wallet: Wallet, price: number): Wallet?
	if not Economy.canAfford(wallet, price) then
		return nil
	end
	return { coins = wallet.coins - price, rebirths = wallet.rebirths }
end

function Economy.rebirth(wallet: Wallet): Wallet?
	if wallet.coins < Economy.REBIRTH_COST then
		return nil
	end
	return { coins = 0, rebirths = wallet.rebirths + 1 }
end

return Economy
