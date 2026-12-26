# Eigene Qbox-Source statt QBCore

[Qbox](https://docs.qbox.re/) ist ein Nachfolger von QBCore. Viele QBCore-Skripte laufen darauf
über eine eingebaute Brücke. Mit `FRAMEWORK=qbox` lädt der Server nichts automatisch nach,
sondern benutzt die Source, die du selbst in `data/server/resources/` legst. Das gilt für FiveM
und VMP gleichzeitig.

## Einrichten

1. Sichern und umstellen. Vorhandene QBCore-Ressourcen werden nach `data/server/alt/` verschoben:
   ```bash
   ./manage.sh backup
   ```
   ```bash
   ./manage.sh framework qbox
   ```
2. Den **Inhalt** des Ordners `resources` der Source nach `data/server/resources/` kopieren.
   Danach muss es `data/server/resources/[qbx]/qbx_core` geben.
3. Starten:
   ```bash
   ./manage.sh start
   ```

Beim ersten Start legt der Server die Tabellen an. Die Liste der SQL-Dateien steht in
`fivem/qbox-schema.txt`. Weitere Tabellen eigener Skripte spielst du selbst ein, z. B. mit
phpMyAdmin.

## Unterschiede zu QBCore

| | QBCore | Qbox |
| --- | --- | --- |
| Einstellungen | `config/qbcore.cfg` | `config/qbox.cfg` |
| Datenbank | `qbcore` | `qbox` |
| Ressourcen | werden automatisch geladen | legst du selbst ab |
| Recht für `ADMIN_IDENTIFIERS` | `qbcore.god` | `group.admin` |

- **Charaktere werden nicht übernommen.** Die alte Datenbank bleibt unverändert bestehen.
- Neue Ordner wie `[autos]` müssen in `config/qbox.cfg` mit `ensure [autos]` eingetragen werden.
- `./manage.sh backup` sichert die Datenbank des gerade gewählten Grundgerüsts.
- Zurück geht es mit `./manage.sh framework qbcore` und `./manage.sh start`.
