# Save conversations to a file, open the file on another PC

Design for Synedria 0.9.3. The idea (choose sessions, save one `.zip`; choose the `.zip` on the other computer, import) comes from [claude-code-export-import](https://github.com/Dangelo123/claude-code-export-import). No code was copied.

It works without a shared folder. "Send to another computer" (the transfer folder) stays as it is, with its protection for team folders and folders of this computer only.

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

- One conversation is saved as version 1, so an older Synedria can take it from its transfer folder, after you rename the file to a name without spaces (for example `conversation.zip`). The list of the transfer folder shows only such names.
- 0.9.1 refuses version 2 with its own "newer version" text.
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

`app/lib/sessionfile.ps1` holds only what is new. Packing, the checks of a package, the plan, the backup, the copy and the undo are the functions of `app/lib/transfer.ps1`. `Export-SynSession` and `Invoke-SynTransferImport` were split into steps, and both ways use the same steps, so everything below is also true for "Send" and "Import this conversation":

- A conversation here is replaced without a question only when it has no message of its own: it is the start of the incoming one, apart from the lines that Claude writes by itself when it opens or closes (next section). Every other file is replaced without a question only when it is the exact start of the incoming one.
- First every file of every chosen conversation is unpacked to `tmp` and its SHA-256 is checked. Only then the Claude folders change.
- Every file that is replaced is first copied to `backups`.
- Right before each conversation Synedria looks again: Claude must still be closed, a new file must still be missing here, and a file that is replaced must have the SHA-256 of the plan. If not, that conversation stays out and the page names it.
- A file goes into the record as "replaced" only after its backup is complete (SHA-256).
- The new file is first written next to its place as `~syn.tmp`, flushed to the disk and checked. Then it takes the place in one step (`File.Replace`, or a move for a new file). The backup is flushed before that. A file of this computer is never cut or half written. The replace is tried up to 3 times. When Windows loses the old file in the middle of it, the file comes back at once from its backup; if that fails too, Undo does it.

### Lines without a message, and the title

Claude must be closed before an import. When it closes, it adds lines to the end of the transcript (`last-prompt`, `cost-state`, `bridge-session` and others). Synedria compares the lines of both copies from the start. What is left after the last common line counts as "nothing new" only when every line is complete JSON, its kind is in the list of `app/lib/quietlines.ps1`, and it has no `uuid`, `message` or `content`. An unknown kind, half a line, a message that waits to be sent or a step back to an earlier message counts as new: then Synedria asks, as before. The replaced copy is in the backups in every case.

| Here | In the file | State |
|---|---|---|
| nothing new | new messages | `more` |
| new messages | nothing new | `here` |
| nothing new | nothing new | `same`, or `list` with a newer title |
| new messages | new messages | `both` |

A changed title alone is never "continued on both". Claude Desktop keeps the title and its time in `custom-title.json`: the title that was given last stays, in that file and in the record of Claude Desktop. A title file that only one computer has wins. When the times are missing, the title goes with the messages, and without new messages the one of this computer stays. `ccr-tip.json` (an id and a time of each computer) never counts.

### The record for Undo

- One `*-transfer-import.json` for the whole import, written before the first file with `state: "open"`, and complete at the end with `state: "done"`. It is always written to a new file first and then exchanged (`File.Replace`).
- While the import runs, `*-transfer-import.journal` gets the files of each conversation **before** they are put in place, one line per file. Only new lines are written. At the end the journal is deleted.
- After a power cut Undo reads the journal. It looks at the SHA-256 of each file and leaves alone what the import never wrote. A file that is neither the one from before nor the one of the import stays, and Undo names it as an error.
- Undo first makes a complete copy of the backup next to the file, and only then moves the file of now to the backups. After an error the button stays, and the second try does only the rest.
- Before the question the page asks the server how many conversations continued here since the import.

## The Claude Desktop record

The record of Claude Desktop also holds permissions that were given, MCP servers and the e-mail address of the account. So Synedria never copies it. It makes a NEW record, when the file is made and again when it is opened:

| Field | Value |
|---|---|
| `sessionId`, `cliSessionId` | as in the manifest |
| `lastAssistantCliSessionId`, `priorCliSessionIds` | only ids whose transcripts are in the package |
| `title`, `titleSource`, `createdAt`, `lastActivityAt`, `isArchived`, `model`, `effort` | from the record, only with the right type and form |
| `cwd`, `originCwd` | the project folder of the plan |
| `permissionMode` | `default` |
| `recordKind`, `earlierToolsUnknown` | `ccd`, `true`: the kind that Claude Desktop writes, and its own mark for an imported conversation |
| `sessionPermissionUpdates`, `bridgeSessionIds` | empty |

Every other field is left out, also a field that a later Claude Desktop adds. There is no option for "copy everything". This is also true between the owner's own computers.

- A record that names another conversation than the manifest refuses the conversation. Another folder is accepted only when the package names it: in the manifest, or as a `cwd` in a transcript (a conversation that changed its folder, saved by an older Synedria). The value itself is never used.
- When this computer already has a record of the conversation, it stays, with its own settings. Only the ids, the title (when it is the newer one) and `lastActivityAt` come from the file. "The same" means: none of these differs.
- Not known: whether every version of Claude Desktop opens a record with only these fields. It must be checked on a real PC.

## State of each conversation in the plan

| State | Meaning | Chosen at the start |
|---|---|---|
| `new` | Not on this computer | yes |
| `more` | The other computer added messages, this one did not | yes |
| `same` | The same here | cannot be chosen |
| `list` | The same messages. The record of Claude Desktop is missing here or older, or the title is newer in the file | no |
| `here` | Longer here: the file has an older copy | no, and it asks |
| `both` | Continued on both computers | no, and it asks |
| `choose` | The project folder is missing: choose where it is | after the choice |
| `blocked` | Cannot be imported here, with the reason | cannot be chosen |

The folder is chosen from the folders of the code folder, or written as a full path. The person makes a folder first when the project is not on this computer. It must exist. One choice is used for every conversation of that project folder.

When `items` holds a conversation in the state `here` or `both` without `force`, the server writes nothing at all and answers `needsConfirm`.

## A file from outside is not trusted

| Danger | Protection |
|---|---|
| Path tricks (`..`, absolute, drive, `\`, device names) | One bad name refuses the whole file. The target of every file must also be inside the Claude folders. |
| Too large | 4 GB for the file. The page checks this before it sends. |
| Another name than an id | A conversation id is a UUID and nothing else. The word `memory` would write into the memory folder of the project, which Claude reads in every new conversation. |
| Too many | 200 conversations in a file, 20,000 files in a conversation, 64 MB for the list of names in the ZIP (read before the ZIP is opened). An end record with full fields and no locator directly before it is refused. |
| Too much memory | 100 MB for one Claude Desktop record, 200 MB for all of them. Transcripts are never read whole. |
| ZIP bomb | 8 GB unpacked in all. More than 1 GB unpacked with a compression over 200 to 1 is refused. Unpacking stops at the size in the manifest, whatever the ZIP says. |
| Changed content | SHA-256 of every file, before anything changes |
| Full disk | Free space is checked before the upload and before the import (new files, backups and once more the largest file), with 200 MB to spare |
| Two conversations that write the same file | Refused when the content is different |
| A web page that calls the server | The checks in "Routes" |

Not covered:

- **The content of a conversation.** It is text that Claude reads when the conversation continues. The page says: open only files that you made or that come from a person you trust.
- **Lines about permissions in the transcript.** Synedria does not change a transcript. When one says that Claude worked without asking (`bypassPermissions`, `dontAsk`), or in a git worktree, the plan has a warning. The modes `auto` and `acceptEdits` have no warning.
- **Another program of the same Windows user.** The server is for this computer only, and a web page cannot call it. But a program that runs with the same Windows account can send the same headers and use every route. This gives it nothing new: such a program can read and change the Claude folders by itself.

A path of more than 259 characters is refused with its own text, because Windows PowerShell 5.1 cannot write it.

## Temporary files

They are in `%LOCALAPPDATA%\Synedria\tmp`, in `upload-<id>`, `save-<id>` and `import-<time>`. Synedria removes them after the import, after "Close the file", when the page is loaded again, after a failure, when it stops and when it starts.

## Decisions

- The server writes the file to Downloads. The browser does not download it. The person gets the exact path and a "Show the file" button, no private copy waits for a browser, and there is no `GET` address that gives out conversations.
- No password on the file. Windows PowerShell 5.1 has no safe way to make an encrypted ZIP without another program.
- `.zip`, not an own ending: the person can look inside.
- One request at a time, as in the rest of the server. During a large save or import the page waits. Firefox stops waiting after 5 minutes: then the page does not say "nothing changed". It waits until Synedria answers and opens the list of the imports.
- A second start of Synedria during such a job says that Synedria is busy, not that another program has the port.
