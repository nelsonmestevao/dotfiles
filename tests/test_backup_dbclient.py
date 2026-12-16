"""Exercise the saved-query backup with local Git repositories."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


BACKUP = Path(__file__).resolve().parents[1] / 'system/timers/backup-dbclient.sh'


class BackupDbclientTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='backup-dbclient-')
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.query = self.home / '.dbclient/query'
        self.query.mkdir(parents=True)
        self.remote = self.home / 'backup.git'
        self.env = dict(os.environ, HOME=str(self.home), GIT_CONFIG_GLOBAL=os.devnull,
                        GIT_CONFIG_NOSYSTEM='1')
        self.git('init', '--bare', str(self.remote))
        self.git('init', '--initial-branch=main')
        self.git('config', 'user.name', 'Backup Test')
        self.git('config', 'user.email', 'backup@example.test')
        self.git('commit', '--allow-empty', '-m', 'Initial commit')
        self.git('remote', 'add', 'origin', str(self.remote))
        self.git('push', '--set-upstream', 'origin', 'main')

    def git(self, *args):
        return subprocess.run(['git', *args], cwd=self.query, env=self.env,
                              capture_output=True, text=True, check=True).stdout.strip()

    def backup(self, succeeds=True):
        result = subprocess.run(['bash', str(BACKUP)], env=self.env, cwd=self.home,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, succeeds, result.stdout + result.stderr)

    def remote_query(self):
        return self.git('--git-dir', str(self.remote), 'show', 'main:example.sql')

    def test_saves_a_new_query_and_then_a_staged_edit(self):
        query = self.query / 'example.sql'
        query.write_text('select 1;\n')
        self.backup()
        self.assertEqual(self.remote_query(), 'select 1;')

        query.write_text('select 2;\n')
        self.git('add', 'example.sql')
        self.backup()
        self.assertEqual(self.remote_query(), 'select 2;')

    def test_retries_a_failed_push_without_making_another_commit(self):
        reject = self.remote / 'hooks/pre-receive'
        reject.write_text('#!/bin/sh\nexit 1\n')
        reject.chmod(0o755)
        (self.query / 'example.sql').write_text('select 1;\n')

        self.backup(succeeds=False)
        pending = self.git('rev-parse', 'HEAD')
        self.assertEqual(self.git('status', '--porcelain'), '')
        self.assertNotEqual(self.git('--git-dir', str(self.remote), 'rev-parse', 'main'), pending)

        reject.unlink()
        self.backup()
        self.assertEqual(self.remote_query(), 'select 1;')
        self.assertEqual(self.git('rev-parse', 'HEAD'), pending)

    def test_unchanged_backup_does_not_contact_remote(self):
        self.git('remote', 'set-url', 'origin', str(self.home / 'missing.git'))
        self.backup()
