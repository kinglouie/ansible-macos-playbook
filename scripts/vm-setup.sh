#!/usr/bin/env bash
# Richtet eine frisch installierte Test-VM so ein, wie die Tests sie erwarten, und legt die Snapshots an.
# Vorher von Hand (docs/test-vm.md): VM in UTM anlegen, macOS installieren, Benutzer anlegen, SSH einschalten.
#
# Nutzung: scripts/vm-setup.sh        Grundeinrichtung, danach Snapshot Base-SIP (wenn SIP schon teilweise aus ist)
#          scripts/vm-setup.sh --wm   zusätzlich Snapshot WM (Base-SIP + Homebrew + Dotfiles)
#
# Jeder Schritt prüft vorher, ob er schon erledigt ist. Das Skript lässt sich also nach der SIP-Änderung im
# Wiederherstellungsmodus einfach noch einmal starten.
set -euo pipefail

VM_NAME="${VM_NAME:-playbook testing}"
VM_HOST="${VM_HOST:-playbook-testing.local}"
VM_USER="${VM_USER:-user}"
VM_PASSWORD="${VM_PASSWORD:-password}"
VM_SSH_KEY="${VM_SSH_KEY:-$HOME/.ssh/personal.pub}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${VM_USER}@${VM_HOST}"

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { printf '\033[31mFehler:\033[0m %s\n' "$*" >&2; exit 1; }
vm() { ssh -o BatchMode=yes "$TARGET" "$@"; }

stop_vm() {
  vm 'sudo shutdown -h now' >/dev/null 2>&1 || true
  for ((i = 0; i < 60; i++)); do
    [[ "$(utmctl status "$VM_NAME")" == stopped ]] && return
    sleep 2
  done
  utmctl stop --force "$VM_NAME"
}

wait_ssh() {
  for ((i = 0; i < 90; i++)); do
    vm true 2>/dev/null && return
    sleep 2
  done
  die "VM nicht per SSH erreichbar."
}

# Snapshot nur bei gestoppter VM: dann ohne Arbeitsspeicher („disks only“), und so starten sie zuverlässig.
snapshot() {
  local name="$1"
  step "Snapshot $name"
  stop_vm
  if grep -q "^${name}[[:space:]]" <<<"$(utmctl snapshot list "$VM_NAME")"; then
    utmctl snapshot overwrite "$VM_NAME" --snapshot "$name"
  else
    utmctl snapshot create "$VM_NAME" --snapshot "$name"
  fi
  utmctl start "$VM_NAME"
  wait_ssh
}

main() {
  local wm=false
  [[ "${1:-}" == --wm ]] && wm=true
  command -v utmctl >/dev/null || die "utmctl fehlt (UTM installiert und gestartet?)"
  [[ -f "$VM_SSH_KEY" ]] || die "SSH-Schlüssel $VM_SSH_KEY fehlt (VM_SSH_KEY setzen)."

  [[ "$(utmctl status "$VM_NAME")" == started ]] || utmctl start "$VM_NAME"

  step "SSH-Schlüssel"
  if ! vm true 2>/dev/null; then
    # Neue VM, neuer Host-Schlüssel: den alten Eintrag entfernen.
    ssh-keygen -R "$VM_HOST" >/dev/null 2>&1 || true
    local askpass
    askpass="$(mktemp)"
    trap 'rm -f "$askpass"' EXIT
    printf '#!/bin/sh\necho "%s"\n' "$VM_PASSWORD" >"$askpass"
    chmod 700 "$askpass"
    # -f: der Schlüssel liegt im 1Password-Agenten, ssh-copy-id findet ihn sonst nicht als Datei.
    SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force \
      ssh-copy-id -f -i "$VM_SSH_KEY" -o StrictHostKeyChecking=accept-new "$TARGET"
    vm true || die "Anmeldung mit Schlüssel klappt nicht. Ist SSH in der VM an?"
  fi
  echo "ok"

  step "sudo ohne Passwort"
  if ! vm 'sudo -k -n true' 2>/dev/null; then
    vm "echo '$VM_PASSWORD' | sudo -S -p '' sh -c 'echo \"$VM_USER ALL=(ALL) NOPASSWD: ALL\" > /tmp/nopasswd \
      && visudo -cf /tmp/nopasswd && install -m 0440 -o root -g wheel /tmp/nopasswd /private/etc/sudoers.d/$VM_USER \
      && rm /tmp/nopasswd'"
    vm 'sudo -k -n true' || die "sudo ohne Passwort klappt nicht."
  fi
  echo "ok"

  # Ohne Dialog: mit dieser Datei listet softwareupdate die Command Line Tools. (Läuft in der VM, daher '…'.)
  step "Command Line Tools"
  # shellcheck disable=SC2016
  vm 'xcode-select -p >/dev/null 2>&1 || {
    m=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
    sudo touch $m
    l=$(softwareupdate -l 2>/dev/null | sed -n "s/^.*Label: \(Command Line Tools.*\)$/\1/p" | sort -V | tail -1)
    echo "Paket: $l"
    sudo softwareupdate -i "$l" --agree-to-license
    sudo rm -f $m
  }; xcode-select -p && /usr/bin/python3 --version'

  # sysadminctl -autologin schlägt unter macOS 27 fehl (error:22). Deshalb /etc/kcpassword selbst schreiben:
  # Passwort XOR fester Schlüssel, aufgefüllt auf ein Vielfaches von 12 Byte.
  step "Automatische Anmeldung"
  if [[ "$(vm 'sudo defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null' || true)" != "$VM_USER" ]] ||
    ! vm 'sudo test -f /etc/kcpassword'; then
    vm "/usr/bin/python3 -c '
import sys
key = [0x7D, 0x89, 0x52, 0x23, 0xD2, 0xBC, 0xDD, 0xEA, 0xA3, 0xB9, 0x1F]
pw = list(sys.argv[1].encode())
pw += [0] * ((12 - len(pw) % 12) % 12 or 12)
sys.stdout.buffer.write(bytes(c ^ key[i % len(key)] for i, c in enumerate(pw)))
' '$VM_PASSWORD' > /tmp/kcpassword \
      && sudo install -m 0600 -o root -g wheel /tmp/kcpassword /etc/kcpassword && rm /tmp/kcpassword \
      && sudo defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser '$VM_USER'"
  fi
  echo "ok"

  # SIP gehört zum Zusatzspeicher der VM, nicht zur Platte. Snapshots davor starten nach der Änderung nicht mehr,
  # deshalb Base-SIP erst anlegen, wenn SIP schon teilweise aus ist.
  step "SIP"
  if ! grep -q 'NVRAM Protections: disabled' <<<"$(vm 'csrutil status')"; then
    cat <<EOF
SIP ist noch an. Von Hand im Wiederherstellungsmodus (docs/test-vm.md):
  1. VM stoppen, dann: utmctl start "$VM_NAME" --recovery
  2. Optionen → Benutzer anmelden → Dienstprogramme → Terminal:
       csrutil enable --without fs --without debug --without nvram
     mit y und Passwort bestätigen, dann reboot
  3. scripts/vm-setup.sh noch einmal starten: es legt dann den Snapshot Base-SIP an.
EOF
    exit 0
  fi
  echo "teilweise aus"

  snapshot Base-SIP

  if $wm; then
    step "Homebrew und Dotfiles für den Snapshot WM"
    (cd "$REPO_DIR" && ansible-playbook -i inventories/vm.yml main.yml -e @tests/vm-klein.yml --tags homebrew,dotfiles)
    snapshot WM
  fi

  step "Fertig"
  utmctl snapshot list "$VM_NAME"
}

main "$@"
