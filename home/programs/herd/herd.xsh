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

It also ends what is left over anywhere on this computer: agents and empty
shells whose folder is gone, and helpers that were done more than a day ago. It
leaves one that is at work or waiting for you, that runs a program, whose helpers
are still needed, or whose parent is at work.

Five commands tell you what is going on, on this computer and on the machines
hc knows. They change no files, branches or agents:

  ls       Every terminal, by project and branch, with its tab, and the status,
           age and title of its agent.
  inbox    The agents that need you: blocked ones first, then failed ones, then
           done ones, the longest wait first. It leaves out done agents you have
           looked at in Herdr, and done helpers, which report to the agent that
           started them. --all shows those too. Below them, the pull requests
           that are ready to merge, of the branches that are open.
  status   Where a branch of this repo stands: its worktree, what is not
           committed, its pull request and checks, its agents, and if --clean
           would remove it. It does not fetch.
  whoami   For an agent: the terminal, tab and branch it is in, the other agents
           in the same worktree, and its helpers.
  go       Show a terminal in the Herdr window, by its hc address, its name or
           its branch. With no <target>, pick one from a list.

The first four print JSON when their output is not a terminal. To open a branch
that is called like a command, use --branch.

Usage:
  {program} ls [--agents] [--status=<status>] [--project=<name>] [--machine=<name>] [--json]
  {program} inbox [--all] [--project=<name>] [--machine=<name>] [--json]
  {program} status [<branch>] [--remote=<remote>] [--json]
  {program} whoami [--json]
  {program} go [<target>]
  {program} [<branch>] [--remote=<remote>] [--setup=<cmd>]
  {program} --branch=<branch> [--remote=<remote>] [--setup=<cmd>]
  {program} --pr=<pr> [--remote=<remote>] [--setup=<cmd>]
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
  -b --branch=<branch>   Open this branch, whatever its name.
  --agents               Only terminals with an agent.
  --status=<status>      Only agents that are working, blocked, error, done or idle.
  --project=<name>       Only this project.
  --machine=<name>       Only this machine. "local" is this computer.
  --all                  With inbox: also done agents you have seen, and done helpers.
  --json                 Print JSON in a terminal too.

Needs from your system:
  git, and herdr-app or hc. gh for --pr. --clean needs hc, and with gh it also
  knows which pull requests are merged. ls, inbox, status, whoami and go need
  hc, go needs herdr-app too, and inbox and status find pull requests with gh.
"""

import glob
import json
import os
import shlex
import shutil
import subprocess
import sys
import time
import uuid

from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from spellbook import (BLUE, GREEN, RED, RESET, YELLOW, command_output, confirm, default_branch, error, failure,
                       fetch, git_config, has_ref, is_merged, log_info, log_warn, parse_args, pick, step, success,
                       try_output, worktrees)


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

def with_details(terminals):
    """The terminals with what hc get adds: details, and places, the folders each one is in.

    A program can move away from the folder its terminal reports, so places has
    the folder of both.
    """
    with ThreadPoolExecutor(8) as pool:
        answers = list(pool.map(lambda terminal: try_output("hc", "get", terminal["address"]), terminals))
    found = []
    for terminal, (ok, out) in zip(terminals, answers):
        # A terminal that ended since the listing has no details.
        details = json.loads(out) if ok else {}
        running = details.get("foreground") or {}
        places = []
        for folder in (terminal.get("cwd"), running.get("cwd")):
            # Linux adds this to the folder of a program whose folder is gone.
            folder = (folder or "").removesuffix(" (deleted)")
            if folder and folder not in places:
                places.append(folder)
        found.append({**terminal, "details": details, "places": places})
    return found

def live_terminals():
    """The live hc terminals of this computer."""
    listing = command_output("hc", "ls", "--json")
    # A terminal on another machine has an address like vps/t7.
    return with_details([terminal for terminal in json.loads(listing)["terminals"] if "/" not in terminal["address"]])

def is_in(terminal, path):
    """True when the terminal, or the program in it, is in path."""
    return any(inside(folder, path) for folder in terminal["places"])

def repos_in_use(terminals):
    """The main worktree of each repo with a terminal or a herd worktree, and of the one herd runs in."""
    folders = [os.getcwd(), *(folder for terminal in terminals for folder in terminal["places"]),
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
    found = [terminal for terminal in terminals if is_in(terminal, path)]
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
        if not is_in(terminal, path):
            return f"it started {name}, which is in another folder"
        if not all(inside(folder, path) for folder in terminal["places"]):
            return f"{name} is in another folder too"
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

HELPER_KEPT = 24 * 60 * 60  # seconds a done helper stays, for its parent to come back to

def leftover_reason(terminal, parent, now):
    """Why a terminal is of no use to anyone any more, or None. parent is the terminal that started it."""
    status, details = terminal.get("status"), terminal["details"]
    if status in ("working", "blocked", "error") or (parent and parent.get("status") == "working"):
        return None
    if terminal["places"] and not any(os.path.lexists(folder) for folder in terminal["places"]):
        # Without a status it is no agent. Then it has to be a shell with nothing running in it.
        running = (details.get("foreground") or {}).get("pid")
        if status or (running and running == details.get("pid")):
            return "its folder is gone"
    since = details.get("status_ms")
    if status == "done" and terminal.get("parent") and since and now - since / 1000 > HELPER_KEPT:
        return f"a helper, done {age(int(now - since / 1000))} ago"
    return None

def leftovers(terminals, now):
    """[(terminal, reason)] for the terminals nobody needs. Parents come first."""
    by_address = {terminal["address"]: terminal for terminal in terminals}
    found = {}
    for terminal in terminals:
        reason = leftover_reason(terminal, by_address.get(terminal.get("parent")), now)
        if reason and terminal["address"] != os.environ.get("HC_TERMINAL_ID"):
            found[terminal["address"]] = reason
    # A terminal takes its children along, so it stays as long as one of them does.
    while True:
        needed = {terminal.get("parent") for terminal in terminals if terminal["address"] not in found}
        if not needed & set(found):
            break
        found = {address: reason for address, reason in found.items() if address not in needed}

    def depth(address):
        parent = by_address[address].get("parent")
        return 1 + depth(parent) if parent in by_address else 0
    return [(by_address[address], found[address]) for address in sorted(found, key=depth)]

def end_leftovers(dry_run):
    """End the terminals nobody needs. Gives back how many went, and how many did not."""
    found = leftovers(live_terminals(), time.time())
    if not found:
        return 0, 0
    print("\nLeft over")
    if not dry_run:
        end_terminals([terminal for terminal, reason in found])
    left = [] if dry_run else [terminal["address"] for terminal in live_terminals()]
    failed = 0
    for terminal, reason in found:
        title = plain(terminal["details"].get("title") or terminal.get("name") or terminal.get("agent"))
        what = f"{terminal['address']} ({title}): {reason}"
        if dry_run:
            log_info(f"Would end {what}")
        elif terminal["address"] in left:
            failure(f"Could not end {what}")
            failed += 1
        else:
            success(f"Ended {what}")
    return len(found) - failed, failed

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


# --- What is open ------------------------------------------------------------

STATUS_COLORS = {"blocked": RED, "error": RED, "working": YELLOW, "done": GREEN, "idle": BLUE}

# Prints four lines for each folder that is in a git worktree: the folder, the
# repo's git folder, the top of the worktree, and the branch.
FIND_REPOS = """
for folder; do
  places=$(git -C "$folder" rev-parse --path-format=absolute --git-common-dir --show-toplevel 2>/dev/null) || continue
  printf '%s\\n%s\\n%s\\n' "$folder" "$places" "$(git -C "$folder" branch --show-current)"
done
"""

def need_hc():
    if not shutil.which("hc"):
        error("herd needs hc on PATH for this")

def machine_of(address):
    """The machine in an hc address like vps/t7, or None for this computer."""
    return address.rpartition("/")[0] or None

def find_repos(machine, folders):
    """{folder: (git folder, worktree, branch or None)} for the folders of a machine that are in git."""
    on = ["hc", "exec", "--on", machine, "--timeout", "20"] if machine else []
    ok, out = try_output(*on, "sh", "-c", FIND_REPOS, "sh", *folders)
    if not ok:
        log_warn(f"Could not ask git on {machine or 'this computer'}. Its branches are missing here.")
        return {}
    # The last branch may be empty, and try_output cut its line off.
    lines = out.split("\n") + [""]
    found = {}
    for folder, git_dir, top, branch in zip(lines[::4], lines[1::4], lines[2::4], lines[3::4]):
        # A detached HEAD has no branch.
        found[folder] = (git_dir, top, branch if branch else None)
    return found

def project_name(git_dir):
    """What a repo is called: its main worktree's folder, or the bare repo's own name."""
    parent, name = os.path.split(git_dir)
    return os.path.basename(parent) if name == ".git" else name.removesuffix(".git")

def herdr_tabs():
    """{address: (space, tab)} as the Herdr window has them, or {} without a window."""
    if not shutil.which("herdr-app"):
        return {}
    return {terminal["terminal"]: ({"id": space["id"], "name": space["name"]}, {"id": tab["id"], "name": tab["name"]})
            for space in herdr_spaces(required=False)
            for tab in space.get("tabs", []) for terminal in tab["terminals"]}

def labeled_tab(terminal, labels):
    """(space, tab) from the labels Herdr puts on a terminal, for when no window can tell."""
    prefix = f"{machine}/" if (machine := machine_of(terminal["address"])) else ""
    where = labels.get("where") or terminal.get("where") or ""
    names = where.split(" / ", 1) if " / " in where else [None, None]
    return tuple({"id": prefix + labels[key], "name": name} if labels.get(key) else None
                 for key, name in zip(("herdr.space", "herdr.tab"), names))

def herdr_attention():
    """{address: {word, seen}}: the status Herdr showed last, and whether the person saw it.

    Only the app's own file has this, so go on without it when it is not there
    or looks different.
    """
    home = os.environ.get("HERDR_APP_HOME") or os.path.expanduser("~/.config/herdr-app")
    try:
        with open(os.path.join(home, "view.json")) as file:
            found = json.load(file)["attention"]
        return found if isinstance(found, dict) else {}
    except (OSError, ValueError, KeyError, TypeError):
        return {}

def look_around(machine=None):
    """Every live terminal with all that is known of it, and the machines that did not answer.

    machine keeps to one: its name, or "local" for this computer.
    """
    need_hc()
    listing = json.loads(command_output("hc", "ls", "--json"))
    machines = {m["name"]: m["state"] for m in listing.get("machines", [])}
    if machine and machine != "local" and machine not in machines:
        error(f'There is no machine "{machine}". hc knows: {", ".join(["local", *machines])}')
    terminals = [terminal for terminal in listing["terminals"]
                 if not machine or (machine_of(terminal["address"]) or "local") == machine]
    terminals = with_details(terminals)
    folders = {}
    for terminal in terminals:
        for folder in terminal["places"]:
            folders.setdefault(machine_of(terminal["address"]), {})[folder] = True
    with ThreadPoolExecutor(8) as pool:
        repos = dict(zip(folders, pool.map(find_repos, folders, folders.values())))

    tabs, attention, now = herdr_tabs(), herdr_attention(), time.time()
    rows = []
    for terminal in terminals:
        address, more = terminal["address"], terminal["details"]
        labels = more.get("labels") or {}
        on = machine_of(address)
        # Where its program is, when the folder the terminal reports is gone or not in git.
        known = repos.get(on, {})
        folder = next((place for place in terminal["places"] if place in known), terminal.get("cwd"))
        git_dir, top, branch = known.get(folder, (None, None, None))
        space, tab = tabs.get(address) or labeled_tab(terminal, labels)
        # Only agents report a status.
        status, reported = terminal.get("status"), more.get("status") or {}
        since = more.get("status_ms") if status else None
        shown = attention.get(address) or {}
        rows.append({
            "address": address,
            "machine": on,
            "name": terminal.get("name"),
            "program": terminal.get("agent"),
            "agent": terminal.get("agent") if status else None,
            "status": status,
            "age_seconds": max(0, int(now - since / 1000)) if since else None,
            "title": more.get("title") or None,
            "message": reported.get("msg") or None,
            # None when unknown: no window here, or it showed another status.
            "seen": shown.get("seen") if status and shown.get("word") == status else None,
            "project": project_name(git_dir) if git_dir else None,
            "branch": branch,
            "worktree": top,
            "folder": folder,
            "space": space,
            "tab": tab,
            "parent": terminal.get("parent"),
        })
    away = [name for name, state in machines.items() if state != "connected" and machine in (None, name)]
    return rows, away

def of_project(rows, project):
    return [row for row in rows if not project or (row["project"] or "").lower() == project.lower()]


# --- Printing it -------------------------------------------------------------

def wants_json(args):
    return args["--json"] or not sys.stdout.isatty()

def print_json(value):
    print(json.dumps(value, ensure_ascii=False))

def warn_away(away):
    if away:
        log_warn(f"No answer from {', '.join(away)}")

def plain(text):
    """text on one line. An agent picks its title, so nothing in it may reach the terminal as a code."""
    return "".join(char for char in " ".join((text or "").split()) if char.isprintable())

def age(seconds):
    if seconds is None:
        return ""
    for size, unit in ((86400, "d"), (3600, "h"), (60, "m")):
        if seconds >= size:
            return f"{seconds // size}{unit}"
    return "now"

def print_table(lines, indent=""):
    """Print lines of cells in columns, cut to the width of the terminal. A status gets its color."""
    if not lines:
        return
    lines = [[plain(cell) for cell in line] for line in lines]
    widths = [min(40, max(len(line[i]) for line in lines)) for i in range(len(lines[0]) - 1)]
    room = shutil.get_terminal_size().columns
    for line in lines:
        left = room - len(indent)
        cells = []
        for cell, width in zip(line, [*widths, max(room, 1)]):
            text = cell if len(cell) <= width else cell[:width - 1] + "…"
            text = text.ljust(width)[:max(left, 0)]
            left -= width + 2
            color = STATUS_COLORS.get(cell)
            cells.append(f"{color}{text}{RESET}" if color else text)
        print((indent + "  ".join(cells)).rstrip())

def about(row):
    """What an agent is doing, or which program runs in a terminal without one."""
    return (row["title"] or row["message"] or row["agent"]) if row["agent"] else row["program"]

def place(row):
    return " / ".join(part for part in (row["project"] or row["folder"], row["branch"]) if part)

def tab_name(row):
    return row["tab"]["name"] if row["tab"] else None

def under_parents(rows):
    """(depth, row) for each row, with the helpers right below the agent that started them."""
    here = {row["address"] for row in rows}
    def below(parent, depth):
        for row in rows:
            if (row["parent"] if row["parent"] in here else None) == parent:
                yield depth, row
                yield from below(row["address"], depth + 1)
    return below(None, 0)


# --- Commands ----------------------------------------------------------------

def list_open(args):
    """Print every terminal, by project and branch."""
    status = args["--status"]
    if status and status not in STATUS_COLORS:
        error(f'There is no status "{status}". Use one of: {", ".join(STATUS_COLORS)}')
    rows, away = look_around(args["--machine"])
    rows = [row for row in of_project(rows, args["--project"])
            if (row["agent"] or not args["--agents"]) and (not status or row["status"] == status)]
    if wants_json(args):
        print_json({"terminals": rows, "unreachable": away})
        return

    projects = {}
    for row in rows:
        branches = projects.setdefault((row["project"] or "Not in git", row["machine"] or ""), {})
        branches.setdefault(row["branch"] or ("No branch" if row["project"] else row["folder"]), []).append(row)
    for (project, machine), branches in sorted(projects.items()):
        print(f"{BLUE}{plain(project)}{RESET}" + (f"  on {machine}" if machine else ""))
        for branch, inside_it in sorted(branches.items()):
            print(f"  {plain(branch)}")
            print_table([["  " * depth + row["address"], row["status"] or "", age(row["age_seconds"]), tab_name(row),
                          about(row)] for depth, row in under_parents(inside_it)], indent="    ")
    if not rows:
        log_info("Nothing is open")
    warn_away(away)

def inbox(args):
    """Print the agents that need the person, the most urgent first."""
    rows, away = look_around(args["--machine"])
    rank = {"blocked": 0, "error": 1, "done": 2}
    waiting = [row for row in of_project(rows, args["--project"])
               if row["status"] in rank and row["address"] != os.environ.get("HC_TERMINAL_ID")
               and (row["status"] != "done" or args["--all"] or not (row["seen"] or row["parent"]))]
    waiting.sort(key=lambda row: (rank[row["status"]], -(row["age_seconds"] or 0)))
    ready = ready_pull_requests(of_project(rows, args["--project"]))
    if wants_json(args):
        print_json({"agents": waiting, "ready": ready, "unreachable": away})
        return
    print_table([[row["status"], age(row["age_seconds"]), row["address"], place(row), row["message"] or row["title"]]
                 for row in waiting])
    if ready:
        print(("\n" if waiting else "") + "Ready to merge")
        print_table([[f"#{pr['number']}", place(pr), pr["title"], pr["url"]] for pr in ready], indent="  ")
    if not waiting and not ready:
        log_info("Nothing needs you")
    warn_away(away)

def checks_result(checks):
    """failing, pending or passing for all the checks of a pull request, or None when it has none."""
    # A check run has a conclusion once it ends. An older commit status only has a state.
    results = [check.get("conclusion") or check.get("state") or "PENDING" for check in checks or []]
    if any(result not in ("SUCCESS", "NEUTRAL", "SKIPPED", "PENDING", "EXPECTED") for result in results):
        return "failing"
    if any(result in ("PENDING", "EXPECTED") for result in results):
        return "pending"
    return "passing" if results else None

PR_FIELDS = ("number,title,url,state,isDraft,reviewDecision,statusCheckRollup,isCrossRepository,"
             "headRefName,mergeStateStatus")

def is_ready(pr):
    """True when GitHub would merge a pull request now, and no check is failing or still running."""
    return (pr.get("state") == "OPEN" and not pr.get("isDraft") and pr.get("mergeStateStatus") == "CLEAN"
            and checks_result(pr.get("statusCheckRollup")) in (None, "passing"))

def open_pull_requests(machine, folder):
    """The open pull requests of the repo in folder, or [] when gh can't say."""
    on = ["hc", "exec", "--on", machine, "--timeout", "20"] if machine else []
    # gh works on the repo it is run in, and has no option for another one.
    ok, out = try_output(*on, "sh", "-c", 'cd "$1" && exec gh pr list --limit 50 --json "$2"', "sh", folder, PR_FIELDS)
    return json.loads(out or "[]") if ok else []

def ready_pull_requests(rows):
    """The pull requests that can be merged, of the branches that have a terminal open."""
    branches, folders = {}, {}
    for row in rows:
        if row["branch"]:
            repo = (row["machine"], row["project"])
            branches.setdefault(repo, {})[row["branch"]] = row
            folders[repo] = row["worktree"]
    with ThreadPoolExecutor(8) as pool:
        answers = list(pool.map(lambda repo: open_pull_requests(repo[0], folders[repo]), folders))
    ready = []
    for repo, prs in zip(folders, answers):
        for pr in prs:
            row = branches[repo].get(pr.get("headRefName"))
            if row and is_ready(pr) and not pr.get("isCrossRepository"):
                ready.append({"number": pr["number"], "title": pr.get("title"), "url": pr.get("url"),
                              "project": row["project"], "branch": row["branch"], "machine": row["machine"],
                              "worktree": row["worktree"], "folder": row["folder"]})
    return ready

def branch_pull_request(branch):
    """The pull request of a branch of this repo, an open one if there is one, or None."""
    if not shutil.which("gh"):
        return None
    ok, out = try_output("gh", "pr", "list", "--head", branch, "--state", "all", "--json", PR_FIELDS)
    if not ok:
        log_warn("gh could not look for a pull request")
        return None
    # A fork can have a branch of the same name.
    found = [pr for pr in json.loads(out or "[]") if not pr.get("isCrossRepository")]
    if not found:
        return None
    pr = next((pr for pr in found if pr.get("state") == "OPEN"), found[0])
    return {"number": pr["number"], "title": pr.get("title"), "url": pr.get("url"),
            "state": (pr.get("state") or "").lower() or None, "draft": bool(pr.get("isDraft")),
            "review": (pr.get("reviewDecision") or "").lower() or None,
            "checks": checks_result(pr.get("statusCheckRollup")), "ready": is_ready(pr)}

def kept_reason(branch, path, trees, remote, name):
    """Why --clean, run from somewhere else, would keep branch, or None when it would remove it."""
    base = f"refs/remotes/{remote}/{name}"
    if not path:
        return "it has no worktree"
    if path == trees[0][0]:
        return "it is in the main worktree"
    if branch == name:
        return "it is the default branch"
    if not has_ref(base):
        return f"{remote}/{name} was never fetched"
    # The branch first: an agent that asks about its own is always busy.
    return (unmerged_reason(branch, remote, base, {name, trees[0][1]})
            or busy_reason(path, trees, live_terminals(), None))

def branch_status(branch, remote, args):
    """Print where a branch stands."""
    need_hc()
    if not branch:
        branch = try_output("git", "branch", "--show-current")[1]
        if not branch:
            error("Not on a branch. Name one: herd status <branch>")
    if not has_ref(f"refs/heads/{branch}"):
        error(f"There is no branch {branch}")

    trees = worktrees()
    path = next((p for p, b in trees if b == branch), None)
    name = default_branch(remote)
    changes = ahead = behind = None
    if path:
        ok, listing = try_output("git", "-C", path, "status", "--porcelain")
        changes = len(listing.splitlines()) if ok else None
    base = f"{remote}/{name}" if has_ref(f"refs/remotes/{remote}/{name}") else None
    if base:
        ok, counts = try_output("git", "rev-list", "--left-right", "--count",
                                f"refs/remotes/{base}...refs/heads/{branch}")
        if ok:
            behind, ahead = map(int, counts.split())
    rows = [row for row in look_around("local")[0]
            if row["agent"] and path and row["worktree"] and os.path.realpath(row["worktree"]) == os.path.realpath(path)]
    pr = branch_pull_request(branch)
    reason = kept_reason(branch, path, trees, remote, name)
    if wants_json(args):
        print_json({"branch": branch, "worktree": path, "changes": changes, "base": base, "ahead": ahead,
                    "behind": behind, "pr": pr, "agents": rows,
                    "clean": {"would_remove": reason is None, "reason": reason}})
        return

    lines = [["Branch", branch], ["Worktree", path or "none"]]
    if changes is not None:
        lines.append(["Changes", f"{changes} not committed" if changes else "none"])
    if ahead is not None:
        lines.append(["Commits", f"{ahead} ahead of {base}, {behind} behind"])
    if pr:
        lines.append(["PR", f"#{pr['number']} {pr['title']}"])
        lines.append(["", " · ".join(part for part in (
            "draft" if pr["draft"] else pr["state"], (pr["review"] or "").replace("_", " "),
            f"checks {pr['checks']}" if pr["checks"] else "no checks", "ready to merge" if pr["ready"] else "",
            pr["url"]) if part)])
    else:
        lines.append(["PR", "none found"])
    lines.append(["Clean", "herd --clean would remove it" if reason is None else f"herd --clean keeps it: {reason}"])
    print_table(lines)
    print_table([[row["address"], row["status"], age(row["age_seconds"]), tab_name(row), about(row)] for row in rows],
                indent="  ")

def whoami(args):
    """Print the terminal herd runs in, and the agents near it."""
    address = os.environ.get("HC_TERMINAL_ID")
    if not address:
        error("herd is not in an hc terminal")
    rows = look_around("local")[0]
    me = next((row for row in rows if row["address"] == address), None)
    if not me:
        error(f"hc has no live terminal {address}")
    helpers = [row for row in rows if row["parent"] == address]
    others = [row for row in rows if row["agent"] and row["address"] != address
              and me["worktree"] and row["worktree"] == me["worktree"]]
    if wants_json(args):
        print_json({"me": me, "others": others, "helpers": helpers})
        return
    print_table([["Terminal", address], ["Place", place(me)], ["Worktree", me["worktree"] or "none"],
                 ["Tab", " / ".join(part["name"] or "" for part in (me["space"], me["tab"]) if part) or "none"],
                 ["Started by", me["parent"] or "you"]])
    for title, found in (("Also in this worktree", others), ("Helpers", helpers)):
        if found:
            print(f"\n{title}")
            print_table([[row["address"], row["status"], age(row["age_seconds"]), about(row)] for row in found], indent="  ")

def go(target):
    """Show the terminal target names in the Herdr window."""
    if not shutil.which("herdr-app"):
        error("herd go needs herdr-app on PATH")
    rows = look_around()[0]
    if target:
        found = next((match for key in ("address", "name", "branch")
                      if (match := [row for row in rows if row[key] == target])), [])
        # On a branch, its agents matter more than its shells.
        found = [row for row in found if row["agent"]] or found
        if not found:
            error(f"Nothing is open for {target}. To open a branch: herd {target}")
    else:
        found = rows
        if not found:
            error("Nothing is open")

    row = found[0]
    if len(found) > 1 or not target:
        lines = [f"{row['address']}  {plain(place(row))}  {plain(row['status'])}  {plain(about(row))}" for row in found]
        if not sys.stdin.isatty():
            error("Name one of these by its address:\n" + "\n".join(lines))
        chosen = pick(lines, "Pick a terminal...").split()
        row = next((row for row in found if chosen and row["address"] == chosen[0]), None)
        if not row:
            sys.exit(1)

    if row["agent"]:
        herdr_do("agent.focus", "--terminal", row["address"])
    elif row["space"] and row["tab"]:
        herdr_do("space.select", "--id", row["space"]["id"])
        herdr_do("tab.select", "--id", row["tab"]["id"])
    else:
        error(f"{row['address']} is in no tab. Attach to it: hc attach {row['address']}")
    success(f"Showing {row['address']}, {place(row)}")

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
    ended, stuck = end_leftovers(dry_run)
    failed += stuck

    print()
    success(f"{'Would remove' if dry_run else 'Removed'} {gone}, kept {kept}"
            + (f", {'would end' if dry_run else 'ended'} {ended} left over" if ended else "")
            + (f", failed {failed}" if failed else ""))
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

    if args["ls"]:
        list_open(args)
        return

    if args["inbox"]:
        inbox(args)
        return

    if args["whoami"]:
        whoami(args)
        return

    if args["go"]:
        go(args["<target>"])
        return

    if args["--prune"]:
        prune(args["--dry-run"])
        return

    if args["--clean"]:
        clean(remote, args["--dry-run"])
        return

    if not try_output("git", "rev-parse", "--git-dir")[0]:
        error("Not inside a git repo")

    if args["status"]:
        branch_status(args["<branch>"], remote, args)
        return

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
    branch, from_fork = (pull_request(pr) if pr else (args["--branch"] or args["<branch>"], False))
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
    main(parse_args(__doc__, __file__, version="0.6.0"))

# vim: ft=xonsh
