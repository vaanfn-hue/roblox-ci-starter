--!strict
-- SeasonPassService: el pase de temporada gratis en el servidor. Las reglas están en SeasonPass.
--   · La experiencia llega por PlayerDataService.activity (los mismos avisos que las misiones).
--   · El cliente solo pide cobrar un nivel; aquí se comprueba, se apunta y se paga.
--   · Si un premio no se puede dar (inventario lleno, poción al máximo) no se apunta: se cobra luego.
--   · Al cambiar de temporada, lo ganado y sin cobrar se paga solo.
-- El cliente lee el atributo "SeasonPass" (JSON).

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local Pets = require(ReplicatedStorage.Shared.Pets)
local SeasonPass = require(ReplicatedStorage.Shared.SeasonPass)
local Analytics = require(script.Parent.Analytics)
local PlayerDataService = require(script.Parent.PlayerDataService)
local RateLimit = require(script.Parent.RateLimit)
local ShopService = require(script.Parent.ShopService)

local SeasonPassService = {}

local SEASON_CHECK_SECONDS = 30

export type Options = {
	remote: RemoteFunction,
	notify: (player: Player, message: string) -> (),
	petsChanged: (player: Player, pets: Pets.State) -> (),
}

local options: Options
local loaded: { [Player]: boolean } = {}
local limiter = RateLimit.new(6, 3)

local function payCoins(player: Player, seconds: number): number
	local income = PlayerDataService.incomePerSecond(player) or 0
	return PlayerDataService.addCoins(player, SeasonPass.coins(seconds, income), "Gameplay", "SeasonPass") or 0
end

-- Entrega un premio. false y el motivo si ahora no se puede.
local function give(player: Player, reward: SeasonPass.Reward): (boolean, string?)
	local profile = PlayerDataService.get(player)
	if profile == nil then
		return false, "datos"
	end
	if reward.kind == "pet" then
		local pets, _, reason = Pets.grant(profile.data.pets, reward.id :: string)
		if pets == nil then
			return false, reason
		end
		profile.data.pets = pets
		options.petsChanged(player, pets)
	elseif reward.kind == "item" then
		local ok, reason = ShopService.grant(player, reward.id :: string)
		if not ok and reason == "tienes" then
			-- Exclusivo de una temporada anterior: se cambia por monedas.
			local paid = payCoins(player, reward.seconds)
			options.notify(player, `Ya tenías {reward.name}: +{Format.number(paid)} monedas`)
		elseif not ok then
			return false, reason
		end
	else
		payCoins(player, reward.seconds)
	end
	return true, nil
end

-- Estado de la temporada en curso (si ha cambiado, paga lo pendiente y empieza de cero).
local function stateOf(player: Player): SeasonPass.State?
	local profile = PlayerDataService.get(player)
	if profile == nil or not loaded[player] then
		return nil
	end
	local progress = profile.data.progress
	local season = SeasonPass.seasonOf(os.time())
	local current = progress.seasonPass
	if type(current) == "table" and current.season == season then
		return current
	end
	local state, pending = SeasonPass.sanitize(current, season)
	progress.seasonPass = state
	for _, level in pending do
		local reward = SeasonPass.REWARDS[level]
		if not give(player, reward) then
			payCoins(player, reward.seconds)
		end
	end
	if #pending > 0 then
		options.notify(player, `🎟️ Temporada nueva: te hemos dado {#pending} premios que tenías sin cobrar`)
	end
	return state
end

local function publish(player: Player)
	local state = stateOf(player)
	if state then
		player:SetAttribute(
			"SeasonPass",
			HttpService:JSONEncode({ season = state.season, xp = math.floor(state.xp), claimed = state.claimed })
		)
	end
end

local function record(player: Player, kind: string, amount: number)
	local state = stateOf(player)
	if state == nil then
		return
	end
	local before = math.floor(state.xp)
	local levels = SeasonPass.add(state, kind, amount)
	if levels > 0 then
		local level = SeasonPass.levelOf(state.xp)
		local reward = SeasonPass.REWARDS[level]
		options.notify(player, `🎟️ ¡Nivel {level} del pase! Cobra tu premio: {reward.icon} {reward.name}`)
		Analytics.event(player, "PassLevel", level)
	end
	-- El Núcleo suma décimas: solo se publica cuando cambia lo que se ve.
	if math.floor(state.xp) ~= before then
		publish(player)
	end
end

local function claim(player: Player, state: SeasonPass.State, level: any): (boolean, string?)
	local reward = SeasonPass.claim(state, level)
	if reward == nil then
		return false, "nivel"
	end
	local ok, reason = give(player, reward)
	if not ok then
		state.claimed[level] = false
	end
	return ok, reason
end

-- Al cargar los datos del jugador, después de mascotas y tiendas (puede pagar premios pendientes).
function SeasonPassService.load(player: Player)
	local profile = PlayerDataService.get(player)
	if profile == nil then
		return
	end
	loaded[player] = true
	local progress = profile.data.progress
	local season = SeasonPass.seasonOf(os.time())
	if type(progress.seasonPass) == "table" and progress.seasonPass.season == season then
		progress.seasonPass = (SeasonPass.sanitize(progress.seasonPass, season))
	end
	publish(player)
end

function SeasonPassService.start(startOptions: Options)
	options = startOptions
	PlayerDataService.onActivity = record

	-- Pide cobrar un nivel (número) o todos ("all"). Devuelve los niveles cobrados.
	options.remote.OnServerInvoke = function(player: Player, what: any)
		local state = stateOf(player)
		if state == nil then
			return { ok = false, reason = "datos", levels = {} }
		end
		if not limiter:allow(player.UserId, os.clock()) then
			return { ok = false, reason = "rapido", levels = {} }
		end
		local levels: { number }, reason: string? = {}, nil
		for _, level in if what == "all" then SeasonPass.unclaimed(state) else { what } do
			local ok, why = claim(player, state, level)
			if ok then
				table.insert(levels, level)
			else
				reason = why
			end
		end
		publish(player)
		return { ok = #levels > 0, reason = reason, levels = levels }
	end

	Players.PlayerRemoving:Connect(function(player)
		loaded[player] = nil
		limiter:forget(player.UserId)
	end)

	-- Cambio de temporada con el jugador dentro.
	task.spawn(function()
		local last = SeasonPass.seasonOf(os.time())
		while true do
			task.wait(SEASON_CHECK_SECONDS)
			local season = SeasonPass.seasonOf(os.time())
			if season ~= last then
				last = season
				for player in loaded do
					publish(player)
				end
			end
		end
	end)
end

return SeasonPassService
