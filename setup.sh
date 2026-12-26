#!/bin/bash
# Richtet den FiveM/QBCore-Server ein (Raspberry Pi oder x86-Rechner mit Debian/Ubuntu).
# Kann beliebig oft ausgefuehrt werden, vorhandene Werte bleiben erhalten.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mWarnung: %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mFehler: %s\033[0m\n' "$*" >&2; exit 1; }
ask()  { local a; read -r -p "$1 [j/N] " a; [[ "$a" =~ ^[jJyY] ]]; }

[ "$(id -u)" -ne 0 ] || die "Bitte ohne sudo starten. Das Skript fragt selbst nach dem Kennwort."

say "Pruefe Hardware und System"
command -v dpkg >/dev/null || die "Unterstuetzt werden Debian, Raspberry Pi OS und Ubuntu."
arch=$(dpkg --print-architecture)
case "$(uname -m)/$arch" in
  aarch64/arm64|x86_64/amd64) ;;
  *) die "Es wird ein 64-Bit-System gebraucht (arm64 oder amd64). Gefunden: $(uname -m)/$arch" ;;
esac
if [ -r /proc/device-tree/model ]; then tr -d '\0' < /proc/device-tree/model; echo; else echo "Rechner: $(uname -m)"; fi
mem=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
[ "$mem" -ge 3500 ] || warn "Nur ${mem} MB RAM. Empfohlen sind mindestens 4 GB, besser 8 GB."
free=$(df -Pm . | awk 'NR==2 {print $4}')
[ "$free" -ge 8000 ] || die "Nur ${free} MB frei, gebraucht werden etwa 8 GB."
echo "RAM ${mem} MB, frei ${free} MB"

if [ "$(getconf PAGESIZE)" -ne 4096 ]; then
  # Raspberry Pi 5 startet standardmaessig einen 16K-Kernel, FEX-Emu braucht 4K
  cfg=/boot/firmware/config.txt
  [ -f /boot/firmware/kernel8.img ] || die "Der 4K-Kernel kernel8.img fehlt."
  warn "Dieser Kernel nutzt $(getconf PAGESIZE)-Byte-Seiten, FEX-Emu braucht 4096."
  ask "In $cfg auf den 4K-Kernel umstellen (Sicherung wird angelegt)?" || die "Ohne 4K-Kernel startet der Server nicht."
  sudo cp "$cfg" "$cfg.bak-fivem"
  printf '\n[all]\n# 4K-Seiten fuer FEX-Emu (FiveM)\nkernel=kernel8.img\n' | sudo tee -a "$cfg" >/dev/null
  say "Bitte neu starten (sudo reboot) und danach ./setup.sh erneut ausfuehren."
  exit 0
fi

if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
  say "Installiere Docker aus dem offiziellen Docker-Repository"
  . /etc/os-release
  case " $ID ${ID_LIKE:-} " in *" ubuntu "*) distro=ubuntu ;; *) distro=debian ;; esac
  codename=${UBUNTU_CODENAME:-$VERSION_CODENAME}
  sudo apt-get update
  sudo apt-get install -y ca-certificates curl
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL "https://download.docker.com/linux/$distro/gpg" -o /etc/apt/keyrings/docker.asc
  echo "deb [arch=$arch signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$distro $codename stable" \
    | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt-get update
  sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

if ! id -nG "$USER" | grep -qw docker; then
  say "Nehme $USER in die Gruppe docker auf"
  echo "Mitglieder dieser Gruppe haben ueber Docker praktisch Root-Rechte."
  sudo usermod -aG docker "$USER"
fi

say "Erzeuge Konfiguration"
[ -f .env ] || { install -m 600 .env.example .env; sed -i "s/^PUID=.*/PUID=$(id -u)/; s/^PGID=.*/PGID=$(id -g)/; s|^TZ=.*|TZ=$(timedatectl show -p Timezone --value)|" .env; }
chmod 600 .env
for key in DB_PASSWORD DB_ROOT_PASSWORD; do
  grep -qE "^$key=.+" .env || sed -i "s/^$key=.*/$key=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')/" .env
done
# Bei VPS, VPN oder Mobilfunk oft unter 1500. Docker weiss das nicht, Downloads haengen dann
dev=$(ip -4 route show default | awk '{for (i=1; i<NF; i++) if ($i == "dev") {print $(i+1); exit}}')
mtu=$(cat "/sys/class/net/$dev/mtu" 2>/dev/null || echo 1500)
[ "$mtu" -le 1500 ] || mtu=1500
sed -i '/^DOCKER_MTU=/d' .env
echo "DOCKER_MTU=$mtu" >> .env
echo "Netzwerk: ${dev:-unbekannt}, MTU $mtu"
mkdir -p data/server/resources data/vmp/resources backups
chmod 700 backups
grep -qE '^FIVEM_LICENSE_KEY=.+' .env || ./manage.sh license

say "Baue das Image und starte (beim ersten Mal einige Minuten)"
# sg: die neue Gruppe gilt in der laufenden Sitzung noch nicht
if docker info >/dev/null 2>&1; then ./manage.sh start; else sg docker -c ./manage.sh\ start; fi

say "Fertig"
echo "Fortschritt ansehen:  ./manage.sh logs"
echo "Status pruefen:       ./manage.sh status"
