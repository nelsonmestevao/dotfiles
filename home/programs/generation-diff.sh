# shellcheck shell=bash
# scripts.nix sets PROFILE_DIR and GENERATION_PREFIX for each command.

rows=()
for link in "$PROFILE_DIR"/"$GENERATION_PREFIX"*-link; do
  [[ -e "$link" ]] || continue
  gen=${link#"$PROFILE_DIR/$GENERATION_PREFIX"}
  mtime=$(stat -c %Y -- "$link" 2>&1) || {
    status=$?
    # A generation can be removed between the existence check and stat.
    [[ -e "$link" ]] || continue
    printf '%s\n' "$mtime" >&2
    exit "$status"
  }
  printf -v row '%s\t%(%Y-%m-%d %H:%M)T  gen %s\t%s' \
    "$mtime" "$mtime" "${gen%-link}" "$link"
  rows+=("$row")
done
if ((${#rows[@]} < 2)); then
  echo "need at least 2 generations in $PROFILE_DIR" >&2
  exit 1
fi

# Version sort compares the timestamp first, then the generation number on ties.
selection=$(
  printf '%s\n' "${rows[@]}" | sort -Vr |
    fzf --multi=2 --delimiter=$'\t' --with-nth=2 \
      --header 'TAB to mark 2, then Enter' |
    sort -V | cut -sf3-
)
mapfile -t picks <<< "$selection"
if ((${#picks[@]} != 2)) || [[ "${picks[0]}" == "${picks[1]}" ]]; then
  echo "pick exactly 2 generations"
  exit 1
fi

# A generation can be removed while fzf is open.
for link in "${picks[@]}"; do
  if [[ ! -e "$link" ]]; then
    echo "generation no longer exists: $link" >&2
    exit 1
  fi
done
nvd diff "${picks[@]}"
