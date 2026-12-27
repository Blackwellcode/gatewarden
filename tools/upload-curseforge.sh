#!/usr/bin/env bash
# Lädt das Release-Archiv auf CurseForge hoch (Projekt Gatewarden).
#   Token: Benutzer-Umgebungsvariable CF_API_TOKEN (CurseForge > Konto > API Tokens). Der Wert steht nie im
#          Repo, nie auf der Kommandozeile (Header kommt aus einer Datei mit Rechten nur für dich) und wird
#          nie ausgegeben.
#   Spielversion: CF_GAME_VERSION (Vorgabe 12.1.7, Retail); die ID holt das Skript von CurseForge.
#   Changelog: der Abschnitt der Version aus CHANGELOG.md (Markdown).
# Aufruf: bash tools/upload-curseforge.sh [--check]
#   --check   nur Token und Spielversion prüfen, nichts hochladen
# Schnittstelle: Upload-API der CurseForge-Autoren
# (POST /api/projects/<id>/upload-file, Teile "metadata" und "file"; GET /api/game/versions).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
fail() { echo "FEHLER: $*" >&2; exit 1; }

PROJECT="${CF_PROJECT:-}"
API=https://wow.curseforge.com/api
GAME_VERSION="${CF_GAME_VERSION:-12.1.7}"
NAME=Gatewarden
VERSION=$(sed -n 's/^## Version: //p' src/Gatewarden.toc | tr -d '\r')
CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

# Shell vor dem setx gestartet: die Benutzer-Variable direkt aus Windows lesen (ohne Ausgabe)
if [ -z "${CF_API_TOKEN:-}" ] && command -v powershell >/dev/null; then
    CF_API_TOKEN=$(powershell -NoProfile -Command "[Environment]::GetEnvironmentVariable('CF_API_TOKEN','User')" | tr -d '\r\n')
fi
[ -n "${CF_API_TOKEN:-}" ] || fail "CF_API_TOKEN ist nicht gesetzt (Benutzer-Umgebungsvariable per setx)"
command -v curl >/dev/null || fail "curl fehlt"

# Arbeitsdateien im Repo-Ordner .git (nie im System-Temp), beim Beenden gelöscht
WORK="$(git rev-parse --absolute-git-dir)/cf-upload"
rm -rf "$WORK"
mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT
( umask 077; printf 'X-Api-Token: %s\n' "$CF_API_TOKEN" > "$WORK/header" )

# 1. Spielversion -> ID (zugleich Prüfung, ob der Token gilt)
code=$(curl -sS -o "$WORK/versions.json" -w '%{http_code}' -H @"$WORK/header" "$API/game/versions") \
    || fail "CurseForge nicht erreichbar"
[ "$code" = 200 ] || fail "Spielversionen: HTTP $code (Token ungültig oder Schnittstelle geändert): $(head -c 300 "$WORK/versions.json")"
GAME_ID=$(python - "$WORK/versions.json" "$GAME_VERSION" <<'PY'
import json, sys
versions = json.load(open(sys.argv[1], encoding="utf-8"))
hits = [v for v in versions if v.get("name") == sys.argv[2]]
if len(hits) != 1:
    sys.stderr.write("Spielversion %s: %d Treffer %s\n" % (sys.argv[2], len(hits),
                     [(v.get("id"), v.get("gameVersionTypeID")) for v in hits]))
    sys.exit(1)
print(hits[0]["id"])
PY
) || fail "Spielversion $GAME_VERSION nicht eindeutig (CF_GAME_VERSION anpassen)"
echo "CurseForge: Token gilt, Spielversion $GAME_VERSION = ID $GAME_ID"
[ "$CHECK" = 1 ] && exit 0

[ -n "$PROJECT" ] || fail "CF_PROJECT fehlt (Projekt-ID)"
# 2. Archiv und Changelog
ZIP="dist/$NAME-$VERSION.zip"
[ -f "$ZIP" ] || fail "$ZIP fehlt, erst: bash tools/build.sh --package"
awk -v v="## $VERSION" 'index($0, v) == 1 { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > "$WORK/changelog.md"
[ -s "$WORK/changelog.md" ] || fail "CHANGELOG.md hat keinen Abschnitt für $VERSION"
python - "$WORK/changelog.md" "$GAME_ID" "Gatewarden $VERSION" > "$WORK/metadata.json" <<'PY'
import json, sys
notes = open(sys.argv[1], encoding="utf-8").read().strip()
# Beziehung wie bei den bisherigen Uploads im Browser: LibDBIcon-1.0 ist im Archiv eingebettet
print(json.dumps({"changelog": notes, "changelogType": "markdown", "displayName": sys.argv[3],
                  "gameVersions": [int(sys.argv[2])], "releaseType": "release",
                  "relations": {"projects": [{"slug": "libdbicon-1-0", "type": "embeddedLibrary"}]}}))
PY

# 3. Hochladen
code=$(curl -sS -o "$WORK/answer.json" -w '%{http_code}' -H @"$WORK/header" \
    -F "metadata=<$WORK/metadata.json" -F "file=@$ZIP" "$API/projects/$PROJECT/upload-file") \
    || fail "Upload: CurseForge nicht erreichbar"
[ "$code" = 200 ] || fail "Upload: HTTP $code: $(head -c 300 "$WORK/answer.json")"
echo "CurseForge: $ZIP hochgeladen, Datei-ID $(python -c "import json,sys; print(json.load(open(sys.argv[1]))['id'])" "$WORK/answer.json")"
