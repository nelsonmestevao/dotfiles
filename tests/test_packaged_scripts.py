"""Run with: bin/test.

Build and run the shell helpers in home/programs/scripts.nix and the xonsh
scripts in mode and herd. Stand-ins for system and network commands keep
the tests inside a temporary folder.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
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
    # command in $STATE/herdr-commands.
    'herdr-app': '''#!/usr/bin/env bash
case $1 in
  ls) cat "$STATE/herdr-spaces.json" 2>/dev/null || echo '{"spaces": []}' ;;
  do) shift; echo "$*" >>"$STATE/herdr-commands"; echo '{}' ;;
  *) echo '{}' ;;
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
        # writeShellApplication puts runtimeInputs first on PATH, so give it
        # the stand-ins when building. Let fzf do the filtering without a TTY.
        expr = r"""
          let
            flake = builtins.getFlake (toString ./.);
            pkgs = flake.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
            stat = pkgs.writeShellScriptBin "stat" ''
              link="''${!#}"
              if [[ $link == "''${EXPIRE_DURING_SCAN:-}" ]]; then
                ${pkgs.coreutils}/bin/unlink "$link" || exit "$?"
              fi
              if [[ $link == "''${FAIL_STAT:-}" ]]; then
                printf 'stat failed for %s\n' "$link" >&2
                exit 42
              fi
              exec ${pkgs.coreutils}/bin/stat "$@"
            '';
            scripts = import ./home/programs/scripts.nix {
              pkgs = pkgs // {
                coreutils = pkgs.buildEnv {
                  name = "home-test-coreutils";
                  paths = [ (pkgs.lib.hiPrio stat) pkgs.coreutils ];
                };
                nix = pkgs.writeShellScriptBin "nix" ''
                  printf '%s\n' "$@" > "$HOME/nix-args"
                  printf '1.0  beta'
                  exit "$NIX_STATUS"
                '';
                fzf = pkgs.writeShellScriptBin "fzf" ''
                  if [[ $FILTER == cancel ]]; then exit 130; fi
                  if [[ -n $EXPIRE ]]; then unlink "$EXPIRE"; fi
                  exec ${pkgs.fzf}/bin/fzf --exact --no-extended --filter="$FILTER" "$@"
                '';
                nvd = pkgs.writeShellScriptBin "nvd" ''printf '%s\n' "$@"'';
                wakeonlan = pkgs.writeShellScriptBin "wakeonlan" ''printf '%s\n' "$@"'';
              };
            };
          in pkgs.symlinkJoin { name = "home-scripts"; paths = builtins.attrValues scripts; }
        """
        result = subprocess.run(['nix', 'build', '--impure', '--no-link', '--print-out-paths', '--expr', expr],
                                cwd=ROOT, text=True, stdout=subprocess.PIPE, check=True)
        cls.bin = Path(result.stdout.strip()) / 'bin'

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix='home scripts ')
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)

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
        self.assertEqual(result.stdout, 'Package name is required\n')
        self.assertEqual(result.stderr, '')
        self.assertFalse((self.home / 'nix-args').exists())

    def test_wake_hades_address(self):
        result = self.helper('wake-hades')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, '2c:f0:5d:59:3c:0d\n')

    def generation(self, number, timestamp):
        link = self.home / '.local/state/nix/profiles' / f'home-manager-{number}-link'
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to(self.home)
        os.utime(link, (timestamp, timestamp), follow_symlinks=False)
        return link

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
                self.assertEqual(result.stdout, 'pick exactly 2 generations\n')
                self.assertEqual(result.stderr, '')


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
        # A running caffeinate stand-in outlives the test unless it is stopped.
        self.addCleanup(lambda: self.run_it('caffeine', 'off'))

    def run_it(self, command, *args):
        """Runs a command of the packages. Gives back its output and errors together."""
        package = 'herd' if command == 'herd' else 'mode'
        result = subprocess.run([f'{self.packages[package]}/bin/{command}', *args], cwd=self.tmp,
                                env=self.env, capture_output=True, text=True)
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


if __name__ == '__main__':
    unittest.main()
