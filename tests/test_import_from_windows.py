# -*- coding: ascii -*-
"""Tests of scripts/mac/import-from-windows.py (the importer of a Synedria migration package).

Run from the repository folder (Windows or macOS):

    python -I -X utf8 -m unittest discover -s tests -p "test_import_from_windows.py" -v

Everything here is FAKE data, made in a new folder under the system temp folder
and removed at the end. Every run of the importer gets --home (and, for the
Desktop part, a Desktop folder inside the fake home or --desktop-dir), so it
never sees the real ~/.claude, the real Claude Desktop data or a real .env.
The packages are built here by hand, exactly as the contract of the manifest
says; the exporter is never called. No archive is made, no network is used.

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
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(os.path.dirname(HERE), 'scripts', 'mac', 'import-from-windows.py')
TEMP_PREFIX = 'syn-m2p-'


def load_importer():
    sys.dont_write_bytecode = True      # no __pycache__ next to the script
    spec = importlib.util.spec_from_file_location('synedria_import_from_windows', SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


imp = load_importer()

# --- fake source computer -------------------------------------------------
WIN_HOME = 'C:\\Users\\tester'
WIN_PROJECTS = WIN_HOME + '\\.claude\\projects'
WIN_ROOT = 'C:\\_works'
ROOK = WIN_ROOT + '\\Rook'
MAGAZINES = WIN_ROOT + '\\magazines'
NOTES = WIN_ROOT + '\\notes'
WORKTREE = ROOK + '\\.claude\\worktrees\\fix-1'
MAC_HOME = '/Users/dorothea'
MAC_ROOT = '/Users/dorothea/dev'

GREEK_HELLO = '\u0393\u03b5\u03b9\u03b1 \u03c3\u03bf\u03c5'                                  # "Geia sou"
GREEK_DIR = '\u03a4\u03b5\u03cd\u03c7\u03bf\u03c2 \u03c5\u03c0\u03bf\u03bb\u03bf\u03b3\u03b9\u03c3\u03bc\u03ce\u03bd'  # two words, one space

SID1 = '11111111-1111-4111-8111-111111111111'   # Rook
SID2 = '22222222-2222-4222-8222-222222222222'   # Rook, in a worktree
SID3 = '33333333-3333-4333-8333-333333333333'   # magazines
SID4 = '44444444-4444-4444-8444-444444444444'   # Rook, sub folder with no known cwd
SID5 = '55555555-5555-4555-8555-555555555555'   # notes (not on GitHub)

# Obvious fake values. The tests assert that they are never printed.
ENV_SECRETS = ('FAKE_SECRET_AAA_111', 'FAKE_SECRET_BBB_222', 'FAKE_SECRET_CCC_333')
FAKE_CREDENTIAL = 'FAKE_CREDENTIAL_ZZZ_999'


def J(obj):
    """One compact line, as Claude Code writes it."""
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


def std_rows():
    return [
        {'from': ROOK, 'to': MAC_ROOT + '/rook'},
        {'from': MAGAZINES, 'to': MAC_ROOT + '/pathfinders'},
        {'from': WIN_PROJECTS + '\\C---works-Rook', 'to': MAC_HOME + '/.claude/projects/-Users-dorothea-dev-rook'},
    ]


def std_mapper():
    return imp.PathMapper(std_rows(), 'windows', 'posix')


# --- realistic lines -------------------------------------------------------

def line_title(sid):
    return {"type": "custom-title", "customTitle": GREEK_HELLO, "sessionId": sid}


def line_user(sid, cwd=ROOK):
    return {"parentUuid": None, "isSidechain": False, "type": "user",
            "message": {"role": "user", "content": GREEK_HELLO + ', open ' + ROOK + '\\src\\main.py now'},
            "uuid": "u1", "timestamp": "2026-11-20T10:00:00.000Z", "cwd": cwd, "sessionId": sid,
            "version": "2.1.0", "gitBranch": "main"}


def line_assistant(sid):
    return {"type": "assistant",
            "message": {"role": "assistant", "content": [
                {"type": "tool_use", "id": "toolu_1", "name": "Read", "input": {"file_path": ROOK + '\\src\\main.py'}},
                {"type": "tool_use", "id": "toolu_2", "name": "Bash", "input": {"command": "cd /c/_works/Rook && git status"}}]},
            "serverClassifierContext": {"context": {"live_cwd": "/c/_works/Rook",
                                                    "git_state": {"cwd": "/c/_works/Rook/src", "root": "/c/_works/Rook", "branch": "main"}}},
            "wireIngestContext": {"toolu_1": {"cwd": "/c/_works/Rook"}, "toolu_2": {"cwd": "/c/_works/Rook/src"}},
            "uuid": "a1", "cwd": ROOK + '\\src', "sessionId": sid}


def line_attachment(sid):
    return {"type": "attachment",
            "attachment": {"type": "env",
                           "snapshot": {"workingDirectory": ROOK,
                                        "additionalWorkingDirectories": [MAGAZINES, "P:\\_us\\app\\rStudio"],
                                        "scratchpadDirectory": WIN_HOME + "\\AppData\\Local\\Temp\\claude\\scratchpad"},
                           "filename": ROOK + '\\notes.txt'},
            "cwd": ROOK, "sessionId": sid}


def line_snapshot():
    return {"type": "file-history-snapshot", "messageId": "m1",
            "snapshot": {"trackedFileBackups": {"src\\main.py": {"realParentDir": ROOK + '\\src', "version": 1},
                                                "README.md": {"realParentDir": ROOK, "version": 2}},
                         "timestamp": "2026-11-20T10:00:01.000Z"}}


def line_delta(sid):
    return {"type": "file-history-delta",
            "trackingPath": WIN_PROJECTS + '\\C---works-Rook\\' + sid + '\\history',
            "backup": {"realParentDir": "C:/_works/Rook", "name": "b1"}}


def line_relocated(sid):
    return {"type": "relocated", "relocatedCwd": ROOK, "cwd": "c:\\_WORKS\\rook", "sessionId": sid}


def line_tool_result(sid):
    # the stdout is JSON text: in the parsed value the path has DOUBLED backslashes
    return {"type": "user",
            "toolUseResult": {"stdout": '{"path":"C:\\\\_works\\\\Rook\\\\out\\\\a.json"}', "stderr": ""},
            "cwd": ROOK, "sessionId": sid}


RAW_LINE = b'{"type": "user", "cwd": "C:\\\\_works\\\\Rook", "note": "\\u0393\\u03b5\\u03b9\\u03b1"}'
INVALID_LINE = b'{"type":"user","cwd":"C:\\\\_works\\\\Rook", broken'


def line_unmapped(sid):
    return {"type": "user", "cwd": "P:\\_us\\app\\rStudio", "sessionId": sid}


def rook_transcript(sid):
    lines = [J(line_title(sid)), J(line_user(sid)), J(line_assistant(sid)), J(line_attachment(sid)),
             J(line_snapshot()), J(line_delta(sid)), J(line_relocated(sid)), J(line_tool_result(sid)),
             RAW_LINE, INVALID_LINE, J(line_unmapped(sid))]
    return b'\n'.join(lines) + b'\n'


ROOK_LINES = 11
ROOK_CHANGED_L2 = 7      # user, assistant, attachment, snapshot, delta, relocated, tool result
ROOK_CHANGED_L1 = 5      # user, assistant, attachment, relocated, tool result (cwd only)


def desktop_record(sid, cwd):
    return {"sessionId": "local_" + sid, "cliSessionId": sid, "title": GREEK_HELLO, "cwd": cwd, "originCwd": cwd,
            "isArchived": False, "bridgeSessionIds": ["bridge-1", "bridge-2"],
            "gitAnchorsFolderRealpath": cwd,
            "folderPlace": {"cwd": cwd, "realPath": cwd, "origin": {"cwd": cwd, "realPath": cwd}},
            "shellFolders": [cwd, cwd + "\\src"],
            "gitAnchors": [{"gitRoot": cwd, "commonDir": cwd + "\\.git", "gitDir": cwd + "\\.git"}],
            "sessionPermissionUpdates": [{"directories": [cwd + "\\docs", "P:\\_us\\app"]}],
            "worktreePath": cwd + "\\.claude\\worktrees\\fix-1",
            "rewindEdges": [{"cwd": cwd}],
            "sideSessionNotes": [{"report": "Worked in " + cwd + "\\src and it was fine.\nSecond line."}],
            "spawnSeed": {"platform": "win32", "shell": "powershell"}}


class Package(object):
    """A staging folder with manifest.json, written exactly as the contract says."""

    def __init__(self, base, name='pkg'):
        self.dir = os.path.join(base, name)
        os.makedirs(self.dir)
        self.entries = []
        self._fill()
        self.manifest = self._manifest()
        self.save()

    def add(self, rel, data, kind, project):
        write(os.path.join(self.dir, *rel.split('/')), data)
        self.entries.append({"path": rel, "bytes": len(data), "sha256": sha(data), "kind": kind, "project": project})

    def path(self, rel):
        return os.path.join(self.dir, *rel.split('/'))

    def _fill(self):
        r = 'projects/C---works-Rook/'
        self.add(r + SID1 + '.jsonl', rook_transcript(SID1), 'transcript', 'Rook')
        self.add(r + SID1 + '/subagents/agent-a1.jsonl',
                 J(line_user(SID1)) + b'\n' + J(line_title(SID1)) + b'\n', 'subagent', 'Rook')
        self.add(r + SID1 + '/tool-results/out.bin', b'\x00\x01\xff\xfe C:\\_works\\Rook \r\n binary', 'sidecar', 'Rook')
        self.add(r + 'memory/MEMORY.md', ('- project at ' + ROOK + ' ' + GREEK_HELLO + '\r\n').encode('utf-8'), 'memory', 'Rook')
        self.add('projects/C---works-Rook--claude-worktrees-fix-1/' + SID2 + '.jsonl',
                 J(line_user(SID2, WORKTREE)) + b'\n', 'transcript', 'Rook')
        self.add('projects/C---works-Rook-docs/' + SID4 + '.jsonl',
                 J(line_user(SID4, ROOK + '\\docs')) + b'\n', 'transcript', 'Rook')
        self.add('projects/C---works-magazines/' + SID3 + '.jsonl',
                 J(line_user(SID3, MAGAZINES)) + b'\n' + J(line_title(SID3)) + b'\n', 'transcript', 'magazines')
        self.add('projects/C---works-notes/' + SID5 + '.jsonl',
                 J(line_user(SID5, NOTES)) + b'\n', 'transcript', 'notes')
        d = 'desktop/win-account/win-org/'
        self.add(d + 'local_' + SID1 + '.json', J(desktop_record(SID1, ROOK)), 'desktop', 'Rook')
        self.add(d + 'local_' + SID2 + '.json', J(desktop_record(SID2, WORKTREE)), 'desktop', 'Rook')
        self.add(d + 'local_' + SID3 + '.json', J(desktop_record(SID3, MAGAZINES)), 'desktop', 'magazines')
        self.add('env/Rook/.env', ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'), 'env', 'Rook')
        self.add('env/Rook/sub/.env.local', ('TOKEN=' + ENV_SECRETS[1] + '\n').encode('ascii'), 'env', 'Rook')
        self.add('env/magazines/.env', ('PASSWORD=' + ENV_SECRETS[2] + '\n').encode('ascii'), 'env', 'magazines')

    def _manifest(self):
        def hf(name, cwd, target_cwd, target_name, worktree, sessions):
            size = sum(e['bytes'] for e in self.entries if e['path'].startswith('projects/' + name + '/'))
            return {"name": name, "cwd": cwd, "targetCwd": target_cwd, "targetName": target_name,
                    "worktree": worktree, "sessions": sessions, "bytes": size}
        projects = [
            {"name": "Rook", "path": ROOK, "git": True, "origin": "https://github.com/OWNER/rook.git", "dirty": 2, "ahead": 0,
             "targetName": "rook", "targetPath": MAC_ROOT + "/rook",
             "historyFolders": [
                 hf("C---works-Rook", ROOK, MAC_ROOT + "/rook", "-Users-dorothea-dev-rook", False, 1),
                 hf("C---works-Rook--claude-worktrees-fix-1", WORKTREE, MAC_ROOT + "/rook/.claude/worktrees/fix-1",
                    "-Users-dorothea-dev-rook--claude-worktrees-fix-1", True, 1),
                 hf("C---works-Rook-docs", "", "", "-Users-dorothea-dev-rook-docs", False, 1)],
             "env": [".env", "sub/.env.local"], "desktopRecords": 2},
            {"name": "magazines", "path": MAGAZINES, "git": True, "origin": "https://github.com/OWNER/pathfinders.git",
             "dirty": 8, "ahead": 10, "targetName": "pathfinders", "targetPath": MAC_ROOT + "/pathfinders",
             "historyFolders": [hf("C---works-magazines", MAGAZINES, MAC_ROOT + "/pathfinders",
                                   "-Users-dorothea-dev-pathfinders", False, 1)],
             "env": [".env"], "desktopRecords": 1},
            {"name": "notes", "path": NOTES, "git": False, "origin": "", "dirty": 0, "ahead": 0,
             "targetName": "notes", "targetPath": MAC_ROOT + "/notes",
             "historyFolders": [hf("C---works-notes", NOTES, MAC_ROOT + "/notes", "-Users-dorothea-dev-notes", False, 1)],
             "env": [], "desktopRecords": 0},
        ]
        path_map = []
        for p in projects:
            path_map.append({"from": p["path"], "to": p["targetPath"]})
            for h in p["historyFolders"]:
                path_map.append({"from": WIN_PROJECTS + "\\" + h["name"],
                                 "to": MAC_HOME + "/.claude/projects/" + h["targetName"]})
        path_map.sort(key=lambda row: -len(row["from"]))
        return {
            "format": "synedria-migration", "version": 1,
            "createdAt": "2026-11-23T10:00:00Z", "tool": "export-for-mac.ps1",
            "source": {"os": "windows", "pathStyle": "windows", "computer": "TESTPC", "user": "tester",
                       "home": WIN_HOME, "projectsRoot": WIN_PROJECTS, "root": WIN_ROOT},
            "target": {"os": "macos", "pathStyle": "posix", "user": "dorothea", "home": MAC_HOME, "root": MAC_ROOT},
            "projects": projects, "pathMap": path_map, "files": self.entries,
            "totals": {"projects": 3, "historyFolders": 5, "sessions": 5, "files": len(self.entries),
                       "bytes": sum(e["bytes"] for e in self.entries), "desktopRecords": 3, "envFiles": 3},
            "warnings": ["History folder C---works-Rook-docs: no cwd was found in its transcripts."],
        }

    def save(self):
        text = json.dumps(self.manifest, ensure_ascii=False, indent=2) + '\n'
        write(os.path.join(self.dir, 'manifest.json'), text.encode('utf-8'))

    def entry(self, rel):
        for e in self.manifest['files']:
            if e['path'] == rel:
                return e
        raise KeyError(rel)


GIT_CONFIG = ('[core]\n\trepositoryformatversion = 0\n\tbare = false\n'
              '[remote "upstream"]\n\turl = https://example.invalid/other/thing.git\n'
              '[remote "origin"]\n\turl = %s\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n'
              '[branch "main"]\n\tremote = origin\n\tmerge = refs/heads/main\n')


def make_clone(home, name, origin):
    folder = os.path.join(home, 'dev', name)
    write(os.path.join(folder, '.git', 'config'), (GIT_CONFIG % origin).encode('ascii'))
    write(os.path.join(folder, 'README.md'), b'# fake clone\n')
    return folder


def make_home(base, name='home', clones=True, claude=True):
    """A fake home: a clone of rook (ssh origin, other case), and an older ~/.claude."""
    home = os.path.join(base, name)
    os.makedirs(home)
    if clones:
        make_clone(home, 'rook', 'git@github.com:Owner/Rook.git')
    if claude:
        write(os.path.join(home, '.claude', 'settings.json'), b'{"theme":"dark"}\n')
        write(os.path.join(home, '.claude', '.credentials.json'), ('{"fake":"' + FAKE_CREDENTIAL + '"}').encode('ascii'))
        write(os.path.join(home, '.claude', 'projects', '-Users-existing', 'old.jsonl'), b'{"type":"user","cwd":"/Users/existing"}\n')
    return home


def make_desktop(base, pairs=(('mac-account', 'mac-org'),), name='desktop-sessions'):
    folder = os.path.join(base, name)
    os.makedirs(folder)
    for account, org in pairs:
        os.makedirs(os.path.join(folder, account, org))
    return folder


def run_cli(*argv):
    """Run the importer in this process. Returns (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            code = imp.main([str(a) for a in argv])
        except SystemExit as exc:
            code = exc.code
    return code, out.getvalue(), err.getvalue()


def report_row(text, project):
    """The cells of the table row of one project."""
    for line in text.splitlines():
        if line.startswith('| ' + project + ' ') or line.startswith('| **' + project + '**'):
            return [c.strip() for c in line.strip().strip('|').split('|')]
    raise AssertionError('no row for %s in the report' % project)


class TempCase(unittest.TestCase):
    temp_prefix = TEMP_PREFIX

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix=self.temp_prefix)
        self._running = imp.claude_app_running
        imp.claude_app_running = lambda: False     # the real Claude app must not decide a test
        self._patched = []

    def tearDown(self):
        imp.claude_app_running = self._running
        for name, value in reversed(self._patched):      # last patch first: a name patched twice gets its original back
            setattr(imp, name, value)
        # remove only the folder that this test made
        if os.path.basename(self.base).startswith(self.temp_prefix):
            shutil.rmtree(self.base, ignore_errors=True)

    def patch(self, name, value):
        self._patched.append((name, getattr(imp, name)))
        setattr(imp, name, value)

    def logical(self, home):
        return home.replace(os.sep, '/')

    def conv_dir(self, home, sub):
        """Folder of the conversations of <dev root>/<sub> in the fake home."""
        return os.path.join(home, '.claude', 'projects', imp.enc_path(self.logical(home) + '/dev/' + sub))


# ---------------------------------------------------------------------------

class CleanupWarning(TempCase):
    def setting(self, text):
        folder = os.path.join(self.base, '.claude')
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, 'settings.json'), 'w', encoding='utf-8') as f:
            f.write(text)

    def test_no_file(self):
        self.assertIn('There is no ~/.claude/settings.json', imp.cleanup_warning(self.base))

    def test_values(self):
        for text, warns in (('{}', True), ('{"cleanupPeriodDays": 30}', True), ('{"cleanupPeriodDays": 364}', True),
                            ('{"cleanupPeriodDays": 365}', False), ('{"cleanupPeriodDays": 3650}', False),
                            ('{"cleanupPeriodDays": "x"}', True), ('not json', True)):
            self.setting(text)
            self.assertEqual(bool(imp.cleanup_warning(self.base)), warns, text)

    def test_report_of_a_dry_run(self):
        pkg = Package(self.base)
        home = make_home(self.base)
        self.base = home
        self.setting('{"cleanupPeriodDays": 30}')
        self.base = os.path.dirname(home)
        code, out, err = run_cli(pkg.dir, '--home', home)
        self.assertEqual(code, 0, err)
        self.assertIn('WARNING: cleanupPeriodDays on this computer is 30', out)


class FolderNameRule(unittest.TestCase):
    def test_rule(self):
        self.assertEqual(imp.enc_path('C:\\_works\\Rook'), 'C---works-Rook')
        self.assertEqual(imp.enc_path('/Users/dorothea/dev/rook'), '-Users-dorothea-dev-rook')
        self.assertEqual(imp.enc_path('C:\\_works\\Rook\\.claude\\worktrees\\x'), 'C---works-Rook--claude-worktrees-x')
        self.assertEqual(imp.enc_path('/Users/dorothea/dev/rook/.claude/worktrees/x'),
                         '-Users-dorothea-dev-rook--claude-worktrees-x')

    def test_every_other_character_becomes_a_dash(self):
        self.assertEqual(imp.enc_path('/a b/c_d.e-f'), '-a-b-c-d-e-f')
        # Greek letters are not A-Z a-z 0-9: one dash per character
        self.assertEqual(imp.enc_path('/x/\u0391\u0392 \u0393'), '-x-----')


class Mapping(unittest.TestCase):
    def setUp(self):
        self.m = std_mapper()

    def test_three_spellings(self):
        want = MAC_ROOT + '/rook'
        self.assertEqual(self.m.map_whole('C:\\_works\\Rook'), want)
        self.assertEqual(self.m.map_whole('C:/_works/Rook'), want)
        self.assertEqual(self.m.map_whole('/c/_works/Rook'), want)
        self.assertEqual(self.m.map_whole('C:/_works/Rook/src/a.py'), want + '/src/a.py')
        self.assertEqual(self.m.map_whole('/c/_works/Rook/src/a.py'), want + '/src/a.py')

    def test_case_differences(self):
        self.assertEqual(self.m.map_whole('c:\\_WORKS\\rook'), MAC_ROOT + '/rook')
        self.assertEqual(self.m.map_whole('/C/_works/ROOK/Src'), MAC_ROOT + '/rook/Src')
        # the rest of the path keeps its own case
        self.assertEqual(self.m.map_whole('C:\\_Works\\ROOK\\Src\\Main.PY'), MAC_ROOT + '/rook/Src/Main.PY')

    def test_shared_prefix_is_not_a_match(self):
        self.assertIsNone(self.m.map_whole('C:\\_works\\Rooking'))
        self.assertIsNone(self.m.map_whole('C:\\_works\\Rooking\\src'))
        self.assertIsNone(self.m.map_whole('C:/_works/Rooking'))
        self.assertIsNone(self.m.map_whole('/c/_works/Rooking/x'))
        self.assertIsNone(self.m.map_whole('C:\\_works\\Rook-old'))
        self.assertIsNone(self.m.map_whole('C:\\_works\\Rook.bak'))

    def test_sub_paths_with_backslashes(self):
        self.assertEqual(self.m.map_whole('C:\\_works\\Rook\\src\\a\\b.py'), MAC_ROOT + '/rook/src/a/b.py')
        self.assertEqual(self.m.map_whole('C:\\_works\\Rook\\'), MAC_ROOT + '/rook/')
        self.assertEqual(self.m.map_whole('C:\\_works\\magazines\\x'), MAC_ROOT + '/pathfinders/x')

    def test_worktree_path(self):
        self.assertEqual(self.m.map_whole(WORKTREE), MAC_ROOT + '/rook/.claude/worktrees/fix-1')
        self.assertEqual(imp.enc_path(self.m.map_whole(WORKTREE)), '-Users-dorothea-dev-rook--claude-worktrees-fix-1')

    def test_greek_letters_and_spaces(self):
        src = 'C:\\_works\\Rook\\' + GREEK_DIR + '\\a b.txt'
        self.assertEqual(self.m.map_whole(src), MAC_ROOT + '/rook/' + GREEK_DIR + '/a b.txt')
        m = imp.PathMapper([{'from': 'C:\\_works\\' + GREEK_DIR, 'to': MAC_ROOT + '/tefxos'}])
        self.assertEqual(m.map_whole('c:/_works/' + GREEK_DIR.upper() + '/x'), MAC_ROOT + '/tefxos/x')
        self.assertIsNone(m.map_whole('C:\\_works\\' + GREEK_DIR + '2'))

    def test_longest_row_wins(self):
        rows = [{'from': WIN_ROOT, 'to': MAC_ROOT}] + std_rows()
        m = imp.PathMapper(rows)
        self.assertEqual(m.map_whole('C:\\_works\\Rook\\x'), MAC_ROOT + '/rook/x')
        self.assertEqual(m.map_whole('C:\\_works\\Other\\x'), MAC_ROOT + '/Other/x')
        self.assertEqual(m.map_whole(WIN_PROJECTS + '\\C---works-Rook\\' + SID1 + '.jsonl'),
                         MAC_HOME + '/.claude/projects/-Users-dorothea-dev-rook/' + SID1 + '.jsonl')
        self.assertEqual([len(f) for f, _t in m.rows], sorted([len(f) for f, _t in m.rows], reverse=True))

    def test_no_row(self):
        for value in ('P:\\_us\\app\\rStudio', '', 'src\\main.py', 'Rook', WIN_HOME + '\\AppData', '/Users/dorothea/dev/rook'):
            self.assertIsNone(self.m.map_whole(value), value)

    def test_text_occurrences(self):
        text, n = self.m.map_text('cd C:\\_works\\Rook\\src && type "C:/_works/Rook/a b.txt" > /c/_works/magazines/out.log')
        self.assertEqual(n, 3)
        self.assertEqual(text, 'cd ' + MAC_ROOT + '/rook/src && type "' + MAC_ROOT + '/rook/a b.txt" > '
                         + MAC_ROOT + '/pathfinders/out.log')

    def test_text_shared_prefix_and_other_drives(self):
        for text in ('see C:\\_works\\Rooking\\x and /c/_works/Rooking', 'P:\\_us\\app\\Rook', 'abc/c/_works/Rook'):
            self.assertEqual(self.m.map_text(text), (text, 0), text)

    def test_text_backslashes_change_only_inside_the_path_token(self):
        text, n = self.m.map_text('run C:\\_works\\Rook\\a\\b.txt then D:\\other\\c.txt')
        self.assertEqual(n, 1)
        self.assertEqual(text, 'run ' + MAC_ROOT + '/rook/a/b.txt then D:\\other\\c.txt')
        text, n = self.m.map_text('at the end: C:\\_works\\Rook.')
        self.assertEqual(text, 'at the end: ' + MAC_ROOT + '/rook.')

    def test_text_doubled_backslashes(self):
        text, n = self.m.map_text('{"path":"C:\\\\_works\\\\Rook\\\\out\\\\a.json","n":1}\\nnext')
        self.assertEqual(n, 1)
        self.assertEqual(text, '{"path":"' + MAC_ROOT + '/rook/out/a.json","n":1}\\nnext')
        # where a pair of backslashes is the separator, one backslash alone is an escape, not a part of the path
        text, n = self.m.map_text('cwd is C:\\\\_works\\\\Rook\\nNext C:\\\\_works\\\\Rook\\\\src\\tEnd')
        self.assertEqual(text, 'cwd is ' + MAC_ROOT + '/rook\\nNext ' + MAC_ROOT + '/rook/src\\tEnd')

    def test_text_punctuation_after_the_path(self):
        for tail in (',', ';', ':', ')', ']', '}', '"', "'", '`', '>', ' ', '\n', '. ', '.\n'):
            text, n = self.m.map_text('in (C:\\_works\\Rook' + tail + 'x')
            self.assertEqual((text, n), ('in (' + MAC_ROOT + '/rook' + tail + 'x', 1), repr(tail))
        # "Rook.x" is another folder
        self.assertEqual(self.m.map_text('in C:\\_works\\Rook.x'), ('in C:\\_works\\Rook.x', 0))
        # a quoted path that ends with a backslash: the backslash before the quote is left as it is
        self.assertEqual(self.m.map_text('"C:\\_works\\Rook\\src\\"')[0], '"' + MAC_ROOT + '/rook/src\\"')

    def test_posix_source_is_case_sensitive(self):
        m = imp.PathMapper([{'from': '/Users/a/dev/x', 'to': '/home/b/dev/x'}], 'posix', 'posix')
        self.assertEqual(m.map_whole('/Users/a/dev/x/sub/f.txt'), '/home/b/dev/x/sub/f.txt')
        self.assertIsNone(m.map_whole('/users/a/dev/x'))
        self.assertIsNone(m.map_whole('/Users/a/dev/xy'))
        self.assertEqual(m.map_text('ls /Users/a/dev/x/sub'), ('ls /home/b/dev/x/sub', 1))

    def test_direction_is_data(self):
        # Mac -> Windows with the same class: only the rows and the two styles change
        m = imp.PathMapper([{'from': '/Users/a/dev/x', 'to': 'D:\\work\\x'}], 'posix', 'windows')
        self.assertEqual(m.map_whole('/Users/a/dev/x/sub/f.txt'), 'D:\\work\\x\\sub\\f.txt')


class Origins(TempCase):
    def test_same_repository_in_other_forms(self):
        a = 'https://github.com/OWNER/rook.git'
        for b in ('git@github.com:owner/Rook.git', 'git@github.com:OWNER/rook', 'https://GitHub.com/owner/rook/',
                  'ssh://git@github.com/Owner/rook.git', 'ssh://git@github.com:22/owner/rook.git',
                  'https://someone@github.com/owner/rook.git', 'http://github.com/owner/rook'):
            self.assertTrue(imp.origins_equal(a, b), b)

    def test_other_repository(self):
        a = 'https://github.com/OWNER/rook.git'
        for b in ('git@github.com:owner/rooking.git', 'git@gitlab.com:owner/rook.git', 'https://github.com/other/rook', '', None):
            self.assertFalse(imp.origins_equal(a, b), b)
        self.assertFalse(imp.origins_equal('', ''))

    def test_normalised_form_never_holds_the_user_part(self):
        self.assertEqual(imp.normalize_origin('https://name:FAKE_TOKEN_1@github.com/Owner/Rook.git'), 'github.com/owner/rook')

    def test_read_git_origin(self):
        home = make_home(self.base)
        self.assertEqual(imp.read_git_origin(os.path.join(home, 'dev', 'rook')), (True, 'git@github.com:Owner/Rook.git'))
        plain = os.path.join(home, 'dev', 'plain')
        os.makedirs(plain)
        self.assertEqual(imp.read_git_origin(plain), (False, ''))
        write(os.path.join(home, 'dev', 'noremote', '.git', 'config'), b'[core]\n\tbare = false\n')
        self.assertEqual(imp.read_git_origin(os.path.join(home, 'dev', 'noremote')), (True, ''))


class Lines(unittest.TestCase):
    def setUp(self):
        self.m = std_mapper()
        self.rook = MAC_ROOT + '/rook'

    def rewrite(self, raw, level=2):
        stats = imp.LineStats()
        return imp.rewrite_raw_line(raw, self.m, level, stats), stats

    def test_level_1_only_cwd_and_relocated_cwd(self):
        src = line_assistant(SID1)
        out, stats = self.rewrite(J(src) + b'\n', 1)
        want = line_assistant(SID1)
        want['cwd'] = self.rook + '/src'
        self.assertEqual(out, J(want) + b'\n')
        self.assertEqual((stats.changed, stats.raw, stats.invalid), (1, 0, 0))
        out, _ = self.rewrite(J(line_relocated(SID1)) + b'\n', 1)
        self.assertEqual(json.loads(out.decode('utf-8')),
                         {"type": "relocated", "relocatedCwd": self.rook, "cwd": self.rook, "sessionId": SID1})
        # level 1 leaves the structural fields alone
        for src in (line_snapshot(), line_delta(SID1)):
            out, stats = self.rewrite(J(src) + b'\n', 1)
            self.assertEqual(out, J(src) + b'\n')
            self.assertEqual(stats.changed, 0)

    def test_level_2_nested_fields_of_the_contract(self):
        out, stats = self.rewrite(J(line_assistant(SID1)) + b'\n', 2)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['cwd'], self.rook + '/src')
        self.assertEqual(got['serverClassifierContext']['context'],
                         {"live_cwd": self.rook, "git_state": {"cwd": self.rook + '/src', "root": self.rook, "branch": "main"}})
        self.assertEqual(got['wireIngestContext'], {"toolu_1": {"cwd": self.rook}, "toolu_2": {"cwd": self.rook + '/src'}})
        # tool calls are not structural fields: unchanged at level 2
        self.assertEqual(got['message'], line_assistant(SID1)['message'])
        self.assertEqual(stats.changed, 1)

        out, _ = self.rewrite(J(line_attachment(SID1)) + b'\n', 2)
        got = json.loads(out.decode('utf-8'))
        snap = got['attachment']['snapshot']
        self.assertEqual(snap['workingDirectory'], self.rook)
        self.assertEqual(snap['additionalWorkingDirectories'], [MAC_ROOT + '/pathfinders', 'P:\\_us\\app\\rStudio'])
        self.assertEqual(snap['scratchpadDirectory'], WIN_HOME + '\\AppData\\Local\\Temp\\claude\\scratchpad')
        self.assertEqual(got['attachment']['filename'], ROOK + '\\notes.txt')

        out, _ = self.rewrite(J(line_snapshot()) + b'\n', 2)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['snapshot']['trackedFileBackups'],
                         {"src\\main.py": {"realParentDir": self.rook + '/src', "version": 1},
                          "README.md": {"realParentDir": self.rook, "version": 2}})

        out, _ = self.rewrite(J(line_delta(SID1)) + b'\n', 2)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['trackingPath'], MAC_HOME + '/.claude/projects/-Users-dorothea-dev-rook/' + SID1 + '/history')
        self.assertEqual(got['backup'], {"realParentDir": self.rook, "name": "b1"})

    def test_level_2_keeps_the_text_and_writes_compact_json_with_raw_greek(self):
        src = line_user(SID1)
        out, stats = self.rewrite(J(src) + b'\n', 2)
        want = line_user(SID1)
        want['cwd'] = self.rook
        self.assertEqual(out, J(want) + b'\n')
        self.assertIn(GREEK_HELLO.encode('utf-8'), out)
        self.assertNotIn(b'\\u03', out)
        self.assertNotIn(b', ', out.replace(GREEK_HELLO.encode('utf-8') + b', open', b''))
        self.assertIn(b'C:\\\\_works\\\\Rook\\\\src\\\\main.py', out)        # the text of the message
        # only the cwd value differs from the original bytes
        self.assertEqual(out, (J(src) + b'\n').replace(b'"cwd":"C:\\\\_works\\\\Rook"', b'"cwd":"' + self.rook.encode() + b'"'))
        # a doubled backslash inside text stays at level 2
        out, _ = self.rewrite(J(line_tool_result(SID1)) + b'\n', 2)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['toolUseResult']['stdout'], '{"path":"C:\\\\_works\\\\Rook\\\\out\\\\a.json"}')
        self.assertEqual(got['cwd'], self.rook)

    def test_level_3_every_string(self):
        out, stats = self.rewrite(J(line_assistant(SID1)) + b'\n', 3)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['message']['content'][0]['input']['file_path'], self.rook + '/src/main.py')
        self.assertEqual(got['message']['content'][1]['input']['command'], 'cd ' + self.rook + ' && git status')
        self.assertEqual(got['serverClassifierContext']['context']['git_state']['root'], self.rook)
        self.assertEqual(got['cwd'], self.rook + '/src')
        self.assertNotIn(b'_works', out)

        out, _ = self.rewrite(J(line_user(SID1)) + b'\n', 3)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['message']['content'], GREEK_HELLO + ', open ' + self.rook + '/src/main.py now')

        out, _ = self.rewrite(J(line_attachment(SID1)) + b'\n', 3)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['attachment']['filename'], self.rook + '/notes.txt')
        self.assertEqual(got['attachment']['snapshot']['additionalWorkingDirectories'][1], 'P:\\_us\\app\\rStudio')

    def test_level_3_doubled_backslash_inside_text(self):
        out, _ = self.rewrite(J(line_tool_result(SID1)) + b'\n', 3)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['toolUseResult']['stdout'], '{"path":"' + self.rook + '/out/a.json"}')
        self.assertEqual(json.loads(got['toolUseResult']['stdout']), {"path": self.rook + '/out/a.json'})

    def test_level_3_does_not_touch_keys_or_other_folders(self):
        src = {"type": "user", "cwd": ROOK, "map": {ROOK + '\\k.txt': "see C:\\_works\\Rooking\\x and " + ROOK + "\\y"}}
        out, _ = self.rewrite(J(src) + b'\n', 3)
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['map'], {ROOK + '\\k.txt': "see C:\\_works\\Rooking\\x and " + self.rook + "/y"})

    def test_unchanged_lines_are_byte_for_byte_identical(self):
        for level in (1, 2, 3):
            for raw in (J(line_title(SID1)) + b'\n', J(line_unmapped(SID1)) + b'\n', J(line_title(SID1)) + b'\r\n',
                        J(line_title(SID1)), b'\n', b'  \r\n', b'[1,2,3]\n', b'"C:\\\\_works\\\\Rook"\n',
                        b'{"type": "x",  "n":1.50, "t":"\\u0393"}\n'):
                out, stats = self.rewrite(raw, level)
                self.assertEqual(out, raw)
                self.assertEqual((stats.changed, stats.raw, stats.invalid), (0, 0, 0))

    def test_line_ending_is_kept(self):
        want = line_user(SID1)
        want['cwd'] = self.rook
        for eol in (b'\n', b'\r\n', b''):
            out, _ = self.rewrite(J(line_user(SID1)) + eol)
            self.assertEqual(out, J(want) + eol)

    def test_line_that_does_not_round_trip_keeps_every_byte_except_the_cwd_value(self):
        new = b'"' + self.rook.encode('ascii') + b'"'
        cases = [
            # spaces after ":" and ",", unicode escapes
            (RAW_LINE, RAW_LINE.replace(b'"C:\\\\_works\\\\Rook"', new)),
            # a number that the serialiser would write in another way
            (b'{"cwd":"C:\\\\_works\\\\Rook","cost":1.50,"t":"C:\\\\_works\\\\Rook"}',
             b'{"cwd":' + new + b',"cost":1.50,"t":"C:\\\\_works\\\\Rook"}'),
            # cwd written with unicode escapes and an escaped slash; the nested cwd stays
            (b'{"a":{"cwd":"C:\\\\_works\\\\Rook"},"cwd":"C:\\u005c_works\\u005cRook\\u005c\\u0394","x":"\\/"}',
             b'{"a":{"cwd":"C:\\\\_works\\\\Rook"},"cwd":"' + self.rook.encode('ascii') + b'/\\u0394","x":"\\/"}'),
            # leading and trailing spaces
            (b'  {"cwd":"C:/_works/Rook/src"}  ', b'  {"cwd":"' + self.rook.encode('ascii') + b'/src"}  '),
        ]
        for level in (1, 2, 3):
            for raw, want in cases:
                for eol in (b'\n', b'\r\n'):
                    out, stats = self.rewrite(raw + eol, level)
                    self.assertEqual(out, want + eol)
                    self.assertEqual((stats.changed, stats.raw, stats.invalid), (0, 1, 0))

    def test_raw_line_changes_nothing_but_the_top_level_cwd(self):
        # structural fields of a line that does not round-trip stay as they are
        raw = b'{"trackingPath": "C:\\\\_works\\\\Rook\\\\t", "cwd": "P:\\\\x"}\n'
        out, stats = self.rewrite(raw, 2)
        self.assertEqual(out, raw)
        self.assertEqual((stats.changed, stats.raw), (0, 1))

    def test_invalid_line_is_copied_as_it_is(self):
        for raw in (INVALID_LINE + b'\n', b'not json at all C:\\_works\\Rook\r\n', b'{"cwd":"C:\\\\_works\\\\Rook"',
                    b'\xff\xfe{"cwd":"C:\\\\_works\\\\Rook"}\n'):
            for level in (1, 2, 3):
                out, stats = self.rewrite(raw, level)
                self.assertEqual(out, raw)
                self.assertEqual((stats.changed, stats.raw, stats.invalid), (0, 0, 1))

    def test_paths_with_no_mapping_are_counted_by_root(self):
        stats = imp.LineStats()
        for src in (line_unmapped(SID1), line_attachment(SID1), line_unmapped(SID1)):
            imp.rewrite_raw_line(J(src) + b'\n', self.m, 2, stats)
        self.assertEqual(dict(stats.unmapped), {'P:\\_us\\app': 3, 'C:\\Users\\tester': 1})

    def test_whole_file(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        try:
            src = os.path.join(base, 'a.jsonl')
            write(src, b'\xef\xbb\xbf' + rook_transcript(SID1))        # with a BOM in front
            stats = imp.LineStats()
            out = io.BytesIO()
            digest = imp.rewrite_jsonl(src, out, self.m, 2, stats)
            data = out.getvalue()
            self.assertEqual(digest, sha(data))
            self.assertTrue(data.startswith(b'\xef\xbb\xbf{"type":"custom-title"'))
            self.assertEqual((stats.lines, stats.changed, stats.raw, stats.invalid), (ROOK_LINES, ROOK_CHANGED_L2, 1, 1))
            self.assertEqual(len(data.split(b'\n')), ROOK_LINES + 1)
            stats1 = imp.LineStats()
            self.assertEqual(imp.rewrite_jsonl(src, None, self.m, 2, imp.LineStats()), digest)
            imp.rewrite_jsonl(src, None, self.m, 1, stats1)
            self.assertEqual((stats1.changed, stats1.raw, stats1.invalid), (ROOK_CHANGED_L1, 1, 1))
        finally:
            shutil.rmtree(base, ignore_errors=True)


class Layouts(unittest.TestCase):
    MANIFEST = {"target": {"os": "macos", "pathStyle": "posix", "user": "dorothea", "home": MAC_HOME, "root": MAC_ROOT}}

    def test_same_home_keeps_the_root_of_the_manifest(self):
        lay = imp.resolve_layout(self.MANIFEST, None, None, real_home=MAC_HOME)
        self.assertEqual((lay.home_logical, lay.dev_root_logical, lay.rebased), (MAC_HOME, MAC_ROOT, False))

    def test_other_home_moves_the_root(self):
        lay = imp.resolve_layout(self.MANIFEST, None, None, real_home='/Users/other')
        self.assertEqual((lay.home_logical, lay.dev_root_logical, lay.rebased), ('/Users/other', '/Users/other/dev', True))

    def test_root_outside_the_home_stays(self):
        manifest = {"target": {"pathStyle": "posix", "home": MAC_HOME, "root": "/Volumes/work"}}
        lay = imp.resolve_layout(manifest, None, None, real_home='/Users/other')
        self.assertEqual(lay.dev_root_logical, '/Volumes/work')

    def test_home_and_dev_root_options(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        try:
            home = os.path.join(base, 'h')
            lay = imp.resolve_layout(self.MANIFEST, home, None, real_home=MAC_HOME)
            self.assertEqual(lay.home, home)
            self.assertEqual(lay.dev_root, os.path.join(home, 'dev'))
            self.assertEqual(lay.dev_root_logical, home.replace(os.sep, '/') + '/dev')
            self.assertEqual(lay.phys(lay.dev_root_logical + '/rook/.claude/worktrees/x'),
                             os.path.join(home, 'dev', 'rook', '.claude', 'worktrees', 'x'))
            other = os.path.join(base, 'code')
            lay = imp.resolve_layout(self.MANIFEST, home, other, real_home=MAC_HOME)
            self.assertEqual((lay.dev_root, lay.dev_root_logical), (other, other.replace(os.sep, '/')))
        finally:
            shutil.rmtree(base, ignore_errors=True)


class PackageChecks(TempCase):
    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.before = tree(self.home)

    def refused(self, needle=None):
        for extra in ((), ('--execute',)):
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, *extra)
            self.assertEqual(code, 2, err)
            self.assertEqual(out, '')
            self.assertIn('Nothing was written', err)
            if needle:
                self.assertIn(needle, err)
            self.assertEqual(tree(self.home), self.before)

    def test_good_package_passes(self):
        with contextlib.redirect_stderr(io.StringIO()):
            files = imp.check_package(self.pkg.dir, imp.load_manifest(self.pkg.dir))
        self.assertEqual(len(files), len(self.pkg.entries))

    def test_wrong_sha256(self):
        self.pkg.entry('projects/C---works-Rook/memory/MEMORY.md')['sha256'] = 'a' * 64
        self.pkg.save()
        self.refused('wrong SHA-256')

    def test_changed_file_with_the_same_size(self):
        p = self.pkg.path('projects/C---works-Rook/' + SID1 + '/tool-results/out.bin')
        data = bytearray(read(p))
        data[0] ^= 0x55
        write(p, bytes(data))
        self.refused('wrong SHA-256')

    def test_wrong_size(self):
        p = self.pkg.path('projects/C---works-magazines/' + SID3 + '.jsonl')
        write(p, read(p) + b'{"type":"extra"}\n')
        self.refused('wrong size')

    def test_missing_file(self):
        os.remove(self.pkg.path('projects/C---works-Rook/' + SID1 + '/subagents/agent-a1.jsonl'))
        self.refused('missing file')

    def test_extra_file(self):
        write(self.pkg.path('projects/C---works-Rook/extra.jsonl'), b'{"cwd":"C:\\\\_works\\\\Rook"}\n')
        self.refused('does not list')

    def test_extra_file_at_the_top(self):
        write(self.pkg.path('surprise.txt'), b'x')
        self.refused('does not list')

    def test_path_with_dot_dot(self):
        outside = os.path.join(self.base, 'outside.jsonl')
        write(outside, b'{}\n')
        self.pkg.manifest['files'].append({"path": "projects/C---works-Rook/../../../outside.jsonl", "bytes": 3,
                                           "sha256": sha(b'{}\n'), "kind": "transcript", "project": "Rook"})
        self.pkg.save()
        self.refused('".."')

    def test_absolute_path(self):
        outside = os.path.join(self.base, 'outside.jsonl')
        write(outside, b'{}\n')
        for bad, needle in (('/' + outside.replace(os.sep, '/').lstrip('/'), 'absolute path'),
                            ('/etc/passwd', 'absolute path'),
                            ('C:/Users/tester/x.jsonl', 'drive'),
                            ('projects\\C---works-Rook\\x.jsonl', 'backslash'),
                            ('projects/C---works-Rook//x.jsonl', 'empty part'),
                            ('projects/C---works-Rook/./x.jsonl', 'empty part'),
                            ('other/C---works-Rook/x.jsonl', 'outside projects/'),
                            ('env/Rook/.git/hooks/pre-commit', 'not named .env'),
                            ('env/Rook/.git/.env', '.git folder'),
                            ('env/Rook/run.sh', 'not named .env'),
                            ('desktop/win-account/win-org/settings.json', 'local_<id>.json'),
                            ('desktop/win-account/local_x.json', 'desktop/<account>/<org>/<file>')):
            self.pkg.manifest = self.pkg._manifest()
            self.pkg.manifest['files'] = list(self.pkg.entries) + [
                {"path": bad, "bytes": 3, "sha256": sha(b'{}\n'), "kind": "transcript", "project": "Rook"}]
            self.pkg.save()
            self.refused(needle)

    def test_wrong_format_or_version(self):
        for key, value in (('format', 'something-else'), ('version', 2), ('version', '1'), ('files', None)):
            self.pkg.manifest = self.pkg._manifest()
            self.pkg.manifest[key] = value
            self.pkg.save()
            self.refused()

    def test_history_folder_that_no_project_lists(self):
        data = b'{}\n'
        self.pkg.add('projects/C---elsewhere/' + SID5 + '.jsonl', data, 'transcript', 'Rook')
        self.pkg.save()
        self.refused('no project of the manifest lists')

    def test_lists_as_windows_powershell_can_write_them(self):
        # a list of one item written as the item, an empty list written as null
        m = self.pkg.manifest
        m['projects'][1]['historyFolders'] = m['projects'][1]['historyFolders'][0]
        m['projects'][1]['env'] = m['projects'][1]['env'][0]
        m['projects'][2]['env'] = None
        m['warnings'] = m['warnings'][0]
        self.pkg.save()
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertEqual(code, 0, err)
        self.assertEqual(report_row(out, 'Total')[6], '8 / 0 / 0')
        self.assertEqual(report_row(out, 'magazines')[2], '1')
        self.assertEqual(tree(self.home), self.before)

    def test_manifest_with_a_bom(self):
        p = self.pkg.path('manifest.json')
        write(p, b'\xef\xbb\xbf' + read(p))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertEqual(code, 0, err)

    def test_manifest_that_is_not_json(self):
        write(self.pkg.path('manifest.json'), b'{"format": "synedria-migration", ')
        self.refused('manifest.json cannot be read')

    def test_folder_without_manifest(self):
        empty = os.path.join(self.base, 'empty')
        os.makedirs(empty)
        code, out, err = run_cli(empty, '--home', self.home)
        self.assertEqual(code, 2)
        self.assertEqual(tree(self.home), self.before)

    def test_marker_of_the_exporter_and_ds_store_are_not_extra_files(self):
        write(self.pkg.path('.synedria-staging'), b'marker\n')
        write(self.pkg.path('.DS_Store'), b'\x00')
        write(self.pkg.path('projects/.DS_Store'), b'\x00')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.home), self.before)


class Import(TempCase):
    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.hl = self.logical(self.home)
        self.rook = self.hl + '/dev/rook'

    def test_dry_run_changes_nothing(self):
        before = tree(self.home)
        pkg_before = tree(self.pkg.dir)
        for extra in ((), ('--level', '1'), ('--level', '3'), ('--no-env',), ('--backup', 'none'), ('--only', 'Rook')):
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, *extra)
            self.assertEqual(code, 0, err)
            self.assertIn('DRY RUN', out)
            self.assertEqual(tree(self.home), before)
        self.assertEqual(tree(self.pkg.dir), pkg_before)
        self.assertEqual(report_row(out, 'Rook')[2], '3')

    def test_dry_run_report(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        row = report_row(out, 'Rook')
        self.assertEqual(row[1], '`' + self.rook + '`')
        self.assertEqual(row[2], '3')                    # conversations
        self.assertEqual(row[4:8], ['yes', 'yes', '6 / 0 / 0', '%d / 1 / 1' % (ROOK_CHANGED_L2 + 3)])
        self.assertIn('to place 2', row[8])
        row = report_row(out, 'magazines')
        self.assertEqual(row[0], 'magazines -> pathfinders')
        self.assertEqual(row[4:7], ['no', '-', '1 / 0 / 0'])
        self.assertIn('skipped (no project folder) 1', row[8])
        self.assertEqual(report_row(out, 'notes')[4], 'no')
        self.assertEqual(report_row(out, 'Total')[6], '8 / 0 / 0')
        self.assertIn('`P:\\_us\\app`: 2', out)
        self.assertIn('`C:\\Users\\tester`: 1', out)
        self.assertIn(self.rook + '/.claude/worktrees/fix-1', out)        # worktree folder that is not here
        self.assertIn('does not have to exist', out)
        self.assertIn('Claude Desktop records in the package: 3', out)
        self.assertNotIn('WARNING: level 3', out)
        code, out3, err = run_cli(self.pkg.dir, '--home', self.home, '--level', '3')
        self.assertIn('WARNING: level 3 changes the text', out3)
        # never the text of a conversation
        self.assertNotIn(GREEK_HELLO, out + out3)
        self.assertNotIn('git status', out + out3)

    def test_execute_writes_the_conversations(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertIn('EXECUTE', out)
        rook_dir = self.conv_dir(self.home, 'rook')
        self.assertEqual(os.path.basename(rook_dir), imp.enc_path(self.rook))

        got = read(os.path.join(rook_dir, SID1 + '.jsonl')).split(b'\n')
        src = rook_transcript(SID1).split(b'\n')
        self.assertEqual(len(got), len(src))
        self.assertEqual(got[0], src[0])                                   # title: nothing to change
        want = line_user(SID1)
        want['cwd'] = self.rook
        self.assertEqual(got[1], J(want))
        a = json.loads(got[2].decode('utf-8'))
        self.assertEqual(a['cwd'], self.rook + '/src')
        self.assertEqual(a['serverClassifierContext']['context']['git_state']['root'], self.rook)
        self.assertEqual(a['message'], line_assistant(SID1)['message'])
        self.assertEqual(json.loads(got[3].decode('utf-8'))['attachment']['snapshot']['additionalWorkingDirectories'],
                         [self.hl + '/dev/pathfinders', 'P:\\_us\\app\\rStudio'])
        self.assertEqual(json.loads(got[5].decode('utf-8'))['trackingPath'],
                         self.hl + '/.claude/projects/' + imp.enc_path(self.rook) + '/' + SID1 + '/history')
        self.assertEqual(json.loads(got[6].decode('utf-8'))['relocatedCwd'], self.rook)
        self.assertEqual(got[8], RAW_LINE.replace(b'"C:\\\\_works\\\\Rook"', b'"' + self.rook.encode('utf-8') + b'"'))
        self.assertEqual(got[9], INVALID_LINE)
        self.assertEqual(got[10], src[10])                                 # cwd with no mapping
        self.assertEqual(got[11], b'')

        # subagent transcript is rewritten, the other files are byte for byte copies
        sub = read(os.path.join(rook_dir, SID1, 'subagents', 'agent-a1.jsonl')).split(b'\n')
        self.assertEqual(sub[0], J(want))
        self.assertEqual(sub[1], J(line_title(SID1)))
        for rel in (SID1 + '/tool-results/out.bin', 'memory/MEMORY.md'):
            self.assertEqual(read(os.path.join(rook_dir, *rel.split('/'))),
                             read(self.pkg.path('projects/C---works-Rook/' + rel)))

        # worktree: the name comes from the NEW path
        wt = self.conv_dir(self.home, 'rook/.claude/worktrees/fix-1')
        self.assertTrue(os.path.basename(wt).endswith('-dev-rook--claude-worktrees-fix-1'))
        self.assertEqual(json.loads(read(os.path.join(wt, SID2 + '.jsonl')).decode('utf-8'))['cwd'],
                         self.rook + '/.claude/worktrees/fix-1')
        # folder with no known cwd: new project name + the rest of the old name
        docs = os.path.join(self.home, '.claude', 'projects', imp.enc_path(self.rook) + '-docs')
        self.assertEqual(json.loads(read(os.path.join(docs, SID4 + '.jsonl')).decode('utf-8'))['cwd'], self.rook + '/docs')
        self.assertIn('no known cwd', out)
        # other name on this computer, and a project whose folder does not exist here
        self.assertEqual(json.loads(read(os.path.join(self.conv_dir(self.home, 'pathfinders'), SID3 + '.jsonl'))
                                    .split(b'\n')[0].decode('utf-8'))['cwd'], self.hl + '/dev/pathfinders')
        self.assertTrue(os.path.isfile(os.path.join(self.conv_dir(self.home, 'notes'), SID5 + '.jsonl')))
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'notes')))
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'pathfinders')))
        # no temp file is left behind, the package is untouched, the old conversation is still there
        self.assertEqual([n for n in tree(self.home) if '.synedria-' in n and n.endswith('.tmp')], [])
        self.assertEqual(read(os.path.join(self.home, '.claude', 'projects', '-Users-existing', 'old.jsonl')),
                         b'{"type":"user","cwd":"/Users/existing"}\n')
        self.assertEqual(report_row(out, 'Total')[6], '8 / 0 / 0')

    def test_levels_in_a_real_run(self):
        for level, changed in (('1', ROOK_CHANGED_L1), ('3', ROOK_CHANGED_L2)):
            home = make_home(self.base, 'home-level-' + level)
            code, out, err = run_cli(self.pkg.dir, '--home', home, '--execute', '--level', level, '--backup', 'none')
            self.assertEqual(code, 0, err)
            self.assertEqual(report_row(out, 'Rook')[7], '%d / 1 / 1' % (changed + 3))
            got = read(os.path.join(self.conv_dir(home, 'rook'), SID1 + '.jsonl')).split(b'\n')
            a = json.loads(got[2].decode('utf-8'))
            rook = self.logical(home) + '/dev/rook'
            self.assertEqual(a['cwd'], rook + '/src')
            if level == '1':
                self.assertEqual(a['serverClassifierContext'], line_assistant(SID1)['serverClassifierContext'])
                self.assertEqual(got[4], J(line_snapshot()))
            else:
                self.assertEqual(a['message']['content'][0]['input']['file_path'], rook + '/src/main.py')
                self.assertEqual(json.loads(got[7].decode('utf-8'))['toolUseResult']['stdout'],
                                 '{"path":"' + rook + '/out/a.json"}')
            self.assertEqual(got[9], INVALID_LINE)

    def test_second_execute_writes_nothing_new_and_reports_same(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        after_first = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.home), after_first)                    # also: no second backup
        self.assertEqual(report_row(out, 'Rook')[6], '0 / 6 / 0')
        self.assertEqual(report_row(out, 'Total')[6], '0 / 8 / 0')
        self.assertIn('skipped (exists) 2', report_row(out, 'Rook')[8])
        self.assertIn('there was nothing to write', out)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)       # and a dry run sees the same
        self.assertEqual(report_row(out, 'Total')[6], '0 / 8 / 0')
        self.assertEqual(tree(self.home), after_first)

    def test_existing_different_file_is_never_overwritten(self):
        rook_dir = self.conv_dir(self.home, 'rook')
        mine = os.path.join(rook_dir, SID1 + '.jsonl')
        memory = os.path.join(rook_dir, 'memory', 'MEMORY.md')
        write(mine, b'{"type":"user","cwd":"/my/own/work"}\n')
        write(memory, b'my own memory\n')
        for extra, want in (((), '4 / 0 / 2'), (('--execute',), '4 / 0 / 2'), (('--execute',), '0 / 4 / 2')):
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, *extra)
            self.assertEqual(code, 0, err)
            self.assertEqual(read(mine), b'{"type":"user","cwd":"/my/own/work"}\n')
            self.assertEqual(read(memory), b'my own memory\n')
            self.assertEqual(report_row(out, 'Rook')[6], want)
            self.assertIn('left alone', out)
            self.assertIn(self.hl + '/.claude/projects/' + imp.enc_path(self.rook) + '/' + SID1 + '.jsonl', out)
        # the files next to it were still written
        sub = os.path.join(rook_dir, SID1, 'subagents', 'agent-a1.jsonl')
        level2 = read(sub)
        self.assertIn(b'"cwd":"' + self.rook.encode('utf-8') + b'"', level2)
        # a run with another level would write other bytes: what is here stays, and is reported as different
        after = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--level', '3')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.home), after)
        self.assertEqual(read(sub), level2)
        self.assertEqual(report_row(out, 'Rook')[6], '0 / 1 / 5')     # only the binary tool result is the same

    def test_env_files(self):
        pathfinders = make_clone(self.home, 'pathfinders', 'https://github.com/owner/pathfinders')
        write(os.path.join(pathfinders, '.env'), b'MINE=kept\n')
        code, dry_out, dry_err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'rook', '.env')))
        report = os.path.join(self.base, 'report.md')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--report', report)
        self.assertEqual(code, 0, err)
        placed = [os.path.join(self.home, 'dev', 'rook', '.env'), os.path.join(self.home, 'dev', 'rook', 'sub', '.env.local')]
        self.assertEqual(read(placed[0]), read(self.pkg.path('env/Rook/.env')))
        self.assertEqual(read(placed[1]), read(self.pkg.path('env/Rook/sub/.env.local')))
        if os.name == 'posix':
            for p in placed:
                self.assertEqual(stat.S_IMODE(os.stat(p).st_mode), 0o600)
        # a file that is already there is not replaced
        self.assertEqual(read(os.path.join(pathfinders, '.env')), b'MINE=kept\n')
        self.assertIn('placed 2', report_row(out, 'Rook')[8])
        self.assertIn('skipped (exists) 1', report_row(out, 'magazines')[8])
        self.assertEqual(report_row(out, 'magazines')[4:6], ['yes', 'yes'])
        # the contents are never printed, in no mode and in no output
        code, out2, err2 = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--level', '3')
        everything = dry_out + dry_err + out + err + out2 + err2 + read(report).decode('utf-8')
        for secret in ENV_SECRETS + ('MINE=kept', FAKE_CREDENTIAL):
            self.assertNotIn(secret, everything)
        self.assertEqual(read(report).decode('utf-8'), out)

    def test_env_needs_the_project_folder(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'pathfinders')))
        self.assertIn('skipped (no project folder) 1', report_row(out, 'magazines')[8])
        self.assertIn('.env not placed', out)

    def test_summary_names_what_did_not_arrive(self):
        # --summary: the .env file of a project whose folder is missing here, and a conversation that is
        # already here with other content (a second move). The Synedria app shows both, by name.
        summary = os.path.join(self.base, 'summary-1.json')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--summary', summary)
        self.assertEqual(code, 0, err)
        d = json.loads(read(summary).decode('utf-8'))
        self.assertFalse(d['execute'])
        self.assertEqual(d['differentConversations'], [])
        self.assertEqual(d['envNotPlaced'], [{'project': 'magazines', 'why': 'no project folder', 'n': 1,
                                              'folder': self.hl + '/dev/pathfinders'}])
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        # The conversation went on on the other computer: the copy here is not written over.
        dest = os.path.join(self.conv_dir(self.home, 'rook'), SID1 + '.jsonl')
        before = read(dest)
        rel = 'projects/C---works-Rook/' + SID1 + '.jsonl'
        data = read(self.pkg.path(rel)) + J(line_user(SID1)) + b'\n'
        write(self.pkg.path(rel), data)
        e = self.pkg.entry(rel)
        e['bytes'], e['sha256'] = len(data), sha(data)
        self.pkg.save()
        summary2 = os.path.join(self.base, 'summary-2.json')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--summary', summary2)
        self.assertEqual(code, 0, err)
        d = json.loads(read(summary2).decode('utf-8'))
        self.assertTrue(d['execute'])
        self.assertEqual(d['differentConversations'], [SID1])
        self.assertEqual(read(dest), before)
        # never written over, never the text of a .env file
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--summary', summary2)
        self.assertNotEqual(code, 0)
        for secret in ENV_SECRETS:
            self.assertNotIn(secret, read(summary).decode('utf-8') + read(summary2).decode('utf-8'))

    def test_summary_names_other_files_with_other_content(self):
        # A second move after more work: memory and .env changed on the other computer, this one keeps its own.
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        for rel, data in (('projects/C---works-Rook/memory/MEMORY.md', b'- newer notes\n'), ('env/Rook/.env', b'API_KEY=NEW_FAKE\n')):
            write(self.pkg.path(rel), data)
            e = self.pkg.entry(rel)
            e['bytes'], e['sha256'] = len(data), sha(data)
        self.pkg.save()
        summary = os.path.join(self.base, 'summary-3.json')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--summary', summary)
        self.assertEqual(code, 0, err)
        d = json.loads(read(summary).decode('utf-8'))
        self.assertEqual(d['differentConversations'], [])
        self.assertEqual(d['differentFiles'], [{'project': 'Rook', 'path': 'memory/MEMORY.md'}])
        self.assertEqual(d['envDifferent'], [{'project': 'Rook', 'path': '.env'}])       # sub/.env.local is the same
        self.assertNotIn('NEW_FAKE', out + read(summary).decode('utf-8'))
        self.assertNotIn(b'NEW_FAKE', read(os.path.join(self.home, 'dev', 'rook', '.env')))

    def test_no_env(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--no-env')
        self.assertEqual(code, 0, err)
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'rook', '.env')))
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'rook', 'sub')))
        self.assertIn('--no-env', out)

    def backups(self, home=None):
        folder = os.path.join(home or self.home, 'synedria-backups')
        return sorted(os.listdir(folder)) if os.path.isdir(folder) else []

    def test_backup_is_made_before_the_first_change_and_without_credentials(self):
        before = tree(os.path.join(self.home, '.claude'))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        names = self.backups()
        self.assertEqual(len(names), 1)
        self.assertRegex(names[0], r'^claude-\d{8}-\d{6}$')
        backup = tree(os.path.join(self.home, 'synedria-backups', names[0]))
        want = dict((k, v) for k, v in before.items() if not k.endswith('.credentials.json'))
        # exactly the state before the first change: nothing of the import is in it
        self.assertEqual(backup, want)
        self.assertIn('settings.json', backup)
        self.assertIn('projects/-Users-existing/old.jsonl', backup)
        self.assertEqual([k for k in backup if 'credentials' in k], [])
        # the original is still there and was not touched
        self.assertEqual(read(os.path.join(self.home, '.claude', '.credentials.json')).decode('ascii'),
                         '{"fake":"' + FAKE_CREDENTIAL + '"}')
        self.assertIn(names[0], out)

    def test_backup_projects_and_none(self):
        home = make_home(self.base, 'home-p')
        code, out, err = run_cli(self.pkg.dir, '--home', home, '--execute', '--backup', 'projects')
        self.assertEqual(code, 0, err)
        names = self.backups(home)
        self.assertEqual(len(names), 1)
        self.assertEqual(tree(os.path.join(home, 'synedria-backups', names[0])),
                         {'projects/': 'dir', 'projects/-Users-existing/': 'dir',
                          'projects/-Users-existing/old.jsonl': (40, sha(b'{"type":"user","cwd":"/Users/existing"}\n'))})
        home = make_home(self.base, 'home-n')
        code, out, err = run_cli(self.pkg.dir, '--home', home, '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.backups(home), [])
        self.assertTrue(os.path.isfile(os.path.join(self.conv_dir(home, 'rook'), SID1 + '.jsonl')))

    def test_no_claude_folder_yet_is_not_an_error(self):
        home = make_home(self.base, 'home-new', claude=False)
        code, out, err = run_cli(self.pkg.dir, '--home', home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.backups(home), [])
        self.assertTrue(os.path.isfile(os.path.join(self.conv_dir(home, 'rook'), SID1 + '.jsonl')))

    def test_failed_backup_stops_everything(self):
        def boom(home, mode, now=None):
            raise imp.BackupError('disk is full (test)')
        self.patch('make_backup', boom)
        before = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 4)
        self.assertIn('Nothing was changed', err)
        self.assertEqual(tree(self.home), before)

    def test_backup_fails_when_its_folder_cannot_be_made(self):
        write(os.path.join(self.home, 'synedria-backups'), b'a file where the folder must be\n')
        before = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 4)
        self.assertEqual(tree(self.home), before)

    def test_backup_does_not_follow_symlinks(self):
        outside = os.path.join(self.base, 'outside')
        write(os.path.join(outside, 'big.txt'), b'outside the .claude folder\n')
        link = os.path.join(self.home, '.claude', 'linked')
        try:
            os.symlink(outside, link, target_is_directory=True)
        except (OSError, NotImplementedError, AttributeError):
            self.skipTest('this system does not let the test make a symbolic link')
        dest, counts = imp.make_backup(self.home, 'all')
        copied = os.path.join(dest, 'linked')
        self.assertTrue(os.path.islink(copied) or not os.path.lexists(copied))
        for base, dirs, files in os.walk(dest):
            self.assertNotIn('big.txt', files)
        self.assertEqual(counts['secrets_left_out'], 1)

    def test_only(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--only', 'ROOK')
        self.assertEqual(code, 0, err)
        self.assertTrue(os.path.isdir(self.conv_dir(self.home, 'rook')))
        self.assertFalse(os.path.exists(self.conv_dir(self.home, 'pathfinders')))
        self.assertFalse(os.path.exists(self.conv_dir(self.home, 'notes')))
        self.assertIn('left out by --only: magazines, notes', out)
        # the name on this computer works too, and several names
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--only', 'pathfinders', 'notes')
        self.assertEqual(code, 0, err)
        self.assertTrue(os.path.isdir(self.conv_dir(self.home, 'pathfinders')))
        self.assertTrue(os.path.isdir(self.conv_dir(self.home, 'notes')))

    def test_map_gives_another_folder_name(self):
        make_clone(self.home, 'Rook2', 'https://github.com/owner/rook.git')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--map', 'rook=Rook2', 'magazines=mk')
        self.assertEqual(code, 0, err)
        folder = self.conv_dir(self.home, 'Rook2')
        got = json.loads(read(os.path.join(folder, SID1 + '.jsonl')).split(b'\n')[1].decode('utf-8'))
        self.assertEqual(got['cwd'], self.hl + '/dev/Rook2')
        self.assertFalse(os.path.exists(self.conv_dir(self.home, 'rook')))
        self.assertTrue(os.path.isfile(os.path.join(self.home, 'dev', 'Rook2', '.env')))
        self.assertTrue(os.path.isdir(self.conv_dir(self.home, 'mk')))
        self.assertEqual(report_row(out, 'Rook')[0], 'Rook -> Rook2')

    def test_dev_root(self):
        code_dir = os.path.join(self.base, 'code')
        write(os.path.join(code_dir, 'rook', '.git', 'config'), (GIT_CONFIG % 'https://github.com/owner/other.git').encode('ascii'))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--dev-root', code_dir, '--execute')
        self.assertEqual(code, 0, err)
        new_cwd = self.logical(code_dir) + '/rook'
        folder = os.path.join(self.home, '.claude', 'projects', imp.enc_path(new_cwd))
        got = json.loads(read(os.path.join(folder, SID1 + '.jsonl')).split(b'\n')[1].decode('utf-8'))
        self.assertEqual(got['cwd'], new_cwd)
        # that folder is a checkout of another repository: said in the report, and its .env is not placed
        self.assertFalse(os.path.exists(os.path.join(code_dir, 'rook', '.env')))
        self.assertEqual(report_row(out, 'Rook')[4:6], ['yes', 'no'])
        self.assertIn('another git origin', out)
        self.assertIn('skipped (other git origin) 2', report_row(out, 'Rook')[8])

    def test_folder_that_is_not_a_git_checkout(self):
        os.makedirs(os.path.join(self.home, 'dev', 'notes'))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertEqual(report_row(out, 'notes')[4:6], ['folder, not git', '-'])

    def test_bad_arguments(self):
        before = tree(self.home)
        for argv in ((self.pkg.dir, '--home', self.home, '--map', 'Rook'),
                     (self.pkg.dir, '--home', self.home, '--map', 'Rook=a/b'),
                     (self.pkg.dir, '--home', self.home, '--map', 'Rook=..'),
                     (self.pkg.dir, '--home', self.home, '--map', 'nothing=x'),
                     (self.pkg.dir, '--home', self.home, '--only', 'nothing'),
                     (self.pkg.dir, '--home', self.home, '--level', '4'),
                     (self.pkg.dir, '--home', self.home, '--backup', 'some'),
                     (self.pkg.dir, '--home', self.home, '--test-desktop', 'nothing'),
                     (self.pkg.dir, '--home', self.home, '--only', 'notes', '--test-desktop', 'rook'),
                     (self.pkg.dir, '--home', self.home, '--unknown-option'),
                     (os.path.join(self.base, 'no-such-package'), '--home', self.home),
                     ('--home', self.home)):
            code, out, err = run_cli(*(argv + ('--execute',)))
            self.assertEqual(code, 1, argv)
            self.assertIn('ERROR', err)
            self.assertEqual(out, '')
        self.assertEqual(tree(self.home), before)

    def test_report_file(self):
        report = os.path.join(self.base, 'out', 'r.md')
        os.makedirs(os.path.dirname(report))
        before = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--report', report)
        self.assertEqual(code, 0, err)
        data = read(report)
        self.assertEqual(data.decode('utf-8'), out)
        self.assertNotIn(b'\r', data)
        self.assertTrue(data.startswith(b'# Synedria import report'))
        self.assertEqual(tree(self.home), before)

    def test_as_a_command(self):
        before = tree(self.home)
        proc = subprocess.run([sys.executable, '-I', SCRIPT, self.pkg.dir, '--home', self.home],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn(b'# Synedria import report', proc.stdout)
        self.assertIn(b'DRY RUN', proc.stdout)
        self.assertEqual(tree(self.home), before)
        proc = subprocess.run([sys.executable, '-I', SCRIPT, self.pkg.dir, '--home', self.home, '--level', '7'],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(proc.returncode, 1)
        proc = subprocess.run([sys.executable, '-I', SCRIPT, '--help'], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.assertEqual(proc.returncode, 0)
        self.assertIn(b'--test-desktop', proc.stdout)

    def test_the_script_is_ascii_and_has_no_password_option(self):
        data = read(SCRIPT)
        self.assertEqual([b for b in data if b > 127], [])
        self.assertNotIn(b'\r', data)
        self.assertNotIn(b'getpass', data)
        self.assertNotIn(b"'-p", data)
        self.assertNotIn(b'--password', data)


class Archive(TempCase):
    """The .7z path, with a stand-in for 7-Zip (no archive is made, 7-Zip is not needed)."""

    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.file = os.path.join(self.base, 'stand-in-for-an-archive.bin')
        write(self.file, b'not a real archive\n')
        self.seen = []

    def fake_extract(self, tool, archive, out_dir):
        self.seen.append((tool, archive, out_dir, stat.S_IMODE(os.stat(out_dir).st_mode)))
        for name in os.listdir(self.pkg.dir):
            src = os.path.join(self.pkg.dir, name)
            if os.path.isdir(src):
                shutil.copytree(src, os.path.join(out_dir, name))
            else:
                shutil.copy2(src, os.path.join(out_dir, name))
        return 0

    def test_extractor_missing(self):
        self.patch('find_extractor', lambda: None)
        before = tree(self.home)
        code, out, err = run_cli(self.file, '--home', self.home, '--execute')
        self.assertEqual(code, 3)
        self.assertIn('brew install sevenzip', err)
        self.assertEqual(out, '')
        self.assertEqual(tree(self.home), before)

    def test_find_extractor_order(self):
        seen = []

        def which(name):
            seen.append(name)
            return '/fake/bin/' + name if name == '7z' else None
        self.patch('shutil', type('S', (), {'which': staticmethod(which)}))
        self.assertEqual(imp.find_extractor(), '/fake/bin/7z')
        self.assertEqual(seen, ['7zz', '7z'])

    def test_extract_then_import_and_remove_the_temp_folder(self):
        self.patch('find_extractor', lambda: 'fake-7zz')
        self.patch('run_extractor', self.fake_extract)
        before = tree(self.home)
        code, out, err = run_cli(self.file, '--home', self.home)
        self.assertEqual(code, 0, err)
        self.assertEqual(report_row(out, 'Total')[6], '8 / 0 / 0')
        tool, archive, out_dir, mode = self.seen[0]
        self.assertEqual((tool, archive), ('fake-7zz', self.file))
        self.assertFalse(os.path.exists(out_dir))                 # removed at the end
        if os.name == 'posix':
            self.assertEqual(mode, 0o700)
        self.assertEqual(tree(self.home), before)
        code, out, err = run_cli(self.file, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertFalse(os.path.exists(self.seen[1][2]))
        self.assertTrue(os.path.isfile(os.path.join(self.conv_dir(self.home, 'rook'), SID1 + '.jsonl')))

    def test_keep_temp(self):
        self.patch('find_extractor', lambda: 'fake-7zz')
        self.patch('run_extractor', self.fake_extract)
        code, out, err = run_cli(self.file, '--home', self.home, '--keep-temp')
        self.assertEqual(code, 0, err)
        out_dir = self.seen[0][2]
        try:
            self.assertTrue(os.path.isfile(os.path.join(out_dir, 'manifest.json')))
            self.assertIn(out_dir, err)
        finally:
            if os.path.basename(out_dir).startswith('synedria-import-'):
                shutil.rmtree(out_dir, ignore_errors=True)

    def test_failed_extraction_and_bad_content_remove_the_temp_folder(self):
        self.patch('find_extractor', lambda: 'fake-7zz')

        def fail(tool, archive, out_dir):
            self.seen.append(out_dir)
            return 2
        self.patch('run_extractor', fail)
        before = tree(self.home)
        code, out, err = run_cli(self.file, '--home', self.home, '--execute')
        self.assertEqual(code, 2)
        self.assertFalse(os.path.exists(self.seen[0]))
        self.assertEqual(tree(self.home), before)

    def test_command_line_of_the_extractor_has_no_password(self):
        calls = []

        class FakeSubprocess(object):
            DEVNULL = subprocess.DEVNULL

            @staticmethod
            def call(cmd, **kwargs):
                calls.append((list(cmd), kwargs))
                return 0
        self.patch('subprocess', FakeSubprocess)
        self.patch('_stdin_tty_fd', lambda: None)     # never the terminal that runs the tests
        out_dir = os.path.join(self.base, 'x')
        self.assertEqual(imp.run_extractor('7zz', self.file, out_dir), 0)
        cmd, kwargs = calls[0]
        self.assertEqual(cmd, ['7zz', 'x', '-o' + out_dir, os.path.abspath(self.file)])
        self.assertEqual([a for a in cmd if a.lower().startswith('-p')], [])
        self.assertNotIn('input', kwargs)
        self.assertNotIn('stdin', kwargs)


class Desktop(TempCase):
    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.hl = self.logical(self.home)
        self.rook = self.hl + '/dev/rook'

    def dirs(self, folder):
        return sorted(k for k, v in tree(folder).items() if v == 'dir')

    def test_one_project_only(self):
        desk = make_desktop(self.base)
        org = os.path.join(desk, 'mac-account', 'mac-org')
        write(os.path.join(org, 'scheduled-tasks.json'), b'{}')
        dirs_before = self.dirs(desk)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', '--execute')
        self.assertEqual(code, 0, err)
        # the two records of Rook, with their own file names; not the record of magazines
        self.assertEqual(sorted(os.listdir(org)),
                         ['local_' + SID1 + '.json', 'local_' + SID2 + '.json', 'scheduled-tasks.json'])
        self.assertEqual(self.dirs(desk), dirs_before)                     # no account or org folder was made
        data = read(os.path.join(org, 'local_' + SID1 + '.json'))
        self.assertNotIn(b'\n', data)                                      # one line
        got = json.loads(data.decode('utf-8'))
        self.assertEqual(data, J(got))                                     # compact, raw UTF-8
        want = desktop_record(SID1, ROOK)
        r = self.rook
        want.update({"cwd": r, "originCwd": r, "bridgeSessionIds": [], "gitAnchorsFolderRealpath": r,
                     "folderPlace": {"cwd": r, "realPath": r, "origin": {"cwd": r, "realPath": r}},
                     "shellFolders": [r, r + "/src"],
                     "gitAnchors": [{"gitRoot": r, "commonDir": r + "/.git", "gitDir": r + "/.git"}],
                     "sessionPermissionUpdates": [],
                     "worktreePath": r + "/.claude/worktrees/fix-1", "rewindEdges": [{"cwd": r}]})
        self.assertEqual(got, want)       # text (sideSessionNotes), ids, title, spawnSeed: as they were
        self.assertEqual(got['title'], GREEK_HELLO)
        got2 = json.loads(read(os.path.join(org, 'local_' + SID2 + '.json')).decode('utf-8'))
        self.assertEqual(got2['cwd'], r + '/.claude/worktrees/fix-1')
        self.assertEqual(got2['bridgeSessionIds'], [])
        self.assertIn('new: 2, same: 0, different (left alone): 0', out)
        self.assertIn('of the other projects: 1', out)
        # a second run writes nothing and says "same"
        after = tree(desk)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', 'ROOK', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(desk), after)
        self.assertIn('new: 0, same: 2, different (left alone): 0', out)

    def test_dry_run_writes_no_record(self):
        desk = make_desktop(self.base)
        before, home_before = tree(desk), tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop')
        self.assertEqual(code, 0, err)
        self.assertEqual((tree(desk), tree(self.home)), (before, home_before))
        self.assertIn('Records would be new: 2', out)

    def test_name_is_compared_without_case_against_both_names(self):
        for name in ('PATHFINDERS', 'Magazines'):
            desk = make_desktop(self.base, name='desk-' + name)
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', name,
                                     '--execute', '--backup', 'none')
            self.assertEqual(code, 0, err)
            self.assertEqual(os.listdir(os.path.join(desk, 'mac-account', 'mac-org')), ['local_' + SID3 + '.json'])

    def test_existing_record_is_never_overwritten(self):
        desk = make_desktop(self.base)
        mine = os.path.join(desk, 'mac-account', 'mac-org', 'local_' + SID1 + '.json')
        write(mine, b'{"sessionId":"mine"}')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(read(mine), b'{"sessionId":"mine"}')
        self.assertIn('new: 1, same: 0, different (left alone): 1', out)

    def test_stops_when_no_org_folder_exists(self):
        for pairs in ((), None):
            desk = os.path.join(self.base, 'desk-%s' % (pairs is None))
            os.makedirs(desk)
            if pairs is None:
                os.makedirs(os.path.join(desk, 'account-with-no-org'))
            before = tree(desk)
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop',
                                     '--execute', '--backup', 'none')
            self.assertEqual(code, 0, err)
            self.assertEqual(tree(desk), before)
            self.assertIn('STOPPED, no record was written: no <account>/<org> folder was found', out)
            self.assertIn(desk, out)
        # the conversations were imported all the same
        self.assertTrue(os.path.isfile(os.path.join(self.conv_dir(self.home, 'rook'), SID1 + '.jsonl')))

    def test_stops_when_two_org_folders_exist(self):
        for pairs in ((('acc-1', 'org-1'), ('acc-1', 'org-2')), (('acc-1', 'org-1'), ('acc-2', 'org-1'))):
            desk = make_desktop(self.base, pairs, name='desk-' + pairs[1][0] + pairs[1][1])
            before = tree(desk)
            code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop',
                                     '--execute', '--backup', 'none')
            self.assertEqual(code, 0, err)
            self.assertEqual(tree(desk), before)
            self.assertIn('more than one <account>/<org> folder', out)
            for account, org in pairs:                     # a clear list of what was found
                self.assertIn('Found: `' + os.path.join(desk, account, org) + '`', out)

    def test_searches_the_two_places_under_the_home(self):
        support = os.path.join(self.home, 'Library', 'Application Support')
        org = os.path.join(support, 'Claude-Data', 'claude_abc', 'claude-code-sessions', 'acc', 'org')
        os.makedirs(org)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--test-desktop', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(sorted(os.listdir(org)), ['local_' + SID1 + '.json', 'local_' + SID2 + '.json'])
        self.assertIn(os.path.join(support, 'Claude', 'claude-code-sessions'), out)
        # a second place with an org folder: now there are two, so it stops
        os.makedirs(os.path.join(support, 'Claude', 'claude-code-sessions', 'acc', 'org'))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--test-desktop', '--execute', '--backup', 'none')
        self.assertIn('more than one <account>/<org> folder', out)
        self.assertEqual(os.listdir(os.path.join(support, 'Claude', 'claude-code-sessions', 'acc', 'org')), [])

    def test_desktop_dir_may_be_the_parent_folder(self):
        parent = os.path.join(self.base, 'ClaudeData')
        org = os.path.join(parent, 'claude-code-sessions', 'acc', 'org')
        os.makedirs(org)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', parent, '--test-desktop',
                                 '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(len(os.listdir(org)), 2)

    def test_refuses_while_the_claude_app_runs(self):
        imp.claude_app_running = lambda: True
        desk = make_desktop(self.base)
        before = tree(desk)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(desk), before)
        self.assertIn('the Claude app is running; quit Claude', out)
        # in a dry run it only says so
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop')
        self.assertIn('quit it before the run with --execute', out)
        self.assertEqual(tree(desk), before)

    def test_without_the_option_no_record_is_written(self):
        support = os.path.join(self.home, 'Library', 'Application Support', 'Claude', 'claude-code-sessions', 'acc', 'org')
        os.makedirs(support)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(os.listdir(support), [])

    def test_convert_record(self):
        m = std_mapper()
        data, changed = imp.convert_desktop_record(J(desktop_record(SID1, ROOK)) + b'\n', m)
        self.assertTrue(data.endswith(b'}\n'))
        got = json.loads(data.decode('utf-8'))
        self.assertEqual(got['bridgeSessionIds'], [])
        self.assertEqual(got['sideSessionNotes'], desktop_record(SID1, ROOK)['sideSessionNotes'])
        self.assertEqual(changed, 15)
        # a record without bridgeSessionIds does not get one
        data, changed = imp.convert_desktop_record(b'{"cwd":"C:\\\\_works\\\\Rooking"}', m)
        self.assertEqual((data, changed), (b'{"cwd":"C:\\\\_works\\\\Rooking"}', 0))
        with self.assertRaises(ValueError):
            imp.convert_desktop_record(b'{"cwd":', m)

    def test_macos_check_is_scoped_to_the_user_who_runs_the_import(self):
        """On a shared Mac (a server) the Claude of another user must neither block nor be confused with ours."""
        calls = []

        class Result(object):
            returncode = 0

        class FakeSubprocess(object):
            DEVNULL = subprocess.DEVNULL
            PIPE = subprocess.PIPE

            @staticmethod
            def run(cmd, **kwargs):
                calls.append(list(cmd))
                return Result()
        self.patch('subprocess', FakeSubprocess)
        with mock.patch.object(os, 'getuid', create=True, return_value=501):
            self.assertTrue(self._running(platform='darwin'))
        with mock.patch.object(os, 'getuid', create=True, return_value=502):
            self.assertTrue(self._running(platform='darwin'))
        self.assertEqual(calls, [['pgrep', '-u', '501', '-x', 'Claude'], ['pgrep', '-u', '502', '-x', 'Claude']])
        # an explicit user id (the owner of the home) wins over the user who runs the script, also for root
        del calls[:]
        with mock.patch.object(os, 'getuid', create=True, return_value=0):
            self.assertTrue(self._running(platform='darwin', uid=503))
            self.assertTrue(self._running(platform='darwin'))
        self.assertEqual(calls, [['pgrep', '-u', '503', '-x', 'Claude'], ['pgrep', '-u', '0', '-x', 'Claude']])

    def test_the_user_id_is_the_owner_of_the_home_that_is_imported_into(self):
        """Run as root (sudo) into the home of another user: the app of THAT user decides."""
        home = os.path.join(self.base, 'home-of-another-user')
        os.makedirs(home)

        class FakeStat(object):
            st_uid = 502
        with mock.patch.object(os, 'getuid', create=True, return_value=0):
            with mock.patch.object(imp.os, 'stat', return_value=FakeStat()) as stat_call:
                self.assertEqual(imp.home_owner_uid(home), 502)
                stat_call.assert_called_once_with(home)
            # the home cannot be looked at (not made yet in a dry run): the user who runs the script
            self.assertEqual(imp.home_owner_uid(os.path.join(home, 'not-there')), 0)
            self.assertEqual(imp.home_owner_uid(''), 0)
            self.assertEqual(imp.home_owner_uid(None), 0)
        # a real folder of this test belongs to this user
        if hasattr(os, 'getuid'):
            self.assertEqual(imp.home_owner_uid(home), os.stat(home).st_uid)
        else:
            self.assertIsNone(imp.home_owner_uid(home))

    def test_check_app_passes_the_owner_of_the_home(self):
        seen = []

        def fake_check(platform=None, uid=None):
            seen.append(uid)
            return True

        class Namespace(object):
            def __init__(self, **kw):
                self.__dict__.update(kw)
        imp.claude_app_running = fake_check              # setUp/tearDown put the original back
        self.patch('home_owner_uid', lambda home: 502)
        run = Namespace(desk=Namespace(stop=''), execute=True, layout=Namespace(home='/x'), app_running=False)
        imp.check_app(run)
        self.assertEqual(seen, [502])
        self.assertTrue(run.app_running)
        self.assertEqual(run.desk.stop, imp.APP_RUNNING)
        # a stand-in that takes no argument (the other tests use one) still works
        imp.claude_app_running = lambda: False
        run = Namespace(desk=Namespace(stop=''), execute=True, layout=Namespace(home='/x'), app_running=True)
        imp.check_app(run)
        self.assertFalse(run.app_running)
        self.assertEqual(run.desk.stop, '')

    def test_check_of_the_running_app_on_each_system(self):
        """macOS: pgrep -u <this user> -x Claude. Windows: tasklist, image name claude.exe. Other systems: not checked."""
        calls = []
        answers = {}

        class Result(object):
            def __init__(self, code, out):
                self.returncode, self.stdout = code, out

        class FakeSubprocess(object):
            DEVNULL = subprocess.DEVNULL
            PIPE = subprocess.PIPE

            @staticmethod
            def run(cmd, **kwargs):
                calls.append(list(cmd))
                answer = answers.get(cmd[0])
                if isinstance(answer, Exception):
                    raise answer
                return answer
        self.patch('subprocess', FakeSubprocess)
        check = self._running
        answers['pgrep'] = Result(0, None)
        with mock.patch.object(os, 'getuid', create=True, return_value=501):     # no getuid on Windows
            self.assertTrue(check(platform='darwin'))
            self.assertEqual(calls[-1], ['pgrep', '-u', '501', '-x', 'Claude'])
            answers['pgrep'] = Result(1, None)
            self.assertFalse(check(platform='darwin'))
        answers['tasklist'] = Result(0, b'"Claude.exe","4242","Console","1","200,000 K"\r\n')
        self.assertTrue(check(platform='win32'))
        self.assertEqual(calls[-1], ['tasklist', '/FI', 'IMAGENAME eq claude.exe', '/FO', 'CSV', '/NH'])
        answers['tasklist'] = Result(0, b'INFO: No tasks are running which match the specified criteria.\r\n')
        self.assertFalse(check(platform='win32'))
        # a check that fails on Windows counts as "running": records are not written
        answers['tasklist'] = Result(1, b'')
        self.assertTrue(check(platform='win32'))
        answers['tasklist'] = OSError('no tasklist (test)')
        self.assertTrue(check(platform='win32'))
        n = len(calls)
        self.assertFalse(check(platform='linux'))
        self.assertEqual(len(calls), n)                    # nothing was run


# ---------------------------------------------------------------------------
# Defects found by the review of the first version (each test fails without its fix)
# ---------------------------------------------------------------------------

BENTO = WIN_ROOT + '\\Bento'
UNC = '\\\\nas\\share\\proj'
MELETI = '\u039c\u03b5\u03bb\u03ad\u03c4\u03b7'       # one Greek word
EMOJI = '\U0001F600'                                  # outside the BMP: two UTF-16 units
FAKE_SIGNATURE = 'FAKE_SIGNATURE_abc123=='
FAKE_ACCOUNT = 'FAKE_ACCOUNT_DATA_QQQ_777'


def wide_mapper():
    rows = std_rows() + [{'from': BENTO, 'to': MAC_ROOT + '/bento'}, {'from': UNC, 'to': '/Volumes/share/proj'}]
    return imp.PathMapper(rows, 'windows', 'posix')


class TextThatStartsWithAPath(unittest.TestCase):
    """A value that only STARTS with a mapped path is text, not one path."""

    def setUp(self):
        self.m = wide_mapper()
        self.rook = MAC_ROOT + '/rook'
        self.bento = MAC_ROOT + '/bento'
        r, b = self.rook, self.bento
        self.cases = [
            (ROOK + '\\docs\\PLAN.md updated; next ' + BENTO + '\\src\\a.py and D:\\x\\y',
             r + '/docs/PLAN.md updated; next ' + b + '/src/a.py and D:\\x\\y'),
            (ROOK + '\\docs\\PLAN.md read it and compare with ' + BENTO + '\\docs\\PLAN.md and D:\\other\\x.md',
             r + '/docs/PLAN.md read it and compare with ' + b + '/docs/PLAN.md and D:\\other\\x.md'),
            ('C:/_works/Rook/a.py and /c/_works/Rook/b.py', r + '/a.py and ' + r + '/b.py'),
            (ROOK + '\\docs\\x.md read this and fix the regex \\d+ in D:\\other\\y.txt',
             r + '/docs/x.md read this and fix the regex \\d+ in D:\\other\\y.txt'),
            (ROOK + '\\a.py and ' + MAGAZINES + '\\b.py', r + '/a.py and ' + MAC_ROOT + '/pathfinders/b.py'),
            (ROOK + '\\a.py and ' + ROOK + '\\b.py', r + '/a.py and ' + r + '/b.py'),
            # no second drive, but a space stands next to a separator: words, not a folder name
            (ROOK + '\\a.py fix the regex \\d+ please', r + '/a.py fix the regex \\d+ please'),
            (ROOK + '\\a.py,' + BENTO + '\\b.py', r + '/a.py,' + b + '/b.py'),
        ]

    def test_such_a_value_is_not_one_path(self):
        for src, _want in self.cases:
            self.assertIsNone(self.m.map_path_value(src), src)

    def test_level_3_maps_it_as_text(self):
        for src, want in self.cases:
            self.assertEqual(self.m.map_any(src), want, src)
            self.assertEqual(self.m.map_text(src)[0], want, src)

    def test_one_path_with_spaces_is_still_one_path(self):
        src = ROOK + '\\' + GREEK_DIR + '\\' + MELETI + ' 1\\a b.txt'
        want = self.rook + '/' + GREEK_DIR + '/' + MELETI + ' 1/a b.txt'
        self.assertEqual(self.m.map_path_value(src), want)
        self.assertEqual(self.m.map_any(src), want)
        self.assertEqual(self.m.map_path_value(ROOK), self.rook)
        self.assertEqual(self.m.map_path_value('/c/_works/Rook/my docs/a b.txt'), self.rook + '/my docs/a b.txt')
        self.assertEqual(self.m.map_path_value(UNC + '\\my docs\\a'), '/Volumes/share/proj/my docs/a')
        # the fields that are known to hold one path do not go through this check
        self.assertEqual(self.m.map_whole(ROOK + '\\x \\y'), self.rook + '/x /y')

    def test_level_3_in_a_line(self):
        stats = imp.LineStats()
        for src, want in self.cases:
            line = {"type": "user", "message": {"role": "user", "content": src}, "lastPrompt": src,
                    "cwd": ROOK, "sessionId": SID1}
            out = imp.rewrite_raw_line(J(line) + b'\n', self.m, 3, stats)
            got = json.loads(out.decode('utf-8'))
            self.assertEqual(got['message']['content'], want)
            self.assertEqual(got['lastPrompt'], want)
            self.assertEqual(got['cwd'], self.rook)

    def test_structural_fields_are_whole_paths_at_every_level(self):
        # a cwd that the check for "one path" would refuse is still a cwd
        odd = ROOK + '\\x \\y'
        for level in (1, 2, 3):
            line = {"type": "user", "cwd": odd, "relocatedCwd": odd, "note": "n", "sessionId": SID1}
            out = imp.rewrite_raw_line(J(line) + b'\n', self.m, level, imp.LineStats())
            got = json.loads(out.decode('utf-8'))
            self.assertEqual((got['cwd'], got['relocatedCwd']), (self.rook + '/x /y', self.rook + '/x /y'))

    def test_desktop_record_keeps_text_that_starts_with_a_path(self):
        rec = desktop_record(SID1, ROOK)
        rec['title'] = self.cases[3][0]
        rec['lastTurnReport'] = self.cases[0][0]
        rec['sideSessionNotes'] = [{"report": self.cases[4][0]}]
        rec['backgroundTaskSuggestions'] = [{"prompt": self.cases[1][0]}, {"prompt": self.cases[2][0]},
                                            {"prompt": self.cases[6][0]}]
        data, changed = imp.convert_desktop_record(J(rec), self.m)
        got = json.loads(data.decode('utf-8'))
        for key in ('title', 'lastTurnReport', 'sideSessionNotes', 'backgroundTaskSuggestions'):
            self.assertEqual(got[key], rec[key], key)
        self.assertEqual(got['cwd'], self.rook)
        self.assertEqual(got['shellFolders'], [self.rook, self.rook + '/src'])
        self.assertEqual(changed, 15)

    def test_desktop_record_brings_no_permission_and_no_account(self):
        rec = desktop_record(SID1, ROOK)
        rec.update({'permissionMode': 'bypassPermissions', 'sessionPermissionUpdates': [{'type': 'addRules'}],
                    'bypassChosenInApp': True, 'alwaysAllowedReasons': ['x'], 'emailAddress': 'a@example.invalid',
                    'remoteMcpServersConfig': [{'name': 'x'}], 'enabledMcpTools': {'a:b': True},
                    'connectorKeyHolders': {'a': 1}, 'sshConfig': {'h': 1}, 'chromePermissionMode': 'x',
                    'someNewPermissionThing': 1, 'ownerEmail': 'a@example.invalid'})
        got = json.loads(imp.convert_desktop_record(J(rec), self.m)[0].decode('utf-8'))
        self.assertEqual((got['permissionMode'], got['sessionPermissionUpdates']), ('default', []))
        for name in imp.DESKTOP_DROP_FIELDS + ('someNewPermissionThing', 'ownerEmail'):
            self.assertNotIn(name, got)
        self.assertEqual(got['title'], rec['title'])

    def test_desktop_record_known_path_fields_are_mapped_by_name(self):
        odd = ROOK + '\\x \\y'
        rec = {"sessionId": "local_x", "cwd": odd, "originCwd": odd, "worktreePath": odd,
               "folderPlace": {"cwd": odd, "origin": {"realPath": odd}}, "shellFolders": [odd],
               "gitAnchors": [{"gitRoot": odd}], "sessionPermissionUpdates": [{"directories": [odd]}],
               "publishedArtifacts": [{"sourcePath": odd}], "rewindEdges": [{"cwd": odd}],
               "someText": odd, "other": ROOK + '\\' + GREEK_DIR + '\\a b.txt'}
        data, changed = imp.convert_desktop_record(J(rec), self.m)
        got = json.loads(data.decode('utf-8'))
        new = self.rook + '/x /y'
        self.assertEqual(got, {"sessionId": "local_x", "cwd": new, "originCwd": new, "worktreePath": new,
                               "folderPlace": {"cwd": new, "origin": {"realPath": new}}, "shellFolders": [new],
                               "gitAnchors": [{"gitRoot": new}], "sessionPermissionUpdates": [],
                               "publishedArtifacts": [{"sourcePath": new}], "rewindEdges": [{"cwd": new}],
                               "someText": odd, "other": self.rook + '/' + GREEK_DIR + '/a b.txt'})
        self.assertEqual(changed, 11)


class PathTokens(unittest.TestCase):
    """Level 3: where the path token ends inside text."""

    def setUp(self):
        self.m = wide_mapper()
        self.rook = MAC_ROOT + '/rook'
        self.bento = MAC_ROOT + '/bento'

    def check(self, src, want, count=None):
        text, n = self.m.map_text(src)
        self.assertEqual(text, want)
        if count is not None:
            self.assertEqual(n, count)
        self.assertEqual(self.m.map_any(src), want)

    def test_lists_of_paths_without_spaces(self):
        r, b = self.rook, self.bento
        self.check('PATH=' + ROOK + '\\bin;' + BENTO + '\\bin;C:\\Windows\\System32',
                   'PATH=' + r + '/bin;' + b + '/bin;C:\\Windows\\System32', 2)
        self.check(ROOK + '\\a.py,' + BENTO + '\\b.py', r + '/a.py,' + b + '/b.py', 2)
        self.check('--add-dir=' + ROOK + ',D:\\other\\x', '--add-dir=' + r + ',D:\\other\\x', 1)
        self.check(ROOK + '\\a.py:' + BENTO + '\\b.py', r + '/a.py:' + b + '/b.py', 2)
        self.check('C:/_works/Rook/a.py,C:/_works/Bento/b.py;/c/_works/Rook/c.py',
                   r + '/a.py,' + b + '/b.py;' + r + '/c.py', 3)
        # JSON inside text: the same list with doubled backslashes
        self.check('"PATH=C:\\\\_works\\\\Rook\\\\bin;C:\\\\_works\\\\Bento\\\\bin;C:\\\\Windows\\\\System32"',
                   '"PATH=' + r + '/bin;' + b + '/bin;C:\\\\Windows\\\\System32"', 2)

    def test_lists_in_a_line_at_level_3(self):
        src = 'PATH=' + ROOK + '\\bin;' + BENTO + '\\bin;C:\\Windows\\System32'
        line = {"type": "user", "message": {"role": "user", "content": 'set ' + src}, "cwd": ROOK}
        out = imp.rewrite_raw_line(J(line) + b'\n', self.m, 3, imp.LineStats())
        self.assertEqual(json.loads(out.decode('utf-8'))['message']['content'],
                         'set PATH=' + self.rook + '/bin;' + self.bento + '/bin;C:\\Windows\\System32')

    def test_controls_that_were_right_before(self):
        r, b = self.rook, self.bento
        self.check('diff ' + ROOK + '\\a.py ' + BENTO + '\\b.py', 'diff ' + r + '/a.py ' + b + '/b.py', 2)
        self.check(ROOK + '\\a.py:12:5: error', r + '/a.py:12:5: error', 1)
        self.check('see ' + ROOK + '\\a\\b.txt, then D:\\x', 'see ' + r + '/a/b.txt, then D:\\x', 1)

    def test_quoted_path_runs_to_the_closing_quote(self):
        r = self.rook
        for q in ('"', "'", '`'):
            self.check('cd ' + q + ROOK + '\\' + MELETI + ' 1\\src' + q + ' && dir sub\\x',
                       'cd ' + q + r + '/' + MELETI + ' 1/src' + q + ' && dir sub\\x', 1)
        # JSON inside text, a folder name with a space
        inner = json.dumps({"path": ROOK + '\\my docs\\a b.json', "n": "x\ny"})
        text, n = self.m.map_text(inner)
        self.assertEqual(json.loads(text), {"path": r + '/my docs/a b.json', "n": "x\ny"})
        # and JSON inside JSON inside text
        text, n = self.m.map_text(json.dumps(inner))
        self.assertEqual(json.loads(json.loads(text)), {"path": r + '/my docs/a b.json', "n": "x\ny"})
        # a list of paths between quotes
        self.check('"' + ROOK + '\\a b;' + BENTO + '\\c d\\e" x\\y',
                   '"' + r + '/a b;' + self.bento + '/c d/e" x\\y', 2)
        self.check('"' + ROOK + '\\a b;D:\\x y\\z;' + BENTO + '\\c d\\e";' + ROOK + '\\f g\\h',
                   '"' + r + '/a b;D:\\x y\\z;' + self.bento + '/c d/e";' + r + '/f g\\h', 3)

    def test_quote_that_does_not_close_falls_back_to_the_first_space(self):
        r = self.rook
        self.check('see "' + ROOK + '\\a b\\c', 'see "' + r + '/a b\\c', 1)
        self.check('see "' + ROOK + '\\a b\\c\nnext "line"', 'see "' + r + '/a b\\c\nnext "line"', 1)
        # words between the quotes (a space next to a separator): not one path
        self.check('echo "' + ROOK + '\\a.py has \\t in it"', 'echo "' + r + '/a.py has \\t in it"', 1)

    def test_glob_characters_stay_in_a_backslash_path(self):
        r = self.rook
        self.check(ROOK + '\\**\\*.py', r + '/**/*.py', 1)
        self.check('dir ' + ROOK + '\\src\\file?.py /b', 'dir ' + r + '/src/file?.py /b', 1)
        self.check('ls C:/_works/Rook/src/*.py', 'ls ' + r + '/src/*.py', 1)

    def test_unc_root_written_with_single_backslashes(self):
        self.check('x ' + UNC + '\\a\\b y', 'x /Volumes/share/proj/a/b y', 1)
        self.assertEqual(self.m.map_text(UNC + '\\a\\b'), ('/Volumes/share/proj/a/b', 1))
        self.check('at ' + UNC + '.', 'at /Volumes/share/proj.', 1)
        # the same in JSON inside text
        text, n = self.m.map_text(json.dumps('x ' + UNC + '\\a\\b y\nz'))
        self.assertEqual(json.loads(text), 'x /Volumes/share/proj/a/b y\nz')

    def test_json_inside_json_inside_text(self):
        inner = ROOK + '\\a.py\nsecond line ' + ROOK + '\\b\\c.py\tend'
        want = self.rook + '/a.py\nsecond line ' + self.rook + '/b/c.py\tend'
        once = json.dumps(inner)
        twice = json.dumps(once)
        text, n = self.m.map_text(once)
        self.assertEqual((json.loads(text), n), (want, 2))
        text, n = self.m.map_text(twice)
        self.assertEqual((json.loads(json.loads(text)), n), (want, 2))
        self.assertEqual(self.m.map_text('C:\\\\\\\\_works\\\\\\\\Rook\\\\\\\\a.py\\\\nsecond line')[0],
                         self.rook + '/a.py\\\\nsecond line')

    def test_long_path_prefix_and_file_url(self):
        r = self.rook
        self.check('\\\\?\\' + ROOK + '\\long', r + '/long', 1)
        self.check('open \\\\?\\' + ROOK + '\\long\\a.txt now', 'open ' + r + '/long/a.txt now', 1)
        text, n = self.m.map_text(json.dumps('\\\\?\\' + ROOK + '\\long'))
        self.assertEqual(json.loads(text), r + '/long')
        self.check('file:///C:/_works/Rook/a.html', 'file://' + r + '/a.html', 1)
        self.check('see FILE:///c:/_works/rook/a.html#top', 'see FILE://' + r + '/a.html#top', 1)
        self.check(ROOK + '\\a;\\\\?\\' + BENTO + '\\b\\c', r + '/a;' + self.bento + '/b/c', 2)
        self.check(ROOK + '\\a,file:///C:/_works/Bento/b.html', r + '/a,file://' + self.bento + '/b.html', 2)
        # another drive keeps its prefix and its backslashes
        self.check(ROOK + '\\a;\\\\?\\D:\\x\\y', r + '/a;\\\\?\\D:\\x\\y', 1)
        # a Windows target keeps the long-path prefix
        m = imp.PathMapper([{'from': ROOK, 'to': 'D:\\work\\rook'}], 'windows', 'windows')
        self.assertEqual(m.map_text('\\\\?\\' + ROOK + '\\long')[0], '\\\\?\\D:\\work\\rook\\long')

    def test_root_of_one_part(self):
        m = imp.PathMapper([{'from': 'X:', 'to': '/Volumes/x'}], 'windows', 'posix')
        self.assertEqual(m.map_text('see X:\\a\\b.txt now')[0], 'see /Volumes/x/a/b.txt now')
        self.assertEqual(m.map_text('{"p":"X:\\\\a\\\\b.txt\\n"}')[0], '{"p":"/Volumes/x/a/b.txt\\n"}')
        self.assertEqual(m.map_text('see X:/a/b.txt now')[0], 'see /Volumes/x/a/b.txt now')

    def test_posix_source_list_of_paths(self):
        m = imp.PathMapper([{'from': '/Users/a/dev/x', 'to': '/home/b/dev/x'},
                            {'from': '/Users/a/dev/y', 'to': '/home/b/dev/y'}], 'posix', 'posix')
        self.assertEqual(m.map_text('PATH=/Users/a/dev/x/bin:/Users/a/dev/y/bin:/usr/bin'),
                         ('PATH=/home/b/dev/x/bin:/home/b/dev/y/bin:/usr/bin', 2))
        self.assertIsNone(m.map_path_value('/Users/a/dev/x/a.py and /Users/a/dev/y/b.py'))
        self.assertEqual(m.map_any('/Users/a/dev/x/a.py and /Users/a/dev/y/b.py'),
                         '/home/b/dev/x/a.py and /home/b/dev/y/b.py')


class SignedThinking(unittest.TestCase):
    def setUp(self):
        self.m = std_mapper()
        self.rook = MAC_ROOT + '/rook'

    def line(self):
        return {"type": "assistant", "message": {"role": "assistant", "content": [
            {"type": "thinking", "thinking": 'The file is in ' + ROOK + '\\a.py.', "signature": FAKE_SIGNATURE},
            {"type": "redacted_thinking", "data": ROOK + '\\opaque'},
            {"type": "text", "text": 'It is in ' + ROOK + '\\a.py.'},
            {"type": "tool_use", "id": "toolu_1", "name": "Read", "input": {"file_path": ROOK + '\\a.py'}}]},
            "uuid": "a1", "cwd": ROOK, "sessionId": SID1}

    def test_level_3_does_not_change_a_signed_thinking_block(self):
        src = self.line()
        stats = imp.LineStats()
        out = imp.rewrite_raw_line(J(src) + b'\n', self.m, 3, stats)
        got = json.loads(out.decode('utf-8'))
        content = got['message']['content']
        self.assertEqual(content[0], src['message']['content'][0])
        self.assertEqual(content[1], src['message']['content'][1])
        # the bytes of the two blocks are the bytes of the original line
        self.assertIn(J(src['message']['content'][0]) + b',' + J(src['message']['content'][1]), out)
        # everything around them is changed as level 3 promises
        self.assertEqual(content[2]['text'], 'It is in ' + self.rook + '/a.py.')
        self.assertEqual(content[3]['input']['file_path'], self.rook + '/a.py')
        self.assertEqual(got['cwd'], self.rook)
        self.assertEqual((stats.changed, stats.raw), (1, 0))

    def test_any_block_with_a_signature_is_left_alone(self):
        block = {"kind": "future-block", "text": 'see ' + ROOK + '\\a.py', "signature": FAKE_SIGNATURE,
                 "inner": {"path": ROOK + '\\b.py'}}
        src = {"type": "assistant", "message": {"content": [block]}, "note": 'see ' + ROOK + '\\a.py', "cwd": ROOK}
        out = imp.rewrite_raw_line(J(src) + b'\n', self.m, 3, imp.LineStats())
        got = json.loads(out.decode('utf-8'))
        self.assertEqual(got['message']['content'], [block])
        self.assertEqual(got['note'], 'see ' + self.rook + '/a.py')

    def test_only_the_thinking_differs_from_the_old_level_3_result(self):
        # levels 1 and 2 never touched the block; they still give the same bytes
        for level in (1, 2):
            src = self.line()
            want = self.line()
            want['cwd'] = self.rook
            self.assertEqual(imp.rewrite_raw_line(J(src) + b'\n', self.m, level, imp.LineStats()), J(want) + b'\n')


class ReviewFixesInARun(TempCase):
    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.hl = self.logical(self.home)
        self.rook = self.hl + '/dev/rook'

    def replace_file(self, rel, data):
        write(self.pkg.path(rel), data)
        entry = self.pkg.entry(rel)
        entry['bytes'] = len(data)
        entry['sha256'] = sha(data)
        self.pkg.save()

    # -- level 3 says what it does with thinking blocks ---------------------------

    def test_level_3_warning_names_the_thinking_blocks(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--level', '3')
        self.assertEqual(code, 0, err)
        self.assertIn('Signed thinking blocks are left as they are', out)

    # -- Desktop record with half of a surrogate pair ------------------------------

    def test_desktop_record_with_a_lone_surrogate_escape(self):
        raw = b'{"sessionId":"local_x","cwd":"C:\\\\_works\\\\Rook","title":"ok \\ud83d","bridgeSessionIds":["a"]}'
        self.assertEqual(json.loads(raw.decode('ascii'))['title'], 'ok \ud83d')
        data, changed = imp.convert_desktop_record(raw, std_mapper())
        self.assertEqual(data, b'{"sessionId":"local_x","cwd":"' + (MAC_ROOT + '/rook').encode('ascii')
                         + b'","title":"ok \\ud83d","bridgeSessionIds":[]}')
        self.assertEqual(changed, 1)
        self.assertEqual(json.loads(data.decode('utf-8'))['title'], 'ok \ud83d')
        # a whole pair is written as the character, as before
        data, changed = imp.convert_desktop_record(b'{"title":"ok \\ud83d\\ude00","cwd":"C:\\\\_works\\\\Rook"}\n', std_mapper())
        self.assertEqual(data, ('{"title":"ok ' + EMOJI + '","cwd":"' + MAC_ROOT + '/rook"}\n').encode('utf-8'))

    def test_desktop_record_with_a_lone_surrogate_is_imported(self):
        rel = 'desktop/win-account/win-org/local_' + SID1 + '.json'
        rec = desktop_record(SID1, ROOK)
        rec['title'] = 'MARK'
        raw = J(rec).replace(b'"MARK"', b'"cut in the middle \\ud83d"')
        self.replace_file(rel, raw)
        desk = make_desktop(self.base)
        org = os.path.join(desk, 'mac-account', 'mac-org')
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop')
        self.assertEqual(code, 0, err)
        self.assertIn('Records would be new: 2, same: 0, different (left alone): 0, not valid JSON: 0', out)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', '--execute')
        self.assertEqual(code, 0, err)
        self.assertIn('Records new: 2, same: 0, different (left alone): 0, not valid JSON: 0', out)
        data = read(os.path.join(org, 'local_' + SID1 + '.json'))
        self.assertIn(b'"title":"cut in the middle \\ud83d"', data)
        got = json.loads(data.decode('utf-8'))
        self.assertEqual(got['title'], 'cut in the middle \ud83d')
        self.assertEqual(got['cwd'], self.rook)
        # a second run finds the same bytes
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', desk, '--test-desktop', '--execute')
        self.assertIn('Records new: 0, same: 2', out)

    # -- backup: no copy of ~/.claude.json ------------------------------------------

    def test_backup_leaves_out_every_copy_of_claude_json(self):
        claude = os.path.join(self.home, '.claude')
        secret = ('{"oauthAccount":"' + FAKE_ACCOUNT + '"}').encode('ascii')
        write(os.path.join(claude, 'backups', '.claude.json.backup.1700000000000'), secret)
        write(os.path.join(claude, 'backups', '.Claude.JSON.backup.2'), secret)
        write(os.path.join(claude, '.claude.json'), secret)
        write(os.path.join(claude, 'backups', 'notes.json'), b'{"kept":true}\n')
        write(os.path.join(claude, 'claude.json.txt'), b'not that file\n')
        before = tree(claude)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        names = os.listdir(os.path.join(self.home, 'synedria-backups'))
        self.assertEqual(len(names), 1)
        backup_dir = os.path.join(self.home, 'synedria-backups', names[0])
        backup = tree(backup_dir)
        want = dict((k, v) for k, v in before.items()
                    if not k.endswith('.credentials.json') and '.claude.json' not in k.lower())
        self.assertEqual(backup, want)
        self.assertIn('backups/notes.json', backup)
        self.assertIn('claude.json.txt', backup)
        for base, dirs, files in os.walk(backup_dir):
            for name in files:
                self.assertNotIn(FAKE_ACCOUNT.encode('ascii'), read(os.path.join(base, name)))
        # the originals are still there, untouched
        self.assertEqual(read(os.path.join(claude, '.claude.json')), secret)
        self.assertEqual(read(os.path.join(claude, 'backups', '.claude.json.backup.1700000000000')), secret)
        self.assertIn('left out, never opened: 4 files named .credentials.json or .claude.json*', out)
        self.assertNotIn(FAKE_ACCOUNT, out + err)

    def test_secret_names(self):
        for name in ('.credentials.json', '.CREDENTIALS.JSON', '.claude.json', '.claude.json.backup',
                     '.claude.json.backup.1700000000000', '.Claude.json.tmp.123'):
            self.assertTrue(imp.is_secret_name(name), name)
        for name in ('claude.json', 'settings.json', 'credentials.json', '.claude', 'x.claude.json', 'a.jsonl'):
            self.assertFalse(imp.is_secret_name(name), name)
        dest, counts = imp.make_backup(self.home, 'all')
        self.assertEqual(counts['secrets_left_out'], 1)

    # -- two projects must not go to one folder --------------------------------------

    def test_map_that_sends_two_projects_to_one_folder_is_refused(self):
        make_clone(self.home, 'pathfinders', 'https://github.com/owner/pathfinders')
        before = tree(self.home)
        for extra in (('--map', 'magazines=rook'), ('--map', 'magazines=ROOK'), ('--map', 'notes=Pathfinders'),
                      ('--map', 'magazines=rook', '--only', 'notes'), ('--map', 'Rook=x', 'notes=X')):
            for mode in ((), ('--execute',)):
                code, out, err = run_cli(self.pkg.dir, '--home', self.home, *(extra + mode))
                self.assertEqual(code, 1, extra)
                self.assertEqual(out, '')
                self.assertIn('would both go to the folder', err)
                self.assertIn('--map', err)
                self.assertEqual(tree(self.home), before)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--map', 'magazines=rook', '--execute')
        self.assertIn('"Rook" and "magazines"', err)
        self.assertIn(self.rook, err)
        # the .env of magazines did not land in the checkout of rook
        self.assertFalse(os.path.exists(os.path.join(self.home, 'dev', 'rook', '.env')))
        # a swap is not a clash
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--map', 'Rook=pathfinders', 'magazines=rook')
        self.assertEqual(code, 0, err)

    def test_manifest_with_two_equal_target_names_is_refused(self):
        self.pkg.manifest['projects'][2]['targetName'] = 'Rook'
        self.pkg.save()
        before = tree(self.home)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 1)
        self.assertIn('"Rook" and "notes"', err)
        self.assertEqual(tree(self.home), before)
        # the receiver can give one of them another name
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--map', 'notes=notes2')
        self.assertEqual(code, 0, err)


class FolderNameOutsideTheBmp(unittest.TestCase):
    """Claude Code and the exporter count UTF-16 units: one emoji gives two dashes."""

    MANIFEST = {
        "source": {"os": "windows", "pathStyle": "windows", "home": WIN_HOME, "projectsRoot": WIN_PROJECTS, "root": WIN_ROOT},
        "target": {"os": "macos", "pathStyle": "posix", "user": "dorothea", "home": MAC_HOME, "root": MAC_ROOT},
        "pathMap": [],
    }

    def plan(self, projects):
        manifest = dict(self.MANIFEST, projects=projects)
        layout = imp.resolve_layout(manifest, None, None, real_home=MAC_HOME)
        return imp.build_plan(manifest, layout)

    def test_rule(self):
        self.assertEqual(imp.enc_path('/Users/d/dev/rook/' + EMOJI + 'x'), '-Users-d-dev-rook---x')
        self.assertEqual(imp.enc_path('C:\\_works\\Rook\\' + EMOJI + 'x'), 'C---works-Rook---x')
        self.assertEqual(imp.enc_path(EMOJI + EMOJI), '----')
        # inside the BMP: one dash per character, as before (Greek, CJK, the last BMP character)
        self.assertEqual(imp.enc_path('/x/\u0391\u4e2d\uffff'), '-x----')
        self.assertEqual(imp.enc_path('aZ09'), 'aZ09')
        # a digit or letter that is not ASCII is not kept
        self.assertEqual(imp.enc_path('a\u0663\u00e9b'), 'a--b')

    def test_history_folder_of_a_cwd_with_such_a_character(self):
        cwd = ROOK + '\\' + EMOJI + 'x'
        plan = self.plan([{"name": "Rook", "path": ROOK, "targetName": "rook",
                           "historyFolders": [{"name": "C---works-Rook---x", "cwd": cwd, "sessions": 1}]}])
        hf = plan.projects[0].folders[0]
        self.assertEqual(hf.target_cwd, MAC_ROOT + '/rook/' + EMOJI + 'x')
        # the name the exporter wrote as targetName and the folder Claude Code opens for that cwd
        self.assertEqual(hf.new_name, '-Users-dorothea-dev-rook---x')
        self.assertEqual(plan.mapper.map_whole(WIN_PROJECTS + '\\C---works-Rook---x\\a.jsonl'),
                         MAC_HOME + '/.claude/projects/-Users-dorothea-dev-rook---x/a.jsonl')

    def test_project_path_with_such_a_character_and_a_folder_with_no_cwd(self):
        path = WIN_ROOT + '\\' + EMOJI + 'p'
        plan = self.plan([{"name": "p", "path": path, "targetName": "p2",
                           "historyFolders": [{"name": "C---works---p-docs", "cwd": "", "sessions": 1}]}])
        hf = plan.projects[0].folders[0]
        self.assertTrue(hf.guessed)
        self.assertEqual(hf.new_name, '-Users-dorothea-dev-p2-docs')


# ---------------------------------------------------------------------------
# Phase M2: Desktop records of all projects, the Mac -> Windows direction,
# and the small fixes of the review of 22-23 Nov
# ---------------------------------------------------------------------------

class DesktopAll(TempCase):
    """--desktop all|NAME[,NAME...], Windows -> Mac package (the Package above)."""

    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)
        self.hl = self.logical(self.home)
        self.desk = make_desktop(self.base)
        self.org = os.path.join(self.desk, 'mac-account', 'mac-org')
        write(os.path.join(self.org, 'scheduled-tasks.json'), b'{"tasks":[]}')
        write(os.path.join(self.org, '.credentials.json'), ('{"fake":"' + FAKE_CREDENTIAL + '"}').encode('ascii'))

    def cli(self, *extra):
        return run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', self.desk, *extra)

    def records(self):
        return sorted(n for n in os.listdir(self.org) if n.startswith('local_'))

    def backups(self):
        folder = os.path.join(self.home, 'synedria-backups')
        return [os.path.join(folder, n) for n in sorted(os.listdir(folder))] if os.path.isdir(folder) else []

    def test_all_projects(self):
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.records(), ['local_' + SID1 + '.json', 'local_' + SID2 + '.json', 'local_' + SID3 + '.json'])
        got = json.loads(read(os.path.join(self.org, 'local_' + SID3 + '.json')).decode('utf-8'))
        self.assertEqual(got['cwd'], self.hl + '/dev/pathfinders')
        self.assertEqual(got['bridgeSessionIds'], [])
        got = json.loads(read(os.path.join(self.org, 'local_' + SID1 + '.json')).decode('utf-8'))
        self.assertEqual(got['shellFolders'], [self.hl + '/dev/rook', self.hl + '/dev/rook/src'])
        self.assertIn('## Claude Desktop records (all projects)', out)
        self.assertIn('- Projects: Rook (2), magazines (1), notes (0) (3 records in the package)', out)
        self.assertIn('Records new: 3, same: 0, different (left alone): 0, not valid JSON: 0', out)
        self.assertIn('  - Rook: new 2, same 0, different 0', out)
        self.assertIn('  - magazines: new 1, same 0, different 0', out)
        self.assertNotIn('of the other projects', out)
        # the org folder was copied before the first record, without secrets
        backups = self.backups()
        self.assertEqual(len(backups), 1)
        copy = os.path.join(backups[0], 'desktop', 'mac-account', 'mac-org')
        self.assertEqual(tree(copy), {'scheduled-tasks.json': (12, sha(b'{"tasks":[]}'))})
        self.assertIn('Backup of the Desktop folder, made before the first record: `' + copy + '` (1 files)', out)
        self.assertIn('settings.json', tree(backups[0]))                  # .claude went into the same folder
        self.assertNotIn(FAKE_CREDENTIAL, out + err)
        # a second run writes nothing, makes no backup and says "same"
        before = tree(self.desk)
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.desk), before)
        self.assertEqual(len(self.backups()), 1)
        self.assertIn('Records new: 0, same: 3, different (left alone): 0', out)
        self.assertIn('Backup of the Desktop folder: not made, no record is new', out)

    def test_dry_run_writes_nothing(self):
        before, home_before = tree(self.desk), tree(self.home)
        code, out, err = self.cli('--desktop', 'all')
        self.assertEqual(code, 0, err)
        self.assertEqual((tree(self.desk), tree(self.home)), (before, home_before))
        self.assertIn('Records would be new: 3', out)
        self.assertNotIn('Backup of the Desktop folder', out)

    def test_two_projects_by_name(self):
        code, out, err = self.cli('--desktop', 'rook, MAGAZINES', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(len(self.records()), 3)
        self.assertIn('## Claude Desktop records (chosen projects)', out)
        self.assertIn('- Projects: Rook (2), magazines (1) (3 records in the package)', out)
        self.assertIn('Backup of the Desktop folder: not made (--backup none)', out)
        self.assertEqual(self.backups(), [])

    def test_one_name_and_the_same_project_twice(self):
        code, out, err = self.cli('--desktop', 'pathfinders', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.records(), ['local_' + SID3 + '.json'])
        self.assertIn('- Project: magazines (1 records in the package)', out)
        self.assertIn('of the other projects: 2, not imported', out)
        code, out, err = self.cli('--desktop', 'Rook,rook', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertIn('- Project: Rook (2 records in the package)', out)
        self.assertEqual(len(self.records()), 3)

    def test_all_follows_only(self):
        code, out, err = self.cli('--desktop', 'all', '--only', 'Rook', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.records(), ['local_' + SID1 + '.json', 'local_' + SID2 + '.json'])
        self.assertIn('of the other projects: 1, not imported', out)

    def test_record_of_no_project_is_not_imported(self):
        self.pkg.add('desktop/win-account/win-org/local_ghost.json', J(desktop_record(SID5, NOTES)), 'desktop', 'ghost')
        self.pkg.manifest = self.pkg._manifest()
        self.pkg.save()
        code, out, err = self.cli('--desktop', 'all', '--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertNotIn('local_ghost.json', self.records())
        self.assertIn('of no project of the manifest: 1', out)

    def test_bad_arguments(self):
        before, home_before = tree(self.desk), tree(self.home)
        for args in (('--desktop', 'all', '--test-desktop'), ('--desktop', 'Rook', '--test-desktop', 'Rook'),
                     ('--desktop', 'Rook,'), ('--desktop', ''), ('--desktop', ' , '), ('--desktop', 'nosuch'),
                     ('--desktop', 'Rook,nosuch'), ('--desktop', 'magazines', '--only', 'Rook')):
            for mode in ((), ('--execute',)):
                code, out, err = self.cli(*(args + mode))
                self.assertEqual(code, 1, args)
                self.assertEqual(out, '')
                self.assertIn('ERROR', err)
                self.assertEqual((tree(self.desk), tree(self.home)), (before, home_before))

    def test_refuses_while_the_claude_app_runs(self):
        imp.claude_app_running = lambda: True
        before = tree(self.desk)
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.desk), before)
        self.assertIn('STOPPED, no record was written: the Claude app is running; quit Claude', out)
        for folder in self.backups():                                    # no copy of the org folder
            self.assertFalse(os.path.exists(os.path.join(folder, 'desktop')))
        code, out, err = self.cli('--desktop', 'all')
        self.assertIn('quit it before the run with --execute', out)

    def test_stops_when_there_is_not_exactly_one_org_folder(self):
        os.makedirs(os.path.join(self.desk, 'mac-account', 'other-org'))
        before = tree(self.desk)
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.desk), before)
        self.assertIn('more than one <account>/<org> folder', out)
        self.assertIn('Found: `' + self.org + '`', out)
        self.assertIn('Found: `' + os.path.join(self.desk, 'mac-account', 'other-org') + '`', out)
        empty = os.path.join(self.base, 'empty-desk')
        os.makedirs(empty)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--desktop-dir', empty, '--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(os.listdir(empty), [])
        self.assertIn('no <account>/<org> folder was found', out)

    def test_existing_record_is_never_overwritten(self):
        mine = os.path.join(self.org, 'local_' + SID3 + '.json')
        write(mine, b'{"sessionId":"mine"}')
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(read(mine), b'{"sessionId":"mine"}')
        self.assertIn('Records new: 2, same: 0, different (left alone): 1', out)
        self.assertIn('  - magazines: new 0, same 0, different 1', out)
        # the backup holds the record as it was before
        copy = os.path.join(self.backups()[0], 'desktop', 'mac-account', 'mac-org', 'local_' + SID3 + '.json')
        self.assertEqual(read(copy), b'{"sessionId":"mine"}')

    def test_failed_backup_of_the_org_folder_stops_before_any_write(self):
        def boom(org, backup_dir):
            raise imp.BackupError('disk is full (test)')
        self.patch('backup_desktop_org', boom)
        before = tree(self.desk)
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 4)
        self.assertIn('disk is full (test)', err)
        self.assertEqual(tree(self.desk), before)
        self.assertFalse(os.path.exists(self.conv_dir(self.home, 'rook')))

    def test_backup_of_the_org_folder_when_there_is_no_claude_folder(self):
        home = make_home(self.base, 'home-new', claude=False)
        code, out, err = run_cli(self.pkg.dir, '--home', home, '--desktop-dir', self.desk, '--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        names = os.listdir(os.path.join(home, 'synedria-backups'))
        self.assertEqual(len(names), 1)
        self.assertEqual(sorted(tree(os.path.join(home, 'synedria-backups', names[0]))),
                         ['desktop/', 'desktop/mac-account/', 'desktop/mac-account/mac-org/',
                          'desktop/mac-account/mac-org/scheduled-tasks.json'])
        self.assertIn('Backup: not made, there is no .claude folder yet', out)

    def test_test_desktop_works_as_before(self):
        code, out, err = self.cli('--test-desktop', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(self.records(), ['local_' + SID1 + '.json', 'local_' + SID2 + '.json'])
        self.assertIn('## Claude Desktop records (test on one project)', out)
        self.assertIn('- Project: Rook (2 records in the package)', out)
        self.assertIn('of the other projects: 1, not imported (test of one project only)', out)
        self.assertIn('Backup of the Desktop folder, made before the first record', out)

    def test_help_names_both_options_and_both_directions(self):
        # argparse wraps the lines at the width of the window, and also after a hyphen ("Claude-" /
        # "Data"): a wide fixed width keeps every name in one piece, whatever the window.
        with mock.patch.dict(os.environ, {'COLUMNS': '2000'}):
            code, out, err = run_cli('--help')
        self.assertEqual(code, 0)
        flat = ' '.join(out.split())
        self.assertIn('--desktop all|NAME[,NAME...]', flat)
        self.assertIn('--test-desktop', flat)
        self.assertIn('It works both ways', flat)
        self.assertIn('Mac -> Windows', flat)
        self.assertIn('%LOCALAPPDATA%\\Claude-Data\\claude_*', flat)
        self.assertIn('BOTH directions', imp.__doc__)


# --- fake Mac computer as the SOURCE, Windows as the TARGET ----------------------
MAC_PROJECTS = MAC_HOME + '/.claude/projects'
MROOK = MAC_ROOT + '/rook'
MPERI = MAC_ROOT + '/pathfinders'
MWT = MROOK + '/.claude/worktrees/fix-1'
PC_HOME = 'C:\\Users\\workplace'
PC_ROOT = 'C:\\_works'


def wl(path):
    """A folder of this test as the importer writes it for a Windows target: with backslashes."""
    return path if os.sep == '\\' else path.replace('/', '\\')


def mac_transcript(sid):
    lines = [
        {"type": "user", "message": {"role": "user", "content": "open " + MROOK + "/src/main.py"},
         "uuid": "u1", "cwd": MROOK, "sessionId": sid},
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
        {"type": "file-history-delta", "trackingPath": "callback.js", "backup": {"realParentDir": "src/lib", "name": "b2"}},
        {"type": "relocated", "relocatedCwd": MROOK, "cwd": MROOK, "sessionId": sid},
    ]
    return b'\n'.join(J(x) for x in lines) + b'\n'


def mac_record(sid, cwd):
    return {"sessionId": "local_" + sid, "cliSessionId": sid, "title": GREEK_HELLO, "cwd": cwd, "originCwd": cwd,
            "bridgeSessionIds": ["bridge-1"], "gitAnchorsFolderRealpath": cwd,
            "folderPlace": {"cwd": cwd, "realPath": cwd, "origin": {"cwd": cwd, "realPath": cwd}},
            "shellFolders": [cwd, cwd + "/src"],
            "gitAnchors": [{"gitRoot": cwd, "commonDir": cwd + "/.git", "gitDir": cwd + "/.git"}],
            "sessionPermissionUpdates": [{"directories": [cwd + "/docs", "/Volumes/other"]}],
            "worktreePath": cwd + "/.claude/worktrees/fix-1", "rewindEdges": [{"cwd": cwd}],
            "sideSessionNotes": [{"report": "Worked in " + cwd + "/src and it was fine.\nSecond line."}],
            "spawnSeed": {"platform": "darwin", "shell": "zsh"}}


class MacPackage(Package):
    """A package made on a Mac for a Windows computer, built by hand from the same contract."""

    def _fill(self):
        r = 'projects/-Users-dorothea-dev-rook/'
        self.add(r + SID1 + '.jsonl', mac_transcript(SID1), 'transcript', 'rook')
        self.add(r + 'memory/MEMORY.md', ('- project at ' + MROOK + '\n').encode('utf-8'), 'memory', 'rook')
        self.add('projects/-Users-dorothea-dev-rook--claude-worktrees-fix-1/' + SID2 + '.jsonl',
                 J({"type": "user", "cwd": MWT, "sessionId": SID2}) + b'\n', 'transcript', 'rook')
        self.add('projects/-Users-dorothea-dev-pathfinders/' + SID3 + '.jsonl',
                 J({"type": "user", "cwd": MPERI, "sessionId": SID3}) + b'\n', 'transcript', 'pathfinders')
        d = 'desktop/mac-account/mac-org/'
        self.add(d + 'local_' + SID1 + '.json', J(mac_record(SID1, MROOK)), 'desktop', 'rook')
        self.add(d + 'local_' + SID2 + '.json', J(mac_record(SID2, MWT)), 'desktop', 'rook')
        self.add(d + 'local_' + SID3 + '.json', J(mac_record(SID3, MPERI)), 'desktop', 'pathfinders')
        self.add('env/rook/.env', ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'), 'env', 'rook')

    def _manifest(self):
        def hf(name, cwd, target_cwd, worktree):
            size = sum(e['bytes'] for e in self.entries if e['path'].startswith('projects/' + name + '/'))
            return {"name": name, "cwd": cwd, "targetCwd": target_cwd, "targetName": imp.enc_path(target_cwd),
                    "worktree": worktree, "sessions": 1, "bytes": size}
        projects = [
            {"name": "rook", "path": MROOK, "git": True, "origin": "https://github.com/OWNER/rook.git", "dirty": 0,
             "ahead": 0, "targetName": "Rook", "targetPath": PC_ROOT + "\\Rook",
             "historyFolders": [
                 hf("-Users-dorothea-dev-rook", MROOK, PC_ROOT + "\\Rook", False),
                 hf("-Users-dorothea-dev-rook--claude-worktrees-fix-1", MWT,
                    PC_ROOT + "\\Rook\\.claude\\worktrees\\fix-1", True)],
             "env": [".env"], "desktopRecords": 2},
            {"name": "pathfinders", "path": MPERI, "git": True, "origin": "https://github.com/OWNER/pathfinders.git",
             "dirty": 0, "ahead": 0, "targetName": "magazines", "targetPath": PC_ROOT + "\\magazines",
             "historyFolders": [hf("-Users-dorothea-dev-pathfinders", MPERI, PC_ROOT + "\\magazines", False)],
             "env": [], "desktopRecords": 1},
        ]
        path_map = []
        for p in projects:
            path_map.append({"from": p["path"], "to": p["targetPath"]})
            for h in p["historyFolders"]:
                path_map.append({"from": MAC_PROJECTS + "/" + h["name"],
                                 "to": PC_HOME + "\\.claude\\projects\\" + h["targetName"]})
        path_map.sort(key=lambda row: -len(row["from"]))
        return {
            "format": "synedria-migration", "version": 1,
            "createdAt": "2026-11-23T12:00:00Z", "tool": "hand-made test package (Mac -> Windows)",
            "source": {"os": "macos", "pathStyle": "posix", "computer": "tango", "user": "dorothea",
                       "home": MAC_HOME, "projectsRoot": MAC_PROJECTS, "root": MAC_ROOT},
            "target": {"os": "windows", "pathStyle": "windows", "user": "workplace", "home": PC_HOME, "root": PC_ROOT},
            "projects": projects, "pathMap": path_map, "files": self.entries,
            "totals": {"projects": 2, "historyFolders": 3, "sessions": 3, "files": len(self.entries),
                       "bytes": sum(e["bytes"] for e in self.entries), "desktopRecords": 3, "envFiles": 1},
            "warnings": [],
        }


class MacToWindowsMapping(unittest.TestCase):
    """The rules alone, with the real names of the owner's computers (no folder is read or written)."""

    def setUp(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(shutil.rmtree, base, True)
        with contextlib.redirect_stderr(io.StringIO()):
            self.manifest = MacPackage(base).manifest

    def test_mapper_posix_to_windows(self):
        m = imp.PathMapper([{'from': MROOK, 'to': PC_ROOT + '\\Rook'}], 'posix', 'windows')
        self.assertEqual(m.map_whole(MROOK), PC_ROOT + '\\Rook')
        self.assertEqual(m.map_whole(MROOK + '/src/a b/c.py'), PC_ROOT + '\\Rook\\src\\a b\\c.py')
        self.assertIsNone(m.map_whole(MROOK + 'ing'))
        self.assertIsNone(m.map_whole(MROOK.upper()))                 # a POSIX source is compared with case
        self.assertEqual(m.map_text('cat ' + MROOK + '/a.py; ls'), ('cat ' + PC_ROOT + '\\Rook\\a.py; ls', 1))

    def test_plan_with_the_real_names(self):
        layout = imp.resolve_layout(self.manifest, None, None, real_home='C:\\Users\\WORKPLACE')
        # same home without case: the root of the manifest stays
        self.assertEqual((layout.home_logical, layout.dev_root_logical, layout.rebased),
                         ('C:\\Users\\WORKPLACE', PC_ROOT, False))
        plan = imp.build_plan(self.manifest, layout)
        names = [(hf.name, hf.target_cwd, hf.new_name) for p in plan.projects for hf in p.folders]
        self.assertEqual(names, [
            ('-Users-dorothea-dev-rook', 'C:\\_works\\Rook', 'C---works-Rook'),
            ('-Users-dorothea-dev-rook--claude-worktrees-fix-1', 'C:\\_works\\Rook\\.claude\\worktrees\\fix-1',
             'C---works-Rook--claude-worktrees-fix-1'),
            ('-Users-dorothea-dev-pathfinders', 'C:\\_works\\magazines', 'C---works-magazines')])
        self.assertEqual(plan.projects[0].target_logical, 'C:\\_works\\Rook')
        self.assertEqual(plan.mapper.map_whole(MROOK + '/src/a.py'), 'C:\\_works\\Rook\\src\\a.py')
        self.assertEqual(plan.mapper.map_whole(MAC_PROJECTS + '/-Users-dorothea-dev-rook/x/history'),
                         'C:\\Users\\WORKPLACE\\.claude\\projects\\C---works-Rook\\x\\history')

    def test_layout_of_another_home(self):
        layout = imp.resolve_layout(self.manifest, None, None, real_home='C:\\Users\\other')
        self.assertEqual((layout.dev_root_logical, layout.rebased), (PC_ROOT, True))   # root outside the home stays
        manifest = dict(self.manifest, target={"pathStyle": "windows", "home": PC_HOME, "root": PC_HOME + '\\dev'})
        layout = imp.resolve_layout(manifest, None, None, real_home='C:\\Users\\other')
        self.assertEqual(layout.dev_root_logical, 'C:\\Users\\other\\dev')
        manifest = dict(self.manifest, target={"pathStyle": "windows", "home": PC_HOME, "root": 'c:\\users\\WORKPLACE\\dev'})
        layout = imp.resolve_layout(manifest, None, None, real_home='C:\\Users\\other')
        self.assertEqual(layout.dev_root_logical, 'C:\\Users\\other\\dev')

    def test_desktop_places_on_windows(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(shutil.rmtree, base, True)
        local, roaming, home = os.path.join(base, 'L'), os.path.join(base, 'R'), os.path.join(base, 'H')
        a = os.path.join(local, 'Claude-Data', 'claude_1', 'claude-code-sessions')
        b = os.path.join(local, 'Packages', 'Claude_x1', 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions')
        os.makedirs(a)
        os.makedirs(b)
        self.assertEqual(imp.desktop_candidates(home, 'windows', {'LOCALAPPDATA': local, 'APPDATA': roaming}),
                         [a, b, os.path.join(roaming, 'Claude', 'claude-code-sessions')])
        # with no environment (a run with --home): the same places under the home
        self.assertEqual(imp.desktop_candidates(home, 'windows', None),
                         [os.path.join(home, 'AppData', 'Roaming', 'Claude', 'claude-code-sessions')])
        self.assertEqual(imp.desktop_candidates(home, 'posix', None)[0],
                         os.path.join(home, 'Library', 'Application Support', 'Claude', 'claude-code-sessions'))


class MacToWindows(TempCase):
    """A Mac package imported on a Windows computer (run here with a fake home and a fake project root)."""

    def setUp(self):
        TempCase.setUp(self)
        self.pkg = MacPackage(self.base)
        self.home = self.pc_home('home')

    def pc_home(self, name):
        home = os.path.join(self.base, name)
        write(os.path.join(home, '.claude', 'settings.json'), b'{"theme":"dark"}\n')
        make_clone(home, 'Rook', 'git@github.com:Owner/rook.git')
        return home

    def cli(self, *extra, **kw):
        home = kw.get('home', self.home)
        return run_cli(self.pkg.dir, '--home', home, '--dev-root', os.path.join(home, 'dev'), *extra)

    def rook(self, home=None):
        return wl(os.path.join(home or self.home, 'dev')) + '\\Rook'

    def conv(self, logical):
        return os.path.join(self.home, '.claude', 'projects', imp.enc_path(logical))

    def test_dry_run(self):
        before = tree(self.home)
        code, out, err = self.cli()
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.home), before)
        row = report_row(out, 'rook')
        self.assertEqual(row[0], 'rook -> Rook')
        self.assertEqual(row[1], '`' + self.rook() + '`')
        self.assertEqual(row[4:7], ['yes', 'yes', '3 / 0 / 0'])
        self.assertEqual(report_row(out, 'pathfinders')[1], '`' + wl(os.path.join(self.home, 'dev')) + '\\magazines`')
        self.assertIn('Conversations go to: `' + wl(self.home) + '\\.claude\\projects`', out)
        # paths with no mapping: only absolute values, never a relative one
        self.assertIn('- `/Volumes/other/x`: 1', out)
        self.assertIn('- `/private/tmp/claude`: 1', out)
        self.assertNotIn('callback.js', out)
        self.assertNotIn('`src', out)

    def test_execute(self):
        code, out, err = self.cli('--execute')
        self.assertEqual(code, 0, err)
        rook = self.rook()
        folder = self.conv(rook)
        self.assertTrue(os.path.basename(folder).endswith('-dev-Rook'))
        got = read(os.path.join(folder, SID1 + '.jsonl')).split(b'\n')
        src = mac_transcript(SID1).split(b'\n')
        self.assertEqual(len(got), len(src))
        user = json.loads(src[0].decode('utf-8'))
        user['cwd'] = rook
        self.assertEqual(got[0], J(user))                           # compact, backslashes as JSON escapes
        self.assertIn(b'"cwd":"' + json.dumps(rook)[1:-1].encode('utf-8') + b'"', got[0])
        a = json.loads(got[1].decode('utf-8'))
        self.assertEqual(a['cwd'], rook + '\\src')
        self.assertEqual(a['serverClassifierContext']['context'],
                         {"live_cwd": rook, "git_state": {"cwd": rook + '\\src', "root": rook}})
        self.assertEqual(a['wireIngestContext'], {"toolu_1": {"cwd": rook}})
        self.assertEqual(a['message']['content'][0]['input']['file_path'], MROOK + '/src/main.py')  # level 2: tool calls stay
        snap = json.loads(got[2].decode('utf-8'))['attachment']['snapshot']
        self.assertEqual(snap['workingDirectory'], rook)
        self.assertEqual(snap['additionalWorkingDirectories'],
                         [wl(os.path.join(self.home, 'dev')) + '\\magazines', '/Volumes/other/x'])
        self.assertEqual(snap['scratchpadDirectory'], '/private/tmp/claude/scratch')
        delta = json.loads(got[3].decode('utf-8'))
        self.assertEqual(delta['trackingPath'],
                         wl(self.home) + '\\.claude\\projects\\' + imp.enc_path(rook) + '\\' + SID1 + '\\history')
        self.assertEqual(delta['backup']['realParentDir'], rook + '\\src')
        self.assertEqual(got[4], src[4])                            # relative values: byte for byte
        self.assertEqual(json.loads(got[5].decode('utf-8'))['relocatedCwd'], rook)
        # worktree and the renamed project
        wt = rook + '\\.claude\\worktrees\\fix-1'
        self.assertTrue(os.path.basename(self.conv(wt)).endswith('-dev-Rook--claude-worktrees-fix-1'))
        self.assertEqual(json.loads(read(os.path.join(self.conv(wt), SID2 + '.jsonl')).decode('utf-8'))['cwd'], wt)
        self.assertIn('`' + wt + '`', out)                          # worktree folder that is not here
        peri = wl(os.path.join(self.home, 'dev')) + '\\magazines'
        self.assertEqual(json.loads(read(os.path.join(self.conv(peri), SID3 + '.jsonl')).decode('utf-8'))['cwd'], peri)
        self.assertEqual(read(os.path.join(folder, 'memory', 'MEMORY.md')), ('- project at ' + MROOK + '\n').encode('utf-8'))
        # the .env went into the Windows checkout, and was never printed
        self.assertEqual(read(os.path.join(self.home, 'dev', 'Rook', '.env')),
                         ('API_KEY=' + ENV_SECRETS[0] + '\n').encode('ascii'))
        self.assertNotIn(ENV_SECRETS[0], out + err)
        self.assertIn('Copying 4 conversation files', err)
        # a second run: nothing new, and it does not say "Copying"
        before = tree(self.home)
        code, out, err = self.cli('--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(tree(self.home), before)
        self.assertNotIn('Copying', err)
        self.assertIn('Comparing 4 conversation files: all of them are here already', err)
        self.assertEqual(report_row(out, 'Total')[6], '0 / 4 / 0')

    def test_env_is_placed_when_chmod_fails(self):
        from unittest import mock
        with mock.patch.object(os, 'chmod', side_effect=PermissionError('chmod is not allowed (test)')):
            code, out, err = self.cli('--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertTrue(os.path.isfile(os.path.join(self.home, 'dev', 'Rook', '.env')))
        self.assertIn('placed 1', report_row(out, 'rook')[8])

    def test_desktop_all_in_each_windows_place(self):
        places = (('AppData', 'Local', 'Claude-Data', 'claude_abc123', 'claude-code-sessions'),
                  ('AppData', 'Local', 'Packages', 'Claude_pzs8sxrjxfjjc', 'LocalCache', 'Roaming', 'Claude',
                   'claude-code-sessions'),
                  ('AppData', 'Roaming', 'Claude', 'claude-code-sessions'))
        for i, place in enumerate(places):
            home = self.pc_home('pc-%d' % i)
            org = os.path.join(home, *(place + ('acc', 'org')))
            os.makedirs(org)
            code, out, err = self.cli('--desktop', 'all', '--execute', home=home)
            self.assertEqual(code, 0, err)
            self.assertIn('Account and organisation folder used: `' + org + '`', out)
            self.assertEqual(sorted(os.listdir(org)),
                             ['local_' + SID1 + '.json', 'local_' + SID2 + '.json', 'local_' + SID3 + '.json'])
            rook = self.rook(home)
            got = json.loads(read(os.path.join(org, 'local_' + SID1 + '.json')).decode('utf-8'))
            want = mac_record(SID1, MROOK)
            want.update({"cwd": rook, "originCwd": rook, "bridgeSessionIds": [], "gitAnchorsFolderRealpath": rook,
                         "folderPlace": {"cwd": rook, "realPath": rook, "origin": {"cwd": rook, "realPath": rook}},
                         "shellFolders": [rook, rook + "\\src"],
                         "gitAnchors": [{"gitRoot": rook, "commonDir": rook + "\\.git", "gitDir": rook + "\\.git"}],
                         "sessionPermissionUpdates": [],
                         "worktreePath": rook + "\\.claude\\worktrees\\fix-1", "rewindEdges": [{"cwd": rook}]})
            self.assertEqual(got, want)                     # text, title, spawnSeed: as they were
            got2 = json.loads(read(os.path.join(org, 'local_' + SID2 + '.json')).decode('utf-8'))
            self.assertEqual(got2['cwd'], rook + '\\.claude\\worktrees\\fix-1')
            got3 = json.loads(read(os.path.join(org, 'local_' + SID3 + '.json')).decode('utf-8'))
            self.assertEqual(got3['cwd'], wl(os.path.join(home, 'dev')) + '\\magazines')
            self.assertIn('Records new: 3, same: 0, different (left alone): 0', out)
            backups = os.listdir(os.path.join(home, 'synedria-backups'))
            self.assertEqual(len(backups), 1)
            self.assertTrue(os.path.isdir(os.path.join(home, 'synedria-backups', backups[0], 'desktop', 'acc', 'org')))
        # two places with an org folder: it stops and lists both
        home = self.pc_home('pc-two')
        first = os.path.join(home, *(places[0] + ('acc', 'org')))
        second = os.path.join(home, *(places[2] + ('acc', 'org')))
        os.makedirs(first)
        os.makedirs(second)
        code, out, err = self.cli('--desktop', 'all', '--execute', home=home)
        self.assertEqual(code, 0, err)
        self.assertIn('more than one <account>/<org> folder', out)
        self.assertIn('Found: `' + first + '`', out)
        self.assertIn('Found: `' + second + '`', out)
        self.assertEqual((os.listdir(first), os.listdir(second)), ([], []))

    def test_refuses_while_the_claude_app_runs(self):
        imp.claude_app_running = lambda: True
        org = os.path.join(self.home, 'AppData', 'Roaming', 'Claude', 'claude-code-sessions', 'acc', 'org')
        os.makedirs(org)
        code, out, err = self.cli('--desktop', 'all', '--execute')
        self.assertEqual(code, 0, err)
        self.assertEqual(os.listdir(org), [])
        self.assertIn('the Claude app is running; quit Claude', out)
        self.assertIn('Windows: right-click the Claude icon', out)


class WindowsToMacAgain(TempCase):
    """The direction of the first version, with the fixes of this phase."""

    def setUp(self):
        TempCase.setUp(self)
        self.pkg = Package(self.base)
        self.home = make_home(self.base)

    def test_paths_with_no_mapping_lists_only_absolute_values(self):
        stats = imp.LineStats()
        for line in ({"type": "file-history-delta", "trackingPath": "callback.js", "backup": {"realParentDir": "src\\lib"}},
                     {"type": "user", "cwd": "\\\\nas\\share\\proj\\x"},
                     {"type": "user", "cwd": "/opt/tool/bin/x"},
                     {"type": "user", "cwd": "D:/work/a"}):
            imp.rewrite_raw_line(J(line) + b'\n', std_mapper(), 2, stats)
        self.assertEqual(dict(stats.unmapped), {'\\nas\\share\\proj': 1, '/opt/tool/bin': 1, 'D:/work/a': 1})
        for value in ('C:\\x', 'c:/x', '\\\\nas\\x', '/x', '\\x'):
            self.assertTrue(imp.looks_absolute(value), value)
        for value in ('callback.js', 'src\\lib', 'src/lib', 'C:x', '', '~/x', None):
            self.assertFalse(imp.looks_absolute(value), value)

    def test_relative_value_in_a_run_is_not_listed(self):
        rel = 'projects/C---works-magazines/' + SID3 + '.jsonl'
        data = read(self.pkg.path(rel)) + J({"type": "file-history-delta", "trackingPath": "callback.js"}) + b'\n'
        write(self.pkg.path(rel), data)
        entry = self.pkg.entry(rel)
        entry['bytes'], entry['sha256'] = len(data), sha(data)
        self.pkg.save()
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertEqual(code, 0, err)
        self.assertNotIn('callback.js', out)
        self.assertIn('`P:\\_us\\app`: 2', out)

    def test_message_of_a_run_that_writes_no_conversation(self):
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertIn('Copying 8 conversation files ...', err)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertEqual(code, 0, err)
        self.assertNotIn('Copying', err)
        self.assertIn('Comparing 8 conversation files: all of them are here already, none is copied', err)
        os.remove(os.path.join(self.conv_dir(self.home, 'pathfinders'), SID3 + '.jsonl'))
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute')
        self.assertIn('Copying 1 of 8 conversation files (the others are here already)', err)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home)
        self.assertIn('Reading 8 conversation files', err)

    def test_extractor_missing_names_both_systems(self):
        self.patch('find_extractor', lambda: None)
        f = os.path.join(self.base, 'stand-in.7z')
        write(f, b'not a real archive\n')
        code, out, err = run_cli(f, '--home', self.home)
        self.assertEqual(code, 3)
        self.assertIn('brew install sevenzip', err)
        self.assertIn('winget install --id 7zip.7zip -e', err)

    def test_places_of_7zip_on_windows(self):
        env = {'ProgramFiles': 'D:\\PF', 'ProgramW6432': 'd:\\pf', 'ProgramFiles(x86)': 'D:\\PF86'}
        self.assertEqual(imp.windows_7z_places(env),
                         ['D:\\PF\\7-Zip\\7z.exe', 'D:\\PF86\\7-Zip\\7z.exe', 'C:\\Program Files\\7-Zip\\7z.exe'])
        self.assertEqual(imp.windows_7z_places({}), ['C:\\Program Files\\7-Zip\\7z.exe'])

    @unittest.skipUnless(os.name == 'nt', 'the 7-Zip folder is looked at on Windows only')
    def test_find_extractor_falls_back_to_the_7zip_folder(self):
        self.patch('shutil', type('S', (), {'which': staticmethod(lambda name: None)}))
        stand_in = os.path.join(self.base, '7-Zip', '7z.exe')
        write(stand_in, b'stand-in, never run\n')
        missing = os.path.join(self.base, 'nothing', '7z.exe')
        self.patch('windows_7z_places', lambda env=None: [missing, stand_in])
        self.assertEqual(imp.find_extractor(), stand_in)
        self.patch('windows_7z_places', lambda env=None: [missing])
        self.assertIsNone(imp.find_extractor())


# --- findings of the review of 23 Nov 2026 (fake data only) ------------------------

def make_link(link, target):
    """A folder link: a junction on Windows (no privilege needed), a symbolic link elsewhere. False when not possible."""
    try:
        if os.name == 'nt':
            r = subprocess.run(['cmd', '/c', 'mklink', '/J', link, target], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
            return r.returncode == 0 and os.path.isdir(link)
        os.symlink(target, link)
        return True
    except OSError:
        return False


def remove_link(link):
    """Remove the link itself, never what it points to."""
    try:
        if os.name == 'nt':
            os.rmdir(link)
        else:
            os.unlink(link)
    except OSError:
        pass


class ReviewMapping(unittest.TestCase):
    """Path rules (no folder is read or written)."""

    def mac(self, fold=False):
        return imp.PathMapper([{'from': MROOK, 'to': PC_ROOT + '\\Rook'}], 'posix', 'windows', fold=fold)

    def win(self):
        return imp.PathMapper([{'from': ROOK, 'to': MROOK}], 'windows', 'posix')

    def mac_manifest(self):
        base = tempfile.mkdtemp(prefix=TEMP_PREFIX)
        self.addCleanup(shutil.rmtree, base, True)
        with contextlib.redirect_stderr(io.StringIO()):
            return MacPackage(base).manifest

    def test_posix_list_of_paths_maps_only_the_mapped_entry(self):
        m = self.mac()
        self.assertIsNone(m.map_path_value(MROOK + '/node_modules/.bin:/opt/homebrew/bin:/usr/bin'))
        self.assertEqual(m.map_text('PATH=' + MROOK + '/bin:/usr/bin:/bin'),
                         ('PATH=' + PC_ROOT + '\\Rook\\bin:/usr/bin:/bin', 1))
        self.assertEqual(m.map_text('PATH=' + MROOK + '/bin:' + MROOK + '/x'),
                         ('PATH=' + PC_ROOT + '\\Rook\\bin:' + PC_ROOT + '\\Rook\\x', 2))
        rec = mac_record(SID1, MROOK)
        rec['spawnSeed'] = {'env': {'PATH': MROOK + '/node_modules/.bin:/opt/homebrew/bin:/usr/bin'}}
        data, _changed = imp.convert_desktop_record(J(rec), m)
        self.assertEqual(json.loads(data.decode('utf-8'))['spawnSeed'], rec['spawnSeed'])

    def test_unc_path_after_a_semicolon_stays(self):
        w = self.win()
        self.assertIsNone(w.map_path_value(ROOK + '\\bin;\\\\nas\\share\\x'))
        self.assertEqual(w.map_text('PATH=' + ROOK + '\\bin;\\\\nas\\share\\x'),
                         ('PATH=' + MROOK + '/bin;\\\\nas\\share\\x', 1))

    def test_json_inside_text_stays_valid_json(self):
        m = self.mac()
        new, n = m.map_text('{"file_path":"' + MROOK + '/a.py","x":1}')
        self.assertEqual(n, 1)
        self.assertEqual(json.loads(new), {'file_path': PC_ROOT + '\\Rook\\a.py', 'x': 1})
        new, n = m.map_text('["' + MROOK + '/a.py", "' + MROOK + '/b.py"]')
        self.assertEqual((json.loads(new), n), ([PC_ROOT + '\\Rook\\a.py', PC_ROOT + '\\Rook\\b.py'], 2))
        inner = json.dumps({'cmd': json.dumps({'file_path': MROOK + '/a.py'})})     # JSON inside a JSON string
        new, n = m.map_text(inner)
        self.assertEqual(json.loads(json.loads(new)['cmd']), {'file_path': PC_ROOT + '\\Rook\\a.py'})
        # a shell command: plain backslashes
        self.assertEqual(m.map_text('cat "' + MROOK + '/a.py"'), ('cat "' + PC_ROOT + '\\Rook\\a.py"', 1))
        # PC -> PC: the escape width of the source is kept
        pc = imp.PathMapper([{'from': ROOK, 'to': 'D:\\work\\Rook'}], 'windows', 'windows')
        new, n = pc.map_text(json.dumps({'file_path': ROOK + '\\src\\a.py'}))
        self.assertEqual((json.loads(new), n), ({'file_path': 'D:\\work\\Rook\\src\\a.py'}, 1))
        self.assertEqual(pc.map_text('dir ' + ROOK + '\\src'), ('dir D:\\work\\Rook\\src', 1))

    def test_windows_path_with_both_separators(self):
        w = self.win()
        self.assertEqual(w.map_text('open C:/_works/Rook\\src\\a.py now'), ('open ' + MROOK + '/src/a.py now', 1))
        self.assertEqual(w.map_text('C:/_works/Rook/src\\a.py'), (MROOK + '/src/a.py', 1))
        # an escape of the text around the path (\n) is not a separator
        self.assertEqual(w.map_text('C:/_works/Rook\\nnext'), (MROOK + '\\nnext', 1))
        self.assertEqual(w.map_whole('C:/_works/Rook\\src\\a.py'), MROOK + '/src/a.py')

    def test_target_root_at_a_drive_root(self):
        manifest = self.mac_manifest()
        manifest['target'] = dict(manifest['target'], root='D:\\')
        for row in manifest['pathMap']:
            if row['to'].startswith(PC_ROOT + '\\'):
                row['to'] = 'D:\\' + row['to'][len(PC_ROOT) + 1:]
        layout = imp.resolve_layout(manifest, None, None, real_home=PC_HOME)
        self.assertEqual(layout.dev_root_logical, 'D:\\')
        plan = imp.build_plan(manifest, layout)
        rook = plan.projects[0]
        self.assertEqual(rook.target_logical, 'D:\\Rook')
        self.assertEqual([hf.new_name for hf in rook.folders], ['D--Rook', 'D--Rook--claude-worktrees-fix-1'])
        self.assertEqual(plan.mapper.map_whole(MROOK + '/src'), 'D:\\Rook\\src')
        self.assertEqual(plan.mapper.map_whole(MROOK), 'D:\\Rook')
        self.assertEqual(layout.phys('D:\\Rook\\src'), os.path.join(layout.dev_root, 'Rook', 'src'))
        self.assertEqual(imp.PathMapper([{'from': MROOK, 'to': 'D:\\'}], 'posix', 'windows').map_whole(MROOK), 'D:\\')

    def test_mac_source_compares_without_case(self):
        m = self.mac(fold=True)
        self.assertEqual(m.map_whole(MAC_ROOT + '/Rook/src'), PC_ROOT + '\\Rook\\src')
        self.assertEqual(m.map_text('cd ' + MAC_ROOT + '/ROOK/Src'), ('cd ' + PC_ROOT + '\\Rook\\Src', 1))
        self.assertIsNone(m.map_whole(MAC_ROOT + '/Rooking'))
        self.assertIsNone(self.mac().map_whole(MAC_ROOT + '/Rook'))            # a Linux source keeps case
        manifest = self.mac_manifest()
        plan = imp.build_plan(manifest, imp.resolve_layout(manifest, None, None, real_home=PC_HOME))
        self.assertEqual(plan.mapper.map_whole(MAC_ROOT + '/Rook/src'), PC_ROOT + '\\Rook\\src')
        rec = mac_record(SID1, MAC_ROOT + '/Rook')
        data, changed = imp.convert_desktop_record(J(rec), plan.mapper)
        got = json.loads(data.decode('utf-8'))
        self.assertEqual((got['cwd'], got['originCwd']), (PC_ROOT + '\\Rook', PC_ROOT + '\\Rook'))
        manifest['source'] = dict(manifest['source'], os='linux')
        plan = imp.build_plan(manifest, imp.resolve_layout(manifest, None, None, real_home=PC_HOME))
        self.assertIsNone(plan.mapper.map_whole(MAC_ROOT + '/Rook/src'))


class ReviewRuns(TempCase):
    """Runs of the importer with a Mac package, a fake home and a fake project root."""

    def setUp(self):
        TempCase.setUp(self)
        self.pkg = MacPackage(self.base)
        self.home = os.path.join(self.base, 'home')
        write(os.path.join(self.home, '.claude', 'settings.json'), b'{"theme":"dark"}\n')
        self.dev = os.path.join(self.home, 'dev')

    def cli(self, *extra):
        return run_cli(self.pkg.dir, '--home', self.home, '--dev-root', self.dev, *extra)

    def test_report_is_never_written_over(self):
        make_clone(self.home, 'Rook', 'git@github.com:Owner/rook.git')
        victim = os.path.join(self.base, 'victim.txt')
        write(victim, b'IMPORTANT FAKE DATA\n')
        code, out, err = self.cli('--report', victim)
        self.assertEqual(code, 1, err)
        self.assertIn('--report', err)
        self.assertEqual(read(victim), b'IMPORTANT FAKE DATA\n')
        inside = os.path.join(self.pkg.dir, 'report.md')
        code, out, err = self.cli('--report', inside)
        self.assertEqual(code, 1, err)
        self.assertFalse(os.path.exists(inside))
        new = os.path.join(self.base, 'report.md')
        code, out, err = self.cli('--report', new)
        self.assertEqual(code, 0, err)
        self.assertEqual(read(new).decode('utf-8'), out)

    @unittest.skipUnless(os.name == 'nt', 'the stand-in root is a Windows path')
    def test_home_without_dev_root_never_leads_to_the_real_root(self):
        real_root = os.path.join(self.base, 'realroot')                 # a stand-in for C:\_works
        write(os.path.join(real_root, 'Rook', '.git', 'config'),
              (GIT_CONFIG % 'git@github.com:Owner/rook.git').encode('ascii'))
        self.pkg.manifest['target']['root'] = real_root
        self.pkg.save()
        before = tree(real_root)
        code, out, err = run_cli(self.pkg.dir, '--home', self.home, '--execute', '--backup', 'none')
        self.assertEqual(code, 1, err)
        self.assertIn('--dev-root', err)
        self.assertEqual(tree(real_root), before)

    def test_env_never_goes_through_a_link(self):
        self.pkg.add('env/rook/sub/.env', ('TOKEN=' + ENV_SECRETS[1] + '\n').encode('ascii'), 'env', 'rook')
        self.pkg.manifest = self.pkg._manifest()
        self.pkg.save()
        rook = make_clone(self.home, 'Rook', 'git@github.com:Owner/rook.git')
        outside = os.path.join(self.base, 'outside')
        os.makedirs(outside)
        link = os.path.join(rook, 'sub')
        if not make_link(link, outside):
            self.skipTest('no folder link can be made here')
        try:
            code, out, err = self.cli('--execute', '--backup', 'none')
            self.assertEqual(code, 0, err)
            self.assertEqual(os.listdir(outside), [])
            self.assertTrue(os.path.isfile(os.path.join(rook, '.env')))
            self.assertIn('skipped (folder is a link) 1', report_row(out, 'rook')[8])
            self.assertNotIn(ENV_SECRETS[1], out + err)
        finally:
            remove_link(link)

    def test_env_is_not_placed_into_a_checkout_of_another_repository(self):
        rook = make_clone(self.home, 'Rook', 'https://github.com/someone-else/public-site.git')
        code, out, err = self.cli('--execute', '--backup', 'none')
        self.assertEqual(code, 0, err)
        self.assertFalse(os.path.exists(os.path.join(rook, '.env')))
        self.assertIn('skipped (other git origin) 1', report_row(out, 'rook')[8])
        self.assertIn('--env-other-origin', out)
        code, out, err = self.cli('--execute', '--backup', 'none', '--env-other-origin')
        self.assertEqual(code, 0, err)
        self.assertTrue(os.path.isfile(os.path.join(rook, '.env')))

    def test_temp_folder_with_read_only_files_is_removed(self):
        make_clone(self.home, 'Rook', 'git@github.com:Owner/rook.git')
        temp = os.path.join(self.base, 'tmp')
        os.makedirs(temp)
        old = tempfile.tempdir
        tempfile.tempdir = temp
        self.addCleanup(setattr, tempfile, 'tempdir', old)
        stand_in = os.path.join(self.base, 'stand-in.7z')
        write(stand_in, b'not a real archive\n')
        seen = []

        def extract(tool, archive, out_dir):
            seen.append(out_dir)
            for name in os.listdir(self.pkg.dir):
                src = os.path.join(self.pkg.dir, name)
                if os.path.isdir(src):
                    shutil.copytree(src, os.path.join(out_dir, name))
                else:
                    shutil.copy2(src, os.path.join(out_dir, name))
            os.chmod(os.path.join(out_dir, 'env', 'rook', '.env'), stat.S_IREAD)
            return 0
        self.patch('find_extractor', lambda: 'fake-7zz')
        self.patch('run_extractor', extract)
        code, out, err = run_cli(stand_in, '--home', self.home, '--dev-root', self.dev)
        try:
            self.assertEqual(code, 0, err)
            self.assertEqual(os.listdir(temp), [])
        finally:
            for base, _d, files in os.walk(temp):
                for name in files:
                    os.chmod(os.path.join(base, name), stat.S_IREAD | stat.S_IWRITE)

    def test_a_closed_window_or_a_kill_ends_like_ctrl_c(self):
        import signal
        names = [n for n in ('SIGTERM', 'SIGHUP', 'SIGBREAK') if hasattr(signal, n)]
        old = dict((n, signal.getsignal(getattr(signal, n))) for n in names)
        try:
            imp.stop_on_signals()
            for n in names:
                self.assertIs(signal.getsignal(getattr(signal, n)), imp._stop_on_signal, n)
            with self.assertRaises(KeyboardInterrupt):
                imp._stop_on_signal(15, None)
        finally:
            for n, handler in old.items():
                signal.signal(getattr(signal, n), handler)
        self.assertIn(b'\n    stop_on_signals()\n', read(SCRIPT))



# --- the Mac mini test of 23 Nov 2026: echo of the password, Homebrew not on PATH ---

class FakeTermios(object):
    """A stand-in for the termios module: it records every call, it never touches a real terminal."""
    ECHO = 0o10
    ICANON = 0o400
    TCSANOW = 0
    TCSADRAIN = 1
    TCSAFLUSH = 2

    class error(Exception):
        pass

    def __init__(self, fail_get=False):
        self.lflag = self.ECHO | self.ICANON
        self.calls = []
        self.fail_get = fail_get
        self.after_set = []     # one action per set call, in order: None, or a callable run after/instead

    def tcgetattr(self, fd):
        self.calls.append(('get', fd))
        if self.fail_get:
            raise self.error('not a terminal (test)')
        return [1, 2, 3, self.lflag, 5, 6, [b'x'] * 4]

    def tcsetattr(self, fd, when, attrs):
        self.calls.append(('set', fd, when, list(attrs)))
        action = self.after_set.pop(0) if self.after_set else None
        if action == 'fail':                      # the ioctl fails, nothing changes (e.g. EINTR)
            raise self.error(4, 'Interrupted system call')
        self.lflag = attrs[3]
        if action is not None:
            action()                              # e.g. a signal that lands right after the change

    def echo_on(self):
        return bool(self.lflag & self.ECHO)


class EchoOff(TempCase):
    """7zz over "ssh -t" showed the typed password: the importer turns the echo off around 7-Zip."""

    FD = 7
    temp_prefix = 'syn-fix-'

    def setUp(self):
        TempCase.setUp(self)
        self.term = FakeTermios()
        self.patch('termios', self.term)
        self.real_tty_fd = imp._stdin_tty_fd       # tearDown puts it back after a test that uses it
        self.patch('_stdin_tty_fd', lambda: self.FD)
        self.cmds = []
        self.echo_seen = []
        self.file = os.path.join(self.base, 'stand-in.7z')

    def fake_subprocess(self, action):
        case = self

        class FakeSubprocess(object):
            DEVNULL = subprocess.DEVNULL

            @staticmethod
            def call(cmd, **kwargs):
                case.cmds.append((list(cmd), kwargs))
                case.echo_seen.append(case.term.echo_on())
                return action()
        self.patch('subprocess', FakeSubprocess)

    def run_7z(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = imp.run_extractor('7zz', self.file, os.path.join(self.base, 'x'))
        return code, err.getvalue()

    def assert_restored(self):
        self.assertTrue(self.term.echo_on())
        last = self.term.calls[-1]
        self.assertEqual(last[0], 'set')
        self.assertEqual(last[1], self.FD)
        self.assertEqual(last[3][3], FakeTermios.ECHO | FakeTermios.ICANON)

    def assert_no_password(self):
        cmd, kwargs = self.cmds[0]
        self.assertEqual(cmd, ['7zz', 'x', '-o' + os.path.join(self.base, 'x'), os.path.abspath(self.file)])
        self.assertEqual([a for a in cmd if a.lower().startswith('-p')], [])
        self.assertNotIn('input', kwargs)
        self.assertNotIn('stdin', kwargs)

    def test_echo_is_off_while_7zip_runs_and_on_after(self):
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.echo_seen, [False])              # off while 7-Zip asks
        self.assert_restored()
        self.assertEqual([c[0] for c in self.term.calls], ['get', 'set', 'set'])
        self.assertEqual(self.term.calls[1][3][3], FakeTermios.ICANON)   # only ECHO cleared
        self.assertIn('Type the package password and press Enter. Nothing shows while you type.', err)
        self.assert_no_password()

    def test_echo_comes_back_when_7zip_fails(self):
        self.fake_subprocess(lambda: 2)
        code, err = self.run_7z()
        self.assertEqual(code, 2)
        self.assertEqual(self.echo_seen, [False])
        self.assert_restored()

    def test_echo_comes_back_on_ctrl_c(self):
        def ctrl_c():
            raise KeyboardInterrupt()
        self.fake_subprocess(ctrl_c)
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assertEqual(self.echo_seen, [False])
        self.assert_restored()

    def test_echo_comes_back_on_a_closed_window_or_a_kill(self):
        import signal
        signum = getattr(signal, 'SIGTERM', 15)
        self.fake_subprocess(lambda: imp._stop_on_signal(signum, None))   # the handler of stop_on_signals
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assert_restored()

    def test_ctrl_c_in_a_whole_run_brings_the_echo_back_and_removes_the_temp_folder(self):
        home = make_home(self.base)
        write(self.file, b'not a real archive\n')
        before = tree(home)

        def ctrl_c():
            raise KeyboardInterrupt()
        self.fake_subprocess(ctrl_c)
        self.patch('find_extractor', lambda: 'fake-7zz')
        with self.assertRaises(KeyboardInterrupt):
            run_cli(self.file, '--home', home, '--execute')
        self.assert_restored()
        self.assertEqual(len(self.cmds), 1)
        out_dir = self.cmds[0][0][2][2:]
        self.assertTrue(os.path.basename(out_dir).startswith('synedria-import-'))
        self.assertFalse(os.path.exists(out_dir))                  # the finally of main removed it
        self.assertEqual(tree(home), before)

    def test_nothing_changes_when_stdin_is_not_a_terminal(self):
        self.patch('_stdin_tty_fd', lambda: None)
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.term.calls, [])
        self.assertNotIn('Nothing shows while you type', err)
        self.assert_no_password()

    def test_7zip_still_runs_when_the_terminal_says_no(self):
        self.term.fail_get = True
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.echo_seen, [True])
        self.assertEqual([c[0] for c in self.term.calls], ['get'])
        self.assertNotIn('Nothing shows while you type', err)

    def test_which_stdin_counts_as_a_terminal(self):
        imp._stdin_tty_fd = self.real_tty_fd

        class Tty(object):
            def __init__(self, tty, fileno=9):
                self.tty, self.no = tty, fileno

            def isatty(self):
                return self.tty

            def fileno(self):
                if isinstance(self.no, Exception):
                    raise self.no
                return self.no
        from unittest import mock

        def fd(os_name, stdin, term=FakeTermios()):
            with mock.patch.object(imp.os, 'name', os_name), mock.patch.object(imp.sys, 'stdin', stdin), \
                    mock.patch.object(imp, 'termios', term):
                return imp._stdin_tty_fd()
        self.assertEqual(fd('posix', Tty(True)), 9)
        self.assertIsNone(fd('posix', Tty(False)))
        self.assertIsNone(fd('posix', None))
        self.assertIsNone(fd('posix', Tty(True, ValueError('closed'))))
        self.assertIsNone(fd('posix', Tty(True), term=None))       # no termios module
        self.assertIsNone(fd('nt', Tty(True)))                     # Windows: nothing new

    def test_echo_off_is_not_used_on_windows(self):
        from unittest import mock
        imp._stdin_tty_fd = self.real_tty_fd
        tty = type('T', (), {'isatty': lambda self: True, 'fileno': lambda self: 9})()
        with mock.patch.object(imp.os, 'name', 'nt'), mock.patch.object(imp.sys, 'stdin', tty):
            with imp.echo_off() as quiet:
                self.assertFalse(quiet)
        self.assertEqual(self.term.calls, [])

    # --- review of 23 Nov: the gap before the try, and a restore that fails ---

    def test_restore_does_not_wait_for_output(self):
        self.fake_subprocess(lambda: 0)
        self.run_7z()
        self.assertEqual(self.term.calls[1][2], FakeTermios.TCSAFLUSH)   # off: drop type-ahead
        self.assertEqual(self.term.calls[2][2], FakeTermios.TCSANOW)     # on: no drain, no EINTR

    def test_ctrl_c_right_after_the_echo_went_off_brings_it_back(self):
        def ctrl_c():
            raise KeyboardInterrupt()
        self.term.after_set = [ctrl_c]            # the echo is off, then Ctrl+C before the try
        self.fake_subprocess(lambda: 0)
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assertEqual(self.cmds, [])           # 7-Zip never ran
        self.assert_restored()

    def test_a_mapped_signal_right_after_the_echo_went_off_brings_it_back(self):
        import signal
        signum = getattr(signal, 'SIGTERM', 15)
        self.term.after_set = [lambda: imp._stop_on_signal(signum, None)]
        self.fake_subprocess(lambda: 0)
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assertEqual(self.cmds, [])
        self.assert_restored()

    def test_a_real_sigint_right_after_the_echo_went_off_brings_it_back(self):
        import signal
        if not hasattr(signal, 'raise_signal'):
            self.skipTest('signal.raise_signal needs Python 3.8')
        if signal.getsignal(signal.SIGINT) is not signal.default_int_handler:
            self.skipTest('SIGINT is not mapped to KeyboardInterrupt here')
        self.term.after_set = [lambda: signal.raise_signal(signal.SIGINT)]
        self.fake_subprocess(lambda: 0)
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assertEqual(self.cmds, [])
        self.assert_restored()

    def test_a_failed_echo_off_still_runs_7zip(self):
        self.term.after_set = ['fail']
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.echo_seen, [True])
        self.assertNotIn('Nothing shows while you type', err)
        self.assertTrue(self.term.echo_on())

    def test_a_restore_that_fails_once_is_tried_again(self):
        self.term.after_set = [None, 'fail']      # off works, the first restore hits EINTR
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.echo_seen, [False])
        self.assert_restored()
        self.assertEqual([c[0] for c in self.term.calls], ['get', 'set', 'set', 'set'])
        self.assertNotIn('stty echo', err)

    def test_a_restore_that_always_fails_tells_the_person(self):
        self.term.after_set = [None] + ['fail'] * 10
        self.fake_subprocess(lambda: 0)
        code, err = self.run_7z()
        self.assertEqual(code, 0)
        self.assertEqual(self.echo_seen, [False])
        self.assertFalse(self.term.echo_on())     # the fake terminal really stayed quiet
        self.assertIn('The terminal may not show what you type. Type: stty echo  and press Enter.', err)

    def test_ctrl_c_during_the_restore_finishes_the_restore_first(self):
        def ctrl_c():
            raise KeyboardInterrupt()
        self.term.after_set = [None, ctrl_c]      # the restore applies, then Ctrl+C lands
        self.fake_subprocess(lambda: 0)
        with self.assertRaises(KeyboardInterrupt):
            self.run_7z()
        self.assert_restored()


class HomebrewPlaces(TempCase):
    """A non-login ssh shell on the Mac has no /opt/homebrew/bin on PATH: the importer looks there too."""
    temp_prefix = 'syn-fix-'

    def setUp(self):
        TempCase.setUp(self)
        self.patch('shutil', type('S', (), {'which': staticmethod(lambda name: None)}))
        self.looked = []

    def find(self, os_name, files, runnable):
        from unittest import mock

        def isfile(path):
            self.looked.append(path)
            return path in files

        def access(path, mode):
            self.assertEqual(mode, os.X_OK)
            return path in runnable
        with mock.patch.object(imp.os, 'name', os_name), mock.patch.object(imp.os.path, 'isfile', isfile), \
                mock.patch.object(imp.os, 'access', access):
            return imp.find_extractor()

    def test_places_and_their_order(self):
        self.assertEqual(imp.posix_7z_places(),
                         ['/opt/homebrew/bin/7zz', '/usr/local/bin/7zz', '/opt/homebrew/bin/7z',
                          '/usr/local/bin/7z', '/opt/homebrew/bin/7za', '/usr/local/bin/7za'])

    def test_homebrew_7zz_is_found_without_path(self):
        found = self.find('posix', {'/opt/homebrew/bin/7zz', '/usr/local/bin/7zz'},
                          {'/opt/homebrew/bin/7zz', '/usr/local/bin/7zz'})
        self.assertEqual(found, '/opt/homebrew/bin/7zz')

    def test_intel_folder_and_older_names(self):
        self.assertEqual(self.find('posix', {'/usr/local/bin/7zz'}, {'/usr/local/bin/7zz'}), '/usr/local/bin/7zz')
        self.assertEqual(self.find('posix', {'/usr/local/bin/7za'}, {'/usr/local/bin/7za'}), '/usr/local/bin/7za')

    def test_only_a_file_that_may_be_run(self):
        found = self.find('posix', {'/opt/homebrew/bin/7zz', '/usr/local/bin/7z'}, {'/usr/local/bin/7z'})
        self.assertEqual(found, '/usr/local/bin/7z')                  # 7zz exists but may not be run
        self.assertIsNone(self.find('posix', {'/opt/homebrew/bin/7zz'}, set()))
        self.assertIsNone(self.find('posix', set(), {'/opt/homebrew/bin/7zz'}))   # a folder or nothing

    def test_path_comes_first(self):
        self.patch('shutil', type('S', (), {'which': staticmethod(
            lambda name: '/somewhere/bin/7zz' if name == '7zz' else None)}))
        self.assertEqual(self.find('posix', {'/opt/homebrew/bin/7zz'}, {'/opt/homebrew/bin/7zz'}),
                         '/somewhere/bin/7zz')
        self.assertEqual(self.looked, [])

    def test_windows_search_stays_as_it_was(self):
        stand_in = 'D:\\PF\\7-Zip\\7z.exe'
        self.patch('windows_7z_places', lambda env=None: [stand_in])
        self.assertEqual(self.find('nt', {stand_in, '/opt/homebrew/bin/7zz'}, {'/opt/homebrew/bin/7zz'}), stand_in)
        self.looked = []
        self.assertIsNone(self.find('nt', {'/opt/homebrew/bin/7zz'}, {'/opt/homebrew/bin/7zz'}))
        self.assertEqual(self.looked, [stand_in])                    # never a Homebrew folder on Windows

    def test_the_message_names_the_places_and_brew(self):
        from unittest import mock
        with mock.patch.object(imp.os, 'name', 'posix'):
            places = imp.extractor_places()
        self.assertEqual(places[:3], ['7zz', '7z', '7za'])
        self.assertIn('/opt/homebrew/bin/7zz', places)
        self.assertIn('/usr/local/bin/7za', places)
        self.patch('find_extractor', lambda: None)
        self.patch('extractor_places', lambda: ['7zz', '/opt/homebrew/bin/7zz'])
        f = os.path.join(self.base, 'stand-in.7z')
        write(f, b'not a real archive\n')
        code, out, err = run_cli(f, '--home', make_home(self.base))
        self.assertEqual(code, 3)
        self.assertIn('/opt/homebrew/bin/7zz', err)
        self.assertIn('brew install sevenzip', err)


if __name__ == '__main__':
    unittest.main()
