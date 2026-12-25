#!/bin/bash
# Installiert die in resources.lock festgelegten Ressourcen nach /data/resources.
# Vorhandene Ordner werden nie ueberschrieben, eigene Aenderungen bleiben erhalten.
set -euo pipefail

export LOCK=${LOCK:-/opt/fivem/resources.lock}
export DEST=${DEST:-/data/resources}
export TMP=${DEST%/*}/.install

# Eine Zeile aus resources.lock installieren
install_one() {
  set -euo pipefail
  local type dest url sha256 subpath exclude work src entries
  IFS='|' read -r type dest url sha256 subpath exclude <<< "$1"
  [ -e "$DEST/$dest" ] && return 0
  work=$(mktemp -d "$TMP/XXXXXX")
  curl -fsSL --retry 5 --retry-all-errors --connect-timeout 20 -o "$work/pkg" "$url"
  if [ "$sha256" != "-" ]; then
    echo "$sha256  $work/pkg" | sha256sum -c --quiet -
  fi
  mkdir "$work/x"
  if [ "$type" = zip ]; then
    unzip -q "$work/pkg" -d "$work/x"
  else
    tar -xzf "$work/pkg" -C "$work/x" --no-same-owner
  fi
  # Enthaelt das Archiv genau einen Ordner, ist dieser die Ressource
  src="$work/x"
  shopt -s nullglob dotglob; entries=("$src"/*); shopt -u nullglob dotglob
  if [ "${#entries[@]}" -eq 1 ] && [ -d "${entries[0]}" ]; then src="${entries[0]}"; fi
  if [ "$subpath" != "-" ]; then src="$src/$subpath"; fi
  [ -d "$src" ] || { echo "Archiv fuer $dest hat einen unerwarteten Aufbau" >&2; return 1; }
  if [ "$exclude" != "-" ]; then rm -rf "${src:?}/$exclude"; fi
  mkdir -p "$(dirname "$DEST/$dest")"
  mv -T "$src" "$DEST/$dest"
  rm -rf "$work"
  echo "[install] $dest"
}
export -f install_one

rm -rf "$TMP"; mkdir -p "$TMP" "$DEST"
trap 'rm -rf "$TMP"' EXIT
grep -E '^(git|zip)\|' "$LOCK" | tr '\n' '\0' \
  | xargs -0 -P 6 -I{} bash -c 'install_one "$1"' _ {} \
  || { echo "[install] Nicht alle Downloads haben geklappt. Der naechste Start holt nur Fehlendes nach." >&2; exit 1; }
echo "[install] Alle $(grep -cE '^(git|zip)\|' "$LOCK") Ressourcen vorhanden."
