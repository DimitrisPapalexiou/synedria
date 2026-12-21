# -*- coding: ascii -*-
"""End to end, Mac -> Mac: scripts/mac/export-for-windows.py with --target-style posix, then
scripts/mac/import-from-windows.py on the other Mac (here: a fake home in a temp folder).

Run from the repository folder:

    python3 -I -X utf8 -m unittest discover -s tests -p "test_mac_to_mac.py" -v

Everything here is FAKE data, in new folders "syn-m2m-e2e-*" under the system temp folder, removed at
the end. Nothing under the real ~/.claude or ~/Library is read or written.

  mac-a/Users/a/dev/{rook,site,notes}                projects of the fake Mac A (logical home /Users/a)
  mac-a/Users/a/.claude/projects/-Users-a-dev-...    history (posix cwd values)
  mac-a/Users/a/Library/Application Support/Claude/claude-code-sessions/acc-a/org-a   Desktop records
  mac-*/Users/b                                      fake home of Mac B (the manifest says /Users/b, the
                                                     real folder is in the temp tree, so the importer moves
                                                     the root under it)

The exporter runs as a real command (a child process) with every root given, --target-style posix and
--source-os macos (so that a test on Linux behaves like a package made on a Mac), --execute --staging-only
(no archive, no 7-Zip). The importer runs in this process, so that the check "is the Claude app running"
can be replaced. No network and no git are used.

Python 3.8 or newer, standard library only. ASCII only.
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
EXPORTER = os.path.join(REPO, 'scripts', 'mac', 'export-for-windows.py')
IMPORTER = os.path.join(REPO, 'scripts', 'mac', 'import-from-windows.py')
TEMP_PREFIX = 'syn-m2m-e2e-'


def load(path, name):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


imp = load(IMPORTER, 'synedria_import_e2e_m2m')

A_HOME = '/Users/a'
A_ROOT = A_HOME + '/dev'
A_PROJECTS = A_HOME + '/.claude/projects'
ROOK = A_ROOT + '/rook'
SITE = A_ROOT + '/site'
NOTES = A_ROOT + '/notes'
B_HOME = '/Users/b'

GREEK = '\u0393\u03b5\u03b9\u03b1 \u03c3\u03bf\u03c5'
SID1 = '11111111-1111-4111-8111-111111111111'   # rook
SID2 = '22222222-2222-4222-8222-222222222222'   # rook, worktree
SID3 = '33333333-3333-4333-8333-333333333333'   # site
SID5 = '55555555-5555-4555-8555-555555555555'   # notes
SID7 = '77777777-7777-4777-8777-777777777777'   # outside the source root: not packed
SID_B = '99999999-9999-4999-8999-999999999999'  # a record that is already on Mac B

ENV_SECRET = 'FAKE_M2M_SECRET_ROOK'
FAKE_CREDENTIAL = 'FAKE_M2M_CREDENTIAL'
COLON_MEMORY = 'memory/meeting 12:30 notes.md'
COLON_RESULT = SID1 + '/tool-results/log 12:30.txt'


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


def claude_code_folder(path):
    """The rule of Claude Code, written here again on purpose: every non [A-Za-z0-9] char becomes '-'."""
    return re.sub(r'[^A-Za-z0-9]', '-', path)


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


def remove_fake_tree(folder):
    if folder and os.path.basename(folder).startswith(TEMP_PREFIX):
        shutil.rmtree(folder, ignore_errors=True)


def child_env(temp):
    env = dict(os.environ)
    env.update({'PYTHONIOENCODING': 'utf-8', 'PYTHONDONTWRITEBYTECODE': '1', 'TEMP': temp, 'TMP': temp,
                'TMPDIR': temp})
    return env


def run_export(base, args):
    temp = os.path.join(base, 'temp')
    if not os.path.isdir(temp):
        os.makedirs(temp)
    proc = subprocess.run([sys.executable, '-I', '-X', 'utf8', EXPORTER] + args,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                          env=child_env(temp), cwd=base)
    return proc.returncode, proc.stdout.decode('utf-8', 'replace'), proc.stderr.decode('utf-8', 'replace')


def run_import(*argv):
    """The importer in this process. Returns (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = imp.main([str(a) for a in argv])
        except SystemExit as exc:
            code = exc.code
    return code, out.getvalue(), err.getvalue()


# --- the fake Macs -------------------------------------------------------------

def rook_transcript(sid):
    lines = [
        {"type": "custom-title", "customTitle": GREEK, "sessionId": sid},
        {"parentUuid": None, "type": "user", "message": {"role": "user", "content": GREEK + " open " + ROOK + "/src/main.py"},
         "uuid": "u1", "cwd": ROOK, "sessionId": sid},
        {"type": "assistant", "message": {"role": "assistant", "content": [
            {"type": "tool_use", "id": "toolu_1", "name": "Read", "input": {"file_path": ROOK + "/src/main.py"}}]},
         "serverClassifierContext": {"context": {"live_cwd": ROOK, "git_state": {"cwd": ROOK + "/src", "root": ROOK}}},
         "uuid": "a1", "cwd": ROOK + "/src", "sessionId": sid},
        {"type": "file-history-delta", "trackingPath": A_PROJECTS + "/-Users-a-dev-rook/" + sid + "/history",
         "backup": {"realParentDir": ROOK + "/src", "name": "b1"}},
        {"type": "user", "cwd": A_HOME + "/elsewhere/x", "sessionId": sid},
        {"type": "last-prompt", "lastPrompt": "ls " + ROOK, "sessionId": sid},
        {"type": "custom-title", "customTitle": "no path here", "sessionId": sid},
    ]
    return b'\n'.join(J(x) for x in lines) + b'\n'


def record(sid, cwd, **more):
    obj = {"sessionId": "local_" + sid, "cliSessionId": sid, "title": GREEK, "cwd": cwd, "originCwd": cwd,
           "bridgeSessionIds": ["bridge-1"], "gitAnchorsFolderRealpath": cwd,
           "folderPlace": {"cwd": cwd, "realPath": cwd, "origin": {"cwd": cwd, "realPath": cwd}},
           "shellFolders": [cwd, cwd + "/src"],
           "sideSessionNotes": [{"report": "Worked in " + cwd + "/src."}],
           "spawnSeed": {"platform": "darwin", "shell": "zsh"}}
    obj.update(more)
    return obj


class FakeMacA(object):
    """The source Mac. name: the folder in the temp tree (several are built for different tests)."""

    def __init__(self, base, name='mac-a'):
        self.top = os.path.join(base, name)
        home = os.path.join(self.top, 'Users', 'a')
        self.src = os.path.join(home, 'dev')
        self.projects = os.path.join(home, '.claude', 'projects')
        self.desk = os.path.join(home, 'Library', 'Application Support', 'Claude')
        self.org = os.path.join(self.desk, 'claude-code-sessions', 'acc-a', 'org-a')
        self._build()

    def hist(self, name, rel, data):
        write(os.path.join(self.projects, name, *rel.split('/')), data)

    def _build(self):
        write(os.path.join(self.src, 'rook', 'README.md'), b'rook\n')
        write(os.path.join(self.src, 'rook', '.env'), ('API_KEY=' + ENV_SECRET + '\n').encode('ascii'))
        write(os.path.join(self.src, 'site', 'index.html'), b'<p>site</p>\n')
        write(os.path.join(self.src, 'notes', 'README.md'), b'notes\n')
        h = '-Users-a-dev-'
        self.hist(h + 'rook', SID1 + '.jsonl', rook_transcript(SID1))
        self.hist(h + 'rook', COLON_MEMORY, ('- ' + GREEK + ' at ' + ROOK + '\n').encode('utf-8'))
        self.hist(h + 'rook', COLON_RESULT, b'12:30 log\n')
        self.hist(h + 'rook', SID1 + '/subagents/agent-a.jsonl',
                  J({"type": "user", "cwd": ROOK, "sessionId": SID1, "isSidechain": True}) + b'\n')
        self.hist(h + 'rook--claude-worktrees-fix-1', SID2 + '.jsonl',
                  J({"type": "user", "cwd": ROOK + '/.claude/worktrees/fix-1', "sessionId": SID2}) + b'\n')
        self.hist(h + 'site', SID3 + '.jsonl', J({"type": "user", "cwd": SITE, "sessionId": SID3}) + b'\n')
        self.hist(h + 'notes', SID5 + '.jsonl', J({"type": "user", "cwd": NOTES, "sessionId": SID5}) + b'\n')
        self.hist('-Users-a-elsewhere', SID7 + '.jsonl', J({"type": "user", "cwd": A_HOME + "/elsewhere"}) + b'\n')
        for sid, cwd in ((SID1, ROOK), (SID3, SITE), (SID5, NOTES)):
            write(os.path.join(self.org, 'local_' + sid + '.json'), J(record(sid, cwd)))

    def args(self, target_root, *more):
        return ['--source-root', self.src, '--source-root-as', A_ROOT,
                '--projects-root', self.projects, '--projects-root-as', A_PROJECTS,
                '--desktop-dir', self.desk, '--source-home', A_HOME, '--source-user', 'a',
                '--source-computer', 'macbook-fake', '--source-os', 'macos',
                '--target-style', 'posix', '--target-user', 'b', '--target-home', B_HOME,
                '--target-root', target_root] + list(more)

    def source_of(self, path):
        parts = path.split('/')
        if parts[0] == 'projects':
            return os.path.join(self.projects, *parts[1:])
        if parts[0] == 'env':
            return os.path.join(self.src, *parts[1:])
        return os.path.join(self.desk, 'claude-code-sessions', *parts[1:])


class FakeMacB(object):
    """The target Mac: a home in the temp tree with its own project folders and Desktop org folders."""

    def __init__(self, base, name, orgs=('org-b',), root_name='dev'):
        self.top = os.path.join(base, name)
        self.home = os.path.join(self.top, 'Users', 'b')
        self.dev = os.path.join(self.home, root_name)
        self.data = os.path.join(self.home, 'Library', 'Application Support', 'Claude')
        write(os.path.join(self.home, '.claude', 'settings.json'), b'{"theme":"dark"}\n')
        write(os.path.join(self.home, '.claude', '.credentials.json'), ('{"x":"' + FAKE_CREDENTIAL + '"}').encode('ascii'))
        for p in ('rook', 'site', 'notes'):
            write(os.path.join(self.dev, p, 'README.md'), b'# clone\n')
        self.orgs = []
        for org in orgs:
            folder = os.path.join(self.data, 'claude-code-sessions', 'acc-b', org)
            write(os.path.join(folder, 'local_' + SID_B + '.json'),
                  J({"sessionId": "local_" + SID_B, "cwd": self.dev + "/rook", "title": "already here"}))
            self.orgs.append(folder)

    def import_args(self, stage, *more):
        return [stage, '--home', self.home, '--desktop', 'all', '--desktop-dir', self.data] + list(more)


SHARED = {}


def setUpModule():
    if os.name == 'nt':
        # A package for a Mac is never imported on Windows; names with a colon or a quote cannot exist there.
        raise unittest.SkipTest('Mac -> Mac packages are made and imported on a Mac (or Linux)')
    base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
    SHARED['base'] = base
    try:
        mac = FakeMacA(base)
        SHARED['mac'] = mac
        SHARED['mac_before'] = tree(mac.top)
        # 1. everything, target root /Users/b/dev
        stage = os.path.join(base, 'stage-all')
        SHARED['all'] = run_export(base, mac.args(B_HOME + '/dev', '--execute', '--staging-only', '--staging-dir', stage,
                                                  '--report', os.path.join(base, 'export-report.md')))
        SHARED['stage'] = stage
        SHARED['stage_before'] = tree(stage) if os.path.isdir(stage) else {}
        if SHARED['all'][0] == 0:
            SHARED['manifest'] = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        # 2. one project, another root
        stage2 = os.path.join(base, 'stage-only')
        SHARED['only'] = run_export(base, mac.args(B_HOME + '/code', '--only', 'rook', '--execute', '--staging-only',
                                                   '--staging-dir', stage2))
        SHARED['stage_only'] = stage2
        if SHARED['only'][0] == 0:
            SHARED['manifest_only'] = json.loads(read(os.path.join(stage2, 'manifest.json')).decode('utf-8'))
    except BaseException:
        remove_fake_tree(base)
        raise


def tearDownModule():
    remove_fake_tree(SHARED.get('base'))


class E2E(unittest.TestCase):
    def setUp(self):
        code, out, err = SHARED['all']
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
            for s in (ENV_SECRET, FAKE_CREDENTIAL):
                self.assertNotIn(s, text)

    def b(self, name, **kw):
        return FakeMacB(SHARED['base'], name, **kw)

    def run_imp(self, *argv):
        code, out, err = run_import(*argv)
        self.texts.extend([out, err])
        return code, out, err

    # ---- the package ----

    def test_1_manifest_is_a_posix_to_posix_package(self):
        m = self.manifest
        self.assertEqual((m['format'], m['version']), ('synedria-migration', 1))
        self.assertEqual((m['source']['os'], m['source']['pathStyle']), ('macos', 'posix'))
        self.assertEqual(m['target'], {'os': 'macos', 'pathStyle': 'posix', 'user': 'b', 'home': B_HOME,
                                       'root': B_HOME + '/dev'})
        self.assertEqual([p['name'] for p in m['projects']], ['notes', 'rook', 'site'])
        self.assertEqual([p['targetPath'] for p in m['projects']],
                         [B_HOME + '/dev/notes', B_HOME + '/dev/rook', B_HOME + '/dev/site'])
        self.assertNotIn('\\', json.dumps(m))                       # no Windows path anywhere
        rows = dict((r['from'], r['to']) for r in m['pathMap'])
        self.assertEqual(rows[ROOK], B_HOME + '/dev/rook')
        self.assertEqual(rows[A_PROJECTS + '/-Users-a-dev-rook'],
                         B_HOME + '/.claude/projects/' + claude_code_folder(B_HOME + '/dev/rook'))
        self.assertEqual(rows[A_PROJECTS + '/-Users-a-dev-rook--claude-worktrees-fix-1'],
                         B_HOME + '/.claude/projects/' + claude_code_folder(B_HOME + '/dev/rook/.claude/worktrees/fix-1'))
        paths = [e['path'] for e in m['files']]
        # a colon is a normal letter on a Mac: kept (the Windows export leaves such files out)
        self.assertIn('projects/-Users-a-dev-rook/' + COLON_MEMORY, paths)
        self.assertIn('projects/-Users-a-dev-rook/' + COLON_RESULT, paths)
        self.assertFalse([p for p in paths if 'elsewhere' in p or SID7 in p])
        for e in m['files']:
            staged = read(os.path.join(self.stage, *e['path'].split('/')))
            self.assertEqual((len(staged), sha(staged)), (e['bytes'], e['sha256']), e['path'])
            self.assertEqual(sha(read(self.mac.source_of(e['path']))), e['sha256'], e['path'])
        self.assertNotIn('left out', ' '.join(m['warnings']))
        self.assertEqual(tree(self.mac.top), SHARED['mac_before'])    # the source was only read

    def test_2_another_root_and_only(self):
        code, out, err = SHARED['only']
        self.assertEqual(code, 0, err)
        m = SHARED['manifest_only']
        self.assertEqual(m['target']['root'], B_HOME + '/code')
        self.assertEqual([p['name'] for p in m['projects']], ['rook'])
        paths = [e['path'] for e in m['files']]
        self.assertFalse([p for p in paths if SID3 in p or SID5 in p or '-site' in p or '-notes' in p])
        self.assertEqual(sorted(e['kind'] for e in m['files']).count('desktop'), 1)
        self.assertIn('## Projects left out by --only', out)
        pb = self.b('mac-b-code', root_name='code')
        code, iout, ierr = self.run_imp(*pb.import_args(SHARED['stage_only'], '--execute'))
        self.assertEqual(code, 0, ierr)
        # the root of the package (/Users/b/code) is moved under the real home of Mac B
        rook = pb.dev + '/rook'
        names = sorted(os.listdir(os.path.join(pb.home, '.claude', 'projects')))
        self.assertEqual(names, sorted([claude_code_folder(rook), claude_code_folder(rook + '/.claude/worktrees/fix-1')]))
        self.assertTrue(os.path.isfile(os.path.join(pb.dev, 'rook', '.env')))
        self.assertFalse(os.path.exists(os.path.join(pb.home, 'dev')))

    def test_3_dry_run_writes_nothing_then_execute_then_nothing_new(self):
        pb = self.b('mac-b-main')
        before = tree(pb.top)
        code, out, err = self.run_imp(*pb.import_args(self.stage))
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(pb.top), before)                          # dry run: not one byte
        self.assertIn('Records would be new: 3, same: 0', out)

        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        folders = {
            '-Users-a-dev-rook': claude_code_folder(pb.dev + '/rook'),
            '-Users-a-dev-rook--claude-worktrees-fix-1': claude_code_folder(pb.dev + '/rook/.claude/worktrees/fix-1'),
            '-Users-a-dev-site': claude_code_folder(pb.dev + '/site'),
            '-Users-a-dev-notes': claude_code_folder(pb.dev + '/notes'),
        }
        hist = os.path.join(pb.home, '.claude', 'projects')
        self.assertEqual(sorted(os.listdir(hist)), sorted(folders.values()))
        # the rule of Claude Code, spelled out for the real folder of the test
        self.assertTrue(folders['-Users-a-dev-rook'].endswith('-dev-rook'))
        self.assertNotIn('/', ''.join(folders.values()))
        counts = {'transcripts': 0, 'same bytes': 0, 'desktop': 0}
        for e in self.manifest['files']:
            parts = e['path'].split('/')
            src = read(os.path.join(self.stage, *parts))
            if parts[0] == 'projects':
                dest = os.path.join(hist, folders[parts[1]], *parts[2:])
            elif parts[0] == 'env':
                dest = os.path.join(pb.dev, *parts[1:])
            else:
                dest = os.path.join(pb.orgs[0], parts[3])
            self.assertTrue(os.path.isfile(dest), e['path'])
            got = read(dest)
            if e['kind'] == 'desktop':
                counts['desktop'] += 1
                rec, orig = json.loads(got.decode('utf-8')), json.loads(src.decode('utf-8'))
                self.assertEqual(rec['cwd'], rec['originCwd'])
                self.assertTrue(rec['cwd'].startswith(pb.dev + '/'), rec['cwd'])
                self.assertEqual(rec['bridgeSessionIds'], [])
                self.assertEqual(rec['sideSessionNotes'], orig['sideSessionNotes'])   # text stays
                self.assertEqual(rec['shellFolders'][1], rec['cwd'] + '/src')
                continue
            if e['path'].endswith('.jsonl'):
                counts['transcripts'] += 1
                for g, s in zip(got.split(b'\n'), src.split(b'\n')):
                    if s and A_HOME.encode('ascii') not in s:
                        self.assertEqual(g, s)                                 # no path at all: byte for byte
                continue
            counts['same bytes'] += 1
            self.assertEqual(sha(got), e['sha256'], e['path'])
        self.assertEqual(counts, {'transcripts': 5, 'same bytes': 3, 'desktop': 3})
        # the big transcript: level 2 fields moved, free text left as it is
        lines = [json.loads(x.decode('utf-8')) for x in
                 read(os.path.join(hist, folders['-Users-a-dev-rook'], SID1 + '.jsonl')).split(b'\n') if x]
        rook = pb.dev + '/rook'
        self.assertEqual(lines[1]['cwd'], rook)
        self.assertEqual(lines[2]['serverClassifierContext']['context'],
                         {'live_cwd': rook, 'git_state': {'cwd': rook + '/src', 'root': rook}})
        self.assertEqual(lines[2]['message']['content'][0]['input']['file_path'], ROOK + '/src/main.py')
        self.assertEqual(lines[3]['trackingPath'], hist + '/' + folders['-Users-a-dev-rook'] + '/' + SID1 + '/history')
        self.assertEqual(lines[4]['cwd'], A_HOME + '/elsewhere/x')              # no row in the map: stays
        self.assertEqual(lines[5]['lastPrompt'], 'ls ' + ROOK)
        # the old record on Mac B is untouched; credentials and settings too; a backup of the org folder exists
        self.assertEqual(json.loads(read(os.path.join(pb.orgs[0], 'local_' + SID_B + '.json')).decode('utf-8'))['title'],
                         'already here')
        self.assertEqual(json.loads(read(os.path.join(pb.home, '.claude', 'settings.json')).decode('utf-8')),
                         {'theme': 'dark'})
        backups = os.listdir(os.path.join(pb.home, 'synedria-backups'))
        self.assertEqual(len(backups), 1)
        self.assertFalse(os.path.exists(os.path.join(pb.home, 'synedria-backups', backups[0], '.credentials.json')))
        self.assertIn('Records new: 3, same: 0, different (left alone): 0', out)

        # second run: nothing is written
        after = tree(pb.top)
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(pb.top), after)
        self.assertIn('Records new: 0, same: 3, different (left alone): 0', out)
        self.assertIn('Backup: not made, there was nothing to write', out)
        self.assertEqual(tree(self.mac.top), SHARED['mac_before'])
        self.assertEqual(tree(self.stage), SHARED['stage_before'])

    def test_4_colon_names_arrive(self):
        pb = self.b('mac-b-colon')
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        folder = os.path.join(pb.home, '.claude', 'projects', claude_code_folder(pb.dev + '/rook'))
        self.assertEqual(read(os.path.join(folder, *COLON_MEMORY.split('/'))),
                         ('- ' + GREEK + ' at ' + ROOK + '\n').encode('utf-8'))
        self.assertEqual(read(os.path.join(folder, *COLON_RESULT.split('/'))), b'12:30 log\n')

    # ---- Desktop records: one org, none, two ----

    def test_5_desktop_with_one_org_is_the_default_case(self):
        pb = self.b('mac-b-one-org')
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertEqual(len(os.listdir(pb.orgs[0])), 4)               # 3 new + the old one
        self.assertIn('Account and organisation folder used: `' + pb.orgs[0] + '`', out)

    def test_6_desktop_without_an_org_stops_but_conversations_go_on(self):
        pb = self.b('mac-b-no-org', orgs=())
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertIn('STOPPED, no record was written', out)
        self.assertIn('no <account>/<org> folder was found', out)
        self.assertFalse(os.path.isdir(os.path.join(pb.data, 'claude-code-sessions')))
        self.assertTrue(os.path.isfile(os.path.join(pb.dev, 'rook', '.env')))
        self.assertEqual(len(os.listdir(os.path.join(pb.home, '.claude', 'projects'))), 4)

    def test_7_desktop_with_two_orgs_stops(self):
        pb = self.b('mac-b-two-orgs', orgs=('org-b', 'org-c'))
        before = [tree(o) for o in pb.orgs]
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertIn('STOPPED, no record was written', out)
        self.assertIn('more than one <account>/<org> folder was found', out)
        self.assertEqual([tree(o) for o in pb.orgs], before)
        self.assertEqual(len(os.listdir(os.path.join(pb.home, '.claude', 'projects'))), 4)   # the rest still goes

    def test_8_refuses_records_while_the_claude_app_runs(self):
        pb = self.b('mac-b-running')
        imp.claude_app_running = lambda: True
        code, out, err = self.run_imp(*pb.import_args(self.stage, '--execute'))
        self.assertEqual(code, 0, err)
        self.assertIn('STOPPED, no record was written: the Claude app is running; quit Claude', out)
        self.assertEqual(os.listdir(pb.orgs[0]), ['local_' + SID_B + '.json'])
        self.assertTrue(os.path.isfile(os.path.join(pb.dev, 'rook', '.env')))

    def test_9_importer_as_a_command_dry_run(self):
        pb = self.b('mac-b-cli')
        before = tree(pb.top)
        proc = subprocess.run([sys.executable, '-I', '-X', 'utf8', IMPORTER] + pb.import_args(self.stage),
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                              env=child_env(os.path.join(SHARED['base'], 'temp')), cwd=SHARED['base'])
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(tree(pb.top), before)
        self.assertIn('Records would be new: 3', proc.stdout.decode('utf-8', 'replace'))


class ExporterPosixRules(unittest.TestCase):
    """Input checks, names and case of --target-style posix (own small fake trees)."""

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(remove_fake_tree, self.base)

    def small_mac(self, hist_files=()):
        src = os.path.join(self.base, 'm', 'Users', 'a', 'dev')
        projects = os.path.join(self.base, 'm', 'Users', 'a', '.claude', 'projects')
        write(os.path.join(src, 'rook', 'README.md'), b'rook\n')
        write(os.path.join(src, 'site', 'README.md'), b'site\n')
        for rel, cwd in (('-Users-a-dev-rook/' + SID1 + '.jsonl', ROOK), ('-Users-a-dev-site/' + SID3 + '.jsonl', SITE)):
            write(os.path.join(projects, *rel.split('/')), J({"type": "user", "cwd": cwd, "sessionId": SID1}) + b'\n')
        for rel in hist_files:
            write(os.path.join(projects, '-Users-a-dev-rook', *rel.split('/')), b'x\n')
        return ['--source-root', src, '--source-root-as', A_ROOT, '--projects-root', projects,
                '--projects-root-as', A_PROJECTS, '--desktop-dir', os.path.join(self.base, 'no-desktop'),
                '--source-home', A_HOME, '--source-user', 'a', '--source-computer', 'fake', '--source-os', 'macos']

    def export(self, args, *more):
        return run_export(self.base, args + list(more))

    def refused(self, args, message, *more):
        """The export stops with exit code 1 and exactly this reason (and nothing is written)."""
        code, out, err = self.export(args, *more)
        self.assertEqual(code, 1, (more, err))
        self.assertIn('ERROR: ' + message, err, more)
        self.assertEqual(out, '')

    def test_target_paths_must_be_absolute_posix_paths(self):
        args = self.small_mac()
        absolute = ('must be an absolute posix path that starts with "/" and has no empty part, no "." and no ".."')
        posix = ['--target-style', 'posix']
        for opt, other, value in (
                ('--target-home', ('--target-root', '/Users/b/dev'), 'C:\\Users\\b'),
                ('--target-root', ('--target-home', '/Users/b'), 'dev'),
                ('--target-home', ('--target-root', '/Users/b/dev'), 'Users/b'),
                ('--target-root', ('--target-home', '/Users/b'), '/Users/b/../x'),
                ('--target-root', ('--target-home', '/Users/b'), '/Users/b/./dev'),
                ('--target-root', ('--target-home', '/Users/b'), '/Users/b//dev'),
                ('--target-home', ('--target-root', '/Users/b/dev'), '/Users//b'),
                ('--target-home', ('--target-root', '/Users/b/dev'), '/Users/b/.'),
                ('--target-root', ('--target-home', '/Users/b'), ''),
                ('--target-home', ('--target-root', '/Users/b/dev'), '/Users/b\\x')):
            self.refused(args, opt + ' ' + absolute, *(posix + [opt, value, other[0], other[1]]))
        self.refused(args, '--target-root must not be the root of the disk.', *(posix + [
            '--target-home', '/Users/b', '--target-root', '/']))
        # and the other way: the default style still wants a Windows path
        self.refused(args, '--target-home and --target-root must be absolute Windows paths',
                     '--target-home', '/Users/b', '--target-root', '/Users/b/dev')

    def test_a_trailing_slash_is_fine(self):
        args = self.small_mac()
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b/',
                                     '--target-root', '/Users/b/dev/')
        self.assertEqual(code, 0, err)
        self.assertIn('home `/Users/b`, root `/Users/b/dev`', out)

    def test_target_user_must_be_a_name(self):
        args = self.small_mac()
        for user in ('.', '..', 'a/b', '/', ''):
            self.refused(args, '--target-user is empty or not a valid user name: ' + user,
                         '--target-style', 'posix', '--target-user', user, '--target-home', '/Users/b',
                         '--target-root', '/Users/b/dev')

    def test_the_root_is_a_folder_inside_the_home(self):
        args = self.small_mac()
        inside = '--target-root must be a folder inside the home (not the home itself, not a parent of it)'
        for home, root in (('/Users/b', '/Users/b'), ('/Users/b', '/Users'), ('/Users/b/x', '/Users/b'),
                           ('/Users/b', '/Users/b/')):
            self.refused(args, inside, '--target-style', 'posix', '--target-home', home, '--target-root', root)
        # a root next to the home or somewhere else is allowed (the importer moves it under the real home)
        for home, root in (('/Users/b', '/Users/b2'), ('/Users/b', '/Volumes/work/dev'), ('/Users/b', '/Users/b/dev')):
            code, out, err = self.export(args, '--target-style', 'posix', '--target-home', home, '--target-root', root)
            self.assertEqual(code, 0, (home, root, err))

    def test_the_root_is_compared_without_case(self):
        # APFS ignores the case: /users is a parent of /Users/b, /users/b/dev is a folder of the home
        args = self.small_mac()
        inside = '--target-root must be a folder inside the home (not the home itself, not a parent of it)'
        for home, root in (('/Users/b', '/users'), ('/Users/b', '/USERS/B'), ('/Users/b', '/users/b/'),
                           ('/Users/b/x', '/users/B')):
            self.refused(args, inside, '--target-style', 'posix', '--target-home', home, '--target-root', root)
        # a child with another spelling of the home: the spelling of the home is used (not refused)
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/users/B/dev')
        self.assertEqual(code, 0, err)
        self.assertIn('home `/Users/b`, root `/Users/b/dev`', out)
        self.assertNotIn('/users/B', out)

    def test_case_comparison_does_not_use_casefold(self):
        # casefold() turns the sharp s into "ss": the name gets longer and a slice by length would cut wrongly
        args = self.small_mac()
        sharp = 'stra\u00dfe'
        home = '/Users/' + sharp
        # spelled with "SS" it is another folder name for the file system: a folder elsewhere, not a child
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', home,
                                     '--target-root', '/USERS/STRASSE/dev')
        self.assertEqual(code, 0, err)
        self.assertIn('root `/USERS/STRASSE/dev`', out)
        # the same letters in capitals: a child of the home, the spelling of the home is used
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', home,
                                     '--target-root', '/USERS/STRA\u00dfE/dev')
        self.assertEqual(code, 0, err)
        self.assertIn('home `' + home + '`, root `' + home + '/dev`', out)
        # a name whose lower case is longer than the name (a capital I with a dot): no garbage, no crash
        dot = '\u0130'
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/' + dot,
                                     '--target-root', '/users/' + dot.lower() + '/dev')
        self.assertEqual(code, 0, err)
        self.assertNotIn('Traceback', err)
        self.refused(args, '--target-root must be a folder inside the home (not the home itself, not a parent of it)',
                     '--target-style', 'posix', '--target-home', home, '--target-root', '/users')

    def test_a_project_never_goes_into_claude_or_library(self):
        args = self.small_mac()
        for name in ('.claude', 'Library', 'LIBRARY', '.Claude'):
            self.refused(args, 'Not a valid folder name for rook: "' + name + '"',
                         '--target-style', 'posix', '--target-home', '/Users/b', '--target-root', '/Users/b/dev',
                         '--name-map', 'rook=' + name)
        # the Windows style does not know the rule
        code, out, err = self.export(args, '--target-home', 'C:\\Users\\b', '--target-root', 'C:\\dev',
                                     '--name-map', 'rook=Library')
        self.assertEqual(code, 0, err)

    def test_defaults_of_the_posix_style(self):
        args = self.small_mac()
        code, out, err = self.export(args, '--target-style', 'posix', '--target-user', 'b')
        self.assertEqual(code, 0, err)
        self.assertIn('- Target: macos, user b, home `/Users/b`, root `/Users/b/dev`', out)
        self.assertIn('| `/Users/b/dev/rook` |', out)

    def test_dry_run_and_report_name_the_target_os(self):
        args = self.small_mac()
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev')
        self.assertEqual(code, 0, err)
        self.assertIn('# Synedria export report: DRY RUN', out)
        self.assertIn('- Target: macos, user ', out)
        self.assertNotIn('- Target: windows', out)
        self.assertNotIn('\\', out.replace('\\n', ''))
        # no 7-Zip for a Mac: the report says the real run is the same command, as a folder
        self.assertNotIn('7-Zip', out)
        self.assertNotIn('password', out)
        self.assertIn('Real run: the same command with `--execute`. For a Mac to Mac move add `--staging-only`', out)

    def test_dry_run_for_windows_still_talks_about_7zip(self):
        args = self.small_mac()
        code, out, err = self.export(args, '--target-home', 'C:\\Users\\b', '--target-root', 'C:\\dev')
        self.assertEqual(code, 0, err)
        self.assertIn('## 7-Zip', out)
        self.assertIn('(7-Zip asks for the password)', out)
        self.assertIn('- Target: windows, user ', out)

    def test_windows_style_with_an_empty_target_root_is_still_an_error(self):
        args = self.small_mac()
        self.refused(args, '--target-home and --target-root must be absolute Windows paths (for example C:\\dev).',
                     '--target-root', '')
        self.refused(args, '--target-home and --target-root must be absolute Windows paths (for example C:\\dev).',
                     '--target-root', '', '--target-home', 'C:\\Users\\b')
        # no --target-root at all: the old default C:\dev
        code, out, err = self.export(args, '--target-home', 'C:\\Users\\b')
        self.assertEqual(code, 0, err)
        self.assertIn('root `C:\\dev`', out)

    def test_source_os_does_not_offer_windows(self):
        args = self.small_mac()
        i = args.index('--source-os')
        args[i + 1] = 'windows'
        code, out, err = self.export(args, '--target-style', 'posix')
        self.assertEqual(code, 1)
        self.assertIn('invalid choice', err)

    def test_collisions_that_are_far_apart_in_the_plain_order_are_found(self):
        """The check sorts by the folded key: 'm/B' < 'm/a' < 'm/b' in plain order, but B and b are one path."""
        exp = load(EXPORTER, 'synedria_export_collision')
        self.assertEqual(exp.first_path_collision(['m/B', 'm/a', 'm/b'], True), ('m/B', 'm/b'))
        self.assertEqual(exp.first_path_collision(['m/B', 'm/a', 'm/b'], False), ('m/B', 'm/b'))
        self.assertIsNone(exp.first_path_collision(['m/B', 'm/a', 'm/c'], True))
        self.assertIsNone(exp.first_path_collision([], True))
        # a Mac also ignores the form of a letter; Windows does not
        nfc, nfd = unicodedata.normalize('NFC', 'm/\u03ac'), unicodedata.normalize('NFD', 'm/\u03ac')
        self.assertIsNotNone(exp.first_path_collision([nfc, 'm/x', nfd], True))
        self.assertIsNone(exp.first_path_collision([nfc, 'm/x', nfd], False))

    def test_windows_style_is_still_the_default(self):
        args = self.small_mac()
        stage = os.path.join(self.base, 'stage')
        code, out, err = self.export(args, '--target-home', 'C:\\Users\\b', '--target-root', 'C:\\dev',
                                     '--execute', '--staging-only', '--staging-dir', stage)
        self.assertEqual(code, 0, err)
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        self.assertEqual((m['target']['os'], m['target']['pathStyle']), ('windows', 'windows'))
        self.assertEqual(m['target']['root'], 'C:\\dev')

    def test_source_os_is_written_into_the_manifest(self):
        for value in ('macos', 'linux'):
            args = [a for a in self.small_mac()]
            i = args.index('--source-os')
            args[i + 1] = value
            stage = os.path.join(self.base, 'stage-' + value)
            code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                         '--target-root', '/Users/b/dev', '--execute', '--staging-only',
                                         '--staging-dir', stage)
            self.assertEqual(code, 0, err)
            m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
            self.assertEqual(m['source']['os'], value)

    def test_names_that_windows_cannot_hold_are_kept_for_a_mac(self):
        names = ['memory/con.md', 'memory/trailing dot.', 'memory/trailing space ', 'memory/a:b?c.md', 'memory/q"u<o>te|.md']
        args = self.small_mac(hist_files=names)
        stage = os.path.join(self.base, 'stage')
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev', '--execute', '--staging-only',
                                     '--staging-dir', stage)
        self.assertEqual(code, 0, err)
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        paths = [e['path'] for e in m['files']]
        for n in names:
            self.assertIn('projects/-Users-a-dev-rook/' + n, paths)
            self.assertTrue(os.path.isfile(os.path.join(stage, 'projects', '-Users-a-dev-rook', *n.split('/'))))
        # the same tree for Windows leaves them out
        stage2 = os.path.join(self.base, 'stage-win')
        code, out, err = self.export(args, '--target-home', 'C:\\Users\\b', '--target-root', 'C:\\dev',
                                     '--execute', '--staging-only', '--staging-dir', stage2)
        self.assertEqual(code, 0, err)
        m2 = json.loads(read(os.path.join(stage2, 'manifest.json')).decode('utf-8'))
        self.assertEqual(len(m2['files']), len(m['files']) - len(names))

    def test_a_backslash_in_a_name_is_left_out_with_a_warning(self):
        if os.name == 'nt':
            self.skipTest('a backslash cannot be in a name on Windows')
        args = self.small_mac(hist_files=['memory/back\\slash.md'])
        stage = os.path.join(self.base, 'stage')
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev', '--execute', '--staging-only',
                                     '--staging-dir', stage)
        self.assertEqual(code, 0, err)
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        self.assertFalse([e for e in m['files'] if '\\' in e['path']])
        self.assertIn('backslash', ' '.join(m['warnings']))
        self.assertIn('## Files left out: names with a backslash', out)

    def test_case_only_collision_of_two_projects_stops(self):
        args = self.small_mac()
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev', '--name-map', 'rook=Shared',
                                     '--name-map', 'site=shared')
        self.assertEqual(code, 1)
        self.assertIn('Two projects would go to the same target folder', err)

    def test_case_only_collision_of_two_files_stops(self):
        src = os.path.join(self.base, 'probe')
        os.makedirs(src)
        write(os.path.join(src, 'A'), b'1')
        try:
            write(os.path.join(src, 'a'), b'2')
        except OSError:
            pass
        if len(os.listdir(src)) < 2:
            self.skipTest('this file system does not tell case apart (APFS default): the two files cannot exist')
        args = self.small_mac(hist_files=['memory/Notes.md', 'memory/notes.md'])
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev')
        self.assertEqual(code, 1)
        self.assertIn('does not tell case apart', err)

    def test_two_history_folders_that_differ_only_in_case_are_warned_about(self):
        args = self.small_mac()
        projects = args[args.index('--projects-root') + 1]
        write(os.path.join(projects, '-Users-a-dev-Rook', SID2 + '.jsonl'),
              J({"type": "user", "cwd": ROOK, "sessionId": SID2}) + b'\n')
        if len(os.listdir(projects)) < 3:
            self.skipTest('this file system does not tell case apart (APFS default): the two folders cannot exist')
        code, out, err = self.export(args, '--target-style', 'posix', '--target-home', '/Users/b',
                                     '--target-root', '/Users/b/dev')
        self.assertEqual(code, 0, err)
        self.assertIn('get the same folder name on the target', out)


class CaseOfTheMac(unittest.TestCase):
    """macOS ignores case: a conversation started in ~/dev/Rook belongs to the folder ~/dev/rook.

    The package says source os "macos" (here by --source-os, so it runs on every system), and the importer
    then maps the path without case."""

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(remove_fake_tree, self.base)
        self._running = imp.claude_app_running
        imp.claude_app_running = lambda: False
        self.addCleanup(setattr, imp, 'claude_app_running', self._running)

    def build(self, source_os):
        top = os.path.join(self.base, 'm-' + source_os)
        src = os.path.join(top, 'Users', 'a', 'dev')
        projects = os.path.join(top, 'Users', 'a', '.claude', 'projects')
        write(os.path.join(src, 'rook', 'README.md'), b'rook\n')
        upper = A_ROOT + '/Rook'                                    # the folder on the disk is "rook"
        write(os.path.join(projects, '-Users-a-dev-rook', SID1 + '.jsonl'),
              J({"type": "user", "cwd": upper, "sessionId": SID1}) + b'\n'
              + J({"type": "user", "cwd": upper + "/src", "sessionId": SID1}) + b'\n')
        stage = os.path.join(self.base, 'stage-' + source_os)
        code, out, err = run_export(self.base, [
            '--source-root', src, '--source-root-as', A_ROOT, '--projects-root', projects,
            '--projects-root-as', A_PROJECTS, '--desktop-dir', os.path.join(top, 'none'),
            '--source-home', A_HOME, '--source-user', 'a', '--source-computer', 'fake', '--source-os', source_os,
            '--target-style', 'posix', '--target-user', 'b', '--target-home', B_HOME, '--target-root', B_HOME + '/dev',
            '--execute', '--staging-only', '--staging-dir', stage])
        self.assertEqual(code, 0, err)
        return stage, out

    def import_to(self, stage, name):
        pb = FakeMacB(self.base, name, orgs=())
        code, out, err = run_import(stage, '--home', pb.home, '--execute')
        self.assertEqual(code, 0, err)
        conv = os.path.join(pb.home, '.claude', 'projects', claude_code_folder(pb.dev + '/rook'), SID1 + '.jsonl')
        return pb, out, conv

    def test_cwd_with_another_case_than_the_folder_is_mapped_for_a_macos_package(self):
        stage, report = self.build('macos')
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        self.assertEqual(m['source']['os'], 'macos')
        self.assertIn('## cwd values with no row in the path map\n\n- none\n', report)
        pb, out, conv = self.import_to(stage, 'mac-b-case')
        lines = [json.loads(x.decode('utf-8')) for x in read(conv).split(b'\n') if x]
        self.assertEqual([x['cwd'] for x in lines], [pb.dev + '/rook', pb.dev + '/rook/src'])
        self.assertIn('## Paths with no mapping\n\nNone.\n', out)

    def test_a_package_of_a_case_sensitive_source_keeps_the_other_case_unmapped(self):
        """The same tree as source os "linux": case counts, so "Rook" is a different folder and stays."""
        stage, report = self.build('linux')
        self.assertIn('- `' + A_ROOT + '/Rook`', report)
        pb, out, conv = self.import_to(stage, 'mac-b-case-linux')
        lines = [json.loads(x.decode('utf-8')) for x in read(conv).split(b'\n') if x]
        self.assertEqual([x['cwd'] for x in lines], [A_ROOT + '/Rook', A_ROOT + '/Rook/src'])

    @unittest.skipUnless(sys.platform == 'darwin', 'needs the case-insensitive file system of a Mac')
    def test_the_file_system_of_this_mac_really_ignores_case(self):
        """The reason for the rule above, looked at on the real file system."""
        d = os.path.join(self.base, 'probe')
        os.makedirs(os.path.join(d, 'rook'))
        if not os.path.isdir(os.path.join(d, 'ROOK')):
            self.skipTest('this volume is case sensitive')
        # The Mac keeps the spelling of the first creation and finds the folder by any case.
        self.assertEqual(os.listdir(d), ['rook'])
        stage, report = self.build('macos')
        self.assertIn('## cwd values with no row in the path map\n\n- none\n', report)


class DecomposedGreekNames(unittest.TestCase):
    """NFD / NFC folder names.

    What was found out (APFS, tested in test_the_folder_keeps_its_spelling_on_this_file_system): a folder
    keeps the spelling it was created with, is found by the composed AND the decomposed spelling, and the
    working folder that a program gets (getcwd) is the stored spelling. Claude Code makes the history folder
    name from that path, character by character (every char that is not A-Za-z0-9 becomes a dash), without
    normalizing. A decomposed name (letter + accent) therefore has one dash more per accent than the composed
    one. Both scripts count the same way (enc_path) and do not normalize. The importer only looks at the
    project folder that exists on the target: when that folder is spelled differently from the package, it
    takes the spelling of the disk (a listing, read only). The other tests here need no APFS: a listing of
    a folder that holds the other spelling is enough, so they run on Linux too."""

    NFC = unicodedata.normalize('NFC', 'dev-\u03ac\u03bd\u03b8\u03b7')       # 'anthi' with an accent
    NFD = unicodedata.normalize('NFD', NFC)

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(remove_fake_tree, self.base)
        self._running = imp.claude_app_running
        imp.claude_app_running = lambda: False
        self.addCleanup(setattr, imp, 'claude_app_running', self._running)

    def test_the_two_spellings_give_different_history_folder_names(self):
        self.assertEqual(len(self.NFC) + 1, len(self.NFD))
        self.assertEqual(imp.enc_path('/x/' + self.NFC), claude_code_folder('/x/' + self.NFC))
        self.assertEqual(imp.enc_path('/x/' + self.NFD), claude_code_folder('/x/' + self.NFD))
        self.assertEqual(len(imp.enc_path('/x/' + self.NFD)), len(imp.enc_path('/x/' + self.NFC)) + 1)
        exp = load(EXPORTER, 'synedria_export_nfd')
        self.assertEqual(exp.enc_path('/x/' + self.NFD), imp.enc_path('/x/' + self.NFD))
        self.assertEqual(exp.enc_path('/x/' + self.NFC), imp.enc_path('/x/' + self.NFC))

    @unittest.skipUnless(sys.platform == 'darwin', 'needs APFS: it keeps the form of a letter and finds it in any form')
    def test_the_folder_keeps_its_spelling_on_this_file_system(self):
        d = os.path.join(self.base, 'probe')
        os.makedirs(os.path.join(d, self.NFD))
        self.assertEqual(os.listdir(d), [self.NFD])                             # not changed to NFC
        self.assertTrue(os.path.isdir(os.path.join(d, self.NFC)))               # found in the other spelling
        old = os.getcwd()
        try:
            os.chdir(os.path.join(d, self.NFC))
            self.assertTrue(os.getcwd().endswith(self.NFD))                     # the stored spelling
        finally:
            os.chdir(old)

    def export_project(self, name):
        """A package of one project whose folder is spelled name (the cwd of Claude Code has that spelling)."""
        top = os.path.join(self.base, 'm')
        src = os.path.join(top, 'Users', 'a', 'dev')
        projects = os.path.join(top, 'Users', 'a', '.claude', 'projects')
        cwd = A_ROOT + '/' + name
        write(os.path.join(src, name, 'README.md'), b'x\n')
        write(os.path.join(src, name, '.env'), ('K=' + ENV_SECRET + '\n').encode('ascii'))
        write(os.path.join(projects, claude_code_folder(cwd), SID1 + '.jsonl'),
              J({"type": "user", "cwd": cwd, "sessionId": SID1}) + b'\n')
        stage = os.path.join(self.base, 'stage')
        code, out, err = run_export(self.base, [
            '--source-root', src, '--source-root-as', A_ROOT, '--projects-root', projects,
            '--projects-root-as', A_PROJECTS, '--desktop-dir', os.path.join(top, 'none'),
            '--source-home', A_HOME, '--source-user', 'a', '--source-computer', 'fake', '--source-os', 'macos',
            '--target-style', 'posix', '--target-user', 'b', '--target-home', B_HOME, '--target-root', B_HOME + '/dev',
            '--execute', '--staging-only', '--staging-dir', stage])
        self.assertEqual(code, 0, err)
        m = json.loads(read(os.path.join(stage, 'manifest.json')).decode('utf-8'))
        self.assertEqual(m['projects'][0]['targetPath'], B_HOME + '/dev/' + name)           # spelling kept
        self.assertEqual(m['projects'][0]['historyFolders'][0]['targetName'],
                         claude_code_folder(B_HOME + '/dev/' + name))
        return stage

    def one_import(self, stage, label, existing):
        """Import into a Mac B that has (or has not) the project folder, spelled `existing`."""
        pb = FakeMacB(self.base, 'mac-b-' + label, orgs=())
        if existing:
            write(os.path.join(pb.dev, existing, 'README.md'), b'clone\n')
        code, out, err = run_import(stage, '--home', pb.home, '--execute')
        self.assertEqual(code, 0, err)
        folders = os.listdir(os.path.join(pb.home, '.claude', 'projects'))
        self.assertEqual(len(folders), 1)
        line = json.loads(read(os.path.join(pb.home, '.claude', 'projects', folders[0], SID1 + '.jsonl')).decode('utf-8'))
        return pb, folders[0], line, out

    def test_no_folder_on_the_target_keeps_the_spelling_of_the_package(self):
        stage = self.export_project(self.NFD)
        pb, folder, line, out = self.one_import(stage, 'none', None)
        self.assertEqual(folder, claude_code_folder(pb.dev + '/' + self.NFD))
        self.assertNotEqual(folder, claude_code_folder(pb.dev + '/' + self.NFC))      # one dash more
        self.assertEqual(line['cwd'], pb.dev + '/' + self.NFD)
        self.assertNotIn('spelled on this disk', out)

    def test_the_same_spelling_on_the_target_changes_nothing(self):
        stage = self.export_project(self.NFD)
        pb, folder, line, out = self.one_import(stage, 'same', self.NFD)
        self.assertEqual(folder, claude_code_folder(pb.dev + '/' + self.NFD))
        self.assertEqual(line['cwd'], pb.dev + '/' + self.NFD)
        self.assertTrue(os.path.isfile(os.path.join(pb.dev, self.NFD, '.env')))
        self.assertNotIn('spelled on this disk', out)

    def test_a_folder_in_the_composed_spelling_on_the_target_is_adopted(self):
        """Package: decomposed. Mac B has a clone in the composed spelling: Claude Code there uses that one."""
        stage = self.export_project(self.NFD)
        pb, folder, line, out = self.one_import(stage, 'nfc', self.NFC)
        self.assertEqual(folder, claude_code_folder(pb.dev + '/' + self.NFC))
        self.assertEqual(line['cwd'], pb.dev + '/' + self.NFC)
        self.assertIn('spelled on this disk with other letter forms', out)
        self.assertIn(os.path.join(pb.dev, self.NFC), out)
        self.assertTrue(os.path.isfile(os.path.join(pb.dev, self.NFC, '.env')))        # the .env went into the clone
        self.assertEqual(os.listdir(pb.dev).count(self.NFD), 0)                       # no second folder
        if sys.platform == 'darwin':
            old = os.getcwd()
            try:
                os.chdir(os.path.join(pb.dev, self.NFD))                              # APFS finds it in any form
                leaf = os.getcwd().split('/')[-1]                                     # (/var is /private/var here)
            finally:
                os.chdir(old)
            self.assertEqual(claude_code_folder(leaf), claude_code_folder(self.NFC))
            self.assertTrue(folder.endswith(claude_code_folder(leaf)))               # what Claude Code will make

    def test_a_folder_in_the_decomposed_spelling_on_the_target_is_adopted(self):
        """Package: composed. Mac B has the folder in the decomposed spelling."""
        stage = self.export_project(self.NFC)
        pb, folder, line, out = self.one_import(stage, 'nfd', self.NFD)
        self.assertEqual(folder, claude_code_folder(pb.dev + '/' + self.NFD))
        self.assertEqual(line['cwd'], pb.dev + '/' + self.NFD)
        self.assertIn('spelled on this disk with other letter forms', out)

    def test_the_dry_run_names_the_disk_spelling_and_writes_nothing(self):
        stage = self.export_project(self.NFD)
        pb = FakeMacB(self.base, 'mac-b-dry', orgs=())
        write(os.path.join(pb.dev, self.NFC, 'README.md'), b'clone\n')
        before = tree(pb.top)
        code, out, err = run_import(stage, '--home', pb.home)
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(pb.top), before)
        self.assertIn('spelled on this disk with other letter forms', out)


if __name__ == '__main__':
    unittest.main()
