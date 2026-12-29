"""
Helpers for the xonsh scripts that programs package, like mode and herd:
messages, the command line, prompts, running commands, and git.

A script loads the ones it uses with two lines near its top:

    sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
    from spellbook import error, success, parse_args

mkXonshPackage, in spellbook.nix, puts this file next to the script, with gum
on PATH and docopt in its xonsh.

It started as a copy of the spells repo's lib/spellbook.xsh. A helper both
have should work the same in both.
"""

from docopt import docopt, DocoptExit
from subprocess import CalledProcessError, CompletedProcess

import os
import subprocess
import sys


RED="\033[31m"
GREEN="\033[32m"
YELLOW="\033[33m"
BLUE="\033[34m"
RESET="\033[0m"


# --- Messages ----------------------------------------------------------------

def success(msg):
    print(f"{msg} {GREEN}✓{RESET}")

def failure(msg):
    """Say that a step went wrong, and carry on."""
    print(f"{msg} {RED}✗{RESET}", file=sys.stderr)

def error(msg):
    """Say what went wrong, and stop the spell."""
    failure(msg)
    sys.exit(1)

def log_warn(msg):
    print(f"{YELLOW}▲{RESET} {msg}", file=sys.stderr)

def log_info(msg):
    print(f"{BLUE}◆{RESET} {msg}")


# --- The command line --------------------------------------------------------

def parse_args(doc, file, version, argv=None):
    """
    Read the command line with docopt and return the arguments.

    doc is the docstring of the spell, file its __file__, and version a string
    such as "0.1.0". Pass argv when the spell reads only a part of sys.argv.
    """
    try:
        # Only the name: a packaged script's file is deep in the Nix store.
        program = os.path.basename(file)
        return docopt(doc.format(program=program), argv=argv, version=f"{program} v{version}")
    except DocoptExit as wrong_usage:
        # xonsh takes docopt's exit for a crash and prints a traceback hint
        # above the usage. A plain SystemExit prints only the usage.
        sys.exit(wrong_usage.code)


# --- Prompts and spinners ----------------------------------------------------
# gum fails when a prompt is cancelled with Esc or Ctrl-C. The spell then stops
# quietly, with the exit status of gum and no traceback.

def ask(*gum_args):
    """Run a gum prompt, such as ask("choose", "on", "off"), and return the answer."""
    try:
        return $(gum @(gum_args)).strip()
    except CalledProcessError as cancelled:
        sys.exit(cancelled.returncode)

def pick(lines, placeholder):
    """Let the user search a list of lines and pick one. Returns that line."""
    # The "--" keeps a line that starts with "-" from being read as an option.
    return ask("filter", "--placeholder", placeholder, "--", *lines)

def confirm(question):
    """Ask a yes or no question. True for yes."""
    # gum confirm exits with 1 for no, and with another status when cancelled.
    answer = ![gum confirm @(question)].returncode
    if answer not in (0, 1):
        sys.exit(answer)
    return answer == 0

def spin(title, argv):
    """Run argv behind a spinner. True when it worked. When it fails, gum shows its output."""
    return bool(![gum spin --align=right --title @(f"{title}...") --show-error -- @(argv)])

def step(title, argv, stop=False):
    """
    Run argv behind a spinner, then say how it went. True when it worked.

    With stop, a failed step stops the spell.
    """
    worked = spin(title, argv)
    if worked:
        success(title)
    else:
        failure(title)
        if stop:
            sys.exit(1)
    return worked


# --- Commands ----------------------------------------------------------------
# argv is the command and its arguments, as separate strings, such as
# command_output("git", "branch", "--show-current").

def run_quietly(*argv):
    """Run argv and keep what it prints. Returns its returncode, stdout and stderr.

    Not with xonsh's !(). There, xonsh and Python both wait for the command,
    and when xonsh is first, Python takes any exit status for 0. That is rare,
    but then a branch that is not merged looks merged, and gets deleted.
    """
    try:
        return subprocess.run(argv, capture_output=True, text=True, errors="replace")
    except OSError as cannot_start:
        return CompletedProcess(argv, 127, "", str(cannot_start))

def try_output(*argv):
    """Run argv quietly. Returns (True when it worked, what it printed)."""
    result = run_quietly(*argv)
    return result.returncode == 0, result.stdout.strip()

def command_output(*argv):
    """Run argv quietly and return what it printed. When it fails, show why and stop."""
    result = run_quietly(*argv)
    if result.returncode != 0:
        if errors := result.stderr.strip():
            print(errors, file=sys.stderr)
        error(f"{' '.join(argv)} failed")
    return result.stdout.strip()


# --- git ---------------------------------------------------------------------

def has_ref(ref):
    """True when the ref exists, such as refs/heads/main."""
    return try_output("git", "show-ref", "--verify", "--quiet", ref)[0]

def default_branch(remote="origin"):
    """The default branch of the remote: what its HEAD points at, or main, or master."""
    ok, head = try_output("git", "symbolic-ref", "--short", f"refs/remotes/{remote}/HEAD")
    if ok:
        return head.removeprefix(f"{remote}/")

    # A repo that was not cloned has no <remote>/HEAD. Look for the branch itself.
    for name in ("main", "master"):
        for ref in (f"refs/remotes/{remote}/{name}", f"refs/heads/{name}"):
            if has_ref(ref):
                return name
    return "main"

def fetch(remote="origin"):
    """
    Fetch the remote behind a spinner. True when it worked.

    When it fails, say so and carry on: the branches fetched before are still
    there, and often enough when offline.
    """
    if spin(f"Fetching {remote}", ["git", "fetch", "--quiet", remote]):
        success(f"Fetched {remote}")
        return True
    log_warn(f"Could not fetch {remote}. Going on with the branches fetched before.")
    return False

def is_merged(branch, into):
    """
    True when branch is in into: merged, or squash-merged into one commit.

    A squash merge leaves no trace of the branch's commits in into. So this
    makes a commit with the branch's files on top of where the two parted,
    and asks git cherry whether into already has the same change.
    """
    if try_output("git", "merge-base", "--is-ancestor", branch, into)[0]:
        return True
    ok, parted = try_output("git", "merge-base", into, branch)
    if not ok:
        return False
    ok, tree = try_output("git", "rev-parse", f"{branch}^{{tree}}")
    if not ok:
        return False
    ok, squashed = try_output("git", "commit-tree", tree, "-p", parted, "-m", "squashed")
    if not ok:
        return False
    return try_output("git", "cherry", into, squashed)[1].startswith("-")

def worktrees():
    """Each worktree of this repo, as (path, branch). The main one comes first.

    branch is None when the worktree has no branch checked out: a bare repo,
    or a detached HEAD. A worktree whose folder is gone is left out.
    """
    listing = command_output("git", "worktree", "list", "--porcelain")

    # git prints a block of lines for each worktree, with an empty line
    # between the blocks. A line is a name, and most have a value after it:
    #
    #   worktree /path/to/the folder
    #   branch refs/heads/its-branch
    found = []
    for block in listing.split("\n\n"):
        fields = dict(line.partition(" ")[::2] for line in block.splitlines())
        if "worktree" not in fields or "prunable" in fields:
            continue
        branch = fields.get("branch")
        found.append((fields["worktree"], branch.removeprefix("refs/heads/") if branch else None))
    return found

def git_config(key):
    """Every value of a git setting, such as herd.setup, in the order git reads them. [] when unset."""
    # --null ends each value with a NUL, so one with a line break stays whole.
    ok, values = try_output("git", "config", "--null", "--get-all", key)
    return [value for value in values.split("\0") if value.strip()] if ok else []
