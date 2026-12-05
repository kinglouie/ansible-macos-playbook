# Rework: ansible-macos-playbook

Ziel: Playbook und Abhängigkeiten komplett überarbeiten und auf das neue Rechner-Setup zuschneiden.
Zielplattform: **nur macOS 27 „Golden Gate“** (Apple Silicon). Ältere macOS-Versionen werden nicht mehr unterstützt.

Diese Datei ist das lebende Planungsdokument. Meilensteine werden abgehakt, neue Zwischenschritte ergänzt,
Entscheidungen unten festgehalten.

---

## Ausgangslage (Analyse 2026-12-04)

**Playbook (dieses Repo)**
- `main.yml`: Rollen `geerlingguy.homebrew`, `geerlingguy.mas`, `kinglouie.macos` + 10 eigene Task-Dateien (iTerm2, Kitty, Sublime, Vim, MacVim, …).
- `vars/settings.yml`: Einstellungen für die macOS-Role (Struktur `system` / `finder` / `dock` / `safari` / …).
- `install.sh`: Bootstrap (Homebrew via Ruby-Installer – veraltet, Ansible, Clone, Run).
- `requirements.yml`: nur Rollen, keine Collections, keine Versionen gepinnt.
- Auf dem Host ist aktuell **kein Ansible installiert**. UTM ist installiert, VM `macOS` existiert (gestoppt).

**Role [kinglouie/ansible-role-macos](https://github.com/kinglouie/ansible-role-macos)** (letzter Push 2019)
- `defaults/main.yml` (344 Zeilen) definiert `*_defaults` für **alle** Settings; `tasks/main.yml` merged per
  `combine(recursive=True)` die Werte des Users darüber → es werden immer alle bekannten Keys geschrieben.
- ~70 Tasks mit `osx_defaults` (heute `community.general.osx_defaults`), dazu `command`/`shell` für
  `systemsetup`, `scutil`, `pmset`, `duti`, Dock-Verwaltung usw.
- Nutzt das eigene Modul `macos_pref` noch **nicht**.
- Veraltete Syntax: `with_items`, `with_indexed_items`, nicht-FQCN-Modulnamen, `min_ansible_version: 1.9`, Travis CI.
- Viele Settings sind sehr wahrscheinlich tot (Dashboard, Sudden Motion Sensor, Subpixel-Rendering, Menubar-Transparenz …).

**Modul `macos_pref`** ([Branch kinglouie/ansible@macos_pref](https://github.com/kinglouie/ansible/tree/macos_pref))
- Liegt als Fork von ansible/ansible (2018), `lib/ansible/modules/system/macos_pref.py`, plus Unit- und Integrationstests.
- Nutzt **PyObjC** (`CoreFoundation`/`Foundation`, CFPreferences-API). Früher im System-Python 2 vorinstalliert, heute
  nicht mehr → muss im Python-Interpreter auf dem Zielsystem installiert werden (`pyobjc-framework-Cocoa`).
- Nutzt `ansible.module_utils.six` und `ANSIBLE_METADATA` → Python-2-Altlasten, müssen raus.

---

## Entscheidungen

| #  | Thema                                    | Entscheidung                                                                                                                                                                                                                                                                                                                                                                                                                                      | Status                           |
|----|------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------|
| E1 | Verteilung von Modul + Role              | Eine **Ansible Collection `kinglouie.macos`** (neues Repo) mit `plugins/modules/macos_pref.py` und der Role darin. Das Playbook bindet sie über `requirements.yml` (`type: git`, gepinnte Version) ein. Das alte Repo `ansible-role-macos` wird danach mit einem Hinweis und Link auf die Collection archiviert.                                                                                                                                  | ✅ entschieden                    |
| E2 | Lokale Entwicklung Playbook + Collection | **Kein Git-Submodule.** Das Collection-Repo liegt unter `~/dev/`, das Playbook nutzt es über `collections_path` in der `ansible.cfg` und einen Symlink. Für Produktion wird per `ansible-galaxy` aus Git installiert.                                                                                                                                                                                                                             | ✅ entschieden                    |
| E3 | Testen                                   | Ansible läuft auf dem Host, Ziel ist die UTM-VM per SSH (`mh@mh-vm.local`). Vor jedem Testlauf wird ein UTM-Snapshot per `utmctl snapshot restore` wiederhergestellt.                                                                                                                                                                                                                                                                             | ✅ entschieden                    |
| E4 | Role-Design                              | Nur die Settings schreiben, die der User **explizit** definiert. Keine Merges mit `*_defaults` mehr. Dokumentation und Validierung über `meta/argument_specs.yml` und die README.                                                                                                                                                                                                                                                                 | ✅ entschieden                    |
| E5 | Backend für Preferences                  | `macos_pref` bleibt beim ursprünglichen Ansatz aus [PR #35683](https://github.com/ansible/ansible/pull/35683): **direkter Zugriff auf die Core-Foundation-Preferences-API** (über cfprefsd wie native Apps, verschachtelte Dicts/Arrays, `state: replace\|merge\|absent`, `user`/`host`). Neu: **ctypes statt PyObjC**, siehe M2. Damit fallen alle Abhängigkeiten außer der Python-Standardbibliothek weg. Die Role nutzt nur noch `macos_pref`. | ✅ entschieden, Machbarkeit in M2 |
| E6 | Ansible auf dem Host                     | Installation per `brew install ansible` (installiert: ansible 15.1.0 / ansible-core 2.22.1)                                                                                                                                                                                                                                                                                                                                                       | ✅ erledigt                       |
| E7 | sudo in der VM                           | `NOPASSWD` per `/etc/sudoers.d/mh`, **nur in der VM**                                                                                                                                                                                                                                                                                                                                                                                             | ✅ entschieden                    |
| E8 | Collection-Repo                          | `kinglouie/ansible-collection-macos` (öffentlich), Collection-Name `kinglouie.macos`, Modulname bleibt `macos_pref`, Role heißt `kinglouie.macos.settings`                                                                                                                                                                                                                                                                                        | ✅ entschieden                    |

---

## Testumgebung

- Host: Ansible (brew). Inventories:
  - `inventories/vm.yml`: Gruppe `vm`, Host `mh-vm` (`mh-vm.local`, User `mh`). **Standard** laut `ansible.cfg`.
  - `inventories/local.yml`: Gruppe `local`, `localhost` mit `ansible_connection: local`. Für den echten Rechner immer explizit `-i inventories/local.yml` angeben.
  - Beide nutzen `/usr/bin/python3` (CLT) als Interpreter.
- `main.yml` setzt kein `connection: local` mehr, das kommt jetzt aus dem Inventory.
- VM `macOS` in UTM (Backend Apple Virtualization), macOS 27.2.1.
- Snapshots:
  - `Base` (2026-12-04, mit RAM-Zustand): SSH, Festplattenvollzugriff, CLT, sudo NOPASSWD, User `mh` im GUI angemeldet. Standard-Startpunkt für alle Tests.
- Hinweis: Die Namensauflösung von `mh-vm.local` per mDNS hat sporadisch versagt (`Could not resolve hostname`). Falls das wiederkommt: feste IP für die VM oder `utmctl ip-address` im Wrapper nutzen.
- Reset: **`scripts/vm-reset.sh [snapshot]`** (Standard `Base`): stoppt die VM, stellt den Snapshot wieder her, startet sie und wartet auf SSH. Dauert ca. 10 s.
  - Snapshot-Operationen gehen nur bei gestoppter VM.
  - `utmctl --hide` nicht verwenden, das erzeugt Fehler wegen fehlender Apple-Event-Berechtigung (`OSStatus -10004`).

### Festplattenvollzugriff für SSH (in der VM)
Ohne diese Freigabe sind über SSH u. a. die Container von Safari und Mail sowie einige Systemdomains gesperrt (`Operation not permitted`).

1. **Systemeinstellungen → Allgemein → Teilen → Entfernte Anmeldung → (i)**
2. **„Festplattenvollzugriff für entfernte Benutzer erlauben“** einschalten.
3. Bestehende SSH-Verbindungen neu aufbauen.

Falls der Schalter fehlt: **Datenschutz & Sicherheit → Festplattenvollzugriff → „+“**, dann `⌘⇧G` drücken,
`/usr/libexec/sshd-keygen-wrapper` eingeben und hinzufügen.

Wichtig: Diese Freigabe gibt es nur in der VM. Auf dem echten Rechner läuft das Playbook lokal (`connection: local`). Dort
braucht das Terminal (Ghostty/iTerm/…) den Festplattenvollzugriff. Das kommt später auf die Checkliste der manuellen Schritte.

---

## Meilensteine

### M0 – Projektplanung ✅
- [x] Bestandsaufnahme Playbook, Role und Modul
- [x] Projektdatei strukturieren
- [x] Entscheidungen E1 bis E8 getroffen

### M1 – Testumgebung (UTM-VM per SSH) ✅
- [x] VM: Remote Login (SSH) aktiv, SSH-Key hinterlegt, `ssh mh@mh-vm.local` funktioniert
- [x] Snapshot `Base` angelegt, `utmctl snapshot` steht für Reset per CLI bereit
- [x] VM (manuell): Festplattenvollzugriff für entfernte Benutzer (verifiziert: Safari-Container über SSH lesbar)
- [x] VM: Benutzer `mh` ist im GUI angemeldet, auch nach dem Reset (Snapshot inkl. RAM, Dock/Finder laufen)
- [x] VM: Xcode Command Line Tools installiert, `/usr/bin/python3` ist **Python 3.9** (alt, aber ansible-core 2.22 kommt damit klar)
- [x] VM: `/etc/sudoers.d/mh` mit `NOPASSWD` (E7, `visudo -c` OK, Ansible `become` → root)
- [x] Snapshot `Base` mit diesem Stand neu angelegt
- [x] Host: `brew install ansible`
- [x] Neue Inventory-Struktur `inventories/vm.yml` und `inventories/local.yml`, `ansible.cfg` modernisiert, altes `inventory` entfernt
- [x] `scripts/vm-reset.sh` getestet (Markerdatei verschwindet nach Reset)
- [x] `ansible vm -m ping`, `-m setup` und `become` grün, ebenso `ansible local -m ping`

### M2 – Modul `macos_pref` modernisieren ✅
Ziel: Grenzen von `defaults` und `community.general.osx_defaults` umgehen. Letzteres kennt z. B. keine Dicts und kein
Merge in verschachtelten Strukturen, weil es nur den `defaults`-Befehl aufruft.

Umsetzung: Neu geschrieben in `~/dev/ansible-collection-macos`:
- `plugins/module_utils/cfprefs.py`: CoreFoundation per **`ctypes`**. Werte gehen per `CFPropertyListCreateData` bzw.
  `CFPropertyListCreateWithData` als XML-plist hin und her, die Typen bildet `plistlib` ab. Keine Abhängigkeiten außer der Standardbibliothek.
- `plugins/module_utils/prefs_tree.py`: Key-Pfade, Deep-Merge, typstrenger Vergleich, Typumwandlung (reines Python, ohne macOS testbar).
- `plugins/modules/macos_pref.py`: das Modul.

Interface (Änderungen gegenüber dem PR von 2018):
- `state: present|merge|absent` (statt `replace|merge|absent`)
- `key` optional bei `state: merge` + Dict-Wert: setzt mehrere Top-Level-Keys einer Domain in einem Task. Das passt gut zum Role-Redesign (M4).
- `key` auch als Liste (für Key-Namen mit `:`). Fehlende Zwischenebenen werden als Dict angelegt.
- `type` nur noch explizit. Die automatische Erkennung von Datums- und Base64-Strings ist entfallen.
- Neu: `container: auto|never`. Sandboxed Apps wie Safari schreiben automatisch in den App-Container (wie `defaults`).
- Neu: Diff-Mode, Rückgabe `domain` (tatsächlich verwendeter Pfad).

Behobene Bugs aus dem alten Modul:
- `false`, `0` und `""` wurden nie geschrieben (`if self.value:`).
- `merge` erkannte geänderte verschachtelte Werte nicht (es prüfte nur auf neue Keys).
- Lesen per `CopyAppValue` fiel auf `NSGlobalDomain` zurück, dadurch war der Vergleich falsch.

Erkenntnisse aus den VM-Tests (macOS 27):
- Ohne Container-Umleitung landen Safari-Einstellungen in `~/Library/Preferences` und werden von Safari ignoriert.
- **CFPreferences-Falle:** Hat der Prozess einen Key gelesen, verwirft `CFPreferencesSetValue` stillschweigend Werte,
  die per `CFEqual` gleich sind (`50` statt `50.0`, `1` statt `true`). Lösung: Der Key wird vor dem Schreiben immer erst entfernt
  (beides vor einem einzigen `Synchronize`).

- [x] Prototyp in der VM verifiziert (alle Typen, verschachtelte Werte in `com.apple.finder`, `currentHost`, `anyUser`, Pfad-Domains, Safari-Container)
- [x] Modul neu geschrieben: ctypes statt PyObjC, kein `six`/`ANSIBLE_METADATA`, Check-Mode und Diff
- [x] Features erhalten: `merge`, verschachtelte Keys (`a:b:0`), `user`/`host`, Pfad-Domains
- [x] Unit-Tests (32, laufen auf dem Host und in der VM mit Python 3.9)
- [x] Integrationstests gegen die VM (`tests/integration/run.yml`, 62 Tasks, wiederholbar ohne Reset)
- [x] `ansible-test sanity` (validate-modules, pep8, pylint, compile, import) grün
- [x] E5 abgeschlossen

### M3 – Collection `kinglouie.macos` anlegen ✅
- [x] Repo [kinglouie/ansible-collection-macos](https://github.com/kinglouie/ansible-collection-macos) (öffentlich, Branch `main`), Grundgerüst, LICENSE GPL-3.0+, README
- [x] Modul übernommen (siehe M2)
- [x] Role per `git subtree` **mit Historie** nach `roles/settings` übernommen → `kinglouie.macos.settings` (Code bis M4 unverändert; Travis, `requirements.yml`, Test-Playbook und `galaxy_info` entfernt)
- [x] Dev-Einbindung: Symlink `collections/ansible_collections/kinglouie/macos` → `~/dev/ansible-collection-macos`. `collections_path = ./collections:~/.ansible/collections`, der Symlink hat Vorrang.
- [x] Prod-Einbindung: `requirements.yml` mit Git-Quelle. Installation aus GitHub getestet (`ansible-galaxy collection install git+https://…`).
  **Achtung:** Collections immer mit `-p ~/.ansible/collections` installieren, sonst wird der Dev-Symlink in `./collections` überschrieben. Der Wrapper (M8) übernimmt das.
- [x] `main.yml` verweist auf `kinglouie.macos.settings`
- [x] Altes Repo `ansible-role-macos`: README-Hinweis + Beschreibung mit Link, archiviert
- [ ] Version auf Tag pinnen, sobald es Releases gibt (z. B. `v1.0.0` nach M4/M5)
- [x] `ansible-lint` und Sanity-Skript (`tools/test.sh`)
- [ ] CI (GitHub Actions mit macOS-Runner?), optional

### M4 – Role-Redesign („nur gesetzte Keys“) ✅ (Technik; Katalog-Inhalt folgt in M5)

#### Entwurf
Entschieden: Katalog-Ansatz, Präfix `macos_`, **ein einheitlicher Settings-Baum**.

Grundprinzip: Die Role hat **keine Defaults** für Settings. Es wird nur geschrieben, was der User angibt.

**`macos_settings`: alle benannten Settings, unabhängig von der Technik dahinter**
```yaml
macos_settings:
  system:
    hostname: mh-mbp              # backend: scutil (become)
  power:
    hibernate_mode: 0             # backend: pmset (become)
  dock:
    autohide: true                # backend: pref → com.apple.dock / autohide, Neustart Dock
    tile_size: 48
    apps: [...]                   # backend: dock_apps
  finder:
    show_pathbar: true            # backend: pref
    show_library_folder: true     # backend: chflags
    icon_view: { icon_size: 64 }  # backend: pref, Merge in verschachtelte View-Settings
  input:
    key_repeat_rate: 2
  default_apps:
    md: com.microsoft.VSCode      # backend: duti
```
- Ein **Katalog** in der Role (`vars/catalog.yml`) beschreibt jeden Eintrag: Backend (`pref`, `scutil`, `pmset`, `chflags`, `duti`,
  `dock_apps`, …), bei `pref` dazu Domain, Key-Pfad, Typ, Host/User und neu zu startende App, außerdem eine Beschreibung.
- Für den User ist das Backend unsichtbar. `become` setzt die Role intern pro Backend. Ändert Apple die Technik hinter einer Einstellung,
  wird nur der Katalog angepasst.
- Unbekannte Namen brechen mit einer klaren Fehlermeldung ab (Tippfehler-Schutz).
- Die Dokumentation (README-Tabelle) wird aus dem Katalog **generiert**.
- Der Katalog ist das Ergebnis des Audits in M5: Er enthält nur Einstellungen, die unter macOS 27 nachweislich wirken.

**`macos_preferences`: Hintertür für rohe Preferences**, die (noch) nicht im Katalog stehen, auf eigene Verantwortung:
```yaml
macos_preferences:
  - domain: com.apple.dock
    values: { show-recents: false }
    restart: Dock
  - domain: com.apple.screensaver
    host: currentHost
    values: { idleTime: 300 }
```

Technik:
- `pref`-Einträge aus `macos_settings` werden mit `macos_preferences` zusammengeführt und **gebündelt ausgeführt: ein `macos_pref`-Aufruf pro Domain** (`state: merge` ohne `key`).
- Alle anderen Backends sind eigene Task-Dateien, die nur laufen, wenn mindestens ein Eintrag des Backends gesetzt ist. Jede muss idempotent sein und den Check-Mode unterstützen.
- Neustarts: Die Role sammelt die Apps aller geänderten Domains und startet sie am Ende **einmal** per `killall` neu.
- `meta/argument_specs.yml` validiert die Grundstruktur, der Katalog validiert Namen und Typen.
- ansible-lint: `var-naming[no-role-prefix]` wird für die Role abgeschaltet (Präfix `macos_` statt `settings_`).

#### Umsetzung (Collection)
- `plugins/filter/settings_plan.py`: übersetzt `macos_settings` und `macos_preferences` anhand des Katalogs in `macos_pref`-Aufrufe
  (gebündelt pro Domain/Host/User) und Backend-Einträge. Prüft Namen, Typen, erlaubte Werte und doppelte Ziele und meldet alle Fehler gesammelt.
  Wandelt Ansibles getaggte Typen (data tagging, ab 2.19) in reine Python-Typen um.
- `roles/settings/vars/catalog.yml`: Katalog (Format im Dateikopf). Start mit 12 Einträgen, um jeden Mechanismus abzudecken
  (einfach, `map`, Dict mit `fields` und mehreren `targets`, `NSGlobalDomain`, `currentHost`, Backend `scutil`).
- `roles/settings/tasks/`: `main.yml` (Katalog laden, Plan, Backend-Prüfung), `preferences.yml` (Schreiben und gesammelter Neustart),
  `backend_scutil.yml` (Hostname).
- Check-Mode bei Befehls-Backends: Der Task läuft auch im Check-Mode, führt dort aber `/usr/bin/true` aus. So wird „changed“ korrekt
  gemeldet, ohne etwas zu ändern (`command` meldet sonst nur „skipped“).
- `roles/settings/README.md` mit generierter Settings-Tabelle (`tools/gen_settings_docs.py`, ein Unit-Test prüft, dass sie aktuell ist).
- `tools/test.sh [--vm]`: Unit-Tests (47), Doku-Check, ansible-lint (Profil production), ansible-test sanity, optional beide Integrationssuiten gegen die VM.
- Integrationstests der Role (`tests/integration/settings.sh`): Erstlauf, Gegenprüfung per `defaults`/`scutil`, Zweitlauf mit 0 changed,
  Check-Mode mit anderen Werten (meldet changed, schreibt nichts), ungültiges Setting bricht vor Änderungen ab. Fremde Keys einer Domain bleiben unberührt.

#### Aufgaben
- [x] Entwurf abgestimmt (Katalog, Präfix `macos_`, ein Settings-Baum für alle Backends)
- [x] Katalog-Format, Backend `pref` (gebündelt pro Domain) inkl. `macos_preferences`, gesammelter Neustart
- [x] Backend `scutil` (Hostname)
- [x] `meta/argument_specs.yml`, Doku-Generator für die README
- [x] Tests: Unit-Tests für den Filter (inkl. Prüfung des echten Katalogs), Integrationstests der Role gegen die VM
- [x] Alte Tasks, Defaults und Handler entfernt (Stand vor dem Umbau: Commit `751de88` in der Collection, Grundlage für M5)
- [x] ansible-lint eingerichtet (`.ansible-lint`, Profil production, `var-naming[no-role-prefix]` ausgenommen)
- [x] Weitere Backends aus M5: pmset, nvram, chflags, systemsetup, dock_items, default_apps (siehe M5)

### M5 – Katalog der Role: welche Settings soll die Role anbieten? ✅ (Teil B auf dem echten Mac offen)
Nur die Role, unabhängig von deinen Werten. Die Liste enthält alle Settings aus der alten Role und weitere, die ich kenne.
Du entscheidest in der Spalte **In Role?** (`ja` / `nein`). Was fehlt, ergänzt du unter „Ergänzungen“.
Jedes Setting mit `ja` prüfe ich danach in der VM (gibt es den Key, wirkt er, muss eine App neu starten?) und nehme es in den Katalog auf.
Die Namen sind Vorschläge und können sich bei der Umsetzung noch ändern.

Legende: ✔︎ schon im Katalog · ✅ funktioniert sehr wahrscheinlich · ❓ unklar, Prüfung nötig · ❌ sehr wahrscheinlich tot.
Quelle: `alt` = in der alten Role, `neu` = bisher nicht vorhanden. (Einschätzung nach Wissensstand bis ca. macOS 26, verifiziert wird in der VM.)

#### Darstellung (`appearance`)
| #  | Setting (Name in der Role)           | Beschreibung                                          | Technik                                                              | Einschätzung | Quelle | In Role? |
|----|--------------------------------------|-------------------------------------------------------|----------------------------------------------------------------------|--------------|--------|----------|
| 1  | `appearance.style`                   | Hell / Dunkel / Automatisch                           | `-g AppleInterfaceStyle`, `AppleInterfaceStyleSwitchesAutomatically` | ✅            | alt    | ja       |
| 2  | `appearance.accent_color`            | Akzentfarbe                                           | `-g AppleAccentColor`                                                | ✅            | neu    | ja       |
| 3  | `appearance.highlight_color`         | Textauswahlfarbe                                      | `-g AppleHighlightColor`                                             | ❓            | neu    | ja       |
| 4  | `appearance.sidebar_icon_size`       | Symbolgröße in Seitenleisten (klein/mittel/groß)      | `-g NSTableViewDefaultSizeMode`                                      | ✅            | neu    | ja       |
| 5  | `appearance.show_scrollbars`         | Rollbalken anzeigen (automatisch/beim Scrollen/immer) | `-g AppleShowScrollBars`                                             | ✅            | alt    | ja       |
| 6  | `appearance.scrollbar_click_jumps`   | Klick in Rollbalken springt zur Stelle                | `-g AppleScrollerPagingBehavior`                                     | ✅            | neu    | ja       |
| 7  | `appearance.reduce_transparency`     | Transparenz reduzieren                                | `com.apple.universalaccess reduceTransparency`                       | ❓            | neu    | ja       |
| 8  | `appearance.reduce_motion`           | Bewegung reduzieren                                   | `com.apple.universalaccess reduceMotion`                             | ❓            | neu    | ja       |
| 9  | `appearance.subpixel_font_rendering` | Subpixel-Schriftglättung                              | `-g AppleFontSmoothing`                                              | ❌            | alt    |          |
| 10 | `appearance.menubar_transparency`    | Transparente Menüleiste                               | `-g AppleEnableMenuBarTransparency`                                  | ❌            | alt    |          |

#### Fenster und Dokumente (`windows`)
| #  | Setting (Name in der Role)          | Beschreibung                                          | Technik                                    | Einschätzung | Quelle | In Role? |
|----|-------------------------------------|-------------------------------------------------------|--------------------------------------------|--------------|--------|----------|
| 11 | `windows.titlebar_double_click`     | Aktion bei Doppelklick auf Titelleiste                | `-g AppleActionOnDoubleClick`              | ✅            | alt    | ja       |
| 12 | `windows.prefer_tabs`               | Tabs beim Öffnen von Dokumenten bevorzugen            | `-g AppleWindowTabbingMode`                | ✅            | neu    | ja       |
| 13 | `windows.restore_on_reopen`         | Fenster beim Neustart einer App wiederherstellen      | `-g NSQuitAlwaysKeepsWindows`              | ✅            | alt    | ja       |
| 14 | `windows.ask_to_keep_changes`       | Beim Schließen fragen, ob Änderungen behalten werden  | `-g NSCloseAlwaysConfirmsChanges`          | ✅            | neu    | ja       |
| 15 | `windows.expand_save_panel`         | Sichern-Dialog immer ausgeklappt                      | `-g NSNavPanelExpandedStateForSaveMode(2)` | ✅            | alt    | ja       |
| 16 | `windows.expand_print_panel`        | Drucken-Dialog immer ausgeklappt                      | `-g PMPrintingExpandedStateForPrint(2)`    | ✅            | alt    | ja       |
| 17 | `windows.save_to_icloud_by_default` | Neue Dokumente standardmäßig in iCloud sichern        | `-g NSDocumentSaveNewDocumentsToCloud`     | ✅            | alt    | ja       |
| 18 | `windows.animations`                | Animationen beim Öffnen/Schließen von Fenstern        | `-g NSAutomaticWindowAnimationsEnabled`    | ❓            | alt    | ja       |
| 19 | `windows.resize_time`               | Dauer der Größenänderungs-Animation                   | `-g NSWindowResizeTime`                    | ❓            | alt    | ja       |
| 20 | `windows.focus_ring_animation`      | Animierter Fokusrahmen                                | `-g NSUseAnimatedFocusRing`                | ❓            | alt    | ja       |
| 21 | `windows.spring_loading`            | Ordner öffnen sich beim Darüberziehen (+ Verzögerung) | `-g com.apple.springing.enabled/.delay`    | ❓            | alt    | ja       |
| 22 | `windows.toolbar_title_hover_delay` | Verzögerung bis Dokument-Titelmenü erscheint          | `-g NSToolbarTitleViewRolloverDelay`       | ✅            | neu    | ja       |

#### Schreibtisch und Fensterverwaltung (`desktop`)
| #  | Setting (Name in der Role)                | Beschreibung                              | Technik                                                    | Einschätzung | Quelle | In Role? |
|----|-------------------------------------------|-------------------------------------------|------------------------------------------------------------|--------------|--------|----------|
| 23 | `desktop.click_wallpaper_reveals_desktop` | Klick auf Hintergrund blendet Fenster aus | `com.apple.WindowManager EnableStandardClickToShowDesktop` | ✅            | neu    | ja       |
| 24 | `desktop.stage_manager`                   | Stage Manager                             | `com.apple.WindowManager GloballyEnabled`                  | ✅            | neu    | ja       |
| 25 | `desktop.tiling_drag_to_edge`             | Fenster durch Ziehen an den Rand kacheln  | `com.apple.WindowManager EnableTilingByEdgeDrag`           | ✅            | neu    | ja       |
| 26 | `desktop.tiling_option_key`               | Kacheln mit gedrückter Wahltaste          | `com.apple.WindowManager EnableTilingOptionAccelerator`    | ✅            | neu    | ja       |
| 27 | `desktop.tiled_window_margins`            | Abstände zwischen gekachelten Fenstern    | `com.apple.WindowManager EnableTiledWindowMargins`         | ✅            | neu    | ja       |
| 28 | `desktop.show_widgets`                    | Widgets auf dem Schreibtisch              | `com.apple.WindowManager StandardHideWidgets`              | ✅            | neu    | ja       |
| 29 | `desktop.show_items`                      | Objekte auf dem Schreibtisch anzeigen     | `com.apple.WindowManager StandardHideDesktopIcons`         | ✅            | neu    | ja       |

#### Spaces und Mission Control (`spaces`)
| #  | Setting (Name in der Role)       | Beschreibung                                             | Technik                                    | Einschätzung | Quelle | In Role? |
|----|----------------------------------|----------------------------------------------------------|--------------------------------------------|--------------|--------|----------|
| 30 | `spaces.rearrange_by_recent_use` | Spaces nach letzter Nutzung anordnen                     | `com.apple.dock mru-spaces`                | ✅            | alt    | ja       |
| 31 | `spaces.group_windows_by_app`    | Fenster in Mission Control nach App gruppieren           | `com.apple.dock expose-group-apps`         | ✅            | neu    | ja       |
| 32 | `spaces.separate_per_display`    | Separate Spaces pro Bildschirm (Abmelden nötig)          | `com.apple.spaces spans-displays`          | ✅            | neu    | ja       |
| 33 | `spaces.switch_to_app_space`     | Beim App-Wechsel zum Space mit offenen Fenstern springen | `-g AppleSpacesSwitchOnActivate`           | ✅            | neu    | ja       |
| 34 | `spaces.switch_hotkeys`          | ⌃1–9 wechselt zu Schreibtisch 1–9                        | `com.apple.symbolichotkeys` 118–126        | ✅            | alt    |          |
| 35 | `spaces.animation_duration`      | Animationsdauer von Mission Control                      | `com.apple.dock expose-animation-duration` | ❓            | neu    | ja       |

#### Aktive Ecken (`hot_corners`)
| #  | Setting (Name in der Role)                                      | Beschreibung                    | Technik                                   | Einschätzung | Quelle | In Role? |
|----|-----------------------------------------------------------------|---------------------------------|-------------------------------------------|--------------|--------|----------|
| 36 | `hot_corners.top_left / top_right / bottom_left / bottom_right` | Aktion + Modifier-Taste je Ecke | `com.apple.dock wvous-*-corner/-modifier` | ✅            | neu    | ja       |

#### Dock (`dock`)
| #  | Setting (Name in der Role)     | Beschreibung                                            | Technik                                            | Einschätzung              | Quelle | In Role? |
|----|--------------------------------|---------------------------------------------------------|----------------------------------------------------|---------------------------|--------|----------|
| 37 | `dock.autohide`                | Automatisch aus-/einblenden                             | `com.apple.dock autohide`                          | ✔︎                        | alt    | ja       |
| 38 | `dock.tile_size`               | Symbolgröße                                             | `com.apple.dock tilesize`                          | ✔︎                        | alt    | ja       |
| 39 | `dock.show_recents`            | Vorgeschlagene/zuletzt benutzte Apps                    | `com.apple.dock show-recents`                      | ✔︎                        | neu    | ja       |
| 40 | `dock.magnification`           | Vergrößerung (+ Größe)                                  | `com.apple.dock magnification/largesize`           | ✅                         | neu    | ja       |
| 41 | `dock.position`                | Position links/unten/rechts                             | `com.apple.dock orientation`                       | ✅                         | neu    | ja       |
| 42 | `dock.minimize_effect`         | Effekt beim Minimieren (Genie/Skalieren)                | `com.apple.dock mineffect`                         | ✅                         | neu    | ja       |
| 43 | `dock.minimize_into_app`       | Fenster in App-Symbol minimieren                        | `com.apple.dock minimize-to-application`           | ✅                         | neu    | ja       |
| 44 | `dock.show_indicators`         | Punkte für geöffnete Apps                               | `com.apple.dock show-process-indicators`           | ✅                         | alt    | ja       |
| 45 | `dock.hidden_apps_translucent` | Ausgeblendete Apps transparent                          | `com.apple.dock showhidden`                        | ❌ tot (VM-Test), entfernt | alt    | ja       |
| 46 | `dock.autohide_delay`          | Verzögerung beim Einblenden                             | `com.apple.dock autohide-delay`                    | ✅                         | alt    | ja       |
| 47 | `dock.autohide_duration`       | Dauer der Ein-/Ausblende-Animation                      | `com.apple.dock autohide-time-modifier`            | ✅                         | neu    | ja       |
| 48 | `dock.launch_animation`        | Hüpfende Symbole beim App-Start                         | `com.apple.dock launchanim`                        | ✅                         | neu    | ja       |
| 49 | `dock.scroll_to_open`          | Scrollen auf Symbol zeigt Fenster der App               | `com.apple.dock scroll-to-open`                    | ✅                         | neu    | ja       |
| 50 | `dock.only_running_apps`       | Nur laufende Apps im Dock                               | `com.apple.dock static-only`                       | ✅                         | neu    | ja       |
| 51 | `dock.apps`                    | Apps im Dock in fester Reihenfolge, inkl. Abstandhalter | `dockutil` oder `persistent-apps` per `macos_pref` | ✅                         | alt    | ja       |
| 52 | `dock.others`                  | Ordner/Stapel rechts im Dock                            | `dockutil` oder `persistent-others`                | ✅                         | neu    | ja       |

#### Finder (`finder`)
| #  | Setting (Name in der Role)        | Beschreibung                                                                           | Technik                          | Einschätzung | Quelle | In Role? |
|----|-----------------------------------|----------------------------------------------------------------------------------------|----------------------------------|--------------|--------|----------|
| 53 | `finder.show_all_files`           | Versteckte Dateien anzeigen                                                            | `AppleShowAllFiles`              | ✔︎           | alt    | ja       |
| 54 | `finder.show_pathbar`             | Pfadleiste                                                                             | `ShowPathbar`                    | ✔︎           | alt    | ja       |
| 55 | `finder.show_statusbar`           | Statusleiste                                                                           | `ShowStatusBar`                  | ✔︎           | alt    | ja       |
| 56 | `finder.default_view_style`       | Darstellung neuer Fenster                                                              | `FXPreferredViewStyle`           | ✔︎           | alt    | ja       |
| 57 | `finder.icon_view`                | Symbolansicht (Größe, Raster, Text, Info, Anordnung)                                   | `*ViewSettings:IconViewSettings` | ✔︎           | alt    | ja       |
| 58 | `finder.list_view`                | Listenansicht (Symbolgröße, Textgröße, Ordnergrößen berechnen, relative Datumsangaben) | `*ViewSettings:ListViewSettings` | ✅            | neu    | ja       |
| 59 | `finder.show_all_extensions`      | Alle Dateiendungen anzeigen                                                            | `-g AppleShowAllExtensions`      | ✅            | alt    | ja       |
| 60 | `finder.warn_on_extension_change` | Warnung beim Ändern der Dateiendung                                                    | `FXEnableExtensionChangeWarning` | ✅            | alt    | ja       |
| 61 | `finder.warn_on_empty_trash`      | Warnung vor dem Leeren des Papierkorbs                                                 | `WarnOnEmptyTrash`               | ✅            | alt    | ja       |
| 62 | `finder.remove_old_trash_items`   | Objekte nach 30 Tagen aus dem Papierkorb löschen                                       | `FXRemoveOldTrashItems`          | ✅            | neu    | ja       |
| 63 | `finder.folders_first`            | Ordner oben (in Fenstern / auf dem Schreibtisch)                                       | `_FXSortFoldersFirst(OnDesktop)` | ✅            | alt    | ja       |
| 64 | `finder.show_posix_path_in_title` | Vollen Pfad in der Titelleiste                                                         | `_FXShowPosixPathInTitle`        | ✅            | alt    | ja       |
| 65 | `finder.search_scope`             | Suchbereich (aktueller Ordner / Mac / vorheriger)                                      | `FXDefaultSearchScope`           | ✅            | alt    | ja       |
| 66 | `finder.new_window_target`        | Ziel neuer Fenster (Home, Schreibtisch, Ordner …)                                      | `NewWindowTarget(Path)`          | ✅            | alt    | ja       |
| 67 | `finder.open_folders_in_tabs`     | Ordner in Tabs statt neuen Fenstern öffnen                                             | `FinderSpawnTab`                 | ✅            | neu    | ja       |
| 68 | `finder.desktop_shows_*`          | Auf dem Schreibtisch: interne/externe Laufwerke, Server, Wechselmedien                 | `Show…OnDesktop`                 | ✅            | alt    | ja       |
| 69 | `finder.show_recent_tags`         | Zuletzt benutzte Tags in der Seitenleiste                                              | `ShowRecentTags`                 | ✅            | neu    | ja       |
| 70 | `finder.show_preview_pane`        | Vorschau-Spalte                                                                        | `ShowPreviewPane`                | ✅            | neu    | ja       |
| 71 | `finder.info_panes_expanded`      | Ausgeklappte Bereiche im Informationsfenster                                           | `FXInfoPanesExpanded`            | ✅            | alt    | ja       |
| 72 | `finder.show_library_folder`      | ~/Library sichtbar                                                                     | `chflags nohidden ~/Library`     | ✅            | alt    | ja       |
| 73 | `finder.show_volumes_folder`      | /Volumes sichtbar                                                                      | `chflags nohidden /Volumes`      | ❓            | alt    | ja       |
| 74 | `finder.quit_menu_item`           | Menüpunkt „Finder beenden“                                                             | `QuitMenuItem`                   | ❓            | alt    | ja       |
| 75 | `finder.animations`               | Animationen (z. B. Informationsfenster)                                                | `DisableAllAnimations`           | ❓            | alt    | ja       |
| 76 | `finder.quicklook_text_selection` | Text in QuickLook markieren                                                            | `QLEnableTextSelection`          | ❌            | alt    |          |

#### Tastatur (`keyboard`)
| #  | Setting (Name in der Role)          | Beschreibung                                      | Technik                                | Einschätzung | Quelle | In Role? |
|----|-------------------------------------|---------------------------------------------------|----------------------------------------|--------------|--------|----------|
| 77 | `keyboard.key_repeat_rate`          | Wiederholrate                                     | `-g KeyRepeat`                         | ✔︎           | alt    | ja       |
| 78 | `keyboard.initial_key_repeat_delay` | Ansprechverzögerung                               | `-g InitialKeyRepeat`                  | ✔︎           | alt    | ja       |
| 79 | `keyboard.press_and_hold`           | Akzentmenü beim Halten einer Taste                | `-g ApplePressAndHoldEnabled`          | ✔︎           | alt    | ja       |
| 80 | `keyboard.navigation`               | Tastaturnavigation zwischen allen Bedienelementen | `-g AppleKeyboardUIMode`               | ✅            | alt    | ja       |
| 81 | `keyboard.fn_key_action`            | Aktion der fn/🌐-Taste                            | `com.apple.HIToolbox AppleFnUsageType` | ✅            | neu    | ja       |
| 82 | `keyboard.standard_function_keys`   | F1, F2 … als Standard-Funktionstasten             | `-g com.apple.keyboard.fnState`        | ✅            | neu    | ja       |

#### Texteingabe (`text`)
| #  | Setting (Name in der Role)       | Beschreibung                            | Technik                                                       | Einschätzung | Quelle | In Role? |
|----|----------------------------------|-----------------------------------------|---------------------------------------------------------------|--------------|--------|----------|
| 83 | `text.auto_correct`              | Automatische Korrektur                  | `-g NSAutomaticSpellingCorrectionEnabled` (+ `WebAutomatic…`) | ✅            | alt    | ja       |
| 84 | `text.smart_quotes`              | Intelligente Anführungszeichen          | `-g NSAutomaticQuoteSubstitutionEnabled`                      | ✅            | alt    | ja       |
| 85 | `text.smart_dashes`              | Intelligente Gedankenstriche            | `-g NSAutomaticDashSubstitutionEnabled`                       | ✅            | alt    | ja       |
| 86 | `text.auto_capitalize`           | Automatische Großschreibung             | `-g NSAutomaticCapitalizationEnabled`                         | ✅            | alt    | ja       |
| 87 | `text.double_space_period`       | Punkt durch doppeltes Leerzeichen       | `-g NSAutomaticPeriodSubstitutionEnabled`                     | ✅            | alt    | ja       |
| 88 | `text.inline_predictions`        | Vorschläge direkt im Text               | `-g NSAutomaticInlinePredictionEnabled`                       | ✅            | neu    | ja       |
| 89 | `text.continuous_spell_checking` | Rechtschreibprüfung während der Eingabe | `-g NSAllowContinuousSpellChecking`                           | ❓            | alt    | ja       |

#### Trackpad und Maus (`trackpad`, `mouse`)
| #  | Setting (Name in der Role)   | Beschreibung                                  | Technik                                                                                     | Einschätzung | Quelle | In Role? |
|----|------------------------------|-----------------------------------------------|---------------------------------------------------------------------------------------------|--------------|--------|----------|
| 90 | `trackpad.tap_to_click`      | Tippen zum Klicken                            | `com.apple.AppleMultitouchTrackpad Clicking` + currentHost `-g com.apple.mouse.tapBehavior` | ✅            | neu    | ja       |
| 91 | `trackpad.three_finger_drag` | Mit drei Fingern ziehen                       | `com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag`                                 | ✅            | neu    | ja       |
| 92 | `trackpad.secondary_click`   | Sekundärklick (zwei Finger / Ecke)            | `com.apple.AppleMultitouchTrackpad TrackpadRightClick/TrackpadCornerSecondaryClick`         | ✅            | neu    | ja       |
| 93 | `trackpad.tracking_speed`    | Zeigergeschwindigkeit                         | `-g com.apple.trackpad.scaling`                                                             | ✅            | neu    | ja       |
| 94 | `trackpad.force_click`       | Kräftig klicken für Nachschlagen              | `-g com.apple.trackpad.forceClick`                                                          | ❓            | neu    | ja       |
| 95 | `mouse.tracking_speed`       | Zeigergeschwindigkeit Maus                    | `-g com.apple.mouse.scaling`                                                                | ✅            | neu    | ja       |
| 96 | `input.natural_scrolling`    | Natürliche Scrollrichtung (Maus und Trackpad) | `-g com.apple.swipescrolldirection`                                                         | ✅            | neu    | ja       |

#### Bildschirmfotos (`screenshots`)
| #   | Setting (Name in der Role)   | Beschreibung              | Technik                                  | Einschätzung | Quelle | In Role? |
|-----|------------------------------|---------------------------|------------------------------------------|--------------|--------|----------|
| 97  | `screenshots.location`       | Speicherort               | `com.apple.screencapture location`       | ✅            | neu    | ja       |
| 98  | `screenshots.format`         | Format (png/jpg/pdf/heic) | `com.apple.screencapture type`           | ✅            | neu    | ja       |
| 99  | `screenshots.window_shadow`  | Schatten bei Fensterfotos | `com.apple.screencapture disable-shadow` | ✅            | neu    | ja       |
| 100 | `screenshots.show_thumbnail` | Schwebende Miniatur       | `com.apple.screencapture show-thumbnail` | ✅            | neu    | ja       |
| 101 | `screenshots.include_date`   | Datum im Dateinamen       | `com.apple.screencapture include-date`   | ✅            | neu    | ja       |

#### Bildschirmschoner und Sperre (`screensaver`)
| #   | Setting (Name in der Role)               | Beschreibung                                       | Technik                                                                     | Einschätzung | Quelle | In Role? |
|-----|------------------------------------------|----------------------------------------------------|-----------------------------------------------------------------------------|--------------|--------|----------|
| 102 | `screensaver.idle_time`                  | Startet nach x Sekunden                            | `com.apple.screensaver idleTime` (currentHost)                              | ✔︎           | alt    | ja       |
| 103 | `screensaver.module`                     | Bildschirmschoner (inkl. Drittanbieter wie Fliqlo) | `moduleDict` (currentHost) bzw. neues Wallpaper-System                      | ❓            | alt    | ja       |
| 104 | `screensaver.require_password (+ delay)` | Passwort nach Ruhezustand/Bildschirmschoner        | früher `askForPassword`, heute `sysadminctl -screenLock` (braucht Passwort) | ❌            | alt    |          |

#### Menüleiste (`menubar`)
| #   | Setting (Name in der Role)   | Beschreibung                                 | Technik                                          | Einschätzung | Quelle | In Role? |
|-----|------------------------------|----------------------------------------------|--------------------------------------------------|--------------|--------|----------|
| 105 | `menubar.autohide`           | Menüleiste automatisch ausblenden            | `-g _HIHideMenuBar`                              | ✅            | neu    | ja       |
| 106 | `menubar.clock`              | Uhr: Datum, Wochentag, Sekunden, 24h, analog | `com.apple.menuextra.clock *`                    | ✅            | neu    | ja       |
| 107 | `menubar.battery_percentage` | Batterie in Prozent                          | `com.apple.controlcenter` (currentHost)          | ❓            | neu    | ja       |
| 108 | `menubar.items`              | Symbole (WLAN, Bluetooth, Ton, …) ein/aus    | `com.apple.controlcenter NSStatusItem Visible *` | ❓            | neu    | ja       |

#### Ton (`sound`)
| #   | Setting (Name in der Role) | Beschreibung                   | Technik                              | Einschätzung | Quelle         | In Role? |
|-----|----------------------------|--------------------------------|--------------------------------------|--------------|----------------|----------|
| 109 | `sound.startup_chime`      | Startton                       | `nvram StartupMute`                  | ✅            | alt (nur Vars) | ja       |
| 110 | `sound.ui_sounds`          | Toneffekte der Oberfläche      | `-g com.apple.sound.uiaudio.enabled` | ✅            | neu            | ja       |
| 111 | `sound.volume_feedback`    | Ton beim Ändern der Lautstärke | `-g com.apple.sound.beep.feedback`   | ✅            | neu            | ja       |

#### Energie (`power`, pmset)
| #   | Setting (Name in der Role)   | Beschreibung                            | Technik               | Einschätzung | Quelle | In Role? |
|-----|------------------------------|-----------------------------------------|-----------------------|--------------|--------|----------|
| 112 | `power.display_sleep`        | Monitor-Ruhezustand nach x Minuten      | `pmset displaysleep`  | ✅            | neu    | ja       |
| 113 | `power.system_sleep`         | Ruhezustand nach x Minuten              | `pmset sleep`         | ✅            | neu    | ja       |
| 114 | `power.wake_on_network`      | Ruhezustand bei Netzwerkzugriff beenden | `pmset womp`          | ✅            | neu    | ja       |
| 115 | `power.power_nap`            | Power Nap                               | `pmset powernap`      | ✅            | neu    | ja       |
| 116 | `power.low_power_mode`       | Stromsparmodus                          | `pmset lowpowermode`  | ✅            | neu    | ja       |
| 117 | `power.hibernate_mode`       | Hibernate-Modus                         | `pmset hibernatemode` | ❓            | alt    | ja       |
| 118 | `power.sudden_motion_sensor` | Sturzsensor                             | `pmset sms`           | ❌            | alt    |          |

#### System (`system`)
| #   | Setting (Name in der Role)            | Beschreibung                                                        | Technik                                                                                    | Einschätzung | Quelle | In Role? |
|-----|---------------------------------------|---------------------------------------------------------------------|--------------------------------------------------------------------------------------------|--------------|--------|----------|
| 119 | `system.hostname`                     | Rechnername                                                         | `scutil`                                                                                   | ✔︎           | alt    | ja       |
| 120 | `system.timezone`                     | Zeitzone                                                            | `systemsetup -settimezone`                                                                 | ❓            | neu    | ja       |
| 121 | `system.remote_login`                 | SSH (Entfernte Anmeldung)                                           | `systemsetup -setremotelogin` / `launchctl`                                                | ❓            | alt    | ja       |
| 122 | `system.dsstore_on_network`           | Keine .DS_Store auf Netzlaufwerken                                  | `com.apple.desktopservices DSDontWriteNetworkStores`                                       | ✅            | alt    | ja       |
| 123 | `system.dsstore_on_usb`               | Keine .DS_Store auf USB-Laufwerken                                  | `com.apple.desktopservices DSDontWriteUSBStores`                                           | ✅            | alt    | ja       |
| 124 | `system.crash_reporter_dialog`        | Absturzdialog                                                       | `com.apple.CrashReporter DialogType`                                                       | ❓            | alt    | ja       |
| 125 | `system.photos_open_on_device`        | Fotos öffnet beim Anschließen von Geräten                           | `com.apple.ImageCapture disableHotPlug` (currentHost)                                      | ✅            | neu    | ja       |
| 126 | `system.time_machine_offer_new_disks` | Time Machine bietet neue Laufwerke an                               | `com.apple.TimeMachine DoNotOfferNewDisksForBackup`                                        | ✅            | neu    | ja       |
| 127 | `system.software_update`              | Automatisch suchen / laden / installieren (macOS, Sicherheit, Apps) | `/Library/Preferences/com.apple.SoftwareUpdate` (anyUser), `com.apple.commerce AutoUpdate` | ✅            | neu    | ja       |
| 128 | `system.disk_image_verification`      | Prüfung von Disk-Images                                             | `com.apple.frameworks.diskimages skip-verify*`                                             | ❌            | alt    |          |
| 129 | `system.spotlight_external_volumes`   | Spotlight indexiert externe Laufwerke                               | `/Library/Preferences/com.apple.SpotlightServer`                                           | ❌            | alt    |          |
| 130 | `system.gatekeeper`                   | Gatekeeper                                                          | `spctl`                                                                                    | ❌            | alt    |          |
| 131 | `system.quarantine`                   | Quarantäne-Warnung für Downloads                                    | `com.apple.LaunchServices LSQuarantine`                                                    | ❓            | alt    | ja       |

#### Standard-Apps (`default_apps`)
| #   | Setting (Name in der Role) | Beschreibung                       | Technik                   | Einschätzung | Quelle | In Role? |
|-----|----------------------------|------------------------------------|---------------------------|--------------|--------|----------|
| 132 | `default_apps`             | App pro Dateiendung/UTI/URL-Schema | `duti` (oder Alternative) | ✅            | alt    | ja       |

#### Apps (`safari`, `mail`, `textedit`, `terminal`, …)
| #   | Setting (Name in der Role)            | Beschreibung                            | Technik                                           | Einschätzung | Quelle | In Role? |
|-----|---------------------------------------|-----------------------------------------|---------------------------------------------------|--------------|--------|----------|
| 133 | `safari.show_full_url`                | Vollständige URL in der Adressleiste    | `ShowFullURLInSmartSearchField` (Container)       | ✅            | alt    | ja       |
| 134 | `safari.open_safe_downloads`          | „Sichere“ Dateien nach dem Laden öffnen | `AutoOpenSafeDownloads`                           | ✅            | alt    | ja       |
| 135 | `safari.show_status_bar`              | Statusleiste                            | `ShowOverlayStatusBar`                            | ✅            | alt    | ja       |
| 136 | `safari.developer_features`           | Funktionen für Webentwickler            | `IncludeDevelopMenu` u. a.                        | ❓            | alt    | ja       |
| 137 | `safari.autofill_passwords`           | Passwörter automatisch ausfüllen        | `AutoFillPasswords`                               | ❓            | alt    | ja       |
| 138 | `safari.show_favorites_bar`           | Favoritenleiste                         | `ShowFavoritesBar(-v2)`                           | ✅            | alt    | ja       |
| 139 | `safari.find_word_starts_only`        | Suche nur am Wortanfang                 | `FindOnPageMatchesWordStartsOnly`                 | ✅            | alt    | ja       |
| 140 | `safari.thumbnail_cache`              | Vorschaubilder-Cache                    | `DebugSnapshotsUpdatePolicy`                      | ❌            | alt    |          |
| 141 | `mail.copy_addresses_with_name`       | Adressen mit Namen kopieren             | `com.apple.mail AddressesIncludeNameOnPasteboard` | ✅            | alt    | ja       |
| 142 | `mail.threading`                      | Nach Konversationen ordnen              | `com.apple.mail ThreadingDefault`                 | ❓            | alt    | ja       |
| 143 | `textedit.plain_text`                 | Neue Dokumente als reiner Text          | `com.apple.TextEdit RichText`                     | ✅            | alt    | ja       |
| 144 | `textedit.encoding_utf8`              | UTF-8 zum Öffnen und Sichern            | `com.apple.TextEdit PlainTextEncoding(ForWrite)`  | ✅            | neu    | ja       |
| 145 | `terminal.secure_keyboard_entry`      | Sichere Tastatureingabe                 | `com.apple.Terminal SecureKeyboardEntry`          | ✅            | alt    | ja       |
| 146 | `activity_monitor.show_all_processes` | Alle Prozesse anzeigen                  | `com.apple.ActivityMonitor ShowCategory`          | ✅            | neu    | ja       |
| 147 | `disk_utility.show_all_devices`       | Alle Geräte anzeigen                    | `com.apple.DiskUtility SidebarShowAllDevices`     | ✅            | neu    | ja       |

#### Ergänzungen (hier eintragen)
- safari pfad beim hovern von links anzeigen
- mail emails nach konversationen gruppieren

Beide Ergänzungen gibt es schon: `safari.show_status_bar` (Pfad beim Hovern) und `mail.threading` (nach Konversationen gruppieren).

#### Umsetzung
- Katalog mit allen `ja`-Settings (137) in `roles/settings/vars/catalog.yml`, Doku in der README generiert.
- **Nicht umgesetzt:** `menubar.items`. Seit macOS 26 steht die Sichtbarkeit der Menüleisten-Symbole in einem binären Blob von ControlCenter, nicht mehr in einzelnen Keys. Das Setting ist nicht sinnvoll setzbar.
- Umbenannt: `activity_monitor.show_all_processes` → `activity_monitor.show_processes` (Werte `all`, `mine`, `system`, …). Bei `trackpad.secondary_click` heißt der Wert „aus“ jetzt `disabled`, weil YAML `off` als `false` liest.
- Neue Backends:
  - `pmset` (Energie). Settings, die der Rechner nicht kennt (in der VM: `womp`, `lowpowermode`, `hibernatemode`), werden mit Hinweis übersprungen.
  - `nvram` (Startton).
  - `chflags` (`~/Library`, `/Volumes`).
  - `systemsetup` (Zeitzone, Remote Login).
  - Neues Modul `kinglouie.macos.dock_items` (Dock-Apps und Ordner ohne `dockutil`).
  - Neues Modul `kinglouie.macos.default_apps` (Standard-Apps ohne `duti`). `duti` bzw. `LSSetDefaultRoleHandlerForContentType` wirken auf macOS 27 nicht mehr. Das Modul schreibt die LaunchServices-Handler direkt und prüft das Ergebnis.
- **Test in der VM:** Alle 137 Beispielwerte des Katalogs werden ab Snapshot `Base` gesetzt. Danach meldet ein zweiter Lauf 0 changed, ebenso ein Lauf im Check-Mode. Das läuft jetzt automatisch in `tools/test.sh --vm`.
- Dabei gefunden und behoben:
  - Finder liest die Listendarstellung aus `ExtendedListViewSettingsV2` und überschreibt beim Start die anderen Keys.
  - Mehrere Dock-Neustarts direkt hintereinander verlieren Änderungen. Das Modul setzt jetzt beide Bereiche mit einem Neustart und prüft das Ergebnis.

#### Manuell prüfen (in der VM bzw. auf dem echten Mac)
Über SSH lässt sich nur prüfen, ob die Werte geschrieben werden und bleiben. Ob macOS sie auch **beachtet**, sehe ich nicht, weil `screencapture` über SSH blockiert ist. Bitte prüfen:

**A. Visuell in der VM, nach einem Lauf aller Beispielwerte:**
1. Lauf: `scripts/vm-reset.sh && ansible-playbook ~/dev/ansible-collection-macos/tests/integration/targets/settings/examples.yml`
2. Danach in der VM **ab- und wieder anmelden**. Manche Settings wirken erst danach, z. B. `appearance.style`, `keyboard.*` und `text.*`.

- [x] `appearance.liquid_glass` (neu, `NSGlassTintAmount`, 0.0 = klar, 1.0 = getönt, stufenlos): funktioniert. Laufende Apps übernehmen den Wert erst beim App-Start, nach dem Abmelden oder wenn die Systemeinstellungen den Fokus bekommen. Die Benachrichtigung, die das live auslöst, ist noch nicht gefunden. Das Verschieben des Reglers schaltet „Transparenz reduzieren“ aus.
- [x] `appearance.style`: `dark`, `light` und `auto` funktionieren in der VM, jeweils erst nach dem Ab- und Anmelden. Die Systemeinstellungen zeigen den richtigen Wert.
- [x] Dock: Apps, Abstand, Downloads-Stapel, automatisches Ausblenden und aktive Ecken funktionieren. Finder steht immer ganz links. Safari hatte ein Alias-Symbol, weil `/Applications/Safari.app` ein Symlink ist. Behoben: `dock_items` löst Links jetzt auf.
- [x] ~~`dock.hidden_apps_translucent`~~: **tot.** Kein Effekt mit `showhidden = true`, auch nicht nach Dock-Neustart und mit „Transparenz reduzieren“ aus. Aus dem Katalog entfernt.
- [x] `spaces.rearrange_by_recent_use`: funktioniert mit beiden Werten.
- [x] ~~`spaces.animation_duration`~~: **tot.** `expose-animation-duration` hat auch mit `1.5` keinen Effekt. Aus dem Katalog entfernt.
- [x] `appearance.reduce_motion`: funktioniert nach Ab- und Anmelden. Mission Control blendet dann über, statt die Fenster zu animieren.
- [x] Finder: alles wie erwartet.
- [x] `dock.scroll_to_open`: funktioniert.
- [x] Menüleiste: Uhr funktioniert in beiden Konfigurationen.
- [x] Bildschirmfotos: Schatten, Miniatur, Datum und PNG funktionieren. Für den Speicherort braucht macOS 27 die Keys `location-screenshot` und `location-screenrecording`, `location` allein wirkt nicht mehr. Behoben.
- [x] Sichern- und Drucken-Dialog öffnen erweitert.
- [x] Safari:
  - Statusleiste, volle URL und Favoritenleiste funktionieren.
  - Entwicklermenü: Safari 27 braucht zusätzlich `WebKitPreferences.developerExtrasEnabled` und `MobileDeviceRemoteXPCEnabled`, sonst setzt es `IncludeDevelopMenu` zurück. Den Haken in den Einstellungen liest Safari aus `com.apple.Safari.SandboxBroker ShowDevelopMenu`. Behoben, ein- und ausschalten getestet.
- [x] TextEdit: funktioniert. Ursache des ersten Fehlschlags: Der Container entsteht erst beim ersten Start der App, vorher landeten die Werte in `~/Library/Preferences`. Behoben: `macos_pref` erkennt Apps mit Sandbox an der Code-Signatur und schreibt auch ohne Container direkt in den Container-Pfad. macOS übernimmt den vorbereiteten Ordner beim ersten Start (getestet).
- [ ] Bildschirmschoner: Startzeit und Modul, erst mit deinen echten Werten in M6 prüfen (Fliqlo ist in der VM nicht installiert).
- [x] Standard-Apps: eine `.md`-Datei öffnet in TextEdit. TextEdit erzeugt reinen Text auch beim ersten Start nach frischem Snapshot.

**B. Nur auf dem echten Mac prüfbar** (die VM hat dafür keine Hardware):
- [ ] Mail (in der VM nicht testbar, kein Account): Ansicht nach Konversationen gruppiert (`mail.threading`). Adresse kopieren ergibt nur die Adresse ohne Namen (`mail.copy_addresses_with_name: false`).
- [ ] Trackpad: Tippen zum Klicken, Ziehen mit drei Fingern, Sekundärklick, Tempo, Force Click
- [ ] `menubar.battery_percentage`
- [ ] `power.wake_on_network`, `power.low_power_mode`, `power.hibernate_mode` (in der VM nicht vorhanden)
- [ ] `sound.startup_chime: false`: kein Ton beim Neustart
- [ ] `system.dsstore_on_usb: false`: auf einem USB-Stick entsteht keine `.DS_Store`
- [ ] `system.photos_open_on_device: false`: Fotos öffnet beim Anschließen des iPhones nicht
- [ ] `default_apps` mit `http:`/`https:` (Standardbrowser): macOS fragt nach, das Modul meldet einen Fehler, wenn du nicht bestätigst

**Warum gerade diese:** Laut Key-Abgleich mit den Binaries von macOS 27 sind diese Keys unsicher:
- `AddressesIncludeNameOnPasteboard`, `DSDontWriteUSBStores`, `expose-animation-duration` und `NSNavPanelExpandedStateForSaveMode2` wurden nicht gefunden.
- `PMPrintingExpandedStateForPrint(2)` steht nur in Preview/ColorSync.
- Kurze Keys lassen sich so nicht prüfen, weil Swift sie inline speichert: `mru-spaces`, `showhidden`, `scroll-to-open`, `disable-shadow`, `show-thumbnail`, `include-date`, `ShowSeconds`, `ShowDayOfWeek`, `disableHotPlug`.

Was nicht wirkt, trägst du hier ein. Ich entferne es dann aus dem Katalog oder suche den neuen Key.

#### Aufgaben
- [x] Spalte „In Role?“ ausfüllen (User)
- [x] Gewählte Settings in den Katalog aufnehmen, nötige Backends bauen, automatischer VM-Test aller Beispielwerte (inkl. Idempotenz)
- [x] Manuelle Prüfung in der VM (User), Rest: Bildschirmschoner in M6, Teil B auf dem echten Mac
- [x] Tote Settings entfernt (`dock.hidden_apps_translucent`, `spaces.animation_duration`), Safari-Entwicklermenü und Screenshot-Ort korrigiert

### M6 – Eigene Settings im Playbook
Hier geht es um deine Werte. Welche Settings es gibt, steht in M5 bzw. in der README der Role (Werte, Beispiele).

**So füllst du die Tabellen aus:**
- **Tabelle A:** Spalte **Behalten?** mit `ja` / `nein`. Für einen anderen Wert schreibst du ihn in die Spalte **Behalten?**.
- **Tabelle C:** Spalte **Wert**, nur wo du etwas setzen willst. Leer bedeutet: wird nicht gesetzt, macOS-Standard.
- Weitere Wünsche ohne passendes Setting unter „Ergänzungen M6“.

#### A. Alte Settings mit neuem Namen

| Behalten?                                                                                                                                                                               | #  | Alt (`vars/settings.yml`)                             | Alter Wert                                                                                                                                               | Neues Setting                       | Neuer Wert                                                                                                                                    | Hinweis                                                                                                                |
|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----|-------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------|-------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------|
| ja, aber wert abhängig von seriennummer wenn nicht matcht dann nicht setzen, die logik sollte teil vom playbook und nicht von der rolle sein                                            | 1  | `system.hostname.*`                                   | mh-mbp                                                                                                                                                   | `system.hostname`                   | `mh-mbp`                                                                                                                                      | setzt ComputerName, HostName und LocalHostName                                                                         |
| ja                                                                                                                                                                                      | 2  | `system.ui.interface_style`                           | Dark                                                                                                                                                     | `appearance.style`                  | `dark`                                                                                                                                        | wirkt nach Abmelden                                                                                                    |
| ja                                                                                                                                                                                      | 3  | `system.ui.expand_save_panel`                         | yes                                                                                                                                                      | `windows.expand_save_panel`         | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 4  | `system.ui.expand_print_panel`                        | yes                                                                                                                                                      | `windows.expand_print_panel`        | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 5  | `system.ui.titlebar_doubleclick_action`               | Minimize                                                                                                                                                 | `windows.titlebar_double_click`     | `minimize`                                                                                                                                    |                                                                                                                        |
| ja                                                                                                                                                                                      | 6  | `system.ui.enable_focus_ring`                         | no                                                                                                                                                       | `windows.focus_ring_animation`      | `false`                                                                                                                                       | alt: Animation des Fokusrings                                                                                          |
| ja                                                                                                                                                                                      | 7  | `system.ui.show_all_file_extensions`                  | yes                                                                                                                                                      | `finder.show_all_extensions`        | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 8  | `system.ui.enable_springloading_directories + _delay` | yes, 2                                                                                                                                                   | `windows.spring_loading`            | `{ enabled: true, delay: 2 }`                                                                                                                 | 2 s ist lang, Standard ca. 0.5                                                                                         |
| ja                                                                                                                                                                                      | 9  | `system.ui.window_resize_speed`                       | 0.001                                                                                                                                                    | `windows.resize_time`               | `0.001`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 10 | `system.ui.enable_opening_closing_window_animations`  | no                                                                                                                                                       | `windows.animations`                | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 11 | `system.screensaver.activation_delay`                 | 300                                                                                                                                                      | `screensaver.idle_time`             | `300`                                                                                                                                         | Sekunden                                                                                                               |
|                                                                                                                                                                                         | 12 | `system.screensaver.screensaver`                      | Fliqlo                                                                                                                                                   | `screensaver.module`                | `{ name: Fliqlo, path: ~/Library/Screen Savers/Fliqlo.saver }`                                                                                | Installation von Fliqlo ist ein Task im Playbook (M7)                                                                  |
| ja                                                                                                                                                                                      | 13 | `system.input.enable_auto_correct`                    | no                                                                                                                                                       | `text.auto_correct`                 | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 14 | `system.input.enable_smart_quotes`                    | no                                                                                                                                                       | `text.smart_quotes`                 | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 15 | `system.input.enable_smart_dashes`                    | no                                                                                                                                                       | `text.smart_dashes`                 | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 16 | `system.input.enable_automatic_capitalization`        | no                                                                                                                                                       | `text.auto_capitalize`              | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 17 | `system.input.enable_automatic_periods`               | no                                                                                                                                                       | `text.double_space_period`          | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 18 | `system.input.enable_continuous_spell_checking`       | no                                                                                                                                                       | `text.continuous_spell_checking`    | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 19 | `system.input.key_repeat_rate`                        | 2                                                                                                                                                        | `keyboard.key_repeat_rate`          | `2`                                                                                                                                           | kleiner = schneller                                                                                                    |
| ja                                                                                                                                                                                      | 20 | `system.input.initial_key_repeat_delay`               | 22                                                                                                                                                       | `keyboard.initial_key_repeat_delay` | `22`                                                                                                                                          |                                                                                                                        |
| ja                                                                                                                                                                                      | 21 | `system.input.enable_full_keyboard_access`            | yes                                                                                                                                                      | `keyboard.navigation`               | `true`                                                                                                                                        | Tab-Navigation in Dialogen                                                                                             |
| ja                                                                                                                                                                                      | 22 | `system.input.enable_press_and_hold`                  | no                                                                                                                                                       | `keyboard.press_and_hold`           | `false`                                                                                                                                       | Tastenwiederholung statt Akzent-Menü                                                                                   |
| ja                                                                                                                                                                                      | 23 | `system.security.enable_quarantine`                   | no                                                                                                                                                       | `system.quarantine`                 | `false`                                                                                                                                       | kein „aus dem Internet geladen“-Dialog                                                                                 |
| ja                                                                                                                                                                                      | 24 | `system.misc.save_application_state_on_quit`          | yes                                                                                                                                                      | `windows.restore_on_reopen`         | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 25 | `system.misc.disable_dsstore_on_network_shares`       | yes                                                                                                                                                      | `system.dsstore_on_network`         | `false`                                                                                                                                       | Logik umgedreht                                                                                                        |
| ja                                                                                                                                                                                      | 26 | `system.misc.disable_dsstore_on_usb_drives`           | yes                                                                                                                                                      | `system.dsstore_on_usb`             | `false`                                                                                                                                       | Logik umgedreht                                                                                                        |
| ja                                                                                                                                                                                      | 27 | `system.misc.save_new_docs_to_icloud`                 | no                                                                                                                                                       | `windows.save_to_icloud_by_default` | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 28 | `system.misc.enable_ssh`                              | yes                                                                                                                                                      | `system.remote_login`               | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 29 | `system.misc.enable_crash_reporter`                   | no                                                                                                                                                       | `system.crash_reporter_dialog`      | `none`                                                                                                                                        |                                                                                                                        |
|                                                                                                                                                                                         | 30 | `system.misc.enable_startup_sound`                    | no                                                                                                                                                       | `sound.startup_chime`               | `false`                                                                                                                                       |                                                                                                                        |
|                                                                                                                                                                                         | 31 | `system.misc.enable_hibernation`                      | no                                                                                                                                                       | `power.hibernate_mode`              | `0`                                                                                                                                           | ⚠️ Auf Apple Silicon ist 3 Standard. 0 heißt: bei leerem Akku gehen ungesicherte Daten verloren. Empfehlung: weglassen |
| ja, aber nur die Visual Studio code zuordnungen, da kannst du auch noch .ts, ,md, .jsonc hinzufügen                                                                                     | 32 | `system.default_applications`                         | IINA (avi, flv, mkv, mov, mp4, mpg), MacDown (md), VS Code (cfg, css, inc, js, json, php, scss, txt, yml)                                                | `default_apps.handlers`             | gleich, als Dict `{ mkv: com.colliderli.iina, … }`                                                                                            | Nutzt du MacDown noch? Fehlende Apps werden übersprungen                                                               |
| ja                                                                                                                                                                                      | 33 | `finder.new_window_target`                            | PfHm                                                                                                                                                     | `finder.new_window_target`          | `{ target: home }`                                                                                                                            |                                                                                                                        |
| ja                                                                                                                                                                                      | 34 | `finder.show_file_extensions_warning`                 | no                                                                                                                                                       | `finder.warn_on_extension_change`   | `false`                                                                                                                                       |                                                                                                                        |
|                                                                                                                                                                                         | 35 | `finder.warn_before_emptying_the_trash`               | no                                                                                                                                                       | `finder.warn_on_empty_trash`        | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 36 | `finder.show_all_files`                               | yes                                                                                                                                                      | `finder.show_all_files`             | `true`                                                                                                                                        | versteckte Dateien                                                                                                     |
| ja                                                                                                                                                                                      | 37 | `finder.keep_folders_on_top`                          | yes                                                                                                                                                      | `finder.folders_first`              | `{ windows: true }`                                                                                                                           | neu: auch `desktop` möglich                                                                                            |
|                                                                                                                                                                                         | 38 | `finder.show_full_path_in_titlebar`                   | yes                                                                                                                                                      | `finder.show_posix_path_in_title`   | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 39 | `finder.show_pathbar`                                 | yes                                                                                                                                                      | `finder.show_pathbar`               | `true`                                                                                                                                        |                                                                                                                        |
|                                                                                                                                                                                         | 40 | `finder.show_statusbar`                               | yes                                                                                                                                                      | `finder.show_statusbar`             | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 41 | `finder.enable_quit_menu_item`                        | yes                                                                                                                                                      | `finder.quit_menu_item`             | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 42 | `finder.default_view_style`                           | clmv                                                                                                                                                     | `finder.default_view_style`         | `column`                                                                                                                                      |                                                                                                                        |
| ja                                                                                                                                                                                      | 43 | `finder.show_*_on_desktop`                            | alle yes                                                                                                                                                 | `finder.desktop_icons`              | `{ hard_drives: true, external_drives: true, servers: true, removable_media: true }`                                                          |                                                                                                                        |
| ja                                                                                                                                                                                      | 44 | `finder.hide_user_library`                            | no                                                                                                                                                       | `finder.show_library_folder`        | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 45 | `finder.hide_system_volumes`                          | no                                                                                                                                                       | `finder.show_volumes_folder`        | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 46 | `finder.expand_infopane`                              | alle yes                                                                                                                                                 | `finder.info_panes_expanded`        | `{ general: true, more_info: true, name_extension: true, comments: true, open_with: true, preview: true, sharing_permissions: true }`         |                                                                                                                        |
| ja                                                                                                                                                                                      | 47 | `finder.iconview_*`                                   | grid, 60, 50, info yes, label bottom no, text 12, preview yes                                                                                            | `finder.icon_view`                  | `{ arrange_by: grid, grid_spacing: 60, icon_size: 50, show_item_info: true, label_on_bottom: false, text_size: 12, show_icon_preview: true }` | gilt für Schreibtisch und Finder-Fenster                                                                               |
| ja                                                                                                                                                                                      | 48 | `finder.disable_all_animations`                       | yes                                                                                                                                                      | `finder.animations`                 | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 49 | `dock.autohide`                                       | yes                                                                                                                                                      | `dock.autohide`                     | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 50 | `dock.tile_size`                                      | 50                                                                                                                                                       | `dock.tile_size`                    | `50`                                                                                                                                          |                                                                                                                        |
| ja                                                                                                                                                                                      | 51 | `dock.show_idicator_lights`                           | yes                                                                                                                                                      | `dock.show_indicators`              | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 52 | `dock.fade_in_time`                                   | 0                                                                                                                                                        | `dock.autohide_delay`               | `0`                                                                                                                                           | Dock erscheint ohne Verzögerung                                                                                        |
| ja                                                                                                                                                                                      | 53 | `dock.rearrange_spaces_by_last_use`                   | no                                                                                                                                                       | `spaces.rearrange_by_recent_use`    | `false`                                                                                                                                       |                                                                                                                        |
| ja, aber folgende werte: safari, mail, slack, whatsapp, telefon, nachrichten, spacer, kalender erinnerungen, notizen, musik, schau gerne hier auf dem host nach den korrekten app namen | 54 | `dock.apps + spacers`                                 | Reeder, Safari, Musik, ␣, Mail, Erinnerungen, Fantastical 2, Evernote, Franz, Nachrichten, ␣, iTerm, Tower, VS Code, Transmit, Parallels, Remote Desktop | `dock.apps`                         | Liste von Pfaden, `spacer` dazwischen                                                                                                         | Bitte neue Liste angeben. „Fantastical 2“ heißt heute „Fantastical“, „Microsoft Remote Desktop“ heißt „Windows App“    |
|                                                                                                                                                                                         | 55 | `safari.show_full_url_in_address_bar`                 | yes                                                                                                                                                      | `safari.show_full_url`              | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 56 | `safari.open_safe_files_automatically`                | no                                                                                                                                                       | `safari.open_safe_downloads`        | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 57 | `safari.enable_status_bar`                            | yes                                                                                                                                                      | `safari.show_status_bar`            | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 58 | `safari.enable_developer_menu`                        | yes                                                                                                                                                      | `safari.developer_features`         | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 59 | `safari.autofill_passwords`                           | no                                                                                                                                                       | `safari.autofill_passwords`         | `false`                                                                                                                                       |                                                                                                                        |
|                                                                                                                                                                                         | 60 | `safari.show_favorites_bar`                           | yes                                                                                                                                                      | `safari.show_favorites_bar`         | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 61 | `safari.search_with_word_start_only`                  | no                                                                                                                                                       | `safari.find_word_starts_only`      | `false`                                                                                                                                       |                                                                                                                        |
| ja                                                                                                                                                                                      | 62 | `mail.address_include_name_on_pasteboard`             | no                                                                                                                                                       | `mail.copy_addresses_with_name`     | `false`                                                                                                                                       | noch auf dem echten Mac zu prüfen                                                                                      |
| ja                                                                                                                                                                                      | 63 | `textedit.default_doc_plaintext`                      | yes                                                                                                                                                      | `textedit.plain_text`               | `true`                                                                                                                                        |                                                                                                                        |
| ja                                                                                                                                                                                      | 64 | `terminal.enable_secure_keyboard_entry`               | no                                                                                                                                                       | `terminal.secure_keyboard_entry`    | `false`                                                                                                                                       |                                                                                                                        |

#### B. Alte Settings, die wegfallen

| Alt                                              | Alter Wert | Grund                                                                                      |
|--------------------------------------------------|------------|--------------------------------------------------------------------------------------------|
| `system.ui.enable_subpixel_font_rendering`       | yes        | Gibt es seit macOS 10.14 nicht mehr. Nicht in der Role (M5: nein).                         |
| `system.ui.disable_dashboard`                    | yes        | Dashboard gibt es seit macOS 10.15 nicht mehr.                                             |
| `system.screensaver.ask_password + _delay`       | yes, 0     | Nicht per defaults setzbar (Sperrbildschirm-Einstellungen). Nicht in der Role (M5: nein).  |
| `system.input.enable_space_hotkeys`              | yes        | Nicht in der Role (M5: nein). Tastenkürzel für Spaces von Hand in den Systemeinstellungen. |
| `system.security.enable_gatekeeper`              | no         | Nicht in der Role (M5: nein). Lässt sich auf macOS 27 nicht mehr per Befehl abschalten.    |
| `system.misc.disable_disk_image_verification`    | yes        | Nicht in der Role (M5: nein).                                                              |
| `system.misc.disable_spotlight_network_indexing` | yes        | Nicht in der Role (M5: nein).                                                              |
| `system.misc.enable_sudden_motion_sensor`        | yes        | Gibt es mit SSDs nicht mehr. Nicht in der Role (M5: nein).                                 |
| `finder.enable_quicklook_text_selection`         | yes        | Wirkt seit Jahren nicht mehr. Nicht in der Role (M5: nein).                                |
| `dock.hidden_items_translucent`                  | yes        | Wirkt auf macOS 27 nicht mehr (M5 geprüft).                                                |
| `dock.apps_remove_undefined`                     | true       | Ist jetzt immer so: `dock.apps` ersetzt den Inhalt.                                        |
| `safari.disable_thumbnail_cache`                 | yes        | Nicht in der Role (M5: nein).                                                              |

Außerdem setzt das alte Playbook in `tasks/iterm2.yml` und `tasks/macvim.yml` App-Einstellungen per `osx_defaults`. Die räumen wir in M7 auf. Sie können dort über `macos_preferences` laufen.

#### C. Weitere Settings der Role (bisher nicht in deinem Playbook)
Beschreibung, erlaubte Werte und Beispiele stehen in `roles/settings/README.md` der Collection.

| Wert              | Setting                                   |
|-------------------|-------------------------------------------|
|                   | `appearance.accent_color`                 |
|                   | `appearance.highlight_color`              |
|                   | `appearance.sidebar_icon_size`            |
|                   | `appearance.show_scrollbars`              |
| yes               | `appearance.scrollbar_click_jumps`        |
| 50%               | `appearance.liquid_glass`                 |
|                   | `appearance.reduce_transparency`          |
|                   | `appearance.reduce_motion`                |
| no                | `windows.prefer_tabs`                     |
|                   | `windows.ask_to_keep_changes`             |
|                   | `windows.toolbar_title_hover_delay`       |
| no                | `desktop.click_wallpaper_reveals_desktop` |
| disable           | `desktop.stage_manager`                   |
| disable           | `desktop.tiling_drag_to_edge`             |
|                   | `desktop.tiling_option_key`               |
|                   | `desktop.tiled_window_margins`            |
|                   | `desktop.show_widgets`                    |
| no                | `desktop.show_items`                      |
| no                | `spaces.group_windows_by_app`             |
| yes               | `spaces.separate_per_display`             |
|                   | `spaces.switch_to_app_space`              |
|                   | `hot_corners.top_left`                    |
|                   | `hot_corners.top_right`                   |
|                   | `hot_corners.bottom_left`                 |
|                   | `hot_corners.bottom_right`                |
| no                | `dock.show_recents`                       |
| no                | `dock.magnification`                      |
|                   | `dock.magnification_size`                 |
| bottom            | `dock.position`                           |
|                   | `dock.minimize_effect`                    |
|                   | `dock.minimize_into_app`                  |
|                   | `dock.autohide_duration`                  |
|                   | `dock.launch_animation`                   |
|                   | `dock.scroll_to_open`                     |
|                   | `dock.only_running_apps`                  |
|                   | `dock.others`                             |
|                   | `finder.list_view`                        |
|                   | `finder.remove_old_trash_items`           |
| aktueller ordner  | `finder.search_scope`                     |
|                   | `finder.open_folders_in_tabs`             |
| no                | `finder.show_recent_tags`                 |
| no                | `finder.show_preview_pane`                |
|                   | `keyboard.fn_key_action`                  |
|                   | `keyboard.standard_function_keys`         |
|                   | `text.inline_predictions`                 |
|                   | `trackpad.tap_to_click`                   |
|                   | `trackpad.three_finger_drag`              |
|                   | `trackpad.secondary_click`                |
|                   | `trackpad.tracking_speed`                 |
|                   | `trackpad.force_click`                    |
|                   | `mouse.tracking_speed`                    |
| no                | `input.natural_scrolling`                 |
| Downloads         | `screenshots.location`                    |
|                   | `screenshots.format`                      |
|                   | `screenshots.window_shadow`               |
|                   | `screenshots.show_thumbnail`              |
|                   | `screenshots.include_date`                |
| yes               | `menubar.autohide`                        |
|                   | `menubar.clock`                           |
|                   | `menubar.battery_percentage`              |
|                   | `sound.ui_sounds`                         |
| yes               | `sound.volume_feedback`                   |
|                   | `power.display_sleep`                     |
|                   | `power.system_sleep`                      |
|                   | `power.wake_on_network`                   |
|                   | `power.power_nap`                         |
|                   | `power.low_power_mode`                    |
|                   | `system.timezone`                         |
|                   | `system.photos_open_on_device`            |
|                   | `system.time_machine_offer_new_disks`     |
| no                | `system.software_update`                  |
| disable threading | `mail.threading`                          |
| yes               | `textedit.encoding_utf8`                  |
| yes               | `activity_monitor.show_processes`         |
| yes               | `disk_utility.show_all_devices`           |

#### Ergänzungen M6 (hier eintragen)
-

#### Aufgaben
- [x] Liste der alten Playbook-Settings mit Werten (Basis: Katalog aus M5)
- [x] Auswahl und neue Wünsche (User)
- [x] `vars/macos.yml` von Grund auf neu aufbauen (nur gewünschte Settings). Leere Zeilen in Tabelle A = nicht gesetzt. Hostname per Seriennummer in `main.yml` (`macos_hostnames`), ohne Treffer wird nichts gesetzt
- [x] `main.yml`: alle anderen Rollen und Tasks auskommentieren, nur die macOS-Role aktiv
- [x] Vollständiger Lauf gegen VM-Snapshot `Base`, danach Idempotenz-Lauf (0 changed), Check-Modus 0 changed, Hostname-Zweig mit VM-Seriennummer geprüft
- [ ] Bildschirmschoner (Fliqlo): in Tabelle A nicht gewählt, mit der Fliqlo-Installation nach M7 verschoben
- [x] Echter Lauf auf dem Host (mh-macstudio), Kontrolllauf im Check-Modus: 0 changed
- [ ] Seriennummer des MacBook Pro für `mh-mbp` in `vars/macos.yml` eintragen
- [x] `docs/manuelle-schritte.md` angelegt (SSH von Hand, sudo, Abmelden, Mitteilungen). Die alte Liste „Things that still need to be done manually“ in der README wird in M7/M8 überprüft und übernommen

### M7 – Playbook-Tasks aufräumen
Aufbau (vereinbart):
- **Role `geerlingguy.mac.homebrew`** (Collection `geerlingguy.mac`) installiert Homebrew und die **Basisliste** aus `vars/homebrew.yml`.
  `homebrew_use_brewfile: false`, `homebrew_upgrade_all_packages: false` (Upgrades später über das Wrapper-Skript, M8).
- **Eigenes Task-File pro Tool mit Konfiguration** (`tasks/zsh.yml`, `tasks/iterm2.yml`, …): installiert selbst
  (`community.general.homebrew`/`homebrew_cask`) und konfiguriert danach. Eigener Tag pro Tool.
- App-Store-Apps über die Role `geerlingguy.mac.mas`.

**So füllst du die Tabellen aus:** Spalte **Behalten?** mit `ja` / `nein`. „Vorschlag“: `Basis` = Basisliste,
`Task: x` = eigenes Task-File `tasks/x.yml`, `weg` = weglassen, `?` = keine Empfehlung von mir.
„Hier installiert“ = auf diesem Mac (mh-macstudio) installiert. Fehlende Pakete unter „Ergänzungen M7“.

#### A. Taps

| Behalten? | Paket                                          | Hier installiert | Vorschlag        | Hinweis                                                                                                                |
|-----------|------------------------------------------------|------------------|------------------|------------------------------------------------------------------------------------------------------------------------|
|           | `homebrew/core, homebrew/services, caskroom/*` |                  | weg              | gibt es nicht mehr als eigene Taps (in Homebrew enthalten)                                                             |
|           | `koekeishiya/formulae`                         |                  | ?                | yabai/skhd. Hier ist stattdessen `skhd-zig` (Cask) installiert, yabai gar nicht, `.yabairc` liegt aber in den Dotfiles |
|           | `felixkratz/formulae`                          | ja               | Task: sketchybar | sketchybar                                                                                                             |
|           | `ddev/ddev`                                    | ja               | Basis            | ddev                                                                                                                   |
|           | `jackielii/tap`                                | ja               | ?                | Tap ohne installiertes Paket daraus (evtl. `skhd-zig`)                                                                 |

#### B. Formulae, die hier installiert sind

| Behalten?                                                                   | Paket                            | Hier installiert | Vorschlag        | Hinweis                                               |
|-----------------------------------------------------------------------------|----------------------------------|------------------|------------------|-------------------------------------------------------|
| ja                                                                          | `zsh`                            | ja               | Task: zsh        | als Login-Shell setzen                                |
| ja                                                                          | `antidote`                       | ja               | Task: zsh        | zsh-Plugins, wird von `.zshrc` geladen                |
|                                                                             | `yadm`                           |                  | Task: dotfiles   | schon umgesetzt                                       |
| ja                                                                          | `fzf`                            | ja               | Task: zsh        | von `.zshrc` genutzt?                                 |
| ja                                                                          | `git`                            | ja               | Basis            |                                                       |
| ja                                                                          | `gh`                             | ja               | Basis            | GitHub CLI, ersetzt `hub`                             |
| ja                                                                          | `ripgrep`                        | ja               | Basis            | ersetzt `ack`/`the_silver_searcher`                   |
| ja                                                                          | `rsync`                          | ja               | Basis            |                                                       |
| ja, task node                                                               | `nvm`                            | ja               | Basis            | Node-Versionen; braucht Eintrag in `.zshrc`           |
| ja, task node                                                               | `pnpm`                           | ja               | Basis            |                                                       |
| ja, task node                                                               | `yarn`                           | ja               | Basis            |                                                       |
| ja, task node                                                               | `bun`                            | ja               | Basis            |                                                       |
| ja                                                                          | `ansible`                        | ja               | Basis            | braucht das Playbook selbst, kommt über install.sh/M8 |
|                                                                             | `ansible-lint`                   | ja               | Basis            |                                                       |
| ja, ggf task wegen notwenidgem     - mkcert -install befehl, vorher prüfen  | `ddev/ddev/ddev`                 | ja               | Basis            |                                                       |
| ja, task wm zusammen mit skhd.zig und manuellem yabai install via git clone | `felixkratz/formulae/sketchybar` | ja               | Task: sketchybar | Dienst starten, Config aus den Dotfiles               |
|                                                                             | `mas`                            |                  | Task: mas        | für die App-Store-Apps (Role geerlingguy.mac.mas)     |

#### C. Formulae aus der alten Liste (`vars/packages_apps.yml`)

| Behalten? | Paket                        | Hier installiert | Vorschlag | Hinweis                                               |
|-----------|------------------------------|------------------|-----------|-------------------------------------------------------|
| ja        | `coreutils`                  |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `binutils`                   |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `diffutils`                  |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `ed`                         |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `findutils`                  |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gawk`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gnu-indent`                 |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `gnu-sed`                    |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gnu-tar`                    |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gnu-which`                  |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gnutls`                     |                  | weg       | GNU-Tools/Updates von 2018                            |
| ja        | `grep`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `gzip`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `screen`                     |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `watch`                      |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `wdiff`                      |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `wget`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `bash`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `emacs`                      |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `gdb`                        |                  | weg       | läuft auf Apple Silicon nicht                         |
|           | `gpatch`                     |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `less`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `m4`                         |                  | weg       | GNU-Tools/Updates von 2018                            |
| ja        | `make`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `nano`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
| ja        | `curl`                       |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `file-formula`               |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `openssh`                    |                  | ?         | GNU-Tools/Updates von 2018                            |
|           | `perl`                       |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `python`                     |                  | ?         | Python 3 von Homebrew; macOS hat python3 über die CLT |
|           | `svn`                        |                  | weg       | Subversion                                            |
|           | `unzip`                      |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `autoconf`                   |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `gettext`                    |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `gpg`                        |                  | ?         | GnuPG, z. B. für signierte Commits                    |
|           | `readline`                   |                  | weg       | GNU-Tools/Updates von 2018                            |
|           | `antigen`                    |                  | weg       | durch `antidote` ersetzt                              |
| ja        | `htop`                       |                  | Basis     |                                                       |
|           | `git-standup`                |                  | ?         |                                                       |
|           | `httpie`                     |                  | ?         |                                                       |
|           | `iperf`                      |                  | ?         |                                                       |
|           | `lynx`                       |                  | weg       |                                                       |
|           | `nmap`                       |                  | ?         |                                                       |
|           | `neofetch`                   |                  | weg       | nicht mehr in Homebrew, Nachfolger `fastfetch`        |
|           | `openssl`                    |                  | weg       | kommt als Abhängigkeit                                |
|           | `p7zip`                      |                  | ?         | heute `sevenzip`                                      |
|           | `pigz`                       |                  | ?         |                                                       |
|           | `pv`                         |                  | ?         |                                                       |
|           | `wrk`                        |                  | ?         |                                                       |
|           | `zopfli`                     |                  | ?         |                                                       |
|           | `ack`                        |                  | weg       | `ripgrep` ist installiert                             |
|           | `tmux`                       |                  | ?         |                                                       |
|           | `reattach-to-user-namespace` |                  | weg       | seit tmux 2.6 nicht mehr nötig                        |
|           | `the_silver_searcher`        |                  | weg       | `ripgrep` ist installiert                             |
|           | `terminal-notifier`          |                  | ?         |                                                       |
|           | `lua`                        |                  | ?         |                                                       |
|           | `node`                       |                  | ?         | hier über `nvm`                                       |
| ja        | `go`                         |                  | ?         |                                                       |
| ja        | `php`                        |                  | ?         | ddev bringt PHP im Container mit                      |
|           | `python@2`                   |                  | weg       | nicht mehr in Homebrew                                |
|           | `ruby`                       |                  | ?         |                                                       |
|           | `elm`                        |                  | ?         |                                                       |
|           | `r`                          |                  | ?         |                                                       |
|           | `postgresql`                 |                  | ?         | heute versioniert, z. B. `postgresql@17`              |
|           | `luajit`                     |                  | weg       | war für vim                                           |
|           | `yabai`                      |                  | ?         | braucht Tap koekeishiya, siehe Taps                   |
|           | `exa`                        |                  | weg       | nicht mehr in Homebrew, Nachfolger `eza`              |
|           | `fasd`                       |                  | weg       | nicht mehr in Homebrew, Nachfolger `zoxide`           |
|           | `skhd`                       |                  | ?         | hier als Cask `skhd-zig` installiert                  |
|           | `massren`                    |                  | weg       |                                                       |
|           | `mosh`                       |                  | ?         |                                                       |
|           | `rename`                     |                  | ?         |                                                       |
|           | `ssh-copy-id`                |                  | ?         |                                                       |
| ja        | `tree`                       |                  | Basis     |                                                       |
|           | `vim`                        |                  | ?         | macOS hat vim                                         |
|           | `neovim`                     |                  | ?         |                                                       |
|           | `doxygen`                    |                  | weg       |                                                       |
|           | `hub`                        |                  | weg       | `gh` ist installiert                                  |
|           | `sqlite`                     |                  | ?         |                                                       |
|           | `mcrypt`                     |                  | weg       | nicht mehr in Homebrew                                |
|           | `cppcheck`                   |                  | weg       |                                                       |
|           | `composer`                   |                  | ?         | ddev bringt Composer mit                              |
|           | `bash-completion2`           |                  | weg       | heute `bash-completion@2`, nur für bash               |
|           | `cap-completion`             |                  | weg       | nicht mehr in Homebrew                                |
|           | `open-completion`            |                  | weg       |                                                       |
|           | `vagrant-completion`         |                  | weg       | nicht mehr in Homebrew                                |
|           | `wpcli-completion`           |                  | weg       | nicht mehr in Homebrew                                |
|           | `exiv2`                      |                  | ?         |                                                       |
|           | `gifsicle`                   |                  | ?         |                                                       |
|           | `imagemagick`                |                  | ?         | `with-webp` gibt es nicht mehr, WebP ist eingebaut    |
|           | `mozjpeg`                    |                  | ?         |                                                       |
|           | `optipng`                    |                  | ?         |                                                       |
|           | `pngcheck`                   |                  | ?         |                                                       |
|           | `webp`                       |                  | ?         |                                                       |

#### D. Casks, die hier installiert sind

| Behalten?                                                                         | Paket                       | Hier installiert | Vorschlag         | Hinweis                                                     |
|-----------------------------------------------------------------------------------|-----------------------------|------------------|-------------------|-------------------------------------------------------------|
| ja, eigener task                                                                  | `iterm2`                    | ja               | Task: iterm2      | Einstellungen (Ordner für Prefs)                            |
|                                                                                   | `visual-studio-code`        | ja               | Basis             |                                                             |
| ja                                                                                | `1password`                 | ja               | Basis             |                                                             |
| ja                                                                                | `1password-cli`             | ja               | Basis             |                                                             |
|                                                                                   | `claude`                    | ja               | Basis             |                                                             |
| ja, kann man programmeinstellungen in dotfile speichern oder wo könnte das gehen? | `claude-code`               | ja               | Basis             |                                                             |
| ja                                                                                | `google-chrome`             | ja               | Basis             |                                                             |
| ja                                                                                | `slack`                     | ja               | Basis             |                                                             |
| ja                                                                                | `whatsapp`                  | ja               | Basis             |                                                             |
| ja                                                                                | `windows-app`               | ja               | Basis             | ersetzt Microsoft Remote Desktop                            |
| ja                                                                                | `orbstack`                  | ja               | Basis             | Docker-Ersatz                                               |
| ja                                                                                | `utm`                       | ja               | Basis             |                                                             |
| ja                                                                                | `figma`                     | ja               | Basis             |                                                             |
| ja                                                                                | `blender`                   | ja               | Basis             |                                                             |
| ja                                                                                | `transmit`                  | ja               | Basis             |                                                             |
| ja                                                                                | `microsoft-word`            | ja               | Basis             |                                                             |
| ja                                                                                | `microsoft-excel`           | ja               | Basis             |                                                             |
| ja                                                                                | `microsoft-teams`           | ja               | Basis             |                                                             |
| ja                                                                                | `onedrive`                  | ja               | Basis             |                                                             |
| ja, kann man das per task aktivieren?                                             | `eurkey-next`               | ja               | ?                 | Tastaturlayout, danach evtl. von Hand aktivieren            |
| ja, task wm                                                                       | `skhd-zig`                  | ja               | Task: skhd        | Bedienungshilfen-Freigabe von Hand, Config aus den Dotfiles |
| ja                                                                                | `font-fira-code-nerd-font`  | ja               | Basis             |                                                             |
| ja                                                                                | `font-fira-mono-nerd-font`  | ja               | Basis             |                                                             |
|                                                                                   | `font-geist-mono-nerd-font` | ja               | Basis             |                                                             |
|                                                                                   | `fliqlo`                    |                  | Task: screensaver | statt der Datei unter `files/`, aus M6 verschoben           |

#### E. Casks aus der alten Liste

| Behalten? | Paket                                                                               | Hier installiert | Vorschlag | Hinweis                                                                                              |
|-----------|-------------------------------------------------------------------------------------|------------------|-----------|------------------------------------------------------------------------------------------------------|
|           | `alfred`                                                                            |                  | ?         |                                                                                                      |
|           | `clipy`                                                                             |                  | ?         |                                                                                                      |
|           | `dash`                                                                              |                  | ?         |                                                                                                      |
|           | `deluge`                                                                            |                  | weg       | in Homebrew deaktiviert                                                                              |
|           | `docker`                                                                            |                  | weg       | `orbstack` ist installiert                                                                           |
|           | `evernote`                                                                          |                  | ?         |                                                                                                      |
|           | `firefox-nightly`                                                                   |                  | ?         | heute `firefox@nightly`                                                                              |
|           | `hyper`                                                                             |                  | weg       | eingestellt                                                                                          |
|           | `iina`                                                                              |                  | ?         | war Standard-App für Videos (M6: nicht übernommen)                                                   |
|           | `java`                                                                              |                  | weg       | heute `temurin`                                                                                      |
|           | `macdown`                                                                           |                  | weg       | in Homebrew deaktiviert                                                                              |
|           | `mailbutler`                                                                        |                  | ?         |                                                                                                      |
|           | `plexamp`                                                                           |                  | ?         |                                                                                                      |
|           | `plex-media-player`                                                                 |                  | weg       | heute `plex`                                                                                         |
|           | `franz`                                                                             |                  | weg       | Nachfolger `ferdium`                                                                                 |
|           | `syncthing`                                                                         |                  | ?         | heute `syncthing-app`                                                                                |
|           | `sequel-pro`                                                                        |                  | weg       | eingestellt, Nachfolger `sequel-ace`                                                                 |
|           | `spotify`                                                                           |                  | ?         |                                                                                                      |
|           | `skype`                                                                             |                  | weg       | eingestellt                                                                                          |
|           | `vagrant`                                                                           |                  | ?         |                                                                                                      |
|           | `vimr`                                                                              |                  | ?         |                                                                                                      |
|           | `font-fira-code, font-roboto*, *-for-powerline, font-awesome-terminal-fonts`        |                  | weg       | durch die Nerd Fonts oben ersetzt                                                                    |
|           | `font-meslo-nerd-font, font-hack-nerd-font, font-firacode-nerd-font(-mono)`         |                  | weg       | teils umbenannt (`font-meslo-lg-nerd-font`), `font-fira-code-nerd-font` ist installiert              |
|           | `qlcolorcode, qlstephen, quicklook-json, quicklook-csv, qlimagesize, webpquicklook` |                  | weg       | in Homebrew deaktiviert oder entfernt, alte Quick-Look-Plugins laufen auf aktuellem macOS nicht mehr |
|           | `qlmarkdown`                                                                        |                  | ?         | gibt es noch (als App mit Quick-Look-Erweiterung)                                                    |

#### F. App Store (mas)

| Behalten? | App                  | Hier installiert            | Hinweis                                                         |
|-----------|----------------------|-----------------------------|-----------------------------------------------------------------|
|           | Keynote              | ja (Keynote Creator Studio) |                                                                 |
|           | Numbers              | ja (Numbers Creator Studio) |                                                                 |
|           | Pages                | ja (Pages Creator Studio)   |                                                                 |
|       ja    | 1Password for Safari | ja                          |                                                                 |
|      ja     | uBlock Origin Lite   | ja                          |                                                                 |
|           | GarageBand           | ja                          |                                                                 |
|           | iMovie               | ja                          |                                                                 |
|           | Xcode                |                             | groß (über 10 GB); fürs Playbook reichen die Command Line Tools |
|           | Reeder               |                             |                                                                 |
|           | RemoteWakeUp         |                             |                                                                 |
|           | MSRemoteDesktop      |                             | weg: ersetzt durch `windows-app` (Cask)                         |

#### G. Alte Task-Files

| Behalten? | Task-File            | Inhalt                                          | Vorschlag                                                                           |
|-----------|----------------------|-------------------------------------------------|-------------------------------------------------------------------------------------|
|     ja      | `shell.yml`          | zsh installieren, in `/etc/shells`, Login-Shell | → `zsh.yml`: zsh + antidote + fzf, Pfad `/opt/homebrew/bin/zsh` (alt: `/usr/local`) |
|     ja      | `iterm2.yml`         | Updates, Prefs-Ordner, Secure Input aus         | → installiert `iterm2` und setzt die Werte über `macos_pref`                        |
|      ja     | `dotfiles.yml`       | yadm                                            | erledigt                                                                            |
|      dem vorschlag folge ich     | `services.yml`       | `brew services start` skhd, yabai               | → in die Tool-Tasks (`sketchybar.yml`, `skhd.yml`)                                  |
|           | `screensaver.yml`    | Fliqlo-Einstellungen kopieren                   | → Cask `fliqlo` + `screensaver.module` aus M6                                       |
|           | `extra-packages.yml` | composer, npm, pip, gem global                  | weg, die Paketlisten sind von 2018                                                  |
|           | `kitty.yml`          | Symlink kitty.conf                              | weg, kitty ist nicht installiert                                                    |
|           | `macvim.yml`         | MacVim-Fix                                      | weg, MacVim ist nicht installiert                                                   |
|     ja, aber komplett frisch machen      | `vim.yml`            | nvim-Symlink, dein-Plugins                      | ?                                                                                   |
|           | `vimr.yml`           | VimR-Plist-Symlink                              | weg                                                                                 |
|           | `sublime-text.yml`   | Package Control, Config-Symlinks                | weg, Sublime ist nicht installiert                                                  |

#### Ergänzungen M7 (hier eintragen)
-

#### Aufgaben
- [x] Dotfiles: yadm 3 (Repo unter `~/.local/share/yadm/repo.git`), `--no-bootstrap`, Variable in `vars/config.yml`. In der VM getestet: Erstlauf, Idempotenz, vorhandene `.zshrc` wird ersetzt
- [x] `requirements.yml`: Collection `geerlingguy.mac` statt der Einzel-Roles
- [x] Tabellen A–G (Basis: alte Listen und was auf diesem Mac installiert ist)
- [x] Auswahl (User). Leere Zeilen = nicht übernehmen
- [x] `vars/homebrew.yml` (Basisliste + App Store), Tasks `homebrew` (Role + `.zprofile`-Block), `zsh`, `node`, `iterm2` (Thema Minimal, Standardprofil; das Dynamic Profile Dracula mit FiraCode Nerd Font Mono und Ligaturen liegt in den Dotfiles), `vscode` (Cask + Extensions); alte Task-Files und `files/Fliqlo` gelöscht
- [x] `main.yml`: alles als Tasks in fester Reihenfolge (erst installieren, dann macOS-Einstellungen), sonst fehlt VS Code für die Standard-Apps
- [x] VM ab `Base` mit kleiner Paketauswahl (tree, Schrift, windows-app als `.pkg`-Cask): 0 Fehler, zweiter Lauf 0 changed
- [x] `.zprofile`: nicht in den Dotfiles, jeder Task schreibt seinen eigenen Block (`blockinfile`). nvm steht in der `.zshrc` (Dotfiles)
- [x] Dotfiles-Änderungen per yadm committet und gepusht (a23d494): nvm in `.zshrc`, VS Code `settings.json` (Dracula, Ligaturen) + `keybindings.json`, `~/.claude/settings.json`, iTerm2 Dynamic Profile Dracula
- [x] Task Window-Manager: sketchybar (Tap felixkratz), skhd-zig (Tap jackielii), yabai aus `kinglouie/yabai` bauen und mit eigenem Zertifikat `yabai-cert` signieren (Freigabe bleibt bei neuen Builds), Dienste starten, sudoers für `--load-sa`, Boot-Argument; SIP und Bedienungshilfen in `docs/manuelle-schritte.md`
- [x] Neue Test-VM „playbook testing“ (Benutzer `user`, `playbook-testing.local`), IPSW gesichert unter `~/VMs/`. Snapshots nur mit Platten: `Base-SIP` (SIP teilweise aus), `WM` (plus Homebrew und Dotfiles). SIP steckt zum Teil im NVRAM, das UTM nicht mit sichert: nach einer SIP-Änderung booten ältere Snapshots nicht mehr
- [x] Window-Manager in der VM mit Freigaben (Bedienungshilfen, Bildschirmaufnahme) geprüft: Scripting Addition (Spaces, Fenster verschieben), Freigabe übersteht neuen Build, sketchybar mit Nerd Font. Automatische Anmeldung in den Snapshots (`/etc/kcpassword`, `sysadminctl` schreibt es unter macOS 27 nicht)
- [x] ddev: eigener Task (Tap mit `trust: true`, `mkcert -install` für die NSS-Stores). Die CA im System-Schlüsselbund braucht einen Dialog, auch mit sudo: über SSH nur ein Hinweis, siehe `docs/manuelle-schritte.md`
- [x] EurKEY Next direkt aktivieren: Modul `kinglouie.macos.input_sources` (TIS-API, ohne Abmelden), Setting `keyboard.input_sources`
- [x] neovim mit kickstart.nvim: Konfiguration in den Dotfiles (`~/.config/nvim`, per yadm gestaged, Review und Push durch User), Task `neovim` (neovim, fd, tree-sitter-cli, Plugins beim ersten Mal headless laden)
- [x] VM ab `Base` mit ddev, EurKEY und neovim: 0 Fehler, zweiter Lauf 0 changed
- [x] Casks mit sudo (`.pkg`-Installer) auf dem Host geprüft (zoom). `-K` reicht nicht (setzt `ansible_become_password` nicht, die Homebrew-Role braucht die Variable): `main.yml` fragt das Passwort jetzt per `vars_prompt` ab
- [x] `vars/packages_apps.yml` und `tasks/vim.yml` gelöscht (neovim kommt neu mit kickstart.nvim)
- [x] `vars/settings.yml` gelöscht (alles in `vars/macos.yml`, `vars/config.yml` und den Tasks)
- [ ] README neu schreiben

### M8 – Wrapper-Skript im `$PATH`
- [ ] Installiert fehlende Abhängigkeiten (CLT, Homebrew, Ansible, Collections/Rollen)
- [ ] Startet das Playbook: Dry Run (`--check --diff`), vollständiger Lauf, Auswahl per Tags, Ziel (lokal/VM)
- [ ] Optional: VM-Reset (`utmctl snapshot restore`) als Unterbefehl für die Entwicklung
- [ ] Ersetzt `install.sh`

---

## Offene Fragen
1. Die alte Role ist evtl. noch auf Ansible Galaxy veröffentlicht (Badge in der alten README). Soll sie dort als deprecated markiert bzw. gelöscht werden? Das geht nur manuell über galaxy.ansible.com.

## Log
- 2026-12-04: Bestandsaufnahme, Projektdatei neu strukturiert.
- 2026-12-04: Entscheidungen E1 bis E6 getroffen. VM per SSH erreichbar (macOS 27.2.1, Snapshot `Base`). In der VM fehlen die CLT, `sudo` braucht ein Passwort.
- 2026-12-04: Ansible per brew installiert. PR #35683 gelesen, daraus E5 abgeleitet: CF-API direkt, aber per ctypes statt PyObjC. E7 und E8 entschieden.
- 2026-12-04: CLT in der VM verifiziert, `ansible -m ping` gegen `mh-vm.local` erfolgreich. Der Hostname der VM ist aktuell `localhost`, wird später über die Role gesetzt.
- 2026-12-04: sudo NOPASSWD und Festplattenvollzugriff in der VM verifiziert, VM bereit für neuen Snapshot `Base`.
- 2026-12-04: **M1 abgeschlossen.** Inventories, `ansible.cfg` und `scripts/vm-reset.sh` angelegt und getestet. Hinweis: Das brew-Ansible gibt beim Start eine `CryptographyDeprecationWarning` (DSA) aus. Das ist harmlos und kommt aus dem Homebrew-Paket.
- 2026-12-04: **M2 abgeschlossen.** `macos_pref` mit ctypes neu geschrieben, Collection lokal angelegt (M3 teilweise). Alle Unit-, Integrations- und Sanity-Tests grün.
- 2026-12-04: **M3 abgeschlossen.** Collection öffentlich auf GitHub, Role mit Historie als `kinglouie.macos.settings` übernommen, altes Role-Repo archiviert.
- 2026-12-04: M4-Entwurf entschieden: Katalog-Ansatz, Präfix `macos_`, ein einheitlicher `macos_settings`-Baum für alle Backends, `macos_preferences` als Hintertür.
- 2026-12-04: **M4 (Technik) abgeschlossen.** Filter `settings_plan`, Katalog mit 12 Start-Einträgen, Backend scutil, generierte Doku, `tools/test.sh`. Alle Tests grün (Unit, Lint, Sanity, VM-Integration).
- 2026-12-04: **M5 umgesetzt** (bis auf die manuelle Prüfung). 137 Settings im Katalog, `menubar.items` entfällt. Neue Backends pmset, nvram, chflags und systemsetup, neue Module `dock_items` und `default_apps`. Alle Tests grün, inkl. VM-Lauf aller Beispielwerte mit Idempotenz und Check-Mode.
- 2026-12-04: Manuelle Prüfung: `dock.hidden_apps_translucent` (`showhidden`) wirkt auf macOS 27 nicht mehr, aus dem Katalog entfernt.
- 2026-12-04: Neues Setting `appearance.liquid_glass` (`NSGlassTintAmount`). Der Reset von `reduceTransparency` um 11:44 kam vom Verschieben des Liquid-Glass-Reglers, nicht von der Role.
- 2026-12-04: Manuelle Prüfung: `spaces.animation_duration` (`expose-animation-duration`) wirkt auf macOS 27 nicht mehr, entfernt. Dock, Finder, Spaces-Reihenfolge, Erscheinungsbild und Bewegung reduzieren bestätigt.
- 2026-12-04: Manuelle Prüfung: Speicherort der Bildschirmfotos und Safari-Entwicklermenü auf macOS-27-Keys korrigiert. Settings von Apps mit Sandbox wirken jetzt auch vor deren erstem Start. Mail-Prüfung auf den Host verschoben.
- 2026-12-04: **M5 abgeschlossen** (VM). Offen bleiben die Prüfungen auf dem echten Mac (Teil B) und der Bildschirmschoner in M6.
- 2026-12-04: Erster echter Lauf auf dem Host: `default_apps` hat für `.inc`/`.jsonc` Handler mit `dyn.*`-Typ geschrieben, dadurch ist `lsd` in einer Endlosrekursion abgestürzt (in der VM nachgestellt). Einträge auf dem Host entfernt (Backup im Scratchpad), Modul schreibt unbekannte Endungen jetzt als Endung (`LSHandlerContentTag`). SSH braucht Festplattenvollzugriff, deshalb von Hand (`docs/manuelle-schritte.md`).