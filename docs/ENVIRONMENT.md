# Configuration reference

Ocean Squirrel runs on the NWiiRecomp runtime and is configured with **environment variables**.
Boolean variables are enabled by setting them (`=1`), except where noted.

Variables marked † exist only in the patched runtime (`patches/nwiirecomp/0002-build-runtime-workarounds-and-debug.diff`).

## Running the game

| Variable | Effect |
|---|---|
| `NWII_HEADLESS=1` | No window. Must be exactly `1`. |
| `NWII_FORCE_WPAD_READY` † | **Needed to boot today.** Forces the Wii Remote IOS state byte to "ready" while the game polls it at `0x805189A0`–`0x805189B0`, because Bluetooth (`oh1`) has no HLE yet. Technical debt. |
| `NWII_XFB` | Present the external framebuffer (XFB) instead of the EFB. Ignored in headless mode. |
| `NWII_SCREENSHOT=<prefix>` | Save a screenshot every 300 frames. |
| `NWII_WALLTB` | Drive the time base from the wall clock instead of the instruction count. |

## CPU, scheduling and memory

| Variable | Effect |
|---|---|
| `NWII_SAMPLE` | Every 60 ticks, print PC, LR, MSR, `r3` and the thread state. **Start here for hangs.** |
| `NWII_STACKSAMPLE` † | Add the chain of return addresses to each sample. Symbolize with `tools/sym.py`. |
| `NWII_PEEK=<hex addr>,<n>` | Dump `n` words at `addr` on every heartbeat. |
| `NWII_WATCH=<hex addr>` | Report every change of a memory word, with the PC. Good for following state machines. |
| `NWII_WATCH_REGS` | Add `r24`–`r31` to each `NWII_WATCH` report. |
| `NWII_R13WATCH` † | Report context loads whose `r13` (small-data base) is not in `0x80000000`. |
| `NWII_NULLDUMP` | On a call through a null pointer, dump registers, the object and the stack. |
| `NWII_TRACE_CALLS=1` | Trace function entries. Must be exactly `1`. Use with `NWII_TRACE_ONLY`. |
| `NWII_TRACE_ONLY=<hex>,<hex>,…` | Only trace these functions. |
| `NWII_TRACE_STR` † | Also print `r3` as a string when it points into RAM. |
| `NWII_TRACE_STACK` † | Also print the stack. |
| `NWII_RESCHED=<hex addr>` | Address used for external reschedule requests. |
| `NWII_INTERP_LOW` | Let the fallback interpreter start at `0x80004000` instead of at the section start. |
| `NWII_NO_FASTMEM` | Disable the interpreter's fast memory path. |
| `NWII_RELCAP` | Capture the first interpreter entry into `0x8051D000`–`0x80570000`. |

## Hardware

| Variable | Effect |
|---|---|
| `NWII_NOHW=<name,…>\|all` | Disable emulated hardware blocks by name. |
| `NWII_VITRACE` | Log the first 40 VI interrupt triggers. |
| `NWII_DSPTRACE` | Log DSP mailbox traffic. |
| `NWII_ARTRACE` | Log writes to the ARAM DMA registers (`0x5010`–`0x502F`). |
| `NWII_CPTRACE` | Log each drain of the command-processor FIFO (read and write pointers). |

## GX (graphics)

| Variable | Effect |
|---|---|
| `NWII_GXDUMP=<file>` | Save every byte written to the GX FIFO. Decode it with `tools/gxdecode.py`. |
| `NWII_WGSEG=<file>` | With `NWII_GXDUMP`, also write the segment boundaries. |
| `NWII_WGTRACE` | Log write-gather pipe activity (zero writes and the first writes). |
| `NWII_FIFOTRACE` † | Report when the CPU FIFO is redirected (display lists being built). |
| `NWII_GXTRACE` | Trace parsed FIFO commands. |
| `NWII_FRAMESIG` | For the first 240 frames, print draws and vertices per frame. |
| `NWII_DRAWLOG` | Log the first 40 draw calls. |
| `NWII_DESYNC` | Histogram of opcodes, to spot FIFO desynchronization. |
| `NWII_VATDBG` | Check that each vertex size lands on a plausible next opcode. |
| `NWII_DLDBG` | Report display-list calls. |
| `NWII_NODLCACHE` | Read display lists from guest RAM instead of the copy taken at call time. |
| `NWII_NOSEED` | Do not seed BP registers from the parsed stream. |
| `NWII_XFDBG` | Report changes to the XF projection registers (`0x1009`–`0x1011`). |
| `NWII_TEXMTXDBG` | Report which texture matrices are used. |
| `NWII_SKINDBG` | Report skinning (matrix index) usage. |
| `NWII_VTXTRACE`, `NWII_TEVTRACE` | Print the first vertices / TEV stages the renderer sees. |
| `NWII_SHADERDUMP` | Print the first generated TEV shaders. |
| `NWII_NOSHADER` | Draw without the generated TEV shaders. |
| `NWII_FLATCOLOR` | Paint every fragment red (check that geometry reaches the screen). |
| `NWII_NOALPHATEST`, `NWII_NOCULL`, `NWII_FLATZ` | Disable the alpha test, face culling or the perspective depth path. |

## A typical hang investigation

```sh
NWII_HEADLESS=1 NWII_SAMPLE=1 NWII_STACKSAMPLE=1 NWII_FORCE_WPAD_READY=1 timeout 120 \
  ./build/SpongeBobTruthOrSquare "<your Dolphin extraction>/DATA" > run.log 2>&1
grep Sample run.log | tail -20          # where is it spinning?
python -I tools/sym.py <symbols.txt> <pc> <lr> ...
```

Then follow the state the loop waits on with `NWII_WATCH=<addr>`.
