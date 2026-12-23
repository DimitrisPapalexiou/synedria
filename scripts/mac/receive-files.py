#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria: receive the files of a project that git does not carry ("files outside git").

  receive-files.py plan  --list files-local.json --side DIR --out files-plan.json --need files-need.txt
  receive-files.py place --list files-local.json --side DIR --staging DIR --out files-result.json

files-local.json is written by the Synedria app on the sending computer:
  {"format": "synedria-files", "version": 1, "computer": "PC", "projects": [
     {"name": "Rook", "target": "/Users/d/dev/rook",
      "files": [[index, "relative/path", bytes, mtime_seconds, "sha256"], ...]}]}
The staging folder holds one file per index (the name is the index only: no path, no non-ASCII name
travels between the computers).

Status of a file on this computer:
  same      the project folder has the same bytes (SHA-256): nothing to do
  new       the project folder has no file there: it goes into the project folder
  differs   the project folder has another version: the copy goes to the side folder
  noFolder  the project folder is not on this computer: the copy goes to the side folder
  denied    this computer cannot read the place: the copy goes to the side folder
  linked    a folder on the way is a link that leads out of the project: the copy goes to the side folder
  unsafe    the path is not a plain relative path (.., an empty part, a .git part): left out
Side folder: <side>/<project name>/<relative path>.

"plan" only reads. "place" never writes over a file: it creates each file (O_EXCL), and checks the
SHA-256 of the copy it received and of the file it wrote.
Python 3.8 or newer, standard library only. ASCII only. Exit code 0 when it ran, 2 on bad input.
"""

import argparse
import errno
import hashlib
import json
import os
import stat
import sys

BUF = 1024 * 1024
NEED = ('new', 'differs', 'noFolder', 'denied', 'linked')
SAMPLE = 25
PROBLEMS = 50


class BadInput(Exception):
    pass


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            b = f.read(BUF)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def safe_rel(rel):
    """A relative path with '/' between the parts, no empty part, no '.' or '..'."""
    if not isinstance(rel, str) or not rel or rel.startswith('/') or '\\' in rel or '\x00' in rel:
        return False
    parts = rel.split('/')
    # never into a .git folder (hooks there would run on the server)
    return all(p and p not in ('.', '..') and p.lower() != '.git' for p in parts)


def safe_name(name):
    return isinstance(name, str) and bool(name) and safe_rel(name) and '/' not in name


def inside(path, root):
    """True when path, after every link, is root or inside it."""
    try:
        p = os.path.realpath(path)
        r = os.path.realpath(root)
    except (OSError, ValueError):
        return False
    return p == r or p.startswith(r.rstrip(os.sep) + os.sep)


def load_list(path):
    try:
        with open(path, 'r', encoding='utf-8-sig') as f:
            data = json.load(f)
    except (OSError, ValueError) as exc:
        raise BadInput('the list cannot be read: %s' % exc)
    if not isinstance(data, dict) or data.get('format') != 'synedria-files' or data.get('version') != 1:
        raise BadInput('not a list of the Synedria app (format synedria-files, version 1)')
    projects = data.get('projects')
    if not isinstance(projects, list):
        raise BadInput('the list has no projects')
    seen_names, seen_idx = set(), set()
    for p in projects:
        if not isinstance(p, dict) or not safe_name(p.get('name')) or not isinstance(p.get('target'), str) \
                or not p['target'].startswith('/') or os.path.normpath(p['target']) != p['target'] \
                or not isinstance(p.get('files'), list):
            raise BadInput('a project of the list is not valid')
        if p['name'].lower() in seen_names:
            raise BadInput('two projects of the list have the same name: %s' % p['name'])
        seen_names.add(p['name'].lower())
        for f in p['files']:
            if not (isinstance(f, list) and len(f) == 5 and isinstance(f[0], int) and isinstance(f[1], str)
                    and isinstance(f[2], int) and isinstance(f[3], (int, float)) and isinstance(f[4], str)
                    and len(f[4]) == 64):
                raise BadInput('a file of the list is not valid (project %s)' % p['name'])
            if f[0] < 0 or f[0] in seen_idx:
                raise BadInput('an index of the list is used twice or is negative: %s' % f[0])
            seen_idx.add(f[0])
    return data


def folder_state(root):
    """'ok', 'noFolder' or 'denied' for the project folder of this computer."""
    try:
        st = os.stat(root)
    except FileNotFoundError:
        return 'noFolder'
    except PermissionError:
        return 'denied'
    except OSError as exc:
        return 'denied' if exc.errno in (errno.EPERM, errno.EACCES) else 'noFolder'
    if not stat.S_ISDIR(st.st_mode):
        return 'noFolder'
    try:
        os.listdir(root)
    except OSError:
        return 'denied'
    return 'ok'


def dest_of(root, rel):
    return os.path.join(root, *rel.split('/'))


def file_status(root, state, rel, size, sha):
    if not safe_rel(rel):
        return 'unsafe'
    if state != 'ok':
        return state
    dest = dest_of(root, rel)
    if not inside(os.path.dirname(dest), root):
        return 'linked'
    try:
        st = os.lstat(dest)
    except FileNotFoundError:
        return 'new'
    except NotADirectoryError:
        return 'differs'
    except OSError:
        return 'denied'
    if not stat.S_ISREG(st.st_mode) or st.st_size != size:
        return 'differs'
    try:
        return 'same' if sha256_file(dest) == sha else 'differs'
    except OSError:
        return 'denied'


def plan(args):
    data = load_list(args.list)
    out = {'ok': True, 'side': args.side, 'computer': data.get('computer', ''), 'projects': []}
    need = []
    for p in data['projects']:
        root = p['target']
        state = folder_state(root)
        counts = dict((k, 0) for k in ('same',) + NEED + ('unsafe',))
        nbytes = dict((k, 0) for k in NEED)
        rows = []
        for idx, rel, size, _mtime, sha in p['files']:
            s = file_status(root, state, rel, size, sha)
            counts[s] += 1
            if s in NEED:
                nbytes[s] += size
                need.append(idx)
                rows.append((size, rel, s))
            elif s == 'unsafe':
                rows.append((-1, rel, s))
        rows.sort(key=lambda r: (-r[0], r[1]))
        out['projects'].append({
            'name': p['name'], 'target': root, 'folder': state, 'files': len(p['files']),
            'counts': counts, 'bytes': nbytes, 'needBytes': sum(nbytes.values()),
            'nested': [n for n in p.get('nested', []) if isinstance(n, str)][:PROBLEMS],
            'envLeftOut': count_of(p, 'envLeftOut'), 'unreadable': count_of(p, 'unreadable'), 'links': count_of(p, 'links'),
            'sample': [{'rel': r[1], 'bytes': max(r[0], 0), 'status': r[2]} for r in rows[:SAMPLE]],
            'side': os.path.join(args.side, p['name'])})
    out['need'] = len(need)
    out['needBytes'] = sum(x['needBytes'] for x in out['projects'])
    write_json(args.out, out)
    with open(args.need, 'w', encoding='ascii', newline='\n') as f:
        for idx in need:
            f.write('%d\n' % idx)
    return 0


def count_of(p, key):
    v = p.get(key, 0)
    return v if isinstance(v, int) and v >= 0 else 0


def copy_new(src, dest, sha, mtime):
    """Creates dest (never over a file) from src, checks its SHA-256. True when the copy is good."""
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    # 600: only the owner reads it (a file outside git can hold a password); a Mac puts every local
    # account in the group "staff". The executable bit is not kept yet.
    fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    ok = False
    try:
        with os.fdopen(fd, 'wb') as out, open(src, 'rb') as inp:
            while True:
                b = inp.read(BUF)
                if not b:
                    break
                out.write(b)
        ok = sha256_file(dest) == sha
    finally:
        if not ok:
            try:
                os.remove(dest)
            except OSError:
                pass
    if ok:
        try:
            os.utime(dest, (mtime, mtime))
        except (OSError, OverflowError, ValueError):
            pass
    return ok


def resolve_staging(folder):
    """The folder that holds the copies: the folder itself, or its only sub folder (scp of some
    systems puts the copied folder inside the target folder)."""
    try:
        names = os.listdir(folder)
    except OSError:
        return folder
    files = [n for n in names if os.path.isfile(os.path.join(folder, n))]
    dirs = [n for n in names if os.path.isdir(os.path.join(folder, n))]
    if not files and len(dirs) == 1:
        return os.path.join(folder, dirs[0])
    return folder


def place(args):
    data = load_list(args.list)
    staging = resolve_staging(args.staging)
    try:
        found = len([n for n in os.listdir(staging) if os.path.isfile(os.path.join(staging, n))])
    except OSError:
        found = 0
    out = {'ok': True, 'side': args.side, 'staging': staging, 'stagingFiles': found, 'projects': []}
    for p in data['projects']:
        root = p['target']
        state = folder_state(root)
        side_root = os.path.join(args.side, p['name'])
        counts = dict((k, 0) for k in ('same', 'placed', 'side', 'unsafe', 'missing', 'changed', 'error'))
        nbytes = {'placed': 0, 'side': 0}
        problems = []
        for idx, rel, size, mtime, sha in p['files']:
            s = file_status(root, state, rel, size, sha)
            if s in ('same', 'unsafe'):
                counts[s] += 1
                if s == 'unsafe':
                    problems.append({'rel': rel, 'why': 'unsafe'})
                continue
            src = os.path.join(staging, str(idx))
            if not os.path.isfile(src):
                counts['missing'] += 1
                problems.append({'rel': rel, 'why': 'missing'})
                continue
            try:
                if sha256_file(src) != sha:
                    # the file changed on the other computer after the list was made
                    counts['changed'] += 1
                    problems.append({'rel': rel, 'why': 'changed'})
                    continue
                dest, kind = dest_of(root, rel), 'placed'
                if s != 'new' or not inside(os.path.dirname(dest), root):
                    dest, kind = dest_of(side_root, rel), 'side'
                    if os.path.lexists(dest):
                        if os.path.isfile(dest) and not os.path.islink(dest) and sha256_file(dest) == sha:
                            counts['side'] += 1
                            nbytes['side'] += size
                        else:
                            counts['error'] += 1
                            problems.append({'rel': rel, 'why': 'sideExists'})
                        continue
                if copy_new(src, dest, sha, mtime):
                    counts[kind] += 1
                    nbytes[kind] += size
                else:
                    counts['error'] += 1
                    problems.append({'rel': rel, 'why': 'hash'})
            except FileExistsError:
                counts['error'] += 1
                problems.append({'rel': rel, 'why': 'exists'})
            except OSError as exc:
                counts['error'] += 1
                problems.append({'rel': rel, 'why': 'os', 'detail': exc.strerror or str(exc)})
        unreadable = count_of(p, 'unreadable')
        good = (counts['missing'] == 0 and counts['error'] == 0 and counts['changed'] == 0
                and counts['unsafe'] == 0 and unreadable == 0)
        if not good:
            out['ok'] = False
        out['projects'].append({'name': p['name'], 'target': root, 'folder': state, 'side': side_root,
                                'counts': counts, 'bytes': nbytes, 'ok': good,
                                'unreadable': unreadable, 'links': count_of(p, 'links'),
                                'problems': problems[:PROBLEMS], 'moreProblems': max(0, len(problems) - PROBLEMS)})
    write_json(args.out, out)
    return 0


def write_json(path, obj):
    tmp = path + '.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(obj, f, ensure_ascii=True, indent=1)
        f.write('\n')
    os.replace(tmp, path)


def main(argv=None):
    ap = argparse.ArgumentParser(description='Receive the files outside git of moved projects.')
    sub = ap.add_subparsers(dest='cmd')
    for name in ('plan', 'place'):
        s = sub.add_parser(name)
        s.add_argument('--list', required=True)
        s.add_argument('--side', required=True)
        s.add_argument('--out', required=True)
        if name == 'plan':
            s.add_argument('--need', required=True)
        else:
            s.add_argument('--staging', required=True)
    args = ap.parse_args(argv)
    if args.cmd not in ('plan', 'place'):
        ap.print_usage(sys.stderr)
        return 2
    if not os.path.isabs(args.side):
        sys.stderr.write('ERROR: --side must be an absolute path\n')
        return 2
    try:
        return plan(args) if args.cmd == 'plan' else place(args)
    except BadInput as exc:
        sys.stderr.write('ERROR: %s\n' % exc)
        return 2


if __name__ == '__main__':
    sys.exit(main())
