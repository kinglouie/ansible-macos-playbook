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

| # | Thema | Entscheidung | Status |
|---|-------|--------------|--------|
| E1 | Verteilung von Modul + Role | Eine **Ansible Collection `kinglouie.macos`** (neues Repo) mit `plugins/modules/macos_pref.py` und der Role darin. Das Playbook bindet sie über `requirements.yml` (`type: git`, gepinnte Version) ein. Das alte Repo `ansible-role-macos` wird danach mit einem Hinweis und Link auf die Collection archiviert. | ✅ entschieden |
| E2 | Lokale Entwicklung Playbook + Collection | **Kein Git-Submodule.** Das Collection-Repo liegt unter `~/dev/`, das Playbook nutzt es über `collections_path` in der `ansible.cfg` und einen Symlink. Für Produktion wird per `ansible-galaxy` aus Git installiert. | ✅ entschieden |
| E3 | Testen | Ansible läuft auf dem Host, Ziel ist die UTM-VM per SSH (`mh@mh-vm.local`). Vor jedem Testlauf wird ein UTM-Snapshot per `utmctl snapshot restore` wiederhergestellt. | ✅ entschieden |
| E4 | Role-Design | Nur die Settings schreiben, die der User **explizit** definiert. Keine Merges mit `*_defaults` mehr. Dokumentation und Validierung über `meta/argument_specs.yml` und die README. | ✅ entschieden |
| E5 | Backend für Preferences | `macos_pref` bleibt beim ursprünglichen Ansatz aus [PR #35683](https://github.com/ansible/ansible/pull/35683): **direkter Zugriff auf die Core-Foundation-Preferences-API** (über cfprefsd wie native Apps, verschachtelte Dicts/Arrays, `state: replace\|merge\|absent`, `user`/`host`). Neu: **ctypes statt PyObjC**, siehe M2. Damit fallen alle Abhängigkeiten außer der Python-Standardbibliothek weg. Die Role nutzt nur noch `macos_pref`. | ✅ entschieden, Machbarkeit in M2 |
| E6 | Ansible auf dem Host | Installation per `brew install ansible` (installiert: ansible 15.1.0 / ansible-core 2.22.1) | ✅ erledigt |
| E7 | sudo in der VM | `NOPASSWD` per `/etc/sudoers.d/mh`, **nur in der VM** | ✅ entschieden |
| E8 | Collection-Repo | `kinglouie/ansible-collection-macos` (öffentlich), Collection-Name `kinglouie.macos`, Modulname bleibt `macos_pref`, Role heißt `kinglouie.macos.settings` | ✅ entschieden |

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
- [ ] Weitere Backends nach Bedarf aus M5: pmset, chflags, duti, dock_apps, …

### M5 – Settings-Auswahl und Audit für macOS 27 (zusammen mit M6)
Vorgehen: Du trägst in der Spalte **Entscheidung** `ja` / `nein` ein (gern mit Wunschwert), ergänzt fehlende Settings
unten bei „Wünsche“. Danach prüfe ich jede gewählte Einstellung in der VM (Key vorhanden? Wirkung? Neustart nötig?),
trage sie in den Katalog ein und setze sie in `vars/macos.yml`.

Legende Einschätzung: ✅ funktioniert sehr wahrscheinlich noch · ❓ unklar, muss geprüft werden · ❌ sehr wahrscheinlich tot/ohne Wirkung · ✔︎ schon im Katalog
(Einschätzung nach Wissensstand bis ca. macOS 26, für macOS 27 wird alles in der VM verifiziert.)

#### Oberfläche (`system.ui`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 1 | interface_style | `-g AppleInterfaceStyle` | Dark | ✅ | „Automatisch“ = `AppleInterfaceStyleSwitchesAutomatically`. Wirkt evtl. erst nach Ab-/Anmelden | |
| 2 | expand_save_panel | `-g NSNavPanelExpandedStateForSaveMode(2)` | ja | ✅ | | |
| 3 | expand_print_panel | `-g PMPrintingExpandedStateForPrint(2)` | ja | ✅ | | |
| 4 | titlebar_doubleclick_action | `-g AppleActionOnDoubleClick` | Minimize | ✅ | Werte haben sich geändert (Maximize/Fill/Minimize/None), prüfen | |
| 5 | show_all_file_extensions | `-g AppleShowAllExtensions` | ja | ✅ | | |
| 6 | show_scrollbars | `-g AppleShowScrollBars` | – | ✅ | WhenScrolling/Automatic/Always | |
| 7 | springloading_directories (+ delay) | `-g com.apple.springing.*` | ja, 2 | ❓ | | |
| 8 | enable_opening_closing_window_animations | `-g NSAutomaticWindowAnimationsEnabled` | nein | ❓ | | |
| 9 | window_resize_speed | `-g NSWindowResizeTime` | 0.001 | ❓ | wirkt nur in manchen Apps | |
| 10 | enable_focus_ring | `-g NSUseAnimatedFocusRing` | nein | ❓ | steuert nur die Animation | |
| 11 | enable_subpixel_font_rendering | `-g AppleFontSmoothing` | ja | ❌ | Subpixel-Rendering seit Mojave entfernt | |
| 12 | disable_dashboard | `com.apple.dashboard` | ja | ❌ | Dashboard existiert seit Catalina nicht mehr | |
| 13 | enable_menubar_transparency | `-g AppleEnableMenuBarTransparency` | – | ❌ | seit Yosemite ohne Wirkung | |

#### Bildschirmschoner / Sperre (`system.screensaver`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 14 | activation_delay | `com.apple.screensaver idleTime` (currentHost) | 300 | ✔︎ | `screensaver.idle_time` | |
| 15 | ask_password | `com.apple.screensaver askForPassword` | ja | ❌ | wird seit Jahren ignoriert, Ersatz: `sysadminctl -screenLock` (braucht Passwort) → prüfen | |
| 16 | ask_password_delay | `com.apple.screensaver askForPasswordDelay` | 0 | ❌ | wie 15 | |
| 17 | screensaver (Fliqlo) | `moduleDict` (currentHost) | Fliqlo | ❓ | seit Sonoma neue Speicherung (Wallpaper-/Idle-System), Drittanbieter-`.saver` prüfen | |

#### Eingabe (`system.input`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 18 | key_repeat_rate | `-g KeyRepeat` | 2 | ✔︎ | | |
| 19 | initial_key_repeat_delay | `-g InitialKeyRepeat` | 22 | ✔︎ | | |
| 20 | enable_press_and_hold | `-g ApplePressAndHoldEnabled` | nein | ✔︎ | | |
| 21 | enable_auto_correct | `-g NSAutomaticSpellingCorrectionEnabled` | nein | ✅ | ggf. zusätzlich `WebAutomaticSpellingCorrectionEnabled` | |
| 22 | enable_smart_quotes | `-g NSAutomaticQuoteSubstitutionEnabled` | nein | ✅ | | |
| 23 | enable_smart_dashes | `-g NSAutomaticDashSubstitutionEnabled` | nein | ✅ | | |
| 24 | enable_automatic_capitalization | `-g NSAutomaticCapitalizationEnabled` | nein | ✅ | | |
| 25 | enable_automatic_periods | `-g NSAutomaticPeriodSubstitutionEnabled` | nein | ✅ | | |
| 26 | enable_continuous_spell_checking | `-g NSAllowContinuousSpellChecking` | nein | ❓ | | |
| 27 | enable_full_keyboard_access | `-g AppleKeyboardUIMode` | ja | ✅ | Wert hat sich geändert (heute 2 statt 3), prüfen | |
| 28 | enable_space_hotkeys (⌃1–9) | `com.apple.symbolichotkeys` 118–126 | ja | ✅ | jetzt per `macos_pref` statt PlistBuddy. Wirkt sofort nur mit `activateSettings -u`, prüfen | |

#### System / Sicherheit / Sonstiges (`system.*`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 29 | hostname | `scutil` | mh-mbp | ✔︎ | `system.hostname` | |
| 30 | save_application_state_on_quit | `-g NSQuitAlwaysKeepsWindows` | ja | ✅ | | |
| 31 | save_new_docs_to_icloud | `-g NSDocumentSaveNewDocumentsToCloud` | nein | ✅ | | |
| 32 | disable_dsstore_on_network_shares | `com.apple.desktopservices DSDontWriteNetworkStores` | ja | ✅ | | |
| 33 | disable_dsstore_on_usb_drives | `com.apple.desktopservices DSDontWriteUSBStores` | ja | ✅ | | |
| 34 | enable_ssh | `systemsetup -setremotelogin` | ja | ❓ | braucht Festplattenvollzugriff, Alternative `launchctl` | |
| 35 | enable_startup_sound | `nvram StartupMute` | nein | ✅ | stand in deinen Vars, gab es in der Role aber nicht | |
| 36 | enable_crash_reporter | `com.apple.CrashReporter DialogType` | nein | ❓ | | |
| 37 | disable_disk_image_verification | `com.apple.frameworks.diskimages skip-verify*` | ja | ❌ | wird von modernem macOS ignoriert | |
| 38 | disable_spotlight_network_indexing | `/Library/Preferences/com.apple.SpotlightServer` | ja | ❌ | vermutlich ohne Wirkung | |
| 39 | enable_gatekeeper | `spctl --master-disable` | nein | ❌ | seit Sequoia nur noch über Systemeinstellungen abschaltbar → manuelle Checkliste | |
| 40 | enable_quarantine | `com.apple.LaunchServices LSQuarantine` | nein | ❓ | alter Task schrieb fälschlich einen anderen Key; vermutlich ohne Wirkung | |
| 41 | enable_hibernation | `pmset hibernatemode` | nein | ❓ | auf Apple Silicon kaum relevant | |
| 42 | enable_sudden_motion_sensor | `pmset sms` | ja | ❌ | gibt es ohne Festplatte nicht | |
| 43 | default_applications | `duti` | Iina, MacDown, VS Code … | ✅ | `duti` prüfen (Pflege), sonst Alternative suchen | |

#### Finder (`finder.*`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 44 | show_all_files | `AppleShowAllFiles` | ja | ✔︎ | | |
| 45 | show_pathbar / show_statusbar | `ShowPathbar` / `ShowStatusBar` | ja / ja | ✔︎ | | |
| 46 | default_view_style | `FXPreferredViewStyle` | Spalten | ✔︎ | | |
| 47 | iconview_* (Größe, Raster, Text, Info, Vorschau, Anordnung) | `*ViewSettings:IconViewSettings` | 50 / 60 / 12 / … | ✔︎ | `finder.icon_view` | |
| 48 | new_window_target | `NewWindowTarget`(+`Path`) | Home | ✅ | | |
| 49 | show_file_extensions_warning | `FXEnableExtensionChangeWarning` | nein | ✅ | | |
| 50 | warn_before_emptying_the_trash | `WarnOnEmptyTrash` | nein | ✅ | | |
| 51 | keep_folders_on_top | `_FXSortFoldersFirst` | ja | ✅ | neu: auch `_FXSortFoldersFirstOnDesktop` | |
| 52 | show_full_path_in_titlebar | `_FXShowPosixPathInTitle` | ja | ✅ | | |
| 53 | search scope (war fest: aktueller Ordner) | `FXDefaultSearchScope` | aktueller Ordner | ✅ | | |
| 54 | enable_quit_menu_item | `QuitMenuItem` | ja | ❓ | | |
| 55 | show_*_on_desktop (4×) | `Show…OnDesktop` | alle ja | ✅ | | |
| 56 | expand_infopane | `FXInfoPanesExpanded` (Dict) | alle ja | ✅ | jetzt ein einzelner `macos_pref`-Aufruf | |
| 57 | hide_user_library | `chflags hidden ~/Library` | nein | ✅ | | |
| 58 | hide_system_volumes | `chflags hidden /Volumes` | nein | ❓ | | |
| 59 | enable_quicklook_text_selection | `QLEnableTextSelection` | ja | ❌ | seit El Capitan ohne Wirkung | |
| 60 | disable_all_animations | `DisableAllAnimations` | ja | ❓ | | |

#### Dock (`dock.*`)
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 61 | autohide / tile_size | `autohide` / `tilesize` | ja / 50 | ✔︎ | | |
| 62 | show_indicator_lights | `show-process-indicators` | ja | ✅ | | |
| 63 | hidden_items_translucent | `showhidden` | ja | ✅ | | |
| 64 | fade_in_time | `autohide-delay` | 0 | ✅ | neu: auch `autohide-time-modifier` (Animationsdauer) | |
| 65 | rearrange_spaces_by_last_use | `mru-spaces` | nein | ✅ | | |
| 66 | apps (+ remove_undefined, force_install) | `dockutil` | Liste | ✅ | Alternative ohne Zusatztool: `persistent-apps` direkt per `macos_pref`, prüfen | |
| 67 | spacers | `dockutil` | 2 | ✅ | wie 66 | |

#### Apps
| # | Alte Einstellung | Technik | Dein alter Wert | Einschätzung | Hinweis | Entscheidung |
|---|---|---|---|---|---|---|
| 68 | safari.show_full_url_in_address_bar | `ShowFullURLInSmartSearchField` | ja | ✅ | Container | |
| 69 | safari.open_safe_files_automatically | `AutoOpenSafeDownloads` | nein | ✅ | | |
| 70 | safari.enable_status_bar | `ShowOverlayStatusBar` | ja | ✅ | | |
| 71 | safari.enable_developer_menu | `IncludeDevelopMenu` | ja | ❓ | seit Safari 17 „Funktionen für Webentwickler“, Key prüfen | |
| 72 | safari.autofill_passwords | `AutoFillPasswords` | nein | ❓ | Passwörter-App seit macOS 15 | |
| 73 | safari.show_favorites_bar | `ShowFavoritesBar(-v2)` | ja | ✅ | | |
| 74 | safari.search_with_word_start_only | `FindOnPageMatchesWordStartsOnly` | nein | ✅ | | |
| 75 | safari.disable_thumbnail_cache | `DebugSnapshotsUpdatePolicy` | ja | ❌ | Top Sites gibt es so nicht mehr | |
| 76 | mail.address_include_name_on_pasteboard | `AddressesIncludeNameOnPasteboard` | nein | ✅ | | |
| 77 | mail.enable_threading | `ThreadingDefault` | – | ❓ | | |
| 78 | terminal.enable_secure_keyboard_entry | `com.apple.terminal SecureKeyboardEntry` | – | ✅ | nur relevant, wenn du Terminal.app nutzt | |
| 79 | textedit.default_doc_plaintext | `com.apple.TextEdit RichText` | ja | ✅ | | |

#### Neue Kandidaten (gab es in der alten Role nicht, häufig gewünscht)
| # | Einstellung | Technik | Hinweis | Entscheidung |
|---|---|---|---|---|
| 80 | Klick auf Hintergrund zeigt Schreibtisch aus | `com.apple.WindowManager EnableStandardClickToShowDesktop` | Sonoma-Default „an“, viele schalten es ab | |
| 81 | Bildschirmfotos: Ordner, Format, ohne Schatten | `com.apple.screencapture location/type/disable-shadow` | | |
| 82 | Trackpad: Tippen zum Klicken | `com.apple.AppleMultitouchTrackpad Clicking` + currentHost `-g com.apple.mouse.tapBehavior` | | |
| 83 | Natürliche Scrollrichtung | `-g com.apple.swipescrolldirection` | | |
| 84 | Aktive Ecken | `com.apple.dock wvous-*-corner/-modifier` | | |
| 85 | Menüleiste: Uhr-Format, Batterie in %, Symbole | `com.apple.menuextra.clock`, Control Center | teils currentHost, prüfen | |
| 86 | Time Machine: neue Laufwerke nicht anbieten | `com.apple.TimeMachine DoNotOfferNewDisksForBackup` | | |
| 87 | Software-Update: automatische Prüfung/Installation | `/Library/Preferences/com.apple.SoftwareUpdate` (anyUser) | | |
| 88 | Fenster-Kacheln (Tiling) per Rand/Option | `com.apple.WindowManager EnableTiling*` | ab Sequoia | |
| 89 | Stage Manager | `com.apple.WindowManager GloballyEnabled` | | |
| 90 | Finder: Ordner in neuen Tabs statt Fenstern | `FinderSpawnTab` | | |

#### Wünsche (hier ergänzen)
-

#### Aufgaben
- [ ] Entscheidungen in den Tabellen eintragen (User)
- [ ] Gewählte Settings in der VM prüfen, Katalog ergänzen, nötige Backends bauen (pmset, chflags, duti, dock_apps, nvram, …)
- [ ] Ergebnis pro Eintrag in den Katalog übernehmen (`since: "27.2"`), tote Einstellungen hier markieren

### M6 – Neue Settings für das eigene Setup
- [ ] `vars/macos.yml` im Playbook von Grund auf neu aufbauen (nur gewünschte Settings)
- [ ] `main.yml`: alle anderen Rollen und Tasks auskommentieren, nur die macOS-Role aktiv
- [ ] Vollständiger Lauf gegen VM-Snapshot `Base`, danach Idempotenz-Lauf (0 changed)

### M7 – Playbook-Tasks aufräumen
- [ ] Bestehende Tasks und Vars sichten: was fliegt raus, was bleibt (Homebrew, MAS, Dotfiles, Shell …)
- [ ] Stück für Stück neu aufbauen und einzeln in der VM testen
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
