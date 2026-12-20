#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria: check on the receiving computer that moved conversations are there and readable.

  verify-transfer.py --ids ID[,ID...] --root DIR [--projects DIR]

For each conversation id it looks for <projects>/*/<id>.jsonl (default projects folder:
~/.claude/projects) and reports, as JSON on stdout:
  found, path, bytes, lines, bad (lines that are not valid JSON), sessionIds (other ids inside),
  missingParents (parentUuid that points to no line), cwdInside / cwdOutside (cwd values under
  --root or not; cwdOutsideValues: up to 5 of the others), first / last timestamp, ok.
ok: lines, no bad line, no missing parent, and the conversation works in --root (cwdInside > 0).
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


def check(path, sid, root):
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
    return r


def main():
    ap = argparse.ArgumentParser(description='Check moved conversations (read only).')
    ap.add_argument('--ids', required=True)
    ap.add_argument('--root', required=True)
    ap.add_argument('--projects', default=os.path.join(os.path.expanduser('~'), '.claude', 'projects'))
    a = ap.parse_args()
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
            r = check(hits[0], sid, a.root)
        except OSError as exc:
            r = {'id': sid, 'found': True, 'path': hits[0], 'ok': False, 'error': str(exc)}
        r['copies'] = len(hits)
        out.append(r)
    json.dump({'ok': all(x.get('ok') for x in out) and bool(out), 'root': a.root, 'list': out}, sys.stdout, indent=1)
    sys.stdout.write('\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
