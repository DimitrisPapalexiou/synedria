#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria: check on the receiving computer that moved conversations are there and readable.

  verify-transfer.py --ids ID[,ID...] --root DIR [--projects DIR] [--package DIR]

For each conversation id it looks for <projects>/*/<id>.jsonl (default projects folder:
~/.claude/projects) and reports, as JSON on stdout:
  found, path, bytes, lines, bad (lines that are not valid JSON), sessionIds (other ids inside),
  missingParents (parentUuid that points to no line), cwdInside / cwdOutside (cwd values under
  --root or not; cwdOutsideValues: up to 5 of the others), first / last timestamp, ok.
ok: lines, no bad line, no missing parent, and the conversation works in --root (cwdInside > 0).
--package DIR (the package folder of the move, with manifest.json): each conversation is also compared
with its copy in the package. notUpdated: the server file lacks messages of the package (uuid values;
without uuid values: fewer lines, or an older last timestamp). That happens when the server had the
conversation already from an earlier move: the importer never writes over a file, so the newer messages
of this computer did not arrive. packageLines, packageLast, missingMessages tell how much.
With --package an id that could not be compared (no readable manifest, not in it, no copy) has
notCompared true and ok false: nobody knows whether the server has every message.
The top "ok" is false when a conversation is not ok or not updated; "notUpdated" lists those ids.
A few cwd values elsewhere are not a fault: a side note of the Claude app, or a "cd" to another
folder, keeps the folder of the other computer.
It only reads. It never prints the text of a conversation.
Python 3.8 or newer, standard library only. ASCII only.
"""

import argparse
import glob
import json
import os
import re
import sys

ID_RX = re.compile(r'^[0-9a-fA-F-]{8,64}$')


def read_package_copy(path):
    """Lines, uuid values and the last timestamp of the copy of a conversation in the package."""
    lines, uuids, last = 0, set(), ''
    with open(path, 'r', encoding='utf-8', errors='replace') as f:
        for line in f:
            if not line.strip():
                continue
            lines += 1
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if not isinstance(o, dict):
                continue
            u = o.get('uuid')
            if u:
                uuids.add(u)
            t = o.get('timestamp')
            if isinstance(t, str) and t > last:
                last = t
    return lines, uuids, last


def package_files(package):
    """id -> path of its transcript in the package (from manifest.json). {} when there is no package."""
    out = {}
    try:
        with open(os.path.join(package, 'manifest.json'), 'rb') as f:
            m = json.loads(f.read().decode('utf-8-sig'))
    except (OSError, ValueError):
        return out
    for e in m.get('files', []) if isinstance(m, dict) else []:
        if not isinstance(e, dict) or e.get('kind') != 'transcript':
            continue
        parts = str(e.get('path', '')).split('/')
        if len(parts) != 3 or not parts[2].endswith('.jsonl') or '..' in parts or '' in parts:
            continue
        out[parts[2][:-len('.jsonl')]] = os.path.join(package, *parts)
    return out


def compare(r, server_uuids, pkg_path):
    """Adds the comparison with the package copy to the result r of check()."""
    try:
        lines, uuids, last = read_package_copy(pkg_path) if pkg_path else (0, set(), '')
    except OSError:
        lines = 0
    if not lines:
        r['notCompared'] = True
        r['ok'] = False
        return
    r['packageLines'] = lines
    r['packageLast'] = last
    if uuids:
        missing = len(uuids - server_uuids)
    else:
        missing = max(0, lines - r['lines'])
    r['missingMessages'] = missing
    r['notUpdated'] = bool(missing > 0 or (last and r['last'] and r['last'] < last))


def check(path, sid, root, uuids_out=None):
    r = {'id': sid, 'found': True, 'path': path, 'bytes': os.path.getsize(path), 'lines': 0, 'bad': 0,
         'otherIds': 0, 'missingParents': 0, 'cwdInside': 0, 'cwdOutside': 0, 'first': '', 'last': ''}
    uuids, parents, other, outside = set(), [], set(), {}
    rootp = root.rstrip('/') + '/'
    with open(path, 'r', encoding='utf-8', errors='replace') as f:
        for line in f:
            if not line.strip():
                continue
            r['lines'] += 1
            try:
                o = json.loads(line)
            except ValueError:
                r['bad'] += 1
                continue
            if not isinstance(o, dict):
                continue
            s = o.get('sessionId')
            if s and s != sid:
                other.add(s)
            u = o.get('uuid')
            if u:
                uuids.add(u)
            p = o.get('parentUuid')
            if p:
                parents.append(p)
            c = o.get('cwd')
            if isinstance(c, str) and c:
                if c == root.rstrip('/') or c.startswith(rootp):
                    r['cwdInside'] += 1
                else:
                    r['cwdOutside'] += 1
                    outside[c] = outside.get(c, 0) + 1
            t = o.get('timestamp')
            if isinstance(t, str) and t:
                if not r['first'] or t < r['first']:
                    r['first'] = t
                if t > r['last']:
                    r['last'] = t
    r['otherIds'] = len(other)
    r['missingParents'] = sum(1 for p in parents if p not in uuids)
    r['cwdOutsideValues'] = [k for k, _ in sorted(outside.items(), key=lambda kv: -kv[1])[:5]]
    r['ok'] = (r['lines'] > 0 and r['bad'] == 0 and r['missingParents'] == 0 and r['cwdInside'] > 0)
    if uuids_out is not None:
        uuids_out.update(uuids)
    return r


def main():
    ap = argparse.ArgumentParser(description='Check moved conversations (read only).')
    ap.add_argument('--ids', required=True)
    ap.add_argument('--root', required=True)
    ap.add_argument('--projects', default=os.path.join(os.path.expanduser('~'), '.claude', 'projects'))
    ap.add_argument('--package', default='')
    a = ap.parse_args()
    pkg = package_files(a.package) if a.package else {}
    out = []
    for sid in [x.strip() for x in a.ids.split(',') if x.strip()]:
        if not ID_RX.match(sid):
            out.append({'id': sid, 'found': False, 'ok': False, 'error': 'bad id'})
            continue
        hits = sorted(glob.glob(os.path.join(glob.escape(a.projects), '*', sid + '.jsonl')))
        if not hits:
            out.append({'id': sid, 'found': False, 'ok': False})
            continue
        try:
            seen = set()
            r = check(hits[0], sid, a.root, seen)
            if a.package:
                compare(r, seen, pkg.get(sid))
        except OSError as exc:
            r = {'id': sid, 'found': True, 'path': hits[0], 'ok': False, 'error': str(exc)}
        r['copies'] = len(hits)
        out.append(r)
    stale = [x['id'] for x in out if x.get('notUpdated')]
    json.dump({'ok': all(x.get('ok') for x in out) and bool(out) and not stale, 'root': a.root,
               'compared': bool(pkg) and not any(x.get('notCompared') for x in out), 'notUpdated': stale, 'list': out}, sys.stdout, indent=1)
    sys.stdout.write('\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
