--!strict
-- GhostVote: los eliminados ("fantasmas") siguen en la partida votando el próximo evento de caos.
-- Lógica pura, con tests. El servidor (ChaosEngine) abre la votación, valida cada voto y la cierra.

local GhostVote = {}

GhostVote.OPTIONS = 3 -- eventos entre los que se elige
GhostVote.SECONDS = 8 -- la votación se abre estos segundos antes de que empiece el evento

export type Ballot = {
	options: { string }, -- ids de eventos
	votes: { [number]: number }, -- userId -> opción elegida
}

-- Elige hasta `count` ids distintos de `pool` con las tiradas `rolls` (0-1, una por opción).
function GhostVote.pickOptions(pool: { string }, count: number, rolls: { number }): { string }
	local left = table.clone(pool)
	local options = {}
	for i = 1, math.min(count, #left) do
		local roll = math.clamp(rolls[i] or 0, 0, 0.999999)
		table.insert(options, table.remove(left, math.floor(roll * #left) + 1) :: string)
	end
	return options
end

function GhostVote.open(options: { string }): Ballot
	return { options = options, votes = {} }
end

-- Apunta un voto (se puede cambiar: cuenta el último). false si no es una opción válida.
function GhostVote.cast(ballot: Ballot, userId: number, choice: any): boolean
	if type(choice) ~= "number" or choice % 1 ~= 0 or choice < 1 or choice > #ballot.options then
		return false
	end
	ballot.votes[userId] = choice
	return true
end

-- Votos de cada opción, en orden.
function GhostVote.tally(ballot: Ballot): { number }
	local counts = table.create(#ballot.options, 0)
	for _, choice in ballot.votes do
		counts[choice] += 1
	end
	return counts
end

-- Opción más votada (los empates se deciden con `roll`, 0-1). nil si no ha votado nadie.
function GhostVote.winner(ballot: Ballot, roll: number): string?
	local best, tied = 0, {}
	for index, count in GhostVote.tally(ballot) do
		if count > best then
			best, tied = count, { index }
		elseif count == best and count > 0 then
			table.insert(tied, index)
		end
	end
	if best == 0 then
		return nil
	end
	local pick = math.floor(math.clamp(roll, 0, 0.999999) * #tied) + 1
	return ballot.options[tied[pick]]
end

return GhostVote
