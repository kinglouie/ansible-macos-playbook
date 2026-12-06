#!/bin/bash
# Richtet einen neuen Mac ein: Command Line Tools, Homebrew, dieses Repo, dann der erste Lauf mit dotmac.
#
#   curl -fsSL https://raw.githubusercontent.com/kinglouie/ansible-macos-playbook/master/bootstrap.sh | bash
#
# Argumente gehen an `dotmac run`, z. B. `… | bash -s -- --small`. Zum Testen lassen sich DOTMAC_DIR, DOTMAC_REPO
# und DOTMAC_BRANCH überschreiben. Gibt es DOTMAC_DIR schon, bleibt es unverändert.
#
# Alles steckt in main(): bei `curl | bash` liest bash das Skript nach und nach aus der Pipe. So ist es vollständig
# gelesen, bevor ein Befehl stdin anfasst.
set -euo pipefail

DOTMAC_DIR="${DOTMAC_DIR:-$HOME/dev/ansible-macos-playbook}"
DOTMAC_REPO="${DOTMAC_REPO:-https://github.com/kinglouie/ansible-macos-playbook.git}"
DOTMAC_BRANCH="${DOTMAC_BRANCH:-master}"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mFehler:\033[0m %s\n' "$*" >&2; exit 1; }

install_clt() {
  xcode-select -p >/dev/null 2>&1 && return
  step "Command Line Tools installieren"
  # Mit dieser Datei listet softwareupdate die Command Line Tools, ohne den Dialog von xcode-select --install.
  local marker=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress label
  touch "$marker"
  label=$(softwareupdate -l 2>/dev/null | sed -n 's/^.*Label: \(Command Line Tools.*\)$/\1/p' | sort -V | tail -1)
  [[ -n "$label" ]] || { rm -f "$marker"; die "Command Line Tools nicht in softwareupdate gefunden. Bitte xcode-select --install."; }
  sudo softwareupdate -i "$label" --agree-to-license
  rm -f "$marker"
  xcode-select -p >/dev/null 2>&1 || die "Command Line Tools fehlen nach der Installation."
}

install_homebrew() {
  if [[ ! -x /opt/homebrew/bin/brew ]]; then
    step "Homebrew installieren"
    # NONINTERACTIVE: keine Rückfrage, sudo ist schon gecacht. Den Eintrag in ~/.zprofile schreibt das Playbook.
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  eval "$(/opt/homebrew/bin/brew shellenv)"
}

clone_repo() {
  if [[ -d "$DOTMAC_DIR" ]]; then
    step "Repo liegt schon in $DOTMAC_DIR"
    return
  fi
  step "Repo nach $DOTMAC_DIR klonen"
  mkdir -p "$(dirname "$DOTMAC_DIR")"
  # HTTPS: auf einem neuen Mac gibt es noch keinen SSH-Schlüssel.
  git clone --branch "$DOTMAC_BRANCH" "$DOTMAC_REPO" "$DOTMAC_DIR"
}

main() {
  [[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || die "Nur für macOS auf Apple Silicon."

  # Das sudo-Passwort einmal abfragen. dotmac bekommt es über die Umgebung und fragt nicht noch einmal.
  # Von /dev/tty lesen: stdin ist bei curl | bash die Pipe.
  if sudo -k -n true 2>/dev/null; then
    DOTMAC_BECOME_PASSWORD=""
  else
    local pw
    read -rsp "sudo-Passwort: " pw </dev/tty
    echo
    printf '%s\n' "$pw" | sudo -S -v -p '' 2>/dev/null || die "Falsches sudo-Passwort."
    DOTMAC_BECOME_PASSWORD="$pw"
    # sudo-Zeitstempel frisch halten, solange das Skript läuft (Homebrew-Installer).
    while true; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &
    trap 'kill $! 2>/dev/null || true' EXIT
  fi
  export DOTMAC_BECOME_PASSWORD

  install_clt
  install_homebrew
  clone_repo

  step "Erster Lauf: dotmac run $*"
  "$DOTMAC_DIR/scripts/dotmac" run "$@" </dev/tty
}

main "$@"
