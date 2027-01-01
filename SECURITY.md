# Security

Synedria runs on your computer and on your own server. It reads Claude Code conversation files and never reads `.credentials.json` or `~/.claude.json`.

What leaves your computer. The full list is in the [README](README.md#what-leaves-this-computer).

Without a click each time:

- **A copy installed with git** asks GitHub for a new version of Synedria when it starts, and downloads it. It sends nothing from your files.
- **The presence check**, after you install it: each session in a project writes a small file in your shared folder, with your name, the computer, the project, the branch, times and ids.

Only when you ask for it:

- **Server tab and the Mac scripts:** conversations, `.env` files and the files that you choose go to your server over SSH. Until the move ends or you cancel it, the package is on the disk of the server without encryption, in a folder that only your user can open.
- **GitHub:** only when you check "Also upload to GitHub" (or use `--push` on a Mac). In the app you see the list of files first. On a Mac, run the command without `--execute` first to see the list.
- **Check for a new version** (Status tab): one request to `api.github.com` for the latest release, with the User-Agent `Synedria`, no token and nothing from your files. GitHub sees your IP address. Nothing is downloaded or installed.
- **Save to a file, Send to another computer, Save a readable copy:** the files are not encrypted. Everyone who gets one can read the conversations in it. Synedria warns about keys and passwords in formats that it knows. It does not find every one.

## Report a problem

If you find a security problem, do not open a public issue. Use **Security** > **Report a vulnerability** on this repository (private report). Write what you found and how to repeat it. You get an answer within 7 days.

## Supported versions

Only the latest release gets fixes.
