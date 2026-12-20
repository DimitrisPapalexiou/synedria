# -*- coding: ascii -*-
"""End to end, Mac -> PC: scripts/mac/export-for-windows.py, then
scripts/mac/import-from-windows.py on THIS (Windows) computer.

Run from the repository folder:

    python -I -X utf8 -m unittest discover -s tests -p "test_mac_to_pc.py" -v

Everything here is FAKE data, in new folders "syn-m2p-e2e-*" under the system
temp folder, removed at the end:

  mac/Users/dorothea/dev/{rook,pathfinders,bento}    projects of the fake Mac
  mac/Users/dorothea/.claude/projects/-Users-...     history (posix cwd values)
  mac/Users/dorothea/Library/Application Support/Claude/claude-code-sessions/acc-mac/org-mac
                                                     Desktop records (posix paths)
  win-*/Users/workplace                              fake Windows home
  win-*/_works/{Rook,magazines}                      fake clones (no Bento)
  win-*/Users/workplace/AppData/Local/Claude-Data/claude_fake/claude-code-sessions/acc-pc/org-pc

The exporter runs as a real command (a child process) with every root given
and --execute --staging-only (no archive, no 7-Zip). The importer runs in this
process, so that the check "is the Claude app running" can be replaced, the same
way tests/test_import_from_windows.py does it. No network is used.

Python 3.8 or newer, standard library only. ASCII only.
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
EXPORTER = os.path.join(REPO, 'scripts', 'mac', 'export-for-windows.py')
IMPORTER = os.path.join(REPO, 'scripts', 'mac', 'import-from-windows.py')
TEMP_PREFIX = 'syn-m2p-e2e-'


def load(path, name):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


imp = load(IMPORTER, 'synedria_import_e2e_m2p')
GIT = shutil.which('git')

MAC_HOME = '/Users/dorothea'
MAC_ROOT = MAC_HOME + '/dev'
MAC_PROJECTS = MAC_HOME + '/.claude/projects'
MROOK = MAC_ROOT + '/rook'
MPERI = MAC_ROOT + '/pathfinders'
MBENTO = MAC_ROOT + '/bento'
MWT = MROOK + '/.claude/worktrees/fix-1'

GREEK = '\u0393\u03b5\u03b9\u03b1 \u03c3\u03bf\u03c5'
SID1 = '11111111-1111-4111-8111-111111111111'   # rook
SID2 = '22222222-2222-4222-8222-222222222222'   # rook, worktree
SID3 = '33333333-3333-4333-8333-333333333333'   # pathfinders
SID4 = '44444444-4444-4444-8444-444444444444'   # rook, second conversation
SID5 = '55555555-5555-4555-8555-555555555555'   # bento (not git, no folder on the PC)
SID6 = '66666666-6666-4666-8666-666666666666'   # rook-docs: no cwd in the transcript
SID7 = '77777777-7777-4777-8777-777777777777'   # outside the source root: not packed
SID_PC = '99999999-9999-4999-8999-999999999999'  # a record that is already on the PC

ENV_SECRETS = ('FAKE_E2E_SECRET_ROOK', 'FAKE_E2E_SECRET_ROOK_SUB', 'FAKE_E2E_SECRET_PERI')
DECOY = 'FAKE_E2E_DECOY'
NAME_MAP = ('rook=Rook', 'pathfinders=magazines', 'bento=Bento')
FAKE_CREDENTIAL = 'FAKE_E2E_CREDENTIAL'

GIT_CONFIG = ('[core]\n\trepositoryformatversion = 0\n\tbare = false\n'
              '[remote "origin"]\n\turl = %s\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n')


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


def wl(path):
    """A folder of this test as the importer writes it for a Windows target."""
    return path if os.sep == '\\' else path.replace('/', '\\')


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


def git(folder, *args):
    cmd = [GIT, '-C', folder, '-c', 'user.name=Synedria Test', '-c', 'user.email=test@example.invalid',
           '-c', 'commit.gpgsign=false', '-c', 'init.defaultBranch=main',
           '-c', 'core.hooksPath=' + os.path.join(os.path.dirname(folder), 'no-hooks')] + list(args)
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)


# --- the fake Mac ------------------------------------------------------------

def rook_transcript(sid):
    """Lines with every kind of path field the importer knows, plus lines with no path."""
    lines = [
        {"type": "custom-title", "customTitle": GREEK, "sessionId": sid},
        {"parentUuid": None, "type": "user", "message": {"role": "user", "content": GREEK + " open " + MROOK + "/src/main.py"},
         "uuid": "u1", "timestamp": "2026-11-20T10:00:00.000Z", "cwd": MROOK, "sessionId": sid},
        {"type": "assistant",
         "message": {"role": "assistant", "content": [
             {"type": "tool_use", "id": "toolu_1", "name": "Read", "input": {"file_path": MROOK + "/src/main.py"}}]},
         "serverClassifierContext": {"context": {"live_cwd": MROOK, "git_state": {"cwd": MROOK + "/src", "root": MROOK}}},
         "wireIngestContext": {"toolu_1": {"cwd": MROOK}}, "uuid": "a1", "cwd": MROOK + "/src", "sessionId": sid},
        {"type": "attachment",
         "attachment": {"type": "env", "snapshot": {"workingDirectory": MROOK,
                                                    "additionalWorkingDirectories": [MPERI, "/Volumes/other/x"],
                                                    "scratchpadDirectory": "/private/tmp/claude/scratch"}},
         "cwd": MROOK, "sessionId": sid},
        {"type": "file-history-delta", "trackingPath": MAC_PROJECTS + "/-Users-dorothea-dev-rook/" + sid + "/history",
         "backup": {"realParentDir": MROOK + "/src", "name": "b1"}},
        {"type": "user", "cwd": MAC_HOME + "/other/x", "sessionId": sid},
        {"type": "relocated", "relocatedCwd": MROOK, "cwd": MROOK, "sessionId": sid},
        {"type": "last-prompt", "lastPrompt": "ls " + MROOK, "sessionId": sid},
    ]
    return b'\n'.join(J(x) for x in lines) + b'\n'


def mac_record(sid, cwd, **more):
    obj = {"sessionId": "local_" + sid, "cliSessionId": sid, "title": GREEK, "cwd": cwd, "originCwd": cwd,
           "bridgeSessionIds": ["bridge-1"], "gitAnchorsFolderRealpath": cwd,
           "folderPlace": {"cwd": cwd, "realPath": cwd, "origin": {"cwd": cwd, "realPath": cwd}},
           "shellFolders": [cwd, cwd + "/src"],
           "gitAnchors": [{"gitRoot": cwd, "commonDir": cwd + "/.git", "gitDir": cwd + "/.git"}],
           "sessionPermissionUpdates": [{"directories": [cwd + "/docs", "/Volumes/other"]}],
           "rewindEdges": [{"cwd": cwd}],
           "sideSessionNotes": [{"report": "Worked in " + cwd + "/src.\nSecond line."}],
           "spawnSeed": {"platform": "darwin", "shell": "zsh"}}
    obj.update(more)
    return obj


class FakeMac(object):
    def __init__(self, base):
        self.base = base
        self.top = os.path.join(base, 'mac')
        home = os.path.join(self.top, 'Users', 'dorothea')
        self.src = os.path.join(home, 'dev')
        self.projects = os.path.join(home, '.claude', 'projects')
        self.desk = os.path.join(home, 'Library', 'Application Support', 'Claude')
        self.org = os.path.join(self.desk, 'claude-code-sessions', 'acc-mac', 'org-mac')
        self._build()

    def hist(self, name, rel, data):
        write(os.path.join(self.projects, name, *rel.split('/')), data)

    def _build(self):
        os.makedirs(os.path.join(self.src, 'no-hooks'))
        rook = os.path.join(self.src, 'rook')
        peri = os.path.join(self.src, 'pathfinders')
        write(os.path.join(rook, 'README.md'), b'rook\n')
        write(os.path.join(rook, '.env'), ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'))
        write(os.path.join(rook, 'sub', '.env.local'), ('TOKEN=' + ENV_SECRETS[1] + '\n').encode('ascii'))
        for decoy in ('.env.example', 'node_modules/pkg/.env', '.venv/.env', '.claude/worktrees/fix-1/.env'):
            write(os.path.join(rook, *decoy.split('/')), ('X=' + DECOY + '\n').encode('ascii'))
        write(os.path.join(peri, 'index.html'), b'<p>pathfinders</p>\n')
        write(os.path.join(peri, '.env'), ('PASSWORD=' + ENV_SECRETS[2] + '\n').encode('ascii'))
        write(os.path.join(self.src, 'bento', 'README.md'), b'bento\n')
        git(rook, 'init', '-q')
        git(rook, 'remote', 'add', 'origin', 'https://github.com/OWNER/rook.git')
        git(rook, 'add', 'README.md')
        git(rook, 'commit', '-q', '-m', 'one')
        git(peri, 'init', '-q')
        git(peri, 'remote', 'add', 'origin', 'git@github.com:OWNER/pathfinders.git')
        os.rmdir(os.path.join(self.src, 'no-hooks'))

        h = '-Users-dorothea-dev-'
        self.hist(h + 'rook', SID1 + '.jsonl', rook_transcript(SID1))
        self.hist(h + 'rook', SID4 + '.jsonl', J({"type": "user", "cwd": MROOK + "/docs", "sessionId": SID4}) + b'\n')
        self.hist(h + 'rook', SID1 + '/subagents/agent-a.jsonl',
                  J({"type": "user", "cwd": MROOK, "sessionId": SID1, "isSidechain": True}) + b'\n')
        self.hist(h + 'rook', SID1 + '/subagents/agent-a.meta.json', J({"agentType": "Explore"}))
        self.hist(h + 'rook', SID1 + '/tool-results/shot.png', b'\x89PNG\r\n\x1a\n\x00\x01fake')
        self.hist(h + 'rook', 'memory/MEMORY.md', ('- ' + GREEK + ' at ' + MROOK + '\n').encode('utf-8'))
        self.hist(h + 'rook--claude-worktrees-fix-1', SID2 + '.jsonl',
                  J({"type": "user", "cwd": MWT, "sessionId": SID2}) + b'\n')
        self.hist(h + 'pathfinders', SID3 + '.jsonl',
                  J({"type": "user", "cwd": MPERI, "sessionId": SID3}) + b'\n'
                  + J({"type": "custom-title", "customTitle": GREEK, "sessionId": SID3}) + b'\n')
        self.hist(h + 'rook-docs', SID6 + '.jsonl',
                  J({"type": "custom-title", "customTitle": GREEK, "sessionId": SID6}) + b'\n')
        self.hist(h + 'bento', SID5 + '.jsonl', J({"type": "user", "cwd": MBENTO, "sessionId": SID5}) + b'\n')
        self.hist('-Users-dorothea-other', SID7 + '.jsonl', J({"type": "user", "cwd": MAC_HOME + "/other"}) + b'\n')

        def rec(sid, cwd, **more):
            write(os.path.join(self.org, 'local_' + sid + '.json'), J(mac_record(sid, cwd, **more)))
        rec(SID1, MROOK, worktreePath=MWT)
        rec(SID2, MWT, originCwd=MROOK)
        rec(SID3, MPERI)
        rec(SID4, MROOK + '/docs')
        rec(SID5, MBENTO)
        rec(SID7, MAC_HOME + '/other')
        write(os.path.join(self.org, 'archived-sessions.idx'), b'idx')

    def args(self, *more):
        return ['--source-root', self.src, '--source-root-as', MAC_ROOT,
                '--projects-root', self.projects, '--projects-root-as', MAC_PROJECTS,
                '--desktop-dir', self.desk, '--source-home', MAC_HOME, '--source-user', 'dorothea',
                '--source-computer', 'tango-fake', '--target-user', 'workplace',
                '--target-home', 'C:\\Users\\workplace', '--target-root', 'C:\\_works'] + list(more)

    def source_of(self, path):
        """The file of the fake Mac that a package path was copied from."""
        parts = path.split('/')
        if parts[0] == 'projects':
            return os.path.join(self.projects, *parts[1:])
        if parts[0] == 'env':
            return os.path.join(self.src, *parts[1:])
        return os.path.join(self.desk, 'claude-code-sessions', *parts[1:])


class FakePC(object):
    """A fake Windows home and project root, inside the temp tree."""

    def __init__(self, base, name):
        self.top = os.path.join(base, name)
        self.home = os.path.join(self.top, 'Users', 'workplace')
        self.dev = os.path.join(self.top, '_works')
        self.data = os.path.join(self.home, 'AppData', 'Local', 'Claude-Data', 'claude_fake')
        self.org = os.path.join(self.data, 'claude-code-sessions', 'acc-pc', 'org-pc')
        write(os.path.join(self.home, '.claude', 'settings.json'), b'{"theme":"dark"}\n')
        write(os.path.join(self.home, '.claude', '.credentials.json'), ('{"x":"' + FAKE_CREDENTIAL + '"}').encode('ascii'))
        for name, origin in (('Rook', 'git@github.com:OWNER/rook.git'),
                             ('magazines', 'https://github.com/OWNER/pathfinders')):
            write(os.path.join(self.dev, name, '.git', 'config'), (GIT_CONFIG % origin).encode('ascii'))
            write(os.path.join(self.dev, name, 'README.md'), b'# fake clone\n')
        write(os.path.join(self.org, 'local_' + SID_PC + '.json'),
              J({"sessionId": "local_" + SID_PC, "cwd": "C:\\_works\\Rook", "title": "already here"}))

    def logical(self, *parts):
        return wl(os.path.join(self.dev, *parts))


# --- the shared run of the exporter ---------------------------------------------

SHARED = {}


def child_env(temp):
    env = dict(os.environ)
    env.update({'PYTHONIOENCODING': 'utf-8', 'PYTHONDONTWRITEBYTECODE': '1', 'TEMP': temp, 'TMP': temp,
                'TMPDIR': temp})
    return env


def setUpModule():
    if not GIT:
        raise unittest.SkipTest('git is not on PATH')
    base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
    SHARED['base'] = base
    try:
        mac = FakeMac(base)
        SHARED['mac'] = mac
        SHARED['mac_before'] = tree(mac.top)
        temp = os.path.join(base, 'temp')
        os.makedirs(temp)
        stage = os.path.join(base, 'stage')
        args = mac.args('--execute', '--staging-only', '--staging-dir', stage,
                        '--out-dir', os.path.join(base, 'out'), '--report', os.path.join(base, 'export-report.md'))
        for pair in NAME_MAP:
            args += ['--name-map', pair]
        proc = subprocess.run([sys.executable, '-I', '-X', 'utf8', EXPORTER] + args,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                              env=child_env(temp), cwd=base)
        SHARED['export'] = (proc.returncode, proc.stdout.decode('utf-8', 'replace'),
                            proc.stderr.decode('utf-8', 'replace'))
        SHARED['stage'] = stage
        SHARED['stage_before'] = tree(stage) if os.path.isdir(stage) else {}
        if proc.returncode == 0:
            SHARED['manifest'] = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
    except BaseException:
        remove_fake_tree(base)
        raise


def tearDownModule():
    remove_fake_tree(SHARED.get('base'))


def run_import(*argv):
    """The importer in this process. Returns (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = imp.main([str(a) for a in argv])
        except SystemExit as exc:
            code = exc.code
    return code, out.getvalue(), err.getvalue()


class E2E(unittest.TestCase):
    def setUp(self):
        code, out, err = SHARED['export']
        self.assertEqual(code, 0, 'exporter failed:\n' + err)
        self.mac = SHARED['mac']
        self.stage = SHARED['stage']
        self.manifest = SHARED['manifest']
        self._running = imp.claude_app_running
        imp.claude_app_running = lambda: False      # the real Claude app must not decide the test
        self.texts = [out, err]

    def tearDown(self):
        imp.claude_app_running = self._running
        for text in self.texts:
            for s in ENV_SECRETS + (DECOY, FAKE_CREDENTIAL):
                self.assertNotIn(s, text)

    def pc(self, name):
        return FakePC(SHARED['base'], name)

    def imp_args(self, pc, *more):
        return [self.stage, '--home', pc.home, '--dev-root', pc.dev, '--desktop', 'all',
                '--desktop-dir', pc.data] + list(more)

    def run_imp(self, *argv):
        code, out, err = run_import(*argv)
        self.texts.extend([out, err])
        return code, out, err

    # ---- expectations, computed here from the rules, not from the importer ----

    def expected_folders(self, pc):
        rook = pc.logical('Rook')
        return {
            '-Users-dorothea-dev-rook': imp.enc_path(rook),
            '-Users-dorothea-dev-rook--claude-worktrees-fix-1': imp.enc_path(rook + '\\.claude\\worktrees\\fix-1'),
            # no cwd known: the new project folder name + the rest of the old name
            '-Users-dorothea-dev-rook-docs': imp.enc_path(rook) + '-docs',
            '-Users-dorothea-dev-pathfinders': imp.enc_path(pc.logical('magazines')),
            '-Users-dorothea-dev-bento': imp.enc_path(pc.logical('Bento')),
        }

    def expected_dest(self, pc, path):
        parts = path.split('/')
        if parts[0] == 'projects':
            return os.path.join(pc.home, '.claude', 'projects', self.expected_folders(pc)[parts[1]], *parts[2:])
        if parts[0] == 'env':
            target = {'rook': 'Rook', 'pathfinders': 'magazines', 'bento': 'Bento'}[parts[1]]
            return os.path.join(pc.dev, target, *parts[2:])
        return os.path.join(pc.org, parts[3])

    def map_mac(self, pc, value):
        """The Windows path of a Mac path of this test (projects and history folders)."""
        rows = [(MWT, pc.logical('Rook', '.claude', 'worktrees', 'fix-1')),
                (MROOK, pc.logical('Rook')), (MPERI, pc.logical('magazines')), (MBENTO, pc.logical('Bento'))]
        for mac_folder, new in self.expected_folders(pc).items():
            rows.append((MAC_PROJECTS + '/' + mac_folder, wl(os.path.join(pc.home, '.claude', 'projects', new))))
        rows.sort(key=lambda r: -len(r[0]))
        for frm, to in rows:
            if value == frm or value.startswith(frm + '/'):
                return to + value[len(frm):].replace('/', '\\')
        return value

    def assert_windows_value(self, raw, key, value):
        """value is a Windows path with single backslashes, written in raw JSON as one escaped backslash each."""
        # On Windows the fake PC is under a drive letter. On a Mac it is a temp folder in Windows spelling (\var\...)
        self.assertRegex(value, r'^[A-Za-z]:\\' if os.name == 'nt' else r'^([A-Za-z]:)?\\')
        self.assertNotIn('/', value)
        self.assertNotIn('\\\\', value)
        self.assertIn(('"%s":%s' % (key, json.dumps(value))).encode('utf-8'), raw)

    # ---- the tests ----

    def test_1_export(self):
        m = self.manifest
        self.assertEqual((m['format'], m['version']), ('synedria-migration', 1))
        self.assertEqual((m['source']['pathStyle'], m['target']['pathStyle']), ('posix', 'windows'))
        self.assertEqual([p['name'] for p in m['projects']], ['bento', 'pathfinders', 'rook'])
        self.assertEqual([p['targetName'] for p in m['projects']], ['Bento', 'magazines', 'Rook'])
        kinds = {}
        for e in m['files']:
            kinds[e['kind']] = kinds.get(e['kind'], 0) + 1
        self.assertEqual(kinds, {'transcript': 6, 'subagent': 2, 'sidecar': 1, 'memory': 1, 'desktop': 5, 'env': 3})
        paths = [e['path'] for e in m['files']]
        self.assertFalse([p for p in paths if 'other' in p or SID7 in p])          # outside the root: not packed
        self.assertEqual(sorted(p for p in paths if p.startswith('env/')),
                         ['env/pathfinders/.env', 'env/rook/.env', 'env/rook/sub/.env.local'])
        # every staged file: SHA-256 of the manifest = the copy = the Mac original
        for e in m['files']:
            staged = read(os.path.join(self.stage, *e['path'].split('/')))
            self.assertEqual((len(staged), sha(staged)), (e['bytes'], e['sha256']), e['path'])
            self.assertEqual(sha(read(self.mac.source_of(e['path']))), e['sha256'], e['path'])
        # with --staging-only the marker file is removed: the folder is exactly the package
        on_disk = set(k for k, v in tree(self.stage).items() if v != 'dir')
        self.assertEqual(on_disk, set(paths) | {'manifest.json'})
        for base, _d, files in os.walk(self.stage):
            for name in files:
                self.assertNotIn(DECOY.encode('ascii'), read(os.path.join(base, name)))

    def test_2_import_execute_and_again(self):
        pc = self.pc('win-main')
        # dry run first: nothing is written
        before = tree(pc.top)
        code, out, err = self.run_imp(*self.imp_args(pc))
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(pc.top), before)
        self.assertIn('Records would be new: 5, same: 0', out)

        code, out, err = self.run_imp(*self.imp_args(pc, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertIn('Copying 10 conversation files ...', err)
        m = self.manifest

        # every file of the package arrived where the rules say
        folders = self.expected_folders(pc)
        self.assertEqual(sorted(os.listdir(os.path.join(pc.home, '.claude', 'projects'))), sorted(folders.values()))
        self.assertTrue(folders['-Users-dorothea-dev-rook'].endswith('-works-Rook'))
        self.assertTrue(folders['-Users-dorothea-dev-rook--claude-worktrees-fix-1'].endswith('-works-Rook--claude-worktrees-fix-1'))
        self.assertTrue(folders['-Users-dorothea-dev-pathfinders'].endswith('-works-magazines'))
        counts = {'same bytes': 0, 'jsonl rewritten': 0, 'desktop': 0}
        for e in m['files']:
            dest = self.expected_dest(pc, e['path'])
            self.assertTrue(os.path.isfile(dest), e['path'])
            got = read(dest)
            src = read(os.path.join(self.stage, *e['path'].split('/')))
            if e['kind'] == 'desktop':
                counts['desktop'] += 1
                rec = json.loads(got.decode('utf-8'))
                orig = json.loads(src.decode('utf-8'))
                for key in ('cwd', 'originCwd'):
                    self.assertEqual(rec[key], self.map_mac(pc, orig[key]))
                    self.assert_windows_value(got, key, rec[key])
                self.assertEqual(rec['bridgeSessionIds'], [])
                self.assertEqual(rec['sideSessionNotes'], orig['sideSessionNotes'])     # text stays
                self.assertEqual(rec['spawnSeed'], orig['spawnSeed'])
                self.assertEqual(rec['shellFolders'], [self.map_mac(pc, v) for v in orig['shellFolders']])
                continue
            if e['path'].endswith('.jsonl'):
                counts['jsonl rewritten'] += 1
                got_lines, src_lines = got.split(b'\n'), src.split(b'\n')
                self.assertEqual(len(got_lines), len(src_lines), e['path'])
                for g, s in zip(got_lines, src_lines):
                    if not s:
                        self.assertEqual(g, s)
                        continue
                    so, go = json.loads(s.decode('utf-8')), json.loads(g.decode('utf-8'))
                    if 'cwd' in so:
                        self.assertEqual(go['cwd'], self.map_mac(pc, so['cwd']))
                        if so['cwd'].startswith(MAC_ROOT + '/'):
                            self.assert_windows_value(g, 'cwd', go['cwd'])
                        else:
                            self.assertEqual(go['cwd'], so['cwd'])                # no mapping: stays
                    if MAC_HOME.encode('ascii') not in s:
                        self.assertEqual(g, s)                                      # no path at all: byte for byte
                continue
            counts['same bytes'] += 1
            self.assertEqual(sha(got), e['sha256'], e['path'])                      # memory, tool results, .env
        self.assertEqual(counts, {'same bytes': 6, 'jsonl rewritten': 7, 'desktop': 5})

        # the detailed fields of the big transcript (level 2)
        rook = pc.logical('Rook')
        lines = [json.loads(x.decode('utf-8')) for x in
                 read(self.expected_dest(pc, 'projects/-Users-dorothea-dev-rook/' + SID1 + '.jsonl')).split(b'\n') if x]
        self.assertEqual(lines[2]['serverClassifierContext']['context'],
                         {'live_cwd': rook, 'git_state': {'cwd': rook + '\\src', 'root': rook}})
        self.assertEqual(lines[2]['message']['content'][0]['input']['file_path'], MROOK + '/src/main.py')
        self.assertEqual(lines[3]['attachment']['snapshot']['additionalWorkingDirectories'],
                         [pc.logical('magazines'), '/Volumes/other/x'])
        self.assertEqual(lines[4]['trackingPath'], wl(os.path.join(pc.home, '.claude', 'projects', imp.enc_path(rook)))
                         + '\\' + SID1 + '\\history')
        self.assertEqual(lines[6]['relocatedCwd'], rook)
        self.assertEqual(lines[7]['lastPrompt'], 'ls ' + MROOK)                     # text: level 2 leaves it
        # the Desktop folder: the old record untouched, a backup of the org folder, no credentials in the backup
        self.assertEqual(json.loads(read(os.path.join(pc.org, 'local_' + SID_PC + '.json')).decode('utf-8'))['title'],
                         'already here')
        self.assertEqual(len(os.listdir(pc.org)), 6)
        backups = os.listdir(os.path.join(pc.home, 'synedria-backups'))
        self.assertEqual(len(backups), 1)
        b = os.path.join(pc.home, 'synedria-backups', backups[0])
        self.assertEqual(os.listdir(os.path.join(b, 'desktop', 'acc-pc', 'org-pc')), ['local_' + SID_PC + '.json'])
        self.assertTrue(os.path.isfile(os.path.join(b, 'settings.json')))
        self.assertFalse(os.path.exists(os.path.join(b, '.credentials.json')))
        self.assertIn('Records new: 5, same: 0, different (left alone): 0', out)
        self.assertIn('Account and organisation folder used: `' + pc.org + '`', out)
        self.assertIn('bento -> Bento', out)
        self.assertIn('Project folders that do not exist here: `' + pc.logical('Bento') + '`', out)
        self.assertIn('History folder `-Users-dorothea-dev-rook-docs` has no known cwd: its files go to `'
                      + imp.enc_path(rook) + '-docs`', out)

        # second run: nothing is written
        after = tree(pc.top)
        code, out, err = self.run_imp(*self.imp_args(pc, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(pc.top), after)
        self.assertNotIn('Copying', err)
        self.assertIn('Comparing 10 conversation files: all of them are here already', err)
        self.assertIn('Records new: 0, same: 5, different (left alone): 0', out)
        self.assertIn('Backup: not made, there was nothing to write', out)

        # the fake Mac and the staging folder did not change
        self.assertEqual(tree(self.mac.top), SHARED['mac_before'])
        self.assertEqual(tree(self.stage), SHARED['stage_before'])

    def test_3_refuses_while_the_claude_app_runs(self):
        pc = self.pc('win-running')
        imp.claude_app_running = lambda: True
        code, out, err = self.run_imp(*self.imp_args(pc, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertIn('STOPPED, no record was written: the Claude app is running; quit Claude', out)
        self.assertEqual(os.listdir(pc.org), ['local_' + SID_PC + '.json'])
        # the conversations and the .env files are still imported
        self.assertTrue(os.path.isfile(os.path.join(pc.dev, 'Rook', '.env')))
        self.assertTrue(os.path.isfile(os.path.join(pc.dev, 'magazines', '.env')))
        # no Desktop backup was made: no record is written
        for name in os.listdir(os.path.join(pc.home, 'synedria-backups')):
            self.assertFalse(os.path.exists(os.path.join(pc.home, 'synedria-backups', name, 'desktop')))

    def test_4_importer_as_a_command_dry_run(self):
        """The importer as a real command (a dry run never writes, whatever runs on this computer)."""
        pc = self.pc('win-cli')
        before = tree(pc.top)
        proc = subprocess.run([sys.executable, '-I', '-X', 'utf8', IMPORTER] + self.imp_args(pc),
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                              env=child_env(os.path.join(SHARED['base'], 'temp')), cwd=SHARED['base'])
        out = proc.stdout.decode('utf-8', 'replace')
        self.texts.extend([out, proc.stderr.decode('utf-8', 'replace')])
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(tree(pc.top), before)
        self.assertIn('Records would be new: 5', out)


class CaseOfTheMac(unittest.TestCase):
    """macOS ignores case: a conversation started in ~/dev/Rook belongs to the folder ~/dev/rook.

    The exporter groups it under rook; the importer must then map it too (its own fake trees)."""

    def setUp(self):
        self._running = imp.claude_app_running
        imp.claude_app_running = lambda: False

    def tearDown(self):
        imp.claude_app_running = self._running

    @unittest.skipUnless(sys.platform == 'darwin', 'needs the case-insensitive file system of a Mac')
    def test_cwd_with_another_case_than_the_folder(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(remove_fake_tree, base)
        top = os.path.join(base, 'mac')
        src = os.path.join(top, 'Users', 'dorothea', 'dev')
        projects = os.path.join(top, 'Users', 'dorothea', '.claude', 'projects')
        desk = os.path.join(top, 'Users', 'dorothea', 'Library', 'Application Support', 'Claude')
        org = os.path.join(desk, 'claude-code-sessions', 'acc-mac', 'org-mac')
        write(os.path.join(src, 'rook', 'README.md'), b'rook\n')
        upper = MAC_ROOT + '/Rook'                                  # the folder on the disk is "rook"
        write(os.path.join(projects, '-Users-dorothea-dev-rook', SID1 + '.jsonl'),
              J({"type": "user", "cwd": upper, "sessionId": SID1}) + b'\n'
              + J({"type": "user", "cwd": upper + "/src", "sessionId": SID1}) + b'\n')
        write(os.path.join(org, 'local_' + SID1 + '.json'), J(mac_record(SID1, upper)))
        temp = os.path.join(base, 'temp')
        os.makedirs(temp)
        stage = os.path.join(base, 'stage')
        args = ['--source-root', src, '--source-root-as', MAC_ROOT, '--projects-root', projects,
                '--projects-root-as', MAC_PROJECTS, '--desktop-dir', desk, '--source-home', MAC_HOME,
                '--source-user', 'dorothea', '--source-computer', 'tango-fake', '--target-user', 'workplace',
                '--target-home', 'C:\\Users\\workplace', '--target-root', 'C:\\_works', '--name-map', 'rook=Rook',
                '--execute', '--staging-only', '--staging-dir', stage]
        proc = subprocess.run([sys.executable, '-I', '-X', 'utf8', EXPORTER] + args,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                              env=child_env(temp), cwd=base)
        out = proc.stdout.decode('utf-8', 'replace').replace('\r\n', '\n')
        self.assertEqual(proc.returncode, 0, proc.stderr)
        manifest = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        self.assertEqual(manifest['source']['os'], 'macos')
        self.assertEqual(sorted(e['kind'] for e in manifest['files']), ['desktop', 'transcript'])
        self.assertIn('## cwd values with no row in the path map\n\n- none\n', out)

        pc = FakePC(base, 'win-case')
        code, iout, ierr = run_import(stage, '--home', pc.home, '--dev-root', pc.dev, '--desktop', 'all',
                                      '--desktop-dir', pc.data, '--execute')
        self.assertEqual(code, 0, ierr)
        rook = pc.logical('Rook')
        conv = os.path.join(pc.home, '.claude', 'projects', imp.enc_path(rook), SID1 + '.jsonl')
        lines = [json.loads(x.decode('utf-8')) for x in read(conv).split(b'\n') if x]
        self.assertEqual([x['cwd'] for x in lines], [rook, rook + '\\src'])
        rec = json.loads(read(os.path.join(pc.org, 'local_' + SID1 + '.json')).decode('utf-8'))
        self.assertEqual((rec['cwd'], rec['originCwd'], rec['shellFolders']), (rook, rook, [rook, rook + '\\src']))
        self.assertIn('## Paths with no mapping\n\nNone.\n', iout)  # no path of the Mac stays unmapped


if __name__ == '__main__':
    unittest.main()
