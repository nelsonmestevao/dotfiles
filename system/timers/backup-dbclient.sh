#!/usr/bin/env bash
set -euo pipefail

cd "$HOME/.dbclient/query"
# Include new files and changes already staged before the timer ran.
git add --all
staged=$(git diff --cached --name-only)
if [ -n "$staged" ]; then
  git commit --no-verify --no-gpg-sign --message 'Back up saved queries'
fi

# Retry a failed push even when no new query changed. If Git has no tracking
# ref for its push destination yet, let git push handle the first push.
if ! pending=$(git rev-list --count '@{push}..HEAD' 2> /dev/null) || [ "$pending" -gt 0 ]; then
  # Git runs this command in a shell, which expands HOME inside the quotes.
  # shellcheck disable=SC2016
  GIT_SSH_COMMAND='ssh -i "$HOME/.ssh/id_ed25519"' git push
fi
