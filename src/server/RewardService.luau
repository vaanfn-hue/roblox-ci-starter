--!strict
-- RewardService: paga los premios de Torres del Caos, como mucho UNA vez por jugador y ronda.
-- No toca DataStore ni leaderstats directamente: recibe sus dependencias (PlayerDataService y la
-- fórmula de TowerRound.reward) al crearse, así se testea con Lune usando dobles.

local RewardService = {}
RewardService.__index = RewardService

export type Kind = "ganador" | "participar"

-- Lo mínimo que necesita de un jugador (en los tests basta una tabla con UserId).
export type PlayerLike = { UserId: number }

export type Dependencies = {
	-- Ingresos por segundo del jugador, o nil si sus datos no están cargados.
	incomePerSecond: (player: any) -> number?,
	-- Suma monedas base y devuelve las pagadas de verdad (con multiplicadores), o nil si no se pudo.
	addCoins: (player: any, amount: number) -> number?,
	-- Monedas base de premio a partir de los ingresos por segundo.
	rewardFor: (incomePerSecond: number, won: boolean) -> number,
}

export type RewardService = {
	grant: (self: RewardService, roundId: number, player: PlayerLike, kind: Kind, multiplier: number?) -> number,
	hasReward: (self: RewardService, roundId: number, player: PlayerLike) -> boolean,
	forgetRound: (self: RewardService, roundId: number) -> (),
}

function RewardService.new(deps: Dependencies): RewardService
	local self = setmetatable({ _deps = deps, _paid = {} :: { [number]: { [number]: boolean } } }, RewardService)
	return (self :: any) :: RewardService
end

function RewardService.hasReward(self: any, roundId: number, player: PlayerLike): boolean
	local round = self._paid[roundId]
	return round ~= nil and round[player.UserId] == true
end

-- Paga el premio y devuelve las monedas pagadas (0 si ya cobró en esta ronda o no tiene datos).
-- Se apunta ANTES de pagar: aunque algo llame dos veces seguidas, solo la primera paga.
-- `multiplier` (p. ej. el bonus por racha de victorias) multiplica el premio; se acota entre 1 y 10.
function RewardService.grant(self: any, roundId: number, player: PlayerLike, kind: Kind, multiplier: number?): number
	if self:hasReward(roundId, player) then
		return 0
	end
	local income = self._deps.incomePerSecond(player)
	if income == nil then
		return 0
	end
	self._paid[roundId] = self._paid[roundId] or {}
	self._paid[roundId][player.UserId] = true
	local bonus = if multiplier and multiplier == multiplier then math.clamp(multiplier, 1, 10) else 1
	local amount = math.floor(self._deps.rewardFor(income, kind == "ganador") * bonus)
	return self._deps.addCoins(player, amount) or 0
end

-- Libera la memoria de una ronda terminada (sus premios ya no se pueden volver a pedir: la ronda no existe).
function RewardService.forgetRound(self: any, roundId: number)
	self._paid[roundId] = nil
end

return RewardService
