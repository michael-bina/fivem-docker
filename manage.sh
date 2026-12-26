#!/bin/bash
# Verwaltung des FiveM/QBCore-Servers. Uebersicht: ./manage.sh help
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

env_get() { sed -n "s/^$1=//p" .env | tail -1; }
# Wert ersetzen oder ergaenzen, ueber stdin, damit nichts in der Prozessliste steht
env_put() {
  grep -q "^$1=" .env || echo "$1=" >> .env
  printf 's|^%s=.*|%s=%s|\n' "$1" "$1" "$2" | sed -i -f /dev/stdin .env
}
random() { od -An -N16 -tx1 /dev/urandom | tr -d ' \n'; }
has_profile() { [[ ",$(env_get COMPOSE_PROFILES)," == *",$1,"* ]]; }
# set_profile NAME an|aus
set_profile() {
  local out= p list
  IFS=, read -ra list <<< "$(env_get COMPOSE_PROFILES)"
  for p in "${list[@]}"; do [ -z "$p" ] || [ "$p" = "$1" ] || out+="$p,"; done
  [ "$2" = aus ] || out+="$1,"
  env_put COMPOSE_PROFILES "${out%,}"
}
sql_root() {
  docker compose exec -T db sh -c 'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb -u root'
}
# Aendert sich die MTU, legt Compose das Netz neu an, haengt vorhandene Container aber
# ohne den Namen "db" wieder ein. Deshalb dann vorher alles abbauen (Daten bleiben).
up() {
  local want have
  want=$(env_get DOCKER_MTU)
  if have=$(docker network inspect fivem-qbcore_internal \
      --format '{{index .Options "com.docker.network.driver.mtu"}}' 2>/dev/null) \
      && [ "$have" != "${want:-1500}" ]; then
    docker compose down
  fi
  docker compose up -d "$@"
}
die() { echo "Fehler: $*" >&2; exit 1; }

# srv ist die gewaehlte Plattform: fivem oder vmp
srv=fivem
if [ -f .env ]; then
  if has_profile vmp; then srv=vmp; elif ! has_profile fivem; then set_profile fivem an; fi
  # Muss vorher da sein, sonst legt Docker den Ordner als root an
  mkdir -p data/server/resources data/vmp/resources
fi
if [ "$srv" = vmp ]; then
  datadir=data/vmp; txvar=VMP_TXADMIN
else
  datadir=data/server; txvar=TXADMIN
fi

usage() {
  cat <<'T'
Aufruf: ./manage.sh BEFEHL

  use fivem|vmp      Plattform umschalten. Es laeuft immer nur eine
  start              Image bauen (falls noetig) und Server starten
  stop               Server und Datenbank stoppen, Daten bleiben erhalten
  restart            Server neu starten, z. B. nach Aenderung von config/server.cfg
  status             Container, Auslastung und Erreichbarkeit anzeigen
  logs               Serverausgabe verfolgen (Ende: Strg+C)
  console            Serverkonsole oeffnen (verlassen: Strg+P, dann Strg+Q)
  framework NAME     Grundgeruest umstellen: qbcore oder qbox (eigene Source)
  license [vmp]      Lizenzschluessel fuer FiveM oder VMP eintragen
  steamkey           Steam Web API Key eintragen (fuer VMP noetig)
  txadmin            Adresse und PIN der Weboberflaeche txAdmin anzeigen
  phpmyadmin         Zugangsdaten anzeigen. Mit "on [ADRESSE]" ein-, mit "off" ausschalten
  db                 SQL-Konsole der Datenbank oeffnen
  backup             Datenbank, Ressourcen und Konfiguration sichern
  restore ORDNER     Sicherung aus backups/ zurueckspielen
  reinstall NAME     Eine Ressource frisch laden, z. B. '[qb]/qb-core'
T
}

case "${1:-help}" in
  start)   up --build ;;
  stop)    docker compose stop ;;
  restart) up && docker compose restart "$srv" ;;
  logs)    docker compose logs -f --tail 200 "$srv" ;;
  console) docker attach "$srv-server" ;;

  use)
    new="${2:-}"
    case "$new" in
      fivem) old=vmp; key=$(env_get FIVEM_LICENSE_KEY) ;;
      vmp)   old=fivem; key=$(env_get VMP_LICENSE_KEY) ;;
      *) die "Aufruf: ./manage.sh use fivem|vmp. Gerade gewaehlt: $srv" ;;
    esac
    # Erst alles pruefen und bauen, der laufende Server bleibt so lange an
    [ -n "$key" ] || die "Der Schluessel fuer $new fehlt. Eintragen mit: ./manage.sh license $new"
    if [ "$new" = vmp ] && [[ "$(env_get STEAM_WEB_API_KEY)" =~ ^(none)?$ ]]; then
      echo "Achtung: Ohne Steam Web API Key kann auf VMP niemand spielen. Eintragen mit: ./manage.sh steamkey"
    fi
    docker compose --profile "$new" build "$new"
    docker compose --profile "$old" stop "$old"
    set_profile "$old" aus; set_profile "$new" an
    up
    echo "Umgeschaltet auf $new. Pruefen mit: ./manage.sh status" ;;

  framework)
    new="${2:-}"; old=$(env_get FRAMEWORK); old=${old:-qbcore}
    case "$new" in qbcore|qbox) ;; *) die "Aufruf: ./manage.sh framework qbcore|qbox. Gerade gewaehlt: $old" ;; esac
    [ "$new" != "$old" ] || die "$new ist schon gewaehlt."
    docker compose stop "$srv"
    # Ressourcen des alten Grundgeruests beiseitelegen. Der Ordner selbst bleibt, SFTP haengt daran.
    if [ "$old" = qbox ]; then core='[qbx]/qbx_core'; else core='[qb]/qb-core'; fi
    if [ -d "data/server/resources/$core" ]; then
      keep="data/server/alt/$(date +%Y-%m-%d_%H-%M-%S)-$old"; mkdir -p "$keep"
      find data/server/resources -mindepth 1 -maxdepth 1 -exec mv -t "$keep" {} +
      echo "Bisherige Ressourcen liegen in $keep"
    fi
    env_put FRAMEWORK "$new"; env_put DB_NAME "$new"
    up --wait db
    # Eigene Datenbank je Grundgeruest, die alte bleibt unveraendert
    { echo "CREATE DATABASE IF NOT EXISTS \`$new\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
      echo "GRANT ALL PRIVILEGES ON \`$new\`.* TO '$(env_get DB_USER)'@'%';"
      [ -z "$(env_get PHPMYADMIN_DB_PASSWORD)" ] || echo "GRANT ALL PRIVILEGES ON \`$new\`.* TO 'verwaltung'@'%';"
    } | sql_root
    echo "Umgestellt auf $new. Starten mit: ./manage.sh start" ;;

  db)
    docker compose exec db sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" exec mariadb -u "$MARIADB_USER" "$MARIADB_DATABASE"' ;;

  status)
    echo "Plattform: $srv"
    docker compose ps
    echo
    docker stats --no-stream "$srv-server" fivem-db || true
    port=$(env_get FIVEM_PORT)
    echo
    if curl -fsS -m 8 "http://127.0.0.1:$port/info.json" >/dev/null 2>&1; then
      echo "Server antwortet auf Port $port. Im LAN: connect $(hostname -I | awk '{print $1}'):$port"
    else
      echo "Server antwortet (noch) nicht auf Port $port. Details: ./manage.sh logs"
      # Haeufigste Ursache direkt nennen, der Container startet sonst nur endlos neu
      why=$(docker compose logs --no-log-prefix --tail 80 "$srv" 2>/dev/null \
        | grep -aoE 'Could not authenticate server license key[^[]*|Invalid license|The VMP licensing server.*|FEHLER: .*' | tail -1 | tr -d '\033\r' || true)
      if [ -n "$why" ]; then echo; echo "Grund: $why"; fi
      if [[ "$why" == *license* ]]; then echo "Loesung: ./manage.sh license $srv, danach ./manage.sh start"; fi
    fi ;;

  txadmin)
    [ "$(env_get $txvar)" = true ] || die "txAdmin ist aus. In der .env $txvar=true setzen, danach ./manage.sh start"
    ip=$(hostname -I | awk '{print $1}')
    if [ "$(env_get TXADMIN_BIND)" = 0.0.0.0 ]; then
      echo "Adresse: http://$ip:40120"
    else
      echo "Auf deinem PC ausfuehren und offen lassen:  ssh -L 40120:127.0.0.1:40120 $(id -un)@$ip"
      echo "Dann im Browser oeffnen:                    http://localhost:40120"
    fi
    if [ -f $datadir/txadmin/admins.json ]; then
      echo "Das Hauptkonto ist schon angelegt."
    else
      pin=$(docker compose logs --no-log-prefix "$srv" 2>/dev/null | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' \
        | grep -A1 'Use the PIN below' | grep -oE '[0-9]{4}[^0-9:]*$' | grep -oE '^[0-9]{4}' | tail -1 || true)
      echo "PIN fuer die erste Anmeldung: ${pin:-noch nicht da, gleich noch einmal versuchen}"
    fi ;;

  phpmyadmin)
    case "${2:-}" in
      on)
        host=${3:-$(env_get PHPMYADMIN_HOST)}
        host=${host:-$(hostname -I | awk '{print $1}')}
        [[ "$host" =~ ^[A-Za-z0-9.-]+$ ]] || die "Ungueltige Adresse: $host"
        # Fuer private Adressen gibt es keine oeffentlichen Zertifikate
        tls=public
        private='^(10\.|127\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.)'
        if [[ "$host" =~ $private ]] || [[ "$host" != *.* ]] || [[ "$host" == *.local ]]; then
          tls=intern
        fi
        [ -n "$(env_get PHPMYADMIN_PASSWORD)" ] || env_put PHPMYADMIN_PASSWORD "$(random)"
        [ -n "$(env_get PHPMYADMIN_DB_PASSWORD)" ] || env_put PHPMYADMIN_DB_PASSWORD "$(random)"
        env_put PHPMYADMIN_HOST "$host"
        env_put PHPMYADMIN_TLS "$tls"
        up --wait db
        # Eigenes Konto, damit das Kennwort des Spielservers nie im Browser landet
        sql_root <<S
CREATE USER IF NOT EXISTS 'verwaltung'@'%';
ALTER USER 'verwaltung'@'%' IDENTIFIED BY '$(env_get PHPMYADMIN_DB_PASSWORD)' ACCOUNT UNLOCK;
GRANT ALL PRIVILEGES ON \`$(env_get DB_NAME)\`.* TO 'verwaltung'@'%';
S
        set_profile phpmyadmin an
        docker compose pull -q phpmyadmin web
        docker compose up -d phpmyadmin web
        echo "Eingeschaltet. Zugangsdaten: ./manage.sh phpmyadmin" ;;
      off)
        docker compose --profile phpmyadmin stop web phpmyadmin
        set_profile phpmyadmin aus
        echo "ALTER USER IF EXISTS 'verwaltung'@'%' ACCOUNT LOCK;" | sql_root
        echo "phpMyAdmin ist aus, das Datenbank-Konto ist gesperrt." ;;
      "")
        has_profile phpmyadmin || die "phpMyAdmin ist aus. Einschalten: ./manage.sh phpmyadmin on"
        cat <<T
Adresse:  https://$(env_get PHPMYADMIN_HOST)/

1. Abfrage im Browser:   Benutzer  admin
                         Kennwort  $(env_get PHPMYADMIN_PASSWORD)
2. Anmeldung phpMyAdmin: Benutzer  verwaltung
                         Kennwort  $(env_get PHPMYADMIN_DB_PASSWORD)
T
        ;;
      *) die "Aufruf: ./manage.sh phpmyadmin [on [ADRESSE] | off]" ;;
    esac ;;

  license)
    [ -f .env ] || die "Bitte zuerst ./setup.sh ausfuehren."
    case "${2:-fivem}" in
      fivem) keyvar=FIVEM_LICENSE_KEY; form='^cfxk_[A-Za-z0-9]+_[A-Za-z0-9]+$'; hint='cfxk_..._...'
             echo "FiveM-Schluessel erstellen: https://portal.cfx.re (Server > Registration Keys)" ;;
      vmp)   keyvar=VMP_LICENSE_KEY; form='^vmp_[A-Za-z0-9_-]{8,}$'; hint='vmp_...'
             echo "VMP-Schluessel erstellen: https://dev.vmp.ir" ;;
      *) die "Aufruf: ./manage.sh license [fivem|vmp]" ;;
    esac
    read -r -s -p "Schluessel einfuegen (Eingabe bleibt unsichtbar): " key; echo
    [[ "$key" =~ $form ]] || die "Das ist kein vollstaendiger Schluessel. Erwartet wird $hint, genau einmal eingefuegt."
    env_put "$keyvar" "$key"
    echo "Gespeichert in .env. Uebernehmen mit: ./manage.sh start" ;;

  steamkey)
    [ -f .env ] || die "Bitte zuerst ./setup.sh ausfuehren."
    echo "Schluessel erstellen: https://steamcommunity.com/dev/apikey"
    read -r -s -p "Schluessel einfuegen (Eingabe bleibt unsichtbar): " key; echo
    [[ "$key" =~ ^[A-Fa-f0-9]{32}$ ]] || die "Erwartet werden genau 32 Zeichen aus 0-9 und A-F."
    env_put STEAM_WEB_API_KEY "$key"
    echo "Gespeichert in .env. Uebernehmen mit: ./manage.sh start" ;;

  backup)
    umask 077
    dir="backups/$(date +%Y-%m-%d_%H-%M-%S)"
    mkdir -p "$dir"; chmod 700 "$dir"
    docker compose exec -T db sh -c \
      'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb-dump -u root --single-transaction --routines "$MARIADB_DATABASE"' \
      | gzip > "$dir/db.sql.gz"
    tx=(); [ ! -d data/server/txadmin ] || tx=(txadmin)
    tar -czf "$dir/resources.tar.gz" -C data/server resources "${tx[@]}"
    tar -czf "$dir/config.tar.gz" config resources-custom .env
    [ ! -d data/vmp/txadmin ] || tar -czf "$dir/vmp-txadmin.tar.gz" -C data/vmp txadmin
    du -sh "$dir"
    echo "Achtung: config.tar.gz enthaelt die .env mit Kennwoertern." ;;

  restore)
    dir="${2:-}"; [ -d "$dir" ] || dir="backups/$dir"
    [ -n "${2:-}" ] && [ -f "$dir/db.sql.gz" ] && [ -f "$dir/resources.tar.gz" ] || die "Keine Sicherung gefunden. Vorhanden: $(ls backups 2>/dev/null | xargs)"
    gzip -t "$dir/db.sql.gz" && gzip -t "$dir/resources.tar.gz" || die "Sicherung ist beschaedigt."
    read -r -p "Aktuelle Datenbank und Ressourcen durch $dir ersetzen? [j/N] " a
    [[ "$a" =~ ^[jJyY] ]] || die "Abgebrochen."
    up --wait db
    docker compose stop "$srv"
    old="data/server/resources.vor-restore-$(date +%s)"
    [ ! -e data/server/resources ] || mv data/server/resources "$old"
    tar -xzf "$dir/resources.tar.gz" -C data/server
    gunzip -c "$dir/db.sql.gz" | docker compose exec -T db sh -c \
      'MYSQL_PWD="$MARIADB_ROOT_PASSWORD" exec mariadb -u root "$MARIADB_DATABASE"'
    touch data/server/.schema-imported
    up
    echo "Fertig. Die vorherigen Ressourcen liegen in $old." ;;

  reinstall)
    name="${2:-}"
    [ -n "$name" ] && cut -d'|' -f2 fivem/resources.lock | grep -qxF -- "$name" || die "Unbekannt. Namen stehen in fivem/resources.lock, Spalte 2."
    if [ -d "data/server/resources/$name" ]; then
      keep="data/server/alt/$(date +%Y-%m-%d_%H-%M-%S)/$name"
      mkdir -p "$(dirname "$keep")"
      mv "data/server/resources/$name" "$keep"
      echo "Alte Version liegt in $keep"
    fi
    up --build && docker compose restart "$srv" ;;

  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac
