# Synedria glossary

The terms of the Synedria UI. English is the base: every language translates from `en.json` and uses the terms below.
Each language adds its own section at the end of this file (term, translation, source), before its translation starts.

## English

Used for `en.json` (7 Dec 2026). English is the source for the other 13 languages: translate the English term, and read the Greek only to check the meaning.
Basis: Microsoft terminology and the Microsoft Writing Style Guide. The verbs (select, clear, enter, move, open, close, go to) follow its page "Describing interactions with the UI" (read on 7 Dec 2026). Synedria's own STYLE-GUIDE wins where it differs (for example "click").

## 1. Transfer, move and the words around them

| EN term | EL now | Meaning in Synedria | Microsoft basis | Notes |
|---|---|---|---|---|
| transfer (n., v.) | μεταφορά, μεταφέρω | Data goes from one computer to another: a conversation sent through the shared folder (`transfer.*`), or projects and conversations sent to the server (`server.*`). | "transfer" (files and settings to another PC) | Never "move" for this. Page header: "Transfer to the server". FR "transférer", ES "transferir", DE "übertragen". |
| move (v.), move (n.) | μετακινώ, μεταφορά | Files or folders change place on the same computer: the history folder of a project after its code path changed (`move.*`, tab "Move history"), files that go to the backups folder on undo. | "move": from one place to another (Describing interactions with the UI) | Greek uses «μεταφορά» for both transfer and move. Decide from the key area, not from the Greek. |
| send | στέλνω | The user action that puts one conversation into the transfer folder: button "Send to another computer". | "send" | |
| import | εισαγωγή (button EL: «Πάρε ...») | Write a received conversation into the Claude folders of this computer: "Import this conversation", "Imported conversations", the import on the server. | "import" | Replaces "take" (calque of Greek «πάρε»). |
| test import | δοκιμαστική εισαγωγή | Import run on the server that changes nothing, to find problems first. | "test" | Never "dry run" (STYLE-GUIDE 8), never "trial" (means a trial version). |
| export | εξαγωγή (not shown) | Internal step: copy the conversations of this computer into a package. In the UI: "Copy the conversations into a package", "Report from this computer". | "export" | Not a UI label now. If it appears, use "export". |
| package | πακέτο | One file that holds a sent conversation, or the copy that goes to the server. | "package" | See questions.md 5. |
| transfer folder | φάκελος μεταφοράς | Folder in the shared folder where sent conversations wait. | | |
| temporary copy | προσωρινό αντίγραφο | The package on this computer or on the server until the import ends. Synedria removes it. | | Unencrypted while it exists ("holds your files unencrypted"). |
| list of changes | αρχείο καταγραφής της μεταφοράς | The file (manifest) that lists what a move or transfer changed, used for undo. | | Not "record": that word is for the Claude Desktop record. Not "log": that is the run log. |
| overwrite | γράφω πάνω σε | Replace an existing file with another. "The server never overwrites a file that it already has." | "overwrite" | |
| upload / download (changes) | ανεβάζω / κατεβάζω αλλαγές | git push / git pull. "Upload your changes to GitHub (`git push`)". | "upload", "download" | Command in `<code>` after the words (STYLE-GUIDE 8). |
| sync, syncing | συγχρονισμός | What pCloud, OneDrive, Dropbox or Syncthing do: keep the same files on several computers. "Wait until your cloud drive finishes syncing." | "sync" (OneDrive) | |
| sync conflict file | διπλό αρχείο από συγχρονισμό | Copy that a sync program makes when the same file changed on two computers. | "sync conflict" (OneDrive) | Pill: "{n} sync conflict files". |
| cloud drive | cloud, φάκελος στο cloud | A synced folder or drive of pCloud, OneDrive, Dropbox, Google Drive. | "cloud storage" | Not "cloud program". |
| shared folder | κοινός φάκελος | Folder that every computer sees (cloud drive or network drive). Used by the presence check and the transfer. | "shared folder" | |

## 2. Computers, people, places

| EN term | EL now | Meaning in Synedria | Microsoft basis | Notes |
|---|---|---|---|---|
| server | server | The user's central computer that stays on (for example a Mac), reached over SSH. Page "Server". | "server" | Also "Anthropic computers (servers)" in the Guide: there it means Anthropic's machines. Explained the first time in `server.lead`. |
| computer | υπολογιστής | Any PC or Mac of the user. "this computer", "the other computer". | "computer" (Microsoft uses "PC" for Windows PCs) | "computer", not "PC", because the server can be a Mac. Example names: `OFFICE-PC`, `myserver`. |
| device | συσκευή | Phone, tablet or computer: "from another device", "Access from another device". | "device" | |
| this computer / here | αυτός ο υπολογιστής / εδώ | The computer where Synedria runs now. | | |
| person ID | αναγνωριστικό προσώπου | Optional ID that tells people apart in the presence check. | "ID" (capitals) | |
| email address | e-mail | The git email address. | "email" (no hyphen) | |
| sign in | συνδέομαι, μπαίνω | Start a session with an account or an SSH key. | "sign in" | Not "log in". |
| helper process | βοηθητική διεργασία | The hidden process that runs the long server steps. | "process" | |

## 3. Claude Code and Claude Desktop

| EN term | EL now | Meaning in Synedria | Microsoft basis | Notes |
|---|---|---|---|---|
| session | συνεδρία | A Claude Code session, as in Claude Desktop ("session"). | | Sessions tab, presence check. |
| conversation | συνομιλία | The content of a session (its messages and history). Used on the transfer card and the Server page. | | |
| project | project | The folder where Claude Code works. | | Not "Projects" of claude.ai. Example: `C:\dev\myapp`. |
| history | ιστορικό | The saved conversations of a project. | | |
| history folder | φάκελος ιστορικού | Folder in `%USERPROFILE%\.claude\projects` that holds the history of one project. | | |
| code folder | φάκελος με τα project σου | Folder that holds all projects, for example `C:\dev`. | | |
| Claude Desktop list | η λίστα αριστερά στο Claude Desktop | Long form "the list on the left in Claude Desktop". | | Never "sidebar" (STYLE-GUIDE 8). |
| record (Claude Desktop) | εγγραφή | The file in which Claude Desktop keeps one session of its list. | | |
| archive, archived | archive, αρχειοθετημένη | Claude Desktop label **Archive**; list **Archived** > **Unarchive**. Archiving deletes nothing. | "archive" | Desktop labels stay in English, bold. Not verified on screen (questions.md 9). |
| worktree | worktree | Second copy of a project for parallel work (git). | | Stays in English. |
| hook | hook | Small command that Claude Code runs by itself at set moments. | | Buttons name the result: "presence check". |
| presence check | έλεγχος παρουσίας | The 4 hooks that warn when someone else works in the same project. | | Buttons: "Install the presence check", "Remove the presence check". |
| settings | ρυθμίσεις | Settings of Synedria or of Claude Code (`settings.json`). | "settings" | Desktop label **Settings** stays. |
| Remote Control | Remote Control | Claude Code feature: the session runs here and you continue it from another device. | | Never translated. |
| Setup | Αρχική ρύθμιση | The setup wizard of Synedria. | "Setup" (as "Windows Setup") | Capital S, no article: "Start Setup", "Close Setup", "in Setup". |
| terminal | τερματικό | Command window, for example PowerShell. | | |

## 4. Safety, undo, state

| EN term | EL now | Meaning in Synedria | Microsoft basis | Notes |
|---|---|---|---|---|
| backup | αντίγραφο ασφαλείας | Copy that Synedria saves before every change. | "backup" (n.), "back up" (v.) | "Synedria saves a backup", "makes a backup first". |
| backups folder | φάκελος αντιγράφων ασφαλείας | Folder where Synedria keeps backups and replaced files. | | |
| restore | επαναφορά (button EL: «Βάλε πίσω ...») | Bring back saved settings: "Restore the previous settings". | "restore" | Replaces "put back". |
| undo | αναίρεση | Reverse a move or a transfer. Button "Undo". | "Undo" | |
| log | ημερολόγιο (server), αρχείο καταγραφής | Text file of what a run did: "Log of this run", `hook.log`. | "log" | Greek uses two words; keep "log" in EN. |
| valid | έγκυρο, σωστό | Correct format: "valid JSON", "all lines valid". | "valid" | |
| unencrypted | χωρίς κρυπτογράφηση | Files not protected by encryption. | "unencrypted" | |

## 5. Verbs for the UI

| EN term | EL now | Use | Microsoft basis | Notes |
|---|---|---|---|---|
| click, double-click, right-click | πάτησε, διπλό κλικ, δεξί κλικ | Buttons, links, icons. | Microsoft now prefers "select" (input-neutral) | STYLE-GUIDE 6 keeps "click" (questions.md 3). |
| press | πάτησε | Keys only: "press Enter", "press F5". | "press" for keys | Not for buttons. |
| select / clear | τσέκαρε / ξετσέκαρε | Checkboxes: "Select the "I understand" checkbox", "Select the projects to transfer". | "select", "clear" a checkbox | Not "tick". |
| checkbox | κουτάκι | | "checkbox" (one word) | |
| enter | γράψε | Put a value in a box: "Enter your name", "Enter the full path". | "enter" | Not "write". |
| type | γράψε | Type a command in a terminal: "type `ssh myserver`". | | |
| choose | διάλεξε | Pick from options or a list by preference. | "choose" | |
| open / close | άνοιξε / κλείσε | Apps, folders, tabs, windows. | "open", "close" | |
| quit | κλείσε τελείως | Close an app completely (tray icon > **Quit**). | | Closing the window is not enough. |
| expand | άνοιξε | Open an item of a tree list (Power Options). | "expand" | |
| go to ... tab, on the ... tab | πήγαινε στην καρτέλα, στην καρτέλα | "go to the Sessions tab", "on the Status tab". | "go to", "on the X tab" | |
| turn on / turn off | ενεργοποίησε / απενεργοποίησε | Switches: Remote Control, sleep. | "turn on", "turn off" | |
| create | φτιάξε | New file, folder or shortcut. | "create" | |
| remove / delete | αφαίρεσε / σβήσε | Remove = take out (hooks, temporary copies); delete = erase a file for good. | "remove", "delete" | |

## 6. Windows terms (STYLE-GUIDE 5)

| EN term | EL now | Notes |
|---|---|---|
| sleep, hibernate | αναστολή λειτουργίας, αδρανοποίηση | Windows labels. |
| plugged in, on battery | στην πρίζα, με μπαταρία | Windows labels. |
| power plan, Power Options | σχέδιο παροχής ενέργειας, Επιλογές παροχής ενέργειας | Windows labels. |
| lid close action | ενέργεια όταν κλείνει το καπάκι | Windows label. |
| shortcut | συντόμευση | "Create a Synedria shortcut on the Windows desktop". |
| Windows desktop | επιφάνεια εργασίας | Never "Desktop" alone (confused with Claude Desktop). |
| network drive | δίσκος δικτύου | Neutral example instead of "the P: drive". |

---

## Deutsch (de)

Used for `de.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms above.
Form of address: **Sie** (see `questions-de.md`, decision 0).

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `GERMAN.tbx` (export of 6 Nov 2024), downloaded on 7 Dec 2026 from the link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology and searched locally.
- **MS-SG**: Microsoft German Localization Style Guide (`deu-deu-StyleGuide.pdf`, from https://aka.ms/german-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn de-de**: German Microsoft Learn page "Erste Schritte mit OpenSSH Server für Windows", read on 7 Dec 2026.
- **Third-party**: German Windows tutorials (techbone.de, ninjaone.com) that quote the German Windows labels. Read online, but not Microsoft.
- **Knowledge**: knowledge, not verified online.

### 1. Transfer, move and the words around them

| EN term | de term | source | notes |
|---|---|---|---|
| transfer (n., v.) | Übertragung, übertragen | MS-Term ("file transfer" = Dateiübertragung; "transfer" = übertragen) | Between computers only. "auf den Server übertragen". Page header: "Übertragung auf den Server". |
| move (v., n.) | verschieben, Verschiebung | MS-Term ("move" = verschieben) | Same computer only. Tab: "Verlauf verschieben". List: "Frühere Verschiebungen". |
| send | senden | Knowledge | Button: "An anderen Computer senden". |
| import | importieren, Import | MS-Term | "Diese Unterhaltung importieren", "Importierte Unterhaltungen". |
| test import | Testimport | MS-Term ("test run" = Testlauf; pattern) | Never "Probelauf" or "Simulation". |
| export | exportieren, Export | MS-Term | Not a UI label. |
| package | Paket | MS-Term | "Paketdatei". |
| transfer folder | Übertragungsordner | Composed from MS-Term (Übertragung + Ordner) | |
| temporary copy | temporäre Kopie | MS-Term ("temporary file" = temporäre Datei) | |
| list of changes (manifest) | Änderungsliste | Knowledge | Not "Manifest", not "Protokoll". |
| overwrite | überschreiben | MS-Term | |
| upload / download (changes) | hochladen / herunterladen | MS-Term ("Hochladen", "herunterladen") | "Laden Sie Ihre Änderungen auf GitHub hoch (`git push`)". |
| sync, syncing | synchronisieren, Synchronisierung | MS-Term | "bis Ihr Cloudspeicher die Synchronisierung abgeschlossen hat". |
| sync conflict file | Konfliktdatei | MS-Term has only "sync conflict" = Synchronisierungskonflikt; "Konfliktdatei" is composed | Pill: "{n} Konfliktdateien". See questions-de.md 6. |
| cloud drive | Cloudspeicher | MS-Term ("cloud storage" = Cloudspeicher) | "Ordner im Cloudspeicher". |
| shared folder | freigegebener Ordner | MS-Term | Presence field: "Freigegebener Anwesenheitsordner". See questions-de.md 4. |

### 2. Computers, people, places

| EN term | de term | source | notes |
|---|---|---|---|
| server | Server (der, die Server) | MS-Term; plural rule MS-SG 5.4 (-er loan words) | |
| computer | Computer | MS-Term; MS-SG 2.1.3 ("computer for situations about PCs and Macs") | Not "PC", because the server can be a Mac. |
| device | Gerät | MS-Term | "von einem anderen Gerät aus". |
| phone | Handy | MS-SG 2.1.2 ("Mobile phone" = Handy, not Mobiltelefon) | |
| this computer / here | dieser Computer / hier | Knowledge | |
| person ID | Personen-ID | MS-Term ("ID") | |
| email address | E-Mail-Adresse | MS-Term | |
| sign in | anmelden | MS-Term | |
| helper process | Hilfsprozess | MS-Term ("process" = Prozess) | |
| home folder (server) | Benutzerordner | Knowledge (macOS term); MS-Term "home folder" = Basisordner means a network home folder | See questions-de.md 7. |

### 3. Claude Code and Claude Desktop

| EN term | de term | source | notes |
|---|---|---|---|
| session | Sitzung | MS-Term ("session" = Sitzung) | "Code-Sitzung", "Cloudsitzung". |
| conversation | Unterhaltung | MS-Term ("conversation" = Unterhaltung, as in Outlook and Teams) | Not "Konversation" (MS-Term uses it only for network protocols). See questions-de.md 5. |
| project | Projekt | MS-Term | |
| history | Verlauf | MS-Term ("history" = Verlauf; "chat history" = Chatverlauf) | |
| history folder | Verlaufsordner | Composed from MS-Term | |
| code folder | Ordner mit Ihren Projekten, Codeordner | Knowledge | |
| Claude Desktop list | die Liste links in Claude Desktop; short: die Liste von Claude Desktop | Knowledge | Never "Randleiste" (MS-Term for sidebar), as STYLE-GUIDE 8 forbids "sidebar". |
| record (Claude Desktop) | Eintrag | MS-Term ("entry" = Eintrag) | Not "Datensatz" (database term). |
| archive, archived | **Archive** (Desktop label), archiviert | MS-Term ("archive" = archivieren) | Desktop labels stay in English, bold. |
| worktree | Worktree (der) | Knowledge | Stays English. |
| hook | Hook (der, die Hooks) | MS-Term ("hook" = Hook); plural MS-SG 5.4 | |
| presence, presence check | Anwesenheit, Anwesenheitsprüfung | MS-Term ("presence" = Anwesenheit) | Tab: "Anwesenheit". Buttons: "Anwesenheitsprüfung installieren / entfernen". |
| settings | Einstellungen | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control | Feature name | Never translated. Neuter ("wenn Sie es verwenden"). |
| Setup | Einrichtung | MS-Term ("set up" = einrichten) | See questions-de.md 3. "Einrichtung starten / schließen / erneut ausführen". |
| terminal | Terminal | MS-Term | |
| notes (memory) | Notizen (memory) | MS-SG 5.5 b (Notiz = notes someone takes; Hinweis = notes to the user) | Server warnings "{n} notes" are "Hinweise". |
| repository, branch, commit, pull request, remote | Repository (Pl. Repositorys), Branch, Commit, Pull Request, Remote | MS-Term; plural -ys per MS-SG 5.4 | |
| clone | klonen | MS-Term | |
| theme | Design | MS-Term | "Design: hell / dunkel / wie Windows". |
| tab (page area) | Registerkarte | MS-Term | Browser tab: "Browsertab". |
| button | Schaltfläche | Knowledge (standard Microsoft German) | |
| card | Karte | MS-Term | |

### 4. Safety, undo, state

| EN term | de term | source | notes |
|---|---|---|---|
| backup | Sicherung; verb: sichern, eine Sicherung erstellen | MS-Term ("backup" = Sicherung, "back up" = sichern) | "Synedria erstellt eine Sicherung". |
| backups folder | Sicherungsordner | Composed from MS-Term | |
| restore | wiederherstellen | MS-Term | Button: "Vorherige Einstellungen wiederherstellen". |
| undo | Rückgängig (button), rückgängig machen (verb) | MS-Term | |
| log | Protokoll, Protokolldatei | MS-Term | "Protokoll dieses Laufs". `hook.log` stays. |
| valid | gültig | MS-Term | "kein gültiges JSON". |
| unencrypted | unverschlüsselt | MS-Term ("encrypt" = verschlüsseln) | |
| checksum | Prüfsumme | MS-Term | |

### 5. Verbs for the UI

| EN term | de term | source | notes |
|---|---|---|---|
| click, double-click, right-click | klicken auf, doppelklicken auf, mit der rechten Maustaste klicken auf (short: Rechtsklick auf) | MS-SG 5.5 a | Always with "auf". |
| press (keys) | drücken | MS-SG 5.7 | Key names in capitals: EINGABETASTE, WINDOWS-TASTE+R, F5 (MS-SG 5.7.4). |
| select / clear (checkbox) | aktivieren / deaktivieren | MS-SG 5.5 a | "Aktivieren Sie das Kontrollkästchen". |
| select (from a list) | auswählen | MS-SG 5.5 a | |
| checkbox | Kontrollkästchen | MS-Term | |
| enter, type | eingeben | MS-SG 5.5 a | |
| choose | auswählen | MS-SG 5.5 a | |
| open / close | öffnen / schließen | MS-Term | |
| quit | vollständig beenden | MS-Term ("exit" = beenden) | Desktop label **Quit** stays. |
| expand | erweitern | MS-Term | |
| go to the X tab, on the X tab | zur Registerkarte „X“ wechseln, auf der Registerkarte „X“ | MS-SG 5.5 a (Registerkarte) | |
| turn on / turn off | aktivieren / deaktivieren | MS-Term | Device power: einschalten / ausschalten. |
| create | erstellen | MS-Term | |
| remove / delete | entfernen / löschen | MS-Term | |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: German label, then the English label in parentheses (in HTML keys the English label is not bold).

| English Windows | Deutsch (Windows) | source | notes |
|---|---|---|---|
| Power Options | Energieoptionen | MS-Term; third-party | |
| Change plan settings | Energiesparplaneinstellungen ändern | Third-party (ninjaone.com) | One forum quotes "Planeinstellungen ändern". Check on screen. |
| Change advanced power settings | Erweiterte Energieeinstellungen ändern | Third-party (ninjaone.com) | |
| Power plan | Energiesparplan | MS-Term | |
| Plugged in / On battery | Netzbetrieb / Akkubetrieb | Third-party (prose only); knowledge for the line labels | Not verified as dialog labels. |
| Sleep / Hibernate (state) | Energiesparmodus / Ruhezustand | MS-Term | Advanced dialog items "Energie sparen nach" / "Ruhezustand nach": knowledge. |
| Power buttons and lid | Netzschalter und Zuklappen | Knowledge | Not verified. |
| Lid close action | Zuklappen | Knowledge | Not verified. |
| Do nothing / Sleep / Hibernate / Shut down | Nichts unternehmen / Energie sparen / Ruhezustand / Herunterfahren | Third-party (techbone.de, ninjaone.com); MS-Term (Herunterfahren) | One registry guide writes "Nichts tun"; the dialog tutorials write "Nichts unternehmen". |
| When I close the lid: | Beim Zuklappen: | Third-party (ninjaone.com) | |
| Properties | Eigenschaften | MS-Term | |
| Unblock (file Properties > General > Security) | Zulassen | Knowledge | Not verified. |
| Desktop | Desktop (in Synedria: Windows-Desktop) | MS-Term | Never "Desktop" alone. |
| Extract All... | Alle extrahieren... | Knowledge | Not verified. |
| OK | OK | | |
| Settings > System > Optional features > OpenSSH Client | Einstellungen > System > Optionale Features > OpenSSH-Client | MS Learn de-de | |
| Enter key, Windows key | EINGABETASTE, WINDOWS-TASTE | MS-SG 5.7.4 | |
| shortcut | Verknüpfung | MS-Term | "Desktopverknüpfung". |
| network drive | Netzlaufwerk | MS-Term | |
| drive letter | Laufwerkbuchstabe | MS-Term | |

### German spelling rules used

- Quotes in plain text: „...“ (MS-SG 4.2.15). In HTML keys: `<b>` as in en.json.
- Product name + German word: hyphen after the product name ("Claude Code-Sitzungen", "Synedria-Verknüpfung", "Remote Control-Verbindung"), MS-SG 4.2.5.
- Compounds of up to three parts in one word ("Cloudsitzung", "Verlaufsordner"), MS-SG 4.2.5.
- No em dash (MS-SG: "not used in German documentation").

---

## Español (es)

Used for `es.json` (7 Dec 2026). One Spanish for Spain and Latin America ("neutral Spanish", as Microsoft writes it). The user is "tú", never "vosotros" or "ustedes" (Microsoft Spanish (Neutral) Style Guide 5.1.13). Imperative of "tú" in instructions ("Haz clic", "Elige", "Escribe"), infinitive on buttons and headings ("Copiar", "Mover el historial ahora", "Elegir la carpeta compartida").

Sources, read on 7 Dec 2026:
- **MS TBX**: Microsoft Terminology Collection, file `SPANISH.tbx` (one Spanish for all 20 Spanish locales), downloaded from the Microsoft Download Center link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology and searched offline. Verified online.
- **MS SG**: Microsoft Spanish (Neutral) Style Guide, `spa-neu-StyleGuide.pdf` (https://aka.ms/spanish-neutral-styleguide). Verified online.
- **MS Learn es-es**: https://learn.microsoft.com/es-es/windows-server/administration/openssh/openssh_install_firstuse (Windows 11 steps in Spanish). Verified online.
- **ASUS FAQ**: https://www.asus.com/co/support/faq/1014117/ (third party, Spanish Windows 11 power button page). Not Microsoft.
- **knowledge**: knowledge, not verified online.
- **STYLE-GUIDE**: Synedria `docs/STYLE-GUIDE.md`. It wins where it differs from Microsoft (as the English glossary says).

### General decisions

| Decision | Reason |
|---|---|
| computer = **equipo** (never "ordenador", "computadora", "PC" for the user's machines) | MS SG 2.2: "we at Microsoft decided to use either 'su PC' or 'equipo'". "PC" has gender conflict ("el PC" Spain, "la PC" Latin America, MS SG 5.1.2) and the server can be a Mac. So "equipo" everywhere, also "un equipo Mac". Never use "equipo" for "team": write "otras personas", "las personas del grupo". |
| phone = **teléfono** (not "móvil", not "celular") | Neutral in both regions. MS TBX: phone = teléfono. |
| laptop = **portátil** | MS TBX. |
| app = **aplicación** (not "app") | MS SG 3.1: use the full form "aplicación". |
| Done (message prefix) = **Listo.** | MS TBX: Done = Listo. Also "Ready" = "Listo". |
| Try again = **Vuelve a intentarlo.** | MS SG 3.1.1 lists "volver a intentarlo". |
| Past tense: simple past ("Synedria no pudo", "No cambió nada"), not "ha podido" | MS SG 5.1.17 prefers simple tenses; the compound past sounds Spain-only. |
| Quotes in plain text: curly **“ ”** | MS SG 5.1.14: curly quotes in Microsoft Spanish. Labels in HTML texts use `<b>`. |
| Plurals of English words: **hooks**, **commits**, **worktrees** (with -s); acronyms without -s | MS SG 5.1.2 (acronyms have no plural). Loan words take Spanish -s. |
| Product and label names stay English: Claude Desktop labels in bold (**Settings**, **Code**, **Local**, **Cloud**, **Open in**, **Quit**, **Archive**, **Archived** > **Unarchive**), Syncthing **File Versioning**, Git Bash, Git for Windows | STYLE-GUIDE 5 and 9. |
| Key names: **Enter**, **Windows + R**, **F5** | STYLE-GUIDE 9. MS SG 6.3.2 says "Intro" for Enter and "tecla Windows": see questions-es.md 3. |
| "o" before OneDrive stays "o" ("pCloud o OneDrive") | OneDrive is said /uan/, so no "u". "u otro equipo" before "otro". |

### 1. Transfer, move and the words around them

| EN term | es term | source | notes |
|---|---|---|---|
| transfer (n., v.) | transferencia, transferir | MS TBX | Only between computers (`transfer.*`, `server.*`). Page header "Transferir al servidor". Never "mover". |
| move (v.), move (n.) | mover, movimiento | MS TBX (move = mover) | Same computer only (`move.*`). Tab "Mover historial" (STYLE-GUIDE 6). "Previous moves" = "Movimientos anteriores". |
| send | enviar | MS TBX | Button "Enviar a otro equipo". |
| import | importar, importación | MS TBX | Button "Importar esta conversación", list "Conversaciones importadas". |
| test import | importación de prueba | MS TBX (test = prueba) | Never "simulacro" or "dry run". |
| export | exportar | MS TBX | Not a UI label now. |
| package | paquete | MS TBX | |
| transfer folder | carpeta de transferencia | MS TBX (folder = carpeta) | |
| temporary copy | copia temporal | knowledge | |
| list of changes | lista de cambios | knowledge | Not "registro" (that is "log") and not "manifiesto". |
| overwrite | sobrescribir | MS TBX | |
| upload / download (changes) | subir / descargar (cambios) | MS TBX (upload = subir or cargar; download = descargar) | "subir" chosen over "cargar": "Cargando..." already means "Loading...". Command in `<code>` after the words. Noun "subida" ("Subida a GitHub (detalles)"). |
| sync, syncing | sincronizar, sincronización | MS TBX | |
| sync conflict file | archivo de conflicto de sincronización; pill "{n} conflictos de sincronización" | MS TBX (sync conflict = conflicto de sincronización) | Pill shortened to stay short. The hint `sessions.hint.conflicts` explains it. |
| cloud drive | unidad en la nube | MS TBX (drive = unidad; cloud = nube) | No single Microsoft term. Not "programa de la nube". |
| shared folder | carpeta compartida | MS TBX | |

### 2. Computers, people, places

| EN term | es term | source | notes |
|---|---|---|---|
| server | servidor | MS TBX | Also "equipos (servidores) de Anthropic" in the Guide. |
| computer | equipo | MS SG 2.2, MS TBX (computer = equipo) | "este equipo", "el otro equipo". |
| device | dispositivo | MS TBX | "Acceso desde otro dispositivo". |
| this computer / here | este equipo / aquí | MS TBX | |
| person ID | identificador de persona | MS TBX (identifier = identificador; ID = Id.) | Full word for non-programmers. Column "ID" of the server table = "Id." (MS TBX). |
| email address | dirección de correo electrónico; short "dirección de correo" | MS TBX, MS SG 3.1 | Short form after the first mention on a screen. |
| sign in | iniciar sesión | MS TBX | "sesión" here is the fixed phrase; it does not mean a Claude Code session. |
| helper process | proceso auxiliar | MS TBX (process = proceso; helper application = aplicación auxiliar) | |
| home folder (server) | carpeta personal | knowledge | MS TBX "carpeta particular" is for Windows Server home folders. |
| link (URL, symlink) | vínculo | MS TBX (link = vínculo) | |

### 3. Claude Code and Claude Desktop

| EN term | es term | source | notes |
|---|---|---|---|
| session | sesión | MS TBX | Plural "sesiones". |
| conversation | conversación | MS TBX | |
| project | proyecto | MS TBX | The folder where Claude Code works. Not "Projects" of claude.ai. |
| history | historial | MS TBX | |
| history folder | carpeta del historial | MS TBX | |
| code folder | carpeta de código; label "Carpeta de tus proyectos" | knowledge | |
| Claude Desktop list | la lista de la izquierda de Claude Desktop; short "la lista de Claude Desktop" | STYLE-GUIDE 8 | Never "barra lateral". |
| record (Claude Desktop) | entrada (de Claude Desktop) | MS TBX (entry = entrada) | Not "registro": that is "log". |
| archive, archived | archivar, archivada | MS TBX (archive = archivar) | Desktop labels **Archive**, **Archived** > **Unarchive** stay English. |
| worktree | worktree | not in MS TBX | Stays English, masculine ("un worktree"). |
| hook | hook (el hook, los hooks) | Claude Code term | MS TBX "enlace" not used: it clashes with "link". |
| presence check | comprobación de presencia | STYLE-GUIDE 8 | Buttons "Instalar la comprobación de presencia", "Quitar la comprobación de presencia". Feminine: pills "instalada", "activada". |
| settings | configuración | MS TBX | One setting (`remoteControlAtStartup`, a value) = "opción". MS TBX also lists "ajuste", not used. |
| Remote Control | Remote Control | STYLE-GUIDE 8 | Never translated. Masculine ("activarlo"). |
| Setup | Configuración inicial | MS TBX (setup = configuración), decision | STYLE-GUIDE says "Configuración", but that is also "settings". See questions-es.md 1. |
| terminal | terminal (el terminal) | MS TBX | Masculine, as Microsoft ("terminal integrado" in VS Code). See questions-es.md 6. |
| repository | repositorio | MS TBX | |
| remote (origin) | remoto (n.) | MS TBX (remote = repositorio remoto) | Short noun "remoto" in pills and in "repositorio de git con remoto". |
| branch | rama | MS TBX | "La rama principal". |
| commit | commit, commits | MS TBX (commit, hacer "commit") | Kept in English. See questions-es.md 4. |
| pull request | pull request | MS TBX (pull request, PR, solicitud de cambios) | Kept in English. |
| memory | notas (memory) | STYLE-GUIDE 8 | Folder name `memory` stays. |
| local | local | MS TBX | Desktop label **Local** stays. |
| cloud session | sesión en la nube | MS TBX (cloud = nube) | Desktop label **Cloud** stays. |
| clone | clonar | MS TBX | |

### 4. Safety, undo, state

| EN term | es term | source | notes |
|---|---|---|---|
| backup | copia de seguridad | MS TBX | Verb: "guardar una copia de seguridad", "hacer una copia de seguridad" (MS TBX back up). |
| backups folder | carpeta de copias de seguridad | MS TBX | |
| restore | restaurar | MS TBX | Button "Restaurar la configuración anterior". |
| undo | deshacer | MS TBX | Button "Deshacer". "deshecho" (pill), "ya está deshecha". |
| log | registro; log files = archivos de registro | MS TBX | `hook.log` stays. "Registro de esta ejecución". |
| valid | válido | MS TBX | "no es JSON válido". |
| unencrypted | sin cifrar | MS TBX (encrypt = cifrar) | Not "encriptar". |
| checksum | suma de comprobación | MS TBX | |

### 5. Verbs for the UI

| EN term | es term | source | notes |
|---|---|---|---|
| click, double-click, right-click | haz clic, haz doble clic, haz clic con el botón derecho | MS TBX | STYLE-GUIDE 6 keeps "click" (MS SG 4.3 prefers "selecciona"). |
| press (keys) | presiona | MS SG 3.2.1, 6.3 examples ("Presiona Aceptar") | Not "pulsa" (Spain). Keys only. |
| select / clear (checkbox) | activa / desactiva la casilla | MS TBX (select = seleccionar, clear = desactivar) | "Primero activa la casilla “Entiendo”." For lists: "Selecciona los proyectos". |
| checkbox | casilla | MS TBX | |
| enter | escribe | MS TBX (enter = escribir) | "Escribe tu nombre". |
| type | escribe | MS TBX | "escribe <code>ssh myserver</code>". |
| choose | elige | MS TBX | |
| open / close | abre / cierra | MS TBX | |
| quit | cierra por completo | STYLE-GUIDE 8 | Tray label **Quit** stays English. |
| expand | expande | MS TBX | |
| go to ... tab, on the ... tab | ve a la pestaña ..., en la pestaña ... | MS TBX (tab = pestaña) | Not "ficha". |
| turn on / turn off | activar / desactivar | MS TBX | |
| create | crear | MS TBX | |
| remove / delete | quitar / eliminar | MS TBX | Remove hooks, temporary copies; delete files. |
| install / uninstall | instalar / quitar | MS TBX, STYLE-GUIDE 8 | Button "Quitar la comprobación de presencia" (not "Desinstalar", as STYLE-GUIDE 8). Reinstall = "Reinstalar" (MS SG 3.1). |
| add | agregar | knowledge (Microsoft Spanish uses "agregar") | "Agregar el acceso directo". |
| skip | omitir | knowledge | Wizard button. |
| back / next / finish | Atrás / Siguiente / Finalizar | MS TBX (Back, Finish) | |
| cancel | Cancelar | MS TBX | |
| paste | pegar | MS TBX | |

### 6. Windows terms and labels (STYLE-GUIDE 5)

In es.json: Spanish Windows label in bold, then the English label in parentheses.

| EN term / Windows label | es term / label | source | notes |
|---|---|---|---|
| sleep (n.), go to sleep | suspensión, entrar en suspensión | MS TBX | Never "dormir". |
| Sleep (lid action) | Suspender | MS TBX, ASUS FAQ | |
| hibernate, Hibernate | hibernación, Hibernar | MS TBX, ASUS FAQ | |
| Shut down | Apagar | MS TBX (Shut Down = Apagar), ASUS FAQ | |
| Do nothing | No hacer nada | ASUS FAQ | Not Microsoft-verified. |
| plugged in (prose) | enchufado | ASUS FAQ (Windows 11 page "Elegir lo que hace el botón de encendido" shows "Con batería" and "Enchufado") | Agrees with "equipo" (masculine). |
| Plugged in / On battery (advanced settings dialog) | Con corriente alterna / Con batería | knowledge, not verified online | STYLE-GUIDE 5 table. |
| Power Options | Opciones de energía | MS TBX | |
| Change plan settings | Cambiar la configuración del plan | knowledge, not verified online | |
| Change advanced power settings | Cambiar la configuración avanzada de energía | knowledge, not verified online | |
| power plan | plan de energía | MS TBX | |
| Power buttons and lid | Botones de inicio/apagado y tapa | knowledge, not verified online | |
| Lid close action | Acción de cerrar la tapa | knowledge, not verified online | Could be "Acción al cerrar la tapa". |
| lid | tapa | knowledge | |
| Properties | Propiedades | MS TBX | Not used in es.json now. |
| Unblock | Desbloquear | MS TBX | Not used in es.json now. |
| Extract All... | Extraer todo... | knowledge, not verified online | Not used in es.json now. |
| Desktop (Windows) | escritorio (de Windows) | MS TBX | Never "Desktop" alone. |
| shortcut | acceso directo | MS TBX | |
| OK | Aceptar | MS TBX | |
| Settings > System > Optional features | Configuración > Sistema > Características opcionales | MS Learn es-es ("Características opcionales", "Configuración de Windows"); "Sistema" = knowledge | |
| OpenSSH Client | OpenSSH Client | MS Learn es-es (shows the English name) | |
| Windows key | tecla Windows | MS SG 6.3.2 | es.json writes "Windows + R" (STYLE-GUIDE 9). |
| Enter key | Enter | STYLE-GUIDE 9 | MS SG 6.3.2: "Intro". See questions-es.md 3. |
| network drive | unidad de red | MS TBX | |
| drive letter | letra de unidad | MS TBX (drive = unidad) | |
| notification area / clock | (el icono) junto al reloj | MS TBX (clock = reloj) | Text says "junto al reloj", as the English. |
| theme: light / dark | tema: claro / oscuro | MS TBX | |

---

## Français (fr)

Used for `fr.json` (7 Dec 2026). Source language: English (`en.json`). Address: "vous" (STYLE-GUIDE 4, Microsoft French Style Guide 4.1.13).

**Sources (read on 7 Dec 2026):**
- **MS Terminology (TBX)** = Microsoft Terminology Collection, file `FRENCH.tbx` (6 Nov 2024), downloaded from the Microsoft Download Center link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology and searched offline. The online "Terminology Search" is a Power BI page and was not used.
- **MS FR Style Guide** = Microsoft French (France) Style Guide, `fra-fra-StyleGuide.pdf` (https://aka.ms/french-france-styleguide), read as text.
- **MS Learn FR** = a Microsoft Learn page in French (named in the notes).
- **Third party** = French Windows how-to pages, not Microsoft (ninjaone.com/fr, justgeek.fr). Weaker than Microsoft.
- **Knowledge, not verified online** = no Microsoft source found.

**Typography (MS FR Style Guide 4.1.14):** French quotes « » around quoted labels in plain text, with a no-break space (U+00A0) inside them; a no-break space before `:` `?` `!` `;`; no em dash; no semicolons in new text. Apostrophe: straight `'` (see questions-fr.md 3). In HTML values, labels are in `<b>` without quotes, as in en.json.

### 1. Transfer, move and the words around them

| EN term | fr term | source | notes |
|---|---|---|---|
| transfer (n., v.) | transfert, transférer | MS Terminology (TBX): "transférer" = to move data from one location to another | Between computers only (`transfer.*`, `server.*`). Page header: « Transfert vers le serveur ». Never « déplacer » for this. |
| move (v., n.) | déplacer, déplacement | MS Terminology (TBX): "déplacer" = transfer a file so that only one copy remains | Same computer only (`move.*`). Tab « Déplacer l'historique » (STYLE-GUIDE 6). |
| send | envoyer | MS Terminology (TBX) | Button « Envoyer à un autre ordinateur ». |
| import | importer, importation | MS Terminology (TBX) | « Importer cette conversation », « Conversations importées ». |
| test import | importation de test | MS Terminology (TBX) "test" + "importer"; wording is ours | Never « simulation » / « dry run ». |
| export | exporter, exportation | MS Terminology (TBX) | Not a UI label now. |
| package | paquet | MS Terminology (TBX): "paquet" and "package" both listed | « le fichier du paquet ». |
| transfer folder | dossier de transfert | built from TBX "dossier" + "transfert" | |
| temporary copy | copie temporaire | TBX has "fichier temporaire"; "copie temporaire" built on it | |
| list of changes (manifest) | liste des modifications | knowledge, not verified online | Not « manifeste » (TBX term for app manifests, too technical). Not « journal » (that is the log). |
| overwrite | remplacer | MS Terminology (TBX): "remplacer" = replace existing data with new data | « Le serveur ne remplace jamais un fichier qu'il possède déjà. » Not « écraser ». |
| upload / download (changes, git push / pull) | envoyer / récupérer les modifications | MS Terminology (TBX): push = "envoyer (push)", pull = "tirage (pull)"; upload = "charger" | « envoyez vos modifications sur GitHub (`git push`) », « récupérez les modifications (`git pull`) ». "récupérer" is ours: "tirer" is not understood by non-programmers. |
| sync, syncing | synchroniser, synchronisation | MS Terminology (TBX) | |
| sync conflict file | fichier en conflit de synchronisation; pill: conflit de synchronisation | MS Terminology (TBX): "conflit de synchronisation" | Pill « {n} conflits de synchronisation » (short form, counts the conflict copies). |
| cloud drive | stockage cloud | MS Terminology (TBX): "cloud storage" = "stockage cloud" | « Attendez la fin de la synchronisation de votre stockage cloud. » « dossier de stockage cloud ». |
| shared folder | dossier partagé | MS Terminology (TBX) | |

### 2. Computers, people, places

| EN term | fr term | source | notes |
|---|---|---|---|
| server | serveur | MS Terminology (TBX) | Tab « Serveur ». In the Guide: « ordinateurs d'Anthropic (serveurs) ». |
| computer | ordinateur | MS Terminology (TBX) | Not « PC » (the server can be a Mac). Exception: « un PC au bureau » in an example. |
| device | appareil | MS Terminology (TBX) | « depuis un autre appareil ». Not « périphérique » (means a peripheral for users). |
| this computer / here | cet ordinateur / ici | knowledge | |
| person ID | ID de personne | MS Terminology (TBX): "ID" | |
| email address | adresse e-mail | MS Terminology (TBX) (France form, with hyphen) | |
| sign in | se connecter | MS Terminology (TBX) | Also used for "connect" (SSH). |
| helper process | processus auxiliaire | MS Terminology (TBX): "processus"; "application auxiliaire" for helper | |
| laptop | portable | MS Terminology (TBX) | « ordinateur portable » once in `status.lid.none`. |
| home folder (server) | dossier personnel | TBX has "dossier de base" | Deviation, see questions-fr.md 7. |
| drive / network drive / drive letter | lecteur / lecteur réseau / lettre de lecteur | MS Terminology (TBX) | |

### 3. Claude Code and Claude Desktop

| EN term | fr term | source | notes |
|---|---|---|---|
| session | session (f.) | MS Terminology (TBX) | Claude Desktop says "session". |
| conversation | conversation (f.) | MS Terminology (TBX) | |
| project | projet (m.) | MS Terminology (TBX): "projet" = set of source files (Visual Studio) | Decided: « projet », not "project". In French there is no clash with a construction project as in Greek. Not the claude.ai "Projects" feature. |
| history | historique (m.) | MS Terminology (TBX) | |
| history folder | dossier d'historique | built from TBX terms | |
| code folder (all projects) | dossier de vos projets | knowledge | `status.codeRoot` « Dossier de vos projets ». The code path of one project: « dossier du code ». |
| Claude Desktop list | la liste à gauche de Claude Desktop; short: la liste de Claude Desktop | STYLE-GUIDE 8 | Never « barre latérale ». |
| record (Claude Desktop) | enregistrement | knowledge, not verified online | « l'enregistrement de Claude Desktop ». |
| archive, archived | archiver, archivée | MS Terminology (TBX) | Desktop labels stay English, bold: **Archive**, Archived > Unarchive. |
| worktree | worktree (m.) | not in TBX | Stays in English, plural « worktrees ». |
| hook | hook (m.) | MS Terminology (TBX): "hook" | Plural « hooks ». |
| presence check | vérification de présence | STYLE-GUIDE 8; TBX "présence" | Buttons « Installer / Supprimer la vérification de présence ». |
| settings | paramètres | MS Terminology (TBX) | Desktop label **Settings** stays. `settings.json` stays. |
| Remote Control | Remote Control (m.) | feature name | Never translated. « Remote Control est activé ». |
| Setup | Configuration | STYLE-GUIDE 6/8; TBX "configuration" = preparing a program to operate | Button and window title « Configuration »; in running text « la configuration ». See questions-fr.md 8. |
| terminal | terminal | MS Terminology (TBX) | |
| repository | dépôt | TBX: "référentiel" (generic), "dépôt distant" (remote repository) | Decided « dépôt », to match « dépôt distant ». See questions-fr.md 5. |
| remote (origin) | dépôt distant | MS Terminology (TBX) | |
| branch | branche | MS Terminology (TBX) | |
| commit | commit (n.) | MS Terminology (TBX) | « font des commits ». |
| pull request | demande de tirage (pull request) | MS Terminology (TBX) | |

### 4. Safety, undo, state

| EN term | fr term | source | notes |
|---|---|---|---|
| backup | sauvegarde | MS Terminology (TBX): "copie de sauvegarde", "Sauvegarde"; verb "sauvegarder" | « Synedria enregistre une sauvegarde ». |
| backups folder | dossier des sauvegardes | built from TBX terms | |
| restore | restaurer | MS Terminology (TBX) | « Restaurer les paramètres précédents ». |
| undo | défaire (button « Défaire ») | TBX: "annuler" | Deviation: « Annuler » is also Cancel, and the undo dialog shows both buttons. See questions-fr.md 1. |
| cancel | Annuler | MS Terminology (TBX) | `app.cancel`. |
| log | journal; fichier journal | MS Terminology (TBX) | « Journal de cette exécution », « Ouvrir les fichiers journaux ». `hook.log` stays. |
| valid | valide | MS Terminology (TBX) | « ce n'est pas un JSON valide ». |
| unencrypted / encrypted | non chiffré / chiffré | knowledge, not verified online (not in TBX) | |
| checksum | somme de contrôle | MS Terminology (TBX) | |

### 5. Verbs for the UI

| EN term | fr term | source | notes |
|---|---|---|---|
| click, double-click, right-click | cliquer sur, double-cliquer sur, cliquer avec le bouton droit sur | MS Terminology (TBX) | Short form in parentheses: « clic droit sur l'icône ». STYLE-GUIDE keeps "click" (MS FR Style Guide prefers « sélectionner »). |
| press (keys) | appuyer sur | MS Terminology (TBX) | Keys: « Entrée » (MS FR Style Guide key table), F5, Windows + R. |
| select / clear (checkbox) | cocher / décocher | MS Terminology (TBX): "cocher" | « Cochez d'abord la case « Je comprends » ». |
| select (projects in a list) | sélectionner | MS Terminology (TBX) | |
| checkbox | case à cocher; short « case » | MS Terminology (TBX) | |
| enter (a value) | entrer | MS Terminology (TBX) | « Entrez votre nom ». |
| type (a command) | taper | MS Learn FR (OpenSSH page: « tapez ») | |
| choose | choisir | MS Terminology (TBX) | |
| open / close | ouvrir / fermer | MS Terminology (TBX) | |
| quit (an app) | quitter complètement | MS Terminology (TBX): "quitter" | Desktop label **Quit** stays. |
| expand | développer | MS Terminology (TBX) | |
| go to the X tab / on the X tab | accéder à l'onglet X / dans l'onglet X | MS FR Style Guide (key table: « Accéder au bouton Démarrer ») | Palette: « Accéder à {page} ». |
| turn on / turn off | activer / désactiver | MS Terminology (TBX) | |
| create | créer | MS Terminology (TBX) | |
| remove / delete | supprimer / supprimer | MS Terminology (TBX) | French uses one verb. See questions-fr.md 10. |
| refresh | Actualiser | MS Terminology (TBX) | |
| copy | Copier | MS Terminology (TBX) | |
| Back / Next / Skip / Finish (wizard) | Précédent / Suivant / Ignorer / Terminer | MS Terminology (TBX): Suivant, Terminer, ignorer; Précédent: knowledge | |
| tab | onglet | MS Terminology (TBX) | |
| Advanced | Options avancées | knowledge, not verified online | |
| theme light / dark | thème clair / sombre | MS Terminology (TBX) | |

### 6. Windows terms and labels (STYLE-GUIDE 5)

Rule: real French Windows label, then the English label in parentheses, in instructions where the user must find the label. Values that Synedria only displays (for example the lid action) are in French only.

| English Windows | Français | source | notes |
|---|---|---|---|
| Power Options | Options d'alimentation | MS Terminology (TBX); third party (ninjaone.com/fr) | verified |
| Change plan settings | Modifier les paramètres du mode | third party (ninjaone.com/fr) | not from Microsoft |
| Change advanced power settings | Modifier les paramètres d'alimentation avancés | third party (ninjaone.com/fr) | not from Microsoft |
| Power plan | Mode de gestion de l'alimentation | MS Terminology (TBX) | verified |
| Power buttons and lid | Boutons d'alimentation et capot | knowledge, not verified online | A web search summary gave « Boutons marche/arrêt et couvercle ». Check on a French Windows. |
| Lid close action | Action de fermeture du capot | knowledge, not verified online | Control Panel page uses « Choisir l'action qui suit la fermeture du capot » (third party). |
| Plugged in / On battery | Sur secteur / Sur batterie | knowledge, not verified online | Third-party guides write « mode sur secteur » / « mode sur batterie ». |
| Do nothing | Ne rien faire | third party (ninjaone.com/fr, justgeek.fr) | |
| Sleep / Hibernate / Shut down | Veille / Veille prolongée / Arrêter | MS Terminology (TBX) | verified as terms |
| Properties / Unblock / Extract All... | Propriétés / Débloquer / Extraire tout... | TBX: Propriétés, débloquer; Extraire tout: knowledge | Not used in en.json now. |
| Desktop (Windows) | Bureau (capital B) | MS Terminology (TBX) | « sur le Bureau ». Never confused with Claude Desktop in French. |
| shortcut | raccourci | MS Terminology (TBX) | |
| OK | OK | MS Terminology (TBX) | |
| Settings > System > Optional features > OpenSSH Client | Paramètres > Système > Fonctionnalités facultatives > Client OpenSSH | MS Learn FR (openssh_install_firstuse): « Fonctionnalités facultatives » | « Client OpenSSH » not verified: the same Learn page writes « OpenSSH Client ». |
| Enter (key) | Entrée | MS FR Style Guide (keyboard table) | STYLE-GUIDE 9 says keys stay English; see questions-fr.md 6. |
| notification area / clock | à côté de l'horloge | STYLE-GUIDE 12 | The arrow **^** is not named. |

---

## Português (Brasil) (pt-BR)

Used for `pt-BR.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: **você**, verbs in the third person singular. Instructions in the imperative of "você" ("Clique", "Escolha", "Insira", "Pressione"); buttons and headings in the infinitive ("Copiar", "Mover o histórico agora"). See `questions-pt-BR.md`, decision 0.
Readers in Portugal also use this file: pt-BR terms are kept (Microsoft pt-BR), but Brazil-only slang is avoided ("celular" -> "telefone", no "galera", "beleza", "a gente").

Sources, abbreviated in the table:

- **MS-Term BR**: Microsoft Terminology Collection, file `PORTUGUESE (BRAZIL).tbx` (export of 6 Nov 2024), from `MicrosoftTermCollection.zip` downloaded on 7 Dec 2026 from the link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology, searched locally. Verified online.
- **MS-Term PT**: the same collection, `PORTUGUESE (PORTUGAL).tbx`, used only to note where Portugal differs.
- **MS-SG**: Microsoft Portuguese (Brazil) Style Guide, `por-bra-StyleGuide.pdf` (https://aka.ms/portuguese-brazil-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn pt-br**: https://learn.microsoft.com/pt-br/windows-server/administration/openssh/openssh_install_firstuse, read on 7 Dec 2026.
- **Knowledge**: knowledge, not verified online.
- **STYLE-GUIDE**: Synedria `docs/STYLE-GUIDE.md`. It wins where it differs from Microsoft.

### General decisions

| Decision | Reason |
|---|---|
| Address "você"; imperative "Clique", "Insira"; buttons in infinitive | MS-SG 2.2.1 ("Address the user directly using second person pronoun"), 3.1 (imperative / infinitive forms). |
| Done (message) = **Pronto.**; Done (button) = **Concluído** | MS-SG 2.2.1 ("Pronto para começar"); MS-Term BR (Done = Concluído). |
| Try again = **Tente novamente.** | MS-SG 2.2.1 example. |
| Could not = "O Synedria não conseguiu ..." | MS-SG 5.6.2 gives "Não é possível / Não foi possível", but STYLE-GUIDE 3 wants a program as the subject. |
| Quotes in plain text: straight "..." | MS-SG 4.1.12 "Quotation marks": follow the source. |
| Product names with the article: **o** Synedria, **o** Claude Code, **o** Claude Desktop, **o** GitHub, **o** Remote Control, **o** pCloud | MS-SG 4.1.4 (unlocalized names take an article). |
| Capitalization: as the source (sentence case) | MS-SG 4.1.5. |
| Plural of English loan words: "hooks", "commits", "branches", "worktrees" | Common pt-BR usage; MS-Term BR "branch". |
| Gender-neutral "Boas-vindas ao Synedria", "todas as pessoas do grupo" | MS-SG 3.1 (avoid gender bias). |
| Key names: **Enter**, **Windows + R**, **F5** | STYLE-GUIDE 9; MS-SG 5.6.4 also writes "Enter". |

### 1. Transfer, move and the words around them

| EN term | pt-BR term | source | notes |
|---|---|---|---|
| transfer (n., v.) | transferência, transferir | MS-Term BR | Between computers only (`transfer.*`, `server.*`). Page header "Transferir para o servidor". Never "mover". |
| move (v.), move (n.) | mover, movimentação | MS-Term BR (move = mover) | Same computer only (`move.*`). Tab "Mover histórico". List "Movimentações anteriores". |
| send | enviar | MS-Term BR | Button "Enviar para outro computador". |
| import | importar, importação | MS-Term BR | "Importar esta conversa", "Conversas importadas". |
| test import | importação de teste | MS-Term BR ("test run" = execução de teste) | Never "simulação" or "dry run". |
| export | exportar | MS-Term BR | Not a UI label now. |
| package | pacote | MS-Term BR | "o arquivo do pacote". |
| transfer folder | pasta de transferência | built from MS-Term BR | |
| temporary copy | cópia temporária | MS-Term BR ("temporary file" = arquivo temporário) | |
| list of changes (manifest) | lista de alterações | knowledge, not verified online | Not "manifesto", not "log". |
| overwrite | substituir | MS-Term BR (overwrite = substituir) | "O servidor nunca substitui um arquivo que já tem." Same verb as "replace" (button "Substituir minha cópia"); the meaning is the same. |
| upload / download (changes) | enviar para o GitHub / baixar | MS-Term BR (download = baixar; upload = carregar, upload) | "carregar" not used: "Carregando..." is "Loading...". Noun: "Envio ao GitHub (detalhes)". Command in `<code>` after the words. See questions 5. |
| sync, syncing | sincronizar, sincronização | MS-Term BR | |
| sync conflict file | arquivo de conflito de sincronização; pill "{n} conflitos de sincronização" | MS-Term BR (sync conflict = conflito de sincronização) | Pill shortened. |
| cloud drive | armazenamento em nuvem | MS-Term BR (cloud storage = armazenamento em nuvem) | "pasta do armazenamento em nuvem". PT: "armazenamento na nuvem". |
| shared folder | pasta compartilhada | MS-Term BR | PT: "pasta partilhada". |

### 2. Computers, people, places

| EN term | pt-BR term | source | notes |
|---|---|---|---|
| server | servidor | MS-Term BR | Guide: "computadores (servidores) da Anthropic". |
| computer | computador | MS-Term BR | Not "PC" (the server can be a Mac). Exception: "um PC no escritório" in an example. |
| device | dispositivo | MS-Term BR | "Acesso de outro dispositivo". |
| phone | telefone | MS-Term BR (phone = telefone) | Not "celular" (Brazil) or "telemóvel" (Portugal): "telefone" reads right in both. |
| laptop | notebook | MS-Term BR (laptop = notebook) | PT: "portátil". See questions 4. |
| this computer / here | este computador / aqui | knowledge | |
| person ID | ID de pessoa | MS-Term BR ("ID") | |
| email address | endereço de email | MS-Term BR (no hyphen) | |
| sign in | entrar | MS-Term BR (sign in = entrar) | Also for SSH: "ssh myserver entra sem pedir senha". PT: "iniciar sessão". |
| helper process | processo auxiliar | MS-Term BR (process = processo) | |
| home folder (server) | pasta pessoal | knowledge (macOS term) | MS-Term BR "pasta base" is for Windows Server home folders. |
| link (URL, symlink) | link, vínculo | MS-Term BR (link = link, vínculo; symbolic link = link simbólico) | "link" for URL and symlink, "vínculo" for the Remote Control link and links between messages. |

### 3. Claude Code and Claude Desktop

| EN term | pt-BR term | source | notes |
|---|---|---|---|
| session | sessão | MS-Term BR | Plural "sessões". "sessão de Code", "sessão na nuvem". |
| conversation | conversa | MS-Term BR (conversation = conversa) | PT also "conversação"; "conversa" reads right in both. |
| project | projeto | MS-Term BR | Not "Projects" of claude.ai. |
| history | histórico | MS-Term BR | |
| history folder | pasta do histórico | built from MS-Term BR | |
| code folder | pasta dos seus projetos; code path of one project: "pasta do código" | knowledge | |
| Claude Desktop list | a lista à esquerda no Claude Desktop; short "a lista do Claude Desktop" | STYLE-GUIDE 8 | Never "barra lateral". |
| record (Claude Desktop) | entrada | MS-Term BR (entry = entrada) | Not "registro" (log). |
| archive, archived | arquivar, arquivada | MS-Term BR | Desktop labels **Archive**, Archived > Unarchive stay English. |
| worktree | worktree (o) | not in MS-Term BR | Stays English. |
| hook | hook (o hook, os hooks) | Claude Code term | MS-Term BR "gancho" not used: nobody says it for Claude Code. |
| presence, presence check | presença, verificação de presença | MS-Term BR (presence = presença) | Feminine: pills "instalada", "ativada". |
| settings | configurações | MS-Term BR | Desktop label **Settings** stays. PT: "definições". |
| Remote Control | Remote Control (o) | feature name | Never translated. |
| Setup | Configuração inicial | MS-Term BR (setup = configuração), decision | "Configuração" alone is also "settings". See questions 1. |
| terminal | terminal (o) | MS-Term BR | |
| repository | repositório | MS-Term BR | |
| remote (origin) | remoto (n.) | MS-Term BR (remote repository = repositório remoto) | "repositório git com remoto", pill "sem remoto". |
| branch | branch (o) | MS-Term BR (branch = branch, ramificação) | Kept English, as GitHub pt-BR users say it. |
| commit | commit | MS-Term BR (commit, fazer commit) | |
| pull request | pull request | MS-Term BR | |
| memory | anotações (memory) | STYLE-GUIDE 8 | Folder name `memory` stays. |
| local | local | MS-Term BR | Desktop label **Local** stays. |
| cloud session | sessão na nuvem | MS-Term BR (cloud = nuvem) | Desktop label **Cloud** stays. |
| clone | clonar | MS-Term BR | |
| tab | guia | MS-Term BR (tab = guia) | PT: "separador". The Guide tab is "Instruções", see questions 2. |
| card | cartão | MS-Term BR | |
| theme light / dark | tema claro / escuro | MS-Term BR | |

### 4. Safety, undo, state

| EN term | pt-BR term | source | notes |
|---|---|---|---|
| backup | backup (o); verb "salvar um backup", "fazer um backup" | MS-Term BR (backup, back up = fazer backup) | PT: "cópia de segurança". |
| backups folder | pasta de backups | built from MS-Term BR | |
| restore | restaurar | MS-Term BR | Button "Restaurar as configurações anteriores". |
| undo | desfazer | MS-Term BR | Button "Desfazer". PT: "anular". |
| cancel | Cancelar | MS-Term BR | |
| log | log, arquivo de log | MS-Term BR (log file = arquivo de log) | "Log desta execução". `hook.log` stays. |
| valid | válido | MS-Term BR | "não é um JSON válido". |
| unencrypted | sem criptografia | MS-Term BR (encrypt = criptografar) | |
| checksum | soma de verificação | MS-Term BR | |

### 5. Verbs for the UI

| EN term | pt-BR term | source | notes |
|---|---|---|---|
| click, double-click, right-click | clique em, clique duas vezes em, clique com o botão direito em | MS-Term BR | STYLE-GUIDE keeps "click". |
| press (keys) | pressione | MS-SG (example "pressione Enter") | Keys only. |
| select / clear (checkbox) | marque / desmarque | MS-Term BR (select = marcar; clear = desmarcar) | "Primeiro marque a caixa de seleção "Entendi"." |
| select (from a list) | selecione | MS-Term BR | "Selecione os projetos". |
| checkbox | caixa de seleção | MS-Term BR | |
| enter | insira | MS-Term BR (enter = inserir) | "Insira seu nome". |
| type | digite | MS-Term BR (type = digitar) | "digite <code>ssh myserver</code>". |
| choose | escolha | MS-Term BR | |
| open / close | abra / feche | MS-Term BR | |
| quit | encerre por completo | MS-Term BR (quit = encerrar) | Desktop label **Quit** stays. "Fechar a janela não basta." |
| expand | expanda | MS-Term BR | |
| go to the X tab, on the X tab | vá para a guia X, na guia X | MS-Term BR (tab = guia) | |
| turn on / turn off | ativar / desativar | MS-Term BR | |
| create | criar | MS-Term BR | |
| remove / delete | remover / excluir | MS-Term BR | |
| install / uninstall | instalar / remover | MS-Term BR, STYLE-GUIDE 8 | Button "Remover a verificação de presença", not "Desinstalar". |
| add | adicionar | MS-Term BR | |
| refresh | Atualizar | MS-Term BR | |
| copy / paste | Copiar / colar | MS-Term BR | |
| Back / Next / Skip / Finish | Voltar / Avançar / Ignorar / Concluir | MS-Term BR | |
| Advanced | Avançado | MS-Term BR | |

### 6. Windows terms and labels (STYLE-GUIDE 5)

In pt-BR.json: Portuguese Windows label in bold, then the English label in parentheses (not bold).

| English Windows | pt-BR (Windows) | source | notes |
|---|---|---|---|
| Power Options | Opções de Energia | MS-Term BR | verified |
| Power plan | Plano de energia | MS-Term BR | verified |
| Change plan settings | Alterar configurações do plano | knowledge, not verified online | |
| Change advanced power settings | Alterar configurações de energia avançadas | knowledge, not verified online | |
| Power buttons and lid | Botões de energia e tampa | knowledge, not verified online | |
| Lid close action | Ação de fechamento da tampa | knowledge, not verified online | |
| When I close the lid: | Ao fechar a tampa: | knowledge, not verified online | Not used as a label; `status.sleep.lid` is ours. |
| Plugged in / On battery | Conectado / Na bateria | knowledge, not verified online | In sentences and pills: "na tomada". |
| Do nothing / Sleep / Hibernate / Shut down | Nada a fazer / Suspender / Hibernar / Desligar | MS-Term BR (Sleep = suspender, Hibernate = hibernar, Shut down = Desligar); "Nada a fazer": knowledge, not verified online | |
| sleep (n.), go to sleep | suspensão, entrar em suspensão | MS-Term BR | Never "dormir". |
| Properties / Unblock / Extract All... | Propriedades / Desbloquear / Extrair Tudo... | MS-Term BR (Propriedades, desbloquear); Extrair Tudo: knowledge | Not used in en.json now. |
| Desktop (Windows) | área de trabalho (do Windows) | MS-Term BR | Never "Desktop" alone. |
| shortcut | atalho | MS-Term BR | |
| OK | OK | MS-Term BR | |
| Settings > System > Optional features > OpenSSH Client | Configurações > Sistema > Recursos Opcionais > Cliente OpenSSH | MS Learn pt-br ("Recursos Opcionais", "Cliente OpenSSH"); Configurações: MS-Term BR; Sistema: knowledge | |
| Enter key, Windows key | Enter, tecla Windows | MS-SG 5.6.4 | pt-BR.json writes "Windows + R". |
| network drive | unidade de rede | MS-Term BR | |
| drive letter | letra da unidade | MS-Term BR | |
| notification area / clock | ao lado do relógio | MS-Term BR (clock = relógio) | The arrow **^** is not named. |
| lid | tampa | knowledge | |

---

## Italiano (it)

Used for `it.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms above.
Form of address: **tu** (see `questions-it.md`, decision 0).

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `ITALIAN.tbx` (export of 6 Nov 2024), from the collection zip linked on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology, searched locally on 7 Dec 2026.
- **MS-SG**: Microsoft Italian Localization Style Guide (`ita-ita-StyleGuide.pdf`, from https://aka.ms/italian-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn it-it**: Italian Microsoft Learn page "Introduzione a OpenSSH per Windows" (openssh_install_firstuse), read on 7 Dec 2026.
- **Knowledge**: knowledge, not verified online.

Typography (MS-SG 4.1.12): straight double quotes "..." around quoted labels in plain text (MS-SG accepts following the English source); straight apostrophe ' (the Ctrl+K menu filters with plain `indexOf`); no em dash; lowercase after a colon on the same line; only the first word of a UI label has a capital (MS-SG 4.1.5). English loan words have no plural ending (MS-SG 4.1.9: "i file", "gli hook", "i worktree").

### 1. Transfer, move and the words around them

| EN term | it term | source | notes |
|---|---|---|---|
| transfer (n., v.) | trasferimento, trasferire | MS-Term ("transfer" = trasferire, trasferimento) | Between computers only. Page header: "Trasferimento sul server". Never "spostare" for this. |
| move (v., n.) | spostare, spostamento | MS-Term ("move" = spostare: only one copy remains) | Same computer only. Tab "Sposta cronologia". List "Spostamenti precedenti". |
| send | inviare | MS-Term | Button "Invia a un altro computer". |
| import | importare, importazione | MS-Term | "Importa questa conversazione", "Conversazioni importate". |
| test import | importazione di prova | MS-Term "test" = test/testare; wording is ours | Never "simulazione", never "dry run". See questions-it.md 4. |
| export | esportare, esportazione | MS-Term | Not a UI label now. |
| package | pacchetto | MS-Term | "il file del pacchetto". |
| transfer folder | cartella di trasferimento | built from MS-Term (cartella + trasferimento) | |
| temporary copy | copia temporanea | built on MS-Term "file temporaneo" | |
| list of changes (manifest) | elenco delle modifiche | Knowledge | Not "manifesto" (MS-Term, app manifests). Not "log". |
| overwrite | sovrascrivere | MS-Term | "Il server non sovrascrive mai un file che ha già." |
| upload / download (changes) | caricare / scaricare (le modifiche) | MS-Term ("upload" = caricare / caricamento; "download" = scaricare) | "carica le tue modifiche su GitHub (`git push`)". |
| sync, syncing | sincronizzare, sincronizzazione | MS-Term | "Aspetta che l'unità cloud finisca la sincronizzazione." |
| sync conflict file | conflitto di sincronizzazione (pill); copia di un file in conflitto (text) | MS-Term ("sync conflict" = conflitto di sincronizzazione) | Pill "{n} conflitti di sincronizzazione", as FR. |
| cloud drive | unità cloud | built from MS-Term "unità" (drive) + "cloud"; MS-Term "cloud storage" = archiviazione nel cloud | Short and parallel to "unità di rete". See questions-it.md 6. |
| shared folder | cartella condivisa | MS-Term | |

### 2. Computers, people, places

| EN term | it term | source | notes |
|---|---|---|---|
| server | server (m., plural invariable) | MS-Term | Tab "Server". Guide: "computer di Anthropic (server)". |
| computer | computer (m., invariable) | MS-Term | Not "PC" (the server can be a Mac). Exception: "un PC in ufficio" in an example. |
| device | dispositivo | MS-Term | "da un altro dispositivo". |
| phone | telefono | MS-SG 2.1.3 (cellulare is the short form of telefono cellulare) | "dal telefono". |
| laptop | portatile | MS-Term | |
| this computer / here | questo computer / qui | Knowledge | |
| person ID | ID persona | MS-Term ("ID") | |
| email address | indirizzo e-mail | MS-Term; MS-SG 2.1.3 | |
| sign in | accedere | MS-Term | Also for SSH: "ssh {host} deve accedere subito". |
| helper process | processo di supporto | MS-Term ("process" = processo; "helper DC" = controller di dominio di supporto) | |
| home folder (server) | cartella home | MS-Term has "home directory" | See questions-it.md 7. |
| drive / network drive / drive letter | unità / unità di rete / lettera di unità | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | it term | source | notes |
|---|---|---|---|
| session | sessione (f.) | MS-Term | "sessione Code", "sessioni nel cloud". |
| conversation | conversazione (f.) | MS-Term | |
| project | progetto | MS-Term ("set of source files") | Not the claude.ai "Projects" feature. |
| history | cronologia | MS-Term ("history" = cronologia) | |
| history folder | cartella della cronologia | built from MS-Term | |
| code folder | cartella con i tuoi progetti; cartella del codice | Knowledge | `status.codeRoot` "Cartella con i tuoi progetti". |
| Claude Desktop list | l'elenco a sinistra in Claude Desktop; short: l'elenco di Claude Desktop | STYLE-GUIDE 8; MS-Term "list" = elenco | Never "barra laterale" (MS-Term for sidebar). |
| record (Claude Desktop) | voce | MS-Term ("entry" = voce) | "la voce di Claude Desktop". Not "record" (database term). |
| archive, archived | archiviare, archiviata | MS-Term | Desktop labels stay English, bold: **Archive**, Archived > Unarchive. |
| worktree | worktree (m., invariable) | Knowledge (not in MS-Term) | |
| hook | hook (m., invariable) | MS-Term | "4 hook". |
| presence, presence check | presenza, controllo di presenza | MS-Term ("presence" = presenza) | Tab "Presenza". Buttons "Installa / Rimuovi il controllo di presenza". |
| settings | impostazioni | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control (m.) | feature name | Never translated. "Remote Control è attivo". |
| Setup | Configurazione | MS-Term ("setup" = configurazione / installazione; "set up" = configurare) | No article when it names the window/button: "Avvia Configurazione", "in Configurazione". See questions-it.md 3. |
| terminal | terminale | MS-Term | |
| notes (memory) | note (memory) | Knowledge | Server warnings "{n} note" use the same word. |
| repository | repository (m., invariable) | MS-Term | |
| remote (origin) | remoto (repository remoto) | MS-Term ("remote" = repository remoto) | Pill "senza remoto, nessun controllo". |
| branch | branch (m., invariable) | MS-Term (both "ramo" and "branch" listed) | Kept as the Greek and German files keep it. |
| commit | commit | MS-Term | "fare commit". |
| pull request | richiesta pull (pull request) | MS-Term | |
| clone | clonare | MS-Term | |
| theme | tema | MS-Term | "Tema: chiaro / scuro / come Windows". |
| tab (page area) | scheda | MS-Term | Browser tab: "scheda del browser". |
| card | riquadro | Knowledge | Not "scheda" (MS-Term), because "scheda" is the tab. |
| button | pulsante | MS-Term | |

### 4. Safety, undo, state

| EN term | it term | source | notes |
|---|---|---|---|
| backup | backup (m.); verb: salvare un backup, eseguire un backup | MS-Term ("backup", "copia di backup"; "back up" = eseguire un backup) | "Synedria salva un backup". |
| backups folder | cartella dei backup | built from MS-Term | |
| restore | ripristinare | MS-Term | "Ripristina le impostazioni precedenti". |
| undo | Annulla operazione (button); annullare (verb) | MS-Term ("undo" = annullare) | "Annulla" alone is also Cancel, and both show in one dialog. See questions-it.md 1. |
| cancel | Annulla | MS-Term | `app.cancel`. |
| log | log; file di log | MS-Term ("log" = log, registro; "log file" = file di log) | "Log di questa esecuzione", "Apri i file di log". `hook.log` stays. |
| valid | valido | MS-Term | "non è JSON valido". |
| unencrypted / encrypted | non crittografato / crittografato | MS-Term ("encrypt" = crittografare) | |
| checksum | checksum | MS-Term | |

### 5. Verbs for the UI

| EN term | it term | source | notes |
|---|---|---|---|
| click, double-click, right-click | fare clic su, fare doppio clic su, fare clic con il pulsante destro del mouse su | MS-Term; MS-SG 2.2.4 ("fai clic su Annulla") | Imperative "fai clic su". |
| press (keys) | premere | Knowledge | Keys: "INVIO" (MS-SG 4.1.5), F5, Windows + R. See questions-it.md 5. |
| select / clear (checkbox) | selezionare / deselezionare | MS-Term ("clear" = deselezionare) | "Seleziona prima la casella di controllo "Ho capito"". |
| checkbox | casella di controllo | MS-Term | |
| enter (a value) | inserire | MS-SG 2.2.4 ("devi inserire il codice Product Key"); MS-Term gives "immettere" | Everyday word, as MS-SG 2.1.2 asks. |
| type (a command) | digitare | MS Learn it-it ("digitare Funzionalità facoltative") | |
| choose | scegliere | MS-Term | |
| open / close | aprire / chiudere | MS-Term | |
| quit (an app) | chiudere completamente | MS-Term ("quit" = esci) | Desktop label **Quit** stays. |
| expand | espandere | MS-Term | |
| go to the X tab / on the X tab | vai alla scheda X / nella scheda X | MS-Term "scheda" | Palette: "Vai a {page}". |
| turn on / turn off | attivare / disattivare | MS-Term ("turn on" = abilitare; "attivare" used for features in Windows) | Computer power: acceso / spento. |
| create | creare | MS-Term | |
| remove / delete | rimuovere / eliminare | MS-Term | "Rimuovi il controllo di presenza"; "Eliminala sul server". |
| refresh | Aggiorna | MS-Term ("refresh" = aggiornare) | |
| copy | Copia | MS-Term | |
| Back / Next / Skip / Finish (wizard) | Indietro / Avanti / Ignora / Fine | MS-Term | |
| Advanced | Avanzate | Knowledge (MS-Term lists "Avanzata" for an Azure option) | |

### 6. Windows labels (STYLE-GUIDE 5)

In instructions: Italian label, then the English label in parentheses.

| English Windows | Italiano | source | notes |
|---|---|---|---|
| Power Options | Opzioni risparmio energia | MS-Term (Control Panel icon) | verified as a Microsoft term |
| Power plan | combinazione per il risparmio di energia | MS-Term | verified as a Microsoft term |
| Change plan settings | Modifica impostazioni combinazione | Knowledge | not verified |
| Change advanced power settings | Cambia impostazioni avanzate di risparmio energia | Knowledge | not verified |
| Power buttons and lid | Pulsanti di alimentazione e coperchio | Knowledge | not verified |
| Lid close action | Operazione di chiusura coperchio | Knowledge | not verified. A Microsoft Learn hardware page says "Azione di chiusura interruttore coperchio" (OEM docs, not the UI). |
| Plugged in / On battery | Alimentazione da rete / Alimentazione a batteria | Knowledge | not verified |
| Do nothing | Non intervenire | Knowledge | not verified |
| Sleep / Hibernate / Shut down | Sospensione / Ibernazione / Arresta il sistema | MS-Term (sospensione, ibernazione, arrestare) | "Arresta il sistema": knowledge |
| Properties / Unblock / Extract All... | Proprietà / Annulla blocco / Estrai tutto... | MS-Term: Proprietà; others knowledge | Not used in en.json now. |
| Desktop (Windows) | desktop | MS-Term | Always "desktop di Windows" or "sul tuo desktop", never "Desktop" alone. |
| shortcut | collegamento | MS-Term | "Crea un collegamento a Synedria sul desktop di Windows". |
| OK | OK | MS-Term | |
| Settings > System > Optional features > OpenSSH Client | Impostazioni > Sistema > Funzionalità facoltative > Client OpenSSH | MS Learn it-it ("Funzionalità facoltative", "Client OpenSSH") | The same page also writes "OpenSSH Client". |
| Enter (key) | INVIO | MS-SG 4.1.5 | See questions-it.md 5. |
| notification area / clock | accanto all'orologio | STYLE-GUIDE 12 | The arrow **^** is not named. |

---

## Nederlands (nl)

Used for `nl.json` (7 Dec 2026, machine translation, not yet reviewed by a person). One Dutch for the Netherlands and Belgium (the Microsoft terms below are marked "NLD, BEL" in the TBX). Translated from the English terms of GLOSSARY.md.
Form of address: **u** (see `questions-nl.md`, decision 0). Buttons and headings in the infinitive at the end ("Instellingen opslaan", "Geschiedenis nu verplaatsen"), instructions in the imperative ("Klik op", "Kies", "Voer ... in"), as in the Microsoft Dutch Style Guide examples.

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `DUTCH.tbx` (export of 6 Nov 2024), downloaded on 7 Dec 2026 from the link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology (`MicrosoftTermCollection.zip`) and searched locally.
- **MS-SG**: Microsoft Dutch Style Guide (`nld-nld-StyleGuide.pdf`, from https://aka.ms/dutch-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn nl-nl**: Dutch Microsoft Learn page "OpenSSH voor Windows installeren" (openssh_install_firstuse), read on 7 Dec 2026.
- **Third-party**: ASUS Dutch support pages (asus.com/nl/support/FAQ/1044699 and 1044624) that quote Dutch Windows labels. Read online, but not Microsoft.
- **Knowledge**: knowledge, not verified online.

### 1. Transfer, move and the words around them

| EN term | nl term | source | notes |
|---|---|---|---|
| transfer (n., v.) | overdracht, overbrengen | MS-Term ("transfer" = overdracht, overbrengen) | Between computers only. Page header "Overbrengen naar de server". Button "Nu overbrengen". Never "verplaatsen". |
| move (v., n.) | verplaatsen, verplaatsing | MS-Term ("move" = verplaatsen) | Same computer only. Tab "Geschiedenis verplaatsen". List "Eerdere verplaatsingen". |
| send | verzenden | MS-Term | Button "Naar andere computer verzenden". |
| import | importeren, import | MS-Term | "Dit gesprek importeren", "Geïmporteerde gesprekken". |
| test import | testimport | MS-Term ("test" = test) + "import"; compound per MS-SG 4.1.6 | Never "proefdraaien" or "dry run". |
| export | exporteren | MS-Term | Not a UI label. |
| package | pakket; pakketbestand | MS-Term | |
| transfer folder | overdrachtsmap | composed from MS-Term (overdracht + map) | |
| temporary copy | tijdelijke kopie | MS-Term ("temporary file" = tijdelijk bestand) | |
| list of changes (manifest) | lijst met wijzigingen | Knowledge | Not "manifest" (MS-Term, too technical), not "logboek". |
| overwrite | overschrijven | MS-Term | |
| upload / download (changes) | uploaden / downloaden | MS-Term | "Upload eerst uw wijzigingen naar GitHub (`git push`)". Noun "upload". |
| sync, syncing | synchroniseren, synchronisatie | MS-Term | "Wacht tot uw cloudopslag klaar is met synchroniseren." |
| sync conflict file | conflictbestand; pill "{n} synchronisatieconflicten" | MS-Term ("sync conflict" = synchronisatieconflict) | The pill counts the conflict copies. The hint `sessions.hint.conflicts` explains them. |
| cloud drive | cloudopslag | MS-Term ("cloud storage" = cloudopslag) | "map in cloudopslag". |
| shared folder | gedeelde map | MS-Term | Presence field "Gedeelde aanwezigheidsmap". |

### 2. Computers, people, places

| EN term | nl term | source | notes |
|---|---|---|---|
| server | server | MS-Term | Guide: "computers (servers) van Anthropic". Refers to it as "hij" (de server). |
| computer | computer | MS-Term; MS-SG 2.1.2 ("computer for situations about PCs and Macs") | Not "pc", because the server can be a Mac. Exception: "een pc op kantoor" in an example. |
| device | apparaat | MS-Term | "vanaf een ander apparaat". |
| phone | telefoon | MS-Term | |
| laptop | laptop | MS-Term | |
| this computer / here | deze computer / hier | Knowledge | |
| person ID | persoons-id | MS-Term ("ID" = id, lowercase) | |
| email address | e-mailadres | MS-Term | |
| sign in | aanmelden | MS-Term | "zich aanmelden". |
| helper process | hulpproces | MS-Term ("process" = proces) | |
| home folder (server) | thuismap | Knowledge (macOS Dutch term) | MS-Term "home folder" = basismap is the Windows Server term. See questions-nl.md 6. |
| link (URL, symlink) | koppeling | Knowledge (standard Microsoft Dutch) | |

### 3. Claude Code and Claude Desktop

| EN term | nl term | source | notes |
|---|---|---|---|
| session | sessie | MS-Term | "Code-sessie", "cloudsessie". |
| conversation | gesprek | MS-Term ("conversation" = gesprek, 3 of 4 entries) | Not "conversatie". |
| project | project | MS-Term | Not "Projects" of claude.ai. |
| history | geschiedenis | MS-Term ("history" = geschiedenis; "chat history" = chatgeschiedenis) | |
| history folder | geschiedenismap | composed from MS-Term | |
| code folder | map met uw projecten; codemap | Knowledge | `status.codeRoot` "Map met uw projecten". |
| Claude Desktop list | de lijst links in Claude Desktop; short: de lijst van Claude Desktop | STYLE-GUIDE 8 | Never "zijbalk". |
| record (Claude Desktop) | vermelding | MS-Term ("entry" = vermelding) | Not "record" (database term). |
| archive, archived | archiveren, gearchiveerd | MS-Term | Desktop labels **Archive**, Archived > Unarchive stay English. |
| worktree | worktree | not in MS-Term | Stays English, plural "worktrees". |
| hook | hook (de hook, de hooks) | not in MS-Term | Claude Code term. Buttons name the result: "Aanwezigheidscontrole". |
| presence, presence check | aanwezigheid, aanwezigheidscontrole | MS-Term ("presence" = aanwezigheid) | Tab "Aanwezigheid". Buttons "Aanwezigheidscontrole installeren / verwijderen". |
| settings | instellingen | MS-Term | Desktop label **Settings** stays. One setting = "instelling". |
| Remote Control | Remote Control | feature name | Never translated. MS-Term "remote control" = extern beheer is not used. |
| Setup | Configuratie | MS-Term ("setup" = installatie, configuratie) | Not "Installatie" (nothing is installed by the wizard itself), not "Instellen" (too close to "Instellingen"). See questions-nl.md 1. |
| terminal | terminal | MS-Term | |
| repository | repository (de repository, repository's) | MS-Term has "opslagplaats" | Kept English, as git term (STYLE-GUIDE 9). See questions-nl.md 2. |
| remote (origin) | remote | MS-Term "remote" = extern | Kept English, explained as "kopie op GitHub". |
| branch | branch | MS-Term has "vertakking" | Kept English (STYLE-GUIDE 9). Main branch = "hoofdbranch". See questions-nl.md 2. |
| commit | commit, commits | MS-Term has "doorvoeren" (verb) | Kept English. |
| pull request | pull request | MS-Term has "pull-aanvraag" | Kept English (STYLE-GUIDE 9). |
| clone | klonen | MS-Term | |
| memory | notities (memory) | MS-Term ("note" = notitie) | Folder name `memory` stays. Server warnings "{n} notes" = "opmerkingen". |
| local | lokaal | MS-Term | Desktop label **Local** stays. |
| cloud session | cloudsessie | MS-Term ("cloud" = cloud) | Desktop label **Cloud** stays. |
| theme | thema (licht / donker) | MS-Term | |
| tab | tabblad | MS-Term | Browser tab: "browsertabblad". |
| card | kaart | MS-Term | |
| button | knop | Knowledge (standard Microsoft Dutch) | |

### 4. Safety, undo, state

| EN term | nl term | source | notes |
|---|---|---|---|
| backup | back-up; verb: een back-up maken | MS-Term | "Synedria maakt een back-up". |
| backups folder | back-upmap | composed from MS-Term | |
| restore | herstellen | MS-Term | Button "Vorige instellingen herstellen". |
| undo | ongedaan maken | MS-Term | Button "Ongedaan maken". |
| cancel | Annuleren | MS-Term | `app.cancel`. |
| log | logboek; log files = logboekbestanden | MS-Term | "Logboek van deze uitvoering". `hook.log` stays. |
| valid | geldig | MS-Term | "geen geldige JSON". |
| unencrypted | niet-versleuteld | MS-Term ("encrypt" = versleutelen) | |
| checksum | controlesom | MS-Term | |
| Done (message prefix) | Gereed. | MS-Term ("Done" = Gereed) | |
| Try again | Probeer het opnieuw. | MS-Term ("retry" = opnieuw proberen) | |

### 5. Verbs for the UI

| EN term | nl term | source | notes |
|---|---|---|---|
| click, double-click, right-click | klikken op, dubbelklikken op, klikken met de rechtermuisknop op | MS-Term | STYLE-GUIDE keeps "click". |
| press (keys) | drukken op | MS-SG 4.1.14 example ("Druk op Ctrl+Home") | Keys: Enter, Windows + R, F5 (MS-SG 5.5.4: "Enter" stays Enter). |
| select / clear (checkbox) | inschakelen / uitschakelen (het selectievakje) | Knowledge (standard Microsoft Dutch) | "Schakel eerst het selectievakje ‘Ik begrijp het’ in." |
| select (from a list) | selecteren | MS-Term | |
| checkbox | selectievakje | MS-Term ("check box") | |
| enter (a value) | invoeren | MS-Term | "Voer uw naam in". |
| type (a command) | typen | MS-Term | "typ <code>ssh myserver</code>". |
| choose | kiezen | MS-Term; MS-SG 2.1.2 ("use kiezen instead of selecteren for a choice") | |
| open / close | openen / sluiten | MS-Term | |
| quit (an app) | volledig afsluiten | MS-Term ("exit" = afsluiten) | Desktop label **Quit** stays. |
| expand | uitvouwen | MS-Term | |
| go to the X tab / on the X tab | ga naar het tabblad X / op het tabblad X | MS-Term ("tab" = tabblad) | |
| turn on / turn off | inschakelen / uitschakelen | MS-Term | |
| create | maken | MS-Term | |
| remove / delete | verwijderen / verwijderen | MS-Term | Dutch uses one verb, as French. |
| install / uninstall | installeren / verwijderen | MS-Term | Button "Aanwezigheidscontrole verwijderen" (STYLE-GUIDE 8). |
| refresh | Vernieuwen | MS-Term | |
| copy / paste | Kopiëren / plakken | MS-Term | |
| Back / Next / Skip / Finish | Vorige / Volgende / Overslaan / Voltooien | MS-Term (Volgende, overslaan, Voltooien); "Vorige": knowledge (MS-Term lists "Terug") | "Vorige" pairs with "Volgende" as in Windows wizards. |
| Advanced | Geavanceerd | MS-Term | |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: Dutch label, then the English label in parentheses (in HTML keys the English label is not bold).

| English Windows | Nederlands (Windows) | source | notes |
|---|---|---|---|
| Power Options | Energiebeheer | MS-Term | Control Panel title. |
| Change plan settings | Schema-instellingen wijzigen | Third-party (ASUS 1044699) | |
| Change advanced power settings | Geavanceerde energie-instellingen wijzigen | Third-party (ASUS 1044699) | |
| Power plan | Energiebeheerschema | MS-Term | |
| Plugged in / On battery | Aangesloten / Op batterij | Third-party (ASUS 1044624, power button page) | Not verified in the advanced dialog lines. |
| Sleep / Hibernate (state) | Slaapstand / Sluimerstand | MS-Term | |
| Power buttons and lid | Aan/uit-knoppen en deksel | Knowledge, not verified online | A Coolblue page title list (third party, read through a search summary only) shows "Aan/uit-knoppen en deksel". Check on screen. |
| Lid close action | Actie bij sluiten van deksel | Knowledge, not verified online | Check on screen. |
| Do nothing / Sleep / Hibernate / Shut down | Niets doen / Slaapstand / Sluimerstand / Afsluiten | Third-party (ASUS 1044624); MS-Term (slaapstand, sluimerstand, afsluiten) | |
| When I close the lid: | Wanneer ik het deksel sluit: | Knowledge, not verified online | Not used in en.json now. |
| Properties | Eigenschappen | MS-Term | Not used in en.json now. |
| Unblock | Blokkering opheffen | Knowledge, not verified online (MS-Term verb: deblokkeren) | Not used in en.json now. |
| Desktop (Windows) | bureaublad (in Synedria: Windows-bureaublad) | MS-Term | Never "Desktop" alone. |
| Extract All... | Alles uitpakken... | Knowledge, not verified online (MS-Term "extract" = uitpakken) | Not used in en.json now. |
| OK | OK | MS-Term | |
| Settings > System > Optional features > OpenSSH Client | Instellingen > Systeem > Optionele functies > OpenSSH-client | MS Learn nl-nl ("optionele functies", "OpenSSH-client"); "Instellingen" MS-Term; "Systeem" knowledge | |
| Enter key, Windows key | Enter, Windows-toets | MS-SG 5.5.4 | Text writes "Windows + R" (STYLE-GUIDE 9). |
| shortcut | snelkoppeling | MS-Term | "Snelkoppeling op bureaublad". |
| network drive | netwerkstation | MS-Term | |
| drive letter | stationsletter | MS-Term | |
| drive | station | MS-Term | "geen station P:". |
| notification area / clock | naast de klok | STYLE-GUIDE 12 | The arrow **^** is not named. |

### Dutch spelling rules used

- Quotes in plain text: single typographic quotes ‘...’ around labels and titles (MS-SG 4.1.14 "single quotation marks to mark names"). In HTML keys: `<b>` as in en.json, no quotes.
- Product name + Dutch word: hyphen ("Claude-app", "Code-sessie", "Windows-gebruiker", "Remote Control-koppeling", "SHA-256-controle"), MS-SG 4.1.6 ("PowerPoint-presentatie").
- Compounds in one word ("geschiedenismap", "overdrachtsmap", "aanwezigheidscontrole"), MS-SG 4.1.6.
- Numbered lists: digit + period, as en.json ("1. Cloudsessies").
- No em dash and no en dash (MS-SG 4.1.14: "Do not use the En or Em-dash").
- "uur" after a number stays singular ("na 2 uur", "3 uur geleden"); minutes and days are plural ("5 minuten", "2 dagen").

---

## Русский (ru)

Used for `ru.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: **вы** (lower case), imperative of "вы" in instructions ("Нажмите", "Выберите", "Введите"), infinitive on buttons ("Копировать", "Переместить историю сейчас"). See `questions-ru.md`, decision 0.

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `RUSSIAN.tbx` (export of 6 Nov 2024), from the Microsoft Download Center link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology, searched locally.
- **MS-SG**: Microsoft Russian Localization Style Guide (`rus-rus-StyleGuide.pdf`, https://aka.ms/russian-styleguide), downloaded and read on 7 Dec 2026.
- **ASUS ru**: https://www.asus.com/ru/support/faq/1044699/ (third party, Russian Windows 11 power settings). Not Microsoft.
- **Knowledge**: knowledge, not verified online.
- **STYLE-GUIDE**: Synedria `docs/STYLE-GUIDE.md`; it wins where it differs.

### General decisions

| Decision | Reason |
|---|---|
| Synedria is feminine ("Synedria сохранила", "она") | Russian needs a gender for past-tense verbs. A name ending in -a reads as feminine; also "программа Synedria". Knowledge. |
| Quotes in plain text: « » | MS-SG examples (`Нажмите кнопку «Изменить»`). MS-SG text also mentions straight quotes for software UI: see questions-ru.md 2. |
| No letter ё (еще, все, перемещен) | MS-SG and Microsoft Russian UI write е. |
| Numbers with `{n}`: "Label: {n}", "(всего {n})", "({n})", or units "мин", "ч", "дн." | Russian has one/few/many. Every `{n}` key reads right for 2, 5, 22. The `...1` keys are used for 1, 21, 31... (Intl.PluralRules "one"), so they are written in the "one" form ("{n} сеанс", "{n} файл"), which is right for 21 too. |
| Ellipsis: three dots "..." | STYLE-GUIDE 10 (MS-SG wants U+2026; the label quotes and the quick menu filter need plain dots). |
| Keys: Enter, Windows + R, F5 (Latin) | STYLE-GUIDE 9. MS-SG 5.4.4 says ВВОД: see questions-ru.md 4. |
| Prompt text for Claude (`server.cont.text`): informal "ты" imperatives | MS-SG (Copilot prompts): informal tone in prompts to an AI. |

### 1. Transfer, move and the words around them

| EN term | ru term | source | notes |
|---|---|---|---|
| transfer (n., v.) | передача, передать | MS-Term ("file transfer" = передача файла; "data transfer" = передача данных) | Between computers only. Page header "Передача на сервер". Never "переместить". |
| move (v., n.) | переместить, перемещение | MS-Term ("move" = переместить) | Same computer only. Tab "Перемещение истории", list "Прежние перемещения". |
| send | отправить | MS-Term | Button "Отправить на другой компьютер". |
| import | импортировать, импорт | MS-Term | "Импортировать эту беседу", "Импортированные беседы". |
| test import | тестовый импорт | MS-Term ("test" = тест) | Never "пробный прогон" / "dry run". |
| export | экспортировать | MS-Term | Not a UI label. |
| package | пакет | MS-Term | "файл пакета". |
| transfer folder | папка передачи | composed from MS-Term | |
| temporary copy | временная копия | MS-Term ("temporary file" = временный файл) | |
| list of changes (manifest) | список изменений | Knowledge | Not "манифест" (MS-Term, developer word). |
| overwrite | перезаписать | MS-Term | |
| upload / download (changes) | отправить / скачать (изменения) | MS-Term ("push" = отправить; "download" = скачать) | "отправьте изменения на GitHub (`git push`)". |
| sync, syncing | синхронизация, синхронизировать | MS-Term | |
| sync conflict file | файл конфликта синхронизации | MS-Term ("sync conflict" = конфликт синхронизации) | Pill "файлы конфликта синхронизации: {n}". |
| cloud drive | облачное хранилище | MS-Term ("cloud storage") | |
| shared folder | общая папка | MS-Term | |

### 2. Computers, people, places

| EN term | ru term | source | notes |
|---|---|---|---|
| server | сервер (pl. серверы) | MS-Term; plural MS-SG 4.1 | |
| computer | компьютер | MS-Term | Not "ПК": the server can be a Mac. |
| device | устройство | MS-Term | |
| phone / laptop | телефон / ноутбук | MS-Term | |
| this computer / here | этот компьютер / здесь | Knowledge | |
| person ID | идентификатор человека | MS-Term ("ID" = идентификатор; column "ИД") | |
| email address | адрес электронной почты | MS-Term | |
| sign in | войти, выполнить вход | MS-Term | |
| helper process | вспомогательный процесс | MS-Term ("process" = процесс) | |
| home folder (server) | домашняя папка | MS-Term | |
| sending computer | компьютер-отправитель | Knowledge | |

### 3. Claude Code and Claude Desktop

| EN term | ru term | source | notes |
|---|---|---|---|
| session | сеанс | MS-Term ("session" = сеанс) | "сеанс Code", "облачный сеанс". |
| conversation | беседа | MS-Term ("conversation" = беседа, as in Teams) | Not "разговор" (calls), not "чат". |
| project | проект | MS-Term | |
| history | история | MS-Term ("history" = история, Skype) | Not "журнал": that word is "log" here. |
| history folder | папка истории | composed | |
| code folder | папка кода, папка с вашими проектами | Knowledge | |
| Claude Desktop list | список слева в Claude Desktop; short: список Claude Desktop | Knowledge | Never "боковая панель" (STYLE-GUIDE 8). |
| record (Claude Desktop) | запись | Knowledge | |
| archive, archived | **Archive** (Desktop label), в архиве, архивировать | MS-Term ("Архивная" status) | Desktop labels stay English, bold. |
| worktree | worktree | Knowledge | Stays English, no Russian plural ending. |
| hook | хук (pl. хуки) | MS-Term gives "обработчик"; decision: Knowledge | Russian Claude Code users say "хук"; "обработчик" means a code handler. questions-ru.md 6. |
| presence, presence check | присутствие, проверка присутствия | MS-Term ("presence" = присутствие) | Tab "Присутствие". Buttons "Установить / Удалить проверку присутствия". |
| settings | параметры | MS-Term ("settings" = параметры) | Desktop label **Settings** stays. |
| Setup | Настройка | MS-Term ("setup" = настройка) | Wizard name; distinct from "параметры" (settings). "Начать настройку", "Закрыть настройку", "Запустить настройку снова". |
| Remote Control | Remote Control | feature name | Masculine ("включен"). Never translated. |
| terminal | терминал | MS-Term | |
| notes (memory) | заметки (memory) | MS-Term ("note" = заметка) | Server warnings "{n} notes" = "замечания". |
| repository | репозиторий | MS-Term | |
| branch | ветвь | MS-Term | |
| commit | коммит | Knowledge (MS-Term: фиксация) | questions-ru.md 7. |
| pull request | pull request | Knowledge (MS-Term: запрос на вытягивание) | Stays English, as STYLE-GUIDE 9. |
| remote | remote | Knowledge | As in en.json. |
| clone | клонировать | MS-Term | |
| theme | тема | MS-Term | |
| tab | вкладка | MS-Term | |
| button / checkbox | кнопка / флажок | MS-Term | "установите флажок". |
| card | карточка | MS-Term | |
| quick menu | быстрое меню | Knowledge | |

### 4. Safety, undo, state

| EN term | ru term | source | notes |
|---|---|---|---|
| backup | резервная копия; v. создать резервную копию, сохранить резервную копию | MS-Term | |
| backups folder | папка резервных копий | composed | |
| restore | восстановить | MS-Term | "Восстановить прежние параметры". |
| undo | отменить (text); button "Вернуть" | MS-Term "undo" = отменить | Button differs from Cancel "Отмена": questions-ru.md 1. |
| cancel | Отмена | MS-Term | |
| log | журнал, файл журнала | MS-Term | "Журнал этого запуска". `hook.log` stays. |
| valid | допустимый | MS-Term | "недопустимый JSON". |
| unencrypted | без шифрования | MS-Term ("encrypt" = шифровать) | |
| checksum | контрольная сумма | MS-Term | |
| experimental | экспериментальная функция | Knowledge | |

### 5. Verbs for the UI

| EN term | ru term | source | notes |
|---|---|---|---|
| click | нажмите (buttons, links), щелкните (items in a list) | MS-Term "click" = щелкнуть / нажать | MS-SG prefers "выберите"; STYLE-GUIDE 6 keeps "click". |
| double-click, right-click | дважды щелкните, щелкните правой кнопкой мыши | MS-Term | |
| press (keys) | нажмите | Knowledge | |
| select / clear (checkbox) | установите / снимите флажок | MS-SG, MS-Term (check box = флажок) | |
| enter, type | введите | MS-Term | |
| choose | выберите | MS-Term | |
| open / close | открыть / закрыть | MS-Term | |
| quit | полностью закрыть | MS-Term ("exit" = выйти) | Desktop label **Quit** stays. |
| expand | развернуть | MS-Term | |
| go to the X tab / on the X tab | перейдите на вкладку «X» / на вкладке «X» | Knowledge | |
| turn on / turn off | включить / отключить | MS-Term | |
| create | создать | MS-Term | |
| remove / delete | удалить / удалить | MS-Term (both = удалить) | Russian Microsoft has one verb; same as French. |
| install | установить | MS-Term | |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: Russian label, then the English label in parentheses.

| English Windows | Русский (Windows) | source | notes |
|---|---|---|---|
| Power Options | Электропитание | MS-Term (Control Panel item) | |
| Change plan settings | Изменить параметры схемы | ASUS ru | |
| Change advanced power settings | Изменить дополнительные параметры питания | ASUS ru | |
| Power plan | Схема управления питанием (in dialogs: схема электропитания) | MS-Term | |
| Plugged in / On battery | От сети / От батареи | Knowledge | Not verified. |
| Sleep / Hibernate | Сон / Гибернация | MS-Term ("спящий режим", "гибернация"); labels: knowledge | |
| Power buttons and lid | Кнопки питания и крышка | Knowledge | Not verified. |
| Lid close action | Действие закрытия крышки | Knowledge | Not verified. |
| Do nothing / Shut down | Действие не требуется / Завершение работы | Third-party articles (ichip.ru); MS-Term (завершение работы) | Not verified on screen. |
| Properties | Свойства | MS-Term | |
| Unblock | Разблокировать | MS-Term | Not verified as the Properties label. |
| Extract All... | Извлечь все... | Knowledge | Not used in ru.json. |
| Desktop | рабочий стол (in Synedria: рабочий стол Windows) | MS-Term | |
| OK | ОК (Cyrillic) | Knowledge (Russian Windows) | |
| Settings > System > Optional features > OpenSSH Client | Параметры > Система > Дополнительные компоненты > Клиент OpenSSH | Knowledge (search found no ru-ru Microsoft page) | Not verified. |
| shortcut | ярлык | MS-Term | |
| network drive | сетевой диск | MS-Term | |
| drive letter | буква диска | MS-Term | |
| Enter key, Windows key | Enter, Windows (STYLE-GUIDE 9) | MS-SG 5.4.4 has ВВОД, клавиша Windows | questions-ru.md 4. |

---

## 日本語 (ja)

Used for `ja.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: no pronoun, polite です/ます style, instructions with 「...してください」 (see `questions-ja.md`, decision 0).

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `JAPANESE.tbx` (export of 6 Nov 2024), downloaded on 7 Dec 2026 from the link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology and searched locally.
- **MS-SG**: Microsoft Japanese Localization Style Guide (PDF from https://aka.ms/japanese-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn ja-jp**: Japanese Microsoft Learn page "Windows 用 OpenSSH サーバーの使用を開始する", read on 7 Dec 2026.
- **Third-party**: Japanese PC maker support pages (ASUS, Huawei) that quote Windows labels. Read online, not Microsoft.
- **Knowledge**: knowledge, not verified online.

### 1. Transfer, move and the words around them

| EN term | ja term | source | notes |
|---|---|---|---|
| transfer (n., v.) | 転送、転送する | MS-Term ("transfer" = 転送; "file transfer" = ファイル転送) | Between computers only. Page header: "サーバーへの転送". |
| move (v., n.) | 移動、移動する | MS-Term ("move" = 移動) | Same computer only. Tab: "履歴の移動". List: "以前の移動". |
| send | 送信する | MS-Term | Button: "別のコンピューターに送信する". |
| import | インポート、インポートする | MS-Term | "この会話をインポートする", "インポートした会話". |
| test import | テスト インポート | MS-Term ("test" = テスト, "import" = インポート; space per MS-SG 4.1.4) | Never "ドライ ラン". |
| export | エクスポート | MS-Term | Not a UI label. |
| package | パッケージ | MS-Term | "パッケージ ファイル". |
| transfer folder | 転送フォルダー | Composed from MS-Term | |
| temporary copy | 一時コピー | Composed from MS-Term ("temporary file" = 一時ファイル) | |
| list of changes (manifest) | 変更リスト | Knowledge | Not "マニフェスト", not "ログ". |
| overwrite | 上書きする | MS-Term | |
| upload / download (changes) | アップロード / ダウンロード | MS-Term | "変更を GitHub にアップロードします (`git push`)". |
| sync, syncing | 同期 | MS-Term ("sync" = 同期) | MS-SG 2.1.3 prefers 最新に保つ in casual text; 同期 kept because OneDrive and pCloud show 同期. |
| sync conflict file | 同期の競合ファイル | MS-Term ("sync conflict" = 同期の競合) + ファイル | Pill: "同期の競合ファイル: {n} 個". |
| cloud drive | クラウド ストレージ | MS-Term ("cloud storage" = クラウド ストレージ) | "クラウド ストレージのフォルダー". |
| shared folder | 共有フォルダー | MS-Term | Presence field: "在席情報の共有フォルダー". |

### 2. Computers, people, places

| EN term | ja term | source | notes |
|---|---|---|---|
| server | サーバー | MS-Term | Anthropic's: "Anthropic のコンピューター (サーバー)". |
| computer | コンピューター | MS-Term | Not "PC", because the server can be a Mac. Office PC in an example stays "オフィスの PC". |
| device | デバイス | MS-Term | "別のデバイスからのアクセス". |
| phone | スマートフォン | MS-Term ("phone" = スマートフォン among others) | |
| laptop | ノート PC | MS-Term ("laptop" = ノート PC) | |
| this computer / here | このコンピューター / ここ | Knowledge | |
| person ID | 個人 ID | MS-Term ("ID") | |
| email address | メール アドレス | MS-Term; MS-SG 2.1.3 (メール, not 電子メール) | |
| sign in | サインイン | MS-Term | Not ログイン. |
| helper process | ヘルパー プロセス | MS-Term ("helper" = ヘルパー, "process" = プロセス) | |
| home folder (server) | ホーム フォルダー | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | ja term | source | notes |
|---|---|---|---|
| session | セッション | MS-Term | "クラウド セッション", "ローカル セッション". |
| conversation | 会話 | MS-Term ("conversation" = 会話) | |
| project | プロジェクト | MS-Term | Not the claude.ai "Projects". Example `C:\dev\myapp`. |
| history | 履歴 | MS-Term | |
| history folder | 履歴フォルダー | Composed from MS-Term | |
| code folder | プロジェクトのフォルダー, コード フォルダー | Knowledge | Status label: "プロジェクトのフォルダー". |
| Claude Desktop list | Claude Desktop の左側の一覧; short: Claude Desktop の一覧 | Knowledge | Never "サイド バー" (MS-Term for sidebar), STYLE-GUIDE 8. |
| record (Claude Desktop) | エントリ | MS-Term ("entry" = エントリ) | Not "レコード" (database term). |
| archive, archived | **Archive** (Desktop label), アーカイブ済み | MS-Term ("archived" = アーカイブ済み) | Desktop labels stay English. |
| worktree | worktree | Knowledge | Stays English. |
| hook | フック | MS-Term | |
| presence, presence check | 在席状況, 在席チェック | Knowledge (MS-Term has only プレゼンス) | See questions-ja.md 1. Tab "在席状況". Buttons "在席チェックをインストールする / 削除する". |
| settings | 設定 | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control | Feature name | Never translated. |
| Setup | セットアップ | MS-Term ("setup" = セットアップ; "setup wizard" = セットアップ ウィザード) | "セットアップを開始", "セットアップを閉じる". |
| terminal | ターミナル | MS-Term | |
| notes (memory) | メモ (memory) | MS-Term ("note" = メモ) | Server warnings: "注意事項". |
| repository, branch, commit, pull request, remote | リポジトリ, ブランチ, コミット, pull request, リモート | MS-Term | |
| clone | クローンする | MS-Term | |
| theme, light, dark | テーマ, ライト, ダーク | MS-Term | |
| tab | タブ | MS-Term; MS-SG 5.4.7 ("[追加の時計] タブ") | |
| button | ボタン | MS-Term | |
| card | カード | MS-Term | |

### 4. Safety, undo, state

| EN term | ja term | source | notes |
|---|---|---|---|
| backup | バックアップ | MS-Term | "事前にバックアップを保存します". |
| backups folder | バックアップ フォルダー | Composed from MS-Term | |
| restore | 復元する | MS-Term | Button: "以前の設定を復元する". |
| undo | 元に戻す | MS-Term | Button "元に戻す". |
| log | ログ | MS-Term | "今回の実行のログ". `hook.log` stays. |
| valid | 有効な | MS-Term | "有効な JSON ではありません". |
| unencrypted | 暗号化されていない | Composed from MS-Term ("encrypt" = 暗号化) | |
| checksum | チェックサム | MS-Term | |

### 5. Verbs for the UI

| EN term | ja term | source | notes |
|---|---|---|---|
| click, double-click, right-click | クリック, ダブルクリック, 右クリック | MS-Term; MS-SG 4.1.4 (ダブルクリック without space) | |
| press (keys) | 押す | MS-Term | "Enter キーを押します" (MS-Term "Enter キー"). |
| select / clear (checkbox) | オンにする / オフにする | Knowledge (standard Japanese Windows usage) | "[理解しました] チェック ボックスをオンにしてください". |
| checkbox | チェック ボックス | MS-Term ("check box") | |
| enter, type | 入力する | MS-Term | |
| choose, select | 選ぶ (in text), 選択 (labels) | MS-SG 2.1.3 | |
| open / close | 開く / 閉じる | MS-Term | |
| quit | 完全に終了する | MS-Term ("exit" = 終了) | Desktop label **Quit** stays. |
| expand | 展開する | MS-Term | |
| go to the X tab, on the X tab | [X] タブに移動する, [X] タブで | MS-SG 5.4.7 | In HTML keys `<b>X</b> タブ`. |
| turn on / turn off | オンにする / オフにする | MS-Term | |
| create | 作成する | MS-Term | |
| remove / delete | 削除する | MS-Term (both = 削除) | Japanese has one word; "remove" of hooks is also 削除. |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: Japanese label, then the English label in parentheses. In plain-text keys the Japanese label is in `[ ]` (MS-SG 5.4.7); in HTML keys in `<b>`.

| English Windows | 日本語 (Windows) | source | notes |
|---|---|---|---|
| Power Options | 電源オプション | MS-Term | |
| Change plan settings | プラン設定の変更 | Knowledge | Not verified. |
| Change advanced power settings | 詳細な電源設定の変更 | Knowledge | Not verified. |
| Power plan | 電源プラン | MS-Term | |
| Plugged in / On battery | 電源に接続 / バッテリ駆動 | Third-party (ASUS JP) | |
| Sleep / Hibernate | スリープ / 休止状態 | MS-Term | Lid action item: スリープ状態 (knowledge). |
| Power buttons and lid | 電源ボタンとカバー | Third-party (Huawei JP page title) | |
| Lid close action | カバーを閉じたときの操作 | Knowledge | Third-party pages show the similar "カバーを閉じたときの動作" (Control Panel page). Check on screen. |
| Do nothing / Sleep / Hibernate / Shut down | 何もしない / スリープ状態 / 休止状態 / シャットダウン | MS-Term (シャットダウン, 休止状態); knowledge for the others | |
| When I close the lid: | カバーを閉じたときの動作: | Third-party (ASUS JP, Windows 10) | Not used in ja.json. |
| Properties | プロパティ | MS-Term | |
| Unblock | 許可する | Knowledge | Not used in ja.json. MS-Term "unblock" = ブロックを解除. |
| Desktop | デスクトップ (in Synedria: Windows のデスクトップ) | MS-Term | Never "デスクトップ" alone where Claude Desktop is near. |
| Extract All... | すべて展開... | Knowledge | Not used in ja.json. |
| OK | OK | MS-Term | |
| Settings > System > Optional features > OpenSSH Client | 設定 > システム > オプション機能 > OpenSSH クライアント | MS Learn ja-jp | |
| Enter key, Windows key | Enter キー, Windows キー | MS-Term ("Enter キー") | |
| shortcut | ショートカット | MS-Term | |
| network drive | ネットワーク ドライブ | MS-Term | |
| drive letter | ドライブ文字 | MS-Term | |
| Refresh | 最新の情報に更新 | MS-Term | Button `app.refresh`. |

### Japanese writing rules used

- です/ます in sentences; noun phrases or plain form (〜する) on buttons, tabs, labels and pills (MS-SG 4.2).
- Half-width `:`, `?`, `( )`, `...` (MS-SG 4.1.9). Full-width `。`, `、`.
- A half-width space between Japanese and Latin letters or digits, and between parts of katakana compounds ("バックアップ フォルダー") (MS-SG 4.1.4, 4.1.11).
- UI labels in plain text: `[ラベル]`; text to type or a prompt to Claude: 「...」 (MS-SG 4.1.9, 5.4.7).
- Counters: 件 for sessions, conversations, projects, commits; 個 for files, folders, links; 行 for lines.
- No em dash (MS-SG 4.1.9: "do not use it unless necessary").

---

## 简体中文 (zh-Hans)

Used for `zh-Hans.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: **你**, and the pronoun is left out where the sentence stays clear (Microsoft Simplified Chinese Style Guide 4.1.12: "If it's needed, use 你 instead of 您").

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `CHINESE (SIMPLIFIED).tbx` (export of 6 Nov 2024), taken from the collection zip downloaded on 7 Dec 2026 from the link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology, searched locally.
- **MS-SG**: Microsoft Simplified Chinese Style Guide, `zho-chn-StyleGuide.pdf` (https://aka.ms/chinese-simplified-styleguide), downloaded and read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn zh-cn**: https://learn.microsoft.com/zh-cn/windows-server/administration/openssh/openssh_install_firstuse, read on 7 Dec 2026.
- **MS Support zh-CN**: support.microsoft.com/zh-CN "Power settings in Windows 11" (search result text, path 设置 > 系统 > 电源和电池), 7 Dec 2026.
- **Third-party**: Huawei consumer support page zh-cn15863311 (Control Panel power button and lid page) and a CSDN forum post that lists the powercfg names, found by web search on 7 Dec 2026. Not Microsoft.
- **Knowledge**: knowledge, not verified online.

### Typography (MS-SG 4.1.13, software rules)

- Full-width ，。、； in Chinese text. Half-width `:` `?` `!` `(` `)` with the spacing rules of MS-SG: a space after `:` and `?` before more text; no space between `(` `)` and Chinese outside them, one space between `(` `)` and Latin text outside them.
- Quotes: “ ” around Chinese labels and placeholders that can hold Chinese (“{title}”); half-width " " around pure Latin text ("claude"). In HTML keys, labels are in `<b>` as in en.json.
- One space between Chinese and Latin letters, digits or `{placeholders}` (Microsoft zh-CN practice, for example "连接到 Internet 后" in MS-SG 2.2).
- No em dash (MS-SG: it looks like 一). Ellipsis "...". Measure words with numbers: 个会话, 个项目, 个文件, 个文件夹, 个对话, 个提交, 个分支, 行, 条提示 (MS-SG 4.1.10, 5.5.2).
- Chinese has no plural forms: every `...1` key has the same text as its `{n}` key.

### 1. Transfer, move and the words around them

| EN term | zh-Hans term | source | notes |
|---|---|---|---|
| transfer (n., v.) | 传输 | MS-Term (transfer = 传输, 转移; "data transfer" = 数据传输) | Between computers only. Page header "传输到服务器". Never 移动. |
| move (v., n.) | 移动 | MS-Term | Same computer only. Tab "移动历史记录". List "以前的移动". |
| send | 发送 | MS-Term | Button "发送到另一台计算机". |
| import | 导入 | MS-Term | "导入此对话", "已导入的对话". |
| test import | 测试导入 | MS-Term (test = 测试) | Never "试运行" / "dry run". |
| export | 导出 | MS-Term | Not a UI label now. |
| package | 包; package file = 包文件 | MS-Term (package = 包, 程序包, 数据包) | See questions 4. |
| transfer folder | 传输文件夹 | built from MS-Term | |
| temporary copy | 临时副本 | built from MS-Term (temporary file = 临时文件) | |
| list of changes (manifest) | 更改列表 | Knowledge | Not 清单 (MS-Term "manifest", app manifests). Not 日志. |
| overwrite | 覆盖 | MS-Term | "服务器从不覆盖它已有的文件". |
| upload / download (changes) | 上传 / 下载 | MS-Term (upload = 上传; download = 下载) | "将更改上传到 GitHub (`git push`)". MS-Term push = 推送 used only for "未推送的提交". |
| sync, syncing | 同步 | MS-Term | "请等待云存储完成同步". |
| sync conflict file | 同步冲突文件 | MS-Term "sync conflict" = 同步冲突 + 文件 | Pill "{n} 个同步冲突文件". |
| cloud drive | 云存储; folder: 云存储文件夹 | MS-Term (cloud storage = 云存储, 云存储空间) | Not 云盘 (common, but not Microsoft). |
| shared folder | 共享文件夹 | MS-Term | |

### 2. Computers, people, places

| EN term | zh-Hans term | source | notes |
|---|---|---|---|
| server | 服务器 | MS-Term | Guide: "Anthropic 的计算机(服务器)". |
| computer | 计算机 | MS-SG 2.1.3 ("Translate computer as 计算机 in general context"), MS-Term | "这台计算机", "另一台计算机". Not 电脑 (MS-SG: 电脑 = "PC"); exception: "办公室电脑" for "office PC" in `wizard.mode.manySub`. |
| device | 设备 | MS-Term | "从另一台设备访问". |
| phone | 手机 | MS-Term (phone = 手机, 电话) | |
| laptop | 笔记本电脑 | MS-Term | |
| this computer / here | 这台计算机 / 这里 | Knowledge | |
| person ID | 人员 ID | MS-Term (ID = ID, 标识) | |
| email address | 电子邮件地址 | MS-Term | |
| sign in | 登录 | MS-Term | |
| helper process | 帮助程序进程 | MS-Term (helper = 帮助程序; process = 进程) | |
| home folder (server) | 主文件夹 | MS-Term | |
| account | 帐户 | MS-Term (Microsoft spelling 帐户, not 账户) | |
| link (symlink, URL) | 链接 | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | zh-Hans term | source | notes |
|---|---|---|---|
| session | 会话 | MS-Term | "Code 会话", "云会话", "本地会话". |
| conversation | 对话 | MS-Term | "conversation history" = 对话历史记录 in MS-Term. |
| project | 项目 | MS-Term | Not claude.ai "Projects". |
| history | 历史记录 | MS-Term | |
| history folder | 历史记录文件夹 | built from MS-Term | |
| code folder | 存放项目的文件夹 (`status.codeRoot`); 代码文件夹 | Knowledge | |
| Claude Desktop list | Claude Desktop 左侧的列表; short: Claude Desktop 列表 | STYLE-GUIDE 8 | Never 侧边栏 / 边栏. |
| record (Claude Desktop) | 记录 | MS-Term (record = 记录) | "Claude Desktop 记录". |
| archive, archived | 存档, 已存档 | MS-Term | Desktop labels **Archive**, Archived > Unarchive stay English. |
| worktree | worktree | not in MS-Term | Stays English. |
| hook | hook | Claude Code term; MS-Term "hook" = 挂钩 | Kept English. See questions 2. |
| presence, presence check | 在线状态, 在线状态检查 | MS-Term (presence = 状态; Teams presence 在线状态) | Tab "在线状态". Buttons "安装在线状态检查", "移除在线状态检查". See questions 3. |
| settings | 设置 | MS-Term | Desktop label **Settings** stays. One setting = 设置项. |
| Remote Control | Remote Control | feature name | Never translated. |
| Setup | 初始设置 | MS-Term (setup = 安装, 设置), decision | "设置" alone = settings, so the wizard is 初始设置. See questions 1. |
| terminal | 终端 | MS-Term | |
| repository | 存储库 | MS-Term | |
| remote (origin) | 远程库 | MS-Term (remote = 远程库) | |
| branch | 分支 | MS-Term | Main branch = 主分支. |
| commit | 提交 | MS-Term | Prompt "commit and push" stays English (words for Claude Code). |
| pull request | 拉取请求 | MS-Term | |
| clone | 克隆 | MS-Term | |
| notes (memory) | 笔记 (memory) | MS-Term (notes = 笔记) | Server warnings "{n} notes" = "{n} 条提示". |
| local | 本地 | Knowledge | Desktop label **Local** stays. |
| cloud session | 云会话 | MS-Term (cloud = 云) | Desktop label **Cloud** stays. |
| environment | 环境 | MS-Term | |
| tab | 选项卡 | MS-Term | |
| card | 卡片 | MS-Term | |
| theme light / dark | 主题 浅色 / 深色 | MS-Term | |

### 4. Safety, undo, state

| EN term | zh-Hans term | source | notes |
|---|---|---|---|
| backup | 备份 | MS-Term (backup, back up = 备份) | "Synedria 会先保存备份". |
| backups folder | 备份文件夹 | built from MS-Term | |
| restore | 还原 | MS-Term (restore = 还原, 恢复) | Button "还原以前的设置". |
| undo | 撤消 | MS-Term (Microsoft writes 撤消, not 撤销) | Button "撤消". |
| log | 日志; log files = 日志文件 | MS-Term | "本次运行的日志". `hook.log` stays. |
| valid / invalid | 有效 / 无效 | MS-Term | "不是有效的 JSON". |
| unencrypted | 未加密 | MS-Term (encrypt = 加密) | |
| checksum | 校验和 | MS-Term | |
| Done (message start) | 完成。 | MS-Term (finish = 完成) | |
| Try again | 请重试。 | Knowledge (standard Microsoft zh-CN message) | |
| Details: | 详细信息: | MS-Term (details = 详细信息) | |

### 5. Verbs for the UI

| EN term | zh-Hans term | source | notes |
|---|---|---|---|
| click, double-click, right-click | 单击, 双击, 右键单击 | MS-Term | STYLE-GUIDE keeps "click". |
| press (keys) | 按 | Knowledge (Microsoft zh-CN "按 Enter") | Key names stay English: Enter, Windows + R, F5 (MS-SG 5.5.4: "Enter" = Enter, "Windows key" = Windows 键). |
| select / clear (checkbox) | 选中 / 清除 | MS-Term (select = 选中; clear = 清除) | "请先选中“我了解”复选框". |
| checkbox | 复选框 | Knowledge (not found as "checkbox" in MS-Term; standard Windows zh-CN word) | |
| enter (a value) | 输入 | MS-Term | |
| type (a command) | 键入 | MS-Term | |
| choose / select (list) | 选择 | MS-Term, MS-SG 2.1.3 (select = 选择, pick = 选取) | |
| open / close | 打开 / 关闭 | MS-Term | |
| quit (an app) | 完全退出 | MS-Term (quit = 退出) | Desktop label **Quit** stays. |
| expand | 展开 | MS-Term | |
| go to the X tab / on the X tab | 转到“X”选项卡 / 在“X”选项卡上 | Knowledge | |
| turn on / turn off | 启用 / 关闭 | MS-Term (turn on = 启用, 打开; turn off = 禁用, 关闭) | "启用 Remote Control", "关闭睡眠". Pills on/off = 开 / 关. |
| create | 创建 | MS-Term | |
| remove / delete | 移除 / 删除 | MS-Term | |
| install / uninstall | 安装 / 移除 | MS-Term (uninstall = 卸载), STYLE-GUIDE 8 | Button "移除在线状态检查" (not 卸载, as STYLE-GUIDE 8). |
| refresh, copy, paste, cancel | 刷新, 复制, 粘贴, 取消 | MS-Term | |
| Back / Next / Skip / Finish / Start (wizard) | 上一步 / 下一步 / 跳过 / 完成 / 开始 | MS-Term (skip, finish, start); 上一步 / 下一步: Knowledge (Windows wizard buttons) | |
| Advanced | 高级 | MS-Term | |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: Chinese label, then the English label in parentheses (not bold, so the HTML tags stay as in en.json).

| English Windows | 简体中文 (Windows) | source | notes |
|---|---|---|---|
| Power Options | 电源选项 | MS-Term | verified |
| Change plan settings | 更改计划设置 | Third-party (jb51.net Win11/10 article via search); knowledge | Not from Microsoft. |
| Change advanced power settings | 更改高级电源设置 | Third-party (jb51.net via search); knowledge | Not from Microsoft. |
| Power plan | 电源计划 | MS-Term | verified |
| Power buttons and lid | 电源按钮和盖子 | Third-party (CSDN powercfg listing) | Not from Microsoft. |
| Lid close action | 合上盖子操作 | Third-party (CSDN powercfg listing) | Not from Microsoft. |
| Plugged in / On battery | 接通电源 / 使用电池 | 接通电源: third-party (Huawei); 使用电池: knowledge (Huawei page writes 用电池 on the power button page) | Check the advanced dialog lines on screen. |
| Do nothing / Sleep / Hibernate / Shut down | 不采取任何操作 / 睡眠 / 休眠 / 关机 | 睡眠, 休眠, 关机: MS-Term; 不采取任何操作: third-party (Huawei, CSDN) | |
| When I close the lid: | 关闭盖子时: | Knowledge | Not used in zh-Hans.json now. |
| Properties / Unblock / Extract All... | 属性 / 解除锁定 / 全部解压缩... | 属性: MS-Term; MS-Term has unblock = 取消阻止, the file Properties checkbox is believed to read 解除锁定 (knowledge); 全部解压缩: knowledge | Not used in zh-Hans.json now. |
| Desktop (Windows) | 桌面; in Synedria: Windows 桌面 | MS-Term | Never "Desktop" alone. |
| shortcut | 快捷方式 | MS-Term | |
| OK | 确定 | MS-Term | |
| Settings > System > Optional features > OpenSSH Client | 设置 > 系统 > 可选功能 > OpenSSH 客户端 | 可选功能, OpenSSH 客户端: MS Learn zh-cn; 设置 > 系统: MS Support zh-CN | verified |
| network drive / drive letter | 网络驱动器 / 驱动器号 | MS-Term | |
| notification area / clock | 时钟旁边 | MS-Term (clock = 时钟) | The arrow **^** is not named (STYLE-GUIDE 12). |
| Enter key, Windows key | Enter, Windows 键 | MS-SG 5.5.4 | zh-Hans.json writes "Windows + R" (STYLE-GUIDE 9). |

---

## 한국어 (ko)

Used for `ko.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of `locales/GLOSSARY.md`.
Form of address: polite "-세요" for instructions, "-니다" for statements and messages, no pronoun for "you" (Korean UI omits it; "내" = "your" where needed). See `questions-ko.md`, decision 0.

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `KOREAN.tbx` (export of 6 Nov 2024, from `MicrosoftTermCollection.zip`, the Download Center link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology), searched locally on 7 Dec 2026.
- **MS-SG**: Microsoft Korean Localization Style Guide, `kor-kor-StyleGuide.pdf` (https://aka.ms/korean-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn ko-kr**: https://learn.microsoft.com/ko-kr/windows-server/administration/openssh/openssh_install_firstuse, read on 7 Dec 2026.
- **ASUS KR**: https://www.asus.com/KR/support/FAQ/1014117 (third party, Korean Windows power/lid labels). Not Microsoft.
- **Knowledge**: knowledge, not verified online.

### General decisions

| Decision | Reason |
|---|---|
| Instructions end in "-세요", statements in "-니다" | MS-SG 2.1.2 ("use -세요 instead of -십시오"), 5.4.2 (error messages in "-니다" style, with a full stop). |
| Buttons, tabs, headings: noun phrase, verb as noun ("Remote Control 켜기", "지금 기록 이동", "다른 컴퓨터로 보내기") | Standard Microsoft Korean UI pattern (MS-Term: "Cancel" = 취소, "Refresh" = 새로 고침). The result is still named, as STYLE-GUIDE 6 asks. |
| Pills: short noun or "-됨/-음" form, no full stop ("설치됨", "설치 안 됨", "찾을 수 없음") | MS-SG 5.4.2 (phrases end without a full stop). |
| UI labels quoted in plain text with square brackets: [새로 고침] | MS-SG 4.1.x "Handling UI terms": "In UI content enclose UI terms with square brackets ([ ])". In HTML keys `<b>` as in en.json. Other quotes (titles, sentences to type): "...". |
| Plurals: no "-들", counts as "{noun} {n}개" or "{label}: {n}개" | MS-SG 4.1 (Korean does not mark plural; "s" of English acronyms dropped). The `...1` keys have the same text as the `{n}` keys. |
| Particles after placeholders: 을(를), 이(가), 은(는), 와(과), (으)로 | MS-SG example ""{0}"이(가) 잘못되었습니다". |
| Synedria takes 가/를/는 (ends in a vowel); Claude Desktop, GitHub, Remote Control take 이/을/은 | Korean reading of the final sound. |
| "click" kept as 클릭하세요 | MS-SG 3.x prefers 선택하다 (input-neutral), but Synedria STYLE-GUIDE 6 keeps "click" (GLOSSARY English section 5). |

### 1. Transfer, move and the words around them

| EN term | ko term | source | notes |
|---|---|---|---|
| transfer (n., v.) | 전송, 전송하다 | MS-Term (transfer = 전송) | Between computers only. Page header: "서버로 전송". Never 이동. |
| move (v., n.) | 이동, 이동하다 | MS-Term (move = 이동하다) | Same computer only. Tab "기록 이동", list "이전 이동". |
| send | 보내다, 보내기 | MS-Term | Button "다른 컴퓨터로 보내기". |
| import | 가져오기, 가져오다 | MS-Term (Import = 가져오기) | "이 대화 가져오기", "가져온 대화". |
| test import | 테스트 가져오기 | MS-Term (test run = 테스트 실행; pattern) | Never "모의 실행". |
| export | 내보내기 | MS-Term | Not a UI label. |
| package | 패키지 | MS-Term | |
| transfer folder | 전송 폴더 | Composed from MS-Term | |
| temporary copy | 임시 복사본 | MS-Term (temporary file = 임시 파일; backup copy = 백업 복사본) | |
| list of changes (manifest) | 변경 목록 | Knowledge | Not 매니페스트, not 로그. |
| overwrite | 덮어쓰다 | MS-Term | |
| upload / download (changes) | 업로드 / 다운로드 | MS-Term | "변경 내용을 GitHub에 업로드하세요(`git push`)". |
| sync, syncing | 동기화 | MS-Term | |
| sync conflict file | 동기화 충돌 파일 | MS-Term (sync conflict = 동기화 충돌) + 파일 | Pill "동기화 충돌 파일 {n}개". |
| cloud drive | 클라우드 저장소 | MS-Term (cloud storage = 클라우드 저장소) | |
| shared folder | 공유 폴더 | MS-Term | |

### 2. Computers, people, places

| EN term | ko term | source | notes |
|---|---|---|---|
| server | 서버 | MS-Term | |
| computer | 컴퓨터 | MS-Term | Not "PC", because the server can be a Mac. "사무실 PC" kept only in the example of `wizard.mode.manySub`. |
| device | 디바이스 | MS-Term (also 장치) | Windows 11 Korean uses 디바이스. |
| phone | 휴대폰 | MS-Term | |
| laptop | 노트북 | MS-Term | |
| this computer / here | 이 컴퓨터 / 여기 | Knowledge | |
| person ID | 사용자 ID | MS-Term (ID) | "개인 ID" possible; 사용자 is the usual Microsoft word for a person. |
| email address | 메일 주소 | MS-SG 2.1.3 (E-mail address = 메일 주소) | |
| sign in | 로그인 | MS-Term | |
| helper process | 도우미 프로세스 | MS-Term (helper = 도우미, process = 프로세스) | |
| home folder (server) | 홈 폴더 | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | ko term | source | notes |
|---|---|---|---|
| session | 세션 | MS-Term | "클라우드 세션", "로컬 세션". |
| conversation | 대화 | MS-Term | |
| project | 프로젝트 | MS-Term | Not the claude.ai Projects feature. |
| history | 기록 | MS-Term (history = 기록; 대화 기록) | Tab "기록 이동". |
| history folder | 기록 폴더 | Composed from MS-Term | |
| code folder | 프로젝트가 있는 폴더, 코드 폴더 | Knowledge | |
| Claude Desktop list | Claude Desktop 왼쪽 목록; short: Claude Desktop 목록 | Knowledge | Never 사이드바 (STYLE-GUIDE 8). |
| record (Claude Desktop) | 항목 | MS-Term (entry = 항목) | |
| archive, archived | **Archive** (Desktop label), 보관됨, 보관하다 | MS-Term (Archived = 보관됨, archive = 보관하다) | |
| worktree | worktree | Knowledge | Stays English. |
| hook | 후크 | MS-Term (hook = 후크) | Claude Code Korean docs write 훅; see questions-ko.md 2. |
| presence, presence check | 작업 현황, 작업 현황 확인 | Knowledge; MS-Term has presence = 현재 상태 (Teams) | 현재 상태 would clash with the Status tab (상태). See questions-ko.md 1. |
| settings | 설정 | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control | Feature name | Never translated. |
| Setup | 초기 설정 | Knowledge (MS-Term: setup = 설정, which is also "settings") | Kept apart from 설정. See questions-ko.md 3. |
| terminal | 터미널 | MS-Term | |
| notes (memory) | 메모(memory) | MS-Term (note = 메모) | Server warnings "{n} notes" = "참고 사항 {n}개". |
| repository | 리포지토리 | MS-Term | |
| branch | 분기 | MS-Term (branch = 분기) | |
| commit | 커밋 | MS-Term | |
| pull request | pull request | MS-Term (also 끌어오기 요청) | Kept English, as STYLE-GUIDE 9. |
| remote | 원격 | MS-Term | "원격이 있는 git 리포지토리". |
| clone | 복제하다 | MS-Term | |
| theme | 테마 | MS-Term | |
| tab | 탭 | MS-Term | |
| button | 단추 | MS-Term (button = 단추, also 버튼) | Same word as Windows "전원 단추". |
| card | 카드 | MS-Term | |

### 4. Safety, undo, state

| EN term | ko term | source | notes |
|---|---|---|---|
| backup | 백업, 백업하다 | MS-Term | "Synedria가 먼저 백업합니다". |
| backups folder | 백업 폴더 | Composed from MS-Term | |
| restore | 복원, 복원하다 | MS-Term | Button "이전 설정 복원". |
| undo | 실행 취소 | MS-Term | Button "실행 취소". |
| log | 로그 | MS-Term | "이번 실행의 로그", "로그 파일". |
| valid | 유효한 | MS-Term | "유효한 JSON이 아님". |
| unencrypted | 암호화하지 않은 | MS-Term (encrypt = 암호화) | |
| checksum | 체크섬 | MS-Term | |

### 5. Verbs for the UI

| EN term | ko term | source | notes |
|---|---|---|---|
| click, double-click, right-click | 클릭하다, 두 번 클릭하다, 마우스 오른쪽 단추로 클릭하다 | MS-Term | |
| press (keys) | 누르다 | Knowledge (Microsoft Korean usage) | "F5 키를 누르세요", "Enter 키". |
| select / clear (checkbox) | 선택 / 선택 취소 | MS-Term (clear = 선택을 취소하다) | "[이해했습니다] 확인란을 선택하세요". |
| checkbox | 확인란 | MS-Term (check box = 확인란) | |
| enter, type | 입력하다 | MS-Term | |
| choose | 선택하다 | MS-Term | |
| open / close | 열다 / 닫다 | MS-Term | |
| quit | 완전히 종료하다 | MS-Term (exit = 끝내다; shut down = 종료) | Desktop label **Quit** stays. |
| expand | 펼치다 | MS-Term (expand = 펼치다, 확장하다) | |
| go to the X tab, on the X tab | [X] 탭으로 이동, [X] 탭에서 | Knowledge | |
| turn on / turn off | 켜다 / 끄다 | Knowledge (Windows 11 toggles 켬/끔); MS-Term gives 사용하다/사용하지 않다 | Button "Remote Control 켜기". |
| create | 만들다 | MS-Term | |
| remove / delete | 제거하다 / 삭제하다 | MS-Term | |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: Korean label, then the English label in parentheses: `<b>전원 옵션</b>(Power Options)`.

| English Windows | 한국어 Windows | source | notes |
|---|---|---|---|
| Power Options | 전원 옵션 | MS-Term | |
| Change plan settings | 설정 변경 | Knowledge | Not verified. Some guides call the page "전원 관리 옵션 설정 변경". |
| Change advanced power settings | 고급 전원 관리 옵션 설정 변경 | Third-party guide (web search summary) | Not verified on screen. |
| Power plan | 전원 관리 옵션 | MS-Term (power plan = 전원 관리 옵션, also 전원 구성표) | |
| Plugged in / On battery | 전원 사용 / 배터리 사용 | Knowledge; ASUS KR writes "AC 전원 공급 시" / "배터리 사용 시" | Not verified as the line labels of the advanced dialog. |
| Sleep / Hibernate | 절전 / 최대 절전 모드 | MS-Term; ASUS KR | |
| Shut down | 시스템 종료 | ASUS KR; MS-Term (shut down = 종료) | |
| Do nothing | 아무것도 안 함 | ASUS KR | Third party. |
| Power buttons and lid | 전원 단추 및 덮개 | Knowledge (web search summary) | Not verified. |
| Lid close action | 덮개 닫기 작업 | Knowledge | Not verified. |
| When I close the lid: | 덮개를 닫을 때: | ASUS KR (partial) | Used only in `status.sleep.lid` as "덮개를 닫을 때(전원 사용)". |
| Properties | 속성 | MS-Term | Not used in ko.json now. |
| Unblock | 차단 해제 | MS-Term | Not used in ko.json now. |
| Desktop | 바탕 화면 | MS-Term (Desktop = 바탕 화면) | Never 데스크톱 alone. |
| Extract All... | 압축 풀기... / 모두 압축 풀기... | Knowledge | Not verified; not used in ko.json now. |
| OK | 확인 | MS-Term (Microsoft Korean dialogs) | |
| Settings > System > Optional features > OpenSSH Client | 설정 > 시스템 > 선택적 기능 > OpenSSH 클라이언트 | MS Learn ko-kr (선택적 기능, OpenSSH 클라이언트); knowledge (설정 > 시스템) | |
| Enter key, Windows key | Enter 키, Windows 키 | MS-Term (<Enter> 키, Windows 로고 키) | Written "<b>Windows + R</b> 키", "<b>Enter</b> 키". |
| shortcut | 바로 가기 | MS-Term | "바탕 화면 바로 가기". |
| network drive | 네트워크 드라이브 | MS-Term | |
| drive letter | 드라이브 문자 | MS-Term | |

---

## Türkçe (tr)

Used for `tr.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: **siz**, imperative with -in/-ın ("Tıklayın", "Girin"); buttons use the bare imperative as in Microsoft Turkish UI ("Kaydet", "Geri al"). See `questions-tr.md`, decision 0.

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `TURKISH.tbx` (export of 6 Nov 2024, from `MicrosoftTermCollection.zip` linked on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology), searched locally on 7 Dec 2026.
- **MS-SG**: Microsoft Turkish Localization Style Guide (`tur-tur-StyleGuide.pdf`, https://aka.ms/turkish-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **Third-party**: Turkish Windows help pages of Acer, ASUS and Lenovo found by web search on 7 Dec 2026 (they quote the Turkish Windows labels). Not Microsoft.
- **Knowledge**: knowledge, not verified online.

### 1. Transfer, move and the words around them

| EN term | tr term | source | notes |
|---|---|---|---|
| transfer (n., v.) | aktarım, aktarmak | MS-Term ("transfer" = aktarmak, aktarım; "file transfer" = dosya aktarımı) | Between computers only. Page header: "Sunucuya aktarım". Button: "Şimdi aktar". |
| move (v., n.) | taşımak, taşıma | MS-Term ("move" = taşımak); MS-SG 5.5 example "klasöre taşınır" | Same computer only. Tab "Geçmişi taşı", list "Önceki taşımalar". |
| send | göndermek | MS-Term | Button "Başka bilgisayara gönder". |
| import | içeri aktarmak, içeri aktarma | MS-Term ("import" = içeri aktarmak, label "İçeri Aktar") | "Bu konuşmayı içeri aktar", "İçeri aktarılan konuşmalar". Always "içeri aktar", never bare "aktar", so it stays apart from transfer. |
| test import | test içeri aktarması | MS-Term ("test" = test) | Never "deneme sürümü" (trial). |
| export | dışarı aktarmak | MS-Term | Not a UI label. |
| package | paket | MS-Term | |
| transfer folder | aktarım klasörü | Composed from MS-Term | |
| temporary copy | geçici kopya | MS-Term ("temporary file" = geçici dosya) | |
| list of changes (manifest) | değişiklik listesi | Knowledge | Not "bildirim" (MS-Term for app manifest). |
| overwrite | üzerine yazmak | MS-Term | "zaten sahip olduğu bir dosyanın üzerine hiçbir zaman yazmaz". |
| upload / download (changes) | GitHub'a yüklemek / indirmek | MS-Term ("upload" = karşıya yüklemek, yükle; "download" = indirmek) | "değişikliklerinizi GitHub'a yükleyin (`git push`)". "karşıya yükleme" used for the cloud drive upload. |
| sync, syncing | eşitleme, eşitlemek | MS-Term ("sync" = eşitlemek, eşitleme; OneDrive Turkish) | |
| sync conflict file | eşitleme çakışması dosyası | MS-Term ("sync conflict" = eşitleme çakışması) + dosya | Pill "{n} eşitleme çakışması dosyası". |
| cloud drive | bulut depolama | MS-Term ("cloud storage" = bulut depolama) | "bulut depolama klasörü". |
| shared folder | paylaşılan klasör | MS-Term | |

### 2. Computers, people, places

| EN term | tr term | source | notes |
|---|---|---|---|
| server | sunucu | MS-Term | After a placeholder always "{host} sunucusu" (suffix on "sunucu", not on the value). |
| computer | bilgisayar | MS-Term; MS-SG 2.1.2 ("PC" only when Macs and PCs are both meant) | "{computer} bilgisayarı" or "kaynak: {computer}". |
| device | cihaz | MS-Term | "başka cihazdan erişim". |
| this computer / here | bu bilgisayar / burada | Knowledge | |
| person ID | kişi kimliği | MS-Term ("ID" -> kimlik, common in Windows Turkish) | |
| email address | e-posta adresi | MS-Term | |
| sign in | oturum açmak | MS-Term | Note: "oturum" is also session (questions-tr.md 2). |
| helper process | yardımcı işlem | MS-Term ("helper" = yardımcı, "process" = işlem) | |
| home folder (server) | ana klasör | Knowledge | MS-Term "home folder" = giriş klasörü (network home folder). See questions-tr.md 6. |
| laptop | dizüstü bilgisayar | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | tr term | source | notes |
|---|---|---|---|
| session | oturum | MS-Term ("session" = oturum) | "Code oturumu", "bulut oturumu". |
| conversation | konuşma | MS-Term ("conversation" = konuşma) | Not "sohbet". See questions-tr.md 3. |
| project | proje | MS-Term | |
| history | geçmiş | MS-Term ("history" = geçmiş, "chat history" = sohbet geçmişi) | |
| history folder | geçmiş klasörü | Composed from MS-Term | |
| code folder | projelerinizin bulunduğu klasör, kod klasörü | Knowledge | |
| Claude Desktop list | Claude Desktop'taki soldaki liste; short: Claude Desktop listesi | Knowledge | Never "kenar çubuğu" (sidebar). |
| record (Claude Desktop) | kayıt | MS-Term ("record" = kayıt) | |
| archive, archived | **Archive** (Desktop label), arşivlenmiş, arşivleme | MS-Term ("archive" = arşivlemek) | Desktop labels stay English, bold. |
| worktree | worktree | Knowledge | Stays English. Suffix with apostrophe: worktree'ler. |
| hook | kanca (hook) | MS-Term ("hook" = kanca) | "(hook)" added the first time on a screen. See questions-tr.md 4. |
| presence, presence check | yoklama | Knowledge (MS-Term "presence" = iletişim durumu, the Teams online status, which is a different thing) | Tab "Yoklama". Buttons "Yoklamayı yükle", "Yoklamayı kaldır". See questions-tr.md 1. |
| settings | ayarlar | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control | Feature name | Never translated. Suffix: "Remote Control'ü". |
| Setup | Kurulum | MS-Term ("setup" = kurulum) | "Kurulumu başlat", "Kurulumu kapat", "Kurulumu yeniden çalıştır". See questions-tr.md 5. |
| terminal | terminal | MS-Term | |
| notes (memory) | notlar (memory) | MS-Term ("notes" = Notlar) | Server warnings "{n} not". |
| repository | depo (repository) | MS-Term ("repository" = depo) | "(repository)" in the Guide the first time. |
| branch | dal (branch) | MS-Term ("branch" = dal) | |
| commit | commit | MS-Term (lists "commit" next to "işleme") | Kept English, users see it in git. |
| pull request | çekme isteği (pull request) | MS-Term ("pull request" = çekme isteği) | |
| remote | uzak depo | MS-Term ("remote" = uzak depo) | Pill "uzak depo yok, denetim yok". |
| clone | klonlamak | MS-Term | |
| theme | tema | MS-Term | "Tema: açık / koyu / Windows ile aynı". |
| tab | sekme | MS-Term | |
| button | düğme | MS-Term | |
| card | kart | MS-Term | |

### 4. Safety, undo, state

| EN term | tr term | source | notes |
|---|---|---|---|
| backup | yedek; verb: yedeklemek, yedek almak | MS-Term ("backup" = yedek, "back up" = yedeklemek) | "Synedria ... settings.json dosyasını yedekler". |
| backups folder | yedekler klasörü | Composed from MS-Term | |
| restore | geri yüklemek | MS-Term | Button "Önceki ayarları geri yükle". |
| undo | geri almak; button "Geri al" | MS-Term | |
| log | günlük, günlük dosyası | MS-Term ("log" = günlük, "log file" = günlük dosyası) | `hook.log` stays. |
| valid | geçerli | MS-Term | "geçerli JSON değil". |
| unencrypted | şifrelenmemiş | MS-Term ("encrypt" = şifrelemek); form knowledge | |
| checksum | sağlama toplamı | MS-Term | |
| item | dosya veya klasör | MS-SG 2.1.2 ("öğe" is not an everyday word) | |
| manually | kendiniz | MS-SG 2.1.2 ("el ile" does not sound right when addressing the user) | "ayarı kendiniz değiştirin". |

### 5. Verbs for the UI

| EN term | tr term | source | notes |
|---|---|---|---|
| click, double-click, right-click | tıklayın, çift tıklayın, sağ tıklayın | MS-Term | "... düğmesine tıklayın", "Synedria.cmd dosyasına çift tıklayın". |
| press (keys) | basın | MS-Term ("press" = bas) | "F5 tuşuna basın", "<b>Windows + R</b> tuşlarına basın". |
| select / clear (checkbox) | işaretleyin / işaretini kaldırın | MS-Term ("select" = işaretlemek; "check box" = onay kutusu) | |
| checkbox | onay kutusu | MS-Term | |
| enter | girin | MS-Term | "Adınızı girin". |
| type | yazın | MS-Term | "`ssh {host}` yazın". |
| choose | seçin | MS-Term | |
| open / close | açın / kapatın | MS-Term | |
| quit | tamamen kapatın | MS-Term ("exit" = çıkmak); wording knowledge | Desktop label **Quit** stays. |
| expand | genişletin | MS-Term | |
| go to the X tab, on the X tab | "X" sekmesine gidin, "X" sekmesinde | MS-Term (sekme) | |
| turn on / turn off | açın / kapatın | MS-Term ("turn on" = açmak; "turn off" = kapatmak) | |
| create | oluşturun | MS-Term | |
| remove / delete | kaldırın / silin | MS-Term | |
| check (verify) | denetleyin | Knowledge | "Bağlantıyı denetle", "Yeniden denetle". |

### 6. Windows labels (STYLE-GUIDE 5)

In texts: the Turkish label, then the English label in parentheses.

| English Windows | Türkçe Windows | source |
|---|---|---|
| Power Options | Güç Seçenekleri | MS-Term |
| Change plan settings | Plan ayarlarını değiştir | Third-party (Acer, ASUS) |
| Change advanced power settings | Gelişmiş güç ayarlarını değiştir | Third-party (Acer, ASUS) |
| Power plan | Güç planı | MS-Term |
| Power buttons and lid | Güç düğmeleri ve kapak | Third-party (search hits, wording not seen on a Microsoft page) |
| Lid close action | Kapak kapatma eylemi | Knowledge, not verified online |
| Plugged in / On battery | Prize takılı / Pilde | Third-party (Lenovo, NVIDIA Turkish help) |
| Do nothing / Sleep / Hibernate / Shut down | Hiçbir şey yapma / Uyku / Hazırda beklet / Kapat | MS-Term for uyku, hazırda bekletme, kapatmak; the label forms are knowledge, not verified online |
| When I close the lid: | Kapağı kapattığımda: | Knowledge, not verified online (not used in tr.json) |
| Properties | Özellikler | MS-Term |
| Unblock | Engellemeyi kaldır | MS-Term |
| Desktop | Masaüstü | MS-Term |
| OK | Tamam | Knowledge (standard Windows Turkish) |
| Settings > System > Optional features > OpenSSH Client | Ayarlar > Sistem > İsteğe bağlı özellikler > OpenSSH İstemcisi | MS-Term for Ayarlar, Sistem; the rest knowledge, not verified online |
| Windows desktop | Windows masaüstü | MS-Term |
| shortcut | kısayol | MS-Term |
| network drive | ağ sürücüsü | MS-Term |
| sleep, hibernate | uyku, hazırda bekletme | MS-Term |

---

## Polski (pl)

Used for `pl.json` (7 Dec 2026, machine translation, not yet reviewed by a person). Translated from the English terms of GLOSSARY.md.
Form of address: **Ty** (second person singular, imperative "Kliknij", "Wybierz"; "Ty", "Twój" with a capital letter). See `questions-pl.md`, decision 0.

Sources, abbreviated in the table:

- **MS-Term**: Microsoft Terminology Collection, file `POLISH.tbx` (export of 6 Nov 2024) from `MicrosoftTermCollection.zip`, link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology, searched locally on 7 Dec 2026.
- **MS-SG**: Microsoft Polish Style Guide, `pol-pol-StyleGuide.pdf` (https://aka.ms/polish-styleguide), read on 7 Dec 2026. Section numbers as in the PDF.
- **MS Learn pl-pl**: https://learn.microsoft.com/pl-pl/windows-server/administration/openssh/openssh_install_firstuse, read on 7 Dec 2026.
- **Knowledge**: knowledge, not verified online.
- **STYLE-GUIDE**: Synedria `docs/STYLE-GUIDE.md`.

### General decisions

| Decision | Reason |
|---|---|
| Synedria as subject is feminine ("Synedria zapisuje", "Synedria nie zmieniła"). Where another case is needed, "program Synedria" ("Otwórz program Synedria", "z programu Synedria"), so the name is not declined. | STYLE-GUIDE 4 (third person). MS-SG 5.5.2: "Program Word nie może..." pattern. |
| Errors: "Synedria nie może ..." in the present tense, "Nie można odnaleźć ..." without subject. | MS-SG 5.5.2 ("Failed to / Could not" = "Nie można"; present tense). |
| No gendered past forms for the user ("zmieniłeś/-aś"). Use present, impersonal "-no" or passive ("Ta konwersacja została usunięta"). | MS-SG 3.1 (avoid gender bias). |
| Quotes in plain text: „...”. In HTML keys: `<b>` as in en.json. Full stop outside the quotes. | MS-SG 4.2.9 Punctuation, Quotation marks. |
| Key names in English: Enter, F5, Windows + R; "naciśnij klawisz Enter". | MS-SG 5.5.3 ("The English names of the keys aren't translated"). |
| Product names not declined: "w serwisie GitHub", "do serwisu GitHub", "w Claude Desktop", "program Git Bash". | Microsoft Polish pattern (category word + undeclined name). |
| Buttons: imperative 2nd person singular ("Zainstaluj", "Prześlij teraz", "Kopiuj", "Odśwież"). | MS-Term button labels (Anuluj, Zakończ, Odśwież). |
| Counts: "{n}" keys as "Label: {n}" ("sesje: {n}", "Przeniesione pliki lub foldery: {n}"), the `1` keys as "{n} sesja". Minutes and hours as abbreviations "min", "godz." | Polish plural forms one/few/many (brief). MS-SG 4.2.1 abbreviations. |

### 1. Transfer, move and the words around them

| EN term | pl term | source | notes |
|---|---|---|---|
| transfer (n., v.) | transfer, przesłać / przesyłać | MS-Term ("file transfer" = transfer plików; "transfer" = transfer danych) | Between computers only. Header: "Transfer na serwer". Button: "Prześlij teraz". Never "przenieść" for this. |
| move (v., n.) | przenieść, przeniesienie; tab: Przenoszenie historii | MS-Term ("move" = przenosić) | Same computer only. List: "Poprzednie przeniesienia". |
| send | wysłać | MS-Term | Button "Wyślij na inny komputer". |
| import | importować, import | MS-Term ("Importuj") | "Importuj tę konwersację", "Zaimportowane konwersacje". |
| test import | import testowy | MS-Term ("test" = test) + import | Never "próba na sucho" / "dry run". |
| export | eksportować | MS-Term | Not a UI label. |
| package | pakiet | MS-Term | "plik pakietu". |
| transfer folder | folder transferu | composed from MS-Term | |
| temporary copy | kopia tymczasowa | MS-Term ("temporary file" = plik tymczasowy) | |
| list of changes (manifest) | lista zmian | knowledge, not verified online | Not "manifest", not "dziennik". |
| overwrite | zastąpić | MS-Term | "Serwer nigdy nie zastępuje pliku, który już ma." |
| upload / download (changes) | wysłać / pobrać zmiany | MS-Term (download = pobrać; upload = prześlij; push = wypchnąć) | "wyślij swoje zmiany do serwisu GitHub (`git push`)". "wysłać" instead of "przesłać" because "przesłać" is the transfer verb. See questions-pl.md 4. |
| sync, syncing | synchronizować, synchronizacja | MS-Term | |
| sync conflict file | plik konfliktu synchronizacji; pill "konflikty synchronizacji: {n}" | MS-Term ("sync conflict" = konflikt synchronizacji) | |
| cloud drive | magazyn w chmurze | MS-Term ("cloud storage" = magazyn w chmurze) | "folder magazynu w chmurze". |
| shared folder | folder udostępniony | MS-Term | Presence field: "Udostępniony folder obecności". |

### 2. Computers, people, places

| EN term | pl term | source | notes |
|---|---|---|---|
| server | serwer | MS-Term | "komputery (serwery) firmy Anthropic" in the Guide. |
| computer | komputer | MS-Term | Not "PC" (the server can be a Mac). "na komputerze Mac". |
| device | urządzenie | MS-Term | "Dostęp z innego urządzenia". |
| this computer / here | ten komputer / tutaj | knowledge | |
| person ID | identyfikator osoby | MS-Term ("ID" = identyfikator) | Column "ID" = "Identyfikator". |
| email address | adres e-mail | MS-Term | |
| sign in | zalogować się | MS-Term | |
| helper process | proces pomocniczy | MS-Term ("process" = proces) | |
| home folder (server) | folder domowy | knowledge (macOS term) | MS-Term "home folder" = folder macierzysty (Windows Server). See questions-pl.md 6. |
| phone, laptop | telefon, laptop | MS-Term | |

### 3. Claude Code and Claude Desktop

| EN term | pl term | source | notes |
|---|---|---|---|
| session | sesja | MS-Term | "sesja Code", "sesja w chmurze". |
| conversation | konwersacja | MS-Term ("conversation" = konwersacja, rozmowa) | Chosen "konwersacja" (Teams, Outlook). See questions-pl.md 3. |
| project | projekt | MS-Term | Not claude.ai "Projects". |
| history | historia | MS-Term ("chat history" = historia czatu) | |
| history folder | folder historii | composed | |
| code folder | folder kodu; label "Folder z Twoimi projektami" | knowledge | |
| Claude Desktop list | lista po lewej stronie w Claude Desktop; short: lista Claude Desktop | STYLE-GUIDE 8 | Never "pasek boczny". |
| record (Claude Desktop) | wpis | MS-Term ("entry" = wpis) | Not "rekord" (database term). |
| archive, archived | archiwizować, zarchiwizowana | MS-Term | Desktop labels **Archive**, Archived > Unarchive stay English. |
| worktree | worktree | not in MS-Term | Stays English, not declined ("w worktree"). |
| hook | hook (l.mn. hooki) | MS-Term has "punkt zaczepienia" | Kept "hook", as Claude Code. See questions-pl.md 5. |
| presence, presence check | obecność, sprawdzanie obecności | MS-Term ("presence" = obecność) | Tab "Obecność". Buttons "Zainstaluj / Usuń sprawdzanie obecności". |
| settings | ustawienia | MS-Term | Desktop label **Settings** stays. |
| Remote Control | Remote Control; "funkcja Remote Control" | feature name | Never translated. |
| Setup | Konfiguracja | MS-Term ("Setup" = konfiguracja; "Configuration Wizard" = Kreator konfiguracji) | Button and title "Konfiguracja"; "Otwórz konfigurację", "Zamknij konfigurację", "w oknie „Konfiguracja”". See questions-pl.md 2. |
| terminal | terminal | MS-Term | "polecenie dla terminala". |
| repository | repozytorium | MS-Term | |
| remote (origin) | remote | not in MS-Term as noun | "kopia w serwisie GitHub (remote)". |
| branch | gałąź | MS-Term | "gałąź główna" = main branch. |
| commit | commit (l.mn. commity) | MS-Term "zatwierdzenie" | Kept English for git context. See questions-pl.md 5. |
| pull request | pull request | MS-Term "żądanie ściągnięcia" | Kept English (GitHub UI is English). |
| clone | sklonować | MS-Term | |
| memory | notatki (memory) | STYLE-GUIDE 8; MS-Term note = notatka | Server warnings "{n} notes" = "uwagi". |
| local / cloud session | lokalny / sesja w chmurze | MS-Term (cloud = chmura) | Desktop labels **Local**, **Cloud** stay. |
| theme light / dark | motyw jasny / ciemny | MS-Term ("theme" = motyw) | |
| tab, button, checkbox, card | karta, przycisk, pole wyboru, karta | MS-Term | "Na karcie „Konwersacje z innego komputera”". |

### 4. Safety, undo, state

| EN term | pl term | source | notes |
|---|---|---|---|
| backup | kopia zapasowa; verb: tworzyć/zapisywać kopię zapasową | MS-Term | "Synedria zapisuje kopię zapasową". |
| backups folder | folder kopii zapasowych | composed | |
| restore | przywrócić | MS-Term | Button "Przywróć poprzednie ustawienia". |
| undo | cofnąć; button "Cofnij" | MS-Term | Distinct from Cancel = "Anuluj". |
| cancel | Anuluj | MS-Term | |
| log | dziennik; log files = pliki dziennika | MS-Term ("log file" = plik dziennika) | "Dziennik tego uruchomienia". `hook.log` stays. |
| valid | prawidłowy | MS-Term | "to nie jest prawidłowy JSON". |
| unencrypted | bez szyfrowania | MS-Term ("encrypt" = szyfrować) | |
| checksum | suma kontrolna | MS-Term | |

### 5. Verbs for the UI

| EN term | pl term | source | notes |
|---|---|---|---|
| click, double-click, right-click | kliknij, kliknij dwukrotnie, kliknij prawym przyciskiem myszy | MS-Term | STYLE-GUIDE keeps "click". |
| press (keys) | naciśnij (klawisz) | MS-SG 5.5.3 | "naciśnij klawisz F5". |
| select / clear (checkbox) | zaznacz / wyczyść (pole wyboru) | MS-Term ("check box" = pole wyboru; "select" = zaznaczyć) | "Najpierw zaznacz pole wyboru „Rozumiem”." |
| checkbox | pole wyboru | MS-Term | |
| enter | wprowadź | MS-Term ("enter" = wprowadzić) | "Wprowadź swoje imię". |
| type | wpisz | MS-Term ("type" = wpisać) | "wpisz `ssh myserver`". |
| choose | wybierz | MS-Term | |
| open / close | otwórz / zamknij | MS-Term | |
| quit | zamknij całkowicie | MS-Term ("quit" = zakończ) | Desktop label **Quit** stays. |
| expand | rozwiń | MS-Term | |
| go to the X tab / on the X tab | przejdź do karty X / na karcie X | MS-Term (tab = karta) | |
| turn on / turn off | włącz / wyłącz | MS-Term | |
| create | utwórz | MS-Term | |
| remove / delete | usuń / usuń | MS-Term | Polish uses one verb. See questions-pl.md 7. |
| refresh, copy | Odśwież, Kopiuj | MS-Term | |
| Back / Next / Skip / Finish | Wstecz / Dalej / Pomiń / Zakończ | MS-Term | |
| Advanced | Zaawansowane | MS-Term ("Zaawansowany") | Neuter plural (ustawienia). |
| Done (message start) | Gotowe. | MS-Term ("Done" = Gotowe) | |
| Try again | Spróbuj ponownie. | MS-SG 4.2.4 example | |

### 6. Windows terms and labels (STYLE-GUIDE 5)

In texts: Polish Windows label in bold, then the English label in parentheses (not bold).

| English Windows | Polski (Windows) | source | notes |
|---|---|---|---|
| Power Options | Opcje zasilania | MS-Term | verified as term |
| Change plan settings | Zmień ustawienia planu | knowledge, not verified online | |
| Change advanced power settings | Zmień zaawansowane ustawienia zasilania | knowledge, not verified online | |
| Power plan | Plan zasilania | MS-Term | |
| Plugged in / On battery | Zasilanie sieciowe / Zasilanie z baterii | knowledge, not verified online | Check on a Polish Windows. |
| Power buttons and lid | Przyciski zasilania i pokrywa | knowledge, not verified online | |
| Lid close action | Akcja zamknięcia pokrywy | knowledge, not verified online | |
| When I close the lid: | Po zamknięciu pokrywy: | knowledge, not verified online | Used only as prose in `status.sleep.lid`. |
| Do nothing / Sleep / Hibernate / Shut down | Nic nie rób / Uśpij / Hibernuj / Zamknij | knowledge, not verified online; MS-Term: uśpienie, hibernować | |
| sleep (state), hibernate (state) | uśpienie, stan uśpienia; hibernacja | MS-Term ("sleep" = uśpienie, tryb uśpienia) | "przechodzi w stan uśpienia". |
| Properties | Właściwości | MS-Term | Not used in pl.json now. |
| Unblock | Odblokuj | MS-Term ("unblock" = odblokować) | Not used in pl.json now. |
| Extract All... | Wyodrębnij wszystkie... | knowledge, not verified online | Not used in pl.json now. |
| Desktop (Windows) | pulpit (systemu Windows) | MS-Term | Never "Desktop" alone. |
| shortcut | skrót | MS-Term | "skrót na pulpicie". |
| OK | OK | | |
| Settings > System > Optional features > OpenSSH Client | Ustawienia > System > Funkcje opcjonalne > Klient OpenSSH | MS Learn pl-pl ("Klient OpenSSH", "Opcjonalne funkcje" in the search text); "Funkcje opcjonalne" as page name: knowledge | |
| Enter key, Windows key | klawisz Enter, Windows + R | MS-SG 5.5.3 | |
| network drive | dysk sieciowy | MS-Term | |
| drive letter | litera dysku | MS-Term | |
| notification area / clock | obok zegara | MS-Term ("clock" = zegar) | The arrow **^** is not named. |

---

## Bahasa Indonesia (id)

Used for `id.json` (7 Dec 2026). The user is addressed as **Anda** (always with a capital A). Instructions use the bare imperative ("Klik", "Pilih", "Ketik", "Tekan", "Buka"); buttons use the same imperative + object ("Simpan pengaturan", "Pindahkan riwayat sekarang"). No "silakan", "mohon", "tolong" (MS SG 2.1.2). No "mungkin" (hedging).

Sources, read on 7 Dec 2026:
- **MS TBX**: Microsoft Terminology Collection, file `INDONESIAN.tbx` (from `MicrosoftTermCollection.zip`, link on https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology), searched offline. Verified online. Note: this export has about 30,500 entries and lacks many UI strings (no "Undo" label, no "plugged in", no "Do nothing").
- **MS SG**: Microsoft Indonesian Style Guide, `ind-idn-StyleGuide.pdf` (https://aka.ms/indonesian-styleguide). Verified online.
- **knowledge**: knowledge, not verified online.
- **STYLE-GUIDE**: Synedria `docs/STYLE-GUIDE.md`. It wins where it differs from Microsoft.

### General decisions

| Decision | Reason |
|---|---|
| Form of address: **Anda**, capital A | MS SG 2.2 and 4.1.13: every sample addresses the user with "Anda" ("pekerjaan Anda", "Jika Anda ingin..."). |
| Imperative without "-lah", without "silakan" | MS SG 2.1.2 ("Please: simply remove those kinds of word"), 4.1.17 (use active voice and imperative). |
| Quotes in plain text: curly **“ ”** | MS SG 4.1.14: "quotation marks are represented as “…”". Labels in HTML texts use `<b>`. |
| No plural marking: "3 sesi", "{n} file", "para" not used for things | MS SG 4.1.11: the base noun is generic. `Intl.PluralRules('id')` always says "other", so every `...1` key has the same text as its `{n}` key. |
| Count keys that read badly with a bare number use "Label: {n}" | `health.sessions.warn` "Perlu diperiksa: {n}", `server.files.links` "Tautan ... yang tidak diikuti: {n}". |
| Done (message prefix) = **Selesai.** | MS TBX finish = Selesai; same word as the wizard button "Selesai" (Finish). |
| Try again = **Coba lagi.** | MS SG 2.2.1 sample "Periksa, lalu coba lagi". |
| Cannot / could not = **tidak dapat** | MS SG 5.5.2 standard phrases. |
| Update (verb) = **perbarui**, not "mutakhirkan" | MS SG 2.1.2. |
| Phone = **ponsel** | MS SG 2.1.1 (cellular phone = ponsel). |
| Keys stay as on the keyboard: **Enter**, **Windows + R**, **F5** | MS SG 5.5.3 (key names not translated), STYLE-GUIDE 9. |
| Product names and Claude Desktop labels stay English, bold | STYLE-GUIDE 5 and 9. |
| "-nya" with English words uses a hyphen: "GitHub-nya", "checksum-nya", "Code-nya" | Indonesian spelling rule (PUEBI) for foreign words; knowledge. |

### 1. Transfer, move and the words around them

| EN term | id term | source | notes |
|---|---|---|---|
| transfer (n., v.) | transfer, mentransfer, ditransfer | MS TBX (transfer = transfer; file transfer = transfer file) | Only between computers (`transfer.*`, `server.*`). Page header "Transfer ke server". Never "pindahkan". |
| move (v.), move (n.) | pindahkan / memindahkan, pemindahan | MS TBX (move = pindahkan) | Same computer only (`move.*`). Tab "Pindahkan riwayat"; "Previous moves" = "Pemindahan sebelumnya". |
| send | kirim | MS TBX | Button "Kirim ke komputer lain". |
| import | impor, mengimpor | MS TBX | Button "Impor percakapan ini", list "Percakapan yang diimpor". |
| test import | uji impor | MS TBX (validate/test = uji, validasi), decision | Never "dry run". "Uji impor di server (tanpa perubahan di sana)". |
| export | ekspor | MS TBX, MS SG 4.1.19 | Not a UI label now. |
| package | paket | MS TBX | |
| transfer folder | folder transfer | MS TBX (folder = folder) | |
| temporary copy | salinan sementara | MS TBX (temporary file = file temporer), decision | "sementara" is the common word; "temporer" sounds technical. |
| list of changes | daftar perubahan | knowledge | Not "log", not "manifes". |
| overwrite | menimpa | knowledge (Windows "Replace or skip files" dialog uses "Ganti"/"timpa") | "Server tidak pernah menimpa file yang sudah dimilikinya." |
| upload / download (changes) | unggah / unduh | MS TBX | "Unggah perubahan Anda ke GitHub (`git push`)". Noun "unggahan". |
| sync, syncing | sinkronisasi, menyinkronkan | MS TBX (sync = sinkronkan) | |
| sync conflict file | file konflik sinkronisasi | knowledge (not in MS TBX) | Pill "{n} file konflik sinkronisasi". |
| cloud drive | drive cloud | MS TBX (drive = drive; cloud = cloud) | MS TBX also has "kandar" (older); Windows 10/11 use "drive". |
| shared folder | folder bersama | MS TBX ("virtual shared folder = folder bersama virtual"; also "shared folder = folder berbagi") | See questions-id.md 4. |

### 2. Computers, people, places

| EN term | id term | source | notes |
|---|---|---|---|
| server | server | MS TBX | "komputer Anthropic (server)" in the Guide. |
| computer | komputer | MS TBX | "komputer ini", "komputer lain". "PC" only in "PC kantor" (wizard example). |
| device | perangkat | MS TBX | "Akses dari perangkat lain". |
| this computer / here | komputer ini / di sini | MS TBX | |
| person ID | ID pribadi | MS TBX (ID = ID), decision | "ID orang" sounds odd; "ID pengguna" is a different thing (account). |
| email address | alamat email | MS TBX | |
| sign in | masuk | MS TBX | "masuk dengan akun yang sama". |
| helper process | proses pembantu | MS TBX (process = proses), knowledge | |
| home folder (server) | folder pribadi | knowledge | |
| link (URL, symlink) | tautan | MS TBX (link = tautan / link) | |

### 3. Claude Code and Claude Desktop

| EN term | id term | source | notes |
|---|---|---|---|
| session | sesi | MS TBX | |
| conversation | percakapan | MS TBX | |
| project | proyek | MS TBX | The folder where Claude Code works. Not the "Projects" of claude.ai. |
| history | riwayat | MS TBX | |
| history folder | folder riwayat | MS TBX | |
| code folder | folder kode; label "Folder proyek Anda" | knowledge | |
| Claude Desktop list | daftar sebelah kiri Claude Desktop; short "daftar Claude Desktop" | STYLE-GUIDE 8 | Never "bilah sisi" (sidebar). |
| record (Claude Desktop) | entri | MS TBX (entry = entri) | Not "catatan" (that is "notes"), not "log". |
| archive, archived | arsipkan, diarsipkan | MS TBX (archive = arsipkan) | Desktop labels **Archive**, **Archived** > **Unarchive** stay English. |
| worktree | worktree | not in MS TBX | Stays English. |
| hook | hook | not in MS TBX | Stays English (STYLE-GUIDE 9). Buttons name the result. |
| presence check | pemeriksaan kehadiran | MS TBX (presence = kehadiran; check = periksa) | Buttons "Instal pemeriksaan kehadiran", "Hapus pemeriksaan kehadiran". |
| settings | pengaturan | MS TBX | Desktop label **Settings** stays. |
| Remote Control | Remote Control | STYLE-GUIDE 8 | Never translated. |
| Setup | Penyiapan | MS TBX (Setup = penyiapan) | MS SG 2.2.2 sample writes "Konfigurasi Windows 11" for "Windows 11 Setup". See questions-id.md 1. |
| terminal | terminal | MS TBX | |
| repository | repositori | MS TBX | |
| remote (origin) | remote | decision | MS TBX "jarak jauh" is an adjective ("remote access"). Kept as git term. |
| branch | cabang | MS TBX | "Cabang utama" (main branch). |
| commit | commit | decision | MS TBX "penerapan" is not what git users say. "belum di-push". |
| pull request | pull request | decision | MS TBX "permintaan pull"; GitHub Indonesian users say "pull request". |
| clone | kloning | MS TBX (clone = klon) | "Kloning repositori di server." |
| memory | catatan (memory) | STYLE-GUIDE 8 | Folder name `memory` stays. |
| local | lokal | MS TBX | Desktop label **Local** stays. |
| cloud session | sesi cloud | MS TBX (cloud = cloud) | Desktop label **Cloud** stays. |

### 4. Safety, undo, state

| EN term | id term | source | notes |
|---|---|---|---|
| backup | cadangan; verb "menyimpan cadangan", "membuat cadangan" | MS TBX (back up = buat cadangan) | |
| backups folder | folder cadangan | MS TBX | |
| restore | pulihkan, memulihkan | MS TBX | Button "Pulihkan pengaturan sebelumnya". |
| undo | urungkan, mengurungkan, diurungkan | knowledge (Microsoft 365 Indonesian "Urungkan"); MS TBX has only "batalkan" | Chosen to keep Undo apart from Cancel = "Batal". See questions-id.md 2. |
| log | log, file log | MS TBX (log file = file log) | "Log proses ini" (Log of this run). |
| valid | valid | MS TBX (not valid = tidak valid) | "bukan JSON yang valid". |
| unencrypted | tanpa enkripsi | MS TBX (encrypt = enkripsi) | |
| checksum | checksum | MS TBX | |

### 5. Verbs for the UI

| EN term | id term | source | notes |
|---|---|---|---|
| click, double-click, right-click | klik, klik ganda, klik kanan | MS TBX (click = klik; double-click = klik ganda), MS SG 2.2.4 sample "klik Batal" | MS SG 3 prefers "Pilih" (input-neutral); STYLE-GUIDE 6 keeps "click". |
| press (keys) | tekan | MS TBX | Keys only. |
| select / clear (checkbox) | centang / hapus centang | MS TBX (select = centang) | "Centang dulu kotak “Saya mengerti”." For lists: "Pilih proyek". |
| checkbox | kotak centang; short "kotak" | MS TBX (check box = kotak centang) | |
| enter | masukkan | MS TBX | "Masukkan nama Anda". |
| type | ketik | MS TBX | "ketik `ssh myserver`". |
| choose | pilih | MS TBX | |
| open / close | buka / tutup | MS TBX | |
| quit | tutup sepenuhnya | STYLE-GUIDE 8; MS TBX quit = berhenti | Tray label **Quit** stays English. |
| expand | luaskan | MS TBX | |
| go to ... tab, on the ... tab | buka tab ..., di tab ... | MS TBX (tab = tab) | |
| turn on / turn off | aktifkan / nonaktifkan | MS TBX | Pills "aktif" / "nonaktif". |
| create | buat | MS TBX | |
| remove / delete | hapus / hapus | MS TBX (both = hapus) | Indonesian has one common word. "Hapus pemeriksaan kehadiran". |
| install / uninstall | instal / hapus | MS TBX (install = instal; uninstall = hapus instalan) | Button "Hapus pemeriksaan kehadiran" (STYLE-GUIDE 8: not "Uninstall"). Reinstall = "Instal lagi". |
| add | tambahkan | knowledge | "Tambahkan pintasan". |
| skip | lewati | MS TBX (Skip button = Tombol Lewati) | |
| back / next / finish | Kembali / Berikutnya / Selesai | MS TBX | |
| cancel | Batal | MS TBX | |
| copy / paste | salin / tempel | MS TBX | |
| refresh | Refresh | MS TBX (refresh = refresh) | See questions-id.md 3. |
| search | cari | MS TBX | |

### 6. Windows terms and labels (STYLE-GUIDE 5)

In id.json: Indonesian Windows label in bold, then the English label in parentheses.

| EN term / Windows label | id term / label | source | notes |
|---|---|---|---|
| sleep (n.), go to sleep | mode tidur, masuk ke mode tidur | MS TBX (sleep = tidur, moda tidur; sleep mode = tidur) | Windows term. |
| Sleep (lid action) | Tidur | MS TBX | |
| hibernate, Hibernate | hibernasi, Hibernasi | MS TBX | |
| Shut down | Matikan | MS TBX | |
| Do nothing | Jangan lakukan apa pun | knowledge, not verified online | |
| plugged in (prose) | dicolokkan, saat dicolokkan | knowledge, not verified online | |
| Plugged in / On battery (advanced settings dialog) | Dicolokkan / Dengan baterai | knowledge, not verified online | |
| Power Options | Opsi Daya | MS TBX | |
| Change plan settings | Ubah pengaturan rencana | knowledge, not verified online | |
| Change advanced power settings | Ubah pengaturan daya tingkat lanjut | knowledge, not verified online | "tingkat lanjut" = MS TBX (advanced). |
| power plan | rencana daya | MS TBX (also "skema daya") | |
| Power buttons and lid | Tombol daya dan penutup | knowledge, not verified online | "tombol daya" = MS TBX. |
| Lid close action | Tindakan menutup penutup | knowledge, not verified online | |
| lid | penutup | knowledge | |
| laptop | laptop | MS TBX | |
| Properties | Properti | MS TBX | Not used in id.json now. |
| Unblock | Buka blokir | MS TBX | Not used in id.json now. |
| Extract All... | Ekstrak Semua... | knowledge, not verified online | Not used in id.json now. |
| Desktop (Windows) | desktop Windows | MS TBX (desktop = desktop) | Never "Desktop" alone. |
| shortcut | pintasan | MS TBX | |
| OK | OK | MS TBX | |
| Settings > System > Optional features | Pengaturan > Sistem > Fitur opsional | MS TBX (Settings = Pengaturan; System = sistem); "Fitur opsional" = knowledge, not verified online | |
| OpenSSH Client | OpenSSH Client | knowledge | Shown in English in localized Windows. |
| Enter key / Windows key | Enter / Windows | MS SG 5.5.3 | Not translated. |
| network drive | drive jaringan | MS TBX ("kandar jaringan", older form), decision | |
| drive letter | huruf drive | MS TBX ("huruf kandar"), decision | Same choice as "drive". |
| notification area / clock | (ikon) di samping jam | MS TBX (clock = jam) | |
| theme: light / dark | tema: terang / gelap | MS TBX | |
