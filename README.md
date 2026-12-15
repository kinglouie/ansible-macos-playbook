# macOS-Playbook

Richtet meinen Mac (Apple Silicon, macOS 27) von Grund auf ein: Programme, Dotfiles, Entwicklungswerkzeuge und
macOS-Einstellungen. Läuft beliebig oft: ein zweiter Lauf ändert nichts mehr.

## Was es einrichtet

In dieser Reihenfolge (`main.yml`):

| Schritt | Datei | Was |
|---|---|---|
| Homebrew | `tasks/homebrew.yml` | Homebrew, Basisliste an Formeln und Casks aus `vars/homebrew.yml` |
| dotmac | `tasks/dotmac.yml` | Befehl `dotmac` in `~/.local/bin`, das im PATH |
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
curl -fsSL https://raw.githubusercontent.com/kinglouie/ansible-macos-playbook/master/bootstrap.sh | bash
```

`bootstrap.sh` fragt einmal nach dem sudo-Passwort und installiert dann:
1. die Command Line Tools (ohne Dialog);
2. Homebrew;
3. dieses Repo nach `~/dev/ansible-macos-playbook`;

und startet danach den ersten Lauf mit `dotmac run`. Am Ende zeigt `dotmac`, was noch von Hand zu tun ist
(Abmelden, Freigaben für yabai und skhd …), siehe [Nach dem Lauf](docs/manuelle-schritte.md#nach-dem-lauf).

## dotmac

Das Repo bleibt in `~/dev/ansible-macos-playbook` und wird dort weiter angepasst. Bedient wird es mit `dotmac`
(`scripts/dotmac`, das Playbook verlinkt es nach `~/.local/bin`):

| Befehl | Was |
|---|---|
| `dotmac run [tags…]` | Playbook auf diesem Mac ausführen (mit `--diff`), danach offene Punkte zeigen |
| `dotmac check [tags…]` | nur anzeigen, was sich ändern würde (`--check`) |
| `dotmac doctor` | offene manuelle Schritte (SSH, SIP, Boot-Argument, Abmelden, Freigaben für yabai und skhd, ddev-CA) und Stand von Playbook und Dotfiles (nicht committet, nicht gepusht, nicht gepullt) |
| `dotmac update` | Playbook pullen, Collections neu installieren |
| `dotmac upgrade` | `brew upgrade` und `mas upgrade`. Apps, die sich selbst aktualisieren (iTerm2, Chrome, VS Code …), lässt Homebrew dabei aus |
| `dotmac vm reset [snapshot]` | Test-VM zurücksetzen |
| `dotmac vm setup [--wm]` | neue Test-VM einrichten, Snapshots anlegen ([Test-VM](docs/test-vm.md)) |
| `dotmac vm backup [list \| restore …]` | Test-VM komplett sichern bzw. zurückspielen |

`dotmac` installiert vorher fehlende Abhängigkeiten (Ansible, Collections) und fragt einmal nach dem sudo-Passwort.
Jeder Lauf landet zusätzlich in `~/Library/Logs/dotmac/`. Ansible-Optionen nach `--`, z. B.
`dotmac run macos -- -v`.

Ohne `dotmac` geht es auch direkt:

```sh
ansible-galaxy collection install -r requirements.yml -p ~/.ansible/collections
ansible-playbook -i inventories/local.yml main.yml --diff
```

Dann fragt das Playbook selbst nach dem sudo-Passwort. Nicht `-K` verwenden: damit kommt das Passwort bei Casks mit
`.pkg`-Installer nicht an. Ohne `-i inventories/local.yml` läuft das Playbook gegen die Test-VM (Standard in
`ansible.cfg`).

## Anpassen

| Datei | Inhalt |
|---|---|
| `vars/homebrew.yml` | Basisliste für alle Rechner: Taps, Formeln, Casks, App-Store-Apps |
| `vars/profiles/<profil>.yml` | Ergänzt die Basis je Profil (gleiche Variablennamen: Listen werden angehängt, Dicts zusammengeführt) |
| `vars/config.yml` | Rechner (Hostname und Profil je Seriennummer), Dotfiles-Repo, VS-Code-Extensions, yabai-Fork |
| `vars/macos.yml` | macOS-Einstellungen |

Werkzeuge mit eigener Konfiguration (zsh, Node, iTerm2, VS Code, Neovim, Window-Manager, ddev) installieren ihre
Pakete im eigenen Task, nicht über die Basisliste. Welche Einstellungen es gibt, steht im
[Katalog der Collection](https://github.com/kinglouie/ansible-collection-macos/blob/main/roles/settings/README.md).

## Nur einzelne Teile ausführen

Jeder Schritt hat einen eigenen Tag: `homebrew`, `dotmac`, `dotfiles`, `neovim`, `mas`, `zsh`, `node`, `iterm2`, `vscode`,
`window-manager`, `ddev`, `quarantine`, `macos`. Dazu `packages` (alles Installieren) und `config` (dotmac,
Dotfiles und macOS-Einstellungen).

```sh
dotmac run macos
dotmac check window-manager zsh     # nur anzeigen, was sich ändern würde
```

## Testen in der VM

Getestet wird in einer UTM-VM mit macOS 27 (`playbook-testing.local`, Benutzer `user`, sudo ohne Passwort).
Wie sie entsteht und wie man sie sichert: [Test-VM](docs/test-vm.md) (`dotmac vm setup`, `dotmac vm backup`).
`scripts/vm-reset.sh` setzt sie auf einen Snapshot zurück und wartet, bis SSH wieder geht:

| Snapshot | Stand |
|---|---|
| `Base-SIP` (Standard) | frisches macOS mit Command Line Tools, SIP teilweise aus, automatische Anmeldung |
| `WM` | dazu Homebrew und Dotfiles, für Tests des Window-Managers |

`tests/vm-klein.yml` ersetzt die Paketlisten durch eine kleine Auswahl, damit nicht alle Apps geladen werden, und
übergibt das sudo-Passwort der VM:

```sh
dotmac vm reset && dotmac run --vm --small
dotmac vm reset WM && dotmac run --vm --small window-manager
```

`bootstrap.sh` lässt sich in der VM ohne Push testen: Arbeitskopie hineinkopieren, das Skript lässt einen
vorhandenen Ordner in Ruhe. `./collections` mit aufgelöstem Symlink mitkopieren, sonst nimmt die VM die Collection
von GitHub statt der lokalen.

```sh
dotmac vm reset
rsync -a --exclude .ansible --exclude collections ./ user@playbook-testing.local:dev/ansible-macos-playbook/
rsync -a --copy-links --exclude .git ./collections/ user@playbook-testing.local:dev/ansible-macos-playbook/collections/
ssh -t user@playbook-testing.local 'bash ~/dev/ansible-macos-playbook/bootstrap.sh --small'
```

Snapshots nur mit ausgeschalteter VM anlegen (ohne Arbeitsspeicher). SIP steckt zum Teil im NVRAM der VM, und das
sichert UTM nicht: nach einer Änderung an SIP starten ältere Snapshots nicht mehr.

## Danke

Angefangen nach dem Vorbild von [geerlingguy/mac-dev-playbook](https://github.com/geerlingguy/mac-dev-playbook) und
[oxyc/mac-playbook](https://github.com/oxyc/mac-playbook).
