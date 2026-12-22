# roblox-ci-starter

Plantilla de proyecto Roblox con CI: formato, lint, tests unitarios y build en cada push.

## Qué comprueba el CI

| Paso | Herramienta | Falla si… |
|---|---|---|
| Formato | StyLua | el código no está formateado |
| Lint | Selene | hay globales, variables sin usar o APIs mal usadas |
| Tests | Lune | falla un test o hay un `*.spec.luau` sin registrar |
| Balance | Simulador (Lune) | un cambio en la economía rompe un objetivo de diseño |
| Build | Rojo | el proyecto no genera un `.rbxl` válido |

El `.rbxl` generado se guarda como artefacto descargable de cada ejecución.

## Uso en local

```powershell
rokit install                 # instala las versiones de rokit.toml
stylua src tests              # formatea
selene src tests              # lint
lune run tests/run.luau       # tests
rojo serve                    # sincroniza con Studio (plugin de Rojo)
```

## Estructura

```
src/shared   → ReplicatedStorage.Shared   (lógica pura, testeable)
src/server   → ServerScriptService.Server
src/client   → StarterPlayer.StarterPlayerScripts.Client
tests/       → *.spec.luau + runner de Lune
sim/         → simulador de economía (Monte Carlo)
```

## Datos del jugador (DataStore)

`src/server/PlayerStore.luau` guarda monedas, mejoras, rebirths y la hora de la última conexión,
siguiendo las [buenas prácticas de Roblox](https://create.roblox.com/docs/cloud-services/data-stores/best-practices):

- Un único DataStore `PlayerData`, clave `User_{UserId}` y `UserIds` en cada escritura.
- `UpdateAsync` con **bloqueo de sesión**: si el jugador entra en otro servidor antes de que el
  anterior termine de guardar, espera; si otro servidor le quita los datos, este deja de guardar y
  lo expulsa (evita duplicar monedas). El bloqueo caduca a los 10 min si un servidor se cae.
- Reintentos con espera exponencial + aleatoria, en orden por clave, respetando el presupuesto.
- Guardado al salir, cada ~3 min (con desfase aleatorio entre servidores) y en `BindToClose`.
- Si los datos no cargan, el jugador es expulsado con un mensaje en vez de jugar con datos vacíos
  que luego pisarían los buenos. Datos corruptos se reparan; formatos antiguos se migran.
- Las ganancias offline se calculan en el servidor con la hora del último guardado.

Toda la lógica de decisiones está en `src/server/SaveData.luau`, con tests en `tests/SaveData.spec.luau`.

**Probar en Studio:** publica el juego, y en *File > Experience Settings > Security* activa
*Enable Studio Access to API Services* — solo en una copia de prueba, nunca en el juego publicado.
Sin eso, el juego funciona pero avisa de que **no guarda nada**.

**Borrado por petición del jugador (RTBF):** en el Creator Dashboard, *Configurations > Data stores
manager > RTBF Deletion*, crea una plantilla *Standard Key* con data store `PlayerData`, clave
`User_{UserId}` y scope `global`. Así Roblox borra los datos del jugador automáticamente.

## Tienda de mejoras

Un botón abajo en el centro muestra la siguiente mejora, cuánto ingreso añade y su precio
(verde si te llega, gris si no). Se compra con **clic/toque**, la tecla **E** o el botón **X** del mando
(Input Action System; la pista de la tecla cambia según el dispositivo).

- El cliente solo **pide** comprar (`ReplicatedStorage.Remotes.BuyUpgrade`); el servidor comprueba
  el dinero con su propia copia de la cartera, así que un cliente modificado no puede hacer trampas.
- Límite anti-spam por jugador (`src/server/RateLimit.luau`): ráfagas de 10 compras, 8/s sostenidas.
- Los números grandes se muestran abreviados (`src/shared/Format.luau`: 1.23K, 2.5M…).

### Rebirth

Botón a la derecha de la pantalla (en móvil no tapa el botón de saltar), con barra de progreso
hacia el coste y el multiplicador actual → siguiente (x1 → x1.5). Tecla **R** o botón **Y** del mando.

- Como reinicia monedas y mejoras, pide **confirmación**: la primera pulsación lo pone en naranja
  ("¿Seguro?") y solo la segunda, en menos de 3 s, lo hace.
- Validado en el servidor (`ReplicatedStorage.Remotes.Rebirth`) con el mismo límite anti-spam que la tienda.
- Coste: 100M el primero, x3 cada siguiente; cada rebirth da +50 % de ingresos (`Economy.luau`).

### Mascotas

Botón azul a la izquierda (tecla **P**, cruceta arriba del mando) que abre el panel de mascotas.

- **Huevos** a cambio de monedas: el primero cuesta 1M y cada uno sube un 30 % (valores elegidos con el simulador). Las
  probabilidades se muestran en el panel: Perro 60 % (+5 %), Gato 25 % (+10 %), Zorro 10 % (+25 %),
  Búho 4 % (+50 %), Dragón 1 % (+100 %).
- Hasta **3 equipadas**; sus bonus se suman y multiplican los ingresos pasivos y offline
  (máximo x4 con tres dragones). Inventario de 50. "Equipar mejores" elige las 3 de más bonus.
- Tocar una tarjeta la equipa o la quita; "Soltar" pide confirmación (doble pulsación en 3 s).
- Las equipadas **siguen al personaje** en 3D, flotando detrás de él; todos los jugadores ven las
  de todos. El servidor publica qué lleva cada uno en el atributo `EquippedPets` y cada cliente
  las dibuja y mueve por su cuenta (`src/client/PetWorld.luau`, cálculos en `src/shared/PetFollow.luau`):
  sin física ni coste de red. Los modelos son piezas simples, fáciles de cambiar por los tuyos.
- Todo lo decide el servidor (`ReplicatedStorage.Remotes.Pets`, el azar incluido) y se guarda
  con los datos del jugador (formato de guardado v2; los datos v1 se migran solos).
- Lógica pura y testeada en `src/shared/Pets.luau`; el panel está en `src/client/PetsUI.luau`.

> **Si algún día vendes huevos o monedas por Robux**, pasan a ser objetos aleatorios de pago:
> Roblox obliga a mostrar las probabilidades (ya se hace) y a comprobar con `PolicyService`
> (`ArePaidRandomItemsRestricted`) si el jugador puede comprarlos en su país.

## Minijuego: Torres del Caos

Plataforma morada a la izquierda del spawn: acércate y pulsa **F** (botón **B** del mando, o toca
el aviso en el móvil) para entrar o salir de la cola. Con 2 jugadores en cola empieza una cuenta
atrás de 6 s (en Studio basta con 1, para poder probarlo solo).

- Cada jugador aparece encima de una **torre con una cima de 3x3 bloques** (`TowerRound.TOWER_CELLS`),
  dentro del cráter de un volcán, lejos del hub (desde ahí no se ve la lobby). Las torres están demasiado
  separadas para saltar de una a otra.
- **El Núcleo:** en el centro de todas las arenas flota una losa de 3x3, un bloque más alta que las torres,
  con un cristal y un haz de luz. Quien esté encima recibe un **objeto gratis cada 4 s** (barra en el HUD):
  hay que hacer un puente hasta él y defenderlo.
- **Vista previa al colocar:** con Bloques, Plataforma o Escalera en la mano se ve un fantasma de cómo
  quedará: azul si se puede poner, rojo si choca. Con la Bomba se ve dónde cae y el radio de la explosión.
  Servidor y cliente usan la misma función (`TowerRound.buildCells`).
- **Apuntar** (`src/client/TowerAim.luau`): mantener **clic derecho** (L2 en mando, 🎯 en móvil) acerca la cámara, saca la
  mira y todo va a donde apunta. El cliente manda el punto por el remoto `TowerUse` y el servidor
  (`TowerItems.use`) comprueba objeto, ritmo, alcance y objetivo. Los bloques se ven al instante y se confirman después.
- Al empezar a todos les tocan **Bloques**, y después un objeto al azar cada pocos segundos
  (10 s al principio, 7 s al final). Se ven en el **inventario** del pie de la pantalla, con
  su dibujo en 3D y los usos que quedan; se eligen tocándolos o con las teclas 1-9:

  | Objeto | Probabilidad | Usos | Qué hace |
  |---|---|---|---|
  | Bloques | 28 % | 12 | manteniendo pulsado se construye sin parar delante de los pies; apuntando, donde está la mira |
  | Empujón | 16 % | 3 | empuja al jugador que tengas delante |
  | Plataforma | 13 % | 1 | crea un suelo de 3x3 bloques bajo tus pies |
  | Escudo | 10 % | 1 | nadie puede empujarte durante 10 s (ni bombas ni rayos) |
  | Escalera | 8 % | 2 | 4 escalones subiendo hacia donde miras |
  | Bomba | 6 % | 1 | vuela hasta donde apuntas (48 studs) y explota a los 0,6 s de caer: rompe bloques construidos y empuja (no a quien la lanza) |
  | Arpón | 6 % | 2 | dispara al rival que apuntas (hasta 60 studs) y lo trae volando hasta tu torre; se ve en rojo a quién darías |
  | Gancho | 6 % | 2 | te engancha a la torre, bloque o islote que apuntas (6-60 studs) y te lanza encima; se ve dónde aterrizas |
  | Cambiazo (épico) | 5 % | 1 | tú y el rival que apuntas os cambiáis de sitio (el Escudo lo para) |
  | Agujero negro (legendario) | 2 % | 1 | aparece donde apuntas, arrastra 4 s a los rivales cercanos y luego implosiona |

- **Arenas:** cada ronda las torres se colocan de una forma distinta a la anterior: **Anillo**,
  **Cuadrícula**, **Zigzag** (vecinos más cerca) o **Corona** (círculo con un islote de 3x3 en el centro).
  Están en `TowerRound.ARENAS` / `TowerRound.layout`, con tests para 1-12 jugadores.

- **La dificultad sube por niveles** (`src/shared/DifficultyManager.luau`):

  | Nivel | Desde | Lava | Objeto cada | Evento caótico cada |
  |---|---|---|---|---|
  | Calma | 0:00 | quieta | 10 s | 20 s (solo eventos suaves) |
  | El peligro despierta | 0:45 | +2 studs cada 5 s | 10 s | 18 s |
  | Caos | 1:30 | +3 studs cada 5 s | 8 s | 14 s |
  | Infierno | 2:05 | +3 studs cada 3 s | 7 s | 10 s |

  Al final de la ronda la lava pasa de largo la cima de las torres: hay que construir hacia arriba.
  Tocar la lava, caerse o morir te elimina.
- Gana el **último en pie**; si se acaban los 2:30, ganan todos los que sigan vivos.
- **Premio:** 120 s de tus ingresos al ganar (mínimo 100) y 15 s por participar (mínimo 10), así
  vale lo mismo al principio que al final del juego. Quien se va del juego a mitad de ronda no cobra.
- Al acabar, quienes han jugado ven un **panel de resultados** (puesto, tiempo aguantado y premio).

### Tiendas de monedas (puestos de la plaza)

Cada puesto tiene su tendero (Zara la Alquimista, Cuarzo el Joyero, Brasa la Herrera y Nido el Criador),
un escaparate con el objeto estrella girando, una alfombra de luz donde ponerse y un cartel que se ve desde
lejos. Los puestos de **Pociones** y **Cristales** abren un panel (`CoinShopUI`) donde se compra con monedas:
tarjetas con vista previa 3D y rareza a la izquierda, ficha del objeto girando a la derecha, tu saldo y la
**oferta del día** (un objeto un 30 % más barato, el mismo para todos, que cambia cada día UTC). Si te
alejas del puesto, el panel se cierra solo.

El precio son segundos de tus ingresos (sin contar la poción de monedas), con un mínimo de 500.

| Objeto | Tienda | Rareza | Precio | Qué hace |
|---|---|---|---|---|
| 🧪 Poción de monedas | Pociones | Épico | 300 s | x2 monedas durante 10 min |
| 🍀 Poción de suerte | Pociones | Raro | 240 s | huevos: la mejor de dos tiradas durante 10 min |
| Bloques de cristal / hielo / obsidiana / magma / neón | Cristales | Común → Legendario | 900–3600 s | aspecto de tus bloques en la ronda |
| Rastro de brasas / estelar / arcoíris | Cristales | Raro → Legendario | 1200–2700 s | rastro detrás de tu personaje |

- Comprar otra poción igual **alarga** su tiempo, hasta 60 min.
- Los cristales se compran una vez y se ponen o quitan cuando quieras.
- Todo lo decide el servidor (`ShopService`) y se guarda con el resto de datos (`progress.shop`).
- Las pociones activas salen con su cuenta atrás debajo del marcador.
- Catálogo, precios y oferta: `src/shared/Shop.luau`.

- **Botón ⚔️ JUGAR** (derecha de la pantalla) y **JUGAR OTRA** (resultados): entran en la cola desde cualquier
  sitio, sin volver andando a la plataforma morada.

### Mapas: Volcán, Glaciar y Tormenta

Mientras corre la cuenta atrás (10 s), los que están en la cola votan el mapa. Se cierra 3 s antes de empezar; los
empates van al azar y, sin votos, sale uno distinto del anterior.

| Mapa | Qué cambia |
|---|---|
| 🌋 Volcán | El clásico, sin peligros extra |
| 🧊 Glaciar | El suelo resbala y el bloque construido que pisas se rompe si pasas 3 s quieto (las torres, no) |
| ⛈️ Tormenta | Viento cada 9 s, avisado 2 s antes y siempre en otra dirección, y un rayo con aviso cada 14 s |

- **Reglas y ajustes:** `src/shared/TowerMaps.luau` (con tests). **Peligros:** `MapHazards`. **Decorado:** `MapScenery`.
- **En pantalla** (votación, luz, resbalón y flecha del viento): `TowerMapClient`. El escudo protege del viento.
- **Dónde están:** cada mapa tiene su sitio en el mundo; `TowerRound.setCenter` lleva la arena al elegido.

### Fantasmas, duelo final y Rey del Caos

- **👻 Fantasmas** (`GhostVote` + `ChaosEngine` + `SpectateUI`): quien cae pasa a ver la ronda siguiendo a los que
  quedan y, antes de cada evento, vota entre tres. Gana el más votado (los empates, al azar); sin votos, sale uno
  normal. Solo votan los eliminados de esa ronda: lo comprueba el servidor. Hace falta que quede algún jugador
  real en pie; si solo quedan bots, la ronda acaba.
- **👁 Ver ronda:** cualquiera en la plaza puede mirar la ronda en curso (sin votar). Moverse cierra la cámara.
- **⚔️ Duelo final:** cuando de 3 o más quedan 2, la lava sube sin parar hasta el tope en 75 s, los objetos llegan
  el doble de rápido y los finalistas reciben Empujón y Arpón. Ajustes: `TowerRound.DUEL_*`.
- **👑 Rey del Caos:** el jugador con más eliminaciones (mínimo 2) lleva una corona visible. Tirarlo da +50 % de
  premio (como mucho dos coronas por ronda). Ajustes: `TowerRound.KING_KILLS` y `BOUNTY_*`.

### Bots

Con pocos jugadores entran **rivales controlados por el juego** hasta completar 4 participantes (como mucho 3 bots). Con 4 jugadores reales no entra ninguno, y basta 1 jugador en la cola para empezar.

- **Qué hacen** (`src/shared/TowerBots.luau`, lógica pura con tests; `src/server/BotService.luau` los mueve):
  - suben poniendo bloques bajo sus pies cuando la lava se acerca;
  - tienden puentes hacia el jugador más cercano y lo empujan si lo tienen a tiro.
- **Juegan bien pero no perfecto:** reaccionan con retraso, a veces no ponen el bloque a tiempo y tienen bloques limitados (10, y +3 cada vez que se reparten objetos).
- **Les afecta todo:** Empujón, Arpón, Bomba y rayos. Tirar a un bot cuenta como eliminación (aviso, misión y premio extra).
- **No cobran ni cuentan para rankings.** Ganar una ronda en la que eras el único jugador real paga el premio de ganador, pero no suma victoria (así el ranking semanal sigue siendo entre personas).
- **Ajustes:** `TowerBots.TARGET_TOTAL`, `MAX_BOTS`, `BUILD_GAP`, `PUSH_COOLDOWN`… Para quitarlos, `TowerBots.ENABLED = false`.
- Son del servidor (`SetNetworkOwner(nil)`): ningún cliente puede moverlos.

### Modificadores de ronda y eliminaciones

Cada ronda sale con un **modificador** al azar (`TowerRound.MODIFIERS`), que se anuncia con un cartel al empezar:

| Modificador | Prob. | Qué cambia |
|---|---|---|
| 🏰 Clásica | 30 % | nada |
| 🎁 Lluvia de objetos | 15 % | los objetos llegan el doble de rápido |
| 👊 Pelea | 15 % | empiezas con un Empujón; solo salen objetos de ataque; premio ×1,25 |
| 🧱 Constructores | 15 % | empiezas con Plataforma y Escalera; más objetos de construir |
| 🪝 Ganchos | 12 % | empiezas con Arpón y Gancho; salen más |
| 💰 Premio doble | 8 % | premio ×2 |

**Eliminaciones:** si alguien cae a la lava en los 6 s siguientes a un Empujón, Bomba o Arpón tuyo, la eliminación es tuya. Cada una sube tu premio de la ronda un 25 % (máximo +100 %), sale en el registro de la esquina y en un cartel ("¡Doble eliminación!", "¡IMPARABLE!"). El servidor decide quién golpeó a quién; el premio sigue pagándose una sola vez por ronda.

**Sensación de juego** (`TowerFeel.luau`, solo cliente): los bloques caen rebotando, el arpón y el gancho suenan y dejan polvo, la cámara abre el campo de visión durante un vuelo, aterrizar fuerte sacude la pantalla y, cerca de la lava, suena un latido que se acelera.

**Lava:** la superficie usa dos texturas propias que se repiten y se desplazan (`assets/textures/lava_veins.png` y `lava_glow.png`, generadas con `assets/textures/draw_lava.ps1` y subidas a Roblox). Las usan la lava de la ronda, el lago del cráter y el mar de lava bajo la isla.

### Arquitectura (Core Survival)

| Módulo | Dónde | Qué hace |
|---|---|---|
| `RoundService` | servidor | ciclo espera → cuenta → ronda → resultados; cola, eliminaciones, entradas y salidas |
| `LavaService` | servidor | la pieza de lava de cada ronda y quién la toca |
| `TowerItems` | servidor | los objetos y su validación (celdas, alcance, tiempo entre usos, escudo) |
| `RewardService` | servidor | paga como mucho **un** premio por jugador y ronda |
| `PlayerDataService` | servidor | cambios de monedas, progreso y leaderstats sobre `PlayerStore` (no es otro guardado) |
| `WinsLeaderboard` | servidor | ranking global de victorias (OrderedDataStore `TowerWins`) |
| `Progression` | compartido | estadísticas, rachas y recompensa diaria (lógica pura, con tests) |
| `DifficultyManager` | compartido | niveles de dificultad (lógica pura, con tests) |
| `RoundResults` | compartido | clasificación de la ronda (lógica pura, con tests) |
| `Signal` | compartido | eventos para engancharse sin tocar la ronda |
| `ChaosEvents` / `ChaosEngine` | compartido / servidor | eventos caóticos (ver abajo) |
| `RoundResultsUI` / `TowerClient` | cliente | panel de resultados, cartel y marcador; no deciden nada |

Todo lo decide el servidor: la cola, el azar, dónde va cada bloque, a quién empujas, quién cae y
cuánto cobra. La única excepción es el empujón, que lo aplica el cliente del empujado (su personaje
lo mueve él): un tramposo podría ignorarlo.

**Engancharse a la ronda:** `RoundService` emite `roundStarted` (con el contexto de la ronda),
`roundTicked`, `roundEnded`, `playerEliminated` y `difficultyChanged`. Así lo hace el Chaos Engine, y
así se engancha cualquier sistema nuevo sin tocar la ronda:

```lua
RoundService.difficultyChanged:connect(function(roundId, level, levelIndex)
	-- p. ej. lanzar un evento caótico al entrar en "Caos"
end)
```

### Chaos Engine

Desde el segundo 20 hay **eventos caóticos**. Cada uno se anuncia 3 s antes (mensaje y cartel naranja
bajo el marcador) y nunca sale el mismo dos veces seguidas:

| Evento | Prob. | Desde nivel | Qué hace |
|---|---|---|---|
| Lluvia de bloques | 15 % | 1 | todos reciben un paquete de Bloques |
| Supersalto | 12 % | 1 | saltas el doble de alto durante 10 s |
| Vendaval | 12 % | 2 | 3 ráfagas en una dirección al azar (el Escudo protege) |
| Niebla | 7 % | 2 | 12 s de niebla espesa (solo visual, en cada cliente) |
| Terremoto | 9 % | 2 | 6 s de sacudidas: cada segundo cae el 8 % de los bloques construidos |
| Bloques frágiles | 9 % | 3 | un tercio de los bloques construidos se pone rojo y cae (las torres no) |
| Tormenta de rayos | 7 % | 3 | 10 s: un círculo rojo marca a un jugador y 1,6 s después cae un rayo que rompe bloques y empuja |
| Gran oleada | 6 % | 3 | la lava sube 8 studs de golpe durante 8 s |
| Cofre del caos | 13 % | 1 | cae un cofre a una distancia parecida de todos; el primero que llega se lleva un Cambiazo o un Agujero negro |
| Ruleta de torres | 10 % | 1 | todos los que pisan suelo (bots incluidos) cambian de sitio con otro |

(Probabilidades con todos los eventos disponibles; en los primeros niveles se reparten entre los que ya pueden salir.)

- **Cuándo y cuál:** `src/shared/ChaosEvents.luau` (catálogo, sorteo y reloj aviso → lanzamiento, con
  tests) y `chaosSeconds` en `DifficultyManager`.
- **Qué hace cada uno:** `src/server/ChaosEngine.luau`. Se engancha a las señales de `RoundService`
  (`roundStarted`, `roundTicked`, `playerEliminated`, `roundEnded`) sin tocar la ronda. Cada evento
  deshace lo que cambia al acabar, al acabar la ronda o cuando cae el jugador. Un fallo en un evento
  se registra en la consola y no tumba la ronda.
- **Añadir un evento:** una entrada en `ChaosEvents.EVENTS` y una función con el mismo id en
  `HANDLERS` de `ChaosEngine`. Si falta la función, el servidor avisa al arrancar.
- `ChaosEngine.eventStarted` avisa de cada evento (para sonidos, analíticas o logros).
### Progresión y retención

- **Estadísticas guardadas** (`src/shared/Progression.luau`, con tests): rondas, victorias, récord de
  tiempo y rachas de victorias. Se ven en el cartel del lobby y en el panel de resultados.
- **Racha de victorias:** cada victoria seguida sube el premio de ganar un 25 % (x1.25, x1.5… hasta
  x2). La racha se pone a 0 al empezar cada ronda y solo vuelve al ganar, así que salir del juego a
  mitad de ronda no sirve para protegerla.
- **Recompensa diaria** (día UTC), al entrar o al cambiar de día mientras juegas. Días seguidos suben la
  racha hasta 7 (1, 1.5, 2, 3, 4, 5 y 10 minutos de tus ingresos, mínimo 50 monedas); un día sin entrar
  la reinicia.
- **Ranking global de victorias:** columna **Wins** en la lista de jugadores (pestaña "Here") y un
  OrderedDataStore `TowerWins` con claves `User_{UserId}` para las pestañas **Friends** y **Global**.
  Para que Roblox las enseñe hay que registrarlo una vez: Creator Hub → tu experiencia →
  **Leaderboards** → crear con el data store ordenado `TowerWins` → activarlo.
- Guardado: `SaveData` v4 añade el bloque `progress` (los datos v3 se migran solos).
### Anti-trampas (vigilancia de movimiento)

Cada personaje lo mueve su propio cliente, así que el servidor no puede impedir una trampa, pero
la comprueba durante la ronda (`MovementGuard`, uno por ronda; reglas en `MovementRules`, con tests):

- **Empujones** (Empujón y Vendaval): se mandan al cliente para que se sientan al instante, y el
  servidor mira si el personaje se movió en esa dirección. Si no, toma el control del personaje un
  momento y aplica el empujón él mismo. Ignorarlo con trampas ya no sirve.
- **Teletransportes**: un salto imposible devuelve al jugador a su última posición válida al momento.
- **Velocidad**: ir más rápido de lo posible puede ser lag, así que hacen falta 3 avisos en 6 s.
- La velocidad máxima sale del `WalkSpeed` del servidor (un tramposo que lo cambia en su cliente no
  cambia ese valor) y se amplía un momento tras cada empujón.

Los avisos salen en la consola del servidor (`[MovementGuard] …`) y al final de cada ronda se
resume cuántos empujones aplicó el servidor y cuántas correcciones hubo.

No cubre todo: volar (fly hack) dentro de los límites de velocidad o atravesar paredes no se
detectan. Para eso está Server Authority de Roblox (`Workspace.AuthorityMode`), que obliga a
reescribir el movimiento y cambia varios ajustes del juego.
### Probarlo en Studio

1. Pulsa ▶ Play y camina hasta la plataforma morada (a la izquierda del spawn); pulsa **F**.
2. Tras 6 s apareces en una torre, quieto durante un "3, 2, 1" (`START_SECONDS`); la barra de arriba enseña nivel, jugadores, objeto, lava y tiempo.
3. Usa los objetos con clic (o la tecla de su hueco) y construye hacia arriba.
4. Al caer o al acabar el tiempo vuelves al hub y ves el panel de resultados.
5. Para probar empujones y el "último en pie" hacen falta 2 jugadores:
   *Test → Clients and Servers* con 2 clientes.
## Hub con vida

- **Pantalla en directo** (`LobbyService`): junto a la entrada de Torres del Caos. Durante una ronda enseña el
  nivel, el tiempo, a cuánto está la lava de la cima y quién sigue en pie o está en el Núcleo; si no hay ronda,
  cuántos hay en la cola; al acabar, el ganador. Usa las señales de `RoundService`.
- **Estatuas de los campeones:** sobre el tablón del ranking semanal, el top 3 con su avatar real en oro, plata
  y bronce. Los huecos vacíos son estatuas de piedra con "¿Tú?". Se actualizan cada minuto.
- **Erupción de la caldera** (`Eruption.luau`, con tests): cada 2,5 min la caldera avisa (8 s), estalla y lanza
  14 orbes alrededor. Quien toca uno primero cobra 8 s de sus ingresos (los dorados, 45 s). El servidor
  comprueba que estás al lado y fuera de una ronda.
- **Música de fondo** (`LobbyClient`): "Ambient Pads & Deep Sub Bass Calm" (Creator Store, gratis), en bucle con
  la Audio API. Baja de volumen durante las rondas. Para cambiarla, cambia `MUSIC_ASSET`.

## Identidad visual

Estilo propio de Torres del Caos: un hub volcánico que flota sobre un mar de lava, con
roca oscura de base y acentos vivos (naranja/rojo = peligro, amarillo = premio,
azul eléctrico = interfaz, morado = caos y rarezas altas). Todo con geometría nativa,
materiales de Roblox y partículas: no hay modelos ni imágenes subidas.

| Módulo | Dónde | Qué hace |
|---|---|---|
| `WorldDressing` | servidor | Iluminación (atardecer, sombras, atmósfera, nubes, viento, bloom), isla flotante con roca escalonada, mar de lava, plaza, caminos, farolas, la Torre del Caos, ruinas con braseros alrededor de la arena. Se construye al arrancar en `workspace.Decor` (no se ve en modo edición). |
| `Theme` | cliente | Paleta, fuentes y piezas de interfaz (paneles, botones, iconos, teclas). Una sola `UIScale` adapta todo a móvil, tablet y PC. Casi todos los iconos son del pack gratuito "Berry Basic UI" de AlgerDev (Creator Store 96940797507934). |
| `StoreAssets` | compartido | Modelos gratuitos de la tienda de Roblox guardados en el place (`ReplicatedStorage.StoreAssets`): las criaturas de "15+ Creature Pack" (Corvin_kp, 100345039086368) y los objetos de "Simulator Props Pack Vol. 2" (k40sk1ng, 128717411560134). No están en el repositorio: si faltan, se usan las versiones hechas con piezas. |
| `Creatures` y `CreatureMotion` | cliente y compartido | Qué mascota usa cada criatura y cómo mueve los huesos (alas, patas, cola). |
| `Effects` | cliente | Lava animada, viñeta de peligro, meteoritos, viento, temblores, explosiones ambientales, textos grandes y confeti. |
| `Announcer` | cliente | Aviso "¡EVENTO INMINENTE!" con icono, color por rareza, cuenta atrás y sonido; presentación especial para eventos legendarios. |
| `Sfx` | cliente | Sonidos con la Audio API, usando sonidos incluidos en Roblox. |

El servidor marca la decoración con etiquetas y cada cliente la anima (sin tráfico de red):
`ChaosSpin` (gira, atributo `SpinSpeed`), `ChaosBob` (flota) y `ChaosAmbientFx`
(explosiones ambientales de vez en cuando, solo cerca del jugador).

Para añadir decoración, hazlo en `WorldDressing` sin tapar la plaza, los caminos ni la
entrada del minijuego (`freeSpot`). La rareza y el icono de cada evento están en `ChaosEvents`.

Mejora opcional que solo puedes hacer tú: en Studio, *Lighting → Technology = Future*
para luces y sombras más realistas (no se puede cambiar desde un script).
## Tutorial (primeros minutos)

Cinco objetivos con premio para que un jugador nuevo sepa qué hacer desde el primer segundo:

| # | Objetivo | Guía | Premio (mín. o segundos de ingresos) |
|---|---|---|---|
| 1 | Juega tu primera ronda | entra solo en la cola; el botón JUGAR brilla | 100 · 60 s |
| 2 | Compra tu primera mejora | el botón de mejora brilla | 25 · 30 s |
| 3 | Consigue 5 mejoras | ídem, con barra de progreso | 60 · 60 s |
| 4 | Juega 3 rondas | el botón JUGAR brilla, con barra de progreso | 300 · 120 s |
| 5 | Abre tu primer huevo | gratis; el botón de mascotas brilla | 1000 · 300 s |

- **Pasos y premios:** `src/shared/Tutorial.luau` (con tests). Para añadir un paso, una entrada en
  `Tutorial.STEPS` con su comprobación `done`.
- **Servidor:** `TutorialService` comprueba el paso cada segundo con los datos reales, paga cada premio
  una sola vez (primero guarda el paso nuevo) y lo guarda en `progress.tutorial`. No empieza hasta que
  `Player.Presence` es `Connected` (en móvil puede haber un anuncio mientras carga).
- **Cliente:** `TutorialUI` muestra el panel, la guía y las celebraciones; "Saltar" pide doble pulsación.
- Quien ya había jugado antes de que existiera el tutorial (mejoras, rondas, huevos o rebirths) no lo
  repite.
- **Primera ronda:** quien nunca ha jugado entra en la cola a los 3 s de aparecer (`RoundService.join`).
- **La pantalla se abre poco a poco** (`src/shared/Unlocks.luau`, con tests): al entrar solo se ven las monedas y
  JUGAR; con 1 ronda, mejora y misiones; con 2, mascotas; con 3, rebirth, pase y logros. Quien acaba o salta
  el tutorial lo ve todo. Es solo presentación: los puestos y huevos de la plaza funcionan siempre.

## Social y competitivo

- **Logros (12) y títulos:** cada logro da un premio en segundos de ingresos (una sola vez) y desbloquea
  un título. El botón 🏅 de arriba abre el panel para elegir el título, que se ve sobre el personaje
  para todos (color según la rareza). Catálogo y reglas en `src/shared/Social.luau` (con tests).
- **Ranking semanal:** cada lunes a las 00:00 (UTC) empieza una semana nueva. Las victorias se apuntan
  en un `OrderedDataStore` por semana (`TowerWeek_<semana>`, clave `User_<UserId>`). El tablón del hub
  enseña el top 10 y cuánto falta para el reinicio. El top 10 de la semana anterior cobra su premio al
  volver a entrar (1.º: 1 h de ingresos, 2.º: 40 min, 3.º: 30 min, 4.º-10.º: 15 min) y el logro
  "Élite semanal".
- **Jugar con amigos:** +10 % de ingresos por cada amigo en el mismo servidor (hasta +30 %). Se ve junto
  a los ingresos (👥 +20 %). No cuenta para las ganancias offline.
- **Servidor:** `SocialService` apunta cada logro antes de pagarlo (nunca se paga dos veces), valida el
  título elegido y guarda todo en `progress.social`.

### Borrado de datos (RTBF) del ranking semanal

Cada semana es un data store ordenado distinto. Si recibes una petición de borrado, además de
`PlayerData` y `TowerWins`, borra la clave `User_<UserId>` de los `TowerWeek_*` recientes.

## Misiones diarias

Cada día (medianoche UTC) salen **3 misiones**, las mismas para todos ese día y de tipos distintos (`src/shared/Quests.luau`):

| Tipo | Ejemplos | Lo cuenta |
|---|---|---|
| 🗼 Rondas | Juega 3 / 6 rondas | `PlayerDataService.beginTowerRound` |
| 🏆 Victorias | Gana 1 / 2 rondas | `PlayerDataService.finishTowerRound` |
| 💥 Eliminaciones | Elimina a 2 / 5 rivales | `RoundService` (eliminación con crédito) |
| 🔆 Núcleo | Aguanta 15 / 40 s en el Núcleo | `RoundService` |
| 🥚 Huevos | Abre 2 / 5 huevos | remoto de mascotas |
| ⬆️ Mejoras | Compra 10 / 30 mejoras | remoto de mejoras |
| 🌋 Orbes | Coge 3 orbes de la caldera | `LobbyService` |

- **Premio:** cada misión paga unos minutos de tus ingresos (mínimo 200 monedas) en cuanto se cumple. Se apunta como cobrada antes de pagar: nunca se paga dos veces.
- **Cofre:** con las 3 hechas se abre el cofre del día (5 min de ingresos), +25 % por cada día seguido, hasta 7 días.
- **Dónde se ven:** botón 📜 en el marcador (con "1/3") y tablón en la plaza (suroeste, entre dos pilares). Pulsa F en el tablón para abrir el panel.
- **Añadir una misión:** una entrada en `Quests.POOL`. Si es de un tipo nuevo, llama a `PlayerDataService.quest(jugador, "tipo", cantidad)` donde pase.
- Se guarda en `progress.quests` con el resto de datos del jugador.

## Pase de temporada (gratis y premium)

Un camino de **30 niveles** que se sube jugando, con un premio gratis por nivel (`src/shared/SeasonPass.luau`). Debajo va la **fila premium**, de Robux.

- **Temporadas:** duran 30 días y son iguales para todos (salen de la fecha UTC; la 1 empezó el 21-12-2026). Para mover el inicio, cambia `FIRST_DAY`.
- **Experiencia:** ronda, victoria, eliminación, Núcleo, orbes, misiones y cofre del día (tabla `SeasonPass.XP`). Comprar mejoras o huevos no da.
- **Premios:** monedas (en segundos de ingresos), pociones, 4 cosméticos y 2 mascotas que solo salen aquí. Se cobran en el panel 🎟️, uno a uno o todos.
- **Nada se pierde:** si un premio no cabe (50 mascotas, poción al máximo) se cobra más tarde. Al acabar la temporada, lo ganado sin cobrar se paga solo. Un cosmético que ya tenías se cambia por monedas.
- **Fila premium** (`SeasonPass.PREMIUM`): 3 mascotas y 8 skins, una al comprarlo (nivel 1) y otra cada 3 niveles. Es un **pase de juego**: se paga una vez y vale para todas las temporadas. Si se compra tarde se cobra de golpe lo ya alcanzado. Un premio que ya se tiene de otra temporada no se repite, así que **conviene cambiar `PREMIUM` en cada temporada**. Quien lo tiene lleva 👑 y su título en dorado.
- **Sin ventaja en la torre:** las skins solo cambian el aspecto y las mascotas solo multiplican monedas.
- Los cosméticos exclusivos llevan `exclusive = true` en `Shop.luau`, y las mascotas `egg = "pase"` en `Pets.luau`.
- Se guarda en `progress.seasonPass`. El simulador de economía no lo tiene en cuenta.

## Monetización (Robux)

| Artículo | Tipo | Qué da |
|---|---|---|
| 💰 Monedas x2 | Pase | dobla los ingresos para siempre (también offline y en los premios) |
| ✨ Bloques dorados | Pase | tus bloques en Torres del Caos son dorados. Solo estético |
| 👑 Pase premium | Pase | abre la fila premium del pase de temporada, para siempre |
| 💰 Bolsa de monedas | Producto | 10 minutos de tus ingresos (mínimo 1.000) |
| 👑 Cofre de monedas | Producto | 1 hora de tus ingresos (mínimo 10.000) |

- **Los pases dan cosas concretas, nada al azar.** Las bolsas de monedas son distintas: con esas monedas se
  abren huevos, y Roblox lo cuenta como objeto aleatorio de pago. **Antes de poner sus ids** hay que ocultarlas
  a quien tenga `ArePaidRandomItemsRestricted` (`PolicyService`) y declararlo en el cuestionario de madurez.
- **Recibos seguros:** `MonetizationService` apunta cada recibo en los datos del jugador y **los guarda
  antes** de responder `PurchaseGranted`. Si el guardado falla responde `NotProcessedYet` y Roblox lo
  reintenta: una compra nunca se da dos veces ni se pierde.
- **Catálogo y reglas:** `src/shared/Monetization.luau` (con tests). Con `id = 0` un artículo no se
  enseña ni se vende; si ninguno tiene id, el botón 🛒 no aparece.

### Lo que tienes que hacer en Creator Hub

1. Creator Hub → tu experiencia → **Monetización → Pases**: crea "Monedas x2", "Bloques dorados" y "Pase premium"
   (icono 512×512 y precio). Copia el **id de cada pase**.
2. **Monetización → Productos para desarrolladores**: crea "Bolsa de monedas" y "Cofre de monedas" y
   copia sus ids.
3. Pega los 5 ids en `Monetization.PASSES` / `Monetization.PRODUCTS` (campo `id`) y sube el cambio.
4. Prueba en Studio: las compras de prueba no cobran Robux.

El **Pase premium** ya está creado y puesto (id 2129549161). No actives sus pruebas gratis en Creator Hub: el
juego no las cuenta como compra, así que quien la probase no recibiría nada.

## Lanzamiento

### Analíticas

`src/server/Analytics.luau` manda a Roblox (`AnalyticsService`) lo que el Creator Dashboard no mide
solo. Únicamente funciona en el juego **publicado** (en Studio no se registra nada) y los gráficos
salen unas 24 h después en Creator Dashboard → tu experiencia → **Analíticas**.

| Página del Dashboard | Qué verás |
|---|---|
| Economía (moneda `Coins`) | de dónde salen las monedas (`Income`, `TowerRound`, `EruptionOrb`, `Achievement`, `Daily`, `WeeklyRank`, `Offline`, tutorial, Robux) y en qué se gastan (`Upgrade`, `Rebirth`, `Egg_*`, `Zone_*`) |
| Embudos → Onboarding | cuántos jugadores nuevos llegan a cada paso del tutorial (1 = entra, 2-6 = cada objetivo) |
| Embudos → `TorresDelCaos` | cola → empieza la ronda → aguanta 1 minuto → gana |
| Eventos personalizados | `RoundResult` (segundos aguantados, con resultado y nº de jugadores) y `PetHatched` (rareza, huevo y mascota) |

Jugadores, retención, Robux y rendimiento ya los mide Roblox sin código. Los ingresos de cada segundo y
las mejoras se juntan y se mandan una vez por minuto para no pasar del límite de eventos.

### Ajustes del jugador

Botón ⚙️ en el marcador: **Música** y **Sonidos** (100 % / 50 % / silencio) y **Efectos**
(Automático / Completos / Reducidos). "Automático" reduce los efectos en pantallas táctiles: sin
temblores de cámara, destellos suaves, menos confeti y partículas del mapa al 30 %. Se guardan con el
progreso del jugador (`progress.settings`, validado por `src/shared/Settings.luau`).

### Lista de lo que tienes que hacer tú antes de publicar

1. **Iluminación:** Explorer → `Lighting` → *Technology* = **Future** (no se puede poner por script).
2. **Productos con Robux:** crea los 3 pases y los 2 productos y pega sus ids (ver "Monetización").
3. **Página del juego** (Creator Hub → tu experiencia → *Configurar*):
   - nombre y descripción (qué es, cómo se juega, que es gratis);
   - **icono** 512×512 y **miniaturas** 1920×1080 (capturas del hub volcánico, una ronda con lava y
     la animación de abrir huevos);
   - género y **cuestionario de madurez** (obligatorio para salir en búsquedas);
   - dispositivos: ordenador, móvil, tablet y consola.
4. **Acceso:** en *Permisos* pon el juego en **Público** cuando quieras abrirlo.
5. **Datos:** activa *Allow HTTP Requests* solo si lo necesitas (el juego no lo usa) y deja
   *Enable Studio Access to API Services* desactivado en el juego público si no vas a probar en él.
6. **Prueba final** con *Test → Clients and Servers* (2-3 jugadores) y en un móvil real.
7. **Después de publicar:** revisa las analíticas pasados 2-3 días. Lo más útil es en qué paso del
   tutorial se va la gente y si los casuales llegan al primer rebirth.

## Mascotas y torre

Las mascotas multiplican los ingresos y se lucen en la ronda, pero **no dan ventaja en Torres del Caos**: un
jugador nuevo y uno veterano empiezan igual. Las pociones tampoco: solo dan monedas o suerte en los huevos. El primer huevo Básico es gratis.
Hay cinco huevos, todos en el Santuario de la lobby: Básico, Hielo, Bosque, Lava y Tormenta.

## Simulador de economía

Simula miles de jugadores durante 30 días usando el `Economy.luau` **real** del juego, así que
lo que simula es exactamente lo que se ejecuta en Roblox.

```powershell
lune run sim/run.luau                     # informe por perfil de jugador
lune run sim/run.luau --check             # además falla si no se cumplen los objetivos (lo usa el CI)
lune run sim/run.luau --players 5000 --days 14 --seed 7
lune run sim/run.luau --set OFFLINE_RATE=0.1   # prueba un valor sin editar Economy.luau
lune run sim/run.luau --sin-mascotas           # compara sin mascotas
lune run sim/sweep.luau                   # prueba cientos de combinaciones y lista las mejores
```

- **`sim/Archetypes.luau`**: perfiles de jugador (casual, regular, hardcore): sesiones al día,
  duración, eficiencia y cuándo dejan de comprar mejoras para ahorrar. Ajústalos con tus analytics.
- **`sim/Targets.luau`**: objetivos de diseño (horas hasta el 1er rebirth, muros, inflación…).
- Las sesiones se reparten a lo largo del día y, al volver, cada jugador cobra las ganancias
  offline (`Economy.offlineEarnings`), igual que en el servidor real.
- **`sim/sweep.luau`**: barrido de parámetros. Edita `GRID` para explorar otros valores; no toca
  `Economy.luau`, copia a mano los que elijas.

Métricas clave del informe:

| Métrica | Qué significa |
|---|---|
| 1er rebirth h | horas **de juego** (no de calendario) hasta el primer rebirth |
| muro pre-rebirth | mayor tramo jugando sin poder comprar nada antes del 1er rebirth: donde se abandona |
| muro total | lo mismo en todo el horizonte; si es enorme, se ha acabado el contenido |
| % economía desbocada | jugadores cuyos números crecen sin control (mejoras que rinden tanto como cuestan) |

## Regla de oro

Lune no es Roblox: no tiene `game`, `Instance` ni servicios. Pon la lógica de verdad
(economía, daño, cooldowns, validaciones) en módulos **puros** dentro de `src/shared`, sin
`require` a otros módulos de Roblox, y deja los scripts del servidor y del cliente como
"pegamento" fino que llama a esos módulos. Así casi todo lo importante queda cubierto por tests.

## Añadir un test

1. Crea `tests/MiModulo.spec.luau` (copia `Economy.spec.luau`).
2. Regístralo en `tests/run.luau` (lista `SPECS` + `require`).
   Si lo olvidas, el CI falla y te lo dice.
