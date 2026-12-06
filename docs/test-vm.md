# Test-VM

Getestet wird in einer UTM-VM mit macOS, nicht auf dem eigenen Mac. Diese Anleitung baut sie so nach, wie die Tests
sie erwarten:

| | |
|---|---|
| Name in UTM | `playbook testing` |
| Hostname | `playbook-testing.local` |
| Benutzer / Passwort | `user` / `password` (Administrator) |
| Anmeldung per SSH | mit deinem Schlüssel, sudo ohne Passwort |
| Automatische Anmeldung | an, damit Dienste wie yabai nach einem Reset ohne Zutun laufen |
| SIP | teilweise aus (`--without fs --without debug --without nvram`) |
| Snapshots | `Base-SIP` (frisch, mit Command Line Tools) und `WM` (dazu Homebrew und Dotfiles) |

Ein Teil geht nur von Hand (macOS-Installation, Setup-Assistent, SIP). Den Rest erledigt `scripts/vm-setup.sh`
(oder `dotmac vm setup`).

## 1. VM anlegen

1. macOS-Image (IPSW) besorgen. Das aktuelle liegt in `~/VMs/`, sonst bietet UTM beim Anlegen den Download an
   (dauert lange: das IPSW danach nach `~/VMs/` kopieren).
2. UTM → **Neu** → **Virtualisieren** → **macOS 12+**, das IPSW auswählen.
3. Arbeitsspeicher **8 GB**, CPU-Kerne Standard. Platte: die jetzige VM belegt rund 30 GB, das reicht für Läufe mit
   der kleinen Liste. Für volle Läufe mit allen Apps größer wählen.
4. Name **`playbook testing`**. Netzwerk bleibt **Shared**.
5. Starten, macOS installiert sich.

## 2. Setup-Assistent in der VM

- Land, Sprache: wie auf dem eigenen Mac.
- Apple-Account **überspringen** (App-Store-Apps werden in der VM nicht getestet).
- Benutzer: Name **`user`**, Accountname **`user`**, Passwort **`password`**.
- Ortungsdienste, Analysen, Siri, Bildschirmzeit: aus bzw. überspringen. FileVault: **aus** (sonst fragt die VM
  beim Start nach dem Passwort und die automatische Anmeldung geht nicht).
- Danach: Systemeinstellungen → Allgemein → Freigaben → **Gerätename** `playbook-testing`, und **Entfernte Anmeldung**
  einschalten.

## 3. Grundeinrichtung per Skript

Auf dem Host:

```sh
scripts/vm-setup.sh
```

Das Skript:
1. trägt deinen SSH-Schlüssel ein (`VM_SSH_KEY`, Standard `~/.ssh/personal.pub`);
2. richtet sudo ohne Passwort ein;
3. installiert die Command Line Tools (ohne Dialog);
4. schaltet die automatische Anmeldung ein. `sysadminctl -autologin` geht unter macOS 27 nicht, deshalb schreibt das
   Skript `/etc/kcpassword` selbst.

Ist SIP noch an, hört es danach auf und sagt, was zu tun ist (Schritt 4).

Name, Host, Benutzer und Passwort lassen sich über `VM_NAME`, `VM_HOST`, `VM_USER`, `VM_PASSWORD` ändern.

## 4. SIP teilweise abschalten

```sh
utmctl stop "playbook testing"
utmctl start "playbook testing" --recovery
```

In der VM: **Optionen** → Benutzer `user` anmelden → Dienstprogramme → Terminal:

```sh
csrutil enable --without fs --without debug --without nvram
```

Mit `y` und dem Passwort bestätigen, dann `reboot`.

## 5. Snapshots anlegen

```sh
scripts/vm-setup.sh --wm
```

Das Skript prüft die Schritte aus 3 noch einmal (schon erledigt, geht schnell) und legt dann bei gestoppter VM an:
- den Snapshot `Base-SIP`;
- mit `--wm` den Snapshot `WM`: Homebrew und Dotfiles über das Playbook (`--tags homebrew,dotfiles`, kleine Liste
  aus `tests/vm-klein.yml`).

Danach funktionieren `dotmac vm reset` und die Testläufe aus der README.

## Fallen

- **Snapshots nur bei gestoppter VM.** UTM sichert sonst den Arbeitsspeicher mit, und solche Snapshots starten
  nach einer Änderung an SIP nicht mehr kalt.
- **SIP steckt im Zusatzspeicher der VM, nicht auf der Platte.** Snapshots von vor der SIP-Änderung lassen sich danach
  nicht mehr starten: die VM fragt nach einem Startvolume, und die Liste ist leer. Deshalb `Base-SIP` erst nach
  Schritt 4 anlegen und ältere Snapshots löschen.
- **Neue VM, neuer Host-Schlüssel.** `vm-setup.sh` entfernt den alten Eintrag für `playbook-testing.local` aus
  `~/.ssh/known_hosts`.

## Sichern

Snapshots helfen nicht, wenn die VM selbst kaputtgeht (siehe oben). Eine Sicherung des ganzen `.utm`-Pakets
enthält auch den Zusatzspeicher:

```sh
scripts/vm-backup.sh                   # sichern nach ~/VMs/backup/<name>-<datum>.utm
scripts/vm-backup.sh list
scripts/vm-backup.sh restore <name>    # die aktuelle VM wird vorher nach ~/VMs/backup verschoben
```

Die Sicherung ist ein APFS-Klon (`cp -c`): sie ist sofort fertig und belegt kaum Platz, liegt aber auf derselben
Platte. Gegen Plattenschäden zusätzlich auf eine externe Platte kopieren. Sinnvoll nach jedem neuen Snapshot.
