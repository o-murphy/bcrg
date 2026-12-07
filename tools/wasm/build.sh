#!/bin/sh
# Builds stinger_lead.wasm from stinger_lead.c with Zig (zig cc, wasm32-freestanding,
# no libc, no emscripten) and embeds it into the single-file simulation
# tools/stinger_lead_sim.html. The math functions are imported from JS (env).
# Zig: `zig` from PATH, otherwise the PyPI package (`uvx --from ziglang python -m ziglang`).
set -e
cd "$(dirname "$0")"
if command -v zig >/dev/null 2>&1; then ZIG="zig"; else ZIG="uvx --from ziglang python -m ziglang"; fi
$ZIG cc -target wasm32-freestanding -O2 -nostdlib -ffreestanding -Wl,--no-entry \
    -isystem stub -o stinger_lead.wasm sl_wasm.c ../stinger_lead.c
python3 - <<'PY'
import base64
t = open("sim.template.html", encoding="utf-8").read()
b = base64.b64encode(open("stinger_lead.wasm", "rb").read()).decode()
open("../stinger_lead_sim.html", "w", encoding="utf-8").write(t.replace("__WASM_BASE64__", b))
PY
echo "wrote ../stinger_lead_sim.html"
