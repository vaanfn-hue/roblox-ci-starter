--!strict
-- QuestService: misiones diarias en el servidor.
--   · El estado vive en progress.quests (se guarda con el resto de datos del jugador).
--   · Los demás sistemas avisan con PlayerDataService.quest(jugador, tipo, cantidad); aquí se suma.
--   · Al completar una misión se apunta como cobrada y DESPUÉS se paga, así nunca se paga dos veces.
--     Con las 3 cobradas se da el cofre del día (crece con la racha de días seguidos).
--   · A medianoche (UTC) salen misiones nuevas sin tener que salir del juego.
-- El cliente lee el atributo "Quests" (JSON) para el panel y el tablón.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Format = require(ReplicatedStorage.Shared.Format)
local Quests = require(ReplicatedStorage.Shared.Quests)
local PlayerDataService = require(script.Parent.PlayerDataService)

local QuestService = {}

local DAY_CHECK_SECONDS = 30

export type Options = {
	notify: (player: Player, message: string) -> (),
}

local notify: (player: Player, message: string) -> () = function(_player, _message) end
local loaded: { [Player]: boolean } = {}

local function progressOf(player: Player): any
	local profile = PlayerDataService.get(player)
	return profile and profile.data.progress
end

-- Estado del día de hoy (si cambió el día, salen misiones nuevas).
local function stateOf(player: Player): Quests.State?
	local progress = progressOf(player)
	if progress == nil or not loaded[player] then
		return nil
	end
	local today = Quests.dayIndex(os.time())
	if type(progress.quests) ~= "table" or progress.quests.day ~= today then
		progress.quests = (Quests.sanitize(progress.quests, today))
	end
	return progress.quests
end

local function publish(player: Player)
	local state = stateOf(player)
	if state == nil then
		return
	end
	local list = {}
	for i, id in state.ids do
		local quest = Quests.quest(id)
		if quest then
			table.insert(list, {
				icon = quest.icon,
				text = quest.text,
				target = quest.target,
				progress = math.floor(state.progress[i]),
				done = state.claimed[i],
			})
		end
	end
	player:SetAttribute(
		"Quests",
		HttpService:JSONEncode({
			day = state.day,
			quests = list,
			streak = state.streak,
			chest = state.lastFull >= state.day,
		})
	)
end

local function pay(player: Player, seconds: number, sku: string): number
	local income = PlayerDataService.incomePerSecond(player) or 0
	return PlayerDataService.addCoins(player, Quests.reward(seconds, income), "Gameplay", sku) or 0
end

local function record(player: Player, kind: string, amount: number)
	local state = stateOf(player)
	if state == nil then
		return
	end
	local before = 0
	for _, value in state.progress do
		before += math.floor(value)
	end
	local completed = Quests.add(state, kind, amount)
	local after = 0
	for _, value in state.progress do
		after += math.floor(value)
	end
	for _, index in completed do
		local quest = Quests.quest(state.ids[index])
		-- Primero se apunta: si algo falla después, el premio no se paga dos veces.
		if quest and Quests.claim(state, index) then
			local paid = pay(player, quest.rewardSeconds, "Quest")
			notify(player, `📜 ¡Misión cumplida! {quest.icon} {quest.text}: +{Format.number(paid)} monedas`)
			player:SetAttribute("QuestDone", `{state.day}:{index}`)
			PlayerDataService.activity(player, "quest")
		end
	end
	if #completed > 0 then
		local streak = Quests.claimChest(state)
		if streak then
			local paid = pay(player, Quests.chestSeconds(streak), "QuestChest")
			local days = if streak > 1 then ` · racha de {streak} días` else ""
			notify(player, `🎁 ¡Cofre de misiones! +{Format.number(paid)} monedas{days}`)
			player:SetAttribute("QuestChest", state.day)
			PlayerDataService.activity(player, "chest")
		end
	end
	-- El Núcleo suma décimas de segundo: solo se publica cuando cambia lo que se ve.
	if after ~= before or #completed > 0 then
		publish(player)
	end
end

-- Se llama al cargar los datos del jugador (después de loadProgress).
function QuestService.load(player: Player)
	local progress = progressOf(player)
	if progress == nil then
		return
	end
	local raw = progress.quests
	local state, repaired = Quests.sanitize(raw, Quests.dayIndex(os.time()))
	progress.quests = state
	if repaired and raw ~= nil then
		-- Normal en datos de antes de las misiones; solo avisa si había algo guardado.
		warn(`[QuestService] misiones de {player.Name} revisadas al cargar`)
	end
	loaded[player] = true
	publish(player)
end

function QuestService.start(options: Options)
	notify = options.notify
	PlayerDataService.onQuest = record
	Players.PlayerRemoving:Connect(function(player)
		loaded[player] = nil
	end)
	-- Cambio de día con el jugador dentro: se publican las misiones nuevas.
	task.spawn(function()
		local lastDay = Quests.dayIndex(os.time())
		while true do
			task.wait(DAY_CHECK_SECONDS)
			local today = Quests.dayIndex(os.time())
			if today ~= lastDay then
				lastDay = today
				for player in loaded do
					publish(player)
					notify(player, "📜 ¡Misiones nuevas del día!")
				end
			end
		end
	end)
end

return QuestService
