# Fehlerbehebung

Zuerst immer ansehen:

```bash
./manage.sh status
./manage.sh logs
```

| Problem | Ursache und Lösung |
|---|---|
| `Restarting (143)`, `FIVEM_LICENSE_KEY fehlt` oder `Could not authenticate server license key` | `./manage.sh license`, danach `./manage.sh start`. Der Schlüssel muss im [Cfx-Portal](https://portal.cfx.re) aktiv sein. |
| `Es wird ein 64-Bit-System gebraucht` | Bei einer alten Version des Repos auf x86-Rechnern: `git pull`, dann `./setup.sh`. Sonst ist ein 32-Bit-System installiert, das nicht unterstützt wird. |
| `permission denied ... docker.sock` | Nach dem ersten Setup einmal ab- und wieder anmelden, dann gilt die Gruppe `docker`. |
| `/data ist nicht beschreibbar` | `sudo chown -R $(id -u):$(id -g) data/server`, und `PUID`/`PGID` in `.env` prüfen. |
| FEX meldet Fehler zur Seitengröße, Absturz direkt beim Start | `getconf PAGESIZE` muss `4096` zeigen. Sonst `./setup.sh` erneut ausführen (Raspberry Pi 5). |
| `Nicht alle Downloads haben geklappt` | Internet oder GitHub kurz gestört. Der Container startet neu und lädt nur Fehlendes nach. |
| `VMP hat den Start abgelehnt` oder `Invalid license` | Den Schlüssel auf [dev.vmp.ir](https://dev.vmp.ir) prüfen, dann `./manage.sh license vmp` und `./manage.sh start`. |
| VMP: Spieler werden mit „no valid license“ abgewiesen | Steam Web API Key fehlt: `./manage.sh steamkey`, dann `./manage.sh start`. Der Spieler muss Steam geöffnet haben. |
| `SSL connection timeout` bei Downloads, außerhalb von Docker geht es aber | Die Paketgröße im Docker-Netz ist zu groß, häufig bei VPS, VPN oder Mobilfunk. `git pull`, dann `./setup.sh` erneut ausführen. |
| `Datenbank db nicht erreichbar` | `docker compose logs db`. Wurde `DB_PASSWORD` nach dem ersten Start geändert? Dann den alten Wert wiederherstellen. |
| Im LAN erreichbar, von außen nicht | Siehe unten. |
| `server thread hitch warning` | Beim Start normal. Im Betrieb ein Zeichen für Überlastung: `MAX_CLIENTS` senken oder Ressourcen in `config/server.cfg` abschalten. |
| `An update is available for oxmysql` | Nur ein Hinweis. Die Version folgt dem QBCore-Rezept. |
| Speicher zeigt `0B / 0B` in `status` | Raspberry Pi OS schaltet die Speichermessung für Container ab. Harmlos, echte Werte zeigt `free -h`. |

## Von außen nicht erreichbar

1. **Läuft der Server?** Im LAN muss `http://IP-DES-RASPBERRY:30120/info.json` im Browser Text anzeigen.
2. **Weiterleitung prüfen:** TCP **und** UDP 30120, Ziel ist die aktuelle IP des Pi.
3. **Von außen testen:** `http://ÖFFENTLICHE-IP:30120/info.json` am Handy über **Mobilfunk** öffnen, nicht über WLAN. Viele Router erlauben den Zugriff auf die eigene öffentliche Adresse aus dem LAN nicht.
4. **Öffentliche IPv4 vorhanden?** Zeigt der Router als WAN-Adresse etwas aus `100.64.x.x` bis `100.127.x.x`, `10.x.x.x` oder gar keine IPv4, liegt CGNAT oder DS-Lite vor. Dann beim Anbieter eine öffentliche IPv4-Adresse anfragen.

## Temperatur und Drosselung

```bash
vcgencmd measure_temp
vcgencmd get_throttled     # 0x0 = alles in Ordnung
```

Andere Werte als `0x0` bedeuten meist ein zu schwaches Netzteil oder fehlende Kühlung.
