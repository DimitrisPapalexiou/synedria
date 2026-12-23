# Save conversations to a file, open the file on another PC

Design for Synedria 0.9.3. The idea (choose sessions, save one `.zip`; choose the `.zip` on the other computer, import) comes from [claude-code-export-import](https://github.com/Dangelo123/claude-code-export-import). No code was copied.

It works without a shared folder. "Send to another computer" (the transfer folder) stays as it is in 0.9.2, with its protection for team folders and folders of this computer only.

## What the person does

1. Sessions tab: choose one conversation, several, or all of one project, then **Save to a file**. A question says what the file holds. The file goes to the Downloads folder, and the page names it.
2. The file goes to the other PC in any way (USB stick, own cloud drive, own e-mail).
3. Sessions tab there: **Open a file**, or drag the file into the page. The page shows one line per conversation. Nothing is written yet.
4. **Import** writes the chosen conversations. One **Undo** takes back the whole import.

## File format

The file is always a ZIP with a `manifest.json` (`format: "synedria-transfer"`).

| `formatVersion` | Content | Who opens it |
|---|---|---|
| 1 | One conversation. The same package that "Send" writes since 0.9.0. | 0.9.0 and newer |
| 2 | Several conversations: `packages/0001.zip`, `packages/0002.zip`, ... Each one is a complete version 1 package. The outer manifest lists `entry`, `size`, `sha256`, `title`, `project`. | 0.9.3 and newer |
| 3 and up | Not known here. Refused with "made by a newer version, update Synedria". | |

- One conversation is saved as version 1, so an older Synedria can take it from its transfer folder.
- 0.9.2 refuses version 2 with its own "newer version" text.
- The packages inside are stored without a second compression.
- File name: `Synedria - <title> - 2026-12-23.zip`, or `Synedria - <project> (12) - 2026-12-23.zip`. An existing file is never replaced: the new one gets ` (2)`.
- Two rows of the list can be one conversation (an older transcript of the same Claude Desktop record). The file has it once, and the page says so.

## Routes

All are `POST` and need the header `X-Synedria: 1`, a local address and the right `Host`, like every other `POST`. The `/api/file/` routes are stricter: the `Origin` header must be there and must be our own page, and `Sec-Fetch-Site`, when the browser sends it, must be `same-origin`.

| Route | Body | Does |
|---|---|---|
| `/api/file/save` | `{sessions: [{project, id}]}` | Packs and puts one file in Downloads |
| `/api/file/open` | the bytes of the file, `application/octet-stream` | Streams them to a temporary file in blocks of 1 MB, checks everything, answers with the plan |
| `/api/file/plan` | `{id, items: [{n, targetCwd}]}` | The plan again, for example with a chosen folder |
| `/api/file/import` | `{id, items: [{n, targetCwd, force}]}` | Imports the conversations in `items` |
| `/api/file/close` | `{id}` | Removes the temporary files |

`id` is a random name for the open file. The server holds one open file. A new one closes the old one.

## One engine

`app/lib/sessionfile.ps1` holds only what is new. Packing, the checks of a package, the plan, the backup, the copy and the undo are the functions of `app/lib/transfer.ps1`. `Export-SynSession` and `Invoke-SynTransferImport` were split into steps, and both ways use the same steps:

- The rules of 0.9.2 do not change. A file here is replaced without a question only when it is the exact start of the incoming one.
- First every file of every chosen conversation is unpacked to `tmp` and its SHA-256 is checked. Only then the Claude folders change.
- Every file that is replaced is first copied to `backups`.
- The record for the undo is one `*-transfer-import.json` for the whole import. It is written again after each conversation, so a stop in the middle can be undone up to the last complete conversation.

## State of each conversation in the plan

| State | Meaning | Chosen at the start |
|---|---|---|
| `new` | Not on this computer | yes |
| `more` | The other computer added to it | yes |
| `same` | The same here | cannot be chosen |
| `here` | Longer here: the file has an older copy | no, and it asks |
| `both` | Continued on both computers | no, and it asks |
| `choose` | The project folder is missing: choose where it is | after the choice |
| `blocked` | Cannot be imported here, with the reason | cannot be chosen |

The folder is chosen from the folders of the code folder, or written as a full path. It must exist. One choice is used for every conversation of that project folder.

When `items` holds a conversation in the state `here` or `both` without `force`, the server writes nothing at all and answers `needsConfirm`.

## A file from outside is not trusted

| Danger | Protection |
|---|---|
| Path tricks (`..`, absolute, drive, `\`, device names) | One bad name refuses the whole file. The target of every file must also be inside the Claude folders. |
| Too large | 4 GB for the file. The page checks this before it sends. |
| Too many | 200 conversations in a file, 20,000 files in a conversation, 64 MB for the list of names in the ZIP (read before the ZIP is opened) |
| ZIP bomb | 8 GB unpacked in all. More than 1 GB unpacked with a compression over 200 to 1 is refused. Unpacking stops at the size in the manifest, whatever the ZIP says. |
| Changed content | SHA-256 of every file, before anything changes |
| Full disk | Free space is checked before the upload and before the import, with 200 MB to spare |
| Two conversations that write the same file | Refused when the content is different |
| A web page that calls the server | The checks in "Routes" |

Not covered: the content of a conversation itself. It is text that Claude reads when the conversation continues, and the Claude Desktop record can hold settings of that conversation (for example its permission mode). The page says: open only files that you made or that come from a person you trust.

## Temporary files

They are in `%LOCALAPPDATA%\Synedria\tmp`, in `upload-<id>`, `save-<id>` and `import-<time>`. Synedria removes them after the import, after "Close the file", when the page is loaded again, after a failure, when it stops and when it starts.

## Decisions

- The server writes the file to Downloads. The browser does not download it. The person gets the exact path and a "Show the file" button, no private copy waits for a browser, and there is no `GET` address that gives out conversations.
- No password on the file. Windows PowerShell 5.1 has no safe way to make an encrypted ZIP without another program.
- `.zip`, not an own ending: the person can look inside.
- One request at a time, as in the rest of the server. During a large save or import the page waits.
