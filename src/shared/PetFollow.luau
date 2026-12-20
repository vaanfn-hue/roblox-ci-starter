--!strict
-- Matemáticas de las mascotas que siguen al personaje (sin servicios de Roblox: se testea con Lune).
-- Coordenadas locales del personaje: X a la derecha, Z positivo = detrás de él.

local PetFollow = {}

-- Huecos detrás del personaje: izquierda, derecha y una más atrás en el centro.
PetFollow.SLOTS = {
	{ x = -3, z = 3 },
	{ x = 3, z = 3 },
	{ x = 0, z = 5.5 },
}
PetFollow.HEIGHT = -1.2 -- altura respecto al HumanoidRootPart (flotan a media pierna)
PetFollow.BOB_HEIGHT = 0.35 -- cuánto suben y bajan al flotar
PetFollow.BOB_SPEED = 3
PetFollow.FOLLOW_SPEED = 8 -- más alto = siguen más pegadas
PetFollow.SNAP_DISTANCE = 40 -- si el dueño se teletransporta, aparecen a su lado en vez de volar
PetFollow.DRAW_DISTANCE = 250 -- no se mueven las mascotas de jugadores lejanos a la cámara

-- Posición local (x, y, z) de la mascota `index` en el instante `t` (segundos).
function PetFollow.offset(index: number, t: number): (number, number, number)
	local slot = PetFollow.SLOTS[math.clamp(index, 1, #PetFollow.SLOTS)]
	-- Cada mascota flota con un desfase distinto para que no suban y bajen a la vez.
	local bob = math.sin(t * PetFollow.BOB_SPEED + index * 1.7) * PetFollow.BOB_HEIGHT
	return slot.x, PetFollow.HEIGHT + bob, slot.z
end

-- Fracción del camino que recorre en un frame de `dt` segundos. Independiente de los FPS:
-- dos frames de 1/120 s avanzan lo mismo que uno de 1/60 s.
function PetFollow.smoothing(dt: number): number
	return 1 - math.exp(-PetFollow.FOLLOW_SPEED * math.max(dt, 0))
end

function PetFollow.shouldSnap(distance: number): boolean
	return distance ~= distance or distance > PetFollow.SNAP_DISTANCE
end

return PetFollow
