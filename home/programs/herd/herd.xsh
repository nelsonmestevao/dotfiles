#!/usr/bin/env xonsh
# docopt reads any line below that starts with a dash as an option. Only the
# Options section may have such lines.
"""
Open a Herdr space on a git worktree for a branch, creating the worktree if needed.

If a worktree already has <branch>, it uses that folder. If not, it adds one in
~/.herdr/worktrees/<project>/<name>, where <name> is the branch with each "/"
turned into "-". The branch comes from the first of: a local branch,
<remote>/<branch>, or a new branch made from the remote's default branch.

Then it switches to the Herdr space open on that folder, or makes a new one
called <name>. With no <branch>, it fetches and lets you pick one from a list.

With --pr, it opens the branch of a pull request instead, found with gh. A pull
request from a fork gets the branch <owner>/<branch>, which pulls from the fork.

On a machine with hc but no herdr-app (a server), it makes the space with hc.
The space shows up in the Herdr sidebar, but the window won't switch to it.

A new worktree can get two things the repo's git config asks for:

  git config herd.copy .env      Copy .env from the main worktree. Each value
                                 is a path or a glob, like "config/*.local".
  git config herd.setup "mise install"
                                 Run it in the first tab of the new space, which
                                 stays open after. With more than one value, they
                                 run one after another, and stop at the first
                                 that fails.

Use --add to give a setting a second value, and --global to set it for every
repo. --setup runs its command instead of herd.setup, new worktree or not. When
the space is open already, the command gets a new tab in it.

When you are done with a branch, --done removes its worktree, deletes the
branch, and closes its space. It asks first when the branch is not merged into
the remote's default branch, and stops when the worktree has work that is not
committed. --force skips both. With no <branch>, it takes the branch you are on.

When a worktree is removed some other way (git clean-branches does that), the
space stays open on a folder that is gone. --prune closes every such space on
this computer.

To do all of this for every merged branch at once, use --clean. It looks at each
repo on this computer that has an hc terminal open, or a worktree in
~/.herdr/worktrees, and at the one you are in. Where a worktree's branch is
merged, it ends the terminals in it, which closes their tabs, then removes the
worktree and the local branch. Last, it brings the default branch up to date.
It never asks. It keeps, and lists, a worktree with work that is not committed
or not merged, with an agent at work or waiting for you, or that herd runs in.
Files that git ignores go with their worktree.

Usage:
  {program} [<branch>] [options]
  {program} --pr=<pr> [options]
  {program} --done [<branch>] [--force] [--remote=<remote>]
  {program} --prune [--dry-run]
  {program} --clean [--dry-run] [--remote=<remote>]
  {program} (-h | --help)
  {program} --version

Options:
  -h --help              Show this screen.
  -v --version           Show version.
  -r --remote=<remote>   Remote to look for branches in [default: origin].
  -s --setup=<cmd>       Run <cmd> in the space (its tab stays open after).
  -p --pr=<pr>           Open the branch of a pull request: its number or URL.
  --done                 Remove the branch, its worktree and its space.
  -f --force             With --done: don't ask, and throw away work not committed.
  --prune                Close every Herdr space whose folder is gone.
  --clean                Remove every merged branch, its worktree and its terminals.
  -n --dry-run           With --prune or --clean: only list what it would do.

Needs from your system:
  git, and herdr-app or hc. gh for --pr. --clean needs hc, and with gh it also
  knows which pull requests are merged.
"""

import glob
import json
import os
import shlex
import shutil
import subprocess
import sys
import uuid

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from spellbook import (command_output, confirm, default_branch, error, failure, fetch, git_config, has_ref,
                       is_merged, log_info, log_warn, parse_args, pick, step, success, try_output, worktrees)


WORKTREES = os.path.expanduser("~/.herdr/worktrees")


# --- Branches and worktrees --------------------------------------------------

def base_ref(remote):
    """Where a new branch starts, and what --done checks merges against."""
    name = default_branch(remote)
    if has_ref(f"refs/remotes/{remote}/{name}"):
        return f"{remote}/{name}"
    # A repo whose remote was never fetched only has the local branch.
    if has_ref(f"refs/heads/{name}"):
        return name
    error(f"Could not find {name}, the default branch of {remote}")

def pick_branch(remote):
    """Let the person pick a local or remote branch."""
    out = try_output("git", "for-each-ref", "--format=%(refname)", "refs/heads", f"refs/remotes/{remote}")[1]
    names = []
    for ref in out.splitlines():
        if ref == f"refs/remotes/{remote}/HEAD":
            continue
        name = ref.removeprefix("refs/heads/").removeprefix(f"refs/remotes/{remote}/")
        if name not in names:
            names.append(name)
    return pick(names, "Pick a branch...")

def check_branch_name(branch):
    """Stop before anything is made when git would not take the name."""
    if not try_output("git", "check-ref-format", "--branch", branch)[0]:
        error(f'"{branch}" is not a valid branch name')

def add_worktree(branch, path, remote, fetched):
    """Add a worktree for branch at path from a local, remote or new branch."""
    if has_ref(f"refs/heads/{branch}"):
        step(f"Adding worktree for {branch}", ["git", "worktree", "add", path, branch], stop=True)
        return

    if not fetched:
        fetch(remote)

    if has_ref(f"refs/remotes/{remote}/{branch}"):
        step(f"Adding worktree for {remote}/{branch}",
             ["git", "worktree", "add", "--track", "-b", branch, path, f"{remote}/{branch}"], stop=True)
    else:
        base = base_ref(remote)
        step(f"Adding worktree for new branch {branch} from {base}",
             ["git", "worktree", "add", "--no-track", "-b", branch, path, base], stop=True)

def prepare_worktree(path, main_path):
    """Copy into a new worktree the files herd.copy names, from the main worktree."""
    for pattern in git_config("herd.copy"):
        found = sorted(glob.glob(pattern, root_dir=main_path, include_hidden=True))
        if not found:
            log_info(f"herd.copy: nothing in {main_path} matches {pattern}")
        for name in found:
            if copy_missing(os.path.join(main_path, name), os.path.join(path, name)):
                success(f"Copied {name}")

def copy_missing(source, target):
    """Copy source to target, but only what is not there yet. True when it copied something.

    A tracked file is there already, and wins. A folder with a tracked file
    in it still gets its other files.
    """
    is_folder = os.path.isdir(source) and not os.path.islink(source)
    if is_folder and os.path.isdir(target) and not os.path.islink(target):
        # A list, so every entry is copied: any() alone stops at the first.
        return any([copy_missing(os.path.join(source, entry), os.path.join(target, entry))
                    for entry in sorted(os.listdir(source))])
    if os.path.lexists(target):
        return False
    os.makedirs(os.path.dirname(target), exist_ok=True)
    if is_folder:
        shutil.copytree(source, target, symlinks=True)
    else:
        shutil.copy2(source, target, follow_symlinks=False)
    return True


# --- Pull requests -----------------------------------------------------------

def pull_request(pr):
    """(branch, from a fork) for a pull request, as gh sees it."""
    if not shutil.which("gh"):
        error("herd --pr needs gh on PATH")
    info = json.loads(command_output("gh", "pr", "view", pr, "--json",
                                     "headRefName,headRepositoryOwner,isCrossRepository"))
    if info["isCrossRepository"]:
        # GitHub names no owner once the fork is deleted.
        owner = (info.get("headRepositoryOwner") or {}).get("login")
        if not owner:
            error(f"The fork of pull request {pr} is gone")
        # The fork's branch is often main. Its owner keeps it apart from ours.
        return f"{owner}/{info['headRefName']}", True
    return info["headRefName"], False

def add_fork_worktree(pr, branch, path, remote, fetched):
    """Add a worktree at path with the pull request from a fork checked out as branch.

    gh checks it out, so the branch pulls from the fork. gh works on the repo
    it is run in, so the worktree comes first, on the default branch.
    """
    if not fetched:
        fetch(remote)
    step(f"Adding worktree for pull request {pr}",
         ["git", "worktree", "add", "--detach", path, base_ref(remote)], stop=True)

    here = os.getcwd()
    os.chdir(path)
    try:
        checked_out = step(f"Checking out pull request {pr} as {branch}",
                           ["gh", "pr", "checkout", pr, "--branch", branch])
    finally:
        os.chdir(here)
    if not checked_out:
        # Leave nothing half made.
        try_output("git", "worktree", "remove", "--force", path)
        sys.exit(1)


# --- Herdr spaces ------------------------------------------------------------

def herdr_spaces(required=True):
    """The spaces Herdr has open. When Herdr is not running: stop, or [] when not required."""
    p = !(herdr-app ls)
    if p.returncode != 0:
        if not required:
            return []
        error(f"Herdr is not running: {(p.errors or '').strip()}")
    return json.loads(p.output)["spaces"]

def inside(folder, path):
    """True when folder is path or a folder inside it."""
    if not folder:
        return False
    folder, path = os.path.realpath(folder), os.path.realpath(path)
    return folder == path or folder.startswith(path + os.sep)

def space_on(spaces, path):
    """The first space on this computer whose folder is path or inside it.

    Another machine can have a space on a folder of the same name. That
    folder is there, not here.
    """
    return next((space for space in spaces
                 if not space.get("machine") and inside(space.get("folder"), path)), None)

def herdr_do(*args):
    p = !(herdr-app do @(args))
    if p.returncode != 0:
        error(f"herdr-app do {args[0]} failed: {p.output.strip()} {(p.errors or '').strip()}")
    # A command with nothing to report may print nothing.
    return json.loads(p.output) if p.output.strip() else {}

def setup_line(cmd):
    """The shell line that runs cmd and comes back however it ends, so a shell can follow.

    cmd gets a shell of its own, so an exit, a "&" or a comment in it ends
    there. Ctrl-C stops that shell, and the trap keeps this one.
    """
    return f"trap : INT; sh -c {shlex.quote(cmd)}"

def open_space(name, path, spaces, setup):
    """Show the space on path, making it if needed, and run setup in it, if any."""
    space = space_on(spaces, path)
    if space:
        herdr_do("space.select", "--id", space["id"])
        success(f"Switched to space {space['name']}")
        if setup:
            run_in_new_tab(setup, path, space["id"])
        return
    # The first tab runs setup. Herdr opens a shell there when setup ends.
    program = ["--argv", json.dumps(["sh", "-c", setup_line(setup)])] if setup else []
    herdr_do("space.new", "--name", name, "--folder", path, *program)
    success(f"Opened space {name}")

def close_space(space):
    # Herdr asks before it closes a space, unless told it was confirmed.
    herdr_do("space.close", json.dumps({"id": space["id"], "confirmed": True}))

def stale_spaces(spaces):
    """The spaces on this computer whose folder is gone.

    A space on another machine has its folder there, where this computer
    cannot look. A space with no folder starts in the home folder.
    """
    return [space for space in spaces
            if not space.get("machine") and space.get("folder") and not os.path.isdir(space["folder"])]

def hc_space_on(path):
    """(space id, place) of a live Herdr terminal in path, or (None, None)."""
    p = !(hc ls --json)
    if p.returncode != 0:
        error(f"hc ls failed: {(p.errors or '').strip()}")
    for terminal in json.loads(p.output)["terminals"]:
        if not inside(terminal.get("cwd"), path):
            continue
        got = !(hc get @(terminal["address"]))
        if got.returncode != 0:
            continue
        space_id = json.loads(got.output).get("labels", {}).get("herdr.space")
        if space_id:
            return space_id, terminal.get("where", space_id)
    return None, None

def open_space_hc(path, setup):
    """Find or make the space on path with hc alone, and run setup in it, if any.

    Without herdr-app nothing can switch the window to the space. But a shell
    labeled with a space id Herdr doesn't know becomes a new space, named
    after its folder.
    """
    space_id, where = hc_space_on(path)
    if space_id:
        success(f"Already open in space {where}")
        if setup:
            run_in_new_tab(setup, path, space_id)
        return
    space_id = f"sp{uuid.uuid4().hex}"
    program = [then_shell(setup)] if setup else []
    p = !(hc run --bg --no-parent --keep --cwd @(path) --label @(f"herdr.space={space_id}") @(program))
    if p.returncode != 0:
        error(f"Could not start a shell for the space: {(p.errors or '').strip()}")
    success(f"Opened space {os.path.basename(path)}; find it in the Herdr sidebar")

def then_shell(cmd):
    """The line that has hc run cmd, then leave a shell in its terminal."""
    return f'{setup_line(cmd)}; exec "${{SHELL:-sh}}"'

def run_in_new_tab(cmd, path, space_id):
    """Run cmd in a space that is open already. Herdr gives its terminal a tab of its own."""
    p = !(hc run --bg --no-parent --cwd @(path) --label @(f"herdr.space={space_id}") @(then_shell(cmd)))
    if p.returncode != 0:
        error(f"Could not start setup: {(p.errors or '').strip()}")


# --- Cleaning up -------------------------------------------------------------

def live_terminals():
    """The live hc terminals of this computer."""
    listing = command_output("hc", "ls", "--json")
    # A terminal on another machine has an address like vps/t7.
    return [terminal for terminal in json.loads(listing)["terminals"] if "/" not in terminal["address"]]

def repos_in_use(terminals):
    """The main worktree of each repo with a terminal or a herd worktree, and of the one herd runs in."""
    folders = [os.getcwd(), *(terminal.get("cwd") for terminal in terminals),
               *glob.glob(os.path.join(WORKTREES, "*", "*"))]
    found = {}
    for folder in dict.fromkeys(folders):
        if not folder or not os.path.isdir(folder):
            continue
        ok, git_dir = try_output("git", "-C", folder, "rev-parse", "--path-format=absolute", "--git-common-dir")
        if ok and git_dir not in found:
            listing = try_output("git", "-C", folder, "worktree", "list", "--porcelain")[1]
            found[git_dir] = listing.splitlines()[0].removeprefix("worktree ")
    return sorted(path for path in found.values() if os.path.isdir(path))

def fetch_all(repos, remote):
    """Fetch every repo at the same time. Gives back the ones that could not be fetched."""
    # Nobody may be there to answer a question about a password or a host.
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": "ssh -o BatchMode=yes"}
    running = [(repo, subprocess.Popen(["git", "-C", repo, "fetch", "--quiet", remote], env=env,
                                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL))
               for repo in repos]
    return [repo for repo, fetching in running if fetching.wait() != 0]

def family(terminals, path):
    """The terminals in path, and all those they started, which end with them. Parents come first."""
    found = [terminal for terminal in terminals if inside(terminal.get("cwd"), path)]
    for parent in found:
        found += [terminal for terminal in terminals
                  if terminal.get("parent") == parent["address"] and terminal not in found]
    return found

def busy_reason(path, trees, terminals, start):
    """Why the worktree at path can't go now, whatever its branch, or None. start is herd's folder."""
    if inside(start, path):
        return "herd runs in it"
    ok, git_dir = try_output("git", "-C", path, "rev-parse", "--absolute-git-dir")
    clean, changes = try_output("git", "-C", path, "status", "--porcelain", "--untracked-files=normal")
    if not ok or not clean:
        return "git can't read it"
    if changes:
        return "it has work that is not committed"
    if os.path.exists(os.path.join(git_dir, "locked")):
        return "it is locked"
    if os.path.isdir(os.path.join(git_dir, "modules")):
        return "it has submodules, which may hold commits of their own"
    # path itself is one of them.
    if len([tree for tree in trees if inside(tree[0], path)]) > 1:
        return "another worktree is inside it"
    for terminal in family(terminals, path):
        name = terminal.get("name") or terminal["address"]
        if terminal["address"] == os.environ.get("HC_TERMINAL_ID"):
            return "herd runs in one of its terminals"
        if terminal.get("status") in ("working", "blocked", "error"):
            return f"its agent {name} is {terminal['status']}"
        if not inside(terminal.get("cwd"), path):
            return f"it started {name}, which is in another folder"
    return None

def merged_pull_request(branch, remote, bases):
    """True when a pull request merged into one of bases has the last commit of branch."""
    if not shutil.which("gh"):
        return False
    ok, found = try_output("gh", "pr", "list", "--head", branch, "--state", "merged",
                           "--json", "number,headRefOid,baseRefName")
    if not ok:
        return False
    tip = try_output("git", "rev-parse", f"refs/heads/{branch}")[1]
    for pr in json.loads(found or "[]"):
        head = pr["headRefOid"]
        if pr["baseRefName"] not in bases:
            continue
        if head == tip:
            return True
        # The pull request may have got more commits from somewhere else.
        if not try_output("git", "cat-file", "-e", head)[0]:
            try_output("git", "fetch", "--quiet", remote, f"refs/pull/{pr['number']}/head")
        if try_output("git", "merge-base", "--is-ancestor", tip, head)[0]:
            return True
    return False

def unmerged_reason(branch, remote, base, bases):
    """Why branch doesn't count as merged into base, a full ref, or None when it does."""
    ref = f"refs/heads/{branch}"
    ok, own = try_output("git", "rev-list", "--count", f"{base}..{ref}")
    if not ok:
        return "git can't compare its branch"
    if own == "0":
        # A new branch is in base too. Only a merge leaves the branch's last
        # commit off the main line of base.
        tip = try_output("git", "rev-parse", ref)[1]
        main_line = try_output("git", "rev-list", "--first-parent", base)[1].split()
        if tip not in main_line or merged_pull_request(branch, remote, bases):
            return None
        return "its branch has no commits of its own yet"
    if is_merged(ref, base):
        return None
    # A rebase merge puts each commit in base, one by one. git cherry says
    # nothing about merge commits, which can hold changes too.
    each = try_output("git", "cherry", base, ref)[1].splitlines()
    merges = try_output("git", "rev-list", "--merges", "--count", f"{base}..{ref}")[1]
    if merges == "0" and each and all(line.startswith("-") for line in each):
        return None
    if merged_pull_request(branch, remote, bases):
        return None
    return "its branch is not merged"

def end_terminals(terminals):
    """End terminals and forget them. Herdr then closes their tabs. True when none is left."""
    # The ones started last go first: a parent takes its children along.
    for terminal in reversed(terminals):
        try_output("hc", "kill", terminal["address"])
        try_output("hc", "rm", terminal["address"])
    left = {terminal["address"] for terminal in live_terminals()}
    return not any(terminal["address"] in left for terminal in terminals)

def update_default(name, remote, trees, dry_run):
    """Fast-forward the default branch to the remote's. False when that failed."""
    local, theirs = f"refs/heads/{name}", f"refs/remotes/{remote}/{name}"
    if not has_ref(local) or try_output("git", "merge-base", "--is-ancestor", theirs, local)[0]:
        return True
    if not try_output("git", "merge-base", "--is-ancestor", local, theirs)[0]:
        log_warn(f"{name} has commits {remote} doesn't. Left as it is")
        return True
    if dry_run:
        log_info(f"Would bring {name} up to date")
        return True
    path = next((p for p, b in trees if b == name), None)
    # git moves a branch that is checked out only together with its files.
    argv = ["git", "-C", path, "merge", "--ff-only", "--quiet", theirs] if path else \
           ["git", "fetch", "--quiet", ".", f"{theirs}:{local}"]
    return step(f"Bringing {name} up to date", argv)

def clean_repo(repo, remote, fetched, dry_run, start):
    """Clean one repo. Gives back how many worktrees went, were kept, and what failed."""
    os.chdir(repo)
    name = default_branch(remote)
    base = f"refs/remotes/{remote}/{name}"
    if not has_ref(base):
        return 0, 0, 0
    if not dry_run:
        try_output("git", "worktree", "prune")
    trees = worktrees()
    bases = {name, trees[0][1]}
    gone = kept = failed = 0

    for path, branch in trees[1:]:
        # Ask again each time: an agent may have started since the last one.
        terminals = live_terminals()
        label = branch or path
        if not branch:
            reason = "it has no branch"
        elif branch == name:
            reason = "it is on the default branch"
        else:
            reason = busy_reason(path, trees, terminals, start) or unmerged_reason(branch, remote, base, bases)
        if reason:
            log_info(f"Kept {label}: {reason}")
            kept += 1
            continue

        ending = family(terminals, path)
        tabs = f" and {len(ending)} terminal{'' if len(ending) == 1 else 's'}" if ending else ""
        if dry_run:
            log_info(f"Would remove {label}{tabs}")
            gone += 1
            continue
        if not end_terminals(ending):
            failure(f"Kept {label}: could not end its terminals")
            failed += 1
        # Without --force, git stops at work that appeared since the check.
        elif (step(f"Removing {label}{tabs}", ["git", "worktree", "remove", path])
              and step(f"Deleting branch {branch}", ["git", "branch", "-D", branch])):
            gone += 1
        else:
            failed += 1

    if fetched and not update_default(name, remote, trees, dry_run):
        failed += 1
    return gone, kept, failed


# --- Commands ----------------------------------------------------------------

def clean(remote, dry_run):
    """Remove every merged branch, its worktree and its terminals, in every repo in use."""
    if not shutil.which("hc"):
        error("herd --clean needs hc on PATH")

    # clean_repo moves to each repo, so keep the folder herd was started in.
    start = os.getcwd()
    repos = [repo for repo in repos_in_use(live_terminals())
             if try_output("git", "-C", repo, "remote", "get-url", remote)[0]]
    offline = fetch_all(repos, remote)
    gone = kept = failed = 0
    for repo in repos:
        print(f"\n{repo}")
        if repo in offline:
            log_warn(f"Could not fetch {remote}. Going on with the branches fetched before.")
        counts = clean_repo(repo, remote, repo not in offline, dry_run, start)
        gone, kept, failed = gone + counts[0], kept + counts[1], failed + counts[2]

    print()
    success(f"{'Would remove' if dry_run else 'Removed'} {gone}, kept {kept}" + (f", failed {failed}" if failed else ""))
    if failed:
        sys.exit(1)

def prune(dry_run):
    """Close every space whose folder is gone, or only list them."""
    if not shutil.which("herdr-app"):
        error("herd --prune needs herdr-app on PATH")

    stale = stale_spaces(herdr_spaces())
    if not stale:
        log_info("Every space has its folder. Nothing to close.")
        return

    for space in stale:
        where = f"{space['name']} ({space['folder']})"
        if dry_run:
            log_info(f"Would close space {where}")
        else:
            close_space(space)
            success(f"Closed space {where}")

def done(branch, remote, force):
    """Remove branch, its worktree and its space."""
    trees = worktrees()
    main_path = trees[0][0]
    if not branch:
        branch = try_output("git", "branch", "--show-current")[1]
        if not branch:
            error("Not on a branch. Name the one you are done with: herd --done <branch>")
    if not has_ref(f"refs/heads/{branch}"):
        error(f"There is no branch {branch}")
    if branch == default_branch(remote):
        error(f"{branch} is the default branch of {remote}. herd won't delete it")

    path = next((p for p, b in trees if b == branch), None)
    if path == main_path:
        error(f"{branch} is checked out in the main worktree, {path}. Switch it to another branch first")
    if path and not force and try_output("git", "-C", path, "status", "--porcelain")[1]:
        error(f"{path} has work that is not committed. Commit it, or add --force to throw it away")

    if not force:
        fetch(remote)
        base = base_ref(remote)
        # Full names: a tag called like the branch must not stand in for it.
        base_full = f"refs/remotes/{base}" if has_ref(f"refs/remotes/{base}") else f"refs/heads/{base}"
        if not is_merged(f"refs/heads/{branch}", base_full) and not confirm(f"{branch} is not merged into {base}. Delete it anyway?"):
            sys.exit(1)

    # Find the space while its folder is still there to compare with.
    app = shutil.which("herdr-app") is not None
    space = space_on(herdr_spaces(required=False), path) if app and path else None

    # herd may run inside the worktree it removes.
    os.chdir(main_path)
    if path:
        step(f"Removing worktree {path}",
             ["git", "worktree", "remove", *(["--force"] if force else []), path], stop=True)
    step(f"Deleting branch {branch}", ["git", "branch", "-D", branch], stop=True)

    if space:
        # Last: when herd runs in this space, closing it ends herd too.
        success(f"Closing space {space['name']}")
        close_space(space)
    elif path and not app:
        log_info("Close its space in the Herdr sidebar")

def main(args):
    remote = args["--remote"]

    if args["--prune"]:
        prune(args["--dry-run"])
        return

    if args["--clean"]:
        clean(remote, args["--dry-run"])
        return

    if not try_output("git", "rev-parse", "--git-dir")[0]:
        error("Not inside a git repo")

    # Forget worktrees whose folder was deleted by hand, so their branches
    # can have a worktree again.
    try_output("git", "worktree", "prune")

    if args["--done"]:
        done(args["<branch>"], remote, args["--force"])
        return

    # herdr-app only exists where the Herdr window runs. A server has just hc.
    app = shutil.which("herdr-app") is not None
    if not app and not shutil.which("hc"):
        error("herd needs herdr-app or hc on PATH")
    spaces = herdr_spaces() if app else None

    pr = args["--pr"]
    branch, from_fork = (pull_request(pr) if pr else (args["<branch>"], False))
    fetched = False
    if not branch:
        fetch(remote)
        fetched = True
        branch = pick_branch(remote)
        if not branch:
            sys.exit(1)
    check_branch_name(branch)

    trees = worktrees()
    main_path = trees[0][0]
    project = os.path.basename(main_path)
    name = branch.replace("/", "-")
    path = next((p for p, b in trees if b == branch), None)
    created = path is None

    if path:
        log_info(f"{branch} is already checked out in {path}")
    else:
        path = os.path.join(WORKTREES, project, name)
        if os.path.exists(path):
            error(f"{path} already exists but is not a worktree for {branch}")
        if from_fork:
            add_fork_worktree(pr, branch, path, remote, fetched)
        else:
            if pr:
                # add_worktree starts a new branch when it finds none. A pull
                # request's branch must be there.
                if not fetched:
                    fetch(remote)
                    fetched = True
                if not has_ref(f"refs/heads/{branch}") and not has_ref(f"refs/remotes/{remote}/{branch}"):
                    error(f"{branch}, the branch of pull request {pr}, is not in {remote}. Was it deleted?")
            add_worktree(branch, path, remote, fetched)
        prepare_worktree(path, main_path)

    # herd.setup is for a new worktree. --setup is asked for, so it always runs.
    steps = [args["--setup"]] if args["--setup"] else (git_config("herd.setup") if created else [])
    # One step a line, so a comment or a "&" in one ends there.
    setup = "\n".join(["set -e", *steps]) if len(steps) > 1 else "".join(steps)
    if app:
        open_space(name, path, spaces, setup)
    else:
        open_space_hc(path, setup)
    if setup:
        success(f"Started setup: {' && '.join(steps)}")


if __name__ == "__main__":
    main(parse_args(__doc__, __file__, version="0.4.0"))

# vim: ft=xonsh
