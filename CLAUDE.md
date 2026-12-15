# Ocean Squirrel: guía para Claude

Recompilación estática (AOT) de **SpongeBob's Truth or Square** (Wii, `R8IE78`)
con **NWiiRecomp**. El código PowerPC de `main.dol` se traduce a C++ antes de compilar,
y el runtime HLE de NWiiRecomp emula el SO, IOS y el hardware de la Wii.

Es el proyecto hermano de [Ocean Crab](https://github.com/santiagoarce-rgb/OceanCrab)
(la versión de PSP, ya jugable de principio a fin). **Ocean Squirrel sigue el mismo
camino, las mismas fases y las mismas reglas que Ocean Crab.**

## Dónde está el código

Este repositorio es la **bitácora y la documentación**. El trabajo se hace en una copia de NWiiRecomp:

| Ruta | Qué es |
|---|---|
| `~/projects/NWiiRecomp/` | Recompilador (`nWiiRecomp/`), runtime (`nWiiRuntime/`) y analizador |
| `~/projects/NWiiRecomp/build/recompiled/` | Proyecto generado: `output.cpp` (~11M líneas), su runtime y el ejecutable |
| `~/projects/NWiiRecomp/SESSION_HANDOFF.md` | Traspaso entre sesiones (estado, protocolo de regen, trampas) |
| `~/projects/ToS-Decomp-Wii/config/R8IE78/symbols.txt` | 41k símbolos del mismo `main.dol` |
| `patches/nwiirecomp/` (aquí) | Los cambios a NWiiRecomp, como diffs contra `595f176` |
| `tools/` (aquí) | `sym.py`, `dol2asm.py`, `gxdecode.py` |

## Reglas de trabajo

- **Nunca subir datos del juego**: imágenes de disco, `main.dol`, `sys/`, `files/`,
  `output.cpp` ni volcados de frames. Es el código derivado del ejecutable (copyright).
- **No copiar código con licencias incompatibles.** Dolphin (GPL) sirve como referencia
  de comportamiento, no para copiar ni adaptar su código.
- **Explicar antes de tocar el recompilador** (`nWiiRecomp/src/recompiler.cpp`) o
  `cpu_context.h`: describir el cambio y por qué, y esperar el visto bueno. Cada cambio
  obliga a regenerar y recompilar (~48 min, ~20 GB de RAM; usar `-j4`).
- **Commits chicos** con Conventional Commits y scope (`fix(recomp): …`, `feat(gx): …`,
  `docs: …`). Explicar el *porqué* en el cuerpo.
- Preferir arreglos específicos del juego (hooks HLE, código del perfil) sobre cambios al
  framework, salvo que el bug sea genérico; esos son candidatos a upstream.
- **NWiiRecomp no es nuestro**: `origin` es el repo de BlackLine Interactive, nunca hacer push ahí.
  Después de cambiar código, volver a exportar los diffs a `patches/nwiirecomp/`.
- Su licencia aplica a todo lo que derive de él: atribución, no comercial, mismas condiciones
  para obras derivadas y **prohibido usar su código para entrenar IA**.
- Los workarounds (forzar estados, fingir resultados) son **deuda técnica**: marcarlos así.
- `NOTES.md` es la bitácora de sesiones, en español: leerla para tener contexto y anotar ahí los hallazgos.
- El usuario usa **fish**; los comandos que ejecute Claude pueden ser bash.

## Compilar y correr

```bash
cd ~/projects/NWiiRecomp
cmake --build build --target nwiirecomp -j8          # el recompilador
cd build/recompiled && cmake --build build -j4        # el juego (~48 min si cambió output.cpp)

NWII_HEADLESS=1 NWII_SAMPLE=1 NWII_FORCE_WPAD_READY=1 timeout 120 \
  ./build/SpongeBobTruthOrSquare "<extracción de Dolphin>/DATA" > run.log 2>&1
```

La ruta del juego es la carpeta `DATA/` (la partición) de una extracción hecha con Dolphin.
Las variables de entorno están en [`docs/ENVIRONMENT.md`](docs/ENVIRONMENT.md).

**Trampa: hay dos copias del runtime.** Lo que se compila es `build/recompiled/nWiiRuntime/`.
Al regenerar, `nwiirecomp` sobrescribe esa copia y `CMakeLists.txt` (y quita
`hle_shims.cpp`). El protocolo de respaldo y restauración está en `SESSION_HANDOFF.md`.

## Fases del proyecto (las mismas que Ocean Crab)

1. **Bring-up** 🚧 *actual*: boot → hilos → lectura del disco → **primer frame** (FIFO de GX → draws →
   presentar) → audio → input → menú → gameplay → que se pueda terminar.
2. **Corrección**: código traducido fiel y sin workarounds (WPAD forzado, hacks de VI), con el recompilador auditado.
3. **Entender el código**: el mapa de símbolos ya existe (decomp); faltan las estructuras (jugador, cámara, cargador).
4. **Extras**: menú F1, alta resolución, 60 FPS, remapeo, guardado.
5. **Co-op**: local en pantalla dividida, después online con un mundo compartido.
6. **Plataformas**: un launcher que compile el juego desde el disco del usuario (AppImage, Windows).

## Estado actual (2026-12-15)

- Pasa el init de OS, IOS, AI, DSP/AX y WPAD (forzado), y arranca los hilos del motor.
- **Lee el disco** (fix del acarreo) y **dibuja sus primeros frames**: un fundido negro → blanco → negro
  hecho con geometría GX (fix del `sc` que atendía interrupciones con un PC viejo).
- Con el fix del decrementer (las alarmas no disparaban) carga cientos de archivos y **dibuja la pantalla legal**;
  luego Scaleform y la intro se repite (*attract loop*).
- Input: `KPADRead`/`WPADProbe` en HLE con `[hle_hooks]`. En headless: `NWII_PRESS=<desde>-<hasta>=<máscara hex>`.
- **Lockstep por defecto** (GPU en el reloj virtual; `NWII_LOCKSTEP=0` lo apaga) y sincronización del FPU
  perezoso (`hle_sync_fpu_owner`): se fue el cuelgue de la tabla hash y las corridas son idénticas.
- Bloqueo: **velocidad** (~30 M instr/s, `-O1`; el video Bink va a ~1 frame/s), frames Bink como bloques, y
  A en la UI lanza `OSExecl("/sys/mpls_movie/player.dol")`, que cuelga. Plan en `NOTES.md` (investigación).
- La auditoría del recompilador (2026-12-14) arregló `andis.`, `ps_res`/`ps_rsqrte`, `mulli` y `divw`.
  Los fixes de punto flotante están aprobados y probados inocentes; se restauran en la próxima regeneración.
- Para contar draws usar `NWII_FRAMESIG`; para capturas, `SDL_VIDEODRIVER=offscreen NWII_SCREENSHOT=<prefijo>`
  (nunca abrir una ventana en el escritorio del usuario).

## Depurar

- **Sospechar primero del recompilador**: hasta ahora todos los cuelgues raros vinieron de ahí.
- Muestrear con `NWII_SAMPLE=1 NWII_STACKSAMPLE=1` y traducir PCs con
  `python -I tools/sym.py <symbols.txt> <pc> ...`.
- Vigilar una palabra de memoria con `NWII_WATCH=<hex>` para seguir máquinas de estado.
- La dirección 0 se lee como `0x80000000`. Un valor `0x52384945` (`"R8IE"`) significa que algo es NULL.
