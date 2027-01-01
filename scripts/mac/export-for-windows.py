#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria "Export Mac -> Import Windows" (and Mac -> Mac).

Packs every Claude Code conversation, the Claude Desktop records and the .env
files of the projects of one Mac, so that another computer can take them: a
Windows PC (default) or another Mac or a Mac server (--target-style posix).
It is the Mac -> PC direction of scripts/windows/export-for-mac.ps1
and makes a package in EXACTLY the same format ("synedria-migration",
version 1), with source pathStyle "posix" and target pathStyle "windows"
(default) or "posix" (--target-style posix, target os "macos"):

  manifest.json
  projects/<history folder>/...          (original bytes)
  desktop/<account>/<org>/local_<id>.json (original bytes)
  env/<project>/<relative path>           (original bytes)

  Dry run (default, it only reads and prints the report):
    python3 scripts/mac/export-for-windows.py
  Staging folder only (a look before packing, no archive):
    python3 scripts/mac/export-for-windows.py --execute --staging-only
  Real run (needs 7-Zip, "brew install sevenzip"; 7-Zip asks for the password):
    python3 scripts/mac/export-for-windows.py --execute
  For another Mac (no Windows rules; the folder of the package, no archive):
    python3 scripts/mac/export-for-windows.py --target-style posix \\
        --target-home /Users/name --target-root /Users/name/dev --execute --staging-only

Options (defaults in brackets):
  --source-root DIR        projects of this Mac [~/dev]
  --projects-root DIR      history of Claude Code [~/.claude/projects]
  --desktop-dir DIR        Claude Desktop data, repeatable [~/Library/Application
                           Support/Claude/claude-code-sessions and
                           ~/Library/Application Support/Claude-Data/*/claude-code-sessions]
  --target-style STYLE     windows (default) or posix. posix = the target is a
                           Mac: absolute paths with "/", none of the rules of
                           Windows (names with a colon, a dot or a space at the
                           end, con, aux ... are kept). Case is still not told
                           apart (APFS), so names that differ only in case stop
                           the export.
  --target-user NAME       user on the target [the user name of this Mac]
  --target-home PATH       home on the target [windows: C:\\Users\\<target-user>,
                           posix: /Users/<target-user>]
  --target-root PATH       projects on the target [windows: C:\\dev,
                           posix: <target-home>/dev]
  --out-dir DIR            folder of the archive [~/dev/_transfer]
  --name-map NAME=WINNAME  target folder name of one project, repeatable
  --map-file FILE          JSON object {"mac name": "windows name"}; --name-map wins.
                           Example for a Mac -> an office PC:
                           {"site": "Site", "notes": "Notes", "shop": "webshop"}
  --only NAME              only these projects (repeatable, or a,b)
  --execute                copy into a staging folder and pack
  --staging-only           with --execute: stop after the staging folder
  --staging-dir DIR        a new or empty staging folder [a new folder in the temp folder]
  --report NEWFILE         also write the report into NEWFILE (never over a file)
  --source-root-as PATH, --projects-root-as PATH
                           the two roots as Claude Code writes them in the
                           transcripts (default: the folders themselves). Only
                           needed for tests on another system.
  --source-os OS           macos or linux: what the manifest says about
                           this computer [detected]. Only for tests on another
                           system (the importer compares paths without case only
                           when the source is "macos").

Without a map the target name of a project is the name of its git repository
(from the origin URL), else its folder name. (Posix target: the importer
keeps names as they are; it never changes the form of a Greek letter.) The receiver decides in the end:
the importer can map every project again.

What it reads: directory listings and sizes, the first part of each transcript
(to find the working folder), cwd/originCwd of each Claude Desktop record, git
status of the projects (read only). It never opens a .env in a dry run (name and
size only) and never prints the contents of one. It never changes, moves or
deletes anything in the source folders: it only COPIES into its own staging
folder. It never follows a symbolic link. It has no password option: "-p" is
given to 7-Zip with no value, so 7-Zip asks the person.

When no archive was made (an error, or Ctrl+C at the password prompt) the
script takes its own staging folder away again, so that no copy in clear form
stays behind (a folder given with --staging-dir loses its env/ part).

Exit codes: 0 ok, 1 bad input, 2 a copy or hash check failed, 3 7-Zip missing,
4 7-Zip ended with an error or the run was stopped at that step (no archive).
A run stopped with Ctrl+C never ends with 0: 2 while copying, 4 at the 7-Zip
step, 1 before that.

Python 3.8 or newer, standard library only. ASCII only.
"""

import argparse
import codecs
import datetime
import getpass
import glob
import hashlib
import json
import os
import platform
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unicodedata
import uuid

TRANSCRIPT_RX = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jsonl$', re.IGNORECASE)

FORMAT_NAME = 'synedria-migration'
ROOT_ITSELF = 'its working folder is the source root itself'
FORMAT_VERSION = 1
TOOL_NAME = 'export-for-windows.py'

EXIT_OK = 0
EXIT_INPUT = 1
EXIT_COPY = 2
EXIT_NO_7ZIP = 3
EXIT_7ZIP = 4

SEVEN_ZIP_NAMES = ('7zz', '7z', '7za')
SEVEN_ZIP_DIRS = ('/opt/homebrew/bin', '/usr/local/bin')
MARKER_NAME = '.synedria-staging'
STAGING_PREFIX = 'synedria-export-'
BUF = 1024 * 1024
SCAN_SOFT = 2 * 1024 * 1024
SCAN_HARD = 64 * 1024 * 1024

# Folders that never hold a real .env of the project.
ENV_SKIP_DIRS = frozenset(['node_modules', '.git', '.venv', 'venv', '__pycache__', 'dist', 'build',
                           '.next', '.cache', 'target'])
# Templates with no secret in them. The same rule as Test-MigEnvName of
# scripts/windows/export-for-mac.ps1, so that both directions pack the same files.
ENV_TEMPLATES = frozenset(['.env.example'])
# Files that Finder writes; never packed.
IGNORED_NAMES = frozenset(['.DS_Store'])

CWD_RX = re.compile(r'"cwd":"((?:[^"\\]|\\.)*)"')
ORIGIN_CWD_TEXT_RX = re.compile(r'"originCwd":\s*"((?:[^"\\]|\\.)*)"')
CWD_TEXT_RX = re.compile(r'"cwd":\s*"((?:[^"\\]|\\.)*)"')
WIN_BAD_CHARS = re.compile(r'[\\/:*?"<>|\x00-\x1f]')
WIN_BAD_IN_NAME = re.compile(r'[<>:"|?*\x00-\x1f]')
WIN_RESERVED = re.compile(r'^(?:con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\..*)?$', re.IGNORECASE)
POSIX_BAD_CHARS = re.compile(r'[/\x00]')
WIN_ABS = re.compile(r'^(?:[A-Za-z]:\\|\\\\[^\\]+\\[^\\]+)')
_LONE_SURROGATE = re.compile(r'[\ud800-\udfff]')


class Stop(Exception):
    """A planned end of the run with an exit code and a message."""

    def __init__(self, code, message):
        Exception.__init__(self, message)
        self.code = code
        self.message = message


class _Parser(argparse.ArgumentParser):
    """Bad options end with exit code 1 (argparse alone would use 2)."""

    def error(self, message):
        raise Stop(EXIT_INPUT, message)


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

def info(message):
    """Progress lines go to stderr, the report goes to stdout."""
    try:
        sys.stderr.write(message + '\n')
        sys.stderr.flush()
    except (OSError, ValueError, UnicodeError):
        pass


def write_out(text):
    try:
        sys.stdout.write(text)
    except UnicodeEncodeError:
        sys.stdout.write(text.encode('ascii', 'replace').decode('ascii'))
    sys.stdout.flush()


def enc_path(path):
    """Folder name rule of Claude Code: every char that is not A-Z a-z 0-9 becomes '-'.

    Claude Code (JavaScript) counts in UTF-16 units, so a character outside the
    BMP (an emoji, some CJK) is two units and gives TWO dashes.
    """
    return ''.join(c if (c.isascii() and c.isalnum()) else ('--' if ord(c) > 0xFFFF else '-')
                   for c in path)


def fmt_mb(n):
    return '%.1f' % (n / 1048576.0)


def posix_trim(p):
    if len(p) > 1:
        p = p.rstrip('/') or '/'
    return p


def posix_join(base, name):
    if base.endswith('/'):
        return base + name
    return base + '/' + name


def under(path, root, fold=True):
    """True when the posix path is root or inside it (no case on macOS)."""
    if not path or not root:
        return False
    r = root.rstrip('/')
    if fold:
        path = path.lower()
        r = r.lower()
    if r == '':
        return path.startswith('/')
    return path == r or path.startswith(r + '/')


def _norm(p):
    return os.path.normcase(os.path.abspath(p))


def phys_under(path, root):
    """True when the folder path is root or inside it, as written or after links."""
    if not path or not root:
        return False
    pairs = ((_norm(path), _norm(root)),
             (_norm(os.path.realpath(path)), _norm(os.path.realpath(root))))
    for a, r in pairs:
        r2 = r.rstrip(os.sep)
        if a == r or a.startswith(r2 + os.sep):
            return True
    return False


def full_path(p):
    return os.path.abspath(os.path.expanduser(p))


def json_unescape(raw):
    try:
        v = json.loads('"' + raw + '"')
    except ValueError:
        v = re.sub(r'\\(.)', lambda m: m.group(1), raw)
    return v if isinstance(v, str) else ''


def open_read(path):
    """Open a regular file for reading; a symbolic link is never followed."""
    flags = os.O_RDONLY | getattr(os, 'O_BINARY', 0) | getattr(os, 'O_NOFOLLOW', 0)
    if os.path.islink(path):
        raise OSError('a symbolic link is not followed: ' + path)
    fd = os.open(path, flags)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode):
            raise OSError('not a regular file: ' + path)
        return os.fdopen(fd, 'rb')
    except BaseException:
        os.close(fd)
        raise


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            block = f.read(BUF)
            if not block:
                break
            h.update(block)
    return h.hexdigest()


def is_env_name(name):
    """.env or .env.<something>, but never a template such as .env.example."""
    n = name.lower()
    if n == '.env':
        return True
    return n.startswith('.env.') and len(n) > 5 and n not in ENV_TEMPLATES


class FileItem(object):
    __slots__ = ('rel', 'full', 'bytes', 'mtime')

    def __init__(self, rel, full, size, mtime):
        self.rel = rel
        self.full = full
        self.bytes = size
        self.mtime = mtime


def child_dirs(folder):
    """(names of the real folders directly inside folder, names of links that were skipped)."""
    names = []
    links = []
    with os.scandir(folder) as it:
        for e in it:
            try:
                if e.is_symlink():
                    links.append(e.name)
                    continue
                if e.is_dir(follow_symlinks=False):
                    names.append(e.name)
            except OSError:
                continue
    names.sort()
    links.sort()
    return names, links


def walk_files(root, env_only, warn):
    """Every regular file under root. Links are never followed.

    env_only: only .env files, and the folders that never hold a real one are skipped.
    """
    out = []
    links = 0
    stack = [(root, '', '')]
    while stack:
        cur, rel, parent = stack.pop()
        try:
            with os.scandir(cur) as it:
                entries = list(it)
        except OSError:
            warn('A folder could not be read and was skipped: ' + cur)
            continue
        for e in entries:
            name = e.name
            r = (rel + '/' + name) if rel else name
            try:
                if e.is_symlink():
                    links += 1
                    continue
                is_dir = e.is_dir(follow_symlinks=False)
            except OSError:
                continue
            if is_dir:
                low = name.lower()
                if env_only:
                    if low in ENV_SKIP_DIRS:
                        continue
                    if low == 'worktrees' and parent.lower() == '.claude':
                        continue
                stack.append((os.path.join(cur, name), r, name))
                continue
            if name in IGNORED_NAMES:
                continue
            if env_only and not is_env_name(name):
                continue
            try:
                st = e.stat(follow_symlinks=False)
            except OSError:
                warn('A file could not be read and was skipped: ' + os.path.join(cur, name))
                continue
            if not stat.S_ISREG(st.st_mode):
                continue
            out.append(FileItem(r, os.path.join(cur, name), st.st_size, st.st_mtime))
    if links:
        warn('%d symbolic links under %s were not followed (they are not in the package).' % (links, root))
    return out


def read_cwd_values(path, want_enc, values, warn):
    """Collect the values of "cwd":"..." of the first part of a transcript into values (a list).

    It reads about 2 MB; it reads on (up to 64 MB) only while no value gives the folder name want_enc.
    """
    try:
        f = open_read(path)
    except OSError:
        warn('A transcript could not be opened for the cwd scan: ' + path)
        return
    seen_raw = set()
    have = set(values)
    want = want_enc.lower() if want_enc else ''
    found = False
    dec = codecs.getincrementaldecoder('utf-8')('replace')
    carry = ''
    read = 0
    with f:
        while True:
            block = f.read(BUF)
            if not block:
                break
            read += len(block)
            text = carry + dec.decode(block)
            for m in CWD_RX.finditer(text):
                raw = m.group(1)
                if not raw or raw in seen_raw:
                    continue
                seen_raw.add(raw)
                v = json_unescape(raw)
                if not v:
                    continue
                if v not in have:
                    have.add(v)
                    values.append(v)
                if want and enc_path(v).lower() == want:
                    found = True
            carry = text[-4096:] if len(text) > 4096 else text
            if read >= SCAN_HARD:
                break
            if read >= SCAN_SOFT and (found or not want):
                break


# ---------------------------------------------------------------------------
# git (read only)
# ---------------------------------------------------------------------------

def find_git():
    g = shutil.which('git')
    if not g:
        return ''
    # On a Mac with no developer tools /usr/bin/git only opens an install dialog.
    if sys.platform == 'darwin' and os.path.realpath(g) == '/usr/bin/git':
        try:
            r = subprocess.run(['/usr/bin/xcode-select', '-p'], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, timeout=30)
            if r.returncode != 0:
                return ''
        except (OSError, subprocess.SubprocessError):
            return ''
    return g


def run_git(git, repo, args):
    env = dict(os.environ)
    env['GIT_TERMINAL_PROMPT'] = '0'
    env['GIT_OPTIONAL_LOCKS'] = '0'
    try:
        r = subprocess.run([git, '-C', repo, '--no-optional-locks'] + list(args),
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL,
                           env=env, timeout=300)
    except (OSError, subprocess.SubprocessError):
        return -1, []
    return r.returncode, r.stdout.decode('utf-8', 'replace').splitlines()


def read_origin_from_config(path):
    """origin from .git/config, for a computer with no usable git."""
    cfg = os.path.join(path, '.git', 'config')
    if not os.path.isfile(cfg) or os.path.islink(cfg):
        return ''
    try:
        with open(cfg, 'r', encoding='utf-8', errors='replace') as f:
            text = f.read(BUF)
    except OSError:
        return ''
    in_origin = False
    for line in text.splitlines():
        t = line.strip()
        if t.startswith('['):
            in_origin = bool(re.match(r'^\[remote\s+"origin"\]$', t))
            continue
        if in_origin:
            m = re.match(r'^url\s*=\s*(.+)$', t)
            if m:
                return m.group(1).strip()
    return ''


def remove_origin_secret(origin):
    """Cut a user name with a password or a token out of a remote URL.

    https://user:token@host/x -> https://host/x. git@host:owner/repo holds no
    secret and stays. An ssh:// URL keeps its user name and loses a password.
    """
    if not origin:
        return ''
    u = origin.strip()
    m = re.match(r'^([A-Za-z][A-Za-z0-9+.\-]*)://([^/?#]*)@', u)
    if not m:
        # scp form with a password: user:secret@host:path -> user@host:path
        m2 = re.match(r'^([^@/:\s]+):[^@/\s]*@([^:/\s]+:.*)$', u)
        if m2:
            return m2.group(1) + '@' + m2.group(2)
        return u
    keep = ''
    if re.search('ssh', m.group(1), re.IGNORECASE):
        keep = m.group(2).split(':')[0]
        keep = (keep + '@') if (keep and '@' not in keep) else ''
    return m.group(1) + '://' + keep + u[m.end():]


def worktree_dirs(path):
    """Folders of the linked worktrees, read from .git/worktrees/<name>/gitdir."""
    out = []
    wt_root = os.path.join(path, '.git', 'worktrees')
    if not os.path.isdir(wt_root) or os.path.islink(wt_root):
        return out
    try:
        names, _links = child_dirs(wt_root)
    except OSError:
        return out
    for n in names:
        admin = os.path.join(wt_root, n)
        gd = os.path.join(admin, 'gitdir')
        if not os.path.isfile(gd):
            continue
        try:
            with open(gd, 'r', encoding='utf-8', errors='replace') as f:
                t = f.read(8192).strip()
        except OSError:
            continue
        if not t:
            continue
        if not os.path.isabs(t):
            t = os.path.normpath(os.path.join(admin, t))
        t = t.rstrip('/\\')
        if os.path.basename(t).lower() == '.git':
            t = os.path.dirname(t)
        if os.path.isdir(t) and t not in out:
            out.append(t)
    return out


def default_git_info(note=''):
    return {'git': False, 'origin': '', 'dirty': 0, 'ahead': 0, 'note': note, 'wtDirty': 0, 'stashes': 0}


def git_info(git, path, warn):
    """dirty / ahead: -1 means "git could not tell".

    ahead   = commits of ANY local branch (and of HEAD) that are on no remote branch.
    dirty   = changed files of the project folder plus those of its worktree folders.
    wtDirty = the part of dirty that is in the worktree folders. stashes = entries of "git stash list".
    """
    r = default_git_info()
    dotgit = os.path.join(path, '.git')
    if not (os.path.isdir(dotgit) or os.path.isfile(dotgit)):
        return r
    r['git'] = True
    if not git:
        r['origin'] = remove_origin_secret(read_origin_from_config(path))
        r['dirty'] = -1
        r['ahead'] = -1
        r['note'] = 'git is not on PATH'
        return r
    origin = ''
    code, lines = run_git(git, path, ['config', '--get', 'remote.origin.url'])
    if code == 0 and lines:
        origin = lines[0].strip()
    if not origin:
        origin = read_origin_from_config(path)
    r['origin'] = remove_origin_secret(origin)
    code, _l = run_git(git, path, ['rev-parse', '--git-dir'])
    if code != 0:
        r['dirty'] = -1
        r['ahead'] = -1
        r['note'] = 'git could not read this repository'
        return r
    code, lines = run_git(git, path, ['status', '--porcelain'])
    if code == 0:
        r['dirty'] = sum(1 for x in lines if x.strip())
    else:
        r['dirty'] = -1
        r['note'] = 'git status failed'
    for wt in worktree_dirs(path):
        code, lines = run_git(git, wt, ['status', '--porcelain'])
        if code != 0:
            warn('git status failed in a worktree folder; its changed files are not counted: ' + wt)
            continue
        r['wtDirty'] += sum(1 for x in lines if x.strip())
    if r['dirty'] >= 0:
        r['dirty'] += r['wtDirty']
    code_h, _l = run_git(git, path, ['rev-parse', '--verify', '-q', 'HEAD'])
    rev_args = ['rev-list', '--count', 'HEAD', '--branches', '--not', '--remotes']
    if code_h != 0:
        # No commit on the branch that is checked out; other local branches can still hold commits.
        rev_args = ['rev-list', '--count', '--branches', '--not', '--remotes']
        if not r['note']:
            r['note'] = 'no commit yet'
    code, lines = run_git(git, path, rev_args)
    if code == 0 and lines and lines[0].strip().isdigit():
        r['ahead'] = int(lines[0].strip())
    elif code_h != 0:
        r['ahead'] = 0
    else:
        r['ahead'] = -1
        if not r['note']:
            r['note'] = 'git rev-list failed'
    code, lines = run_git(git, path, ['stash', 'list'])
    if code == 0:
        r['stashes'] = sum(1 for x in lines if x.strip())
    return r


def local_work_text(gi):
    """"2 commits not pushed, 3 changed files (1 of them in worktree folders), 1 stashes"."""
    a = str(gi['ahead']) if gi['ahead'] >= 0 else '?'
    d = str(gi['dirty']) if gi['dirty'] >= 0 else '?'
    t = a + ' commits not pushed, ' + d + ' changed files'
    if gi['wtDirty'] > 0:
        t += ' (' + str(gi['wtDirty']) + ' of them in worktree folders)'
    if gi['stashes'] > 0:
        t += ', ' + str(gi['stashes']) + ' stashes'
    return t


def repo_name(origin):
    """Last part of the origin URL without ".git" (https and ssh forms)."""
    if not origin:
        return ''
    u = origin.strip().rstrip('/\\')
    if u.lower().endswith('.git'):
        u = u[:-4]
    return re.split(r'[/:\\]', u)[-1]


def valid_target_name(n):
    """One folder name that Windows can hold."""
    if not n or not isinstance(n, str):
        return False
    if n in ('.', '..'):
        return False
    if WIN_BAD_CHARS.search(n):
        return False
    if n != n.strip() or n.endswith('.'):
        return False
    if WIN_RESERVED.match(n):
        return False
    return True


POSIX_RESERVED_NAMES = frozenset(['.claude', 'library'])


def valid_posix_name(n):
    """One folder name that a Mac can hold: not empty, not . or .., no slash, no NUL.

    The names .claude and Library (any case) are refused too: a project must never go into
    the folders where Claude keeps its own data.
    """
    if not n or not isinstance(n, str):
        return False
    if n in ('.', '..'):
        return False
    if n.casefold() in POSIX_RESERVED_NAMES:
        return False
    return not POSIX_BAD_CHARS.search(n)


def bad_windows_name(part):
    return bool(WIN_BAD_IN_NAME.search(part)) or part.endswith('.') or part.endswith(' ') \
        or bool(WIN_RESERVED.match(part))


# ---------------------------------------------------------------------------
# Target paths (Windows)
# ---------------------------------------------------------------------------

def normalize_win(p):
    p = (p or '').replace('/', '\\')
    if len(p) > 3:
        p = p.rstrip('\\')
    return p


def join_target(base, rest):
    if not rest:
        return base
    r = rest.strip('\\/').replace('/', '\\')
    if not r:
        return base
    if base.endswith('\\'):
        return base + r
    return base + '\\' + r


def join_posix(base, rest):
    if not rest:
        return base
    r = rest.strip('/')
    if not r:
        return base
    if base.endswith('/'):
        return base + r
    return base + '/' + r


def case_key(path, posix):
    """The key for "same name": Windows folds case; a posix target (APFS) also ignores the form of a letter."""
    if posix:
        return unicodedata.normalize('NFC', path).casefold()
    return path.lower()


def first_path_collision(paths, posix):
    """The first two paths that are one path for the target (case, and for a Mac the form of a letter), or None.

    The paths are sorted by the same key before they are compared, so that paths which are far apart in the
    plain order ('m/B', 'm/a', 'm/b') are still found.
    """
    keyed = sorted(paths, key=lambda x: (case_key(x, posix), x))
    for i in range(1, len(keyed)):
        if case_key(keyed[i], posix) == case_key(keyed[i - 1], posix):
            return keyed[i - 1], keyed[i]
    return None


def is_mapped(value, froms, fold=False):
    """True when the importer will find a row for this value.

    fold: without case, as the importer compares a package made on macOS
    (source os "macos"); for any other POSIX source case counts.
    """
    if fold:
        value = value.lower()
    for s in froms:
        if fold:
            s = s.lower()
        s2 = s.rstrip('/')
        if value == s or value == s2 or value.startswith(s2 + '/'):
            return True
    return False


# ---------------------------------------------------------------------------
# JSON writer (UTF-8, LF, key order kept; the same shape as the Windows exporter)
# ---------------------------------------------------------------------------

def json_string(s):
    out = ['"']
    for ch in s:
        c = ord(ch)
        if c == 34:
            out.append('\\"')
        elif c == 92:
            out.append('\\\\')
        elif c == 10:
            out.append('\\n')
        elif c == 13:
            out.append('\\r')
        elif c == 9:
            out.append('\\t')
        elif c < 32 or 0xD800 <= c <= 0xDFFF:
            out.append('\\u%04x' % c)
        else:
            out.append(ch)
    out.append('"')
    return ''.join(out)


def _is_scalar(v):
    return v is None or isinstance(v, (str, bool, int, float))


def add_json(parts, v, ind):
    if v is None:
        parts.append('null')
    elif isinstance(v, bool):
        parts.append('true' if v else 'false')
    elif isinstance(v, str):
        parts.append(json_string(v))
    elif isinstance(v, int):
        parts.append(str(v))
    elif isinstance(v, float):
        parts.append(repr(v))
    elif isinstance(v, dict):
        if not v:
            parts.append('{}')
            return
        if all(_is_scalar(x) for x in v.values()):
            parts.append('{ ')
            parts.append(', '.join(json_string(str(k)) + ': ' + _scalar_text(x) for k, x in v.items()))
            parts.append(' }')
            return
        parts.append('{\n')
        first = True
        for k, x in v.items():
            if not first:
                parts.append(',\n')
            first = False
            parts.append(ind + '  ' + json_string(str(k)) + ': ')
            add_json(parts, x, ind + '  ')
        parts.append('\n' + ind + '}')
    elif isinstance(v, (list, tuple)):
        if not v:
            parts.append('[]')
            return
        parts.append('[\n')
        first = True
        for x in v:
            if not first:
                parts.append(',\n')
            first = False
            parts.append(ind + '  ')
            add_json(parts, x, ind + '  ')
        parts.append('\n' + ind + ']')
    else:
        parts.append(json_string(str(v)))


def _scalar_text(v):
    parts = []
    add_json(parts, v, '')
    return ''.join(parts)


def manifest_text(manifest):
    parts = []
    add_json(parts, manifest, '')
    parts.append('\n')
    return ''.join(parts)


# ---------------------------------------------------------------------------
# 7-Zip
# ---------------------------------------------------------------------------

def find_7zip():
    """SYNEDRIA_7Z_PATH (tests): only that path is looked at."""
    given = os.environ.get('SYNEDRIA_7Z_PATH')
    if given:
        full = full_path(given)
        return full if os.path.isfile(full) else ''
    for name in SEVEN_ZIP_NAMES:
        found = shutil.which(name)
        if found:
            return found
    # Homebrew folders, for a shell that does not have them on PATH.
    for d in SEVEN_ZIP_DIRS:
        for name in SEVEN_ZIP_NAMES:
            p = os.path.join(d, name)
            if os.path.isfile(p) and os.access(p, os.X_OK):
                return p
    return ''


def seven_zip_command(tool, archive, items):
    """"-p" has no value on purpose: 7-Zip reads the password from the person at the console."""
    return [tool, 'a', '-t7z', '-mhe=on', '-mx=1', '-p', archive] + list(items)


def run_7zip(cmd, cwd):
    return subprocess.call(cmd, cwd=cwd)


# ---------------------------------------------------------------------------
# Claude Desktop records
# ---------------------------------------------------------------------------

def desktop_roots(dirs, home):
    cands = []
    if dirs:
        for d in dirs:
            if not d:
                continue
            full = full_path(d)
            sub = os.path.join(full, 'claude-code-sessions')
            cands.append(sub if os.path.isdir(sub) else full)
    else:
        sup = os.path.join(home, 'Library', 'Application Support')
        cands.append(os.path.join(sup, 'Claude', 'claude-code-sessions'))
        for d in sorted(glob.glob(os.path.join(glob.escape(sup), 'Claude-Data', '*'))):
            if os.path.isdir(d) and not os.path.islink(d):
                cands.append(os.path.join(d, 'claude-code-sessions'))
    roots = []
    for c in cands:
        if os.path.isdir(c) and not os.path.islink(c) and c not in roots:
            roots.append(c)
    return roots


def read_record_cwd(path, warn):
    """Top-level originCwd (or cwd when it is empty) of one record. None when it cannot be read."""
    try:
        with open_read(path) as f:
            data = f.read()
    except OSError:
        return None
    text = data.decode('utf-8-sig', 'replace')
    obj = None
    try:
        obj = json.loads(text)
    except ValueError:
        obj = None
    origin = ''
    cwd = ''
    if isinstance(obj, dict):
        if isinstance(obj.get('originCwd'), str):
            origin = obj['originCwd']
        if isinstance(obj.get('cwd'), str):
            cwd = obj['cwd']
    else:
        m = ORIGIN_CWD_TEXT_RX.search(text)
        if m:
            origin = json_unescape(m.group(1))
        m = CWD_TEXT_RX.search(text)
        if m:
            cwd = json_unescape(m.group(1))
        warn('A Desktop record could not be parsed as JSON; its folder was read from the text: '
             + os.path.basename(path))
    return origin or cwd


# ---------------------------------------------------------------------------
# Copy with a hash
# ---------------------------------------------------------------------------

def copy_file(src, dst):
    """One read of the source gives the copy and the SHA-256 of what was read."""
    folder = os.path.dirname(dst)
    os.makedirs(folder, mode=0o700, exist_ok=True)
    h = hashlib.sha256()
    total = 0
    with open_read(src) as fin:
        with open(dst, 'xb') as fout:
            while True:
                block = fin.read(BUF)
                if not block:
                    break
                fout.write(block)
                h.update(block)
                total += len(block)
    if os.name == 'posix':
        try:
            os.chmod(dst, 0o600)
        except OSError:
            pass
    return h.hexdigest(), total


# ---------------------------------------------------------------------------
# The staging folder
# ---------------------------------------------------------------------------

def read_marker(folder):
    try:
        with open(os.path.join(folder, MARKER_NAME), 'r', encoding='utf-8') as f:
            return f.read()
    except (OSError, ValueError):
        return None


def own_staging(folder, token, created, temp):
    """The folder is this script's own: it holds the marker of THIS run and lies under
    the temp folder or was created by this run. Only such a folder is ever removed."""
    if not folder or not token:
        return False
    if read_marker(folder) != token:
        return False
    under_temp = bool(temp) and phys_under(folder, temp) and _norm(folder) != _norm(temp)
    return under_temp or created


def in_marked_folder(path, token):
    """True when path lies inside a folder that holds the marker of this run (also through links)."""
    if not path or not token:
        return False
    for start in (os.path.abspath(path), os.path.realpath(path)):
        d = start
        for _i in range(128):
            parent = os.path.dirname(d)
            if parent == d:
                break
            d = parent
            if read_marker(d) == token:
                return True
    return False


def _rm_error(func, path, _exc):
    try:
        os.chmod(path, stat.S_IWRITE | stat.S_IREAD)
        func(path)
    except OSError:
        pass


def remove_tree(folder):
    """Remove a folder with everything in it; a few tries. True when it is gone."""
    for _i in range(6):
        try:
            if sys.version_info >= (3, 12):
                shutil.rmtree(folder, onexc=_rm_error)
            else:
                shutil.rmtree(folder, onerror=_rm_error)
        except OSError:
            pass
        if not os.path.lexists(folder):
            return True
        time.sleep(0.3)
    return False


def clear_failed_staging(folder, token, created, auto, temp):
    """No archive was made. The staging folder holds copies in clear form:
    'removed'      this run's own folder at the default place is removed;
    'left-no-env'  this run's own folder given with --staging-dir stays, without env/;
    'left'         a folder that is not this run's own (or could not be cleaned) stays."""
    if not folder or not os.path.isdir(folder):
        return 'none'
    if not own_staging(folder, token, created, temp):
        return 'left'
    if auto and remove_tree(folder):
        return 'removed'
    env_dir = os.path.join(folder, 'env')
    if not os.path.isdir(env_dir):
        return 'left-no-env'
    if remove_tree(env_dir):
        return 'left-no-env'
    return 'left'


def staging_line(state, folder):
    if state == 'removed':
        return 'The staging folder was removed, no copy is left in it: ' + folder
    if state == 'left-no-env':
        return ('The staging folder is left WITHOUT the copies of the .env files (it is not a full package): '
                + folder + '   It holds copies of the conversations in clear form: remove it yourself.')
    if state == 'left':
        return ('The staging folder is left as it is: ' + folder + '   It holds copies of the conversations '
                'and of the .env files in clear form: remove it yourself.')
    return ''


def is_package_folder(folder):
    """True when folder holds the manifest.json of a migration package (only its first bytes are read)."""
    try:
        with open(os.path.join(folder, 'manifest.json'), 'rb') as f:
            head = f.read(512)
    except OSError:
        return False
    return re.search(br'"format"\s*:\s*"' + FORMAT_NAME.encode('ascii') + br'"', head) is not None


def old_staging(temp, current):
    """Staging folders of earlier runs in the temp folder: the ones that still hold the marker (a run
    that did not end), and the ones of --staging-only (a whole package in clear form, no marker).
    Only listed, never removed."""
    out = []
    if not temp or not os.path.isdir(temp):
        return out
    try:
        with os.scandir(temp) as it:
            names = sorted(e.name for e in it
                           if e.name.startswith(STAGING_PREFIX) and e.is_dir(follow_symlinks=False))
    except OSError:
        return out
    for n in names:
        full = os.path.join(temp, n)
        if current and _norm(full) == _norm(current):
            continue
        if os.path.isfile(os.path.join(full, MARKER_NAME)) or is_package_folder(full):
            out.append(full)
    return out


# ---------------------------------------------------------------------------
# The run
# ---------------------------------------------------------------------------

class Proj(object):
    def __init__(self, name, path, phys, exists):
        self.name = name
        self.path = path            # as written in the transcripts (posix)
        self.phys = phys            # folder of this file system
        self.enc = enc_path(path)
        self.exists = exists
        self.git = default_git_info()
        self.history = []
        self.env = []
        self.desktop = []
        self.target_name = ''
        self.target_path = ''


class Hist(object):
    def __init__(self, name, path, cwd, sessions, nbytes, files, cwd_values):
        self.name = name
        self.path = path
        self.cwd = cwd
        self.worktree = '/.claude/worktrees/' in cwd.lower()
        self.sessions = sessions
        self.bytes = nbytes
        self.files = files
        self.cwd_values = cwd_values
        self.target_cwd = ''
        self.target_name = ''


class DeskRec(object):
    def __init__(self, rel, full, size, mtime):
        self.rel = rel
        self.full = full
        self.bytes = size
        self.mtime = mtime
        self.where = ''


def build_parser():
    p = _Parser(prog='export-for-windows.py', add_help=True,
                description='Synedria: pack the Claude Code conversations of this Mac for a Windows PC '
                            '(or, with --target-style posix, for another Mac). '
                            'Default is a dry run that writes nothing.')
    p.add_argument('--source-root', default='~/dev')
    p.add_argument('--source-root-as', default='')
    p.add_argument('--projects-root', default='~/.claude/projects')
    p.add_argument('--projects-root-as', default='')
    p.add_argument('--desktop-dir', action='append', default=[])
    p.add_argument('--source-home', default='')
    p.add_argument('--source-user', default='')
    p.add_argument('--source-computer', default='')
    p.add_argument('--target-user', default=getpass.getuser())
    p.add_argument('--target-home', default='')
    p.add_argument('--target-root', default=None)
    p.add_argument('--target-style', choices=('windows', 'posix'), default='windows')
    p.add_argument('--source-os', choices=('macos', 'linux'), default=None)
    p.add_argument('--out-dir', default='~/dev/_transfer')
    p.add_argument('--name-map', action='append', default=[], metavar='NAME=WINDOWSNAME')
    p.add_argument('--map-file', default='')
    p.add_argument('--only', action='append', default=[])
    p.add_argument('--execute', action='store_true')
    p.add_argument('--staging-only', action='store_true')
    p.add_argument('--staging-dir', default='')
    p.add_argument('--report', default='')
    return p


def _source_os():
    if sys.platform.startswith('linux'):
        return 'linux'
    return 'macos'


def _logical(given, phys, option):
    v = given if given else phys.replace(os.sep, '/')
    if not v.startswith('/'):
        raise Stop(EXIT_INPUT, option + ' must be an absolute path that starts with "/": ' + v)
    return posix_trim(v)


class Run(object):

    def __init__(self):
        self.warnings = []
        self.phase = 'input'
        self.execute = False
        self.staging_only = False
        self.staging = ''
        self.staging_auto = False
        self.staging_created = False
        self.marker_token = ''
        self.staging_settled = False
        self.archive_path = ''
        self.archive_done = False
        self.temp_full = ''

    def warn(self, s):
        if s not in self.warnings:
            self.warnings.append(s)

    # -- the end of every run (also after an error or Ctrl+C) -----------------

    def finish(self, stopped):
        lines = []
        try:
            if stopped:
                if self.archive_done:
                    lines.append('ERROR: the run was stopped before it ended. The archive was made: '
                                 + self.archive_path)
                elif self.execute and not self.staging_only:
                    lines.append('ERROR: the run was stopped before it ended (Ctrl+C). No archive was made.')
                else:
                    lines.append('ERROR: the run was stopped before it ended (Ctrl+C).')
            if self.execute and self.marker_token and not self.staging_settled:
                self.staging_settled = True
                state = clear_failed_staging(self.staging, self.marker_token, self.staging_created,
                                             self.staging_auto, self.temp_full)
                line = staging_line(state, self.staging)
                if line and self.staging_only:
                    line = 'The staging folder is not complete. ' + line
                if line:
                    lines.append(line)
                if self.archive_path and not self.archive_done and os.path.isfile(self.archive_path):
                    lines.append('A file with the name of the archive exists, but it is not a complete archive: '
                                 + self.archive_path)
        except (OSError, KeyboardInterrupt):
            lines.append('The staging folder could not be looked at: ' + self.staging
                         + '   If it exists it holds copies in clear form: remove it yourself.')
        for line in lines:
            info(line)

    # -- the work -------------------------------------------------------------

    def go(self, argv):
        args = build_parser().parse_args(argv)
        self.execute = bool(args.execute)
        self.staging_only = bool(args.staging_only)
        warn = self.warn

        now = datetime.datetime.now()
        created_at = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        stamp = now.strftime('%Y%m%d-%H%M%S')

        # ===== 1. Input =====
        if not args.source_root:
            raise Stop(EXIT_INPUT, '--source-root is empty.')
        source_root = full_path(args.source_root)
        if not os.path.isdir(source_root):
            raise Stop(EXIT_INPUT, 'The source root does not exist: ' + source_root)
        if not args.projects_root:
            raise Stop(EXIT_INPUT, '--projects-root is empty.')
        projects_root = full_path(args.projects_root)
        if not os.path.isdir(projects_root):
            raise Stop(EXIT_INPUT, 'The history folder of Claude Code does not exist: ' + projects_root)
        root_l = _logical(args.source_root_as, source_root, '--source-root-as')
        proj_l = _logical(args.projects_root_as, projects_root, '--projects-root-as')
        home_phys = os.path.expanduser('~')
        source_home = posix_trim(args.source_home or home_phys.replace(os.sep, '/'))
        source_user = args.source_user
        if not source_user:
            try:
                source_user = getpass.getuser()
            except Exception:
                source_user = os.environ.get('USER', '')
        source_computer = args.source_computer or re.sub(r'\.local$', '', platform.node() or '')
        source_os = args.source_os or _source_os()
        posix = (args.target_style == 'posix')
        join_t = join_posix if posix else join_target

        target_user = (args.target_user or '').strip()
        if not target_user or (POSIX_BAD_CHARS if posix else WIN_BAD_CHARS).search(target_user) \
                or (posix and target_user in ('.', '..')):
            raise Stop(EXIT_INPUT, '--target-user is empty or not a valid user name: ' + target_user)
        if posix:
            target_home = posix_trim(args.target_home or ('/Users/' + target_user))
            if args.target_root is not None:
                target_root = posix_trim(args.target_root)
            else:
                target_root = posix_trim(posix_join(target_home, 'dev'))
            for opt, val in (('--target-home', target_home), ('--target-root', target_root)):
                parts = val.split('/')[1:] if val != '/' else []
                if (not val.startswith('/') or '\\' in val or '\x00' in val
                        or any(x in ('', '.', '..') for x in parts)):
                    raise Stop(EXIT_INPUT, opt + ' must be an absolute posix path that starts with "/" and has no '
                                           'empty part, no "." and no ".." (for example /Users/name/dev): ' + val)
            if target_root == '/':
                raise Stop(EXIT_INPUT, '--target-root must not be the root of the disk.')
            # The comparison ignores the case (APFS is case-insensitive by default): /users is a parent of
            # /Users/b, and /users/b/dev is the same folder as /Users/b/dev. It goes folder by folder with
            # lower(), never casefold() (casefold changes the length of a name: straSSe, and the slicing
            # below would cut in the wrong place).
            home_segs = target_home.split('/')[1:] if target_home != '/' else []
            root_segs = target_root.split('/')[1:]
            t_home_lc = [x.lower() for x in home_segs]
            t_root_lc = [x.lower() for x in root_segs]
            if target_home == '/' or t_root_lc == t_home_lc or t_home_lc[:len(t_root_lc)] == t_root_lc:
                raise Stop(EXIT_INPUT, '--target-root must be a folder inside the home (not the home itself, '
                                       'not a parent of it): root ' + target_root + ', home ' + target_home
                                       + '   (upper and lower case do not make a difference)')
            if t_root_lc[:len(t_home_lc)] == t_home_lc and root_segs[:len(home_segs)] != home_segs:
                # a child of the home spelled with other letter case: the spelling of the home is used, so the
                # path map and the name of the history folder agree with the real folder
                target_root = target_home + ''.join('/' + x for x in root_segs[len(home_segs):])
        else:
            target_home = normalize_win(args.target_home or ('C:\\Users\\' + target_user))
            target_root = normalize_win(args.target_root if args.target_root is not None else 'C:\\dev')
            if not WIN_ABS.match(target_home) or not WIN_ABS.match(target_root):
                raise Stop(EXIT_INPUT, '--target-home and --target-root must be absolute Windows paths '
                                       '(for example C:\\dev).')

        only_names = []
        for o in args.only:
            for part in o.split(','):
                if part.strip():
                    only_names.append(part.strip())

        # Target names given by the person: --map-file first, --name-map wins.
        overrides = {}
        if args.map_file:
            mf = full_path(args.map_file)
            if not os.path.isfile(mf):
                raise Stop(EXIT_INPUT, 'The map file does not exist: ' + mf)
            try:
                with open(mf, 'rb') as f:
                    obj = json.loads(f.read().decode('utf-8-sig'))
            except (OSError, ValueError):
                raise Stop(EXIT_INPUT, 'The map file is not a JSON object of "Mac name": "Windows name": ' + mf)
            if not isinstance(obj, dict) or not all(isinstance(v, str) for v in obj.values()):
                raise Stop(EXIT_INPUT, 'The map file is not a JSON object of "Mac name": "Windows name": ' + mf)
            for k, v in obj.items():
                overrides[k.lower()] = (k, v)
        for item in args.name_map:
            k, eq, v = item.partition('=')
            k = k.strip()
            v = v.strip()
            if not eq or not k or not v:
                raise Stop(EXIT_INPUT, '--name-map must be NAME=WINDOWSNAME: ' + item)
            overrides[k.lower()] = (k, v)
        valid_name = valid_posix_name if posix else valid_target_name
        for k, v in overrides.values():
            if not valid_name(v):
                raise Stop(EXIT_INPUT, 'Not a valid ' + ('folder' if posix else 'Windows folder')
                           + ' name for ' + k + ': "' + v + '"'
                           + (' (empty, "." , "..", a slash, and the names .claude and Library are refused)'
                              if posix else ''))

        report_path = ''
        if args.report:
            report_path = full_path(args.report)
            rp = os.path.dirname(report_path)
            if not rp or not os.path.isdir(rp):
                raise Stop(EXIT_INPUT, 'The folder of the report file does not exist: ' + rp)
            if os.path.isdir(report_path):
                raise Stop(EXIT_INPUT, '--report is a folder, it must be a file: ' + report_path)
            # never over a file (a transcript, a .env, an archive), also not in a dry run
            if os.path.lexists(report_path):
                raise Stop(EXIT_INPUT, '--report names a file that exists already; it is never written over: '
                           + report_path)
            for folder in [projects_root] + desktop_roots(args.desktop_dir, os.path.expanduser('~')):
                if phys_under(rp, folder):
                    raise Stop(EXIT_INPUT, '--report must not be inside the history folder of Claude Code or the '
                                           'data folder of Claude Desktop: ' + report_path)

        seven = find_7zip()
        # The 7-Zip check comes before anything is copied.
        if self.execute and not self.staging_only and not seven:
            info('ERROR: 7-Zip is not installed. Install it and run again:  brew install sevenzip')
            return EXIT_NO_7ZIP

        out_dir = ''
        if self.execute and not self.staging_only:
            if not args.out_dir:
                raise Stop(EXIT_INPUT, '--out-dir is empty.')
            out_dir = full_path(args.out_dir)
            if os.path.isfile(out_dir):
                raise Stop(EXIT_INPUT, '--out-dir is a file: ' + out_dir)
            if not os.path.isdir(out_dir) and not os.path.isdir(os.path.dirname(out_dir)):
                raise Stop(EXIT_INPUT, 'The output folder and the folder that holds it do not exist: ' + out_dir)
            if phys_under(out_dir, projects_root):
                raise Stop(EXIT_INPUT, 'The output folder must not be inside the history folder of Claude Code: '
                           + out_dir)
            self.archive_path = os.path.join(out_dir, 'claude-export-' + stamp + '.7z')
            if os.path.lexists(self.archive_path):
                raise Stop(EXIT_INPUT, 'The archive exists already and is never written over: ' + self.archive_path)

        try:
            self.temp_full = full_path(tempfile.gettempdir())
        except Exception:
            self.temp_full = ''
        if self.execute:
            if args.staging_dir:
                self.staging = full_path(args.staging_dir)
            else:
                self.staging_auto = True
                if not self.temp_full:
                    raise Stop(EXIT_INPUT, 'No temp folder is known; give --staging-dir.')
                self.staging = os.path.join(self.temp_full,
                                            STAGING_PREFIX + stamp + '-' + uuid.uuid4().hex[:8])
            st = self.staging
            if (phys_under(st, source_root) or phys_under(st, projects_root)
                    or phys_under(source_root, st) or phys_under(projects_root, st)):
                raise Stop(EXIT_INPUT, 'The staging folder must not be inside the source folders (or hold them): '
                           + st)
            # The staging folder is removed after the archive is made: an archive inside it would go with it.
            if self.archive_path and phys_under(out_dir, st):
                raise Stop(EXIT_INPUT, 'The output folder must not be the staging folder or inside it (the staging '
                                       'folder is removed when the archive is ready): ' + out_dir)
            if os.path.isfile(st) or os.path.islink(st):
                raise Stop(EXIT_INPUT, '--staging-dir is a file or a link: ' + st)
            if os.path.isdir(st) and os.listdir(st):
                raise Stop(EXIT_INPUT, 'The staging folder is not empty; give a new or an empty folder: ' + st)
            if report_path and phys_under(os.path.dirname(report_path), st):
                raise Stop(EXIT_INPUT, '--report must not be inside the staging folder (it becomes the package): '
                           + report_path)

        # ===== 2. Scan (read only) =====
        self.phase = 'scan'
        info('Synedria export. Source root: ' + root_l + '   History: ' + proj_l)
        if self.execute:
            info('Mode: EXECUTE (files are copied into a staging folder; the source is only read).')
        else:
            info('Mode: DRY RUN (it only reads; nothing is copied or changed).')
        info('Reading the project folders...')

        projects = []
        names, links = child_dirs(source_root)
        for name in names:
            projects.append(Proj(name, posix_join(root_l, name), os.path.join(source_root, name), True))
        for name in links:
            warn('Folder ' + name + ' of the source root is a symbolic link; it is not followed '
                 '(its .env files are not looked for).')

        info('Reading the history folders (listings and the first part of each transcript)...')
        enc_root = enc_path(root_l.rstrip('/')).lower()
        enc_prefix = enc_path(root_l.rstrip('/') + '/').lower()
        outside = {'folders': 0, 'sessions': 0, 'bytes': 0}
        no_project = []
        hnames, hlinks = child_dirs(projects_root)
        for name in hlinks:
            warn('History folder ' + name + ' is a symbolic link; it is not followed and not in the package.')
        for hname in hnames:
            hphys = os.path.join(projects_root, hname)
            hpath = posix_join(proj_l, hname)
            files = walk_files(hphys, False, warn)
            nbytes = sum(f.bytes for f in files)
            transcripts = [f for f in files if TRANSCRIPT_RX.match(f.rel)]
            other_jsonl = [f for f in files if not TRANSCRIPT_RX.match(f.rel) and f.rel.lower().endswith('.jsonl')]
            hlow = hname.lower()
            is_root = hlow in (enc_root, enc_prefix)
            candidate = is_root or hlow.startswith(enc_prefix)
            if not candidate:
                outside['folders'] += 1
                outside['sessions'] += len(transcripts)
                outside['bytes'] += nbytes
                continue

            # The real working folder is inside the transcripts.
            values = []
            scan = transcripts if transcripts else other_jsonl
            for i, t in enumerate(scan):
                read_cwd_values(t.full, hname, values, warn)
                if not transcripts and i + 1 >= 5:
                    break
            match = ''
            for v in values:
                if enc_path(v).lower() != hlow:
                    continue
                if not match:
                    match = v
                    continue
                # Several spellings: the one inside the source root wins.
                if under(v, root_l) and not under(match, root_l):
                    match = v

            owner = None
            cwd = ''
            if match:
                m = posix_trim(match)
                if not under(m, root_l):
                    outside['folders'] += 1
                    outside['sessions'] += len(transcripts)
                    outside['bytes'] += nbytes
                    continue
                if m.lower() == root_l.rstrip('/').lower():
                    no_project.append((hname, len(transcripts), nbytes, ROOT_ITSELF))
                    continue
                for p in projects:
                    if under(m, p.path) and (owner is None or len(p.path) > len(owner.path)):
                        owner = p
                if owner is None:
                    # The project folder is gone from this computer; the conversations are still moved.
                    rest = m[len(root_l.rstrip('/')) + 1:]
                    first = rest.split('/')[0]
                    owner = Proj(first, posix_join(root_l, first), os.path.join(source_root, first), False)
                    owner.git = default_git_info('folder is not on this computer')
                    projects.append(owner)
                cwd = owner.path + m[len(owner.path):]
            elif is_root:
                no_project.append((hname, len(transcripts), nbytes, ROOT_ITSELF))
                continue
            else:
                for p in projects:
                    if hlow == p.enc.lower():
                        owner = p
                        cwd = p.path
                        break
                if owner is None:
                    for p in projects:
                        if not hlow.startswith(p.enc.lower() + '-'):
                            continue
                        if owner is None or len(p.enc) > len(owner.enc):
                            owner = p
                    if owner is not None:
                        warn('History folder ' + hname + ': its working folder was not found in its transcripts. '
                             'It is packed under project ' + owner.name + ' with an empty cwd; the importer keeps '
                             'the rest of its old folder name.')
                if owner is None:
                    no_project.append((hname, len(transcripts), nbytes,
                                       'no project folder matches its name and its transcripts do not say where it worked'))
                    continue
            owner.history.append(Hist(hname, hpath, cwd, len(transcripts), nbytes, files, values))

        info('Looking for .env files (names and sizes only)...')
        for p in projects:
            p.env = walk_files(p.phys, True, warn) if p.exists else []

        info('Reading the Claude Desktop records (cwd and originCwd only)...')
        desk_roots = desktop_roots(args.desktop_dir, home_phys)
        desk_outside = 0
        desk_no_project = 0
        desk_seen = {}
        desk_all = []
        for root in desk_roots:
            accs, _l = child_dirs(root)
            for acc in accs:
                acc_path = os.path.join(root, acc)
                orgs, _l = child_dirs(acc_path)
                for org in orgs:
                    org_path = os.path.join(acc_path, org)
                    try:
                        with os.scandir(org_path) as it:
                            entries = sorted((e for e in it), key=lambda e: e.name)
                    except OSError:
                        warn('A folder could not be read and was skipped: ' + org_path)
                        continue
                    for e in entries:
                        low = e.name.lower()
                        if not (low.startswith('local_') and low.endswith('.json')):
                            continue
                        try:
                            if e.is_symlink() or not e.is_file(follow_symlinks=False):
                                continue
                            st = e.stat(follow_symlinks=False)
                        except OSError:
                            continue
                        rel = 'desktop/' + acc + '/' + org + '/' + e.name
                        rec = DeskRec(rel, os.path.join(org_path, e.name), st.st_size, st.st_mtime)
                        key = rel.lower()
                        if key in desk_seen:
                            # The same record in two data folders (an old install): the newer file is taken.
                            prev = desk_seen[key]
                            warn('The Desktop record ' + e.name + ' exists in two data folders; the newer file is taken.')
                            if rec.mtime > prev.mtime:
                                prev.full = rec.full
                                prev.bytes = rec.bytes
                                prev.mtime = rec.mtime
                            continue
                        desk_seen[key] = rec
                        desk_all.append(rec)
        for rec in desk_all:
            where = read_record_cwd(rec.full, warn)
            if where is None:
                warn('A Desktop record could not be read and was left out: ' + rec.full)
                continue
            rec.where = posix_trim(where) if where else ''

        info('Asking git about each project (read only)...')
        git = find_git()
        for p in projects:
            if p.exists:
                p.git = git_info(git, p.phys, warn)

        # Staging folders that an earlier run left in the temp folder.
        olds = old_staging(self.temp_full, self.staging)

        # A record belongs to the project that holds its folder (the longest path wins).
        for rec in desk_all:
            if not rec.where or not under(rec.where, root_l):
                desk_outside += 1
                continue
            owner = None
            for p in projects:
                if under(rec.where, p.path) and (owner is None or len(p.path) > len(owner.path)):
                    owner = p
            if owner is None:
                desk_no_project += 1
                continue
            owner.desktop.append(rec)

        # Projects of the package: the ones that have something to move.
        selected = []
        idle = []
        not_selected = []
        only_low = [o.lower() for o in only_names]
        for p in projects:
            if not (p.history or p.env or p.desktop):
                idle.append(p)
                continue
            if only_low and p.name.lower() not in only_low:
                not_selected.append(p)
                continue
            selected.append(p)
        for o in only_names:
            if not any(o.lower() == p.name.lower() for p in selected):
                raise Stop(EXIT_INPUT, '--only names a project that has nothing to move or does not exist: ' + o)
        selected.sort(key=lambda p: p.name.lower())

        seen_targets = {}
        for p in selected:
            tn = ''
            ov = overrides.get(p.name.lower())
            if ov:
                tn = ov[1]
            if not tn and p.git['origin']:
                tn = repo_name(p.git['origin'])
            if not valid_name(tn):
                tn = p.name
            if not valid_name(tn):
                raise Stop(EXIT_INPUT, 'Project ' + p.name + ' has no name that ' + ('a Mac' if posix else 'Windows')
                           + ' can hold. Give one with --name-map ' + p.name + '=NAME or --map-file.')
            p.target_name = tn
            p.target_path = join_t(target_root, tn)
            tk = case_key(p.target_path, posix)
            if tk in seen_targets:
                raise Stop(EXIT_INPUT, 'Two projects would go to the same target folder ' + p.target_path + ': '
                           + seen_targets[tk] + ' and ' + p.name + '. Give another name with --name-map or --map-file.')
            seen_targets[tk] = p.name
            for h in p.history:
                if h.cwd:
                    h.target_cwd = join_t(p.target_path, h.cwd[len(p.path):])
                    h.target_name = enc_path(h.target_cwd)
                else:
                    # New project folder name + the rest of the old name after the project part.
                    h.target_cwd = ''
                    h.target_name = enc_path(p.target_path) + h.name[len(p.enc):]
        # Two history folders must never land in one folder on the target.
        seen_hist = {}
        for p in selected:
            for h in p.history:
                hk = case_key(h.target_name, posix)
                if hk in seen_hist:
                    warn('History folders ' + seen_hist[hk] + ' and ' + h.name + ' get the same folder name on the '
                         'target (' + h.target_name + '). The importer never writes over a file, so files with the '
                         'same name are skipped there.')
                else:
                    seen_hist[hk] = h.name

        # The archive must never land inside a project folder of the package or a git checkout.
        if out_dir:
            for p in projects:
                if not p.exists or not (p in selected or p.git['git']):
                    continue
                if phys_under(out_dir, p.phys):
                    raise Stop(EXIT_INPUT, 'The output folder must not be inside a project folder (' + p.name
                               + '): ' + out_dir)

        # ----- path map -----
        map_rows = []
        for p in selected:
            map_rows.append((p.path, p.target_path))
            for h in p.history:
                if posix:
                    map_rows.append((h.path, join_posix(target_home, '.claude/projects/' + h.target_name)))
                else:
                    map_rows.append((h.path, join_target(target_home, '.claude\\projects\\' + h.target_name)))
        map_rows.sort(key=lambda r: (-len(r[0]), r[0].lower(), r[0]))
        froms = [r[0] for r in map_rows]
        unmapped = set()
        for p in selected:
            for h in p.history:
                for v in h.cwd_values:
                    if not is_mapped(v, froms, fold=(source_os == 'macos')):
                        unmapped.add(v)
        unmapped = sorted(unmapped, key=lambda s: (s.lower(), s))

        # ----- the list of files of the package -----
        plan = []
        for p in selected:
            for h in p.history:
                for f in h.files:
                    parts = f.rel.split('/')
                    kind = 'sidecar'
                    # only <UUID>.jsonl is a conversation: agent-*.jsonl and *.orphaned-*.jsonl travel as other files,
                    # and the check on the server asks for conversation ids only
                    if TRANSCRIPT_RX.match(f.rel):
                        kind = 'transcript'
                    elif parts[0].lower() == 'memory' and len(parts) > 1:
                        kind = 'memory'
                    elif len(parts) >= 3 and parts[1].lower() == 'subagents':
                        kind = 'subagent'
                    plan.append({'path': 'projects/' + h.name + '/' + f.rel, 'src': f.full, 'bytes': f.bytes,
                                 'mtime': f.mtime, 'kind': kind, 'project': p.name, 'sha256': ''})
            for d in p.desktop:
                plan.append({'path': d.rel, 'src': d.full, 'bytes': d.bytes, 'mtime': d.mtime,
                             'kind': 'desktop', 'project': p.name, 'sha256': ''})
            for e in p.env:
                plan.append({'path': 'env/' + p.name + '/' + e.rel, 'src': e.full, 'bytes': e.bytes,
                             'mtime': e.mtime, 'kind': 'env', 'project': p.name, 'sha256': ''})
        plan.sort(key=lambda f: f['path'])
        # A name that Windows cannot hold (: \ ? * < > | " a trailing dot or space, con, aux, ...) would make
        # the importer on Windows refuse the WHOLE package: such files are left out and listed instead.
        # A posix target has none of these rules (a colon is a normal letter); only a backslash is left out,
        # because the importer refuses a backslash in a path of the package on every system.
        bad_names = []
        kept = []
        for f in plan:
            fp = f['path']
            if fp.startswith('/') or '/../' in ('/' + fp + '/'):
                raise Stop(EXIT_INPUT, 'A file would get a path that is not allowed in the package: ' + fp)
            if '\\' in fp or (not posix and any(bad_windows_name(part) for part in fp.split('/'))):
                bad_names.append(fp)
                continue
            kept.append(f)
        plan = kept
        if bad_names:
            bad_set = set(bad_names)
            for p in selected:
                p.env = [e for e in p.env if 'env/' + p.name + '/' + e.rel not in bad_set]
                p.desktop = [d for d in p.desktop if d.rel not in bad_set]
                for h in p.history:
                    h.files = [x for x in h.files if 'projects/' + h.name + '/' + x.rel not in bad_set]
        # Sorted by the same key, so that paths that differ only in case (or in the form of a letter) are next to
        # each other. Windows and a Mac (APFS) do not tell them apart: the second file would be lost.
        clash = first_path_collision([f['path'] for f in plan], posix)
        if clash:
            raise Stop(EXIT_INPUT, 'Two files of the package have the same path (' + ('a Mac' if posix else 'Windows')
                       + ' does not tell case apart): ' + clash[1] + ' (and ' + clash[0] + ')')

        # ----- warnings that go into the manifest -----
        for p in selected:
            gi = p.git
            if not p.exists:
                warn('Project ' + p.name + ': its folder is not on this computer any more; only its conversations '
                     'are packed.')
            elif not gi['git']:
                warn('Project ' + p.name + ' is not a git folder: it cannot be cloned on the target, its files are '
                     'only on this computer.')
            elif not gi['origin']:
                warn('Project ' + p.name + ' has no git origin: it cannot be cloned on the target.')
            if gi['git'] and (gi['dirty'] < 0 or gi['ahead'] < 0):
                warn('Project ' + p.name + ': git could not say whether everything is pushed (' + gi['note'] + ').')
            if gi['git'] and gi['origin'] and (gi['ahead'] > 0 or gi['dirty'] > 0 or gi['stashes'] > 0):
                warn('Project ' + p.name + ' has work that is only on this computer: ' + local_work_text(gi) + '.')
            wt = sum(h.sessions for h in p.history if h.worktree)
            if wt > 0:
                warn('Project ' + p.name + ': ' + str(wt) + ' conversations were made in worktree folders that will '
                     'not exist on the target.')
        if outside['folders'] > 0:
            warn(str(outside['folders']) + ' history folders are outside the source root and are not in this package ('
                 + str(outside['sessions']) + ' conversations).')
        if no_project:
            warn(str(len(no_project)) + ' history folders under the source root belong to no project and are not in '
                 'this package (' + str(sum(x[1] for x in no_project)) + ' conversations).')
        if not desk_roots:
            warn('No Claude Desktop data folder was found: the package holds no Desktop records.')
        if unmapped:
            warn(str(len(unmapped)) + ' cwd values in the transcripts have no row in the path map; they stay as '
                 'they are on the target.')
        if bad_names:
            warn(str(len(bad_names)) + ' files were left out of the package: ' + ('the package cannot hold a '
                 'backslash in a name' if posix else 'Windows cannot hold their names') + ' (for example: '
                 + bad_names[0] + '). Rename them on this Mac and export again if they are needed.')

        # ----- totals -----
        tot = {'projects': len(selected), 'historyFolders': 0, 'sessions': 0, 'files': len(plan), 'bytes': 0,
               'desktopRecords': 0, 'envFiles': 0}
        tot_worktree = 0
        tot_hist_bytes = 0
        for p in selected:
            tot['historyFolders'] += len(p.history)
            tot['desktopRecords'] += len(p.desktop)
            tot['envFiles'] += len(p.env)
            for h in p.history:
                tot['sessions'] += h.sessions
                tot_hist_bytes += h.bytes
                if h.worktree:
                    tot_worktree += h.sessions
        tot['bytes'] = sum(f['bytes'] for f in plan)

        # ===== 3. Execute: copy into the staging folder, hash, manifest =====
        staged = 0
        if self.execute:
            if not plan:
                raise Stop(EXIT_INPUT, 'There is nothing to pack: no project under the source root has '
                                       'conversations, Desktop records or .env files.')
            need = int(tot['bytes'] * 1.02) + 10485760
            probe = self.staging
            while probe and not os.path.isdir(probe) and os.path.dirname(probe) != probe:
                probe = os.path.dirname(probe)
            try:
                free = shutil.disk_usage(probe).free
            except OSError:
                free = -1
            if 0 <= free < need:
                raise Stop(EXIT_INPUT, 'Not enough free space for the staging folder ' + self.staging + ': '
                           + fmt_mb(need) + ' MB are needed, ' + fmt_mb(free) + ' MB are free. Give another place '
                           'with --staging-dir. Nothing was copied.')
            self.phase = 'copy'
            if not os.path.isdir(self.staging):
                os.makedirs(self.staging, mode=0o700)
                self.staging_created = True
            if os.name == 'posix':
                try:
                    os.chmod(self.staging, 0o700)
                except OSError:
                    pass
            token = 'synedria-staging ' + uuid.uuid4().hex + ' ' + created_at
            with open(os.path.join(self.staging, MARKER_NAME), 'x', encoding='utf-8', newline='') as f:
                f.write(token)
            self.marker_token = token
            # Second look, on the disk itself: the output folder can be inside the staging folder
            # through a link or another spelling of the path. Nothing is copied yet.
            if self.archive_path and in_marked_folder(self.archive_path, token):
                try:
                    os.remove(os.path.join(self.staging, MARKER_NAME))
                except OSError:
                    pass
                if self.staging_created:
                    try:
                        os.rmdir(self.staging)
                    except OSError:
                        pass
                self.marker_token = ''
                raise Stop(EXIT_INPUT, 'The output folder is inside the staging folder (through a link or another '
                                       'spelling of the path): ' + out_dir + '   Nothing was copied.')
            info('Copying %d files (%s MB) into %s ...' % (len(plan), fmt_mb(tot['bytes']), self.staging))
            done_bytes = 0
            next_note = 268435456
            for f in plan:
                dst = os.path.join(self.staging, *f['path'].split('/'))
                try:
                    digest, n = copy_file(f['src'], dst)
                except OSError as exc:
                    raise Stop(EXIT_COPY, 'copy failed: ' + f['src'] + ' (' + exc.__class__.__name__ + ')')
                try:
                    check = sha256_file(dst)
                except OSError:
                    check = ''
                if check != digest:
                    raise Stop(EXIT_COPY, 'hash check failed, the copy is not equal to what was read: ' + f['src'])
                if n != f['bytes']:
                    if f['kind'] != 'env':
                        warn('A file changed size while it was copied (an open session?): ' + f['path'])
                    else:
                        warn('An .env file changed size while it was copied: ' + f['path'])
                    f['bytes'] = n
                f['sha256'] = digest
                try:
                    os.utime(dst, (f['mtime'], f['mtime']))
                except OSError:
                    pass
                staged += 1
                done_bytes += n
                if done_bytes >= next_note:
                    info('  %d of %d files, %s MB' % (staged, len(plan), fmt_mb(done_bytes)))
                    next_note = done_bytes + 268435456
            tot['bytes'] = sum(f['bytes'] for f in plan)
            info('  %d files copied and checked (SHA-256).' % staged)

        # ----- manifest (also the source of the report) -----
        m_projects = []
        for p in selected:
            hf = []
            for h in sorted(p.history, key=lambda x: (x.name.lower(), x.name)):
                prefix = 'projects/' + h.name + '/'
                hb = sum(f['bytes'] for f in plan if f['kind'] not in ('desktop', 'env') and f['path'].startswith(prefix))
                hf.append({'name': h.name, 'cwd': h.cwd, 'targetCwd': h.target_cwd, 'targetName': h.target_name,
                           'worktree': bool(h.worktree), 'sessions': int(h.sessions), 'bytes': hb})
            env_list = sorted((e.rel for e in p.env), key=lambda s: (s.lower(), s))
            m_projects.append({
                'name': p.name, 'path': p.path, 'git': bool(p.git['git']), 'origin': p.git['origin'],
                'dirty': int(p.git['dirty']), 'ahead': int(p.git['ahead']),
                'targetName': p.target_name, 'targetPath': p.target_path,
                'historyFolders': hf, 'env': env_list, 'desktopRecords': len(p.desktop)})
        m_files = [{'path': f['path'], 'bytes': f['bytes'], 'sha256': f['sha256'], 'kind': f['kind'],
                    'project': f['project']} for f in plan]
        manifest = {
            'format': FORMAT_NAME, 'version': FORMAT_VERSION,
            'createdAt': created_at, 'tool': TOOL_NAME,
            'source': {'os': source_os, 'pathStyle': 'posix', 'computer': source_computer, 'user': source_user,
                       'home': source_home, 'projectsRoot': proj_l, 'root': root_l},
            'target': {'os': 'macos' if posix else 'windows', 'pathStyle': 'posix' if posix else 'windows',
                       'user': target_user, 'home': target_home, 'root': target_root},
            'projects': m_projects,
            'pathMap': [{'from': f, 'to': t} for f, t in map_rows],
            'files': m_files,
            'totals': tot,
            'warnings': [],
            # Conversations that are NOT in this package: opened in the source root itself, or in folders
            # outside it (or in no project folder). The Synedria app shows them as "not transferred".
            'notMoved': {
                'root': root_l,
                'rootSessions': sum(x[1] for x in no_project if x[3] == ROOT_ITSELF),
                'rootFolders': sum(1 for x in no_project if x[3] == ROOT_ITSELF),
                'otherSessions': outside['sessions'] + sum(x[1] for x in no_project if x[3] != ROOT_ITSELF),
                'otherFolders': outside['folders'] + sum(1 for x in no_project if x[3] != ROOT_ITSELF),
            },
        }
        if self.execute:
            manifest['warnings'] = list(self.warnings)
            with open(os.path.join(self.staging, 'manifest.json'), 'xb') as f:
                f.write(manifest_text(manifest).encode('utf-8'))
            if os.name == 'posix':
                try:
                    os.chmod(os.path.join(self.staging, 'manifest.json'), 0o600)
                except OSError:
                    pass
            info('  manifest.json written (%d files listed).' % len(m_files))

        # ===== 4. Archive (7-Zip asks for the password itself) =====
        seven_code = 0
        archive_inside = False
        archive_lost = False
        staging_removed = False
        fail_state = ''
        if self.execute and not self.staging_only:
            self.phase = 'archive'
            if not os.path.isdir(out_dir):
                os.makedirs(out_dir)
            if os.path.lexists(self.archive_path):
                raise Stop(EXIT_INPUT, 'The archive exists already and is never written over: ' + self.archive_path)
            items = ['manifest.json'] + [d for d in ('projects', 'desktop', 'env')
                                         if os.path.isdir(os.path.join(self.staging, d))]
            info('')
            info('7-Zip now asks for a password, two times. Nothing shows while you type.')
            info('This script never sees the password. Without the password the archive cannot be opened.')
            info('')
            seven_code = run_7zip(seven_zip_command(seven, self.archive_path, items), self.staging)
            if seven_code == 0 and os.path.isfile(self.archive_path):
                self.archive_done = True

        # ----- end of the staging folder -----
        if self.execute:
            if self.staging_only:
                # The marker is this script's own file; without it the folder is exactly the package.
                try:
                    os.remove(os.path.join(self.staging, MARKER_NAME))
                except OSError:
                    pass
            elif self.archive_done:
                if in_marked_folder(self.archive_path, self.marker_token):
                    archive_inside = True
                elif own_staging(self.staging, self.marker_token, self.staging_created, self.temp_full):
                    if remove_tree(self.staging):
                        staging_removed = True
                    else:
                        warn('The staging folder could not be removed: ' + self.staging)
                    if not os.path.isfile(self.archive_path):
                        self.archive_done = False
                        archive_lost = True
            else:
                fail_state = clear_failed_staging(self.staging, self.marker_token, self.staging_created,
                                                  self.staging_auto, self.temp_full)
            self.staging_settled = True

        # ===== 5. Report =====
        L = []
        add = L.append
        mode = 'DRY RUN'
        if self.execute and self.staging_only:
            mode = 'STAGING ONLY'
        elif self.execute:
            mode = 'EXPORT'
        add('# Synedria export report: ' + mode)
        add('')
        add('- Created: ' + created_at)
        add('- Source: ' + source_computer + ' (' + source_os + '), user ' + source_user + ', root `' + root_l
            + '`, history `' + proj_l + '`')
        if source_root.replace(os.sep, '/') != root_l or projects_root.replace(os.sep, '/') != proj_l:
            add('- Source folders on this computer: `' + source_root + '`, `' + projects_root + '`')
        add('- Target: ' + ('macos' if posix else 'windows') + ', user ' + target_user + ', home `' + target_home + '`, root `' + target_root + '`')
        if desk_roots:
            add('- Claude Desktop data: %d folder(s), %d records read' % (len(desk_roots), len(desk_all)))
        else:
            add('- Claude Desktop data: no folder found')
        add('')
        add('## Projects')
        add('')
        add('| Project | Conversations | In worktrees | Size MB | Desktop records | Git origin | Commits not pushed '
            '| Changed files | .env | Target path |')
        add('|---|---|---|---|---|---|---|---|---|---|')
        for p in selected:
            s = sum(h.sessions for h in p.history)
            w = sum(h.sessions for h in p.history if h.worktree)
            b = sum(h.bytes for h in p.history)
            gi = p.git
            org = 'not on GitHub'
            if gi['origin']:
                org = gi['origin']
            elif not p.exists:
                org = 'not on GitHub (folder is gone)'
            elif not gi['git']:
                org = 'not on GitHub (not a git folder)'
            ah = '-'
            di = '-'
            if gi['git']:
                ah = str(gi['ahead']) if gi['ahead'] >= 0 else '?'
                di = str(gi['dirty']) if gi['dirty'] >= 0 else '?'
            add('| %s | %d | %d | %s | %d | %s | %s | %s | %d | `%s` |'
                % (p.name, s, w, fmt_mb(b), len(p.desktop), org, ah, di, len(p.env), p.target_path))
        add('| **Total** | **%d** | **%d** | **%s** | **%d** | | | | **%d** | |'
            % (tot['sessions'], tot_worktree, fmt_mb(tot_hist_bytes), tot['desktopRecords'], tot['envFiles']))
        add('')
        add('## Totals')
        add('')
        add('- Projects: %d' % tot['projects'])
        add('- History folders: %d' % tot['historyFolders'])
        add('- Conversations: %d (of them in worktrees: %d)' % (tot['sessions'], tot_worktree))
        add('- Desktop records: %d' % tot['desktopRecords'])
        add('- .env files: %d (names and sizes only; the contents are never shown)' % tot['envFiles'])
        add('- Files in the package: %d, %s MB before packing' % (tot['files'], fmt_mb(tot['bytes'])))
        add('')
        add('## .env files')
        add('')
        any_env = False
        for p in selected:
            for e in sorted(p.env, key=lambda x: (x.rel.lower(), x.rel)):
                any_env = True
                add('- ' + p.name + ': `' + e.rel + '` (' + str(e.bytes) + ' bytes)')
        if not any_env:
            add('- none')
        add('')
        add('## Projects with no git origin')
        add('')
        found = False
        for p in selected:
            if p.git['origin']:
                continue
            found = True
            if not p.exists:
                add('- ' + p.name + ': the folder is not on this computer any more')
            elif not p.git['git']:
                add('- ' + p.name + ': not a git folder')
            else:
                add('- ' + p.name + ': git folder with no origin')
        if not found:
            add('- none')
        add('')
        add('## Projects with work that is only on this computer')
        add('')
        found = False
        for p in selected:
            gi = p.git
            if not p.exists:
                continue
            if not gi['git']:
                found = True
                add('- ' + p.name + ': everything (not a git folder)')
                continue
            if not gi['origin']:
                found = True
                add('- ' + p.name + ': everything (no git origin)')
                continue
            if gi['ahead'] < 0 or gi['dirty'] < 0:
                found = True
                add('- ' + p.name + ': not known (' + gi['note'] + ')')
                continue
            if gi['ahead'] > 0 or gi['dirty'] > 0 or gi['stashes'] > 0:
                found = True
                add('- ' + p.name + ': ' + local_work_text(gi))
        if not found:
            add('- none')
        add('')
        add('"Commits not pushed" counts every local branch (also the branches of worktrees) against the remote '
            'branches that this computer knows. "Changed files" counts the project folder and its worktree folders.')
        add('')
        add('## History folders outside the source root (not in the package)')
        add('')
        add('- %d folders, %d conversations, %s MB' % (outside['folders'], outside['sessions'], fmt_mb(outside['bytes'])))
        if no_project:
            add('')
            add('## History folders under the source root with no project (not in the package)')
            add('')
            for name, sessions, nb, why in no_project:
                add('- `%s`: %d conversations, %s MB; %s' % (name, sessions, fmt_mb(nb), why))
        if not_selected:
            add('')
            add('## Projects left out by --only')
            add('')
            for p in not_selected:
                add('- ' + p.name)
        add('')
        add('## Desktop records that are not in the package')
        add('')
        add('- Outside the source root: %d' % desk_outside)
        add('- Inside the source root but in no project folder: %d' % desk_no_project)
        add('')
        add('## cwd values with no row in the path map')
        add('')
        if not unmapped:
            add('- none')
        else:
            for v in unmapped[:40]:
                add('- `' + v + '`')
            if len(unmapped) > 40:
                add('- ... and %d more' % (len(unmapped) - 40))
        add('')
        if bad_names:
            add('## Files left out: ' + ('names with a backslash' if posix else 'names that Windows cannot hold'))
            add('')
            for fp in bad_names[:40]:
                add('- `' + fp + '`')
            if len(bad_names) > 40:
                add('- ... and %d more' % (len(bad_names) - 40))
            if posix:
                add('- Rename them on this Mac (no backslash) and export again if they are needed.')
            else:
                add('- Rename them on this Mac (no : \\ ? * < > | " , no dot or space at the end, not con, aux, nul, '
                    'com1, lpt1 ...) and export again if they are needed.')
            add('')
        add('## Folders of the source root with nothing to move')
        add('')
        if not idle:
            add('- none')
        else:
            bits = []
            for p in idle:
                t = p.name
                if not p.git['git']:
                    t += ' (not git)'
                elif not p.git['origin']:
                    t += ' (git, no origin)'
                bits.append(t)
            add('- ' + ', '.join(bits))
        if olds:
            add('')
            add('## Staging folders of earlier runs (copies in clear form)')
            add('')
            for d in olds:
                add('- `' + d + '`')
            add('- Runs that did not end, or runs with --staging-only. They hold copies of conversations and of '
                '.env files in clear form. Remove them yourself when you do not need them any more.')
        add('')
        if not posix or (self.execute and not self.staging_only):
            add('## 7-Zip')
            add('')
            if seven:
                add('- found: `' + seven + '`')
            else:
                add('- NOT found. It is needed for the real run. Install it with: `brew install sevenzip`')
            add('')
        add('## Warnings')
        add('')
        if not self.warnings:
            add('- none')
        else:
            for w in self.warnings:
                add('- ' + w)
        add('')
        add('## What was done')
        add('')
        if not self.execute:
            add('- DRY RUN: nothing was copied, packed or changed.')
            if posix:
                add('- Real run: the same command with `--execute`. For a Mac to Mac move add `--staging-only`: '
                    'the package stays a folder (no archive is made).')
            else:
                add('- Real run: the same command with `--execute` (7-Zip asks for the password). A look first: '
                    '`--execute --staging-only`.')
        elif self.staging_only:
            add('- The staging folder was built by copying: `' + self.staging + '` (' + str(staged)
                + ' files and manifest.json).')
            add('- No archive was made. Nothing in the source folders was changed.')
            add('- The staging folder holds copies of the conversations and of the .env files in clear form: remove '
                'it yourself when you are done.')
        else:
            if self.archive_done:
                try:
                    size = os.path.getsize(self.archive_path)
                except OSError:
                    size = 0
                add('- Archive: `' + self.archive_path + '` (' + fmt_mb(size) + ' MB). The password is stored nowhere.')
                if staging_removed:
                    add('- The staging folder was removed: `' + self.staging + '`')
                elif archive_inside:
                    add('- The staging folder was NOT removed, because the archive is inside it: `' + self.staging
                        + '`. Move the archive out of it. The folder holds copies in clear form: then remove it '
                        'yourself.')
                else:
                    add('- The staging folder was NOT removed (it is not this script\'s own temp folder, or its '
                        'marker is missing): `' + self.staging + '`. It holds copies in clear form: remove it yourself.')
            elif archive_lost:
                add('- ERROR: 7-Zip made the archive, but the file is not there any more after the staging folder was '
                    'removed: `' + self.archive_path + '`. There is NO archive. Run again with an output folder that '
                    'is not inside the staging folder.')
            else:
                add('- 7-Zip ended with code %d. No archive was made.' % seven_code)
                if os.path.isfile(self.archive_path):
                    add('- A file with the name of the archive exists, but it is not a complete archive: `'
                        + self.archive_path + '`')
                line = staging_line(fail_state, self.staging)
                if line:
                    add('- ' + line)
            add('- Nothing in the source folders was changed.')
        report = '\n'.join(L) + '\n'

        write_out(report)
        if report_path:
            # mode "x": a file that appeared since the check is never written over
            with open(report_path, 'xb') as f:
                f.write(report.encode('utf-8', 'replace'))
            info('')
            info('Report written: ' + report_path)

        if self.execute and not self.staging_only and not self.archive_done:
            info('')
            if archive_lost:
                info('ERROR: there is no archive: the file is gone after the staging folder was removed: '
                     + self.archive_path)
            else:
                info('ERROR: 7-Zip did not make the archive (code %d).' % seven_code)
                line = staging_line(fail_state, self.staging)
                if line:
                    info(line)
            return EXIT_7ZIP
        return EXIT_OK


def _code_for_phase(phase):
    if phase == 'copy':
        return EXIT_COPY
    if phase == 'archive':
        return EXIT_7ZIP
    return EXIT_INPUT


def main(argv=None):
    run = Run()
    stopped = False
    try:
        code = run.go(argv)
    except Stop as exc:
        info('ERROR: ' + exc.message)
        code = exc.code
    except KeyboardInterrupt:
        stopped = True
        code = _code_for_phase(run.phase)
    except Exception as exc:
        info('ERROR: %s: %s' % (exc.__class__.__name__, exc))
        code = _code_for_phase(run.phase)
    run.finish(stopped)
    return code


def _stop_on_signal(signum, _frame):
    raise KeyboardInterrupt()


if __name__ == '__main__':
    # A closed window (SIGHUP) or a kill (SIGTERM) ends the run like Ctrl+C, so the
    # clean-up of the staging folder runs.
    for _name in ('SIGTERM', 'SIGHUP'):
        if hasattr(signal, _name):
            try:
                signal.signal(getattr(signal, _name), _stop_on_signal)
            except (ValueError, OSError):
                pass
    sys.exit(main())
