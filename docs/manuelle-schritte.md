# Manuelle Schritte

Was das Playbook nicht selbst erledigen kann, mit Grund. Reihenfolge wie bei der Einrichtung eines neuen Macs.
`dotmac doctor` prüft, was davon noch offen ist (nach `dotmac run` automatisch).

## Vor dem ersten Lauf

### Entfernte Anmeldung (SSH) einschalten
Nur auf Rechnern, deren Profil `system.remote_login: true` setzt (home, nicht exportarts):
Systemeinstellungen → Allgemein → Teilen → **Entfernte Anmeldung** einschalten.

Grund: `systemsetup -setremotelogin` braucht unter macOS 27 Festplattenvollzugriff, auch mit sudo. Den müsste die
Terminal-App bekommen, und das geht nur von Hand (Datenschutz-Freigaben sind durch SIP geschützt). Für einen
einzelnen Schalter lohnt sich das nicht. Das Playbook (`system.remote_login: true`) prüft danach nur noch.

### SIP teilweise abschalten (für yabai)
Die Scripting Addition von yabai (Spaces wechseln, Fenster zwischen Spaces verschieben usw.) braucht ein teilweise
abgeschaltetes SIP. Geht nur im Wiederherstellungsmodus:

1. Mac ausschalten, Einschalttaste gedrückt halten bis „Startoptionen werden geladen“, dann **Optionen**.
   In der UTM-VM: `utmctl start <VM> --recovery`.
2. Benutzer auswählen und anmelden, dann in der Menüleiste Dienstprogramme → Terminal:
   ```sh
   csrutil enable --without fs --without debug --without nvram
   ```
   Mit `y` und Passwort bestätigen, dann `reboot`.

Das Playbook setzt danach das Boot-Argument `-arm64e_preview_abi` (geht nur, wenn der NVRAM-Schutz aus ist) und
legt die sudo-Regel für `yabai --load-sa` an. Das Boot-Argument wirkt erst nach einem Neustart. Ist SIP beim Lauf
noch an, meldet das Playbook es und überspringt das Boot-Argument.

## Beim Lauf

- `dotmac` (bzw. das Playbook) fragt zu Beginn nach dem sudo-Passwort (bei `ansible-playbook` nicht `-K`
  verwenden: damit bekommen Casks mit `.pkg`-Installer das Passwort nicht). Einige Settings sind systemweit (z. B. `system.software_update`)
  und werden mit sudo geschrieben.
- Arbeit in Safari, Mail, TextEdit, Aktivitätsanzeige und Festplattendienstprogramm vorher sichern. Die Role beendet
  diese Apps, wenn sich ihre Einstellungen ändern. Dock, Finder und Menüleiste starten neu.

## Nach dem Lauf

### Einmal ab- und wieder anmelden
Einige Settings wirken erst nach dem Abmelden:
- `appearance.style` (Hell/Dunkel)
- `appearance.liquid_glass` (laufende Apps übernehmen es sonst erst beim Neustart)
- `input.natural_scrolling`
- `spaces.separate_per_display`
- `keyboard.modifier_keys` (Control und Command an der Keychron getauscht)
- Schriften aus Homebrew-Casks (z. B. FiraCode Nerd Font für iTerm2 und Neovim), wenn es `~/Library/Fonts` vor
  dem Lauf noch nicht gab. Bis dahin nimmt iTerm2 eine Ersatzschrift. sketchybar startet beim ersten Anmelden
  danach manchmal noch vor den Schriften und zeigt statt der Symbole Platzhalter: dann einmal
  `brew services restart sketchybar`.
- `keyboard.input_sources` mit EurKEY Next, wenn das Layout im selben Lauf erst installiert wurde: Das Auswählen
  schlägt dann fehl (`TISSelectInputSource … status -50`). Abmelden, anmelden, Playbook noch einmal laufen lassen
  (`--tags macos` reicht).

### Freigaben für yabai und skhd
Systemeinstellungen → Datenschutz & Sicherheit (Datenschutz-Freigaben lassen sich nicht per Skript setzen):
- **Bedienungshilfen:** **yabai** und **skhd** einschalten (macOS fragt beim ersten Start danach). Fehlt yabai in der
  Liste: mit „+“ `/usr/local/bin/yabai` hinzufügen (im Dialog Cmd+Shift+G für den Pfad).
- **Bildschirm- & Systemaudioaufnahme:** **yabai** einschalten. Nötig für die Fensteranimationen
  (`window_animation_duration` in `.yabairc`), sonst ignoriert yabai die Einstellung.

yabai wird selbst gebaut und mit einem eigenen Zertifikat (`yabai-cert`, Schlüsselbund
`~/Library/Keychains/yabai.keychain-db`) signiert. Die Freigabe bleibt dadurch bei neuen Builds erhalten. Nur wenn
das Zertifikat neu angelegt wird (neuer Mac, Schlüsselbund gelöscht), die Freigabe einmal aus- und wieder einschalten.

### ddev: lokale CA bestätigen (nur falls das Playbook es meldet)
Das Playbook trägt die CA von mkcert im System-Schlüsselbund ein. macOS verlangt dafür eine Bestätigung im
Dialog. Läuft das Playbook in deiner Sitzung, erscheint der Dialog. Über SSH geht das nicht, dann meldet das
Playbook es: im Terminal `mkcert -install` ausführen und bestätigen.

## Nicht automatisiert

- **Mitteilungen pro App:** werden erst angelegt, wenn eine App das erste Mal fragt, und sind mit einer Signatur
  versehen. Von Hand in Systemeinstellungen → Mitteilungen.
