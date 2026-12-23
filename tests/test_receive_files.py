#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Tests of scripts/mac/receive-files.py (files outside git, receiving side).

  python3 -m unittest discover -s tests -p test_receive_files.py

Everything happens in a temporary folder. No network. macOS or Linux only (the script runs on the
server); not in tests/run-all.ps1.
"""

import hashlib
import importlib.util
import json
import os
import shutil
import stat
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(os.path.dirname(HERE), 'scripts', 'mac', 'receive-files.py')
spec = importlib.util.spec_from_file_location('receive_files', SCRIPT)
rf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rf)


def sha(b):
    return hashlib.sha256(b).hexdigest()


@unittest.skipIf(sys.platform.startswith('win'), 'receive-files.py runs on the server (macOS or Linux): paths start with "/"')
class ReceiveFiles(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix='synedria-test-files-')
        self.proj = os.path.join(self.tmp, 'dev', 'rook')
        self.side = os.path.join(self.tmp, 'side')
        self.stage = os.path.join(self.tmp, 'stage')
        os.makedirs(self.proj)
        os.makedirs(self.stage)
        self.files = []
        self.idx = 0

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def put(self, rel, data):
        p = os.path.join(self.proj, *rel.split('/'))
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'wb') as f:
            f.write(data)

    def pc(self, rel, data, staged=True, staged_data=None):
        """A file of the PC list (and its copy in the staging folder)."""
        i = self.idx
        self.idx += 1
        self.files.append([i, rel, len(data), 1700000000, sha(data)])
        if staged:
            with open(os.path.join(self.stage, str(i)), 'wb') as f:
                f.write(data if staged_data is None else staged_data)
        return i

    def write_list(self, extra_projects=()):
        lst = {'format': 'synedria-files', 'version': 1, 'computer': 'FAKE-PC',
               'projects': [{'name': 'Rook', 'target': self.proj, 'files': self.files, 'nested': ['sub/'], 'envLeftOut': 2}]
               + list(extra_projects)}
        path = os.path.join(self.tmp, 'files-local.json')
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(lst, f, ensure_ascii=False)
        return path

    def run_plan(self, lst):
        out = os.path.join(self.tmp, 'plan.json')
        need = os.path.join(self.tmp, 'need.txt')
        code = rf.main(['plan', '--list', lst, '--side', self.side, '--out', out, '--need', need])
        with open(out, encoding='utf-8') as f:
            plan = json.load(f)
        with open(need, encoding='ascii') as f:
            idx = [int(x) for x in f.read().split()]
        return code, plan, idx

    def run_place(self, lst):
        out = os.path.join(self.tmp, 'result.json')
        code = rf.main(['place', '--list', lst, '--side', self.side, '--staging', self.stage, '--out', out])
        with open(out, encoding='utf-8') as f:
            return code, json.load(f)

    def test_plan_and_place(self):
        self.put('same.txt', b'same')
        self.put('old/changed.txt', b'server version')
        i_same = self.pc('same.txt', b'same', staged=False)
        i_new = self.pc('video-work/\u03b2\u03af\u03bd\u03c4\u03b5\u03bf.mp4', b'new video bytes')
        i_diff = self.pc('old/changed.txt', b'pc version')
        lst = self.write_list()
        before = os.listdir(self.proj)

        code, plan, need = self.run_plan(lst)
        self.assertEqual(code, 0)
        self.assertEqual(sorted(os.listdir(self.proj)), sorted(before), 'plan writes nothing')
        self.assertFalse(os.path.exists(self.side), 'plan makes no side folder')
        p = plan['projects'][0]
        self.assertEqual(p['folder'], 'ok')
        self.assertEqual(p['counts']['same'], 1)
        self.assertEqual(p['counts']['new'], 1)
        self.assertEqual(p['counts']['differs'], 1)
        self.assertEqual(p['counts']['unsafe'], 0)
        self.assertEqual(sorted(need), sorted([i_new, i_diff]))
        self.assertNotIn(i_same, need)
        self.assertEqual(p['nested'], ['sub/'])
        self.assertEqual(p['envLeftOut'], 2)
        self.assertEqual(p['needBytes'], len(b'new video bytes') + len(b'pc version'))

        code, res = self.run_place(lst)
        self.assertEqual(code, 0)
        self.assertTrue(res['ok'], res)
        c = res['projects'][0]['counts']
        self.assertEqual((c['same'], c['placed'], c['side'], c['unsafe']), (1, 1, 1, 0))
        newp = os.path.join(self.proj, 'video-work', '\u03b2\u03af\u03bd\u03c4\u03b5\u03bf.mp4')
        with open(newp, 'rb') as f:
            self.assertEqual(f.read(), b'new video bytes')
        self.assertEqual(int(os.path.getmtime(newp)), 1700000000, 'the time of the PC is kept')
        if os.name == 'posix':
            self.assertEqual(stat.S_IMODE(os.stat(newp).st_mode), 0o600, 'only the owner can read a placed file')
            self.assertEqual(stat.S_IMODE(os.stat(os.path.join(self.side, 'Rook', 'old', 'changed.txt')).st_mode), 0o600)
        with open(os.path.join(self.proj, 'old', 'changed.txt'), 'rb') as f:
            self.assertEqual(f.read(), b'server version', 'a file of the server is never written over')
        with open(os.path.join(self.side, 'Rook', 'old', 'changed.txt'), 'rb') as f:
            self.assertEqual(f.read(), b'pc version', 'the other version goes to the side folder')

        # A second run adds nothing and writes over nothing.
        code, res2 = self.run_place(lst)
        c2 = res2['projects'][0]['counts']
        self.assertTrue(res2['ok'])
        self.assertEqual((c2['same'], c2['placed'], c2['side']), (2, 0, 1))
        code, plan2, need2 = self.run_plan(lst)
        self.assertEqual(sorted(need2), [i_diff], 'after the move only the side copy is still "differs"')

    def test_copies_one_folder_deeper_are_found(self):
        # scp of some systems makes <target>/files/files: the copies are found there too.
        i = self.pc('a.txt', b'aaa')
        inner = os.path.join(self.stage, 'files')
        os.makedirs(inner)
        os.replace(os.path.join(self.stage, str(i)), os.path.join(inner, str(i)))
        lst = self.write_list()
        code, res = self.run_place(lst)
        self.assertTrue(res['ok'], res)
        self.assertEqual((res['stagingFiles'], res['projects'][0]['counts']['placed']), (1, 1))
        with open(os.path.join(self.proj, 'a.txt'), 'rb') as f:
            self.assertEqual(f.read(), b'aaa')

    def test_changed_and_missing_copy(self):
        self.pc('a.txt', b'list bytes', staged_data=b'other bytes')
        self.pc('b.txt', b'b', staged=False)
        lst = self.write_list()
        code, res = self.run_place(lst)
        self.assertEqual(code, 0)
        self.assertFalse(res['ok'])
        c = res['projects'][0]['counts']
        self.assertEqual((c['changed'], c['missing'], c['placed']), (1, 1, 0))
        self.assertFalse(os.path.exists(os.path.join(self.proj, 'a.txt')))
        whys = sorted(x['why'] for x in res['projects'][0]['problems'])
        self.assertEqual(whys, ['changed', 'missing'])

    def test_no_project_folder_goes_to_side(self):
        missing = os.path.join(self.tmp, 'dev', 'not-cloned')
        i = self.idx
        self.idx += 1
        with open(os.path.join(self.stage, str(i)), 'wb') as f:
            f.write(b'z')
        other = {'name': 'Wool', 'target': missing, 'files': [[i, 'notes/a.md', 1, 1700000000, sha(b'z')]]}
        lst = self.write_list([other])
        code, plan, need = self.run_plan(lst)
        w = [p for p in plan['projects'] if p['name'] == 'Wool'][0]
        self.assertEqual(w['folder'], 'noFolder')
        self.assertEqual(w['counts']['noFolder'], 1)
        self.assertEqual(need, [i])
        code, res = self.run_place(lst)
        self.assertTrue(res['ok'])
        self.assertFalse(os.path.exists(missing), 'no project folder is made')
        self.assertTrue(os.path.isfile(os.path.join(self.side, 'Wool', 'notes', 'a.md')))

    def test_unsafe_paths_are_left_out_and_reported(self):
        self.pc('../escape.txt', b'x')
        self.pc('.git/hooks/post-checkout', b'#!/bin/sh')
        self.pc('sub/.GIT/config', b'x')
        lst = self.write_list()
        code, plan, need = self.run_plan(lst)
        self.assertEqual(plan['projects'][0]['counts']['unsafe'], 3)
        self.assertEqual(need, [])
        code, res = self.run_place(lst)
        self.assertFalse(res['ok'], 'a file left out is a problem, not a quiet success')
        self.assertEqual(res['projects'][0]['counts']['unsafe'], 3)
        self.assertFalse(os.path.exists(os.path.join(self.tmp, 'dev', 'escape.txt')))
        self.assertFalse(os.path.exists(os.path.join(self.proj, '.git')))

    def test_files_this_computer_could_not_read_are_reported(self):
        self.pc('a.txt', b'a')
        path = os.path.join(self.tmp, 'files-local.json')
        lst = {'format': 'synedria-files', 'version': 1, 'computer': 'PC',
               'projects': [{'name': 'Rook', 'target': self.proj, 'files': self.files, 'unreadable': 2, 'links': 1}]}
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(lst, f)
        code, plan, need = self.run_plan(path)
        self.assertEqual((plan['projects'][0]['unreadable'], plan['projects'][0]['links']), (2, 1))
        code, res = self.run_place(path)
        self.assertFalse(res['ok'])
        self.assertEqual(res['projects'][0]['counts']['placed'], 1)
        self.assertEqual(res['projects'][0]['unreadable'], 2)

    @unittest.skipIf(sys.platform.startswith('win'), 'links')
    def test_link_out_of_the_project_goes_to_the_side_folder(self):
        outside = os.path.join(self.tmp, 'outside')
        os.makedirs(outside)
        os.symlink(outside, os.path.join(self.proj, 'link'))
        i = self.pc('link/data.txt', b'data')
        lst = self.write_list()
        code, plan, need = self.run_plan(lst)
        self.assertEqual(plan['projects'][0]['counts']['linked'], 1)
        self.assertEqual(need, [i])
        code, res = self.run_place(lst)
        self.assertTrue(res['ok'], res)
        self.assertEqual(os.listdir(outside), [], 'nothing is written through a link out of the project')
        self.assertTrue(os.path.isfile(os.path.join(self.side, 'Rook', 'link', 'data.txt')))

    @unittest.skipIf(sys.platform.startswith('win'), 'links')
    def test_project_folder_that_is_a_link(self):
        # ~/dev/data-analysis on tango is a link to the cloud drive: files go through it.
        real = os.path.join(self.tmp, 'cloud', 'rea')
        os.makedirs(real)
        linked = os.path.join(self.tmp, 'dev', 'data-analysis')
        os.symlink(real, linked)
        i = self.idx
        self.idx += 1
        with open(os.path.join(self.stage, str(i)), 'wb') as f:
            f.write(b'data')
        lst = self.write_list([{'name': 'data-analysis', 'target': linked, 'files': [[i, 'data/x.csv', 4, 1700000000, sha(b'data')]]}])
        code, res = self.run_place(lst)
        self.assertTrue(res['ok'], res)
        self.assertTrue(os.path.isfile(os.path.join(real, 'data', 'x.csv')))

    def test_bad_list(self):
        p = os.path.join(self.tmp, 'bad.json')
        for text in ('{', '{"format": "x", "version": 1, "projects": []}',
                     '{"format": "synedria-files", "version": 1, "projects": [{"name": "../x", "target": "/a", "files": []}]}',
                     '{"format": "synedria-files", "version": 1, "projects": [{"name": "a", "target": "rel", "files": []}]}',
                     '{"format": "synedria-files", "version": 1, "projects": [{"name": "a", "target": "/a/../b", "files": []}]}',
                     '{"format": "synedria-files", "version": 1, "projects": [{"name": "a", "target": "/a", "files": [[0, "x", 1, 1, "00"]]}]}'):
            with open(p, 'w', encoding='utf-8') as f:
                f.write(text)
            code = rf.main(['plan', '--list', p, '--side', self.side, '--out', os.path.join(self.tmp, 'o.json'),
                            '--need', os.path.join(self.tmp, 'n.txt')])
            self.assertEqual(code, 2, text)

    def test_safe_rel(self):
        for good in ('a', 'a/b.txt', 'video-work/\u03b1 b.mp4', '.claude/settings.local.json'):
            self.assertTrue(rf.safe_rel(good), good)
        for bad in ('', '/a', 'a//b', 'a/../b', '..', './a', 'a\\b', 'a\x00b', '.git/config', 'x/.Git/hooks/a', None):
            self.assertFalse(rf.safe_rel(bad), repr(bad))


if __name__ == '__main__':
    unittest.main()
