--!strict
-- Signal: eventos propios de los servicios (p. ej. RoundService.roundStarted) para que otros sistemas,
-- como el futuro Chaos Engine, se enganchen sin tocar el código de la ronda.
-- Sin servicios de Roblox (se testea con Lune). Un oyente que falla no rompe a los demás ni a quien emite.

local Signal = {}
Signal.__index = Signal

export type Connection = { disconnect: (self: Connection) -> () }

export type Signal = {
	connect: (self: Signal, fn: (...any) -> ()) -> Connection,
	fire: (self: Signal, ...any) -> (),
	destroy: (self: Signal) -> (),
}

local report = if warn then warn else print

function Signal.new(): Signal
	local self = setmetatable({ _listeners = {} :: { (...any) -> () } }, Signal)
	return (self :: any) :: Signal
end

function Signal.connect(self: any, fn: (...any) -> ()): Connection
	table.insert(self._listeners, fn)
	local connection = {}
	function connection.disconnect(_)
		local index = table.find(self._listeners, fn)
		if index then
			table.remove(self._listeners, index)
		end
	end
	return (connection :: any) :: Connection
end

function Signal.fire(self: any, ...: any)
	-- Copia: un oyente puede desconectarse (o conectar otro) mientras se emite.
	for _, fn in table.clone(self._listeners) do
		local ok, err = pcall(fn, ...)
		if not ok then
			report(`[Signal] un oyente falló: {err}`)
		end
	end
end

function Signal.destroy(self: any)
	table.clear(self._listeners)
end

return Signal
