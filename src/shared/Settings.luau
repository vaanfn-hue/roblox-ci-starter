--!strict
-- Ajustes del jugador: volumen de la música, de los sonidos y nivel de efectos.
-- Se guardan con su progreso (profile.data.progress.settings) y el servidor los pone en atributos
-- del jugador (SettingMusic, SettingSfx, SettingEffects) para que el cliente los lea.

local Settings = {}

export type Effects = "auto" | "full" | "low"
export type Settings = { music: number, sfx: number, effects: Effects }

-- Pasos de volumen que recorre cada botón (de más a menos).
Settings.VOLUME_STEPS = { 1, 0.5, 0 }
Settings.EFFECTS_STEPS = { "auto", "full", "low" } :: { Effects }

Settings.EFFECT_NAMES = {
	auto = "Automático",
	full = "Completos",
	low = "Reducidos",
}

function Settings.default(): Settings
	return { music = 1, sfx = 1, effects = "auto" }
end

local function volume(value: any): (number, boolean)
	if type(value) ~= "number" or value ~= value then
		return 1, value ~= nil
	end
	local clamped = math.clamp(value, 0, 1)
	return clamped, clamped ~= value
end

-- Valida ajustes que vienen del guardado o del cliente. Devuelve los ajustes y si había algo mal.
function Settings.sanitize(raw: any): (Settings, boolean)
	local result = Settings.default()
	if raw == nil then
		return result, false
	end
	if type(raw) ~= "table" then
		return result, true
	end
	local badMusic, badSfx
	result.music, badMusic = volume(raw.music)
	result.sfx, badSfx = volume(raw.sfx)
	local repaired = badMusic or badSfx
	if raw.effects == "auto" or raw.effects == "full" or raw.effects == "low" then
		result.effects = raw.effects
	elseif raw.effects ~= nil then
		repaired = true
	end
	return result, repaired
end

-- Siguiente valor al pulsar el botón (da la vuelta al llegar al final).
function Settings.nextVolume(current: number): number
	for i, step in Settings.VOLUME_STEPS do
		if math.abs(step - current) < 0.01 then
			return Settings.VOLUME_STEPS[i % #Settings.VOLUME_STEPS + 1]
		end
	end
	return Settings.VOLUME_STEPS[1]
end

function Settings.nextEffects(current: Effects): Effects
	local index = table.find(Settings.EFFECTS_STEPS, current) or 0
	return Settings.EFFECTS_STEPS[index % #Settings.EFFECTS_STEPS + 1]
end

-- "auto" decide según el dispositivo: en pantallas táctiles (móvil y tablet) se reducen.
function Settings.reducedEffects(effects: Effects, touch: boolean): boolean
	if effects == "auto" then
		return touch
	end
	return effects == "low"
end

return Settings
