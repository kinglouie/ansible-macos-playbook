# TODO

Was nach dem Umbau (M1–M8) noch offen ist. Die alte Projektdatei mit Entscheidungen und Verlauf steckt in der
Git-Historie (`git log -- rework-project.md`).

## Auf diesem Mac (mh-macstudio)
- [ ] Erster echter Lauf mit `dotmac run`. Der Probelauf zeigte 11 Änderungen: Basisliste (coreutils, curl, go,
  grep, htop, make, php), Neovim, zsh aus Homebrew als Login-Shell, iTerm2 (Dracula als Standardprofil,
  Update-Prüfung an), Taps vertrauen, yabai-Zertifikat, sudoers-Rechte, Software-Update.
- [ ] Danach: Bedienungshilfen für yabai einmal aus- und wieder einschalten (neues Zertifikat in
  `yabai.keychain-db`), altes `yabai-cert` aus dem Anmelde-Schlüsselbund löschen, einmal ab- und anmelden.
  `dotmac doctor` zeigt, was noch offen ist.

## MacBook Pro (mh-mbp)
- [ ] Seriennummer in `vars/macos.yml` (`macos_hostnames`) eintragen.
- [ ] Auf dem echten Mac prüfen, was die VM nicht kann:
  - Mail: nach Konversationen gruppiert (`mail.threading`), Adresse kopieren ohne Namen
    (`mail.copy_addresses_with_name: false`)
  - Trackpad: Tippen zum Klicken, Ziehen mit drei Fingern, Sekundärklick, Tempo, Force Click
  - `menubar.battery_percentage`
  - `power.wake_on_network`, `power.low_power_mode`, `power.hibernate_mode`
  - `sound.startup_chime: false`: kein Ton beim Neustart
  - `system.dsstore_on_usb: false`: keine `.DS_Store` auf USB-Sticks
  - `system.photos_open_on_device: false`: Fotos öffnet beim Anschließen des iPhones nicht
  - `default_apps` mit `http:`/`https:`: macOS fragt nach, das Modul meldet einen Fehler ohne Bestätigung

## Bootstrap und dotmac
- [ ] Echten curl-Einzeiler gegen GitHub testen (VM `Base-SIP`, ohne vorher kopiertes Repo).
- [ ] Weg ohne Command Line Tools testen (`bootstrap.sh` installiert sie über `softwareupdate`). Braucht eine VM
  ohne CLT, z. B. beim nächsten Neuaufsetzen vor `vm-setup.sh`.
- [ ] `dotmac doctor`: prüfen, ob eine fehlende Freigabe für Bedienungshilfen sicher erkannt wird. In der VM lief
  yabai nach dem zweiten Lauf, ohne dass die Freigabe bewusst erteilt wurde.
- [ ] Ideen: `dotmac edit` (Repo in VS Code), `dotmac diff` (installierte Pakete, die in keiner Liste stehen),
  Remote nach dem Einrichten von 1Password automatisch auf SSH umstellen.

## Test-VM
- [ ] `scripts/vm-setup.sh` mit einer frisch installierten VM testen (siehe `docs/test-vm.md`).
- [ ] `scripts/vm-backup.sh` testen: Sicherung anlegen, `list`, `restore`. Danach eine Sicherung von `Base-SIP`
  behalten.

## Einstellungen
- [ ] Bildschirmschoner (Fliqlo): installieren und Startzeit/Modul setzen, dann prüfen.

## Collection kinglouie.macos
- [ ] Neue Versionen: in der Collection taggen (`vX.Y.Z`, `galaxy.yml` anheben), dann `requirements.yml` hier
  anheben.
- [ ] Optional: CI (GitHub Actions mit macOS-Runner).
- [ ] Alte Role `ansible-role-macos` auf Ansible Galaxy: als deprecated markieren oder löschen (nur manuell über
  galaxy.ansible.com).
