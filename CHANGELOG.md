# Changelog

All notable changes to Synedria are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). The versions are preview versions until 1.0.

## 0.9.1 preview, 2026-12-22

### Added

- Mac to Mac, phase 1 (Terminal only): `scripts/mac/move-to-server.py` moves the conversations of a MacBook to a Mac server over SSH. Dry run by default; `--execute`, `--desktop`, `--files`, `--push`, `--check`. New: automatic tests pass, but it is not yet tested on two real Macs (2026-12-21).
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
