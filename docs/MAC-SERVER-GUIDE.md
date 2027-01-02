# Run a Mac mini as a 24/7 server for Claude Code

This guide shows how to set up a Mac mini that stays on all the time and holds all your Claude Code conversations. You open them from any PC or from your phone, through Claude Desktop's Remote Control or claude.ai/code.

Synedria's **Server** tab moves conversations, with their whole history, from a Windows PC to this Mac over SSH. The Mac in this guide is the target.

This is the setup the author runs and tested in November and December 2026. It is not the only way. Synedria is a preview version (0.9): Claude Code stores its conversation files in a format that Anthropic has not published, so a Claude update can require a fix in Synedria. Every setting below comes from a real problem on a real machine. The last section lists them.

Nobody sits in front of this Mac. Everything here runs from SSH, from the phone or from claude.ai/code. The guide never asks you to click on the Mac's own screen, except where it says so.

Contents:

0. [Prepare the Mac for Synedria](#0-prepare-the-mac-for-synedria)
1. [Hardware](#1-hardware)
2. [macOS settings for a Mac nobody sits in front of](#2-macos-settings-for-a-mac-nobody-sits-in-front-of)
3. [macOS updates](#3-macos-updates)
4. [The conversation server (Remote Control)](#4-the-conversation-server-remote-control)
5. [A rule file for every conversation](#5-a-rule-file-for-every-conversation)
6. [UPS and power cuts](#6-ups-and-power-cuts)
7. [Two independent sources for every critical reading](#7-two-independent-sources-for-every-critical-reading)
8. [Backups](#8-backups)
9. [Phone alerts and the dead-man switch](#9-phone-alerts-and-the-dead-man-switch)
10. [Remote access with Tailscale](#10-remote-access-with-tailscale)
11. [macOS privacy (TCC) and launchd jobs](#11-macos-privacy-tcc-and-launchd-jobs)
12. [Memory and swap](#12-memory-and-swap)
13. [If the server goes down](#13-if-the-server-goes-down)
14. [Local AI models](#14-local-ai-models)
15. [Lessons table](#15-lessons-table)

---

## 0. Prepare the Mac for Synedria

The **Server** tab of Synedria connects from the PC to the Mac with SSH, without a password prompt. It runs Python 3 on the Mac. Do these steps once.

1. On the Mac, turn on **Remote Login**: **System Settings** > **General** > **Sharing** > **Remote Login**. Allow only your own user.
2. On the PC, make an SSH key if you do not have one. In PowerShell:

   ```powershell
   ssh-keygen -t ed25519
   ```

3. Put the public key of the PC on the Mac. In PowerShell (write your Mac user and the Mac's name):

   ```powershell
   type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh <user>@<mac>.local "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
   ```

   This one time the Mac asks for the password of your Mac user.
4. Install Python 3 on the Mac. A clean Mac opens a window for the Command Line Tools the first time you run `python3`, and nobody can click it on a Mac without a screen. Install them from SSH instead:

   ```bash
   brew install python
   ```

   (Homebrew from https://brew.sh. Without Homebrew: `xcode-select --install` while you see the Mac's screen, for example through Screen Sharing.)
5. Test from the PC. It must print a version without asking for a password:

   ```powershell
   ssh <user>@<mac>.local python3 --version
   ```

6. In Synedria, **Server** tab, write `<user>@<mac>.local` (or the name from your `~/.ssh/config`) and click **Check the connection**.

## 1. Hardware

| Part | Choice | Notes |
|---|---|---|
| Mac | Mac mini, Apple Silicon, 24 GB | 24 GB is enough for Claude Code. Each open conversation uses about 0.3 GB. The Mac draws about 26 W. |
| UPS | UPS with a USB port | Without the USB cable the Mac does not know it runs on battery. Details in section 6. |
| Cable | USB-B to USB-C | The Mac mini has only USB-C ports. macOS shows the UPS as a battery at once (`pmset -g batt`). |
| Smart plug (optional) | Wi-Fi plug with "power-off memory" | Sits between the UPS and the Mac. It is a power button you press from the phone. It needs internet at the server's location. |
| HDMI dummy plug (optional) | Plug for the HDMI port | Gives the Mac a screen, so remote screen tools get a correct resolution. |

### Which Mac

The author has run one Mac mini with Apple Silicon and 24 GB as the server since November 2026. These numbers come from that Mac:

- About 0.3 GB per open conversation. The server accepts up to 32 open conversations (the `--capacity` option).
- It draws about 26 W and runs without a screen. Every setting in this guide works over SSH.
- It starts again by itself after a power cut (section 2) and the UPS shuts it down in order (section 6).
- One serious problem so far: a kernel panic on 3 December 2026, caused by an animated wallpaper. It is explained and fixed in section 2.

Not tested: other Mac models, Intel Macs, 8 GB or 16 GB. With less memory, try a lower `--capacity`. We do not claim that a Mac mini is the most stable choice. It is the one we used and measured.

Notes on the UPS used by the author, a CyberPower rack UPS (1000 W, 1600 VA):

- It has IEC C13 outlets and no standard wall socket. You need a C14 power strip or a C14 adapter for each device.
- Plug the UPS straight into the wall, never into a power strip.
- Put the smart plug (if you use one) after the UPS, not before it.
- Mac, router and switch together draw about 30 W. The UPS runs them for about 2.5 hours.
- Put the router on the UPS too. Without it the Mac keeps running but has no internet.

## 2. macOS settings for a Mac nobody sits in front of

### 2.1 No sleep

```
sudo pmset -a sleep 0 disksleep 0 womp 1
```

Check with `pmset -g`.

### 2.2 Start after a power failure

The Mac must start by itself when power returns, with no password.

Two settings exist:

- `autorestartatconnect`: the Mac mini (Apple Silicon) starts as soon as it receives power, even after a normal shutdown. In System Settings > Energy this is "Start up automatically after a power failure".
- `autorestart` (the older setting): start after a power loss.

**Pitfall.** The command `sudo pmset -a autorestart 1` reset `autorestartatconnect` to 0 on the author's Mac. The two settings can both be 1, but this command makes the second one 0. The author fixed it with a small program that writes both values through the macOS call `IOPMSetPMPreferences`. The author did not test any other way to restore the second setting after the command. After every `pmset` change, run this check:

```
pmset -g custom | grep autorestart
```

If `autorestartatconnect` shows 0, set it again in System Settings > Energy and check again.

### 2.3 Automatic login and FileVault

Set **System Settings > Users & Groups > Automatically log in as** to your user. Turn **FileVault** off (System Settings > Privacy & Security > FileVault).

Why: with FileVault on, every start stops twice. First for the disk password, then for the user login. SSH over the local network can unlock the disk (tested on macOS 27), but the user login still needs the screen. Screen tools such as Chrome Remote Desktop start only after the login. So a Mac with FileVault on is unreachable after every power cut, until someone types a password at the Mac.

The trade-off, stated plainly:

| | FileVault off + automatic login | FileVault on |
|---|---|---|
| After a power cut | Starts and works by itself | Waits for a password at the Mac |
| If the Mac is stolen | The disk is not encrypted. Anyone can read it. | The disk is encrypted. |

Decide for yourself. If the Mac is in a locked room, FileVault off is a reasonable choice. If the Mac sits in a place others reach, keep FileVault on and accept that someone must type the password after a cut.

Side effect: an encrypted external Time Machine disk asks for its password at every start. Tick "Remember this password in my keychain" once.

Check:

```
fdesetup status
defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser
```

### 2.4 Static wallpaper and no screen saver

Use a still picture as wallpaper. Turn the screen saver off:

```
defaults -currentHost write com.apple.screensaver idleTime 0
```

Why: on 3 December 2026 the author's Mac had a kernel panic ("watchdog timeout: no checkins from watchdogd"). The cause was the animated Aerial wallpaper. It decoded HEVC video 24 hours a day with errors. The system process `VTDecoderXPCService` grew to 123 GB, the Mac swapped, and the Mac froze.

Details that matter:

- In System Settings you cannot see which wallpapers are video. The "Macintosh" group (and the dynamic ones such as Sonoma and Big Sur) play video.
- The thumbnails in the Wallpaper window play video while the window is open.
- The author sets the wallpaper from a command, using a single-frame image file:

```
osascript -e 'tell application "System Events" to tell every desktop to set picture to POSIX file "<path-to-a-still-image>"'
```

- `VTDecoderXPCService` is a system file (SIP). You cannot disable it. It does not run when no video plays.
- The process `WallpaperAerialsExtension` stays open even without Aerial. It does no harm while it decodes nothing. Check the decode count, not whether the process exists.
- After a panic, find the memory user in the `JetsamEvent-*.ips` reports in `/Library/Logs/DiagnosticReports`. macOS writes the largest processes there.

### 2.5 A display for remote screen tools

A Mac mini without a screen does not offer a correct resolution to remote screen tools. Use an HDMI dummy plug, or a virtual display of 1920 x 1080. The author used a virtual display. A dummy plug was still to be bought.

Use the screen only for repairs. Daily work does not need it.

### 2.6 Notifications and permissions on the Mac

- Turn off Claude app notifications on the Mac (permission requests, questions, task complete) and the sound. Nobody sees them. Turn notifications on in claude.ai on your PC and phone.
- Open **System Settings > Privacy & Security > Files and Folders**. Give the CLI `claude` (lower case) access to Downloads, Desktop, Documents and Network Volumes. Without it, `ls ~/Downloads` hangs for minutes, because a permission dialog waits where nobody sees it.
- Check with a timeout, so the test cannot hang:

```
perl -e 'alarm 8; exec "ls", "$ENV{HOME}/Downloads"'
```

- Kill leftover hung `ls`, `find` and `bfs` processes after the fix.
- In **System Settings > General > Login Items**, add the Claude app and your cloud drive app.

### 2.7 Keep conversation history

Claude Code deletes old conversation files after `cleanupPeriodDays` (30 days by default). Synedria keeps the original file dates when it moves a conversation, so old conversations on the Mac fall under the cleanup. Before you move conversations, copy `~/.claude/settings.json` to a backup and add:

```
"cleanupPeriodDays": 3650
```

## 3. macOS updates

Keep **automatic macOS updates on**, because a Mac that nobody looks at falls behind on security fixes.

After every macOS update, check that the power and UPS settings are still there:

```
pmset -g ups
pmset -g
pmset -g custom | grep autorestart
```

If a value is back at the default, set it again (sections 2 and 6).

The Claude app also updates itself. This stopped the author's conversation server once (section 4).

## 4. The conversation server (Remote Control)

### 4.1 Why a server and not the app

Conversations started in the Claude Desktop app on the Mac do not reconnect to Remote Control after an app restart or a reboot. On claude.ai they look ended. They wake only when someone opens them in the app on the Mac, at the Mac's screen. Nobody does that.

Remote Control conversations started from a server process do not have this problem. After a reboot the server starts again, and a conversation resumes when you write to it.

Rule: start every new conversation from the server's environment (named `dev · <mac>` in claude.ai/code and in the phone app). Do not start conversations in the Mac's Claude app.

### 4.2 Run it as a launchd service

Install Claude Code on the Mac once, from SSH, if it does not have the `claude` command yet:

```bash
curl -fsSL https://claude.ai/install.sh | bash
```

Source: [Set up Claude Code](https://code.claude.com/docs/en/setup).

Command (in your projects folder, for example `~/dev`):

```
claude remote-control --name <mac> --spawn same-dir
```

Run it as a LaunchAgent with `RunAtLoad`, `KeepAlive` and a `ThrottleInterval` of 30 seconds. Write its log to `~/Library/Logs`.

What the author's setup does, in words (the scripts are not part of this repository):

- **Picks the newest program.** Claude Desktop keeps its own CLI under `~/Library/Application Support/Claude/claude-code/<version>/<hash>/`. The version folder changes on every update. A small wrapper script picks the newest one (`sort -V | tail -1`).
- **Logs in, again about every 4 weeks.** The CLI has its own login. Run `claude auth login` as the person. The Desktop login is not shared. The first run asks "Enable Remote Control? (y/n)" once.
  - Before you sign in again, stop the server of the conversations with Ctrl+C. Then start it again. Otherwise the server registers a new environment, and the older conversations cannot be reached from the phone ([#120811](https://github.com/anthropics/claude-code/issues/120811)).
  - Before you archive conversations in Claude Desktop, update it to 20.3155.1 or newer. Older versions could lose files with "Archive session" ([changelog](https://claude.com/docs/cowork/claude-desktop-changelog)).
  - The login ends about 4 weeks after you sign in (measured on 23 Dec 2026: 28 days, counted from the day of the sign-in). Using Claude does not extend it. When it ends, Remote Control disconnects until you run `claude auth login` again.
  - See the date with `claude auth status --text`. The line is "Sign-in ends: between A and B" (Claude Code 2.1.318 or newer). Sign in again before the first date.
  - Run this check every day from a script and send an alert to your phone 7 days before the first date (section 9).
  - A token of `claude setup-token` does not work with Remote Control.
  - Over SSH, run `security unlock-keychain` first. The keychain of the Mac is locked in an SSH session, and the login is stored there.
  - Source: [Authentication](https://code.claude.com/docs/en/authentication) and [Remote Control](https://code.claude.com/docs/en/remote-control) in the Claude Code documentation.
- **Runs under a terminal.** The CLI needs a terminal. The wrapper runs it under `script -q /dev/null`, with standard input from `< <(tail -f /dev/null)`. End of input ends the CLI. A fifo gives "tcgetattr: Operation not supported". A pipe `tail |` makes the shell wait forever after an exit.
- **Keeps the log small.** The CLI redraws its screen all the time and filled the log with 59 MB a day. The wrapper filters the output with perl, keeps only the lines with a time stamp `[hh:mm:ss]` and errors, and caps the log at 5 MB.
- **Starts through the Claude app helper.** A job started by launchd gets "Operation not permitted" on cloud drive folders (section 11). The wrapper starts the CLI through `/Applications/Claude.app/Contents/Helpers/disclaimer -- <claude> remote-control ...`. Then the conversations get the permissions you gave to `claude`. Do not use `--pgroup` from launchd: it fails with "Failed to create process group".
- **Handles a stale pointer.** A stale `bridge-pointer.json` (it points to an ended conversation) gives "CCR v2 worker registration failed ... 404", and the environment looks offline. The recovery: stop the server, move the pointer file aside, start again. A new environment id follows. Do not delete only `sessionId` from the file: the CLI answers "already served" and deletes the pointer. Normal restarts keep the same environment id, so you can bookmark the environment's URL.

### 4.3 The watchdog

A second LaunchAgent runs every 5 minutes. It checks that the server process exists and answers. If the server is missing, stuck or outdated, it starts the server again and sends a phone alert (section 9).

Why: on 5 December 2026 the Claude app updated itself (2.1.334 to 2.1.335). The update removed the program that the running server used, and the server disconnected at 06:53. The watchdog notices this, starts the server with the new program and sends a push message.

### 4.4 How many conversations

- The server accepts up to 32 open conversations (the `--capacity` option). On a 24 GB Mac this is the limit the author uses.
- When the server is full, stop the idle ones: conversations with no running work and no CPU use. The author uses a script for this. A stopped conversation stays in the list. It starts again when you write to it (tested 6 December 2026).
- After a restart of the Mac, conversations on the server survive. Write to one and the server resumes it with `--resume`.
- New conversations start in "Accept edits": every shell command asks for approval. Start them in Auto mode if you want fewer questions. This is your decision.
- After a reboot, continuity lives in files, not in the chat. Keep a `HANDOFF.md` per project and tell a new conversation to read it.

### 4.5 Restart the Mac from far away

The Claude app refuses a normal restart while a conversation works ("Claude is still working"). The author's restart script does this, as a one-shot launchd job, so it does not die with the Claude app:

1. Quit the Claude app (TERM, then KILL).
2. Boot out the server.
3. Run `osascript -e 'tell application "System Events" to restart'`.

The script waits 30 seconds before it starts, so that the last chat message gets out.

Result (tested): the Mac starts in 15 seconds and the server is online 16 seconds later, with the same environment id.

### 4.6 Network address

Never set a static IP on the Mac before a network change. It loses the network. Use a DHCP reservation in the router. When you connect over SSH, use the name (`<mac>.local`), not the IP.

## 5. A rule file for every conversation

Put a rule file in `~/.claude/CLAUDE.md` on the Mac. Every conversation reads it. The author's file says, in short:

- The person never sits at this Mac.
- Do not open a preview, the built-in browser or computer use.
- Do not ask the person to go to the Mac or to click anything on its screen.
- Deliver results as files in the cloud drive, as a link, or as text in the chat.
- Test a web page with commands such as `curl`, not with a browser.

Why: a conversation started from a phone called `preview_start`. The browser pane exists only in the Mac's own window. The turn waited 7 hours, claude.ai showed no Stop button and queued messages never ran. Only `stop_session` from another conversation freed it.

Claude Code's auto mode can block `launchctl` (it treats installing services as risky). Give it a narrow permission in `~/.claude/settings.json` for your own script only, for example `Bash(~/.local/bin/<your-script>:*)`. Do not allow `launchctl` in general.

## 6. UPS and power cuts

### 6.1 The macOS UPS profile

When macOS sees a USB UPS, it uses a separate power profile for it. The default profile of the author's Mac had `sleep 1`: the Mac goes to sleep one minute after the power cut. It also had no shutdown limit. Fix (over SSH, no screen needed):

```
sudo pmset -u sleep 0 disksleep 0 womp 1 haltlevel 30 haltremain 8
```

This means: never sleep, and shut down when the battery is at 30% or 8 minutes remain. The limits show in `pmset -g ups`, not in `pmset -g custom`.

**Pitfall: `haltafter`.** `pmset -u haltafter 0` means "shut down immediately". The manual says the opposite. The `pmset` program turns the option on for every value except -1. To turn it off, use `sudo pmset -u haltafter -1`.

### 6.2 The problem: power returns before the battery is empty

On a long power cut the Mac shuts down in order. If the power returns before the UPS battery is empty, the Mac never sees a power loss from the UPS side. It stays off for good.

What worked, in order of importance:

1. **Start on power connect** (`autorestartatconnect 1`, section 2.2). An Apple Silicon Mac mini starts as soon as it receives power, even after a normal shutdown.
2. **A smart plug between the UPS and the Mac.** It is a power button for your phone: switch it off for 10 seconds and on again, and the Mac starts. The plug must come back on by itself after a power cut. **Test this before you trust it.** Switch the plug's input off at the wall with the plug on, then on again. The author tested several plugs. One stayed off after a power cut. Such a plug must never stand in front of a server.
3. **A UPS that cuts and restores its outlets by timer.** The author's UPS accepts "switch off in X" and "switch on in Y" commands over USB (HID, usage page 0x84). With these, the Mac shuts down at low battery, the UPS cuts its outlets, and the UPS switches them on again by itself. The Mac then starts, because it receives power. The author's UPS did this on its own battery as well, with no mains power.

   The macOS own mechanism for this (`autorestart 1` makes macOS send a "Startup Delay" and a "Delayed Remove Power" to the UPS) did not work on the author's UPS. The author wrote a small Swift program that writes the two timers. It works on this UPS model only. Another UPS needs other report numbers.

   Check whether your UPS supports the timers: run `ioreg -r -c IOHIDDevice -l` and look in the ReportDescriptor for the usages `0957` and `0956` (page 0x84) as Feature reports.

   Test without risk: write a timer, read it, cancel it. A timer that stays armed is a danger. Cancel it at every start of the Mac and whenever mains power is present. A full test needs a person next to the UPS.

### 6.3 The timer units lesson

The USB HID standard says the timers count in seconds. The author's UPS counts in **minutes**. Its ReportDescriptor says so: logical range -1 to 32767, physical range -60 to 1966020 (the factor is 60). The first tools wrote seconds. A value of 89 became 89 minutes, and the UPS looked as if it did not count.

Rule: read the units from the ReportDescriptor, not from the standard.

A test for the unit: write a large value (for example 300) and read it every 10 seconds for 3 minutes. If it falls by 1 per minute, the unit is minutes.

### 6.4 What the UPS reports

macOS gives you: current capacity, time to empty, power source state, voltage, delayed remove power, startup delay and internal failure. macOS does **not** give the load in watts. The UPS sends it over USB HID (Power Device page 0x84): active power 0x34, apparent power 0x33, percent load 0x35, voltage 0x30, boost 0x6E (AVR), overload 0x65, internal failure 0x62. The report numbers come from the ReportDescriptor. A small Swift program with `IOHIDManager` and `IOHIDDeviceGetReport` (type Feature) reads them without sudo and does not disturb the macOS UPS daemon. The author's Mac, router and switch together draw about 30 W.

The phase of the building's power (L1, L2, L3) is not visible from the UPS.

### 6.5 The power watchdog

A script runs every 60 seconds. It reads the battery state and pings two internet addresses and the router. It sends a phone alert only when the state changes: power cut, battery thresholds, power back, UPS lost, internet back, and "the Mac started again" with the cause it found and the length of the gap. When the internet is down, the alerts wait in a queue and go out later with the time of the event.

To test the script without pulling a plug, the author's script reads fake values from environment variables.

## 7. Two independent sources for every critical reading

In the first seconds of a power cut, `pmset -g batt` returns nothing. The system log shows "CFDictCreate returned nil". The author's watchdog read this as "no UPS visible" and sent no alert for the power cut (7 December 2026).

The fix of 8 December: the script also asks the UPS directly (HID report with the states ACPresent and Discharging):

| Reading from the UPS | Decision |
|---|---|
| Discharging = 1 | On battery |
| ACPresent = 1 and Discharging = 0 | On mains power |
| Anything else | Do not decide |

A failed reading returns zeros, so it never gives a false alarm.

General rule: **use two independent sources for every critical reading, and decide only when they allow a decision.**

## 8. Backups

### 8.1 Nightly encrypted backup (restic + rclone)

The author's Mac runs a launchd job at 03:15 every night. It backs up to a cloud drive with restic, through rclone. restic encrypts the data before it leaves the Mac.

```
brew install restic rclone
rclone config                                   # create a remote for your cloud drive
restic -r rclone:<remote>:<folder> init
restic -r rclone:<remote>:<folder> backup ~/dev ~/.claude
restic -r rclone:<remote>:<folder> snapshots
```

Back up `~/.claude` too. It holds the conversation history and the memory of Claude Code.

**Keep the restic password outside documents.** Put it in the macOS keychain and in your password manager. Never write it in a note, in a project file or in a chat. Without the password the backup cannot be opened. Write down the restore steps in a file you can open from another computer. Include the way to get the password.

### 8.2 Time Machine

Use Time Machine to a local disk as the second backup (every hour). The two backups use different formats and different places.

### 8.3 Keep a copy of Claude's memory off the Mac

If the Mac goes down, you continue on a PC. Copy `~/.claude/CLAUDE.md` and the memory files to a cloud drive each night. The PC conversations then read the same rules.

The memory files can hold private details about your work and your clients. Copy them only to a folder that only you can open, or encrypt the copy (restic does this).

## 9. Phone alerts and the dead-man switch

### 9.1 ntfy.sh

ntfy.sh sends a push message to your phone from a command:

```
curl -d "Backup done" https://ntfy.sh/<your-secret-topic>
```

- Use the public ntfy.sh server.
- The topic name is the only password. Make it long and random. Never write it in a document, in a repository or in a chat. Keep it in a file on the Mac with permission 600.
- Put only the status in the messages. No IP addresses, no passwords, no client or project names.
- In the iPhone app, subscribe to the topic. In the iPhone settings, add ntfy to the allowed apps of **Focus > Do Not Disturb** and **Sleep**. Otherwise you do not hear the alerts at night.
- Self-hosting ntfy on the same Mac is not useful. When the Mac is down, the alert is down too. Self-host only on another machine (a NAS or a small VPS).
- On the iPhone, the push notifications of a self-hosted server also pass through ntfy.sh (the `upstream-base-url` option). Only a "wake up" goes through, not the text.

A daily health report at 07:30 (a job that checks disk, memory, swap, SSD health, backup age, panics) sends a check mark or a cross. If the check mark does not arrive by 08:00, the Mac or its internet is down.

Keep the checks tolerant, to avoid false alarms. The author's first version raised alarms for an old panic and for an idle Aerial process. The final rules: a panic counts as an error for 24 hours and as information for 7 days. Aerial counts as a warning only if it decodes video.

### 9.2 healthchecks.io: the dead-man switch

ntfy cannot tell you that the Mac is off, because an off Mac sends nothing. healthchecks.io works the other way round: the Mac pings, and you get an alert when the pings stop.

Setup (free plan, 20 checks):

1. Create a check with the schedule type **Simple**, period **10 minutes**, grace time **20 minutes**.
2. In Integrations, add email and ntfy as the alert channels. Use the "Test!" button on each.
3. Run a launchd job every 10 minutes:

```
curl -fsS -m 10 --retry 3 "<ping-url-of-your-check>" > /dev/null
```

4. The ping URL is a secret. Keep it in a file with permission 600, outside documents and outside git.
5. A ping can carry text. Send it with `curl --data-raw "<one status line>"` (a POST). You then see a status line every 10 minutes in the Events list, from any device, with no server of your own.
6. Pause the check (the bell with a line) before you shut the Mac down on purpose. Otherwise you get a false alarm.

The ping stops when the Mac is off, hung, without power or without internet. You get the alert after about 30 minutes.

## 10. Remote access with Tailscale

Tailscale gives your devices a private network, with no open port on the router. Use the Free plan.

### 10.1 On the Mac, without sudo

Run `tailscaled` as a LaunchAgent of your user, in userspace networking:

```
brew install tailscale
tailscaled --tun=userspace-networking --statedir=<folder> --socket=<file> --no-logs-no-support
tailscale --socket=<file> up --accept-dns=false
```

Why this way:

- No administrator rights, no network interface of its own, no DNS change, and no approval of a system extension on the Mac's screen. The Tailscale.app asks for that approval, and you cannot click it from far away. Userspace mode lets you do the whole setup from SSH.
- `tailscale up` prints a link. Open it on your phone and sign in.
- Incoming connections from your tailnet arrive at localhost. SSH on port 22 works. A web page works with `tailscale serve`, which publishes a page from `127.0.0.1` over HTTPS.
- Only outgoing connections leave the Mac. Nothing changes in the router or the firewall.
- `--no-logs-no-support` stops log uploads to Tailscale.

In the Tailscale admin console:

- Choose **Disable key expiry** for the Mac. A server must not drop out of the network after months.
- A new account often starts in an "Enterprise trial". Choose the Free plan before the trial ends.

### 10.2 The iPhone DNS pitfall

With MagicDNS on and no global nameservers, the iPhone could not open web pages (for example Google) while the VPN was on. The fix, in the admin console under **DNS**: add global nameservers (for example Cloudflare and Google) and turn on **Override DNS servers**. After that the VPN can stay on all the time. Do this from the start in every new tailnet.

### 10.3 SSH from the phone and from a PC

- iPhone: use an SSH app such as Termius. The host is the Mac's address on your tailnet.
- PC: use PowerShell and `ssh -l <user> <mac-name-or-tailnet-address>`.
- At the first connection, check the fingerprint. It must equal the output of `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the Mac.
- On the phone, the `|` character is hard to type and you forget `sudo` often. Give yourself **one ready script** for each sudo task (for example `sudo ~/.local/bin/<your-script>`), not long commands.

### 10.4 A live health page

A small Python web server on `127.0.0.1` can build a health page at every visit (cache 30 seconds, auto refresh 60 seconds). Publish it with `tailscale serve`. It shows memory, swap, uptime, SSD, power, UPS load, mains voltage and internet. A claude.ai artifact cannot read live data from the Mac (a CSP rule blocks the request), so use an artifact only as a daily snapshot.

## 11. macOS privacy (TCC) and launchd jobs

A job that launchd starts does not get the folder permissions that you gave to the Terminal or to the apps. It gets "Operation not permitted" when it writes to a cloud drive folder or to Downloads.

What the author does: the job writes its output to a local folder (for example `~/Library/Logs/<name>/`). A conversation in an interactive session copies the file to the cloud drive. A check that reads Downloads from launchd shows information, not an error.

Related notes:

- A symlink inside the folder of a cloud drive fails on the author's cloud drive ("Function not implemented"). Create symlinks only on the Mac side, pointing into the drive.
- `ping` from the shell to the router showed "No route to host" while the internet worked. The cause is the macOS permission for the local network. It does not affect anything else. The author did not resolve it.
- Do not put `.git` or `node_modules` inside a cloud drive: sync conflicts. Code lives on the Mac and on GitHub. The drive holds files that are not code: PDF, Excel, pictures.

## 12. Memory and swap

Measurements of 9 December 2026 on a 24 GB Mac:

| | |
|---|---|
| Open conversations | 13 |
| Memory of all conversations together | 2.6 GB (about 0.2 GB each) |
| Free memory at a normal time | 80 to 86% |
| Worst moment | 39% free, while one conversation ran many code tests (node) at once |

The "thinking" happens at Anthropic. Only the tools run on the Mac: files, commands and tests. The limit is the work the conversations run, not the number of conversations. A build or a test run takes 1 to 2 GB per process. In practice: 20 to 30 open conversations, with 3 to 5 working hard at the same time.

**Swap.** macOS moves memory that is not in use to the SSD. A few GB is normal. The tests of other conversations raise it by 2 to 3 GB without any harm. **Set the alert threshold to 8 GB, not 2 GB.** At 2 GB the author got a false alarm in the night. A real leak, like the panic of 3 December, is tens of GB. Let the alert also name the process and folder that caused it.

A memory guard runs every 10 minutes. It writes memory use to a log and closes `VTDecoderXPCService` if it passes 16 GB.

## 13. If the server goes down

You get the alert "down" from healthchecks.io after about 30 minutes. Find the cause:

1. **Power.** Check another device in the same place. If everything is down, the power or the internet is out. Do nothing. When power returns, the Mac starts by itself (no password, automatic login). The server is back in 1 to 2 minutes and you get an "up" message. Conversations continue when you write to them.
2. **Internet only.** The Mac works. It is not visible from outside. When the internet returns, everything continues by itself. Alerts wait in the queue.
3. **Hang.** Power and internet are present and "down" lasts more than 1 hour. Switch the power off and on: use the smart plug from the phone (off for 10 seconds, then on), or ask someone at the Mac. A kernel panic restarts the Mac by itself.
4. **The Mac does not start at all.** Restore from restic or Time Machine on a new Mac.
5. **Meanwhile**, continue on a PC. Your files are in the cloud drive. Conversations open in Claude Desktop on the PC. Not running meanwhile: the conversation server, the nightly backup, the morning report.
6. **After the Mac is back**, start a new conversation on the server and run your check script. Check: all services, the disk, the Time Machine disk, the backup, the UPS settings.

What restarts by itself: the Mac (power), the Claude app (login item), the conversation server (launchd, then the watchdog every 5 minutes), Tailscale (LaunchAgent), the watchdogs and the nightly jobs.

What does not: a Mac that hangs, a Mac whose internet is down and that also hangs (the smart plug needs internet), and a broken router, UPS or cable.

## 14. Local AI models

Claude runs at Anthropic. The server only needs memory for the tools. About 0.3 GB per open conversation is the cost, so 24 GB is enough.

If you want **your own local models** (for private data, or for tests with your own documents), the memory needs are different. Buy **one Mac with 64 GB or more first**. Do not buy a cluster of Mac minis.

Why not a cluster:

- Linking several Macs (with exo and RDMA) needs Thunderbolt 5 and 64 GB or more on every node.
- A Mac mini with Thunderbolt 4 and 24 GB does not qualify.
- In the author's discussion, two nodes gave a gain of about 30%.

A rule of thumb for a model in 4-bit form: about 0.6 GB per billion parameters, plus space for the system.

| Model size | Memory for the model |
|---|---|
| 8B | about 5 GB |
| 32B | about 20 GB |
| 70B | about 40 GB |

With 24 to 32 GB you run models up to about 14B next to Claude. With 64 GB you run medium models (about 32B). With 128 GB and more you run large models (70B).

Tools: Ollama or LM Studio (to run models), Apple MLX (to run models and to train LoRA adapters on your own data). They offer a local API, so Claude Code on the same Mac can call them. Reach the API from your devices over Tailscale, and keep it off the public internet.

"My own model" means in most cases a ready open model plus an adapter (LoRA), or a search over your own documents (RAG). It does not mean training from zero. For most business data RAG is enough and needs less memory.

## 15. Lessons table

| Date | Problem | Cause | Fix |
|---|---|---|---|
| 27 Nov 2026 | A symlink inside the cloud drive fails | The cloud drive does not support symlinks ("Function not implemented") | Create symlinks only on the Mac side |
| 28 Nov 2026 | `ls ~/Downloads` hangs for minutes | A privacy permission dialog nobody can see | Give `claude` access in Files and Folders; test with a timeout |
| 28 Nov 2026 | A conversation waited 7 hours, no Stop button | It called `preview_start`; the browser pane exists only on the Mac's screen | Rule file: no preview, no browser, no screen actions |
| 29 Nov 2026 | Conversations show as "archived" after a reboot and do not wake from far away | App conversations do not reconnect to Remote Control | Start all new conversations from the server environment |
| 29 Nov 2026 | After a power cut the Mac waits for a password | FileVault on | FileVault off, automatic login, start on power connect |
| 29 Nov 2026 | No correct resolution for remote screen tools | No display connected | Virtual display or HDMI dummy plug |
| 29 Nov 2026 | A launchd job cannot reach the cloud drive | macOS privacy (TCC) | Start the CLI through the Claude app helper |
| 29 Nov 2026 | The server looks offline with "404" | Stale `bridge-pointer.json` | Stop, move the file aside, start again |
| 3 Dec 2026 | Kernel panic at 03:37 | Animated Aerial wallpaper: the video decoder grew to 123 GB | Still wallpaper, screen saver off, a memory guard every 10 minutes |
| 3 Dec 2026 | Claude auto mode blocks `launchctl` | The classifier treats a service install as risky | A narrow allow rule for your own script |
| 4 Dec 2026 | The nightly report cannot write to the cloud drive | launchd has no permission (TCC) | Write locally, copy from an interactive session |
| 5 Dec 2026 | The conversation server disconnected at 06:53 | The Claude app updated itself and removed the running program | A watchdog every 5 minutes restarts it and sends a push message |
| 5 Dec 2026 | Two scripts called each other without end ("too many open files") | A logic error between two scripts | The second script stops with a message when the report is missing |
| 5 Dec 2026 | False alarms in the morning report | Checks too strict | Panic as error for 24 hours only; Aerial as warning only when it decodes video |
| 5 Dec 2026 | Video decoding came back (90 decodes in 10 minutes) | Someone chose a "Macintosh" wallpaper in Settings, and these are video | Set the wallpaper by command, from a single-frame file |
| 7 Dec 2026 | The UPS profile of macOS puts the Mac to sleep after 1 minute | The default UPS profile has `sleep 1` and no shutdown limit | `sudo pmset -u sleep 0 disksleep 0 womp 1 haltlevel 30 haltremain 8` |
| 7 Dec 2026 | `pmset -u haltafter 0` shuts down at once | `pmset` treats every value except -1 as "on" | Use `-1` to turn it off |
| 7 Dec 2026 | `pmset -a autorestart 1` reset "start on power connect" | A side effect in `pmset` | Write both values with a small program; check after every change |
| 7 Dec 2026 | A smart plug stayed off after a power cut | It did not restore its on state after the cut | Test every plug for self-start before it goes in front of a server |
| 7 Dec 2026 | No alert for the first power cut | `pmset -g batt` is empty in the first seconds on battery | A second source: ask the UPS directly |
| 7 Dec 2026 | The Mac stays off if power returns before the UPS battery is empty | The Mac never sees the power loss | Start on power connect, a smart plug as a remote power button, UPS outlet timers |
| 7 Dec 2026 | The iPhone could not open web pages with Tailscale on | MagicDNS without global nameservers | Global nameservers and Override DNS servers in the admin console |
| 8 Dec 2026 | The UPS timers did not seem to count | The UPS counts in minutes, the standard says seconds | Read the units from the ReportDescriptor |
| 9 Dec 2026 | A false swap alarm in the night | Swap threshold 2 GB, too low for a 24 GB Mac | Threshold 8 GB, and name the cause in the alert |
| 18 Dec 2026 | Decision about local models | Four Mac minis do not form a useful cluster | One Mac with 64 GB or more first |
| 23 Dec 2026 | Remote Control disconnects about 4 weeks after the sign-in | The CLI login has an end date, and using Claude does not extend it | A daily check of `claude auth status --text` with a phone alert 7 days before; then `claude auth login` |

---

Synedria is free and open source (MIT). Corrections to this guide are welcome as issues or pull requests.
