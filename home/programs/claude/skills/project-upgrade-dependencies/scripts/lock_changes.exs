# Lists every package whose version changed in mix.lock and in each bun.lock
# git tracks. Run it from the project's root. For each one it finds a changelog link that works, and
# collects the notes of every version in between.
#
#     mix run --no-start ~/.agents/skills/project-upgrade-dependencies/scripts/lock_changes.exs [base] [--all]
#
# `base` defaults to the merge-base with origin/HEAD. The new versions come from
# the lock files on disk, so updates you have not committed yet count. Add
# `--no-compile` after `mix run` when the app does not compile after the update.
#
# For each package it prints:
#
#   * the old and new version, and whether a package.json or mix.exs names it
#     (direct) or another package brings it (transitive);
#   * `changelog:` a link to the new version's changelog, printed only after a
#     check. A page must answer 200. A GitHub release must exist and have
#     notes, asked through `gh api`, because GitHub answers 200 for any tag. It
#     tries the version's page on HexDocs, then the release or CHANGELOG.md at
#     the version's tag, then CHANGELOG.md on the default branch;
#   * `notes:` a file in the system's temporary folder with the notes of every version
#     after the old one, up to the new one, and the versions it holds. They come
#     from the CHANGELOG.md in deps/ or node_modules/, else from the GitHub
#     releases, else from the CHANGELOG.md the link points to. For a package
#     with no changelog anywhere, it prints `commits:`, a link to the commits
#     between the tags of the two versions, and the file holds their titles.
#
# npm packages that no package.json names are counted, not listed. `--all`
# lists them too.
#
# What it could not do is in capitals at the end: NO CHANGELOG FOUND,
# NO NOTES COLLECTED and WARNING (no `gh` login, a host it could not reach, a
# page that answered with something other than 200 or 404, a lock file that
# changed with no version in it). Those still exit 0, because the list is
# complete. It stops with an error and exits 1 when it can't trust the list: a
# base ref git does not know, or a lock file it can't read.
#
# The code is in lock_changes.ex, next to this file.

{:ok, _} = Application.ensure_all_started(:req)
Code.require_file("lock_changes.ex", __DIR__)

LockChanges.run(System.argv())
