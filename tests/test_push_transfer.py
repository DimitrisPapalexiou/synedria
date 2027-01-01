"""Tests of scripts/transfer/push-transfer-branches.sh on fake repositories (bare "origin" in a temp folder).

Checks: an unpushed branch and the uncommitted files of the main folder and of a worktree go to
transfer/<tag>/... on origin; main on origin, the working folders and the real index stay unchanged;
.env files never go into a snapshot; a second run keeps what is there (RESULT kept) and pushes nothing new.
Runs on Mac/Linux (bash and git on PATH). On Windows it is skipped: the app runs the script with Git Bash.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, 'scripts', 'transfer', 'push-transfer-branches.sh')


def git(cwd, *args):
    env = dict(os.environ, GIT_AUTHOR_NAME='t', GIT_AUTHOR_EMAIL='t@t', GIT_COMMITTER_NAME='t', GIT_COMMITTER_EMAIL='t@t')
    r = subprocess.run(['git', '-C', cwd] + list(args), capture_output=True, text=True, env=env)
    if r.returncode != 0:
        raise AssertionError('git %s failed: %s' % (' '.join(args), r.stderr))
    return r.stdout


@unittest.skipIf(sys.platform.startswith('win') or not shutil.which('bash') or not shutil.which('git'), 'Mac/Linux only')
class PushTransferBranches(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix='synpush-')
        self.origin = os.path.join(self.tmp, 'origin.git')
        self.root = os.path.join(self.tmp, 'projects')
        self.proj = os.path.join(self.root, 'proj')
        os.makedirs(self.root)
        subprocess.run(['git', 'init', '-q', '--bare', '-b', 'main', self.origin], check=True)
        subprocess.run(['git', 'clone', '-q', self.origin, self.proj], check=True, capture_output=True)
        git(self.proj, 'checkout', '-q', '-b', 'main')
        self.write('a.txt', 'one\n')
        self.write('.gitignore', 'ignored.log\n')
        git(self.proj, 'add', 'a.txt', '.gitignore')
        git(self.proj, 'commit', '-q', '-m', 'first')
        git(self.proj, 'push', '-q', '-u', 'origin', 'main')
        # A branch with one commit that origin does not have.
        git(self.proj, 'checkout', '-q', '-b', 'feature')
        self.write('b.txt', 'feature\n')
        git(self.proj, 'add', 'b.txt')
        git(self.proj, 'commit', '-q', '-m', 'feature work')
        git(self.proj, 'checkout', '-q', 'main')
        # A worktree with an uncommitted change and a .env.
        self.wt = os.path.join(self.proj, '.claude', 'worktrees', 'wt-one')
        git(self.proj, 'worktree', 'add', '-q', '-b', 'claude/wt-one', self.wt)
        with open(os.path.join(self.wt, 'a.txt'), 'a') as f:
            f.write('changed in the worktree\n')
        with open(os.path.join(self.wt, '.env'), 'w') as f:
            f.write('SECRET=1\n')
        # Main folder: one changed file, one new file, one ignored file, two .env files.
        with open(os.path.join(self.proj, 'a.txt'), 'a') as f:
            f.write('changed in main\n')
        self.write('new.txt', 'new\n')
        self.write('ignored.log', 'x\n')
        self.write('.env', 'SECRET=2\n')
        self.write('sub/.env.local', 'SECRET=3\n')
        self.status_before = git(self.proj, 'status', '--porcelain')
        self.head_before = git(self.proj, 'rev-parse', 'HEAD')

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def write(self, rel, text):
        p = os.path.join(self.proj, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'w') as f:
            f.write(text)

    def run_script(self, *extra):
        env = dict(os.environ, TMP=self.tmp, GIT_AUTHOR_NAME='t', GIT_AUTHOR_EMAIL='t@t', GIT_COMMITTER_NAME='t', GIT_COMMITTER_EMAIL='t@t')
        r = subprocess.run(['bash', SCRIPT, '--tag', 'transfer/test-1', '--root', self.root] + list(extra) + ['proj'],
                           capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r.stdout

    def remote_refs(self):
        out = subprocess.run(['git', '-C', self.origin, 'for-each-ref', '--format=%(refname)'], capture_output=True, text=True).stdout
        return set(out.split())

    def tree_files(self, ref):
        return set(git(self.origin, 'ls-tree', '-r', '--name-only', ref).split('\n')) - {''}

    def test_dry_run_pushes_nothing(self):
        out = self.run_script()
        self.assertIn('branch feature: 1 commits', out)
        self.assertNotIn('RESULT', out)
        self.assertEqual(self.remote_refs(), {'refs/heads/main'})

    def listed(self, out):
        rows = set()
        for line in out.splitlines():
            if line.startswith('LIST\t'):
                parts = line.split('\t')
                rows.add((parts[1], parts[2], parts[3]))
        return rows

    def test_work_without_a_commit_goes_up_when_git_has_no_name(self):
        cfg = os.path.join(self.tmp, 'gitconfig')
        with open(cfg, 'w') as f:
            f.write('[user]\n\tuseConfigOnly = true\n')
        env = dict((k, v) for k, v in os.environ.items() if not k.startswith('GIT_'))
        env.update(TMP=self.tmp, GIT_CONFIG_GLOBAL=cfg, GIT_CONFIG_NOSYSTEM='1')
        r = subprocess.run(['bash', SCRIPT, '--tag', 'transfer/test-1', '--root', self.root, '--execute', 'proj'],
                           capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn('RESULT failed', r.stdout)
        wip = [x for x in self.remote_refs() if '/wip/' in x]
        self.assertTrue(wip, r.stdout)
        who = subprocess.run(['git', '-C', self.origin, 'log', '-1', '--format=%an', wip[0]], capture_output=True, text=True).stdout.strip()
        self.assertEqual(who, 'Synedria transfer')
        self.assertEqual(open(cfg).read(), '[user]\n\tuseConfigOnly = true\n')

    def test_dry_run_lists_the_files_that_would_go(self):
        # The page shows this list next to the box "upload to GitHub" before anything is uploaded.
        rows = self.listed(self.run_script())
        self.assertIn(('proj', 'feature', 'b.txt'), rows)
        self.assertIn(('proj', 'wip/main', 'new.txt'), rows)
        self.assertIn(('proj', 'wip/main', 'a.txt'), rows)
        self.assertIn(('proj', 'wip/wt-one', 'a.txt'), rows)
        self.assertFalse([r for r in rows if '.env' in r[2] or r[2] == 'ignored.log'], rows)
        self.assertEqual(self.remote_refs(), {'refs/heads/main'})

    def test_env_inside_a_commit_blocks_the_branch(self):
        # A .env file inside a commit that origin does not have: the branch never goes to GitHub.
        git(self.proj, 'checkout', '-q', '-b', 'leaky')
        self.write('conf/.env', 'SECRET=4\n')
        git(self.proj, 'add', '-f', 'conf/.env')
        git(self.proj, 'commit', '-q', '-m', 'oops')
        git(self.proj, 'checkout', '-q', 'main')
        dry = self.run_script()
        self.assertIn('RESULT blocked transfer/test-1/leaky', dry)
        self.assertIn('ENV\tproj\tleaky\tconf/.env', dry)
        self.assertNotIn(('proj', 'leaky', 'conf/.env'), self.listed(dry))
        out = self.run_script('--execute')
        refs = self.remote_refs()
        self.assertNotIn('refs/heads/transfer/test-1/leaky', refs)
        self.assertIn('RESULT blocked transfer/test-1/leaky', out)
        self.assertNotIn('RESULT pushed transfer/test-1/leaky', out)
        # The other branch and the snapshots still go.
        self.assertIn('refs/heads/transfer/test-1/feature', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/main', refs)
        for ref in refs:
            self.assertNotIn('conf/.env', self.tree_files(ref), ref)

    def test_env_below_a_snapshot_blocks_the_snapshot(self):
        # The snapshot commit has HEAD as parent: a .env in the unpushed commits of HEAD would go up with it.
        self.write('.env.prod', 'SECRET=5\n')
        git(self.proj, 'add', '-f', '.env.prod')
        git(self.proj, 'commit', '-q', '-m', 'local only, with a secret')
        out = self.run_script('--execute')
        refs = self.remote_refs()
        self.assertIn('RESULT blocked transfer/test-1/wip/main', out)
        self.assertIn('RESULT blocked transfer/test-1/main', out)
        self.assertNotIn('refs/heads/transfer/test-1/wip/main', refs)
        self.assertNotIn('refs/heads/transfer/test-1/main', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/wt-one', refs)

    def test_work_that_is_not_uploaded_is_named(self):
        # stash and a detached worktree with own commits: the script does not upload them and says so.
        with open(os.path.join(self.proj, 'a.txt'), 'a') as f:
            f.write('stashed\n')
        git(self.proj, 'stash', 'push', '-q', '-m', 'keep', '--', 'a.txt')
        det = os.path.join(self.tmp, 'det')
        git(self.proj, 'worktree', 'add', '-q', '--detach', det)
        with open(os.path.join(det, 'd.txt'), 'w') as f:
            f.write('d\n')
        git(det, 'add', 'd.txt')
        git(det, 'commit', '-q', '-m', 'detached work')
        out = self.run_script()
        self.assertIn('RESULT skipped stash proj 1', out)
        self.assertIn('RESULT skipped detached proj/det 1', out)

    def test_execute(self):
        out = self.run_script('--execute')
        refs = self.remote_refs()
        self.assertIn('refs/heads/transfer/test-1/feature', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/main', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/wt-one', refs)
        self.assertIn('RESULT pushed transfer/test-1/feature', out)
        self.assertIn('RESULT pushed transfer/test-1/wip/main', out)
        self.assertIn('RESULT pushed transfer/test-1/wip/wt-one', out)
        self.assertNotIn('RESULT failed', out)
        main_files = self.tree_files('refs/heads/transfer/test-1/wip/main')
        self.assertIn('new.txt', main_files)
        self.assertNotIn('.env', main_files)
        self.assertNotIn('sub/.env.local', main_files)
        self.assertNotIn('ignored.log', main_files)
        self.assertFalse([f for f in main_files if f.startswith('.claude/')], main_files)
        self.assertNotIn('.env', self.tree_files('refs/heads/transfer/test-1/wip/wt-one'))
        self.assertIn('changed in main', git(self.origin, 'show', 'refs/heads/transfer/test-1/wip/main:a.txt'))
        self.assertIn('changed in the worktree', git(self.origin, 'show', 'refs/heads/transfer/test-1/wip/wt-one:a.txt'))
        # Nothing changed on origin main or in the working folders.
        self.assertEqual(git(self.origin, 'rev-parse', 'refs/heads/main'), self.head_before)
        self.assertEqual(git(self.proj, 'status', '--porcelain'), self.status_before)
        self.assertEqual(git(self.proj, 'rev-parse', 'HEAD'), self.head_before)
        # Second run: the snapshots are kept, the branch is already on origin (nothing to push).
        out2 = self.run_script('--execute')
        self.assertIn('RESULT kept transfer/test-1/wip/main', out2)
        self.assertNotIn('RESULT pushed', out2)
        self.assertNotIn('RESULT failed', out2)

    # ---- nothing may go up that the list did not show ----

    def uploaded(self):
        """Every file name inside the commits that origin got under transfer/ (all commits, not only the tips)."""
        names = set()
        for ref in self.remote_refs():
            if not ref.startswith('refs/heads/transfer/'):
                continue
            for c in git(self.origin, 'rev-list', ref, '--not', 'refs/heads/main').split():
                out = git(self.origin, 'diff-tree', '-r', '-m', '--root', '--no-commit-id', '--name-only', '-z', c)
                names |= set(x for x in out.split('\0') if x)
        return names

    def assert_all_uploaded_was_listed(self, dry):
        self.assertEqual(self.uploaded() - set(r[2] for r in self.listed(dry)), set())

    def test_detached_worktree_lists_its_commits(self):
        # The snapshot of a detached worktree has HEAD as parent: its commits go up with it, so they are listed.
        det = os.path.join(self.tmp, 'det')
        git(self.proj, 'worktree', 'add', '-q', '--detach', det)
        with open(os.path.join(det, 'credentials.json'), 'w') as f:
            f.write('{}\n')
        git(det, 'add', 'credentials.json')
        git(det, 'commit', '-q', '-m', 'detached')
        with open(os.path.join(det, 'note.txt'), 'w') as f:
            f.write('n\n')
        dry = self.run_script()
        self.assertIn(('proj', 'wip/det', 'note.txt'), self.listed(dry))
        self.assertIn(('proj', 'wip/det', 'credentials.json'), self.listed(dry))
        self.run_script('--execute')
        self.assertIn('credentials.json', self.uploaded())
        self.assert_all_uploaded_was_listed(dry)

    def merge_with(self, name, text):
        """Two branches and a merge commit that itself adds the file name (git log does not show it)."""
        git(self.proj, 'stash', 'push', '-q', '-u', '-m', 'aside')
        git(self.proj, 'stash', 'drop', '-q')
        git(self.proj, 'checkout', '-q', '-b', 'side')
        self.write('side.txt', 's\n')
        git(self.proj, 'add', 'side.txt')
        git(self.proj, 'commit', '-q', '-m', 'side')
        git(self.proj, 'checkout', '-q', '-b', 'merged', 'main')
        self.write('m.txt', 'm\n')
        git(self.proj, 'add', 'm.txt')
        git(self.proj, 'commit', '-q', '-m', 'm')
        git(self.proj, 'merge', '-q', '--no-ff', '--no-commit', 'side')
        self.write(name, text)
        git(self.proj, 'add', '-f', name)
        git(self.proj, 'commit', '-q', '-m', 'merge')

    def test_env_added_in_a_merge_commit_blocks_the_branch(self):
        self.merge_with('.env', 'SECRET=6\n')
        dry = self.run_script()
        self.assertIn('ENV\tproj\tmerged\t.env', dry)
        self.assertIn('RESULT blocked transfer/test-1/merged', dry)
        self.run_script('--execute')
        self.assertNotIn('refs/heads/transfer/test-1/merged', self.remote_refs())
        self.assertNotIn('.env', self.uploaded())

    def test_file_added_in_a_merge_commit_is_listed(self):
        self.merge_with('evil.txt', 'x\n')
        dry = self.run_script()
        self.assertIn(('proj', 'merged', 'evil.txt'), self.listed(dry))
        self.run_script('--execute')
        self.assertIn('evil.txt', self.uploaded())
        self.assert_all_uploaded_was_listed(dry)

    def test_merge_of_origin_main_with_an_old_env_is_not_blocked(self):
        # The .env is on GitHub already (origin/main has it): merging main brings nothing new.
        git(self.proj, 'stash', 'push', '-q', '-u', '-m', 'aside')
        git(self.proj, 'stash', 'drop', '-q')
        self.write('old/.env', 'X=1\n')
        git(self.proj, 'add', '-f', 'old/.env')
        git(self.proj, 'commit', '-q', '-m', 'env on main')
        git(self.proj, 'push', '-q', 'origin', 'main')
        git(self.proj, 'checkout', '-q', 'feature')
        git(self.proj, 'merge', '-q', '--no-edit', 'main')
        dry = self.run_script()
        self.assertNotIn('RESULT blocked', dry)
        self.assertNotIn(('proj', 'feature', 'old/.env'), self.listed(dry))
        self.assertIn(('proj', 'feature', 'b.txt'), self.listed(dry))

    def test_env_names_in_capital_letters_and_odd_folders(self):
        git(self.proj, 'checkout', '-q', '-b', 'upper')
        self.write('conf/.ENV', 'SECRET=7\n')
        git(self.proj, 'add', '-f', 'conf/.ENV')
        git(self.proj, 'commit', '-q', '-m', 'upper')
        git(self.proj, 'checkout', '-q', '-b', 'quoted', 'main')
        self.write('we"ird/.env', 'SECRET=8\n')
        git(self.proj, 'add', '-f', 'we"ird/.env')
        git(self.proj, 'commit', '-q', '-m', 'quoted')
        git(self.proj, 'checkout', '-q', 'main')
        self.write('x/.Env.Production', 'SECRET=9\n')     # no commit: left out of the snapshot
        self.write('venv/.env/lib.py', 'x\n')
        out = self.run_script('--execute')
        self.assertIn('RESULT blocked transfer/test-1/upper', out)
        self.assertIn('RESULT blocked transfer/test-1/quoted', out)
        self.assertFalse([n for n in self.uploaded() if '.env' in n.lower()], self.uploaded())

    def test_env_templates_are_not_blocked_and_are_listed(self):
        git(self.proj, 'checkout', '-q', '-b', 'tpl')
        for n in ('.env.example', 'a/.env.sample', '.env.template', '.env.dist'):
            self.write(n, 'KEY=\n')
            git(self.proj, 'add', '-f', n)
        git(self.proj, 'commit', '-q', '-m', 'templates')
        git(self.proj, 'checkout', '-q', 'main')
        self.write('new/.env.example', 'KEY=\n')          # no commit: part of the snapshot, and listed
        self.write('new/.env.example.local', 'KEY=1\n')   # not a template
        dry = self.run_script()
        rows = self.listed(dry)
        self.assertNotIn('RESULT blocked', dry)
        for n in ('.env.example', 'a/.env.sample', '.env.template', '.env.dist'):
            self.assertIn(('proj', 'tpl', n), rows)
        self.assertIn(('proj', 'wip/main', 'new/.env.example'), rows)
        self.run_script('--execute')
        self.assertIn('new/.env.example', self.uploaded())
        self.assertNotIn('new/.env.example.local', self.uploaded())
        self.assert_all_uploaded_was_listed(dry)

    def test_long_list_is_complete(self):
        for i in range(6000):
            self.write('many/f%04d.txt' % i, 'x\n')
        t0 = time.time()
        dry = self.run_script()
        self.assertEqual(len([r for r in self.listed(dry) if r[2].startswith('many/')]), 6000)
        self.assertLess(time.time() - t0, 15)          # no program is started per file

    # ---- --approved: only what the page showed ----

    def approve(self, dry):
        p = os.path.join(self.tmp, 'approved.out')
        with open(p, 'w') as f:
            f.write(dry)
        return p

    def test_approved_list_unchanged(self):
        a = self.approve(self.run_script())
        # The content of a listed file may change; no new name appears.
        self.write('new.txt', 'newer text\n')
        out = self.run_script('--execute', '--approved', a)
        self.assertNotIn('RESULT changed', out)
        refs = self.remote_refs()
        self.assertIn('refs/heads/transfer/test-1/feature', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/main', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/wt-one', refs)

    def test_new_files_after_the_list_are_not_uploaded(self):
        a = self.approve(self.run_script())
        self.write('customers.xlsx', 'x\n')                          # a new file without a commit
        git(self.proj, 'checkout', '-q', 'feature')
        self.write('server.pem', 'k\n')                              # a new commit on a listed branch
        git(self.proj, 'add', 'server.pem')
        git(self.proj, 'commit', '-q', '-m', 'later')
        git(self.proj, 'checkout', '-q', 'main')
        out = self.run_script('--execute', '--approved', a)
        self.assertIn('RESULT changed transfer/test-1/feature', out)
        self.assertIn('RESULT changed transfer/test-1/wip/main', out)
        self.assertIn('NEW\tproj\tfeature\tserver.pem', out)
        self.assertIn('NEW\tproj\twip/main\tcustomers.xlsx', out)
        refs = self.remote_refs()
        self.assertNotIn('refs/heads/transfer/test-1/feature', refs)
        self.assertNotIn('refs/heads/transfer/test-1/wip/main', refs)
        self.assertIn('refs/heads/transfer/test-1/wip/wt-one', refs)     # nothing new there: it goes
        self.assertEqual(self.uploaded() & {'server.pem', 'customers.xlsx'}, set())

    def test_a_refused_branch_does_not_go_up_below_its_snapshot(self):
        # HEAD is the branch with the new commit: its snapshot carries that commit too.
        git(self.proj, 'checkout', '-q', 'feature')
        a = self.approve(self.run_script())
        self.write('server.pem', 'k\n')
        git(self.proj, 'add', 'server.pem')
        git(self.proj, 'commit', '-q', '-m', 'later')
        out = self.run_script('--execute', '--approved', a)
        self.assertIn('RESULT changed transfer/test-1/feature', out)
        self.assertIn('RESULT changed transfer/test-1/wip/main', out)
        self.assertNotIn('server.pem', self.uploaded())

    def test_missing_approved_list_stops(self):
        env = dict(os.environ, TMP=self.tmp)
        r = subprocess.run(['bash', SCRIPT, '--execute', '--approved', os.path.join(self.tmp, 'nope'), '--root', self.root, 'proj'],
                           capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.remote_refs(), {'refs/heads/main'})

    # ---- "on GitHub" means on GitHub NOW, not in the memory of this git ----

    def leak(self):
        git(self.proj, 'checkout', '-q', '-b', 'leak')
        self.write('conf/.env', 'SECRET=10\n')
        git(self.proj, 'add', '-f', 'conf/.env')
        git(self.proj, 'commit', '-q', '-m', 'secret')
        git(self.proj, 'push', '-q', 'origin', 'leak')

    def other_origin(self):
        other = os.path.join(self.tmp, 'other.git')
        subprocess.run(['git', 'init', '-q', '--bare', '-b', 'main', other], check=True)
        return other

    def test_branch_deleted_on_github_does_not_go_up_again(self):
        # The person deleted the branch with the .env on GitHub; refs/remotes/origin/leak stays on this computer.
        self.leak()
        subprocess.run(['git', '-C', self.origin, 'update-ref', '-d', 'refs/heads/leak'], check=True)
        git(self.proj, 'checkout', '-q', '-b', 'later')
        self.write('later.txt', 'l\n')
        git(self.proj, 'add', 'later.txt')
        git(self.proj, 'commit', '-q', '-m', 'later')
        dry = self.run_script()
        self.assertIn('RESULT blocked transfer/test-1/later', dry)
        self.assertIn('RESULT blocked transfer/test-1/leak', dry)
        self.run_script('--execute')
        self.assertNotIn('conf/.env', self.uploaded())
        # nothing was fetched and no ref of this computer changed
        self.assertIn('refs/remotes/origin/leak', git(self.proj, 'for-each-ref', '--format=%(refname)'))

    def test_changed_address_of_origin(self):
        # origin points to another (empty) repository now: everything is new for it, and the list says so.
        self.leak()
        git(self.proj, 'checkout', '-q', 'main')
        other = self.other_origin()
        git(self.proj, 'remote', 'set-url', 'origin', other)
        dry = self.run_script()
        self.assertIn('RESULT blocked transfer/test-1/leak', dry)
        self.assertIn(('proj', 'main', 'a.txt'), self.listed(dry))
        self.origin = other
        self.run_script('--execute')
        self.assertNotIn('refs/heads/transfer/test-1/leak', self.remote_refs())
        self.assertIn('refs/heads/transfer/test-1/feature', self.remote_refs())

    def test_push_address_is_the_one_that_is_asked(self):
        self.leak()
        git(self.proj, 'checkout', '-q', 'main')
        git(self.proj, 'remote', 'set-url', '--push', 'origin', self.other_origin())
        self.assertIn('RESULT blocked transfer/test-1/leak', self.run_script())

    def other_computer(self, name, branch, files):
        """Another computer: a clone that commits and pushes to the branch (main or a new one)."""
        c = os.path.join(self.tmp, name)
        if not os.path.isdir(c):
            subprocess.run(['git', 'clone', '-q', self.origin, c], check=True, capture_output=True)
        if branch != 'main':
            git(c, 'checkout', '-q', '-B', branch)
        else:
            git(c, 'pull', '-q', '--no-rebase', 'origin', 'main')
        for n in files:
            with open(os.path.join(c, n), 'w') as f:
                f.write(name + '\n')
            git(c, 'add', '-f', n)
        git(c, 'commit', '-q', '-m', 'from ' + name)
        git(c, 'push', '-q', 'origin', branch)
        return c

    def state(self, folder=None):
        """Everything of this computer that must not change: refs, config, FETCH_HEAD, shallow, status, HEAD, stash."""
        r = folder or self.proj
        out = {'refs': git(r, 'for-each-ref'), 'status': git(r, 'status', '--porcelain=v2', '--branch', '-uall'),
               'head': git(r, 'rev-parse', 'HEAD'), 'reflog': git(r, 'reflog', '--all')}
        for n in ('config', 'FETCH_HEAD', 'shallow', 'packed-refs', 'ORIG_HEAD'):
            p = os.path.join(r, '.git', n)
            out[n] = None
            if os.path.exists(p):
                with open(p, 'rb') as f:
                    out[n] = f.read()
        return out

    def test_three_computers(self):
        # B pushed to main, C made a branch and has a transfer branch; this computer (A) did not fetch. main has an
        # old .env in its history. A sees only its own work, and nothing of A changes.
        self.write('old/.env', 'X=1\n')
        git(self.proj, 'add', '-f', 'old/.env')
        git(self.proj, 'commit', '-q', '-m', 'old env')
        git(self.proj, 'push', '-q', 'origin', 'main')
        git(self.proj, 'tag', 'only-here')
        # settings that make an ordinary fetch write, prune tags or run maintenance
        for k, v in (('fetch.prune', 'true'), ('fetch.pruneTags', 'true'), ('fetch.writeCommitGraph', 'true'), ('gc.auto', '1'),
                     ('submodule.recurse', 'true')):
            git(self.proj, 'config', k, v)
        self.other_computer('pc-b', 'main', ['b.txt'])
        self.other_computer('pc-c', 'c-work', ['c.txt'])
        self.other_computer('pc-c', 'transfer/pc-c-1/main', ['c2.txt'])
        before = self.state()
        dry = self.run_script()
        self.assertEqual(self.state(), before)
        self.assertIsNone(before['FETCH_HEAD'])
        self.assertNotIn('RESULT blocked', dry)
        self.assertNotIn('RESULT behind', dry)
        self.assertEqual({(b, f) for _p, b, f in self.listed(dry)},
                         {('feature', 'b.txt'), ('wip/main', 'a.txt'), ('wip/main', 'new.txt'), ('wip/wt-one', 'a.txt')})
        self.assertIn('COUNT\tproj\t1\n', dry)
        # B pushes again between the list and the upload.
        self.other_computer('pc-b', 'main', ['b2.txt'])
        main = git(self.origin, 'rev-parse', 'refs/heads/main')
        out = self.run_script('--execute', '--approved', self.approve(dry))
        self.assertNotIn('RESULT changed', out)
        self.assertEqual(out.count('RESULT pushed'), 3, out)
        self.assertEqual(git(self.origin, 'rev-parse', 'refs/heads/main'), main)
        # A real upload: git itself notes the uploaded branches (refs/remotes/origin/transfer/...), nothing else.
        after = self.state()
        for k in ('refs', 'reflog'):
            after[k] = ''.join(x + '\n' for x in after[k].splitlines() if 'refs/remotes/origin/transfer/test-1/' not in x)
        self.assertEqual(after, before)

    def test_newer_commits_cannot_be_downloaded(self):
        # ls-remote works, the fetch does not: nothing is listed and nothing goes up.
        a = self.approve(self.run_script())
        self.other_computer('pc-b', 'main', ['b.txt'])
        bindir = os.path.join(self.tmp, 'bin-git')
        os.makedirs(bindir)
        with open(os.path.join(bindir, 'git'), 'w') as f:
            f.write('#!/bin/sh\nfor x in "$@"; do [ "$x" = fetch ] && exit 128; done\nexec "%s" "$@"\n' % shutil.which('git'))
        os.chmod(os.path.join(bindir, 'git'), 0o755)
        env = dict(os.environ, TMP=self.tmp, PATH=bindir + os.pathsep + os.environ['PATH'])
        before = self.state()
        for extra in ([], ['--execute', '--approved', a]):
            r = subprocess.run(['bash', SCRIPT, '--tag', 'transfer/test-1', '--root', self.root] + extra + ['proj'],
                               capture_output=True, text=True, env=env)
            self.assertIn('RESULT behind proj', r.stdout)
            self.assertEqual(self.listed(r.stdout), set())
            self.assertNotIn('RESULT pushed', r.stdout)
            self.assertNotIn('COUNT', r.stdout)
        self.assertEqual(self.state(), before)

    def test_shallow_and_partial_clones_are_left_alone(self):
        subprocess.run(['git', '-C', self.origin, 'config', 'uploadpack.allowFilter', 'true'], check=True)
        for n, opt in (('shallow', '--depth=1'), ('partial', '--filter=blob:none')):
            subprocess.run(['git', 'clone', '-q', opt, 'file://' + self.origin, os.path.join(self.root, n)], check=True, capture_output=True)
            with open(os.path.join(self.root, n, 'mine.txt'), 'w') as f:
                f.write('m\n')
        # Not behind: they work like the others.
        out = self.run_script('shallow', 'partial')
        self.assertIn(('shallow', 'wip/main', 'mine.txt'), self.listed(out))
        self.assertIn(('partial', 'wip/main', 'mine.txt'), self.listed(out))
        self.other_computer('pc-b', 'main', ['b.txt'])
        for n in ('shallow', 'partial'):
            before = self.state(os.path.join(self.root, n))
            out = self.run_script(n)
            self.assertIn('RESULT behind ' + n, out)
            self.assertFalse([r for r in self.listed(out) if r[0] == n])
            self.assertEqual(self.state(os.path.join(self.root, n)), before)

    def test_uploading_turned_off_with_a_push_address_that_is_none(self):
        git(self.proj, 'remote', 'set-url', '--push', 'origin', 'no_push')
        out = self.run_script('--execute')
        self.assertIn('RESULT skipped pushoff proj', out)
        self.assertNotIn('unreachable', out)

    def test_github_cannot_be_reached(self):
        a = self.approve(self.run_script())
        before = self.remote_refs()
        os.rename(self.origin, self.origin + '.away')
        dry = self.run_script()
        self.assertIn('RESULT unreachable proj', dry)
        self.assertEqual(self.listed(dry), set())
        out = self.run_script('--execute', '--approved', a)
        self.assertIn('RESULT unreachable proj', out)
        self.assertNotIn('RESULT pushed', out)
        os.rename(self.origin + '.away', self.origin)
        self.assertEqual(self.remote_refs(), before)

    def test_a_server_that_does_not_answer_has_a_time_limit(self):
        git(self.proj, 'remote', 'set-url', 'origin', 'ssh://git@never.invalid/x.git')
        pidfile = os.path.join(self.tmp, 'ssh.pid')
        env = dict(os.environ, TMP=self.tmp, GIT_SSH_COMMAND='sh -c "echo \\$\\$ > %s; exec sleep 20" #' % pidfile, SYN_ASK_SECONDS='2')
        t0 = time.time()
        r = subprocess.run(['bash', SCRIPT, '--root', self.root, 'proj'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                           text=True, env=env, timeout=30)
        self.assertLess(time.time() - t0, 12)
        self.assertIn('RESULT unreachable proj', r.stdout)
        with open(pidfile) as f:
            pid = int(f.read())
        time.sleep(0.3)
        with self.assertRaises(ProcessLookupError):       # the ssh below git ended too
            os.kill(pid, 0)

    def test_no_origin(self):
        git(self.proj, 'remote', 'remove', 'origin')
        out = self.run_script('--execute')
        self.assertIn('RESULT skipped noorigin proj', out)
        self.assertNotIn('unreachable', out)

    # ---- two copies of the same work: no snapshot counts as uploaded when it is not ----

    def snapshot_text(self, name):
        # the text of the file in every snapshot branch on origin
        out = set()
        for ref in self.remote_refs():
            if '/wip/' in ref and name in self.tree_files(ref):
                out.add(git(self.origin, 'show', ref + ':' + name))
        return out

    def test_two_copies_of_the_same_repository(self):
        twin = os.path.join(self.root, 'twin')
        subprocess.run(['git', 'clone', '-q', self.origin, twin], check=True, capture_output=True)
        with open(os.path.join(twin, 'twin.txt'), 'w') as f:
            f.write('twin\n')
        out = self.run_script('--execute', 'twin')
        self.assertNotIn('RESULT kept', out)
        self.assertNotIn('RESULT failed', out)
        self.assertEqual(self.snapshot_text('twin.txt'), {'twin\n'})
        self.assertEqual(self.snapshot_text('new.txt'), {'new\n'})
        # Again: all of them are there with the same content, nothing new.
        out = self.run_script('--execute', 'twin')
        self.assertNotIn('RESULT pushed', out)
        self.assertEqual(out.count('RESULT kept'), 3, out)

    def test_two_worktrees_with_the_same_folder_name(self):
        for n in ('one', 'two'):
            w = os.path.join(self.tmp, n, 'same')
            git(self.proj, 'worktree', 'add', '-q', '-b', 'b-' + n, w)
            with open(os.path.join(w, 'who.txt'), 'w') as f:
                f.write(n + '\n')
        out = self.run_script('--execute')
        self.assertNotIn('RESULT kept', out)
        self.assertEqual(self.snapshot_text('who.txt'), {'one\n', 'two\n'})

    # ---- no work without a line ----

    def test_branch_with_the_name_of_a_tag(self):
        git(self.proj, 'tag', 'feature', 'main')
        dry = self.run_script()
        self.assertIn(('proj', 'feature', 'b.txt'), self.listed(dry))
        self.run_script('--execute')
        self.assertIn('refs/heads/transfer/test-1/feature', self.remote_refs())

    def test_no_commit_yet_but_staged_files(self):
        for n in ('unborn', 'unborn-empty'):
            d = os.path.join(self.root, n)
            subprocess.run(['git', 'init', '-q', '-b', 'main', d], check=True)
            git(d, 'remote', 'add', 'origin', self.origin)
        with open(os.path.join(self.root, 'unborn', 's.txt'), 'w') as f:
            f.write('s\n')
        git(os.path.join(self.root, 'unborn'), 'add', 's.txt')
        out = self.run_script('unborn', 'unborn-empty')
        self.assertIn('RESULT skipped nocommit unborn/main', out)
        self.assertNotIn('nocommit unborn-empty', out)

    def test_empty_commits_have_a_line(self):
        git(self.proj, 'branch', 'hollow')
        a = self.approve(self.run_script())
        git(self.proj, 'stash', 'push', '-q', '-u', '-m', 'aside')
        git(self.proj, 'stash', 'drop', '-q')
        git(self.proj, 'checkout', '-q', 'hollow')
        git(self.proj, 'commit', '-q', '--allow-empty', '-m', 'only words')
        git(self.proj, 'checkout', '-q', 'main')
        dry = self.run_script()
        self.assertIn(('proj', 'hollow', '(commits without files)'), self.listed(dry))
        out = self.run_script('--execute', '--approved', a)          # not in the list that was seen
        self.assertIn('RESULT changed transfer/test-1/hollow', out)
        out = self.run_script('--execute', '--approved', self.approve(dry))
        self.assertIn('RESULT pushed transfer/test-1/hollow', out)

    def test_a_broken_tool_never_means_approved(self):
        # awk compares with the approved list, grep looks for .env: when one fails, nothing goes up.
        a = self.approve(self.run_script())
        self.write('customers.xlsx', 'x\n')
        for tool in ('awk', 'grep'):
            bindir = os.path.join(self.tmp, 'bin-' + tool)
            os.makedirs(bindir)
            with open(os.path.join(bindir, tool), 'w') as f:
                f.write('#!/bin/sh\necho broken >&2\nexit 2\n')
            os.chmod(os.path.join(bindir, tool), 0o755)
            env = dict(os.environ, TMP=self.tmp, PATH=bindir + os.pathsep + os.environ['PATH'])
            r = subprocess.run(['bash', SCRIPT, '--execute', '--approved', a, '--tag', 'transfer/test-1', '--root', self.root, 'proj'],
                               capture_output=True, text=True, env=env)
            self.assertNotIn('RESULT pushed', r.stdout, tool)
            self.assertIn('RESULT failed', r.stdout, tool)
            self.assertEqual(self.remote_refs(), {'refs/heads/main'}, tool)

    def test_folder_without_git(self):
        os.makedirs(os.path.join(self.root, 'plain'))
        env = dict(os.environ, TMP=self.tmp)
        r = subprocess.run(['bash', SCRIPT, '--execute', '--tag', 'transfer/test-1', '--root', self.root, 'plain'],
                           capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('not a git folder', r.stdout)
        # Not uploaded, and said so: the app counts it under "not checked" (never "everything is on GitHub").
        self.assertIn('RESULT skipped nogit plain', r.stdout)
        self.assertNotIn('RESULT pushed', r.stdout)

    def test_root_is_required(self):
        # There is no default folder any more (it used to be /c/dev): without --root the script stops.
        env = dict(os.environ, TMP=self.tmp)
        r = subprocess.run(['bash', SCRIPT, '--tag', 'transfer/test-1', 'proj'], capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
        self.assertIn('--root is required', r.stderr)
        self.assertNotIn('RESULT', r.stdout)
        self.assertEqual(self.remote_refs(), {'refs/heads/main'})

    def test_root_without_a_value_or_not_a_folder(self):
        env = dict(os.environ, TMP=self.tmp)
        r = subprocess.run(['bash', SCRIPT, '--tag', 'transfer/test-1', '--root'], capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
        self.assertIn('--root needs a folder', r.stderr)
        r = subprocess.run(['bash', SCRIPT, '--root', os.path.join(self.tmp, 'no-such-folder')],
                           capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
        self.assertIn('--root is not a folder', r.stderr)

    def test_root_of_the_disk_is_refused_with_its_own_message(self):
        env = dict(os.environ, TMP=self.tmp)
        for value in ('/', '//'):
            r = subprocess.run(['bash', SCRIPT, '--root', value], capture_output=True, text=True, env=env)
            self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
            self.assertIn('not the root of the disk', r.stderr)
            self.assertNotIn('is required', r.stderr)

    def test_big_file_is_skipped(self):
        # A sparse file over 50 MB: the size must be read with the stat of this system (GNU or BSD).
        with open(os.path.join(self.proj, 'big.bin'), 'wb') as f:
            f.truncate(51000000)
        out = self.run_script()
        self.assertIn('RESULT skipped big proj/main/big.bin', out)
        self.assertNotIn(('proj', 'wip/main', 'big.bin'), self.listed(out))
        self.assertIn(('proj', 'wip/main', 'new.txt'), self.listed(out))


if __name__ == '__main__':
    unittest.main()
