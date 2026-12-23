# -*- coding: ascii -*-
"""Tests of scripts/mac/export-for-windows.py (the Mac -> PC exporter).

Run from the repository folder (Windows or macOS):

    python -I -X utf8 -m unittest discover -s tests -p "test_export_for_windows.py" -v

Everything here is FAKE data: a fake Mac tree (projects in .../Users/dorothea/dev,
history in .../Users/dorothea/.claude/projects, Desktop records in
.../Library/Application Support/Claude) made in new folders "syn-m2p-*" under the
system temp folder and removed at the end. The transcripts hold posix paths as
strings (/Users/dorothea/dev/rook) and every root is passed explicitly, with
--source-root-as / --projects-root-as for the posix spelling. 7-Zip is never
run: a stand-in records the argument line. No network is used.

Python 3.8 or newer, standard library only. ASCII only (Greek is written as \\u escapes).
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
SCRIPT = os.path.join(REPO, 'scripts', 'mac', 'export-for-windows.py')
IMPORTER = os.path.join(REPO, 'scripts', 'mac', 'import-from-windows.py')
TEMP_PREFIX = 'syn-m2p-'


def load(path, name):
    sys.dont_write_bytecode = True      # no __pycache__ next to the script
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


exp = load(SCRIPT, 'synedria_export_for_windows')
imp = load(IMPORTER, 'synedria_import_from_windows_m2p')

GIT = shutil.which('git')

MAC_HOME = '/Users/dorothea'
MAC_ROOT = MAC_HOME + '/dev'
MAC_PROJECTS = MAC_HOME + '/.claude/projects'
WIN_HOME = 'C:\\Users\\workplace'
WIN_ROOT = 'C:\\_works'
WIN_PROJECTS = WIN_HOME + '\\.claude\\projects'

GREEK_HELLO = '\u0393\u03b5\u03b9\u03b1 \u03c3\u03bf\u03c5'

SID1 = '11111111-1111-4111-8111-111111111111'   # rook
SID2 = '22222222-2222-4222-8222-222222222222'   # rook, worktree
SID3 = '33333333-3333-4333-8333-333333333333'   # pathfinders
SID4 = '44444444-4444-4444-8444-444444444444'   # rook-docs, no cwd in the transcript
SID5 = '55555555-5555-4555-8555-555555555555'   # bento (not git)
SID6 = '66666666-6666-4666-8666-666666666666'   # gone (folder not on the Mac)
SID7 = '77777777-7777-4777-8777-777777777777'   # outside the source root
SID8 = '88888888-8888-4888-8888-888888888888'   # the source root itself
SID9 = '99999999-9999-4999-8999-999999999999'   # my/app (name looks like my-app)

# Obvious fake values. The tests assert that they are never printed or packed where they must not be.
ENV_SECRETS = ('FAKE_ENV_SECRET_M2P_AAA', 'FAKE_ENV_SECRET_M2P_BBB', 'FAKE_ENV_SECRET_M2P_CCC')
DECOY_SECRET = 'FAKE_DECOY_SECRET_M2P_DDD'
ORIGIN_TOKEN = 'FAKE_ORIGIN_TOKEN_M2P_EEE'

MAP = {'rook': 'Rook', 'bento': 'Bento', 'pathfinders': 'magazines'}

# .env.sample, .env.template and .env.dist ARE packed, as by the Windows exporter (only .env.example is left out).
ENV_DECOYS = ('.env.example', '.envrc', 'my.env',
              'node_modules/pkg/.env', '.venv/.env', 'venv/.env', '__pycache__/.env', 'dist/.env',
              'build/.env', '.next/.env', '.cache/.env', 'target/.env', '.claude/worktrees/w1/.env',
              'sub/node_modules/.env')


def J(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(',', ':')).encode('utf-8')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def write(path, data):
    folder = os.path.dirname(path)
    if not os.path.isdir(folder):
        os.makedirs(folder)
    with open(path, 'wb') as f:
        f.write(data)


def tree(root):
    """Every folder and file under root, with size and SHA-256 of the files."""
    result = {}
    for base, dirs, files in os.walk(root):
        for d in dirs:
            result[os.path.relpath(os.path.join(base, d), root).replace(os.sep, '/') + '/'] = 'dir'
        for name in files:
            p = os.path.join(base, name)
            result[os.path.relpath(p, root).replace(os.sep, '/')] = (os.path.getsize(p), sha(read(p)))
    return result


def git(folder, *args):
    hooks = os.path.join(folder, os.pardir, 'no-hooks')
    cmd = [GIT, '-C', folder, '-c', 'user.name=Synedria Test', '-c', 'user.email=test@example.invalid',
           '-c', 'commit.gpgsign=false', '-c', 'init.defaultBranch=main',
           '-c', 'core.hooksPath=' + os.path.abspath(hooks)] + list(args)
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)


# --- the fake Mac ------------------------------------------------------------

def line_title(sid):
    return {"type": "custom-title", "customTitle": GREEK_HELLO, "sessionId": sid}


def line_user(sid, cwd):
    return {"parentUuid": None, "type": "user", "message": {"role": "user", "content": GREEK_HELLO + ' open ' + cwd},
            "uuid": "u1", "timestamp": "2026-11-20T10:00:00.000Z", "cwd": cwd, "sessionId": sid}


class FakeMac(object):
    """Paths of one fake Mac tree."""

    def __init__(self, base, with_git=True):
        self.base = base
        self.mac = os.path.join(base, 'mac')
        self.src = os.path.join(self.mac, 'Users', 'dorothea', 'dev')
        self.projects = os.path.join(self.mac, 'Users', 'dorothea', '.claude', 'projects')
        self.desk = os.path.join(self.mac, 'Users', 'dorothea', 'Library', 'Application Support', 'Claude')
        self.org = os.path.join(self.desk, 'claude-code-sessions', 'acc-1', 'org-1')
        self.rook = os.path.join(self.src, 'rook')
        self.worktree = os.path.join(base, 'wt', 'rook-fix')
        self.with_git = bool(with_git and GIT)
        self._build()

    def hist(self, name, rel, data):
        write(os.path.join(self.projects, name, *rel.split('/')), data)

    def _build(self):
        os.makedirs(os.path.join(self.base, 'no-hooks'))
        r = self.rook
        write(os.path.join(r, 'README.md'), b'rook\n')
        write(os.path.join(r, '.env'), ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'))
        write(os.path.join(r, '.env.production'), ('TOKEN=' + ENV_SECRETS[1] + '\n').encode('ascii'))
        write(os.path.join(r, 'sub', '.env.local'), ('PASSWORD=' + ENV_SECRETS[2] + '\n').encode('ascii'))
        write(os.path.join(r, 'sub', '.DS_Store'), b'finder')
        for rel in ENV_DECOYS:
            write(os.path.join(r, *rel.split('/')), ('DECOY=' + DECOY_SECRET + '\n').encode('ascii'))
        write(os.path.join(self.src, 'bento', 'README.md'), b'bento\n')
        os.makedirs(os.path.join(self.src, 'pathfinders'))
        os.makedirs(os.path.join(self.src, 'notes'))
        os.makedirs(os.path.join(self.src, 'my', 'app'))
        os.makedirs(os.path.join(self.src, 'my-app'))
        if self.with_git:
            git(r, 'init', '-q')
            git(r, 'remote', 'add', 'origin', 'https://fakeuser:' + ORIGIN_TOKEN + '@github.com/OWNER/rook.git')
            git(r, 'commit', '-q', '--allow-empty', '-m', 'one')
            git(r, 'worktree', 'add', '-q', '-b', 'fix', self.worktree)
            write(os.path.join(self.worktree, 'wip.txt'), b'work in progress\n')
            write(os.path.join(r, '.git', '.env'), ('DECOY=' + DECOY_SECRET + '\n').encode('ascii'))
            p = os.path.join(self.src, 'pathfinders')
            git(p, 'init', '-q')
            git(p, 'remote', 'add', 'origin', 'git@github.com:OWNER/pathfinders.git')

        h = '-Users-dorothea-dev-'
        self.hist(h + 'rook', SID1 + '.jsonl', b'\n'.join([
            J(line_title(SID1)), J(line_user(SID1, MAC_ROOT + '/rook')),
            J(line_user(SID1, MAC_ROOT + '/rook/src')), J(line_user(SID1, MAC_HOME + '/other/x'))]) + b'\n')
        self.hist(h + 'rook', SID1 + '/subagents/agent-a.jsonl', J(line_user(SID1, MAC_ROOT + '/rook')) + b'\n')
        self.hist(h + 'rook', SID1 + '/tool-results/out.txt', b'tool output\r\n')
        self.hist(h + 'rook', 'memory/MEMORY.md', ('- ' + GREEK_HELLO + '\n').encode('utf-8'))
        self.hist(h + 'rook', '.DS_Store', b'finder')
        self.hist(h + 'rook--claude-worktrees-fix-1', SID2 + '.jsonl',
                  J(line_user(SID2, MAC_ROOT + '/rook/.claude/worktrees/fix-1')) + b'\n')
        self.hist(h + 'rook-docs', SID4 + '.jsonl', J(line_title(SID4)) + b'\n')
        self.hist(h + 'pathfinders', SID3 + '.jsonl', J(line_user(SID3, MAC_ROOT + '/pathfinders')) + b'\n')
        self.hist(h + 'bento', SID5 + '.jsonl', J(line_user(SID5, MAC_ROOT + '/bento')) + b'\n')
        self.hist(h + 'gone', SID6 + '.jsonl', J(line_user(SID6, MAC_ROOT + '/gone')) + b'\n')
        self.hist(h + 'my-app', SID9 + '.jsonl', J(line_user(SID9, MAC_ROOT + '/my/app')) + b'\n')
        self.hist('-Users-dorothea-other', SID7 + '.jsonl', J(line_user(SID7, MAC_HOME + '/other')) + b'\n')
        self.hist('-Users-dorothea-dev', SID8 + '.jsonl', J(line_user(SID8, MAC_ROOT)) + b'\n')

        def rec(sid, **kw):
            obj = {"sessionId": "local_" + sid, "cliSessionId": sid, "title": GREEK_HELLO,
                   "bridgeSessionIds": ["bridge-1"]}
            obj.update(kw)
            write(os.path.join(self.org, 'local_' + sid + '.json'), J(obj))
        rec(SID1, cwd=MAC_ROOT + '/rook', originCwd=MAC_ROOT + '/rook')
        rec(SID2, cwd=MAC_ROOT + '/rook/.claude/worktrees/fix-1')
        rec(SID3, cwd=MAC_ROOT + '/rook', originCwd=MAC_ROOT + '/pathfinders')
        rec(SID7, cwd=MAC_HOME + '/other', originCwd='')
        rec(SID8, cwd=MAC_ROOT)
        write(os.path.join(self.org, 'archived-sessions.idx'), b'idx')
        write(os.path.join(self.org, 'deleted_' + SID4), b'x')

    def args(self, *more):
        return ['--source-root', self.src, '--source-root-as', MAC_ROOT,
                '--projects-root', self.projects, '--projects-root-as', MAC_PROJECTS,
                '--desktop-dir', self.desk, '--source-home', MAC_HOME, '--source-user', 'dorothea',
                '--source-computer', 'tango-fake', '--target-user', 'workplace',
                '--target-root', 'C:\\_works'] + list(more)


SHARED = {}


def setUpModule():
    base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
    SHARED['base'] = base
    SHARED['mac'] = FakeMac(base)
    SHARED['tools'] = os.path.join(base, 'tools')
    os.makedirs(SHARED['tools'])
    SHARED['map'] = os.path.join(base, 'maps', 'tango.json')
    write(SHARED['map'], json.dumps(MAP).encode('ascii'))
    SHARED['fake7z'] = os.path.join(SHARED['tools'], 'fake-7zz')
    write(SHARED['fake7z'], b'not 7-Zip, a stand-in made by the tests\n')
    SHARED['no7z'] = os.path.join(SHARED['tools'], 'no-such-7zz')


def remove_fake_tree(folder):
    """Remove one of OUR fake folders. git makes its object files read-only on Windows."""
    if not folder or not os.path.basename(folder).startswith(TEMP_PREFIX):
        return

    def again(func, path, _exc):
        try:
            os.chmod(path, stat.S_IWRITE | stat.S_IREAD)
            func(path)
        except OSError:
            pass
    if sys.version_info >= (3, 12):
        shutil.rmtree(folder, onexc=again)
    else:
        shutil.rmtree(folder, onerror=again)


def tearDownModule():
    remove_fake_tree(SHARED.get('base'))


def run_main(argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = exp.main(argv)
    return code, out.getvalue(), err.getvalue()


class TempCase(unittest.TestCase):
    """A new folder syn-m2p-* per test; the temp folder of the exporter points into it."""

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.fake_temp = os.path.join(self.dir, 'temp')
        os.makedirs(self.fake_temp)
        self._old_tempdir = tempfile.tempdir
        tempfile.tempdir = self.fake_temp
        self._old_env = os.environ.get('SYNEDRIA_7Z_PATH')
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['no7z']
        self._patches = []
        self.mac = SHARED['mac']
        self.texts = []

    def tearDown(self):
        for name, old in reversed(self._patches):
            setattr(exp, name, old)
        tempfile.tempdir = self._old_tempdir
        if self._old_env is None:
            os.environ.pop('SYNEDRIA_7Z_PATH', None)
        else:
            os.environ['SYNEDRIA_7Z_PATH'] = self._old_env
        # every text this test saw: no secret in it
        for t in self.texts:
            for s in ENV_SECRETS + (DECOY_SECRET, ORIGIN_TOKEN):
                self.assertNotIn(s, t)
        remove_fake_tree(self.dir)

    def patch(self, name, value):
        self._patches.append((name, getattr(exp, name)))
        setattr(exp, name, value)

    def run_exp(self, *argv):
        code, out, err = run_main(list(argv))
        self.texts.extend([out, err])
        return code, out, err

    def staging_only(self, *more, **kw):
        stage = os.path.join(self.dir, kw.get('name', 'stage'))
        code, out, err = self.run_exp(*self.mac.args('--execute', '--staging-only', '--staging-dir', stage,
                                                     '--out-dir', os.path.join(self.dir, 'out'), *more))
        self.assertEqual(code, 0, err)
        manifest_bytes = read(os.path.join(stage, 'manifest.json'))
        self.texts.append(manifest_bytes.decode('utf-8'))
        return stage, json.loads(manifest_bytes.decode('utf-8')), out, err

    def staged_secret_free(self, stage):
        for base, _dirs, files in os.walk(stage):
            for name in files:
                data = read(os.path.join(base, name))
                self.assertNotIn(DECOY_SECRET.encode('ascii'), data)
                self.assertNotIn(ORIGIN_TOKEN.encode('ascii'), data)


def section(report, title):
    """Lines of one '## title' section of the report."""
    lines = report.split('\n')
    start = lines.index('## ' + title)
    out = []
    for line in lines[start + 1:]:
        if line.startswith('## '):
            break
        if line:
            out.append(line)
    return out


# ---------------------------------------------------------------------------

class DryRun(TempCase):

    def test_cli_dry_run_writes_nothing(self):
        before = tree(SHARED['base'])
        env = dict(os.environ)
        env.update({'PYTHONIOENCODING': 'utf-8', 'PYTHONDONTWRITEBYTECODE': '1',
                    'TMP': self.fake_temp, 'TEMP': self.fake_temp, 'TMPDIR': self.fake_temp,
                    'SYNEDRIA_7Z_PATH': SHARED['no7z']})
        before_own = tree(self.dir)
        r = subprocess.run([sys.executable, '-I', '-X', 'utf8', SCRIPT] + self.mac.args(
            '--out-dir', os.path.join(self.dir, 'out'), '--map-file', SHARED['map']),
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL, env=env, timeout=300)
        # Windows turns "\n" of a text stream into "\r\n"; the Mac does not.
        out = r.stdout.decode('utf-8').replace('\r\n', '\n')
        err = r.stderr.decode('utf-8').replace('\r\n', '\n')
        self.texts.extend([out, err])
        self.assertEqual(r.returncode, 0, err)
        self.assertTrue(out.startswith('# Synedria export report: DRY RUN\n'))
        self.assertEqual(tree(SHARED['base']), before)
        self.assertEqual(tree(self.dir), before_own)
        self.assertIn('- DRY RUN: nothing was copied, packed or changed.', out)
        self.assertIn('NOT found', '\n'.join(section(out, '7-Zip')))
        self.assertIn('brew install sevenzip', out)

    def test_report_file_and_sections(self):
        report = os.path.join(self.dir, 'report.md')
        before = tree(SHARED['base'])
        code, out, err = self.run_exp(*self.mac.args('--report', report, '--map-file', SHARED['map']))
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(SHARED['base']), before)
        self.assertEqual(read(report).decode('utf-8'), out)
        self.assertNotIn(b'\r', read(report))
        heads = [l for l in out.split('\n') if l.startswith('## ')]
        self.assertEqual(heads, [
            '## Projects', '## Totals', '## .env files', '## Projects with no git origin',
            '## Projects with work that is only on this computer',
            '## History folders outside the source root (not in the package)',
            '## History folders under the source root with no project (not in the package)',
            '## Desktop records that are not in the package', '## cwd values with no row in the path map',
            '## Folders of the source root with nothing to move', '## 7-Zip', '## Warnings', '## What was done'])
        rows = section(out, 'Projects')
        self.assertEqual(rows[0], '| Project | Conversations | In worktrees | Size MB | Desktop records | Git origin '
                                  '| Commits not pushed | Changed files | .env | Target path |')
        rook = [r for r in rows if r.startswith('| rook |')][0]
        self.assertIn('`C:\\_works\\Rook`', rook)
        self.assertTrue(rows[-1].startswith('| **Total** | **7** | **1** |'))
        self.assertEqual(section(out, 'Desktop records that are not in the package'),
                         ['- Outside the source root: 1', '- Inside the source root but in no project folder: 1'])
        self.assertEqual(section(out, 'cwd values with no row in the path map'), ['- `/Users/dorothea/other/x`'])
        self.assertEqual(section(out, 'Folders of the source root with nothing to move'),
                         ['- my-app (not git), notes (not git)'])
        envs = section(out, '.env files')
        self.assertEqual(envs, ['- rook: `.env` (%d bytes)' % len('API_KEY=' + ENV_SECRETS[0] + '\n'),
                                '- rook: `.env.production` (%d bytes)' % len('TOKEN=' + ENV_SECRETS[1] + '\n'),
                                '- rook: `sub/.env.local` (%d bytes)' % len('PASSWORD=' + ENV_SECRETS[2] + '\n')])
        self.assertIn('- 1 folders, 1 conversations,', '\n'.join(section(
            out, 'History folders outside the source root (not in the package)')))

    def test_only(self):
        code, out, err = self.run_exp(*self.mac.args('--only', 'rook'))
        self.assertEqual(code, 0, err)
        self.assertEqual([r.split(' | ')[0] for r in section(out, 'Projects')[2:-1]], ['| rook'])
        # folder order, then the project whose folder is gone (found from its conversations)
        self.assertEqual(section(out, 'Projects left out by --only'),
                         ['- bento', '- my', '- pathfinders', '- gone'])
        code, out, err = self.run_exp(*self.mac.args('--only', 'bento,ROOK'))
        self.assertEqual(code, 0, err)
        self.assertEqual([r.split(' | ')[0] for r in section(out, 'Projects')[2:-1]], ['| bento', '| rook'])


class Manifest(TempCase):

    def test_keys_and_values(self):
        stage, m, _out, _err = self.staging_only('--map-file', SHARED['map'])
        self.assertEqual(list(m.keys()), ['format', 'version', 'createdAt', 'tool', 'source', 'target', 'projects',
                                          'pathMap', 'files', 'totals', 'warnings', 'notMoved'])
        # One conversation opened in the source root itself, one in a folder outside it: counted as
        # conversations (not as folders), so the app can say "not transferred: 2".
        self.assertEqual(m['notMoved'], {'root': MAC_ROOT, 'rootSessions': 1, 'rootFolders': 1,
                                         'otherSessions': 1, 'otherFolders': 1})
        self.assertEqual(m['format'], 'synedria-migration')
        self.assertIs(type(m['version']), int)
        self.assertEqual(m['version'], 1)
        self.assertEqual(m['tool'], 'export-for-windows.py')
        self.assertRegex(m['createdAt'], r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$')
        self.assertEqual(list(m['source'].keys()), ['os', 'pathStyle', 'computer', 'user', 'home', 'projectsRoot', 'root'])
        self.assertEqual(m['source']['pathStyle'], 'posix')
        self.assertIn(m['source']['os'], ('macos', 'linux'))
        self.assertEqual((m['source']['computer'], m['source']['user'], m['source']['home'],
                          m['source']['projectsRoot'], m['source']['root']),
                         ('tango-fake', 'dorothea', MAC_HOME, MAC_PROJECTS, MAC_ROOT))
        self.assertEqual(m['target'], {'os': 'windows', 'pathStyle': 'windows', 'user': 'workplace',
                                       'home': WIN_HOME, 'root': WIN_ROOT})
        self.assertEqual(list(m['target'].keys()), ['os', 'pathStyle', 'user', 'home', 'root'])
        self.assertEqual([p['name'] for p in m['projects']], ['bento', 'gone', 'my', 'pathfinders', 'rook'])
        for p in m['projects']:
            self.assertEqual(list(p.keys()), ['name', 'path', 'git', 'origin', 'dirty', 'ahead', 'targetName',
                                              'targetPath', 'historyFolders', 'env', 'desktopRecords'])
            for hf in p['historyFolders']:
                self.assertEqual(list(hf.keys()), ['name', 'cwd', 'targetCwd', 'targetName', 'worktree', 'sessions',
                                                   'bytes'])
        by = dict((p['name'], p) for p in m['projects'])
        rook = by['rook']
        self.assertEqual(rook['path'], MAC_ROOT + '/rook')
        self.assertEqual((rook['targetName'], rook['targetPath']), ('Rook', WIN_ROOT + '\\Rook'))
        self.assertEqual(rook['env'], ['.env', '.env.production', 'sub/.env.local'])
        self.assertEqual(rook['desktopRecords'], 2)
        self.assertEqual(by['pathfinders']['targetPath'], WIN_ROOT + '\\magazines')
        self.assertEqual(by['pathfinders']['desktopRecords'], 1)
        self.assertEqual(by['bento']['targetPath'], WIN_ROOT + '\\Bento')
        self.assertFalse(by['bento']['git'])
        self.assertEqual(by['bento']['origin'], '')
        self.assertFalse(by['gone']['git'])
        hfs = dict((h['name'], h) for h in rook['historyFolders'])
        self.assertEqual(sorted(hfs), ['-Users-dorothea-dev-rook', '-Users-dorothea-dev-rook--claude-worktrees-fix-1',
                                       '-Users-dorothea-dev-rook-docs'])
        main = hfs['-Users-dorothea-dev-rook']
        self.assertEqual((main['cwd'], main['targetCwd'], main['targetName'], main['worktree'], main['sessions']),
                         (MAC_ROOT + '/rook', WIN_ROOT + '\\Rook', 'C---works-Rook', False, 1))
        files_of_main = [f for f in m['files'] if f['path'].startswith('projects/-Users-dorothea-dev-rook/')]
        self.assertEqual(main['bytes'], sum(f['bytes'] for f in files_of_main))
        wt = hfs['-Users-dorothea-dev-rook--claude-worktrees-fix-1']
        self.assertEqual((wt['targetCwd'], wt['targetName'], wt['worktree']),
                         (WIN_ROOT + '\\Rook\\.claude\\worktrees\\fix-1', 'C---works-Rook--claude-worktrees-fix-1', True))
        docs = hfs['-Users-dorothea-dev-rook-docs']
        self.assertEqual((docs['cwd'], docs['targetCwd'], docs['targetName']), ('', '', 'C---works-Rook-docs'))
        my = by['my']['historyFolders'][0]
        self.assertEqual((my['name'], my['cwd'], my['targetCwd'], my['targetName']),
                         ('-Users-dorothea-dev-my-app', MAC_ROOT + '/my/app', WIN_ROOT + '\\my\\app', 'C---works-my-app'))
        self.assertEqual(m['totals'], {'projects': 5, 'historyFolders': 7, 'sessions': 7, 'files': 16,
                                       'bytes': sum(f['bytes'] for f in m['files']), 'desktopRecords': 3,
                                       'envFiles': 3})
        self.assertEqual(list(m['totals'].keys()), ['projects', 'historyFolders', 'sessions', 'files', 'bytes',
                                                    'desktopRecords', 'envFiles'])
        self.assertTrue(m['warnings'] and all(isinstance(w, str) for w in m['warnings']))
        text = '\n'.join(m['warnings'])
        self.assertIn('Project bento is not a git folder', text)
        self.assertIn('Project gone: its folder is not on this computer any more', text)
        self.assertIn('History folder -Users-dorothea-dev-rook-docs: its working folder was not found', text)
        self.assertIn('Project rook: 1 conversations were made in worktree folders', text)

    def test_files_kinds_and_sha256(self):
        stage, m, _out, _err = self.staging_only()
        paths = [f['path'] for f in m['files']]
        self.assertEqual(paths, sorted(paths))
        for f in m['files']:
            self.assertEqual(list(f.keys()), ['path', 'bytes', 'sha256', 'kind', 'project'])
            data = read(os.path.join(stage, *f['path'].split('/')))
            self.assertEqual(len(data), f['bytes'], f['path'])
            self.assertEqual(sha(data), f['sha256'], f['path'])
        kinds = dict((f['path'], f['kind']) for f in m['files'])
        r = 'projects/-Users-dorothea-dev-rook/'
        self.assertEqual(kinds[r + SID1 + '.jsonl'], 'transcript')
        self.assertEqual(kinds[r + SID1 + '/subagents/agent-a.jsonl'], 'subagent')
        self.assertEqual(kinds[r + SID1 + '/tool-results/out.txt'], 'sidecar')
        self.assertEqual(kinds[r + 'memory/MEMORY.md'], 'memory')
        self.assertNotIn(r + '.DS_Store', kinds)
        counts = {}
        for k in kinds.values():
            counts[k] = counts.get(k, 0) + 1
        self.assertEqual(counts, {'transcript': 7, 'subagent': 1, 'sidecar': 1, 'memory': 1, 'desktop': 3, 'env': 3})
        # the copies equal the source files byte for byte
        src = os.path.join(self.mac.projects, '-Users-dorothea-dev-rook', SID1 + '.jsonl')
        self.assertEqual(sha(read(src)), [f for f in m['files'] if f['path'] == r + SID1 + '.jsonl'][0]['sha256'])
        env_src = os.path.join(self.mac.rook, 'sub', '.env.local')
        self.assertEqual(sha(read(env_src)), [f for f in m['files'] if f['path'] == 'env/rook/sub/.env.local'][0]['sha256'])
        # nothing else in the folder: the marker is gone, the package is exactly the manifest
        listed = set(paths) | {'manifest.json'}
        on_disk = set(k for k, v in tree(stage).items() if v != 'dir')
        self.assertEqual(on_disk, listed)
        if os.name == 'posix':
            self.assertEqual(stat.S_IMODE(os.stat(stage).st_mode), 0o700)

    def test_manifest_text_shape(self):
        stage, m, _out, _err = self.staging_only()
        text = read(os.path.join(stage, 'manifest.json')).decode('utf-8')
        self.assertTrue(text.startswith('{\n  "format": "synedria-migration",\n  "version": 1,\n'))
        self.assertTrue(text.endswith('\n}\n'))
        self.assertNotIn('\r', text)
        self.assertIn('\n  "totals": { "projects": 5, ', text)
        self.assertIn('{ "from": "/Users/dorothea/dev/rook", "to": "C:\\\\_works\\\\rook" }', text)

    def test_path_map_rows(self):
        _stage, m, _out, _err = self.staging_only('--map-file', SHARED['map'])
        rows = [(r['from'], r['to']) for r in m['pathMap']]
        hp = MAC_PROJECTS + '/'
        wp = WIN_PROJECTS + '\\'
        expected = {
            (MAC_ROOT + '/bento', WIN_ROOT + '\\Bento'),
            (MAC_ROOT + '/gone', WIN_ROOT + '\\gone'),
            (MAC_ROOT + '/my', WIN_ROOT + '\\my'),
            (MAC_ROOT + '/pathfinders', WIN_ROOT + '\\magazines'),
            (MAC_ROOT + '/rook', WIN_ROOT + '\\Rook'),
            (hp + '-Users-dorothea-dev-bento', wp + 'C---works-Bento'),
            (hp + '-Users-dorothea-dev-gone', wp + 'C---works-gone'),
            (hp + '-Users-dorothea-dev-my-app', wp + 'C---works-my-app'),
            (hp + '-Users-dorothea-dev-pathfinders', wp + 'C---works-magazines'),
            (hp + '-Users-dorothea-dev-rook', wp + 'C---works-Rook'),
            (hp + '-Users-dorothea-dev-rook--claude-worktrees-fix-1', wp + 'C---works-Rook--claude-worktrees-fix-1'),
            (hp + '-Users-dorothea-dev-rook-docs', wp + 'C---works-Rook-docs'),
        }
        self.assertEqual(set(rows), expected)
        self.assertEqual(len(rows), len(expected))
        lengths = [len(f) for f, _t in rows]
        self.assertEqual(lengths, sorted(lengths, reverse=True))

    def test_importer_accepts_the_package(self):
        stage, m, _out, _err = self.staging_only('--map-file', SHARED['map'])
        with contextlib.redirect_stderr(io.StringIO()):
            checked = imp.check_package(stage, m)
        self.assertEqual(len(checked), 16)
        # a Windows receiver: nothing is read or written here, only path strings are worked out
        layout = imp.Layout(WIN_HOME, WIN_ROOT, WIN_HOME, WIN_ROOT, 'windows', False)
        plan = imp.build_plan(m, layout)
        self.assertEqual(plan.mapper.map_whole(MAC_ROOT + '/rook/src/a.py'), WIN_ROOT + '\\Rook\\src\\a.py')
        self.assertEqual(plan.mapper.map_whole(MAC_ROOT + '/pathfinders'), WIN_ROOT + '\\magazines')
        names = dict((hf.name, hf.new_name) for p in plan.projects for hf in p.folders)
        self.assertEqual(names['-Users-dorothea-dev-rook'], 'C---works-Rook')
        self.assertEqual(names['-Users-dorothea-dev-rook--claude-worktrees-fix-1'],
                         'C---works-Rook--claude-worktrees-fix-1')
        self.assertEqual(names['-Users-dorothea-dev-rook-docs'], 'C---works-Rook-docs')


class TargetNames(TempCase):

    def names(self, *more):
        _stage, m, _o, _e = self.staging_only(*more, name='stage-%d' % len(self.texts))
        return dict((p['name'], p['targetName']) for p in m['projects'])

    def test_default_is_repo_name_else_folder_name(self):
        n = self.names()
        expected_rook = 'rook'
        self.assertEqual(n, {'bento': 'bento', 'gone': 'gone', 'my': 'my', 'pathfinders': 'pathfinders',
                             'rook': expected_rook})

    def test_map_file_and_name_map_wins(self):
        n = self.names('--map-file', SHARED['map'])
        self.assertEqual((n['rook'], n['bento'], n['pathfinders'], n['my']), ('Rook', 'Bento', 'magazines', 'my'))
        n = self.names('--map-file', SHARED['map'], '--name-map', 'rook=RookNew', '--name-map', 'MY=Mine')
        self.assertEqual((n['rook'], n['bento'], n['my']), ('RookNew', 'Bento', 'Mine'))

    def test_bad_names_exit_1(self):
        for bad in ('rook=a:b', 'rook=CON', 'rook=x.', 'rook= ', 'rook', '=x', 'rook=a\\b', 'rook=a/b'):
            stage = os.path.join(self.dir, 'never')
            code, _out, err = self.run_exp(*self.mac.args('--execute', '--staging-only', '--staging-dir', stage,
                                                          '--name-map', bad))
            self.assertEqual(code, 1, bad)
            self.assertIn('ERROR:', err)
            self.assertFalse(os.path.exists(stage), bad)

    def test_two_projects_to_one_folder_exit_1(self):
        code, _out, err = self.run_exp(*self.mac.args('--name-map', 'bento=ROOK'))
        self.assertEqual(code, 1)
        self.assertIn('same target folder', err)

    def test_bad_map_file_exit_1(self):
        bad = os.path.join(self.dir, 'bad.json')
        write(bad, b'["rook", "Rook"]')
        code, _out, err = self.run_exp(*self.mac.args('--map-file', bad))
        self.assertEqual(code, 1)
        code, _out, err = self.run_exp(*self.mac.args('--map-file', os.path.join(self.dir, 'missing.json')))
        self.assertEqual(code, 1)

    def test_valid_target_name(self):
        for ok in ('Rook', 'magazines', 'my app', 'a.b', '\u03a3\u03c0\u03af\u03c4\u03b9'):
            self.assertTrue(exp.valid_target_name(ok), ok)
        for bad in ('', '.', '..', 'a:b', 'a|b', 'a?', 'NUL', 'com1', 'lpt9.txt', 'x.', ' x', 'x '):
            self.assertFalse(exp.valid_target_name(bad), bad)


class EnvRules(TempCase):

    def test_env_selection_and_decoys(self):
        stage, m, out, err = self.staging_only()
        env_files = sorted(f['path'] for f in m['files'] if f['kind'] == 'env')
        self.assertEqual(env_files, ['env/rook/.env', 'env/rook/.env.production', 'env/rook/sub/.env.local'])
        self.assertFalse(any(f['path'].startswith('env/') and f['kind'] != 'env' for f in m['files']))
        self.staged_secret_free(stage)
        self.assertEqual(read(os.path.join(stage, 'env', 'rook', '.env')),
                         ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'))

    def test_is_env_name(self):
        # the same rule as Test-MigEnvName of scripts/windows/export-for-mac.ps1: only .env.example is left out
        for ok in ('.env', '.ENV', '.env.local', '.env.production', '.env.x', '.env.sample', '.env.template',
                   '.env.dist'):
            self.assertTrue(exp.is_env_name(ok), ok)
        for bad in ('.env.example', '.env.Example', '.envrc', 'my.env', 'env', '.env.'):
            self.assertFalse(exp.is_env_name(bad), bad)


class Desktop(TempCase):

    def test_record_selection(self):
        _stage, m, out, _err = self.staging_only()
        desk = sorted((f['path'], f['project']) for f in m['files'] if f['kind'] == 'desktop')
        d = 'desktop/acc-1/org-1/local_'
        self.assertEqual(desk, sorted([(d + SID1 + '.json', 'rook'), (d + SID2 + '.json', 'rook'),
                                       (d + SID3 + '.json', 'pathfinders')]))
        self.assertEqual(section(out, 'Desktop records that are not in the package'),
                         ['- Outside the source root: 1', '- Inside the source root but in no project folder: 1'])

    def test_desktop_dir_option_forms(self):
        # the data folder itself, or its claude-code-sessions folder: both are found
        sessions = os.path.join(self.mac.desk, 'claude-code-sessions')
        self.assertEqual(exp.desktop_roots([self.mac.desk], self.dir), [sessions])
        self.assertEqual(exp.desktop_roots([sessions], self.dir), [sessions])
        self.assertEqual(exp.desktop_roots([os.path.join(self.dir, 'none')], self.dir), [])

    def test_default_desktop_places_in_a_fake_home(self):
        home = os.path.join(self.dir, 'home')
        sup = os.path.join(home, 'Library', 'Application Support')
        a = os.path.join(sup, 'Claude', 'claude-code-sessions')
        b = os.path.join(sup, 'Claude-Data', 'claude_x', 'claude-code-sessions')
        os.makedirs(a)
        os.makedirs(b)
        os.makedirs(os.path.join(sup, 'Claude-Data', 'claude_y'))
        self.assertEqual(exp.desktop_roots([], home), [a, b])


class SevenZip(TempCase):

    def fake_run(self, seen, code=0, make=True):
        def run(cmd, cwd):
            seen.append((list(cmd), cwd, sorted(os.listdir(cwd))))
            if make:
                write(cmd[6], b'not an archive, a placeholder made by the tests\n')
            return code
        return run

    def test_argument_line_and_clean_up(self):
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        seen = []
        self.patch('run_7zip', self.fake_run(seen))
        out_dir = os.path.join(self.dir, 'out')
        code, out, err = self.run_exp(*self.mac.args('--execute', '--out-dir', out_dir))
        self.assertEqual(code, 0, err)
        self.assertEqual(len(seen), 1)
        cmd, cwd, listing = seen[0]
        archive = cmd[6]
        self.assertEqual(os.path.dirname(archive), out_dir)
        self.assertRegex(os.path.basename(archive), r'^claude-export-\d{8}-\d{6}\.7z$')
        self.assertEqual(cmd, [SHARED['fake7z'], 'a', '-t7z', '-mhe=on', '-mx=1', '-p', archive,
                               'manifest.json', 'projects', 'desktop', 'env'])
        self.assertEqual([a for a in cmd if a.lower().startswith('-p')], ['-p'])
        self.assertEqual(os.path.dirname(cwd), self.fake_temp)
        self.assertTrue(os.path.basename(cwd).startswith('synedria-export-'))
        self.assertEqual(listing, ['.synedria-staging', 'desktop', 'env', 'manifest.json', 'projects'])
        self.assertFalse(os.path.exists(cwd))              # the staging folder is removed
        self.assertTrue(os.path.isfile(archive))
        self.assertEqual(os.listdir(self.fake_temp), [])
        self.assertIn('- Archive: `' + archive + '`', out)
        self.assertIn('- The staging folder was removed:', out)
        self.assertIn('found: `' + SHARED['fake7z'] + '`', out)

    def test_run_7zip_gives_no_password(self):
        calls = []

        class FakeSubprocess(object):
            @staticmethod
            def call(cmd, **kwargs):
                calls.append((cmd, kwargs))
                return 0
        self.patch('subprocess', FakeSubprocess)
        cmd = exp.seven_zip_command('7zz', '/x/a.7z', ['manifest.json', 'projects'])
        self.assertEqual(exp.run_7zip(cmd, '/stage'), 0)
        self.assertEqual(calls[0][0], ['7zz', 'a', '-t7z', '-mhe=on', '-mx=1', '-p', '/x/a.7z', 'manifest.json',
                                       'projects'])
        self.assertEqual(calls[0][1], {'cwd': '/stage'})

    def test_find_7zip_order(self):
        os.environ.pop('SYNEDRIA_7Z_PATH', None)
        seen = []

        def which(name):
            seen.append(name)
            return '/fake/bin/' + name if name == '7z' else None
        self.patch('shutil', type('S', (), {'which': staticmethod(which)}))
        self.assertEqual(exp.find_7zip(), '/fake/bin/7z')
        self.assertEqual(seen, ['7zz', '7z'])

    def test_no_7zip_exit_3_before_anything(self):
        stage = os.path.join(self.dir, 'stage')
        out_dir = os.path.join(self.dir, 'out')
        before = tree(self.dir)
        code, out, err = self.run_exp(*self.mac.args('--execute', '--staging-dir', stage, '--out-dir', out_dir))
        self.assertEqual(code, 3)
        self.assertIn('brew install sevenzip', err)
        self.assertEqual(out, '')
        self.assertEqual(tree(self.dir), before)

    def test_7zip_fails_exit_4_auto_staging_removed(self):
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        seen = []
        self.patch('run_7zip', self.fake_run(seen, code=2, make=False))
        code, out, err = self.run_exp(*self.mac.args('--execute', '--out-dir', os.path.join(self.dir, 'out')))
        self.assertEqual(code, 4)
        self.assertEqual(os.listdir(self.fake_temp), [])
        self.assertIn('7-Zip ended with code 2. No archive was made.', out)
        self.assertIn('The staging folder was removed', out)

    def test_7zip_fails_exit_4_given_staging_keeps_no_env(self):
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        self.patch('run_7zip', self.fake_run([], code=2, make=False))
        stage = os.path.join(self.dir, 'stage')
        code, out, err = self.run_exp(*self.mac.args('--execute', '--staging-dir', stage,
                                                     '--out-dir', os.path.join(self.dir, 'out')))
        self.assertEqual(code, 4)
        self.assertTrue(os.path.isdir(os.path.join(stage, 'projects')))
        self.assertFalse(os.path.exists(os.path.join(stage, 'env')))
        self.assertIn('WITHOUT the copies of the .env files', out)

    def test_ctrl_c_at_7zip_exit_4(self):
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']

        def stop(cmd, cwd):
            raise KeyboardInterrupt()
        self.patch('run_7zip', stop)
        code, out, err = self.run_exp(*self.mac.args('--execute', '--out-dir', os.path.join(self.dir, 'out')))
        self.assertEqual(code, 4)
        self.assertIn('stopped before it ended (Ctrl+C). No archive was made.', err)
        self.assertIn('The staging folder was removed', err)
        self.assertEqual(os.listdir(self.fake_temp), [])


class Failures(TempCase):

    def test_copy_failure_exit_2_and_staging_removed(self):
        real = exp.copy_file
        n = [0]

        def flaky(src, dst):
            n[0] += 1
            if n[0] == 3:
                raise OSError('fake read error')
            return real(src, dst)
        self.patch('copy_file', flaky)
        code, out, err = self.run_exp(*self.mac.args('--execute', '--staging-only'))
        self.assertEqual(code, 2)
        self.assertIn('ERROR: copy failed', err)
        self.assertEqual(os.listdir(self.fake_temp), [])

    def test_ctrl_c_while_copying_exit_2(self):
        real = exp.copy_file
        n = [0]

        def stop(src, dst):
            n[0] += 1
            if n[0] == 5:
                raise KeyboardInterrupt()
            return real(src, dst)
        self.patch('copy_file', stop)
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        code, out, err = self.run_exp(*self.mac.args('--execute', '--out-dir', os.path.join(self.dir, 'out')))
        self.assertEqual(code, 2)
        self.assertIn('stopped before it ended', err)
        self.assertEqual(os.listdir(self.fake_temp), [])
        self.assertFalse(os.path.exists(os.path.join(self.dir, 'out')))

    def test_hash_mismatch_exit_2(self):
        self.patch('sha256_file', lambda path: '0' * 64)
        stage = os.path.join(self.dir, 'stage')
        code, _out, err = self.run_exp(*self.mac.args('--execute', '--staging-only', '--staging-dir', stage))
        self.assertEqual(code, 2)
        self.assertIn('hash check failed', err)
        self.assertFalse(os.path.exists(os.path.join(stage, 'env')))

    def test_bad_input_exit_1(self):
        cases = [
            ['--source-root', os.path.join(self.dir, 'missing')],
            ['--projects-root', os.path.join(self.dir, 'missing')],
            ['--only', 'nothing-like-this'],
            ['--no-such-option'],
            ['--report', os.path.join(self.dir, 'missing', 'r.md')],
            ['--report', self.dir],
            ['--target-root', 'relative\\path'],
            ['--target-home', '/Users/x'],
        ]
        for extra in cases:
            code, _out, err = self.run_exp(*(self.mac.args() + extra))
            self.assertEqual(code, 1, extra)
            self.assertIn('ERROR:', err)

    def test_staging_rules_exit_1(self):
        full = os.path.join(self.dir, 'full')
        write(os.path.join(full, 'x.txt'), b'x')
        inside = os.path.join(self.mac.src, 'stage-here')
        for stage in (full, inside, os.path.join(self.mac.projects, 'stage-here')):
            before = tree(SHARED['base'])
            code, _out, err = self.run_exp(*self.mac.args('--execute', '--staging-only', '--staging-dir', stage))
            self.assertEqual(code, 1, stage)
            self.assertEqual(tree(SHARED['base']), before)
        self.assertFalse(os.path.exists(inside))

    def test_output_folder_rules_exit_1(self):
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        stage = os.path.join(self.dir, 'stage')
        for out_dir in (stage, os.path.join(self.mac.rook, 'out'),
                        os.path.join(self.mac.projects, 'out'), os.path.join(self.dir, 'a', 'b', 'c')):
            before = tree(SHARED['base'])
            code, _out, err = self.run_exp(*self.mac.args('--execute', '--staging-dir', stage, '--out-dir', out_dir))
            self.assertEqual(code, 1, out_dir)
            self.assertFalse(os.path.exists(stage), out_dir)
            self.assertFalse(os.path.exists(out_dir), out_dir)
            self.assertEqual(tree(SHARED['base']), before)

    def test_staging_folder_with_files_is_never_removed_when_not_own(self):
        self.assertEqual(exp.clear_failed_staging(self.dir, 'token', False, True, self.fake_temp), 'left')
        self.assertTrue(os.path.isdir(self.dir))


class OwnTree(TempCase):
    """Tests that need a tree of their own."""

    def test_transfer_folder_in_the_source_root_is_allowed(self):
        mac = FakeMac(os.path.join(self.dir, 't'), with_git=False)
        os.environ['SYNEDRIA_7Z_PATH'] = SHARED['fake7z']
        self.patch('run_7zip', lambda cmd, cwd: (write(cmd[6], b'placeholder\n'), 0)[1])
        out_dir = os.path.join(mac.src, '_transfer')
        code, out, err = self.run_exp(*mac.args('--execute', '--out-dir', out_dir))
        self.texts.extend([out, err])
        self.assertEqual(code, 0, err)
        self.assertEqual(len([n for n in os.listdir(out_dir) if n.endswith('.7z')]), 1)

    def test_symbolic_links_are_never_followed(self):
        mac = FakeMac(os.path.join(self.dir, 't'), with_git=False)
        outside = os.path.join(self.dir, 'outside')
        write(os.path.join(outside, 'secret.txt'), ('X=' + DECOY_SECRET).encode('ascii'))
        write(os.path.join(outside, 'proj', '.env'), ('X=' + DECOY_SECRET).encode('ascii'))
        try:
            os.symlink(os.path.join(outside, 'secret.txt'),
                       os.path.join(mac.projects, '-Users-dorothea-dev-rook', 'linked.txt'))
            os.symlink(os.path.join(outside, 'proj'), os.path.join(mac.rook, 'linked-dir'), target_is_directory=True)
            os.symlink(os.path.join(outside, 'proj'), os.path.join(mac.src, 'linked-project'), target_is_directory=True)
        except (OSError, NotImplementedError) as exc:
            self.skipTest('symbolic links cannot be made here: %s' % exc.__class__.__name__)
        stage = os.path.join(self.dir, 'stage')
        code, out, err = self.run_exp(*mac.args('--execute', '--staging-only', '--staging-dir', stage))
        self.assertEqual(code, 0, err)
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        paths = [f['path'] for f in m['files']]
        self.assertFalse([p for p in paths if 'linked' in p])
        self.assertNotIn('linked-project', [p['name'] for p in m['projects']])
        self.staged_secret_free(stage)
        self.assertIn('symbolic link', '\n'.join(m['warnings']))

    @unittest.skipUnless(sys.platform == 'darwin', 'the exporter runs on a Mac; on Linux it does not stop yet (open item for 1.0)')
    def test_two_files_that_differ_only_in_case_exit_1(self):
        mac = FakeMac(os.path.join(self.dir, 't'), with_git=False)
        h = os.path.join(mac.projects, '-Users-dorothea-dev-rook')
        write(os.path.join(h, 'Notes.txt'), b'a')
        try:
            write(os.path.join(h, 'notes.txt'), b'b')
        except OSError:
            pass
        if len([n for n in os.listdir(h) if n.lower() == 'notes.txt']) < 2:
            self.skipTest('this file system does not tell case apart')
        code, _out, err = self.run_exp(*mac.args())
        self.assertEqual(code, 1)
        self.assertIn('same path', err)


@unittest.skipUnless(GIT, 'git is not on PATH')
class Git(TempCase):

    def test_work_only_on_this_computer_and_clean_origin(self):
        _stage, m, out, _err = self.staging_only()
        by = dict((p['name'], p) for p in m['projects'])
        rook = by['rook']
        self.assertEqual(rook['origin'], 'https://github.com/OWNER/rook.git')
        self.assertTrue(rook['git'])
        self.assertEqual(rook['ahead'], 1)
        self.assertGreater(rook['dirty'], 1)
        self.assertEqual(by['pathfinders']['origin'], 'git@github.com:OWNER/pathfinders.git')
        self.assertEqual((by['pathfinders']['ahead'], by['pathfinders']['dirty']), (0, 0))
        lines = section(out, 'Projects with work that is only on this computer')
        rook_line = [l for l in lines if l.startswith('- rook: ')][0]
        self.assertRegex(rook_line, r'^- rook: 1 commits not pushed, \d+ changed files \(1 of them in worktree folders\)$')
        self.assertIn('- bento: everything (not a git folder)', lines)
        self.assertIn('- my: everything (not a git folder)', lines)
        self.assertFalse([l for l in lines if l.startswith('- pathfinders')])
        self.assertIn('Project rook has work that is only on this computer: 1 commits not pushed',
                      '\n'.join(m['warnings']))
        self.assertEqual(section(out, 'Projects with no git origin'),
                         ['- bento: not a git folder', '- gone: the folder is not on this computer any more',
                          '- my: not a git folder'])

    def test_worktree_dirs(self):
        self.assertEqual([os.path.normcase(os.path.realpath(p)) for p in exp.worktree_dirs(self.mac.rook)],
                         [os.path.normcase(os.path.realpath(self.mac.worktree))])


class Helpers(unittest.TestCase):

    def test_remove_origin_secret(self):
        f = exp.remove_origin_secret
        self.assertEqual(f('https://user:tok@github.com/o/r.git'), 'https://github.com/o/r.git')
        self.assertEqual(f('https://tok@github.com/o/r.git'), 'https://github.com/o/r.git')
        self.assertEqual(f('https://github.com/o/r.git'), 'https://github.com/o/r.git')
        self.assertEqual(f('git@github.com:o/r.git'), 'git@github.com:o/r.git')
        self.assertEqual(f('ssh://git:pw@host:22/o/r.git'), 'ssh://git@host:22/o/r.git')
        self.assertEqual(f('ssh://git@host/o/r.git'), 'ssh://git@host/o/r.git')
        self.assertEqual(f('user:secret@host:o/r.git'), 'user@host:o/r.git')
        self.assertEqual(f(''), '')

    def test_repo_name(self):
        self.assertEqual(exp.repo_name('https://github.com/OWNER/rook.git'), 'rook')
        self.assertEqual(exp.repo_name('git@github.com:OWNER/pathfinders.git/'), 'pathfinders')
        self.assertEqual(exp.repo_name(''), '')

    def test_enc_path(self):
        self.assertEqual(exp.enc_path('/Users/dorothea/dev/rook'), '-Users-dorothea-dev-rook')
        self.assertEqual(exp.enc_path('C:\\_works\\Rook\\.claude\\worktrees\\x'), 'C---works-Rook--claude-worktrees-x')
        self.assertEqual(exp.enc_path('/a/\u03b1'), '-a--')
        self.assertEqual(exp.enc_path('/a/\U0001F600'), '-a---')
        self.assertEqual(exp.enc_path('/a/b'), imp.enc_path('/a/b'))

    def test_join_target(self):
        self.assertEqual(exp.join_target('C:\\_works', 'Rook'), 'C:\\_works\\Rook')
        self.assertEqual(exp.join_target('C:\\_works\\Rook', '/.claude/worktrees/x'), 'C:\\_works\\Rook\\.claude\\worktrees\\x')
        self.assertEqual(exp.join_target('C:\\', 'x'), 'C:\\x')
        self.assertEqual(exp.join_target('C:\\_works\\Rook', ''), 'C:\\_works\\Rook')

    def test_under_and_is_mapped(self):
        self.assertTrue(exp.under('/Users/d/dev/rook/src', '/Users/d/dev/rook'))
        self.assertTrue(exp.under('/Users/d/dev/ROOK', '/Users/d/dev/rook'))
        self.assertFalse(exp.under('/Users/d/dev/rooking', '/Users/d/dev/rook'))
        self.assertTrue(exp.is_mapped('/a/b/c', ['/a/b']))
        self.assertFalse(exp.is_mapped('/a/bc', ['/a/b']))
        self.assertFalse(exp.is_mapped('/A/b', ['/a/b']))

    def test_json_writer(self):
        text = exp.manifest_text({'a': 1, 'b': [], 'c': {}, 'd': [{'x': 'q"\\\n\u03b1', 'y': True, 'z': None}],
                                  'e': {'k': 'v'}})
        self.assertEqual(text, '{\n  "a": 1,\n  "b": [],\n  "c": {},\n  "d": [\n'
                               '    { "x": "q\\"\\\\\\n\u03b1", "y": true, "z": null }\n  ],\n'
                               '  "e": { "k": "v" }\n}\n')
        self.assertEqual(json.loads(text)['d'][0]['x'], 'q"\\\n\u03b1')


class ReviewFindings(TempCase):
    """Findings of the review of 23 Nov 2026 (fake data only)."""

    def test_report_is_never_written_over_and_never_in_the_history(self):
        victim = os.path.join(self.dir, 'victim.md')
        write(victim, b'IMPORTANT FAKE DATA\n')
        code, out, err = self.run_exp(*self.mac.args('--report', victim))
        self.assertEqual(code, 1, err)
        self.assertEqual(read(victim), b'IMPORTANT FAKE DATA\n')
        inside = os.path.join(self.mac.projects, 'synedria-report-test.md')
        try:
            code, out, err = self.run_exp(*self.mac.args('--report', inside))
            self.assertEqual(code, 1, err)
            self.assertFalse(os.path.exists(inside))
        finally:
            if os.path.isfile(inside):
                os.remove(inside)
        new = os.path.join(self.dir, 'report.md')
        code, out, err = self.run_exp(*self.mac.args('--report', new))
        self.assertEqual(code, 0, err)
        self.assertEqual(read(new).decode('utf-8'), out)

    def test_a_staging_only_folder_is_listed_by_later_runs(self):
        code, out, err = self.run_exp(*self.mac.args('--execute', '--staging-only',
                                                     '--out-dir', os.path.join(self.dir, 'out')))
        self.assertEqual(code, 0, err)
        left = [n for n in os.listdir(self.fake_temp) if n.startswith(exp.STAGING_PREFIX)]
        self.assertEqual(len(left), 1)
        self.assertFalse(os.path.exists(os.path.join(self.fake_temp, left[0], exp.MARKER_NAME)))
        code, out, err = self.run_exp(*self.mac.args())
        self.assertEqual(code, 0, err)
        self.assertIn('- `' + os.path.join(self.fake_temp, left[0]) + '`',
                      section(out, 'Staging folders of earlier runs (copies in clear form)'))

    def test_files_with_names_that_windows_cannot_hold_are_left_out(self):
        orig = exp.bad_windows_name
        self.patch('bad_windows_name', lambda part: part == 'out.txt' or orig(part))
        stage, m, out, err = self.staging_only()
        bad = 'projects/-Users-dorothea-dev-rook/' + SID1 + '/tool-results/out.txt'
        self.assertNotIn(bad, [f['path'] for f in m['files']])
        self.assertFalse(os.path.exists(os.path.join(stage, *bad.split('/'))))
        self.assertEqual(section(out, 'Files left out: names that Windows cannot hold')[0], '- `' + bad + '`')
        self.assertTrue([w for w in m['warnings'] if 'left out' in w and bad in w])
        # the rest of the package is complete: the importer accepts it
        manifest = imp.load_manifest(stage)
        with contextlib.redirect_stderr(io.StringIO()):
            checked = imp.check_package(stage, manifest)
        self.assertEqual(len(checked), len(m['files']))

    def test_mac_paths_are_compared_without_case_as_the_importer_does(self):
        self.assertTrue(exp.is_mapped('/Users/d/dev/ROOK/x', ['/Users/d/dev/rook'], fold=True))
        self.assertFalse(exp.is_mapped('/Users/d/dev/ROOKing', ['/Users/d/dev/rook'], fold=True))
        self.assertFalse(exp.is_mapped('/Users/d/dev/ROOK/x', ['/Users/d/dev/rook']))


class SourceFiles(unittest.TestCase):

    def test_ascii_and_lf_only(self):
        for path in (SCRIPT, os.path.abspath(__file__)):
            data = read(path)
            self.assertEqual([i for i, b in enumerate(data) if b > 127][:1], [], path)
            self.assertNotIn(b'\r', data, path)


if __name__ == '__main__':
    unittest.main()
