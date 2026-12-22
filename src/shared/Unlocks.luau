--!strict
-- Unlocks: qué partes de la interfaz ve cada jugador (lógica pura, con tests).
-- Lo primero es la torre: al entrar solo están las monedas y el botón JUGAR. El resto de la pantalla
-- aparece poco a poco según las rondas jugadas, para no abrumar a quien acaba de llegar.
-- Es solo presentación: los puestos y huevos de la plaza funcionan igual, y el servidor no lo usa.

local Unlocks = {}

export type Snapshot = {
	rounds: number, -- rondas jugadas
	upgrades: number,
	rebirths: number,
	tutorialDone: boolean, -- acabado o saltado: lo ve todo
}

-- Rondas que hay que haber jugado para ver cada cosa.
Unlocks.ROUNDS = {
	mejora = 1,
	misiones = 1,
	mascotas = 2,
	rebirth = 3,
	pase = 3,
	logros = 3,
} :: { [string]: number }

function Unlocks.isOpen(feature: string, s: Snapshot): boolean
	-- Los veteranos nunca pierden nada de lo que ya usaban.
	if s.tutorialDone or s.rebirths > 0 then
		return true
	end
	if feature == "mejora" and s.upgrades > 0 then
		return true -- la compró en la Forja antes de ver el botón
	end
	return s.rounds >= (Unlocks.ROUNDS[feature] or 0)
end

return Unlocks
