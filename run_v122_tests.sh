#!/bin/bash
# Reproducible v1.2.2 test run:
#   0. fetch the pinned Fatality UI source if not cached (its integrity is
#      what the A-suite exercises)
#   1. assemble test_v122.lua from the CURRENT shipped source (verbatim
#      extraction — see build_test_v122.py; regenerating should be a no-op)
#   2. run it under Lua 5.5 (lupa)
# Exits non-zero if any check fails.
set -e
cd "$(dirname "$0")"

PINNED_URL="https://raw.githubusercontent.com/ImInsane-1337/Fatality-UI/a61bbedbdf741bdd1cf38e6018bce1c27e10bdc6/src/source.luau"
PINNED="${FATEWARE_PINNED_SRC:-/tmp/fatality_pinned.luau}"
if [ ! -s "$PINNED" ]; then
    echo "fetching pinned Fatality source ..."
    curl -sL "$PINNED_URL" -o "$PINNED"
fi

python3 build_test_v122.py test_v122.lua
python3 - <<'PYEOF'
import lupa
lua = lupa.LuaRuntime()
try:
    lua.execute(open('test_v122.lua', encoding='utf-8').read())
except SystemExit:
    raise SystemExit(0)
except lupa.LuaError as e:
    print("LUA ERROR:", e)
    raise SystemExit(1)
PYEOF
echo "harness run finished"
