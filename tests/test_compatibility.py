"""app/compatibility.json (with which Claude each Synedria was tested), the tables of the READMEs, and the texts about what
leaves this computer: the same words in the Guide page and in the READMEs."""
import html
import json
import os
import re
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
README = {'en': ('README.md', 'not recorded'), 'el': ('README.el.md', 'δεν έχει καταγραφεί')}


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding='utf-8') as f:
        return f.read()


class Compatibility(unittest.TestCase):
    def setUp(self):
        self.versions = json.loads(read('app', 'compatibility.json'))['versions']

    def test_this_version_has_a_line_and_no_version_is_there_twice(self):
        current = re.search(r"\$script:SynVersion = '([0-9.]+)", read('app', 'lib', 'common.ps1')).group(1)
        names = [v['synedria'] for v in self.versions]
        self.assertIn(current, names)
        self.assertEqual(len(names), len(set(names)))

    def test_a_version_of_claude_needs_a_date_and_a_source(self):
        for v in self.versions:
            self.assertEqual(sorted(v), ['claudeCode', 'claudeDesktop', 'date', 'source', 'synedria'])
            for key in ('claudeDesktop', 'claudeCode'):
                if v[key] is not None:
                    self.assertRegex(v[key], r'\A\d+(\.\d+){1,3}\Z')
                    self.assertRegex(v['date'] or '', r'\A\d{4}-\d\d-\d\d\Z')
                    self.assertTrue(v['source'])

    def test_the_tables_of_the_readmes_say_the_same(self):
        for name, empty in README.values():
            rows = re.findall(r'^\| (\d+\.\d+\.\d+) \| (.*?) \| (.*?) \| (.*?) \|$', read(name), re.M)
            want = [(v['synedria'],) + tuple(v[k] or empty for k in ('claudeDesktop', 'claudeCode', 'date')) for v in self.versions]
            self.assertEqual(rows, want, name)

    def test_what_leaves_this_computer_is_the_same_in_the_guide_and_in_the_readmes(self):
        for code, (name, _) in README.items():
            texts = json.loads(read('locales', code + '.json'))
            page = read(name)
            for line in [texts['guide.leaves.lead']] + texts['guide.leaves.list'] + texts['guide.leaves.never']:
                line = html.unescape(re.sub('</?code>', '`', re.sub('</?b>', '**', line)))
                self.assertIn(line, page, name)


if __name__ == '__main__':
    unittest.main()
