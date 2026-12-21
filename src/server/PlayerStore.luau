--!strict
-- Guardado de datos del jugador con DataStore, siguiendo las buenas prácticas de Roblox:
--   · un solo DataStore "PlayerData" con claves "User_{UserId}" (compatible con el borrado RTBF automático)
--   · UpdateAsync (nunca SetAsync) con bloqueo de sesión para evitar duplicados entre servidores
--   · reintentos con espera exponencial + aleatoria, en orden por clave
--   · copia en memoria; guardado al salir, cada ~3 min (con desfase aleatorio) y al cerrar el servidor
-- La lógica de decisiones está en SaveData.luau, que tiene tests.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SaveData = require(script.Parent.SaveData)

local PlayerStore = {}

local STORE_NAME = "PlayerData"
local AUTOSAVE_INTERVAL = 180 -- debe ser bastante menor que SaveData.LOCK_EXPIRY_SECONDS
local AUTOSAVE_JITTER = 20
local MAX_ATTEMPTS = 5 -- reintentos por petición ante fallos de red/servicio
local LOCK_WAIT_ATTEMPTS = 6 -- veces que se espera a que otro servidor suelte los datos
local LOCK_WAIT_SECONDS = 5
local CLOSE_TIMEOUT = 25 -- BindToClose tiene 30 s en total

-- Identificador único de este servidor para el bloqueo de sesión.
local SERVER_ID = (if game.JobId ~= "" then game.JobId else "studio") .. "/" .. HttpService:GenerateGUID(false)

export type Profile = {
	player: Player,
	key: string,
	data: SaveData.Data,
	lost: boolean, -- otro servidor tomó los datos: no volver a guardar
}

export type Handlers = {
	-- Se llama una vez cargados los datos, antes de que el jugador empiece a jugar.
	onLoaded: (player: Player, profile: Profile, secondsAway: number) -> (),
}

local memoryOnly = false -- Studio sin acceso a la API: se juega sin guardar nada

-- Mensajes con los que Studio indica que no puede usar DataStore (place sin publicar o sin acceso a la API).
local STUDIO_NO_ACCESS = {
	"StudioAccessToApisNotAllowed",
	"API access is not enabled",
	"Studio access to APIs is not allowed",
	"publish this place to the web",
}

local function isStudioWithoutAccess(message: string): boolean
	if not RunService:IsStudio() then
		return false
	end
	for _, pattern in STUDIO_NO_ACCESS do
		if string.find(message, pattern, 1, true) then
			return true
		end
	end
	return false
end

local function enableMemoryOnly(reason: string)
	if not memoryOnly then
		memoryOnly = true
		warn(
			`[PlayerStore] DataStore no disponible ({reason}): se juega SIN GUARDAR. `
				.. "Publica el juego y activa File > Experience Settings > Security > "
				.. "Enable Studio Access to API Services (solo en una copia de prueba, nunca en el juego publicado)."
		)
	end
end

-- GetDataStore lanza un error en un place sin publicar: no debe romper el servidor.
local store: DataStore? = nil
do
	local ok, result = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if ok then
		store = result
	elseif isStudioWithoutAccess(tostring(result)) then
		enableMemoryOnly(tostring(result))
	else
		error(result, 0)
	end
end

local profiles: { [Player]: Profile } = {}
local keyBusy: { [string]: boolean } = {}
local pendingSaves = 0

local function keyFor(player: Player): string
	return `User_{player.UserId}`
end

-- Ejecuta `fn` sin solaparse con otras peticiones de la misma clave (los reintentos no se cruzan).
local function withKey<T...>(key: string, fn: () -> T...): T...
	while keyBusy[key] do
		task.wait()
	end
	keyBusy[key] = true
	local results = table.pack(pcall(fn))
	keyBusy[key] = nil
	if not results[1] then
		error(results[2], 0)
	end
	return table.unpack(results, 2, results.n)
end

local function waitForBudget()
	local waited = 0
	while DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync) < 1 and waited < 30 do
		waited += task.wait(1)
	end
end

-- UpdateAsync con reintentos. Devuelve true si la petición llegó a ejecutarse.
local function updateWithRetry(key: string, transform: (any) -> (any, any)): (boolean, string?)
	local dataStore = store :: DataStore
	for attempt = 1, MAX_ATTEMPTS do
		waitForBudget()
		local ok, err = pcall(function()
			dataStore:UpdateAsync(key, transform)
		end)
		if ok then
			return true, nil
		end
		local message = tostring(err)
		if isStudioWithoutAccess(message) then
			enableMemoryOnly(message)
			return false, "studio"
		end
		warn(`[PlayerStore] {key}: intento {attempt}/{MAX_ATTEMPTS} falló: {message}`)
		if attempt < MAX_ATTEMPTS then
			task.wait(math.min(2 ^ attempt, 30) + math.random()) -- espera exponencial + aleatoria
		end
	end
	return false, "failed"
end

-- Carga y bloquea los datos. Devuelve el perfil, o nil y el motivo ("locked", "failed", "newer").
local function load(player: Player): (Profile?, number, string?)
	local key = keyFor(player)
	if memoryOnly then
		return { player = player, key = key, data = SaveData.default(), lost = false }, 0, nil
	end

	for _ = 1, LOCK_WAIT_ATTEMPTS do
		local lockStatus: SaveData.LockStatus = "lost"
		local value: SaveData.Stored? = nil
		local ok, reason = withKey(key, function()
			return updateWithRetry(key, function(current)
				local nextValue, status = SaveData.acquire(current, SERVER_ID, os.time())
				lockStatus, value = status, nextValue
				if nextValue == nil then
					return nil, nil -- cancela la escritura
				end
				return nextValue, { player.UserId }
			end)
		end)

		if not ok then
			if reason == "studio" then
				return load(player) -- updateWithRetry ya activó el modo sin guardar
			end
			return nil, 0, "failed"
		end

		if lockStatus == "ok" then
			local data, status = SaveData.sanitize(value)
			if data == nil then
				-- Datos de una versión más nueva del juego: no se tocan; solo se suelta el bloqueo.
				withKey(key, function()
					return updateWithRetry(key, function(current)
						local released = SaveData.releaseOnly(current, SERVER_ID)
						if released == nil then
							return nil, nil
						end
						return released, { player.UserId }
					end)
				end)
				return nil, 0, "newer"
			end
			if status == "repaired" or status == "migrated" then
				warn(`[PlayerStore] {key}: datos {status}`)
			end
			local away = SaveData.secondsAway(data.lastSeen, os.time())
			return { player = player, key = key, data = data, lost = false }, away, nil
		end

		-- Otro servidor aún tiene los datos (p. ej. está terminando de guardar): esperar y reintentar.
		task.wait(LOCK_WAIT_SECONDS)
	end
	return nil, 0, "locked"
end

-- Guarda el perfil. `release` suelta el bloqueo (al salir o al cerrar el servidor).
-- Devuelve true si los datos quedaron guardados (o si no se guarda nada porque no hay DataStore).
local function save(profile: Profile, release: boolean): boolean
	if memoryOnly then
		return true
	end
	if profile.lost then
		return false
	end
	pendingSaves += 1
	local lockStatus: SaveData.LockStatus = "lost"
	local ok = withKey(profile.key, function()
		return updateWithRetry(profile.key, function(current)
			local nextValue, status = SaveData.commit(current, SERVER_ID, os.time(), profile.data, release)
			lockStatus = status
			if nextValue == nil then
				return nil, nil
			end
			return nextValue, { profile.player.UserId }
		end)
	end)
	pendingSaves -= 1

	if not ok then
		warn(`[PlayerStore] {profile.key}: no se pudo guardar; se reintentará en el próximo autoguardado`)
		return false
	elseif lockStatus == "lost" then
		-- Otro servidor cargó estos datos: seguir aquí permitiría duplicar monedas.
		profile.lost = true
		warn(`[PlayerStore] {profile.key}: otro servidor tomó los datos; no se guardará más aquí`)
		if profile.player.Parent then
			profile.player:Kick("Tus datos se abrieron en otro servidor. Vuelve a entrar.")
		end
		return false
	end
	return lockStatus == "ok"
end

local function onPlayerAdded(player: Player, handlers: Handlers)
	local profile, secondsAway, reason = load(player)

	if profile == nil then
		if player.Parent then
			local message = if reason == "newer"
				then "Hay una versión más nueva del juego. Vuelve a entrar en un momento."
				else "No se pudieron cargar tus datos. Vuelve a entrar en unos minutos: no has perdido nada."
			player:Kick(message)
		end
		return
	end

	if player.Parent == nil then
		-- Se fue mientras cargaba: soltar el bloqueo enseguida.
		save(profile, true)
		return
	end

	profiles[player] = profile
	handlers.onLoaded(player, profile, secondsAway)
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	if profile then
		profiles[player] = nil
		save(profile, true)
	end
end

-- Datos del jugador en memoria, o nil si aún no han cargado. Modifica profile.data directamente.
function PlayerStore.get(player: Player): Profile?
	return profiles[player]
end

-- Guarda ya los datos del jugador (p. ej. tras una compra con Robux). true si quedaron guardados.
function PlayerStore.saveNow(player: Player): boolean
	local profile = profiles[player]
	if profile == nil then
		return false
	end
	return save(profile, false)
end

-- Recorre los perfiles cargados.
function PlayerStore.each(): { [Player]: Profile }
	return profiles
end

function PlayerStore.start(handlers: Handlers)
	Players.PlayerAdded:Connect(function(player)
		onPlayerAdded(player, handlers)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player, handlers)
	end
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	-- Autoguardado: desfase inicial aleatorio para que no todos los servidores guarden a la vez.
	task.spawn(function()
		task.wait(math.random() * AUTOSAVE_INTERVAL)
		while true do
			for _, profile in profiles do
				task.spawn(save, profile, false)
			end
			task.wait(AUTOSAVE_INTERVAL + math.random(-AUTOSAVE_JITTER, AUTOSAVE_JITTER))
		end
	end)

	game:BindToClose(function()
		for player, profile in profiles do
			profiles[player] = nil
			task.spawn(save, profile, true)
		end
		local waited = 0
		while pendingSaves > 0 and waited < CLOSE_TIMEOUT do
			waited += task.wait(0.1)
		end
	end)
end

return PlayerStore
