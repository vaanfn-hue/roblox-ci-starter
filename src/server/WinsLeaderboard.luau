--!strict
-- WinsLeaderboard: ranking global de victorias de Torres del Caos.
-- Sigue la práctica actual de Roblox: un OrderedDataStore con UNA puntuación por jugador y clave con su
-- UserId ("User_{UserId}", igual que PlayerData, para el borrado RTBF). Roblox lo enseña solo en la
-- lista de jugadores (pestañas Friends y Global) cuando se registra en Creator Hub: no hace falta
-- tablón propio. La puntuación sale de los datos guardados del jugador: el servidor es la fuente.

local DataStoreService = game:GetService("DataStoreService")

local WinsLeaderboard = {}

WinsLeaderboard.STORE_NAME = "TowerWins"

local store: OrderedDataStore? = nil
local disabledReason: string? = nil
local inFlight: { [number]: boolean } = {}
local queued: { [number]: { player: Player, wins: number } } = {}

local function getStore(): OrderedDataStore?
	if store or disabledReason then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(WinsLeaderboard.STORE_NAME)
	end)
	if ok then
		store = result
	else
		-- Place sin publicar o Studio sin acceso a la API: el juego sigue, solo sin ranking global.
		disabledReason = tostring(result)
		warn(`[WinsLeaderboard] sin ranking global: {disabledReason}`)
	end
	return store
end

local function write(player: Player, wins: number)
	local orderedStore = getStore()
	if orderedStore == nil then
		return
	end
	local userId = player.UserId
	if inFlight[userId] then
		-- Ya se está escribiendo: se apunta el último valor y se escribe al terminar (una escritura a la vez).
		queued[userId] = { player = player, wins = wins }
		return
	end
	inFlight[userId] = true
	task.spawn(function()
		local ok, err = pcall(function()
			orderedStore:UpdateAsync(`User_{userId}`, function()
				return wins, { userId }
			end)
		end)
		if not ok then
			warn(`[WinsLeaderboard] no se pudo guardar la puntuación: {err}`)
		end
		inFlight[userId] = nil
		local nextWrite = queued[userId]
		queued[userId] = nil
		if nextWrite and nextWrite.wins ~= wins then
			write(nextWrite.player, nextWrite.wins)
		end
	end)
end

-- Guarda las victorias del jugador (al entrar, para que tenga puntuación desde el principio, y al ganar).
function WinsLeaderboard.submit(player: Player, wins: number)
	if wins ~= wins or wins < 0 then
		return
	end
	write(player, math.floor(wins))
end

return WinsLeaderboard
