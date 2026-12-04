# Manuelle Schritte

Was das Playbook nicht selbst erledigen kann, mit Grund. Reihenfolge wie bei der Einrichtung eines neuen Macs.

## Vor dem ersten Lauf

### Entfernte Anmeldung (SSH) einschalten
Systemeinstellungen → Allgemein → Teilen → **Entfernte Anmeldung** einschalten.

Grund: `systemsetup -setremotelogin` braucht unter macOS 27 Festplattenvollzugriff, auch mit sudo. Den müsste die
Terminal-App bekommen, und das geht nur von Hand (Datenschutz-Freigaben sind durch SIP geschützt). Für einen
einzelnen Schalter lohnt sich das nicht. Das Playbook (`system.remote_login: true`) prüft danach nur noch.

## Beim Lauf

- `-K` angeben und das sudo-Passwort eingeben. Einige Settings sind systemweit (z. B. `system.software_update`)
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
- Schriften aus Homebrew-Casks (z. B. FiraCode Nerd Font für iTerm2 und Neovim), wenn es `~/Library/Fonts` vor
  dem Lauf noch nicht gab. Bis dahin nimmt iTerm2 eine Ersatzschrift.

### ddev: lokale CA bestätigen (nur falls das Playbook es meldet)
Das Playbook trägt die CA von mkcert im System-Schlüsselbund ein. macOS verlangt dafür eine Bestätigung im
Dialog. Läuft das Playbook in deiner Sitzung, erscheint der Dialog. Über SSH geht das nicht, dann meldet das
Playbook es: im Terminal `mkcert -install` ausführen und bestätigen.

## Nicht automatisiert

- **Mitteilungen pro App:** werden erst angelegt, wenn eine App das erste Mal fragt, und sind mit einer Signatur
  versehen. Von Hand in Systemeinstellungen → Mitteilungen.
