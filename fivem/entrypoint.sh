#!/bin/bash
set -euo pipefail
umask 027

PLATFORM=${PLATFORM:-fivem}
FRAMEWORK=${FRAMEWORK:-qbcore}
log() { echo "[$PLATFORM] $*"; }
die() { echo "[$PLATFORM] FEHLER: $*" >&2; sleep 10; exit 1; }

[ -w /data ] || die "/data ist nicht beschreibbar. Gehoert data/server dem Benutzer aus PUID/PGID?"
[ -n "${LICENSE_KEY:-}" ] || die "Lizenzschluessel fehlt. Bitte ./manage.sh license $PLATFORM ausfuehren."
# Der Server schickt den Schluessel an seinen Anbieter, vertauschen darf also nicht passieren
case "$PLATFORM/$LICENSE_KEY" in
  fivem/vmp_*|vmp/cfxk_*) die "Das ist der Schluessel der anderen Plattform. Bitte ./manage.sh license $PLATFORM ausfuehren." ;;
esac
if [ "$PLATFORM" = vmp ] && [ "${STEAM_WEB_API_KEY:-none}" = none ]; then
  log "WARNUNG: STEAM_WEB_API_KEY fehlt. VMP erkennt Spieler ueber Steam, ohne ihn weist QBCore sie ab."
fi

# QBCore wird automatisch geladen, bei Qbox liegt die eigene Source schon in resources/
case "$FRAMEWORK" in
  qbcore) /opt/fivem/install-resources.sh ;;
  qbox) [ -f "/data/resources/[qbx]/qbx_core/fxmanifest.lua" ] \
          || die "FRAMEWORK=qbox, aber [qbx]/qbx_core fehlt in data/server/resources." ;;
  *) die "FRAMEWORK muss qbcore oder qbox sein, nicht '$FRAMEWORK'." ;;
esac

# Eigene Ressourcen aus dem Repo als [custom] kopieren (FXServer folgt keinen Links)
rm -rf "/data/resources/[custom]"
cp -r /custom "/data/resources/[custom]"

# --- Datenbank ---------------------------------------------------------------
export MYSQL_PWD="$DB_PASSWORD"
sql() { mariadb --skip-ssl -h "$DB_HOST" -u "$DB_USER" "$DB_NAME" "$@"; }
for _ in $(seq 1 30); do sql -e 'SELECT 1' >/dev/null 2>&1 && break; sleep 2; done
sql -e 'SELECT 1' >/dev/null || die "Datenbank $DB_HOST nicht erreichbar"

if [ "$FRAMEWORK" = qbox ] && ! sql -e 'SELECT 1 FROM _schema_qbox' >/dev/null 2>&1; then
  log "Importiere Qbox-Datenbankschema ..."
  IFS='|' read -r _ _ url sha256 _ < <(grep '^sql-qbox|' /opt/fivem/resources.lock)
  curl -fsSL --retry 5 -o /data/qbox.sql "$url"
  echo "$sha256  /data/qbox.sql" | sha256sum -c --quiet -
  while read -r file; do
    [[ -z "$file" || "$file" == \#* ]] && continue
    [ -f "/data/resources/$file" ] || { log "Uebersprungen, nicht vorhanden: $file"; continue; }
    # Mit IF NOT EXISTS schadet ein zweiter Lauf nach einem Abbruch nicht
    sed -E 's/CREATE TABLE `/CREATE TABLE IF NOT EXISTS `/; s/ADD COLUMN `/ADD COLUMN IF NOT EXISTS `/' \
      "/data/resources/$file" | sql || die "Datenbankdatei fehlerhaft: $file"
  done < /opt/fivem/qbox-schema.txt
  sql < /data/qbox.sql
  sql -e 'CREATE TABLE IF NOT EXISTS _schema_qbox (id INT PRIMARY KEY)'
fi
if [ "$FRAMEWORK" = qbcore ] && [ ! -f /data/.schema-imported ]; then
  IFS='|' read -r _ _ url sha256 _ < <(grep '^sql|' /opt/fivem/resources.lock)
  log "Importiere QBCore-Datenbankschema ..."
  curl -fsSL --retry 5 -o /data/qbcore.sql "$url"
  echo "$sha256  /data/qbcore.sql" | sha256sum -c --quiet -
  # Das Schema nutzt nur CREATE TABLE IF NOT EXISTS, ein zweiter Lauf schadet nicht
  sql < /data/qbcore.sql
  touch /data/.schema-imported
fi
unset MYSQL_PWD

# --- Hilfsressource fuer sauberes Stoppen ------------------------------------
stopper="/data/resources/[system]/graceful-stop"
rm -rf "$stopper"; mkdir -p "$stopper"
cp /opt/fivem/graceful-stop/* "$stopper/"
echo 0 > "$stopper/stop.flag"

# --- Werte aus der .env ------------------------------------------------------
gen=/data/.generated.cfg
if [ "$FRAMEWORK" = qbox ]; then admin=group.admin; else admin=qbcore.god; fi
echo "exec /config/$FRAMEWORK.cfg" > /data/.framework.cfg
( umask 077
  {
    echo "# Automatisch aus der .env erzeugt, Aenderungen gehen beim Start verloren"
    echo "endpoint_add_tcp \"0.0.0.0:${FIVEM_PORT}\""
    echo "endpoint_add_udp \"0.0.0.0:${FIVEM_PORT}\""
    echo "sv_licenseKey \"${LICENSE_KEY}\""
    echo "sv_maxclients ${MAX_CLIENTS}"
    echo "set steam_webApiKey \"${STEAM_WEB_API_KEY}\""
    echo "set mysql_connection_string \"mysql://${DB_USER}:${DB_PASSWORD}@${DB_HOST}/${DB_NAME}?charset=utf8mb4\""
    echo "setr qb_locale \"${QB_LOCALE}\""
    echo "setr ox:locale \"${QB_LOCALE}\""
    echo "setr illenium-appearance:locale \"${QB_LOCALE}\""
    for id in ${ADMIN_IDENTIFIERS:-}; do
      echo "add_principal identifier.${id} $admin"
    done
  } > "$gen"
)
unset LICENSE_KEY DB_PASSWORD

# --- Start -------------------------------------------------------------------
cfx=/opt/cfx/alpine
if [ "$(uname -m)" = aarch64 ]; then emu=(FEX); else emu=(); fi
log "Starte $PLATFORM-Server Build $(cat /opt/cfx/BUILD) auf Port ${FIVEM_PORT} (${emu[0]:-ohne Emulator}) ..."
cd /data
args=(+set onesync on +exec /config/server.cfg)
if [ "${TXADMIN:-false}" = true ]; then
  # Ohne +exec startet FXServer als txAdmin und dieses startet den Spielserver
  args=()
  export TXHOST_DATA_PATH=/data/txadmin TXHOST_TXA_PORT=40120
  if ! grep -qs dataPath /data/txadmin/default/config.json; then
    ( umask 077
      mkdir -p /data/txadmin/default/data /data/txadmin/default/logs
      echo '{"version":2,"server":{"dataPath":"/data","cfgPath":"/config/server.cfg","onesync":"on","autoStart":true}}' \
        > /data/txadmin/default/config.json )
  fi
  log "txAdmin ist eingeschaltet. Adresse und PIN: ./manage.sh txadmin"
fi
"${emu[@]}" "$cfx/opt/cfx-server/ld-musl-x86_64.so.1" \
  --library-path "$cfx/usr/lib/v8/:$cfx/lib/:$cfx/usr/lib/" -- \
  "$cfx/opt/cfx-server/FXServer" \
  +set citizen_dir "$cfx/opt/cfx-server/citizen/" \
  "${args[@]}" "$@" <&0 &
pid=$!; started=$SECONDS

# "docker stop": erst Spieler speichern lassen, dann beenden. Der Konsolenbefehl
# "quit" hilft hier nicht, FXServer stuerzt damit unter FEX ab.
shutdown() {
  log "Stoppe Server ..."
  # Mit txAdmin kann der Spielserver aus sein, dann gibt es nichts zu speichern
  if [ "${TXADMIN:-false}" = true ] \
      && ! curl -fsS -m 3 "http://127.0.0.1:${FIVEM_PORT}/info.json" >/dev/null 2>&1; then
    kill -TERM "$pid" 2>/dev/null || true
    return 0
  fi
  printf 1 > "$stopper/stop.flag"
  for _ in $(seq 1 20); do
    [ "$(cat "$stopper/stop.flag" 2>/dev/null)" = 2 ] && break
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 1
  done
  [ "$(cat "$stopper/stop.flag" 2>/dev/null)" = 2 ] || log "Keine Antwort vom Server, beende trotzdem."
  kill -TERM "$pid" 2>/dev/null || true
}
stopping=
trap 'stopping=1; shutdown' TERM INT
code=0; wait "$pid" || code=$?
if [ -n "$stopping" ]; then exit 0; fi
log "FXServer hat sich beendet (Code $code)."
# VMP beendet sich bei abgelehntem Schluessel so abrupt, dass die eigene Meldung oft fehlt
if [ "$PLATFORM" = vmp ] && [ "$code" = 1 ] && [ $((SECONDS - started)) -lt 60 ]; then
  die "VMP hat den Start abgelehnt, fast immer wegen eines ungueltigen Schluessels. Neu eintragen: ./manage.sh license vmp"
fi
exit "$code"
