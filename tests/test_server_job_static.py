#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Static checks of the Windows worker of "Move to the server" (app/tools/server-job.ps1) and of
app/lib/servermove.ps1. There is no PowerShell on the Mac where 0.9.2 was written: these checks read the
files only, so that the two rules below are guarded on every computer (the CI runs the real
PowerShell tests on Windows).

  A  GitHub: the real upload runs only when the person checked the box (job.push), never because of
     job.files, and the request must say push = true (a string "false" is not true).
  F  The job folder on the server is made with umask 077 and mkdir -m 700, and every script that runs
     in it starts with umask 077.

  python3 -m unittest discover -s tests -p test_server_job_static.py
"""

import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(*parts, **kw):
    with open(os.path.join(ROOT, *parts), encoding=kw.get('encoding', 'ascii')) as f:
        return f.read().replace('\r\n', '\n')


class ServerJob(unittest.TestCase):
    def setUp(self):
        self.job = read('app', 'tools', 'server-job.ps1')
        self.move = read('app', 'lib', 'servermove.ps1')

    def test_real_push_only_when_the_box_is_checked(self):
        real = [m.start() for m in re.finditer(r"Invoke-PushStep \$true", self.job)]
        self.assertEqual(len(real), 1, 'one real upload, in the prepare step')
        guard = self.job.rfind("if ($job['push'] -eq $true) {", 0, real[0])
        self.assertGreater(guard, 0)
        self.assertNotIn('}', self.job[self.job.index('{', guard) + 1:real[0]].replace("$_.Exception.Message", ''),
                         'the real upload is inside the block of job.push')
        self.assertNotIn("if ($job['files'] -eq $true) {\n      Step 'push'", self.job)
        # every other run of the script is a dry run
        for m in re.finditer(r'Invoke-PushStep (\$\w+)', self.job):
            self.assertIn(m.group(1), ('$true', '$false'))

    def test_the_request_must_ask_for_the_push(self):
        self.assertRegex(self.move, r"\(Get-SynProp \$body 'push' \$false\) -eq \$true")
        self.assertRegex(self.move, r"-and -not \[bool\]\$src\.cloud")
        self.assertIn('push = [bool]$push;', self.move)

    def test_the_real_push_gets_the_list_the_person_saw(self):
        self.assertIn("$argList += @('--execute', '--approved',", self.job)
        self.assertEqual(self.job.count("'--execute'"), 1)
        self.assertRegex(self.move, r"Get-SynApprovedPushList \(\[string\]\(Get-SynProp \$body 'scan' ''\)\)")
        self.assertIn("scan: (job && job.id)", read('app', 'web', 'server.js', encoding='utf-8'))

    def test_grown_conversations_are_looked_for_after_the_import_and_at_every_check(self):
        apply = self.job[self.job.index("if ($phase -eq 'apply') {"):self.job.index("if ($phase -eq 'verify') {")]
        verify = self.job[self.job.index("if ($phase -eq 'verify') {"):self.job.index("if ($phase -eq 'files') {")]
        self.assertGreater(apply.index('Set-GrownSessions'), apply.index("Invoke-RemoteImport 'execute'"))
        self.assertIn('Set-GrownSessions', verify)

    def test_job_folder_is_private(self):
        mk = re.findall(r'"([^"]*mkdir -p[^"]*)"', self.job)
        self.assertTrue(mk)
        for cmd in mk:
            self.assertIn('umask 077 && mkdir -p -m 700', cmd)
        for m in re.finditer(r"\(\"cd '\" \+ \$rd \+ \"' \|\| exit 90\"\)", self.job):
            before = self.job[:m.start()].rstrip().splitlines()[-1].strip()
            self.assertEqual(before, "'umask 077',", 'a script in the job folder starts with umask 077')


if __name__ == '__main__':
    unittest.main()
