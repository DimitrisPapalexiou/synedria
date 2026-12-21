# -*- coding: ascii -*-
"""Synedria: "files outside git" of a project folder, for the copy to another Mac.

A Python port of app/lib/extrafiles.ps1 (Get-SynExtraFiles, New-SynFilesList, Copy-SynXFile). The list
it makes is the format "synedria-files" that scripts/mac/receive-files.py reads on the other computer.

What is listed: the files of a project folder that git does not carry (untracked, ignored, changed, or
staged and not committed). What is left out:
  - .git, node_modules and the other folders that a tool makes again (SKIP_NAMES), at any depth
  - cache folders (a folder that holds a CACHEDIR.TAG file, such as the Rust "target")
  - .claude/worktrees (worktrees move as git branches)
  - nested repositories (listed apart, never copied)
  - links (counted)
  - .env files (".env" and ".env.<something>" but not ".env.example"): they move with the conversations
There is no size limit (the PowerShell code has none).
It only reads the project folders. Python 3.8 or newer, standard library only. ASCII only.
"""

import hashlib
import json
import math
import os
import stat
import subprocess

SKIP_NAMES = ('.git', 'node_modules', '.venv', 'venv', '__pycache__', '.pytest_cache', '.mypy_cache',
              '.next', '.nuxt', '.cache', '.parcel-cache', '.turbo')
SKIP_LOWER = frozenset(n.lower() for n in SKIP_NAMES)
WORKTREES = '.claude/worktrees/'
BUF = 1024 * 1024


class ExtraFiles(object):
    """git: the list came from git. files: list of (rel, full, bytes, mtime). nested: "path/" entries."""

    def __init__(self):
        self.git = False
        self.files = []
        self.nested = []
        self.env_left_out = 0
        self.links = 0
        self.unreadable = 0


def is_env_name(name):
    """".env" or ".env.<something>" (not the template ".env.example"): the same rule as the exporter."""
    n = name.lower()
    if n == '.env':
        return True
    return n.startswith('.env.') and len(n) > 5 and n != '.env.example'


def run_git(repo, args):
    """git with its output read as UTF-8 bytes. Returns (exit code, bytes). -2: git is not installed."""
    cmd = ['git', '-C', repo, '--no-optional-locks', '-c', 'core.quotepath=off'] + list(args)
    env = dict(os.environ)
    env['GIT_TERMINAL_PROMPT'] = '0'
    try:
        proc = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                              env=env, timeout=600)
    except (OSError, subprocess.SubprocessError):
        return -2, b''
    return proc.returncode, proc.stdout


def _split_z(data):
    """The entries of a -z output. A name that is not valid UTF-8 returns None (the caller counts it)."""
    out = []
    for raw in data.split(b'\0'):
        if not raw:
            continue
        try:
            out.append(raw.decode('utf-8'))
        except UnicodeDecodeError:
            out.append(None)
    return out


def walk_files(root, rels, result):
    """Every file under root (relative paths with "/"), without the folders of SKIP_NAMES and without
    following links. Adds to rels; counts links and the folders that could not be read."""
    stack = [(root, '')]
    while stack:
        base, rel_base = stack.pop()
        try:
            entries = list(os.scandir(base))
        except OSError:
            result.unreadable += 1
            continue
        for entry in entries:
            name = entry.name
            rel = rel_base + '/' + name if rel_base else name
            try:
                is_link = entry.is_symlink()
                is_dir = entry.is_dir(follow_symlinks=False)
                links_to_dir = is_link and entry.is_dir()
            except OSError:
                result.unreadable += 1
                continue
            if links_to_dir:
                result.links += 1       # a link to a folder is counted, never followed
            elif is_dir:
                if name.lower() in SKIP_LOWER:
                    continue
                stack.append((os.path.join(base, name), rel))
            else:
                rels.append(rel)


def is_skipped(rel):
    """True when one folder part of the relative path is skipped, or the path is in .claude/worktrees."""
    parts = rel.split('/')
    for part in parts[:-1]:
        if part.lower() in SKIP_LOWER:
            return True
    return rel.lower().startswith(WORKTREES)


def get_extra_files(path):
    """The files outside git of one project folder (an ExtraFiles)."""
    r = ExtraFiles()
    if not path or not os.path.isdir(path):
        return r
    rels = []
    listed = False
    if os.path.exists(os.path.join(path, '.git')):
        # -o: untracked and ignored files (a nested repository comes as one "path/" line); -m: changed files.
        # No --exclude-standard on purpose: ignored files are listed too.
        excl = []
        for n in SKIP_NAMES:
            if n != '.git':
                excl += ['-x', n + '/']
        code, data = run_git(path, ['ls-files', '-z', '-o', '-m'] + excl)
        if code == 0:
            r.git = True
            listed = True
            seen = set()
            for e in _split_z(data):
                if e is None:
                    r.unreadable += 1
                    continue
                if e.endswith('/'):
                    # worktrees of Claude Code are nested repositories too; they move as git branches
                    if not e.lower().startswith(WORKTREES):
                        r.nested.append(e)
                    continue
                if e not in seen:
                    seen.add(e)
                    rels.append(e)
            # staged and not committed (after "git add"): every file that differs from the last commit;
            # a repository with no commit yet: every file in the index
            code, data = run_git(path, ['diff', '--name-only', '-z', '--no-renames', 'HEAD'])
            if code != 0:
                code, data = run_git(path, ['ls-files', '-z', '-c'])
            if code == 0:
                for e in _split_z(data):
                    if e is None:
                        r.unreadable += 1
                    elif e not in seen:
                        seen.add(e)
                        rels.append(e)
    # no git (or git did not answer): every file of the folder
    if not listed:
        walk_files(path, rels, r)

    # cache folders: a folder that holds a CACHEDIR.TAG file
    caches = []
    for rel in rels:
        if rel.lower().endswith('/cachedir.tag'):
            caches.append(rel[:len(rel) - len('CACHEDIR.TAG')].lower())
    for rel in rels:
        if is_skipped(rel):
            continue
        low = rel.lower()
        if any(low.startswith(c) for c in caches):
            continue
        leaf = rel.rsplit('/', 1)[-1]
        if is_env_name(leaf):
            r.env_left_out += 1
            continue
        full = os.path.join(path, *rel.split('/'))
        try:
            st = os.lstat(full)
        except OSError:
            continue        # a changed file that was deleted (git -m lists it too) is not there
        if stat.S_ISLNK(st.st_mode):
            r.links += 1
            continue
        if not stat.S_ISREG(st.st_mode):
            r.links += 1    # a folder with the name of a file, a pipe or a socket: not copied
            continue
        r.files.append((rel, full, int(st.st_size), int(math.floor(st.st_mtime))))
    return r


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            b = f.read(BUF)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def copy_new_file(src, dst):
    """Copies one file, never over a file (O_EXCL). Returns the SHA-256 of what was copied."""
    h = hashlib.sha256()
    fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'wb') as out, open(src, 'rb') as inp:
        while True:
            b = inp.read(BUF)
            if not b:
                break
            h.update(b)
            out.write(b)
    return h.hexdigest()


class FilesList(object):
    """json: the list for the server (text). full: the full path of each index. files, bytes: totals."""

    def __init__(self, text, full, files, nbytes):
        self.json = text
        self.full = full
        self.files = files
        self.bytes = nbytes


def new_files_list(projects, computer):
    """The list for the server (format "synedria-files" of scripts/mac/receive-files.py).

    projects: dicts with name, path (this computer, the real folder), target (the folder on the server).
    Files that cannot be read are counted in "unreadable" and left out; they use no index.
    """
    full = []
    nfiles = 0
    nbytes = 0
    doc = {'format': 'synedria-files', 'version': 1, 'computer': computer, 'projects': []}
    for p in projects:
        if not p:
            continue
        x = get_extra_files(p['path'])
        rows = []
        for rel, path, size, mtime in x.files:
            try:
                digest = sha256_file(path)
            except OSError:
                x.unreadable += 1
                continue
            rows.append([len(full), rel, size, mtime, digest])
            full.append(path)
            nfiles += 1
            nbytes += size
        doc['projects'].append({'name': p['name'], 'target': p['target'], 'git': x.git, 'nested': x.nested,
                                'files': rows, 'envLeftOut': x.env_left_out, 'links': x.links,
                                'unreadable': x.unreadable})
    text = json.dumps(doc, ensure_ascii=True, separators=(',', ':'))
    return FilesList(text, full, nfiles, nbytes)
