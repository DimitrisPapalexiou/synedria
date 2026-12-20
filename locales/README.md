# Languages of Synedria

Each file in this folder is one language: `<code>.json`, where `<code>` is the two-letter code of the language (ISO 639-1), for example `de`, `it`, `ja`. Add a region or a script only when the language needs it: `pt-BR`, `zh-Hans`.
Synedria finds the files by itself. A new file appears in the language list when you reload the page.

## Add your language

1. Copy `en.json` to `<code>.json`, for example `de.json`.
2. Set `"meta.language"` to the name of the language in that language, for example `"Deutsch"`.
3. If the texts are a machine translation, add `"meta.machineTranslated": true`. The page then shows a note.
4. Translate every value. Do not change the keys. Keep the `{placeholders}` (for example `{name}`) and the `<b>` and `<code>` tags.
5. Check the file (Windows, then any computer with Python 3):

   ```
   powershell -NoProfile -ExecutionPolicy Bypass -File tests/test-locales.ps1
   python3 tests/check_locales.py <code>.json
   ```

   Use the terms in `GLOSSARY.md`. Add your language there first.

6. Reload the page (F5). Your language is in the list, bottom left.
7. Send it as a pull request on GitHub.

The presence messages in Claude Code (the `hook.*` keys) use the same file.

## How to write the texts

- Short, literal sentences. One idea per sentence.
- No em dashes.
- Write for people who are not programmers.
