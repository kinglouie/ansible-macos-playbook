#!/usr/bin/env bash
# Sichert die Test-VM als Ganzes (das .utm-Paket) oder spielt eine Sicherung zurück.
# Anders als ein UTM-Snapshot enthält die Sicherung auch den Zusatzspeicher (NVRAM, SIP-Einstellung).
#
# Nutzung: scripts/vm-backup.sh                 sichern nach $VM_BACKUP_DIR/<name>-<datum>.utm
#          scripts/vm-backup.sh list            Sicherungen anzeigen
#          scripts/vm-backup.sh restore <datei> Sicherung zurückspielen (die aktuelle VM wird vorher weggesichert)
#
# Kopiert wird mit cp -c (APFS-Klon): das geht sofort und belegt kaum Platz, solange sich die Dateien nicht
# unterscheiden. Dafür muss VM_BACKUP_DIR auf demselben Volume liegen. Für eine echte Sicherung zusätzlich auf eine
# externe Platte kopieren.
set -euo pipefail

VM_NAME="${VM_NAME:-playbook testing}"
VM_BACKUP_DIR="${VM_BACKUP_DIR:-$HOME/VMs/backup}"
UTM_DOCS="$HOME/Library/Containers/com.utmapp.UTM/Data/Documents"
BUNDLE="$UTM_DOCS/$VM_NAME.utm"

die() { printf '\033[31mFehler:\033[0m %s\n' "$*" >&2; exit 1; }

stop_vm() {
  [[ "$(utmctl status "$VM_NAME" 2>/dev/null)" == stopped ]] && return
  echo "Stoppe VM '$VM_NAME'..."
  ssh -o BatchMode=yes -o ConnectTimeout=3 "${VM_USER:-user}@${VM_HOST:-playbook-testing.local}" \
    'sudo shutdown -h now' >/dev/null 2>&1 || true
  for ((i = 0; i < 60; i++)); do
    [[ "$(utmctl status "$VM_NAME")" == stopped ]] && return
    sleep 2
  done
  utmctl stop --force "$VM_NAME"
}

backup() {
  [[ -d "$BUNDLE" ]] || die "$BUNDLE gibt es nicht."
  stop_vm
  mkdir -p "$VM_BACKUP_DIR"
  local dest
  dest="$VM_BACKUP_DIR/$VM_NAME-$(date +%Y-%m-%d_%H%M).utm"
  cp -c -R "$BUNDLE" "$dest"
  echo "Gesichert: $dest"
}

# UTM liest das Paket nur beim Start ein. Deshalb UTM beenden, Paket tauschen, UTM wieder öffnen.
restore() {
  local src="${1:-}"
  [[ -n "$src" ]] || die "Welche Sicherung? scripts/vm-backup.sh list"
  [[ "$src" == /* ]] || src="$VM_BACKUP_DIR/$src"
  [[ -d "$src" ]] || die "$src gibt es nicht."
  stop_vm
  osascript -e 'quit app "UTM"'
  sleep 2
  if [[ -d "$BUNDLE" ]]; then
    local old
    old="$VM_BACKUP_DIR/$VM_NAME-vor-restore-$(date +%Y-%m-%d_%H%M).utm"
    mv "$BUNDLE" "$old"
    echo "Bisherige VM verschoben nach: $old"
  fi
  cp -c -R "$src" "$BUNDLE"
  open -a UTM
  echo "Zurückgespielt: $src"
}

case "${1:-backup}" in
  backup) backup ;;
  list)
    shopt -s nullglob
    found=("$VM_BACKUP_DIR"/*.utm)
    ((${#found[@]})) || { echo "keine Sicherungen in $VM_BACKUP_DIR"; exit 0; }
    for f in "${found[@]}"; do basename "$f"; done
    ;;
  restore) restore "${2:-}" ;;
  *) die "Unbekannt: $1 (backup, list, restore <datei>)" ;;
esac
