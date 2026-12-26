# VMP statt FiveM

[VMP](https://vmp.ir/) ist eine Abspaltung von FiveM mit eigenem Client. Das Projekt enthält
dafür einen zweiten Container, `vmp-server`. **Es läuft immer nur einer:** Beide benutzen
denselben Port, den zweiten Start lehnt Docker ab.

| | FiveM | VMP |
| --- | --- | --- |
| Container | `fivem-server` | `vmp-server` |
| Schlüssel | [portal.cfx.re](https://portal.cfx.re), `cfxk_...` | [dev.vmp.ir](https://dev.vmp.ir), `vmp_...` |
| Steam Web API Key | optional | **nötig** |
| Eigene Daten (Cache, txAdmin) | `data/server` | `data/vmp` |
| Ressourcen, `server.cfg`, Datenbank | gemeinsam | gemeinsam |

## Einrichten

1. **VMP-Schlüssel** auf [dev.vmp.ir](https://dev.vmp.ir) erstellen. VMP verlangt dafür ein Konto
   und die Bestätigung einer **iranischen Handynummer** (+98). Eintragen:
   ```bash
   ./manage.sh license vmp
   ```
2. **Steam Web API Key** auf [steamcommunity.com/dev/apikey](https://steamcommunity.com/dev/apikey)
   erstellen. VMP bildet die Kennung `license:` aus dem Steam-Konto, ohne sie weist QBCore
   jeden Spieler ab. Eintragen:
   ```bash
   ./manage.sh steamkey
   ```
3. Umschalten:
   ```bash
   ./manage.sh use vmp
   ```

## Umschalten

```bash
./manage.sh use vmp      # FiveM stoppen, VMP starten
./manage.sh use fivem    # VMP stoppen, FiveM starten
```

Das Image wird vorher gebaut, damit die Pause kurz bleibt. `start`, `stop`, `restart`, `logs`,
`console`, `status` und `txadmin` gelten immer für die gewählte Plattform. Die Wahl bleibt auch
nach einem Neustart des Rechners bestehen.

## Unterschiede

- **Spielstände gehen nicht mit.** VMP vergibt andere Kennungen als FiveM. Dieselbe Person beginnt auf VMP mit einem neuen Charakter, der FiveM-Charakter bleibt unverändert in der Datenbank.
- **Admins** stehen für VMP getrennt in `VMP_ADMIN_IDENTIFIERS`.
- **txAdmin** gibt es auch für VMP, mit eigenem Konto: `VMP_TXADMIN=true`, dann `./manage.sh start` und `./manage.sh txadmin`. Auch hier startet der Spielserver erst, wenn das Hauptkonto angelegt ist.
- **Gekaufte, verschlüsselte Ressourcen** (Cfx Escrow) laufen auf VMP nicht.

## Gut zu wissen

- VMP gehört nicht zu Cfx.re oder Rockstar Games. Prüfe selbst, ob der Einsatz mit deren Bedingungen vereinbar ist.
- Der VMP-Server ist ein fertiges Programm von einem Dritten. Er läuft im Container und bekommt weder den FiveM-Schlüssel noch das root-Kennwort der Datenbank, hat aber Zugriff auf Ressourcen, `server.cfg` und die QBCore-Datenbank.
- VMP nennt keine Prüfsummen. Die im Projekt eingetragene wurde beim ersten Download berechnet und stellt nur sicher, dass jede Installation dieselbe Datei bekommt.
- Auf dem Raspberry Pi ist VMP nicht getestet.
