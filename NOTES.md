# Ocean Squirrel: bitácora

Notas de sesión, de la más reciente a la más vieja. Las direcciones son del `main.dol` de `R8IE78`.
Los nombres de funciones vienen de `ToS-Decomp-Wii/config/R8IE78/symbols.txt`.

## Sesión 2026-12-14 (noche): alarmas, pantalla legal e input

- Las corridas no eran deterministas: 9, 13 o 25 lecturas DI con el mismo binario. Todos los hilos menos
  el principal dormían en `OSSleepTicks`; el de I/O en `IO::DVDWrap::Read → FileHandleData::WaitForCallback`.
  Los callbacks del DVD sí llegaban (`cb=0x8054A5A0`, resultado 1).
- Con `[DECfire]` cada 2 000 disparos: el decrementer **disparó 12 veces en el arranque y nunca más**.
  **Causa:** en `ios.cpp`, el camino de "Context restore" hacía `ctx.dec_written_tb = ctx.read_timebase()`
  en cada restauración (miles por segundo), así que la cuenta regresiva nunca llegaba a cero y ninguna
  `OSAlarm` disparaba. Un hilo cuyo callback llegaba antes de dormirse seguía; si se dormía primero, nunca despertaba.
  **Fix (solo runtime):** no tocar el decrementer al restaurar contexto.
- Después: el decrementer dispara decenas de miles de veces, **700–850 lecturas DI**, cientos de miles de
  draws y >100 shaders. **La pantalla legal/copyright se dibuja bien** (fuentes, texturas, TEV).
- Luego corre Scaleform (`GRendererWiiImpl::DrawIndexedTriList`) y ~2 min después vuelve la pantalla legal:
  *attract loop*. Casi seguro la pantalla de título espera input.
- Las capturas de `NWII_SCREENSHOT` leen el EFB, no el XFB: en los tramos de render a textura salen
  cuadrantes o rectángulos sueltos (cuadrante blanco, barras azules) que no son lo que se ve en la tele.
- **Input:** `IO::PadNative::Poll` (`0x801DDCF0`) llama a `KPADRead` (`0x8055DCF0`, thunk de `KPADiRead`),
  `WPADProbe` (`0x80588250`) y `PADRead` (`0x8057A640`). Ninguno estaba enganchado (el análisis no los nombra).
  Nuevo HLE en `pad.cpp`: `KPADStatus` completo (Wii Remote + Nunchuk, `dev_type=1`, `wpad_err=0`,
  `dpd_valid_fg=2`), `WPADProbe` (canal 0 conectado) y `NWII_PRESS=<desde>-<hasta>=<máscara hex>`
  (segundos) para presionar botones en headless. Teclas: Z=A, X=B, Enter=+, flechas, WASD=stick, C/V, H=Home.
- Cambio en el recompilador (aprobado): declarar todos los handlers de `[hle_hooks]`. Hooks en
  `recomp_config.toml`. Este build también trae los fixes de punto flotante (aprobados).
- Percance: `/tmp` es tmpfs (RAM). Las capturas cada 300 presentaciones (~8 000/s offscreen) llenaron 11 GB.
  Nuevo `NWII_SCREENSHOT_EVERY=<n>`.

## Sesión 2026-12-14 (tarde): ¡primeros frames!

- El build con el fix del acarreo **lee el disco**: 25 lecturas DI en 2 min (`boot.ini`, `domainUID.dir`, paquetes).
- Nuevo cuelgue: `DCFlushRange` llamado desde `Graphics::TextureRenderTargetWii::Finish` (`0x801CD3C0`)
  con un tamaño sano (`0x8000`, el campo `+344` del objeto), pero el puntero recorría los 4 GB.
  Con `ctr` en las muestras: `r4=0x28` (2 vueltas) pero `ctr=0xFFFEC8E7`. El `bdnz` dio la vuelta desde 0.
- `NWII_WATCH` sobre el `CTR` guardado del hilo principal (`OSContext 0x807E8818 + 0x88`) mostró
  `= 0x0 pc=0x8056df84`: el runtime guardó el contexto con `CTR = 0` y el PC en el `bdnz`.
  **Causa:** `DCFlushRange`/`DCStoreRange` terminan con `sc` (sync). `handle_syscall` atendía
  interrupciones pendientes ahí, pero el código generado no actualiza `ctx.pc` antes de `sc`, así que
  el PC seguía en el `bdnz`. Al reanudar, `bdnz` decrementa 0 → `0xFFFFFFFF`.
  **Fix (solo runtime):** un `sc` desconocido ya no atiende interrupciones; se atienden en el siguiente branch.
  Además, el código generado ignora el valor de retorno de `handle_syscall` (pendiente de arreglar en el recompilador).
- Después del fix: **el FIFO trae triángulos** (3–4 draws por frame, 30 vértices, VAT 2). Las capturas
  (`SDL_VIDEODRIVER=offscreen NWII_SCREENSHOT=<prefijo>`) muestran un fundido negro → blanco en 14 pasos,
  blanco sostenido y blanco → negro. Solo se ve el color plano: lo que va encima (¿logos?) no aparece.
- Hallazgo aparte: el fallback del dispatcher (`UNKNOWN DISPATCH TO 0x8057247c`, `OSRestoreInterrupts+0x1C`)
  toma la **primera** función cuyo rango contiene la dirección, y `g_func_bounds` le da a
  `GWaitConditionImpl::AlarmHandler` (`0x8050D8C0`) un final de `0x80576798`. Funciona porque esa función
  trae una copia del mismo código, pero conviene elegir el rango más ajustado.
- `draws_snap` en `[GXPROF]` no sirve para contar draws (se reinicia y solo cuenta snapshots): usar `NWII_FRAMESIG`.

## Sesión 2026-12-14: auditoría del recompilador

Antes de probar el fix del acarreo se revisaron todas las instrucciones aritméticas, de
comparación, de punto flotante y paired singles. Cada caso se contó contra los sitios reales
de `main.dol` (escaneando sus secciones de texto).

### Entera (en el build de hoy)

| Instrucción | Sitios | Bug | Fix |
|---|---|---|---|
| `andis.` | 17 | No actualizaba CR0 | Pone lt/gt/eq/so (`andi.` ahora también pone so) |
| `ps_res`, `ps_rsqrte` | 22 + 22 | Sin implementar: `exit(1)` | Recíproco y raíz recíproca en los dos slots |
| `mulli` | 5 042 | Overflow con signo en 32 bits (UB) | Multiplicación en 64 bits |
| `divw` | 267 | `INT_MIN / -1` da SIGFPE en x86 | Guard; el resultado es indefinido en PPC |

Revisadas y correctas: `addze`, `addme`, `subfze`, `subfme`, `adde`, `subfe`, `cmpi`, `cmpli`, `cmp`,
`cmpl`, `srawi`, `slw`, `srw`, `extsb`/`extsh`, `rlwinm`/`rlwimi`.
No aparecen en el juego (o es data): `rlwnm` (1 sitio), `psq_lux`/`psq_stux`, las formas XO con `OE=1`.
Al intérprete solo llegan palabras `0` (datos dentro de funciones).

### Punto flotante (escrito en el código fuente, aún no compilado)

| Qué | Sitios | Bug |
|---|---|---|
| Op 59 (`fadds`, `fmuls`, …) y `frsp` | ~41 000 | En Broadway el resultado se escribe en ps0 **y** ps1; aquí solo en ps0 |
| `fctiwz` | 1 062 | En x86 el overflow siempre da `INT_MIN`; el PPC satura a `INT_MAX`/`INT_MIN` |
| `fmadd`/`fmsub`/`fnmadd`/`fnmsub` (dobles) | 49 | No eran fusionados (dos redondeos) |
| `psq_l`/`psq_st` | — | La escala GQR de 6 bits se leía sin signo |
| `psq_st` cuantizado | — | Sin saturación (256 → 0 en `u8`) |

Revisados y correctos: `fsel`, `fcmpu`/`fcmpo` con NaN, `ps_sum0/1`, `ps_muls0/1`, `ps_madds0/1`,
`ps_merge*`, `ps_sel`, `ps_cmp*`, cargas/guardados con y sin update, `mtspr`/`mfspr` de GQR y el
guardado de ps1/GQR en el cambio de contexto (`OSContext` `+0x1A4`, `+0x1C8`).
No hay formas con Rc, ni `stfiwx`, ni X-form con `rA = 0` en las cargas FP.

Pendiente: los resultados de `ps_*` no se redondean a precisión simple (solo afecta la precisión).

## Sesión 2026-11-22 (noche): el disco nunca se leía

- Los ~700k writes al FIFO de GX eran una pista falsa: el FIFO se decodifica limpio
  (`tools/gxdecode.py`) y solo trae estado, clears y ~2 400 copias del EFB, que es lo que
  dibuja una pantalla de carga negra.
- El hilo principal se atoraba en `zMainInit → zSceneLoadPackFile → xSTPreLoadScene →
  Loader::DomainDirMgr::PackFilePath → Directory::FindEntry` con un directorio NULL
  (el count leía `"R8IE"` de `0x80000000`).
- `DVDOpen` funcionaba para `./boot.ini`, `./domainUID.dir` y `./sb09.ini`, pero nunca hubo una lectura DI (`0x71`).
- **Causa: bug de acarreo.** `addic` sumaba el inmediato negativo como 64 bits con signo, así que
  `x + -1` nunca acarreaba (3 102 sitios). `Loader::CheckIsOk` (`addi -2; addic -1; subfe` = `status != 2`)
  devolvía 0, `WholeFile::Update` iba al estado de error y `BootStrapper::BootStrap` descartaba
  los archivos. Además, `subfic` nunca ponía CA (1 591 sitios) y `sraw` tampoco.
- Se encontró con `NWII_WATCH` sobre el estado de `WholeFile` (`0x91B04B60`) y el de `MediaObject` (`+8`).

## Sesión 2026-11-22 (tarde): el motor arranca

- Llamadas a punteros nulos en `0x803C976C`/`0x803C922C`: `lwarx`/`stwcx.`/`stfiwx`/`*brx` usaban
  `r0` cuando `rA = 0` (debe ser un 0 literal). Los incrementos atómicos de refcount escribían un
  byte desfasado y rompían punteros de vtable (`0x8081AF48 → 0x0181AF48`). Se arregló con un helper `x_ea()`.
  `dcbz` ahora pone el bloque en cero.
- Espera en `0x805189B0` (`BTA_Init`): falta el HLE de Bluetooth (`oh1`). Se agregó el workaround
  `NWII_FORCE_WPAD_READY=1` (**deuda técnica**).
- Al regenerar se reescribió `CMakeLists.txt` y se perdió `hle_shims.cpp` (`func_80338E80` sin definir).

## Sesión 2026-11-22 (mañana): audio y DSP

- La espera en `0x8050E604` no era VI: era `AISCNT` (`+0x6C08`) en el espejo Wii del AI
  (`0xCD006C00`), dentro de `__AI_SRC_INIT`. `hw_ipc.cpp` se tragaba todo `0xCD00xxxx`.
  Fix: región espejo del AI y bits correctos de `AICR`.
- Espera en `0x80510E00` (`__AXOutInitDSP`): el despacho de interrupciones elegía siempre VI
  (pendiente, sin handler). Ahora elige la primera fuente pendiente que **tenga** handler.
- Los otros espejos (DI `0xCD006000`, SI `0xCD006400`, EXI `0xCD006800`) siguen tragados por IPC.

## 2026-09-24 → 2026-11-21: inicio

- Estudio en Ghidra de la versión PSP (notas en `docs/archive/`), y después cambio a la Wii como objetivo de largo plazo.
- Se reescribió el README siguiendo el estilo de Ocean Crab.
