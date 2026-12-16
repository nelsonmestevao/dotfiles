"""Check bin/test's suite selection and failure handling without running Nix."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class TestRunnerTests(unittest.TestCase):
    def run_suites(self, python_status=0, node_status=0, args=()):
        with tempfile.TemporaryDirectory(prefix='test-runner-') as tmp:
            folder = Path(tmp)
            calls = folder / 'calls'
            nix = folder / 'nix'
            nix.write_text('''#!/bin/sh
printf '%s\\n' "$*" >> "$TEST_CALLS"
case " $* " in
  *" python3 "*) exit "$PYTHON_STATUS" ;;
  *" node "*) exit "$NODE_STATUS" ;;
  *) exit 99 ;;
esac
''')
            nix.chmod(0o755)
            env = dict(os.environ, PATH=f'{folder}:{os.environ["PATH"]}',
                       TEST_CALLS=str(calls), PYTHON_STATUS=str(python_status),
                       NODE_STATUS=str(node_status))
            result = subprocess.run(['bash', str(ROOT / 'bin/test'), *args],
                                    env=env, capture_output=True, text=True)
            self.assertEqual(result.stderr, '')
            return result.returncode, calls.read_text().splitlines()

    def test_both_suites_run_and_either_failure_fails_the_command(self):
        for python_status, node_status in ((0, 0), (1, 0), (0, 1), (1, 1)):
            with self.subTest(python=python_status, node=node_status):
                status, calls = self.run_suites(python_status, node_status)
                self.assertEqual(status == 0, python_status == node_status == 0)
                self.assertEqual(len(calls), 2)
                self.assertIn('--command python3 ', calls[0])
                self.assertIn('--command node --test ', calls[1])

    def test_narrowed_runs_only_run_python_and_keep_its_failure(self):
        for python_status in (0, 1):
            with self.subTest(python=python_status):
                status, calls = self.run_suites(python_status, args=('-k', 'hardware'))
                self.assertEqual(status, python_status)
                self.assertEqual(len(calls), 1)
                self.assertTrue(calls[0].endswith('-k hardware'))

    def test_interrupting_python_does_not_start_node(self):
        for signal_status in (130, 143):
            with self.subTest(status=signal_status):
                status, calls = self.run_suites(signal_status)
                self.assertEqual(status, signal_status)
                self.assertEqual(len(calls), 1)
