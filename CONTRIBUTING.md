# Contributing to Synedria

Thank you for your help. Synedria is a small project of one person, so short and clear reports help most.

## Report a problem

Open an issue with the form **Something does not work**. Write the version, what you did, what you expected and what happened. Never paste tokens, `.credentials.json`, `~/.claude.json` or `.env` files.

## Improve a translation

Open an issue with the form **Improve a translation**, or send a pull request that changes one file in `locales/`. Read [`docs/STYLE-GUIDE.md`](docs/STYLE-GUIDE.md) and [`locales/GLOSSARY.md`](locales/GLOSSARY.md) first. To add a language, see [`locales/README.md`](locales/README.md).

## Change the code

Rules that keep Synedria working on every Windows computer:

1. **Every `.ps1` file contains only ASCII characters.** Windows PowerShell 5.1 reads a UTF-8 file without BOM in the local code page, and a Greek or accented letter breaks the parser. Put user texts in `locales/*.json`. Check with `grep -nP '[^\x00-\x7F]' $(git ls-files '*.ps1')`.
2. **Target Windows PowerShell 5.1** (`powershell.exe`), not PowerShell 7. No `??`, no ternary operator, no `-AsHashtable`.
3. **Never delete user data.** Move only, with a backup and a dry run first.
4. **Never read or copy** `.credentials.json` or `~/.claude.json`. Never print secrets.
5. **Hooks fail open.** A hook must never block or crash a Claude Code session. A message to the user is JSON on stdout (`{"systemMessage": "..."}`) with exit code 0.

Run the tests before a pull request:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-all.ps1
```

```bash
python3 -m unittest discover -s tests -p "test_*.py"
node tests/test-web.js
node tests/test-file-web.js
node tests/test-server-web.js
```

The PowerShell tests need Windows. The Python and JavaScript tests run on Windows, macOS and Linux.

By sending a pull request you agree that your work is published under the MIT license of this project.
