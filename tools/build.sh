#!/usr/bin/env bash
# Prüft und baut Gatewarden.
# Aufruf: bash tools/build.sh [--deploy] [--package]
#   --deploy   in den Retail-Ordner spiegeln (GATEWARDEN_ADDONS überschreibt den Pfad)
#   --package  dist/Gatewarden-<Version>.zip
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Gatewarden
VERSION=$(sed -n 's/^## Version: //p' "src/$NAME.toc" | tr -d '\r')
ADDONS="${GATEWARDEN_ADDONS:-/e/World of Warcraft/_retail_/Interface/AddOns}"
fail() { echo "FEHLER: $*" >&2; exit 1; }

for f in src/*.lua; do luac -p "$f" || fail "Syntax: $f"; done
LUACHECK=$(command -v luacheck || echo /f/extern/luacheck/luacheck.exe)
if [ -x "$LUACHECK" ]; then "$LUACHECK" src --no-color --formatter plain || fail luacheck; else echo "luacheck fehlt, übersprungen"; fi
lua tests/run.lua | tail -1
lua tests/ui.lua | tail -1
grep -q "^## $VERSION" CHANGELOG.md || fail "CHANGELOG.md hat keinen Abschnitt für $VERSION"

rm -rf "dist/$NAME"
mkdir -p dist
cp -r src "dist/$NAME"
echo "dist/$NAME $VERSION gebaut"

for a in "$@"; do
    case "$a" in
        --deploy)
            [ -d "$ADDONS" ] || fail "AddOns-Ordner fehlt: $ADDONS"
            rm -rf "${ADDONS:?}/$NAME"
            cp -r "dist/$NAME" "$ADDONS/$NAME"
            diff -r "dist/$NAME" "$ADDONS/$NAME" && echo "installiert: $ADDONS/$NAME" ;;
        --package)
            python - "$NAME" "$VERSION" <<'PY'
import sys, zipfile
from pathlib import Path
name, version = sys.argv[1:]
with zipfile.ZipFile(f"dist/{name}-{version}.zip", "w", zipfile.ZIP_DEFLATED) as z:
    for path in sorted(Path("dist", name).rglob("*")):
        if path.is_file():
            z.write(path, path.relative_to("dist").as_posix())
print(f"dist/{name}-{version}.zip")
PY
            ;;
        *) fail "Unbekannte Option: $a" ;;
    esac
done
