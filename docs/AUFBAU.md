# Aufbau

```
Spieler ──TCP+UDP 30120──> fivem-server ──internes Docker-Netz──> fivem-db
                           FXServer (x86_64)                      MariaDB 11.4
                           in FEX-Emu (ARM64)
```

## Dateien

| Pfad | Zweck |
|---|---|
| `setup.sh` | Ersteinrichtung, kann gefahrlos wiederholt werden |
| `manage.sh` | Täglicher Betrieb |
| `docker-compose.yml` | Alle Container |
| `.env.example` | Vorlage für `.env` |
| `config/server.cfg` | Gemeinsame Konfiguration |
| `config/qbcore.cfg`, `config/qbox.cfg` | Ressourcen und Rechte je Grundgerüst (`FRAMEWORK`) |
| `resources-custom/` | Eigene Ressourcen |
| `fivem/Dockerfile` | Image mit FEX-Emu und FXServer |
| `fivem/entrypoint.sh` | Ablauf beim Start und Stopp |
| `fivem/install-resources.sh` | Lädt fehlende Ressourcen |
| `fivem/resources.lock` | Genaue Version jeder Ressource |
| `fivem/graceful-stop/` | Speichert Spieler vor dem Stoppen |
| `tools/update_lock.py` | Schreibt neue Versionen fest |
| `data/server/` | Laufzeitdaten, nicht in Git |

Die Datenbank liegt im Docker-Volume `fivem-qbcore_db`.

## Ablauf beim Start

1. Fehlende Ressourcen aus `resources.lock` herunterladen. Vorhandene bleiben unberührt, ein abgebrochener Download wird beim nächsten Start fortgesetzt.
2. `resources-custom/` als `[custom]` hineinkopieren.
3. Beim ersten Mal das QBCore-Schema in die Datenbank importieren.
4. Aus der `.env` die Datei `data/server/.generated.cfg` mit Port, Lizenz und Datenbankzugang schreiben.
5. FXServer starten, auf ARM64 über FEX-Emu, auf x86 direkt.

## Entscheidungen

**FEX-Emu statt box64.** Für FXServer unter box64 gibt es keinen dokumentierten Erfolg, unter FEX-Emu schon. FXServer bringt eine eigene Alpine-Umgebung mit, die FEX direkt als x86-Dateisystem dient. Ein zusätzliches Dateisystem von über 1 GB entfällt dadurch.

**Kein txAdmin.** Der Server startet direkt mit `server.cfg`. Die Verwaltung übernehmen `manage.sh` und im Spiel `qb-adminmenu`. Das spart Leistung und einen offenen Verwaltungsport.

**MariaDB 11.4.** Ab 11.5 ist eine andere Kollation Standard, mit der der Datenbanktreiber der Ressource oxmysql Probleme haben kann.

**Festgeschriebene Versionen.** GitHub-Ressourcen sind über den Commit bestimmt, Archive, Schema und FXServer über SHA-256-Prüfsummen. Ausnahme ist FEX-Emu: Das Paketarchiv behält nur die neueste Version, deshalb wird beim Bauen die aktuelle genommen. Die Pakete sind signiert, der Schlüssel liegt in `fivem/fex-ppa.asc`.

**Sauberes Stoppen.** QBCore speichert Spieler alle fünf Minuten und beim Verlassen. Vor dem Stoppen meldet `graceful-stop` deshalb alle ab und wartet fünf Sekunden auf die Datenbank. Der Konsolenbefehl `quit` lässt FXServer unter FEX abstürzen und wird darum nicht benutzt.

## Sicherheit

- FXServer läuft ohne Root-Rechte und ohne gelockerte Docker-Sicherheitsprofile.
- Die Datenbank hat keinen Port nach außen und zufällige Kennwörter.
- Nur der FiveM-Port ist veröffentlicht. Docker umgeht dabei Firewall-Regeln von `ufw`.
- Wer in der Gruppe `docker` ist, hat praktisch Root-Rechte auf dem Pi.
