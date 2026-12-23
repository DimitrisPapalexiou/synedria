# -*- coding: ascii -*-
"""Tests of scripts/mac/verify-transfer.py --package: a conversation on the server that lacks messages of
the package is "not updated" (a second move: the importer never writes over a file).

FAKE data in a temp folder only. Python 3.8 or newer, standard library only. ASCII only.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(os.path.dirname(HERE), 'scripts', 'mac', 'verify-transfer.py')
SID = '11111111-1111-4111-8111-111111111111'


def line(uuid, parent, ts, cwd='/srv/dev/rook'):
    o = {'type': 'user', 'sessionId': SID, 'cwd': cwd, 'timestamp': ts, 'message': {'role': 'user', 'content': 'x'}}
    if uuid:
        o['uuid'] = uuid
        o['parentUuid'] = parent
    return json.dumps(o)


class VerifyPackage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix='synverify-')
        self.projects = os.path.join(self.tmp, 'projects')
        self.pkg = os.path.join(self.tmp, 'pkg')
        os.makedirs(os.path.join(self.projects, '-srv-dev-rook'))
        os.makedirs(os.path.join(self.pkg, 'projects', 'C--dev-rook'))
        with open(os.path.join(self.pkg, 'manifest.json'), 'w') as f:
            json.dump({'files': [{'kind': 'transcript', 'path': 'projects/C--dev-rook/%s.jsonl' % SID}]}, f)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def put(self, server_lines, pkg_lines):
        with open(os.path.join(self.projects, '-srv-dev-rook', SID + '.jsonl'), 'w') as f:
            f.write('\n'.join(server_lines) + '\n')
        with open(os.path.join(self.pkg, 'projects', 'C--dev-rook', SID + '.jsonl'), 'w') as f:
            f.write('\n'.join(pkg_lines) + '\n')

    def run_it(self, package=True):
        argv = [sys.executable, SCRIPT, '--ids', SID, '--root', '/srv/dev', '--projects', self.projects]
        if package:
            argv += ['--package', self.pkg]
        r = subprocess.run(argv, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_same_copy_is_ok(self):
        L = [line('a', None, '2026-12-01T10:00:00Z'), line('b', 'a', '2026-12-01T10:01:00Z')]
        self.put(L, L)
        d = self.run_it()
        self.assertTrue(d['ok'])
        self.assertTrue(d['compared'])
        self.assertEqual(d['notUpdated'], [])
        self.assertFalse(d['list'][0]['notUpdated'])

    def test_newer_messages_in_the_package_are_not_updated(self):
        old = [line('a', None, '2026-12-01T10:00:00Z'), line('b', 'a', '2026-12-01T10:01:00Z')]
        new = old + [line('c%d' % i, 'b', '2026-12-02T10:0%d:00Z' % i) for i in range(5)]
        self.put(old, new)
        d = self.run_it()
        self.assertFalse(d['ok'])
        self.assertEqual(d['notUpdated'], [SID])
        x = d['list'][0]
        self.assertTrue(x['ok'])                 # the server copy itself is readable
        self.assertTrue(x['notUpdated'])
        self.assertEqual(x['missingMessages'], 5)
        self.assertEqual(x['packageLines'], 7)
        self.assertEqual(x['lines'], 2)

    def test_more_on_the_server_is_not_a_problem(self):
        # The conversation went on on the server after the first move; the package adds nothing new.
        old = [line('a', None, '2026-12-01T10:00:00Z'), line('b', 'a', '2026-12-01T10:01:00Z')]
        self.put(old + [line('s', 'b', '2026-12-03T10:00:00Z')], old)
        d = self.run_it()
        self.assertTrue(d['ok'])
        self.assertEqual(d['notUpdated'], [])

    def test_without_uuid_values_lines_and_time_decide(self):
        old = [line('', None, '2026-12-01T10:00:00Z')]
        self.put(old, old + [line('', None, '2026-12-02T10:00:00Z')])
        d = self.run_it()
        self.assertEqual(d['notUpdated'], [SID])

    def assert_not_compared(self, d):
        self.assertFalse(d['ok'])
        self.assertFalse(d['compared'])
        self.assertFalse(d['list'][0]['ok'])
        self.assertTrue(d['list'][0]['notCompared'])

    def test_what_cannot_be_compared_is_not_ok(self):
        L = [line('a', None, '2026-12-01T10:00:00Z'), line('b', 'a', '2026-12-01T10:01:00Z')]
        self.put(L[:1], L)
        man = os.path.join(self.pkg, 'manifest.json')
        with open(man) as f:
            good = f.read()
        for text in ('{broken', json.dumps({'files': []})):          # broken manifest; id not in it
            with open(man, 'w') as f:
                f.write(text)
            self.assert_not_compared(self.run_it())
        with open(man, 'w') as f:
            f.write(good)
        copy = os.path.join(self.pkg, 'projects', 'C--dev-rook', SID + '.jsonl')
        with open(copy, 'w'):                                         # an empty copy
            pass
        self.assert_not_compared(self.run_it())
        os.remove(copy)                                               # no copy in the package
        self.assert_not_compared(self.run_it())
        os.remove(man)                                                # no package at all
        self.assert_not_compared(self.run_it())

    def test_without_the_package_nothing_is_compared(self):
        old = [line('a', None, '2026-12-01T10:00:00Z')]
        self.put(old, old + [line('b', 'a', '2026-12-02T10:00:00Z')])
        d = self.run_it(package=False)
        self.assertTrue(d['ok'])
        self.assertFalse(d['compared'])
        self.assertNotIn('notUpdated', d['list'][0])


if __name__ == '__main__':
    unittest.main()
