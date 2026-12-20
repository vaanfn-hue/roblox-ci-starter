# roblox-ci-starter

Plantilla de proyecto Roblox con CI: formato, lint, tests unitarios y build en cada push.

## Qué comprueba el CI

| Paso | Herramienta | Falla si… |
|---|---|---|
| Formato | StyLua | el código no está formateado |
| Lint | Selene | hay globales, variables sin usar o APIs mal usadas |
| Tests | Lune | falla un test o hay un `*.spec.luau` sin registrar |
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
```

## Regla de oro

Lune no es Roblox: no tiene `game`, `Instance` ni servicios. Pon la lógica de verdad
(economía, daño, cooldowns, validaciones) en módulos **puros** dentro de `src/shared`, sin
`require` a otros módulos de Roblox, y deja los scripts del servidor y del cliente como
"pegamento" fino que llama a esos módulos. Así casi todo lo importante queda cubierto por tests.

## Añadir un test

1. Crea `tests/MiModulo.spec.luau` (copia `Economy.spec.luau`).
2. Regístralo en `tests/run.luau` (lista `SPECS` + `require`).
   Si lo olvidas, el CI falla y te lo dice.
