# Synedria style guide (texts) / Οδηγός ύφους (κείμενα)

For everyone who writes or translates a text of Synedria: the UI (`locales/*.json`), the hook messages, the READMEs and the Guide tab.
Για όποιον γράφει ή μεταφράζει κείμενο του Synedria: τη σελίδα (`locales/*.json`), τα μηνύματα του hook, τα README και την καρτέλα Οδηγός.

---

## 1. Who reads our texts / Ποιος διαβάζει

**EN.** A person who uses Claude Code inside the Claude Desktop app, on more than one computer or with other people. They are not a programmer. They know Windows, files and folders. They do not know git, JSON, hooks or terminals. They read the page in their language, but Claude Desktop is in English.
The test for every text: after reading it, does this person know (1) what the screen shows, (2) what the button will do, (3) what to do next?

**EL.** Ένας άνθρωπος που δουλεύει με το Claude Code μέσα στο Claude Desktop, σε πολλούς υπολογιστές ή μαζί με άλλους. Δεν είναι προγραμματιστής. Ξέρει Windows, αρχεία και φακέλους. Δεν ξέρει git, JSON, hooks ή τερματικό. Διαβάζει τη σελίδα στα ελληνικά, αλλά το Claude Desktop του είναι στα αγγλικά.
Ο έλεγχος για κάθε κείμενο: όταν το διαβάσει, ξέρει (1) τι δείχνει η οθόνη, (2) τι θα κάνει το κουμπί, (3) τι κάνει μετά;

## 2. Voice / Φωνή

| EN | EL |
|---|---|
| Plain, literal, calm. Like a colleague who sits next to you and shows you the clicks. | Απλή, κυριολεκτική, ήρεμη. Σαν συνάδελφος που κάθεται δίπλα σου και σου δείχνει τα κλικ. |
| Say what is true. No hedging: never "maybe", "might", "probably". If we do not know, say "Synedria cannot check this". | Λέμε αυτό που ισχύει. Χωρίς «μάλλον», «ίσως», «μπορεί» (με τη σημασία «ίσως»). Αν δεν το ξέρουμε, γράφουμε «Το Synedria δεν το ελέγχει». |
| No metaphors, no jokes, no marketing ("powerful", "seamless", "easy", "just", "simply"). | Χωρίς μεταφορές, αστεία ή διαφήμιση. Όχι «κοιμάται», «ξύπνιος», «μπλοκάρει», «στήνω». |
| No em dash (the long dash, U+2014). Use a full stop, a colon or parentheses. | Ποτέ μακριά παύλα (U+2014). Τελεία, άνω και κάτω τελεία ή παρένθεση. |
| Do not blame the user. Say what happened and what to do. | Δεν κατηγορούμε τον χρήστη. Λέμε τι έγινε και τι κάνει. |

**Word rules (EL, must follow):** «πρέπει», όχι «χρειάζεται». «χειροκίνητα», όχι «με το χέρι». `tests/test-locales.ps1` checks the hedging words and «χρειάζεται».

## 3. Sentences / Προτάσεις

- One idea per sentence. Aim for 15 words or fewer. Never more than 25.
  Μία ιδέα σε κάθε πρόταση. Στόχος έως 15 λέξεις. Ποτέ πάνω από 25.
- Active voice, present tense. The subject is a person or a program: "Synedria saves a backup", not "a backup is saved".
  Ενεργητική φωνή, ενεστώτας. Υποκείμενο είναι άνθρωπος ή πρόγραμμα: «Το Synedria φυλάει αντίγραφο», όχι «κρατιέται αντίγραφο».
- A lead paragraph (under a tab title) has at most 4 sentences: what you see here, what you can do here, what does not change.
  Η εισαγωγή κάθε καρτέλας έχει έως 4 προτάσεις: τι βλέπεις, τι κάνεις, τι δεν αλλάζει.
- Give the reason only when it changes what the user does ("Close Claude completely, because the files are in use").
  Το «γιατί» μπαίνει μόνο όταν αλλάζει αυτό που κάνει ο χρήστης.

## 4. How we address the user / Πώς μιλάμε στον χρήστη

- **EL:** εσύ, ενικός, φιλικά (όπως ήδη). Οδηγίες σε προστακτική ενικού: «Πάτησε», «Διάλεξε», «Γράψε», «Κλείσε». Όχι «Πατήστε», όχι «θα πρέπει να».
- **EN:** "you". Instructions in the imperative: "Click", "Choose", "Type", "Quit".
- **FR (phase 2):** "vous" (as Windows and Claude in French). **ES:** "tú" (as Microsoft products in Spanish).
- The program speaks about itself in the third person: "Synedria", never "we" / «εμείς».
  Το πρόγραμμα μιλά για τον εαυτό του σε τρίτο πρόσωπο: «το Synedria».
- Grammatical gender of names in Greek: **το** Synedria, **το** Claude Code, **το** Claude Desktop, **το** GitHub, **το** project, **το** hook, **το** branch, **το** repository, **το** cloud, **η** συνεδρία. For a person of unknown gender: «ο/η {person}».

## 5. Labels of other programs / Ετικέτες άλλων προγραμμάτων

**Claude Desktop** labels stay in English, exactly as in its UI, in bold: **Settings** > **Claude Code** > **Connect new sessions to Remote Control**, **Code**, **Local**, **Cloud**, **Open in** > **Cloud**, **Exit**.
Οι ετικέτες του Claude Desktop μένουν στα αγγλικά, ακριβώς όπως στην οθόνη, με έντονα γράμματα.

**Windows** labels: in Greek texts write the real Greek Windows label, then the English label in parentheses, because many people in Greece use Windows in English. Do not invent labels. If a label is not verified, keep the text general ("the line for plugged in") and list it in section 12.
Ετικέτες των Windows: γράφουμε την πραγματική ελληνική ετικέτα και μετά την αγγλική σε παρένθεση. Δεν επινοούμε ετικέτες.

Verified Greek Windows labels (read from the el-GR resource files of Windows 11, 9 Nov 2026):

| English Windows | Greek Windows | Source file |
|---|---|---|
| Power Options | Επιλογές παροχής ενέργειας | powercpl.dll.mui |
| Change plan settings | Αλλαγή ρυθμίσεων σχεδίου | powercpl.dll.mui |
| Change advanced power settings | Αλλαγή ρυθμίσεων παροχής ενέργειας για προχωρημένους | powercpl.dll.mui |
| Power plan | Σχέδιο παροχής ενέργειας | powercpl.dll.mui |
| Plugged in / On battery | Στην πρίζα / Με μπαταρία | powercpl.dll.mui |
| Sleep / Hibernate | Αναστολή λειτουργίας / Αδρανοποίηση | powercpl.dll.mui |
| Power buttons and lid | Κουμπιά ενεργοποίησης και καπάκι | powrprof.dll.mui |
| Lid close action | Ενέργεια όταν κλείνει το καπάκι | powrprof.dll.mui |
| Do nothing | Καμία ενέργεια | powrprof.dll.mui |
| When I close the lid: | Όταν κλείνω το καπάκι: | powercpl.dll.mui |
| Properties | Ιδιότητες | shell32.dll.mui |
| Unblock (file Properties > General > Security) | Άρση αποκλεισμού | shell32.dll.mui |
| Desktop | Επιφάνεια εργασίας | shell32.dll.mui |
| OK | OK | |

**French and Spanish Windows labels** (used in fr.json and es.json, NOT verified: this PC has no fr-FR or es-ES language pack). The English label follows in parentheses, as in Greek. Check them on a French or Spanish Windows before the FR/ES review.

| English Windows | Français | Español |
|---|---|---|
| Power Options | Options d'alimentation | Opciones de energía |
| Change plan settings | Modifier les paramètres du mode | Cambiar la configuración del plan |
| Change advanced power settings | Modifier les paramètres d'alimentation avancés | Cambiar la configuración avanzada de energía |
| Power plan | Mode de gestion de l'alimentation | Plan de energía |
| Power buttons and lid | Boutons d'alimentation et capot | Botones de inicio/apagado y tapa |
| Lid close action | Action de fermeture du capot | Acción de cerrar la tapa |
| Plugged in / On battery | Sur secteur / Sur batterie | Con corriente alterna / Con batería |
| Do nothing / Sleep / Hibernate / Shut down | Ne rien faire / Veille / Veille prolongée / Arrêter | No hacer nada / Suspender / Hibernar / Apagar |
| Properties / Unblock / Extract All... | Propriétés / Débloquer / Extraire tout... | Propiedades / Desbloquear / Extraer todo... |
| Desktop | Bureau | Escritorio |
| OK | OK | Aceptar |

Menu paths use " > " between labels. In locale values that are rendered as HTML (section 11) write `&gt;`; in plain-text values write `>`.
Οι διαδρομές μενού γράφονται με « > ». Σε τιμές που γίνονται HTML γράφουμε `&gt;`.

## 6. Buttons, links, checkboxes / Κουμπιά, σύνδεσμοι, κουτάκια

- **A button starts with a verb and names its result.** The user must know what happens before they click.
  **Το κουμπί ξεκινά με ρήμα και λέει το αποτέλεσμα.**
  - EN: "Turn on Remote Control", "Show what will move (no changes)", "Move the history now", "Remove the presence check".
  - EL: «Ενεργοποίησε το Remote Control», «Δείξε τι θα μεταφερθεί (δεν αλλάζει τίποτα)», «Μετάφερε το ιστορικό τώρα», «Αφαίρεσε τον έλεγχο παρουσίας».
- If a button changes nothing, say so in parentheses: «(δεν αλλάζει τίποτα)» / "(no changes)".
- If a button changes something outside Synedria (Windows, Claude settings), name the thing it changes.
- Exceptions (one word, as in every Windows program): **Copy / Αντιγραφή**, **Refresh / Ανανέωση**, **Undo / Αναίρεση**, **OK**.
- Other texts must quote the button label exactly, so the user can find it. Use «» in plain text and `<b>` in HTML text.
  Όταν ένα κείμενο αναφέρει κουμπί, γράφει την ετικέτα του ακριβώς.
- A checkbox label says what is true when it is ticked: "I understand: ...", «Γράψε μια γραμμή στο hook.log ...». Greek verb: «τσέκαρε το κουτάκι».
- Words for actions on screen: EN "click", "double-click", "right-click", "press" (keys). EL «πάτησε» (κουμπιά και πλήκτρα), «διπλό κλικ», «δεξί κλικ».
- A tab name is a noun: Status, Sessions, Presence, Move history, Guide / Κατάσταση, Συνεδρίες, Παρουσία, Μεταφορά ιστορικού, Οδηγός / État, Sessions, Présence, Déplacer l'historique, Guide / Estado, Sesiones, Presencia, Mover historial, Guía.
- The setup wizard is called Setup / Αρχική ρύθμιση / Configuration / Configuración, the same word on its button, its window title and in the texts that mention it.
- Wizard screens: one idea per screen, readable in 5 seconds. A title (a question or a verb), at most 2 short sentences of lead, one action button, one line that says what the button changes ("what" line, 25 words at most).

## 7. Messages / Μηνύματα

**Success / Επιτυχία.** "Done." + what is true now + the next step if there is one.
«Έγινε.» + τι ισχύει τώρα + το επόμενο βήμα, αν υπάρχει.
> Έγινε. Κάθε νέα συνεδρία σε αυτόν τον υπολογιστή θα ελέγχει ποιος άλλος δουλεύει στο ίδιο project.

**Error / Σφάλμα.** Three parts, in this order: (1) what did not happen, (2) why, if we know, (3) what to do. Technical details go last, after "Details:" / «Λεπτομέρειες:».
Τρία μέρη, με αυτή τη σειρά: (1) τι δεν έγινε, (2) γιατί, αν το ξέρουμε, (3) τι κάνεις. Οι τεχνικές λεπτομέρειες στο τέλος.
> Το Synedria δεν άλλαξε το settings.json, γιατί το αρχείο έχει λάθος μορφή (δεν είναι έγκυρο JSON). Ζήτα από το Claude Code να το διορθώσει και δοκίμασε ξανά. Λεπτομέρειες: {error}

**Warning before an action / Προειδοποίηση πριν από ενέργεια.** What will happen, what the user loses, how to undo it.
Τι θα γίνει, τι χάνεις, πώς το αναιρείς.

**Confirm dialog / Ερώτηση επιβεβαίωσης** (in-page dialog, plain text only). Its two buttons are `app.cancel` (Cancel / Άκυρο) and the label of the button that opened it (for example "Move the history now"). So the text is a question that this button answers, then one sentence on undo or backup.
Ερώτηση που την απαντά το κουμπί της ενέργειας, μετά μία πρόταση για αναίρεση ή αντίγραφο.
> Να μετακινηθούν τώρα {n} αρχεία ή φάκελοι; Αν αλλάξεις γνώμη, πάτησε αργότερα «Αναίρεση» στη λίστα «Προηγούμενες μεταφορές».

**Empty state / Κενή λίστα.** What is missing and how to get it.
Τι λείπει και πώς έρχεται.

**Status pill / Σήμα κατάστασης.** 1 to 4 words, lower case, no full stop: «εγκατεστημένο», «δεν υπάρχει ακόμα», «στο Claude Desktop».
**Status line / Γραμμή κατάστασης** (a line with a coloured dot): a full short sentence with a subject, no full stop: «Στην πρίζα, ο υπολογιστής δεν μπαίνει ποτέ σε αναστολή».

**Hook messages** (`hook.*`, shown inside a Claude Code session): start with "Synedria:", one or two short sentences, who + where + when, then what to do. Plain text, no HTML, no arrays.

## 8. Glossary / Γλωσσάρι

"Explain" = the short explanation we give the first time the term appears on a screen (in the lead text or the help line), not every time.
«Εξήγηση» = η σύντομη εξήγηση την πρώτη φορά που εμφανίζεται ο όρος σε μια οθόνη.

| English term | Ελληνικά στο Synedria | Εξήγηση (πρώτη φορά) | Notes |
|---|---|---|---|
| session | συνεδρία (session) | μια συνομιλία με το Claude Code σε έναν φάκελο | Desktop shows "session". Plural: συνεδρίες. |
| conversation | συνομιλία | | The content of a session. |
| history (of a project) | ιστορικό | οι φυλαγμένες συνομιλίες ενός project | |
| history folder | φάκελος ιστορικού | ο φάκελος όπου το Claude Code φυλάει τις συνομιλίες ενός project (μέσα στο `%USERPROFILE%\.claude\projects`) | |
| project | project (το, τα project) | ο φάκελος όπου δουλεύει το Claude Code, για παράδειγμα `C:\dev\myapp` | Not «έργο»: for an engineer that is a construction project. Not the claude.ai "Projects" feature. |
| code folder (code root) | φάκελος με τα project σου | `C:\dev` | |
| path | διαδρομή | | |
| repository | repository | project που παρακολουθεί το git και έχει αντίγραφο στο GitHub | GitHub and Desktop say "repository". |
| remote (origin) | remote | η διεύθυνση του repository στο GitHub | Prefer «αντίγραφο στο GitHub» and put the term in parentheses. |
| branch | branch | χωριστή εκδοχή του κώδικα στο git | |
| push / pull | ανέβασμα / κατέβασμα αλλαγών | | Greek action words + command in `<code>`: «ανέβασε τις αλλαγές στο GitHub (`git push`)». |
| pull request | pull request | αίτημα στο GitHub να μπουν οι αλλαγές στον κύριο κώδικα | |
| hook | hook (το, τα hook) | μικρή εντολή που το Claude Code τρέχει μόνο του σε συγκεκριμένες στιγμές, για παράδειγμα όταν ξεκινά μια συνεδρία | In buttons name the result: «έλεγχος παρουσίας». |
| hook event | πότε τρέχει | | SessionStart, UserPromptSubmit, Stop, SessionEnd stay in English. |
| presence | παρουσία, έλεγχος παρουσίας | ποιος δουλεύει τώρα σε ποιο project, από ποιον υπολογιστή | |
| active / recent (session) | ενεργή / πρόσφατη | ενεργή = δούλεψε τα τελευταία λεπτά (προειδοποίηση) | Refers to the session (feminine), so it fits any person. |
| shared folder | κοινός φάκελος | φάκελος που βλέπουν όλοι οι υπολογιστές (pCloud, δίσκος δικτύου) | |
| Remote Control | Remote Control | η συνεδρία τρέχει σε αυτόν τον υπολογιστή και τη συνεχίζεις από άλλη συσκευή | Feature name. Never translated. |
| cloud session | συνεδρία στο cloud | τρέχει σε υπολογιστές (servers) της Anthropic | |
| local | τοπικός | σε αυτόν τον υπολογιστή | Desktop label **Local** stays. |
| server (Anthropic) | υπολογιστές (servers) της Anthropic | | |
| backup | αντίγραφο ασφαλείας | | Windows term. Verb: «φυλάει αντίγραφο». |
| restore (settings) | βάζω πίσω | | Button: «Βάλε πίσω τις προηγούμενες ρυθμίσεις». |
| undo | αναίρεση | | |
| settings.json | settings.json | το αρχείο ρυθμίσεων του Claude Code | |
| key (in JSON) | ρύθμιση | | `remoteControlAtStartup` shown in `<code>`. |
| valid JSON | σωστή μορφή (έγκυρο JSON) | | «έχει λάθος μορφή (δεν είναι έγκυρο JSON)». |
| sidebar | η λίστα αριστερά στο Claude Desktop | | Never "sidebar" or «πλευρική στήλη». EN "the list on the left in Claude Desktop", short "the Claude Desktop list". FR «la liste à gauche de Claude Desktop». ES «la lista de la izquierda de Claude Desktop». |
| presence check (the hooks) | έλεγχος παρουσίας | | EN "presence check", FR «vérification de présence», ES «comprobación de presencia». Buttons: Install / Remove the presence check. |
| setup wizard | αρχική ρύθμιση | | EN "Setup", FR «Configuration», ES «Configuración». |
| access from another device (Remote Control + no sleep) | πρόσβαση από άλλη συσκευή | | EN "Access from another device". |
| archived | αρχειοθετημένη | | Desktop "Archive". |
| terminal | τερματικό | παράθυρο εντολών, για παράδειγμα PowerShell | |
| resume command | εντολή για τερματικό / εντολή συνέχισης | | |
| on PATH | ανοίγει σε τερματικό | | Never write "PATH" in the UI. |
| sleep | αναστολή λειτουργίας | | Windows term. Never «κοιμάται», «ξύπνιος». |
| hibernate | αδρανοποίηση | | Windows term. |
| power plan | σχέδιο παροχής ενέργειας | | Windows term. |
| on power / plugged in | στην πρίζα | | Windows label «Στην πρίζα». Not «στο ρεύμα». |
| on battery | με μπαταρία | | Windows label. |
| lid | καπάκι | | |
| laptop | λάπτοπ | | |
| shortcut | συντόμευση | | Windows term. |
| Desktop (Windows) | επιφάνεια εργασίας | | Never "Desktop" alone: it is confused with Claude Desktop. |
| Claude Desktop | Claude Desktop | | Always the full name. |
| quit (an app) | κλείνω τελείως | δεξί κλικ στο εικονίδιο δίπλα στο ρολόι > **Exit** | Closing the window is not enough. |
| log | αρχείο καταγραφής | | Windows term. |
| sync conflict file | διπλό αρχείο από συγχρονισμό | αντίγραφο που φτιάχνει το pCloud ή το Syncthing όταν το ίδιο αρχείο άλλαξε σε δύο υπολογιστές | |
| memory (Claude Code) | σημειώσεις (memory) | σημειώσεις που κρατά το Claude Code για ένα project | Folder name `memory` stays. |
| worktree | worktree | δεύτερο αντίγραφο του project για παράλληλη δουλειά | |
| dry run | «Δείξε τι θα γίνει (δεν αλλάζει τίποτα)» | | Never "dry run" in the UI. |
| manifest | αρχείο καταγραφής της μεταφοράς | | |
| item (file or folder) | αρχείο ή φάκελος | | Never «στοιχείο». |
| install / uninstall | εγκαθιστώ / αφαιρώ | | Button «Αφαίρεσε ...», not «Απεγκατάσταση». |
| enable / disable | ενεργοποιώ / απενεργοποιώ | | |
| browser | browser | | |
| internet | internet | | |

**Plural of English words in Greek:** no English "-s": «τα project», «4 hook», «τα repository» (as the Microsoft Greek style guide).
**Πληθυντικός αγγλικών λέξεων:** χωρίς «-s».

## 9. What stays in English / Τι μένει στα αγγλικά

- Product names: Synedria, Claude, Claude Code, Claude Desktop, Anthropic, GitHub, git, Syncthing, pCloud, OneDrive, PowerShell, Windows, winget.
- Labels of Claude Desktop and Syncthing: **Settings**, **Claude Code**, **Connect new sessions to Remote Control**, **Code**, **Local**, **Cloud**, **Open in**, **Exit**, **File Versioning**.
- Technical words with no common Greek word: project, repository, remote, branch, hook, pull request, worktree, cloud, browser, internet.
- File names, folders, commands, keys and URLs, always in `<code>` where HTML is allowed: `settings.json`, `remoteControlAtStartup`, `hook.log`, `HANDOFF.md`, `MEMORY.md`, `claude --resume`, `git push`, `claude.ai/code`.
- Hook event names: SessionStart, UserPromptSubmit, Stop, SessionEnd.
- Keyboard keys: Enter, Windows + R, F5.
- The tagline is translated (it is the owner's text): «Συνεδρίες σε συγχρονισμό. Δουλειά σε συνέργεια.»

## 10. Numbers, dates, times / Αριθμοί, ημερομηνίες, ώρες

| | EN | EL |
|---|---|---|
| Numbers | digits, also 1 to 9 (they come from `{n}`) | ψηφία |
| Decimal | 1.5 | 1,5 |
| Thousands | 1,024 | 1.024 |
| Time | 24-hour, 14:05 | 24ωρο, 14:05 |
| Date | from the browser locale (`en-GB`: 09/11/2026) | από το browser (`el-GR`: 9/11/2026) |
| Relative time | "5 minutes ago", "just now" | «πριν από 5 λεπτά», «μόλις τώρα» |
| Delay | "after 30 minutes" | «μετά από 30 λεπτά» |
| Units | minutes, hours, seconds spelled out; MB, KB as is | λεπτά, ώρες, δευτερόλεπτα ολόκληρα· MB, KB ως έχουν |
| Ellipsis | three dots "..." | τρεις τελείες «...» |
| Quotes in plain text | "..." | «...» |

**Singular forms / Ενικός.** A key with `{n}` has the plural text. When en.json also has the same key with `1` at the end (`sessions.nSessions` and `sessions.nSessions1`), that key holds the singular text and keeps `{n}`. The code uses it when `Intl.PluralRules` of the current language says "one": n = 1 in English, Greek and Spanish, n = 0 and 1 in French (French writes "0 session"). Every language file must have every `...1` key that en.json has, and no other. Keys without a `...1` partner (for example `status.afterMin`, `health.sessions.warn`, `move.counts`) are written so that they also read well with 1, or they never get 1.
Ένα κλειδί με `{n}` έχει τον πληθυντικό. Το ίδιο κλειδί με `1` στο τέλος έχει τον ενικό, με `{n}`.

## 11. Technical rules for the locale files / Τεχνικοί κανόνες

- Same keys in every file as `en.json`. Keep every `{placeholder}` with the same name. Keep arrays as arrays. `guide.choose.rows` items keep the `text|label` format.
- Valid UTF-8 JSON. Run `powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-locales.ps1` after every change.
- `hook.*` and `time.*` are also read by `hooks/presence.ps1` with a simple regex: plain JSON strings, no arrays, no HTML.
- **Where HTML works.** A value is inserted as HTML only when `app/web/app.js` reads it with `th(...)` or `tl(...)`, or when `index.html` uses it in `data-i18n="..."`. On 9 Nov 2026 these are: `app.tagline`, `app.language`, `app.stop`, `app.stoppedTitle`, `app.stoppedText`, `app.machineTranslated`, `tab.*` (menu), `palette.open`, `ui.setup`, `ui.setupSub`, `ui.setupSubDone`, `ui.skipToContent`, `wizard.hooks.what`, `wizard.rc.what`, `wizard.done.nextText`, `status.lid.step1`..`step5`, `status.rc.desktopPath`, `presence.how1`..`how4`, `move.when1`..`when3`, `move.desktopWarn`, `move.quitClaude`, `transfer.quitClaude`, `guide.lead`, `guide.*.what`, `guide.*.good`, `guide.*.limits`, `guide.*.steps`, `guide.choose.rows`, `guide.rules.list`, `guide.sources`. Here use `<b>` for labels, `<code>` for files and commands, `&gt;` and `&lt;`. To check again after a UI change: `grep -o "th('[^']*'" app/web/app.js app/web/wizard.js` and `grep -o 'data-i18n="[^"]*"' app/web/index.html`.
- `hook.*` in **en.json** is not used by the hook: for English, `hooks/presence.ps1` uses its own built-in strings (lines 153-154). Keep both the same when you change one.
- A text that names another key's label (a button, a tab, a checkbox) must contain that label exactly, in every language. Example: `sessions.resumeHelp` quotes `sessions.copyResume`; `move.applyLocked` quotes `move.btnCheckAgain`.
- **Everywhere else the text is escaped:** `<b>` or `&gt;` would show as characters. Use «» (EL) or "" (EN) for labels and a plain `>`. This includes every server message (`*.err.*`, `*Ok`, `move.applied`, ...), the confirm dialogs, pills, titles (`guide.*.title`), labels, placeholders, tooltips (`data-i18n-title`) and screen-reader labels (`data-i18n-aria`).

## 12. Labels not verified on screen / Ετικέτες που δεν ελέγχθηκαν στην οθόνη

- Claude Desktop: the tray menu item **Exit** (Claude Desktop 20.12914.0, seen on 2 Jan 2027; older texts said "Quit"); the session menu above the conversation with **Open in** > **Cloud**; the **Local** / **Cloud** environment switch next to the message box. They come from the documentation of Claude, not from a screenshot.
- Windows 11: the arrow **^** next to the clock that shows hidden tray icons (we do not name its tooltip).
- All French and Spanish Windows labels (table in section 5).
- GitHub: the release page with the ZIP (English UI of GitHub).

## 13. Checklist before you commit a text / Έλεγχος πριν από το commit

1. Does each button start with a verb and say the result? / Κάθε κουμπί ξεκινά με ρήμα και λέει το αποτέλεσμα;
2. Does each error say what happened, why and what to do? / Κάθε σφάλμα λέει τι έγινε, γιατί, τι κάνεις;
3. No em dash, no hedging, no metaphor, no «χρειάζεται», no «με το χέρι»?
4. Claude Desktop labels in English and exact? Windows labels real (section 5)?
5. Every term from the glossary, explained the first time on the screen?
6. HTML only in the keys of section 11?
7. `tests\test-locales.ps1` passes?
