# FiveM + QBCore auf dem Raspberry Pi (Docker)

Ein kompletter FiveM-Roleplay-Server mit aktuellem [QBCore](https://github.com/qbcore-fivem) und MariaDB für Raspberry Pi. Läuft genauso auf normalen x86-Rechnern mit Ubuntu oder Debian. Ein Skript richtet alles ein. Alle Versionen sind festgeschrieben, dadurch bekommt jede Installation denselben Stand.

| Bestandteil | Version |
|---|---|
| FXServer (FiveM-Artifact) | 38435, von Cfx.re empfohlen, x86_64 |
| Emulator | [FEX-Emu](https://github.com/FEX-Emu/FEX) aus dem offiziellen Paketarchiv |
| QBCore | offizielles txAdmin-Rezept, 72 Pakete auf feste Commits gesetzt |
| Datenbank | MariaDB 11.4 LTS |

> **Warum ein Emulator?** FiveM gibt es nur für x86-Prozessoren, der Raspberry Pi hat einen ARM-Prozessor. FEX-Emu übersetzt das Programm zur Laufzeit. Das kostet Leistung und wird von Cfx.re nicht offiziell unterstützt. Auf x86-Rechnern läuft FiveM direkt, ohne Emulator. Das Setup erkennt das selbst.

## Voraussetzungen

- Eines von beiden:
  - Raspberry Pi 4 oder 5, empfohlen mit 8 GB RAM. Getestet auf einem **Pi 4 mit 8 GB**.
  - PC, Server oder virtuelle Maschine mit x86-Prozessor (amd64), mindestens 4 GB RAM.
- **64-Bit**-System: Raspberry Pi OS, Debian oder Ubuntu. Getestet mit Debian 13 auf dem Pi. Unter Ubuntu 22.04 und 24.04 (x86) sowie 24.04 (ARM) sind Setup und Serverstart bis zur Lizenzprüfung getestet.
- Etwa 8 GB freier Speicher. Eine SSD ist schneller und haltbarer als eine SD-Karte.
- Ein kostenloser **Lizenzschlüssel** (`cfxk_...`) von <https://portal.cfx.re>.

## Installation

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/michael-bina/fivem-docker.git
cd fivem-docker
./setup.sh
```

Das Skript fragt nach dem sudo-Kennwort und dem Lizenzschlüssel. Den Rest erledigt es selbst:

1. Hardware, Speicher und Kernel prüfen
2. Docker installieren, falls es fehlt
3. Zufällige Datenbank-Kennwörter in `.env` erzeugen
4. Image bauen, QBCore herunterladen, Datenbank anlegen, Server starten

**Raspberry Pi 5:** Er startet normalerweise einen Kernel mit 16K-Speicherseiten, FEX-Emu braucht 4K. Das Skript bietet die Umstellung an. Danach neu starten und `./setup.sh` noch einmal ausführen.

Der erste Start dauert einige Minuten, spätere etwa 35 Sekunden. Prüfen mit:

```bash
./manage.sh status
```

## Verbinden

Im FiveM-Client **F8** drücken und eingeben:

```
connect IP-DES-RASPBERRY:30120
```

### Spieler aus dem Internet

Im Router diese Weiterleitungen zum Raspberry Pi anlegen. **Beide** werden gebraucht:

| Protokoll | Port außen | Port innen |
|---|---|---|
| TCP | 30120 | 30120 |
| UDP | 30120 | 30120 |

- Dem Pi im Router eine feste IP-Adresse geben.
- Spieler verbinden sich mit `connect DEINE-ÖFFENTLICHE-IP:30120`.
- Bei **DS-Lite oder CGNAT** hat der Anschluss keine eigene öffentliche IPv4-Adresse, dann funktioniert die Weiterleitung nicht. Eine öffentliche IPv4-Adresse beim Anbieter anfragen.
- Nur diesen Port öffnen. Die Datenbank ist absichtlich nicht von außen erreichbar.

## Admin werden

1. Einmal mit dem Server verbinden und einen Charakter erstellen.
2. Die eigene Kennung aus der Datenbank lesen:
   ```bash
   echo "SELECT name, license FROM players;" | docker compose exec -T db sh -c 'MYSQL_PWD=$MARIADB_PASSWORD mariadb -u $MARIADB_USER $MARIADB_DATABASE'
   ```
3. In `.env` eintragen, mehrere mit Leerzeichen getrennt:
   ```
   ADMIN_IDENTIFIERS=license:abcdef0123456789
   ```
4. `./manage.sh start` ausführen.

## Tägliche Befehle

| Befehl | Wirkung |
|---|---|
| `./manage.sh start` | Starten, übernimmt auch Änderungen an `.env` |
| `./manage.sh stop` | Spieler speichern und stoppen |
| `./manage.sh restart` | Neu starten, z. B. nach Änderung an `config/server.cfg` |
| `./manage.sh status` | Zustand und Auslastung |
| `./manage.sh logs` | Ausgabe verfolgen |
| `./manage.sh console` | Serverkonsole, verlassen mit Strg+P, Strg+Q |
| `./manage.sh backup` | Alles sichern |
| `./manage.sh restore ORDNER` | Sicherung zurückspielen |

Nach einem Neustart des Raspberry Pi startet der Server von selbst.

## Weitere Doku

- [VMP](docs/VMP.md): Zweite Plattform, umschaltbar mit `./manage.sh use fivem|vmp`
- [Eigene Qbox-Source](docs/QBOX.md): Qbox statt QBCore benutzen
- [Betrieb](docs/BETRIEB.md): Einstellungen, eigene Skripte, Updates, Sicherung, Umzug auf einen anderen Pi
- [Aufbau](docs/AUFBAU.md): wie die Container funktionieren und warum
- [Fehlerbehebung](docs/FEHLERBEHEBUNG.md): häufige Probleme und Lösungen

## Leistung

Gemessen auf einem Raspberry Pi 4 (8 GB) mit allen QBCore-Ressourcen **ohne Spieler**: etwa 15–25 % eines CPU-Kerns und 520 MB RAM. Mit Spielern steigt die Last. `MAX_CLIENTS` steht deshalb auf 8 und sollte erst nach eigenen Tests erhöht werden.

## Zugangsdaten

Lizenzschlüssel und Kennwörter stehen nur in `.env`. Diese Datei, die Serverdaten (`data/`) und Sicherungen (`backups/`) sind in `.gitignore` eingetragen und gehören nie auf GitHub.
