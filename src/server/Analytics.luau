--!strict
-- Analíticas del juego (AnalyticsService). Solo servidor: el cliente no puede falsearlas.
-- Roblox solo las registra en el juego PUBLICADO (en Studio las llamadas no hacen nada) y los
-- gráficos aparecen en el Creator Dashboard unas 24 h después.
--
-- Qué se mide (lo demás ya lo da Roblox: jugadores, retención, Robux, rendimiento):
--   · Economía "Coins": de dónde salen las monedas (rondas, orbes, logros, diaria, tutorial,
--     Robux, ingresos pasivos) y en qué se gastan (mejoras, rebirth, huevos, zonas).
--   · Embudo de primeros minutos (onboarding): entra → cada paso del tutorial.
--   · Embudo "TorresDelCaos": cola → empieza la ronda → aguanta 1 minuto → gana.
--   · Eventos: "RoundResult" (segundos aguantados, con resultado y arena) y "PetHatched"
--     (rareza y huevo).
-- Lo frecuente (ingresos de cada segundo, mejoras) se acumula y se envía una vez por minuto para no
-- pasar del límite de Roblox (120 + 20 × jugadores eventos por minuto).

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Analytics = {}

Analytics.CURRENCY = "Coins"
Analytics.FLUSH_SECONDS = 60
Analytics.ROUND_FUNNEL = "TorresDelCaos"
Analytics.ROUND_MILESTONE_SECONDS = 60

local FIELD_1 = Enum.AnalyticsCustomFieldKeys.CustomField01.Name
local FIELD_2 = Enum.AnalyticsCustomFieldKeys.CustomField02.Name
local FIELD_3 = Enum.AnalyticsCustomFieldKeys.CustomField03.Name

-- Campos personalizados (máximo 3, siempre texto).
function Analytics.fields(a: string?, b: string?, c: string?): { [string]: string }
	local result = {}
	if a then
		result[FIELD_1] = a
	end
	if b then
		result[FIELD_2] = b
	end
	if c then
		result[FIELD_3] = c
	end
	return result
end

-- Nunca deja que un fallo de analíticas rompa una compra o una ronda.
local function safely(fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn(`[Analytics] {err}`)
	end
end

-- ===== Economía =====

local function economy(
	player: Player,
	flow: Enum.AnalyticsEconomyFlowType,
	amount: number,
	balance: number,
	kind: string,
	sku: string?
)
	if amount <= 0 or amount ~= amount then
		return
	end
	safely(function()
		AnalyticsService:LogEconomyEvent(
			player,
			flow,
			Analytics.CURRENCY,
			math.floor(amount),
			math.floor(balance),
			kind,
			sku
		)
	end)
end

-- Monedas ganadas (balance = monedas DESPUÉS de cobrar). kind: Gameplay, TimedReward, Onboarding, IAP…
function Analytics.earned(player: Player, amount: number, balance: number, kind: string, sku: string?)
	economy(player, Enum.AnalyticsEconomyFlowType.Source, amount, balance, kind, sku)
end

-- Monedas gastadas (balance = monedas DESPUÉS de pagar).
function Analytics.spent(player: Player, amount: number, balance: number, kind: string, sku: string?)
	economy(player, Enum.AnalyticsEconomyFlowType.Sink, amount, balance, kind, sku)
end

-- Movimientos frecuentes que se juntan y se envían una vez por minuto.
type Bucket = { source: boolean, kind: string, sku: string, amount: number, balance: number }
local pending: { [Player]: { [string]: Bucket } } = {}

function Analytics.accumulate(
	player: Player,
	source: boolean,
	kind: string,
	sku: string,
	amount: number,
	balance: number
)
	if amount <= 0 or amount ~= amount then
		return
	end
	local buckets = pending[player]
	if buckets == nil then
		buckets = {}
		pending[player] = buckets
	end
	local key = `{source}|{kind}|{sku}`
	local bucket = buckets[key]
	if bucket == nil then
		bucket = { source = source, kind = kind, sku = sku, amount = 0, balance = balance }
		buckets[key] = bucket
	end
	bucket.amount += amount
	bucket.balance = balance
end

local function flush(player: Player)
	local buckets = pending[player]
	if buckets == nil then
		return
	end
	pending[player] = nil
	for _, bucket in buckets do
		if bucket.source then
			Analytics.earned(player, bucket.amount, bucket.balance, bucket.kind, bucket.sku)
		else
			Analytics.spent(player, bucket.amount, bucket.balance, bucket.kind, bucket.sku)
		end
	end
end

-- ===== Embudos =====

function Analytics.onboarding(player: Player, step: number, name: string)
	safely(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)
	end)
end

-- Cada visita a Torres del Caos (de la cola al final) es una sesión del embudo.
local roundSessions: { [Player]: string } = {}

function Analytics.roundStep(player: Player, step: number, name: string, newSession: boolean?)
	if newSession or roundSessions[player] == nil then
		roundSessions[player] = HttpService:GenerateGUID(false)
	end
	local session = roundSessions[player]
	safely(function()
		AnalyticsService:LogFunnelStepEvent(player, Analytics.ROUND_FUNNEL, session, step, name)
	end)
end

function Analytics.endRoundSession(player: Player)
	roundSessions[player] = nil
end

-- ===== Eventos =====

function Analytics.event(player: Player, name: string, value: number?, fields: { [string]: string }?)
	safely(function()
		AnalyticsService:LogCustomEvent(player, name, value or 1, fields)
	end)
end

-- ===== Arranque =====

local started = false
function Analytics.start()
	if started then
		return
	end
	started = true
	task.spawn(function()
		while true do
			task.wait(Analytics.FLUSH_SECONDS)
			for player in pending do
				flush(player)
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		flush(player)
		roundSessions[player] = nil
	end)
end

return Analytics
