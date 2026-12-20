--!strict
-- Perfiles de jugador que se simulan. Ajusta los números a lo que veas en tus analytics.

export type Archetype = {
	name: string,
	sessionsPerDay: number,
	sessionMinutes: number, -- media; cada sesión dura entre 0.5x y 1.5x
	efficiency: { number }, -- {min, max}: fracción del ingreso teórico que consigue (AFK, distracciones…)
	paybackLimitSeconds: number, -- compra una mejora solo si se amortiza en menos de esto; si no, ahorra para rebirth
}

local Archetypes: { Archetype } = {
	{
		name = "casual",
		sessionsPerDay = 1,
		sessionMinutes = 20,
		efficiency = { 0.5, 0.8 },
		paybackLimitSeconds = 300,
	},
	{
		name = "regular",
		sessionsPerDay = 2,
		sessionMinutes = 40,
		efficiency = { 0.7, 0.95 },
		paybackLimitSeconds = 600,
	},
	{
		name = "hardcore",
		sessionsPerDay = 4,
		sessionMinutes = 90,
		efficiency = { 0.9, 1.0 },
		paybackLimitSeconds = 1800,
	},
}

return Archetypes
