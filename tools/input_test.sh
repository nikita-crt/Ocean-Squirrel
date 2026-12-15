#!/usr/bin/env bash
# Headless input test: run the game offscreen, press A and + on a timer,
# take sparse screenshots, convert them to PNG and summarise the log.
# Usage: DATA=<…/DATA> NWII_ROOT=<NWiiRecomp> input_test.sh <out dir> [seconds=300]
set -u
OUT=${1:?out dir}; SECS=${2:-300}
DATA=${DATA:?set DATA to the game's DATA/ folder (Dolphin extraction)}
cd "${NWII_ROOT:?set NWII_ROOT to your NWiiRecomp checkout}/build/recompiled" || exit 1
cmake --build build -j4 2>&1 | grep -E 'error|Linking' || true   # pick up runtime-only changes
mkdir -p "$OUT/bmp" "$OUT/png"

# A (0x0800) every 8 s and + (0x0010) 4 s later, from 20 s on, each held 0.4 s.
PRESS=""
for ((t=20; t<SECS; t+=8)); do
  PRESS+="${t}-${t}.4=0800,$((t+4))-$((t+4)).4=0010,"
done
PRESS=${PRESS%,}

SDL_VIDEODRIVER=offscreen NWII_FORCE_WPAD_READY=1 NWII_LOG_INPUT=1 NWII_SAMPLE=1 \
NWII_SCREENSHOT="$OUT/bmp/f" NWII_SCREENSHOT_EVERY=${SHOT_EVERY:-300} NWII_PRESS="$PRESS" \
  timeout "$SECS" ./build/SpongeBobTruthOrSquare "$DATA" > "$OUT/run.log" 2>&1
echo "exit=$? (124 = timeout, expected)"

python3 -I - "$OUT" <<'PY'
import sys, os, struct, zlib
out = sys.argv[1]
def topng(src, dst):
    b = open(src, 'rb').read()
    off, w, h, bpp = struct.unpack_from('<I', b, 10)[0], *struct.unpack_from('<iiH', b, 18)[:2], struct.unpack_from('<H', b, 28)[0]
    bp = bpp // 8; stride = (w * bp + 3) & ~3
    rows = [b[off + y*stride: off + y*stride + w*bp] for y in range(abs(h))]
    if h > 0: rows.reverse()
    raw = b''.join(b'\0' + bytes(c for px in range(w) for c in (r[px*bp+2], r[px*bp+1], r[px*bp])) for r in rows)
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    open(dst, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, abs(h), 8, 2, 0, 0, 0))
                          + chunk(b'IDAT', zlib.compress(raw, 6)) + chunk(b'IEND', b''))
names = sorted(os.listdir(f'{out}/bmp'), key=lambda n: int(''.join(c for c in n if c.isdigit()) or 0))
for n in names:
    topng(f'{out}/bmp/{n}', f'{out}/png/{n[:-4]}.png'); os.remove(f'{out}/bmp/{n}')
print(f'{len(names)} screenshots -> {out}/png')
PY
rmdir "$OUT/bmp" 2>/dev/null
echo "--- input ---";  grep -E '^\[(KPAD|WPAD)\]' "$OUT/run.log" | head -40
echo "--- counts ---"; for k in '\[KPAD\]' '\[WPAD\]' 'DECfire' 'DI read\|DVDRead\|\[DI\]'; do printf '%s: ' "$k"; grep -c "$k" "$OUT/run.log"; done
