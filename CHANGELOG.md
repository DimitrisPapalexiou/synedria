# Changelog

All notable changes to Synedria are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The versions are preview versions until 1.0.

## 0.9.3 preview, 2027-01-01

This version has the new work of 0.9.3 and the fixes of an independent review of 0.9.1 (23 December 2026). The fixes were prepared as 0.9.2, which was never published on its own.

TO CHECK AFTER THE TEST: the PowerShell part was tested on a real Windows PC (write here what was tested and the result; if it was not, write "not yet tested on a real Windows PC").

Mac to Mac: the Terminal script was tested with real SSH between two accounts of a clean Mac (a GitHub runner, macOS 15 on Intel, 254 test conversations). On 1 January 2027 one test conversation moved over the local network from a MacBook (Intel, macOS 13.7.7) to a Mac mini (Apple silicon, macOS 27.2); it arrived with every message and continued there with Claude Code 2.1.358. The option `--desktop` is not tested between two real Macs.

### Added

- Sessions: **Save a readable copy**. One conversation becomes one web page in Downloads, for reading and printing: your messages, the messages of Claude and one folded line per tool call. The page has no script and makes no request. It cannot be opened in Claude.
- Sessions: **Possible keys and passwords**. Before **Save to a file**, **Send to another computer** and the readable copy, Synedria looks for well known formats of keys and passwords and shows the number of each kind, never the value. It warns and does not block. It does not find every secret.
- Status: **Check for a new version**. Only when you click it, Synedria asks GitHub for the number of the newest release and gives the link to its page. It downloads and installs nothing.
- Server: the connection check also says whether Claude Code is on the server (path and version) and whether it is signed in, with the command for the next step. A missing Claude Code is a warning, not a stop. The same in `move-to-server.py --check`.
- Sessions: **Save to a file** and **Open a file**. Choose one conversation, several, or all of one project, and save them to one file in Downloads. On the other PC, open the file or drag it into the page. The plan shows each conversation (new, continued on the other computer, the same, longer here, continued on both, project folder missing), and nothing changes before you click **Import the conversations that you chose**. One **Undo** for the whole import. No shared folder is needed. Design: `docs/SAVE-OPEN-FILE.md`. The idea comes from [claude-code-export-import](https://github.com/Dangelo123/claude-code-export-import).
- The plan has a warning when Claude worked without asking for permission in a conversation, or in a git worktree.
- Status: **Automatic deletion of old conversations**. The card shows how many conversations of this PC pass the limit of Claude Code (`cleanupPeriodDays`, 30 days by default) in the next 14 days, when the first one does, and how many are older already. Claude Code 2.1.248 or newer keeps the conversations of Claude Desktop, unless a setting gives them a limit. One button sets the limit to 3650 days. It never lowers a higher value, saves a backup first, changes only this value, and can be undone. When a project has a smaller value in its own settings, the card names the file: Claude Code then deletes conversations of all projects with that value.
- Status and README: with which Claude Desktop and Claude Code each version of Synedria was tested (`app/compatibility.json`). When the Claude of this PC is newer, or no test is recorded, the page says: make a test with one conversation first.
- Guide and README: what leaves this computer, and what Synedria does not transfer.
- Guide: how to find a conversation that is missing from the list in Claude Desktop, with the official ways.
- Tests: a workflow on macOS for the tests that Linux skips.
- Status: a field to change the folder with your projects.
- `scripts/mac/import-from-windows.py --summary FILE` and `scripts/mac/verify-transfer.py --package DIR`.

### Changed

- PC to PC, also with the transfer folder: the settings of a conversation do not come with it any more (permission mode, permissions that you gave, MCP servers, e-mail address). A conversation that is new on a computer starts with the default permissions, also between your own computers. A conversation that is already there keeps its settings.
- The button **Copy the terminal command** writes a command for PowerShell or, when you choose it on the Sessions page, for Command Prompt (cmd).
- Undo first says how many conversations continued after the import. An import that stopped in the middle (power cut) is in the list and can be undone.
- Server tab and `move-to-server.py`: when `cleanupPeriodDays` of the server is below 365 or unknown, the warning is shown again after the move.
- `move-to-server.py` names what it sends before it sends it: the number of conversations and of `.env` files, and the server.
- README and `SECURITY.md`: what the PC needs to open a package of a Mac, where the moved conversations show, and what leaves your computer.
- Synedria looks again right before it replaces a file: when Claude was opened or the file changed, that conversation stays out.

### Fixed

- Server: **Prepare the transfer no longer uploads to GitHub by itself.** A new box "Also upload to GitHub the work that exists only on this computer" is off by default, and the page shows the list of files that would go before you check it. Synedria uploads nothing that this list did not show: a branch or snapshot with files that appeared after the list stays on the computer, and the page names them. "On GitHub" is what GitHub answers at that moment, not what this computer remembers: a branch that you deleted on GitHub because it held a password does not go up again. When another computer pushed newer commits, Synedria downloads only their objects, so that the list has only the work of this computer; no branch, setting or file changes (needs Git 2.29 or newer). When GitHub does not answer, or the commits do not arrive, Synedria says so and uploads nothing of that project. A branch whose commits hold a `.env` file is never uploaded, and the same for a snapshot on top of such commits (`.env.example`, `.env.sample`, `.env.template` and `.env.dist` are allowed and listed). The texts that said "never .env" and "everything on this computer is already on GitHub" are corrected.
- Server: a second transfer of a conversation that went on after the first one does not update it on the server (the server never writes over a file). The check now compares with the package: such a conversation is orange, named, and left out of "Safe to archive". The same for a conversation that you continued here between **Prepare** and **Transfer now**, and for one that the check did not find, could not read or did not check. `scripts/mac/move-to-server.py` ends with exit code 10 when a conversation was not updated.
- PC to PC: a conversation that continued on both computers is no longer replaced without a question. Synedria replaces a copy only when the other computer just added to it; otherwise it asks, and the plan says "continued on both computers". The Claude Desktop record follows the conversation. Lines that Claude writes by itself when it closes do not count as messages, and a changed title alone is not a conflict: the title that was given last stays.
- PC to PC: a package can name only real conversation ids. A package that was made to do harm could name "memory" and write into the memory folder of a project, which Claude reads in every new conversation.
- PC to PC: when the copy into the backups folder fails, the file of this computer stays untouched and out of the list for **Undo**. **Undo** checks that the backup is there and complete before it moves anything.
- PC to PC: sending a conversation stops and asks for a folder when Synedria is set up for a team and no own transfer folder is set (the ZIP is not encrypted), or when no shared folder is set at all (the package stayed on the same computer). Saving the automatic folder as your choice does not change that.
- Server: one section "What was NOT transferred" on the ready card and at the end: conversations opened in the projects folder itself or outside it (counted as conversations, not folders), `.env` files that were not placed because the project folder is missing on the server, conversations not updated, memory and `.env` files that the server has with other content, and work that did not go to GitHub (box not checked, stash, commits without a branch, folders without git, files over 50 MB). The same in the reports of the Mac scripts.
- Install by an AI agent (`windows/AI-INSTALL.md`): the user starts Synedria with a double-click. Started by Claude Desktop, its files could go to a private folder of the Claude app that Windows deletes with the app. `tools/check-install.ps1` warns when such a folder exists.
- Server: a file like `agent-....jsonl` or `....orphaned-....jsonl` next to the conversations stopped the whole check after the move ("0 conversations checked"). Such files still travel, and the check looks at the conversations only.
- Sessions: a conversation that came from another computer into a different folder showed the folder of the other computer, and **Copy the terminal command** did not start Claude. Now it is the folder of this computer.
- PC to PC: a conversation that changed its folder in the middle, and has no record in Claude Desktop, went to its old folder on the other computer. Now it goes to the folder where it is.
- Mac scripts with `--desktop`: the permissions, MCP servers and e-mail address of a conversation do not come with it any more, as from PC to PC. Claude asks for permission again.
- Server, **Also upload to GitHub**: work without a commit did not go up from a computer where git has no name and e-mail. Now it does; the settings of git stay as they are.
- A project folder named `video-work` was left out of the upload to GitHub without a message.
- Server: the job folder on the server is 700 and files outside git placed there are 600.
- Status, Presence: the message about a broken `settings.json` of Claude Code no longer shows the text of the JSON error. In Windows PowerShell 5.1 this text holds the contents of the file, also keys and tokens. It appeared only on the page of this computer.
- Settings: a `config.json` that cannot be read (for example `"D:\Projects"` with one backslash) is never written over. The page says so, a copy goes to the backups folder, and no action answers "saved" while nothing is saved.
- The texts say **Exit**, as the menu of Claude Desktop next to the clock does now (it was "Quit").
- After an import, the page and the Guide say why a conversation can be in the list twice: with Remote Control on at the other computer, its own copy shows there too, with a screen icon.
- **Copy the terminal command**: folders with a `$`, a backtick or brackets in the name, and another drive or a network folder in Command Prompt. When the folder cannot be opened, Claude does not start in another one. A folder text with a double quote or a line break (a conversation from another person) never goes into the command.
- A path that is too long for Windows PowerShell has its own text, not "the package is damaged".
- A second start of Synedria during a long job says that Synedria is busy, not that another program uses the port.

## 0.9.1 preview, 2026-12-22

### Added

- Mac to Mac, phase 1 (Terminal only): `scripts/mac/move-to-server.py` moves the conversations of a MacBook to a Mac server over SSH. Dry run by default; `--execute`, `--desktop`, `--files`, `--push`, `--check`. New: automatic tests pass, but on 2026-12-21 it was not tested on two real Macs.
- New website with 15 languages (2026-12-20). New layout with alternating sections (2026-12-21).
- "If you have a Mac" section in the README and a "Which Mac" note in the Mac server guide (2026-12-20).
- Remote access with Tailscale, as a fifth item of the Mac mini block on the website and in the README (2026-12-21).
- Presentation page with 12 slides, in English and Greek, at `/presentation/` on the website (2026-12-21).
- Website: an animated diagram shows how the conversations of all computers move to one Mac mini and how every device then works on it. It pauses off screen, has its own pause button, and respects the "reduce motion" setting (2026-12-22).
- Website: every language has its own address (`/el/`, `/de/` ...), with a sitemap, `robots.txt`, share pictures and structured data, so search engines can find each one. Old `?lang=` links still work (2026-12-22).
- Python and JavaScript tests run on Linux in GitHub Actions (2026-12-20).
- `SECURITY.md` and Dependabot for GitHub Actions (2026-12-20).
- A warning when `cleanupPeriodDays` on the receiving computer is below 365 or not set: in the Server tab after the test import, and in the report of `scripts/mac/import-from-windows.py`. It only warns; it changes no setting (2026-12-22).

### Changed

- Newer GitHub Actions (Node 24) (2026-12-20).
- Website: the first lines now say that another device sees a conversation through Remote Control only while that PC is on and awake. The download button gives the ZIP directly. The footer is translated in all 15 languages, Greek install steps use the Greek names of the Windows buttons, and there is an own "page not found" page and a `/en/` address (2026-12-22).

### Fixed

- Moving from Windows to a Mac server: files now keep their original modification date on the server (`scp -p`), so the order of conversations in the list stays the same.

## 0.9.0 preview, 2026-12-20

The first public release.

### Added

- Six tabs: Status, Sessions, Server, Presence, Move history, Guide.
- Moves conversations, with their whole history, from a Windows PC to a Mac server over SSH.
- Test import first, SHA-256 check on every file, backup before every change.
- Never deletes conversations.
- Presence check with 4 hooks in Claude Code.
- 15 languages. English and Greek are checked by a person, the other 13 are machine translations.
- MIT license.
- Mac mini server guide (`docs/MAC-SERVER-GUIDE.md`).

### Tested

- Tested in real use: 104 conversations from a Windows 11 PC to a Mac mini; send and take between 2 PCs; presence between 2 PCs.
- Not tested yet: a clean PC that never had Synedria.

## Plans

What we plan for version 1.0 and what is only an idea is on the website: <https://synedria.dev/roadmap/>. It is a plan, not a promise. There are no dates.
