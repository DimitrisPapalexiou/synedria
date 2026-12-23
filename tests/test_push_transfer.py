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
        self.assertIn('skip big file (51000000 bytes): main/big.bin', out)


if __name__ == '__main__':
    unittest.main()
