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

## Simulador de economía

Simula miles de jugadores durante 30 días usando el `Economy.luau` **real** del juego, así que
lo que simula es exactamente lo que se ejecuta en Roblox.

```powershell
lune run sim/run.luau                     # informe por perfil de jugador
lune run sim/run.luau --check             # además falla si no se cumplen los objetivos (lo usa el CI)
lune run sim/run.luau --players 5000 --days 14 --seed 7
lune run sim/run.luau --set OFFLINE_RATE=0.1   # prueba un valor sin editar Economy.luau
lune run sim/sweep.luau                   # prueba cientos de combinaciones y lista las mejores
```

- **`sim/Archetypes.luau`**: perfiles de jugador (casual, regular, hardcore): sesiones al día,
  duración, eficiencia y cuándo dejan de comprar mejoras para ahorrar. Ajústalos con tus analytics.
- **`sim/Targets.luau`**: objetivos de diseño (horas hasta el 1er rebirth, muros, inflación…).
- Las sesiones se reparten a lo largo del día y, al volver, cada jugador cobra las ganancias
  offline (`Economy.offlineEarnings`). En el servidor real hace falta guardar `os.time()` al salir
  (DataStore) para calcular el tiempo fuera.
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
