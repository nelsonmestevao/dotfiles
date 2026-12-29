"""Run with: bin/test.

Build and run the shell helpers in home/programs/scripts.nix and the xonsh
scripts in mode and herd. Stand-ins for system and network commands keep
the tests inside a temporary folder. herd's tests run in a clone of a repo
made for each test.
"""
import json
import os
from pathlib import Path
import pty
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[1]
MACOS = sys.platform == 'darwin'

STAND_INS = {
    # Keeps each key in its own file. Like the real one, it prints true and
    # false bare and other values in quotes.
    'gsettings': '''#!/usr/bin/env bash
key_file=$STATE/gsettings.$2.$3
case $1 in
  get) cat "$key_file" 2>/dev/null || echo false ;;
  set)
    case $4 in
      true | false) echo "$4" >"$key_file" ;;
      *) echo "'$4'" >"$key_file" ;;
    esac
    ;;
  *) exit 1 ;;
esac
''',
    # theme sends "... set dark mode to true" or "... to false".
    'osascript': '''#!/usr/bin/env bash
case "$*" in
  *"set dark mode to true"*) echo true >"$STATE/dark-mode" ;;
  *"set dark mode to false"*) echo false >"$STATE/dark-mode" ;;
  *) exit 1 ;;
esac
''',
    # Like the real one, it prints "Dark" in dark mode and fails in light
    # mode, where the setting does not exist.
    'defaults': '''#!/usr/bin/env bash
[[ "$*" == "read -g AppleInterfaceStyle" ]] || exit 1
[[ $(cat "$STATE/dark-mode" 2>/dev/null) == true ]] && echo Dark || exit 1
''',
    # Keeps nothing awake. It only lives until it is stopped, like the real one.
    'caffeinate': '''#!/usr/bin/env bash
sleep 600 &
trap 'kill $!' TERM
wait
''',
    # ls prints the spaces in $STATE/herdr-spaces.json, or none. do notes the
    # command in $STATE/herdr-commands. A new space is always sp-new.
    'herdr-app': '''#!/usr/bin/env bash
case $1 in
  ls) cat "$STATE/herdr-spaces.json" 2>/dev/null || echo '{"spaces": []}' ;;
  do)
    shift
    echo "$*" >>"$STATE/herdr-commands"
    [[ $1 == space.new ]] && echo '{"space": "sp-new"}' || echo '{}'
    ;;
  *) echo '{}' ;;
esac
''',
    # Each live terminal is a file in $STATE/terminals, named after its
    # address, with a "/" turned into "_". What get adds to it is in
    # $STATE/details. exec runs its program here, whatever the machine. run and
    # kill note what they were asked in $STATE/hc-commands.
    'hc': '''#!/usr/bin/env bash
case $1 in
  ls)
    all=$(cat "$STATE"/terminals/* 2>/dev/null | paste -sd,)
    machines=$(cat "$STATE/machines.json" 2>/dev/null || echo '[]')
    printf '{"terminals": [%s], "machines": %s}' "$all" "$machines"
    ;;
  get) cat "$STATE/details/${2//\\//_}" 2>/dev/null || exit 3 ;;
  exec)
    while [[ $1 != sh ]]; do shift; done
    "$@"
    ;;
  run) shift; echo "$*" >>"$STATE/hc-commands" ;;
  kill) echo "$*" >>"$STATE/hc-commands"; rm "$STATE/terminals/$2" ;;
  rm) ;;
  *) exit 1 ;;
esac
''',
    # pr view prints $STATE/gh-pr.json, and pr list $STATE/gh-prs.json or no
    # pull requests. pr checkout <pr> --branch <name>
    # notes the command and makes the branch where it runs.
    'gh': '''#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$STATE/gh-pr.json" ;;
  "pr list") cat "$STATE/gh-prs.json" 2>/dev/null || echo '[]' ;;
  "pr checkout") echo "$*" >>"$STATE/gh-commands"; git checkout -q -b "$5" ;;
  *) exit 1 ;;
esac
''',
}


def build(*names):
    """The store path of each package, built as the flake builds it."""
    result = subprocess.run(['nix', 'build', '--no-link', '--print-out-paths', *(f'.#{n}' for n in names)],
                            cwd=ROOT, capture_output=True, text=True, check=True)
    return dict(zip(names, result.stdout.split()))


class HomeShellTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        result = subprocess.run(
            ['nix', 'build', '--impure', '--no-link', '--print-out-paths', '--file', 'tests/fixtures/home-shell.nix'],
            cwd=ROOT, text=True, stdout=subprocess.PIPE, check=True,
        )
        cls.bin = Path(result.stdout.strip()) / 'bin'

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='home scripts ')
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.state_home = self.home / '.local/state'

    def helper(self, name, *args, **env):
        return subprocess.run([self.bin / name, *args], cwd=self.home, capture_output=True, text=True,
                              env={'HOME': str(self.home), 'PATH': '', 'NIX_STATUS': '0', 'FILTER': '', **env})

    def test_pkgversion_uses_the_lock_unless_given_a_ref(self):
        revision = json.loads((ROOT / 'flake.lock').read_text())['nodes']['nixpkgs']['locked']['rev']
        for args, ref in [((), revision), (('nixpkgs-unstable',), 'nixpkgs-unstable')]:
            with self.subTest(ref=ref):
                result = self.helper('pkgversion', 'hello', *args)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, '1.0  beta\n')
                self.assertEqual((self.home / 'nix-args').read_text().splitlines(),
                                 ['eval', '--raw', f'github:NixOS/nixpkgs/{ref}#hello.version'])

    def test_pkgversion_stops_on_eval_failure(self):
        result = self.helper('pkgversion', 'missing', NIX_STATUS='42')
        self.assertEqual(result.returncode, 42)
        self.assertEqual(result.stdout, '')

    def test_pkgversion_requires_a_name(self):
        result = self.helper('pkgversion')
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, '')
        self.assertEqual(result.stderr, 'Package name is required\n')
        self.assertFalse((self.home / 'nix-args').exists())

    def test_wake_hades_address(self):
        result = self.helper('wake-hades')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, '2c:f0:5d:59:3c:0d\n')

    def generation(self, number, timestamp):
        link = self.state_home / 'nix/profiles' / f'home-manager-{number}-link'
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(self.home)
        os.utime(link, (timestamp, timestamp), follow_symlinks=False)
        return link

    def test_hm_diff_uses_xdg_state_home(self):
        self.state_home = self.home / 'custom state'
        older = self.generation(1, 100)
        newer = self.generation(2, 101)
        result = self.helper('hm-diff', XDG_STATE_HOME=str(self.state_home))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ['diff', str(older), str(newer)])

    def test_hm_diff_passes_the_older_generation_first(self):
        older = self.generation(12, 100)
        newer = self.generation(11, 101)
        self.generation(5, 102)
        result = self.helper('hm-diff', FILTER='gen 1')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ['diff', str(older), str(newer)])

    def test_hm_diff_breaks_timestamp_ties_by_generation_number(self):
        older = self.generation(9, 100)
        newer = self.generation(10, 100)
        result = self.helper('hm-diff')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), ['diff', str(older), str(newer)])

    def test_hm_diff_skips_a_generation_removed_during_the_scan(self):
        older = self.generation(1, 100)
        gone = self.generation(2, 101)
        newer = self.generation(3, 102)
        result = self.helper('hm-diff', EXPIRE_DURING_SCAN=str(gone))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, '')
        self.assertEqual(result.stdout.splitlines(), ['diff', str(older), str(newer)])

    def test_hm_diff_reports_a_stat_failure_for_an_existing_generation(self):
        self.generation(1, 100)
        link = self.generation(2, 101)
        result = self.helper('hm-diff', FAIL_STAT=str(link))
        self.assertEqual(result.returncode, 42)
        self.assertEqual(result.stderr, f'stat failed for {link}\n')
        self.assertEqual(result.stdout, '')

    def test_hm_diff_skips_nvd_if_a_generation_disappears_during_selection(self):
        self.generation(1, 100)
        gone = self.generation(2, 101)
        result = self.helper('hm-diff', EXPIRE=str(gone))
        self.assertEqual(result.returncode, 1)
        self.assertIn(str(gone), result.stderr)
        self.assertEqual(result.stdout, '')

    def test_hm_diff_needs_two_generations(self):
        for count in (0, 1):
            with self.subTest(count=count):
                if count:
                    self.generation(1, 100)
                result = self.helper('hm-diff')
                self.assertEqual(result.returncode, 1)
                self.assertIn('need at least 2 generations', result.stderr)
                self.assertEqual(result.stdout, '')

    def test_hm_diff_exits_quietly_on_cancel_or_no_match(self):
        self.generation(1, 100)
        self.generation(2, 101)
        for query, status in [('cancel', 130), ('no match', 1)]:
            with self.subTest(query=query):
                result = self.helper('hm-diff', FILTER=query)
                self.assertEqual(result.returncode, status)
                self.assertEqual(result.stdout, '')
                self.assertEqual(result.stderr, '')

    def test_hm_diff_rejects_the_wrong_number_of_picks(self):
        for number in (1, 2, 3):
            self.generation(number, 100 + number)
        # fzf's noninteractive filter can return more than two matches.
        for query in ('gen 1', ''):
            with self.subTest(query=query):
                result = self.helper('hm-diff', FILTER=query)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, '')
                self.assertEqual(result.stderr, 'pick exactly 2 generations\n')


class PackagedScriptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.packages = build('mode', 'herd')

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix='packaged-scripts-'))
        self.addCleanup(lambda: subprocess.run(['rm', '-rf', str(self.tmp)]))
        self.state = self.tmp / 'state'
        self.state.mkdir()
        stand_ins = self.tmp / 'stand-ins'
        stand_ins.mkdir()
        for name, script in STAND_INS.items():
            (stand_ins / name).write_text(script)
            (stand_ins / name).chmod(0o755)
        self.dotfiles = self.tmp / 'dotfiles'
        self.env = {**os.environ, 'STATE': str(self.state), 'DOTFILES': str(self.dotfiles),
                    'XDG_STATE_HOME': str(self.state),
                    'PATH': f'{stand_ins}:{os.environ["PATH"]}'}
        # The tests may run in an hc terminal, which herd would take for its own.
        self.env.pop('HC_TERMINAL_ID', None)
        # A running caffeinate stand-in outlives the test unless it is stopped.
        self.addCleanup(lambda: self.run_it('caffeine', 'off'))

    def run_it(self, command, *args, cwd=None):
        """Runs a command of the packages. Gives back its output and errors together."""
        package = 'herd' if command == 'herd' else 'mode'
        # No input and a session of its own, so a prompt finds no terminal to
        # wait in, even when a person runs the tests from one.
        result = subprocess.run([f'{self.packages[package]}/bin/{command}', *args], cwd=cwd or self.tmp,
                                env=self.env, capture_output=True, text=True,
                                stdin=subprocess.DEVNULL, start_new_session=True)
        return result.stdout + result.stderr

    def write(self, path, text):
        (self.dotfiles / path).parent.mkdir(parents=True, exist_ok=True)
        (self.dotfiles / path).write_text(text)

    # ── Every command ────────────────────────────────────────────────────

    def test_each_command_shows_its_usage_by_name(self):
        for command in ('theme', 'caffeine', 'notifications', 'herd'):
            with self.subTest(command):
                self.assertIn(f'{command} [', self.run_it(command, '--help'))
                # A wrong option prints the usage first, with no xonsh
                # traceback hint above it.
                self.assertTrue(self.run_it(command, '--nope').startswith('Usage:'))

    # ── theme, caffeine, notifications ───────────────────────────────────

    def test_theme_switches_and_says_which(self):
        self.assertIn('light mode activated', self.run_it('theme', 'light'))
        self.assertEqual(self.run_it('theme', 'status').strip(), 'light')
        self.assertIn('dark mode activated', self.run_it('theme', 'dark'))
        self.assertEqual(self.run_it('theme', 'status').strip(), 'dark')

    def test_caffeine_switches_and_says_which(self):
        self.assertIn('caffeine is on', self.run_it('caffeine', 'on'))
        self.assertEqual(self.run_it('caffeine', 'status').strip(), 'on')
        self.assertIn('caffeine is off', self.run_it('caffeine', 'off'))
        self.assertEqual(self.run_it('caffeine', 'status').strip(), 'off')

    def test_notifications_switch_or_say_why_not(self):
        if MACOS:
            self.assertIn('cannot be switched on macOS', self.run_it('notifications', 'off'))
        else:
            self.assertIn('notifications are off', self.run_it('notifications', 'off'))
            self.assertEqual(self.run_it('notifications', 'status').strip(), 'off')

    # ── mode ─────────────────────────────────────────────────────────────

    def test_mode_switches_every_setting_and_back(self):
        self.write('home/programs/vscode/settings.json',
                   '{\n  "editor.fontSize": 18,\n  "terminal.integrated.fontSize": 16,\n}\n')
        self.write('home/programs/zed/settings.json',
                   '{\n  "buffer_font_size": 18,\n  "terminal": {\n    "font_size": 16,\n  },\n}\n')
        self.write('home/programs/ghostty/config', 'background-opacity = 0.6\nfont-size = 16\n')

        self.assertIn('mode (chill | demo | status)', self.run_it('mode', '--help'))
        self.assertIn('mode v', self.run_it('mode', '--version'))
        self.assertIn('Changed to mode demo!', self.run_it('mode', 'demo'))
        self.assertTrue(self.run_it('mode', 'status').startswith('demo'))
        self.assertIn('"editor.fontSize": 32,', (self.dotfiles / 'home/programs/vscode/settings.json').read_text())
        self.assertIn('font-size = 26', (self.dotfiles / 'home/programs/ghostty/config').read_text())
        if MACOS:
            self.assertIn('notifications       -', self.run_it('mode', 'status'))

        chill = self.run_it('mode', 'chill')
        self.assertIn('Changed to mode chill!', chill)
        if MACOS:
            self.assertIn('notifications: not on macOS, left as they are', chill)
        self.assertTrue(self.run_it('mode', 'status').startswith('chill'))

    def test_mode_stops_with_one_line_when_a_setting_fails(self):
        self.write('home/programs/ghostty/config', 'background-opacity = 1\nfont-size = 26\n')
        # What sets the theme, the first setting of a mode: GNOME's, then macOS's.
        for name in ('gsettings', 'osascript'):
            (self.tmp / 'stand-ins' / name).write_text('#!/usr/bin/env bash\nexit 1\n')

        output = self.run_it('mode', 'chill')
        self.assertRegex(output, r'^(gsettings set|osascript) .* failed')
        self.assertEqual(len(output.splitlines()), 1, output)
        # It stopped there, before the settings that come after the theme.
        self.assertIn('background-opacity = 1\n', (self.dotfiles / 'home/programs/ghostty/config').read_text())

    def test_mode_needs_the_checkout(self):
        del self.env['DOTFILES']
        self.assertIn('DOTFILES: must point to the dotfiles checkout', self.run_it('mode', 'status'))

    def test_mode_finds_the_checkout_a_home_gives_it(self):
        expr = f"""
          let
            flake = builtins.getFlake (toString {ROOT});
            pkgs = flake.inputs.nixpkgs.legacyPackages.${{builtins.currentSystem}};
          in
          pkgs.callPackage {ROOT}/home/programs/mode/package.nix {{ dotfilesDirectory = "{self.dotfiles}"; }}
        """
        package = subprocess.run(['nix', 'build', '--impure', '--no-link', '--print-out-paths', '--expr', expr],
                                 cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
        for checkout, opacity in ((self.dotfiles, '0.6'), (self.tmp / 'other', '1')):
            (checkout / 'home/programs/ghostty').mkdir(parents=True)
            (checkout / 'home/programs/ghostty/config').write_text(f'background-opacity = {opacity}\nfont-size = 16\n')
            for path in ('vscode/settings.json', 'zed/settings.json'):
                (checkout / 'home/programs' / path).parent.mkdir(parents=True, exist_ok=True)
                (checkout / 'home/programs' / path).write_text('{\n  "editor.fontSize": 18,\n}\n')

        def status():
            return subprocess.run([f'{package}/bin/mode', 'status'], env=self.env,
                                  capture_output=True, text=True).stdout

        # $DOTFILES, when set, wins over the checkout the home gave.
        self.env['DOTFILES'] = str(self.tmp / 'other')
        self.assertIn('opacity             1\n', status())
        del self.env['DOTFILES']
        self.assertIn('opacity             0.6\n', status())

    # ── herd ─────────────────────────────────────────────────────────────

    def test_herd_prune_closes_only_the_spaces_whose_folder_is_gone(self):
        # One space whose folder is gone, one whose folder is there, and one
        # on another machine, where this computer cannot look.
        (self.tmp / 'kept-space').mkdir()
        (self.state / 'herdr-spaces.json').write_text(json.dumps({'spaces': [
            {'id': 'sp1', 'name': 'gone', 'folder': str(self.tmp / 'no-such-folder'), 'machine': None},
            {'id': 'sp2', 'name': 'kept', 'folder': str(self.tmp / 'kept-space'), 'machine': None},
            {'id': 'sp3', 'name': 'far', 'folder': '/srv/no-such-folder', 'machine': 'vps'},
        ]}))
        commands = self.state / 'herdr-commands'

        self.assertIn('Would close space gone', self.run_it('herd', '--prune', '--dry-run'))
        self.assertFalse(commands.exists())

        self.assertIn('Closed space gone', self.run_it('herd', '--prune'))
        # Only the first space, and without Herdr asking first.
        self.assertEqual(commands.read_text(), 'space.close {"id": "sp1", "confirmed": true}\n')

        (self.state / 'herdr-spaces.json').unlink()
        self.assertIn('Nothing to close', self.run_it('herd', '--prune'))

    def test_herd_prune_takes_no_branch(self):
        self.assertTrue(self.run_it('herd', 'some-branch', '--prune').startswith('Usage:'))
        self.assertTrue(self.run_it('herd', 'some-branch', '--dry-run').startswith('Usage:'))

    def git(self, *args, cwd):
        return subprocess.run(['git', *args], cwd=cwd, env=self.env, capture_output=True,
                              text=True, check=True).stdout.strip()

    def herd_repo(self):
        """A clone of a repo with main and feature, at ~/project. Gives back its folder.

        feature has one commit main doesn't. ~ is a folder of the test, so
        the worktrees land in it, and no git config of this machine counts.
        """
        self.home = self.tmp / 'home'
        self.env.update({'HOME': str(self.home), 'GIT_CONFIG_GLOBAL': '/dev/null', 'GIT_CONFIG_NOSYSTEM': '1',
                         'GIT_AUTHOR_NAME': 'Test', 'GIT_AUTHOR_EMAIL': 'test@example.com',
                         'GIT_COMMITTER_NAME': 'Test', 'GIT_COMMITTER_EMAIL': 'test@example.com'})
        self.origin = self.tmp / 'origin.git'
        self.git('init', '--quiet', '--bare', '--initial-branch=main', str(self.origin), cwd=self.tmp)
        self.seed = self.tmp / 'seed'
        self.git('clone', '--quiet', str(self.origin), str(self.seed), cwd=self.tmp)
        self.git('commit', '--quiet', '--allow-empty', '-m', 'start', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'HEAD:main', cwd=self.seed)
        self.git('switch', '--quiet', '-c', 'feature', cwd=self.seed)
        (self.seed / 'feature.txt').write_text('feature\n')
        self.git('add', 'feature.txt', cwd=self.seed)
        self.git('commit', '--quiet', '-m', 'feature', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'feature', cwd=self.seed)
        self.git('switch', '--quiet', 'main', cwd=self.seed)

        project = self.home / 'project'
        self.git('clone', '--quiet', str(self.origin), str(project), cwd=self.tmp)
        return project

    def worktree(self, name):
        return self.home / '.herdr/worktrees/project' / name

    def herdr_commands(self):
        commands = self.state / 'herdr-commands'
        return commands.read_text() if commands.exists() else ''

    def spaces(self, *spaces):
        """Tells the herdr-app stand-in which spaces are open: (id, name, folder) each,
        and the machine for one that is not on this computer."""
        (self.state / 'herdr-spaces.json').write_text(json.dumps({'spaces': [
            {'id': id, 'name': name, 'folder': str(folder), 'machine': machine[0] if machine else None}
            for id, name, folder, *machine in spaces]}))

    def test_herd_adds_a_worktree_for_a_remote_branch_and_opens_a_space(self):
        project = self.herd_repo()
        self.assertIn('Opened space feature', self.run_it('herd', 'feature', cwd=project))
        path = self.worktree('feature')
        self.assertEqual(self.git('branch', '--show-current', cwd=path), 'feature')
        self.assertEqual(self.git('rev-parse', '--abbrev-ref', 'feature@{upstream}', cwd=project), 'origin/feature')
        self.assertIn(f'space.new --name feature --folder {path}', self.herdr_commands())

        # The next time, it switches to the space open on that folder.
        self.spaces(('sp9', 'feature', path))
        out = self.run_it('herd', 'feature', cwd=project)
        self.assertIn(f'feature is already checked out in {path}', out)
        self.assertIn('Switched to space feature', out)
        self.assertIn('space.select --id sp9', self.herdr_commands())

    def test_herd_starts_a_new_branch_from_the_default_branch(self):
        project = self.herd_repo()
        self.assertIn('Opened space fix-typo', self.run_it('herd', 'fix/typo', cwd=project))
        self.assertEqual(self.git('branch', '--show-current', cwd=self.worktree('fix-typo')), 'fix/typo')
        self.assertEqual(self.git('rev-parse', 'fix/typo', cwd=project),
                         self.git('rev-parse', 'origin/main', cwd=project))

    def test_herd_refuses_a_name_git_would_not_take(self):
        project = self.herd_repo()
        self.assertIn('"two words" is not a valid branch name', self.run_it('herd', 'two words', cwd=project))
        self.assertFalse(self.worktree('two words').exists())
        self.assertEqual(self.herdr_commands(), '')

    def test_herd_goes_on_when_it_cannot_fetch(self):
        project = self.herd_repo()
        self.git('remote', 'set-url', 'origin', str(self.tmp / 'gone.git'), cwd=project)
        out = self.run_it('herd', 'feature', cwd=project)
        self.assertIn('Could not fetch origin', out)
        self.assertIn('Opened space feature', out)
        self.assertTrue(self.worktree('feature').is_dir())

    def test_herd_prepares_a_new_worktree_as_git_config_asks(self):
        project = self.herd_repo()
        (project / '.env').write_text('SECRET=1\n')
        self.git('config', 'herd.copy', '.env', cwd=project)
        self.git('config', '--add', 'herd.copy', 'nothing-*', cwd=project)
        # A folder with a tracked file in it still gets its other files.
        (project / 'conf').mkdir()
        (project / 'conf/local.env').write_text('LOCAL=1\n')
        self.git('switch', '--quiet', 'feature', cwd=self.seed)
        (self.seed / 'conf').mkdir()
        (self.seed / 'conf/tracked').write_text('tracked\n')
        self.git('add', 'conf', cwd=self.seed)
        self.git('commit', '--quiet', '-m', 'conf', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'feature', cwd=self.seed)
        self.git('switch', '--quiet', 'main', cwd=self.seed)
        self.git('config', '--add', 'herd.copy', 'conf', cwd=project)
        # A comment in one step must not swallow the next.
        self.git('config', 'herd.setup', 'make deps # tools', cwd=project)
        self.git('config', '--add', 'herd.setup', 'make db', cwd=project)
        hc_commands = self.state / 'hc-commands'

        out = self.run_it('herd', 'feature', cwd=project)
        self.assertIn('Copied .env', out)
        self.assertIn('nothing in', out)
        self.assertEqual((self.worktree('feature') / '.env').read_text(), 'SECRET=1\n')
        self.assertIn('Copied conf', out)
        self.assertEqual((self.worktree('feature') / 'conf/local.env').read_text(), 'LOCAL=1\n')
        self.assertEqual((self.worktree('feature') / 'conf/tracked').read_text(), 'tracked\n')
        # It runs in the new space's first tab. hc would add a second one.
        self.assertIn('Started setup: make deps # tools && make db', out)
        self.assertIn("sh -c 'set -e\\nmake deps # tools\\nmake db'\"]", self.herdr_commands())
        self.assertFalse(hc_commands.exists())

        # A worktree that is there already is left as it is.
        (self.state / 'herdr-commands').unlink()
        self.run_it('herd', 'feature', cwd=project)
        self.assertIn('space.new', self.herdr_commands())
        self.assertNotIn('--argv', self.herdr_commands())
        self.assertFalse(hc_commands.exists())

        # --setup is asked for, so it runs either way, instead of herd.setup.
        self.run_it('herd', 'feature', '--setup', 'make test', cwd=project)
        self.assertIn("sh -c 'make test'\"]", self.herdr_commands())
        self.assertNotIn('make deps', self.herdr_commands())

        # In a space that is open, it gets a tab of its own.
        self.spaces(('sp9', 'feature', self.worktree('feature')))
        self.run_it('herd', 'feature', '--setup', 'make test', cwd=project)
        self.assertIn('space.select --id sp9', self.herdr_commands())
        self.assertRegex(hc_commands.read_text(), "herdr\\.space=sp9 .*sh -c 'make test'; exec")

    def test_herd_on_a_server_runs_setup_in_the_first_terminal(self):
        project = self.herd_repo()
        self.git('config', 'herd.setup', 'make deps', cwd=project)
        self.no_herdr_app()
        hc_commands = self.state / 'hc-commands'

        out = self.run_it('herd', 'feature', cwd=project)
        self.assertIn('Opened space feature', out)
        self.assertIn('Started setup: make deps', out)
        self.assertEqual(len(hc_commands.read_text().splitlines()), 1)
        self.assertRegex(hc_commands.read_text(), r"--keep .*herdr\.space=sp\w+ .*sh -c 'make deps'; exec")

        # With nothing to run, the space gets a plain shell.
        hc_commands.unlink()
        self.run_it('herd', 'feature', cwd=project)
        self.assertRegex(hc_commands.read_text(), r'herdr\.space=sp\w+\n$')

    def test_herd_leaves_a_shell_open_however_setup_ends(self):
        project = self.herd_repo()
        self.no_herdr_app()
        shell = self.tmp / 'stand-ins/left-open'
        shell.write_text('#!/usr/bin/env bash\necho left open\n')
        shell.chmod(0o755)

        def start(setup):
            """Runs the line herd gives hc for setup, as hc does. Its shell only says it is there."""
            (self.state / 'hc-commands').unlink(missing_ok=True)
            self.run_it('herd', 'feature', '--setup', setup, cwd=project)
            line = re.search(r'herdr\.space=\w+ (.*)', (self.state / 'hc-commands').read_text())[1]
            # A shell starts a background job with Ctrl-C ignored, and sh
            # can't trap what it was told to ignore. Put it back.
            return subprocess.Popen(['sh', '-c', line], env={**self.env, 'SHELL': str(shell)}, text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
                                    preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))

        for setup in ('true', 'exit 1', 'true &', 'true # a note', "echo 'it is quoted'"):
            with self.subTest(setup):
                self.assertTrue(start(setup).communicate(timeout=20)[0].endswith('left open\n'))

        # Ctrl-C reaches every program in the terminal. It stops all of setup,
        # not only the step that is running.
        running = start('echo first; sleep 30; echo second')
        self.assertEqual(running.stdout.readline(), 'first\n')
        os.killpg(running.pid, signal.SIGINT)
        self.assertEqual(running.communicate(timeout=20)[0].strip(), 'left open')

    def no_herdr_app(self):
        """Makes this a server: hc is there and herdr-app is not."""
        # Not this machine's own herdr-app either. The stand-ins keep the
        # tools that may share its folder.
        stand_ins = self.tmp / 'stand-ins'
        (stand_ins / 'herdr-app').unlink()
        for tool in ('bash', 'git'):
            (stand_ins / tool).symlink_to(shutil.which(tool))
        self.env['PATH'] = ':'.join(folder for folder in self.env['PATH'].split(':')
                                    if not (Path(folder) / 'herdr-app').exists())

    def test_herd_done_removes_a_merged_branch_its_worktree_and_its_space(self):
        project = self.herd_repo()
        self.run_it('herd', 'fix/typo', cwd=project)
        path = self.worktree('fix-typo')
        # Another machine has a space on a folder of the same name. It stays.
        self.spaces(('sp8', 'fix-typo', path, 'vps'), ('sp9', 'fix-typo', path))

        # From inside the worktree, with no branch named: the one it is on.
        out = self.run_it('herd', '--done', cwd=path)
        self.assertIn('Deleting branch fix/typo', out)
        self.assertFalse(path.exists())
        self.assertEqual(self.git('branch', '--list', 'fix/typo', cwd=project), '')
        self.assertIn('space.close {"id": "sp9", "confirmed": true}', self.herdr_commands())
        self.assertNotIn('sp8', self.herdr_commands())

    def test_herd_done_checks_the_branch_not_a_tag_of_its_name(self):
        project = self.herd_repo()
        self.run_it('herd', 'feature', cwd=project)
        # The tag is merged. The branch is not.
        self.git('tag', 'feature', 'origin/main', cwd=project)
        out = self.run_it('herd', '--done', 'feature', '--remote', 'origin', cwd=project)
        self.assertNotIn('Deleting branch', out)
        self.assertTrue(self.worktree('feature').exists())

    def test_herd_done_sees_a_squash_merge(self):
        project = self.herd_repo()
        self.run_it('herd', 'feature', cwd=project)
        self.git('merge', '--quiet', '--squash', 'origin/feature', cwd=self.seed)
        self.git('commit', '--quiet', '-m', 'feature, squashed', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'main', cwd=self.seed)

        # No terminal to ask in, so this only works when it doesn't ask.
        self.assertIn('Deleting branch feature', self.run_it('herd', '--done', 'feature', cwd=project))
        self.assertFalse(self.worktree('feature').exists())

    def test_herd_done_keeps_what_is_not_merged_or_not_committed(self):
        project = self.herd_repo()
        self.run_it('herd', 'feature', cwd=project)
        path = self.worktree('feature')

        # Not merged: it asks, and with no terminal to answer in, keeps it.
        out = self.run_it('herd', '--done', 'feature', cwd=project)
        self.assertIn('Fetched origin', out)
        self.assertNotIn('Deleting branch', out)
        self.assertTrue(path.exists())

        (path / 'notes.txt').write_text('draft\n')
        self.assertIn('has work that is not committed', self.run_it('herd', '--done', 'feature', cwd=project))
        self.assertTrue(path.exists())

        self.assertIn('Deleting branch feature', self.run_it('herd', '--done', 'feature', '--force', cwd=project))
        self.assertFalse(path.exists())
        self.assertEqual(self.git('branch', '--list', 'feature', cwd=project), '')

    def test_herd_done_leaves_the_default_branch_alone(self):
        project = self.herd_repo()
        self.assertIn('main is the default branch', self.run_it('herd', '--done', 'main', cwd=project))

    def terminal(self, address, folder, **more):
        """Opens a terminal in folder, for the hc stand-in."""
        (self.state / 'terminals').mkdir(exist_ok=True)
        (self.state / 'terminals' / address.replace('/', '_')).write_text(
            json.dumps({'address': address, 'cwd': str(folder), **more}) + '\n')

    def ended(self):
        """The terminals herd ended, in order."""
        commands = self.state / 'hc-commands'
        lines = commands.read_text().splitlines() if commands.exists() else []
        return [line.removeprefix('kill ') for line in lines if line.startswith('kill ')]

    def add_branch(self, project, name, *files):
        """A worktree for a new branch, with one commit for each file. Gives back its folder."""
        path = self.worktree(name)
        self.git('worktree', 'add', '--quiet', '--no-track', '-b', name, str(path), 'origin/main', cwd=project)
        for file in files:
            self.commit(path, file)
        return path

    def commit(self, path, file):
        (path / file).write_text(f'{file}\n')
        self.git('add', file, cwd=path)
        self.git('commit', '--quiet', '-m', file, cwd=path)

    def land(self, project, name, how):
        """Gets a branch of project into main on the remote: merged, squashed or rebased."""
        self.git('fetch', '--quiet', str(project), f'+{name}:refs/land', cwd=self.seed)
        if how == 'merge':
            self.git('merge', '--quiet', '--no-ff', '-m', 'merge', 'refs/land', cwd=self.seed)
        elif how == 'squash':
            self.git('merge', '--quiet', '--squash', 'refs/land', cwd=self.seed)
            self.git('commit', '--quiet', '-m', 'squash', cwd=self.seed)
        else:
            self.git('cherry-pick', 'main..refs/land', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'main', cwd=self.seed)

    def branches(self, project):
        return self.git('branch', '--format=%(refname:short)', cwd=project).split()

    def test_herd_clean_removes_merged_branches_however_they_were_merged(self):
        project = self.herd_repo()
        ways = {'merged': 'merge', 'squashed': 'squash', 'rebased': 'rebase'}
        for name in ways:
            self.add_branch(project, name, f'{name}-1', f'{name}-2')
        self.commit(self.seed, 'between')
        for name, how in ways.items():
            self.land(project, name, how)
        self.terminal('t1', self.worktree('merged'))
        self.terminal('t2', self.worktree('merged') / 'deep', parent='t1', status='done')
        self.terminal('t3', project)
        self.terminal('vps/t4', self.worktree('merged'))
        before = self.git('rev-parse', 'main', cwd=project)

        # --dry-run changes nothing.
        out = self.run_it('herd', '--clean', '--dry-run')
        self.assertIn('Would remove merged and 2 terminals', out)
        self.assertIn('Would bring main up to date', out)
        self.assertIn('Would remove 3, kept 0', out)
        self.assertEqual(self.ended(), [])
        self.assertEqual(self.git('rev-parse', 'main', cwd=project), before)
        self.assertEqual(self.branches(project), ['main', 'merged', 'rebased', 'squashed'])

        # It finds the repo from any folder.
        out = self.run_it('herd', '--clean')
        self.assertIn('Removed 3, kept 0', out)
        self.assertEqual(self.branches(project), ['main'])
        for name in ways:
            self.assertFalse(self.worktree(name).exists())
        # The child first. Not the one in the main checkout, nor another machine's.
        self.assertEqual(self.ended(), ['t2', 't1'])
        self.assertEqual(self.git('rev-parse', 'main', cwd=project), self.git('rev-parse', 'main', cwd=self.seed))
        self.assertTrue((project / 'between').exists())

    def test_herd_clean_keeps_what_could_be_lost(self):
        project = self.herd_repo()
        self.add_branch(project, 'fresh')
        self.add_branch(project, 'unmerged', 'unmerged')
        for name in ('dirty', 'working', 'waiting', 'parent', 'locked', 'here', 'later'):
            self.add_branch(project, name, name)
            self.land(project, name, 'squash')
        (self.worktree('dirty') / 'notes.txt').write_text('draft\n')
        self.git('worktree', 'lock', str(self.worktree('locked')), cwd=project)
        self.commit(self.worktree('later'), 'after the merge')
        self.git('worktree', 'add', '--quiet', '--detach', str(self.worktree('detached')), 'origin/main', cwd=project)
        self.terminal('t1', self.worktree('working'), status='working')
        self.terminal('t2', self.worktree('waiting'), status='blocked', name='helper')
        self.terminal('t3', self.worktree('parent'), status='done')
        self.terminal('t4', project, status='done', parent='t3')

        out = self.run_it('herd', '--clean', cwd=self.worktree('here'))
        for reason in ('fresh: its branch has no commits of its own yet', 'unmerged: its branch is not merged',
                       'dirty: it has work that is not committed', 'working: its agent t1 is working',
                       'waiting: its agent helper is blocked', 'parent: it started t4, which is in another folder',
                       'locked: it is locked', 'here: herd runs in it', 'later: its branch is not merged',
                       'detached: it has no branch', 'Removed 0, kept 10'):
            with self.subTest(reason):
                self.assertIn(reason, out)
        self.assertEqual(self.ended(), [])
        self.assertEqual(len(self.branches(project)), 10)

    def left_over(self, address, folder, status='done', hours=0, pid=1, running=1, moved=None, **more):
        """A terminal for --clean to judge: the program in it is process running, and may have moved to a folder."""
        self.terminal(address, folder, agent='claude-code' if status else 'zsh',
                      **({'status': status} if status else {}), **more)
        details = self.state / 'details'
        details.mkdir(exist_ok=True)
        (details / address).write_text(json.dumps(
            {'address': address, 'pid': pid, 'title': f'title {address}', 'status_ms': (time.time() - hours * 3600) * 1000,
             'foreground': {'pid': running, 'cwd': str(moved or folder)}}))

    def test_herd_clean_ends_what_nobody_needs(self):
        gone = self.tmp / 'gone'
        self.left_over('t1', gone)
        self.left_over('t2', gone, status=None)
        self.left_over('t3', gone, status='idle')
        # A helper with a helper of its own, both done for days.
        self.left_over('t4', self.tmp, status='idle')
        self.left_over('t5', self.tmp, hours=50, parent='t4')
        self.left_over('t6', self.tmp, hours=60, parent='t5')

        out = self.run_it('herd', '--clean', '--dry-run')
        self.assertIn('Would end t1 (title t1): its folder is gone', out)
        self.assertIn('Would end t5 (title t5): a helper, done 2d ago', out)
        self.assertEqual(self.ended(), [])
        self.assertIn('ended 5 left over', self.run_it('herd', '--clean'))
        self.assertEqual(sorted(self.ended()), ['t1', 't2', 't3', 't5', 't6'])
        self.assertLess(self.ended().index('t6'), self.ended().index('t5'))

    def test_herd_clean_leaves_what_someone_may_need(self):
        gone = self.tmp / 'gone'
        self.left_over('t1', gone, status='working')
        self.left_over('t2', gone, status='blocked')
        self.left_over('t3', gone, status=None, running=2)  # a shell that runs a server
        self.left_over('t4', gone, moved=self.tmp)  # an agent that went on somewhere else
        self.left_over('t5', gone)  # its helper is at work
        self.left_over('t6', self.tmp, status='working', parent='t5')
        self.left_over('t7', self.tmp, hours=2, parent='t4')  # its parent may come back to it
        self.left_over('t8', self.tmp, hours=50, parent='t1')  # its parent is at work
        self.left_over('t9', self.tmp, hours=50)  # not a helper
        self.left_over('t10', gone)  # herd runs in it
        self.env['HC_TERMINAL_ID'] = 't10'
        self.assertNotIn('left over', self.run_it('herd', '--clean').lower())
        self.assertEqual(self.ended(), [])

    def test_herd_clean_keeps_a_worktree_whose_agent_is_elsewhere_too(self):
        project = self.herd_repo()
        for name in ('moved', 'visited'):
            self.add_branch(project, name, name)
            self.land(project, name, 'squash')
        self.left_over('t1', self.worktree('moved'), moved=project)
        self.left_over('t2', project, moved=self.worktree('visited'))
        out = self.run_it('herd', '--clean')
        self.assertIn('moved: t1 is in another folder too', out)
        self.assertIn('visited: t2 is in another folder too', out)
        self.assertEqual(self.ended(), [])

    def test_herd_clean_keeps_the_worktree_of_its_own_terminal(self):
        project = self.herd_repo()
        self.add_branch(project, 'mine', 'mine')
        self.land(project, 'mine', 'squash')
        self.terminal('t1', self.worktree('mine'))
        self.env['HC_TERMINAL_ID'] = 't1'
        self.assertIn('mine: herd runs in one of its terminals', self.run_it('herd', '--clean'))
        self.assertEqual(self.ended(), [])

    def test_herd_clean_trusts_a_merged_pull_request_only_for_the_commits_it_has(self):
        project = self.herd_repo()
        path = self.add_branch(project, 'changed', 'one')
        head = self.git('rev-parse', 'HEAD', cwd=path)

        def pull_request(base):
            (self.state / 'gh-prs.json').write_text(json.dumps(
                [{'number': 7, 'headRefOid': head, 'baseRefName': base}]))

        # Merged into some other branch, which may never reach main.
        pull_request('other')
        self.assertIn('Would remove 0, kept 1', self.run_it('herd', '--clean', '--dry-run'))
        # A commit made after the merge.
        pull_request('main')
        self.commit(path, 'two')
        self.assertIn('Would remove 0, kept 1', self.run_it('herd', '--clean', '--dry-run'))
        self.git('reset', '--quiet', '--keep', head, cwd=path)
        self.assertIn('Removed 1, kept 0', self.run_it('herd', '--clean'))

    def test_herd_clean_leaves_the_branch_you_are_on_and_updates_main(self):
        project = self.herd_repo()
        self.git('switch', '--quiet', '-c', 'wip', cwd=project)
        self.commit(project, 'mine')
        wip = self.git('rev-parse', 'wip', cwd=project)
        self.commit(self.seed, 'news')
        self.git('push', '--quiet', 'origin', 'main', cwd=self.seed)

        self.assertIn('Bringing main up to date', self.run_it('herd', '--clean', cwd=project))
        self.assertEqual(self.git('rev-parse', 'main', cwd=project), self.git('rev-parse', 'main', cwd=self.seed))
        self.assertEqual(self.git('rev-parse', 'HEAD', cwd=project), wip)

        # A main with commits of its own stays as it is.
        self.git('switch', '--quiet', 'main', cwd=project)
        self.commit(project, 'local')
        self.commit(self.seed, 'more')
        self.git('push', '--quiet', 'origin', 'main', cwd=self.seed)
        self.assertIn("main has commits origin doesn't", self.run_it('herd', '--clean', cwd=project))

    def test_herd_pr_opens_the_branch_of_a_pull_request(self):
        project = self.herd_repo()
        (self.state / 'gh-pr.json').write_text(json.dumps(
            {'headRefName': 'feature', 'isCrossRepository': False, 'headRepositoryOwner': {'login': 'me'}}))
        self.assertIn('Opened space feature', self.run_it('herd', '--pr', '7', cwd=project))
        self.assertEqual(self.git('rev-parse', '--abbrev-ref', 'feature@{upstream}', cwd=project), 'origin/feature')

    def test_herd_pr_stops_when_the_branch_is_gone(self):
        project = self.herd_repo()
        (self.state / 'gh-pr.json').write_text(json.dumps(
            {'headRefName': 'deleted', 'isCrossRepository': False, 'headRepositoryOwner': {'login': 'me'}}))
        self.assertIn('Was it deleted?', self.run_it('herd', '--pr', '7', cwd=project))
        self.assertFalse(self.worktree('deleted').exists())

    def test_herd_pr_from_a_fork_gets_its_owners_name(self):
        project = self.herd_repo()
        (self.state / 'gh-pr.json').write_text(json.dumps(
            {'headRefName': 'main', 'isCrossRepository': True, 'headRepositoryOwner': {'login': 'alice'}}))
        self.assertIn('Opened space alice-main', self.run_it('herd', '--pr', '7', cwd=project))
        self.assertEqual(self.git('branch', '--show-current', cwd=self.worktree('alice-main')), 'alice/main')
        self.assertEqual((self.state / 'gh-commands').read_text(), 'pr checkout 7 --branch alice/main\n')


    # ── herd ls, inbox, status, whoami, go ───────────────────────────────

    def agent(self, address, folder, status, minutes=1, msg='', title='', space=None, tab=None, seen=None, **more):
        """A live agent, whose status is that many minutes old."""
        self.terminal(address, folder, agent='claude-code', status=status, **more)
        details = self.state / 'details'
        details.mkdir(exist_ok=True)
        labels = {'herdr.space': f'sp-{space}', 'herdr.tab': f'tb-{tab}', 'where': f'{space} / {tab}'} if space else {}
        (details / address.replace('/', '_')).write_text(json.dumps(
            {'address': address, 'title': title, 'labels': labels, 'status_ms': (time.time() - minutes * 60) * 1000,
             'status': {'app': 'claude-code', 'state': status, 'msg': msg}}))
        if seen is not None:
            view = self.tmp / 'herdr-home/view.json'
            view.parent.mkdir(exist_ok=True)
            self.env['HERDR_APP_HOME'] = str(view.parent)
            attention = json.loads(view.read_text())['attention'] if view.exists() else {}
            attention[address] = {'word': status, 'seen': seen}
            view.write_text(json.dumps({'attention': attention}))

    def herd_json(self, *args, cwd=None):
        out = self.run_it('herd', *args, cwd=cwd)
        try:
            return json.loads(out)
        except json.JSONDecodeError:
            self.fail(f'not JSON: {out}')

    def herd_in_terminal(self, *args, cwd=None):
        """What herd prints when its output is a terminal."""
        ours, theirs = pty.openpty()
        with subprocess.Popen([f'{self.packages["herd"]}/bin/herd', *args], cwd=cwd or self.tmp, env=self.env,
                              stdin=subprocess.DEVNULL, stdout=theirs, stderr=theirs, start_new_session=True):
            os.close(theirs)
            chunks = []
            while True:
                try:
                    chunk = os.read(ours, 4096)
                except OSError:  # Linux ends a closed terminal with an error.
                    break
                if not chunk:
                    break
                chunks.append(chunk)
        os.close(ours)
        return b''.join(chunks).decode()

    def addresses(self, *args, key='terminals'):
        return [row['address'] for row in self.herd_json(*args)[key]]

    def test_herd_ls_joins_agents_with_their_branch_and_tab(self):
        project = self.herd_repo()
        self.git('switch', '--quiet', 'feature', cwd=project)
        (project / 'sub').mkdir()
        self.agent('t1', project / 'sub', 'working', minutes=5, msg='Testing', title='Fix login', space='app', tab='login')
        self.terminal('t2', self.tmp, agent='zsh')

        agent, shell = self.herd_json('ls')['terminals']
        self.assertEqual((agent['project'], agent['branch'], agent['worktree']), ('project', 'feature', str(project)))
        self.assertEqual((agent['agent'], agent['status'], agent['message'], agent['title']),
                         ('claude-code', 'working', 'Testing', 'Fix login'))
        self.assertEqual(agent['space'], {'id': 'sp-app', 'name': 'app'})
        self.assertEqual(agent['tab'], {'id': 'tb-login', 'name': 'login'})
        self.assertAlmostEqual(agent['age_seconds'], 300, delta=60)
        self.assertEqual((shell['program'], shell['agent'], shell['project'], shell['branch']), ('zsh', None, None, None))

    def test_herd_ls_takes_names_from_the_window_when_it_is_open(self):
        self.agent('t1', self.tmp, 'done', space='old', tab='old')
        (self.state / 'herdr-spaces.json').write_text(json.dumps({'spaces': [
            {'id': 'sp1', 'name': 'a / b', 'folder': '', 'machine': None,
             'tabs': [{'id': 'tb1', 'name': 'new', 'terminals': [{'terminal': 't1'}]}]}]}))
        row = self.herd_json('ls')['terminals'][0]
        self.assertEqual(row['space'], {'id': 'sp1', 'name': 'a / b'})
        self.assertEqual(row['tab'], {'id': 'tb1', 'name': 'new'})

    def test_herd_ls_filters(self):
        project = self.herd_repo()
        (self.state / 'machines.json').write_text(json.dumps(
            [{'name': 'vps', 'state': 'connected'}, {'name': 'old', 'state': 'offline'}]))
        self.agent('t1', project, 'working')
        self.agent('vps/t1', project, 'done')
        self.terminal('t2', self.tmp, agent='zsh')
        self.assertEqual(self.addresses('ls'), ['t1', 't2', 'vps/t1'])
        self.assertEqual(self.addresses('ls', '--agents'), ['t1', 'vps/t1'])
        self.assertEqual(self.addresses('ls', '--status=done'), ['vps/t1'])
        self.assertEqual(self.addresses('ls', '--project=Project'), ['t1', 'vps/t1'])
        self.assertEqual(self.addresses('ls', '--machine=vps'), ['vps/t1'])
        self.assertEqual(self.addresses('ls', '--machine=local'), ['t1', 't2'])
        self.assertEqual(self.herd_json('ls')['unreachable'], ['old'])
        self.assertIn('no machine "nope"', self.run_it('herd', 'ls', '--machine=nope'))
        self.assertIn('no status "nope"', self.run_it('herd', 'ls', '--status=nope'))

    def test_herd_ls_prints_a_tree_in_a_terminal(self):
        project = self.herd_repo()
        # A title can't send codes to the terminal.
        self.agent('t1', project, 'blocked', minutes=125, title='Fix \x1b]0;login', space='app', tab='login')
        out = self.herd_in_terminal('ls')
        for part in ('project', 'main', 't1', 'blocked', '2h', 'login'):
            self.assertIn(part, out)
        self.assertNotIn('\x1b]', out)
        self.assertEqual(self.herd_in_terminal('ls', '--json').strip()[0], '{')

    def test_herd_inbox_puts_what_waits_longest_first(self):
        self.agent('t1', self.tmp, 'done', minutes=5)
        self.agent('t2', self.tmp, 'done', minutes=50)
        self.agent('t3', self.tmp, 'error')
        self.agent('t4', self.tmp, 'blocked', parent='t1')
        self.agent('t5', self.tmp, 'working')
        # You looked at this one, and a helper reports to its parent.
        self.agent('t6', self.tmp, 'done', minutes=90, seen=True)
        self.agent('t7', self.tmp, 'done', minutes=80, parent='t1')
        self.agent('t8', self.tmp, 'done', minutes=1, seen=False)
        self.assertEqual(self.addresses('inbox', key='agents'), ['t4', 't3', 't2', 't1', 't8'])
        self.assertEqual(self.addresses('inbox', '--all', key='agents'), ['t4', 't3', 't6', 't7', 't2', 't1', 't8'])
        # An agent that asks is not in its own list.
        self.env['HC_TERMINAL_ID'] = 't3'
        self.assertEqual(self.addresses('inbox', key='agents'), ['t4', 't2', 't1', 't8'])

    def test_herd_inbox_lists_pull_requests_ready_to_merge(self):
        project = self.herd_repo()
        self.git('switch', '--quiet', 'feature', cwd=project)
        self.terminal('t1', project, agent='zsh')
        good = {'number': 7, 'title': 'Feature', 'url': 'u', 'state': 'OPEN', 'isDraft': False, 'headRefName': 'feature',
                'isCrossRepository': False, 'mergeStateStatus': 'CLEAN', 'statusCheckRollup': [{'conclusion': 'SUCCESS'}]}
        for changes, ready in (({}, [7]), ({'statusCheckRollup': []}, [7]), ({'isDraft': True}, []),
                               ({'mergeStateStatus': 'BLOCKED'}, []), ({'headRefName': 'other'}, []),
                               ({'isCrossRepository': True}, []), ({'statusCheckRollup': [{'state': 'FAILURE'}]}, [])):
            with self.subTest(changes):
                (self.state / 'gh-prs.json').write_text(json.dumps([{**good, **changes}]))
                self.assertEqual([pr['number'] for pr in self.herd_json('inbox')['ready']], ready)
        (self.state / 'gh-prs.json').write_text(json.dumps([good]))
        self.assertIn('#7', self.herd_in_terminal('inbox'))

    def test_herd_ls_follows_an_agent_that_moved(self):
        project = self.herd_repo()
        self.left_over('t1', self.tmp / 'gone', moved=project)
        row = self.herd_json('ls')['terminals'][0]
        self.assertEqual((row['project'], row['folder']), ('project', str(project)))

    def test_herd_inbox_says_when_it_is_empty(self):
        self.assertIn('Nothing needs you', self.herd_in_terminal('inbox'))
        self.assertEqual(self.herd_json('inbox')['agents'], [])

    def test_herd_status_shows_where_a_branch_stands(self):
        project = self.herd_repo()
        self.run_it('herd', 'feature', cwd=project)
        path = self.worktree('feature')
        self.agent('t1', path, 'done')
        self.agent('t2', project, 'done')
        (path / 'new.txt').write_text('new\n')
        (self.state / 'gh-prs.json').write_text(json.dumps([{
            'number': 7, 'title': 'Feature', 'url': 'https://example.com/7', 'state': 'OPEN', 'isDraft': False,
            'reviewDecision': 'APPROVED', 'isCrossRepository': False,
            'headRefOid': 'none', 'baseRefName': 'main',
            'statusCheckRollup': [{'status': 'COMPLETED', 'conclusion': 'SUCCESS'}, {'state': 'FAILURE'}]}]))

        found = self.herd_json('status', 'feature', cwd=project)
        self.assertEqual((found['branch'], found['worktree'], found['changes']), ('feature', str(path), 1))
        self.assertEqual((found['base'], found['ahead'], found['behind']), ('origin/main', 1, 0))
        self.assertEqual((found['pr']['number'], found['pr']['checks']), (7, 'failing'))
        self.assertEqual([row['address'] for row in found['agents']], ['t1'])
        self.assertEqual(found['clean'], {'would_remove': False, 'reason': 'its branch is not merged'})
        # With no branch, the one you are on.
        self.assertEqual(self.herd_json('status', cwd=path)['branch'], 'feature')
        self.assertIn('failing', self.herd_in_terminal('status', cwd=path))
        self.assertIn('There is no branch nope', self.run_it('herd', 'status', 'nope', cwd=project))

    def test_herd_status_agrees_with_clean_on_a_merged_branch(self):
        project = self.herd_repo()
        self.run_it('herd', 'feature', cwd=project)
        self.git('merge', '--quiet', '--no-ff', 'feature', cwd=self.seed)
        self.git('push', '--quiet', 'origin', 'main', cwd=self.seed)
        self.git('fetch', '--quiet', cwd=project)
        self.assertEqual(self.herd_json('status', 'feature', cwd=project)['clean'], {'would_remove': True, 'reason': None})
        self.assertIn('Would remove 1', self.run_it('herd', '--clean', '--dry-run', cwd=project))

    def test_herd_whoami_names_who_else_works_here(self):
        project = self.herd_repo()
        self.agent('t1', project, 'working', space='app', tab='login')
        self.agent('t2', project, 'working')
        self.agent('t3', self.tmp, 'done', parent='t1')
        self.assertIn('not in an hc terminal', self.run_it('herd', 'whoami'))
        self.env['HC_TERMINAL_ID'] = 't1'
        found = self.herd_json('whoami')
        self.assertEqual((found['me']['address'], found['me']['branch']), ('t1', 'main'))
        self.assertEqual([row['address'] for row in found['others']], ['t2'])
        self.assertEqual([row['address'] for row in found['helpers']], ['t3'])

    def test_herd_go_shows_an_agent_by_address_name_or_branch(self):
        project = self.herd_repo()
        self.agent('t1', project, 'working', name='lead')
        self.terminal('t2', project, agent='zsh')
        for target in ('t1', 'lead', 'main'):
            with self.subTest(target):
                self.assertIn('Showing t1', self.run_it('herd', 'go', target))
        self.assertEqual(self.herdr_commands(), 'agent.focus --terminal t1\n' * 3)
        self.agent('t3', project, 'done')
        out = self.run_it('herd', 'go', 'main')
        self.assertIn('t1', out)
        self.assertIn('t3', out)
        self.assertIn('Nothing is open for nope', self.run_it('herd', 'go', 'nope'))
        self.assertEqual(self.herdr_commands().count('\n'), 3)

    def test_herd_opens_a_branch_named_like_a_command(self):
        project = self.herd_repo()
        self.assertIn('Opened space ls', self.run_it('herd', '--branch=ls', cwd=project))

    def test_herd_takes_another_remote(self):
        project = self.herd_repo()
        self.git('remote', 'rename', 'origin', 'upstream', cwd=project)
        self.assertIn('Opened space feature', self.run_it('herd', 'feature', '--remote=upstream', cwd=project))


if __name__ == '__main__':
    unittest.main()
