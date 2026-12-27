#!/usr/bin/env bash
# Lädt das Release-Archiv auf Wago Addons hoch (Projekt Gatewarden).
#   Schlüssel: Benutzer-Umgebungsvariable WAGO_API_TOKEN (Wago > Entwickler-Portal > API-Schlüssel). Der Wert
#              steht nie im Repo, nie auf der Kommandozeile (Header aus einer Datei mit Rechten nur für dich)
#              und wird nie ausgegeben.
#   Spielversion: WAGO_PATCH (Vorgabe 12.1.7, Retail); muss in der Wago-Patch-Liste unter "retail" stehen.
#   Changelog: der Abschnitt der Version aus CHANGELOG.md (Markdown).
# Aufruf: bash tools/upload-wago.sh [--check]
#   --check   Schlüssel vorhanden und Spielversion bei Wago bekannt; lädt nichts hoch. Ob der Schlüssel gilt,
#             zeigt erst der Upload (Wago bietet dafür keine eigene Abfrage in der Doku).
# Schnittstelle laut docs.wago.io: POST
# /api/projects/<id>/version mit Teilen "metadata" und "file", Header "Authorization: Bearer <Schlüssel>".
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
fail() { echo "FEHLER: $*" >&2; exit 1; }

PROJECT="${WAGO_PROJECT:-}"
API=https://addons.wago.io/api
PATCH="${WAGO_PATCH:-12.1.7}"
NAME=Gatewarden
VERSION=$(sed -n 's/^## Version: //p' src/Gatewarden.toc | tr -d '\r')
CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

# Shell vor dem setx gestartet: die Benutzer-Variable direkt aus Windows lesen (ohne Ausgabe)
if [ -z "${WAGO_API_TOKEN:-}" ] && command -v powershell >/dev/null; then
    WAGO_API_TOKEN=$(powershell -NoProfile -Command "[Environment]::GetEnvironmentVariable('WAGO_API_TOKEN','User')" | tr -d '\r\n')
fi
[ -n "${WAGO_API_TOKEN:-}" ] || fail "WAGO_API_TOKEN ist nicht gesetzt (Benutzer-Umgebungsvariable per setx)"
command -v curl >/dev/null || fail "curl fehlt"

# Arbeitsdateien im Repo-Ordner .git (nie im System-Temp), beim Beenden gelöscht
WORK="$(git rev-parse --absolute-git-dir)/wago-upload"
rm -rf "$WORK"
mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT
( umask 077; printf 'Authorization: Bearer %s\nAccept: application/json\n' "$WAGO_API_TOKEN" > "$WORK/header" )

# 1. Spielversion in der öffentlichen Patch-Liste
code=$(curl -sS -o "$WORK/game.json" -w '%{http_code}' "$API/data/game") || fail "Wago nicht erreichbar"
[ "$code" = 200 ] || fail "Patch-Liste: HTTP $code"
python - "$WORK/game.json" "$PATCH" <<'PY' || fail "Spielversion $PATCH steht bei Wago nicht unter retail (WAGO_PATCH anpassen)"
import json, sys
patches = json.load(open(sys.argv[1], encoding="utf-8")).get("patches", {}).get("retail", [])
sys.exit(0 if sys.argv[2] in patches else 1)
PY
echo "Wago: Schlüssel vorhanden, Spielversion $PATCH bekannt (retail)"
[ "$CHECK" = 1 ] && exit 0

[ -n "$PROJECT" ] || fail "WAGO_PROJECT fehlt (Projekt-ID)"
# 2. Archiv und Changelog
ZIP="dist/$NAME-$VERSION.zip"
[ -f "$ZIP" ] || fail "$ZIP fehlt, erst: bash tools/build.sh --package"
awk -v v="## $VERSION" 'index($0, v) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > "$WORK/changelog.md"
[ -s "$WORK/changelog.md" ] || fail "CHANGELOG.md hat keinen Abschnitt für $VERSION"
python - "$WORK/changelog.md" "$VERSION" "$PATCH" > "$WORK/metadata.json" <<'PY'
import json, sys
notes = open(sys.argv[1], encoding="utf-8").read().strip()
print(json.dumps({"label": sys.argv[2], "stability": "stable", "changelog": notes,
                  "supported_retail_patch": sys.argv[3]}))
PY

# 3. Hochladen
code=$(curl -sS -o "$WORK/answer.json" -w '%{http_code}' -H @"$WORK/header" \
    -F "metadata=<$WORK/metadata.json" -F "file=@$ZIP" "$API/projects/$PROJECT/version") \
    || fail "Upload: Wago nicht erreichbar"
case "$code" in
    200|201) echo "Wago: $ZIP als $VERSION hochgeladen" ;;
    *) fail "Upload: HTTP $code: $(head -c 300 "$WORK/answer.json")" ;;
esac
