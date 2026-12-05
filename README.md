# macOS-Playbook

Richtet meinen Mac (Apple Silicon, macOS 27) von Grund auf ein: Programme, Dotfiles, Entwicklungswerkzeuge und
macOS-Einstellungen. Läuft beliebig oft: ein zweiter Lauf ändert nichts mehr.

## Was es einrichtet

In dieser Reihenfolge (`main.yml`):

| Schritt | Datei | Was |
|---|---|---|
| Homebrew | `tasks/homebrew.yml` | Homebrew, Basisliste an Formeln und Casks aus `vars/homebrew.yml` |
| Dotfiles | `tasks/dotfiles.yml` | [Dotfiles](https://github.com/kinglouie/dotfiles) mit [yadm](https://yadm.io), bevor die Apps zum ersten Mal starten |
| Neovim | `tasks/neovim.yml` | Neovim mit [kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim) (Konfiguration aus den Dotfiles), Plugins vorab laden |
| App Store | Role `geerlingguy.mac.mas` | Apps aus dem App Store |
| zsh | `tasks/zsh.yml` | zsh aus Homebrew als Login-Shell, antidote, fzf |
| Node | `tasks/node.yml` | nvm, pnpm, yarn, bun; Node über nvm, wenn noch keins da ist |
| iTerm2 | `tasks/iterm2.yml` | iTerm2 mit Dracula-Profil aus den Dotfiles, Thema Minimal |
| VS Code | `tasks/vscode.yml` | VS Code und Extensions (Einstellungen aus den Dotfiles) |
| Window-Manager | `tasks/window-manager.yml` | yabai (eigener [Fork](https://github.com/kinglouie/yabai), selbst gebaut und signiert), skhd-zig, sketchybar |
| ddev | `tasks/ddev.yml` | ddev mit lokaler CA (mkcert) |
| Quarantäne | `tasks/quarantine.yml` | keine Meldung „aus dem Internet geladen“ beim ersten Start der Homebrew-Apps |
| macOS-Einstellungen | Role `kinglouie.macos.settings` | Einstellungen aus `vars/macos.yml` (Dock, Finder, Tastatur, EurKEY, Standard-Apps …) |

Die Einstellungen setzt die Collection [kinglouie.macos](https://github.com/kinglouie/ansible-collection-macos).
Sie schreibt nur, was in `vars/macos.yml` steht, und zeigt im Diff genau die geänderten Werte.

## Erster Lauf auf einem neuen Mac

Vorher: SSH einschalten und, für yabai, SIP teilweise abschalten. Beides geht nur von Hand, siehe
[Manuelle Schritte](docs/manuelle-schritte.md#vor-dem-ersten-lauf).

```sh
# Command Line Tools (git, Python für Ansible)
xcode-select --install

# Homebrew (https://brew.sh) und Ansible. Die „Next steps“ des Installers überspringen: den Eintrag in
# ~/.zprofile schreibt das Playbook (eigener Block), hier reicht Homebrew im aktuellen Terminal.
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install ansible

# Playbook und Abhängigkeiten
git clone https://github.com/kinglouie/ansible-macos-playbook.git ~/dev/ansible-macos-playbook
cd ~/dev/ansible-macos-playbook
ansible-galaxy collection install -r requirements.yml -p ~/.ansible/collections

# Lauf auf diesem Mac
ansible-playbook -i inventories/local.yml main.yml --diff
```

Das Playbook fragt zu Beginn nach dem sudo-Passwort. Nicht `-K` verwenden: damit kommt das Passwort bei Casks mit
`.pkg`-Installer nicht an. Danach einmal ab- und wieder anmelden und die Freigaben für yabai und skhd erteilen,
siehe [Nach dem Lauf](docs/manuelle-schritte.md#nach-dem-lauf).

Ohne `-i inventories/local.yml` läuft das Playbook gegen die Test-VM (Standard in `ansible.cfg`).

## Anpassen

| Datei | Inhalt |
|---|---|
| `vars/homebrew.yml` | Basisliste: Taps, Formeln, Casks, App-Store-Apps |
| `vars/config.yml` | Dotfiles-Repo, VS-Code-Extensions, yabai-Fork |
| `vars/macos.yml` | macOS-Einstellungen, Hostnamen je Seriennummer |

Werkzeuge mit eigener Konfiguration (zsh, Node, iTerm2, VS Code, Neovim, Window-Manager, ddev) installieren ihre
Pakete im eigenen Task, nicht über die Basisliste. Welche Einstellungen es gibt, steht im
[Katalog der Collection](https://github.com/kinglouie/ansible-collection-macos/blob/main/roles/settings/README.md).

## Nur einzelne Teile ausführen

Jeder Schritt hat einen eigenen Tag: `homebrew`, `dotfiles`, `neovim`, `mas`, `zsh`, `node`, `iterm2`, `vscode`,
`window-manager`, `ddev`, `quarantine`, `macos`. Dazu `packages` (alles Installieren) und `config` (Dotfiles und
macOS-Einstellungen).

```sh
ansible-playbook -i inventories/local.yml main.yml --diff --tags macos
ansible-playbook -i inventories/local.yml main.yml --diff --check     # nur anzeigen, was sich ändern würde
```

## Testen in der VM

Getestet wird in einer UTM-VM mit macOS 27 (`playbook-testing.local`, Benutzer `user`, sudo ohne Passwort).
`scripts/vm-reset.sh` setzt sie auf einen Snapshot zurück und wartet, bis SSH wieder geht:

| Snapshot | Stand |
|---|---|
| `Base-SIP` (Standard) | frisches macOS mit Command Line Tools, SIP teilweise aus, automatische Anmeldung |
| `WM` | dazu Homebrew und Dotfiles, für Tests des Window-Managers |

`tests/vm-klein.yml` ersetzt die Paketlisten durch eine kleine Auswahl, damit nicht alle Apps geladen werden, und
übergibt das sudo-Passwort der VM:

```sh
scripts/vm-reset.sh && ansible-playbook main.yml --diff -e @tests/vm-klein.yml
scripts/vm-reset.sh WM && ansible-playbook main.yml --diff -e @tests/vm-klein.yml --tags window-manager
```

Snapshots nur mit ausgeschalteter VM anlegen (ohne Arbeitsspeicher). SIP steckt zum Teil im NVRAM der VM, und das
sichert UTM nicht: nach einer Änderung an SIP starten ältere Snapshots nicht mehr.

## Danke

Angefangen nach dem Vorbild von [geerlingguy/mac-dev-playbook](https://github.com/geerlingguy/mac-dev-playbook) und
[oxyc/mac-playbook](https://github.com/oxyc/mac-playbook).
