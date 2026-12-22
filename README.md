<div align="center">

<img src="docs/assets/banner.png" alt="Ocean Squirrel — deep-sea diving squirrel mascot" width="760">

# Ocean Squirrel

**SpongeBob's Truth or Square** (Wii · `R8IE78`), running natively on PC.<br>
The game's PowerPC code is translated to C++ ahead of time and compiled for your CPU. No emulator, no JIT.

![Status](https://img.shields.io/badge/status-title%20screen%20%2B%20cursor-brightgreen)
![Platform](https://img.shields.io/badge/platform-Linux-informational?logo=linux&logoColor=white)
![C++20](https://img.shields.io/badge/C%2B%2B-20-00599C?logo=cplusplus&logoColor=white)
![OpenGL](https://img.shields.io/badge/graphics-OpenGL%204.6-5586A4?logo=opengl&logoColor=white)
[![NWiiRecomp](https://img.shields.io/badge/built%20with-NWiiRecomp-6C4BD8)](https://github.com/BlackLineInteractive/NWiiRecomp)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

[Status](#status) · [How it works](#how-it-works) · [Getting started](#getting-started) · [Engineering notes](#engineering-notes) · [Roadmap](#roadmap) · [Contributing](CONTRIBUTING.md)

<sub>Sister project of <a href="https://github.com/nikita-crt/OceanCrab"><b>🦀 Ocean Crab</b></a>, the same game's PSP version, already playable start to finish.</sub>

</div>

---

## Why

Ocean Squirrel takes your own copy of the Wii game and turns its `main.dol` into a standalone native program. The [NWiiRecomp](https://github.com/BlackLineInteractive/NWiiRecomp) HLE runtime stands in for the Wii's OS, IOS and hardware. Graphics go through OpenGL 4.6, windowing and input through SDL2.

The goal is the same as [Ocean Crab](https://github.com/nikita-crt/OceanCrab)'s: a full PC port with enhancements, quality-of-life options and, eventually, **co-op**. The Wii version is the higher-fidelity release of the game, so it is the natural long-term target.

> [!IMPORTANT]
> This repository contains **no** game code, assets, disc images or Nintendo/THQ binaries. You need your own legally obtained copy of the game. See [Legal](#legal).

> [!NOTE]
> This repository is the project's **log and documentation**. The recompiler and runtime changes are published as diffs against NWiiRecomp in [`patches/`](patches/), and the debugging scripts are in [`tools/`](tools/). The project started as a Ghidra study of the PSP version; those notes are in [`docs/archive/`](docs/archive/).

## Status

> [!TIP]
> **Full intro & title screen rendering!** The game reads 800+ files, renders the legal screen over the tiki pattern, plays the entire animated intro (Bikini Atoll, THQ, Heavy Iron Studios, Flying Dutchman, Bikini Bottom), displays the crisp **title screen** (*54,364 colors*, smooth `I4` alpha masks, zero shader link errors), and responds to **`A`** by dismissing the title overlay and showing SpongeBob's yellow pointer cursor (`wiiCursors`). GPU and CPU run in **lockstep** (the default), so every run is identical. See [Current focus](#current-focus-main-menu-buttons).

```text
Boot progress  [█████████████████████████░]  ~97%
```

| Analysis | ✅ | `main.dol` parsed, 25,352 PowerPC functions found |
| Code generation | ✅ | One generated `output.cpp`, about 11M lines |
| Native build | ✅ | A clean build takes about 48 min and ~20 GB of RAM |
| Disc / FST | ✅ | `boot.bin` (`R8IE78`) parsed, FST loaded, `boot.ini` / `sb09.ini` found |
| Video init | ✅ | OpenGL 4.6 context, EFB framebuffer, SDL2 window |
| Wii OS boot | ✅ | `Revolution OS / Kernel built : Feb 27 2009` |
| IOS & IPC | ✅ | `/dev/di`, `/dev/fs`, `/dev/es`, `/dev/stm`, `/dev/usb`, sync + async; IRQ 27 dispatching |
| Wii Remote (WPAD) init | ⚠️ | IOS state byte forced to ready with `NWII_FORCE_WPAD_READY=1`; see [notes](#ios-state-machine-wait-at-0x805189b0) |
| Paired singles | ⚠️ | `psq_lx` / `psq_stx` added as a local recompiler patch, not upstreamed |
| Audio interface (AI) | ✅ | `AIInit` passes since the AI mirror fix; see [notes](#the-frame-counter-that-was-an-audio-counter) |
| DSP / AX microcode | ✅ | Task boots, DSP and AI-DMA interrupts fire; see [notes](#a-null-vi-handler-starved-the-dsp) |
| Engine start | ✅ | No more null-pointer calls since the `lwarx`/`stwcx.` fix; see [notes](#an-off-by-one-byte-refcount) |
| GX FIFO | ✅ | Parsed cleanly; hundreds of thousands of draws a minute once the intro runs |
| File loading | ✅ | 700–850 disc reads in the first two or three minutes, since the carry and decrementer fixes; see [notes](#a-carry-flag-that-was-always-0) and [notes](#alarms-that-never-rang) |
| Rendering | ✅ | Legal screen, full animated intro and title screen render cleanly (**54k+ colors**, multi-stage TEV, `GX_TG_POS` TexGen, `I4` alpha masks, MEM2 EFB mask) |
| Main menu | 🔧 | Title screen responds to **`A`** and shows the yellow Wii pointer cursor (`wiiCursors`); the 3 menu buttons are drawn just below `y = +1.0` |
| Threads / FPU | ✅ | Lazy FPU switching emulated at runtime (`hle_sync_fpu_owner`); see [notes](#floating-point-registers-shared-between-threads) |
| Determinism | ✅ | GPU/CPU lockstep on virtual time by default (`NWII_LOCKSTEP=0` turns it off); two runs are identical |
| OS alarms / timers | ✅ | `OSSleepTicks` and `OSAlarm` fire since the decrementer fix; see [notes](#alarms-that-never-rang) |
| Input | ✅ | `KPADRead` / `WPADProbe` HLE through `[hle_hooks]`: a Wii Remote + Nunchuk from keyboard and mouse, or scripted with `NWII_PRESS` |
| Speed | 🔧 | About 30M guest instructions a second (`-O1`); the Bink intro plays at about one frame a second (skip it with `NoMovies`) |
| Saving | ⏳ | Not started |

### Current focus: main menu buttons

On **2026-12-22**, three generic GX runtime bugs were fixed in [`0005-scaleform-tev-texgen-and-mem2-fixes.diff`](patches/nwiirecomp/0005-scaleform-tev-texgen-and-mem2-fixes.diff):

- **Multi-stage TEV GLSL compilation failure:** `tev_shader_gen.cpp` declared `cIn`, `cBias`, `cOut`, `aIn`, `aBias`, and `aOut` inside the stage loop without `{ ... }` braces. Every shader with `tev >= 2` (101 of 112 menu draws) failed to compile with `redefinition of 'cIn'`, leaving `uTex1` (the `I4` alpha mask) unbound and wrapping every sprite in opaque black boxes.
- **Scaleform `GX_TG_POS` TexGen & texture matrices:** Scaleform drives UVs through `XF 0x1040` (`sourcerow = 0 = GX_TG_POS`) and `posMatrices[30*4]`. Saving `raw_pos`/`raw_norm` before matrix pre-transform, fixing hardware `sourcerow` (`5..12 = TEX0..7`), and multiplying by real `posMatrices` brought the entire UI to life.
- **MEM2 texture collision & GL state:** `TextureCache` masked EFB texture addresses with GameCube's `0x01FFFFFF` instead of Wii's `0x1FFFFFFF`; `TEV_KSEL`/`TexGen` are now part of `GetShaderHash()`, and `glActiveTexture` is set before EFB/texture binds.

After those fixes, the game renders the legal screen, Bikini Atoll, THQ, Heavy Iron Studios + the Flying Dutchman, Bikini Bottom, and the full **title screen** (*PRESS THE A BUTTON to start*). Pressing **`A`** dismisses the title overlay and spawns the yellow hand cursor (`wiiCursors`, `108–109` draws).

**Next steps**

1. Check why the 3 circular main menu buttons (`#72..#89`, already drawing with bubble + icon layers) sit at `y = [0.97..1.99]` just below the bottom edge `y = +1.0` — animation/transition timing, double `A` press, or `4:3` vs `16:9` layout.
2. Once the menu buttons are clickable, enter gameplay and test 3D GX rendering.
3. One regeneration with `[hle_hooks]` for `OSExecl` (return instead of shutting down when pressing `+` for the MotionPlus video), plus the approved FP fixes.
4. Speed: `-march=native`, then split `output.cpp` into units that can be built at `-O2`.

## How it works

```mermaid
flowchart LR
    A[Your extracted<br/>main.dol] --> B[nWiiAnalyzer<br/>find functions,<br/>jump tables, vtables]
    B --> C[nWiiRecomp<br/>PowerPC → C++]
    C --> D[Generated<br/>output.cpp]
    D --> E[Native compiler<br/>GCC / Clang]
    R[nWiiRuntime<br/>memory · IOS · HLE] --> E
    H[Host layer<br/>OpenGL · SDL2] --> E
    E --> F[SpongeBobTruthOrSquare]
```

- **Static recompilation:** every Broadway (PowerPC 750CL) function in `main.dol` becomes a C++ function, including paired-singles math.
- **HLE runtime:** IOS devices (`/dev/di`, `/dev/fs`, `/dev/es`, …), the IPC interface, interrupts and MMIO (VI, PI, DI, SI, EXI) are implemented on the host instead of emulated cycle by cycle.
- **Your files, your build:** the generated code is derived from your own copy and is never distributed.

## Getting started

### Requirements

- CMake 3.20+ and a C++20 compiler (GCC or Clang)
- SDL2 and an OpenGL 4.6 driver

<details>
<summary><b>Arch Linux / CachyOS</b></summary>

```bash
sudo pacman -S --needed base-devel cmake sdl2 git
```
</details>

### 1. Prepare your game files

Extract your disc so you have a directory with `sys/` (containing `main.dol` and `boot.bin`) and `files/`.

> [!TIP]
> Dolphin's *Extract Entire Disc* puts the game partition under `DATA/`. Point the runner (and `input_game_dir`) at that `DATA/` folder, otherwise the game cannot find `boot.ini` and its other data files.

### 2. Build NWiiRecomp with the Ocean Squirrel patches

```bash
git clone https://github.com/BlackLineInteractive/NWiiRecomp.git
cd NWiiRecomp
git checkout 595f176
git apply /path/to/Ocean-Squirrel/patches/nwiirecomp/*.diff
cmake -B build
cmake --build build -j"$(nproc)"
```

### 3. Configure

Create `recomp_config.toml` in the NWiiRecomp root:

```toml
project_name       = "SpongeBobTruthOrSquare"
input_game_dir     = "/path/to/extracted/game"   # contains sys/ and files/
output_dir         = "build/recompiled"
runtime_source_dir = "nWiiRuntime"

[hle_hooks]          # guest function -> native handler (in nWiiRuntime/src/hle/pad.cpp)
"8055DCF0" = "KPADRead"
"80588250" = "WPADProbe"
```

### 4. Recompile and build

```bash
./build/nWiiRecomp/nwiirecomp recomp_config.toml
cp /path/to/Ocean-Squirrel/patches/nwiirecomp/hle_shims.cpp build/recompiled/
# add hle_shims.cpp to add_executable(...) in build/recompiled/CMakeLists.txt

cd build/recompiled
cmake -B build -DCMAKE_BUILD_TYPE=Release -DSDL_PIPEWIRE=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5
cmake --build build -j"$(nproc)"
```

The first build takes about **46 minutes**, mostly compiling `output.cpp`. After that, runtime-only changes rebuild in seconds.

### 5. Run

```bash
NWII_FORCE_WPAD_READY=1 ./build/SpongeBobTruthOrSquare "/path/to/extracted/game/DATA"
```

<details>
<summary><b>Debugging environment variables</b></summary>

| Variable | Effect |
|---|---|
| `NWII_SAMPLE=1` | Periodic PC samples, heartbeat thread dumps, IRQ/exception traces |
| `NWII_HEADLESS=1` | Run without a window (log only) |
| `NWII_TRACE_CALLS=1` | Log every recompiled function entry (very verbose) |
| `NWII_LOOPTRACE=0xADDR` | Trace executions of one PC |
| `NWII_PEEK=0xADDR,N` | Dump `N` words at `ADDR` on every heartbeat |
| `NWII_VITRACE=1` | Log VI interrupt triggers |
| `NWII_FORCE_WPAD_READY=1` | Force the Wii Remote IOS state byte to ready (needed to boot for now) |
| `NWII_NULLDUMP=1` | On a call through a null pointer, dump registers, the object and the stack's return addresses |
| `NWII_WATCH=0xADDR` | Report every change of one guest word, with the PC nearby |
| `NWII_R13WATCH=1` | Report changes of the small-data base register `r13` |
| `NWII_STACKSAMPLE=1` | Add the return-address chain to each `NWII_SAMPLE` sample |
| `NWII_TRACE_CALLS=1 NWII_TRACE_ONLY=a,b` | Trace only these function entries (hex); add `NWII_TRACE_STR=1` to print `r3` as a string |
| `NWII_GXDUMP=<file>` | Save the raw bytes written to the GX FIFO (decode with [`tools/gxdecode.py`](tools/gxdecode.py)) |
| `NWII_FIFOTRACE=1` | Report when the CPU FIFO is redirected (display lists) |
| `SDL_VIDEODRIVER=x11` | Force X11 under Wayland |

The full list is in [`docs/ENVIRONMENT.md`](docs/ENVIRONMENT.md).
</details>

## Engineering notes

<details open>
<summary><b>The "frame counter" that was an audio counter</b></summary>

#### Multi-stage TEV shaders that silently failed to compile

After the menu logic started running, the screen stayed either blank navy or filled with solid black rectangles around every cloud, bubble, jellyfish, and logo. Logging `glGetError()` and the generated GLSL for a 2-stage Scaleform draw exposed **`uTex = (-1, -1)` and `GL_INVALID_OPERATION (0x502)`**:

```glsl
// TEV Stage 0
vec3 cIn[4];
...
// TEV Stage 1
vec3 cIn[4];  // GLSL error: redefinition of 'cIn'
```

`tev_shader_gen.cpp` declared its temporary variables inside the stage loop without `{ ... }` braces. **Every shader with 2 or more TEV stages failed to link**, so OpenGL kept whatever 1-stage shader happened to be bound and ignored `uTex1` (the `I4` alpha mask used alongside `CMPR` textures). Wrapping each stage in `{ ... }`, fixing `XF 0x1040` `GX_TG_POS` TexGen with real `posMatrices`, and changing the EFB cache mask from GameCube's `0x01FFFFFF` to Wii's `0x1FFFFFFF` dropped shader link errors to **0** and took the title screen from `1` solid color to **`54,364` colors**.

#### A carry flag that was always 0

Function names below come from the symbol map in [ToS-Decomp-Wii](https://github.com/spongeis5/ToS-Decomp-Wii) (`config/R8IE78/symbols.txt`), which covers this exact `main.dol`.

**Symptom.** The main thread hung here:

```
main → System::Game::Run → Step → zMainOGModule::UpdateGameApp → zMainInit
  → zSceneLoadPackFile → xSTPreLoadScene → Loader::DomainDirMgr::PackFilePath
    → Loader::Directory::FindEntry   (count read as 0x52384945 = "R8IE")
```

`FindEntry` was handed a **NULL directory**. The runtime maps address 0 onto `0x80000000`, so the entry count became the game ID `"R8IE"` (about 1.38 billion) and the search never ended. `DVDOpen` succeeded for `./boot.ini` and `./domainUID.dir`, but `/dev/di` never received a single read command (`0x71`).

**Chase.** Watching the `Loader::WholeFile` state word with `NWII_WATCH` showed what the loader did with each file: 1 (open) → 2 (wait) → **7 (error)** → 8 (done), never reaching 3 (read). That came straight after state 2's status check, `Loader::CheckIsOk`:

```asm
addi   r3, r3, -2      # status - 2
addic  r0, r3, -1      # CA = (status - 2) != 0
subfe  r3, r0, r3      # r3 = CA   →   returns (status != 2)
```

This is a standard compiler idiom for `x != 0` that depends on the carry bit (`XER.CA`) set by `addic`. The recompiler added the immediate as a **sign-extended 64-bit value**, so `x + 0xFFFFFFFFFFFFFFFF` never carried past bit 32 and CA was **always 0**. `CheckIsOk` returned "not OK" for every file, `BootStrapper::BootStrap` dropped `boot.ini` and `domainUID.dir`, and the directory stayed NULL.

The bug was not limited to this function. The game has **3,102** `addic` sites with a negative immediate. On top of that, `subfic` (1,591 sites) never set CA at all, and neither did `sraw`.

**Fix** (in [`patches/`](patches/)): add the immediate as a 32-bit unsigned value, so `addic rD, rA, -1` carries exactly when `rA != 0`. `subfic` now computes CA as `~rA + imm + 1 > 0xFFFFFFFF`, and `sraw` sets CA when a negative value loses 1 bits. After the rebuild the game reads the disc: 25 reads in the first two minutes.

An audit of every arithmetic, compare and paired-single opcode (counting real sites in `main.dol`) found four more bugs, fixed in the same rebuild:

| Instruction | Sites | Bug | Effect |
|---|---|---|---|
| `andis.` | 17 | Never updated CR0 | The next branch tested a stale comparison |
| `ps_res`, `ps_rsqrte` | 22 + 22 | Not implemented: called `exit(1)` | Would quit on the first vector normalize |
| `mulli` | 5,042 | Signed 32-bit overflow (undefined behavior in C++) | The host compiler may miscompile it at `-O2` |
| `divw` | 267 | `INT_MIN / -1` | SIGFPE on x86 |

`addze`, `addme`, `subfze`, `subfme`, `adde`, `subfe`, `cmpi` and `cmpli` were checked and are correct. `rlwnm` (1 site), `psq_lux`/`psq_stux` (0) and the `OE=1` overflow forms (0) do not occur in this game.

#### Alarms that never rang

With the cache flush fixed, the game still loaded only some of its files, and a different number on every run (9, 13 or 25 reads). Every thread except the main one was asleep in `OSSleepTicks`, including the I/O thread:

```
IO::MediaLFSTask::ExecuteStep → IO::DVDWrap::Read → IO::FileHandleData::WaitForCallback → OSSleepTicks
```

The DVD callbacks were arriving, so the problem was the wake-up: `OSSleepTicks` sleeps on an `OSAlarm`, and alarms are driven by the decrementer. Logging its exceptions showed it fired **12 times during boot and never again**.

The runtime's context-restore path reset the decrementer's start time (`dec_written_tb`) on every restore. Restores happen thousands of times a second, so the countdown never reached zero. A thread whose DVD callback came before it went to sleep kept going; one that went to sleep first never woke up. That made the hang depend on timing.

**Fix** (in [`patches/`](patches/), runtime only): leave the decrementer alone on context restore. After it, the decrementer fires tens of thousands of times, the game reads 700–850 files in the first minutes, and the legal screen renders.

#### Floating-point registers shared between threads

About half of all runs hung about 40 seconds in, always in Scaleform's `GHashSetBase::add`, looping over a table that was never filled. It looked random, so the first step was to make it repeatable: a **lockstep** mode that runs the GPU on the CPU's virtual clock (instruction count) instead of the wall clock. With it the hang came back on every run at the same point (710 disc reads).

Watching the table's fields with a backtrace showed `setRawCapacity(8)` allocating it and writing `SizeMask = 0xFFFFFFFF` in the same call: the capacity comes from a float `log()`, and its result was garbage.

The Wii OS switches floating-point state **lazily**: on a thread switch it only clears `MSR[FP]`, and the first FP instruction of the new thread traps (FP unavailable) so the OS can save the old owner's FPRs and load the new one's. The recompiled code never traps, so every thread used the same FPRs, and another thread's math landed in the middle of `setRawCapacity`.

**Fix** (runtime only): at each scheduling point, if the current context (`0x800000D4`) is not the FPU owner (`0x800000D8`), save the FPRs, paired-single halves and FPSCR into the owner's `OSContext`, load the new one's and make it the owner. A faithful version would model the FP-unavailable exception in the recompiler.

Lockstep then exposed two more bugs, both fixed:

- **A starved loader thread.** Finishing every draw instantly kept the thread in `GXDrawDone` from ever sleeping, so a lower-priority loader never ran. The FIFO parser now estimates the GPU time of each batch (draws, vertices, EFB copies) and the finish interrupt comes that much later in virtual time.
- **A scheduler left disabled.** When an alarm handler returned, the runtime followed a thread switch even when the interrupted code was `DecrementerExceptionCallback` itself, so it never reached its `OSEnableScheduler`. The next `GXDrawDone` then waited forever with the scheduler off. The runtime now follows a switch only when the interrupted context belongs to a thread.

#### A cache flush that walked all of memory

With the disc working, the main thread got stuck in `DCFlushRange`, called from `Graphics::TextureRenderTargetWii::Finish` with a sane 32 KB size, but its pointer was sweeping the whole 4 GB address space. Logging `CTR` in the samples showed it at `0xFFFExxxx` for a 40-byte flush that needs 2 iterations: the `bdnz` loop had wrapped from 0.

Watching the saved `CTR` slot of the thread's `OSContext` (`+0x88`) caught the runtime saving the context **with `CTR = 0` and `PC` at the `bdnz`**. The SDK's flush ends with a plain `sc` as a sync. The runtime's syscall handler took pending interrupts there, but the generated code does not set `ctx.pc` before `sc`, so `PC` still pointed at the loop's last branch. On resume, `bdnz` decremented 0 to `0xFFFFFFFF`.

**Fix** (in [`patches/`](patches/), runtime only): an unknown `sc` no longer takes interrupts; they are taken at the next branch, where `PC` is right. After this the game left the flush loop and drew its first frames.

#### The frame counter that was an audio counter

For a long time the main blocker was described as a missing VI retrace handler: the game spun at `0x8050E604` reading `+0x6C08(r31)`, which looked like a global frame counter.

Disassembling `main.dol` showed that the function starts with `lis r31, 0xCD00`. So the register read is `0xCD006C08`, which is **`AISCNT`, the audio interface's streaming sample counter**, through the Wii's Hollywood mirror. The function is the SDK's `AIInit` latency check: it resets the counter (`AICR.SCRESET`), starts it (`AICR.PSTAT`), waits until it moves, and times that with `OSGetTime`.

The runtime registered AI only at the GameCube address `0xCC006C00`, while the IPC block claimed all of `0xCD000000–0xCD00FFFF` and returned 0 for unknown registers. The counter therefore read 0 forever, and no amount of VI work could have helped.

**Fix:** map the AI mirror at `0xCD006C00` and use the real `AICR` bit layout (PSTAT = bit 0, SCRESET = bit 5 strobe, AISFR selects 32/48 kHz). The game now gets through `AIInit`.

**Lesson:** check what a base register really points to before naming what it reads.
</details>

<details>
<summary><b>A null VI handler starved the DSP</b></summary>

#### A null VI handler starved the DSP

After `AIInit`, the game called `DSPAddTask` and waited at `0x80510E00` for the task's init callback. The DSP HLE was already answering the boot mails, and a DSP interrupt was pending, but the game never read the reply.

The runtime picked one interrupt source per check with a fixed priority chain, and VI came before DSP. VI was forced pending by an earlier experiment, but no VI handler was registered yet, so every check chose VI, found a NULL handler and gave up (52,881 times in one run). The DSP was never served.

**Fix:** pick the highest-priority pending source **that has a handler**. The DSP interrupt now reaches `__DSPHandler`, the `DCD1 0000` mail is read and the init callback runs.
</details>

<details>
<summary><b>An off-by-one-byte refcount</b></summary>

#### An off-by-one-byte refcount

Once audio was up, the engine crashed after calling through null function pointers. One object's vtable pointer read `0x0181AF48`; the real vtable is at `0x8081AF48` (its neighbours are the strings `"Default"` and `"Memory"`). A watchpoint showed the high byte changing inside `0x80446D40`, an atomic refcount increment:

```asm
lwarx  r4, 0, r3
addi   r0, r4, 1
stwcx. r0, 0, r3
```

In X-form instructions `rA = 0` means a literal 0, but the recompiler emitted `ctx.gpr[0] + ctx.gpr[3]`. With `r0 = 1` the new refcount was stored **one byte too far**, overwriting the top byte of the vtable pointer next to it. 564 `lwarx`, 564 `stwcx.` and 23 `sthbrx` in the game were affected, plus `stfiwx`, `lhbrx`, `lwbrx` and `stwbrx`.

**Fix:** compute X-form addresses as `(rA|0) + rB` in the recompiler. While there, `dcbz` stopped being a stub and now zeroes its 32-byte block like the hardware does.
</details>

<details>
<summary><b>IRQ 27 was working all along</b></summary>

Early on, IRQ 27 dispatches crashed with `SIGSEGV`. Wrapping `run_game()` in a `setjmp` loop in `cpu_thread_func` (`main.cpp`) fixed it, because the exception path can now `longjmp` back into the dispatcher.

After that, the logs suggested that IRQ 27 still was not firing. That turned out to be a logging artifact:

```cpp
static uint32_t vi_dispatch_count = 0;
if (os_intr != 24 && (vi_dispatch_count++ % 256) == 0) {
    std::cout << "[HLE PI] Dispatching interrupt " ...;
}
```

This prints only 1 dispatch in 256. With the rate limit removed, the log shows **16 dispatches** during boot.

**Lesson:** make sure your instrumentation is actually in the binary you are running.
</details>

<details>
<summary><b>IOS state-machine wait at <code>0x805189B0</code></b></summary>

#### IOS state-machine wait at `0x805189B0`

Before starting WPAD/PAD, the game waits for an IOS state byte to reach `5` (ready):

```c
while (read_u8(0x807D43E6) != 5) {   // state struct 0x807D3D98 + 1614 (0x64E)
    /* yield at 0x800075C0 is a bare `blr` */
}
```

The `0 → 5` transition depends on asynchronous callbacks from the Bluetooth stack (`/dev/usb/oh1/57e/305`). Those never arrive, because the HLE `IOCTLV` returns `0x8FFFFFFF`.

**Workaround:** run with `NWII_FORCE_WPAD_READY=1`. After 2000 polls of that loop, the runtime forces the byte to `5`. This used to be a hand edit of the generated `output.cpp`, which every regeneration wiped; it now lives in the runtime.

The proper fix is a Bluetooth (`oh1`) HLE that completes those requests.
</details>

<details>
<summary><b>HLE coverage used by this game</b></summary>

| Component | What it does |
|---|---|
| **ES** (ETicket Services) | Returns a valid title ID and `TicketView` data |
| **DI** | Answers `DVDLowInquiry` and reads from the extracted disc |
| **IPC** (`0xCD000000`) | `PPCMSG` / `PPCCTRL` / `ARMMSG` / `ARMCTRL` registers, with replies delivered as IRQ 27 |
| **Callback dispatcher** | Runs async IOS callbacks on the guest thread |
</details>

<details>
<summary><b>Pitfalls</b></summary>

- **Two copies of the runtime.** The generated project in `build/recompiled/` builds against `build/recompiled/nWiiRuntime/`, not against the top-level `nWiiRuntime/`. Editing the top-level copy does nothing until the files are copied over. The reverse also bites: `build/` is git-ignored, so work done only in the generated copy is not version-controlled, and the recompiler overwrites it when it regenerates. To check which copy you are running:

  ```sh
  stat -c '%y %n' nWiiRuntime/src/hle/ios.cpp build/recompiled/nWiiRuntime/src/hle/ios.cpp
  strings build/recompiled/build/SpongeBobTruthOrSquare | grep -c "<your new log string>"
  ```

- **Rate-limited logs.** Guards like `if ((n++ % N) == 0)` hide most events. Remove them while you debug.
- **Regeneration overwrites more than `output.cpp`.** It also rewrites `CMakeLists.txt` (dropping a hand-added `hle_shims.cpp`, which then fails at link time) and copies the top-level runtime over `build/recompiled/nWiiRuntime/`. Back up the generated runtime copy before regenerating.
- **Edits to `output.cpp` are temporary.** Every regeneration replaces it. Prefer `[hle_hooks]` in the TOML or runtime-side fixes, and write down any manual edit so it can be reapplied.
</details>

## Roadmap

| Phase | | Goal |
|---|:---:|---|
| **Bring-up** | 🚧 | Done: recompile, native build, Wii OS / IOS / DI / ES boot, SDL2 + OpenGL context, IRQ 27, file loading, legal screen, deterministic intro, **full title screen & pointer cursor**. Left: **main menu buttons → gameplay** ← current, speed/videos, `OSExecl` |
| 1 · Correctness | 🔭 | Bluetooth / Wii Remote HLE (replaces the IOS workaround), Bink, FP-unavailable exception in the recompiler, audio (AI/DSP), saving, upstream the paired-singles and runtime patches |
| 2 · Understanding | 🔭 | Symbol map and game structures, sharing what was already learned in [Ocean Crab](https://github.com/nikita-crt/OceanCrab) (same game, different port) |
| 3 · Enhancements | 🔭 | In-game options menu, high resolution, widescreen, 60 FPS |
| 4 · Co-op | 🔭 | Networked co-op, following the Ocean Crab design |

## Contributing

Help is very welcome, especially with **recompiler correctness** (floating-point and load/store opcodes have not been audited yet), IOS Bluetooth HLE, and GX rendering once frames start flowing. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) first. It covers the commit style and the rule about never committing generated code or game data.

General-purpose fixes to the recompiler and runtime are intended to go back upstream to [NWiiRecomp](https://github.com/BlackLineInteractive/NWiiRecomp).

## A note from the developer

I'm a full-time university student in a field that has nothing to do with programming. AI tools have helped me close a lot of technical gaps and learn faster. This is a labor of love, driven by nostalgia for a childhood favorite, plus curiosity and fun. Thanks for checking it out!

## Legal

Ocean Squirrel does **not** include any copyrighted game code, assets, disc images or executables. You must own the game and prepare its files yourself. The generated C++ is derived from your own copy and is never distributed.

*SpongeBob SquarePants* and all related properties are trademarks of their respective owners (Nickelodeon / Paramount, THQ, Heavy Iron Studios, Nintendo). This is an unofficial fan project made for preservation and education. It is not affiliated with or endorsed by the rights holders.

## Credits

Ocean Squirrel stands on the shoulders of:

- [**NWiiRecomp**](https://github.com/BlackLineInteractive/NWiiRecomp) by Blackline Interactive: the recompiler and runtime
- [**Dolphin**](https://github.com/dolphin-emu/dolphin): documentation of the Wii's IPC, PI, VI and IOS behavior
- [**WiiBrew**](https://wiibrew.org) and [**YAGCD**](https://hitmen.c02.at/files/yagcd/): hardware references
- **libogc / devkitPro**: references for the Wii kernel and syscalls
- [**Ocean Crab**](https://github.com/nikita-crt/OceanCrab): the PSP sibling, and the template for this project's goals

## License

Documentation and [`tools/`](tools/) in this repository: [MIT](LICENSE). The diffs in [`patches/`](patches/) modify NWiiRecomp and fall under **NWiiRecomp's own license** (non-commercial, attribution to Volodymyr Vovchok / BlackLine Interactive); see its repository.
