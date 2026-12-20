--!strict
-- Limitador de peticiones por jugador ("cubo de fichas"): permite ráfagas cortas
-- pero no spam continuo. Lógica pura: el tiempo se pasa como argumento (testeable con Lune).

local RateLimit = {}
RateLimit.__index = RateLimit

type Bucket = { tokens: number, at: number }

export type Limiter = typeof(setmetatable(
	{} :: { capacity: number, refillPerSecond: number, buckets: { [any]: Bucket } },
	RateLimit
))

-- `capacity`: cuántas peticiones seguidas se permiten · `refillPerSecond`: ritmo sostenido
function RateLimit.new(capacity: number, refillPerSecond: number): Limiter
	assert(capacity >= 1 and refillPerSecond > 0, "capacity >= 1 y refillPerSecond > 0")
	return setmetatable({ capacity = capacity, refillPerSecond = refillPerSecond, buckets = {} }, RateLimit)
end

-- ¿Se permite una petición de `key` en el instante `now` (segundos)? Si sí, gasta una ficha.
function RateLimit.allow(self: Limiter, key: any, now: number): boolean
	local bucket = self.buckets[key]
	if bucket == nil then
		bucket = { tokens = self.capacity, at = now }
		self.buckets[key] = bucket
	end
	local elapsed = math.max(0, now - bucket.at)
	bucket.tokens = math.min(self.capacity, bucket.tokens + elapsed * self.refillPerSecond)
	bucket.at = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

-- Olvida a un jugador (al salir), para no acumular memoria.
function RateLimit.forget(self: Limiter, key: any)
	self.buckets[key] = nil
end

return RateLimit
