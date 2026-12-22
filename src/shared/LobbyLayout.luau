--!strict
-- LobbyLayout: dónde está cada sitio de la lobby. Lo usan el servidor (decorado, tablón, pantalla) y el
-- cliente (huevos, misiones, criaturas), así que mover un sitio se hace solo aquí.
-- La plaza está en el centro (0, 0). Ocho caminos salen de ella: cuatro avenidas anchas y cuatro sendas en
-- diagonal, cada una hasta un sitio con su nombre y su color.
-- La entrada del minijuego (TowerLobby.Pad) está en default.project.json y la caldera en Eruption.

local LobbyLayout = {}

LobbyLayout.PLAZA_RADIUS = 34
LobbyLayout.MOAT_RADIUS = 41

-- Avenidas
LobbyLayout.GATE = Vector3.new(-96, 0, 0) -- oeste: entrada de Torres del Caos
LobbyLayout.CHAMPIONS = Vector3.new(0, 0, -106) -- norte: ranking semanal y estatuas
LobbyLayout.SANCTUARY = Vector3.new(100, 0, 0) -- este: los cinco huevos

-- Sendas en diagonal
LobbyLayout.MARKET = Vector3.new(74, 0, -74) -- noreste: los cuatro puestos
LobbyLayout.GARDEN = Vector3.new(74, 0, 74) -- sureste: termas y cristales
LobbyLayout.CAMP = Vector3.new(-74, 0, 74) -- suroeste: hoguera y misiones
LobbyLayout.THEATRE = Vector3.new(-74, 0, -74) -- noroeste: pantalla en directo con gradas

-- Pedestal de cada huevo, en arco dentro del santuario (en el suelo, y = 0).
LobbyLayout.EGGS = {
	basico = Vector3.new(104, 0, -31),
	hielo = Vector3.new(122, 0, -18),
	bosque = Vector3.new(129, 0, 0),
	volcan = Vector3.new(122, 0, 18),
	tormenta = Vector3.new(104, 0, 31),
} :: { [string]: Vector3 }

LobbyLayout.QUEST_BOARD = Vector3.new(-86, 0, 86)
LobbyLayout.SEASON_BOARD = Vector3.new(0, 9, -112)
LobbyLayout.LIVE_SCREEN = Vector3.new(-91, 21, -91)

return LobbyLayout
