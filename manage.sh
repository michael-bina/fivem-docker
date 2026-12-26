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

usage() {
  cat <<'T'
Aufruf: ./manage.sh BEFEHL

  start              Image bauen (falls noetig) und Server starten
  stop               Server und Datenbank stoppen, Daten bleiben erhalten
  restart            Server neu starten, z. B. nach Aenderung von config/server.cfg
  status             Container, Auslastung und Erreichbarkeit anzeigen
  logs               Serverausgabe verfolgen (Ende: Strg+C)
  console            Serverkonsole oeffnen (verlassen: Strg+P, dann Strg+Q)
  license            Lizenzschluessel eintragen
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
  restart) up && docker compose restart fivem ;;
  logs)    docker compose logs -f --tail 200 fivem ;;
  console) docker attach fivem-server ;;
  db)
    docker compose exec db sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" exec mariadb -u "$MARIADB_USER" "$MARIADB_DATABASE"' ;;

  status)
    docker compose ps
    echo
    docker stats --no-stream fivem-server fivem-db || true
    port=$(env_get FIVEM_PORT)
    echo
    if curl -fsS -m 8 "http://127.0.0.1:$port/info.json" >/dev/null 2>&1; then
      echo "Server antwortet auf Port $port. Im LAN: connect $(hostname -I | awk '{print $1}'):$port"
    else
      echo "Server antwortet (noch) nicht auf Port $port. Details: ./manage.sh logs"
      # Haeufigste Ursache direkt nennen, der Container startet sonst nur endlos neu
      why=$(docker compose logs --no-log-prefix --tail 80 fivem 2>/dev/null \
        | grep -aoE 'Could not authenticate server license key[^[]*|FEHLER: .*' | tail -1 | tr -d '\033\r' || true)
      if [ -n "$why" ]; then echo; echo "Grund: $why"; fi
      if [[ "$why" == *license* ]]; then echo "Loesung: ./manage.sh license, danach ./manage.sh start"; fi
    fi ;;

  txadmin)
    [ "$(env_get TXADMIN)" = true ] || die "txAdmin ist aus. In der .env TXADMIN=true setzen, danach ./manage.sh start"
    ip=$(hostname -I | awk '{print $1}')
    if [ "$(env_get TXADMIN_BIND)" = 0.0.0.0 ]; then
      echo "Adresse: http://$ip:40120"
    else
      echo "Auf deinem PC ausfuehren und offen lassen:  ssh -L 40120:127.0.0.1:40120 $(id -un)@$ip"
      echo "Dann im Browser oeffnen:                    http://localhost:40120"
    fi
    if [ -f data/server/txadmin/admins.json ]; then
      echo "Das Hauptkonto ist schon angelegt."
    else
      pin=$(docker compose logs --no-log-prefix fivem 2>/dev/null | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g' \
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
        env_put COMPOSE_PROFILES phpmyadmin
        docker compose pull -q phpmyadmin web
        docker compose up -d phpmyadmin web
        echo "Eingeschaltet. Zugangsdaten: ./manage.sh phpmyadmin" ;;
      off)
        docker compose --profile phpmyadmin stop web phpmyadmin
        env_put COMPOSE_PROFILES ""
        echo "ALTER USER IF EXISTS 'verwaltung'@'%' ACCOUNT LOCK;" | sql_root
        echo "phpMyAdmin ist aus, das Datenbank-Konto ist gesperrt." ;;
      "")
        [ "$(env_get COMPOSE_PROFILES)" = phpmyadmin ] || die "phpMyAdmin ist aus. Einschalten: ./manage.sh phpmyadmin on"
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
    echo "Lizenzschluessel kostenlos erstellen: https://portal.cfx.re (Server > Registration Keys)"
    read -r -s -p "Schluessel einfuegen (Eingabe bleibt unsichtbar): " key; echo
    [[ "$key" =~ ^cfxk_[A-Za-z0-9]+_[A-Za-z0-9]+$ ]] || die "Das ist kein vollstaendiger Schluessel. Erwartet wird cfxk_..._..., genau einmal eingefuegt."
    # Ueber stdin statt Argument, damit der Schluessel nicht in der Prozessliste steht
    printf 's/^FIVEM_LICENSE_KEY=.*/FIVEM_LICENSE_KEY=%s/\n' "$key" | sed -i -f /dev/stdin .env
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
    du -sh "$dir"
    echo "Achtung: config.tar.gz enthaelt die .env mit Kennwoertern." ;;

  restore)
    dir="${2:-}"; [ -d "$dir" ] || dir="backups/$dir"
    [ -n "${2:-}" ] && [ -f "$dir/db.sql.gz" ] && [ -f "$dir/resources.tar.gz" ] || die "Keine Sicherung gefunden. Vorhanden: $(ls backups 2>/dev/null | xargs)"
    gzip -t "$dir/db.sql.gz" && gzip -t "$dir/resources.tar.gz" || die "Sicherung ist beschaedigt."
    read -r -p "Aktuelle Datenbank und Ressourcen durch $dir ersetzen? [j/N] " a
    [[ "$a" =~ ^[jJyY] ]] || die "Abgebrochen."
    up --wait db
    docker compose stop fivem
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
    up --build && docker compose restart fivem ;;

  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac
