**English** · [Ελληνικά](README.el.md)

# Synedria

**One place for all your Claude Code conversations.**

Claude Code in Claude Desktop keeps each conversation on the computer where it started. Synedria moves them, with their whole history, to another PC or to a Mac that stays on. Then you continue from any computer or from your phone.

I am a civil engineer, not a programmer. I built Synedria with Claude because I needed it. It moved all 104 conversations of my office PC to a Mac mini, together with the files that are not in git.

Free and open source (MIT). The app runs on Windows. It is in 15 languages. It comes with a [guide to run a Mac mini as a 24/7 server](docs/MAC-SERVER-GUIDE.md): UPS, automatic restart, nightly backup, phone alerts, remote access with Tailscale.

> **Version 0.9.3, preview.** Synedria reads files of Claude Desktop and Claude Code whose format is not published. A Claude update can change them, and then Synedria needs a fix. Feedback and translation corrections are welcome.
>
> Synedria is an independent program. It is not made by Anthropic and is not affiliated with Anthropic.

## New in 0.9.3

These are in the Windows program.

- **Save to a file** and **Open a file** (**Sessions** tab): save one or more conversations to one file and open it on the other PC. No shared folder is needed. The file is not encrypted. Nothing changes before you click **Import the conversations that you chose**.
- **Save a readable copy** (**Sessions** tab): one conversation as one web page for reading. Before a conversation goes into a file, Synedria warns about well known formats of keys and passwords (numbers only; it does not find every secret).
- **Automatic deletion of old conversations** (**Status** tab): Claude Code deletes conversations older than 30 days by default. Claude Code 2.1.248 or newer keeps the ones from Claude Desktop, unless a setting gives them a limit. The card shows how many are close to the limit. One button raises the limit to 3650 days, with a backup and an undo button.
- **Tested versions**: the **Status** tab and the [table below](#tested-versions-of-claude) show with which Claude Desktop and Claude Code each version of Synedria was tested, or that no test is recorded.
- **[What leaves this computer](#what-leaves-this-computer)**: the full list, also in the **Guide** tab.

## What it does

Double-click `Synedria.cmd`. A page opens in your browser at `http://localhost:4747/`. The page runs only on your computer. It has six tabs:

| Tab | What it does |
|---|---|
| **Status** | Shows what is installed (Claude Code, Claude Desktop, Git). Turns off sleep while plugged in and puts the old settings back. Turns **Remote Control** on or off. Shows how many old conversations Claude Code will delete in the next 14 days, and keeps them for 3650 days with one click. **Check for a new version** asks GitHub only when you click. |
| **Sessions** | Shows every project and every session that Claude Code saved on this computer, with the titles of Claude Desktop. **Send to another computer** puts one conversation into one file in a shared folder. On the other computer, **Import this conversation** adds it to Claude Desktop with all its messages. A backup is kept, and you can undo. Without a shared folder: **Save to a file** here, **Open a file** on the other PC. |
| **Server** | Moves the conversations of this PC to your server (for example a Mac mini that stays on), over SSH. It takes the whole history of each conversation, the files of each project that are not in git, the `.env` files, and, only if you check the box "Also upload to GitHub", the work that exists only on this PC (to separate `transfer/...` branches, never to `main`; a branch with a `.env` file inside its commits is not uploaded). Before you check the box, the page shows the list of files that would go. First it runs a test import on the server and shows the report. It checks every file with SHA-256. The connection check says whether Claude Code is on the server and signed in, and the command for the next step. |
| **Presence** | Adds 4 small hooks to Claude Code. When you open a session, Synedria checks if someone else, or you on another computer, already works in the same project. If yes, it writes a warning in the session. |
| **Move history** | If you moved the code of a project to another folder, it moves the history to the right place. First it shows the plan. Then it moves, with an undo button. It never deletes. |
| **Guide** | The official ways to work on the same sessions from several devices (cloud sessions, **Open in** > **Cloud**, **Remote Control**), and which one to choose. |

Words you will see:
- A **project** is the folder where Claude Code works, for example `C:\dev\myapp`.
- A **session** is one conversation with Claude Code in a project.
- A **hook** is a small command that Claude Code runs by itself, for example when a session starts.

## Limits of the preview

- Synedria reads the conversation files of Claude Code and the session records of Claude Desktop. Anthropic does not publish their format. After a Claude update, check the release notes of Synedria before you move conversations.
- After a move with the **Server** tab, the conversations are on the Mac and open with `claude --resume`. Synedria does not put them in the list on the left of Claude Desktop on the Mac. From PC to PC it does; restart Claude Desktop to see them.
- Tested in real use (with version 0.9.1): the move of 104 conversations from a Windows 11 PC to a Mac mini (Server tab), send and take between 2 PCs, and presence between 2 PCs. Version 0.9.3 changed the Server tab and the transfer between PCs, and added **Save to a file**. The Python and JavaScript parts have automatic tests. The test of the PowerShell part on a real Windows PC is written in the [changelog](CHANGELOG.md). Not tested yet: a clean PC that never had Synedria, and other people's setups.
- Synedria reads your projects from `C:\dev`. If your projects are in another folder, open the **Status** tab and click **Change the folder with your projects**.

## Tested versions of Claude

Claude Desktop gets new versions several times a week. This table says with which version each Synedria was tested on a real computer. The **Status** tab shows it next to the version that it finds on your computer.

| Synedria | Claude Desktop | Claude Code | Date of the test |
|---|---|---|---|
| 0.9.3 | not recorded | not recorded | not recorded |
| 0.9.1 | not recorded | not recorded | not recorded |
| 0.9.0 | not recorded | not recorded | not recorded |

Is your Claude newer, or is the test not recorded? Before you move many conversations, make a test with one conversation first.

## What you need

- Windows 10 or 11. Windows PowerShell 5.1 is already part of Windows.
- Claude Desktop with Claude Code, or Claude Code in a terminal.
- Git for Windows, version 2.29 or newer (`git --version`). Presence and the Server tab use it.
- For the Server tab: a Mac that you reach with `ssh` from this PC, with Python 3. See the [Mac server guide](docs/MAC-SERVER-GUIDE.md).
- For presence and send/take between computers: a folder that all computers see, for example a cloud drive or a network drive.
- Before you move conversations: set `"cleanupPeriodDays": 3650` in `~/.claude/settings.json` on the receiving computer. On a Windows PC, the button **Keep conversations for 3650 days** on the **Status** tab does it, with a backup and an undo button. Claude Code deletes conversations older than 30 days by default, and a moved conversation keeps its old date. Claude Code 2.1.248 or newer keeps the ones from Claude Desktop, unless a setting gives them a limit.

## If you have a Mac

- The Synedria window (`Synedria.cmd`) runs only on Windows. There is no Mac app.
- A Mac can be the **server** that holds your conversations. PC to Mac is the main use and is tested in real use (104 conversations). The Mac receives them with `scripts/mac/import-from-windows.py`. See the [Mac server guide](docs/MAC-SERVER-GUIDE.md), which also says which Mac we tested.
- Mac to PC: the script `scripts/mac/export-for-windows.py` packs the conversations and `.env` files of a Mac for a Windows PC. It runs in the Terminal and has no window. On the PC, the package opens with `python scripts\mac\import-from-windows.py PACKAGE` in PowerShell, not in the Synedria window. This is a test that changes nothing. Add `--execute` to import, and `--desktop all` (with Claude Desktop closed) to see the conversations in the list of Claude Desktop. A conversation that this PC has already is not updated: new messages from the Mac do not come into it, and the report names it. When the folder of a project has another name than its repository, add `--map REPOSITORY="FOLDER"`, or the conversation is there twice. The PC needs Python 3.8 or newer. 7-Zip is needed on both sides, except when you pack with `--staging-only`: this makes a plain folder that is not encrypted and holds the `.env` files. It has automatic tests. It is not yet tested in a real move.
- Not available yet: presence on a Mac (the presence check is a PowerShell program, so it runs only on Windows).
- **Mac to Mac (new, phase 1, Terminal only).** The script `scripts/mac/move-to-server.py` moves the conversations of a MacBook to a Mac server over SSH. It was tested with real SSH between two accounts of a clean Mac (a GitHub runner, macOS 15 on Intel, 254 test conversations). On 1 January 2027 one test conversation also moved over the local network from a MacBook (Intel, macOS 13.7.7) to a Mac mini (Apple silicon, macOS 27.2) and continued there. The option `--desktop` is not tested between two real Macs. So run the dry run first, and before the first `--desktop` run keep a Time Machine copy or a `ditto` copy of your Desktop folder. The commands (the server needs SSH key or agent login, and Python 3.8 or newer):
  - `python3 scripts/mac/move-to-server.py --host user@macmini.local` is a **dry run** by default. It exports here, copies the package to the server, runs a test import there, shows the report and removes the package again. Nothing is imported. The report shows the projects, the conversations and the bytes, the SHA-256 of each file, paths that have no place on the server, the Desktop records, and the exact command for the real run.
  - `--execute` does the real import. It makes a backup first (`~/synedria-backups` on the server), never overwrites a file, never deletes one, checks everything with SHA-256 and removes the package copies.
  - `--desktop all` (or some names) also imports the Claude Desktop records. The Claude app on the server must be closed. The script never closes it, because the Claude app of the server carries Remote Control for all your conversations.
  - `--files` also moves the files outside git (never over an existing file; a different existing file gets a copy in a side folder).
  - `--push` first pushes work that is not saved to `transfer/...` branches on GitHub, never to `main`. A branch with a `.env` file inside its commits is not pushed.
  - `--check` prints the state of the server (sleep, FileVault, login, Python, Claude Code). The script changes nothing there. Claude Code can update its own settings file when it is asked.
  - `--only name1,name2` limits the move to some projects, and `--report file.md` also writes the report to a new file.
- To continue a conversation from any computer or phone after the move, use Claude's Remote Control or claude.ai/code. The guide explains how.

## Install

**Way 1, with git (updates itself).** Open PowerShell and type:

```powershell
git clone https://github.com/DimitrisPapalexiou/synedria.git C:\dev\synedria
```

Each time Synedria starts, it takes the new version from GitHub (only when you did not change its files).

**Way 2, the ZIP of a release.**

1. Open the [latest release](https://github.com/DimitrisPapalexiou/synedria/releases/latest). Download `synedria-0.9.3.zip` and `SHA256SUMS.txt`.
2. Check the file. In PowerShell: `Get-FileHash -Algorithm SHA256 $env:USERPROFILE\Downloads\synedria-0.9.3.zip`. The result must be the same as the line of the ZIP in `SHA256SUMS.txt` (capital or small letters do not matter).
3. Unblock the ZIP. Synedria has no paid code signing certificate, so Windows does not know the publisher. Right-click the ZIP > **Properties**. On the **General** tab, tick **Unblock** and click **OK**.
4. Right-click the ZIP > **Extract All...** and choose `C:\dev`. You get the folder `C:\dev\synedria`.

A copy from the ZIP does not update itself. Download the new release when one comes out.

**Then, for both ways:**

1. Double-click `C:\dev\synedria\Synedria.cmd`. A black window opens and the page opens in your browser. If Windows shows "Windows protected your PC", click **More info** > **Run anyway**.
2. Keep the black window open while you use Synedria. To close Synedria, click **Close Synedria** on the page.
3. The first time, a short **Setup** opens. Nothing changes until you click a button.

To let Claude Code install Synedria for you, give it the file [`windows/AI-INSTALL.md`](windows/AI-INSTALL.md).

## Safety

- Synedria changes something only when you click a button. For example: the `hooks`, `remoteControlAtStartup` and `cleanupPeriodDays` settings in `~/.claude/settings.json`, the sleep settings of the power plan (plugged in only), the place of history files, a conversation that you import, a shortcut on the Desktop.
- One thing happens without a click: a git copy of Synedria takes its own new version from GitHub when it starts. It changes only the files of Synedria.
- Before every change it saves a backup in `%LOCALAPPDATA%\Synedria\backups`. The button that puts the change back is on the same tab.
- It never deletes conversations. It never reads or copies `.credentials.json` or `~/.claude.json`.
- The page works only on your computer (`localhost`). It does not accept requests from other computers or other pages.
- The Server tab connects to your server with your own SSH key. It sends the conversations only to your server. Work that exists only on this PC goes to the GitHub remote of each project, to `transfer/...` branches, only when you check the box "Also upload to GitHub" (off by default). It sends nothing to any other place.

## What leaves this computer

Synedria has no account, no server of its own and no usage statistics. It sends something only in these cases:

- **When it starts**, without a click: a copy that you installed with git asks GitHub for a new version of Synedria and downloads it. It sends nothing from your files.
- **Check for a new version** (in **Status**), only when you click it: Synedria asks GitHub for the number of the newest version. The request carries the name Synedria and, as with every connection, your IP address. It sends nothing from your files, and it downloads and installs nothing.
- **Send to another computer**: one conversation goes to your shared folder as a ZIP. The ZIP is not encrypted. Everyone who sees the folder can read it.
- **Save to a file**: the file goes to your Downloads folder and is not encrypted. Synedria sends it nowhere. **Save a readable copy**: a web page in the same folder, also not encrypted.
- Both files, from **Send to another computer** and from **Save to a file**, hold more than the messages: the folder of the project, the name of the computer and of the Windows user, the versions of Synedria, Claude Code and Claude Desktop, and the ids of your Claude account and organization. With these ids, the other computer finds the right list in Claude Desktop.
- **Create and check this folder** (in **Setup**): Synedria writes a small test file in the shared folder and deletes it at once.
- **Install the presence check**: from then on, each session in a project with a git address (origin) or a .claude/project.json file writes a small file in the shared folder. It has your name, the computer, the project, the branch, the times and ids of the session and of you. A warning also goes to Claude, as part of the conversation.
- **Check the connection** and **Find the projects**: Synedria connects to your server with SSH and changes nothing there. Claude Code can update its own settings file when it is asked. **Find the projects**, and later **Prepare the transfer**, also ask the git address (origin) of each project which commits it has.
- **Prepare the transfer**: the conversations of the projects that you chose, their entries in Claude Desktop, the memory of Claude for them, their .env files and a list of the files that are not in git go to your server with SSH. After **Transfer now**, these files go too. **Check again on the server** sends only the ids of the conversations.
- **Also upload to GitHub the work that exists only on this computer**: only if you check this box, this work goes to the git address of each project when you prepare the transfer.

**What Synedria does not transfer**

- Your sign-in to Claude: `~/.claude/.credentials.json` and `~/.claude.json`.
- Your settings in `~/.claude`: settings.json, skills, commands, agents and plugins.
- Files that Claude saved from connectors: the folders `connector-downloads` next to the conversations.
- The history of Claude Code outside the conversations: `history.jsonl`, plans, task lists and the undo copies in `file-history`.
- From PC to PC: the code of the project, the memory of Claude for the project, and the permissions that you gave in the conversation.

## Languages

English and Ελληνικά are checked by a person. The other 13 are machine translations and the page says so:
[Deutsch](locales/de.json) · [Español](locales/es.json) · [Français](locales/fr.json) · [Bahasa Indonesia](locales/id.json) · [Italiano](locales/it.json) · [日本語](locales/ja.json) · [한국어](locales/ko.json) · [Nederlands](locales/nl.json) · [Polski](locales/pl.json) · [Português (Brasil)](locales/pt-BR.json) · [Русский](locales/ru.json) · [Türkçe](locales/tr.json) · [简体中文](locales/zh-Hans.json)

**Improve a translation:** open an issue with the [translation form](https://github.com/DimitrisPapalexiou/synedria/issues/new?template=translation.md). Write the key, the current text and your text. To add a language, see [`locales/README.md`](locales/README.md).

## For developers

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1
```

```bash
python3 -m unittest discover -s tests -p "test_*.py"
node tests/test-web.js
node tests/test-file-web.js
node tests/test-server-web.js
node tests/test-status-web.js
```

The tests use temporary folders only. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. Copyright (c) 2026 Dimitris Papalexiou. Flag icons: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
