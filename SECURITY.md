# Security

Synedria runs on your computer and on your own server. It reads Claude Code conversation files and never reads `.credentials.json` or `~/.claude.json`.

What leaves your computer, and only when you ask for it:

- **Server tab and the Mac scripts:** conversations, `.env` files and the files that you choose go to your server over SSH. Until the move ends or you cancel it, the package is on the disk of the server without encryption, in a folder that only your user can open.
- **GitHub:** only when you check "Also upload to GitHub" (or use `--push` on a Mac). The list of files is shown first.
- **Check for a new version** (Status tab): one request to `api.github.com` for the latest release, with the User-Agent `Synedria`, no token and nothing from your files. GitHub sees your IP address. Nothing is downloaded or installed.
- **Save to a file, Send to another computer:** the ZIP is not encrypted. Everyone who gets the file can read the conversations in it.

## Report a problem

If you find a security problem, do not open a public issue. Use **Security** > **Report a vulnerability** on this repository (private report). Write what you found and how to repeat it. You get an answer within 7 days.

## Supported versions

Only the latest release gets fixes.
