# Betrieb

## Einstellungen

**`.env`** enthält alles, was sich von Installation zu Installation unterscheidet. Übernehmen mit `./manage.sh start`.

| Variable | Bedeutung |
|---|---|
| `FIVEM_LICENSE_KEY` | Lizenzschlüssel, verdeckt eintragen mit `./manage.sh license` |
| `VMP_*` | Zweite Plattform, siehe [VMP](VMP.md) |
| `FIVEM_PORT` | Port für Spieler (TCP und UDP) |
| `MAX_CLIENTS` | Spielerplätze |
| `QB_LOCALE` | Sprache der Skripte. Fehlt sie in einem Skript, erscheint dort Englisch |
| `ADMIN_IDENTIFIERS` | Admins mit allen Rechten |
| `STEAM_WEB_API_KEY` | Steam-Anmeldung, eintragen mit `./manage.sh steamkey`. Für VMP nötig |
| `TXADMIN` | `true` schaltet die Weboberfläche txAdmin ein |
| `TXADMIN_BIND` | `127.0.0.1` = txAdmin nur über SSH-Tunnel, `0.0.0.0` = im ganzen Netz |
| `PHPMYADMIN_*` | phpMyAdmin, wird von `./manage.sh phpmyadmin on` ausgefüllt |
| `COMPOSE_PROFILES` | Welche Teile laufen (`fivem` oder `vmp`, dazu `phpmyadmin`), wird von `./manage.sh` gepflegt |
| `DB_*` | Datenbank. Nach dem ersten Start nicht mehr ändern, MariaDB übernimmt neue Kennwörter nicht |
| `PUID`, `PGID` | Besitzer der Dateien unter `data/` |
| `DOCKER_MTU` | Paketgröße im Docker-Netz, wird bei jedem `./setup.sh` neu ermittelt |
| `TZ` | Zeitzone, wird beim Setup vom System übernommen |

**`config/server.cfg`** ist die gemeinsame Konfiguration. Welche Ressourcen starten, Sprachchat und Rechte stehen in **`config/qbcore.cfg`**, bei einer [eigenen Qbox-Source](QBOX.md) in `config/qbox.cfg`. Übernehmen mit `./manage.sh restart`.

**Servername, Beschreibung, Icon und Tags** werden im Cfx-Portal gepflegt (<https://portal.cfx.re/servers>), nicht in der `server.cfg`.

## QBCore anpassen

Die Ressourcen liegen nach dem ersten Start unter `data/server/resources/`, z. B. `data/server/resources/[qb]/qb-core/config.lua`. Änderungen dort bleiben bei Neustarts und Updates erhalten. Sie sind nicht in Git, also vorher `./manage.sh backup` ausführen.

## Eigene Skripte

Ordner mit `fxmanifest.lua` nach `resources-custom/` legen und `./manage.sh restart` ausführen. Sie starten automatisch und lassen sich mit committen. `resources-custom/beispiel` zeigt den Aufbau und darf gelöscht werden.

Bei jedem Start wird der Ordner neu in den Server kopiert. Deshalb immer in `resources-custom/` bearbeiten, nicht in `data/server/resources/[custom]`.

## Weboberfläche txAdmin

txAdmin steckt im FXServer und zeigt Konsole, Spieler, Sperren und geplante Neustarts im
Browser. QBCore, Datenbank und `server.cfg` bleiben dabei, wie sie sind.

1. In der `.env` `TXADMIN=true` setzen (fehlt die Zeile, einfach ergänzen).
2. `./manage.sh start`
3. `./manage.sh txadmin` zeigt Adresse und PIN.
4. Den SSH-Befehl aus der Ausgabe auf dem eigenen PC ausführen und offen lassen, dann
   http://localhost:40120 öffnen, die PIN eingeben und das Hauptkonto mit Cfx.re verknüpfen.
5. Einmal `./manage.sh restart`.

**Solange kein Hauptkonto angelegt ist, startet txAdmin den Spielserver nicht.** Mach
Schritt 1 bis 5 also am Stück.

- **Zugriff ohne Tunnel:** `TXADMIN_BIND=0.0.0.0` öffnet Port 40120 im ganzen Netz. Die Seite ist unverschlüsselt, und wer sich anmeldet, steuert den ganzen Server. Im Heimnetz ist das vertretbar, im Internet besser beim Tunnel bleiben. `ufw` schützt den Port nicht.
- **Konsole:** Mit txAdmin die „Live Console“ im Browser benutzen, nicht `./manage.sh console`.
- **Geplante Neustarts:** Settings → FXServer → Restart Schedule.
- **Rezepte (Recipes) nicht ausführen:** Sie installieren einen zweiten Server.
- **Ausschalten:** `TXADMIN=false`, dann `./manage.sh start`.

Die txAdmin-Daten liegen in `data/server/txadmin` und sind in `./manage.sh backup` enthalten.

## Datenbank im Browser: phpMyAdmin

```bash
./manage.sh phpmyadmin on    # einschalten
./manage.sh phpmyadmin       # Adresse und Zugangsdaten anzeigen
./manage.sh phpmyadmin off   # ausschalten
```

Der Spielserver läuft dabei weiter. So ist der Zugang geschützt:

- Nur über HTTPS. phpMyAdmin selbst hat keinen offenen Port.
- Zwei Kennwörter, beide zufällig erzeugt: zuerst die Abfrage im Browser, dann die Anmeldung in phpMyAdmin.
- Eigenes Datenbank-Konto `verwaltung`, nur für die QBCore-Datenbank. `root` ist gesperrt. Das Kennwort des Spielservers ändert sich nicht.

**Aus dem Internet:** Die Ports `80` und `443` (TCP) müssen frei und erreichbar sein, `80` auch
für die Verlängerung des Zertifikats. Es gilt sowohl für IP-Adressen als auch für Domains:
`./manage.sh phpmyadmin on db.example.de`

**Im Heimnetz:** Bei privaten Adressen erzeugt der Server selbst ein Zertifikat, davor warnt der Browser.

**Beim Bearbeiten beachten:** QBCore speichert Spieler laufend. Änderungen an einem Spieler, der
gerade online ist, werden überschrieben. Vor größeren Änderungen `./manage.sh backup` ausführen.

Neue Versionen lädt `docker compose pull phpmyadmin web && ./manage.sh start`. Weil die Seite im
Internet steht, bitte regelmäßig machen.

## Updates

Auf neue Versionen von QBCore und FXServer umstellen:

```bash
./manage.sh backup
python3 tools/update_lock.py     # schreibt neue Versionen fest
git diff fivem/                  # ansehen, was sich ändert
./manage.sh start                # baut das Image neu
```

- **FXServer** ist danach sofort aktuell.
- **Vorhandene Ressourcen** werden absichtlich nicht überschrieben, sonst gingen deine Anpassungen verloren. Einzelne Ressource erneuern:
  ```bash
  ./manage.sh reinstall '[qb]/qb-hud'
  ```
  Die alte Version bleibt unter `data/server/alt/` liegen, eigene Änderungen von dort übertragen.
- **Datenbank:** Das Schema wird nur beim ersten Start importiert. Ändert QBCore Tabellen, steht das in deren Versionshinweisen.

Neue FEX-Version holen: `docker compose build --no-cache --pull fivem`, dann `./manage.sh start`.

## Sicherung

```bash
./manage.sh backup
```

Legt unter `backups/DATUM/` drei Dateien an: `db.sql.gz` (Datenbank), `resources.tar.gz` (alle Ressourcen) und `config.tar.gz` (Konfiguration, eigene Skripte und `.env`).

`config.tar.gz` enthält Kennwörter und den Lizenzschlüssel. Die Sicherung nicht weitergeben und eine Kopie außerhalb des Pi aufbewahren.

Täglich um 5 Uhr automatisch (`crontab -e`, Pfad anpassen):

```
0 5 * * * /home/BENUTZER/fivem-docker/manage.sh backup
```

Alte Sicherungen werden nicht automatisch gelöscht. Eine enthält alle Ressourcen und ist rund 130 MB groß.

Zurückspielen:

```bash
./manage.sh restore 2026-01-31_05-00-00
```

Datenbank und Ressourcen werden ersetzt, `config.tar.gz` wird nicht automatisch entpackt. Die vorherigen Ressourcen bleiben unter `data/server/resources.vor-restore-*` liegen und können später gelöscht werden.

## Umzug auf einen anderen Raspberry Pi

**Frischer Server:** die Installation aus der README ausführen, fertig.

**Mit Spielständen und Anpassungen:**

1. Alter Pi: `./manage.sh backup`, dann `./manage.sh stop`
2. Neuer Pi: Repo klonen und `./setup.sh` ausführen
3. Den Sicherungsordner nach `backups/` auf dem neuen Pi kopieren, z. B.
   ```bash
   scp -r backups/DATUM BENUTZER@NEUER-PI:fivem-docker/backups/
   ```
4. Neuer Pi: eigene Konfiguration übernehmen, ohne die neue `.env` zu überschreiben:
   ```bash
   tar -xzf backups/DATUM/config.tar.gz --exclude=.env
   ./manage.sh restore DATUM
   ```
5. Portweiterleitung im Router auf den neuen Pi ändern

Einen Lizenzschlüssel nicht auf zwei gleichzeitig laufenden Servern verwenden.

## Entfernen

```bash
docker compose down        # Container entfernen, Daten bleiben
docker compose down -v     # Achtung: löscht auch die Datenbank endgültig
```
