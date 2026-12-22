# Ocean Squirrel: bitácora

Notas de sesión, de la más reciente a la más vieja. Las direcciones son del `main.dol` de `R8IE78`.
Los nombres de funciones vienen de `ToS-Decomp-Wii/config/R8IE78/symbols.txt`.

## Sesión 2026-12-22: ¡Pantalla de título completa y menú con cursor! (solo runtime)

- **Diagnóstico del bloqueo anterior** (el menú solo dejaba el fondo azul/tiki): eran **dos bugs genéricos de GX** + un collision de direcciones MEM2:
  1. **TexGen (`XF 0x1040`) y matrices de textura (`renderer_gl.cpp`, `gx_command.h`, `fifo_parser.cpp`):** Scaleform dibuja con `XF 0x1040 = 0x00000004` (`sourcerow = 0 = GX_TG_POS`, `inputform = 1 = ABC1`) y transforma con las matrices reales en `posMatrices[30*4]`. El renderer siempre usaba `vertexTexCoord` (vacío) × `uTexMtx` identidad. Ahora guarda `raw_pos`/`raw_norm` antes de pre-transformar, soporta `GX_TG_POS`/`GX_TG_NRM`/`GX_TG_TEX0..7` (corregido el offset hardware `5..12 = TEX0..7` y `2 = COLORS`) y multiplica por `posMatrices[ti*4]` (`m[0]*s + m[1]*t + m[2]*r + m[3]*q`). Con eso apareció de inmediato el fondo tiki (`401` colores).
  2. **Máscara MEM2 en `TextureCache` (`texture_cache_gl.cpp`):** `register_efb_texture`/`find_efb_texture` usaban `0x01FFFFFF` (24 MB de GameCube), haciendo colisionar `MEM2` (`0x10xxxxxx`) con `MEM1` (`0x00xxxxxx`). Cambiado a **`0x1FFFFFFF`** (físico de Wii).
  3. **Bug crítico en `tev_shader_gen.cpp` (el que dejaba todo en cuadros negros):** el bucle `for (int i = 0; i < numTevs; ++i)` declaraba `cIn`, `cBias`, `cOut`, `aIn`, `aBias` y `aOut` **sin llaves `{ ... }`**. **Todos los shaders de 2 o más etapas (`tev >= 2`, 101 de los 112 draws del menú)** fallaban al compilar GLSL (`redefinition of 'cIn'`), dejaban `uTex=(-1,-1)`, devolvían `GL_INVALID_OPERATION (0x502)` y OpenGL se quedaba con el shader anterior de 1 etapa ignorando `uTex1` (la máscara alfa `I4`). Envolver cada etapa TEV en `{ ... }` bajó los errores de link a **0** y subió la imagen de `1` color a **`54,364` colores**.
  4. **Extras limpios (`gx_state.h`, `renderer_gl.cpp`):** agregados `BP 0xF6..0xFD` (`TEV_KSEL`) y `XF 0x40..0x47` (`TexGen`) a `GetShaderHash()`; `glActiveTexture(GL_TEXTURE0)` antes de `glBindTexture` en copias EFB→textura y `glActiveTexture(GL_TEXTURE0 + i)` antes de `get_texture()`; siempre enviar `glUniform1i(uTex[i], i)`; diagnóstico `[SHADER LINK FAIL]` si algún programa falla al enlazar.
- **Resultado visual (verificado en offscreen):**
  - Pantalla legal sobre el fondo tiki polinesio.
  - Animación completa de entrada: Bikini Atoll (nubes y palmeras reflejadas en el agua) → burbuja de **THQ** con medusa → **Heavy Iron Studios** con el barco del Holandés Errante → Fondo de Bikini (casa de Calamardo y piña de Bob Esponja).
  - **Pantalla de título completa:** *SpongeBob's Truth or Square — PRESS THE A BUTTON to start* y aviso de `Press (+) to view the Wii MOTIONPLUS instructional Video`.
  - Al presionar **`A`** (`t=42` en `run10`), el título desaparece, los draws pasan de `98` a `108–109` y aparece la **mano amarilla de Bob Esponja (`wiiCursors`)**.
- **Siguiente paso:** en la pantalla con la mano amarilla (`run13.log`), los 3 botones circulares del menú (`#72..#89`, cada uno con burbuja `128/256/512` + icono `tg0=0x280`) están dibujados en `y = [0.97..1.99]` — justo **debajo** del borde inferior `y = +1.0`. Revisar si esperan una transición/animación, si el `A` doble los desplazó, o si hay un tema de escala/aspecto `4:3` vs `16:9` en Scaleform.
- **Parche:** `0005-scaleform-tev-texgen-and-mem2-fixes.diff`. La serie `0001–0005` aplica limpio sobre `595f176` (verificado con `git apply`).

## Sesión 2026-12-17: el menú principal (solo runtime)

- **Bink sin regen:** `sb09.ini` trae `NoMovies = 0`. Nuevo `NWII_OVERRIDE_DIR=<dir>` (virtual_disc.cpp): un archivo
  en `<dir>/<ruta del disco>` reemplaza al del disco si tiene el mismo tamaño. Con un `sb09.ini` con `NoMovies = 1`
  (fuera del repo: es derivado del juego), `zFMVPlay` (`0x800B40F0`) vuelve sin llamar a `iFMVPlay`.
- **Secuencia trazada** (`NWII_TRACE_STR` ahora imprime strings de r3..r6): `LoadMovie("wristStrap.gfx")` →
  `zMenuInitLoad("/sb09/global_scenes/mnus")` (~200 llamadas, carga por pasos) → `gfxfontlib`, `menuButton`,
  `messageBox`, `wiiCursors`… → `mainMenu.gfx` + `mnus.gfx` → bucle `System::Game::Step`. Sin input, a ~20 s
  virtuales `zFMVPlay("V10")` (attract) y vuelta. Las pulsaciones retrasan el attract: sí llegan.
- `PlayMotionPlusVideo` sale de `zScaleform::sendEvent` (`0x801A3B30`, el `bl` a `OSExecl` en `0x801A3E48`).
- **Puntero:** el menú usa el IR (`GetTopMostMouseEntity`). Nuevo `NWII_POINTER=x,y` o con línea de tiempo
  `<desde>-<hasta>=x:y`; `[KPAD]` imprime `t=` virtual. Un barrido de 30 puntos con A no disparó `sendEvent`.
- **Renderer GL** (no existían): viewport de GX (XF `0x101A–0x101F`) y scissor (BP `0x20/0x21/0x59`).
  Copias EFB→textura con la Y de GX (origen arriba) y textura orientada como GX; el clear de cada copia en su
  comando y su rectángulo (antes al inicio del lote, porque el parser marca `pe_clear_pending` al leer todo el
  lote). **XFB virtual:** se presenta y captura la última copia EFB→XFB (`NWII_PRESENT_EFB=1` lo desactiva).
  Cada frame del menú: 4 copias 256×256 a textura, ~75 draws y la copia al XFB (640×456).
- **TEV:** color y konst comparten BP `0xE0–0xE7` (bit 23); solo se guardaba la última escritura. Ahora van por
  separado (`tevRegRA/BG`, `tevKonstRA/BG`); konst es de 8 bits sin signo.
- Debug nuevo: `NWII_COPYLOG`, `NWII_FRAMELOG`, `NWII_EFBDUMP`, `NWII_DRAWLOG_MIN=<n>` (estado TEV de un frame
  con ≥ n draws).
- **Bloqueo:** un frame del menú deja solo el fondo azul. Posiciones `pre=1` con y≈2.3 y color de vértice con
  alfa 0 en los draws con textura: revisar el frac de posición del VAT y el control de alfa del canal (XF `0x1010`).
- Parche: `0004-menu-renderer-and-input-tools.diff`. La serie 0001–0004 sobre `595f176` reproduce el runtime.

## Sesión 2026-12-15 (madrugada): la tabla hash, lockstep y FPU

- **Cuelgue de la tabla hash** (`GHashSetBase::add`, ~40 s, la mitad de las corridas). No venía de los
  fixes de FP: un build sin ellos colgaba igual (siguen aprobados; se restauran en la próxima regeneración).
- **Lockstep** (`main.cpp`, ahora por defecto; `NWII_LOCKSTEP=0` lo apaga): la GPU avanza con el reloj
  virtual (instrucciones), el hilo principal ya no pone `vblank_pending` y `get_os_time()` sigue a
  `inst_count`. Con eso el cuelgue salía siempre en el mismo punto (710 lecturas DI).
- `NWII_WATCH` + `NWII_WATCH_STACK` (nuevo, backtrace por la cadena de `r1`) sobre la tabla: `setRawCapacity(8)`
  la reserva y escribe `SizeMask=0xFFFFFFFF` en la misma llamada → el `log()` en float daba basura.
  **Causa: FPRs compartidos entre hilos.** El OS cambia el FPU de forma perezosa (OSLoadContext no hace `lfd`,
  OSSetCurrentContext limpia MSR[FP] y la excepción FP-unavailable intercambia FPRs); el código recompilado nunca
  atrapa. **Fix:** `hle_sync_fpu_owner()` al inicio de `process_pending_callbacks`: si el contexto actual
  (`0x800000D4`) ≠ dueño del FPU (`0x800000D8`), guarda fpr/ps1/fpscr en el dueño (+0x90/+0x1C8/+0x194,
  marca FPSAVED en +0x1A2), carga del actual si tiene FPSAVED y lo hace dueño. `NWII_NO_FPU_SYNC` lo apaga.
- Después, dos atascos más:
  - **Loader con prioridad 21 sin CPU:** terminar cada draw-done al instante dejaba a `GXDrawDone` sin dormir.
    Ahora el parser estima el tiempo de GPU (200 + 20/vértice por draw, píxeles/16 por copia EFB) y el
    finish se entrega ese tiempo después en tiempo virtual (`pe_defer_finish` / `pe_take_deferred_finish`).
  - **Scheduler deshabilitado para siempre:** al volver de un handler, el runtime seguía el cambio de hilo
    aunque lo interrumpido fuera `DecrementerExceptionCallback` (que corre con su contexto de pila), así que
    nunca llegaba a su `OSEnableScheduler` (lock en `r13-22416` = `0x8081C190`). El siguiente `GXDrawDone`
    esperaba con schedlock=1 y EE apagado. **Fix:** seguir el cambio solo si el contexto interrumpido era el
    del hilo (`g_dispatch_thread`).
- Resultado: corridas idénticas, 800+ lecturas DI, pantalla legal y video Bink de la intro (`iFMVPlay`).
- **Velocidad:** ~30 M instr/s con lockstep, ~36 M sin él (`-O1`). La espera del lockstep es poca (6 de 76 s):
  el límite es la CPU. El video avanza ~1 frame/s y sus frames salen como bloques planos.
- **Botón A:** con `NWII_PRESS`, A activa un botón de Scaleform → `PlayMotionPlusVideo` →
  `OSExecl("/sys/mpls_movie/player.dol")` (otro ejecutable, no recompilado) → `__OSShutdownDevices` →
  cuelgue en `__VISendI2CData`. Que haya un botón activo sugiere que ya estamos en la UI.
- El copy-finish de EFB (`pe_signal_finish` en BP 0x52) queda solo en modo libre; `NWII_COPY_FINISH=1` lo fuerza.
- Parches: `0003-lockstep-fpu-sync-input-hle.diff` (lockstep, FPU, input HLE, hooks, PE). La serie
  0001–0003 aplica sobre `595f176` y reproduce exactamente el runtime compilado.

## Investigación: otros proyectos de recomp de Wii y Ocean Crab

Hecha el 2026-12-15. Todo lo GPL se usa solo como referencia de comportamiento, sin copiar código.

| Proyecto | Licencia | Qué nos sirve |
|---|---|---|
| [Ocean Crab](https://github.com/santiagoarce-rgb/OceanCrab) (PSP, mismo juego) | MIT | Saltar Bink en headless (`190f8d3`, luego un Movie falso "completo" en `faef3e8`, `PSPRECOMP_SKIP_BIK`) fue lo que lo llevó al **menú**; Bink nativo vino meses después. `PSPRECOMP_INPUT_RECORD/REPLAY` (`60d683f`). `-march=native`: 10.2 → 7.2 ms por frame; fast paths de producción −30 %. Código en ~20 unidades a `-O2`. Savedata falso para que los diálogos terminen. |
| [mstan/gcnlle](https://github.com/mstan/gcnlle) (IPL de GameCube, LLE) | GPL-3.0 | Modela la excepción FP-unavailable (vector 0x800): MSR[FP] controla cada instrucción FP, así que el trap del FPU perezoso dispara como en hardware. Es la versión fiel de `hle_sync_fpu_owner`. También arreglaron una interrupción de audio que pisaba FPRs vivos con paired singles: revisar si nuestro despacho de interrupciones guarda FPRs. Build `x86-64-v3`, PGO +5.8 %. |
| [Wiicompiled](https://github.com/patchzyy/wiicompiled) (Mario Kart Wii) | GPL-3.0 | Build `x86-64-v3` con LLVM; Wii Remote real por Bluetooth. Base de [NSMB-Wii-Recompilation](https://github.com/WitherBlitz/NSMB-Wii-Recompilation). |
| [wii-recomp](https://github.com/SirWinstonChurchillTheFirst/wii-recomp) | GPL-3.0+ | Corre el OS de Nintendo casi sin cambios (LLE) con IOS nativo. "Lanzar un juego" reinicia con el código nuevo, como la Wii: idea para `OSExecl`. Build en dos niveles (primero todo optimizado, luego solo recompila lo caliente medido al jugar). |
| [WiindowsPlay](https://github.com/SNO2207/WiindowsPlay) (Wii Play) | sin licencia | Solo ideas: AX en HLE, Wii Remote desde mouse/teclado. No usar su código. |
| [sp00nznet/ww](https://github.com/sp00nznet/ww) (Wind Waker) | MIT | Reaplica las ediciones a mano del código generado con `tools/patches.py` (como nuestros `patches/`). `VIWaitForRetrace` en HLE a 60 Hz, sin interrupciones. |
| [DolRecomp](https://github.com/ExpansionPak/DolRecomp), [powerpc-recomp-core](https://github.com/RetroPortingToolKit/powerpc-recomp-core) | GPL-3.0 | Recompiladores base (solo CPU). |

**Plan que sale de esto** (en orden):

1. `NWII_INPUT_RECORD` / `NWII_INPUT_REPLAY` (solo runtime): jugar una vez en ventana y reproducir en headless;
   con lockstep la reproducción es exacta.
2. Una regeneración (~48 min) con `[hle_hooks]` para `iFMVPlay` (saltar videos, opcional con `NWII_SKIP_FMV`)
   y `OSExecl` (volver en vez de apagar), más los fixes de FP aprobados.
3. Velocidad: `-march=native` (solo CMake), luego dividir `output.cpp` en unidades para `-O2` (cambio del
   recompilador: pedir OK).
4. Corrección: modelar FP-unavailable en el recompilador (como gcnlle) y quitar `hle_sync_fpu_owner`.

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
