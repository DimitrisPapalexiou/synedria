# Synedria: install guide for an AI agent (Windows)

You are an AI coding agent (for example Claude Code) and the user asked you to install Synedria on their Windows computer. Follow this file step by step. It is written for you, not for the user. Talk to the user in their own language.

## Rules for you

1. **Check the OS first.** This guide is for Windows 10/11 only. On macOS or Linux, stop and tell the user that the Synedria app runs on Windows. A Mac is used only as the server that receives the conversations (see `docs/MAC-SERVER-GUIDE.md`).
2. **Read-only checks first.** Do not change anything before the user says OK to the plan.
3. **Show the plan and wait for an explicit OK.** Then do the steps in order.
4. **Ask before every settings change** (Claude Code settings, power settings). Synedria makes a backup before each change, but the user decides.
5. **No secrets in the chat.** Never print, read or copy `~/.claude/.credentials.json`, `~/.claude.json`, `.env` files or API keys. Do not print the full `~/.claude/settings.json` (it can contain tokens in `env`); print only key names.
6. **Never delete conversations** in `~/.claude/projects`. Synedria never deletes them. It writes only after the user clicks a button.
7. Use **Windows PowerShell 5.1** (`powershell.exe`), not `pwsh`. Every `.ps1` file of Synedria is ASCII only; do not add non-ASCII characters to them.
8. **Use the shell only.** Run every command with your shell tool (PowerShell or Bash). Do not ask for screen control ("Computer use"). Nothing in this guide needs the mouse or the keyboard.

## Step 0. Read-only checks

Run these and report the results in a short table:

```powershell
[Environment]::OSVersion.VersionString
$PSVersionTable.PSVersion.ToString()
(Get-Command git -ErrorAction SilentlyContinue).Source
Get-AppxPackage -Name Claude | Select-Object Name, Version
Test-Path "$env:USERPROFILE\.claude\settings.json"
Test-Path "$env:USERPROFILE\.claude\projects"
```

What you need:
- Windows PowerShell 5.1: always present on Windows 10/11.
- Git: needed for the presence feature and for `git clone`. If missing, propose `winget install --id Git.Git --exact` (ask first).
- Claude Desktop (MSIX package `Claude`) or Claude Code CLI. Claude Code inside Desktop is often not on PATH; that is normal.
- A shared folder for presence between computers (for example a cloud drive such as OneDrive, or a network share). Ask the user which one. If none, presence still works on one computer, but cannot see other computers.

## Step 1. Show the plan and wait for OK

Tell the user:

1. Download Synedria to `C:\dev\synedria` (or a folder they choose).
2. Start it (`Synedria.cmd`). It opens `http://localhost:4747/` in the browser. Nothing is installed in Windows; it is a PowerShell script and a web page.
3. Optional, each with a separate OK:
   - a. Presence hooks in `~/.claude/settings.json` (4 hooks, merged with existing hooks, backup first).
   - b. Turn off sleep when plugged in (backup of previous values, button **Restore the previous settings**).
   - c. Remote Control at startup (`remoteControlAtStartup: true`, backup first).
   - d. A shortcut on the Desktop.

Wait for the user to say OK.

## Step 2. Download

With git:

```powershell
git clone https://github.com/DimitrisPapalexiou/synedria.git C:\dev\synedria
```

Without git: download `synedria-<version>.zip` and `SHA256SUMS.txt` from the latest release (https://github.com/DimitrisPapalexiou/synedria/releases/latest). Check the hash, unblock the ZIP, then extract it (the ZIP holds one folder, `synedria`):

```powershell
$zip = "$env:USERPROFILE\Downloads\synedria-0.9.2.zip"
(Get-FileHash -Algorithm SHA256 $zip).Hash   # must match the line of the ZIP in SHA256SUMS.txt
Unblock-File -Path $zip
Expand-Archive -Path $zip -DestinationPath C:\dev
```

A copy from the ZIP does not update itself. A `git clone` takes each new version when Synedria starts.

Verify the download: the folder must contain `Synedria.cmd`, `app\server.ps1`, `hooks\presence.ps1`, `locales\el.json`.

## Step 3. Self-test (read only for the user's data)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\dev\synedria\tests\run-all.ps1
```

Expected last line: `ALL TESTS PASSED`. The tests use folders in `%TEMP%` only.

## Step 4. Start Synedria

Ask the user to double-click `C:\dev\synedria\Synedria.cmd`. **Do not start it yourself.** When you run inside Claude Desktop, Windows treats your commands as part of the Claude app (an MSIX package): every new file that Synedria then writes under `%LOCALAPPDATA%` goes to a private folder of the Claude app (`%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Local\Synedria`). Only the Claude app sees that folder, and Windows deletes it when Claude is uninstalled or reset. The settings, the name and the backups of Synedria would be lost, and a later double-click would show an empty setup. Wait until the user says that the page is open.

A black window opens (the local server) and the browser opens `http://localhost:4747/`. The user must keep the black window open while they use the page. The first time, the **Setup** opens by itself (a few short steps; nothing changes until the user clicks a button in a step). Let the user go through it, or follow Step 5 below. To stop: button **Close Synedria** in the page, or close the black window.

Check that it answers:

```powershell
(Invoke-WebRequest http://localhost:4747/api/ping -UseBasicParsing).Content
```

Expected: `{"app":"synedria","ok":true,"version":"0.9.2"}` (key order and version number can differ).

## Step 5. Optional settings (ask before each one)

Let the user click the buttons in the page. If they prefer that you do it, call the local API (the header `X-Synedria: 1` is required for every POST):

```powershell
$h = @{ 'X-Synedria' = '1' }
# a. presence: set the name and the shared folder first (same name and same folder on every computer).
#    SHARED_FOLDER is the folder the user's other computers already use: ask the user (in the page, the setup
#    finds it by itself). Do not guess it and do not create a new one at the root of a cloud drive.
#    Inside the JSON every \ of the path is written as \\.
Invoke-RestMethod -Method Post -Uri http://localhost:4747/api/config -Headers $h -ContentType 'application/json' -Body '{"personName":"NAME","presenceDir":"SHARED_FOLDER"}'
Invoke-RestMethod -Method Post -Uri http://localhost:4747/api/presence/install -Headers $h -ContentType 'application/json' -Body '{}'
# b. never sleep on AC power
Invoke-RestMethod -Method Post -Uri http://localhost:4747/api/sleep -Headers $h -ContentType 'application/json' -Body '{"mode":"never"}'
# c. Remote Control at startup
Invoke-RestMethod -Method Post -Uri http://localhost:4747/api/remote-control -Headers $h -ContentType 'application/json' -Body '{"enabled":true}'
# d. Desktop shortcut
Invoke-RestMethod -Method Post -Uri http://localhost:4747/api/shortcut -Headers $h -ContentType 'application/json' -Body '{}'
```

Each answer contains `ok` and, for a and c, `backup` (the path of the backup file). Tell the user the backup path.

## DONE WHEN

- `http://localhost:4747/` shows the six tabs (Status, Sessions, Server, Presence, Move history, Guide), and the **Sessions** tab lists the user's projects.
- If the user chose presence: the **Presence** tab shows the presence check as installed, with 4 green events, and `~/.claude/settings.json` still contains every hook it had before (compare the count of "Other hooks").
- If the user chose never sleep: the **Status** tab shows **Plugged in, this computer never goes to sleep** and a **Restore the previous settings** button.
- You told the user where the backups are: `%LOCALAPPDATA%\Synedria\backups`.

## Troubleshooting

| Problem | Cause | Fix |
|---|---|---|
| The setup is empty again, or the backups are missing, after Synedria was started from Claude | Synedria was started by a command of Claude Desktop, and its files went to the private folder of the Claude app | Run `tools\check-install.cmd`: a line "Private copy (Claude app)" shows the folder. Start Synedria only with a double-click on `Synedria.cmd`, and copy the backups from that folder to a safe place |
| Double-click on `Synedria.cmd` shows "Windows protected your PC" | The ZIP came from the internet | Click **More info** > **Run anyway**, or unblock the ZIP before extracting (Step 2) |
| "Cannot listen on http://localhost:4747/" | Another program uses port 4747 | Set another port in `%LOCALAPPDATA%\Synedria\config.json`, for example `"port": 4848` |
| The page says "Synedria is not running" | The black window was closed | Double-click `Synedria.cmd` again |
| Presence: no message in the second computer | Different name or folder on the two computers; the shared folder has not synced yet; the project has no GitHub remote; the session was opened before the install | Same name and same folder on both computers; wait for the cloud drive to sync; check the list "Your projects in ..." in the Presence tab; start a new session |
| Presence: nothing happens at all | The hook did not run | In the Presence tab, under Advanced, tick "Write a line to hook.log every time the check runs (for testing)", start a new session, then open `%LOCALAPPDATA%\Synedria\logs\hook.log` |
| Install of hooks refused: "settings.json is not valid JSON" | The file was edited by hand and has an error | Fix the JSON first (Synedria never overwrites an invalid file) |
| Move refused: "Nothing changed, because Claude is still open." | Claude Desktop or a CLI session is open | Quit Claude Desktop completely (tray icon > Quit) and close Claude Code terminals; Synedria keeps running in the browser |
| `powercfg` error in the Status tab | Group policy blocks power changes | Ask the IT administrator; Synedria cannot change it |

## Uninstall

1. In the **Presence** tab: **Remove the presence check** (removes only the Synedria hooks, backup first).
2. In the **Status** tab: **Restore the previous settings** (sleep) and **Turn off Remote Control**, if they were changed.
3. Click **Close Synedria**.
4. Ask the user before you delete anything. Then, only with their OK:
   - delete the shortcut `Synedria.lnk` on the Desktop,
   - delete the folder `C:\dev\synedria`,
   - delete `%LOCALAPPDATA%\Synedria` (config, logs, backups; keep the backups if the user wants them).
   The shared presence folder (its path is shown on the Presence screen) contains only small presence files and can be deleted when no computer uses Synedria any more.
