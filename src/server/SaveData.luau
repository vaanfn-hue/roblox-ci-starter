--!strict
-- Lógica pura del guardado: formato, migraciones, reparación de datos y bloqueo de sesión.
-- No usa servicios de Roblox, así que se testea con Lune (tests/SaveData.spec.luau).
-- Las llamadas reales a DataStore están en PlayerStore.luau.

local SaveData = {}

SaveData.VERSION = 5
-- Si un servidor no renueva su bloqueo en este tiempo (se cayó), otro puede quitárselo.
-- Debe ser bastante mayor que el intervalo de autoguardado de PlayerStore (180 s).
SaveData.LOCK_EXPIRY_SECONDS = 600

export type Wallet = { coins: number, upgrades: number, rebirths: number }

export type Data = {
	version: number,
	wallet: Wallet,
	-- Bloque de mascotas. SaveData solo lo guarda y lo copia; quien lo valida es Pets.sanitize
	-- (en src/shared, que este módulo no puede requerir igual en Lune y en Roblox).
	pets: any,
	-- Zonas del mapa antiguo (ya no existen): se conserva el bloque para no tocar guardados anteriores.
	zones: any,
	-- Progreso (estadísticas de Torres del Caos y recompensa diaria). Valida Progression.sanitize.
	progress: any,
	-- Recibos de compras con Robux ya entregados. Valida Monetization.sanitizeLedger.
	purchases: any,
	lastSeen: number?, -- os.time() del último guardado: sirve para las ganancias offline
}

export type Lock = { id: string, at: number }

-- Lo que se guarda en el DataStore: los datos más el bloqueo de sesión.
export type Stored = {
	version: number?,
	wallet: any,
	lastSeen: any,
	_lock: Lock?,
	[string]: any,
}

-- "new": jugador nuevo · "ok": datos válidos · "repaired": había valores corruptos y se corrigieron
-- "migrated": venían de una versión anterior del formato · "newer": son de una versión más nueva
-- del juego (no se deben tocar, o se perderían campos que este servidor no conoce)
export type LoadStatus = "new" | "ok" | "repaired" | "migrated" | "newer"

function SaveData.default(): Data
	return {
		version = SaveData.VERSION,
		wallet = { coins = 0, upgrades = 0, rebirths = 0 },
		pets = nil,
		zones = nil,
		progress = nil,
		purchases = nil,
		lastSeen = nil,
	}
end

-- Copia profunda de datos simples (tablas, números, textos), para no compartir tablas
-- entre lo que se guarda y lo que el servidor sigue modificando.
local function deepCopy(value: any, depth: number?): any
	local level = depth or 0
	if type(value) ~= "table" or level > 20 then
		return if type(value) == "table" then nil else value
	end
	local result = {}
	for key, item in value do
		result[key] = deepCopy(item, level + 1)
	end
	return result
end

-- Entero >= 0 y finito; si no, 0. Devuelve también si hubo que corregirlo.
local function cleanCount(value: any): (number, boolean)
	if type(value) ~= "number" or value ~= value or value == math.huge or value < 0 then
		return 0, value ~= nil
	end
	local floored = math.floor(value)
	return floored, floored ~= value
end

-- Migraciones del formato: MIGRATIONS[n] convierte la versión n en la n + 1.
local MIGRATIONS: { [number]: (any) -> any } = {
	-- v0: formato antiguo, plano y sin versión: { coins, upgrades, rebirths }
	[0] = function(old)
		return {
			version = 1,
			wallet = { coins = old.coins, upgrades = old.upgrades, rebirths = old.rebirths },
			lastSeen = old.lastSeen,
		}
	end,
	-- v1 → v2: llegan las mascotas (estado vacío; Pets.sanitize lo completa)
	[1] = function(old)
		return { version = 2, wallet = old.wallet, pets = nil, lastSeen = old.lastSeen }
	end,
	-- v2 → v3: llegan las zonas (ninguna desbloqueada; se conservan las mascotas)
	[2] = function(old)
		return { version = 3, wallet = old.wallet, pets = old.pets, zones = nil, lastSeen = old.lastSeen }
	end,
	-- v3 → v4: llega el progreso (vacío; se conserva todo lo demás)
	[3] = function(old)
		return {
			version = 4,
			wallet = old.wallet,
			pets = old.pets,
			zones = old.zones,
			progress = nil,
			lastSeen = old.lastSeen,
		}
	end,
	-- v4 → v5: llegan los recibos de compras con Robux (vacío; se conserva todo lo demás)
	[4] = function(old)
		return {
			version = 5,
			wallet = old.wallet,
			pets = old.pets,
			zones = old.zones,
			progress = old.progress,
			purchases = nil,
			lastSeen = old.lastSeen,
		}
	end,
}

local function hasData(raw: { [string]: any }): boolean
	for key in raw do
		if key ~= "_lock" then
			return true
		end
	end
	return false
end

-- Convierte lo que venga del DataStore en datos válidos.
-- Nunca lanza errores: un valor corrupto no debe impedir que el jugador entre.
function SaveData.sanitize(raw: any): (Data?, LoadStatus)
	if raw == nil or (type(raw) == "table" and not hasData(raw)) then
		return SaveData.default(), "new"
	end
	if type(raw) ~= "table" then
		return SaveData.default(), "repaired"
	end

	local version = if type(raw.version) == "number" then raw.version else 0
	if version > SaveData.VERSION then
		return nil, "newer"
	end

	local status: LoadStatus = "ok"
	local current = raw
	while version < SaveData.VERSION do
		current = MIGRATIONS[version](current)
		version += 1
		status = "migrated"
	end

	local wallet = if type(current.wallet) == "table" then current.wallet else {}
	local coins, badCoins = cleanCount(wallet.coins)
	local upgrades, badUpgrades = cleanCount(wallet.upgrades)
	local rebirths, badRebirths = cleanCount(wallet.rebirths)
	local lastSeen = if type(current.lastSeen) == "number" and current.lastSeen == current.lastSeen
		then current.lastSeen
		else nil
	if badCoins or badUpgrades or badRebirths or type(current.wallet) ~= "table" then
		status = "repaired"
	end

	if current.pets ~= nil and type(current.pets) ~= "table" then
		status = "repaired"
	end
	if current.zones ~= nil and type(current.zones) ~= "table" then
		status = "repaired"
	end
	if current.progress ~= nil and type(current.progress) ~= "table" then
		status = "repaired"
	end
	if current.purchases ~= nil and type(current.purchases) ~= "table" then
		status = "repaired"
	end

	return {
		version = SaveData.VERSION,
		wallet = { coins = coins, upgrades = upgrades, rebirths = rebirths },
		pets = if type(current.pets) == "table" then deepCopy(current.pets) else nil,
		zones = if type(current.zones) == "table" then deepCopy(current.zones) else nil,
		progress = if type(current.progress) == "table" then deepCopy(current.progress) else nil,
		purchases = if type(current.purchases) == "table" then deepCopy(current.purchases) else nil,
		lastSeen = lastSeen,
	},
		status
end

-- Segundos que el jugador ha estado fuera. Nunca negativo (relojes desfasados entre servidores).
function SaveData.secondsAway(lastSeen: number?, now: number): number
	if lastSeen == nil then
		return 0
	end
	return math.max(0, now - lastSeen)
end

-- ===== Bloqueo de sesión =====
-- Estas funciones son el cuerpo de la función que se pasa a UpdateAsync: no esperan (no yield)
-- y devuelven nil para cancelar la escritura.

export type LockStatus = "ok" | "locked" | "lost"

local function lockedByOther(current: any, lockId: string, now: number): boolean
	if type(current) ~= "table" or type(current._lock) ~= "table" then
		return false
	end
	local lock = current._lock
	if lock.id == lockId then
		return false
	end
	-- Un bloqueo sin fecha válida o caducado se considera abandonado (servidor caído).
	return type(lock.at) == "number" and now - lock.at < SaveData.LOCK_EXPIRY_SECONDS
end

-- Al entrar: bloquea la clave para este servidor si nadie más la tiene.
function SaveData.acquire(current: any, lockId: string, now: number): (Stored?, LockStatus)
	if lockedByOther(current, lockId, now) then
		return nil, "locked"
	end
	local stored: Stored = if type(current) == "table" then table.clone(current) else {}
	stored._lock = { id = lockId, at = now }
	return stored, "ok"
end

-- Al guardar: escribe solo si el bloqueo sigue siendo nuestro. `release` lo libera (al salir).
function SaveData.commit(current: any, lockId: string, now: number, data: Data, release: boolean): (Stored?, LockStatus)
	if type(current) ~= "table" or type(current._lock) ~= "table" or current._lock.id ~= lockId then
		-- Otro servidor nos quitó el bloqueo: escribir ahora pisaría datos más nuevos.
		return nil, "lost"
	end
	return {
		version = data.version,
		wallet = table.clone(data.wallet),
		pets = deepCopy(data.pets),
		zones = deepCopy(data.zones),
		progress = deepCopy(data.progress),
		lastSeen = now,
		_lock = if release then nil else { id = lockId, at = now },
	},
		"ok"
end

-- Libera el bloqueo sin tocar los datos (p. ej. datos de una versión más nueva que no entendemos).
function SaveData.releaseOnly(current: any, lockId: string): (Stored?, LockStatus)
	if type(current) ~= "table" or type(current._lock) ~= "table" or current._lock.id ~= lockId then
		return nil, "lost"
	end
	local stored: Stored = table.clone(current)
	stored._lock = nil
	return stored, "ok"
end

return SaveData
