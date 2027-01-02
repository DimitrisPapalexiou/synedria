#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria: import a migration package on the receiving computer.

The package is made by scripts/windows/export-for-mac.ps1 (format
"synedria-migration", version 1). It holds the ORIGINAL bytes of the Claude
Code conversations, of the Claude Desktop records and of the .env files of the
projects, plus manifest.json (where everything came from, SHA-256 per file).

This script checks the package, works out where every file goes on THIS
computer, rewrites the paths inside the transcripts and copies the files.

It works in BOTH directions, whatever its file name says: Windows -> Mac
(source pathStyle "windows", target "posix", run on the Mac) and Mac -> Windows
(source "posix", target "windows", run on the Windows computer with Python 3).
PC -> PC and Mac -> Mac work the same way. The path style of each side comes
from manifest.json.

  import-from-windows.py PACKAGE [--execute] [--home DIR] [--dev-root DIR]
      [--map NAME=TARGETNAME ...] [--only NAME ...] [--level 1|2|3]
      [--no-env] [--env-other-origin] [--desktop all|NAME[,NAME...] | --test-desktop [NAME]]
      [--desktop-dir DIR] [--backup all|projects|none] [--report NEWFILE]
      [--keep-temp]

With --home (a test home) give --dev-root too when the project root of the
package is not inside its home (a Mac -> PC package: C:\\_works): a test home
never leads to the real project folders.

A .env file goes only into a project folder whose git origin is the one of the
package (or that has no origin), and never through a folder that is a link or a
junction leading out of the project.

Claude Desktop records (the sidebar list of the Desktop app) are imported only
with --desktop or --test-desktop, only while the Claude app is closed, only
when exactly one <account>/<org> folder exists, never over an existing record,
and after a copy of that org folder into the backup folder of the run.

Rules it never breaks:
  * Default is a DRY RUN: it writes nothing outside its own temp folder
    (and the file of --report when asked).
  * It never writes over an existing file and never deletes a file of the user.
  * It never reads, stores or prints a password; 7-Zip asks for it by itself.
  * It never prints the contents of a .env file or the text of a conversation.
  * It never opens .credentials.json or .claude.json.

Direction and roots are DATA (manifest.json and the options), not constants:
the same code serves any computer to any computer.

Exit codes: 0 ok, 1 bad arguments, 2 package check failed, 3 extractor
missing, 4 backup failed, 5 a file could not be written.

Python 3.8 or newer, standard library only. ASCII only.
"""

import argparse
import contextlib
import datetime
import glob
import hashlib
import inspect
import json
import ntpath
import os
import posixpath
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import unicodedata

# only <UUID>.jsonl is a conversation (the same rule as in the two exporters)
TRANSCRIPT_RX = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jsonl$', re.IGNORECASE)
from collections import Counter

try:
    import termios          # POSIX only: turns the echo of the terminal off while 7-Zip asks for the password
except ImportError:         # Windows
    termios = None

FORMAT_NAME = 'synedria-migration'
FORMAT_VERSION = 1

EXIT_OK = 0
EXIT_ARGS = 1
EXIT_PACKAGE = 2
EXIT_EXTRACTOR = 3
EXIT_BACKUP = 4
EXIT_WRITE = 5

EXTRACTORS = ('7zz', '7z', '7za')
# 7-Zip on Windows is often not on PATH: its usual install folders.
WINDOWS_7Z_DIRS = (('ProgramFiles', '7-Zip'), ('ProgramW6432', '7-Zip'), ('ProgramFiles(x86)', '7-Zip'))
WINDOWS_7Z_DEFAULT = 'C:\\Program Files\\7-Zip\\7z.exe'
# 7-Zip on a Mac (Homebrew): a non-login ssh shell often has no /opt/homebrew/bin on PATH.
POSIX_7Z_DIRS = ('/opt/homebrew/bin', '/usr/local/bin')
# Said before 7-Zip asks for the password while the echo of the terminal is off.
ECHO_OFF_NOTE = 'Type the package password and press Enter. Nothing shows while you type.'
BUF = 1024 * 1024

# Message when the Claude app runs while records would be written.
APP_RUNNING = ('the Claude app is running; quit Claude (Mac: Cmd+Q; Windows: right-click the Claude icon '
               'next to the clock > Exit) and run again')

# Files of a package folder that the manifest does not have to list:
# manifest.json itself, the marker file that the exporter leaves at the top of
# its staging folder, and the .DS_Store that Finder writes into a folder that a
# person opened. None of them is ever copied.
ROOT_MARKER_PREFIX = '.synedria'
IGNORED_NAMES = ('.DS_Store',)


class ArgsError(Exception):
    """Bad arguments (exit 1)."""


class PackageError(Exception):
    """The package did not pass the checks (exit 2)."""

    def __init__(self, problems):
        if not isinstance(problems, (list, tuple)):
            problems = [problems]
        Exception.__init__(self, '; '.join(problems))
        self.problems = list(problems)


class ExtractorMissing(Exception):
    """No 7-Zip command on PATH (exit 3)."""


class BackupError(Exception):
    """The backup could not be made (exit 4)."""


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

def enc_path(path):
    """Folder name rule of Claude Code: every char that is not A-Z a-z 0-9 becomes '-'.

    Claude Code (JavaScript) and the exporter (.NET) count in UTF-16 units, so a
    character outside the BMP (an emoji, some CJK) is two units and gives TWO dashes.
    """
    return ''.join(c if (c.isascii() and c.isalnum()) else ('--' if ord(c) > 0xFFFF else '-')
                   for c in path)


def compact_json(obj):
    """The exact form Claude Code writes: no spaces, raw UTF-8."""
    return json.dumps(obj, ensure_ascii=False, separators=(',', ':'))


_LONE_SURROGATE = re.compile(r'[\ud800-\udfff]')


def compact_json_bytes(obj):
    r"""compact_json as UTF-8 bytes.

    Half of a surrogate pair (JavaScript writes text that was cut in the middle
    of an emoji as the escape \ud83d) cannot be encoded as UTF-8: it is written
    back as the same escape. It can sit only inside a JSON string, so the
    result is valid JSON with the same value.
    """
    text = compact_json(obj)
    return _LONE_SURROGATE.sub(lambda m: '\\u%04x' % ord(m.group()), text).encode('utf-8')


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            block = f.read(BUF)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def fmt_size(n):
    n = float(n)
    if n >= 1024 * 1024 * 1024:
        return '%.2f GB' % (n / (1024 * 1024 * 1024))
    if n >= 1024 * 1024:
        return '%.1f MB' % (n / (1024 * 1024))
    if n >= 1024:
        return '%.1f KB' % (n / 1024)
    return '%d B' % n


def info(message):
    """Progress lines go to stderr, the report goes to stdout."""
    sys.stderr.write(message + '\n')
    sys.stderr.flush()


def path_root(value):
    """First three parts of a path, for the list "paths with no mapping"."""
    parts = [p for p in re.split(r'[\\/]+', value) if p]
    sep = '\\' if ('\\' in value and not value.startswith('/')) else '/'
    head = sep.join(parts[:3])
    if value.startswith('/') or value.startswith('\\'):
        head = sep + head
    return head


_ABSOLUTE = re.compile(r'^(?:[A-Za-z]:[\\/]|[\\/])')


def looks_absolute(value):
    r"""An absolute path in either style: C:\x, C:/x, \\server\x, /x. Not callback.js, not src\a.py."""
    return isinstance(value, str) and _ABSOLUTE.match(value) is not None


def path_equal(a, b, style):
    """Two path strings of one style name the same folder (Windows: without case)."""
    if style == 'windows':
        return a.lower() == b.lower()
    return a == b


def path_rest(path, root, sep, style):
    """The part of path after root ('' when equal), or None when path is not root or below it.

    The rest starts with sep. A root that ends with sep (a drive root D:\\, or /)
    is handled too: path_rest('D:\\Rook', 'D:\\') is '\\Rook'.
    """
    if not root:
        return None
    if path_equal(path, root, style):
        return ''
    if root.endswith(sep):
        if len(path) > len(root) and path_equal(path[:len(root)], root, style):
            return path[len(root) - 1:]
        return None
    head = path[:len(root) + 1]
    if path_equal(head, root + sep, style):
        return path[len(root):]
    return None


def normalize_origin(url):
    """Git remote in one comparable form: host/path, lower case, no .git, no user."""
    if not url or not isinstance(url, str):
        return ''
    u = url.strip()
    m = re.match(r'^[A-Za-z][A-Za-z0-9+.\-]*://(.*)$', u)
    if m:
        hostpart, _, path = m.group(1).partition('/')
        hostpart = hostpart.rsplit('@', 1)[-1]
        host = re.sub(r':\d+$', '', hostpart)
    else:
        m = re.match(r'^(?:[^@/\s]+@)?([^:/\s]+):(?!/)(.*)$', u)
        if not m:
            return u.rstrip('/').lower()
        host, path = m.group(1), m.group(2)
    path = path.strip('/')
    if path.lower().endswith('.git'):
        path = path[:-4]
    path = path.rstrip('/')
    return (host + '/' + path).lower()


def origins_equal(a, b):
    na, nb = normalize_origin(a), normalize_origin(b)
    return bool(na) and na == nb


def read_git_origin(folder):
    """Return (is_git_checkout, origin_url). Reads .git/config, runs no command."""
    dotgit = os.path.join(folder, '.git')
    gitdir = None
    try:
        if os.path.isdir(dotgit):
            gitdir = dotgit
        elif os.path.isfile(dotgit):
            with open(dotgit, 'r', encoding='utf-8', errors='replace') as f:
                first = f.read(4096).splitlines()[:1]
            if first and first[0].lower().startswith('gitdir:'):
                gitdir = os.path.normpath(os.path.join(folder, first[0][7:].strip()))
                common = os.path.join(gitdir, 'commondir')
                if os.path.isfile(common):
                    with open(common, 'r', encoding='utf-8', errors='replace') as f:
                        rel = f.read(4096).strip()
                    if rel:
                        gitdir = os.path.normpath(os.path.join(gitdir, rel))
        if gitdir is None:
            return False, ''
        config = os.path.join(gitdir, 'config')
        if not os.path.isfile(config):
            return True, ''
        with open(config, 'r', encoding='utf-8', errors='replace') as f:
            text = f.read(BUF)
    except OSError:
        return gitdir is not None, ''
    url = ''
    section = None
    for line in text.splitlines():
        s = line.strip()
        if not s or s[0] in '#;':
            continue
        if s.startswith('['):
            m = re.match(r'^\[\s*([A-Za-z0-9.\-]+)(?:\s+"((?:[^"\\]|\\.)*)")?\s*\]', s)
            section = (m.group(1).lower(), m.group(2)) if m else None
            continue
        if section == ('remote', 'origin'):
            key, eq, value = s.partition('=')
            if eq and key.strip().lower() == 'url':
                url = value.strip().strip('"')
    return True, url


# ---------------------------------------------------------------------------
# Path mapping
# ---------------------------------------------------------------------------

_DRIVE = re.compile(r'^[A-Za-z]:$')


def trim_sep(path):
    r"""A path without its trailing separators; a root keeps its one: D:\ stays D:\ (never D:, which
    is the current folder of drive D), / stays /."""
    if not path:
        return path
    s = path.rstrip('/\\')
    if _DRIVE.match(s) and len(path) > 2:
        return s + path[2]
    return s or path[:1]


def join_rest(base, rest):
    """base + a rest from path_rest (which starts with a separator), without a doubled separator."""
    if not rest:
        return base
    if base.endswith(rest[:1]):
        return base[:-1] + rest
    return base + rest


# A value with one of these characters is text, not one path.
_NOT_ONE_PATH = re.compile(r'[\x00-\x1f"<>|*?]')
# After a mapped root inside text there must be one of these, so that
# C:\_works\Rooking is never taken for C:\_works\Rook.
_TEXT_BOUNDARY = r'(?=\Z|[\\/\s"\'`<>|*?)\]},;:]|\.(?:\Z|[\s"\'`)\]},;:]))'
_QUOTES = '"\'`'
# The start of any Windows drive path (mapped or not). One path holds one drive.
_DRIVE_START = re.compile(r'(?<![A-Za-z0-9])[A-Za-z]:[\\/]')
# In a list of POSIX paths (PATH=/a:/b, /a,/b) the next path starts right after the separator.
_POSIX_LIST_START = re.compile(r'(?<=[:;,])/')
# In a list of Windows paths a UNC path (\\server\share) or a path from the drive root (\x) starts after ";".
_WIN_LIST_BACKSLASH = re.compile(r'(?<=;)\\')
# What stands before the opening quote of a string of a JSON document inside text:
# "key": "<path>"   ["<path>"   ..., "<path>"   (the quotes may carry their own escapes).
_JSON_BEFORE = re.compile(r'(?:"\s*:|[\[,])\s*\Z')
# The first separator of a Windows path as it was written.
_FIRST_SEP = re.compile(r'\\+|/')
# The long-path prefix \\?\ in any escape width (\\?\, \\\\?\\, ...) or //?/, at the end.
_LONG_PREFIX = re.compile(r'(?:(\\+)\?(\\+)|//\?/)\Z')
_FILE_URL = 'file:///'
# Whitespace next to a separator: a folder name does not end with a space, so
# this is where a path stopped and words (or another path) go on.
_SPACE_BY_SEP = re.compile(r'\s[\\/]|[\\/]\s')
# A quoted path is looked for in this many characters at most (a path is far shorter).
_QUOTED_MAX = 4096
_TOKEN_CACHE = {}


def _token_rx(width, closer, mixed=False):
    r"""Pattern of the path token that follows a mapped root inside text.

    width:  how the separators of the path were written. 0 = with "/" (a
            backslash then ends the token, unless mixed); n = runs of n backslashes (1 in
            plain text, 2 in JSON inside text, 4 in JSON inside JSON inside
            text). A shorter run is an escape of the text around the path
            (\n, \t, \") and ends the token.
    closer: the quote that stands directly before the path, or ''. A quoted
            path runs to that quote (so it may hold spaces); a path with no
            quote ends at whitespace, a quote, or one of <>|. map_text falls
            back to the rule without a quote when the quote does not close on
            the same line or when words stand between the quotes.
    mixed:  a Windows path written with "/" that goes on with single
            backslashes (os.path.join('C:/x', 'a') gives C:/x\a): a single
            backslash is a separator too, unless it can be an escape of the
            text around the path (\n \t \" \\ ...).
    * and ? cannot be in a Windows file name: in a path written with
    backslashes they are glob characters of the same path and stay inside the
    token. In a path written with "/" they end it.
    """
    key = (width, closer, bool(mixed and not width))
    rx = _TOKEN_CACHE.get(key)
    if rx is None:
        if closer:
            stop = r'\n\r<>|' + re.escape(closer)
        elif width:
            stop = r'\s"\'`<>|'
        else:
            stop = r'\s"\'`<>|*?'
        if width:
            rx = re.compile(r'(?:[^%s\\]|\\{%d})*' % (stop, width))
        elif mixed:
            rx = re.compile(r'(?:[^%s\\]|\\(?=[^%s\\"/bfnrtu]))*' % (stop, stop))
        else:
            rx = re.compile(r'[^%s\\]*' % stop)
        _TOKEN_CACHE[key] = rx
    return rx


class PathMapper(object):
    """Old root -> new root, longest old root first.

    rows: list of {"from": ..., "to": ...}. For a Windows source the three
    spellings of "from" are derived here: C:\\_works\\Rook, C:/_works/Rook and
    the Git Bash form /c/_works/Rook, compared without case.

    fold: compare a POSIX source without case too. True for a package made on
    macOS: its file system ignores case (cd ~/dev/Rook works for ~/dev/rook),
    and its exporter grouped the paths without case. The rest of a path keeps
    its spelling.
    """

    def __init__(self, rows, source_style='windows', target_style='posix', fold=False):
        self.source_style = source_style
        self.target_style = target_style
        self.windows = (source_style == 'windows')
        self.fold = self.windows or bool(fold)
        self.tsep = '\\' if target_style == 'windows' else '/'
        clean = []
        seen = set()
        for row in rows:
            frm = row.get('from') if isinstance(row, dict) else None
            to = row.get('to') if isinstance(row, dict) else None
            if not isinstance(frm, str) or not isinstance(to, str):
                continue
            key = self.key(frm)
            if not key.strip('/') or key in seen:
                continue
            seen.add(key)
            clean.append((frm, trim_sep(to)))
        clean.sort(key=lambda r: -len(self.key(r[0])))
        self.rows = clean
        flags = re.IGNORECASE if self.fold else 0
        self._whole = [(re.compile(self._whole_pattern(f), flags), t) for f, t in clean]
        self._hints = sorted(self._row_hints())
        alts = ['(?P<r%d>%s%s)' % (i, self._text_pattern(f), _TEXT_BOUNDARY)
                for i, (f, _t) in enumerate(clean)]
        self._text = re.compile('|'.join(alts), flags) if alts else None
        heads = sorted(self._row_heads())
        self._cand = re.compile('|'.join(heads), flags) if heads else None

    def key(self, frm):
        """Comparable form of an old root."""
        if self.windows:
            return frm.replace('\\', '/').rstrip('/').lower()
        if self.fold:
            return frm.rstrip('/').lower()
        return frm.rstrip('/')

    # -- pattern building ---------------------------------------------------

    def _split(self, frm):
        lead = len(frm) - len(frm.lstrip('\\/'))
        parts = [p for p in re.split(r'[\\/]+', frm) if p]
        return lead, parts

    def _whole_pattern(self, frm):
        if not self.windows:
            return re.escape(frm.rstrip('/')) + r'(?=/|\Z)'
        lead, parts = self._split(frm)
        head = r'[\\/]{2}' if lead >= 2 else (r'[\\/]' if lead == 1 else '')
        alts = [head + r'[\\/]'.join(re.escape(p) for p in parts)]
        if lead == 0 and parts and _DRIVE.match(parts[0]):
            alts.append('/' + re.escape(parts[0][0]) + ''.join('/' + re.escape(p) for p in parts[1:]))
        return r'(?:%s)(?=[\\/]|\Z)' % '|'.join(alts)

    def _text_pattern(self, frm):
        if not self.windows:
            return re.escape(frm.rstrip('/'))
        lead, parts = self._split(frm)
        sep = r'(?:\\+|/)'
        head = r'(?:\\{2,}|//)' if lead >= 2 else (r'[\\/]' if lead == 1 else '')
        alts = [head + sep.join(re.escape(p) for p in parts)]
        if lead == 0 and parts and _DRIVE.match(parts[0]):
            alts.append('/' + re.escape(parts[0][0]) + ''.join('/' + re.escape(p) for p in parts[1:]))
        return '(?:%s)' % '|'.join(alts)

    def _row_heads(self):
        """Cheap patterns for the places in a text where a mapped root can start."""
        heads = set()
        for frm, _to in self.rows:
            if not self.windows:
                first = [p for p in frm.split('/') if p][:1]
                heads.add(r'(?<![A-Za-z0-9._~/\-])/' + re.escape(first[0] if first else ''))
                continue
            lead, parts = self._split(frm)
            if lead == 0 and parts and _DRIVE.match(parts[0]):
                heads.add(r'(?<![A-Za-z0-9])' + re.escape(parts[0]) + r'(?=[\\/])')
                heads.add(r'(?<![A-Za-z0-9._~\\/\-])/' + re.escape(parts[0][0]) + '/')
            elif lead >= 2:
                heads.add(r'(?<![A-Za-z0-9])(?:\\{2,}|//)' + re.escape(parts[0] if parts else ''))
            else:
                heads.add(r'(?<![A-Za-z0-9._~\\/\-])' + (r'[\\/]' if lead else '') + re.escape(parts[0] if parts else ''))
        return heads

    def _row_hints(self):
        """Plain lower-case fragments: a text with none of them has nothing to map."""
        hints = set()
        for frm, _to in self.rows:
            if not self.windows:
                first = [p for p in frm.split('/') if p][:1]
                hint = '/' + (first[0] if first else '')
                hints.add(hint.lower() if self.fold else hint)
                continue
            lead, parts = self._split(frm)
            if lead == 0 and parts and _DRIVE.match(parts[0]):
                hints.add(parts[0].lower())
                hints.add('/' + parts[0][0].lower() + '/')
            elif parts:
                hints.add(parts[0].lower())
        return hints

    # -- mapping ------------------------------------------------------------

    def _rest_whole(self, rest):
        if self.windows:
            rest = rest.replace('\\', '/')
        if self.tsep == '\\':
            rest = rest.replace('/', '\\')
        return rest

    def _match_whole(self, value):
        """(new root, end of the old root) when the value STARTS with a mapped root."""
        if not value or not isinstance(value, str):
            return None
        for rx, to in self._whole:
            m = rx.match(value)
            if m:
                return to, m.end()
        return None

    def map_whole(self, value):
        """Map a string that is a WHOLE path. Returns the new path or None.

        For the fields that are known to hold one path (cwd and the like): the
        caller vouches for that, so everything after the root is taken as the
        rest of the path, spaces included.
        """
        hit = self._match_whole(value)
        if hit is None:
            return None
        return hit[0] + self._rest_whole(value[hit[1]:])

    def _one_path(self, value, end):
        r"""Can what follows a matched root be the rest of ONE path?

        No when another path starts in it (a mapped root in any spelling, or
        any drive: one path holds one drive), and no when whitespace stands
        next to a separator ("...\a.py and \d+", "... and /c/x": a folder name
        does not end with a space). Such a value is text that happens to start
        with a path. Spaces inside names are fine ("...\My folder\a b.txt").
        """
        if end >= len(value):
            return True
        if self._cand is not None and self._cand.search(value, end + 1):
            return False
        if self.windows and (_DRIVE_START.search(value, end) or _WIN_LIST_BACKSLASH.search(value, end)):
            return False
        if not self.windows and _POSIX_LIST_START.search(value, end):
            return False                       # a list: /a/b:/usr/bin
        return _SPACE_BY_SEP.search(value, end) is None

    def map_path_value(self, value):
        """Like map_whole, for a value of unknown meaning: only when it can be one path.

        Returns None for text that only STARTS with a mapped path (a sentence, a
        command, a list of paths): turning every backslash of such a value into
        "/" would damage what comes after the first path.
        """
        if not value or not isinstance(value, str) or _NOT_ONE_PATH.search(value):
            return None
        hit = self._match_whole(value)
        if hit is None or not self._one_path(value, hit[1]):
            return None
        return hit[0] + self._rest_whole(value[hit[1]:])

    def _sep_width(self, root, text, end):
        r"""How the separators of a matched root were written: 0 = "/", n = runs of n backslashes.

        Taken from the separators INSIDE the root (after the two leading ones of
        a UNC root), never from the presence of a doubled backslash: \\nas\share
        is written with single separators. A root of one part has none inside:
        then the separator that follows it decides.
        """
        if not self.windows:
            return 0
        m = _FIRST_SEP.search(root.lstrip('\\/'))
        if m is None:
            m = _FIRST_SEP.match(text, end)
        if m is None or m.group(0) == '/':
            return 0
        return len(m.group(0))

    def _out_width(self, text, first, width):
        r"""How many backslashes stand for one separator of a new Windows path at this place of the text.

        A Windows source tells it by its own separators (width). A path written
        with "/" (a POSIX source, or C:/x) gives no hint: it is a string of a
        JSON document inside the text when its opening quote follows "key": or
        [ or , and then every backslash needs the escape of that JSON: 2, or
        2 * (n + 1) when the quote itself carries n escape backslashes (JSON
        inside a JSON string). Anywhere else (a command, a sentence): 1.
        """
        if self.windows and width:
            return width
        q = first - 1
        if q < 0 or text[q] != '"':
            return 1
        n = 0
        while q - n - 1 >= 0 and text[q - n - 1] == '\\':
            n += 1
        if _JSON_BEFORE.search(text, max(0, q - n - 256), q - n):
            return 2 * (n + 1)
        return 1

    def _prefix_before(self, text, start, floor):
        r"""A prefix that stands directly before a root and belongs to it.

        Returns (length of the prefix, how many of its last characters must go
        when the root is replaced by a POSIX path):
          \\?\C:\x        (long-path prefix, any escape width)  -> all of it goes
          file:///C:/x    -> one "/" goes (the new path brings its own)
        """
        if not self.windows:
            return 0, 0
        m = _LONG_PREFIX.search(text, max(floor, start - 40), start)
        if m and (m.group(1) is None or len(m.group(1)) == 2 * len(m.group(2))):
            return start - m.start(), start - m.start()
        n = len(_FILE_URL)
        if start - n >= floor and text[start - n:start].lower() == _FILE_URL:
            return n, 1
        return 0, 0

    def _next_start(self, text, begin, stop):
        """Where another path starts inside a token (begin < position < stop), or None.

        A list of paths with no spaces (PATH=a;b  a,b  a:b) is one token by the
        character rule. The token must stop before the next path, so that the
        next path is mapped (or left alone, backslashes included) by itself.
        """
        best = None
        rxs = (self._cand, _DRIVE_START, _WIN_LIST_BACKSLASH) if self.windows else (self._cand, _POSIX_LIST_START)
        for rx in rxs:
            if rx is None:
                continue
            m = rx.search(text, begin + 1, stop)
            if m and (best is None or m.start() < best):
                best = m.start()
        if best is None:
            return None
        return max(begin, best - self._prefix_before(text, best, begin)[0])

    def map_text(self, text):
        """Replace every mapped root inside longer text. Returns (new text, count).

        Backslashes become "/" only inside the path token that starts with the
        mapped root (see _token_rx for where a token ends).
        """
        if self._text is None or not text:
            return text, 0
        low = text.lower() if self.fold else text
        if not any(h in low for h in self._hints):
            return text, 0
        out = []
        pos = 0
        scan = 0
        count = 0
        quote_end, quote_char, quote_out = -1, '', 1
        size = len(text)
        while True:
            c = self._cand.search(text, scan)
            if not c:
                break
            start = c.start()
            m = self._text.match(text, start)
            if not m:
                scan = start + 1
                continue
            to = self.rows[int(m.lastgroup[1:])][1]
            end = m.end()
            width = self._sep_width(m.group(0), text, end)
            prefix, drop = self._prefix_before(text, start, pos)
            if self.tsep != '/' or (drop == 1 and not to.startswith('/')):
                drop = 0
            mixed = self.windows and not width
            # a path right after a quote runs to the same quote
            first = start - prefix
            closer = ''
            in_list = first < quote_end
            if in_list:
                closer = quote_char            # a later path of a quoted list of paths
            elif first > 0 and text[first - 1] in _QUOTES:
                closer = text[first - 1]
            out_width = quote_out if in_list else self._out_width(text, first, width)
            tok_end = -1
            if closer:
                e = _token_rx(width, closer, mixed).match(text, end, min(size, end + _QUOTED_MAX)).end()
                j = e
                while j < size and text[j] == '\\':
                    j += 1
                # the closing quote, plain or written with its own escape (\")
                if j < size and text[j] == closer and (j == e or j - e < width):
                    tok_end = e
            cut = None
            if tok_end >= 0:
                cut = self._next_start(text, end, tok_end)
                if _SPACE_BY_SEP.search(text, end, tok_end if cut is None else cut):
                    tok_end = -1               # words between the quotes, not one path
                else:
                    quote_end, quote_char, quote_out = tok_end, closer, out_width
            if tok_end < 0:
                tok_end = _token_rx(width, '', mixed).match(text, end).end()
                cut = self._next_start(text, end, tok_end)
            if cut is not None:
                tok_end = cut
            token = text[end:tok_end]
            if (width == 1 or mixed) and tok_end < size and text[tok_end] in _QUOTES:
                # backslashes right before a quote can be its escape: leave them
                kept = token.rstrip('\\')
                tok_end -= len(token) - len(kept)
                token = kept
            if width:
                rest = re.sub(r'(?:\\{%d})+' % width, '/', token)
            elif mixed:
                rest = token.replace('\\', '/')
            else:
                rest = token
            new = to + rest
            if self.tsep == '\\':
                # a Windows target: every separator written with the escapes of the text around it
                new = new.replace('/', '\\')
                if out_width > 1:
                    new = new.replace('\\', '\\' * out_width)
            out.append(text[pos:start - drop])
            out.append(new)
            pos = tok_end
            scan = tok_end
            count += 1
        if not count:
            return text, 0
        out.append(text[pos:])
        return ''.join(out), count

    def map_any(self, value):
        """Level 3: a value that is one path is mapped as a path, anything else as text."""
        new = self.map_path_value(value)
        if new is not None:
            return new
        new, count = self.map_text(value)
        return new if count else None


# ---------------------------------------------------------------------------
# Rewrite of one transcript line
# ---------------------------------------------------------------------------

LEVEL1_FIELDS = (
    ('cwd',),
    ('relocatedCwd',),
)
LEVEL2_FIELDS = (
    ('trackingPath',),
    ('backup', 'realParentDir'),
    ('snapshot', 'trackedFileBackups', '*', 'realParentDir'),
    ('attachment', 'snapshot', 'workingDirectory'),
    ('attachment', 'snapshot', 'additionalWorkingDirectories', '[]'),
    ('attachment', 'snapshot', 'scratchpadDirectory'),
    ('serverClassifierContext', 'context', 'live_cwd'),
    ('serverClassifierContext', 'context', 'git_state', 'cwd'),
    ('serverClassifierContext', 'context', 'git_state', 'root'),
    ('wireIngestContext', '*', 'cwd'),
)

# Fields of a Claude Desktop record whose WHOLE value is a path.
DESKTOP_PATH_FIELDS = (
    ('cwd',),
    ('originCwd',),
    ('gitAnchorsFolderRealpath',),
    ('worktreePath',),
    ('folderPlace', 'cwd'),
    ('folderPlace', 'realPath'),
    ('folderPlace', 'origin', 'cwd'),
    ('folderPlace', 'origin', 'realPath'),
    ('shellFolders', '[]'),
    ('gitAnchors', '[]', 'gitRoot'),
    ('gitAnchors', '[]', 'commonDir'),
    ('gitAnchors', '[]', 'gitDir'),
    ('sessionPermissionUpdates', '[]', 'directories', '[]'),
    ('publishedArtifacts', '[]', 'sourcePath'),
    ('writtenBranches', '[]'),
    ('rewindEdges', '[]', 'cwd'),
)
# A content block with one of these types, or with a "signature", is signed by
# the API: its strings must stay byte for byte as they are.
SIGNED_BLOCK_TYPES = ('thinking', 'redacted_thinking')


class LineStats(object):
    """Counters of the rewrite. Never holds conversation text."""

    def __init__(self):
        self.lines = 0
        self.changed = 0
        self.raw = 0
        self.invalid = 0
        self.unmapped = Counter()

    def add(self, other):
        self.lines += other.lines
        self.changed += other.changed
        self.raw += other.raw
        self.invalid += other.invalid
        self.unmapped.update(other.unmapped)


def _visit(node, spec, i, fn, slots=None):
    """Apply fn to the string values a field spec points to. Returns the number changed.

    slots: a set that gets (id(container), key) of every place the spec points
    to, so that a later walk over all strings can leave these places alone.
    """
    key = spec[i]
    last = (i == len(spec) - 1)
    changed = 0
    if key == '[]':
        if not isinstance(node, list):
            return 0
        for j, item in enumerate(node):
            if last:
                if slots is not None:
                    slots.add((id(node), j))
                if isinstance(item, str):
                    new = fn(item)
                    if new is not None and new != item:
                        node[j] = new
                        changed += 1
            else:
                changed += _visit(item, spec, i + 1, fn, slots)
        return changed
    if not isinstance(node, dict):
        return 0
    if key == '*':
        keys = list(node.keys())
    else:
        keys = [key] if key in node else []
    for k in keys:
        item = node[k]
        if last:
            if slots is not None:
                slots.add((id(node), k))
            if isinstance(item, str):
                new = fn(item)
                if new is not None and new != item:
                    node[k] = new
                    changed += 1
        else:
            changed += _visit(item, spec, i + 1, fn, slots)
    return changed


def _is_signed(node):
    """A content block that the API signed (a thinking block)."""
    return isinstance(node, dict) and ('signature' in node or node.get('type') in SIGNED_BLOCK_TYPES)


def _walk_strings(node, fn, skip=None, keep_signed=False):
    """Apply fn to every string value anywhere (never to keys). Returns the number changed.

    skip: set of (id(container), key) places to leave alone (see _visit).
    keep_signed: do not go into a signed block (see _is_signed).
    """
    changed = 0
    if isinstance(node, dict):
        items = list(node.items())
    elif isinstance(node, list):
        items = list(enumerate(node))
    else:
        return 0
    for k, item in items:
        if isinstance(item, str):
            if skip and (id(node), k) in skip:
                continue
            new = fn(item)
            if new is not None and new != item:
                node[k] = new
                changed += 1
        elif isinstance(item, (dict, list)):
            if keep_signed and _is_signed(item):
                continue
            changed += _walk_strings(item, fn, skip, keep_signed)
    return changed


def apply_level(obj, mapper, level, unmapped=None):
    """Change the path values of one parsed line in place. Returns the number changed."""
    specs = LEVEL1_FIELDS if level <= 1 else LEVEL1_FIELDS + LEVEL2_FIELDS

    def field(value):
        if not value:
            return None
        new = mapper.map_whole(value)
        # only absolute paths are listed: a relative value (callback.js) has no root to map
        if new is None and unmapped is not None and looks_absolute(value):
            unmapped[path_root(value)] += 1
        return new

    # The fields that are known to hold one path are mapped as whole paths at
    # every level; they never depend on a guess about what a value is.
    slots = set() if level >= 3 else None
    changed = 0
    for spec in specs:
        changed += _visit(obj, spec, 0, field, slots)
    if level >= 3:
        # every other string, except the text of signed thinking blocks: their
        # signature covers the text, and a changed block is not accepted back
        changed += _walk_strings(obj, mapper.map_any, slots, True)
    return changed


_WS = re.compile(r'[ \t\n\r]*')


def top_level_string_spans(text, key):
    """Where the string values of a top-level key sit in the raw JSON text.

    Returns a list of (start, end, value); start/end cover the quoted text.
    Returns None when the text cannot be walked.
    """
    dec = json.JSONDecoder()
    spans = []
    try:
        i = _WS.match(text, 0).end()
        if text[i:i + 1] != '{':
            return None
        i = _WS.match(text, i + 1).end()
        if text[i:i + 1] == '}':
            return spans
        while True:
            i = _WS.match(text, i).end()
            if text[i:i + 1] != '"':
                return None
            name, i = dec.raw_decode(text, i)
            i = _WS.match(text, i).end()
            if text[i:i + 1] != ':':
                return None
            i = _WS.match(text, i + 1).end()
            start = i
            value, i = dec.raw_decode(text, i)
            if name == key and isinstance(value, str):
                spans.append((start, i, value))
            i = _WS.match(text, i).end()
            if text[i:i + 1] == ',':
                i += 1
                continue
            if text[i:i + 1] == '}':
                return spans
            return None
    except (ValueError, IndexError, RecursionError):
        return None


def raw_replace_cwd(text, mapper):
    """Change only the top-level cwd of a line, by a text replace of its JSON-escaped value.

    Every other byte of the line stays as it was. Returns the new text (the same
    text when there is nothing to change).
    """
    spans = top_level_string_spans(text, 'cwd')
    if not spans:
        return text
    for start, end, value in reversed(spans):
        new = mapper.map_whole(value)
        if new is None or new == value:
            continue
        # a line written with \uXXXX escapes (ASCII only) gets its new value in the same way
        ascii_only = all(ord(ch) < 128 for ch in text[start:end])
        text = text[:start] + json.dumps(new, ensure_ascii=ascii_only) + text[end:]
    return text


def rewrite_raw_line(raw, mapper, level, stats, first=False):
    """One line of a .jsonl as bytes (with its line ending) -> the line to write."""
    if raw.endswith(b'\r\n'):
        body, eol = raw[:-2], b'\r\n'
    elif raw.endswith(b'\n'):
        body, eol = raw[:-1], b'\n'
    else:
        body, eol = raw, b''
    bom = b''
    if first and body.startswith(b'\xef\xbb\xbf'):
        bom, body = body[:3], body[3:]
    if not body.strip():
        return raw
    stats.lines += 1
    try:
        text = body.decode('utf-8')
        obj = json.loads(text)
    except (UnicodeDecodeError, ValueError, RecursionError):
        stats.invalid += 1
        return raw
    if not isinstance(obj, dict):
        return raw
    try:
        changed = apply_level(obj, mapper, level, stats.unmapped)
    except RecursionError:
        return raw
    if not changed:
        return raw
    # Guard: only a line that comes out of the parser exactly as it went in is written back by the serialiser.
    new_bytes = None
    try:
        if compact_json(json.loads(text)) == text:
            new_bytes = compact_json(obj).encode('utf-8')
    except (ValueError, UnicodeEncodeError, RecursionError):
        new_bytes = None
    if new_bytes is not None:
        stats.changed += 1
        return bom + new_bytes + eol
    stats.raw += 1
    try:
        return bom + raw_replace_cwd(text, mapper).encode('utf-8') + eol
    except UnicodeEncodeError:
        return raw


def rewrite_jsonl(src, out, mapper, level, stats):
    """Rewrite a transcript line by line. out may be None (count and hash only).

    Returns the SHA-256 of what was (or would be) written.
    """
    h = hashlib.sha256()
    first = True
    with open(src, 'rb') as f:
        for raw in f:
            new = rewrite_raw_line(raw, mapper, level, stats, first)
            first = False
            h.update(new)
            if out is not None:
                out.write(new)
    return h.hexdigest()


# Permissions, tools, servers and the account of the other computer do not come with a conversation (the same rule
# as New-SynDesktopRecord in app/lib/transfer.ps1): here Claude asks again.
DESKTOP_DROP_FIELDS = ('chromePermissionMode', 'alwaysAllowedReasons', 'bypassChosenInApp', 'autoChosenInApp',
                       'autoModeServerFallbackPrompt', 'enabledMcpTools', 'remoteMcpServersConfig',
                       'connectorKeyHolders', 'emailAddress', 'sshConfig')
# ... and a field of a later Claude Desktop whose name says the same.
DESKTOP_DROP_RX = re.compile(r'permission|bypass|alwaysAllow|mcp|connector|e-?mail|sshConfig|^auto(Chosen|Mode)', re.IGNORECASE)


def convert_desktop_record(data, mapper):
    """One Desktop record (bytes) -> (bytes for this computer, number of paths changed).

    Every string that is a whole mapped path is mapped, "bridgeSessionIds"
    becomes [], the permissions go back to the default (DESKTOP_DROP_FIELDS),
    the result is one compact line. Raises ValueError on bad JSON.

    The known path fields (DESKTOP_PATH_FIELDS) are mapped as whole paths. Any
    other string is mapped only when it can be ONE path: text that starts with
    a path (a title, a report, a prompt) stays exactly as it is.
    """
    text = data.decode('utf-8-sig')
    body = text.rstrip('\r\n')
    tail = text[len(body):]
    obj = json.loads(body)
    slots = set()
    changed = 0
    for spec in DESKTOP_PATH_FIELDS:
        changed += _visit(obj, spec, 0, mapper.map_whole, slots)
    changed += _walk_strings(obj, mapper.map_path_value, slots)
    if isinstance(obj, dict) and 'bridgeSessionIds' in obj:
        obj['bridgeSessionIds'] = []
    if isinstance(obj, dict):
        for name in [k for k in obj if k in DESKTOP_DROP_FIELDS or DESKTOP_DROP_RX.search(k)]:
            if name not in ('permissionMode', 'sessionPermissionUpdates'):
                del obj[name]
        if 'permissionMode' in obj:
            obj['permissionMode'] = 'default'
        if 'sessionPermissionUpdates' in obj:
            obj['sessionPermissionUpdates'] = []
    return compact_json_bytes(obj) + tail.encode('utf-8'), changed


# ---------------------------------------------------------------------------
# Package: open, check
# ---------------------------------------------------------------------------

def windows_7z_places(env=None):
    """Where 7-Zip is usually installed on Windows (7z.exe), in order, without repeats."""
    env = os.environ if env is None else env
    places = []
    for var, sub in WINDOWS_7Z_DIRS:
        base = env.get(var)
        if base:
            places.append(ntpath.join(base, sub, '7z.exe'))
    places.append(WINDOWS_7Z_DEFAULT)
    out = []
    for p in places:
        if p.lower() not in [o.lower() for o in out]:
            out.append(p)
    return out


def posix_7z_places():
    """Where Homebrew puts 7-Zip (Apple silicon, then Intel), in order: 7zz, then 7z, then 7za."""
    return [posixpath.join(folder, name) for name in EXTRACTORS for folder in POSIX_7Z_DIRS]


def extractor_places():
    """Everything find_extractor looks at, for the message when nothing was found."""
    places = list(EXTRACTORS)
    if os.name == 'nt':
        places += windows_7z_places()
    elif os.name == 'posix':
        places += posix_7z_places()
    return places


def find_extractor():
    """7zz, 7z or 7za on PATH (on Windows shutil.which also finds 7z.exe). Then, on Windows, the 7-Zip
    folder; on a Mac or Linux, the Homebrew folders (only an existing file that may be run)."""
    for name in EXTRACTORS:
        found = shutil.which(name)
        if found:
            return found
    if os.name == 'nt':
        for place in windows_7z_places():
            if os.path.isfile(place):
                return place
    elif os.name == 'posix':
        for place in posix_7z_places():
            if os.path.isfile(place) and os.access(place, os.X_OK):
                return place
    return None


def _stdin_tty_fd():
    """The file number of stdin when it is a terminal on a POSIX system, else None."""
    if os.name != 'posix' or termios is None:
        return None
    stream = sys.stdin
    try:
        if stream is None or not stream.isatty():
            return None
        return stream.fileno()
    except (AttributeError, ValueError, OSError):
        return None


@contextlib.contextmanager
def echo_off():
    """Turn the echo of the terminal off while the block runs and ALWAYS turn it back on.

    7zz on macOS over "ssh -t" could not turn the echo off by itself: the typed
    password showed on the screen. Python never reads the password here; it only
    tells the terminal not to show what is typed. Gives True when the echo was
    turned off. On Windows, or when stdin is not a terminal, it changes nothing.
    """
    fd = _stdin_tty_fd()
    saved = None
    quiet = None
    if fd is not None:
        try:
            saved = termios.tcgetattr(fd)    # read only: nothing is changed yet
            quiet = list(saved)
            quiet[3] = quiet[3] & ~termios.ECHO
        except (termios.error, OSError, ValueError, TypeError, IndexError):
            saved = None
    is_quiet = False
    # The echo is turned off INSIDE the try, so that a Ctrl+C (or a mapped SIGTERM/SIGHUP) that
    # lands right after the terminal went quiet still reaches the finally that turns it back on.
    try:
        if saved is not None:
            try:
                termios.tcsetattr(fd, termios.TCSAFLUSH, quiet)
                is_quiet = True
            except (termios.error, OSError, ValueError, TypeError):
                is_quiet = False                       # fail open: 7-Zip still runs
        yield is_quiet
    finally:
        if saved is not None:
            _restore_echo(fd, saved)


ECHO_RESTORE_FAILED = 'The terminal may not show what you type. Type: stty echo  and press Enter.'


def _restore_echo(fd, saved):
    """Put the saved terminal settings back. TCSANOW: no wait for output to drain, so a signal
    cannot break the call half way; it is tried again when it fails. A Ctrl+C during the restore
    waits until the restore is done. When every try fails, the person is told how to fix it."""
    interrupted = None
    restored = False
    for _attempt in range(3):
        try:
            termios.tcsetattr(fd, termios.TCSANOW, saved)
            restored = True
            break
        except KeyboardInterrupt as exc:              # Ctrl+C or a mapped signal: finish first
            interrupted = exc
        except (termios.error, OSError, ValueError, TypeError):
            pass
    if not restored:
        try:
            sys.stderr.write('\n' + ECHO_RESTORE_FAILED + '\n')
            sys.stderr.flush()
        except (OSError, ValueError, AttributeError):
            pass
    if interrupted is not None:
        raise interrupted


def run_extractor(tool, archive, out_dir):
    """Extract with 7-Zip. No password option: 7-Zip asks the person on the console.

    On a terminal of a Mac or Linux the echo is off while 7-Zip runs (see echo_off)."""
    with echo_off() as quiet:
        if quiet:
            info(ECHO_OFF_NOTE)
        try:
            return subprocess.call([tool, 'x', '-o' + out_dir, os.path.abspath(archive)])
        finally:
            if quiet:
                sys.stderr.write('\n')     # the Enter of the password was not shown
                sys.stderr.flush()


def locate_manifest_dir(folder):
    """The folder that holds manifest.json: the folder itself or its only sub folder."""
    if os.path.isfile(os.path.join(folder, 'manifest.json')):
        return folder
    try:
        subs = [n for n in sorted(os.listdir(folder))
                if n not in IGNORED_NAMES and os.path.isdir(os.path.join(folder, n))]
    except OSError:
        return None
    if len(subs) == 1 and os.path.isfile(os.path.join(folder, subs[0], 'manifest.json')):
        return os.path.join(folder, subs[0])
    return None


def load_manifest(pkg_dir):
    path = os.path.join(pkg_dir, 'manifest.json')
    try:
        with open(path, 'rb') as f:
            data = f.read()
        return json.loads(data.decode('utf-8-sig'))
    except (OSError, ValueError) as exc:
        raise PackageError('manifest.json cannot be read: %s' % exc.__class__.__name__)


def _safe_component(name):
    return (isinstance(name, str) and name not in ('', '.', '..')
            and '/' not in name and '\\' not in name and '\x00' not in name)


def check_manifest_path(path):
    """Return the parts of a manifest path, or raise ValueError with the reason."""
    if not isinstance(path, str) or not path:
        raise ValueError('empty path')
    if '\\' in path:
        raise ValueError('backslash in path')
    if '\x00' in path:
        raise ValueError('bad character in path')
    if path.startswith('/'):
        raise ValueError('absolute path')
    if re.match(r'^[A-Za-z]:', path):
        raise ValueError('path with a drive')
    parts = path.split('/')
    for p in parts:
        if p == '..':
            raise ValueError('path with ".."')
        if p in ('', '.'):
            raise ValueError('path with an empty part')
    top = parts[0]
    if top == 'projects':
        if len(parts) < 3:
            raise ValueError('projects/ path is too short')
    elif top == 'desktop':
        if len(parts) != 4:
            raise ValueError('desktop/ path must be desktop/<account>/<org>/<file>')
        if not (parts[3].startswith('local_') and parts[3].lower().endswith('.json')):
            raise ValueError('desktop/ file is not a local_<id>.json record')
    elif top == 'env':
        if len(parts) < 3:
            raise ValueError('env/ path is too short')
        # these files are placed inside a project folder: only what the contract allows
        last = parts[-1].lower()
        if not (last == '.env' or last.startswith('.env.')):
            raise ValueError('env/ file is not named .env or .env.<something>')
        if any(p.lower() == '.git' for p in parts[2:]):
            raise ValueError('env/ path goes into a .git folder')
    else:
        raise ValueError('path is outside projects/, desktop/ and env/')
    return parts


def normalize_manifest(manifest):
    """Accept the two shapes that Windows PowerShell 5.1 can give a list.

    Its JSON writer can write a list of one item as the item itself, and an
    empty list as null. Nothing else is repaired here.
    """
    for key in ('projects', 'pathMap', 'files'):
        if isinstance(manifest.get(key), dict):
            manifest[key] = [manifest[key]]
    if isinstance(manifest.get('warnings'), str):
        manifest['warnings'] = [manifest['warnings']]
    if isinstance(manifest.get('projects'), list):
        for p in manifest['projects']:
            if not isinstance(p, dict):
                continue
            for key in ('historyFolders', 'env'):
                value = p.get(key)
                if value is None:
                    p[key] = []
                elif isinstance(value, (dict, str)):
                    p[key] = [value]


def check_package(pkg_dir, manifest):
    """Check the manifest and every file. Raises PackageError; writes nothing.

    Returns the list of (entry, parts, source file).
    """
    problems = []

    def bad(message):
        if len(problems) < 40:
            problems.append(message)

    if not isinstance(manifest, dict):
        raise PackageError('manifest.json is not a JSON object')
    normalize_manifest(manifest)
    if manifest.get('format') != FORMAT_NAME:
        bad('format is not "%s"' % FORMAT_NAME)
    version = manifest.get('version')
    if isinstance(version, bool) or version != FORMAT_VERSION:
        bad('version is not %d (this importer reads version %d only)' % (FORMAT_VERSION, FORMAT_VERSION))
    for key, kind in (('source', dict), ('target', dict), ('projects', list), ('pathMap', list), ('files', list)):
        if not isinstance(manifest.get(key), kind):
            bad('"%s" is missing or has the wrong type' % key)
    if problems:
        raise PackageError(problems)

    names = set()
    for p in manifest['projects']:
        if not isinstance(p, dict) or not _safe_component(p.get('name')):
            bad('a project has no usable "name"')
            continue
        if p['name'].lower() in names:
            bad('project "%s" is listed twice' % p['name'])
        names.add(p['name'].lower())
        if p.get('targetName') is not None and not _safe_component(p.get('targetName')):
            bad('project "%s": targetName is not one folder name' % p['name'])
        if not isinstance(p.get('historyFolders', []), list):
            bad('project "%s": historyFolders is not a list' % p['name'])
            continue
        for hf in p.get('historyFolders', []):
            if not isinstance(hf, dict) or not _safe_component(hf.get('name')):
                bad('project "%s": a history folder has no usable "name"' % p['name'])
    for row in manifest['pathMap']:
        if not isinstance(row, dict) or not isinstance(row.get('from'), str) or not isinstance(row.get('to'), str):
            bad('a pathMap row has no "from" / "to"')

    root_real = os.path.normcase(os.path.realpath(pkg_dir))
    listed = {}
    checked = []
    for entry in manifest['files']:
        if not isinstance(entry, dict):
            bad('an entry of "files" is not an object')
            continue
        path = entry.get('path')
        try:
            parts = check_manifest_path(path)
        except ValueError as exc:
            bad('%s: %r' % (exc, path))
            continue
        norm = unicodedata.normalize('NFC', path)
        if norm in listed:
            bad('listed twice: %s' % path)
            continue
        listed[norm] = entry
        size = entry.get('bytes')
        digest = entry.get('sha256')
        if isinstance(size, bool) or not isinstance(size, int) or size < 0:
            bad('no size for: %s' % path)
            continue
        if not isinstance(digest, str) or not re.match(r'^[0-9a-f]{64}$', digest):
            bad('no SHA-256 (64 lower case hex) for: %s' % path)
            continue
        src = os.path.join(pkg_dir, *parts)
        if os.path.islink(src):
            bad('is a symbolic link: %s' % path)
            continue
        real = os.path.normcase(os.path.realpath(src))
        if not (real + os.sep).startswith(root_real + os.sep) or real == root_real:
            bad('leaves the package: %s' % path)
            continue
        if not os.path.isfile(src):
            bad('missing file: %s' % path)
            continue
        checked.append((entry, parts, src))
    if problems:
        raise PackageError(problems)

    # nothing in the package that the manifest does not list
    for base, dirs, files in os.walk(pkg_dir):
        for d in list(dirs):
            if os.path.islink(os.path.join(base, d)):
                bad('symbolic link in the package: %s' % os.path.relpath(os.path.join(base, d), pkg_dir))
                dirs.remove(d)
        for name in files:
            rel = os.path.relpath(os.path.join(base, name), pkg_dir).replace(os.sep, '/')
            at_root = (os.path.abspath(base) == os.path.abspath(pkg_dir))
            if at_root and (name == 'manifest.json' or name.startswith(ROOT_MARKER_PREFIX)):
                continue
            if name in IGNORED_NAMES:
                continue
            if unicodedata.normalize('NFC', rel) not in listed:
                bad('file that the manifest does not list: %s' % rel)
    if problems:
        raise PackageError(problems)

    total = sum(e['bytes'] for e, _p, _s in checked)
    info('Checking %d files (%s): size and SHA-256 ...' % (len(checked), fmt_size(total)))
    for entry, _parts, src in checked:
        try:
            size = os.path.getsize(src)
        except OSError:
            bad('cannot read: %s' % entry['path'])
            continue
        if size != entry['bytes']:
            bad('wrong size (%d, the manifest says %d): %s' % (size, entry['bytes'], entry['path']))
            continue
        try:
            digest = sha256_file(src)
        except OSError:
            bad('cannot read: %s' % entry['path'])
            continue
        if digest != entry['sha256']:
            bad('wrong SHA-256: %s' % entry['path'])
    if problems:
        raise PackageError(problems)
    return checked


# ---------------------------------------------------------------------------
# Where things go on this computer
# ---------------------------------------------------------------------------

class Layout(object):
    """Home and project root of this computer, as folders and as path strings.

    "phys" values are folders of this file system (os.path). "logical" values
    are the strings written into the conversations, in the path style of the
    target (posixpath for a Mac). On a Mac both are the same.
    """

    def __init__(self, home, dev_root, home_logical, dev_root_logical, target_style, rebased):
        self.home = home
        self.dev_root = dev_root
        self.home_logical = home_logical
        self.dev_root_logical = dev_root_logical
        self.target_style = target_style
        self.tsep = '\\' if target_style == 'windows' else '/'
        self.rebased = rebased

    def join(self, base, *parts):
        if self.target_style == 'windows':
            return ntpath.join(base, *parts)
        return posixpath.join(base, *parts)

    def phys(self, logical):
        """The folder of this file system that a logical path names."""
        pairs = sorted(((self.dev_root_logical, self.dev_root), (self.home_logical, self.home)),
                       key=lambda p: -len(p[0]))
        for lg, ph in pairs:
            if not lg:
                continue
            if logical == lg:
                return ph
            head = lg if lg.endswith(self.tsep) else lg + self.tsep
            if logical.startswith(head):
                rest = [p for p in logical[len(head):].split(self.tsep) if p]
                return os.path.join(ph, *rest) if rest else ph
        return logical.replace(self.tsep, os.sep)


def to_logical(path, tsep):
    return path if os.sep == tsep else path.replace(os.sep, tsep)


def resolve_layout(manifest, home_arg=None, dev_root_arg=None, real_home=None):
    """Work out home and project root. The receiver decides, the manifest only proposes."""
    target = manifest.get('target') or {}
    style = target.get('pathStyle') or 'posix'
    tsep = '\\' if style == 'windows' else '/'
    t_home = trim_sep(target.get('home') or '')
    t_root = trim_sep(target.get('root') or '')
    if real_home is None:
        real_home = os.path.expanduser('~')
    home = os.path.abspath(home_arg) if home_arg else real_home
    home_l = to_logical(home, tsep)
    rebased = bool(home_arg) or not path_equal(home_l, t_home, style)
    if dev_root_arg:
        dev = os.path.abspath(dev_root_arg)
        dev_l = to_logical(dev, tsep)
        return Layout(home, dev, home_l, dev_l, style, rebased)
    below = path_rest(t_root, t_home, tsep, style) if t_home else None
    if home_arg and below is None:
        # a test home must never lead to the project folders of this computer
        raise ArgsError('--home is given without --dev-root, and the project root of the package (%s) is not '
                        'inside its home (%s). Give --dev-root DIR too.' % (t_root or '?', t_home or '?'))
    if rebased and below is not None:
        dev_l = join_rest(home_l, below)
    else:
        dev_l = t_root
    if not dev_l:
        raise ArgsError('the manifest has no target root: give --dev-root DIR')
    rest = path_rest(dev_l, home_l, tsep, style)
    if rest == '':
        dev = home
    elif rest is not None:
        dev = os.path.join(home, *[p for p in rest.split(tsep) if p])
    else:
        dev = dev_l.replace(tsep, os.sep)
    return Layout(home, dev, home_l, dev_l, style, rebased)


class HistoryFolder(object):
    def __init__(self, project, entry):
        self.project = project
        self.name = entry['name']
        self.cwd = entry.get('cwd') if isinstance(entry.get('cwd'), str) else ''
        self.sessions = entry.get('sessions') if isinstance(entry.get('sessions'), int) else 0
        low = self.cwd.replace('\\', '/').lower()
        self.worktree = bool(entry.get('worktree')) or ('/.claude/worktrees/' in low)
        self.target_cwd = ''
        self.new_name = ''
        self.guessed = False


class Project(object):
    def __init__(self, entry):
        self.name = entry['name']
        self.source_path = entry.get('path') if isinstance(entry.get('path'), str) else ''
        self.origin = entry.get('origin') if isinstance(entry.get('origin'), str) else ''
        self.manifest_target_name = entry.get('targetName') or ''
        self.target_name = self.manifest_target_name or self.name
        self.target_logical = ''
        self.target_phys = ''
        self.folders = [HistoryFolder(self, hf) for hf in entry.get('historyFolders', [])]
        self.selected = True
        # filled by the run
        self.exists = False
        self.is_git = False
        self.local_origin = ''
        self.origin_match = '-'
        self.conversations = 0
        self.bytes = 0
        self.files = Counter()
        self.lines = LineStats()
        self.env = Counter()
        self.env_total = 0
        self.desktop_total = 0


class Plan(object):
    """A plain record. build_plan and prepare_desktop fill it."""


def build_plan(manifest, layout, name_map=None, only=None):
    """Projects, history folders and the path map of THIS computer."""
    source = manifest.get('source') or {}
    sstyle = source.get('pathStyle') or 'windows'
    tstyle = layout.target_style
    ssep = '\\' if sstyle == 'windows' else '/'
    # macOS ignores case, and the exporter of a Mac grouped the paths without case: so does this map
    fold = str(source.get('os') or '').lower() == 'macos'
    target = manifest.get('target') or {}
    t_home = trim_sep(target.get('home') or '')
    t_root = trim_sep(target.get('root') or '')
    name_map = dict((k.lower(), v) for k, v in (name_map or {}).items())
    only = [n.lower() for n in (only or [])]

    projects = [Project(p) for p in manifest['projects']]
    known = set(p.name.lower() for p in projects)
    for name in name_map:
        if name not in known:
            raise ArgsError('--map: the package has no project named "%s"' % name)
    spelling_notes = []
    stored = {}
    if tstyle == 'posix':
        # APFS keeps the spelling a folder was created with and finds it in any form of a letter (composed or
        # decomposed). Claude Code makes the history folder name from the spelling that the system returns, so a
        # project folder that exists already is named as the disk spells it. Read only: a listing.
        try:
            for entry in os.listdir(layout.dev_root):
                stored.setdefault(unicodedata.normalize('NFC', entry), []).append(entry)
        except OSError:
            stored = {}
    for p in projects:
        if p.name.lower() in name_map:
            p.target_name = name_map[p.name.lower()]
        same = stored.get(unicodedata.normalize('NFC', p.target_name), [])
        if same and p.target_name not in same and len(same) == 1:
            spelling_notes.append('Project %s: the folder %s is spelled on this disk with other letter forms than in '
                                  'the package. The disk spelling is used, because Claude Code makes the history '
                                  'folder name from it.' % (p.name, os.path.join(layout.dev_root, same[0])))
            p.target_name = same[0]
        p.target_logical = layout.join(layout.dev_root_logical, p.target_name)
        p.target_phys = os.path.join(layout.dev_root, p.target_name)
    # Two projects in one folder would mix their conversations and put the .env
    # of one project into the checkout of the other. Compared without case (the
    # usual file systems of macOS and Windows), for all projects, also the ones
    # that --only leaves out.
    taken = {}
    for p in projects:
        key = unicodedata.normalize('NFC', p.target_logical).casefold()
        other = taken.get(key)
        if other is not None:
            raise ArgsError('projects "%s" and "%s" would both go to the folder %s. '
                            'Give one of them another name with --map NAME=TARGETNAME.'
                            % (other.name, p.name, p.target_logical))
        taken[key] = p
    if only:
        for n in only:
            if not any(n in (p.name.lower(), p.target_name.lower(), p.manifest_target_name.lower()) for p in projects):
                raise ArgsError('--only: the package has no project named "%s"' % n)
        for p in projects:
            p.selected = any(n in (p.name.lower(), p.target_name.lower(), p.manifest_target_name.lower()) for n in only)

    rows = [{'from': p.source_path, 'to': p.target_logical} for p in projects if p.source_path]
    project_mapper = PathMapper(rows, sstyle, tstyle, fold)
    projects_root = (source.get('projectsRoot') or '').rstrip('/\\')
    new_projects_root = layout.join(layout.home_logical, '.claude', 'projects')
    warnings = list(spelling_notes)
    for p in projects:
        for hf in p.folders:
            hf.target_cwd = project_mapper.map_whole(hf.cwd) or ''
            if hf.target_cwd:
                hf.new_name = enc_path(hf.target_cwd)
            else:
                # no cwd known: new project folder name + the rest of the old name
                hf.guessed = True
                old_prefix = enc_path(p.source_path) if p.source_path else ''
                if old_prefix and hf.name.lower().startswith(old_prefix.lower()):
                    rest = hf.name[len(old_prefix):]
                else:
                    rest = '-' + hf.name
                hf.new_name = enc_path(p.target_logical) + rest
            if projects_root:
                rows.append({'from': projects_root + ssep + hf.name,
                             'to': layout.join(new_projects_root, hf.new_name)})
    mine = PathMapper(rows, sstyle, tstyle, fold)
    have = set(mine.key(f) for f, _t in mine.rows)
    for row in manifest['pathMap']:
        if mine.key(row['from']) in have:
            continue
        to = trim_sep(row['to'])
        # the manifest proposes, this computer decides: move the row under the real root / home
        in_root = path_rest(to, t_root, layout.tsep, tstyle)
        in_home = path_rest(to, t_home, layout.tsep, tstyle)
        if in_root is not None:
            to = join_rest(layout.dev_root_logical, in_root)
        elif in_home is not None:
            to = join_rest(layout.home_logical, in_home)
        rows.append({'from': row['from'], 'to': to})

    seen = {}
    for p in projects:
        for hf in p.folders:
            other = seen.get(hf.new_name.lower())
            if other is not None and other is not hf:
                warnings.append('History folders "%s" and "%s" both go to "%s".' % (other.name, hf.name, hf.new_name))
            seen[hf.new_name.lower()] = hf

    plan = Plan()
    plan.projects = projects
    plan.mapper = PathMapper(rows, sstyle, tstyle, fold)
    plan.source_style = sstyle
    plan.warnings = warnings
    plan.projects_dir = os.path.join(layout.home, '.claude', 'projects')
    plan.by_folder = {}
    for p in projects:
        for hf in p.folders:
            plan.by_folder[hf.name] = hf
            plan.by_folder.setdefault(hf.name.lower(), hf)
    plan.by_name = dict((p.name.lower(), p) for p in projects)
    return plan


# ---------------------------------------------------------------------------
# Writing (never over an existing file)
# ---------------------------------------------------------------------------

def commit_new_file(tmp, dest):
    """Give tmp its final name. Never replaces an existing file. Returns True when placed."""
    try:
        os.link(tmp, dest)
    except FileExistsError:
        os.unlink(tmp)
        return False
    except OSError:
        if os.path.lexists(dest):
            os.unlink(tmp)
            return False
        # no hard links on this file system: the name was free a moment ago, take it
        try:
            os.rename(tmp, dest)
        except FileExistsError:
            os.unlink(tmp)
            return False
        return True
    os.unlink(tmp)
    return True


def write_new_file(dest, producer, mode=None, mtime=None):
    """Write a file that does not exist yet. producer(out) writes the bytes.

    The bytes go to a temp file in the same folder, which then gets the final
    name with a call that fails when the name is taken. Returns True when placed.
    """
    folder = os.path.dirname(dest)
    os.makedirs(folder, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix='.synedria-', suffix='.tmp', dir=folder)
    try:
        with os.fdopen(fd, 'wb') as out:
            producer(out)
        # Windows has no owner-only mode bits (the folder's access list applies):
        # chmod is not tried there, and a failed chmod elsewhere is not an error.
        if mode is not None and os.name != 'nt':
            try:
                os.chmod(tmp, mode)
            except OSError:
                pass
        if mtime is not None:
            try:
                os.utime(tmp, (mtime, mtime))
            except OSError:
                pass
        return commit_new_file(tmp, dest)
    except BaseException:
        try:
            if os.path.lexists(tmp):
                os.unlink(tmp)
        except OSError:
            pass
        raise


def existing_status(dest, digest):
    """An existing destination is never touched: say if it equals what would be written."""
    try:
        if os.path.isfile(dest) and not os.path.islink(dest) and sha256_file(dest) == digest:
            return 'same'
    except OSError:
        pass
    return 'different'


# ---------------------------------------------------------------------------
# Backup
# ---------------------------------------------------------------------------

def is_secret_name(name):
    """Files that are never opened or copied: the credentials, and ~/.claude.json in any copy.

    Claude Code keeps copies of ~/.claude.json inside ~/.claude
    (backups/.claude.json.backup.<time>): same contents, same rule.
    """
    low = name.lower()
    return low == '.credentials.json' or low.startswith('.claude.json')


def _copy_tree_no_secrets(src, dst, counts):
    os.makedirs(dst, exist_ok=True)
    with os.scandir(src) as it:
        entries = sorted(it, key=lambda e: e.name)
    for e in entries:
        target = os.path.join(dst, e.name)
        if e.is_symlink():
            # never follow a link: keep it as a link when the system allows it
            try:
                os.symlink(os.readlink(e.path), target)
                counts['links'] += 1
            except (OSError, NotImplementedError):
                counts['links_skipped'] += 1
            continue
        if e.is_dir(follow_symlinks=False):
            _copy_tree_no_secrets(e.path, target, counts)
            continue
        if not e.is_file(follow_symlinks=False):
            continue
        if is_secret_name(e.name):
            counts['secrets_left_out'] += 1
            continue
        try:
            shutil.copy2(e.path, target, follow_symlinks=False)
            counts['files'] += 1
        except FileNotFoundError:
            counts['vanished'] += 1


def make_backup(home, mode, now=None):
    """Copy <home>/.claude (or only its projects) to <home>/synedria-backups/claude-<time>/.

    Returns (folder or None, counts). Raises BackupError.
    """
    counts = Counter()
    if mode == 'none':
        return None, counts
    src = os.path.join(home, '.claude')
    if mode == 'projects':
        src = os.path.join(src, 'projects')
    if not os.path.isdir(src):
        return None, counts
    dest = new_backup_dir(home, now)
    try:
        _copy_tree_no_secrets(src, dest if mode == 'all' else os.path.join(dest, 'projects'), counts)
    except (OSError, shutil.Error) as exc:
        raise BackupError('backup to %s failed: %s' % (dest, exc))
    return dest, counts


def new_backup_dir(home, now=None):
    """Make a new, empty <home>/synedria-backups/claude-<time>[-n]/ and return it. Raises BackupError."""
    now = now or datetime.datetime.now()
    base = os.path.join(home, 'synedria-backups')
    name = 'claude-' + now.strftime('%Y%m%d-%H%M%S')
    dest = os.path.join(base, name)
    n = 1
    while os.path.lexists(dest):
        n += 1
        dest = os.path.join(base, '%s-%d' % (name, n))
    try:
        os.makedirs(dest, mode=0o700)
    except OSError as exc:
        raise BackupError('backup to %s failed: %s' % (dest, exc))
    return dest


def backup_desktop_org(org, backup_dir):
    """Copy one <account>/<org> folder of Claude Desktop to <backup_dir>/desktop/<account>/<org>.

    The same rules as the backup of .claude: no credentials, no .claude.json,
    links are not followed. Returns (folder, counts). Raises BackupError.
    """
    counts = Counter()
    account = os.path.basename(os.path.dirname(os.path.normpath(org)))
    dest = os.path.join(backup_dir, 'desktop', account, os.path.basename(os.path.normpath(org)))
    if os.path.lexists(dest):
        raise BackupError('backup of the Desktop folder: %s exists already' % dest)
    try:
        _copy_tree_no_secrets(org, dest, counts)
    except (OSError, shutil.Error) as exc:
        raise BackupError('backup of the Desktop folder %s to %s failed: %s' % (org, dest, exc))
    return dest, counts


# ---------------------------------------------------------------------------
# Claude Desktop (test on one project)
# ---------------------------------------------------------------------------

def home_owner_uid(home):
    """The user id that owns the home folder of this import (macOS and other POSIX systems), or None.

    The import may run as root (sudo) into the home of another user: the Claude app that matters is the
    one of the owner of that home. When the home cannot be looked at, the user who runs the script.
    """
    if not hasattr(os, 'getuid'):
        return None
    if home:
        try:
            return os.stat(home).st_uid
        except OSError:
            pass
    return os.getuid()


def claude_app_running(platform=None, uid=None):
    """True while the Claude app runs on this computer.

    macOS: pgrep -u <uid> -x Claude, where uid is the owner of the home that is imported into (default: the
    user who runs the import). Only the Claude of that user counts: on a shared Mac, such as a server, the
    Claude of another user neither blocks nor is confused with it. Windows: tasklist, image name claude.exe (the
    Desktop app; the command line Claude Code has the same name, so a Claude
    Code window that runs also counts: the safe side). Other systems: not checked.
    When the check itself fails on Windows, the answer is "running" (safe side).
    """
    platform = sys.platform if platform is None else platform
    if platform == 'darwin':
        try:
            if uid is None:
                uid = os.getuid()
            result = subprocess.run(['pgrep', '-u', str(uid), '-x', 'Claude'],
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            return False
        return result.returncode == 0
    if platform == 'win32':
        try:
            result = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq claude.exe', '/FO', 'CSV', '/NH'],
                                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            return True
        if result.returncode != 0:
            return True
        return b'"claude.exe"' in (result.stdout or b'').lower()
    return False


def desktop_candidates(home, target_style, env=None):
    """The claude-code-sessions folders where Claude Desktop can keep its records on the target system.

    env: the environment variables to use (LOCALAPPDATA, APPDATA on Windows),
    or None to derive everything from home (used when --home is given, so a
    test home never leads to the real data of this computer).
    """
    if target_style == 'windows':
        env = env or {}
        local = env.get('LOCALAPPDATA') or os.path.join(home, 'AppData', 'Local')
        roaming = env.get('APPDATA') or os.path.join(home, 'AppData', 'Roaming')
        found = sorted(glob.glob(os.path.join(glob.escape(os.path.join(local, 'Claude-Data')), 'claude_*',
                                              'claude-code-sessions')))
        found += sorted(glob.glob(os.path.join(glob.escape(os.path.join(local, 'Packages')), 'Claude_*',
                                               'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions')))
        found.append(os.path.join(roaming, 'Claude', 'claude-code-sessions'))
        return found
    base = os.path.join(home, 'Library', 'Application Support')
    found = [os.path.join(base, 'Claude', 'claude-code-sessions')]
    found += sorted(glob.glob(os.path.join(glob.escape(os.path.join(base, 'Claude-Data')), '*', 'claude-code-sessions')))
    return found


def find_desktop_orgs(home, desktop_dir=None, target_style='posix', env=None):
    """Return (folders searched, list of existing <account>/<org> folders)."""
    if desktop_dir:
        d = os.path.abspath(desktop_dir)
        inner = os.path.join(d, 'claude-code-sessions')
        candidates = [inner if os.path.isdir(inner) else d]
    else:
        candidates = desktop_candidates(home, target_style, env)
    pairs = []
    for c in candidates:
        if not os.path.isdir(c):
            continue
        for account in sorted(os.listdir(c)):
            a = os.path.join(c, account)
            if account.startswith('.') or not os.path.isdir(a):
                continue
            for org in sorted(os.listdir(a)):
                o = os.path.join(a, org)
                if org.startswith('.') or not os.path.isdir(o):
                    continue
                pairs.append(o)
    return candidates, pairs


# ---------------------------------------------------------------------------
# The run
# ---------------------------------------------------------------------------

MIN_CLEANUP_DAYS = 365


def cleanup_warning(home):
    """The same rule as move-to-server.py: None when cleanupPeriodDays of the receiving home is 365 or
    more, else the text of the warning. Read only; no other setting is looked at or printed."""
    days = what = None
    try:
        with open(os.path.join(home, '.claude', 'settings.json'), encoding='utf-8-sig') as f:
            data = json.load(f)
        value = data.get('cleanupPeriodDays') if isinstance(data, dict) else None
        if value is None:
            what = 'cleanupPeriodDays is not set on this computer (the default is 30 days)'
        elif isinstance(value, (int, float)) and not isinstance(value, bool):
            days = int(value)
        else:
            what = 'cleanupPeriodDays on this computer is not a number'
    except FileNotFoundError:
        what = 'There is no ~/.claude/settings.json on this computer (the default is 30 days)'
    except (OSError, ValueError, OverflowError):
        what = 'cleanupPeriodDays on this computer could not be read'
    if days is not None:
        if days >= MIN_CLEANUP_DAYS:
            return None
        what = 'cleanupPeriodDays on this computer is %d (less than %d days)' % (days, MIN_CLEANUP_DAYS)
    return ('%s. Claude Code deletes conversation files older than cleanupPeriodDays, and a moved conversation '
            'keeps its old file date. Copy ~/.claude/settings.json to a backup and add "cleanupPeriodDays": 3650. '
            'This script does not change it.' % what)


class Run(object):
    """Everything one run knows. Filled step by step, read by the report."""

    def __init__(self, args):
        self.args = args
        self.execute = bool(args.execute)
        self.level = args.level
        self.manifest = None
        self.layout = None
        self.plan = None
        self.package = args.package
        self.temp_dir = None
        self.backup_dir = None
        self.backup_counts = Counter()
        self.backup_note = ''
        self.conv = []
        self.env = []
        self.desktop = []
        self.different = []
        self.different_ids = []
        self.different_files = []       # (project name, path in the history folder)
        self.env_different = []         # (project name, path in the project folder)
        self.desk = None
        self.app_running = False
        self.notes = []


def sort_files(run, checked):
    """Give every file of the package its project. Raises PackageError."""
    plan = run.plan
    problems = []
    for entry, parts, src in checked:
        top = parts[0]
        if top == 'projects':
            hf = plan.by_folder.get(parts[1]) or plan.by_folder.get(parts[1].lower())
            if hf is None:
                problems.append('history folder that no project of the manifest lists: %s' % parts[1])
                continue
            run.conv.append((entry, src, hf, parts[2:]))
        elif top == 'env':
            project = plan.by_name.get(parts[1].lower())
            if project is None:
                problems.append('.env of a project that the manifest does not list: %s' % parts[1])
                continue
            run.env.append((entry, src, project, parts[2:]))
        else:
            name = entry.get('project')
            project = plan.by_name.get(name.lower()) if isinstance(name, str) else None
            run.desktop.append((entry, src, project, parts[3]))
    if problems:
        raise PackageError(sorted(set(problems))[:40])
    for entry, _src, hf, rel in run.conv:
        p = hf.project
        p.bytes += entry['bytes']
        if len(rel) == 1 and TRANSCRIPT_RX.match(rel[0]):
            p.conversations += 1
    for _entry, _src, project, _rel in run.env:
        project.env_total += 1
    for _entry, _src, project, _name in run.desktop:
        if project is not None:
            project.desktop_total += 1


def look_at_projects(run):
    for p in run.plan.projects:
        p.exists = os.path.isdir(p.target_phys)
        if not p.exists:
            continue
        p.is_git, p.local_origin = read_git_origin(p.target_phys)
        if p.is_git and p.origin and p.local_origin:
            p.origin_match = 'yes' if origins_equal(p.origin, p.local_origin) else 'no'


def _desktop_project(run, name, option):
    """The one project that NAME names (Windows name, target name, or the target name of the manifest)."""
    low = name.lower()
    matches = [p for p in run.plan.projects
               if low in (p.name.lower(), p.target_name.lower(), p.manifest_target_name.lower())]
    if not matches:
        raise ArgsError('%s: the package has no project named "%s"' % (option, name))
    if len(matches) > 1:
        raise ArgsError('%s: "%s" names more than one project: %s'
                        % (option, name, ', '.join(p.name for p in matches)))
    project = matches[0]
    if not project.selected:
        raise ArgsError('%s: project "%s" is left out by --only' % (option, project.name))
    return project


def prepare_desktop(run):
    """Decide which Desktop records this run imports, and where. Never creates account or org folders.

    --test-desktop [NAME]: one project (as in the first version).
    --desktop all: every project of this run (after --only).
    --desktop NAME[,NAME...]: these projects.
    """
    args = run.args
    test_name = getattr(args, 'test_desktop', None)
    spec = getattr(args, 'desktop', None)
    if test_name is not None and spec is not None:
        raise ArgsError('give --desktop or --test-desktop, not both')
    if test_name is None and spec is None:
        return
    desk = Plan()
    desk.test = test_name is not None
    desk.all = False
    if desk.test:
        projects = [_desktop_project(run, test_name, '--test-desktop')]
    else:
        value = spec.strip()
        if value.lower() == 'all':
            desk.all = True
            projects = [p for p in run.plan.projects if p.selected]
        else:
            names = [n.strip() for n in value.split(',')]
            if not value or any(not n for n in names):
                raise ArgsError('--desktop needs "all" or project names separated by commas, got "%s"' % spec)
            projects = []
            for n in names:
                p = _desktop_project(run, n, '--desktop')
                if p not in projects:
                    projects.append(p)
    desk.projects = projects
    desk.project = projects[0] if len(projects) == 1 else None
    desk.records = [(e, s, n, p) for e, s, p, n in run.desktop if p is not None and p in projects]
    desk.no_project = sum(1 for _e, _s, p, _n in run.desktop if p is None)
    env = None if args.home else os.environ
    desk.searched, desk.orgs = find_desktop_orgs(run.layout.home, args.desktop_dir, run.layout.target_style, env)
    desk.org = desk.orgs[0] if len(desk.orgs) == 1 else None
    desk.stop = ''
    desk.status = Counter()
    desk.by_project = dict((p.name, Counter()) for p in projects)
    desk.paths_changed = 0
    desk.backup_dir = None
    desk.backup_counts = Counter()
    desk.backup_note = ''
    if desk.org is None:
        if not desk.orgs:
            desk.stop = 'no <account>/<org> folder was found; start Claude Desktop once and sign in, then run again'
        else:
            desk.stop = 'more than one <account>/<org> folder was found; this script does not choose between them'
    run.desk = desk


def desktop_has_new(run):
    """Will the Desktop part of this run write at least one record?"""
    desk = run.desk
    if desk is None or desk.org is None or desk.stop:
        return False
    for _entry, _src, name, _project in desk.records:
        if not os.path.lexists(os.path.join(desk.org, name)):
            return True
    return False


def anything_to_write(run):
    """Cheap look ahead: will this run create at least one file?"""
    for _entry, _src, hf, rel in run.conv:
        if hf.project.selected and not os.path.lexists(os.path.join(run.plan.projects_dir, hf.new_name, *rel)):
            return True
    if not run.args.no_env:
        for _entry, _src, project, rel in run.env:
            if project.selected and not env_skip(run, project, os.path.join(project.target_phys, *rel)):
                return True
    return desktop_has_new(run)


def do_conversations(run):
    plan = run.plan
    todo = [item for item in run.conv if item[2].project.selected]
    if todo and not run.execute:
        info('Reading %d conversation files ...' % len(todo))
    elif todo:
        new = sum(1 for _e, _s, hf, rel in todo
                  if not os.path.lexists(os.path.join(plan.projects_dir, hf.new_name, *rel)))
        if new:
            info('Copying %d of %d conversation files (the others are here already) ...' % (new, len(todo))
                 if new < len(todo) else 'Copying %d conversation files ...' % new)
        else:
            info('Comparing %d conversation files: all of them are here already, none is copied ...' % len(todo))
    for entry, src, hf, rel in todo:
        project = hf.project
        dest = os.path.join(plan.projects_dir, hf.new_name, *rel)
        is_jsonl = rel[-1].lower().endswith('.jsonl')
        stats = LineStats()
        exists = os.path.lexists(dest)
        if exists or not run.execute:
            digest = rewrite_jsonl(src, None, plan.mapper, run.level, stats) if is_jsonl else entry['sha256']
            status = existing_status(dest, digest) if exists else 'new'
        else:
            try:
                mtime = os.path.getmtime(src)
            except OSError:
                mtime = None
            if is_jsonl:
                def producer(out, _src=src, _stats=stats):
                    rewrite_jsonl(_src, out, plan.mapper, run.level, _stats)
            else:
                def producer(out, _src=src):
                    with open(_src, 'rb') as f:
                        shutil.copyfileobj(f, out, BUF)
            placed = write_new_file(dest, producer, mode=0o600, mtime=mtime)
            status = 'new' if placed else 'different'
        project.files[status] += 1
        project.lines.add(stats)
        if status == 'different':
            run.different.append(run.layout.join(run.layout.home_logical, '.claude', 'projects', hf.new_name, *rel))
            run.different_files.append((project.name, list(rel)))
            if len(rel) == 1 and TRANSCRIPT_RX.match(rel[0]):
                # a conversation that this computer has already, with other content: it is NOT updated
                run.different_ids.append(rel[0][:-len('.jsonl')])


def stays_inside(folder, base):
    """True when folder, after every symbolic link and junction, is base or inside it."""
    try:
        f = os.path.normcase(os.path.realpath(folder))
        b = os.path.normcase(os.path.realpath(base))
    except (OSError, ValueError):
        return False
    return f == b or f.startswith(b.rstrip(os.sep) + os.sep)


def env_skip(run, project, dest):
    """Why a .env file is NOT placed at dest ('' = it is placed). Reads no .env."""
    if not project.exists:
        return 'no project folder'
    if project.origin_match == 'no' and not getattr(run.args, 'env_other_origin', False):
        # the secrets of one repository never go into the checkout of another one
        return 'other git origin'
    if not stays_inside(os.path.dirname(dest), project.target_phys):
        # a folder of the checkout is a link (or junction) that leads out of the project
        return 'link'
    if os.path.lexists(dest):
        return 'exists'
    return ''


def same_file(path, digest):
    """True when the file has this SHA-256. A file that cannot be read counts as different."""
    h = hashlib.sha256()
    try:
        with open(path, 'rb') as f:
            for block in iter(lambda: f.read(BUF), b''):
                h.update(block)
    except OSError:
        return False
    return h.hexdigest() == str(digest).lower()


def do_env(run):
    """Place the .env files. Never prints or logs what is inside them."""
    if run.args.no_env:
        return
    for entry, src, project, rel in run.env:
        if not project.selected:
            continue
        dest = os.path.join(project.target_phys, *rel)
        why = env_skip(run, project, dest)
        if why:
            project.env[why] += 1
            if why == 'exists' and not same_file(dest, entry['sha256']):
                # left alone; only the fact "other content" is reported, never what is inside
                project.env['exists different'] += 1
                run.env_different.append((project.name, list(rel)))
            continue
        if not run.execute:
            project.env['placed'] += 1
            continue

        def producer(out, _src=src):
            with open(_src, 'rb') as f:
                shutil.copyfileobj(f, out, BUF)
        placed = write_new_file(dest, producer, mode=0o600)
        project.env['placed' if placed else 'exists'] += 1


def check_app(run):
    """The Desktop part stops while the Claude app runs (a dry run only says so). Before any backup."""
    desk = run.desk
    if desk is None or desk.stop:
        return
    check = claude_app_running
    try:
        takes_uid = 'uid' in inspect.signature(check).parameters
    except (TypeError, ValueError):
        takes_uid = False
    if takes_uid:
        # the owner of the home that is imported into (the import can run as root into another user's home)
        run.app_running = check(uid=home_owner_uid(run.layout.home))
    else:
        run.app_running = check()                      # a stand-in of a test
    if run.execute and run.app_running:
        desk.stop = APP_RUNNING


def backup_desktop(run):
    """Before the first write: copy the org folder into the backup folder of the run.

    Called by run_import after the backup of .claude and before any file is
    written. Raises BackupError (nothing is written then).
    """
    desk = run.desk
    if desk is None or desk.stop or not run.execute:
        return
    if not desktop_has_new(run):
        desk.backup_note = 'not made, no record is new'
        return
    if run.args.backup == 'none':
        desk.backup_note = 'not made (--backup none)'
        return
    # the backup folder of this run; a new one when .claude was not copied (no .claude yet, or nothing new there)
    base = run.backup_dir or new_backup_dir(run.layout.home)
    info('Backup of the Desktop folder %s ...' % desk.org)
    desk.backup_dir, desk.backup_counts = backup_desktop_org(desk.org, base)


def do_desktop(run):
    desk = run.desk
    if desk is None or desk.stop:
        return
    written = set()
    for entry, src, name, project in desk.records:
        dest = os.path.join(desk.org, name)
        try:
            with open(src, 'rb') as f:
                data, changed = convert_desktop_record(f.read(), run.plan.mapper)
        except (ValueError, UnicodeDecodeError, RecursionError):
            desk.status['invalid'] += 1
            desk.by_project[project.name]['invalid'] += 1
            continue
        desk.paths_changed += changed
        if os.path.lexists(dest):
            status = existing_status(dest, hashlib.sha256(data).hexdigest())
        elif not run.execute:
            # two records with one file name in the package: only the first one can be new
            status = 'different' if name.lower() in written else 'new'
        else:
            placed = write_new_file(dest, lambda out, _d=data: out.write(_d), mode=0o600)
            status = 'new' if placed else 'different'
        written.add(name.lower())
        desk.status[status] += 1
        desk.by_project[project.name][status] += 1


# ---------------------------------------------------------------------------
# Report (Markdown; the same text goes to stdout and to --report FILE)
# ---------------------------------------------------------------------------

def _row(cells):
    return '| ' + ' | '.join(str(c) for c in cells) + ' |'


def build_report(run):
    m = run.manifest
    plan = run.plan
    layout = run.layout
    source = m.get('source') or {}
    out = []
    add = out.append
    selected = [p for p in plan.projects if p.selected]
    skipped = [p for p in plan.projects if not p.selected]
    would = '' if run.execute else 'would be '

    add('# Synedria import report')
    add('')
    if run.execute:
        add('Mode: **EXECUTE**. Files were written. No existing file was changed or replaced.')
    else:
        add('Mode: **DRY RUN**. Nothing was written. Run again with --execute to do the work.')
    add('')
    add('- Package: `%s`' % run.package)
    add('- Made: %s on computer "%s" (%s) by %s' % (m.get('createdAt', '?'), source.get('computer', '?'),
                                                 source.get('os', '?'), m.get('tool', '?')))
    add('- From: `%s`' % source.get('root', '?'))
    add('- To: `%s` (home `%s`)' % (layout.dev_root_logical, layout.home_logical))
    add('- Conversations go to: `%s`' % layout.join(layout.home_logical, '.claude', 'projects'))
    add('- Rewrite level: %d' % run.level)
    if run.execute:
        if run.backup_dir:
            add('- Backup made before the first change: `%s` (%d files; left out, never opened: %d files '
                'named .credentials.json or .claude.json*)'
                % (run.backup_dir, run.backup_counts['files'], run.backup_counts['secrets_left_out']))
        else:
            add('- Backup: %s' % (run.backup_note or 'none'))
    if run.level >= 3:
        add('')
        add('WARNING: level 3 changes the text of the conversations (commands, outputs, answers). '
            'Old output then shows paths that did not exist at that time. '
            'Signed thinking blocks are left as they are: a changed one would not be accepted '
            'when the conversation is continued.')
    warning = cleanup_warning(layout.home)
    if warning:
        add('')
        add('WARNING: ' + warning)
    add('')

    add('## Projects')
    add('')
    add(_row(['Project', 'Target folder', 'Conversations', 'Size', 'Repo on this computer', 'Origin matches',
              'Files new / same / different', 'Lines changed / raw / invalid', '.env']))
    add(_row(['---'] * 9))
    tot = Counter()
    for p in selected:
        if run.args.no_env:
            env = 'not asked (--no-env)' if p.env_total else '-'
        elif p.env_total:
            bits = []
            if p.env['placed']:
                bits.append('%s%d' % ('placed ' if run.execute else 'to place ', p.env['placed']))
            if p.env['exists']:
                bits.append('skipped (exists) %d' % p.env['exists'])
            if p.env['no project folder']:
                bits.append('skipped (no project folder) %d' % p.env['no project folder'])
            if p.env['other git origin']:
                bits.append('skipped (other git origin) %d' % p.env['other git origin'])
            if p.env['link']:
                bits.append('skipped (folder is a link) %d' % p.env['link'])
            env = ', '.join(bits) or '-'
        else:
            env = '-'
        repo = 'no'
        if p.exists:
            repo = 'yes' if p.is_git else 'folder, not git'
        add(_row([
            p.name if p.name == p.target_name else '%s -> %s' % (p.name, p.target_name),
            '`%s`' % p.target_logical, p.conversations, fmt_size(p.bytes), repo, p.origin_match,
            '%d / %d / %d' % (p.files['new'], p.files['same'], p.files['different']),
            '%d / %d / %d' % (p.lines.changed, p.lines.raw, p.lines.invalid), env]))
        tot['conversations'] += p.conversations
        tot['bytes'] += p.bytes
        for k in ('new', 'same', 'different'):
            tot[k] += p.files[k]
        tot['changed'] += p.lines.changed
        tot['raw'] += p.lines.raw
        tot['invalid'] += p.lines.invalid
        tot['lines'] += p.lines.lines
        for k in ('placed', 'exists', 'no project folder'):
            tot['env ' + k] += p.env[k]
    add(_row(['**Total**', '', tot['conversations'], fmt_size(tot['bytes']), '', '',
              '%d / %d / %d' % (tot['new'], tot['same'], tot['different']),
              '%d / %d / %d' % (tot['changed'], tot['raw'], tot['invalid']),
              '%d / %d / %d' % (tot['env placed'], tot['env exists'], tot['env no project folder'])]))
    add('')
    add('Totals: %d projects, %d conversations, %s, %d lines read. Files %snew: %d, same: %d, different: %d. '
        '.env %s: %d, skipped (exists): %d, skipped (no project folder): %d.'
        % (len(selected), tot['conversations'], fmt_size(tot['bytes']), tot['lines'], would, tot['new'],
           tot['same'], tot['different'], 'placed' if run.execute else 'to place', tot['env placed'],
           tot['env exists'], tot['env no project folder']))
    add('')
    add('"new" = %swritten. "same" = already here with the same bytes. "different" = already here with '
        'other bytes, left alone.' % would)
    add('A project folder does not have to exist on this computer: the conversations are copied anyway. '
        'To continue such a conversation the folder must exist (clone the repository into the target folder).')
    add('')

    unmapped = Counter()
    for p in selected:
        unmapped.update(p.lines.unmapped)
    add('## Paths with no mapping')
    add('')
    if unmapped:
        add('These roots are in path fields of the conversations and have no row in the path map. They stay as they are.')
        add('')
        for root, n in sorted(unmapped.items(), key=lambda kv: (-kv[1], kv[0])):
            add('- `%s`: %d' % (root, n))
    else:
        add('None.')
    add('')

    add('## Worktree conversations whose folder does not exist here')
    add('')
    missing = [hf for p in selected for hf in p.folders
               if hf.worktree and hf.target_cwd and not os.path.isdir(layout.phys(hf.target_cwd))]
    if missing:
        add('They can be read. To continue one, create the worktree again or continue from the project folder.')
        add('')
        for hf in missing:
            add('- %s: `%s` (%d conversations)' % (hf.project.name, hf.target_cwd, hf.sessions))
    else:
        add('None.')
    add('')

    guessed = [hf for p in selected for hf in p.folders if hf.guessed]
    if guessed or plan.warnings or m.get('warnings'):
        add('## Warnings')
        add('')
        for hf in guessed:
            add('- History folder `%s` has no known cwd: its files go to `%s` (name computed from the old name).'
                % (hf.name, hf.new_name))
        for w in plan.warnings:
            add('- %s' % w)
        for w in (m.get('warnings') or []):
            if isinstance(w, str):
                add('- From the exporter: %s' % w)
        add('')

    if run.different:
        add('## Files that are already here with different content (left alone)')
        add('')
        for path in run.different[:100]:
            add('- `%s`' % path)
        if len(run.different) > 100:
            add('- ... and %d more' % (len(run.different) - 100))
        add('')

    desk = run.desk
    if desk is not None:
        add('## Claude Desktop records (%s)' % ('test on one project' if desk.test else
                                                 'all projects' if desk.all else 'chosen projects'))
        add('')
        if desk.project is not None and not desk.all:
            add('- Project: %s (%d records in the package)' % (desk.project.name, len(desk.records)))
        else:
            counts = Counter(p.name for _e, _s, _n, p in desk.records)
            add('- Projects: %s (%d records in the package)'
                % (', '.join('%s (%d)' % (p.name, counts[p.name]) for p in desk.projects) or 'none',
                   len(desk.records)))
        for folder in desk.searched:
            add('- Searched: `%s`' % folder)
        if desk.org:
            add('- Account and organisation folder used: `%s`' % desk.org)
        for o in (desk.orgs if not desk.org else []):
            add('- Found: `%s`' % o)
        if desk.stop:
            add('- STOPPED, no record was written: %s.' % desk.stop)
        else:
            add('- Records %snew: %d, same: %d, different (left alone): %d, not valid JSON: %d'
                % (would, desk.status['new'], desk.status['same'], desk.status['different'], desk.status['invalid']))
            if len(desk.projects) > 1:
                for p in desk.projects:
                    c = desk.by_project[p.name]
                    add('  - %s: new %d, same %d, different %d, not valid JSON %d'
                        % (p.name, c['new'], c['same'], c['different'], c['invalid']))
            add('- Path values changed inside the records: %d; bridgeSessionIds emptied.' % desk.paths_changed)
            if run.execute:
                if desk.backup_dir:
                    add('- Backup of the Desktop folder, made before the first record: `%s` (%d files)'
                        % (desk.backup_dir, desk.backup_counts['files']))
                else:
                    add('- Backup of the Desktop folder: %s' % (desk.backup_note or 'none'))
            if not run.execute and run.app_running:
                add('- The Claude app is running now: quit it before the run with --execute.')
        add('')

    add('## Not done')
    add('')
    if not run.execute:
        add('- DRY RUN: no file was written, no backup was made.')
    all_desktop = len(run.desktop)
    if desk is None:
        if all_desktop:
            add('- Claude Desktop records in the package: %d. None was imported, so the conversations do not show '
                'in the sidebar of the Desktop app. They are in the folder of Claude Code (claude --resume). '
                'Import them with --desktop all (Claude closed), or test one project with --test-desktop NAME.'
                % all_desktop)
    else:
        rest = all_desktop - len(desk.records)
        if rest and desk.test:
            add('- Claude Desktop records of the other projects: %d, not imported (test of one project only).' % rest)
        elif rest:
            add('- Claude Desktop records of the other projects: %d, not imported (not chosen, left out by --only, '
                'or of no project of the manifest: %d).' % (rest, desk.no_project))
        if desk.stop:
            add('- Claude Desktop records of %s: not imported (%s).'
                % (', '.join(p.name for p in desk.projects), desk.stop))
    if run.args.no_env:
        n = sum(p.env_total for p in selected)
        if n:
            add('- .env files in the package: %d, not placed (--no-env).' % n)
    else:
        for p in selected:
            if p.env['no project folder']:
                add('- %s: %d .env not placed, the folder `%s` does not exist. Clone the project, then run again.'
                    % (p.name, p.env['no project folder'], p.target_logical))
            if p.env['exists']:
                add('- %s: %d .env not placed, a file with that name is already there (not changed). With other '
                    'content than in the package: %d.' % (p.name, p.env['exists'], p.env['exists different']))
            if p.env['other git origin']:
                add('- %s: %d .env not placed, the folder `%s` is a checkout of another repository (%s, the package '
                    'says %s). Check the name with --map; when the folder is right, run again with '
                    '--env-other-origin.' % (p.name, p.env['other git origin'], p.target_logical,
                                             normalize_origin(p.local_origin), normalize_origin(p.origin)))
            if p.env['link']:
                add('- %s: %d .env not placed, a folder on the way is a link (or junction) that leads out of `%s`.'
                    % (p.name, p.env['link'], p.target_logical))
    if tot['different']:
        add('- %d files are already here with different content: left alone (list above).' % tot['different'])
    if tot['raw']:
        add('- %d lines did not come out of the JSON parser byte for byte: only their top-level cwd was changed.' % tot['raw'])
    if tot['invalid']:
        add('- %d lines are not valid JSON: copied as they are.' % tot['invalid'])
    no_folder = [p for p in selected if not p.exists and p.conversations]
    if no_folder:
        add('- Project folders that do not exist here: %s.' % ', '.join('`%s`' % p.target_logical for p in no_folder))
    wrong = [p for p in selected if p.origin_match == 'no']
    for p in wrong:
        add('- %s: the folder `%s` has another git origin (%s) than the package says (%s). Check the name with --map.'
            % (p.name, p.target_logical, normalize_origin(p.local_origin), normalize_origin(p.origin)))
    if skipped:
        add('- Projects left out by --only: %s.' % ', '.join(p.name for p in skipped))
    if run.level < 3:
        add('- Paths inside the text of the conversations (commands, outputs, answers) were not changed (level %d).' % run.level)
    if run.level < 2:
        add('- Only cwd and relocatedCwd were changed (level 1).')
    add('- Memory files, tool results and other files next to the transcripts are copied byte for byte: '
        'old paths inside them are not changed.')
    add('- Not in the package at all: file-history (undo copies), shell snapshots, settings, credentials.')
    for note in run.notes:
        add('- %s' % note)
    add('')
    return '\n'.join(out)


# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------

class _Parser(argparse.ArgumentParser):
    def error(self, message):
        self.print_usage(sys.stderr)
        sys.stderr.write('ERROR: %s\n' % message)
        raise SystemExit(EXIT_ARGS)


def build_parser():
    p = _Parser(
        prog='import-from-windows.py',
        description='Import a Synedria migration package (conversations of Claude Code, .env files, Claude Desktop '
                    'records) on this computer. It works both ways, in spite of its name: Windows -> Mac and '
                    'Mac -> Windows (and PC -> PC); the path style of each side comes from manifest.json. '
                    'Default is a dry run: nothing is changed.',
        epilog='Give PACKAGE first, the options after it. Exit codes: 0 ok, 1 bad arguments, 2 package check failed, '
               '3 extractor missing, 4 backup failed, 5 a file could not be written.')
    p.add_argument('package', metavar='PACKAGE',
                   help='the .7z file, or a folder that holds manifest.json')
    p.add_argument('--execute', action='store_true', help='do the work (default: dry run)')
    p.add_argument('--home', metavar='DIR', help='home folder to import into (default: your home)')
    p.add_argument('--dev-root', metavar='DIR', help='folder that holds the projects (default: from the manifest)')
    p.add_argument('--map', metavar='NAME=TARGETNAME', nargs='+', action='append', default=[],
                   help='folder name of a project on this computer')
    p.add_argument('--only', metavar='NAME', nargs='+', action='append', default=[],
                   help='import only these projects')
    p.add_argument('--level', type=int, choices=(1, 2, 3), default=2,
                   help='1: cwd only; 2: cwd and the structural path fields (default); 3: every path, also inside text')
    p.add_argument('--no-env', action='store_true', help='do not place the .env files')
    p.add_argument('--env-other-origin', action='store_true',
                   help='place the .env files also into a project folder whose git origin is not the one of the '
                        'package (default: such a folder gets none)')
    p.add_argument('--desktop', metavar='all|NAME[,NAME...]', default=None,
                   help='also import the Claude Desktop records (sidebar list) of all projects, or of these '
                        'projects. Claude must be closed; exactly one account/org folder must exist; '
                        'an existing record is never replaced; the org folder is copied to the backup first')
    p.add_argument('--test-desktop', metavar='NAME', nargs='?', const='rook', default=None,
                   help='the same for ONE project (default name: rook)')
    p.add_argument('--desktop-dir', metavar='DIR',
                   help='the claude-code-sessions folder of Claude Desktop (default: searched; Mac: '
                        '~/Library/Application Support/Claude and .../Claude-Data/*; Windows: '
                        '%%LOCALAPPDATA%%\\Claude-Data\\claude_*, %%LOCALAPPDATA%%\\Packages\\Claude_*\\LocalCache'
                        '\\Roaming\\Claude, %%APPDATA%%\\Claude; with --home: the same places under that home)')
    p.add_argument('--backup', choices=('all', 'projects', 'none'), default='all',
                   help='what to copy to <home>/synedria-backups before the first change (default: all of .claude)')
    p.add_argument('--report', metavar='FILE', help='also write the report to this file (Markdown)')
    p.add_argument('--summary', metavar='FILE',
                   help='also write a short summary for programs to this NEW file (JSON): the conversations that '
                        'are already here with other content (left alone), other files of the history and .env files '
                        'that are already here with other content, and the .env files that are not placed')
    p.add_argument('--keep-temp', action='store_true', help='keep the temp folder of an extracted .7z')
    return p


def parse_name_map(groups):
    result = {}
    for group in groups:
        for item in group:
            name, eq, target = item.partition('=')
            name, target = name.strip(), target.strip()
            if not eq or not name or not _safe_component(target):
                raise ArgsError('--map needs NAME=TARGETNAME (one folder name, no slashes), got "%s"' % item)
            result[name] = target
    return result


def open_package(run):
    """Return the folder that holds manifest.json. A .7z is extracted into a private temp folder."""
    package = run.args.package
    if os.path.isdir(package):
        folder = locate_manifest_dir(package)
        if folder is None:
            raise PackageError('the folder holds no manifest.json: %s' % package)
        return folder
    if not os.path.isfile(package):
        raise ArgsError('PACKAGE is not a file and not a folder: %s' % package)
    tool = find_extractor()
    if tool is None:
        raise ExtractorMissing()
    run.temp_dir = tempfile.mkdtemp(prefix='synedria-import-')
    try:
        os.chmod(run.temp_dir, 0o700)
    except OSError:
        pass
    info('Extracting with %s. 7-Zip asks for the password by itself.' % os.path.basename(tool))
    code = run_extractor(tool, package, run.temp_dir)
    if code != 0:
        raise PackageError('7-Zip could not extract the archive (code %s; wrong password or damaged file)' % code)
    folder = locate_manifest_dir(run.temp_dir)
    if folder is None:
        raise PackageError('the archive holds no manifest.json')
    return folder


def check_report_path(args):
    """--report names a NEW file in an existing folder, outside the package. Raises ArgsError."""
    if not args.report:
        return None
    report = os.path.abspath(args.report)
    if os.path.lexists(report):
        raise ArgsError('--report: the file exists already and is never written over: %s' % report)
    if not os.path.isdir(os.path.dirname(report)):
        raise ArgsError('--report: the folder of the report does not exist: %s' % os.path.dirname(report))
    if os.path.isdir(args.package) and stays_inside(os.path.dirname(report), args.package):
        raise ArgsError('--report: the report must not go into the package folder: %s' % report)
    return report


def check_summary_path(args):
    """--summary names a NEW file in an existing folder, outside the package. Raises ArgsError."""
    if not getattr(args, 'summary', None):
        return None
    path = os.path.abspath(args.summary)
    if os.path.lexists(path):
        raise ArgsError('--summary: the file exists already and is never written over: %s' % path)
    if not os.path.isdir(os.path.dirname(path)):
        raise ArgsError('--summary: the folder of the summary does not exist: %s' % os.path.dirname(path))
    if os.path.isdir(args.package) and stays_inside(os.path.dirname(path), args.package):
        raise ArgsError('--summary: the summary must not go into the package folder: %s' % path)
    return path


ENV_LOST = ('no project folder', 'other git origin', 'link')


def build_summary(run):
    """What did NOT arrive, for the Synedria app (no text of a conversation, nothing of a .env file)."""
    selected = [p for p in run.plan.projects if p.selected]
    env = []
    if not run.args.no_env:
        for p in selected:
            for why in ENV_LOST:
                if p.env[why]:
                    env.append({'project': p.name, 'why': why, 'n': p.env[why], 'folder': p.target_logical})
    # memory, tool results ...; the files next to a conversation that is itself in the list are not repeated
    ids = set(run.different_ids)
    files = [{'project': name, 'path': '/'.join(rel)} for name, rel in run.different_files
             if rel[0] not in ids and '/'.join(rel)[:-len('.jsonl')] not in ids]
    return {'execute': bool(run.execute), 'differentConversations': list(run.different_ids),
            'differentFiles': files, 'envNotPlaced': env,
            'envDifferent': [{'project': name, 'path': '/'.join(rel)} for name, rel in run.env_different]}


def run_import(run):
    args = run.args
    name_map = parse_name_map(args.map)
    only = [n for group in args.only for n in group]
    report_path = check_report_path(args)
    summary_path = check_summary_path(args)

    pkg_dir = open_package(run)
    run.manifest = load_manifest(pkg_dir)
    checked = check_package(pkg_dir, run.manifest)

    run.layout = resolve_layout(run.manifest, args.home, args.dev_root)
    run.plan = build_plan(run.manifest, run.layout, name_map, only)
    sort_files(run, checked)
    look_at_projects(run)
    prepare_desktop(run)
    check_app(run)

    if run.execute:
        if args.backup == 'none':
            run.backup_note = 'not made (--backup none)'
        elif not anything_to_write(run):
            run.backup_note = 'not made, there was nothing to write'
        else:
            info('Backup (%s) ...' % args.backup)
            run.backup_dir, run.backup_counts = make_backup(run.layout.home, args.backup)
            if run.backup_dir is None:
                run.backup_note = 'not made, there is no %s yet' % (
                    '.claude folder' if args.backup == 'all' else '.claude/projects folder')
            if run.backup_counts['links_skipped']:
                run.notes.append('Backup: %d symbolic links could not be copied as links and were left out.'
                                 % run.backup_counts['links_skipped'])
        backup_desktop(run)

    do_conversations(run)
    do_env(run)
    do_desktop(run)

    report = build_report(run)
    sys.stdout.write(report + '\n')
    if report_path:
        # mode "x": a file that appeared since the check is never written over
        with open(report_path, 'x', encoding='utf-8', newline='\n') as f:
            f.write(report + '\n')
    if summary_path:
        with open(summary_path, 'x', encoding='utf-8', newline='\n') as f:
            f.write(json.dumps(build_summary(run), indent=1, sort_keys=True) + '\n')
    return EXIT_OK


def _rm_error(func, path, _exc):
    """shutil.rmtree on Windows cannot remove a read-only file: clear the flag and try again."""
    try:
        os.chmod(path, stat.S_IWRITE | stat.S_IREAD)
        func(path)
    except OSError:
        pass


def remove_temp(folder):
    """Remove the temp folder of an extracted package (it holds the clear copy). True when it is gone."""
    for _i in range(3):
        try:
            if sys.version_info >= (3, 12):
                shutil.rmtree(folder, onexc=_rm_error)
            else:
                shutil.rmtree(folder, onerror=_rm_error)
        except OSError:
            pass
        if not os.path.lexists(folder):
            return True
    return False


def _stop_on_signal(_signum, _frame):
    raise KeyboardInterrupt()


def stop_on_signals():
    """A closed window (SIGHUP; Windows: SIGBREAK) or a kill (SIGTERM) ends the run like Ctrl+C,
    so that the temp folder with the clear copy of the package is removed."""
    for name in ('SIGTERM', 'SIGHUP', 'SIGBREAK'):
        if hasattr(signal, name):
            try:
                signal.signal(getattr(signal, name), _stop_on_signal)
            except (ValueError, OSError):
                pass


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors='backslashreplace')
        except (AttributeError, ValueError, OSError):
            pass
    args = build_parser().parse_args(argv)
    run = Run(args)
    try:
        return run_import(run)
    except ArgsError as exc:
        sys.stderr.write('ERROR: %s\n' % exc)
        return EXIT_ARGS
    except ExtractorMissing:
        sys.stderr.write('ERROR: no 7-Zip command was found (looked for: %s). Install it: Mac: brew install sevenzip; '
                         'Windows: winget install --id 7zip.7zip -e\n' % ', '.join(extractor_places()))
        return EXIT_EXTRACTOR
    except PackageError as exc:
        sys.stderr.write('ERROR: the package did not pass the checks. Nothing was written.\n')
        for problem in exc.problems:
            sys.stderr.write('  - %s\n' % problem)
        return EXIT_PACKAGE
    except BackupError as exc:
        sys.stderr.write('ERROR: %s\nNothing was changed.\n' % exc)
        return EXIT_BACKUP
    except OSError as exc:
        sys.stderr.write('ERROR: a file could not be written or read: %s\n'
                         'No existing file was changed. Files written before the error stay; '
                         'a new run skips them as "same".\n' % exc)
        return EXIT_WRITE
    finally:
        if run.temp_dir:
            if args.keep_temp:
                info('Temp folder kept: %s' % run.temp_dir)
            elif not remove_temp(run.temp_dir):
                info('WARNING: the temp folder could not be removed: %s   It holds the package in clear form '
                     '(conversations and .env files): remove it yourself.' % run.temp_dir)


if __name__ == '__main__':
    stop_on_signals()
    sys.exit(main())
