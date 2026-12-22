--!strict
-- ScreenFit: cuánto se encoge la interfaz en cada pantalla. Solo cuentas, sin instancias (tiene tests).
-- "Segura" es la parte de la pantalla que queda libre bajo la barra de Roblox.
--   · PC y tablet: las medidas están pensadas para 1280x720 y se escalan con la pantalla.
--   · Móvil (pantalla baja): con esa cuenta los textos quedaban en 8 píxeles. Se usa un lienzo más
--     pequeño, así todo sale más grande, y los paneles que no caben se encogen uno a uno.

local ScreenFit = {}

ScreenFit.COMPACT_HEIGHT = 500 -- por debajo de este alto seguro es un móvil

local DESKTOP_WIDTH, DESKTOP_HEIGHT = 1280, 720
local COMPACT_WIDTH, COMPACT_HEIGHT = 1040, 460
local PANEL_MARGIN = 10 -- píxeles libres alrededor de un panel grande

ScreenFit.HUD_TOP = 10 -- dónde empieza el marcador y su alto
ScreenFit.HUD_HEIGHT = 58
local BELOW_MAX = 66 -- lo de debajo del marcador empieza en 70: se queda justo bajo los botones de Roblox

function ScreenFit.isCompact(safeHeight: number): boolean
	return safeHeight > 1 and safeHeight < ScreenFit.COMPACT_HEIGHT
end

-- Escala de toda la interfaz.
function ScreenFit.scale(viewWidth: number, viewHeight: number, safeWidth: number, safeHeight: number): number
	if ScreenFit.isCompact(safeHeight) then
		return math.clamp(math.min(safeWidth / COMPACT_WIDTH, safeHeight / COMPACT_HEIGHT), 0.5, 1)
	end
	return math.clamp(math.min(viewWidth / DESKTOP_WIDTH, viewHeight / DESKTOP_HEIGHT), 0.5, 1.3)
end

-- Escala propia de un panel para que quepa entero; nunca lo agranda.
function ScreenFit.panel(width: number, height: number, scale: number, freeWidth: number, freeHeight: number): number
	if width <= 0 or height <= 0 or scale <= 0 then
		return 1
	end
	local fit = math.min((freeWidth - PANEL_MARGIN) / (width * scale), (freeHeight - PANEL_MARGIN) / (height * scale))
	return math.clamp(fit, 0.3, 1)
end

-- Dónde va un panel grande en móvil sin que los botones de Roblox (arriba a la izquierda) le tapen el título:
-- centrado bajo la barra o, si así sale más grande, a la derecha de los botones usando todo el alto.
-- `side` = va al lado; `topbarLeft` = donde acaban los botones de Roblox.
function ScreenFit.phonePanel(
	size: { width: number, height: number },
	scale: number,
	safe: { width: number, height: number },
	viewHeight: number,
	topbarLeft: number
): { scale: number, side: boolean }
	local below = ScreenFit.panel(size.width, size.height, scale, safe.width, safe.height)
	local beside = ScreenFit.panel(size.width, size.height, scale, safe.width - topbarLeft, viewHeight)
	local side = beside > below
	return { scale = if side then beside else below, side = side }
end

export type TopRow = { x: number, scale: number, raise: number, below: number }

-- El marcador (monedas, victorias…) sube a la franja de los botones de Roblox, en el hueco que dejan.
-- Todo en píxeles: `x` = cuánto se aparta del centro, `raise` = cuánto sube, `below` = cuánto sube lo que
-- cuelga debajo (sin llegar a meterse bajo los botones). Si no cabe ni encogiéndolo un poco, no se mueve.
function ScreenFit.topRow(
	width: number,
	scale: number,
	safeWidth: number,
	free: { left: number, right: number, height: number }
): TopRow
	local fit = math.min(1, (free.right - free.left - 8) / (width * scale))
	if free.height <= 0 or fit < 0.8 then
		return { x = 0, scale = 1, raise = 0, below = 0 }
	end
	local half = width * scale * fit / 2
	local center = math.clamp(safeWidth / 2, free.left + 4 + half - 0.01, free.right - 4 - half + 0.01)
	local top = math.max(4, (free.height - ScreenFit.HUD_HEIGHT * scale * fit) / 2)
	local raise = free.height + ScreenFit.HUD_TOP * scale - top
	return { x = center - safeWidth / 2, scale = fit, raise = raise, below = math.min(raise, BELOW_MAX * scale) }
end

return ScreenFit
