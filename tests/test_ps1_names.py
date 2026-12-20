#!/usr/bin/env python3
# -*- coding: ascii -*-
"""PowerShell does not tell upper from lower case in names: $L and $l are ONE variable, and a
function "Git" hides git.exe. Both happened (5 Dec 2026: the list of files outside git was
overwritten by a loop over lines; a test helper called itself). This test reads every .ps1 file and
fails when, inside one function (or the script part of a file), two variable names differ only in
case, or a function has the name of a program the code calls.

  python3 -m unittest discover -s tests -p test_ps1_names.py

Runs on any computer (it only reads the files). ASCII only.
"""

import glob
import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP = re.compile(r'[\\/](prototype|video-work|node_modules|\.claude)[\\/]')
SINGLE = re.compile(r"'(?:[^']|'')*'")          # single-quoted text: no variables inside (shell scripts)
COMMENT = re.compile(r'(?m)#.*$')
VAR = re.compile(r'\$(?:script:|global:|local:|private:)?([A-Za-z_][A-Za-z0-9_]*)')
ENV = re.compile(r'\$env:[A-Za-z_][A-Za-z0-9_]*', re.I)
FUNC = re.compile(r'(?mi)^\s*function\s+([A-Za-z0-9_-]+)')
# Automatic variables that the code may write in another case without harm.
AUTO = {'true', 'false', 'null', 'matches', 'args', '_', 'pid', 'home', 'error', 'host', 'input', 'psscriptroot',
        'lastexitcode', 'erroractionpreference', 'outputencoding', 'pscmdlet', 'psboundparameters'}
PROGRAMS = {'git', 'ssh', 'scp', 'python', 'python3', 'node', 'cmd', 'tar', 'robocopy', 'powershell', 'claude', 'npm'}


def ps1_files():
    out = []
    for p in glob.glob(os.path.join(ROOT, '**', '*.ps1'), recursive=True):
        if not SKIP.search(p):
            out.append(p)
    return sorted(out)


def chunks(text):
    """(name, body) for the script part and for each function (a rough split at 'function ')."""
    parts = re.split(r'(?mi)^\s*function\s+([A-Za-z0-9_-]+)', text)
    yield '<script>', parts[0]
    for i in range(1, len(parts), 2):
        yield parts[i], parts[i + 1]


class Ps1Names(unittest.TestCase):

    def test_files_found(self):
        self.assertGreater(len(ps1_files()), 10)

    def test_no_two_variables_that_differ_only_in_case(self):
        bad = []
        for p in ps1_files():
            with open(p, encoding='ascii', errors='replace') as f:
                text = f.read()
            text = COMMENT.sub('', SINGLE.sub("''", text))
            text = ENV.sub('', text)
            for name, body in chunks(text):
                forms = {}
                for v in VAR.findall(body):
                    forms.setdefault(v.lower(), set()).add(v)
                for low, seen in forms.items():
                    if len(seen) > 1 and low not in AUTO:
                        bad.append('%s %s: %s' % (os.path.relpath(p, ROOT), name, ', '.join(sorted(seen))))
        self.assertEqual(bad, [], 'variables that PowerShell takes as one')

    def test_no_function_named_like_a_program(self):
        bad = []
        for p in ps1_files():
            with open(p, encoding='ascii', errors='replace') as f:
                for n in FUNC.findall(f.read()):
                    if n.lower() in PROGRAMS:
                        bad.append('%s: function %s' % (os.path.relpath(p, ROOT), n))
        self.assertEqual(bad, [], 'a function with the name of a program hides the program')


if __name__ == '__main__':
    unittest.main()
