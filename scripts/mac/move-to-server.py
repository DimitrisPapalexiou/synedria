#!/usr/bin/env python3
# -*- coding: ascii -*-
"""Synedria: move the Claude Code conversations of this Mac to a Mac server over SSH.

A Python port of the phases of app/tools/server-job.ps1 (the Windows "Move to the server" job). Run it on
the MacBook; the server is a Mac (or any computer with SSH and Python 3.8+). Standard library, plus the
system ssh and scp. No password is asked: key or agent authentication only.

  python3 scripts/mac/move-to-server.py --host user@macmini.local                 dry run (default)
  python3 scripts/mac/move-to-server.py --host H --only rook,site --report r.md   one or two projects
  python3 scripts/mac/move-to-server.py --host H --execute [--desktop all] [--files] [--push]
  python3 scripts/mac/move-to-server.py --host H --check                          server check

What it does (a dry run stops after step 5 and removes the package from the server again):
  1. Preflight on the server: home, user, system, Python 3.8+, the project folder, cleanupPeriodDays
     (only that one key of ~/.claude/settings.json is read; nothing else is read or printed).
  2. --push: scripts/transfer/push-transfer-branches.sh, with the project folder of this Mac as --root.
  3. Export here: scripts/mac/export-for-windows.py --target-style posix ... --staging-only, into a new
     private temp folder (it holds the .env files in clear form; it is removed at the end, also after
     an error).
  4. Copy the package and the importer with scp to ~/synedria-transfer/<job> on the server.
  5. Importer on the server in a dry run (--backup projects --report). The report is shown here.
  6. --execute: the real import (it writes ~/synedria-backups first, never overwrites a file, never
     deletes one), scripts/mac/verify-transfer.py, the package on the server is removed, final report.
     With --desktop the Claude app on the server must be closed first. This script never closes it:
     the Claude app of the server carries Remote Control for every conversation.
  7. --files: the files outside git (synfiles.py, then scripts/mac/receive-files.py on the server:
     SHA-256, never over an existing file; a different existing file gets a copy in a side folder).

The files stay as they are in their places: the script never deletes data of the person. It removes only
its own copies: the temp folder here and ~/synedria-transfer/<job> on the server.
Python 3.8 or newer. ASCII only.
Exit codes: 0 ok, 1 bad arguments, 2 refused (safety rule), 3 server not usable, 4 export failed,
5 copy failed, 6 import failed, 7 a copy of the package could not be removed, 8 verify failed,
9 the move is done but the files step had a problem, 10 the move is done but some conversations were NOT
updated (the server had an older copy from an earlier move, and the importer never writes over a file; or
something was written in them on this Mac after the package was made: the final report names them), 128+N stopped by signal N
(Ctrl+C 130, SIGTERM 143).
Ctrl+C, SIGTERM and SIGHUP end the run in an orderly way: the temp folder here and the job folder on the
server are removed, except a job folder whose importer still runs on the server (it is kept and named).
"""

import argparse
import datetime
import getpass
import importlib.util
import json
import os
import platform
import re
import shlex
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
EXPORTER = os.path.join(HERE, 'export-for-windows.py')
IMPORTER = os.path.join(HERE, 'import-from-windows.py')
VERIFIER = os.path.join(HERE, 'verify-transfer.py')
RECEIVER = os.path.join(HERE, 'receive-files.py')
PUSH_SCRIPT = os.path.join(os.path.dirname(HERE), 'transfer', 'push-transfer-branches.sh')

EXIT_OK, EXIT_ARGS, EXIT_REFUSED, EXIT_SERVER, EXIT_EXPORT, EXIT_COPY, EXIT_IMPORT, EXIT_LEFT, EXIT_VERIFY, \
    EXIT_FILES = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9
EXIT_NOT_UPDATED = 10
STALE_TEMP_SECONDS = 24 * 3600
CLEANUP_TIMEOUTS = (20, 60, 20, 20)     # seconds: ask for pids, rm -rf, rmdir, other small commands
TEMP_RX = re.compile(r'^synedria-move-[A-Za-z0-9_]{8}$')

SSH_OPTS = ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=30']
TRANSFER_DIR = 'synedria-transfer'
MIN_CLEANUP_DAYS = 365
HOST_RX = re.compile(r'^[A-Za-z0-9_][A-Za-z0-9._-]*(@[A-Za-z0-9_][A-Za-z0-9._-]*)?$')
JOB_RX = re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$')
PLAIN_PATH_RX = re.compile(r'^/[A-Za-z0-9._/-]+$')
ID_RX = re.compile(r'^[0-9a-fA-F-]{8,64}$')
REMOTE_NAMES = ('pkg', 'files', 'import-from-windows.py', 'receive-files.py', 'verify-transfer.py')
VERIFY_CHUNK = 200


def load_sibling(name):
    """synfiles.py next to this file (also with python3 -I, which does not put this folder on the path)."""
    if name in sys.modules:
        return sys.modules[name]
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + '.py'))
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def say(text=''):
    print(text)


def warn(text):
    print('WARNING: ' + text)


def make_job_id():
    """The id of a job: the time (tests replace this function)."""
    return time.strftime('%Y%m%d-%H%M%S')


def plain_path(p):
    """A path on the server that this script creates, copies to and removes: absolute, plain characters."""
    if not isinstance(p, str) or not PLAIN_PATH_RX.match(p):
        return False
    parts = p.split('/')
    return '..' not in parts and '.' not in parts and '' not in parts[1:]


def valid_root(p):
    """The folder of the projects on the server, as typed: absolute or ~/..., no '..', no control chars."""
    if not p:
        return True
    if not (p == '~' or p.startswith('~/') or p.startswith('/')):
        return False
    if any(ord(c) < 32 or ord(c) == 127 for c in p) or '\\' in p:
        return False
    return '..' not in p.split('/')


def norm_name(name):
    n = (name or '').strip().lower().rstrip('.')
    return n.split('.')[0]


# ---------------------------------------------------------------------------
# ssh and scp: the only place that starts them
# ---------------------------------------------------------------------------

class Result(object):
    def __init__(self, code, out='', err=''):
        self.code = code
        self.out = out
        self.err = err

    @property
    def text(self):
        return (self.out + ('\n' if self.out and self.err else '') + self.err).strip()

    @property
    def lines(self):
        return self.out.splitlines()


def run_process(argv, timeout=None):
    """Runs a command without a shell. Returns a Result (code -2: the program is not there, -9: timeout)."""
    try:
        proc = subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              timeout=timeout)
    except OSError as exc:
        return Result(-2, '', '%s: %s' % (argv[0], exc))
    except subprocess.TimeoutExpired:
        return Result(-9, '', 'timed out after %s seconds: %s' % (timeout, argv[0]))
    return Result(proc.returncode, proc.stdout.decode('utf-8', 'replace'), proc.stderr.decode('utf-8', 'replace'))


def run_local(argv, env=None, timeout=None):
    """A local command (the exporter, git push). Tests replace this function for the push script."""
    try:
        proc = subprocess.run(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              env=env, timeout=timeout)
    except OSError as exc:
        return Result(-2, '', '%s: %s' % (argv[0], exc))
    except subprocess.TimeoutExpired:
        return Result(-9, '', 'timed out after %s seconds' % timeout)
    return Result(proc.returncode, proc.stdout.decode('utf-8', 'replace'), proc.stderr.decode('utf-8', 'replace'))


def quote_arg(arg):
    """shlex.quote, but an argument with "=" is quoted too: shlex.quote leaves "=ls" bare, and zsh (the login
    shell of a Mac) expands a word that starts with "=" into the path of a command."""
    text = shlex.quote(str(arg))
    if text == str(arg) and '=' in text:
        text = "'" + text + "'"
    return text


class Transport(object):
    """ssh and scp to one host. Every remote argument goes through shlex.quote; no shell on this side.
    Tests replace _exec_ssh and _exec_scp (and ssh_config) with a local stand-in."""

    def __init__(self, host):
        self.host = host

    # -- building the commands --

    @staticmethod
    def remote_command(argv):
        return ' '.join(quote_arg(a) for a in argv)

    def ssh_argv(self, command):
        return ['ssh'] + SSH_OPTS + ['--', self.host, command]

    def scp_argv(self, src, dst, recursive=False):
        # -p: keep the file dates (a moved conversation keeps its date; Claude Code cleans up by date)
        return ['scp', '-B', '-q', '-p'] + SSH_OPTS + (['-r'] if recursive else []) + ['--', src, dst]

    # -- what the rest of the script uses --

    def run(self, argv, timeout=None):
        return self._exec_ssh(self.remote_command(argv), timeout)

    def sh(self, script, *args, **kw):
        """A /bin/sh script with positional arguments ($1, $2, ...): no quoting inside the script."""
        return self.run(['sh', '-c', script, 'sh'] + list(args), kw.get('timeout'))

    def put(self, local, remote, recursive=False):
        return self._exec_scp(self.scp_argv(local, '%s:%s' % (self.host, remote), recursive))

    def get(self, remote, local):
        return self._exec_scp(self.scp_argv('%s:%s' % (self.host, remote), local, False))

    def ssh_config(self):
        """What ssh would use for this host (ssh -G reads the configuration and connects to nothing)."""
        res = run_process(['ssh', '-G', '--', self.host], timeout=10)
        cfg = {}
        if res.code == 0:
            for line in res.lines:
                k, _, v = line.partition(' ')
                if k in ('hostname', 'user') and k not in cfg:
                    cfg[k] = v.strip()
        return cfg

    def is_local(self):
        """True when the host is this computer and the user is this user (the account of this run)."""
        explicit_user, _, name = self.host.rpartition('@')
        cfg = self.ssh_config()
        user = cfg.get('user') or explicit_user or getpass.getuser()
        name = cfg.get('hostname') or name
        if user != getpass.getuser():
            return False
        return name_is_local(name)

    # -- the two places that start a program --

    def _exec_ssh(self, command, timeout=None):
        return run_process(self.ssh_argv(command), timeout=timeout)

    def _exec_scp(self, argv):
        return run_process(argv)


def name_is_local(name):
    n = (name or '').strip().lower().rstrip('.')
    if n in ('localhost', 'localhost.localdomain', 'ip6-localhost', '::1', '0.0.0.0') or n.startswith('127.'):
        return True
    mine = set()
    for raw in (socket.gethostname(), platform.node()):
        if raw:
            mine.add(norm_name(raw))
    if n.split('.')[0] in mine and ('.' not in n or n.endswith('.local') or n.endswith('.lan')):
        return True
    try:
        local_ips = set(a[4][0] for a in socket.getaddrinfo(socket.gethostname(), None))
        for a in socket.getaddrinfo(n, None):
            ip = a[4][0]
            if ip in local_ips or ip.startswith('127.') or ip == '::1':
                return True
    except (OSError, UnicodeError):
        pass
    return False


def ssh_hint(text):
    """A plain hint for the usual ssh failures."""
    t = text.lower()
    if 'permission denied' in t:
        return ('ssh did not accept your key. This script never asks for a password. Check that you can run '
                '"ssh HOST" without one (ssh-add, or ssh-copy-id HOST).')
    if 'host key verification failed' in t or 'remote host identification' in t or 'no matching host key' in t:
        return 'The host key is not known or has changed. Connect once by hand ("ssh HOST") and check it.'
    if 'could not resolve' in t or 'name or service not known' in t or 'nodename nor servname' in t:
        return 'The name of the server cannot be found. Check the spelling, the network, or use the IP address.'
    if 'connection refused' in t:
        return 'The server refused the connection. Turn on Remote Login on the server (System Settings > General > Sharing).'
    if 'timed out' in t or 'no route to host' in t:
        return 'The server does not answer. Is it on, and on the same network (or Tailscale)?'
    return ''


# ---------------------------------------------------------------------------
# The server: one script that prints key=value lines and changes nothing itself (claude, when asked about
# the sign-in, can update its own settings file)
# ---------------------------------------------------------------------------

PROBE = r'''
R="$1"; MODE="$2"
echo "home=$HOME"
echo "user=$(id -un)"
echo "os=$(uname -s)"
echo "osver=$(sw_vers -productVersion 2>/dev/null)"
echo "name=$(hostname)"
PY=; PYV=
for c in "$(command -v python3 2>/dev/null)" /opt/homebrew/bin/python3 /usr/local/bin/python3; do
  [ -n "$c" ] && [ -x "$c" ] || continue
  if [ "$c" = /usr/bin/python3 ] && [ "$(uname -s)" = Darwin ] && ! xcode-select -p >/dev/null 2>&1; then continue; fi
  v=$("$c" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])' 2>/dev/null </dev/null) || continue
  [ -n "$PYV" ] || { PY="$c"; PYV="$v"; }
  if "$c" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' 2>/dev/null </dev/null; then PY="$c"; PYV="$v"; break; fi
done
echo "python=$PYV"
echo "pythonPath=$PY"
case "$R" in "") R="$HOME/dev";; "~") R="$HOME";; "~/"*) R="$HOME/${R#??}";; esac
case "$R" in /) ;; */) R="${R%/}";; esac
if [ -d "$R" ] && [ -n "$PY" ]; then
  # the spelling on the disk (APFS ignores the case: ~/Dev may be the folder dev); symbolic links are not resolved
  R2=$("$PY" -c 'import os,sys
r = sys.argv[1]
os.chdir(r)
c = os.getcwd()
rp, cp = r.split("/"), c.split("/")
i, j = len(rp) - 1, len(cp) - 1
while i > 0 and j > 0 and rp[i].lower() == cp[j].lower():
    rp[i] = cp[j]
    i -= 1
    j -= 1
print("/".join(rp))' "$R" 2>/dev/null </dev/null) && [ -n "$R2" ] && R="$R2"
fi
echo "root=$R"
if [ -d "$R" ]; then
  echo "rootExists=1"; ls "$R" >/dev/null 2>&1 || echo "rootDenied=1"
else
  echo "rootExists=0"; case "$(ls -d "$R" 2>&1)" in *"not permitted"*) echo "rootDenied=1";; esac
fi
if [ -n "$PY" ]; then
  "$PY" -c '
import json, os
p = os.path.join(os.path.expanduser("~"), ".claude", "settings.json")
try:
    with open(p) as f:
        d = json.load(f)
except IOError:
    print("cleanup=nofile")
except ValueError:
    print("cleanup=invalid")
else:
    v = d.get("cleanupPeriodDays") if isinstance(d, dict) else None
    if v is None:
        print("cleanup=missing")
    elif isinstance(v, (int, float)) and not isinstance(v, bool):
        print("cleanup=%d" % v)
    else:
        print("cleanup=invalid")
' 2>/dev/null </dev/null || echo "cleanup=error"
else
  echo "cleanup=nopython"
fi
pgrep -u "$(id -u)" -x Claude >/dev/null 2>&1; echo "claudeRunning=$?"
for d in "$HOME/synedria-transfer"/*; do [ -d "$d" ] && echo "leftover=$d"; done
if [ "$MODE" = full ]; then
  pmset -g 2>/dev/null | awk '$1=="autorestart"||$1=="autorestartatconnect"||$1=="sleep"||$1=="displaysleep"||$1=="disksleep"{print "pmset_" $1 "=" $2}'
  pmset -g custom 2>/dev/null | awk '/^[^ \t].*:[ \t]*$/ {sec=$0; sub(/:[ \t]*$/,"",sec); gsub(/[^A-Za-z0-9]/,"_",sec); next} sec!="" && ($1=="autorestart"||$1=="autorestartatconnect"||$1=="sleep"){print "pmsetc." sec "." $1 "=" $2}'
  echo "filevault=$(fdesetup status 2>/dev/null | head -n 1)"
  echo "autologin=$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null)"
CL=$(command -v claude 2>/dev/null </dev/null)
if [ -z "$CL" ]; then
  for c in "$HOME/.local/bin/claude" /opt/homebrew/bin/claude /usr/local/bin/claude "$HOME/.claude/local/claude"; do
    if [ -x "$c" ]; then CL="$c"; break; fi
  done
fi
if [ -z "$CL" ]; then
  D="$HOME/Library/Application Support/Claude/claude-code"
  CL=$(ls -d "$D"/*/claude.app/Contents/MacOS/claude "$D"/*/*/claude.app/Contents/MacOS/claude 2>/dev/null </dev/null | sort -V | tail -n 1)
fi
echo "claude=$CL"
if [ -n "$CL" ] && [ -n "$PY" ]; then
"$PY" -c '
import json, os, re, subprocess, sys, time

# All the questions together end within 20 seconds: a claude that hangs must not hold the page.
end = time.time() + 20

def run(args):
    try:
        p = subprocess.run([sys.argv[1]] + args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=max(0.1, end - time.time()))
        return p.stdout.decode("utf-8", "replace")
    except Exception:
        return ""

m = re.match("[0-9]+[.][0-9]+[.][0-9]+", run(["--version"]).strip())
print("claudeVer=" + (m.group(0) if m else ""))
a = "unknown"
if m and os.path.lexists(os.path.expanduser("~/.claude.json")) and "claude auth status" in run(["auth", "status", "--help"]):
    try:
        v = json.loads(run(["auth", "status", "--json"])).get("loggedIn")
        a = "yes" if v is True else "no" if v is False else "unknown"
    except Exception:
        pass
print("claudeAuth=" + a)
' "$CL" 2>/dev/null </dev/null
fi
  echo "diskKb=$(df -k "$HOME" 2>/dev/null | awk 'NR==2{print $4}')"
fi
'''


def parse_kv(text):
    """key=value lines (the last one of a key wins). Other lines (a login banner) are ignored."""
    out = {}
    for line in text.splitlines():
        m = re.match(r'^([A-Za-z0-9_.]+)=(.*)$', line.rstrip('\r'))
        if m:
            out[m.group(1)] = m.group(2)
    return out


class ServerInfo(object):
    def __init__(self, kv, leftovers=()):
        self.kv = kv
        self.leftovers = list(leftovers)    # job folders of earlier runs in ~/synedria-transfer
        self.home = kv.get('home', '')
        self.user = kv.get('user', '')
        self.os = kv.get('os', '')
        self.osver = kv.get('osver', '')
        self.name = kv.get('name', '')
        self.python = kv.get('python', '')
        self.python_path = kv.get('pythonPath', '')
        self.root = kv.get('root', '')
        self.root_exists = kv.get('rootExists') == '1'
        self.root_denied = kv.get('rootDenied') == '1'
        self.cleanup = kv.get('cleanup', '')
        self.claude_running = {'0': True, '1': False}.get(kv.get('claudeRunning', ''), None)

    @property
    def python_ok(self):
        m = re.match(r'^3\.(\d+)', self.python)
        return bool(m and int(m.group(1)) >= 8 and self.python_path)

    @property
    def home_ok(self):
        return plain_path(self.home)

    def cleanup_days(self):
        return int(self.cleanup) if re.match(r'^-?\d+$', self.cleanup) else None


def cleanup_warning(info):
    """None when cleanupPeriodDays is 365 or more, else the text of the warning."""
    days = info.cleanup_days()
    fix = ('Claude Code deletes conversation files older than cleanupPeriodDays, and a moved conversation keeps '
           'its old file date. Before you move, copy ~/.claude/settings.json on the server to a backup and add '
           '"cleanupPeriodDays": 3650 (docs/MAC-SERVER-GUIDE.md, section 2.7). This script does not change it.')
    if days is None:
        what = {'nofile': 'There is no ~/.claude/settings.json on the server',
                'missing': 'cleanupPeriodDays is not set on the server (the default is 30 days)',
                'invalid': 'cleanupPeriodDays on the server is not a number (or settings.json cannot be read)',
                'nopython': 'cleanupPeriodDays could not be read (no Python on the server)',
                'error': 'cleanupPeriodDays could not be read'}.get(info.cleanup, 'cleanupPeriodDays is unknown')
        return what + '. ' + fix
    if days < MIN_CLEANUP_DAYS:
        return 'cleanupPeriodDays on the server is %d (less than %d days). %s' % (days, MIN_CLEANUP_DAYS, fix)
    return None


CLAUDE_INSTALL = 'curl -fsSL https://claude.ai/install.sh | bash'


def claude_sign_in(info):
    """'yes', 'no' or 'unknown'. Over SSH the keychain of a Mac is locked, so there a "no" is not certain."""
    a = info.kv.get('claudeAuth', '')
    if a == 'yes':
        return 'yes'
    return 'no' if a == 'no' and info.os and info.os != 'Darwin' else 'unknown'


def claude_sign_in_row(info, claude):
    """The row (status, item, detail) about the sign-in, with the next step. Never a FAIL."""
    a = claude_sign_in(info)
    if a == 'yes':
        return ('OK', 'Claude sign-in', 'signed in')
    cmd = 'claude'
    if re.match(r'\A[A-Za-z0-9._/ -]+\Z', claude):
        cmd = '"%s"' % claude if ' ' in claude else claude
    if a == 'no':
        return ('WARN', 'Claude sign-in', 'not signed in. On the server: %s auth login' % cmd)
    unlock = 'security unlock-keychain, then ' if info.os == 'Darwin' and info.kv.get('claudeVer') else ''
    return ('WARN', 'Claude sign-in', 'could not be checked over SSH. To check, on the server: %s%s auth status --text' % (unlock, cmd))


def evaluate_check(info):
    """The rows (status, item, detail) of --check, from what the server printed. Pure: no ssh here."""
    kv = info.kv
    rows = []

    def add(status, item, detail):
        rows.append((status, item, detail))

    add('OK', 'SSH login', '%s@%s, %s %s, home %s' % (info.user or '?', info.name or '?', info.os or '?',
                                                      info.osver or '', info.home))
    add('OK', 'Remote Login', 'on (this connection came through it)')
    if info.python_ok:
        add('OK', 'Python 3', '%s (%s)' % (info.python, info.python_path))
    elif info.python:
        add('FAIL', 'Python 3', 'version %s found, 3.8 or newer is needed' % info.python)
    else:
        add('FAIL', 'Python 3', 'not found (a Mac: install the Command Line Tools or Homebrew python3)')
    claude = kv.get('claude', '')
    ver = kv.get('claudeVer', '')
    add('OK' if claude else 'WARN', 'Claude CLI', (claude + (', version ' + ver if re.match(r'\A[0-9.]+\Z', ver) else '')) if claude else
        'not found. The conversations arrive anyway. To install it, on the server: %s (guide section 4.2)' % CLAUDE_INSTALL)
    if claude:
        add(*claude_sign_in_row(info, claude))
    text = cleanup_warning(info)
    days = info.cleanup_days()
    add('WARN' if text else 'OK', 'cleanupPeriodDays',
        ('%d days' % days if days is not None else info.cleanup or 'unknown') + (' (below %d, see the warning above)' % MIN_CLEANUP_DAYS if text else ''))
    if info.root_denied:
        add('FAIL', 'Project folder', '%s cannot be read by SSH (macOS privacy rules; guide section 2.6)' % info.root)
    elif info.root_exists:
        add('OK', 'Project folder', info.root)
    else:
        add('WARN', 'Project folder', '%s does not exist (conversations are copied anyway)' % info.root)

    live = dict((k[len('pmset_'):], v) for k, v in kv.items() if k.startswith('pmset_'))
    # "pmset -g custom" (the guide's own check, section 2.2) has one section per power source: AC Power,
    # UPS Power, Battery Power. Each section is judged on its own; Battery Power does not matter for a server.
    sections = {}
    order = []
    for k, v in kv.items():
        m = re.match(r'^pmsetc\.([A-Za-z0-9_]+)\.(\w+)$', k)
        if m and not m.group(1).lower().startswith('battery'):
            if m.group(1) not in sections:
                order.append(m.group(1))
            sections.setdefault(m.group(1), {})[m.group(2)] = v

    def power_rows(d, label):
        suffix = (' (%s)' % label) if label else ''
        ar, arc = d.get('autorestart'), d.get('autorestartatconnect')
        shown = ', '.join('%s=%s' % (k, d[k]) for k in ('autorestart', 'autorestartatconnect') if k in d)
        if ar is not None and ar != '1':
            add('WARN', 'Start after power failure' + suffix, shown + ' (autorestart is not 1: the Mac may not start by itself after a power cut; guide section 2.2)')
        elif arc is not None and arc != '1':
            # the pitfall of guide section 2.2: "pmset autorestart 1" can leave autorestartatconnect at 0
            add('WARN', 'Start after power failure' + suffix, shown + (' (autorestartatconnect is not 1: a Mac mini does not '
                                                                       'start by itself after a normal shutdown; guide section 2.2)'))
        elif ar == '1' or arc == '1':
            add('OK', 'Start after power failure' + suffix, shown)
        else:
            add('WARN', 'Start after power failure' + suffix, 'autorestart not shown (guide section 2.2)')
        sl = d.get('sleep')
        if sl is not None:
            add('OK' if sl == '0' else 'WARN', 'Sleep' + suffix,
                'sleep=%s%s' % (sl, '' if sl == '0' else ' (a server should not sleep: guide section 2.1)'))

    if not live and not sections:
        add('WARN', 'pmset', 'no answer (not a Mac, or pmset is not allowed)')
    else:
        if sections:
            for name in order:
                power_rows(sections[name], name.replace('_', ' ').strip())
        else:
            power_rows(live, '')
        add('OK', 'Display sleep', 'displaysleep=%s (the display may sleep)' % live.get('displaysleep', '?'))
        if live.get('sleep') is not None and sections and live.get('sleep') != '0' and all(
                d.get('sleep') in (None, '0') for d in sections.values()):
            add('WARN', 'Sleep (now)', 'sleep=%s in the settings that are in use now' % live['sleep'])
    fv = kv.get('filevault', '')
    if not fv:
        add('WARN', 'FileVault', 'no answer')
    elif re.search(r'\bOff\b', fv):
        add('OK', 'FileVault', fv)
    else:
        add('WARN', 'FileVault', fv + ' (after a power cut the Mac waits for a password: guide section 2.3)')
    auto = kv.get('autologin', '')
    add('OK' if auto else 'WARN', 'Automatic login',
        ('user ' + auto) if auto else 'not set (the Claude app does not start after a restart: guide section 2.3)')
    if info.claude_running is True:
        add('OK', 'Claude app', 'running (Remote Control is available)')
    elif info.claude_running is False:
        add('WARN', 'Claude app', 'not running for this user (Remote Control is off)')
    else:
        add('WARN', 'Claude app', 'cannot be checked')
    if info.leftovers:
        add('WARN', 'Transfer leftovers', '%d job folder(s) in ~/synedria-transfer (see the warning below)' % len(info.leftovers))
    else:
        add('OK', 'Transfer leftovers', 'none in ~/synedria-transfer')
    kb = kv.get('diskKb', '')
    if re.match(r'^\d+$', kb):
        gb = int(kb) / 1048576.0
        add('FAIL' if gb < 2 else 'WARN' if gb < 20 else 'OK', 'Disk space', '%.1f GB free in the home folder' % gb)
    else:
        add('WARN', 'Disk space', 'unknown')
    return rows


def render_check(rows):
    w = max([len(r[1]) for r in rows] + [4])
    lines = ['%-6s %-*s  %s' % ('Status', w, 'Item', 'Detail')]
    for status, item, detail in rows:
        lines.append('%-6s %-*s  %s' % (status, w, item, detail))
    return '\n'.join(lines)


def probe(transport, root, mode):
    """Runs the read-only probe. Returns (ServerInfo or None, Result)."""
    res = transport.sh(PROBE, root or '', mode, timeout=90)
    kv = parse_kv(res.out)
    if res.code != 0 or 'home' not in kv:
        return None, res
    leftovers = [l[len('leftover='):] for l in res.out.splitlines() if l.startswith('leftover=')]
    return ServerInfo(kv, leftovers), res


def leftover_warning(info, host):
    """None, or the text that names job folders of earlier runs on the server. They are never removed here."""
    if not info.leftovers:
        return None
    lines = ['Job folders of earlier runs are on the server. They may hold .env files in clear form. '
             'This script never removes them. If no move is running, remove each one yourself:']
    for path in info.leftovers:
        lines.append('  ssh %s %s' % (shlex.quote(host), shlex.quote('rm -rf ' + shlex.quote(path))))
    return '\n'.join(lines)


def connect_failure(res, host):
    say('ERROR: cannot work on the server %s.' % host)
    if res.text:
        say(res.text[-1500:])
    hint = ssh_hint(res.text)
    if hint:
        say('Hint: ' + hint)


# ---------------------------------------------------------------------------
# Reading the reports
# ---------------------------------------------------------------------------

def parse_import_report(text):
    """The few facts of the report of import-from-windows.py that the final report repeats."""
    d = {'totals': '', 'backup': '', 'backupNote': '', 'desktopBackup': '', 'desktop': [], 'unmapped': [],
         'envNotPlaced': []}
    section = ''
    for line in text.splitlines():
        if line.startswith('## '):
            section = line[3:].strip()
            continue
        if line.startswith('Totals:'):
            d['totals'] = line
        m = re.search(r'Backup made before the first change: `([^`]+)`', line)
        if m:
            d['backup'] = m.group(1)
        m = re.match(r'^- Backup: (.*)$', line)
        if m:
            d['backupNote'] = m.group(1)
        m = re.search(r'Backup of the Desktop folder.*?`([^`]+)`', line)
        if m:
            d['desktopBackup'] = m.group(1)
        # "- rook: 1 .env not placed, the folder `...` does not exist. ..." (not for "already there")
        if re.match(r'^- .+: \d+ \.env not placed, ', line) and 'already there' not in line:
            d['envNotPlaced'].append(line[2:])
        if section.startswith('Paths with no mapping') and line.startswith('- '):
            d['unmapped'].append(line[2:])
        if section.startswith('Claude Desktop records') and line.startswith('- ') and \
                re.match(r'^- (Records|STOPPED|Projects|Project)', line):
            if re.match(r'^- (Records|STOPPED)', line):
                d['desktop'].insert(0, line[2:])
            else:
                d['desktop'].append(line[2:])
    return d


def human_bytes(n):
    n = float(n)
    for unit in ('bytes', 'KB', 'MB', 'GB'):
        if n < 1024 or unit == 'GB':
            return ('%d %s' % (n, unit)) if unit == 'bytes' else ('%.1f %s' % (n, unit))
        n /= 1024.0


def remove_tree(path):
    """Removes a folder of this script (its own temp copy). True when it is gone."""
    def onerror(func, p, _exc):
        try:
            os.chmod(p, 0o700)
            func(p)
        except OSError:
            pass
    for _i in range(3):
        if not os.path.lexists(path):
            return True
        try:
            if sys.version_info >= (3, 12):
                shutil.rmtree(path, onexc=onerror)
            else:
                shutil.rmtree(path, onerror=onerror)
        except OSError:
            pass
    return not os.path.lexists(path)


# ---------------------------------------------------------------------------
# The run
# ---------------------------------------------------------------------------

class Interrupted(KeyboardInterrupt):
    """A signal (SIGTERM, SIGHUP, SIGINT) turned into an exception, so that every finally block runs and the
    clear copies (.env) are removed here and on the server."""

    def __init__(self, signo=signal.SIGINT):
        KeyboardInterrupt.__init__(self, signo)
        self.signo = int(signo)


SIGNAL_NAMES = ('SIGTERM', 'SIGHUP', 'SIGINT')
_HANDLERS = {'installed': False}


def _on_signal(signo, _frame):
    # at once: a second signal must not interrupt the cleanup that the exception starts
    for name in SIGNAL_NAMES:
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), signal.SIG_IGN)
    raise Interrupted(signo)


def install_signal_handlers():
    for name in SIGNAL_NAMES:
        if hasattr(signal, name):
            signal.signal(getattr(signal, name), _on_signal)
    _HANDLERS['installed'] = True


def ignore_signals():
    """While the cleanup runs, a second signal must not stop it half way."""
    if _HANDLERS['installed']:
        for name in SIGNAL_NAMES:
            if hasattr(signal, name):
                signal.signal(getattr(signal, name), signal.SIG_IGN)


# The lines that Claude writes at the end of a conversation by itself, when it opens or closes it. Nobody wrote a
# message. Undocumented, seen with Claude Code 2.1.358. The same rule is in app/lib/quietlines.ps1: a kind that is
# not here counts as a change.
QUIET_KINDS = frozenset((
    'last-prompt', 'data-flow-records', 'data-flow-incomplete', 'bridge-session', 'api-request-route', 'cost-state',
    'agent-name', 'custom-title', 'atis-latch', 'tools-used', 'mode', 'session-owner', 'relocated'))
QUIET_BYTES = 4194304


def only_quiet_lines_after(path, size):
    """True when a file has only complete quiet lines after its first size bytes, and a line starts there."""
    if size < 1 or not 0 < os.path.getsize(path) - size <= QUIET_BYTES:
        return False
    with open(path, 'rb') as f:
        f.seek(size - 1)
        if f.read(1) != b'\n':
            return False
        rest = f.read(QUIET_BYTES + 1)
    if not rest.endswith(b'\n'):
        return False
    for line in rest.split(b'\n'):
        if not line.strip():
            continue
        try:
            o = json.loads(line.decode('utf-8'))
        except ValueError:
            return False
        if not isinstance(o, dict) or str(o.get('type')) not in QUIET_KINDS or any(k in o for k in ('uuid', 'message', 'content')):
            return False
        # The person went back to an earlier message: that is a change.
        if o['type'] == 'last-prompt' and any(k in o for k in ('rewound', 'cutUuid', 'explicit')):
            return False
    return True


def remove_stale_temp(now=None):
    """Removes temp folders of earlier runs that were killed (SIGKILL, a crash, power loss): they hold .env
    files in clear form. Only folders that are named like the ones of this script, belong to this user, are
    older than one day and are not links, directly in the temp folder."""
    base = tempfile.gettempdir()
    now = time.time() if now is None else now
    try:
        names = sorted(os.listdir(base))
    except OSError:
        return []
    removed = []
    for name in names:
        if not TEMP_RX.match(name):
            continue
        path = os.path.join(base, name)
        try:
            st = os.lstat(path)
        except OSError:
            continue
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid():
            continue
        if now - st.st_mtime < STALE_TEMP_SECONDS:
            continue
        if remove_tree(path):
            removed.append(path)
            say('Removed an old temp folder of an earlier run (it could hold .env files): ' + path)
        else:
            warn('An old temp folder of an earlier run could NOT be removed (it may hold .env files in clear '
                 'form): ' + path)
    return removed


class Stop(Exception):
    def __init__(self, code, message=''):
        Exception.__init__(self, message)
        self.code = code
        self.message = message


class Run(object):

    def __init__(self, args, transport, argv):
        self.args = args
        self.t = transport
        self.argv = list(argv)
        self.info = None
        self.tmp = ''
        self.job = ''
        self.rd = ''
        self.remote_created = False
        self.cleanup_done = False
        self.manifest = None
        self.only = []
        self.dry_import = None
        self.exec_import = None
        self.verify = None
        self.verify_checked = 0
        self.grown = []
        self.push = None
        self.files_dry = None
        self.files_result = None
        self.files_error = ''
        self.local_pkg_removed = None
        self.local_files_removed = None
        self.remote_removed = None
        self.problems = []

    # -- small helpers --

    def local_path(self, name):
        return os.path.join(self.tmp, name)

    def fail(self, code, message):
        raise Stop(code, message)

    def remote_path(self, name=''):
        return self.rd + '/' + name if name else self.rd

    def job_dir_ok(self):
        home = self.info.home.rstrip('/')
        return bool(self.rd) and JOB_RX.match(self.job) is not None and plain_path(self.rd) \
            and self.rd == '%s/%s/%s' % (home, TRANSFER_DIR, self.job)

    # -- steps --

    def go(self):
        a = self.args
        if a.report:
            self.check_report_path(a.report)
        self.preflight()
        refused = self.check_local_server()
        if refused:
            self.fail(EXIT_REFUSED, refused)
        if a.execute and a.desktop:
            self.check_claude_app(refuse=True)
        elif a.desktop:
            self.check_claude_app(refuse=False)
        if a.push:
            self.push_step()
        remove_stale_temp()
        self.tmp = tempfile.mkdtemp(prefix='synedria-move-')
        try:
            os.chmod(self.tmp, 0o700)
        except OSError:
            pass
        self.export_step()
        try:
            self.copy_step()
        finally:
            self.remove_local_pkg()
        self.import_step('dryrun')
        if a.files:
            self.files_step(place=False)
        if not a.execute:
            self.finish_dry_run()
            return self.exit_code()
        # a real run: the dry run above had no error; once more for the Claude app, then the real import
        if a.desktop:
            self.check_claude_app(refuse=True)
        self.import_step('execute')
        self.verify_step()
        self.remove_remote_sub('pkg')
        if a.files:
            self.files_step(place=True)
        self.finish_execute()
        return self.exit_code()

    def check_report_path(self, path):
        full = os.path.abspath(path)
        if os.path.lexists(full):
            self.fail(EXIT_ARGS, '--report: the file exists already and is never written over: ' + full)
        if not os.path.isdir(os.path.dirname(full)):
            self.fail(EXIT_ARGS, '--report: the folder of the report does not exist: ' + os.path.dirname(full))

    def preflight(self):
        say('Server check on %s ...' % self.args.host)
        info, res = probe(self.t, self.args.root, 'basic')
        if info is None:
            connect_failure(res, self.args.host)
            self.fail(EXIT_SERVER, '')
        self.info = info
        if not info.home_ok:
            self.fail(EXIT_SERVER, 'The home folder of the server has characters that this script does not '
                                   'handle: %s' % info.home)
        if not info.python_ok:
            self.fail(EXIT_SERVER, 'The server needs Python 3.8 or newer (found: %s).' % (info.python or 'none'))
        if info.root_denied:
            self.fail(EXIT_SERVER, 'The server cannot read its project folder over SSH (macOS privacy rules): %s'
                                   '   See docs/MAC-SERVER-GUIDE.md, section 2.6.' % info.root)
        say('  Server: %s@%s (%s %s), home %s' % (info.user, info.name, info.os, info.osver, info.home))
        say('  Python: %s (%s)' % (info.python, info.python_path))
        say('  Project folder on the server: %s%s' % (info.root, '' if info.root_exists else '  (does not exist yet)'))
        text = cleanup_warning(info)
        if text:
            warn(text)
        else:
            say('  cleanupPeriodDays: %d' % info.cleanup_days())
        left = leftover_warning(info, self.args.host)
        if left:
            warn(left)

    def check_local_server(self):
        """After the preflight: the server must not be the account that runs this script."""
        if not self.args.execute or self.args.allow_local:
            return ''
        if self.info.user == getpass.getuser() and norm_name(self.info.name) == norm_name(socket.gethostname()):
            return ('The server answered as this very computer and user (%s@%s). A real run is refused so that '
                    'this Mac is not changed. Use --allow-local if that is really what you want.'
                    % (self.info.user, self.info.name))
        return ''

    def check_claude_app(self, refuse):
        """The Claude app of the server user must be closed for --desktop. Never closed from here."""
        res = self.t.sh('pgrep -u "$(id -u)" -x Claude >/dev/null 2>&1; echo "rc=$?"', timeout=60)
        rc = parse_kv(res.out).get('rc', '')
        running = rc == '0'
        if rc not in ('0', '1'):
            self.fail(EXIT_REFUSED, 'The Claude app of the server cannot be checked (pgrep answered %r). '
                                    'Nothing was changed.' % (rc or res.text[-200:]))
        if not running:
            say('  Claude app on the server: not running.')
            return
        text = ('The Claude app is running for %s on the server. --desktop writes into its data, so the app '
                'must be closed first.\n'
                '  This script never closes it: the app carries Remote Control for every conversation, and '
                'closing it ends those connections until it starts again.\n'
                '  Close it yourself when that is fine for you: on the server choose Claude > Quit Claude, or '
                'run on the server:  osascript -e \'tell application "Claude" to quit\'\n'
                '  Then run this command again. After the move, start the app again (open -a Claude).'
                % self.info.user)
        if refuse:
            self.fail(EXIT_REFUSED, text)
        warn('(dry run) ' + text.split('\n')[0] + ' A real run with --desktop would stop here.')

    def push_step(self):
        a = self.args
        root = os.path.abspath(os.path.expanduser(a.source_root))
        script = PUSH_SCRIPT
        comp = re.sub(r'[^a-z0-9-]', '-', (platform.node() or 'mac').lower().split('.')[0]) or 'mac'
        tag = 'transfer/%s-%s' % (comp, time.strftime('%Y%m%d-%H%M'))
        argv = ['bash', script, '--root', root, '--tag', tag]
        if a.execute:
            argv.append('--execute')
        argv += self.only
        env = dict(os.environ)
        env['GIT_TERMINAL_PROMPT'] = '0'
        env['GCM_INTERACTIVE'] = 'never'
        env.setdefault('GIT_SSH_COMMAND', 'ssh -o BatchMode=yes')
        say('Push to GitHub (%s) ...' % ('real' if a.execute else 'dry run'))
        res = run_local(argv, env=env, timeout=900)
        pushed = kept = failed = 0
        blocked, skipped, unreachable, behind = [], [], [], []
        for line in res.out.splitlines():
            if line.startswith('RESULT pushed '):
                pushed += 1
            elif line.startswith('RESULT kept '):
                kept += 1
            elif line.startswith('RESULT failed '):
                failed += 1
            elif line.startswith('RESULT blocked '):
                blocked.append(line[len('RESULT blocked '):])
            elif line.startswith('RESULT unreachable '):
                unreachable.append(line[len('RESULT unreachable '):])
                failed += 1
            elif line.startswith('RESULT behind '):
                behind.append(line[len('RESULT behind '):])
                failed += 1
            elif line.startswith('RESULT skipped '):
                skipped.append(line[len('RESULT skipped '):])
        self.push = {'tag': tag, 'pushed': pushed, 'kept': kept, 'failed': failed, 'code': res.code,
                     'blocked': blocked, 'skipped': skipped}
        # every line: nothing goes to GitHub that this list does not show
        for line in res.out.splitlines():
            say('  ' + line)
        if unreachable:
            warn('GitHub did not answer for: %s. Nothing of these projects was listed or pushed.' % ', '.join(unreachable))
        if behind:
            warn('GitHub has newer commits than this Mac for: %s, and they could not be downloaded. Nothing of these '
                 'projects was listed or pushed. Run git fetch there (git 2.29 or newer).' % ', '.join(behind))
        if blocked:
            warn('NOT pushed, a .env file is inside commits that GitHub does not have: %s' % ', '.join(blocked))
        if res.code != 0 or failed:
            warn('the push step had a problem (exit %s, failed %d). The move of the conversations goes on.%s'
                 % (res.code, failed, ('\n' + res.err[-500:]) if res.err else ''))

    def export_step(self):
        a = self.args
        info = self.info
        pkg = self.local_path('pkg')
        argv = [sys.executable, EXPORTER,
                '--target-style', 'posix', '--target-user', info.user, '--target-home', info.home,
                '--target-root', info.root, '--source-root', os.path.expanduser(a.source_root),
                '--execute', '--staging-only', '--staging-dir', pkg,
                '--report', self.local_path('export-report.md')]
        for name in self.only:
            argv += ['--only', name]
        argv += list(a.export_arg)
        env = dict(os.environ)
        env['PYTHONIOENCODING'] = 'utf-8'
        say('')
        say('Export on this Mac into a private temp folder ...')
        res = run_local(argv, env=env)
        if res.out.strip():
            for line in res.out.rstrip().splitlines():
                say('  | ' + line)
        if res.code != 0 or not os.path.isfile(os.path.join(pkg, 'manifest.json')):
            if res.err.strip():
                say(res.err.strip()[-1500:])
            self.fail(EXIT_EXPORT, 'The export failed (exit %s). Nothing was copied to the server.' % res.code)
        try:
            with open(os.path.join(pkg, 'manifest.json'), 'rb') as f:
                self.manifest = json.loads(f.read().decode('utf-8-sig'))
        except (OSError, ValueError) as exc:
            self.fail(EXIT_EXPORT, 'The manifest of the package cannot be read: %s' % exc)

    def copy_step(self):
        info = self.info
        self.job = make_job_id()
        self.rd = '%s/%s/%s' % (info.home.rstrip('/'), TRANSFER_DIR, self.job)
        if not self.job_dir_ok():
            self.fail(EXIT_COPY, 'The folder name of the job is not valid: %s' % self.rd)
        say('')
        say('Copy to the server: %s' % self.rd)
        # plain mkdir on the job folder: it refuses when the folder exists (never reused, never mixed)
        res = self.t.sh('mkdir -p "$1" && mkdir -m 700 "$2"', '%s/%s' % (info.home.rstrip('/'), TRANSFER_DIR), self.rd,
                        timeout=60)
        if res.code != 0:
            self.fail(EXIT_COPY, 'The job folder could not be made on the server (it may exist already): %s'
                      % res.text[-500:])
        self.remote_created = True
        kinds = [f.get('kind') for f in (self.manifest or {}).get('files', [])]
        say('Sending to %s: %d conversations and %d .env files%s ...' % (
            self.args.host, kinds.count('transcript'), kinds.count('env'),
            '' if self.args.execute else ' (for the test import; removed again at the end)'))
        res = self.t.put(self.local_path('pkg'), self.rd + '/', recursive=True)
        if res.code == 0:
            res = self.t.put(IMPORTER, self.remote_path('import-from-windows.py'))
        if res.code != 0:
            self.fail(EXIT_COPY, 'The copy to the server failed: %s' % res.text[-500:])

    def remove_local_pkg(self):
        if not self.tmp:
            return
        pkg = self.local_path('pkg')
        if os.path.lexists(pkg):
            self.local_pkg_removed = remove_tree(pkg)
            if not self.local_pkg_removed:
                warn('The local copy of the package could NOT be removed (it holds .env files in clear form): '
                     + pkg)
        elif self.local_pkg_removed is None:
            self.local_pkg_removed = True

    def importer_flags(self, mode):
        a = self.args
        flags = ['--home', self.info.home, '--backup', 'projects']
        if a.execute and mode == 'execute':
            flags.append('--execute')
        if a.desktop:
            flags += ['--desktop', a.desktop]
        return flags

    def import_step(self, mode):
        """The importer on the server. mode: dryrun or execute. Prints the report; stops on an error."""
        name = 'import-' + mode
        # The pid file lets a stopped run see that the importer is still alive on the server (ssh without a
        # terminal does not stop it). exec: the pid is the one of the importer, and the exit code is its own.
        script = ('cd "$1" || exit 90; PY="$2"; REP="$3"; OUT="$4"; PID="$5"; shift 5; rm -f "$REP" "$REP.json" "$OUT" "$PID"; '
                  'echo $$ > "$PID"; '
                  'exec "$PY" import-from-windows.py pkg --report "$REP" --summary "$REP.json" "$@" < /dev/null > "$OUT" 2>&1')
        say('')
        say('Importer on the server: %s ...' % ('DRY RUN' if mode == 'dryrun' else 'REAL RUN'))
        res = self.t.sh(script, self.rd, self.info.python_path, name + '.md', name + '.out', name + '.pid',
                        *self.importer_flags(mode))
        code = res.code
        self.drop_pid(name + '.pid')
        report_local = self.local_path(name + '.md')
        out_local = self.local_path(name + '.out')
        got = self.t.get(self.remote_path(name + '.md'), report_local)
        self.t.get(self.remote_path(name + '.out'), out_local)
        report = ''
        if got.code == 0 and os.path.isfile(report_local):
            with open(report_local, 'rb') as f:
                report = f.read().decode('utf-8', 'replace')
        if code != 0:
            tail = ''
            if os.path.isfile(out_local):
                with open(out_local, 'rb') as f:
                    tail = f.read().decode('utf-8', 'replace')[-3000:]
            self.fail(EXIT_IMPORT, 'The importer on the server failed (exit %s).\n%s%s'
                      % (code, tail, ('\n' + res.text[-500:]) if res.text and not tail else ''))
        if not report:
            self.fail(EXIT_IMPORT, 'The report of the importer could not be fetched: %s' % got.text[-300:])
        say(report.rstrip())
        data = {'report': report, 'parsed': parse_import_report(report)}
        data['parsed']['summary'] = self.fetch_json(name + '.md.json')
        if mode == 'dryrun':
            self.dry_import = data
        else:
            self.exec_import = data

    def fetch_json(self, name):
        """A small JSON file of the job folder on the server ({} when it cannot be read)."""
        local = self.local_path(name)
        if self.t.get(self.remote_path(name), local).code != 0:
            return {}
        try:
            with open(local, 'rb') as f:
                doc = json.loads(f.read().decode('utf-8'))
        except (OSError, ValueError):
            return {}
        return doc if isinstance(doc, dict) else {}

    def grown_sessions(self):
        """Conversations written to on this Mac after the package was made: those messages are not on the server."""
        root = '~/.claude/projects'
        for x in self.args.export_arg:
            if x.startswith('--projects-root='):
                root = x.split('=', 1)[1]
        root = os.path.expanduser(root)
        out = []
        for f in (self.manifest or {}).get('files', []):
            parts = str(f.get('path', '')).split('/')
            if f.get('kind') != 'transcript' or len(parts) != 3:
                continue
            try:
                path, size = os.path.join(root, parts[1], parts[2]), int(f.get('bytes', -1))
                if os.path.getsize(path) != size and not only_quiet_lines_after(path, size):
                    out.append(parts[2][:-len('.jsonl')])
            except (FileNotFoundError, NotADirectoryError):
                continue                                # gone here: the server has the copy of the package
            except (OSError, ValueError):
                out.append(parts[2][:-len('.jsonl')])   # there, but nobody can say whether it changed
        return out

    def verify_step(self):
        ids = []
        for f in (self.manifest or {}).get('files', []):
            if f.get('kind') != 'transcript':
                continue
            parts = str(f.get('path', '')).split('/')
            if len(parts) == 3 and parts[2].endswith('.jsonl'):
                ids.append(parts[2][:-len('.jsonl')])
        say('')
        say('Verify on the server (read only): %d conversations ...' % len(ids))
        bad = [i for i in ids if not ID_RX.match(i)]
        if bad or not ids:
            self.verify = {'ok': False, 'why': 'no valid conversation ids' if not bad else 'bad id: %r' % bad[0],
                           'checked': 0, 'list': []}
            warn('verify: ' + self.verify['why'])
            return
        res = self.t.put(VERIFIER, self.remote_path('verify-transfer.py'))
        if res.code != 0:
            self.verify = {'ok': False, 'why': 'the verifier could not be copied: ' + res.text[-200:], 'checked': 0,
                           'list': []}
            warn('verify: ' + self.verify['why'])
            return
        allok, items = True, []
        projects = self.info.home.rstrip('/') + '/.claude/projects'
        for i in range(0, len(ids), VERIFY_CHUNK):
            chunk = ids[i:i + VERIFY_CHUNK]
            # --package: each conversation is also compared with its copy in the package (not updated?).
            script = ('cd "$1" || exit 90; "$2" verify-transfer.py --root "$3" --projects "$4" --ids "$5" --package pkg '
                      '< /dev/null > verify.json 2> verify.err; echo "exit=$?"')
            res = self.t.sh(script, self.rd, self.info.python_path, self.info.root, projects, ','.join(chunk))
            local = self.local_path('verify.json')
            if os.path.lexists(local):
                os.remove(local)
            got = self.t.get(self.remote_path('verify.json'), local)
            doc = None
            if got.code == 0:
                try:
                    with open(local, 'rb') as f:
                        doc = json.loads(f.read().decode('utf-8'))
                except (OSError, ValueError):
                    doc = None
            if not doc:
                allok = False
                items.extend({'id': c, 'found': False, 'ok': False} for c in chunk)
                continue
            allok = allok and bool(doc.get('ok'))
            items.extend(doc.get('list', []))
        stale = [x.get('id') for x in items if x.get('notUpdated')]
        self.verify = {'ok': allok, 'why': '', 'checked': len(items), 'list': items, 'notUpdated': stale}
        self.t.run(['rm', '-f', self.remote_path('verify-transfer.py'), self.remote_path('verify.json'),
                    self.remote_path('verify.err')], timeout=60)
        good = sum(1 for x in items if x.get('ok'))
        say('  %d of %d conversations are present and readable.' % (good, len(items)))
        for x in items:
            if x.get('notCompared'):
                say('  PROBLEM: %s could not be compared with the package' % x.get('id'))
            elif not x.get('ok'):
                say('  PROBLEM: %s found=%s bad lines=%s missing parents=%s cwd inside=%s' % (
                    x.get('id'), x.get('found'), x.get('bad'), x.get('missingParents'), x.get('cwdInside')))
            elif x.get('notUpdated'):
                warn('NOT UPDATED: %s: the server had this conversation already, and %s messages of this Mac '
                     'are NOT there (server %s lines, this Mac %s lines). Keep it on this Mac.'
                     % (x.get('id'), x.get('missingMessages'), x.get('lines'), x.get('packageLines')))

    # -- files outside git --

    def files_step(self, place):
        synfiles = load_sibling('synfiles')
        a = self.args
        info = self.info
        self.files_error = ''
        wanted = set(n.lower() for n in self.only)
        projects = []
        for p in (self.manifest or {}).get('projects', []):
            name = p.get('name', '')
            if wanted and name.lower() not in wanted:
                continue
            projects.append({'name': name, 'path': os.path.join(os.path.expanduser(a.source_root), name),
                             'target': p.get('targetPath', '')})
        say('')
        say('Files outside git (%s): listing %d project folders ...' % ('copy' if place else 'plan only', len(projects)))
        flist = synfiles.new_files_list(projects, norm_name(socket.gethostname()) or 'mac')
        say('  %d files, %s' % (flist.files, human_bytes(flist.bytes)))
        list_path = self.local_path('files-local.json')
        if os.path.lexists(list_path):
            os.remove(list_path)
        with open(list_path, 'w', encoding='ascii', newline='\n') as f:
            f.write(flist.json)
        side_base = '%s/synedria-files/%s' % (info.home.rstrip('/'), self.job)
        side = '%s/%s' % (side_base, make_job_id())
        if not plain_path(side):
            self.files_error = 'bad side folder ' + side
            return
        for local, remote in ((list_path, 'files-local.json'), (RECEIVER, 'receive-files.py')):
            res = self.t.put(local, self.remote_path(remote))
            if res.code != 0:
                self.files_error = 'copy failed: ' + res.text[-200:]
                return
        script = ('cd "$1" || exit 90; PY="$2"; rm -f files-plan.json files-need.txt files-plan.pid; '
                  'echo $$ > files-plan.pid; '
                  'exec "$PY" receive-files.py plan --list files-local.json --side "$3" --out files-plan.json '
                  '--need files-need.txt < /dev/null > files-plan.out 2>&1')
        res = self.t.sh(script, self.rd, info.python_path, side_base)
        self.drop_pid('files-plan.pid')
        plan_local = self.local_path('files-plan.json')
        need_local = self.local_path('files-need.txt')
        for n in ('files-plan.json', 'files-need.txt', 'files-plan.out'):
            self.t.get(self.remote_path(n), self.local_path(n))
        if res.code != 0 or not os.path.isfile(need_local) or not os.path.isfile(plan_local):
            self.files_error = 'the plan on the server failed'
            self.remove_remote_sub('receive-files.py')
            return
        with open(plan_local, 'rb') as f:
            plan = json.loads(f.read().decode('utf-8'))
        need = []
        with open(need_local, 'r', encoding='ascii') as f:
            for line in f:
                line = line.strip()
                if line.isdigit() and int(line) < len(flist.full):
                    need.append(int(line))
        self.files_dry = plan
        say('  The server lacks %d files (%s).' % (len(need), human_bytes(plan.get('needBytes', 0))))
        for pr in plan.get('projects', []):
            c = pr.get('counts', {})
            say('  %s: same %d, new %d, differs %d, no folder %d, denied %d, linked %d, left out (.env) %d, nested repos %d'
                % (pr.get('name'), c.get('same', 0), c.get('new', 0), c.get('differs', 0), c.get('noFolder', 0),
                   c.get('denied', 0), c.get('linked', 0), pr.get('envLeftOut', 0), len(pr.get('nested', []))))
        if not place:
            self.remove_remote_sub('receive-files.py')
            return
        self.files_place(synfiles, flist, need, side, plan)

    def files_place(self, synfiles, flist, need, side, plan):
        stage = self.local_path('files')
        total = 0
        for k in need:
            try:
                total += os.path.getsize(flist.full[k])
            except OSError:
                pass
        try:
            free = shutil.disk_usage(self.tmp).free
        except OSError:
            free = -1
        if 0 <= free < total + 1073741824:
            self.files_error = 'not enough free space here for %s of copies' % human_bytes(total)
            self.remove_remote_sub('receive-files.py')
            return
        os.makedirs(stage, mode=0o700)
        self.local_files_removed = False
        try:
            failed = 0
            for k in need:
                try:
                    synfiles.copy_new_file(flist.full[k], os.path.join(stage, str(k)))
                except OSError as exc:
                    failed += 1
                    if failed <= 20:
                        say('  not copied (%s): %s' % (exc.__class__.__name__, flist.full[k]))
            if failed:
                say('  %d files could not be read; the server reports them as missing.' % failed)
            res = self.t.put(stage, self.rd + '/', recursive=True)
            if res.code != 0:
                self.files_error = 'copy failed: ' + res.text[-200:]
                self.remove_remote_sub('files')
                self.remove_remote_sub('receive-files.py')
                return
        finally:
            self.local_files_removed = remove_tree(stage)
            if not self.local_files_removed:
                warn('The local copies of the files could NOT be removed: ' + stage)
        script = ('cd "$1" || exit 90; PY="$2"; rm -f files-result.json files-place.pid; echo $$ > files-place.pid; '
                  'exec "$PY" receive-files.py place --list files-local.json --side "$3" --staging files '
                  '--out files-result.json < /dev/null > files-place.out 2>&1')
        res = self.t.sh(script, self.rd, self.info.python_path, side)
        self.drop_pid('files-place.pid')
        result_local = self.local_path('files-result.json')
        self.t.get(self.remote_path('files-result.json'), result_local)
        self.remove_remote_sub('files')
        self.remove_remote_sub('receive-files.py')
        doc = None
        if res.code == 0 and os.path.isfile(result_local):
            try:
                with open(result_local, 'rb') as f:
                    doc = json.loads(f.read().decode('utf-8'))
            except (OSError, ValueError):
                doc = None
        if not doc:
            self.files_error = 'the placing on the server failed'
            return
        self.files_result = doc
        self.files_result['side'] = side
        say('  Placing: %s' % ('ok' if doc.get('ok') else 'PROBLEMS'))
        for pr in doc.get('projects', []):
            c = pr.get('counts', {})
            say('  %s: placed %d, side folder %d, same %d, missing %d, changed %d, errors %d'
                % (pr.get('name'), c.get('placed', 0), c.get('side', 0), c.get('same', 0), c.get('missing', 0),
                   c.get('changed', 0), c.get('error', 0)))
        if not doc.get('ok'):
            self.files_error = 'some files were not placed (see above)'

    # -- removing our own copies on the server --

    def remove_remote_sub(self, name):
        if not self.remote_created or name not in REMOTE_NAMES or not self.job_dir_ok():
            return False
        res = self.t.run(['rm', '-rf', '--', self.remote_path(name)], timeout=300)
        return res.code == 0

    def remote_pids_alive(self):
        """The pids (strings) of the processes of this job that still run on the server (the pid files that the
        importer and receive-files.py steps write into the job folder). None: could not be found out."""
        # A pid that is alive keeps the job only when it is still the importer or receive-files.py: after a
        # long time the number can belong to another program. ps cannot be run: the safe side, keep the job.
        script = ('for f in "$1"/*.pid; do [ -f "$f" ] || continue; p=$(cat "$f" 2>/dev/null); '
                  'case "$p" in ""|*[!0-9]*) continue;; esac; kill -0 "$p" 2>/dev/null || continue; '
                  'command -v ps >/dev/null 2>&1 || { echo "unknown=$p"; continue; }; '
                  'c=$(ps -p "$p" -o command= 2>/dev/null); '
                  'case "$c" in *import-from-windows.py*|*receive-files.py*) echo "alive=$p";; esac; done; '
                  'echo checked')
        res = self.t.sh(script, self.rd, timeout=CLEANUP_TIMEOUTS[0])
        if res.code != 0 or 'checked' not in res.out.split() or 'unknown=' in res.out:
            return None
        return [l[len('alive='):] for l in res.out.splitlines() if l.startswith('alive=')]

    def drop_pid(self, name):
        """After a normal end of a remote step its pid file is not needed any more."""
        if self.remote_created and self.job_dir_ok():
            self.t.run(['rm', '-f', '--', self.remote_path(name)], timeout=CLEANUP_TIMEOUTS[3])

    def remove_remote_job(self):
        """The whole job folder (our own copies and reports). Then the empty transfer folder, if it is empty.
        Runs once (also when it kept the folder): the second call, from the last finally, does nothing."""
        if self.cleanup_done or not self.remote_created or not self.job_dir_ok():
            return self.remote_removed
        self.cleanup_done = True
        minutes = (sum(CLEANUP_TIMEOUTS) + 59) // 60
        say('Cleaning up on the server (this can take up to %d minutes if the server answers slowly) ...' % minutes)
        manual = 'ssh %s %s' % (shlex.quote(self.args.host), shlex.quote('rm -rf ' + shlex.quote(self.rd)))
        # A stopped run (Ctrl+C, a signal, a lost connection) can leave the importer running on the server:
        # ssh without a terminal does not stop it. Its folder must not be removed under it.
        alive = self.remote_pids_alive()
        if alive is None or alive:
            self.remote_removed = False
            why = ('the importer of this job is still running on the server (pid %s)' % ', '.join(alive)) if alive else \
                'the server could not be asked in time whether the importer still runs'
            warn('The job folder on the server was NOT removed, because %s: %s\n'
                 '  It holds .env files in clear form. When the importer has ended, remove it with:\n  %s'
                 % (why, self.rd, manual))
            return False
        res = self.t.run(['rm', '-rf', '--', self.rd], timeout=CLEANUP_TIMEOUTS[1])
        self.t.run(['rmdir', os.path.dirname(self.rd)], timeout=CLEANUP_TIMEOUTS[2])
        gone = self.t.sh('[ ! -e "$1" ] && echo gone', self.rd, timeout=CLEANUP_TIMEOUTS[3])
        self.remote_removed = (res.code == 0 and 'gone' in gone.out)
        if self.remote_removed:
            self.remote_created = False
        else:
            warn('The copy on the server was NOT removed (it holds .env files in clear form): %s\n'
                 '  Remove it yourself with:\n  %s' % (self.rd, manual))
        return self.remote_removed

    # -- the end --

    def not_moved_lines(self, parsed, execute):
        """The section "What was NOT transferred": every line is a fact with a number."""
        L = []
        nm = (self.manifest or {}).get('notMoved') or {}
        m, k = int(nm.get('rootSessions') or 0), int(nm.get('otherSessions') or 0)
        if m or k:
            L.append('  - Conversations not transferred: %d (opened in the folder %s itself: %d; in other folders: %d). '
                     'They belong to no project of that folder and stay on this Mac.' % (m + k, nm.get('root', ''), m, k))
        for line in (parsed or {}).get('envNotPlaced', []):
            L.append('  - ' + line)
        stale = (self.verify or {}).get('notUpdated') or []
        if execute and stale:
            L.append('  - Not updated on the server (older copy there): %d conversations: %s' % (len(stale), ', '.join(stale)))
        if execute and self.grown:
            L.append('  - Written on this Mac after the package was made (those messages are only here): %d conversations: %s'
                     % (len(self.grown), ', '.join(self.grown)))
        s = (parsed or {}).get('summary') or {}
        if not execute and s.get('differentConversations'):
            L.append('  - Already on the server with other content, not updated: %d conversations: %s'
                     % (len(s['differentConversations']), ', '.join(s['differentConversations'])))
        for key, what in (('differentFiles', 'Files of the history (memory, tool results)'), ('envDifferent', '.env files')):
            rows = ['%s: %s' % (x.get('project'), x.get('path')) for x in s.get(key) or []]
            if rows:
                L.append('  - %s already on the server with other content, left as they are there: %d (%s%s)'
                         % (what, len(rows), '; '.join(rows[:20]), ' ...' if len(rows) > 20 else ''))
        if self.push and self.push.get('blocked'):
            L.append('  - Not pushed, a .env file is inside the commits: ' + ', '.join(self.push['blocked']))
        if self.push and self.push.get('skipped'):
            L.append('  - Not checked and not pushed (stash, no git, no branch, over 50 MB): ' + '; '.join(self.push['skipped']))
        if not L:
            return []
        return ['What was NOT transferred:'] + L

    def finish_dry_run(self):
        say('')
        self.remove_remote_job()
        left = self.not_moved_lines((self.dry_import or {}).get('parsed'), False)
        if left:
            say('\n'.join(left))
            say('')
        say('This was a DRY RUN. Nothing was imported on the server.')
        say('The package on the server was %s.' % ('removed' if self.remote_removed else 'NOT removed'))
        cmd = [a for a in self.argv]
        # the report file of this run exists now: a real run needs a new name
        cmd = self.strip_option(cmd, '--report')
        say('To do the real move, run:')
        say('  ' + ' '.join(shlex.quote(x) for x in ['python3', os.path.abspath(__file__)] + cmd + ['--execute']))
        if self.args.report:
            say('(add --report NEW-FILE to keep the report of the real run)')
        if self.args.report:
            self.write_report(self.dry_import['report'])

    @staticmethod
    def strip_option(argv, opt):
        out, skip = [], False
        for x in argv:
            if skip:
                skip = False
                continue
            if x == opt:
                skip = True
                continue
            if x.startswith(opt + '='):
                continue
            out.append(x)
        return out

    def finish_execute(self):
        self.grown = self.grown_sessions()
        self.remove_remote_job()
        text = self.final_report()
        say('')
        say(text)
        if self.args.report:
            self.write_report(self.exec_import['report'] + '\n\n' + text)

    def write_report(self, text):
        path = os.path.abspath(self.args.report)
        try:
            with open(path, 'x', encoding='utf-8', newline='\n') as f:
                f.write(text.rstrip() + '\n')
            say('Report written: ' + path)
        except OSError as exc:
            warn('the report file could not be written: %s' % exc)

    def final_report(self):
        m = self.manifest or {}
        files = m.get('files', [])
        convs = sum(1 for f in files if f.get('kind') == 'transcript')
        nbytes = sum(int(f.get('bytes', 0)) for f in files)
        parsed = (self.exec_import or {}).get('parsed', {})
        names = [p.get('name', '') for p in m.get('projects', [])]
        L = ['== Final report ==',
             'Server: %s@%s, home %s' % (self.info.user, self.info.name, self.info.home),
             'Projects: %d (%s)' % (len(names), ', '.join(names)),
             'Conversations: %d, files in the package: %d, size: %s (%d bytes)' % (convs, len(files), human_bytes(nbytes), nbytes)]
        if parsed.get('totals'):
            L.append(parsed['totals'])
        if parsed.get('unmapped'):
            L.append('Paths with no row in the path map (left as they are): ' + '; '.join(parsed['unmapped']))
        else:
            L.append('Paths with no row in the path map: none')
        if self.args.desktop:
            L.append('Desktop records: ' + ('; '.join(parsed.get('desktop', [])) or 'no information in the report'))
        else:
            L.append('Desktop records: not asked (no --desktop)')
        L.append('Backup folder on the server: ' + (parsed.get('backup') or ('none made (%s)' % (parsed.get('backupNote') or 'see the report above'))))
        if parsed.get('desktopBackup'):
            L.append('Backup of the Claude Desktop records folder: ' + parsed['desktopBackup'])
        v = self.verify or {}
        stale = v.get('notUpdated') or []
        only_stale = bool(stale) and all(x.get('ok') for x in v.get('list', []))
        L.append('Verify: %s (%d conversations checked)' % ('OK' if v.get('ok') else (
            'NOT UPDATED' if only_stale else 'PROBLEM' + (' - ' + v['why'] if v.get('why') else '')), v.get('checked', 0)))
        if stale:
            L.append('NOT updated on the server: %d conversations. The server had them already from an earlier move, '
                     'and the importer never writes over a file, so the newer messages of this Mac are NOT there. '
                     'Do not archive or delete them here: %s' % (len(stale), ', '.join(stale)))
        if self.args.files:
            if self.files_error:
                L.append('Files outside git: PROBLEM - ' + self.files_error)
            elif self.files_result:
                tot = {}
                for pr in self.files_result.get('projects', []):
                    for k, n in pr.get('counts', {}).items():
                        tot[k] = tot.get(k, 0) + n
                L.append('Files outside git: placed %d, side folder %d, same %d (side folder: %s)'
                         % (tot.get('placed', 0), tot.get('side', 0), tot.get('same', 0), self.files_result.get('side')))
            else:
                L.append('Files outside git: not done')
        if self.push:
            L.append('Push: tag %s, pushed %d, kept %d, failed %d' % (self.push['tag'], self.push['pushed'],
                                                                      self.push['kept'], self.push['failed']))
            if self.push.get('blocked'):
                L.append('Push: NOT pushed (a .env file is inside the commits): ' + ', '.join(self.push['blocked']))
            if self.push.get('skipped'):
                L.append('Push: NOT checked and NOT pushed (stash, no git, no branch, over 50 MB): '
                         + '; '.join(self.push['skipped']))
        L.extend(self.not_moved_lines(parsed, True))
        L.append('Package copies removed: this Mac: %s; server: %s'
                 % ('yes' if self.local_pkg_removed and self.local_files_removed is not False else 'NO',
                    'yes' if self.remote_removed else 'NO'))
        L.append('')
        L.append('SHA-256 of every file of the package (hash  bytes  path in the package):')
        for f in files:
            L.append('  %s  %s  %s' % (f.get('sha256'), f.get('bytes'), f.get('path')))
        L.append('')
        days = self.info.cleanup_days()
        if days is None or days < MIN_CLEANUP_DAYS:
            L.append('WARNING: before you open Claude Code on the server, set "cleanupPeriodDays": 3650 in '
                     '~/.claude/settings.json there. Otherwise Claude Code deletes the old conversations that were moved.')
            L.append('')
        L.append('Next steps:')
        L.append('  - Open a moved conversation on the server (claude --resume), or from the phone with Remote Control.')
        if self.args.desktop:
            L.append('  - Start the Claude app on the server again (open -a Claude) and look at the sidebar.')
        L.append('  - Run the same command again: it should find nothing new (same files are skipped).')
        L.append('  - The backup folder above has the state of ~/.claude/projects before the move. Keep it for a while.')
        return '\n'.join(L)

    def exit_code(self):
        if self.remote_removed is False or self.local_pkg_removed is False or self.local_files_removed is False:
            return EXIT_LEFT
        if self.args.execute and self.verify is not None and not self.verify.get('ok'):
            v = self.verify
            if v.get('notUpdated') and all(x.get('ok') for x in v.get('list', [])):
                return EXIT_NOT_UPDATED
            return EXIT_VERIFY
        if self.grown:
            return EXIT_NOT_UPDATED
        if self.args.files and self.files_error:
            return EXIT_FILES
        return EXIT_OK


# ---------------------------------------------------------------------------
# --check
# ---------------------------------------------------------------------------

def do_check(transport, args):
    say('Server check on %s ...' % args.host)
    info, res = probe(transport, args.root, 'full')
    if info is None:
        connect_failure(res, args.host)
        say('')
        say(render_check([('FAIL', 'SSH login', (res.text or 'no answer')[-200:].replace('\n', ' '))]))
        return EXIT_SERVER
    rows = evaluate_check(info)
    text = cleanup_warning(info)
    say('')
    say(render_check(rows))
    if text:
        say('')
        warn(text)
    left = leftover_warning(info, args.host)
    if left:
        say('')
        warn(left)
    fails = sum(1 for r in rows if r[0] == 'FAIL')
    warns = sum(1 for r in rows if r[0] == 'WARN')
    say('')
    say('%d FAIL, %d WARN. This script changed nothing on the server. Claude Code can update its own settings file when it is asked.' % (fails, warns))
    return EXIT_SERVER if fails else EXIT_OK


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

class ArgError(Exception):
    pass


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        raise ArgError(message)


def build_parser():
    p = _Parser(prog='move-to-server.py', description=(
        'Move the Claude Code conversations of this Mac to a Mac server over SSH. '
        'Default is a dry run: the package is copied to the server, checked there and removed again; '
        'nothing is imported. Key or agent authentication only (no password is asked).'))
    p.add_argument('--host', required=True, metavar='USER@HOST',
                   help='the server, as for ssh: user@macmini.local, or a name from ~/.ssh/config')
    p.add_argument('--only', action='append', default=[], metavar='NAMES',
                   help='only these projects (folder names under the source root; commas allowed)')
    p.add_argument('--execute', action='store_true', help='do the real import (default: dry run)')
    p.add_argument('--desktop', metavar='all|NAME[,NAME...]', default=None,
                   help='also import the Claude Desktop records. The Claude app on the server must be closed '
                        '(this script never closes it)')
    p.add_argument('--files', action='store_true',
                   help='also the files outside git (untracked and ignored files; never over an existing file)')
    p.add_argument('--push', action='store_true',
                   help='first push unsaved work to transfer/... branches on GitHub (scripts/transfer/push-transfer-branches.sh)')
    p.add_argument('--check', action='store_true',
                   help='print the state of the server (power, FileVault, login, Python, Claude Code); the script changes nothing there')
    p.add_argument('--report', metavar='FILE', default='', help='also write the report to this NEW file (Markdown)')
    p.add_argument('--root', metavar='DIR', default='',
                   help='the folder of the projects on the server (default: ~/dev there)')
    p.add_argument('--source-root', metavar='DIR', default='~/dev',
                   help='the folder of the projects on this Mac (default: ~/dev)')
    p.add_argument('--allow-local', action='store_true',
                   help='allow --execute when --host is this very Mac and user (refused by default)')
    p.add_argument('--export-arg', action='append', default=[], metavar='ARG',
                   help='advanced: one more source-side option for the exporter, written --export-arg=--name=value '
                        '(only source-root-as, projects-root, projects-root-as, desktop-dir, source-home, '
                        'source-user, source-computer, source-os, name-map, map-file)')
    return p


# --export-arg may only set what describes THIS Mac. Everything else (the staging folder, the target, the
# report, --execute) is set by this script: a staging folder somewhere else would keep the clear .env copies.
EXPORT_ARG_OK = ('--source-root-as', '--projects-root', '--projects-root-as', '--desktop-dir', '--source-home',
                 '--source-user', '--source-computer', '--source-os', '--name-map', '--map-file')


def check_export_args(values):
    for v in values:
        name, eq, _val = v.partition('=')
        if name not in EXPORT_ARG_OK or not eq:
            raise ArgError('--export-arg takes --NAME=VALUE with NAME one of: %s (got %r)'
                           % (', '.join(o[2:] for o in EXPORT_ARG_OK), v))


def parse_args(argv):
    args = build_parser().parse_args(argv)
    check_export_args(args.export_arg)
    if not HOST_RX.match(args.host or ''):
        raise ArgError('--host must look like user@host or a name from ~/.ssh/config (letters, digits, . _ -)')
    if not valid_root(args.root):
        raise ArgError('--root must be an absolute folder or start with ~/ (no ".." and no control characters)')
    only = []
    for group in args.only:
        for part in group.split(','):
            if part.strip():
                only.append(part.strip())
    for name in only:
        if name.startswith('-'):
            raise ArgError('--only: a project name must not start with "-" (it would be read as an option): %s' % name)
    args.only_list = only
    if args.desktop is not None and (not args.desktop.strip() or any(ord(c) < 32 for c in args.desktop)
                                     or args.desktop.startswith('-')):
        raise ArgError('--desktop needs "all" or project names (not starting with "-")')
    if args.check and (args.execute or args.files or args.push or args.desktop is not None):
        raise ArgError('--check is only a check: do not combine it with --execute, --files, --push or --desktop')
    return args


def main(argv=None, transport=None):
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors='backslashreplace')
        except (AttributeError, ValueError, OSError):
            pass
    argv = list(sys.argv[1:] if argv is None else argv)
    try:
        args = parse_args(argv)
    except ArgError as exc:
        sys.stderr.write('ERROR: %s\n' % exc)
        return EXIT_ARGS
    except SystemExit as exc:               # --help
        return exc.code if isinstance(exc.code, int) else EXIT_OK
    t = transport if transport is not None else Transport(args.host)
    if args.check:
        return do_check(t, args)
    if args.execute and not args.allow_local and t.is_local():
        say('ERROR: --host %s is this very Mac and user. A real run is refused so that this Mac is not changed.'
            % args.host)
        say('Use --allow-local only if that is really what you want.')
        return EXIT_REFUSED
    run = Run(args, t, argv)
    run.only = args.only_list
    try:
        return run.go()
    except Stop as exc:
        if exc.message:
            say('ERROR: ' + exc.message)
        return exc.code
    except KeyboardInterrupt as exc:
        signo = getattr(exc, 'signo', int(signal.SIGINT))
        say('')
        say('STOPPED by signal %d. Cleaning up (the temp folder here, the job folder on the server) ...' % signo)
        return 128 + signo
    finally:
        ignore_signals()
        # the local temp folder holds clear copies (.env): removed on every way out, also after an error
        if run.tmp:
            gone = remove_tree(run.tmp)
            if not gone:
                warn('The temp folder could NOT be removed (it may hold .env files in clear form): ' + run.tmp)
        # a folder of this run on the server that is still there (an error, Ctrl+C): our own copy, removed
        try:
            if run.remote_created:
                run.remove_remote_job()
        except Exception:                                           # never hide the real error
            pass


if __name__ == '__main__':
    install_signal_handlers()
    sys.exit(main())
