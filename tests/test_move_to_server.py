# -*- coding: ascii -*-
"""Tests of scripts/mac/move-to-server.py (Mac to Mac over SSH) and scripts/mac/synfiles.py.

Run from the repository folder:

    python3 -m unittest discover -s tests -p "test_move_to_server.py" -v

No ssh and no network. The server is a stand-in: a Transport whose "ssh" runs the remote command with
`sh -c` on this computer, inside a FAKE server home in a temp folder (HOME is set to it, a fake bin/ is
first in PATH with stubs for pgrep, pmset, fdesetup, defaults, hostname, id, sw_vers, python3 and claude),
and whose "scp" copies inside the temp tree. Everything is FAKE data in new folders "syn-m2s-*" under the
system temp folder, removed at the end. Nothing under the real ~/.claude or ~/Library is read or written:
HOME of this process is a fake folder too, and the stand-in refuses a remote path outside the temp tree.

  mac-a/Users/a/dev/{rook,site,notes}   projects of the fake MacBook (logical home /Users/a)
  mac-a/Users/a/.claude/projects/...    its history
  server/Users/b                        the fake server home (clones of the projects, Desktop org folder)

Python 3.8 or newer, standard library only. ASCII only. Skipped on Windows.
"""

import contextlib
import getpass
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
SCRIPT = os.path.join(REPO, 'scripts', 'mac', 'move-to-server.py')
SYNFILES = os.path.join(REPO, 'scripts', 'mac', 'synfiles.py')
PREFIX = 'syn-m2s-'

GREEK = '\u0393\u03b5\u03b9\u03b1 \u03c3\u03bf\u03c5'
HOSTILE = 'my proj; touch pwned $(x) "q" \'s\' `id` ' + GREEK
SIDS = {'rook': '11111111-1111-4111-8111-111111111111', 'rookwt': '22222222-2222-4222-8222-222222222222',
        'site': '33333333-3333-4333-8333-333333333333', 'notes': '55555555-5555-4555-8555-555555555555',
        'hostile': '66666666-6666-4666-8666-666666666666'}
ENV_SECRET = 'FAKE_M2S_SECRET_ROOK'
CRED_SECRET = 'FAKE_M2S_CREDENTIAL'
SETTINGS_SECRET = 'FAKE_M2S_OTHER_SETTING'


def setUpModule():
    if os.name == 'nt' or sys.platform.startswith('win'):
        raise unittest.SkipTest('Mac to Mac moves run on a Mac (or Linux); the server paths start with "/"')


def load(path, name):
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


synfiles = load(SYNFILES, 'synfiles')
mts = load(SCRIPT, 'move_to_server_under_test')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def J(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(',', ':')).encode('utf-8')


def write(path, data):
    folder = os.path.dirname(path)
    if not os.path.isdir(folder):
        os.makedirs(folder)
    if isinstance(data, str):
        data = data.encode('utf-8')
    with open(path, 'wb') as f:
        f.write(data)


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def tree(root):
    """Every folder and file under root, with size and SHA-256 of the files (links as links)."""
    result = {}
    for base, dirs, files in os.walk(root):
        for d in dirs:
            result[os.path.relpath(os.path.join(base, d), root) + '/'] = 'dir'
        for name in files:
            p = os.path.join(base, name)
            if os.path.islink(p):
                result[os.path.relpath(p, root)] = ('link', os.readlink(p))
            else:
                result[os.path.relpath(p, root)] = (os.path.getsize(p), sha(read(p)))
    return result


def claude_code_folder(path):
    return re.sub(r'[^A-Za-z0-9]', '-', path)


# --- the fake MacBook ------------------------------------------------------------

class FakeMacA(object):
    A_HOME = '/Users/a'
    A_ROOT = '/Users/a/dev'
    A_PROJECTS = '/Users/a/.claude/projects'

    def __init__(self, base, hostile=False):
        self.top = os.path.join(base, 'mac-a')
        home = os.path.join(self.top, 'Users', 'a')
        self.src = os.path.join(home, 'dev')
        self.projects = os.path.join(home, '.claude', 'projects')
        self.desk = os.path.join(home, 'Library', 'Application Support', 'Claude')
        self.org = os.path.join(self.desk, 'claude-code-sessions', 'acc-a', 'org-a')
        write(os.path.join(self.src, 'rook', 'README.md'), 'rook\n')
        write(os.path.join(self.src, 'rook', '.env'), 'API_KEY=' + ENV_SECRET + '\n')
        write(os.path.join(self.src, 'site', 'index.html'), '<p>site</p>\n')
        write(os.path.join(self.src, 'notes', 'README.md'), 'notes\n')
        self.hist('rook', SIDS['rook'], self.A_ROOT + '/rook', GREEK)
        self.hist('rook--claude-worktrees-fix-1', SIDS['rookwt'], self.A_ROOT + '/rook/.claude/worktrees/fix-1', 'wt')
        self.hist('site', SIDS['site'], self.A_ROOT + '/site', 'site')
        self.hist('notes', SIDS['notes'], self.A_ROOT + '/notes', 'notes')
        write(os.path.join(self.projects, '-Users-a-dev-rook', 'memory', 'meeting 12:30.md'), 'memory ' + GREEK + '\n')
        for name in ('rook', 'site', 'notes'):
            sid = SIDS[name]
            cwd = self.A_ROOT + '/' + name
            write(os.path.join(self.org, 'local_' + sid + '.json'), J({
                'sessionId': 'local_' + sid, 'cliSessionId': sid, 'title': name, 'cwd': cwd, 'originCwd': cwd,
                'bridgeSessionIds': ['bridge-1'], 'shellFolders': [cwd, cwd + '/src']}))
        if hostile:
            write(os.path.join(self.src, HOSTILE, 'README.md'), 'hostile\n')
            self.hist(claude_code_folder(HOSTILE), SIDS['hostile'], self.A_ROOT + '/' + HOSTILE, 'hostile')

    def hist(self, folder, sid, cwd, text):
        lines = [{'type': 'custom-title', 'customTitle': text, 'sessionId': sid},
                 {'parentUuid': None, 'type': 'user', 'message': {'role': 'user', 'content': 'open ' + cwd + '/x.py'},
                  'uuid': 'u1', 'cwd': cwd, 'sessionId': sid}]
        name = folder if folder.startswith('-') else '-Users-a-dev-' + folder
        write(os.path.join(self.projects, name, sid + '.jsonl'), b'\n'.join(J(x) for x in lines) + b'\n')

    def args(self):
        """The arguments of move-to-server.py that point it at this fake Mac (and never at the real one)."""
        ex = ['--source-root-as', self.A_ROOT, '--projects-root', self.projects, '--projects-root-as', self.A_PROJECTS,
              '--desktop-dir', self.desk, '--source-home', self.A_HOME, '--source-user', 'a',
              '--source-computer', 'macbook-fake', '--source-os', 'macos']
        return ['--source-root', self.src] + ['--export-arg=%s=%s' % (ex[i], ex[i + 1]) for i in range(0, len(ex), 2)]


# --- the fake server -------------------------------------------------------------

STUBS = {
    # hold_import: the REAL importer run (--execute) stays alive instead of running (a remote process that outlives ssh)
    'python3': ('#!/bin/sh\nif [ -e "$FAKE_STATE/hold_import" ]; then case " $* " in *" --execute "*) '
                'echo "python3 import-from-windows.py (held)" > "$FAKE_STATE/ps.$$"; : > "$FAKE_STATE/held"; exec sleep 300;; '
                'esac; fi\nexec "%s" "$@"\n' % sys.executable),
    # ps -p PID -o command=: a file ps.PID in the state folder gives the command line of that pid, else the real ps
    'ps': ('#!/bin/sh\nif [ -f "$FAKE_STATE/ps.$2" ]; then cat "$FAKE_STATE/ps.$2"; exit 0; fi\n'
           'PATH=/usr/bin:/bin exec ps "$@"\n'),
    'pgrep': '#!/bin/sh\n[ -e "$FAKE_STATE/claude_running" ]\n',
    'pmset': ('#!/bin/sh\nf="$FAKE_STATE/pmset.txt"; [ "$1 $2" = "-g custom" ] && f="$FAKE_STATE/pmset-custom.txt"\n'
              '[ -f "$f" ] || exit 1\ncat "$f"\n'),
    'fdesetup': '#!/bin/sh\n[ -f "$FAKE_STATE/filevault.txt" ] || exit 1\ncat "$FAKE_STATE/filevault.txt"\n',
    'defaults': '#!/bin/sh\n[ -f "$FAKE_STATE/autologin.txt" ] || exit 1\ncat "$FAKE_STATE/autologin.txt"\n',
    'sw_vers': '#!/bin/sh\necho 15.0\n',
    # $FAKE_STATE/claude_mode: '' signed in, out, junk, broken, old (no "auth"), hang
    'claude': ('#!/bin/sh\nm=$(cat "$FAKE_STATE/claude_mode" 2>/dev/null)\n[ "$m" = old ] && echo "$*" >> "$FAKE_STATE/claude_calls"\n'
               '[ "$m" = broken ] && exit 126\n[ "$m" = hangall ] && exec sleep 30\ncase "$*" in\n'
               '--version) echo "2.1.358 (Claude Code)";;\n'
               '"auth status --help") if [ "$m" = old ]; then echo "Usage: claude [options]"; else echo "Usage: claude auth status [options]"; fi;;\n'
               '"auth status --json") case "$m" in\n'
               '  out) echo \'{"loggedIn": false}\'; exit 1;;\n'
               '  junk) echo "someone@example.com Secret Org";;\n'
               '  hang) exec sleep 30;;\n'
               '  *) echo \'{"loggedIn": true, "email": "someone@example.com", "orgName": "Secret Org", "orgId": "org-123"}\';;\n'
               '  esac; echo "someone@example.com" >&2;;\n'
               '*) echo fake claude;;\nesac\n'),
    'hostname': '#!/bin/sh\necho "$FAKE_HOSTNAME"\n',
    'id': '#!/bin/sh\ncase "$1" in -un) echo "$FAKE_USER";; *) exec /usr/bin/id "$@";; esac\n',
}

PMSET_CUSTOM_GOOD = 'AC Power:\n sleep 0\n autorestart 1\n autorestartatconnect 1\n'
PMSET_GOOD = ('System-wide power settings:\nCurrently in use:\n standby 1\n sleep 0 (sleep prevented by powerd)\n'
              ' autorestart 1\n disksleep 0\n displaysleep 10\n womp 1\n')


class FakeServer(mts.Transport):
    """The stand-in for ssh and scp: the remote command runs with sh -c inside a fake home."""

    def __init__(self, base, hostname='fake-server', user='b', root_name='dev', orgs=('org-b',)):
        mts.Transport.__init__(self, user + '@fake-server')
        self.base = base
        self.top = os.path.join(base, 'server')
        self.home = os.path.join(self.top, 'Users', 'b')
        self.dev = os.path.join(self.home, root_name)
        self.data = os.path.join(self.home, 'Library', 'Application Support', 'Claude')
        self.bin = os.path.join(self.top, 'bin')
        self.state = os.path.join(self.top, 'state')
        self.log = []
        self.timeouts = []
        self.slow_pid_check = False
        self.fail_put = False
        self.put_exception = None
        self.shell = ['sh', '-c']       # what the login shell of the server does with the command line
        self.hostname = hostname
        self.user = user
        os.makedirs(self.bin)
        os.makedirs(self.state)
        for name, text in STUBS.items():
            write(os.path.join(self.bin, name), text)
            os.chmod(os.path.join(self.bin, name), 0o755)
        write(os.path.join(self.home, '.claude', '.credentials.json'), '{"x":"' + CRED_SECRET + '"}')
        for p in ('rook', 'site', 'notes'):
            write(os.path.join(self.dev, p, 'README.md'), '# clone\n')
        for org in orgs:
            write(os.path.join(self.data, 'claude-code-sessions', 'acc-b', org, 'local_99999999-9999-4999-8999-999999999999.json'),
                  J({'sessionId': 'local_99999999-9999-4999-8999-999999999999', 'cwd': self.dev + '/rook'}))
        self.set_settings({'theme': 'dark', 'cleanupPeriodDays': 3650, 'other': SETTINGS_SECRET})

    def set_settings(self, obj):
        path = os.path.join(self.home, '.claude', 'settings.json')
        if obj is None:
            if os.path.exists(path):
                os.remove(path)
        elif isinstance(obj, str):
            write(path, obj)
        else:
            write(path, J(obj))

    def set_app_running(self, running):
        p = os.path.join(self.state, 'claude_running')
        if running:
            write(p, 'x')
        elif os.path.exists(p):
            os.remove(p)

    def env(self):
        assert self.home.startswith(self.base), 'the fake home must be inside the test folder'
        return {'HOME': self.home, 'PATH': self.bin + ':/usr/bin:/bin', 'FAKE_STATE': self.state,
                'FAKE_HOSTNAME': self.hostname, 'FAKE_USER': self.user, 'PYTHONDONTWRITEBYTECODE': '1',
                'PYTHONIOENCODING': 'utf-8', 'LANG': 'C.UTF-8'}

    def inside(self, path):
        p = os.path.realpath(path)
        return p.startswith(os.path.realpath(self.base) + os.sep)

    # the two places that would start ssh and scp
    def _exec_ssh(self, command, timeout=None):
        self.log.append(('ssh', command))
        self.timeouts.append((command, timeout))
        if self.slow_pid_check and 'kill -0' in command:
            return mts.Result(-9, '', 'timed out after %s seconds: ssh' % timeout)
        # a new session: when the "ssh" of the caller dies, the remote process goes on (as with a real ssh)
        proc = subprocess.Popen(self.shell + [command], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, env=self.env(), cwd=self.home, start_new_session=True)
        out, err = proc.communicate(timeout=timeout)
        return mts.Result(proc.returncode, out.decode('utf-8', 'replace'), err.decode('utf-8', 'replace'))

    def kill_remote(self):
        """Ends every remote process that a test left running (they are known by their pid files)."""
        kill_sleepers(self.home)

    def _exec_scp(self, argv):
        self.log.append(('scp', list(argv)))
        assert argv[0] == 'scp' and '-B' in argv and 'BatchMode=yes' in argv and 'ConnectTimeout=10' in argv
        i = argv.index('--')
        src, dst = argv[i + 1], argv[i + 2]
        if self.put_exception:
            raise self.put_exception
        if os.path.exists(os.path.join(self.state, 'hold_scp')) and '-r' in argv:
            write(os.path.join(self.state, 'held'), 'x')
            time.sleep(300)
        if self.fail_put and src.startswith(os.sep):
            return mts.Result(1, '', 'scp: injected failure')
        prefix = self.host + ':'
        recursive = '-r' in argv
        keep_dates = '-p' in argv       # like scp: without -p every copy gets the time of the copy
        if src.startswith(prefix):
            src = src[len(prefix):]
        if dst.startswith(prefix):
            dst = dst[len(prefix):]
        if not (self.inside(src) or src in (mts.IMPORTER, mts.VERIFIER, mts.RECEIVER)) or not self.inside(dst):
            return mts.Result(1, '', 'outside the test folder: %s -> %s' % (src, dst))
        try:
            if os.path.isdir(src):
                if not recursive:
                    return mts.Result(1, '', 'not a regular file: ' + src)
                target = os.path.join(dst, os.path.basename(src.rstrip('/'))) if (dst.endswith('/') or os.path.isdir(dst)) else dst
                if os.path.lexists(target):
                    return mts.Result(1, '', 'exists: ' + target)
                for base, _dirs, files in os.walk(src):
                    out_dir = os.path.join(target, os.path.relpath(base, src))
                    os.makedirs(out_dir, exist_ok=True)
                    for name in files:
                        self.copy_one(os.path.join(base, name), os.path.join(out_dir, name), keep_dates)
            else:
                target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
                self.copy_one(src, target, keep_dates)
        except (OSError, shutil.Error) as exc:
            return mts.Result(1, '', str(exc))
        return mts.Result(0, '', '')

    @staticmethod
    def copy_one(src, dst, keep_dates):
        shutil.copyfile(src, dst)       # copyfile: no dates, no modes
        if keep_dates:
            st = os.stat(src)
            os.utime(dst, (st.st_atime, st.st_mtime))

    def ssh_config(self):
        return {}

    def is_local(self):
        return False

    def commands(self):
        return [c for k, c in self.log if k == 'ssh']


def kill_sleepers(root):
    """Ends the `sleep 300` processes that a test left behind, found by the pid files below root. A pid is only
    killed when ps says it is such a sleep (a pid file can be old and the number reused)."""
    for base, _d, files in os.walk(root):
        for n in files:
            if not n.endswith('.pid'):
                continue
            try:
                pid = int(read(os.path.join(base, n)).decode().strip())
                cmd = subprocess.run(['ps', '-p', str(pid), '-o', 'command='], stdout=subprocess.PIPE,
                                     stderr=subprocess.DEVNULL).stdout.decode('utf-8', 'replace')
                if 'sleep 300' in cmd:
                    os.kill(pid, 9)
            except (OSError, ValueError):
                pass


class Base(unittest.TestCase):
    hostile = False

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=PREFIX)
        self.addCleanup(self.remove_base)       # first: it also runs when the rest of setUp fails
        self.tmpdir = os.path.join(self.base, 'tmp')
        os.makedirs(self.tmpdir)
        self.local_home = os.path.join(self.base, 'localhome')
        os.makedirs(self.local_home)
        self._tempdir = tempfile.tempdir
        tempfile.tempdir = self.tmpdir
        self._env = mock.patch.dict(os.environ, {'HOME': self.local_home, 'TMPDIR': self.tmpdir})
        self._env.start()
        self.mac = FakeMacA(self.base, hostile=self.hostile)
        self.mac_before = tree(self.mac.top)
        self.server = FakeServer(self.base)
        self.jobs = []
        self._job = mock.patch.object(mts, 'make_job_id', side_effect=self.next_job)
        self._job.start()

    def tearDown(self):
        self.server.kill_remote()
        self._job.stop()
        self._env.stop()
        tempfile.tempdir = self._tempdir

    def remove_base(self):
        kill_sleepers(self.base)
        if os.path.basename(self.base).startswith(PREFIX):
            shutil.rmtree(self.base, ignore_errors=True)

    def next_job(self):
        return '20261221-120000'

    def run_main(self, *extra, **kw):
        server = kw.get('server', self.server)
        args = ['--host', server.host] + self.mac.args() + list(extra)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = mts.main(args, transport=server)
        text = out.getvalue()
        for secret in (ENV_SECRET, CRED_SECRET, SETTINGS_SECRET):
            self.assertNotIn(secret, text + err.getvalue())
        return code, text, err.getvalue()

    def leftovers(self):
        return [n for n in os.listdir(self.tmpdir)]


# --- tests -------------------------------------------------------------------------

class DryRun(Base):

    def test_dry_run_writes_nothing_on_the_server(self):
        before = tree(self.server.top)
        code, out, _err = self.run_main()
        self.assertEqual(code, 0, out)
        self.assertEqual(tree(self.server.top), before)          # not one byte, the package is gone again
        self.assertEqual(self.leftovers(), [])                   # the local staging folder is gone
        self.assertEqual(tree(self.mac.top), self.mac_before)    # the source was only read
        self.assertIn('DRY RUN', out)
        self.assertIn('Mode: **DRY RUN**', out)                  # the report of the importer
        self.assertIn('Totals: 3 projects', out)
        self.assertIn('To do the real move, run:', out)
        self.assertIn('--execute', out.split('To do the real move, run:')[1])
        self.assertIn('The package on the server was removed', out)
        # the only remote deletions are of the job folder of this run
        rms = [c for c in self.server.commands() if re.search(r"\brm -rf\b", c)]
        self.assertTrue(rms)
        for c in rms:
            self.assertIn('/synedria-transfer/20261221-120000', c)
        joined = ' '.join(self.server.commands())
        self.assertNotIn('credentials', joined)
        # only whether it exists is asked (the sign-in check), it is never opened
        self.assertNotIn('.claude.json', joined.replace('os.path.lexists(os.path.expanduser("~/.claude.json"))', ''))

    def test_second_dry_run_is_the_same(self):
        code1, out1, _ = self.run_main()
        tree1 = tree(self.server.top)
        code2, out2, _ = self.run_main()
        self.assertEqual((code1, code2), (0, 0))
        self.assertEqual(tree(self.server.top), tree1)

        def norm(text):
            text = re.sub(re.escape(self.tmpdir) + r'/synedria-move-\w+', 'TMP', text)
            return text.replace(self.base, 'BASE')
        # the lines of the exporter and the importer carry times; everything else must agree
        a = [l for l in norm(out1).splitlines() if not re.search(r'\d{4}-\d\d-\d\dT|Made:|MB|ms', l)]
        b = [l for l in norm(out2).splitlines() if not re.search(r'\d{4}-\d\d-\d\dT|Made:|MB|ms', l)]
        self.assertEqual(a, b)

    def test_report_file_is_written_and_never_overwritten(self):
        report = os.path.join(self.base, 'r.md')
        code, out, _ = self.run_main('--report', report)
        self.assertEqual(code, 0, out)
        self.assertIn('Mode: **DRY RUN**', read(report).decode('utf-8'))
        before = read(report)
        code, out, _ = self.run_main('--report', report)         # exists now: refused before any work
        self.assertEqual(code, 1)
        self.assertIn('never written over', out)
        self.assertEqual(read(report), before)

    def test_only(self):
        code, out, _ = self.run_main('--only', 'rook,site')
        self.assertEqual(code, 0, out)
        self.assertIn('Totals: 2 projects', out)
        self.assertIn('/dev/rook', out)
        self.assertNotIn('/dev/notes', out)
        code, out, _ = self.run_main('--only', 'notes')
        self.assertIn('Totals: 1 projects', out)

    def test_job_folder_that_exists_is_refused_and_kept(self):
        marker = os.path.join(self.server.home, 'synedria-transfer', '20261221-120000', 'keep.txt')
        write(marker, 'mine')
        code, out, _ = self.run_main()
        self.assertEqual(code, mts.EXIT_COPY)
        self.assertEqual(read(marker), b'mine')                  # never removed: it was not made by this run
        self.assertEqual(self.leftovers(), [])

    def test_cleanup_warning_shown_in_a_dry_run(self):
        self.server.set_settings({'cleanupPeriodDays': 30})
        code, out, _ = self.run_main()
        self.assertEqual(code, 0)
        self.assertIn('WARNING: cleanupPeriodDays on the server is 30', out)


class Execute(Base):

    def test_other_jsonl_files_do_not_stop_the_check(self):
        folder = os.path.join(self.mac.projects, '-Users-a-dev-site')
        write(os.path.join(folder, 'agent-a1b2c3.jsonl'), '{"type":"user"}\n')
        write(os.path.join(folder, SIDS['site'] + '.orphaned-1793527200.jsonl'), '{"type":"user"}\n')
        code, out, err = self.run_main('--execute')
        self.assertEqual(code, 0, out + err)
        self.assertIn('Verify: OK (4 conversations checked)', out)
        self.assertIn('Sending to', out)
        self.assertIn('4 conversations and 1 .env files', out)
        there = os.listdir(os.path.join(self.server.home, '.claude', 'projects', claude_code_folder(self.server.dev + '/site')))
        self.assertEqual(len(there), 3, there)                   # they travel too, they are only not checked

    def test_cleanup_warning_again_in_the_final_report(self):
        self.server.set_settings({'cleanupPeriodDays': 30})
        code, out, _ = self.run_main('--execute')
        self.assertEqual(code, 0)
        self.assertIn('WARNING: before you open Claude Code on the server', out)
        self.server.set_settings({'cleanupPeriodDays': 3650})
        code, out, _ = self.run_main('--execute')
        self.assertNotIn('WARNING: before you open Claude Code on the server', out)

    def test_execute_end_to_end(self):
        server = self.server
        write(os.path.join(server.home, '.claude', 'projects', '-old-folder', 'old.jsonl'), '{"old":true}\n')
        before = tree(server.top)
        code, out, err = self.run_main('--execute', '--desktop', 'all')
        self.assertEqual(code, 0, out + err)
        self.assertIn('REAL RUN', out)
        self.assertIn('Mode: **EXECUTE**', out)
        self.assertIn('Verify: OK (4 conversations checked)', out)
        self.assertIn('Package copies removed: this Mac: yes; server: yes', out)
        self.assertIn('Paths with no row in the path map', out)
        self.assertIn('Desktop records: Records new: 3, same: 0', out)
        self.assertEqual(self.leftovers(), [])
        self.assertFalse(os.path.exists(os.path.join(server.home, 'synedria-transfer')))
        self.assertEqual(tree(self.mac.top), self.mac_before)
        hist = os.path.join(server.home, '.claude', 'projects')
        want = sorted(claude_code_folder(server.dev + '/' + p) for p in ('rook', 'site', 'notes')) + \
            [claude_code_folder(server.dev + '/rook/.claude/worktrees/fix-1')]
        self.assertEqual(sorted(os.listdir(hist)), sorted(want + ['-old-folder']))
        self.assertEqual(read(os.path.join(server.dev, 'rook', '.env')).decode('ascii'), 'API_KEY=' + ENV_SECRET + '\n')
        # the backup was made before the first change: the old conversation is in it, and the report names it
        backups = os.path.join(server.home, 'synedria-backups')
        found = [os.path.join(b, n) for b, _d, fs in os.walk(backups) for n in fs if n == 'old.jsonl']
        self.assertEqual(len(found), 1)
        self.assertIn('Backup folder on the server: ' + os.path.join(backups, ''), out.replace(
            'Backup folder on the server: ' + backups + '/', 'Backup folder on the server: ' + os.path.join(backups, '')))
        self.assertIn('Backup of the Claude Desktop records folder:', out)
        # Desktop records: 3 new next to the one that was there
        org = os.path.join(server.data, 'claude-code-sessions', 'acc-b', 'org-b')
        self.assertEqual(len(os.listdir(org)), 4)
        # every file of the package is on the server with the same bytes (SHA-256 of the report lines)
        for line in [l for l in out.splitlines() if re.match(r'^  [0-9a-f]{64}  ', l)]:
            digest, nbytes, path = line.split(None, 2)
            if path.startswith('projects/-Users-a-dev-rook/memory/'):
                dest = os.path.join(hist, claude_code_folder(server.dev + '/rook'), *path.split('/')[2:])
                self.assertEqual(sha(read(dest)), digest)
        # nothing that existed was changed or removed
        after = tree(server.top)
        for key, value in before.items():
            if key.endswith('/'):
                self.assertIn(key, after)
            elif key == os.path.join('Users', 'b', 'dev', 'rook', 'README.md'):
                self.assertEqual(after[key], value)
            else:
                self.assertEqual(after.get(key), value, key)
        self.assertEqual(read(os.path.join(server.home, '.claude', '.credentials.json')).decode('ascii'),
                         '{"x":"' + CRED_SECRET + '"}')
        # a second real run finds nothing new
        before2 = tree(server.top)
        code, out, err = self.run_main('--execute', '--desktop', 'all')
        self.assertEqual(code, 0, out + err)
        self.assertEqual(tree(server.top), before2)
        self.assertIn('Records new: 0, same: 3', out)

    def test_file_dates_are_kept(self):
        # Claude Code cleans up by file date: a moved conversation must keep the date of the source
        stamp = 1700000000
        src_files = []
        for base, _d, files in os.walk(self.mac.projects):
            for n in files:
                p = os.path.join(base, n)
                os.utime(p, (stamp, stamp))
                src_files.append(p)
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, 0, out + err)
        hist = os.path.join(self.server.home, '.claude', 'projects')
        moved = [os.path.join(b, n) for b, _d, fs in os.walk(hist) for n in fs]
        self.assertTrue([m for m in moved if m.endswith('.jsonl')])
        for m in moved:
            self.assertEqual(int(os.path.getmtime(m)), stamp, m)
        scps = [a for k, a in self.server.log if k == 'scp']
        self.assertTrue(scps)
        for a in scps:
            self.assertIn('-p', a)

    def test_only_with_execute(self):
        code, out, err = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, 0, out + err)
        hist = os.path.join(self.server.home, '.claude', 'projects')
        self.assertEqual(os.listdir(hist), [claude_code_folder(self.server.dev + '/site')])
        self.assertIn('Verify: OK (1 conversations checked)', out)

    def test_desktop_refused_while_the_app_runs(self):
        self.server.set_app_running(True)
        before = tree(self.server.top)
        code, out, _ = self.run_main('--execute', '--desktop', 'all')
        self.assertEqual(code, mts.EXIT_REFUSED)
        self.assertIn('never closes it', out)
        self.assertIn('Quit Claude', out)
        self.assertEqual(tree(self.server.top), before)
        joined = ' '.join(self.server.commands())
        for bad in ('kill', 'osascript', 'quit', 'open -a', 'mkdir'):
            self.assertNotIn(bad, joined.replace('"$(id -u)"', ''))
        self.assertFalse([k for k, _ in self.server.log if k == 'scp'])      # nothing was copied
        self.assertEqual(self.leftovers(), [])
        # a dry run only warns
        code, out, _ = self.run_main('--desktop', 'all')
        self.assertEqual(code, 0, out)
        self.assertIn('(dry run) The Claude app is running', out)
        # without --desktop the app does not matter
        code, out, _ = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, 0, out)

    def test_local_staging_removed_when_the_copy_fails(self):
        self.server.fail_put = True
        before = tree(self.server.top)
        code, out, _ = self.run_main('--execute')
        self.assertEqual(code, mts.EXIT_COPY)
        self.assertIn('The copy to the server failed', out)
        self.assertEqual(self.leftovers(), [])
        self.assertEqual(tree(self.server.top), before)          # the job folder was removed again

    def test_local_staging_removed_when_an_exception_is_raised(self):
        self.server.put_exception = RuntimeError('injected')
        with self.assertRaises(RuntimeError):
            self.run_main('--execute')
        self.assertEqual(self.leftovers(), [])
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'synedria-transfer', '20261221-120000')))

    def test_local_staging_removed_when_the_export_fails_half_way(self):
        real = mts.run_local
        seen = {}

        def broken(argv, env=None, timeout=None):
            res = real(argv, env=env, timeout=timeout)
            if len(argv) > 1 and argv[1] == mts.EXPORTER:
                pkg = argv[argv.index('--staging-dir') + 1]
                seen['secret'] = any(ENV_SECRET.encode() in read(os.path.join(b, n))
                                     for b, _d, fs in os.walk(pkg) for n in fs)
                return mts.Result(1, res.out, 'injected failure')
            return res
        with mock.patch.object(mts, 'run_local', broken):
            code, out, _ = self.run_main('--execute')
        self.assertEqual(code, mts.EXIT_EXPORT)
        self.assertTrue(seen['secret'])                         # the clear copy existed ...
        self.assertEqual(self.leftovers(), [])                  # ... and is gone
        self.assertFalse([k for k, _ in self.server.log if k == 'scp'])

    def test_second_move_with_new_messages_is_not_ok(self):
        # The server keeps the copy of the first move (the importer never writes over a file). The newer
        # messages of this Mac do not arrive: the run must say so, by name and with its own exit code.
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, 0, out + err)
        sid = SIDS['rook']
        src = os.path.join(self.mac.projects, '-Users-a-dev-rook', sid + '.jsonl')
        with open(src, 'ab') as f:
            for i in range(5):
                f.write(J({'parentUuid': 'u1' if i == 0 else 'n%d' % (i - 1), 'type': 'user', 'uuid': 'n%d' % i,
                           'message': {'role': 'user', 'content': 'more %d' % i}, 'cwd': self.mac.A_ROOT + '/rook',
                           'sessionId': sid, 'timestamp': '2026-12-22T10:0%d:00.000Z' % i}) + b'\n')
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, mts.EXIT_NOT_UPDATED, out + err)
        self.assertNotEqual(code, 0)
        self.assertIn('Verify: NOT UPDATED', out)
        self.assertIn('NOT updated on the server: 1 conversations', out)
        self.assertIn(sid, out[out.index('NOT updated on the server'):])
        self.assertNotIn('Verify: OK', out)
        # the server copy is the old one, never written over
        dest = os.path.join(self.server.home, '.claude', 'projects', claude_code_folder(self.server.dev + '/rook'), sid + '.jsonl')
        self.assertEqual(len(read(dest).splitlines()), 2)

    def test_changed_memory_and_env_are_named_in_a_second_move(self):
        mem = os.path.join(self.mac.projects, '-Users-a-dev-rook', 'memory', 'MEMORY.md')
        write(mem, 'one\n')
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, 0, out + err)
        write(mem, 'one\ntwo\n')
        write(os.path.join(self.mac.src, 'rook', '.env'), 'API_KEY=' + ENV_SECRET + '\nNEWKEY=2\n')
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, 0, out + err)
        left = out[out.rindex('What was NOT transferred:'):]
        self.assertIn('rook: memory/MEMORY.md', left)
        self.assertIn('.env files already on the server with other content', left)
        self.assertIn('rook: .env', left)
        self.assertNotIn('NEWKEY', out + err)

    def test_messages_written_here_after_the_package_was_made(self):
        # Claude stays open: a message lands in the conversation between the export and the end of the move.
        sid = SIDS['rook']
        src = os.path.join(self.mac.projects, '-Users-a-dev-rook', sid + '.jsonl')
        real = mts.Run.import_step

        def late(run, mode):
            if mode == 'execute':
                with open(src, 'ab') as f:
                    f.write(J({'parentUuid': 'u1', 'type': 'user', 'uuid': 'late', 'cwd': self.mac.A_ROOT + '/rook',
                               'sessionId': sid}) + b'\n')
            return real(run, mode)
        with mock.patch.object(mts.Run, 'import_step', late):
            code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, mts.EXIT_NOT_UPDATED, out + err)
        self.assertIn('Written on this Mac after the package was made', out)
        self.assertIn(sid, out[out.index('Written on this Mac after'):])

    def test_lines_that_claude_writes_when_it_closes_are_not_messages(self):
        path = os.path.join(self.mac.projects, '-Users-a-dev-rook', SIDS['rook'] + '.jsonl')
        with open(path, 'rb') as f:
            before = f.read()
        sid = SIDS['rook']
        closing = [{'type': 'last-prompt', 'lastPrompt': 'x', 'leafUuid': 'u1', 'sessionId': sid},
                   {'type': 'data-flow-records', 'v': 1, 'snapshot': True, 'records': [{'uuid': 'inside'}], 'sessionId': sid},
                   {'type': 'bridge-session', 'sessionId': sid, 'bridgeSessionId': 'b', 'lastSequenceNum': 4},
                   {'type': 'api-request-route', 'provider': 'p', 'credential': 'c', 'sessionId': sid},
                   {'type': 'cost-state', 'totalCostUSD': 1, 'modelUsage': {'m': {}}, 'sessionId': sid}]
        run = mts.Run(mts.build_parser().parse_args(['--host', 'x'] + self.mac.args()), self.server, [])
        run.manifest = {'files': [{'kind': 'transcript', 'bytes': len(before), 'path': 'projects/-Users-a-dev-rook/%s.jsonl' % sid}]}

        def grown(tail):
            with open(path, 'wb') as f:
                f.write(before + tail)
            return run.grown_sessions()
        tail = b''.join(J(x) + b'\n' for x in closing)
        self.assertTrue(before.endswith(b'\n'))
        self.assertEqual(grown(tail), [])
        for what, more in (('a message', J({'type': 'user', 'uuid': 'n', 'message': {'role': 'user', 'content': 'x'}}) + b'\n'),
                           ('an unknown kind', J({'type': 'something-new', 'sessionId': sid}) + b'\n'),
                           ('a message that waits', J({'type': 'queue-operation', 'operation': 'enqueue', 'content': 'x'}) + b'\n'),
                           ('back to an earlier message', J({'type': 'last-prompt', 'rewound': True, 'sessionId': sid}) + b'\n'),
                           ('half a line', b'{"type":"mode"'), ('not JSON', b'x\n'), ('a strange type', b'{"type":["mode"]}\n')):
            self.assertEqual(grown(tail + more), [sid], what)

    @unittest.skipIf(hasattr(os, 'geteuid') and os.geteuid() == 0, 'root can read everything')
    def test_a_conversation_that_cannot_be_read_here_is_never_called_safe(self):
        run = mts.Run(mts.build_parser().parse_args(['--host', 'x'] + self.mac.args()), self.server, [])
        run.manifest = {'files': [{'kind': 'transcript', 'bytes': 1, 'path': 'projects/-Users-a-dev-site/%s.jsonl' % SIDS['site']},
                                  {'kind': 'transcript', 'bytes': 1, 'path': 'projects/-Users-a-dev-gone/%s.jsonl' % SIDS['notes']}]}
        folder = os.path.join(self.mac.projects, '-Users-a-dev-site')
        os.chmod(folder, 0)
        try:
            self.assertEqual(run.grown_sessions(), [SIDS['site']])
        finally:
            os.chmod(folder, 0o700)

    def test_what_was_not_transferred_is_named(self):
        # A conversation opened in the source folder itself (not in a project), and a project whose folder is
        # not on the server yet: its .env file cannot be placed. Both are named, before and after the move.
        self.mac.hist('-Users-a-dev', '77777777-7777-4777-8777-777777777777', self.mac.A_ROOT, 'root')
        shutil.rmtree(os.path.join(self.server.dev, 'rook'))
        code, out, err = self.run_main('--only', 'rook')
        self.assertEqual(code, 0, out + err)
        dry = out[out.index('What was NOT transferred:'):]
        self.assertIn('Conversations not transferred: 1 (opened in the folder %s itself: 1; in other folders: 0)'
                      % self.mac.A_ROOT, dry)
        self.assertIn('rook: 1 .env not placed, the folder', dry)
        code, out, err = self.run_main('--execute', '--only', 'rook')
        self.assertEqual(code, 0, out + err)
        final = out[out.index('== Final report =='):]
        self.assertIn('What was NOT transferred:', final)
        self.assertIn('Conversations not transferred: 1', final)
        self.assertIn('.env not placed, the folder', final)
        self.assertFalse(os.path.exists(os.path.join(self.server.dev, 'rook', '.env')))

    def test_verify_problem_gives_exit_8_and_still_cleans(self):
        bad = os.path.join(self.base, 'bad-verify.py')
        write(bad, '#!/usr/bin/env python3\nimport json\nprint(json.dumps({"ok": False, "list": [{"id": "x", "found": False, "ok": False}]}))\n')
        with mock.patch.object(mts, 'VERIFIER', bad):
            code, out, _ = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, mts.EXIT_VERIFY)
        self.assertIn('Verify: PROBLEM', out)
        self.assertIn('Package copies removed: this Mac: yes; server: yes', out)
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'synedria-transfer')))

    def test_refused_when_the_server_is_this_mac_and_user(self):
        import socket
        # the server stub answers with the real user name and host name of this computer
        self.server.hostname = socket.gethostname()
        self.server.user = getpass.getuser()
        before = tree(self.server.top)
        code, out, _ = self.run_main('--execute')
        self.assertEqual(code, mts.EXIT_REFUSED)
        self.assertIn('very computer and user', out)
        self.assertEqual(tree(self.server.top), before)
        self.assertFalse([k for k, _ in self.server.log if k == 'scp'])
        code, out, _ = self.run_main('--execute', '--allow-local', '--only', 'site')
        self.assertEqual(code, 0, out)


class Push(Base):

    def test_push_uses_an_explicit_root_and_execute_only_when_asked(self):
        calls = []
        real = mts.run_local

        def fake(argv, env=None, timeout=None):
            if argv[0] == 'bash':
                calls.append((list(argv), dict(env or {})))
                return mts.Result(0, 'tag: t\nRESULT pushed rook transfer/x\nRESULT kept site\n', '')
            return real(argv, env=env, timeout=timeout)
        with mock.patch.object(mts, 'run_local', fake):
            code, out, _ = self.run_main('--push', '--only', 'rook')
            self.assertEqual(code, 0, out)
            code, out, _ = self.run_main('--push', '--execute', '--only', 'rook')
            self.assertEqual(code, 0, out)
        dry, real_run = calls
        self.assertEqual(dry[0][:2], ['bash', mts.PUSH_SCRIPT])
        self.assertEqual(dry[0][dry[0].index('--root') + 1], self.mac.src)
        self.assertNotIn('--execute', dry[0])
        self.assertIn('--execute', real_run[0])
        self.assertEqual(real_run[0][-1], 'rook')
        self.assertEqual(real_run[1]['GIT_TERMINAL_PROMPT'], '0')
        self.assertIn('Push: tag transfer/', out)
        self.assertIn('pushed 1, kept 1, failed 0', out)

    def test_a_branch_blocked_by_a_env_file_is_named_in_the_final_report(self):
        real = mts.run_local

        def fake(argv, env=None, timeout=None):
            if argv[0] == 'bash':
                return mts.Result(0, 'tag: t\n=== rook\nENV\trook\tleaky\t.env\nRESULT blocked transfer/x/leaky\n'
                                     'RESULT skipped stash rook 1\n', '')
            return real(argv, env=env, timeout=timeout)
        with mock.patch.object(mts, 'run_local', fake):
            code, out, err = self.run_main('--push', '--execute', '--only', 'rook')
        self.assertEqual(code, 0, out)
        self.assertIn('NOT pushed (a .env file is inside the commits): transfer/x/leaky', out)
        self.assertIn('stash rook 1', out)


class Check(Base):

    def test_check_with_the_fake_server_reads_and_changes_nothing(self):
        write(os.path.join(self.server.home, '.claude.json'), '{}')
        write(os.path.join(self.server.state, 'pmset.txt'), PMSET_GOOD)
        write(os.path.join(self.server.state, 'pmset-custom.txt'), PMSET_CUSTOM_GOOD)
        write(os.path.join(self.server.state, 'filevault.txt'), 'FileVault is Off.\n')
        write(os.path.join(self.server.state, 'autologin.txt'), 'b\n')
        self.server.set_app_running(True)
        before = tree(self.server.top)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = mts.main(['--host', self.server.host, '--check'], transport=self.server)
        text = out.getvalue()
        self.assertEqual(code, 0, text)
        self.assertEqual(tree(self.server.top), before)
        self.assertEqual(len(self.server.log), 1)
        self.assertNotIn(SETTINGS_SECRET, text)
        self.assertNotIn(CRED_SECRET, text)
        rows = dict((l[7:].split('  ')[0].strip(), l[:6].strip()) for l in text.splitlines()[3:] if l[:2] in ('OK', 'WA', 'FA'))
        for item in ('SSH login', 'Remote Login', 'Python 3', 'Claude CLI', 'Claude sign-in', 'cleanupPeriodDays', 'Project folder',
                     'Start after power failure (AC Power)', 'Sleep (AC Power)', 'FileVault', 'Automatic login', 'Claude app',
                     'Transfer leftovers', 'Disk space'):
            self.assertEqual(rows.get(item), 'OK', (item, text))

    def canned(self, kv_text, code=0):
        calls = []

        class Canned(mts.Transport):
            def _exec_ssh(self_, command, timeout=None):
                calls.append(command)
                return mts.Result(code, kv_text, '' if code == 0 else 'ssh: Permission denied (publickey).')
        return Canned('b@canned'), calls

    GOOD = ('home=/Users/b\nuser=b\nos=Darwin\nosver=15.0\nname=mini\npython=3.11.2\npythonPath=/opt/homebrew/bin/python3\n'
            'root=/Users/b/dev\nrootExists=1\ncleanup=3650\nclaudeRunning=0\npmset_autorestart=1\npmset_sleep=0\n'
            'pmset_displaysleep=10\nfilevault=FileVault is Off.\nautologin=b\nclaude=/Users/b/.local/bin/claude\nclaudeVer=2.1.358\nclaudeAuth=yes\n'
            'diskKb=209715200\n')
    BAD = ('home=/Users/b\nuser=b\nos=Darwin\nosver=15.0\nname=mini\npython=3.7.1\npythonPath=/usr/bin/python3\n'
           'root=/Users/b/dev\nrootExists=0\ncleanup=30\nclaudeRunning=1\npmset_autorestart=0\npmset_sleep=1\n'
           'pmset_displaysleep=0\nfilevault=FileVault is On.\nautologin=\nclaude=\ndiskKb=1000000\n')

    def run_check(self, transport, *extra):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = mts.main(['--host', transport.host, '--check'] + list(extra), transport=transport)
        return code, out.getvalue()

    def test_canned_good_answer(self):
        t, calls = self.canned(self.GOOD)
        code, text = self.run_check(t)
        self.assertEqual(code, 0, text)
        self.assertFalse(re.search(r'^(WARN|FAIL)\s', text, re.M), text)
        self.assertIn('0 FAIL, 0 WARN', text)
        self.assertEqual(len(calls), 1)
        for word in ('mkdir', 'rm -', 'sudo', 'defaults write', 'pmset -a', 'kill', 'tee ', 'mv ', 'scp'):
            self.assertNotIn(word, calls[0])

    def claude(self, mode, used=True):
        write(os.path.join(self.server.state, 'claude_mode'), mode)
        if used:
            write(os.path.join(self.server.home, '.claude.json'), '{}')
        info, res = mts.probe(self.server, '', 'full')
        self.assertIsNotNone(info, res.text)
        shown = res.out + res.err + json.dumps(info.kv) + repr(mts.evaluate_check(info))
        for secret in ('someone@example.com', 'Secret Org', 'org-123'):
            self.assertNotIn(secret, shown, mode)
        return info

    def test_claude_code_and_its_sign_in(self):
        for mode, version, auth in (('', '2.1.358', 'yes'), ('out', '2.1.358', 'no'), ('junk', '2.1.358', 'unknown'),
                                    ('broken', '', 'unknown'), ('old', '2.1.358', 'unknown')):
            info = self.claude(mode)
            self.assertTrue(info.kv['claude'].endswith('/claude'), mode)
            self.assertEqual((info.kv.get('claudeVer'), info.kv.get('claudeAuth')), (version, auth), mode)
        # an older claude without "auth" is never asked: it could take the words as a question to Claude
        calls = os.path.join(self.server.state, 'claude_calls')
        os.remove(calls)
        self.claude('old')
        self.assertNotIn(b'auth status --json', read(calls))

    def test_an_account_that_never_opened_claude_is_not_asked(self):
        # there "claude auth status" itself would make ~/.claude.json, and --check changes nothing
        before = tree(self.server.home)
        info = self.claude('', used=False)
        self.assertEqual((info.kv.get('claudeVer'), info.kv.get('claudeAuth')), ('2.1.358', 'unknown'))
        self.assertEqual(tree(self.server.home), before)
        self.assertFalse(os.path.exists(os.path.join(self.server.home, '.claude.json')))

    def test_a_claude_that_does_not_answer_is_stopped(self):
        with mock.patch.object(mts, 'PROBE', mts.PROBE.replace('time.time() + 20', 'time.time() + 2')):
            start = time.time()
            self.assertEqual(self.claude('hang').kv.get('claudeAuth'), 'unknown')
        self.assertLess(time.time() - start, 12)
        # every question hangs: still one time limit for all of them together, not one each
        self.assertIn('time.time() + 20', mts.PROBE)
        with mock.patch.object(mts, 'PROBE', mts.PROBE.replace('time.time() + 20', 'time.time() + 4')):
            start = time.time()
            info = self.claude('hangall')
        self.assertEqual((info.kv.get('claudeVer'), info.kv.get('claudeAuth')), ('', 'unknown'))
        self.assertLess(time.time() - start, 12)

    def test_sign_in_rows(self):
        def row(os_name, auth, path='/Users/b/.local/bin/claude'):
            info = mts.ServerInfo({'os': os_name, 'claude': path, 'claudeVer': '2.1.358', 'claudeAuth': auth})
            return dict((r[1], (r[0], r[2])) for r in mts.evaluate_check(info))
        self.assertEqual(row('Darwin', 'yes')['Claude sign-in'], ('OK', 'signed in'))
        # the keychain of a Mac is locked over SSH: "no" is not certain there
        status, detail = row('Darwin', 'no')['Claude sign-in']
        self.assertEqual(status, 'WARN')
        self.assertIn('could not be checked over SSH', detail)
        self.assertIn('security unlock-keychain, then /Users/b/.local/bin/claude auth status --text', detail)
        status, detail = row('Linux', 'no')['Claude sign-in']
        self.assertEqual((status, detail), ('WARN', 'not signed in. On the server: /Users/b/.local/bin/claude auth login'))
        self.assertIn('"/Users/b/Library/Application Support/x/claude" auth login',
                      row('Linux', 'no', '/Users/b/Library/Application Support/x/claude')['Claude sign-in'][1])
        self.assertNotIn('$(', row('Linux', 'no', '/tmp/$(id)/claude')['Claude sign-in'][1])
        missing = row('Darwin', '', '')
        self.assertNotIn('Claude sign-in', missing)
        self.assertEqual(missing['Claude CLI'][0], 'WARN')
        self.assertIn('curl -fsSL https://claude.ai/install.sh | bash', missing['Claude CLI'][1])

    def test_the_server_tab_and_the_script_ask_the_same_way(self):
        ps = read(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'app', 'lib', 'servermove.ps1')).decode('ascii').replace('\r\n', '\n')
        block = ps.split('$script:SynClaudeProbe = @(\n')[1].split('\n)\n')[0]
        lines = [l.strip().rstrip(',')[1:-1].replace("''", "'") for l in block.split('\n')]
        shared = '\n'.join(lines)
        find = shared.split('\nif [ -n "$CL" ]')[0]
        python = shared.split("python3 -c '\n")[1].split("\n' \"$CL\"")[0]
        self.assertIn(find, mts.PROBE)
        self.assertIn("-c '\n" + python + "\n' \"$CL\"", mts.PROBE)

    def test_autorestart_pitfall_of_the_guide(self):
        # autorestart 1 but autorestartatconnect 0 (guide section 2.2): a warning, not OK
        t, _ = self.canned(self.GOOD + 'pmsetc.AC_Power.autorestart=1\npmsetc.AC_Power.autorestartatconnect=0\n')
        code, text = self.run_check(t)
        self.assertEqual(code, 0, text)
        self.assertTrue(re.search(r'^WARN\s+Start after power failure \(AC Power\)\s.*autorestartatconnect', text, re.M), text)
        t, _ = self.canned(self.GOOD + 'pmsetc.AC_Power.autorestart=1\npmsetc.AC_Power.autorestartatconnect=1\n')
        self.assertTrue(re.search(r'^OK\s+Start after power failure \(AC Power\)\s', self.run_check(t)[1], re.M))
        # the probe asks for both pmset views
        self.assertIn('pmset -g custom', mts.PROBE)

    def test_export_arg_cannot_move_the_staging_folder(self):
        for bad in ('--export-arg=--staging-dir=/elsewhere', '--export-arg=--execute', '--export-arg=--target-root=/x',
                    '--export-arg=--out-dir=/x', '--export-arg=--report=/x', '--export-arg=--source-os'):
            with contextlib.redirect_stderr(io.StringIO()) as err:
                code = mts.main(['--host', 'b@fake', bad], transport=self.server)
            self.assertEqual(code, mts.EXIT_ARGS, bad)
            self.assertIn('--export-arg', err.getvalue())
        self.assertEqual(self.server.log, [])

    def test_canned_bad_answer(self):
        t, _ = self.canned(self.BAD)
        code, text = self.run_check(t)
        self.assertEqual(code, mts.EXIT_SERVER)                  # a FAIL (Python 3.7, little disk)
        for item, status in (('Python 3', 'FAIL'), ('Claude CLI', 'WARN'), ('cleanupPeriodDays', 'WARN'),
                             ('Project folder', 'WARN'), ('Start after power failure', 'WARN'), ('Sleep', 'WARN'),
                             ('FileVault', 'WARN'), ('Automatic login', 'WARN'), ('Disk space', 'FAIL')):
            m = re.search(r'^%s\s+%s\s' % (status, re.escape(item)), text, re.M)
            self.assertTrue(m, (item, status, text))
        self.assertIn('WARNING: cleanupPeriodDays on the server is 30', text)

    def test_ssh_failure_prints_a_hint_and_asks_for_no_password(self):
        t, calls = self.canned('', code=255)
        code, text = self.run_check(t)
        self.assertEqual(code, mts.EXIT_SERVER)
        self.assertIn('Hint: ssh did not accept your key', text)
        self.assertIn('never asks for a password', text)
        self.assertIn('FAIL', text)

    def test_cleanup_values(self):
        cases = [(None, 'nofile', True), ('{}', 'missing', True), ('{"cleanupPeriodDays": 30}', '30', True),
                 ('{"cleanupPeriodDays": 364}', '364', True), ('{"cleanupPeriodDays": 365}', '365', False),
                 ('{"cleanupPeriodDays": 3650}', '3650', False), ('{"cleanupPeriodDays": "x"}', 'invalid', True),
                 ('not json', 'invalid', True)]
        for settings, value, warns in cases:
            self.server.set_settings(settings)
            info, res = mts.probe(self.server, '', 'basic')
            self.assertIsNotNone(info, res.text)
            self.assertEqual(info.cleanup, value, settings)
            self.assertEqual(bool(mts.cleanup_warning(info)), warns, settings)
        # only that one key is read: another setting never shows up in anything the probe printed
        self.server.set_settings({'cleanupPeriodDays': 30, 'other': SETTINGS_SECRET})
        info, res = mts.probe(self.server, '', 'basic')
        self.assertNotIn(SETTINGS_SECRET, res.out + res.err + json.dumps(info.kv))

    def test_check_cannot_be_combined_with_a_change(self):
        for flag in ('--execute', '--files', '--push'):
            with contextlib.redirect_stderr(io.StringIO()):
                code, _ = self.run_check(self.canned(self.GOOD)[0], flag)
            self.assertEqual(code, mts.EXIT_ARGS, flag)


class Arguments(Base):

    def test_bad_arguments(self):
        for args in (['--host', '-oProxyCommand=x'], ['--host', 'a b'], ['--host', 'x;rm -rf'], ['--host', 'a@b@c'],
                     ['--host', 'h', '--root', 'relative/dir'], ['--host', 'h', '--root', '/a/../b'], []):
            err = io.StringIO()
            with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
                code = mts.main(args, transport=self.server)
            self.assertEqual(code, mts.EXIT_ARGS, args)
        self.assertEqual(self.server.log, [])

    def test_help_works(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = mts.main(['--help'])
        self.assertEqual(code, 0)
        self.assertIn('--execute', out.getvalue())

    def test_execute_against_the_local_host_is_refused_before_any_connection(self):
        class NeverConnect(mts.Transport):
            def ssh_config(self_):
                return {}

            def _exec_ssh(self_, command, timeout=None):
                raise AssertionError('connected to the local host')

            def _exec_scp(self_, argv):
                raise AssertionError('copied to the local host')
        for host in ('%s@localhost' % getpass.getuser(), '127.0.0.1', 'localhost'):
            t = NeverConnect(host)
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                code = mts.main(['--host', host, '--execute'], transport=t)
            self.assertEqual(code, mts.EXIT_REFUSED, host)
            self.assertIn('this very Mac and user', out.getvalue())
        # another user on the same machine is a different account: not refused by this rule
        self.assertFalse(NeverConnect('some-other-user-x@localhost').is_local())
        self.assertTrue(NeverConnect('%s@localhost' % getpass.getuser()).is_local())
        # a read only check against the local host is allowed
        t = NeverConnect('localhost')
        with self.assertRaises(AssertionError):
            with contextlib.redirect_stdout(io.StringIO()):
                mts.main(['--host', 'localhost', '--check'], transport=t)

    def test_source_has_no_shell_and_is_ascii(self):
        for path in (SCRIPT, SYNFILES, os.path.join(HERE, 'test_move_to_server.py')):
            data = read(path)
            data.decode('ascii')
            self.assertNotIn('\u2014'.encode('utf-8'), data)
            self.assertTrue(data.split(b'\n')[1].startswith(b'# -*- coding: ascii -*-') or
                            data.split(b'\n')[0].startswith(b'# -*- coding: ascii -*-'), path)
        text = read(SCRIPT).decode('ascii')
        self.assertNotIn('shell=True', text)
        self.assertNotIn('os.system', text)
        self.assertNotIn('credentials', text.lower().replace('.credentials.json or', ''))   # never read

    def test_ssh_and_scp_command_lines(self):
        t = mts.Transport('b@mini.local')
        argv = t.ssh_argv(t.remote_command(['ls', 'a b']))
        self.assertEqual(argv[:1] + argv[-3:-1], ['ssh', '--', 'b@mini.local'])
        for opt in ('BatchMode=yes', 'ConnectTimeout=10'):
            self.assertIn(opt, argv)
        scp = t.scp_argv('/x/y', 'b@mini.local:/z', True)
        self.assertEqual(scp[:3], ['scp', '-B', '-q'])
        self.assertIn('-r', scp)
        self.assertIn('BatchMode=yes', scp)
        self.assertEqual(scp[-3:], ['--', '/x/y', 'b@mini.local:/z'])


class Quoting(Base):
    hostile = True

    def test_every_remote_argument_is_one_argument(self):
        items = ['a b', "x'y", 'z"w', ';touch pwned', '$(touch pwned)', '`touch pwned`', GREEK, '', '*', '-n', '--',
                 'a\nb', '~/x', '\\']
        res = self.server.sh('for a in "$@"; do printf "[%s]\\n" "$a"; done', *items)
        self.assertEqual(res.code, 0, res.text)
        self.assertEqual(res.out, ''.join('[%s]\n' % i for i in items))
        res = self.server.run(['printf', '%s|', *items])
        self.assertEqual(res.out, ''.join(i + '|' for i in items))
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'pwned')))
        self.assertFalse(os.path.exists(os.path.join(self.base, 'pwned')))

    def test_hostile_project_name_end_to_end(self):
        code, out, err = self.run_main('--execute', '--only', HOSTILE, '--files')
        self.assertEqual(code, 0, out + err)
        self.assertIn('Verify: OK (1 conversations checked)', out)
        for home in (self.server.home, self.base, os.getcwd()):
            for base, _dirs, files in os.walk(home):
                self.assertNotIn('pwned', files)
        hist = os.listdir(os.path.join(self.server.home, '.claude', 'projects'))
        self.assertEqual(hist, [claude_code_folder(self.server.dev + '/' + HOSTILE)])
        self.assertEqual(self.leftovers(), [])


class Files(Base):

    def test_files_dry_run_and_execute(self):
        rook = os.path.join(self.mac.src, 'rook')
        write(os.path.join(rook, 'extra.txt'), 'only on the mac\n')
        write(os.path.join(rook, 'sub dir', 'x; "y" ' + GREEK + '.txt'), 'odd name\n')
        write(os.path.join(rook, 'node_modules', 'm.js'), 'left out\n')
        write(os.path.join(self.server.dev, 'rook', 'keep.txt'), 'already on the server\n')
        write(os.path.join(rook, 'keep.txt'), 'a different version on the mac\n')
        write(os.path.join(self.mac.src, 'site', 'index.html'), '<p>site</p>\n')
        write(os.path.join(self.server.dev, 'site', 'index.html'), '<p>site</p>\n')       # the same bytes
        before_mac = tree(self.mac.top)
        before = tree(self.server.top)
        code, out, err = self.run_main('--files', '--only', 'rook,site')
        self.assertEqual(code, 0, out + err)
        self.assertIn('The server lacks 4 files', out)
        self.assertEqual(tree(self.server.top), before)                  # a dry run writes nothing
        self.assertEqual(self.leftovers(), [])
        code, out, err = self.run_main('--files', '--execute', '--only', 'rook,site')
        self.assertEqual(code, 0, out + err)
        dev = self.server.dev
        self.assertEqual(read(os.path.join(dev, 'rook', 'extra.txt')), b'only on the mac\n')
        self.assertEqual(read(os.path.join(dev, 'rook', 'sub dir', 'x; "y" ' + GREEK + '.txt')), b'odd name\n')
        self.assertEqual(read(os.path.join(dev, 'rook', 'keep.txt')), b'already on the server\n')   # never replaced
        self.assertFalse(os.path.exists(os.path.join(dev, 'rook', 'node_modules')))
        self.assertFalse(os.path.exists(os.path.join(dev, 'rook', '.env.bak')))
        side = os.path.join(self.server.home, 'synedria-files', '20261221-120000')
        found = [os.path.join(b, n) for b, _d, fs in os.walk(side) for n in fs]
        # two files differ from the clone on the server: README.md (clone text) and keep.txt
        self.assertEqual(sorted(os.path.relpath(f, side).split(os.sep, 1)[1] for f in found),
                         [os.path.join('rook', 'README.md'), os.path.join('rook', 'keep.txt')])
        keep = [f for f in found if f.endswith('keep.txt')][0]
        self.assertEqual(read(keep), b'a different version on the mac\n')
        self.assertEqual(read(os.path.join(dev, 'rook', 'README.md')), b'# clone\n')            # never replaced
        self.assertIn('Files outside git: placed', out)
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'synedria-transfer')))
        self.assertEqual(self.leftovers(), [])
        self.assertEqual(tree(self.mac.top), before_mac)
        # again: nothing new is placed, nothing is replaced
        after = tree(self.server.top)
        code, out, err = self.run_main('--files', '--execute', '--only', 'rook,site')
        self.assertEqual(code, 0, out + err)
        self.assertIn('The server lacks 2 files', out)       # only the two versions that differ are still needed
        for key, value in after.items():
            if not key.startswith(os.path.join('Users', 'b', 'synedria-files')) and not key.startswith(
                    os.path.join('Users', 'b', 'synedria-backups')) and not value == 'dir':
                self.assertEqual(tree(self.server.top).get(key), value, key)


class Hardening(Base):
    """Signals, an importer that outlives ssh, old copies, leftovers, power sections, quoting in zsh."""

    # -- the interrupt path in this process --

    def test_interrupt_while_the_importer_still_runs_keeps_the_job_folder(self):
        real = mts.Run.import_step

        def interrupted(run, mode):
            if mode == 'execute':
                # the importer of the server is "alive": the pid of this very process stands for it
                write(os.path.join(run.rd, 'import-execute.pid'), '%d\n' % os.getpid())
                write(os.path.join(self.server.state, 'ps.%d' % os.getpid()), 'python3 import-from-windows.py pkg --home x\n')
                raise mts.Interrupted(signal.SIGTERM)
            return real(run, mode)
        with mock.patch.object(mts.Run, 'import_step', interrupted):
            code, out, err = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, 128 + signal.SIGTERM)
        rd = os.path.join(self.server.home, 'synedria-transfer', '20261221-120000')
        self.assertTrue(os.path.isdir(os.path.join(rd, 'pkg')))               # NOT removed under a running importer
        self.assertIn('was NOT removed', out)
        self.assertIn('still running on the server (pid %d)' % os.getpid(), out)
        self.assertIn("rm -rf %s" % rd, out)
        self.assertIn('ssh b@fake-server', out)
        self.assertEqual(self.leftovers(), [])                                # the local clear copy is gone
        os.remove(os.path.join(rd, 'import-execute.pid'))
        old = os.path.join(self.server.home, 'synedria-transfer', 'kept-job')
        os.rename(rd, old)
        # the next run sees the folder as a leftover (and does not touch it)
        code, out, _ = self.run_main('--only', 'site')
        self.assertEqual(code, 0, out)
        self.assertIn('Job folders of earlier runs are on the server', out)
        self.assertTrue(os.path.isdir(os.path.join(old, 'pkg')))

    def test_interrupt_when_the_importer_has_ended_removes_the_job_folder(self):
        done = subprocess.Popen([sys.executable, '-c', 'pass'])
        done.wait()                                                           # a pid that is gone
        real = mts.Run.import_step

        def interrupted(run, mode):
            if mode == 'execute':
                write(os.path.join(run.rd, 'import-execute.pid'), '%d\n' % done.pid)
                raise mts.Interrupted(signal.SIGHUP)
            return real(run, mode)
        with mock.patch.object(mts.Run, 'import_step', interrupted):
            code, out, err = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, 128 + signal.SIGHUP)
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'synedria-transfer')))
        self.assertNotIn('NOT removed', out)
        self.assertEqual(self.leftovers(), [])

    def test_a_server_that_cannot_be_asked_keeps_the_folder(self):
        run = mts.Run(mock.Mock(host='b@fake-server'), self.server, [])
        run.info = mock.Mock(home=self.server.home)
        run.job = '20261221-120000'
        run.rd = os.path.join(self.server.home, 'synedria-transfer', run.job)
        os.makedirs(os.path.join(run.rd, 'pkg'))
        run.remote_created = True
        with mock.patch.object(mts.Run, 'remote_pids_alive', return_value=None):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertFalse(run.remove_remote_job())
        self.assertIn('could not be asked', out.getvalue())
        self.assertTrue(os.path.isdir(os.path.join(run.rd, 'pkg')))

    # -- pid files and the final cleanup --

    def test_normal_steps_leave_no_pid_file(self):
        seen = {}
        real = mts.Run.verify_step

        def look(run):
            seen['pids'] = sorted(n for n in os.listdir(run.rd) if n.endswith('.pid'))
            return real(run)
        with mock.patch.object(mts.Run, 'verify_step', look):
            code, out, err = self.run_main('--execute', '--only', 'site')
        self.assertEqual(code, 0, out + err)
        self.assertEqual(seen['pids'], [])                     # after the dry run and the real import
        # the same for the files steps (plan and place)
        files_seen = {}
        real_finish = mts.Run.finish_execute

        def look2(run):
            files_seen['pids'] = sorted(n for n in os.listdir(run.rd) if n.endswith('.pid'))
            return real_finish(run)
        with mock.patch.object(mts.Run, 'finish_execute', look2):
            code, out, err = self.run_main('--execute', '--only', 'site', '--files')
        self.assertEqual(code, 0, out + err)
        self.assertEqual(files_seen['pids'], [])

    def make_run_with_pid(self, pid, ps_line=None):
        run = mts.Run(mock.Mock(host='b@fake-server'), self.server, [])
        run.info = mock.Mock(home=self.server.home)
        run.job = '20261221-120000'
        run.rd = os.path.join(self.server.home, 'synedria-transfer', run.job)
        write(os.path.join(run.rd, 'pkg', 'x'), 'x')
        write(os.path.join(run.rd, 'import-execute.pid'), '%d\n' % pid)
        if ps_line:
            write(os.path.join(self.server.state, 'ps.%d' % pid), ps_line + '\n')
        run.remote_created = True
        return run

    def test_a_live_pid_that_is_another_program_does_not_keep_the_job(self):
        # this test process is alive, but it is not the importer: a number that was used again
        run = self.make_run_with_pid(os.getpid())
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(run.remote_pids_alive(), [])
            self.assertTrue(run.remove_remote_job())
        self.assertNotIn('NOT removed', out.getvalue())
        self.assertFalse(os.path.exists(run.rd))

    def test_a_live_importer_pid_keeps_the_job(self):
        run = self.make_run_with_pid(os.getpid(), 'python3 import-from-windows.py pkg --home /x')
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(run.remote_pids_alive(), [str(os.getpid())])
            self.assertFalse(run.remove_remote_job())
        self.assertIn('is still running on the server (pid %d)' % os.getpid(), out.getvalue())
        self.assertTrue(os.path.isdir(os.path.join(run.rd, 'pkg')))
        run = self.make_run_with_pid(os.getpid(), 'python3 receive-files.py place --list x')
        self.assertEqual(run.remote_pids_alive(), [str(os.getpid())])

    def test_ps_that_cannot_be_asked_keeps_the_job(self):
        class T(mts.Transport):
            def _exec_ssh(self_, command, timeout=None):
                return mts.Result(0, 'unknown=123\nchecked\n', '')
        run = mts.Run(mock.Mock(host='b@h'), T('b@h'), [])
        run.rd = '/x/y'
        self.assertIsNone(run.remote_pids_alive())
        # and the real script says "unknown" when there is no ps: PATH without ps
        run = self.make_run_with_pid(os.getpid())
        os.remove(os.path.join(self.server.bin, 'ps'))
        res = self.server.sh('PATH=%s; for f in "$1"/*.pid; do :; done; command -v ps >/dev/null 2>&1 || echo "unknown=1"'
                             % os.path.join(self.server.bin), run.rd)
        self.assertIn('unknown=1', res.out)

    def test_cleanup_is_announced_has_short_timeouts_and_runs_once(self):
        run = self.make_run_with_pid(os.getpid())
        os.remove(os.path.join(run.rd, 'import-execute.pid'))
        self.server.timeouts = []
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertTrue(run.remove_remote_job())
            self.assertTrue(run.cleanup_done)
            run.remote_created = True                           # even if called again: nothing happens
            run.remove_remote_job()
        text = out.getvalue()
        self.assertEqual(text.count('Cleaning up on the server'), 1)
        self.assertIn('this can take up to 2 minutes if the server answers slowly', text)
        got = [(c, t) for c, t in self.server.timeouts]
        self.assertTrue(got)
        self.assertEqual(max(t for _c, t in got), 60)
        self.assertEqual([t for c, t in got if 'kill -0' in c], [20])
        self.assertEqual([t for c, t in got if 'rm -rf' in c], [60])

    def test_a_timeout_keeps_the_job_and_prints_the_command(self):
        run = self.make_run_with_pid(os.getpid())
        self.server.slow_pid_check = True
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertFalse(run.remove_remote_job())
            self.assertFalse(run.remove_remote_job())          # the second call is silent
        text = out.getvalue()
        self.assertEqual(text.count('was NOT removed'), 1)
        self.assertIn('ssh b@fake-server', text)
        self.assertIn(run.rd, text)
        self.assertTrue(os.path.isdir(os.path.join(run.rd, 'pkg')))

    def test_a_signal_handler_ignores_the_signals_before_it_raises(self):
        saved = dict((n, signal.getsignal(getattr(signal, n))) for n in mts.SIGNAL_NAMES)
        self.addCleanup(lambda: [signal.signal(getattr(signal, n), h) for n, h in saved.items()])
        for n in mts.SIGNAL_NAMES:
            signal.signal(getattr(signal, n), mts._on_signal)
        with self.assertRaises(mts.Interrupted) as cm:
            mts._on_signal(signal.SIGTERM, None)
        self.assertEqual(cm.exception.signo, int(signal.SIGTERM))
        for n in mts.SIGNAL_NAMES:
            self.assertEqual(signal.getsignal(getattr(signal, n)), signal.SIG_IGN, n)

    # -- the spelling of the root --

    def test_the_root_has_the_spelling_of_the_disk(self):
        if not os.path.isdir(os.path.join(self.server.home, 'DEV')):
            self.skipTest('this file system is case sensitive: ~/DEV is not the folder dev')
        for given in ('~/DEV', '~/Dev/', self.server.home + '/dEv'):
            info, res = mts.probe(self.server, given, 'basic')
            self.assertIsNotNone(info, res.text)
            self.assertEqual(info.root, self.server.dev, given)
            self.assertTrue(info.root_exists)
        # a root through a link keeps its own spelling (the link is not resolved)
        os.symlink(self.server.dev, os.path.join(self.server.home, 'linked'))
        info, _ = mts.probe(self.server, '~/linked', 'basic')
        self.assertEqual(info.root, os.path.join(self.server.home, 'linked'))
        # a folder that does not exist stays as typed
        info, _ = mts.probe(self.server, '~/NoSuch', 'basic')
        self.assertEqual(info.root, os.path.join(self.server.home, 'NoSuch'))
        self.assertFalse(info.root_exists)

    def test_the_root_given_with_other_case_is_used_in_the_move(self):
        if not os.path.isdir(os.path.join(self.server.home, 'DEV')):
            self.skipTest('this file system is case sensitive')
        code, out, err = self.run_main('--only', 'site', '--root', '~/DEV')
        self.assertEqual(code, 0, out + err)
        self.assertIn('Project folder on the server: ' + self.server.dev + '\n', out)
        self.assertNotIn('Users/b/DEV', out)

    # -- old copies --

    def test_stale_temp_folders_are_removed_only_when_they_match(self):
        old = time.time() - 3 * 86400
        names = {}
        for n in ('synedria-move-abcd1234', 'synedria-move-new00000', 'synedria-move-OTHER000x', 'other-abcd1234',
                  'synedria-move-link0000'):
            names[n] = os.path.join(self.tmpdir, n)
        for n in ('synedria-move-abcd1234', 'synedria-move-new00000', 'other-abcd1234'):
            write(os.path.join(names[n], 'pkg', 'env', 'x', '.env'), 'K=' + ENV_SECRET)
        target = os.path.join(self.base, 'precious')
        write(os.path.join(target, 'keep.txt'), 'keep')
        os.symlink(target, names['synedria-move-link0000'])
        for n in ('synedria-move-abcd1234', 'other-abcd1234'):
            os.utime(names[n], (old, old))
        os.utime(names['synedria-move-link0000'], (old, old), follow_symlinks=False)
        code, out, _ = self.run_main()
        self.assertEqual(code, 0, out)
        self.assertFalse(os.path.exists(names['synedria-move-abcd1234']))           # old, matching: removed
        self.assertTrue(os.path.isdir(names['synedria-move-new00000']))             # younger than a day
        self.assertTrue(os.path.isdir(names['other-abcd1234']))                     # another name
        self.assertTrue(os.path.islink(names['synedria-move-link0000']))            # a link is never followed
        self.assertEqual(read(os.path.join(target, 'keep.txt')), b'keep')
        self.assertIn('Removed an old temp folder', out)

    def test_leftover_job_folders_are_reported_never_removed(self):
        left = os.path.join(self.server.home, 'synedria-transfer', 'old-job')
        write(os.path.join(left, 'pkg', 'x'), 'x')
        before = tree(self.server.top)
        code, out, _ = self.run_main()
        self.assertEqual(code, 0, out)
        self.assertIn('Job folders of earlier runs are on the server', out)
        self.assertIn(shlex_quote('rm -rf ' + left), out)
        self.assertEqual(tree(self.server.top), before)
        text = io.StringIO()
        with contextlib.redirect_stdout(text):
            code = mts.main(['--host', self.server.host, '--check'], transport=self.server)
        self.assertTrue(re.search(r'^WARN\s+Transfer leftovers', text.getvalue(), re.M), text.getvalue())
        self.assertEqual(tree(self.server.top), before)

    # -- arguments --

    def test_only_names_that_start_with_a_dash_are_refused(self):
        for bad in ('-x', '--execute', 'rook,-x', '-'):
            with contextlib.redirect_stderr(io.StringIO()) as err:
                code = mts.main(['--host', 'b@fake', '--only=' + bad], transport=self.server)
            self.assertEqual(code, mts.EXIT_ARGS, bad)
            self.assertIn('must not start with "-"', err.getvalue())
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(mts.main(['--host', 'b@fake', '--desktop=-x'], transport=self.server), mts.EXIT_ARGS)
            self.assertEqual(mts.main(['--host', 'b@fake', '--only', '-x'], transport=self.server), mts.EXIT_ARGS)
        self.assertEqual(self.server.log, [])

    # -- power sections --

    MULTI = ('Battery Power:\n sleep 1\n autorestart 0\n autorestartatconnect 0\n'
             'AC Power:\n sleep 0\n autorestart 1\n autorestartatconnect 1\n'
             'UPS Power:\n sleep 10\n autorestart 0\n autorestartatconnect 1\n')

    def test_pmset_custom_sections_are_judged_one_by_one(self):
        write(os.path.join(self.server.state, 'pmset.txt'), PMSET_GOOD)
        write(os.path.join(self.server.state, 'pmset-custom.txt'), self.MULTI)
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = mts.main(['--host', self.server.host, '--check'], transport=self.server)
        text = out.getvalue()
        self.assertEqual(code, 0, text)
        self.assertTrue(re.search(r'^OK\s+Start after power failure \(AC Power\)', text, re.M), text)
        self.assertTrue(re.search(r'^OK\s+Sleep \(AC Power\)', text, re.M), text)
        self.assertTrue(re.search(r'^WARN\s+Start after power failure \(UPS Power\)\s.*autorestart=0', text, re.M), text)
        self.assertTrue(re.search(r'^WARN\s+Sleep \(UPS Power\)\s.*sleep=10', text, re.M), text)
        self.assertNotIn('Battery', text)                       # a server does not run on a battery

    def test_pmset_custom_sections_canned(self):
        t, _ = Check.canned(self, Check.GOOD + 'pmsetc.AC_Power.autorestart=0\npmsetc.AC_Power.autorestartatconnect=0\n'
                            'pmsetc.AC_Power.sleep=0\npmsetc.Battery_Power.autorestart=0\n')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            mts.main(['--host', t.host, '--check'], transport=t)
        self.assertTrue(re.search(r'^WARN\s+Start after power failure \(AC Power\)', out.getvalue(), re.M), out.getvalue())
        self.assertNotIn('Battery', out.getvalue())

    # -- quoting through zsh as well --

    @unittest.skipUnless(os.path.exists('/bin/zsh'), 'zsh is not installed')
    def test_quoting_through_zsh(self):
        self.server.shell = ['/bin/zsh', '-f', '-c']
        items = ['a b', "x'y", 'z"w', ';touch pwned', '$(touch pwned)', '`touch pwned`', GREEK, '', '*', '?', '[a]',
                 '-n', '--', 'a\nb', '~/x', '\\', '${HOME}', '=ls', '!!', '#x', '{a,b}', 'a&b', 'a|b', '<x', '>x']
        res = self.server.sh('for a in "$@"; do printf "[%s]\\n" "$a"; done', *items)
        self.assertEqual(res.code, 0, res.text)
        self.assertEqual(res.out, ''.join('[%s]\n' % i for i in items))
        res = self.server.run(['printf', '%s|', *items])
        self.assertEqual(res.out, ''.join(i + '|' for i in items))
        self.assertFalse(os.path.exists(os.path.join(self.server.home, 'pwned')))
        # the whole probe and a dry run also work with zsh as the login shell
        code, out, err = self.run_main('--only', 'site')
        self.assertEqual(code, 0, out + err)
        self.assertIn('Totals: 1 projects', out)


def shlex_quote(text):
    import shlex
    return shlex.quote(text)


DRIVER = r'''
import importlib.util, sys
test_path, base, hold = sys.argv[1:4]
spec = importlib.util.spec_from_file_location("tmod", test_path)
t = importlib.util.module_from_spec(spec)
sys.modules["tmod"] = t
spec.loader.exec_module(t)
mts = t.mts
mac = t.FakeMacA(base)
server = t.FakeServer(base)
t.write(t.os.path.join(server.state, "hold_" + hold), "x")
mts.make_job_id = lambda: "20261221-120000"
mts.install_signal_handlers()
sys.exit(mts.main(["--host", server.host] + mac.args() + ["--execute"], transport=server))
'''


class Signals(unittest.TestCase):
    """SIGTERM, SIGHUP and SIGINT during a real run, in a child process that runs the script against a fake server."""

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=PREFIX)
        self.addCleanup(self.clean_all)         # first: it also runs when the rest of setUp fails
        self.tmpdir = os.path.join(self.base, 'tmp')
        self.local_home = os.path.join(self.base, 'localhome')
        os.makedirs(self.tmpdir)
        os.makedirs(self.local_home)
        self.state = os.path.join(self.base, 'server', 'state')
        self.rd = os.path.join(self.base, 'server', 'Users', 'b', 'synedria-transfer', '20261221-120000')

    def clean_all(self):
        kill_sleepers(os.path.join(self.base, 'server'))
        if os.path.basename(self.base).startswith(PREFIX):
            shutil.rmtree(self.base, ignore_errors=True)

    def run_until_held_then(self, hold, signo):
        env = dict(os.environ)
        env.update({'HOME': self.local_home, 'TMPDIR': self.tmpdir, 'PYTHONDONTWRITEBYTECODE': '1'})
        proc = subprocess.Popen([sys.executable, '-c', DRIVER, os.path.abspath(__file__), self.base, hold],
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
        try:
            deadline = time.time() + 90
            while not os.path.exists(os.path.join(self.state, 'held')):
                if proc.poll() is not None:
                    self.fail('the run ended before it reached the held step: %s' % proc.stdout.read())
                self.assertLess(time.time(), deadline, 'timeout')
                time.sleep(0.1)
            time.sleep(0.3)
            proc.send_signal(signo)
            out = proc.communicate(timeout=90)[0].decode('utf-8', 'replace')
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        return proc.returncode, out

    def test_signal_while_copying_removes_both_copies(self):
        for signo in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
            with self.subTest(signal=int(signo)):
                shutil.rmtree(os.path.join(self.base, 'server'), ignore_errors=True)
                shutil.rmtree(os.path.join(self.base, 'mac-a'), ignore_errors=True)
                code, out = self.run_until_held_then('scp', signo)
                self.assertEqual(code, 128 + int(signo), out)
                self.assertIn('STOPPED by signal %d' % int(signo), out)
                self.assertEqual(os.listdir(self.tmpdir), [], out)          # no synedria-move-* with .env in it
                self.assertFalse(os.path.exists(os.path.join(self.base, 'server', 'Users', 'b', 'synedria-transfer')), out)
                self.assertNotIn(ENV_SECRET, out)

    def test_signal_during_the_real_import_keeps_a_running_importer_folder(self):
        for signo in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
            with self.subTest(signal=int(signo)):
                shutil.rmtree(os.path.join(self.base, 'server'), ignore_errors=True)
                shutil.rmtree(os.path.join(self.base, 'mac-a'), ignore_errors=True)
                code, out = self.run_until_held_then('import', signo)
                self.assertEqual(code, 128 + int(signo), out)
                self.assertEqual(os.listdir(self.tmpdir), [], out)
                # the importer of the (fake) server still runs: its folder is kept, named, with the command
                self.assertTrue(os.path.isdir(os.path.join(self.rd, 'pkg')), out)
                pid = int(read(os.path.join(self.rd, 'import-execute.pid')).decode().strip())
                os.kill(pid, 0)                                             # still alive
                self.assertIn('was NOT removed', out)
                self.assertIn(self.rd, out)
                self.assertIn('rm -rf', out)
                os.kill(pid, 9)
                time.sleep(0.2)


def git(path, *args):
    return subprocess.run(['git', '-C', path, '-c', 'user.email=t@example.com', '-c', 'user.name=t',
                           '-c', 'core.autocrlf=false', '-c', 'commit.gpgsign=false'] + list(args),
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode


@unittest.skipUnless(shutil.which('git'), 'git is not installed')
class FilesListPort(unittest.TestCase):
    """The same fixture and the same expectations as tests/test-extrafiles.ps1 (the PowerShell code)."""

    def setUp(self):
        self.work = tempfile.mkdtemp(prefix=PREFIX + 'list-')
        self.addCleanup(shutil.rmtree, self.work, True)
        self.env = mock.patch.dict(os.environ, {'HOME': self.work, 'GIT_CONFIG_NOSYSTEM': '1',
                                                'GIT_CONFIG_GLOBAL': os.devnull})
        self.env.start()
        self.addCleanup(self.env.stop)

    def test_project_with_git(self):
        p = os.path.join(self.work, 'proj')
        os.makedirs(p)
        self.assertEqual(git(p, 'init', '-q'), 0)
        write(os.path.join(p, '.gitignore'), '*.log\n.env\n')
        write(os.path.join(p, 'a.txt'), 'one\n')
        write(os.path.join(p, 'gone.txt'), 'gone\n')
        git(p, 'add', '.')
        self.assertEqual(git(p, 'commit', '-q', '-m', 'first'), 0)
        write(os.path.join(p, 'a.txt'), 'one\ntwo\n')                      # changed, not committed
        os.remove(os.path.join(p, 'gone.txt'))                             # deleted: not listed
        write(os.path.join(p, 'new.txt'), 'new\n')                         # untracked
        write(os.path.join(p, 'staged.txt'), 'staged\n')                   # staged, not committed
        git(p, 'add', 'staged.txt')
        write(os.path.join(p, 'run.log'), 'log\n')                         # ignored, still listed
        greek = '\u0395\u03bb\u03bb\u03ac\u03b4\u03b1'
        write(os.path.join(p, 'sub', greek + '.txt'), 'greek\n')           # a Greek file name
        write(os.path.join(p, '.env'), 'SECRET=x\n')                       # left out
        write(os.path.join(p, '.env.example'), 'SECRET=\n')                # a template: listed
        write(os.path.join(p, '.claude', 'settings.local.json'), '{}\n')   # listed
        write(os.path.join(p, 'node_modules', 'x', 'f.js'), 'x\n')         # left out
        write(os.path.join(p, 'deep', 'node_modules', 'y', 'g.js'), 'y\n')  # left out
        write(os.path.join(p, '.venv', 'z.py'), 'z\n')                     # left out
        write(os.path.join(p, 'target', 'CACHEDIR.TAG'), 'Signature: 8a477f597d28d172789f06886806bc55\n')
        write(os.path.join(p, 'target', 'debug', 'big.bin'), 'big\n')      # cache folder: left out
        write(os.path.join(p, 'CACHEDIR.TAG'), 'top level tag does not count as a cache folder\n')
        nested = os.path.join(p, 'nested')
        os.makedirs(nested)
        git(nested, 'init', '-q')
        write(os.path.join(nested, 'n.txt'), 'n\n')                        # nested repository: listed apart
        if git(p, 'worktree', 'add', '-q', '.claude/worktrees/wt1', '-b', 'wt1') == 0:
            write(os.path.join(p, '.claude', 'worktrees', 'wt1', 'in-wt.txt'), 'w\n')

        x = synfiles.get_extra_files(p)
        rels = sorted(f[0] for f in x.files)
        want = sorted(['.claude/settings.local.json', '.env.example', 'a.txt', 'new.txt', 'run.log', 'staged.txt',
                       'sub/' + greek + '.txt', 'CACHEDIR.TAG'])
        self.assertTrue(x.git)
        self.assertEqual(rels, want)
        self.assertEqual(x.nested, ['nested/'])
        self.assertEqual(x.env_left_out, 1)
        a = [f for f in x.files if f[0] == 'a.txt'][0]
        self.assertEqual((a[2], a[1]), (8, os.path.join(p, 'a.txt')))
        self.assertGreater(a[3], 1600000000)

        flist = synfiles.new_files_list([{'name': 'proj', 'path': p, 'target': '/Users/d/dev/proj'}], 'FAKE-PC')
        doc = json.loads(flist.json)
        self.assertEqual((doc['format'], doc['version'], doc['computer']), ('synedria-files', 1, 'FAKE-PC'))
        flist.json.encode('ascii')                                         # names are escaped
        pr = doc['projects'][0]
        self.assertEqual((pr['name'], pr['target'], pr['envLeftOut'], pr['nested']), ('proj', '/Users/d/dev/proj', 1, ['nested/']))
        rows = pr['files']
        self.assertEqual(len(rows), 8)
        self.assertEqual(sorted(r[0] for r in rows), list(range(8)))
        self.assertEqual((flist.files, len(flist.full)), (8, 8))
        ra = [r for r in rows if r[1] == 'a.txt'][0]
        self.assertEqual((ra[4], ra[2]), (sha(b'one\ntwo\n'), 8))
        rg = [r for r in rows if r[1] == 'sub/' + greek + '.txt'][0]
        self.assertEqual(flist.full[rg[0]], os.path.join(p, 'sub', greek + '.txt'))
        # receive-files.py accepts the list
        rf = load(os.path.join(REPO, 'scripts', 'mac', 'receive-files.py'), 'receive_files_for_m2s')
        lp = os.path.join(self.work, 'list.json')
        write(lp, flist.json)
        self.assertEqual(rf.load_list(lp)['projects'][0]['name'], 'proj')

    def test_folder_without_git(self):
        q = os.path.join(self.work, 'plain')
        write(os.path.join(q, 'data', 'x.csv'), '1,2\n')
        write(os.path.join(q, 'node_modules', 'm.js'), 'm\n')
        write(os.path.join(q, '.env.local'), 'K=v\n')
        write(os.path.join(q, '.claude', 'worktrees', 'w', 'f.txt'), 'w\n')
        outside = os.path.join(self.work, 'outside')
        write(os.path.join(outside, 'o.txt'), 'o\n')
        os.symlink(outside, os.path.join(q, 'link'))
        os.symlink(os.path.join(q, 'data', 'x.csv'), os.path.join(q, 'filelink'))
        y = synfiles.get_extra_files(q)
        self.assertFalse(y.git)
        self.assertEqual(sorted(f[0] for f in y.files), ['data/x.csv'])
        self.assertEqual(y.env_left_out, 1)
        self.assertEqual(y.links, 2)                                       # a link is counted, never followed
        z = synfiles.get_extra_files(os.path.join(self.work, 'no-such-folder'))
        self.assertEqual(z.files, [])

    def test_env_names(self):
        for name, want in (('.env', True), ('.ENV', True), ('.env.local', True), ('.env.example', False),
                           ('.env.', False), ('env', False), ('.envrc', False), ('x.env', False)):
            self.assertEqual(synfiles.is_env_name(name), want, name)

    def test_copy_never_over_a_file(self):
        src = os.path.join(self.work, 's.bin')
        write(src, b'abc\n')
        dst = os.path.join(self.work, 'd')
        self.assertEqual(synfiles.copy_new_file(src, dst), sha(b'abc\n'))
        with self.assertRaises(FileExistsError):
            synfiles.copy_new_file(src, dst)
        self.assertEqual(read(dst), b'abc\n')


if __name__ == '__main__':
    unittest.main()
