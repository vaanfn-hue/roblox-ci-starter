--!strict
-- RoundResults: clasificación de una ronda de Torres del Caos (lógica pura, con tests).
-- La construye el servidor y la enseña el cliente al acabar cada ronda.

local RoundResults = {}

export type Status = "ganador" | "eliminado" | "abandono"

-- Lo que el servidor apunta de cada participante durante la ronda.
export type Entry = {
	userId: number,
	name: string,
	eliminatedAt: number?, -- segundo de la ronda en que cayó (nil = sigue en pie al acabar)
	left: boolean?, -- se fue del juego a mitad de ronda
	reward: number,
}

export type Row = {
	place: number,
	userId: number,
	name: string,
	survived: number, -- segundos que aguantó
	reward: number,
	status: Status,
}

-- Ordena: primero los que siguen en pie (todos 1º), luego por quién aguantó más.
-- Quien abandona queda detrás de los eliminados que cayeron a la vez o después.
function RoundResults.rank(entries: { Entry }, roundSeconds: number): { Row }
	local sorted = table.clone(entries)
	local function survivedOf(entry: Entry): number
		return entry.eliminatedAt or roundSeconds
	end
	table.sort(sorted, function(a, b)
		local sa, sb = survivedOf(a), survivedOf(b)
		if sa ~= sb then
			return sa > sb
		end
		if (a.left == true) ~= (b.left == true) then
			return b.left == true
		end
		return a.userId < b.userId
	end)

	local rows: { Row } = {}
	local place = 0
	local previous: number? = nil
	for index, entry in sorted do
		local survived = survivedOf(entry)
		-- Empates (mismo tiempo) comparten puesto; los que siguen en pie son todos 1º.
		if previous == nil or survived ~= previous then
			place = index
			previous = survived
		end
		local status: Status = if entry.eliminatedAt == nil
			then "ganador"
			elseif entry.left then "abandono"
			else "eliminado"
		table.insert(rows, {
			place = place,
			userId = entry.userId,
			name = entry.name,
			survived = math.floor(survived),
			reward = entry.reward,
			status = status,
		})
	end
	return rows
end

-- "2:05"
function RoundResults.formatTime(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", total // 60, total % 60)
end

function RoundResults.title(outcome: string, winners: { string }): string
	if outcome == "ganador" and #winners == 1 then
		return `¡{winners[1]} es el último en pie!`
	elseif outcome == "tiempo" then
		return if #winners == 1 then `¡{winners[1]} ha sobrevivido!` else `¡Han sobrevivido {#winners}!`
	end
	return "Nadie ha sobrevivido"
end

return RoundResults
